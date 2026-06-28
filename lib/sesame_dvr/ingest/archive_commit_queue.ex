defmodule SesameDvr.Ingest.ArchiveCommitQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Store
  alias SesameDvr.Debug.TraceRegistry
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.FallbackJournal
  alias SesameDvr.Ingest.ArchiveTargetBroker
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Ingest.SegmentCommit

  @default_config_cache_ttl_ms 1_000
  @default_shard_count 16
  @shard_count_env :archive_commit_queue_shards
  @heap_shrink_threshold_bytes 8 * 1024 * 1024
  @heap_shrink_interval_ms 60_000
  @heap_shrink_check_interval 512

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  def pid do
    Process.whereis(__MODULE__)
  end

  def pid(camera_name) when is_binary(camera_name) do
    camera_name
    |> shard_index(shard_count())
    |> shard_name()
    |> Process.whereis()
    |> case do
      pid when is_pid(pid) -> pid
      nil -> pid()
    end
  end

  def pid(_camera_name), do: pid()

  def enqueue(
        {:sesame_dvr_archive_segment_committed, camera_name, _volume_id, _segment_path, _relative,
         _hour_key, _unix_ms, _duration} = event
      ) do
    case pid(camera_name) do
      nil ->
        commit_once(event)

      pid ->
        send(pid, event)
        :ok
    end
  end

  def enqueue(
        {:sesame_dvr_archive_segment_committed, camera_name, _volume_id, _segment_path, _relative,
         _hour_key, _unix_ms, _duration, _metadata} = event
      ) do
    case pid(camera_name) do
      nil ->
        commit_once(event)

      pid ->
        send(pid, event)
        :ok
    end
  end

  def enqueue(_event), do: :ok

  def stats(timeout \\ 5_000) do
    case running_shards() do
      [] ->
        %{running: false, pending: 0}

      shards ->
        shards
        |> call_shards(:stats, timeout, &shard_stats_fallback/2)
        |> aggregate_stats()
    end
  end

  @impl true
  def init(opts) do
    shard_index = option_int(opts, :shard_index, 0, 0)
    Process.flag(:trap_exit, shard_index == 0)

    {:ok, initial_state(opts)}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    pending =
      self()
      |> Process.info(:message_queue_len)
      |> case do
        {:message_queue_len, value} when is_integer(value) -> value
        _other -> 0
      end

    {:reply,
     %{
       shardIndex: state.shard_index,
       shardCount: state.shard_count,
       running: true,
       pending: pending,
       processed: state.processed,
       failures: state.failures,
       memoryBytes: process_info_value(self(), :memory, 0),
       mailboxPending: pending
     }, state}
  end

  @impl true
  def handle_info(
        {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative,
         hour_key, unix_ms, _duration} = event,
        state
      )
      when is_binary(camera_name) and is_binary(volume_id) and is_binary(segment_path) and
             is_binary(relative) and is_binary(hour_key) and is_integer(unix_ms) do
    noreply_after_commit(process_commit(event, state))
  end

  def handle_info(
        {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative,
         hour_key, unix_ms, _duration, _metadata} = event,
        state
      )
      when is_binary(camera_name) and is_binary(volume_id) and is_binary(segment_path) and
             is_binary(relative) and is_binary(hour_key) and is_integer(unix_ms) do
    noreply_after_commit(process_commit(event, state))
  end

  def handle_info(:shrink_heap, state) do
    state =
      state
      |> Map.put(:heap_shrink_timer_ref, nil)
      |> force_shrink_heap()

    {:noreply, state, :hibernate}
  end

  def handle_info({:EXIT, pid, reason}, state) when is_pid(pid) do
    {:noreply, maybe_restart_auxiliary_shard(state, pid, reason)}
  end

  def handle_info(message, state) do
    Logger.debug("Archive commit queue ignored unexpected message: #{inspect(message)}")
    {:noreply, state}
  end

  defp commit_once(event) do
    _state = process_commit(event, initial_state(start_auxiliary_shards: false))
    :ok
  end

  defp process_commit(
         {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative,
          hour_key, unix_ms, duration},
         state
       ) do
    process_commit(
      {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative,
       hour_key, unix_ms, duration, %{}},
      state
    )
  end

  defp process_commit(
         {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative,
          hour_key, unix_ms, duration, metadata},
         state
       ) do
    trace_archive_commit_received(
      camera_name,
      volume_id,
      segment_path,
      relative,
      hour_key,
      unix_ms,
      duration,
      state.shard_index
    )

    {context, state} = config_context(state)

    DiskFlowMetrics.record_archive_segment_commit(camera_name, segment_path, metadata, unix_ms)

    case segment_commit_from_event(
           context,
           state.live_buffer_segments,
           camera_name,
           volume_id,
           segment_path,
           relative,
           hour_key,
           unix_ms,
           duration,
           metadata
         ) do
      {:ok, %SegmentCommit{live_buffer_segments: live_buffer_segments}} ->
        trace_archive_commit_registered(segment_path, camera_name, volume_id, hour_key, relative)

        state
        |> Map.put(:live_buffer_segments, live_buffer_segments)
        |> Map.update!(:processed, &(&1 + 1))

      {:error, reason} ->
        Logger.warning(
          "Archive commit queue failed to register committed segment camera=#{camera_name} path=#{segment_path} reason=#{inspect(reason)}"
        )

        trace_archive_commit_failed(segment_path, camera_name, volume_id, hour_key, reason)

        Map.update!(state, :failures, &(&1 + 1))
    end
  end

  defp segment_trace_object(
         camera_name,
         volume_id,
         segment_path,
         relative,
         hour_key,
         unix_ms,
         duration
       ) do
    %{
      path: segment_path,
      segmentPath: segment_path,
      camera: camera_name,
      volumeId: volume_id,
      relative: relative,
      hourKey: hour_key,
      unixMs: unix_ms,
      duration: duration
    }
  end

  @doc false
  def cache_drop_required?(metadata), do: SegmentCommit.cache_drop_required?(metadata)

  defp segment_commit_from_event(
         context,
         live_buffer_segments,
         camera_name,
         volume_id,
         segment_path,
         relative,
         hour_key,
         unix_ms,
         duration,
         metadata
       ) do
    with {:ok, camera} <- fetch_camera(context, camera_name),
         {:ok, volume} <- fetch_volume(context, volume_id) do
      target = %{
        layout: segment_layout(metadata),
        volume_id: volume_id,
        volume: volume,
        camera: camera_name,
        unix_ms: unix_ms,
        relative: relative,
        hour_key: hour_key,
        hour_path: Path.dirname(segment_path),
        segment_path: segment_path
      }

      context
      |> SegmentCommit.from_context(live_buffer_segments)
      |> SegmentCommit.register(camera, target, metadata, unix_ms, duration)
    end
  end

  defp fetch_camera(%{cameras_by_name: cameras_by_name}, camera_name) do
    case Map.fetch(cameras_by_name, camera_name) do
      {:ok, camera} -> {:ok, camera}
      :error -> {:error, :camera_not_found}
    end
  end

  defp fetch_volume(%{volumes_by_id: volumes_by_id, config: config}, volume_id) do
    case Map.get(volumes_by_id, volume_id) || LiveBuffer.volume(config, volume_id) do
      nil -> {:error, :volume_not_found}
      volume -> {:ok, volume}
    end
  end

  defp segment_layout(%{} = metadata) do
    case Map.get(metadata, :layout, Map.get(metadata, "layout", :archive_fmp4)) do
      :hls_passthrough -> :hls_passthrough
      "hls_passthrough" -> :hls_passthrough
      :mixed -> :mixed
      "mixed" -> :mixed
      _other -> :archive_fmp4
    end
  end

  defp segment_layout(_metadata), do: :archive_fmp4

  defp initial_state(opts) do
    shard_index = option_int(opts, :shard_index, 0, 0)
    shard_count = option_int(opts, :shard_count, shard_count(), 1)

    %{
      shard_index: shard_index,
      shard_count: shard_count,
      auxiliary_shards: maybe_start_auxiliary_shards(opts, shard_index, shard_count),
      config_cache: nil,
      config_cache_ttl_ms:
        opts
        |> Keyword.get(:config_cache_ttl_ms, @default_config_cache_ttl_ms)
        |> normalize_int(@default_config_cache_ttl_ms, 0),
      processed: 0,
      failures: 0,
      # archiveEnabled=false keeps only an in-memory live ring. We intentionally
      # do not scan segment directories on restart to rebuild live playlists.
      live_buffer_segments: %{},
      last_heap_shrink_ms: nil,
      heap_shrink_timer_ref: nil,
      heap_shrink_check_count: @heap_shrink_check_interval - 1
    }
  end

  defp running_shards do
    0..(shard_count() - 1)
    |> Enum.map(fn index -> {index, Process.whereis(shard_name(index))} end)
    |> Enum.filter(fn {_index, pid} -> is_pid(pid) end)
  end

  defp call_shards(shards, message, timeout, fallback_fun) do
    task_timeout = normalize_int(timeout, 5_000, 1) + 100

    shards
    |> Task.async_stream(
      fn {index, shard_pid} ->
        safe_call(shard_pid, message, timeout, fallback_fun.(index, shard_pid))
      end,
      max_concurrency: max(length(shards), 1),
      timeout: task_timeout,
      on_timeout: :kill_task,
      ordered: false
    )
    |> Enum.map(fn
      {:ok, result} -> result
      {:exit, _reason} -> {:error, :timeout}
    end)
  end

  defp aggregate_stats(shard_stats) do
    stats = Enum.map(shard_stats, &normalize_shard_stats/1)

    aggregate = %{
      pending: sum_stats(stats, :pending),
      running: Enum.any?(stats, &Map.get(&1, :running, false)),
      processed: sum_stats(stats, :processed),
      failures: sum_stats(stats, :failures),
      memoryBytes: sum_stats(stats, :memoryBytes),
      mailboxPending: sum_stats(stats, :mailboxPending),
      shardCount: length(stats),
      shards: stats
    }

    case Enum.find(stats, &Map.has_key?(&1, :error)) do
      nil -> aggregate
      error_stats -> Map.put(aggregate, :error, Map.get(error_stats, :error))
    end
  end

  defp normalize_shard_stats(%{} = stats), do: stats
  defp normalize_shard_stats(_other), do: %{pending: 0, running: false, error: :bad_stats}

  defp sum_stats(stats, key) do
    Enum.reduce(stats, 0, fn stat, acc ->
      acc + int_stat(stat, key)
    end)
  end

  defp int_stat(stat, key) when is_map(stat) do
    case Map.get(stat, key, 0) do
      value when is_integer(value) -> value
      _other -> 0
    end
  end

  defp int_stat(_stat, _key), do: 0

  defp safe_call(pid, message, timeout, fallback) when is_pid(pid) do
    GenServer.call(pid, message, timeout)
  catch
    :exit, reason ->
      log_shard_call_fallback(message, timeout, reason)
      fallback
  end

  defp safe_call(_pid, message, timeout, fallback) do
    log_shard_call_fallback(message, timeout, :missing_pid)
    fallback
  end

  defp log_shard_call_fallback(message, timeout, reason) do
    FallbackJournal.record(
      :archive_commit_queue_call_fallback,
      "Archive commit queue shard call fallback",
      %{
        reason: inspect(reason),
        message: inspect(message),
        timeoutMs: timeout,
        component: "archive_commit_queue"
      },
      key: {__MODULE__, :shard_call_fallback, message}
    )
  end

  defp shard_stats_fallback(index, pid) do
    %{
      shardIndex: index,
      pending: 0,
      running: is_pid(pid) and Process.alive?(pid),
      error: :timeout,
      mailboxPending: process_info_value(pid, :message_queue_len, 0),
      memoryBytes: process_info_value(pid, :memory, 0)
    }
  end

  defp process_info_value(pid, key, default) when is_pid(pid) do
    case Process.info(pid, key) do
      {^key, value} -> value
      _other -> default
    end
  end

  defp process_info_value(_pid, _key, default), do: default

  defp maybe_start_auxiliary_shards(opts, 0, shard_count) when shard_count > 1 do
    if Keyword.get(opts, :start_auxiliary_shards, true) do
      1..(shard_count - 1)
      |> Enum.reduce(%{}, fn index, acc ->
        case start_auxiliary_shard(index, shard_count, opts) do
          {:ok, pid} ->
            Map.put(acc, index, pid)

          {:error, reason} ->
            Logger.warning(
              "Archive commit queue failed to start shard=#{index} reason=#{inspect(reason)}"
            )

            acc
        end
      end)
    else
      %{}
    end
  end

  defp maybe_start_auxiliary_shards(_opts, _shard_index, _shard_count), do: %{}

  defp start_auxiliary_shard(index, shard_count, opts) do
    shard_opts =
      opts
      |> Keyword.put(:name, shard_name(index))
      |> Keyword.put(:shard_index, index)
      |> Keyword.put(:shard_count, shard_count)
      |> Keyword.put(:start_auxiliary_shards, false)

    case GenServer.start_link(__MODULE__, shard_opts, name: shard_name(index)) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
      {:error, _reason} = error -> error
    end
  end

  defp maybe_restart_auxiliary_shard(%{auxiliary_shards: shards} = state, pid, reason) do
    case Enum.find(shards, fn {_index, shard_pid} -> shard_pid == pid end) do
      {index, _pid} ->
        if reason not in [:normal, :shutdown] do
          Logger.warning(
            "Archive commit queue shard exited shard=#{index} reason=#{inspect(reason)}, restarting"
          )
        end

        case start_auxiliary_shard(index, state.shard_count, []) do
          {:ok, new_pid} ->
            put_in(state.auxiliary_shards[index], new_pid)

          {:error, start_reason} ->
            Logger.warning(
              "Archive commit queue failed to restart shard=#{index} reason=#{inspect(start_reason)}"
            )

            update_in(state.auxiliary_shards, &Map.delete(&1, index))
        end

      nil ->
        state
    end
  end

  defp noreply_after_commit(state) do
    {state, shrink?} = maybe_shrink_heap_after_commit(state)

    if shrink? do
      {:noreply, state, :hibernate}
    else
      {:noreply, state}
    end
  end

  defp maybe_shrink_heap_after_commit(state) do
    count = Map.get(state, :heap_shrink_check_count, 0) + 1

    if count >= @heap_shrink_check_interval do
      state
      |> Map.put(:heap_shrink_check_count, 0)
      |> maybe_shrink_heap()
    else
      {%{state | heap_shrink_check_count: count}, false}
    end
  end

  defp shard_count do
    :sesame_dvr
    |> Application.get_env(@shard_count_env, @default_shard_count)
    |> normalize_int(@default_shard_count, 1)
  end

  defp shard_index(camera_name, shard_count) when is_binary(camera_name) and shard_count > 1 do
    :erlang.phash2(camera_name, shard_count)
  end

  defp shard_index(_camera_name, _shard_count), do: 0

  defp shard_name(0), do: __MODULE__

  defp shard_name(index) when is_integer(index) and index > 0 do
    Module.concat(__MODULE__, "Shard#{index}")
  end

  defp option_int(opts, key, default, min) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default, min)
  end

  defp config_context(%{config_cache: %{cached_at_ms: cached_at_ms} = cache} = state)
       when is_integer(cached_at_ms) do
    now_ms = System.monotonic_time(:millisecond)

    if now_ms - cached_at_ms <= Map.fetch!(state, :config_cache_ttl_ms) do
      {cache, state}
    else
      refresh_config_context(state, now_ms)
    end
  end

  defp config_context(state),
    do: refresh_config_context(state, System.monotonic_time(:millisecond))

  defp refresh_config_context(state, now_ms) do
    cache =
      Store.get()
      |> ArchiveTargetBroker.build_config_context()
      |> Map.put(:cached_at_ms, now_ms)

    {cache, %{state | config_cache: cache}}
  end

  defp force_shrink_heap(state) do
    state = cancel_heap_shrink_timer(state)

    case Process.info(self(), :memory) do
      {:memory, bytes} when is_integer(bytes) and bytes >= @heap_shrink_threshold_bytes ->
        :erlang.garbage_collect(self())

        %{
          state
          | last_heap_shrink_ms: System.monotonic_time(:millisecond),
            heap_shrink_check_count: 0
        }

      _other ->
        state
    end
  end

  defp maybe_shrink_heap(state) do
    now_ms = System.monotonic_time(:millisecond)

    case Process.info(self(), :memory) do
      {:memory, bytes} when is_integer(bytes) and bytes >= @heap_shrink_threshold_bytes ->
        if heap_shrink_due?(state, now_ms) do
          :erlang.garbage_collect(self())

          {state
           |> cancel_heap_shrink_timer()
           |> Map.put(:last_heap_shrink_ms, now_ms)
           |> Map.put(:heap_shrink_check_count, 0), true}
        else
          {schedule_heap_shrink_timer(state, now_ms), false}
        end

      _other ->
        {cancel_heap_shrink_timer(state), false}
    end
  end

  defp schedule_heap_shrink_timer(%{heap_shrink_timer_ref: ref} = state, _now_ms)
       when is_reference(ref),
       do: state

  defp schedule_heap_shrink_timer(state, now_ms) do
    interval_ms = heap_shrink_interval_ms()

    delay_ms =
      case Map.get(state, :last_heap_shrink_ms) do
        last_ms when is_integer(last_ms) -> max(last_ms + interval_ms - now_ms, 1)
        _other -> interval_ms
      end

    %{state | heap_shrink_timer_ref: Process.send_after(self(), :shrink_heap, delay_ms)}
  end

  defp cancel_heap_shrink_timer(%{heap_shrink_timer_ref: ref} = state) when is_reference(ref) do
    _ = Process.cancel_timer(ref)
    %{state | heap_shrink_timer_ref: nil}
  end

  defp cancel_heap_shrink_timer(state), do: state

  defp heap_shrink_due?(%{last_heap_shrink_ms: nil}, _now_ms), do: true

  defp heap_shrink_due?(%{last_heap_shrink_ms: last_ms}, now_ms)
       when is_integer(last_ms) do
    now_ms - last_ms >= heap_shrink_interval_ms()
  end

  defp heap_shrink_due?(_state, _now_ms), do: true

  defp heap_shrink_interval_ms do
    :sesame_dvr
    |> Application.get_env(
      :archive_commit_queue_heap_shrink_interval_ms,
      @heap_shrink_interval_ms
    )
    |> normalize_int(@heap_shrink_interval_ms, 1)
  end

  defp trace_archive_commit_received(
         camera_name,
         volume_id,
         segment_path,
         relative,
         hour_key,
         unix_ms,
         duration,
         shard_index
       ) do
    if TraceRegistry.enabled?() do
      TraceRegistry.capture_or_event(
        :segment,
        segment_trace_object(
          camera_name,
          volume_id,
          segment_path,
          relative,
          hour_key,
          unix_ms,
          duration
        ),
        :archive_commit_received,
        %{shardIndex: shard_index}
      )
    end

    :ok
  end

  defp trace_archive_commit_registered(segment_path, camera_name, volume_id, hour_key, relative) do
    if TraceRegistry.enabled?() do
      TraceRegistry.event_for_path(segment_path, :archive_commit_registered, %{
        camera: camera_name,
        volumeId: volume_id,
        hourKey: hour_key,
        relative: relative
      })
    end

    :ok
  end

  defp trace_archive_commit_failed(segment_path, camera_name, volume_id, hour_key, reason) do
    if TraceRegistry.enabled?() do
      TraceRegistry.event_for_path(segment_path, :archive_commit_failed, %{
        camera: camera_name,
        volumeId: volume_id,
        hourKey: hour_key,
        reason: inspect(reason)
      })
    end

    :ok
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)
  defp normalize_int(_value, default, _min), do: default
end
