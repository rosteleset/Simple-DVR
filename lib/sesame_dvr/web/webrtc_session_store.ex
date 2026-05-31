defmodule SesameDvr.Web.WebRTCSessionStore do
  @moduledoc false

  use Agent

  alias SesameDvr.Failover.StreamPolicy
  alias SesameDvr.Web.PlaybackClientIdentity

  @max_path_bytes 240

  def start_link(_opts) do
    Agent.start_link(fn -> %{} end, name: __MODULE__)
  end

  def track(%Plug.Conn{} = conn, stream_name, session_id)
      when is_binary(stream_name) and is_binary(session_id) do
    if StreamPolicy.count_playback?(stream_name) do
      now = System.system_time(:second)

      entry = %{
        protocol: "webrtc",
        id: session_id,
        stream: stream_name,
        ip: PlaybackClientIdentity.client_ip(conn),
        userAgent: PlaybackClientIdentity.user_agent(conn),
        firstSeenUnix: now,
        lastSeenUnix: now,
        lastPath: truncate(request_path(conn), @max_path_bytes)
      }

      try do
        Agent.update(__MODULE__, &Map.put(&1, session_id, entry))
      catch
        :exit, _reason -> :ok
      end
    else
      :ok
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
    native_sessions = reject_backup_sessions(native_sessions)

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

  def known_client?(%Plug.Conn{} = conn) do
    key = PlaybackClientIdentity.key(conn)

    try do
      Agent.get(__MODULE__, fn sessions ->
        sessions
        |> Map.values()
        |> Enum.map(&PlaybackClientIdentity.key_from_entry/1)
        |> Enum.any?(&(&1 == key))
      end)
    catch
      :exit, _reason -> false
    end
  end

  def known_client?(_conn), do: false

  def count(native_sessions) when is_list(native_sessions) do
    native_sessions
    |> list()
    |> Enum.count(&(Map.get(&1, :closed) != true))
  end

  def count(_native_sessions), do: 0

  def client_keys(native_sessions) when is_list(native_sessions) do
    native_sessions
    |> reject_backup_sessions()
    |> list()
    |> Enum.reject(&(Map.get(&1, :closed) == true))
    |> Enum.map(&public_client_key/1)
    |> MapSet.new()
  end

  def client_keys(_native_sessions), do: MapSet.new()

  def client_count(native_sessions), do: native_sessions |> client_keys() |> MapSet.size()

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

  defp public_client_key(%{id: id} = entry) do
    PlaybackClientIdentity.key_from_entry(entry) || {:webrtc_session, id}
  end

  defp reject_backup_sessions(native_sessions) when is_list(native_sessions) do
    Enum.reject(native_sessions, fn
      %{stream: stream_name} when is_binary(stream_name) ->
        not StreamPolicy.count_playback?(stream_name)

      %{"stream" => stream_name} when is_binary(stream_name) ->
        not StreamPolicy.count_playback?(stream_name)

      _session ->
        false
    end)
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
