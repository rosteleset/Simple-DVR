defmodule SesameDvr.Web.HLSSessionStore do
  @moduledoc false

  use Agent

  alias SesameDvr.Failover.StreamPolicy
  alias SesameDvr.Web.PlaybackClientIdentity

  @active_ttl_seconds 180
  @max_sessions 2_000
  @max_path_bytes 240

  def start_link(_opts) do
    Agent.start_link(fn -> %{} end, name: __MODULE__)
  end

  def track(conn, stream_name, request_type, path \\ nil)

  def track(%Plug.Conn{} = conn, stream_name, request_type, path)
      when is_binary(stream_name) and is_binary(request_type) do
    if StreamPolicy.count_playback?(stream_name) do
      now = System.system_time(:second)
      ip = PlaybackClientIdentity.client_ip(conn)
      user_agent = PlaybackClientIdentity.user_agent(conn)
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
    else
      :ok
    end
  end

  def track(_conn, _stream_name, _request_type, _path), do: :ok

  def known?(%Plug.Conn{} = conn, stream_name) when is_binary(stream_name) do
    now = System.system_time(:second)
    key = session_key(conn, stream_name)

    try do
      Agent.get_and_update(__MODULE__, fn sessions ->
        pruned = prune_sessions(sessions, now)
        {Map.has_key?(pruned, key), pruned}
      end)
    catch
      :exit, _reason -> false
    end
  end

  def known?(_conn, _stream_name), do: false

  def known_client?(%Plug.Conn{} = conn) do
    key = PlaybackClientIdentity.key(conn)
    MapSet.member?(client_keys(), key)
  end

  def known_client?(_conn), do: false

  def count do
    now = System.system_time(:second)

    try do
      Agent.get_and_update(__MODULE__, fn sessions ->
        pruned = prune_sessions(sessions, now)
        {map_size(pruned), pruned}
      end)
    catch
      :exit, _reason -> 0
    end
  end

  def client_keys do
    now = System.system_time(:second)

    try do
      Agent.get_and_update(__MODULE__, fn sessions ->
        pruned = prune_sessions(sessions, now)

        keys =
          pruned
          |> Map.values()
          |> Enum.map(&PlaybackClientIdentity.key_from_entry/1)
          |> Enum.reject(&is_nil/1)
          |> MapSet.new()

        {keys, pruned}
      end)
    catch
      :exit, _reason -> MapSet.new()
    end
  end

  def client_count, do: client_keys() |> MapSet.size()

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

  defp session_key(%Plug.Conn{} = conn, stream_name) do
    {PlaybackClientIdentity.client_ip(conn), stream_name, PlaybackClientIdentity.user_agent(conn)}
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
