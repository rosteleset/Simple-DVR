defmodule SesameDvr.Web.HLSLiveRewriteStore do
  @moduledoc false

  use Agent

  @ttl_ms 180_000
  @max_sessions 512
  @session_pattern ~r/\A[A-Za-z0-9_-]{8,64}\z/

  def start_link(_opts) do
    Agent.start_link(fn -> %{} end, name: __MODULE__)
  end

  def resolve(camera_name, session_id, base_time_us, fragment_sequence)
      when is_binary(camera_name) and is_binary(session_id) and is_integer(base_time_us) and
             base_time_us >= 0 and is_integer(fragment_sequence) and fragment_sequence >= 0 do
    if Regex.match?(@session_pattern, session_id) do
      do_resolve({camera_name, session_id}, base_time_us, fragment_sequence)
    else
      {base_time_us, fragment_sequence}
    end
  end

  def resolve(_camera_name, _session_id, base_time_us, fragment_sequence),
    do: {base_time_us, fragment_sequence}

  def clear do
    try do
      Agent.update(__MODULE__, fn _sessions -> %{} end)
    catch
      :exit, _reason -> :ok
    end
  end

  defp do_resolve(key, base_time_us, fragment_sequence) do
    now_ms = System.monotonic_time(:millisecond)

    try do
      Agent.get_and_update(__MODULE__, fn sessions ->
        sessions = prune_sessions(sessions, now_ms)

        {origin, sessions} =
          case Map.get(sessions, key) do
            %{base_time_us: _origin_base_time_us, fragment_sequence: _origin_fragment_sequence} =
                session ->
              {session, Map.put(sessions, key, Map.put(session, :updated_at_ms, now_ms))}

            _other ->
              origin = %{
                base_time_us: base_time_us,
                fragment_sequence: fragment_sequence,
                updated_at_ms: now_ms
              }

              {origin, Map.put(sessions, key, origin)}
          end

        rewritten = {
          max(base_time_us - origin.base_time_us, 0),
          max(fragment_sequence - origin.fragment_sequence, 0)
        }

        {rewritten, limit_sessions(sessions)}
      end)
    catch
      :exit, _reason -> {base_time_us, fragment_sequence}
    end
  end

  defp prune_sessions(sessions, now_ms) do
    sessions
    |> Enum.reject(fn {_key, session} ->
      now_ms - Map.get(session, :updated_at_ms, 0) > @ttl_ms
    end)
    |> Map.new()
  end

  defp limit_sessions(sessions) when map_size(sessions) <= @max_sessions, do: sessions

  defp limit_sessions(sessions) do
    sessions
    |> Enum.sort_by(fn {_key, session} -> Map.get(session, :updated_at_ms, 0) end, :desc)
    |> Enum.take(@max_sessions)
    |> Map.new()
  end
end
