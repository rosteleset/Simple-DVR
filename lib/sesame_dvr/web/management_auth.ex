defmodule SesameDvr.Web.ManagementAuth do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Web.AdminPassword
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.ManagementToken

  def init(opts), do: opts

  def authorized?(conn) do
    remote_allowed_request?(conn) and
      (admin_session_allowed?(conn) or token_allowed?(conn))
  end

  def admin_session_or_token_authorized?(conn) do
    remote_allowed_request?(conn) and
      (admin_session_allowed?(conn) or explicit_token_allowed?(conn))
  end

  def explicit_token_authorized?(conn) do
    remote_allowed_request?(conn) and explicit_token_allowed?(conn)
  end

  def remote_allowed_request?(conn), do: remote_allowed?(conn)

  def local_request?(conn) do
    local_ip?(conn.remote_ip) and forwarded_ips_local?(conn)
  end

  def default_password_login_allowed?(conn) do
    local_request?(conn) or explicit_token_allowed?(conn)
  end

  def call(%Plug.Conn{path_info: ["api", "admin", action]} = conn, _opts)
      when action in ["session", "login", "logout"] do
    if remote_allowed?(conn) do
      conn
    else
      conn
      |> ControllerHelpers.send_json(403, %{error: "management_api_local_only"})
      |> halt()
    end
  end

  def call(%Plug.Conn{path_info: ["api", "agents", "enroll"]} = conn, _opts), do: conn

  def call(
        %Plug.Conn{method: "POST", path_info: ["api", "agents", _id, "onvif", "events", "batch"]} =
          conn,
        _opts
      ),
      do: conn

  def call(%Plug.Conn{path_info: ["api", "agents" | _rest]} = conn, _opts) do
    require_authorized_management(conn)
  end

  def call(%Plug.Conn{path_info: ["api", api_group | _rest]} = conn, _opts)
      when api_group in ["streams", "system", "sessions", "config", "logs", "onvif", "admin"] do
    require_authorized_management(conn)
  end

  def call(%Plug.Conn{path_info: ["streamer", "api", "v3" | _rest]} = conn, _opts) do
    require_authorized_management(conn, &flussonic_api_authorized?/1)
  end

  def call(conn, _opts), do: conn

  defp require_authorized_management(conn, auth_check \\ &authorized?/1) do
    cond do
      not remote_allowed?(conn) ->
        conn
        |> ControllerHelpers.send_json(403, %{error: "management_api_local_only"})
        |> halt()

      not auth_check.(conn) ->
        conn
        |> ControllerHelpers.send_json(401, %{error: "management_api_unauthorized"})
        |> halt()

      true ->
        conn
    end
  end

  defp remote_allowed?(conn) do
    SesameDvr.management_allow_remote?() or local_request?(conn)
  end

  defp forwarded_ips_local?(conn) do
    conn
    |> forwarded_ips()
    |> Enum.all?(&local_ip?/1)
  end

  defp forwarded_ips(conn) do
    x_forwarded_for =
      conn
      |> get_req_header("x-forwarded-for")
      |> Enum.flat_map(fn value ->
        value
        |> String.split(",")
        |> Enum.map(&String.trim/1)
      end)

    x_real_ip =
      conn
      |> get_req_header("x-real-ip")
      |> Enum.map(&String.trim/1)

    (x_forwarded_for ++ x_real_ip)
    |> Enum.reject(&(&1 == ""))
    |> Enum.flat_map(&parse_ip/1)
  end

  defp parse_ip(value) do
    case :inet.parse_address(String.to_charlist(value)) do
      {:ok, ip} -> [ip]
      {:error, _reason} -> [:invalid]
    end
  end

  defp local_ip?({127, _b, _c, _d}), do: true
  defp local_ip?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
  defp local_ip?(_ip), do: false

  defp admin_session_allowed?(conn) do
    password_hash = AdminPassword.password_hash()

    if is_binary(password_hash) and password_hash != "" do
      conn
      |> fetch_cookies()
      |> Map.get(:cookies, %{})
      |> Map.get(AdminPassword.cookie_name())
      |> AdminPassword.valid_session_token?(password_hash)
    else
      false
    end
  end

  defp flussonic_api_authorized?(conn) do
    remote_allowed_request?(conn) and
      (admin_session_allowed?(conn) or token_allowed?(conn) or
         basic_management_token_allowed?(conn))
  end

  defp token_allowed?(conn) do
    explicit_token_allowed?(conn) or local_token_fallback_allowed?(conn)
  end

  defp explicit_token_allowed?(conn) do
    case configured_management_token_hash() do
      hash when is_binary(hash) and hash != "" ->
        provided_hashed_token_valid?(conn, hash)

      _other ->
        case SesameDvr.management_token() do
          nil -> false
          "" -> false
          token -> provided_token_valid?(conn, token)
        end
    end
  end

  defp local_token_fallback_allowed?(conn) do
    case {configured_management_token_hash(), SesameDvr.management_token()} do
      {hash, _token} when is_binary(hash) and hash != "" -> false
      {_hash, token} when is_binary(token) and token != "" -> false
      _other -> local_request?(conn)
    end
  end

  defp configured_management_token_hash do
    case Process.whereis(SesameDvr.Config.Store) do
      pid when is_pid(pid) -> SesameDvr.Config.Store.get().management_token_hash
      _other -> nil
    end
  rescue
    _error -> nil
  end

  defp provided_hashed_token_valid?(conn, expected_hash) do
    conn
    |> provided_tokens()
    |> Enum.any?(&ManagementToken.verify_token(&1, expected_hash))
  end

  defp provided_token_valid?(conn, expected_token) do
    conn
    |> provided_tokens()
    |> Enum.any?(&secure_equal?(&1, expected_token))
  end

  defp basic_management_token_allowed?(conn) do
    case configured_management_token_hash() do
      hash when is_binary(hash) and hash != "" ->
        conn
        |> basic_passwords()
        |> Enum.any?(&ManagementToken.verify_token(&1, hash))

      _other ->
        case SesameDvr.management_token() do
          nil -> false
          "" -> false
          token -> basic_password_valid?(conn, token)
        end
    end
  end

  defp basic_password_valid?(conn, expected_token) do
    conn
    |> basic_passwords()
    |> Enum.any?(&secure_equal?(&1, expected_token))
  end

  defp provided_tokens(conn) do
    bearer_tokens =
      conn
      |> get_req_header("authorization")
      |> Enum.flat_map(&bearer_token/1)

    header_tokens = get_req_header(conn, "x-management-token")

    bearer_tokens ++ header_tokens
  end

  defp basic_passwords(conn) do
    conn
    |> get_req_header("authorization")
    |> Enum.flat_map(&basic_credentials/1)
    |> Enum.map(fn {_username, password} -> password end)
  end

  defp basic_credentials("Basic " <> encoded), do: decode_basic_credentials(encoded)
  defp basic_credentials("basic " <> encoded), do: decode_basic_credentials(encoded)
  defp basic_credentials(_header), do: []

  defp decode_basic_credentials(encoded) do
    with {:ok, decoded} <- Base.decode64(String.trim(encoded)),
         [username, password] <- String.split(decoded, ":", parts: 2) do
      [{username, password}]
    else
      _other -> []
    end
  end

  defp bearer_token("Bearer " <> token), do: [String.trim(token)]
  defp bearer_token("bearer " <> token), do: [String.trim(token)]

  defp bearer_token(header) when is_binary(header) do
    token = String.trim(header)

    if token != "" and not String.contains?(token, " ") do
      [token]
    else
      []
    end
  end

  defp bearer_token(_header), do: []

  defp secure_equal?(left, right)
       when is_binary(left) and is_binary(right) and byte_size(left) == byte_size(right) do
    Plug.Crypto.secure_compare(left, right)
  end

  defp secure_equal?(_left, _right), do: false
end
