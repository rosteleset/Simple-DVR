defmodule SesameDvr.Storage.VolumeIndexMaterializer do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Debug.TraceRegistry
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.CameraIndexDurableStateCache
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeIndex

  @idle_delay_ms 10_000
  @retry_delay_ms 5_000
  @slice_delay_ms 500
  @max_cameras_per_slice 100
  @max_volumes_per_tick 12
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

  def drain_once(timeout_or_opts \\ 60_000)

  def drain_once(opts) when is_list(opts) do
    timeout = Keyword.get(opts, :timeout, 60_000)
    drain_once(timeout)
  end

  def drain_once(timeout) do
    case pid() do
      nil -> :ok
      _pid -> GenServer.call(__MODULE__, :drain_once, timeout)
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

  def update_runtime_async(updates) when is_map(updates) do
    case pid() do
      nil ->
        {:error, :volume_index_materializer_not_running}

      _pid ->
        patch_cached_runtime(updates)
        GenServer.cast(__MODULE__, {:update_runtime, updates})
        :ok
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
      max_volumes_per_tick:
        option_int(
          opts,
          :max_volumes_per_tick,
          RuntimeEnv.app_env_int(
            :volume_index_materializer_max_volumes_per_tick,
            @max_volumes_per_tick,
            1
          ),
          1
        ),
      retry_delay_ms: option_int(opts, :retry_delay_ms, @retry_delay_ms, 0),
      volume_cursor_key: nil,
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
      last_slice_cameras: 0,
      last_slice_remaining: 0,
      last_slice_remaining_volumes: 0,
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

  def handle_call(:drain_once, _from, state) do
    state = cancel_timer(state)

    if state.enabled do
      case materialize_slice(state) do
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
    state = apply_runtime_updates(state, updates)
    {:reply, :ok, state}
  end

  @impl true
  def handle_cast({:enqueue, _changes}, state), do: {:noreply, state}

  def handle_cast({:update_runtime, updates}, state) when is_map(updates) do
    {:noreply, apply_runtime_updates(state, updates)}
  end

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
      maxVolumesPerTick: state.max_volumes_per_tick,
      maxVolumesPerSlice: state.max_volumes_per_tick,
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
      lastSliceVolumes: state.last_slice_size,
      lastSliceCameras: state.last_slice_cameras,
      lastSliceRemaining: state.last_slice_remaining,
      lastSliceRemainingVolumes: state.last_slice_remaining_volumes,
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

  defp apply_runtime_updates(state, updates) do
    updates
    |> Map.take([
      :enabled,
      :idle_delay_ms,
      :slice_delay_ms,
      :max_cameras_per_slice,
      :max_volumes_per_tick
    ])
    |> Enum.reduce(state, fn {key, value}, acc -> Map.put(acc, key, value) end)
    |> apply_runtime_schedule()
    |> write_cached_stats()
  end

  defp patch_cached_runtime(updates) do
    table = ensure_stats_table()

    stats =
      case :ets.lookup(table, @stats_key) do
        [{@stats_key, stats}] when is_map(stats) -> stats
        _miss -> %{running: true}
      end

    patched =
      updates
      |> Map.take([
        :enabled,
        :idle_delay_ms,
        :slice_delay_ms,
        :max_cameras_per_slice,
        :max_volumes_per_tick
      ])
      |> Enum.reduce(stats, fn
        {:enabled, value}, acc ->
          Map.put(acc, :enabled, value)

        {:idle_delay_ms, value}, acc ->
          Map.put(acc, :idleDelayMs, value)

        {:slice_delay_ms, value}, acc ->
          Map.put(acc, :sliceDelayMs, value)

        {:max_cameras_per_slice, value}, acc ->
          Map.put(acc, :maxCamerasPerSlice, value)

        {:max_volumes_per_tick, value}, acc ->
          acc
          |> Map.put(:maxVolumesPerTick, value)
          |> Map.put(:maxVolumesPerSlice, value)
      end)

    :ets.insert(table, {@stats_key, patched})
    :ok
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
    volume_keys = sorted_volume_keys(targets)

    case apply_candidate_targets(targets) do
      {:ok, stats} ->
        {:ok,
         state
         |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
         |> record_slice_stats(
           length(volume_keys),
           length(targets),
           CameraIndexDurableStateCache.volume_delta_stats(),
           nil,
           cursor_window(volume_keys, 0, volume_keys),
           now_ms,
           age_stats
         )}

      {:error, _reason} = error ->
        {error, state}
    end
  end

  defp materialize_slice(state) do
    now_ms = monotonic_ms()
    volume_keys = candidate_volume_keys()

    {selected_volume_keys, next_cursor_key, cursor_window} =
      volume_cursor_slice(volume_keys, state.volume_cursor_key, state.max_volumes_per_tick)

    {batch, _selected_volume_remaining} =
      selected_volume_keys
      |> candidate_targets()
      |> materializer_slice(state.max_cameras_per_slice)

    started_ms = monotonic_ms()
    lag_ms = CameraIndexDurableStateCache.volume_delta_stats().oldest_pending_age_ms
    age_stats = target_age_stats(batch, now_ms)

    case apply_candidate_targets(batch) do
      {:ok, stats} ->
        {:ok,
         state
         |> Map.put(:volume_cursor_key, next_cursor_key)
         |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
         |> record_slice_stats(
           length(selected_volume_keys),
           length(batch),
           CameraIndexDurableStateCache.volume_delta_stats(),
           last_key_cursor(selected_volume_keys),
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
        volume_targets |> Enum.map(&target_camera/1) |> Enum.reject(&is_nil/1) |> Enum.uniq()

      changes = volume_camera_changes(volume_targets)

      trace_volume_targets(volume_targets, :volume_materializer_started, %{
        cameras: length(cameras),
        volumeId: volume_id
      })

      case apply_volume_candidates(config, volume_id, root, cameras, changes) do
        {:ok, stats} ->
          trace_volume_targets(volume_targets, :volume_materializer_applied, %{
            cameras: length(cameras),
            writes: Map.get(stats, :volume_index_writes, 0),
            writeMs: Map.get(stats, :volume_index_write_last_ms, 0)
          })

          ack_candidate_targets(volume_targets)
          {:cont, {:ok, merge_apply_stats(acc, stats)}}

        {:error, _reason} = error ->
          trace_volume_targets(volume_targets, :volume_materializer_failed, %{
            cameras: length(cameras),
            reason: inspect(error)
          })

          {:halt, error}
      end
    end)
  end

  defp apply_volume_candidates(%Config{} = config, volume_id, root, cameras, changes)
       when is_binary(volume_id) and is_list(cameras) do
    case volume_from_target(volume_id, root) || Config.storage_volume(config, volume_id) do
      %Volume{} = volume ->
        prepared = prepare_volume_candidates(volume, cameras, changes)

        if volume_write_needed?(prepared) do
          DiskIoScheduler.run(
            :volume_index_materializer,
            volume,
            fn -> write_prepared_volume_candidates(volume, prepared) end,
            metrics: &disk_metrics/1
          )
          |> case do
            {:ok, stats} -> {:ok, stats}
            {:error, _reason} = error -> error
            :error -> {:error, :volume_index_materializer_failed}
          end
        else
          {:ok, prepared_volume_apply_stats(prepared, 0, 0)}
        end

      _missing ->
        {:ok, empty_apply_stats()}
    end
  end

  defp volume_from_target(volume_id, root) when is_binary(volume_id) and is_binary(root),
    do: %Volume{id: volume_id, root: root}

  defp volume_from_target(_volume_id, _root), do: nil

  defp prepare_volume_candidates(%Volume{} = volume, cameras, changes) do
    cameras = cameras |> Enum.filter(&is_binary/1) |> Enum.sort()
    load_started_ms = monotonic_ms()
    current_index = current_volume_index(volume)

    {camera_summaries, deleted_cameras} = volume_camera_updates(current_index, changes)

    %{
      cameras: cameras,
      current_index: current_index,
      camera_summaries: camera_summaries,
      deleted_cameras: deleted_cameras,
      load_ms: elapsed_ms(load_started_ms)
    }
  end

  defp volume_write_needed?(%{
         camera_summaries: camera_summaries,
         deleted_cameras: deleted_cameras
       })
       when is_map(camera_summaries) and is_list(deleted_cameras) do
    map_size(camera_summaries) > 0 or deleted_cameras != []
  end

  defp write_prepared_volume_candidates(%Volume{} = volume, prepared) do
    write_started_ms = monotonic_ms()

    with {:ok, write_count} <-
           apply_volume_camera_updates(
             volume,
             prepared.current_index,
             prepared.camera_summaries,
             prepared.deleted_cameras
           ) do
      {:ok, prepared_volume_apply_stats(prepared, write_count, elapsed_ms(write_started_ms))}
    end
  end

  defp prepared_volume_apply_stats(prepared, write_count, write_ms) do
    %{
      materialized_volumes: if(prepared.cameras == [], do: 0, else: 1),
      materialized_cameras: length(prepared.cameras),
      upserted_cameras: map_size(prepared.camera_summaries),
      deleted_cameras: length(prepared.deleted_cameras),
      volume_index_writes: write_count,
      load_camera_last_ms: prepared.load_ms,
      write_last_ms: write_ms
    }
  end

  defp volume_camera_changes(targets) when is_list(targets) do
    Enum.reduce(targets, %{upserts: %{}, deletes: MapSet.new()}, fn target, acc ->
      case target_camera_change(target) do
        {:upsert, camera, summary} ->
          acc
          |> Map.update!(:upserts, &Map.put(&1, camera, summary))
          |> Map.update!(:deletes, &MapSet.delete(&1, camera))

        {:delete, camera} ->
          acc
          |> Map.update!(:upserts, &Map.delete(&1, camera))
          |> Map.update!(:deletes, &MapSet.put(&1, camera))

        :unknown ->
          acc
      end
    end)
  end

  defp current_volume_index(%Volume{} = volume) do
    case VolumeIndex.load(volume, volume_index_opts(volume)) do
      {:ok, index} -> index
      :error -> %{cameras: %{}}
    end
  end

  defp volume_camera_updates(current_index, %{upserts: pending_summaries, deletes: deletes})
       when is_map(pending_summaries) do
    current_cameras = Map.get(current_index, :cameras, %{})

    camera_summaries =
      Enum.reduce(pending_summaries, %{}, fn {camera, summary}, acc ->
        if Map.get(current_cameras, camera) == summary do
          acc
        else
          Map.put(acc, camera, summary)
        end
      end)

    {camera_summaries, deletes |> MapSet.to_list() |> Enum.sort()}
  end

  defp apply_volume_camera_updates(_volume, _current_index, camera_summaries, [])
       when map_size(camera_summaries) == 0,
       do: {:ok, 0}

  defp apply_volume_camera_updates(volume, current_index, camera_summaries, deleted_cameras) do
    case VolumeIndex.apply_camera_summary_changes(
           volume,
           current_index,
           camera_summaries,
           deleted_cameras,
           volume_index_opts(volume)
         ) do
      {:ok, _volume_index} -> {:ok, 1}
      {:error, _reason} = error -> error
    end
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
    writes = Map.get(stats, :volume_index_writes, 0)

    %{
      files: writes,
      ops: writes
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
         volume_size,
         camera_size,
         pending_stats,
         cursor,
         cursor_window,
         now_ms,
         age_stats
       ) do
    pending = normalize_pending_stats(pending_stats, now_ms)
    {cursor_from, cursor_to, cursor_total} = cursor_window

    %{
      state
      | pending_cameras: pending.pending_cameras,
        pending_volumes: pending.pending_volumes,
        oldest_pending_age_ms: pending.oldest_pending_age_ms,
        last_slice_size: volume_size,
        last_slice_cameras: camera_size,
        last_slice_remaining: pending.pending_cameras,
        last_slice_remaining_volumes: pending.pending_volumes,
        last_slice_oldest_age_ms: Map.get(age_stats, :oldest_age_ms, 0),
        last_slice_avg_age_ms: Map.get(age_stats, :avg_age_ms, 0),
        last_slice_newest_age_ms: Map.get(age_stats, :newest_age_ms, 0),
        last_cursor_from: cursor_from,
        last_cursor_to: cursor_to,
        last_cursor_total: cursor_total,
        last_cursor: cursor
    }
  end

  defp normalize_pending_stats(%{} = stats, _now_ms) do
    %{
      pending_cameras: Map.get(stats, :pending_cameras, 0),
      pending_volumes: Map.get(stats, :pending_volumes, 0),
      oldest_pending_age_ms: Map.get(stats, :oldest_pending_age_ms, 0)
    }
  end

  defp normalize_pending_stats(targets, now_ms) when is_list(targets),
    do: target_pending_stats(targets, now_ms)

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

  defp candidate_targets, do: CameraIndexDurableStateCache.volume_delta_keys(order: :oldest)

  defp candidate_targets(volume_keys),
    do: CameraIndexDurableStateCache.volume_delta_keys(order: :oldest, volumes: volume_keys)

  defp candidate_volume_keys, do: CameraIndexDurableStateCache.volume_delta_volume_keys()

  defp materializer_slice(keys, limit) when is_list(keys), do: Enum.split(keys, max(limit, 1))

  defp sorted_volume_keys(targets) when is_list(targets) do
    targets
    |> Enum.map(&target_volume_key/1)
    |> Enum.filter(fn {volume_id, root} -> is_binary(volume_id) and is_binary(root) end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp volume_cursor_slice([], _cursor_key, _limit), do: {[], nil, {0, 0, 0}}

  defp volume_cursor_slice(volume_keys, cursor_key, limit) do
    rotated = rotate_volume_keys(volume_keys, cursor_key)
    selected = Enum.take(rotated, max(limit, 1))
    next_cursor_key = Enum.at(rotated, length(selected))

    {selected, next_cursor_key,
     cursor_window(volume_keys, cursor_index(volume_keys, cursor_key), selected)}
  end

  defp rotate_volume_keys(volume_keys, nil), do: volume_keys

  defp rotate_volume_keys(volume_keys, cursor_key) do
    {before_cursor, from_cursor} = Enum.split_while(volume_keys, &(&1 < cursor_key))
    from_cursor ++ before_cursor
  end

  defp cursor_index(_volume_keys, nil), do: 0

  defp cursor_index(volume_keys, cursor_key) do
    case Enum.find_index(volume_keys, &(&1 == cursor_key)) do
      index when is_integer(index) -> index
      _missing -> 0
    end
  end

  defp cursor_window(volume_keys, cursor_from, selected) do
    total = length(volume_keys)
    size = length(selected)

    cond do
      total <= 0 -> {0, 0, 0}
      size <= 0 -> {cursor_from, cursor_from, total}
      true -> {cursor_from, rem(cursor_from + size, total), total}
    end
  end

  defp last_key_cursor([]), do: nil
  defp last_key_cursor(keys), do: List.last(keys)

  defp public_cursor({volume_id, volume_root}) do
    %{volumeId: volume_id, volumeRoot: volume_root}
  end

  defp public_cursor(_cursor), do: nil

  defp target_volume_key({volume_id, root, _camera, _generation, _queued_ms}),
    do: {volume_id, root}

  defp target_volume_key({volume_id, root, _camera, _generation, _queued_ms, _camera_summary}),
    do: {volume_id, root}

  defp target_volume_key(
         {volume_id, root, _camera, _generation, _queued_ms, _action, _camera_summary}
       ),
       do: {volume_id, root}

  defp target_volume_key(_target), do: {nil, nil}

  defp target_camera({_volume_id, _root, camera, _generation, _queued_ms}), do: camera

  defp target_camera({_volume_id, _root, camera, _generation, _queued_ms, _camera_summary}),
    do: camera

  defp target_camera({_volume_id, _root, camera, _generation, _queued_ms, _action, _summary}),
    do: camera

  defp target_camera(_target), do: nil

  defp target_camera_change(
         {_volume_id, _root, camera, _generation, _queued_ms, :delete, _summary}
       )
       when is_binary(camera),
       do: {:delete, camera}

  defp target_camera_change(
         {_volume_id, _root, camera, _generation, _queued_ms, :upsert, summary}
       )
       when is_binary(camera) and is_map(summary),
       do: {:upsert, camera, summary}

  defp target_camera_change({_volume_id, _root, camera, _generation, _queued_ms, summary})
       when is_binary(camera) and is_map(summary),
       do: {:upsert, camera, summary}

  defp target_camera_change(_target), do: :unknown

  defp trace_volume_targets(targets, stage, attrs) when is_list(targets) do
    Enum.each(targets, fn target ->
      TraceRegistry.event_for_object(
        %{
          volumeId: target_volume_id(target),
          camera: target_camera(target)
        },
        stage,
        attrs
        |> Map.put(:generation, target_generation(target))
        |> Map.put(:action, target_action(target))
      )
    end)
  end

  defp trace_volume_targets(_targets, _stage, _attrs), do: :ok

  defp target_volume_id({volume_id, _root, _camera, _generation, _queued_ms}), do: volume_id

  defp target_volume_id({volume_id, _root, _camera, _generation, _queued_ms, _camera_summary}),
    do: volume_id

  defp target_volume_id({volume_id, _root, _camera, _generation, _queued_ms, _action, _summary}),
    do: volume_id

  defp target_volume_id(_target), do: nil

  defp target_generation({_volume_id, _root, _camera, generation, _queued_ms}), do: generation

  defp target_generation({_volume_id, _root, _camera, generation, _queued_ms, _camera_summary}),
    do: generation

  defp target_generation({_volume_id, _root, _camera, generation, _queued_ms, _action, _summary}),
    do: generation

  defp target_generation(_target), do: nil

  defp target_action({_volume_id, _root, _camera, _generation, _queued_ms, action, _summary}),
    do: action

  defp target_action(_target), do: :unknown

  defp ack_candidate_targets(targets) when is_list(targets) do
    Enum.each(targets, fn
      {volume_id, _root, camera, generation, _queued_ms} ->
        :ok = CameraIndexDurableStateCache.ack_volume_index_delta(volume_id, camera, generation)

      {volume_id, _root, camera, generation, _queued_ms, _camera_summary} ->
        :ok = CameraIndexDurableStateCache.ack_volume_index_delta(volume_id, camera, generation)

      {volume_id, _root, camera, generation, _queued_ms, _action, _summary} ->
        :ok = CameraIndexDurableStateCache.ack_volume_index_delta(volume_id, camera, generation)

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

      {_volume_id, _root, _camera, _generation, queued_ms, _action, _summary}, acc ->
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

        {volume_id, _root, _camera, _generation, queued_ms, _action, _summary}, acc ->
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
