defmodule SesameDvr.Web.ManagementAuth do
  @moduledoc false

  import Plug.Conn
  require Logger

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
    require_authorized_management(
      conn,
      &flussonic_api_authorized?/1,
      &log_flussonic_auth_failure/1
    )
  end

  def call(conn, _opts), do: conn

  defp require_authorized_management(
         conn,
         auth_check \\ &authorized?/1,
         auth_failure \\ fn _conn -> :ok end
       ) do
    cond do
      not remote_allowed?(conn) ->
        conn
        |> ControllerHelpers.send_json(403, %{error: "management_api_local_only"})
        |> halt()

      not auth_check.(conn) ->
        auth_failure.(conn)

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
         basic_management_token_allowed?(conn) or
         bearer_base64_management_token_allowed?(conn))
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

  defp bearer_base64_management_token_allowed?(conn) do
    conn
    |> explicit_bearer_tokens()
    |> Enum.flat_map(&bearer_base64_token_candidates/1)
    |> Enum.any?(&token_matches_management_token?/1)
  end

  defp log_flussonic_auth_failure(conn) do
    Logger.warning(fn ->
      [
        "flussonic_api_auth_failed ",
        inspect(
          %{
            method: conn.method,
            path: conn.request_path,
            remote_ip: ip_to_string(conn.remote_ip),
            forwarded_for: joined_req_header(conn, "x-forwarded-for"),
            real_ip: joined_req_header(conn, "x-real-ip"),
            user_agent: joined_req_header(conn, "user-agent"),
            auth: auth_diagnostics(conn),
            x_management_token: token_header_diagnostics(conn, "x-management-token")
          },
          limit: :infinity
        )
      ]
    end)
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

  defp auth_diagnostics(conn) do
    conn
    |> get_req_header("authorization")
    |> Enum.map(&authorization_header_diagnostic/1)
  end

  defp authorization_header_diagnostic("Basic " <> encoded), do: basic_diagnostic(encoded)
  defp authorization_header_diagnostic("basic " <> encoded), do: basic_diagnostic(encoded)

  defp authorization_header_diagnostic("Bearer " <> token), do: bearer_diagnostic(token)
  defp authorization_header_diagnostic("bearer " <> token), do: bearer_diagnostic(token)

  defp authorization_header_diagnostic(header) when is_binary(header) do
    trimmed = String.trim(header)

    %{
      scheme: :raw_or_unknown,
      token_len: byte_size(trimmed),
      outer_whitespace: trimmed != header,
      token_matches_management_token: token_matches_management_token?(trimmed)
    }
  end

  defp basic_diagnostic(encoded) do
    trimmed = String.trim(encoded)

    with {:ok, decoded} <- Base.decode64(trimmed),
         [username, password] <- String.split(decoded, ":", parts: 2) do
      %{
        scheme: :basic,
        decoded: true,
        username_len: byte_size(username),
        username_equals_admin: username == "admin",
        username_outer_whitespace: username != String.trim(username),
        username_matches_management_token: token_matches_management_token?(username),
        password_len: byte_size(password),
        password_present: password != "",
        password_outer_whitespace: password != String.trim(password),
        password_matches_management_token: token_matches_management_token?(password)
      }
    else
      _other ->
        %{
          scheme: :basic,
          decoded: false,
          encoded_len: byte_size(trimmed),
          encoded_outer_whitespace: trimmed != encoded
        }
    end
  end

  defp bearer_diagnostic(token) do
    trimmed = String.trim(token)

    %{
      scheme: :bearer,
      token_len: byte_size(trimmed),
      outer_whitespace: trimmed != token,
      token_matches_management_token: token_matches_management_token?(trimmed)
    }
    |> Map.merge(bearer_base64_diagnostic(trimmed))
  end

  defp token_header_diagnostics(conn, header) do
    conn
    |> get_req_header(header)
    |> Enum.map(fn token ->
      trimmed = String.trim(token)

      %{
        token_len: byte_size(trimmed),
        outer_whitespace: trimmed != token,
        token_matches_management_token: token_matches_management_token?(trimmed)
      }
    end)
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

  defp explicit_bearer_tokens(conn) do
    conn
    |> get_req_header("authorization")
    |> Enum.flat_map(fn
      "Bearer " <> token -> [String.trim(token)]
      "bearer " <> token -> [String.trim(token)]
      _header -> []
    end)
    |> Enum.reject(&(&1 == ""))
  end

  defp bearer_base64_token_candidates(token) when is_binary(token) do
    case Base.decode64(String.trim(token)) do
      {:ok, decoded} ->
        case String.split(decoded, ":", parts: 2) do
          [_username, password] -> [password]
          [_token] -> [decoded]
        end

      :error ->
        []
    end
  end

  defp bearer_base64_token_candidates(_token), do: []

  defp bearer_base64_diagnostic(token) when is_binary(token) do
    case Base.decode64(token) do
      {:ok, decoded} ->
        case String.split(decoded, ":", parts: 2) do
          [username, password] ->
            %{
              base64_decoded: true,
              decoded_basic: true,
              decoded_username_len: byte_size(username),
              decoded_username_equals_admin: username == "admin",
              decoded_password_len: byte_size(password),
              decoded_password_matches_management_token: token_matches_management_token?(password)
            }

          [_token] ->
            %{
              base64_decoded: true,
              decoded_basic: false,
              decoded_token_len: byte_size(decoded),
              decoded_token_matches_management_token: token_matches_management_token?(decoded)
            }
        end

      :error ->
        %{base64_decoded: false}
    end
  end

  defp bearer_base64_diagnostic(_token), do: %{base64_decoded: false}

  defp token_matches_management_token?(token) when is_binary(token) and token != "" do
    case configured_management_token_hash() do
      hash when is_binary(hash) and hash != "" ->
        ManagementToken.verify_token(token, hash)

      _other ->
        case SesameDvr.management_token() do
          expected when is_binary(expected) and expected != "" -> secure_equal?(token, expected)
          _other -> false
        end
    end
  end

  defp token_matches_management_token?(_token), do: false

  defp joined_req_header(conn, header) do
    conn
    |> get_req_header(header)
    |> Enum.join(",")
  end

  defp ip_to_string(ip) do
    ip
    |> :inet.ntoa()
    |> to_string()
  rescue
    _error -> inspect(ip)
  end

  defp secure_equal?(left, right)
       when is_binary(left) and is_binary(right) and byte_size(left) == byte_size(right) do
    Plug.Crypto.secure_compare(left, right)
  end

  defp secure_equal?(_left, _right), do: false
end
