defmodule SesameDvr.Storage.VolumeIndexMaterializer do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.VolumeIndex

  @idle_delay_ms 10_000
  @retry_delay_ms 5_000
  @slice_delay_ms 500
  @max_cameras_per_slice 100
  @stats_table __MODULE__.Stats
  @stats_key :latest

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def enqueue(_changes), do: :ok

  def flush(timeout_or_opts \\ 60_000)

  def flush(opts) when is_list(opts) do
    timeout = Keyword.get(opts, :timeout, 60_000)
    flush(timeout)
  end

  def flush(timeout) do
    case pid() do
      nil -> :ok
      _pid -> GenServer.call(__MODULE__, :flush, timeout)
    end
  end

  def update_runtime(updates, timeout \\ 2_000) when is_map(updates) do
    case pid() do
      nil -> {:error, :volume_index_materializer_not_running}
      _pid -> GenServer.call(__MODULE__, {:update_runtime, updates}, timeout)
    end
  catch
    :exit, reason -> {:error, reason}
  end

  def stats(_timeout \\ 5_000) do
    case pid() do
      nil -> %{running: false, pending: 0}
      _pid -> cached_stats() || %{running: true, status: "initializing"}
    end
  catch
    :exit, _reason -> %{running: true, status: "timeout"}
  end

  def pid, do: Process.whereis(__MODULE__)

  @impl true
  def init(opts) do
    state = %{
      timer_ref: nil,
      enabled:
        option_bool(
          opts,
          :enabled,
          RuntimeEnv.app_env_bool(:volume_index_materializer_enabled, true)
        ),
      idle_delay_ms:
        option_int(
          opts,
          :idle_delay_ms,
          RuntimeEnv.app_env_int(:volume_index_materializer_idle_ms, @idle_delay_ms, 0),
          0
        ),
      slice_delay_ms:
        option_int(
          opts,
          :slice_delay_ms,
          RuntimeEnv.app_env_int(:volume_index_materializer_slice_delay_ms, @slice_delay_ms, 0),
          0
        ),
      max_cameras_per_slice:
        option_int(
          opts,
          :max_cameras_per_slice,
          RuntimeEnv.app_env_int(
            :volume_index_materializer_max_cameras_per_slice,
            @max_cameras_per_slice,
            1
          ),
          1
        ),
      retry_delay_ms: option_int(opts, :retry_delay_ms, @retry_delay_ms, 0),
      flushes: 0,
      failures: 0,
      materialized_volumes: 0,
      materialized_cameras: 0,
      upserted_cameras: 0,
      deleted_cameras: 0,
      volume_index_writes: 0,
      last_flush_ms: 0,
      max_flush_ms: 0,
      flush_ms_total: 0,
      last_lag_ms: 0,
      max_lag_ms: 0,
      lag_ms_total: 0,
      load_camera_last_ms: 0,
      load_camera_max_ms: 0,
      load_camera_ms_total: 0,
      write_last_ms: 0,
      write_max_ms: 0,
      write_ms_total: 0,
      pending_cameras: 0,
      pending_volumes: 0,
      oldest_pending_age_ms: 0,
      last_slice_size: 0,
      last_slice_remaining: 0,
      last_slice_oldest_age_ms: 0,
      last_slice_avg_age_ms: 0,
      last_slice_newest_age_ms: 0,
      last_cursor_from: nil,
      last_cursor_to: nil,
      last_cursor_total: 0,
      last_cursor: nil
    }

    {:ok, state |> write_cached_stats() |> schedule_materialize(0)}
  end

  @impl true
  def terminate(_reason, _state), do: :ok

  @impl true
  def handle_call({:enqueue, _changes}, _from, state), do: {:reply, :ok, state}

  def handle_call(:flush, _from, state) do
    state = cancel_timer(state)

    if state.enabled do
      case flush_candidates(state) do
        {:ok, state} ->
          {:reply, :ok, state |> write_cached_stats() |> schedule_next() |> maybe_hibernate()}

        {{:error, _reason} = error, state} ->
          {:reply, error,
           state
           |> Map.update!(:failures, &(&1 + 1))
           |> write_cached_stats()
           |> schedule_retry()}
      end
    else
      {:reply, :ok, state |> write_cached_stats() |> maybe_hibernate()}
    end
  end

  def handle_call(:stats, _from, state) do
    state = write_cached_stats(state)
    {:reply, cached_stats() || public_stats(state), state}
  end

  def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
    state =
      updates
      |> Map.take([:enabled, :idle_delay_ms, :slice_delay_ms, :max_cameras_per_slice])
      |> Enum.reduce(state, fn {key, value}, acc -> Map.put(acc, key, value) end)
      |> apply_runtime_schedule()
      |> write_cached_stats()

    {:reply, :ok, state}
  end

  @impl true
  def handle_cast({:enqueue, _changes}, state), do: {:noreply, state}

  @impl true
  def handle_info(:materialize, state) do
    state = %{state | timer_ref: nil}

    if state.enabled do
      case materialize_slice(state) do
        {:ok, state} ->
          {:noreply, state |> write_cached_stats() |> schedule_next() |> maybe_hibernate()}

        {{:error, reason}, state} ->
          Logger.warning("volume index materializer failed reason=#{inspect(reason)}")

          {:noreply,
           state
           |> Map.update!(:failures, &(&1 + 1))
           |> write_cached_stats()
           |> schedule_retry()}
      end
    else
      {:noreply, state |> write_cached_stats() |> maybe_hibernate()}
    end
  end

  defp public_stats(state) do
    %{
      running: true,
      enabled: state.enabled,
      pending: state.pending_cameras,
      pendingVolumes: state.pending_volumes,
      pendingCameras: state.pending_cameras,
      oldestPendingAgeMs: state.oldest_pending_age_ms,
      flushDelayMs: 0,
      forceFlushMs: 0,
      idleDelayMs: state.idle_delay_ms,
      sliceDelayMs: state.slice_delay_ms,
      maxVolumesPerSlice: state.max_cameras_per_slice,
      maxCamerasPerSlice: state.max_cameras_per_slice,
      flushes: state.flushes,
      failures: state.failures,
      materializedVolumes: state.materialized_volumes,
      materializedCameras: state.materialized_cameras,
      upsertedCameras: state.upserted_cameras,
      deletedCameras: state.deleted_cameras,
      volumeIndexWrites: state.volume_index_writes,
      lastFlushMs: state.last_flush_ms,
      maxFlushMs: state.max_flush_ms,
      flushMsTotal: state.flush_ms_total,
      lastLagMs: state.last_lag_ms,
      maxLagMs: state.max_lag_ms,
      lagMsTotal: state.lag_ms_total,
      loadCameraMs: state.load_camera_last_ms,
      loadCameraMaxMs: state.load_camera_max_ms,
      loadCameraTotalMs: state.load_camera_ms_total,
      writeMs: state.write_last_ms,
      writeMaxMs: state.write_max_ms,
      writeTotalMs: state.write_ms_total,
      lastSliceSize: state.last_slice_size,
      lastSliceRemaining: state.last_slice_remaining,
      lastSliceOldestAgeMs: state.last_slice_oldest_age_ms,
      lastSliceAvgAgeMs: state.last_slice_avg_age_ms,
      lastSliceNewestAgeMs: state.last_slice_newest_age_ms,
      lastCursorFrom: state.last_cursor_from,
      lastCursorTo: state.last_cursor_to,
      lastCursorTotal: state.last_cursor_total,
      lastCursor: public_cursor(state.last_cursor)
    }
  end

  defp cached_stats do
    case :ets.whereis(@stats_table) do
      :undefined ->
        nil

      table ->
        case :ets.lookup(table, @stats_key) do
          [{@stats_key, stats}] when is_map(stats) -> stats
          _miss -> nil
        end
    end
  end

  defp write_cached_stats(state) do
    :ets.insert(ensure_stats_table(), {@stats_key, public_stats(state)})
    state
  end

  defp ensure_stats_table do
    case :ets.whereis(@stats_table) do
      :undefined ->
        try do
          :ets.new(@stats_table, [:named_table, :public, read_concurrency: true])
        catch
          :error, :badarg -> :ets.whereis(@stats_table)
        end

      table ->
        table
    end
  end

  defp flush_candidates(state) do
    targets = candidate_targets()
    now_ms = monotonic_ms()
    started_ms = monotonic_ms()
    lag_ms = pending_lag_ms(targets, now_ms)
    age_stats = target_age_stats(targets, now_ms)

    case apply_candidate_targets(targets) do
      {:ok, stats} ->
        {:ok,
         state
         |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
         |> record_slice_stats(
           length(targets),
           [],
           last_target_cursor(targets),
           cursor_window(targets, nil, targets),
           now_ms,
           age_stats
         )}

      {:error, _reason} = error ->
        {error, state}
    end
  end

  defp materialize_slice(state) do
    targets = candidate_targets()
    now_ms = monotonic_ms()

    {batch, remaining_targets, cursor_window} =
      materializer_slice(targets, state.last_cursor, state.max_cameras_per_slice)

    started_ms = monotonic_ms()
    lag_ms = pending_lag_ms(targets, now_ms)
    age_stats = target_age_stats(batch, now_ms)

    case apply_candidate_targets(batch) do
      {:ok, stats} ->
        {:ok,
         state
         |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
         |> record_slice_stats(
           length(batch),
           remaining_targets,
           last_target_cursor(batch),
           cursor_window,
           now_ms,
           age_stats
         )}

      {:error, _reason} = error ->
        {error, state}
    end
  end

  defp apply_candidate_targets(targets) when is_list(targets) do
    config = Store.get()

    targets
    |> Enum.group_by(&target_volume_key/1)
    |> Enum.reduce_while({:ok, empty_apply_stats()}, fn {{volume_id, root}, volume_targets},
                                                        {:ok, acc} ->
      cameras =
        volume_targets
        |> Enum.map(&target_camera/1)
        |> Enum.reject(&is_nil/1)

      camera_summaries =
        volume_targets
        |> Enum.reduce(%{}, fn target, acc ->
          case {target_camera(target), target_camera_summary(target)} do
            {camera, summary} when is_binary(camera) and is_map(summary) ->
              Map.put(acc, camera, summary)

            _missing ->
              acc
          end
        end)

      case apply_volume_candidates(config, volume_id, root, Enum.uniq(cameras), camera_summaries) do
        {:ok, stats} ->
          ack_candidate_targets(volume_targets)
          {:cont, {:ok, merge_apply_stats(acc, stats)}}

        {:error, _reason} = error ->
          {:halt, error}
      end
    end)
  end

  defp apply_volume_candidates(%Config{} = config, volume_id, root, cameras, camera_summaries)
       when is_binary(volume_id) and is_list(cameras) do
    case volume_from_target(volume_id, root) || Config.storage_volume(config, volume_id) do
      %Volume{} = volume ->
        DiskIoScheduler.run(
          :volume_index_materializer,
          volume,
          fn -> do_apply_volume_candidates(volume, cameras, camera_summaries) end,
          metrics: &disk_metrics/1
        )
        |> case do
          {:ok, stats} -> {:ok, stats}
          {:error, _reason} = error -> error
          :error -> {:error, :volume_index_materializer_failed}
        end

      _missing ->
        {:ok, empty_apply_stats()}
    end
  end

  defp volume_from_target(volume_id, root) when is_binary(volume_id) and is_binary(root),
    do: %Volume{id: volume_id, root: root}

  defp volume_from_target(_volume_id, _root), do: nil

  defp do_apply_volume_candidates(%Volume{} = volume, cameras, camera_summaries) do
    cameras = cameras |> Enum.filter(&is_binary/1) |> Enum.sort()
    load_started_ms = monotonic_ms()
    current_index = current_volume_index(volume)

    {camera_summaries, deleted_cameras} =
      volume_camera_updates(volume, cameras, current_index, camera_summaries)

    load_ms = elapsed_ms(load_started_ms)

    write_started_ms = monotonic_ms()

    with {:ok, upsert_writes} <- upsert_volume_cameras(volume, camera_summaries),
         {:ok, tombstone_writes} <- tombstone_volume_cameras(volume, deleted_cameras) do
      {:ok,
       %{
         materialized_volumes: if(cameras == [], do: 0, else: 1),
         materialized_cameras: length(cameras),
         upserted_cameras: map_size(camera_summaries),
         deleted_cameras: length(deleted_cameras),
         volume_index_writes: upsert_writes + tombstone_writes,
         load_camera_last_ms: load_ms,
         write_last_ms: elapsed_ms(write_started_ms)
       }}
    end
  end

  defp current_volume_index(%Volume{} = volume) do
    case VolumeIndex.load(volume, volume_index_opts(volume)) do
      {:ok, index} -> index
      :error -> %{cameras: %{}}
    end
  end

  defp volume_camera_updates(%Volume{} = volume, cameras, current_index, pending_summaries) do
    current_cameras = Map.get(current_index, :cameras, %{})

    Enum.reduce(cameras, {%{}, []}, fn camera, {camera_summaries, deleted_cameras} ->
      case pending_camera_summary(volume, camera, pending_summaries) do
        {:ok, summary} ->
          if Map.get(current_cameras, camera) == summary do
            {camera_summaries, deleted_cameras}
          else
            {Map.put(camera_summaries, camera, summary), deleted_cameras}
          end

        :error ->
          if Map.has_key?(current_cameras, camera) do
            {camera_summaries, [camera | deleted_cameras]}
          else
            {camera_summaries, deleted_cameras}
          end
      end
    end)
    |> then(fn {camera_summaries, deleted_cameras} ->
      {camera_summaries, Enum.sort(deleted_cameras)}
    end)
  end

  defp pending_camera_summary(%Volume{} = volume, camera, pending_summaries) do
    case if(is_map(pending_summaries), do: Map.get(pending_summaries, camera), else: nil) do
      summary when is_map(summary) -> {:ok, summary}
      _missing -> CameraIndex.camera_summary(volume, camera, camera_index_opts(volume))
    end
  end

  defp upsert_volume_cameras(_volume, camera_summaries) when map_size(camera_summaries) == 0,
    do: {:ok, 0}

  defp upsert_volume_cameras(volume, camera_summaries) do
    case VolumeIndex.upsert_camera_summaries(volume, camera_summaries, volume_index_opts(volume)) do
      {:ok, _volume_index} -> {:ok, 1}
      {:error, _reason} = error -> error
    end
  end

  defp tombstone_volume_cameras(_volume, []), do: {:ok, 0}

  defp tombstone_volume_cameras(volume, deleted_cameras) do
    case VolumeIndex.tombstone_cameras(volume, deleted_cameras, volume_index_opts(volume)) do
      :ok -> {:ok, 1}
      {:error, _reason} = error -> error
    end
  end

  defp camera_index_opts(%Volume{} = volume) do
    [
      writer_id: HourIndex.writer_id_for_volume(volume),
      io_lane: :volume_index_materializer,
      io_volume: volume,
      load_writer_only: true,
      validate_loaded_placements: false
    ]
  end

  defp volume_index_opts(%Volume{} = volume) do
    [
      writer_id: HourIndex.writer_id_for_volume(volume),
      io_lane: :volume_index_materializer,
      io_volume: volume,
      load_writer_only: true,
      validate_loaded_placements: false,
      compression_level: 0
    ]
  end

  defp disk_metrics({:ok, stats}) when is_map(stats) do
    %{
      files: Map.get(stats, :volume_index_writes, 0),
      ops: Map.get(stats, :materialized_cameras, 0)
    }
  end

  defp disk_metrics(_result), do: %{}

  defp record_flush_stats(state, stats, elapsed_ms, lag_ms) do
    state
    |> Map.update!(:flushes, &(&1 + 1))
    |> Map.update!(:materialized_volumes, &(&1 + Map.get(stats, :materialized_volumes, 0)))
    |> Map.update!(:materialized_cameras, &(&1 + Map.get(stats, :materialized_cameras, 0)))
    |> Map.update!(:upserted_cameras, &(&1 + Map.get(stats, :upserted_cameras, 0)))
    |> Map.update!(:deleted_cameras, &(&1 + Map.get(stats, :deleted_cameras, 0)))
    |> Map.update!(:volume_index_writes, &(&1 + Map.get(stats, :volume_index_writes, 0)))
    |> Map.put(:last_flush_ms, elapsed_ms)
    |> Map.update!(:max_flush_ms, &max(&1, elapsed_ms))
    |> Map.update!(:flush_ms_total, &(&1 + elapsed_ms))
    |> Map.put(:last_lag_ms, lag_ms)
    |> Map.update!(:max_lag_ms, &max(&1, lag_ms))
    |> Map.update!(:lag_ms_total, &(&1 + lag_ms))
    |> record_timing_stats(stats, :load_camera)
    |> record_timing_stats(stats, :write)
  end

  defp record_timing_stats(state, stats, prefix) do
    last_key = :"#{prefix}_last_ms"
    max_key = :"#{prefix}_max_ms"
    total_key = :"#{prefix}_ms_total"
    elapsed_ms = Map.get(stats, last_key, 0)

    state
    |> Map.put(last_key, elapsed_ms)
    |> Map.update!(max_key, &max(&1, elapsed_ms))
    |> Map.update!(total_key, &(&1 + elapsed_ms))
  end

  defp record_slice_stats(
         state,
         size,
         remaining_targets,
         cursor,
         cursor_window,
         now_ms,
         age_stats
       ) do
    pending = target_pending_stats(remaining_targets, now_ms)
    {cursor_from, cursor_to, cursor_total} = cursor_window

    %{
      state
      | pending_cameras: pending.pending_cameras,
        pending_volumes: pending.pending_volumes,
        oldest_pending_age_ms: pending.oldest_pending_age_ms,
        last_slice_size: size,
        last_slice_remaining: pending.pending_cameras,
        last_slice_oldest_age_ms: Map.get(age_stats, :oldest_age_ms, 0),
        last_slice_avg_age_ms: Map.get(age_stats, :avg_age_ms, 0),
        last_slice_newest_age_ms: Map.get(age_stats, :newest_age_ms, 0),
        last_cursor_from: cursor_from,
        last_cursor_to: cursor_to,
        last_cursor_total: cursor_total,
        last_cursor: cursor
    }
  end

  defp empty_apply_stats do
    %{
      materialized_volumes: 0,
      materialized_cameras: 0,
      upserted_cameras: 0,
      deleted_cameras: 0,
      volume_index_writes: 0,
      load_camera_last_ms: 0,
      write_last_ms: 0
    }
  end

  defp merge_apply_stats(left, right) do
    %{
      materialized_volumes: sum_stat(left, right, :materialized_volumes),
      materialized_cameras: sum_stat(left, right, :materialized_cameras),
      upserted_cameras: sum_stat(left, right, :upserted_cameras),
      deleted_cameras: sum_stat(left, right, :deleted_cameras),
      volume_index_writes: sum_stat(left, right, :volume_index_writes),
      load_camera_last_ms: Map.get(right, :load_camera_last_ms, 0),
      write_last_ms: Map.get(right, :write_last_ms, 0)
    }
  end

  defp sum_stat(left, right, key), do: Map.get(left, key, 0) + Map.get(right, key, 0)

  defp candidate_targets, do: HourIndexCache.volume_delta_keys(order: :oldest)

  defp materializer_slice([], _cursor, _limit), do: {[], [], {0, 0, 0}}

  defp materializer_slice(keys, _cursor, limit) do
    {batch, remaining} = Enum.split(keys, max(limit, 1))
    {batch, remaining, cursor_window(keys, 0, batch)}
  end

  defp cursor_window(keys, nil, batch), do: cursor_window(keys, 0, batch)

  defp cursor_window(keys, cursor_from, batch) do
    total = length(keys)
    size = length(batch)

    cond do
      total <= 0 -> {0, 0, 0}
      size <= 0 -> {cursor_from, cursor_from, total}
      true -> {cursor_from, rem(cursor_from + size, total), total}
    end
  end

  defp last_target_cursor([]), do: nil
  defp last_target_cursor(targets), do: List.last(targets)

  defp target_volume_key({volume_id, root, _camera, _generation, _queued_ms}),
    do: {volume_id, root}

  defp target_volume_key({volume_id, root, _camera, _generation, _queued_ms, _camera_summary}),
    do: {volume_id, root}

  defp target_volume_key(_target), do: {nil, nil}

  defp target_camera({_volume_id, _root, camera, _generation, _queued_ms}), do: camera

  defp target_camera({_volume_id, _root, camera, _generation, _queued_ms, _camera_summary}),
    do: camera

  defp target_camera(_target), do: nil

  defp target_camera_summary({_volume_id, _root, _camera, _generation, _queued_ms}),
    do: nil

  defp target_camera_summary({_volume_id, _root, _camera, _generation, _queued_ms, summary}),
    do: summary

  defp target_camera_summary(_target), do: nil

  defp public_cursor({volume_id, volume_root, camera, generation, queued_ms}) do
    %{
      volumeId: volume_id,
      volumeRoot: volume_root,
      camera: camera,
      generation: generation,
      queuedMs: queued_ms
    }
  end

  defp public_cursor({volume_id, volume_root, camera, generation, queued_ms, _camera_summary}) do
    public_cursor({volume_id, volume_root, camera, generation, queued_ms})
  end

  defp public_cursor(_cursor), do: nil

  defp ack_candidate_targets(targets) when is_list(targets) do
    Enum.each(targets, fn
      {volume_id, _root, camera, generation, _queued_ms} ->
        :ok = HourIndexCache.ack_volume_index_delta(volume_id, camera, generation)

      {volume_id, _root, camera, generation, _queued_ms, _camera_summary} ->
        :ok = HourIndexCache.ack_volume_index_delta(volume_id, camera, generation)

      _target ->
        :ok
    end)
  end

  defp pending_lag_ms(targets, now_ms),
    do: target_pending_stats(targets, now_ms).oldest_pending_age_ms

  defp target_age_stats(targets, now_ms) when is_list(targets) do
    targets
    |> Enum.reduce(%{count: 0, oldest_age_ms: 0, newest_age_ms: nil, age_ms_total: 0}, fn
      {_volume_id, _root, _camera, _generation, queued_ms}, acc ->
        target_age_stats_put(acc, queued_ms, now_ms)

      {_volume_id, _root, _camera, _generation, queued_ms, _camera_summary}, acc ->
        target_age_stats_put(acc, queued_ms, now_ms)

      _target, acc ->
        acc
    end)
    |> finalize_target_age_stats()
  end

  defp target_age_stats_put(acc, queued_ms, now_ms) do
    age_ms =
      if is_integer(queued_ms) do
        max(now_ms - queued_ms, 0)
      else
        0
      end

    %{
      acc
      | count: acc.count + 1,
        oldest_age_ms: max(acc.oldest_age_ms, age_ms),
        newest_age_ms: min(acc.newest_age_ms || age_ms, age_ms),
        age_ms_total: acc.age_ms_total + age_ms
    }
  end

  defp finalize_target_age_stats(%{count: 0}) do
    %{count: 0, oldest_age_ms: 0, newest_age_ms: 0, avg_age_ms: 0}
  end

  defp finalize_target_age_stats(stats) do
    %{
      count: stats.count,
      oldest_age_ms: stats.oldest_age_ms,
      newest_age_ms: stats.newest_age_ms || 0,
      avg_age_ms: div(stats.age_ms_total, max(stats.count, 1))
    }
  end

  defp target_pending_stats(targets, now_ms) when is_list(targets) do
    Enum.reduce(
      targets,
      %{pending_cameras: 0, pending_volumes: MapSet.new(), oldest_pending_age_ms: 0},
      fn
        {volume_id, _root, _camera, _generation, queued_ms}, acc ->
          target_pending_stats_put(acc, volume_id, queued_ms, now_ms)

        {volume_id, _root, _camera, _generation, queued_ms, _camera_summary}, acc ->
          target_pending_stats_put(acc, volume_id, queued_ms, now_ms)

        _target, acc ->
          acc
      end
    )
    |> Map.update!(:pending_volumes, &MapSet.size/1)
  end

  defp target_pending_stats_put(acc, volume_id, queued_ms, now_ms) do
    volumes =
      if is_binary(volume_id) do
        MapSet.put(acc.pending_volumes, volume_id)
      else
        acc.pending_volumes
      end

    age_ms =
      if is_integer(queued_ms) do
        max(now_ms - queued_ms, 0)
      else
        0
      end

    %{
      pending_cameras: acc.pending_cameras + 1,
      pending_volumes: volumes,
      oldest_pending_age_ms: max(acc.oldest_pending_age_ms, age_ms)
    }
  end

  defp schedule_next(state) do
    delay_ms =
      if state.last_slice_remaining > 0 do
        state.slice_delay_ms
      else
        state.idle_delay_ms
      end

    schedule_materialize(state, delay_ms)
  end

  defp schedule_retry(state), do: schedule_materialize(state, state.retry_delay_ms)

  defp apply_runtime_schedule(%{enabled: false} = state), do: cancel_timer(state)

  defp apply_runtime_schedule(%{enabled: true} = state) do
    state
    |> cancel_timer()
    |> schedule_materialize(0)
  end

  defp schedule_materialize(%{enabled: false} = state, _delay_ms), do: cancel_timer(state)

  defp schedule_materialize(%{timer_ref: timer_ref} = state, _delay_ms)
       when not is_nil(timer_ref),
       do: state

  defp schedule_materialize(state, delay_ms) do
    %{state | timer_ref: Process.send_after(self(), :materialize, max(delay_ms, 0))}
  end

  defp cancel_timer(%{timer_ref: nil} = state), do: state

  defp cancel_timer(%{timer_ref: timer_ref} = state) do
    _ = Process.cancel_timer(timer_ref)
    %{state | timer_ref: nil}
  end

  defp maybe_hibernate(state), do: state

  defp option_int(opts, key, default, min) when is_list(opts),
    do: opts |> Keyword.get(key, default) |> option_int(default, min)

  defp option_int(value, default, min) do
    case value do
      int when is_integer(int) -> max(int, min)
      binary when is_binary(binary) -> binary |> String.to_integer() |> max(min)
      _other -> default
    end
  rescue
    _error -> default
  end

  defp option_bool(opts, key, default) when is_list(opts),
    do: opts |> Keyword.get(key, default) |> option_bool(default)

  defp option_bool(value, default) do
    case value do
      value when is_boolean(value) -> value
      binary when is_binary(binary) -> binary in ["1", "true", "TRUE", "yes", "YES"]
      _other -> default
    end
  end

  defp monotonic_ms, do: System.monotonic_time(:millisecond)
  defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
end
