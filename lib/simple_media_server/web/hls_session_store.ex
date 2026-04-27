defmodule SimpleMediaServer.Web.HLSSessionStore do
  @moduledoc false

  use Agent

  @active_ttl_seconds 180
  @max_sessions 2_000
  @max_user_agent_bytes 240
  @max_path_bytes 240

  def start_link(_opts) do
    Agent.start_link(fn -> %{} end, name: __MODULE__)
  end

  def track(conn, stream_name, request_type, path \\ nil)

  def track(%Plug.Conn{} = conn, stream_name, request_type, path)
      when is_binary(stream_name) and is_binary(request_type) do
    now = System.system_time(:second)
    ip = client_ip(conn)
    user_agent = user_agent(conn)
    key = {ip, stream_name, user_agent}
    path = truncate(path || request_path(conn), @max_path_bytes)

    entry = %{
      protocol: "hls",
      ip: ip,
      stream: stream_name,
      userAgent: user_agent,
      firstSeenUnix: now,
      lastSeenUnix: now,
      requests: 1,
      requestTypes: %{request_type => 1},
      lastRequestType: request_type,
      lastMethod: conn.method,
      lastPath: path
    }

    try do
      Agent.update(__MODULE__, fn sessions ->
        sessions
        |> prune_sessions(now)
        |> Map.update(key, entry, &update_entry(&1, request_type, conn.method, path, now))
        |> limit_sessions()
      end)
    catch
      :exit, _reason -> :ok
    end
  end

  def track(_conn, _stream_name, _request_type, _path), do: :ok

  def list do
    now = System.system_time(:second)

    try do
      Agent.get_and_update(__MODULE__, fn sessions ->
        pruned = prune_sessions(sessions, now)

        rows =
          pruned
          |> Map.values()
          |> Enum.sort_by(&{&1.stream, &1.ip, &1.userAgent})
          |> Enum.map(&public_entry(&1, now))

        {rows, pruned}
      end)
    catch
      :exit, _reason -> []
    end
  end

  def active_ttl_seconds, do: @active_ttl_seconds

  def clear do
    try do
      Agent.update(__MODULE__, fn _sessions -> %{} end)
    catch
      :exit, _reason -> :ok
    end
  end

  defp update_entry(entry, request_type, method, path, now) do
    request_types = Map.update(entry.requestTypes || %{}, request_type, 1, &(&1 + 1))

    %{
      entry
      | lastSeenUnix: now,
        requests: entry.requests + 1,
        requestTypes: request_types,
        lastRequestType: request_type,
        lastMethod: method,
        lastPath: path
    }
  end

  defp public_entry(entry, now) do
    entry
    |> Map.put(:ageSeconds, max(now - entry.lastSeenUnix, 0))
    |> Map.put(:types, entry.requestTypes |> Map.keys() |> Enum.sort())
  end

  defp prune_sessions(sessions, now) do
    cutoff = now - @active_ttl_seconds

    sessions
    |> Enum.reject(fn {_key, entry} -> entry.lastSeenUnix < cutoff end)
    |> Map.new()
  end

  defp limit_sessions(sessions) when map_size(sessions) <= @max_sessions, do: sessions

  defp limit_sessions(sessions) do
    sessions
    |> Enum.sort_by(fn {_key, entry} -> entry.lastSeenUnix end, :desc)
    |> Enum.take(@max_sessions)
    |> Map.new()
  end

  defp client_ip(conn) do
    forwarded_ip(conn, "x-forwarded-for") ||
      forwarded_ip(conn, "x-real-ip") ||
      remote_ip(conn.remote_ip)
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

  defp user_agent(conn) do
    conn
    |> Plug.Conn.get_req_header("user-agent")
    |> List.first()
    |> case do
      nil -> nil
      value -> truncate(value, @max_user_agent_bytes)
    end
  end

  defp request_path(conn) do
    query =
      case conn.query_string do
        "" -> ""
        query_string when is_binary(query_string) -> "?" <> query_string
        _other -> ""
      end

    truncate((conn.request_path || "") <> query, @max_path_bytes)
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
