defmodule SesameDvr.Failover.Auth do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Web.ManagementToken

  def authorize(%Plug.Conn{} = conn) do
    cond do
      explicit_token_allowed?(conn) ->
        :ok

      no_management_token_configured?() and local_request?(conn) ->
        :ok

      true ->
        :error
    end
  end

  defp explicit_token_allowed?(conn) do
    case configured_management_token_hash() do
      hash when is_binary(hash) and hash != "" ->
        conn
        |> provided_tokens()
        |> Enum.any?(&ManagementToken.verify_token(&1, hash))

      _other ->
        case SesameDvr.management_token() do
          token when is_binary(token) and token != "" ->
            conn
            |> provided_tokens()
            |> Enum.any?(&secure_equal?(&1, token))

          _other ->
            false
        end
    end
  end

  defp no_management_token_configured? do
    case {configured_management_token_hash(), SesameDvr.management_token()} do
      {hash, _token} when is_binary(hash) and hash != "" -> false
      {_hash, token} when is_binary(token) and token != "" -> false
      _other -> true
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

  defp provided_tokens(conn) do
    conn = fetch_query_params(conn)

    bearer_tokens =
      conn
      |> get_req_header("authorization")
      |> Enum.flat_map(&bearer_token/1)

    header_tokens = get_req_header(conn, "x-management-token")

    query_tokens =
      ["token", "auth", "access_token", "management_token"]
      |> Enum.flat_map(fn key ->
        case Map.get(conn.params, key) do
          value when is_binary(value) and value != "" -> [value]
          _other -> []
        end
      end)

    bearer_tokens ++ header_tokens ++ query_tokens
  end

  defp bearer_token("Bearer " <> token), do: [String.trim(token)]
  defp bearer_token("bearer " <> token), do: [String.trim(token)]
  defp bearer_token(_header), do: []

  defp local_request?(conn) do
    local_ip?(conn.remote_ip) and forwarded_ips_local?(conn)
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

  defp secure_equal?(left, right)
       when is_binary(left) and is_binary(right) and byte_size(left) == byte_size(right) do
    Plug.Crypto.secure_compare(left, right)
  end

  defp secure_equal?(_left, _right), do: false
end
