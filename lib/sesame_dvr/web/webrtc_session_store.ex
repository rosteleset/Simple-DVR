defmodule SesameDvr.Web.WebRTCSessionStore do
  @moduledoc false

  use Agent

  @max_user_agent_bytes 240
  @max_path_bytes 240

  def start_link(_opts) do
    Agent.start_link(fn -> %{} end, name: __MODULE__)
  end

  def track(%Plug.Conn{} = conn, stream_name, session_id)
      when is_binary(stream_name) and is_binary(session_id) do
    now = System.system_time(:second)

    entry = %{
      protocol: "webrtc",
      id: session_id,
      stream: stream_name,
      ip: client_ip(conn),
      userAgent: user_agent(conn),
      firstSeenUnix: now,
      lastSeenUnix: now,
      lastPath: truncate(request_path(conn), @max_path_bytes)
    }

    try do
      Agent.update(__MODULE__, &Map.put(&1, session_id, entry))
    catch
      :exit, _reason -> :ok
    end
  end

  def track(_conn, _stream_name, _session_id), do: :ok

  def remove(session_id) when is_binary(session_id) do
    try do
      Agent.update(__MODULE__, &Map.delete(&1, session_id))
    catch
      :exit, _reason -> :ok
    end
  end

  def remove(_session_id), do: :ok

  def list(native_sessions) when is_list(native_sessions) do
    try do
      Agent.get_and_update(__MODULE__, fn sessions ->
        active_ids = native_sessions |> Enum.map(& &1.id) |> MapSet.new()
        pruned = Map.take(sessions, MapSet.to_list(active_ids))
        rows = Enum.map(native_sessions, &public_entry(&1, Map.get(pruned, &1.id)))
        {rows, pruned}
      end)
    catch
      :exit, _reason -> Enum.map(native_sessions, &public_entry(&1, nil))
    end
  end

  def list(_native_sessions), do: []

  def clear do
    try do
      Agent.update(__MODULE__, fn _sessions -> %{} end)
    catch
      :exit, _reason -> :ok
    end
  end

  defp public_entry(native_session, tracked) do
    %{
      protocol: "webrtc",
      id: native_session.id,
      stream: native_session.stream,
      ip: tracked && tracked.ip,
      userAgent: tracked && tracked.userAgent,
      firstSeenUnix: tracked && tracked.firstSeenUnix,
      lastSeenUnix: tracked && tracked.lastSeenUnix,
      createdUnixMs: native_session.createdUnixMs,
      ageMs: native_session.ageMs,
      ageSeconds: div(native_session.ageMs, 1000),
      closed: native_session.closed,
      samplePlanKey: native_session.samplePlanKey,
      samplePlanAnchorBacked: native_session.samplePlanAnchorBacked,
      lastPath: tracked && tracked.lastPath
    }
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
