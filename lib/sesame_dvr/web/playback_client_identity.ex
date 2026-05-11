defmodule SesameDvr.Web.PlaybackClientIdentity do
  @moduledoc false

  @max_user_agent_bytes 240

  def key(%Plug.Conn{} = conn) do
    {:client, client_ip(conn), user_agent(conn)}
  end

  def key_from_entry(%{ip: ip, userAgent: user_agent}) when is_binary(ip) and ip != "" do
    {:client, ip, user_agent}
  end

  def key_from_entry(%{"ip" => ip, "userAgent" => user_agent}) when is_binary(ip) and ip != "" do
    {:client, ip, user_agent}
  end

  def key_from_entry(_entry), do: nil

  def client_ip(%Plug.Conn{} = conn) do
    forwarded_ip(conn, "x-forwarded-for") ||
      forwarded_ip(conn, "x-real-ip") ||
      remote_ip(conn.remote_ip)
  end

  def user_agent(%Plug.Conn{} = conn) do
    conn
    |> Plug.Conn.get_req_header("user-agent")
    |> List.first()
    |> case do
      nil -> nil
      value -> truncate(value, @max_user_agent_bytes)
    end
  end

  defp forwarded_ip(conn, header) do
    conn
    |> Plug.Conn.get_req_header(header)
    |> Enum.flat_map(fn value ->
      value
      |> String.split(",")
      |> Enum.map(&String.trim/1)
    end)
    |> Enum.reject(&(&1 == ""))
    |> List.first()
  end

  defp remote_ip(ip) do
    ip
    |> :inet.ntoa()
    |> to_string()
  rescue
    _error -> "unknown"
  end

  defp truncate(nil, _max_bytes), do: nil

  defp truncate(value, max_bytes) when is_binary(value) and byte_size(value) <= max_bytes,
    do: value

  defp truncate(value, max_bytes) when is_binary(value) do
    value
    |> binary_part(0, max_bytes)
    |> String.replace(~r/[^\x00-\x7F]+$/, "")
  rescue
    _error -> String.slice(value, 0, max_bytes)
  end
end
