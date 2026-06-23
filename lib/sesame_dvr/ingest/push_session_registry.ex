defmodule SesameDvr.Ingest.PushSessionRegistry do
  @moduledoc false

  use GenServer

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.SourceFallback
  alias SesameDvr.Config.Store
  alias SesameDvr.EdgeAgents
  alias SesameDvr.LicenseGuard

  @default_stale_after_ms 60_000
  @cleanup_interval_ms 15_000
  @max_auth_failures 100

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, initial_state(), name: __MODULE__)
  end

  def authorize(stream_name, token, attrs \\ [])
      when is_binary(stream_name) and is_binary(token) and is_list(attrs) do
    call({:authorize, stream_name, token, attrs}, {:error, :push_session_registry_unavailable})
  end

  def trusted_connect(stream_name, attrs \\ []) when is_binary(stream_name) and is_list(attrs) do
    call({:trusted_connect, stream_name, attrs}, {:error, :push_session_registry_unavailable})
  end

  def trusted_heartbeat(stream_name, stats \\ %{})
      when is_binary(stream_name) and is_map(stats) do
    call({:trusted_heartbeat, stream_name, stats}, {:error, :push_session_registry_unavailable})
  end

  def trusted_finish(stream_name, reason \\ "disconnect") when is_binary(stream_name) do
    call({:trusted_finish, stream_name, reason}, {:error, :push_session_registry_unavailable})
  end

  def heartbeat(session_id, stats \\ %{}) when is_binary(session_id) and is_map(stats) do
    call({:heartbeat, session_id, stats}, {:error, :push_session_registry_unavailable})
  end

  def finish(session_id, reason \\ "disconnect") when is_binary(session_id) do
    call({:finish, session_id, reason}, {:error, :push_session_registry_unavailable})
  end

  def list do
    call(:list, [])
  end

  def snapshot do
    call(:snapshot, %{sessions: [], authFailures: []})
  end

  def auth_failures do
    call(:auth_failures, [])
  end

  def latest_auth_failure(stream_name) when is_binary(stream_name) do
    call({:latest_auth_failure, stream_name}, nil)
  end

  def stream_session(stream_name) when is_binary(stream_name) do
    call({:stream_session, stream_name}, nil)
  end

  def session(session_id) when is_binary(session_id) do
    call({:session, session_id}, nil)
  end

  def cleanup_stale do
    call(:cleanup_stale, %{closed: 0})
  end

  @impl true
  def init(state) do
    schedule_cleanup()
    {:ok, state}
  end

  @impl true
  def handle_call({:authorize, stream_name, token, attrs}, _from, state) do
    now_ms = System.monotonic_time(:millisecond)
    now = now_iso8601()
    state = cleanup_stale(state, now_ms, now)

    reply =
      with :ok <- LicenseGuard.require_any_feature(EdgeAgents.license_features()),
           {:ok, publish} <- EdgeAgents.verify_publish_token(stream_name, token, attrs),
           :ok <- ensure_no_active_publisher(state, publish.streamName),
           :ok <- require_stream_capacity(state) do
        session = new_session(publish, attrs, now_ms, now)
        state = put_session(state, session)
        {{:ok, public_session(session)}, state}
      else
        {:error, {:push_session_already_active, session}} ->
          {{:error, {:push_session_already_active, public_session(session)}}, state}

        {:error, reason} ->
          state = record_auth_failure(state, stream_name, reason, attrs, now)
          {{:error, reason}, state}
      end

    {result, state} = reply
    {:reply, result, state}
  end

  @impl true
  def handle_call({:trusted_connect, stream_name, attrs}, _from, state) do
    now_ms = System.monotonic_time(:millisecond)
    now = now_iso8601()
    state = cleanup_stale(state, now_ms, now)

    reply =
      with :ok <- LicenseGuard.require_any_feature(EdgeAgents.license_features()),
           {:ok, publish} <- trusted_publish(stream_name),
           :ok <- ensure_no_active_publisher(state, publish.streamName),
           :ok <- require_stream_capacity(state) do
        session = new_session(publish, Keyword.put(attrs, :transport, "srt"), now_ms, now)
        state = put_session(state, session)
        {{:ok, public_session(session)}, state}
      else
        {:error, {:push_session_already_active, session}} ->
          {{:error, {:push_session_already_active, public_session(session)}}, state}

        {:error, reason} ->
          state = record_auth_failure(state, stream_name, reason, attrs, now)
          {{:error, reason}, state}
      end

    {result, state} = reply
    {:reply, result, state}
  end

  @impl true
  def handle_call({:heartbeat, session_id, stats}, _from, state) do
    case Map.get(state.sessions, session_id) do
      %{status: "active"} = session ->
        now_ms = System.monotonic_time(:millisecond)
        now = now_iso8601()

        session =
          session
          |> Map.put(:lastSeenAt, now)
          |> Map.put(:lastSeenAtMs, now_ms)
          |> merge_stats(stats)

        state = put_session(state, session)
        {:reply, {:ok, public_session(session)}, state}

      %{status: status} ->
        {:reply, {:error, {:push_session_not_active, status}}, state}

      nil ->
        {:reply, {:error, :push_session_not_found}, state}
    end
  end

  @impl true
  def handle_call({:trusted_heartbeat, stream_name, stats}, _from, state) do
    case active_session_for_stream(state, stream_name) do
      %{sessionId: session_id} ->
        handle_call({:heartbeat, session_id, stats}, self(), state)

      nil ->
        {:reply, {:error, :push_session_not_found}, state}
    end
  end

  @impl true
  def handle_call({:finish, session_id, reason}, _from, state) do
    case Map.get(state.sessions, session_id) do
      nil ->
        {:reply, {:error, :push_session_not_found}, state}

      session ->
        now = now_iso8601()
        session = close_session(session, reason, now)
        state = put_session(state, session)
        {:reply, {:ok, public_session(session)}, state}
    end
  end

  @impl true
  def handle_call({:trusted_finish, stream_name, reason}, _from, state) do
    case active_session_for_stream(state, stream_name) do
      %{sessionId: session_id} ->
        handle_call({:finish, session_id, reason}, self(), state)

      nil ->
        {:reply, {:error, :push_session_not_found}, state}
    end
  end

  @impl true
  def handle_call(:list, _from, state) do
    {:reply, public_sessions(state), state}
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    {:reply, %{sessions: public_sessions(state), authFailures: state.auth_failures}, state}
  end

  @impl true
  def handle_call(:auth_failures, _from, state) do
    {:reply, state.auth_failures, state}
  end

  @impl true
  def handle_call({:latest_auth_failure, stream_name}, _from, state) do
    failure = Enum.find(state.auth_failures, &(Map.get(&1, :streamName) == stream_name))
    {:reply, failure, state}
  end

  @impl true
  def handle_call({:stream_session, stream_name}, _from, state) do
    session =
      state.stream_index
      |> Map.get(stream_name)
      |> case do
        id when is_binary(id) -> Map.get(state.sessions, id)
        _other -> nil
      end
      |> public_session_or_nil()

    {:reply, session, state}
  end

  @impl true
  def handle_call({:session, session_id}, _from, state) do
    {:reply, public_session_or_nil(Map.get(state.sessions, session_id)), state}
  end

  @impl true
  def handle_call(:cleanup_stale, _from, state) do
    now_ms = System.monotonic_time(:millisecond)
    now = now_iso8601()
    {state, closed} = cleanup_stale_counted(state, now_ms, now)
    {:reply, %{closed: closed}, state}
  end

  @impl true
  def handle_info(:cleanup_stale, state) do
    now_ms = System.monotonic_time(:millisecond)
    now = now_iso8601()
    state = cleanup_stale(state, now_ms, now)
    schedule_cleanup()
    {:noreply, state}
  end

  defp initial_state do
    %{sessions: %{}, stream_index: %{}, auth_failures: []}
  end

  defp new_session(publish, attrs, now_ms, now) do
    session_id = "push-" <> Base.url_encode64(:crypto.strong_rand_bytes(12), padding: false)
    stale_after_ms = configured_stale_after_ms(attrs)

    %{
      sessionId: session_id,
      status: "active",
      transport: normalize_transport(attrs[:transport]),
      cameraName: publish.cameraName,
      streamName: publish.streamName,
      publisherKind: publish.publisherKind,
      agentId: Map.get(publish, :agentId),
      agentCameraId: Map.get(publish, :agentCameraId),
      publishTokenIssuedAt: Map.get(publish, :issuedAt),
      publishTokenExpiresAt: Map.get(publish, :expiresAt),
      staleAfterMs: stale_after_ms,
      startedAt: now,
      startedAtMs: now_ms,
      lastSeenAt: now,
      lastSeenAtMs: now_ms
    }
    |> maybe_put(:remoteAddress, normalize_string(attrs[:remote_addr]))
    |> maybe_put(:userAgent, normalize_string(attrs[:user_agent]))
  end

  defp trusted_publish(stream_name) do
    config = Store.get()

    config.cameras
    |> Enum.find_value(&trusted_publish_for_camera(&1, stream_name))
    |> case do
      {%Camera{} = camera, push} ->
        {:ok,
         %{
           cameraName: camera.name,
           streamName: push.stream_name,
           publisherKind: push.publisher_kind,
           agentId: Map.get(push, :agent_id),
           agentCameraId: Map.get(push, :agent_camera_id),
           issuedAt: nil,
           expiresAt: nil
         }}

      nil ->
        {:error, :push_stream_not_found}
    end
  rescue
    _error -> {:error, :push_stream_not_found}
  end

  defp trusted_publish_for_camera(
         %Camera{source_type: "push", push: %{stream_name: stream_name} = push} = camera,
         wanted_stream_name
       ),
       do: if(stream_name == wanted_stream_name, do: {camera, push}, else: nil)

  defp trusted_publish_for_camera(%Camera{fallback_sources: fallbacks} = camera, stream_name)
       when is_list(fallbacks) do
    Enum.find_value(fallbacks, fn
      %SourceFallback{source_type: "push", push: %{stream_name: ^stream_name} = push} ->
        {camera, push}

      _other ->
        nil
    end)
  end

  defp trusted_publish_for_camera(_camera, _stream_name), do: nil

  defp normalize_transport(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.downcase()
    |> case do
      "srt" -> "srt"
      _other -> "rtmp"
    end
  end

  defp normalize_transport(_value), do: "rtmp"

  defp ensure_no_active_publisher(state, stream_name) do
    case active_session_for_stream(state, stream_name) do
      nil -> :ok
      session -> {:error, {:push_session_already_active, session}}
    end
  end

  defp require_stream_capacity(state) do
    LicenseGuard.require_limit_available("maxStreams", active_stream_count(state))
  end

  defp active_stream_count(state) do
    active_push_session_count(state) + running_direct_stream_count()
  end

  defp active_push_session_count(state) do
    Enum.count(state.sessions, fn {_id, session} -> Map.get(session, :status) == "active" end)
  end

  defp running_direct_stream_count do
    config = Store.get()
    runtime_statuses = RuntimeState.runtime_statuses(config.cameras)

    Enum.count(config.cameras, fn
      %Camera{source_type: "push"} ->
        false

      %Camera{name: name} ->
        runtime_statuses
        |> Map.get(name, %{})
        |> Map.get(:running) == true
    end)
  rescue
    _error -> 0
  catch
    :exit, _reason -> 0
  end

  defp active_session_for_stream(state, stream_name) do
    state.stream_index
    |> Map.get(stream_name)
    |> case do
      id when is_binary(id) ->
        case Map.get(state.sessions, id) do
          %{status: "active"} = session -> session
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp put_session(state, session) do
    state =
      put_in(state.sessions[session.sessionId], session)

    case session.status do
      "active" ->
        put_in(state.stream_index[session.streamName], session.sessionId)

      _other ->
        update_in(state.stream_index, &Map.delete(&1, session.streamName))
    end
  end

  defp merge_stats(session, stats) do
    stats
    |> normalize_stats()
    |> Enum.reduce(session, fn {key, value}, acc -> maybe_put(acc, key, value) end)
  end

  defp normalize_stats(stats) do
    %{}
    |> maybe_put(
      :bytesReceived,
      non_negative_integer(stats["bytesReceived"] || stats[:bytesReceived])
    )
    |> maybe_put(
      :packetsReceived,
      non_negative_integer(stats["packetsReceived"] || stats[:packetsReceived])
    )
    |> maybe_put(
      :bytesPerSecond,
      non_negative_number(stats["bytesPerSecond"] || stats[:bytesPerSecond])
    )
    |> maybe_put(
      :packetsPerSecond,
      non_negative_number(stats["packetsPerSecond"] || stats[:packetsPerSecond])
    )
    |> maybe_put(:videoCodec, normalize_string(stats["videoCodec"] || stats[:videoCodec]))
    |> maybe_put(:audioCodec, normalize_string(stats["audioCodec"] || stats[:audioCodec]))
    |> maybe_put(
      :lastKeyframeAt,
      normalize_string(stats["lastKeyframeAt"] || stats[:lastKeyframeAt])
    )
    |> maybe_put(
      :lastSegmentAt,
      normalize_string(stats["lastSegmentAt"] || stats[:lastSegmentAt])
    )
    |> maybe_put(
      :restartReason,
      normalize_string(stats["restartReason"] || stats[:restartReason])
    )
  end

  defp record_auth_failure(state, stream_name, reason, attrs, now) do
    failure =
      %{
        timestamp: now,
        streamName: stream_name,
        reason: error_code(reason)
      }
      |> maybe_put(:publisherKind, normalize_string(attrs[:publisher_kind]))
      |> maybe_put(:remoteAddress, normalize_string(attrs[:remote_addr]))
      |> maybe_put(:userAgent, normalize_string(attrs[:user_agent]))

    %{state | auth_failures: Enum.take([failure | state.auth_failures], @max_auth_failures)}
  end

  defp cleanup_stale(state, now_ms, now) do
    {state, _closed} = cleanup_stale_counted(state, now_ms, now)
    state
  end

  defp cleanup_stale_counted(state, now_ms, now) do
    Enum.reduce(state.sessions, {state, 0}, fn {_id, session}, {acc, closed} ->
      if stale_session?(session, now_ms) do
        session = close_session(session, "stale", now)
        {put_session(acc, session), closed + 1}
      else
        {acc, closed}
      end
    end)
  end

  defp stale_session?(
         %{status: "active", lastSeenAtMs: last_seen, staleAfterMs: stale_after},
         now_ms
       )
       when is_integer(last_seen) and is_integer(stale_after) do
    now_ms - last_seen > stale_after
  end

  defp stale_session?(_session, _now_ms), do: false

  defp close_session(session, reason, now) do
    duration_ms =
      case Map.get(session, :startedAtMs) do
        started when is_integer(started) ->
          System.monotonic_time(:millisecond) - started

        _other ->
          nil
      end

    session
    |> Map.put(:status, "closed")
    |> Map.put(:closedAt, now)
    |> Map.put(:closeReason, normalize_string(reason) || "closed")
    |> maybe_put(:durationMs, duration_ms)
  end

  defp public_sessions(state) do
    state.sessions
    |> Map.values()
    |> Enum.map(&public_session/1)
    |> Enum.sort_by(&Map.get(&1, :startedAt, ""), :desc)
  end

  defp public_session_or_nil(nil), do: nil
  defp public_session_or_nil(session), do: public_session(session)

  defp public_session(session) do
    session
    |> Map.drop([:startedAtMs, :lastSeenAtMs])
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp configured_stale_after_ms(attrs) do
    stale_after_ms(
      attrs[:stale_after_ms] ||
        Application.get_env(:sesame_dvr, :push_ingest_session_stale_after_ms)
    )
  end

  defp stale_after_ms(nil), do: @default_stale_after_ms

  defp stale_after_ms(value) when is_integer(value) do
    value
    |> max(1_000)
    |> min(10 * 60_000)
  end

  defp stale_after_ms(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} -> stale_after_ms(int)
      _other -> @default_stale_after_ms
    end
  end

  defp stale_after_ms(_value), do: @default_stale_after_ms

  defp non_negative_integer(value) when is_integer(value) and value >= 0, do: value
  defp non_negative_integer(value) when is_float(value) and value >= 0, do: trunc(value)

  defp non_negative_integer(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} when int >= 0 -> int
      _other -> nil
    end
  end

  defp non_negative_integer(_value), do: nil

  defp non_negative_number(value) when is_integer(value) and value >= 0, do: value
  defp non_negative_number(value) when is_float(value) and value >= 0, do: value

  defp non_negative_number(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {float, ""} when float >= 0 -> float
      _other -> nil
    end
  end

  defp non_negative_number(_value), do: nil

  defp normalize_string(nil), do: nil

  defp normalize_string(value) when is_binary(value) do
    value
    |> String.trim()
    |> case do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_string(value), do: value |> to_string() |> normalize_string()

  defp error_code({:feature_disabled, feature}), do: "license_feature_disabled:#{feature}"
  defp error_code(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp error_code(reason), do: inspect(reason)

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, _key, ""), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp now_iso8601 do
    DateTime.utc_now()
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end

  defp schedule_cleanup do
    Process.send_after(self(), :cleanup_stale, @cleanup_interval_ms)
  end

  defp call(message, fallback) do
    case Process.whereis(__MODULE__) do
      pid when is_pid(pid) -> GenServer.call(pid, message)
      _other -> fallback
    end
  catch
    :exit, _reason -> fallback
  end
end
