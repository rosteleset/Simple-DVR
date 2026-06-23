defmodule SesameDvr.Storage.CameraIndexMaterializer do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Debug.TraceRegistry
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexActualStateCache
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.CameraIndexDirtyJournal
  alias SesameDvr.Storage.CameraIndexDurableStateCache
  alias SesameDvr.Storage.CameraIndexIntentFlusher
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache

  @idle_delay_ms 5_000
  @retry_delay_ms 5_000
  @slice_delay_ms 250
  @max_cameras_per_slice 100
  @max_workers 12
  @max_workers_per_volume 1
  @apply_ms_sample_limit 2_048
  @stats_table __MODULE__.Stats
  @stats_key :latest

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def enqueue(changes) do
    changes
    |> normalize_changes()
    |> cache_compat_changes()
  end

  def enqueue_deferred(changes), do: enqueue(changes)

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
      nil -> {:error, :camera_index_materializer_not_running}
      _pid -> GenServer.call(__MODULE__, {:update_runtime, updates}, timeout)
    end
  catch
    :exit, reason -> {:error, reason}
  end

  def update_runtime_async(updates) when is_map(updates) do
    case pid() do
      nil ->
        {:error, :camera_index_materializer_not_running}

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
    replay_stats = replay_dirty_journal()

    state = %{
      timer_ref: nil,
      enabled:
        option_bool(
          opts,
          :enabled,
          RuntimeEnv.app_env_bool(:camera_index_materializer_enabled, true)
        ),
      idle_delay_ms:
        option_int(
          opts,
          :idle_delay_ms,
          RuntimeEnv.app_env_int(:camera_index_materializer_idle_ms, @idle_delay_ms, 0),
          0
        ),
      slice_delay_ms:
        option_int(
          opts,
          :slice_delay_ms,
          RuntimeEnv.app_env_int(:camera_index_materializer_slice_delay_ms, @slice_delay_ms, 0),
          0
        ),
      max_cameras_per_slice:
        option_int(
          opts,
          :max_cameras_per_slice,
          RuntimeEnv.app_env_int(
            :camera_index_materializer_max_cameras_per_slice,
            @max_cameras_per_slice,
            1
          ),
          1
        ),
      max_workers:
        option_int(
          opts,
          :max_workers,
          RuntimeEnv.app_env_int(:camera_index_materializer_max_workers, @max_workers, 1),
          1
        ),
      max_workers_per_volume:
        option_int(
          opts,
          :max_workers_per_volume,
          RuntimeEnv.app_env_int(
            :camera_index_materializer_max_workers_per_volume,
            @max_workers_per_volume,
            1
          ),
          1
        ),
      retry_delay_ms: option_int(opts, :retry_delay_ms, @retry_delay_ms, 0),
      worker_pool: [],
      active_workers: 0,
      last_worker_count: 0,
      last_worker_limit: 0,
      last_worker_per_volume_limit: 0,
      flushes: 0,
      failures: 0,
      materialized_cameras: 0,
      enqueued_volume_cameras: 0,
      upserted_hours: 0,
      added_hours: 0,
      updated_hours: 0,
      deleted_hours: 0,
      fallback_hour_reads: 0,
      fallback_hour_misses: 0,
      delta_hour_snapshots: 0,
      missing_hour_summaries: 0,
      camera_index_apply_last_ms: 0,
      camera_index_apply_p50_ms: 0,
      camera_index_apply_p95_ms: 0,
      camera_index_apply_max_ms: 0,
      camera_index_apply_ms_total: 0,
      camera_index_apply_samples: [],
      camera_index_apply_sample_count: 0,
      last_flush_ms: 0,
      max_flush_ms: 0,
      flush_ms_total: 0,
      last_lag_ms: 0,
      max_lag_ms: 0,
      lag_ms_total: 0,
      camera_index_load_last_ms: 0,
      camera_index_load_max_ms: 0,
      camera_index_load_ms_total: 0,
      camera_index_build_last_ms: 0,
      camera_index_build_max_ms: 0,
      camera_index_build_ms_total: 0,
      camera_index_encode_last_ms: 0,
      camera_index_encode_max_ms: 0,
      camera_index_encode_ms_total: 0,
      camera_index_write_last_ms: 0,
      camera_index_write_max_ms: 0,
      camera_index_write_ms_total: 0,
      camera_index_rename_last_ms: 0,
      camera_index_rename_max_ms: 0,
      camera_index_rename_ms_total: 0,
      camera_index_cache_last_ms: 0,
      camera_index_cache_max_ms: 0,
      camera_index_cache_ms_total: 0,
      last_slice_size: 0,
      last_slice_remaining: 0,
      last_slice_oldest_age_ms: 0,
      last_slice_avg_age_ms: 0,
      last_slice_newest_age_ms: 0,
      last_cursor_from: nil,
      last_cursor_to: nil,
      last_cursor_total: 0,
      last_cursor: nil,
      dirty_journal_replayed_cameras: Map.get(replay_stats, :pendingCameras, 0),
      dirty_journal_replayed_hours: Map.get(replay_stats, :pendingHours, 0)
    }

    {:ok, state |> write_cached_stats() |> schedule_materialize(0)}
  end

  @impl true
  def terminate(_reason, state) do
    stop_worker_pool(Map.get(state, :worker_pool, []))
    :ok
  end

  @impl true
  def handle_call({:enqueue, changes}, _from, state) when is_list(changes) do
    {:reply, cache_compat_changes(changes), state}
  end

  def handle_call(:flush, _from, state) do
    state = cancel_timer(state)

    case state.enabled do
      false ->
        {:reply, :ok, state |> write_cached_stats() |> maybe_hibernate()}

      _true ->
        case flush_pending(state) do
          {:ok, state} ->
            {:reply, :ok, state |> write_cached_stats() |> schedule_next() |> maybe_hibernate()}

          {{:error, _reason} = error, state} ->
            {:reply, error,
             state
             |> Map.update!(:failures, &(&1 + 1))
             |> write_cached_stats()
             |> schedule_retry()}
        end
    end
  end

  def handle_call(:drain_once, _from, state) do
    state = cancel_timer(state)

    case state.enabled do
      false ->
        {:reply, :ok, state |> write_cached_stats() |> maybe_hibernate()}

      _true ->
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
  def handle_cast({:enqueue, changes}, state) when is_list(changes) do
    _ = cache_compat_changes(changes)
    {:noreply, state}
  end

  def handle_cast({:update_runtime, updates}, state) when is_map(updates) do
    {:noreply, apply_runtime_updates(state, updates)}
  end

  @impl true
  def handle_info(:materialize, state) do
    state = %{state | timer_ref: nil}

    case state.enabled do
      false ->
        {:noreply, state |> write_cached_stats() |> maybe_hibernate()}

      _true ->
        case materialize_slice(state) do
          {:ok, state} ->
            {:noreply, state |> write_cached_stats() |> schedule_next() |> maybe_hibernate()}

          {{:error, reason}, state} ->
            Logger.warning("camera index materializer failed reason=#{inspect(reason)}")

            {:noreply,
             state
             |> Map.update!(:failures, &(&1 + 1))
             |> write_cached_stats()
             |> schedule_retry()}
        end
    end
  end

  def handle_info({:DOWN, monitor_ref, :process, _pid, reason}, state) do
    case drop_worker_by_monitor(state, monitor_ref) do
      {:ok, state} ->
        Logger.warning(
          "camera index materializer worker stopped outside slice reason=#{inspect(reason)}"
        )

        {:noreply, state |> write_cached_stats() |> maybe_hibernate()}

      :unknown ->
        {:noreply, state}
    end
  end

  defp replay_dirty_journal do
    case Store.get() do
      %Config{} = config ->
        config
        |> Config.storage_volumes()
        |> CameraIndexDirtyJournal.replay_volumes()

      _missing_config ->
        %{pendingCameras: 0, pendingHours: 0}
    end
  rescue
    error ->
      Logger.warning("camera index dirty journal replay failed reason=#{inspect(error)}")
      %{pendingCameras: 0, pendingHours: 0}
  catch
    kind, reason ->
      Logger.warning(
        "camera index dirty journal replay failed kind=#{inspect(kind)} reason=#{inspect(reason)}"
      )

      %{pendingCameras: 0, pendingHours: 0}
  end

  defp public_stats(state) do
    pending = CameraIndexActualStateCache.stats(materializable_only?: true)
    native_pending = native_intent_pending_stats()

    %{
      running: true,
      enabled: state.enabled,
      pending: pending.pending_cameras + native_pending.pending_groups,
      pendingCameras: pending.pending_cameras + native_pending.pending_groups,
      pendingUpserts: pending.pending_upserts + native_pending.pending_upserts,
      pendingDeletes: pending.pending_deletes + native_pending.pending_deletes,
      oldestPendingAgeMs: max(pending.oldest_pending_age_ms, native_pending.oldest_age_ms),
      flushDelayMs: 0,
      forceFlushMs: 0,
      idleDelayMs: state.idle_delay_ms,
      sliceDelayMs: state.slice_delay_ms,
      maxCamerasPerSlice: state.max_cameras_per_slice,
      maxWorkers: state.max_workers,
      maxWorkersPerVolume: state.max_workers_per_volume,
      activeWorkers: state.active_workers,
      lastWorkerCount: state.last_worker_count,
      lastWorkerLimit: state.last_worker_limit,
      lastWorkerPerVolumeLimit: state.last_worker_per_volume_limit,
      flushes: state.flushes,
      failures: state.failures,
      materializedCameras: state.materialized_cameras,
      enqueuedVolumeCameras: state.enqueued_volume_cameras,
      upsertedHours: state.upserted_hours,
      addedHours: state.added_hours,
      updatedHours: state.updated_hours,
      deletedHours: state.deleted_hours,
      fallbackHourReads: state.fallback_hour_reads,
      fallbackHourMisses: state.fallback_hour_misses,
      deltaHourSnapshots: state.delta_hour_snapshots,
      missingHourSummaries: state.missing_hour_summaries,
      cameraIndexApplyMs: state.camera_index_apply_last_ms,
      cameraIndexApplyP50Ms: state.camera_index_apply_p50_ms,
      cameraIndexApplyP95Ms: state.camera_index_apply_p95_ms,
      cameraIndexApplyMaxMs: state.camera_index_apply_max_ms,
      cameraIndexApplyTotalMs: state.camera_index_apply_ms_total,
      cameraIndexApplySamples: state.camera_index_apply_sample_count,
      lastFlushMs: state.last_flush_ms,
      maxFlushMs: state.max_flush_ms,
      flushMsTotal: state.flush_ms_total,
      lastLagMs: state.last_lag_ms,
      maxLagMs: state.max_lag_ms,
      lagMsTotal: state.lag_ms_total,
      cameraIndexLoadMs: state.camera_index_load_last_ms,
      cameraIndexLoadMaxMs: state.camera_index_load_max_ms,
      cameraIndexLoadTotalMs: state.camera_index_load_ms_total,
      cameraIndexBuildMs: state.camera_index_build_last_ms,
      cameraIndexBuildMaxMs: state.camera_index_build_max_ms,
      cameraIndexBuildTotalMs: state.camera_index_build_ms_total,
      cameraIndexEncodeMs: state.camera_index_encode_last_ms,
      cameraIndexEncodeMaxMs: state.camera_index_encode_max_ms,
      cameraIndexEncodeTotalMs: state.camera_index_encode_ms_total,
      cameraIndexWriteMs: state.camera_index_write_last_ms,
      cameraIndexWriteMaxMs: state.camera_index_write_max_ms,
      cameraIndexWriteTotalMs: state.camera_index_write_ms_total,
      cameraIndexRenameMs: state.camera_index_rename_last_ms,
      cameraIndexRenameMaxMs: state.camera_index_rename_max_ms,
      cameraIndexRenameTotalMs: state.camera_index_rename_ms_total,
      cameraIndexCacheMs: state.camera_index_cache_last_ms,
      cameraIndexCacheMaxMs: state.camera_index_cache_max_ms,
      cameraIndexCacheTotalMs: state.camera_index_cache_ms_total,
      lastSliceSize: state.last_slice_size,
      lastSliceRemaining: state.last_slice_remaining,
      lastSliceOldestAgeMs: state.last_slice_oldest_age_ms,
      lastSliceAvgAgeMs: state.last_slice_avg_age_ms,
      lastSliceNewestAgeMs: state.last_slice_newest_age_ms,
      lastCursorFrom: state.last_cursor_from,
      lastCursorTo: state.last_cursor_to,
      lastCursorTotal: state.last_cursor_total,
      lastCursor: public_cursor(state.last_cursor),
      dirtyJournalReplayedCameras: Map.get(state, :dirty_journal_replayed_cameras, 0),
      dirtyJournalReplayedHours: Map.get(state, :dirty_journal_replayed_hours, 0),
      nativeCidxQueue: native_intent_public_stats(),
      cidxIntentFlusher: CameraIndexIntentFlusher.stats()
    }
  end

  defp cached_stats do
    case :ets.whereis(@stats_table) do
      :undefined ->
        nil

      table ->
        case :ets.lookup(table, @stats_key) do
          [{@stats_key, stats}] when is_map(stats) -> refresh_pending_stats(stats)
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
      :max_workers,
      :max_workers_per_volume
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
        :max_workers,
        :max_workers_per_volume
      ])
      |> Enum.reduce(stats, fn
        {:enabled, value}, acc -> Map.put(acc, :enabled, value)
        {:idle_delay_ms, value}, acc -> Map.put(acc, :idleDelayMs, value)
        {:slice_delay_ms, value}, acc -> Map.put(acc, :sliceDelayMs, value)
        {:max_cameras_per_slice, value}, acc -> Map.put(acc, :maxCamerasPerSlice, value)
        {:max_workers, value}, acc -> Map.put(acc, :maxWorkers, value)
        {:max_workers_per_volume, value}, acc -> Map.put(acc, :maxWorkersPerVolume, value)
      end)

    :ets.insert(table, {@stats_key, patched})
    :ok
  end

  defp patch_cached_worker_activity(active_workers, max_workers) do
    table = ensure_stats_table()

    stats =
      case :ets.lookup(table, @stats_key) do
        [{@stats_key, stats}] when is_map(stats) -> stats
        _miss -> %{}
      end

    :ets.insert(
      table,
      {@stats_key,
       stats
       |> Map.put(:activeWorkers, active_workers)
       |> Map.put(:maxWorkers, max_workers)}
    )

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

  defp refresh_pending_stats(stats) do
    pending = CameraIndexActualStateCache.stats(materializable_only?: true)
    native_pending = native_intent_pending_stats()

    stats
    |> Map.put(:pending, pending.pending_cameras + native_pending.pending_groups)
    |> Map.put(:pendingCameras, pending.pending_cameras + native_pending.pending_groups)
    |> Map.put(:pendingUpserts, pending.pending_upserts + native_pending.pending_upserts)
    |> Map.put(:pendingDeletes, pending.pending_deletes + native_pending.pending_deletes)
    |> Map.put(:nativeCidxQueue, native_intent_public_stats())
    |> Map.put(
      :oldestPendingAgeMs,
      max(pending.oldest_pending_age_ms, native_pending.oldest_age_ms)
    )
  end

  defp flush_pending(state) do
    cycle = rotate_dirty_journal_cycle()
    started_ms = monotonic_ms()
    lag_ms = pending_lag_ms()
    native_max = native_intent_flush_limit(:all)

    with {:ok, native_stats, state, native_slice} <- apply_native_intents(native_max, state) do
      keys = CameraIndexActualStateCache.pending_keys(order: :oldest, materializable_only?: true)

      age_stats =
        merge_age_stats(
          CameraIndexActualStateCache.pending_key_age_stats(keys, materializable_only?: true),
          native_slice
        )

      case apply_delta_keys(keys, state) do
        {:ok, stats, state} ->
          finish_dirty_journal_cycle(cycle)

          stats = merge_apply_stats(native_stats, stats)

          {:ok,
           state
           |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
           |> record_slice_stats(
             native_slice.size + length(keys),
             native_slice.remaining,
             last_key_cursor(keys),
             cursor_window(keys, nil, keys),
             age_stats
           )}

        {{:error, _reason} = error, stats, state} ->
          stats = merge_apply_stats(native_stats, stats)

          {error,
           state
           |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
           |> record_slice_stats(
             native_slice.size + length(keys),
             native_slice.remaining,
             last_key_cursor(keys),
             cursor_window(keys, nil, keys),
             age_stats
           )}
      end
    else
      {{:error, _reason} = error, stats, state, native_slice} ->
        {error,
         state
         |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
         |> record_slice_stats(native_slice.size, native_slice.remaining, nil, {nil, nil, 0}, %{
           oldest_age_ms: native_slice.oldest_age_ms,
           avg_age_ms: native_slice.avg_age_ms,
           newest_age_ms: native_slice.newest_age_ms
         })}
    end
  end

  defp materialize_slice(state) do
    cycle = rotate_dirty_journal_cycle()
    started_ms = monotonic_ms()
    lag_ms = pending_lag_ms()

    case apply_native_intents(state.max_cameras_per_slice, state) do
      {:ok, stats, state, native_slice} ->
        if native_slice.size > 0 do
          finish_dirty_journal_cycle(cycle)

          {:ok,
           state
           |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
           |> record_slice_stats(native_slice.size, native_slice.remaining, nil, {nil, nil, 0}, %{
             oldest_age_ms: native_slice.oldest_age_ms,
             avg_age_ms: native_slice.avg_age_ms,
             newest_age_ms: native_slice.newest_age_ms
           })}
        else
          materialize_beam_slice(state, cycle, started_ms, lag_ms)
        end

      {{:error, _reason} = error, stats, state, native_slice} ->
        {error,
         state
         |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
         |> record_slice_stats(native_slice.size, native_slice.remaining, nil, {nil, nil, 0}, %{
           oldest_age_ms: native_slice.oldest_age_ms,
           avg_age_ms: native_slice.avg_age_ms,
           newest_age_ms: native_slice.newest_age_ms
         })}
    end
  end

  defp materialize_beam_slice(state, cycle, started_ms, lag_ms) do
    pending_keys =
      CameraIndexActualStateCache.pending_keys(order: :oldest, materializable_only?: true)

    {batch, remaining, cursor_window} =
      materializer_slice(pending_keys, state.max_cameras_per_slice)

    age_stats =
      CameraIndexActualStateCache.pending_key_age_stats(batch, materializable_only?: true)

    # materializer_slice/2 already spreads this batch across volumes. Repeating
    # that grouping here shows up in the hot path at 1000+ cameras without
    # changing worker fairness.
    case apply_delta_keys(batch, state, interleaved?: true) do
      {:ok, stats, state} ->
        finish_dirty_journal_cycle(cycle)

        {:ok,
         state
         |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
         |> record_slice_stats(
           length(batch),
           remaining,
           last_key_cursor(batch),
           cursor_window,
           age_stats
         )}

      {{:error, _reason} = error, stats, state} ->
        {error,
         state
         |> record_flush_stats(stats, elapsed_ms(started_ms), lag_ms)
         |> record_slice_stats(
           length(batch),
           remaining,
           last_key_cursor(batch),
           cursor_window,
           age_stats
         )}
    end
  end

  defp apply_native_intents(max_groups, state) do
    case CameraIndexCidx.flush_native_intents(
           max_groups,
           state.max_workers,
           state.max_workers_per_volume
         ) do
      {:ok, [], queue_stats} ->
        {:ok, empty_apply_stats(), state, empty_native_slice(queue_stats)}

      {:ok, results, queue_stats} ->
        {stats, errors} =
          Enum.reduce(results, {empty_apply_stats(), []}, fn
            {:ok, result}, {stats, errors} ->
              result_stats = native_intent_result_stats(result)

              stats =
                stats
                |> merge_apply_stats(result_stats)
                |> maybe_enqueue_volume_delta_from_native(result)

              {stats, errors}

            {:error, request, reason}, {stats, errors} ->
              {stats, [{request, reason} | errors]}
          end)

        worker_limit = max(state.max_workers, 1)

        stats =
          stats
          |> Map.put(:worker_count, min(length(results), worker_limit))
          |> Map.put(:worker_limit, worker_limit)
          |> Map.put(:worker_per_volume_limit, max(state.max_workers_per_volume, 1))

        slice = native_slice_from_results(results, queue_stats)

        if errors == [] do
          {:ok, stats, state, slice}
        else
          {{:error, {:native_cidx_intent_failed, length(errors)}}, stats, state, slice}
        end

      :unavailable ->
        {:ok, empty_apply_stats(), state, empty_native_slice()}

      {:error, reason} ->
        {{:error, reason}, empty_apply_stats(), state, empty_native_slice()}

      _other ->
        {:ok, empty_apply_stats(), state, empty_native_slice()}
    end
  end

  defp native_intent_flush_limit(:all) do
    case native_intent_pending_stats() do
      %{pending_groups: pending_groups} when pending_groups > 0 -> pending_groups
      _other -> 0
    end
  end

  defp native_intent_flush_limit(limit) when is_integer(limit), do: max(limit, 0)

  defp native_intent_pending_stats do
    case CameraIndexCidx.native_intent_stats() do
      {:ok, stats} ->
        %{
          pending_groups: Map.get(stats, :pending_groups, 0),
          pending_hours: Map.get(stats, :pending_hours, 0),
          pending_upserts: Map.get(stats, :pending_upserts, 0),
          pending_deletes: Map.get(stats, :pending_deletes, 0),
          oldest_age_ms: Map.get(stats, :oldest_age_ms, 0)
        }

      _other ->
        %{
          pending_groups: 0,
          pending_hours: 0,
          pending_upserts: 0,
          pending_deletes: 0,
          oldest_age_ms: 0
        }
    end
  end

  defp native_intent_public_stats do
    case CameraIndexCidx.native_intent_stats() do
      {:ok, stats} -> stats
      _other -> CameraIndexCidx.empty_native_intent_stats()
    end
  end

  defp native_intent_result_stats(result) when is_map(result) do
    %{
      materialized_cameras: 1,
      upserted_hours: Map.get(result, :upserted_hours, 0),
      added_hours: Map.get(result, :added_hours, 0),
      updated_hours: Map.get(result, :updated_hours, 0),
      deleted_hours: Map.get(result, :deleted_hours, 0),
      camera_summary: Map.get(result, :summary),
      camera_index_apply_last_ms: 0,
      camera_index_apply_ms_samples: []
    }
  end

  defp maybe_enqueue_volume_delta_from_native(stats, result) when is_map(result) do
    if Map.get(result, :skip_volume_index?, false) == true do
      stats
    else
      volume_id = Map.get(result, :volume_id)
      volume_root = Map.get(result, :volume_root)
      camera = Map.get(result, :camera)
      summary = Map.get(result, :summary)

      cond do
        not (is_binary(volume_id) and is_binary(volume_root) and is_binary(camera)) ->
          stats

        not native_volume_index_materialization_needed?(result) ->
          stats

        true ->
          action = volume_index_delta_action(%{camera_summary: summary})

          :ok =
            CameraIndexDurableStateCache.mark_volume_index_pending(
              volume_id,
              camera,
              volume_root,
              volume_index_delta_opts(action, summary)
            )

          TraceRegistry.event_for_object(
            %{volumeId: volume_id, camera: camera},
            :volume_materializer_enqueued,
            %{
              action: action,
              source: :native_camera_materializer,
              cameraIndexFlushes: 1
            }
          )

          Map.update(stats, :enqueued_volume_cameras, 1, &(&1 + 1))
      end
    end
  end

  defp maybe_enqueue_volume_delta_from_native(stats, _result), do: stats

  defp native_volume_index_materialization_needed?(result) when is_map(result) do
    Enum.any?(
      [:upserted_hours, :added_hours, :updated_hours, :deleted_hours],
      &(Map.get(result, &1, 0) > 0)
    )
  end

  defp empty_native_slice(queue_stats \\ %{}) do
    %{
      size: 0,
      remaining: Map.get(queue_stats, :pending_groups, 0),
      oldest_age_ms: 0,
      avg_age_ms: 0,
      newest_age_ms: 0
    }
  end

  defp native_slice_from_results(results, queue_stats) do
    now_ms = monotonic_ms()

    ages =
      results
      |> Enum.flat_map(fn
        {:ok, result} -> [Map.get(result, :queued_ms)]
        {:error, request, _reason} -> [Map.get(request, :queued_ms)]
        _other -> []
      end)
      |> Enum.filter(&is_integer/1)
      |> Enum.map(&max(now_ms - &1, 0))

    %{
      size: length(results),
      remaining: Map.get(queue_stats, :pending_groups, 0),
      oldest_age_ms: Enum.max(ages, fn -> 0 end),
      avg_age_ms: avg_int(ages),
      newest_age_ms: Enum.min(ages, fn -> 0 end)
    }
  end

  defp merge_age_stats(beam_stats, native_slice) do
    %{
      oldest_age_ms:
        max(Map.get(beam_stats, :oldest_age_ms, 0), Map.get(native_slice, :oldest_age_ms, 0)),
      avg_age_ms: max(Map.get(beam_stats, :avg_age_ms, 0), Map.get(native_slice, :avg_age_ms, 0)),
      newest_age_ms:
        max(Map.get(beam_stats, :newest_age_ms, 0), Map.get(native_slice, :newest_age_ms, 0))
    }
  end

  defp avg_int([]), do: 0
  defp avg_int(values), do: div(Enum.sum(values), max(length(values), 1))

  defp apply_delta_keys(keys, state, opts \\ []) when is_list(keys) do
    config = Store.get()

    keys =
      if Keyword.get(opts, :interleaved?, false) do
        keys
      else
        interleave_keys_by_volume(keys)
      end

    worker_limit = max(state.max_workers, 1)
    chunks = worker_key_chunks(keys, worker_limit)
    worker_count = length(chunks)

    base_stats =
      empty_apply_stats()
      |> Map.put(:worker_count, worker_count)
      |> Map.put(:worker_limit, worker_limit)

    {workers, state} = ensure_worker_pool(state, worker_limit)
    active_workers = workers |> Enum.take(worker_count)

    patch_cached_worker_activity(worker_count, worker_limit)

    try do
      if chunks == [] do
        {:ok, base_stats, state}
      else
        {result, stats, state} =
          active_workers
          |> Enum.zip(chunks)
          |> dispatch_worker_chunks(config)
          |> await_worker_results(state, base_stats)

        case result do
          nil -> {:ok, stats, state}
          error -> {error, stats, state}
        end
      end
    after
      patch_cached_worker_activity(0, worker_limit)
    end
  end

  defp dispatch_worker_chunks(assignments, %Config{} = config) do
    # Keep materializer workers alive across slices. Camera deltas arrive often
    # and each slice is small, so recreating Task.async_stream workers here shows
    # up as BEAM scheduler/reduction churn while not changing IO fairness.
    Enum.reduce(assignments, %{}, fn {worker, chunk}, pending ->
      request_ref = make_ref()

      send(
        worker.pid,
        {:camera_index_materializer_apply_chunk, self(), request_ref, config, chunk}
      )

      Map.put(pending, request_ref, worker)
    end)
  end

  defp await_worker_results(pending, state, stats) when map_size(pending) == 0,
    do: {nil, stats, state}

  defp await_worker_results(pending, state, stats) do
    receive do
      {:camera_index_materializer_worker_result, request_ref, worker_pid, result} ->
        case Map.pop(pending, request_ref) do
          {nil, pending} ->
            await_worker_results(pending, state, stats)

          {%{pid: ^worker_pid}, pending} ->
            {error, stats} = merge_worker_result(result, nil, stats)
            await_worker_results_with_error(pending, state, error, stats)

          {_worker, pending} ->
            await_worker_results(pending, state, stats)
        end

      {:DOWN, monitor_ref, :process, _pid, reason} ->
        {worker, state} = pop_worker_by_monitor(state, monitor_ref)

        case pending_request_for_worker(pending, worker) do
          {nil, pending} ->
            await_worker_results(pending, state, stats)

          {request_ref, pending} ->
            error = {:error, {:camera_index_materializer_worker_exit, reason}}
            _ = request_ref
            await_worker_results_with_error(pending, state, error, stats)
        end
    end
  end

  defp await_worker_results_with_error(pending, state, error, stats) when map_size(pending) == 0,
    do: {error, stats, state}

  defp await_worker_results_with_error(pending, state, error, stats) do
    receive do
      {:camera_index_materializer_worker_result, request_ref, worker_pid, result} ->
        case Map.pop(pending, request_ref) do
          {nil, pending} ->
            await_worker_results_with_error(pending, state, error, stats)

          {%{pid: ^worker_pid}, pending} ->
            {_ignored_error, stats} = merge_worker_result(result, error, stats)
            await_worker_results_with_error(pending, state, error, stats)

          {_worker, pending} ->
            await_worker_results_with_error(pending, state, error, stats)
        end

      {:DOWN, monitor_ref, :process, _pid, _reason} ->
        {worker, state} = pop_worker_by_monitor(state, monitor_ref)
        {_request_ref, pending} = pending_request_for_worker(pending, worker)
        await_worker_results_with_error(pending, state, error, stats)
    end
  end

  defp merge_worker_result({:ok, worker_stats}, error, acc) do
    {error, merge_apply_stats(acc, worker_stats)}
  end

  defp merge_worker_result({{:error, reason}, worker_stats}, nil, acc) do
    {{:error, reason}, merge_apply_stats(acc, worker_stats)}
  end

  defp merge_worker_result({{:error, _reason}, worker_stats}, error, acc) do
    {error, merge_apply_stats(acc, worker_stats)}
  end

  defp merge_worker_result({:error, reason}, nil, acc), do: {{:error, reason}, acc}
  defp merge_worker_result({:error, _reason}, error, acc), do: {error, acc}

  defp pending_request_for_worker(pending, nil), do: {nil, pending}

  defp pending_request_for_worker(pending, %{pid: pid}) do
    case Enum.find(pending, fn {_request_ref, worker} -> worker.pid == pid end) do
      {request_ref, _worker} -> {request_ref, Map.delete(pending, request_ref)}
      nil -> {nil, pending}
    end
  end

  defp ensure_worker_pool(state, worker_limit) do
    worker_limit = max(worker_limit, 1)
    workers = Map.get(state, :worker_pool, [])
    current = length(workers)

    cond do
      current < worker_limit ->
        new_workers =
          (current + 1)..worker_limit
          |> Enum.map(&start_worker/1)

        workers = workers ++ new_workers
        {workers, %{state | worker_pool: workers}}

      current > worker_limit ->
        {keep, stop} = Enum.split(workers, worker_limit)
        stop_worker_pool(stop)
        {keep, %{state | worker_pool: keep}}

      true ->
        {workers, state}
    end
  end

  defp start_worker(worker_id) do
    parent = self()

    pid =
      spawn(fn ->
        parent_ref = Process.monitor(parent)
        camera_index_materializer_worker_loop(parent, parent_ref)
      end)

    %{id: worker_id, pid: pid, monitor_ref: Process.monitor(pid)}
  end

  defp camera_index_materializer_worker_loop(parent, parent_ref) do
    receive do
      {:camera_index_materializer_apply_chunk, ^parent, request_ref, %Config{} = config, chunk}
      when is_list(chunk) ->
        result = safe_apply_delta_key_chunk(config, chunk)
        send(parent, {:camera_index_materializer_worker_result, request_ref, self(), result})
        camera_index_materializer_worker_loop(parent, parent_ref)

      :stop ->
        :ok

      {:DOWN, ^parent_ref, :process, ^parent, _reason} ->
        :ok
    end
  end

  defp safe_apply_delta_key_chunk(%Config{} = config, chunk) when is_list(chunk) do
    try do
      apply_delta_key_chunk(config, chunk)
    catch
      kind, reason ->
        {:error, {:camera_index_materializer_worker_exit, {kind, reason}}}
    end
  end

  defp stop_worker_pool(workers) when is_list(workers) do
    Enum.each(workers, fn
      %{pid: pid, monitor_ref: monitor_ref} ->
        Process.demonitor(monitor_ref, [:flush])
        send(pid, :stop)

      _other ->
        :ok
    end)
  end

  defp drop_worker_by_monitor(state, monitor_ref) do
    case pop_worker_by_monitor(state, monitor_ref) do
      {nil, _state} -> :unknown
      {_worker, state} -> {:ok, state}
    end
  end

  defp pop_worker_by_monitor(state, monitor_ref) do
    workers = Map.get(state, :worker_pool, [])

    case Enum.split_with(workers, &(&1.monitor_ref != monitor_ref)) do
      {keep, [worker | rest]} -> {worker, %{state | worker_pool: keep ++ rest}}
      {_keep, []} -> {nil, state}
    end
  end

  defp apply_delta_key_chunk(%Config{} = config, keys) when is_list(keys) do
    keys
    |> CameraIndexActualStateCache.deltas(materializable_only?: true)
    |> Enum.group_by(&Map.get(&1, :volume_id))
    |> Enum.reduce({nil, empty_apply_stats()}, fn {_volume_id, deltas}, {error, acc} ->
      case apply_delta_batch(config, deltas) do
        {:ok, stats} ->
          {error, merge_apply_stats(acc, stats)}

        {:error, reason, stats} ->
          {error || {:error, reason}, merge_apply_stats(acc, stats)}

        {:error, reason} ->
          {error || {:error, reason}, acc}
      end
    end)
    |> case do
      {nil, stats} -> {:ok, stats}
      {error, stats} -> {error, stats}
    end
  end

  defp worker_key_chunks([], _worker_limit), do: []

  defp worker_key_chunks(keys, worker_limit) when is_list(keys) do
    worker_count = min(length(keys), max(worker_limit, 1))

    keys
    |> Enum.with_index()
    |> Enum.reduce(List.duplicate([], worker_count), fn {key, index}, chunks ->
      List.update_at(chunks, rem(index, worker_count), &[key | &1])
    end)
    |> Enum.map(&Enum.reverse/1)
    |> Enum.reject(&(&1 == []))
  end

  defp apply_delta(%Config{} = config, %{volume_id: volume_id, camera: camera} = delta)
       when is_binary(volume_id) and is_binary(camera) do
    volume = delta_volume(delta) || Config.storage_volume(config, volume_id)

    cond do
      delta.entries == [] ->
        {:ok, empty_apply_stats()}

      not match?(%Volume{}, volume) ->
        :ok = CameraIndexActualStateCache.ack_delta(volume_id, camera, delta.generation)
        {:ok, empty_apply_stats()}

      true ->
        started_ms = monotonic_ms()

        trace_camera_delta(delta, :camera_materializer_started, %{
          generation: delta.generation,
          entries: length(delta.entries)
        })

        case do_apply_delta(volume, camera, delta) do
          {:ok, stats} ->
            apply_ms = elapsed_ms(started_ms)

            stats =
              stats
              |> Map.update(:camera_index_apply_ms_samples, [apply_ms], fn samples ->
                [apply_ms | List.wrap(samples)]
              end)
              |> Map.put(:camera_index_apply_last_ms, apply_ms)
              |> then(&maybe_enqueue_volume_delta(volume, camera, delta, &1))

            :ok = CameraIndexActualStateCache.ack_delta(volume_id, camera, delta.generation)

            trace_camera_delta(delta, :camera_materializer_applied, %{
              generation: delta.generation,
              applyMs: apply_ms,
              upsertedHours: Map.get(stats, :upserted_hours, 0),
              addedHours: Map.get(stats, :added_hours, 0),
              updatedHours: Map.get(stats, :updated_hours, 0),
              deletedHours: Map.get(stats, :deleted_hours, 0),
              cameraIndexFlushes: Map.get(stats, :camera_index_flushes, 0),
              enqueuedVolumeCameras: Map.get(stats, :enqueued_volume_cameras, 0)
            })

            {:ok, stats}

          {:error, _reason} = error ->
            trace_camera_delta(delta, :camera_materializer_failed, %{
              generation: delta.generation,
              reason: inspect(error)
            })

            error

          :error ->
            trace_camera_delta(delta, :camera_materializer_failed, %{
              generation: delta.generation,
              reason: "camera_index_materializer_failed"
            })

            {:error, :camera_index_materializer_failed}
        end
    end
  end

  defp apply_delta(_config, _delta), do: {:ok, empty_apply_stats()}

  defp apply_delta_batch(%Config{} = config, deltas) when is_list(deltas) do
    {pending, immediate_error, immediate_stats} =
      Enum.reduce(deltas, {[], nil, empty_apply_stats()}, fn delta, {pending, error, stats} ->
        case prepare_delta_application(config, delta) do
          {:apply, request} ->
            {[request | pending], error, stats}

          {:ok, delta_stats} ->
            {pending, error, merge_apply_stats(stats, delta_stats)}

          {:error, reason} ->
            {pending, error || {:error, reason}, stats}
        end
      end)

    pending = Enum.reverse(pending)

    {apply_error, apply_stats} =
      if pending == [] do
        {nil, empty_apply_stats()}
      else
        pending
        |> Enum.map(& &1.camera_index_request)
        # CameraIndexActualStateCache already coalesces materializer deltas by
        # {volume,camera}. Sending this through CameraIndexIntentFlusher adds a
        # second normalize/group/expand pass and an extra GenServer/Task hop on
        # the hot path without replacing any intents in normal materializer
        # slices.
        |> CameraIndex.apply_hour_changes_fast_batch_with_stats()
        |> Enum.zip(pending)
        |> Enum.reduce({nil, empty_apply_stats()}, fn {result, request}, {error, stats} ->
          case finish_delta_application(request, result) do
            {:ok, delta_stats} ->
              {error, merge_apply_stats(stats, delta_stats)}

            {:error, reason} ->
              {error || {:error, reason}, stats}
          end
        end)
      end

    stats = merge_apply_stats(immediate_stats, apply_stats)

    case immediate_error || apply_error do
      nil -> {:ok, stats}
      {:error, reason} -> {:error, reason, stats}
      reason -> {:error, reason, stats}
    end
  end

  defp apply_delta_batch(%Config{} = config, delta), do: apply_delta(config, delta)

  defp prepare_delta_application(
         %Config{} = config,
         %{volume_id: volume_id, camera: camera} = delta
       )
       when is_binary(volume_id) and is_binary(camera) do
    volume = delta_volume(delta) || Config.storage_volume(config, volume_id)

    cond do
      delta.entries == [] ->
        {:ok, empty_apply_stats()}

      not match?(%Volume{}, volume) ->
        :ok = CameraIndexActualStateCache.ack_delta(volume_id, camera, delta.generation)
        {:ok, empty_apply_stats()}

      true ->
        started_ms = monotonic_ms()

        trace_camera_delta(delta, :camera_materializer_started, %{
          generation: delta.generation,
          entries: length(delta.entries)
        })

        with {:ok, upserts, delete_hours, change_stats} <-
               current_hour_changes(volume, camera, delta.entries) do
          action_count = length(upserts) + MapSet.size(delete_hours)

          if action_count == 0 do
            stats =
              change_stats
              |> Map.put(:materialized_cameras, 1)

            :ok = CameraIndexActualStateCache.ack_delta(volume_id, camera, delta.generation)

            trace_camera_delta(delta, :camera_materializer_applied, %{
              generation: delta.generation,
              applyMs: elapsed_ms(started_ms),
              upsertedHours: 0,
              addedHours: 0,
              updatedHours: 0,
              deletedHours: 0,
              cameraIndexFlushes: 0,
              enqueuedVolumeCameras: 0
            })

            {:ok, stats}
          else
            {:apply,
             %{
               volume: volume,
               camera: camera,
               delta: delta,
               started_ms: started_ms,
               change_stats: change_stats,
               camera_index_request: %{
                 volume: volume,
                 camera: camera,
                 deleted_hour_keys: delete_hours,
                 updates: upserts,
                 opts: camera_index_opts(volume)
               }
             }}
          end
        else
          {:error, reason} ->
            trace_camera_delta(delta, :camera_materializer_failed, %{
              generation: delta.generation,
              reason: inspect(reason)
            })

            {:error, reason}
        end
    end
  end

  defp prepare_delta_application(_config, _delta), do: {:ok, empty_apply_stats()}

  defp finish_delta_application(
         %{volume: volume, camera: camera, delta: delta, started_ms: started_ms} = request,
         {:ok, camera_index, stats}
       ) do
    apply_ms = elapsed_ms(started_ms)
    camera_summary = Map.get(stats, :camera_summary) || CameraIndex.summary(camera_index)

    stats =
      request.change_stats
      |> merge_apply_stats(stats)
      |> Map.put(:camera_summary, camera_summary)
      |> Map.put(:materialized_cameras, 1)
      |> Map.put(:enqueued_volume_cameras, 0)
      |> Map.update(:camera_index_apply_ms_samples, [apply_ms], fn samples ->
        [apply_ms | List.wrap(samples)]
      end)
      |> Map.put(:camera_index_apply_last_ms, apply_ms)
      |> then(&maybe_enqueue_volume_delta(volume, camera, delta, &1))

    :ok = CameraIndexActualStateCache.ack_delta(volume.id, camera, delta.generation)

    trace_camera_delta(delta, :camera_materializer_applied, %{
      generation: delta.generation,
      applyMs: apply_ms,
      upsertedHours: Map.get(stats, :upserted_hours, 0),
      addedHours: Map.get(stats, :added_hours, 0),
      updatedHours: Map.get(stats, :updated_hours, 0),
      deletedHours: Map.get(stats, :deleted_hours, 0),
      cameraIndexFlushes: Map.get(stats, :camera_index_flushes, 0),
      enqueuedVolumeCameras: Map.get(stats, :enqueued_volume_cameras, 0)
    })

    {:ok, stats}
  end

  defp finish_delta_application(%{delta: delta}, {:error, reason}) do
    trace_camera_delta(delta, :camera_materializer_failed, %{
      generation: delta.generation,
      reason: inspect(reason)
    })

    {:error, reason}
  end

  defp finish_delta_application(%{delta: delta}, :error) do
    trace_camera_delta(delta, :camera_materializer_failed, %{
      generation: delta.generation,
      reason: "camera_index_materializer_failed"
    })

    {:error, :camera_index_materializer_failed}
  end

  defp delta_volume(%{volume_id: volume_id, entries: entries}) when is_binary(volume_id) do
    entries
    |> Enum.find_value(fn
      %{volume_root: root} when is_binary(root) -> %Volume{id: volume_id, root: root}
      _entry -> nil
    end)
  end

  defp delta_volume(_delta), do: nil

  defp trace_camera_delta(%{entries: entries} = delta, stage, attrs) when is_list(entries) do
    if TraceRegistry.enabled?() do
      # TraceRegistry also checks enabled?/0, but building one trace object per
      # hour delta is avoidable work on the materialization hot path.
      Enum.each(entries, fn entry ->
        TraceRegistry.event_for_object(
          %{
            volumeId: Map.get(entry, :volume_id) || Map.get(delta, :volume_id),
            camera: Map.get(entry, :camera) || Map.get(delta, :camera),
            hourKey: Map.get(entry, :hour_key),
            hourPath: Map.get(entry, :hour_path)
          },
          stage,
          Map.put(attrs, :entryState, Map.get(entry, :state))
        )
      end)
    end
  end

  defp trace_camera_delta(_delta, _stage, _attrs), do: :ok

  defp maybe_enqueue_volume_delta(%Volume{} = volume, camera, delta, stats)
       when is_binary(camera) and is_map(stats) do
    if volume_index_materialization_needed?(delta, stats) do
      action = volume_index_delta_action(stats)

      :ok =
        CameraIndexDurableStateCache.mark_volume_index_pending(
          volume.id,
          camera,
          volume.root,
          volume_index_delta_opts(action, Map.get(stats, :camera_summary))
        )

      TraceRegistry.event_for_object(
        %{volumeId: volume.id, camera: camera},
        :volume_materializer_enqueued,
        %{
          action: action,
          source: :camera_materializer,
          cameraIndexFlushes: Map.get(stats, :camera_index_flushes, 0)
        }
      )

      Map.update(stats, :enqueued_volume_cameras, 1, &(&1 + 1))
    else
      stats
    end
  end

  defp maybe_enqueue_volume_delta(_volume, _camera, _delta, stats), do: stats

  defp volume_index_delta_action(stats) when is_map(stats) do
    case Map.get(stats, :camera_summary) do
      summary when is_map(summary) ->
        if camera_summary_empty?(summary), do: :delete, else: :upsert

      _missing ->
        :unknown
    end
  end

  defp camera_summary_empty?(summary) when is_map(summary) do
    (Map.get(summary, :hour_count) || Map.get(summary, "hour_count") || 0) <= 0 and
      (Map.get(summary, :segment_count) || Map.get(summary, "segment_count") || 0) <= 0
  end

  defp volume_index_delta_opts(:upsert, summary) when is_map(summary),
    do: [action: :upsert, camera_summary: summary]

  defp volume_index_delta_opts(:delete, _summary), do: [action: :delete]

  defp volume_index_delta_opts(_action, summary) when is_map(summary),
    do: [camera_summary: summary]

  defp volume_index_delta_opts(_action, _summary), do: []

  defp volume_index_materialization_needed?(delta, stats) do
    not delta_skip_volume_index?(delta) and
      (Enum.any?(
         [:upserted_hours, :added_hours, :updated_hours, :deleted_hours, :camera_index_flushes],
         &(Map.get(stats, &1, 0) > 0)
       ) or Map.get(stats, :camera_index_write_last_ms, 0) > 0)
  end

  defp delta_skip_volume_index?(%{entries: entries}) when is_list(entries) and entries != [] do
    Enum.all?(entries, &Map.get(&1, :skip_volume_index?, false))
  end

  defp delta_skip_volume_index?(_delta), do: false

  defp do_apply_delta(%Volume{} = volume, camera, delta) do
    with {:ok, upserts, delete_hours, change_stats} <-
           current_hour_changes(volume, camera, delta.entries) do
      action_count = length(upserts) + MapSet.size(delete_hours)

      if action_count == 0 do
        {:ok,
         change_stats
         |> Map.put(:materialized_cameras, 1)}
      else
        case CameraIndex.apply_hour_changes_fast_with_stats(
               volume,
               camera,
               delete_hours,
               upserts,
               camera_index_opts(volume)
             ) do
          {:ok, camera_index, stats} ->
            camera_summary = Map.get(stats, :camera_summary) || CameraIndex.summary(camera_index)

            {:ok,
             change_stats
             |> merge_apply_stats(stats)
             |> Map.put(:camera_summary, camera_summary)
             |> Map.put(:materialized_cameras, 1)
             |> Map.put(:enqueued_volume_cameras, 0)}

          {:error, _reason} = error ->
            error

          :error ->
            {:error, :camera_index_apply_failed}
        end
      end
    end
  end

  defp current_hour_changes(%Volume{} = volume, camera, entries) when is_list(entries) do
    Enum.reduce_while(entries, {:ok, [], MapSet.new(), empty_apply_stats()}, fn entry,
                                                                                {:ok, upserts,
                                                                                 deletes, stats} ->
      case current_hour_change(volume, camera, entry) do
        {:ok, upsert, change_stats} ->
          {:cont, {:ok, [upsert | upserts], deletes, merge_apply_stats(stats, change_stats)}}

        {:deleted, hour_key, change_stats} ->
          {:cont,
           {:ok, upserts, MapSet.put(deletes, hour_key), merge_apply_stats(stats, change_stats)}}

        {:skip, change_stats} ->
          {:cont, {:ok, upserts, deletes, merge_apply_stats(stats, change_stats)}}
      end
    end)
    |> case do
      {:ok, upserts, deletes, stats} ->
        {:ok, Enum.reverse(upserts), deletes, stats}

      {:error, _reason} = error ->
        error
    end
  end

  defp current_hour_change(
         %Volume{id: volume_id},
         camera,
         %{state: :deleted, hour_key: hour_key}
       )
       when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) do
    {:deleted, hour_key, empty_apply_stats()}
  end

  defp current_hour_change(
         %Volume{id: volume_id},
         camera,
         %{state: :present, hour_key: hour_key, hour_path: hour_path, hour_index: hour_index}
       )
       when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) and
              is_binary(hour_path) and is_map(hour_index) do
    {:ok, hour_upsert(camera, hour_key, hour_path, hour_index),
     empty_apply_stats() |> Map.put(:delta_hour_snapshots, 1)}
  end

  defp current_hour_change(
         %Volume{id: volume_id},
         camera,
         %{state: :present, hour_key: hour_key, hour_path: hour_path}
       )
       when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) and
              is_binary(hour_path) do
    {:skip, empty_apply_stats() |> Map.put(:missing_hour_summaries, 1)}
  end

  defp current_hour_change(_volume, _camera, _entry),
    do: {:skip, empty_apply_stats()}

  defp hour_upsert(camera, hour_key, hour_path, hour_index) do
    %{
      camera: camera,
      hour_key: hour_key,
      hour_path: hour_path,
      hour_index:
        hour_index
        |> Map.put_new(:camera, camera)
        |> Map.put_new(:hour_key, hour_key)
        |> Map.put_new(:hour_path, hour_path)
    }
  end

  defp camera_index_opts(%Volume{} = volume) do
    [
      writer_id: HourIndex.writer_id_for_volume(volume),
      hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
      io_lane: :camera_index_materializer,
      io_volume: volume,
      load_writer_only: true,
      validate_loaded_placements: false,
      compression_level: 0,
      clear_reader_cache: false,
      trusted_single_camera_updates?: true
    ]
  end

  defp hour_index_summary_opts(%Volume{} = volume) do
    [
      hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
      io_lane: :camera_index_materializer,
      io_volume: volume,
      load_writer_only: false,
      validate_loaded_segments: false,
      fingerprint_dir_stat: false,
      fingerprint_samples: false
    ]
  end

  defp record_flush_stats(state, stats, elapsed_ms, lag_ms) do
    state
    |> Map.update!(:flushes, &(&1 + 1))
    |> Map.update!(:materialized_cameras, &(&1 + Map.get(stats, :materialized_cameras, 0)))
    |> Map.update!(:enqueued_volume_cameras, &(&1 + Map.get(stats, :enqueued_volume_cameras, 0)))
    |> Map.update!(:upserted_hours, &(&1 + Map.get(stats, :upserted_hours, 0)))
    |> Map.update!(:added_hours, &(&1 + Map.get(stats, :added_hours, 0)))
    |> Map.update!(:updated_hours, &(&1 + Map.get(stats, :updated_hours, 0)))
    |> Map.update!(:deleted_hours, &(&1 + Map.get(stats, :deleted_hours, 0)))
    |> Map.update!(:fallback_hour_reads, &(&1 + Map.get(stats, :fallback_hour_reads, 0)))
    |> Map.update!(:fallback_hour_misses, &(&1 + Map.get(stats, :fallback_hour_misses, 0)))
    |> Map.update!(:delta_hour_snapshots, &(&1 + Map.get(stats, :delta_hour_snapshots, 0)))
    |> Map.update!(:missing_hour_summaries, &(&1 + Map.get(stats, :missing_hour_summaries, 0)))
    |> Map.put(:last_worker_count, Map.get(stats, :worker_count, 0))
    |> Map.put(:last_worker_limit, Map.get(stats, :worker_limit, state.max_workers))
    |> Map.put(
      :last_worker_per_volume_limit,
      Map.get(stats, :worker_per_volume_limit, state.max_workers_per_volume)
    )
    |> Map.put(:last_flush_ms, elapsed_ms)
    |> Map.update!(:max_flush_ms, &max(&1, elapsed_ms))
    |> Map.update!(:flush_ms_total, &(&1 + elapsed_ms))
    |> Map.put(:last_lag_ms, lag_ms)
    |> Map.update!(:max_lag_ms, &max(&1, lag_ms))
    |> Map.update!(:lag_ms_total, &(&1 + lag_ms))
    |> record_timing_stats(stats, :camera_index_load)
    |> record_timing_stats(stats, :camera_index_build)
    |> record_timing_stats(stats, :camera_index_encode)
    |> record_timing_stats(stats, :camera_index_write)
    |> record_timing_stats(stats, :camera_index_rename)
    |> record_timing_stats(stats, :camera_index_cache)
    |> record_camera_index_apply_stats(stats)
  end

  defp record_camera_index_apply_stats(state, stats) do
    new_samples = List.wrap(Map.get(stats, :camera_index_apply_ms_samples, []))

    if new_samples == [] do
      state
    else
      samples =
        (new_samples ++ state.camera_index_apply_samples)
        |> Enum.take(@apply_ms_sample_limit)

      %{
        state
        | camera_index_apply_last_ms:
            Map.get(stats, :camera_index_apply_last_ms, hd(new_samples)),
          camera_index_apply_p50_ms: percentile_ms(samples, 50),
          camera_index_apply_p95_ms: percentile_ms(samples, 95),
          camera_index_apply_max_ms: Enum.max(samples, fn -> 0 end),
          camera_index_apply_ms_total: state.camera_index_apply_ms_total + Enum.sum(new_samples),
          camera_index_apply_samples: samples,
          camera_index_apply_sample_count:
            state.camera_index_apply_sample_count + length(new_samples)
      }
    end
  end

  defp record_timing_stats(state, stats, prefix) do
    last_key = :"#{prefix}_last_ms"
    max_key = :"#{prefix}_max_ms"
    total_key = :"#{prefix}_ms_total"
    last_ms = Map.get(stats, last_key, 0)
    max_ms = Map.get(stats, max_key, last_ms)
    total_ms = Map.get(stats, total_key, last_ms)

    state
    |> Map.put(last_key, last_ms)
    |> Map.update!(max_key, &max(&1, max_ms))
    |> Map.update!(total_key, &(&1 + total_ms))
  end

  defp record_slice_stats(state, size, remaining, cursor, cursor_window, age_stats) do
    {cursor_from, cursor_to, cursor_total} = cursor_window

    %{
      state
      | last_slice_size: size,
        last_slice_remaining: remaining,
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
      materialized_cameras: 0,
      enqueued_volume_cameras: 0,
      upserted_hours: 0,
      added_hours: 0,
      updated_hours: 0,
      deleted_hours: 0,
      fallback_hour_reads: 0,
      fallback_hour_misses: 0,
      delta_hour_snapshots: 0,
      missing_hour_summaries: 0,
      worker_count: 0,
      worker_limit: 0,
      camera_index_apply_last_ms: 0,
      camera_index_apply_ms_samples: [],
      camera_index_load_last_ms: 0,
      camera_index_build_last_ms: 0,
      camera_index_encode_last_ms: 0,
      camera_index_write_last_ms: 0,
      camera_index_rename_last_ms: 0,
      camera_index_cache_last_ms: 0
    }
  end

  defp merge_apply_stats(left, right) do
    stats = %{
      materialized_cameras: sum_stat(left, right, :materialized_cameras),
      enqueued_volume_cameras: sum_stat(left, right, :enqueued_volume_cameras),
      upserted_hours: sum_stat(left, right, :upserted_hours),
      added_hours: sum_stat(left, right, :added_hours),
      updated_hours: sum_stat(left, right, :updated_hours),
      deleted_hours: sum_stat(left, right, :deleted_hours),
      fallback_hour_reads: sum_stat(left, right, :fallback_hour_reads),
      fallback_hour_misses: sum_stat(left, right, :fallback_hour_misses),
      delta_hour_snapshots: sum_stat(left, right, :delta_hour_snapshots),
      missing_hour_summaries: sum_stat(left, right, :missing_hour_summaries),
      worker_count: max_stat(left, right, :worker_count),
      worker_limit: max_stat(left, right, :worker_limit),
      camera_index_apply_last_ms: Map.get(right, :camera_index_apply_last_ms, 0),
      camera_index_apply_ms_samples:
        List.wrap(Map.get(left, :camera_index_apply_ms_samples, [])) ++
          List.wrap(Map.get(right, :camera_index_apply_ms_samples, []))
    }

    [
      :camera_index_load,
      :camera_index_build,
      :camera_index_encode,
      :camera_index_write,
      :camera_index_rename,
      :camera_index_cache
    ]
    |> Enum.reduce(stats, &merge_timing_stat(&2, left, right, &1))
  end

  defp sum_stat(left, right, key), do: Map.get(left, key, 0) + Map.get(right, key, 0)
  defp max_stat(left, right, key), do: max(Map.get(left, key, 0), Map.get(right, key, 0))

  defp merge_timing_stat(acc, left, right, prefix) do
    last_key = :"#{prefix}_last_ms"
    max_key = :"#{prefix}_max_ms"
    total_key = :"#{prefix}_ms_total"
    right_last = Map.get(right, last_key, 0)

    acc
    |> Map.put(last_key, right_last)
    |> Map.put(
      max_key,
      max(timing_max(left, max_key, last_key), timing_max(right, max_key, last_key))
    )
    |> Map.put(
      total_key,
      timing_total(left, total_key, last_key) + timing_total(right, total_key, last_key)
    )
  end

  defp timing_max(stats, max_key, last_key) when is_map(stats),
    do: Map.get(stats, max_key, Map.get(stats, last_key, 0))

  defp timing_total(stats, total_key, last_key) when is_map(stats),
    do: Map.get(stats, total_key, Map.get(stats, last_key, 0))

  defp percentile_ms([], _percent), do: 0

  defp percentile_ms(samples, percent) when is_integer(percent) do
    sorted = Enum.sort(samples)
    count = length(sorted)
    index = max(div(count * percent + 99, 100) - 1, 0)
    Enum.at(sorted, min(index, count - 1), 0)
  end

  defp normalize_changes(changes) when is_list(changes),
    do: Enum.flat_map(changes, &normalize_change/1)

  defp normalize_changes(change), do: normalize_change(change)

  defp normalize_change(%{volume: %Volume{} = volume, camera: camera} = change)
       when is_binary(camera) do
    [
      %{
        volume: volume,
        camera: camera,
        upserts: normalize_upserts(Map.get(change, :upserts, []), camera),
        delete_hours: MapSet.new(List.wrap(Map.get(change, :delete_hours, [])))
      }
    ]
  end

  defp normalize_change(_change), do: []

  defp normalize_upserts(upserts, camera) do
    upserts
    |> List.wrap()
    |> Enum.flat_map(fn
      %{hour_key: hour_key, hour_path: hour_path} = upsert
      when is_binary(hour_key) and is_binary(hour_path) ->
        [
          %{
            camera: Map.get(upsert, :camera, camera),
            hour_key: hour_key,
            hour_path: hour_path,
            hour_index: Map.get(upsert, :hour_index)
          }
        ]

      _other ->
        []
    end)
  end

  defp cache_compat_changes(changes) when is_list(changes) do
    Enum.each(changes, &cache_compat_change/1)
    :ok
  end

  defp cache_compat_change(%{volume: %Volume{} = volume, camera: camera} = change)
       when is_binary(camera) do
    opts = hour_index_summary_opts(volume)

    Enum.each(Map.get(change, :upserts, []), fn upsert ->
      opts =
        Keyword.merge(opts, camera: Map.get(upsert, :camera, camera), hour_key: upsert.hour_key)

      if is_map(upsert.hour_index) do
        hour_index =
          upsert.hour_index
          |> Map.put_new(:camera, Map.get(upsert, :camera, camera))
          |> Map.put_new(:hour_key, upsert.hour_key)
          |> Map.put_new(:hour_path, upsert.hour_path)

        HourIndexCache.put_latest(volume.id, upsert.hour_path, hour_index, opts)
      end
    end)

    Enum.each(MapSet.to_list(Map.get(change, :delete_hours, MapSet.new())), fn hour_key ->
      with {:ok, %{path: hour_path}} <-
             volume
             |> ArchiveStorage.camera_path(camera)
             |> StorageLayout.hour_dir_for_key(hour_key) do
        HourIndexCache.mark_latest_deleted(
          volume.id,
          hour_path,
          Keyword.merge(opts, camera: camera, hour_key: hour_key)
        )
      end
    end)
  end

  defp cache_compat_change(_change), do: :ok

  defp materializer_slice([], _limit), do: {[], 0, {0, 0, 0}}

  defp materializer_slice(keys, limit) do
    keys = interleave_keys_by_volume(keys)
    batch = Enum.take(keys, max(limit, 1))
    {batch, max(length(keys) - length(batch), 0), cursor_window(keys, 0, batch)}
  end

  defp interleave_keys_by_volume(keys) when is_list(keys) do
    {volume_order, groups} =
      Enum.reduce(keys, {[], %{}}, fn
        {volume_id, _camera} = key, {order, groups} when is_binary(volume_id) ->
          order =
            if Map.has_key?(groups, volume_id) do
              order
            else
              [volume_id | order]
            end

          {order, Map.update(groups, volume_id, [key], &[key | &1])}

        key, {order, groups} ->
          order =
            if Map.has_key?(groups, :unknown) do
              order
            else
              [:unknown | order]
            end

          {order, Map.update(groups, :unknown, [key], &[key | &1])}
      end)

    groups = Map.new(groups, fn {volume_id, keys} -> {volume_id, Enum.reverse(keys)} end)

    drain_interleaved_volumes(Enum.reverse(volume_order), groups, [])
  end

  defp drain_interleaved_volumes([], _groups, acc), do: Enum.reverse(acc)

  defp drain_interleaved_volumes(volume_order, groups, acc) do
    {next_order, groups, acc} =
      Enum.reduce(volume_order, {[], groups, acc}, fn volume_id, {next_order, groups, acc} ->
        case Map.get(groups, volume_id, []) do
          [key | rest] ->
            next_order = if rest == [], do: next_order, else: [volume_id | next_order]
            {next_order, Map.put(groups, volume_id, rest), [key | acc]}

          [] ->
            {next_order, groups, acc}
        end
      end)

    drain_interleaved_volumes(Enum.reverse(next_order), groups, acc)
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

  defp last_key_cursor([]), do: nil
  defp last_key_cursor(keys), do: List.last(keys)

  defp public_cursor({volume_id, camera}) do
    %{volumeId: volume_id, camera: camera}
  end

  defp public_cursor(_cursor), do: nil

  defp rotate_dirty_journal_cycle do
    case Store.get() do
      %Config{} = config ->
        config
        |> Config.storage_volumes()
        |> CameraIndexDirtyJournal.rotate_cycle()

      _missing_config ->
        empty_dirty_journal_cycle()
    end
  end

  defp finish_dirty_journal_cycle(%{files: files} = cycle) when is_list(files) and files != [] do
    CameraIndexDirtyJournal.finish_cycle(cycle)
  end

  defp finish_dirty_journal_cycle(_cycle), do: :ok

  defp empty_dirty_journal_cycle, do: %{files: [], keys: []}

  defp pending_lag_ms do
    pending = CameraIndexActualStateCache.stats(materializable_only?: true)
    native_pending = native_intent_pending_stats()

    max(pending.oldest_pending_age_ms, native_pending.oldest_age_ms)
  end

  defp schedule_next(state) do
    pending = CameraIndexActualStateCache.stats(materializable_only?: true)
    native_pending = native_intent_pending_stats()

    delay_ms =
      if pending.pending_cameras + native_pending.pending_groups > 0 do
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
    |> schedule_next()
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
