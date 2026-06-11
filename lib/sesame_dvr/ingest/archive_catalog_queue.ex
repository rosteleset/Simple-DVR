defmodule SesameDvr.Ingest.ArchiveCatalogQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.FallbackJournal
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache

  # Hour indexes are written by ArchiveIndexQueue on the ingest path. This queue
  # only coalesces HourIndex writes and refreshes HourIndexCache states. The
  # autonomous CameraIndex/VolumeIndex materializers read those states on their
  # own schedule. This queue must not rewrite upper indexes on every flush:
  # HourIndex is the durable source of truth, while the hierarchy can lag and
  # collapse many intermediate changes into one later materialization.
  # The update threshold is per shard; a value of 1000 means each catalog shard
  # may coalesce 1000 distinct dirty hours before it hands off, not 1000 divided
  # by the shard count.
  @catalog_flush_delay_ms 10 * 60 * 1_000
  @catalog_force_flush_ms 20 * 60 * 1_000
  @catalog_flush_max_updates 1_000
  @catalog_flush_max_cameras 25
  # VolumeIndex is a volume-level summary used to avoid broad scans. CameraIndex
  # and HourIndex are the source of truth, so this interval is retained only for
  # runtime compatibility with older controls.
  @volume_index_flush_ms 60 * 60 * 1_000
  @retry_delay_ms 5_000
  @catalog_writer_cache_ttl_ms 5 * 60 * 1_000
  @catalog_flush_priority_max_cameras 2_048
  @catalog_flush_delay_env "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS"
  @catalog_force_flush_env "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS"
  @catalog_flush_max_updates_env "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_UPDATES"
  @catalog_flush_max_cameras_env "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_CAMERAS"
  @volume_index_flush_env "SESAME_DVR_ARCHIVE_INDEX_VOLUME_FLUSH_MS"
  # This queue is intentionally sharded. A 32 MB per-shard idle heap is fine for
  # one process but can leave roughly gigabytes of stale batch terms resident
  # after startup/reconnect bursts. Shrink after catalog flushes at a lower
  # threshold; flushes are already delayed and off the segment commit path.
  @heap_shrink_threshold_bytes 8 * 1024 * 1024
  @heap_shrink_interval_ms 60_000
  @default_shard_count 64
  @shard_count_env :archive_catalog_queue_shards
  @hour_index_cache_table :sesame_dvr_storage_hour_index_cache
  @hour_index_cache_delta_table :sesame_dvr_storage_hour_index_cache_camera_delta
  @runtime_update_keys [
    :enabled,
    :catalog_flush_delay_ms,
    :catalog_force_flush_ms,
    :catalog_flush_max_updates,
    :catalog_flush_max_cameras,
    :volume_index_flush_ms
  ]

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  def pid do
    Process.whereis(__MODULE__)
  end

  def pid_for_update(catalog_update) do
    catalog_update
    |> catalog_update_shard_index(shard_count())
    |> shard_name()
    |> Process.whereis()
    |> case do
      pid when is_pid(pid) -> pid
      nil -> pid()
    end
  end

  def enqueue(catalog_updates) when is_list(catalog_updates) do
    case pid() do
      nil ->
        {:error, :not_running}

      _pid ->
        catalog_updates
        |> Enum.group_by(&catalog_update_shard_index(&1, shard_count()))
        |> Enum.each(fn {shard_index, updates} ->
          cast_shard(shard_index, {:enqueue, updates})
        end)

        :ok
    end
  end

  def flush(timeout_or_opts \\ 30_000)

  def flush(opts) when is_list(opts) do
    timeout = Keyword.get(opts, :timeout, 30_000)
    flush(timeout, opts)
  end

  def flush(timeout) do
    flush(timeout, [])
  end

  def flush(timeout, opts) when is_list(opts) do
    source = Keyword.get(opts, :source, :archive_catalog_queue_flush)

    case running_shards() do
      [] ->
        :ok

      shards ->
        shards
        |> call_shards(:flush, timeout, &shard_flush_fallback/2, source)
        |> Enum.find(fn
          :ok -> false
          {:error, _reason} -> true
          _other -> true
        end)
        |> case do
          nil -> :ok
          {:error, _reason} = error -> error
          other -> {:error, other}
        end
    end
  end

  def request_flush do
    case running_shards() do
      [] ->
        :ok

      shards ->
        Enum.each(shards, fn {_index, pid} -> GenServer.cast(pid, :request_flush) end)
        :ok
    end
  end

  def prioritize_cameras(cameras) when is_list(cameras) do
    camera_names = normalize_priority_camera_names(cameras)

    if camera_names == [] do
      :ok
    else
      case running_shards() do
        [] ->
          :ok

        shards ->
          Enum.each(shards, fn {_index, pid} ->
            GenServer.cast(pid, {:prioritize_cameras, camera_names})
          end)

          :ok
      end
    end
  end

  def stats(timeout_or_opts \\ 5_000)

  def stats(opts) when is_list(opts) do
    timeout = Keyword.get(opts, :timeout, 5_000)
    stats(timeout, opts)
  end

  def stats(timeout) do
    stats(timeout, [])
  end

  def stats(timeout, opts) when is_list(opts) do
    source = Keyword.get(opts, :source, :archive_catalog_queue_stats)

    case running_shards() do
      [] ->
        %{pending: 0, running: false}

      shards ->
        shards
        |> call_shards(
          :stats,
          timeout,
          &shard_stats_fallback/2,
          source
        )
        |> aggregate_stats()
    end
  end

  def update_runtime(updates, timeout \\ 5_000) when is_map(updates) do
    updates = Map.take(updates, @runtime_update_keys)

    case running_shards() do
      [] ->
        {:error, :not_running}

      shards ->
        shards
        |> call_shards(
          {:update_runtime, updates},
          timeout,
          fn _index, _pid -> {:error, :timeout} end,
          :archive_catalog_queue_update_runtime
        )
        |> Enum.find(fn
          :ok -> false
          {:error, _reason} -> true
          _other -> true
        end)
        |> case do
          nil -> :ok
          {:error, _reason} = error -> error
          other -> {:error, other}
        end
    end
  end

  @impl true
  def init(opts) do
    shard_index = option_ms(opts, :shard_index, 0, 0)
    shard_count = option_ms(opts, :shard_count, shard_count(), 1)

    volume_index_flush_ms =
      option_ms(
        opts,
        :volume_index_flush_ms,
        env_int(@volume_index_flush_env, @volume_index_flush_ms),
        0
      )

    Process.flag(:trap_exit, shard_index == 0)

    {:ok,
     %{
       shard_index: shard_index,
       shard_count: shard_count,
       auxiliary_shards: maybe_start_auxiliary_shards(opts, shard_index, shard_count),
       catalog_updates: %{},
       catalog_flush_cursor_key: nil,
       catalog_flush_priority_cameras: [],
       timer_ref: nil,
       dirty_since_ms: nil,
       flush_task_pid: nil,
       flush_task_ref: nil,
       flush_inflight_updates: %{},
       flush_inflight_include_volume_index?: false,
       flush_inflight_partial?: false,
       flush_inflight_remaining_updates?: false,
       flush_inflight_started_ms: nil,
       enabled:
         option_bool(
           opts,
           :enabled,
           RuntimeEnv.app_env_bool(:archive_catalog_queue_enabled, true)
         ),
       flush_requested?: false,
       priority_flush_requested?: false,
       flush_waiters: [],
       upserted_hours: 0,
       added_hours: 0,
       updated_hours: 0,
       cache_updated_cameras: 0,
       cache_updated_hours: 0,
       catalog_flush_delay_ms:
         option_ms(
           opts,
           :catalog_flush_delay_ms,
           env_int(@catalog_flush_delay_env, @catalog_flush_delay_ms),
           0
         ),
       catalog_force_flush_ms:
         option_ms(
           opts,
           :catalog_force_flush_ms,
           env_int(@catalog_force_flush_env, @catalog_force_flush_ms),
           0
         ),
       catalog_flush_max_updates:
         option_ms(
           opts,
           :catalog_flush_max_updates,
           env_int(@catalog_flush_max_updates_env, @catalog_flush_max_updates),
           0
         ),
       catalog_flush_max_cameras:
         option_ms(
           opts,
           :catalog_flush_max_cameras,
           env_int(@catalog_flush_max_cameras_env, @catalog_flush_max_cameras),
           0
         ),
       volume_index_flush_ms: volume_index_flush_ms,
       last_volume_index_flush_ms:
         initial_volume_index_flush_ms(
           System.monotonic_time(:millisecond),
           volume_index_flush_ms,
           shard_index,
           shard_count
         ),
       retry_delay_ms: option_ms(opts, :retry_delay_ms, @retry_delay_ms, 0),
       flushes: 0,
       last_flush_ms: 0,
       max_flush_ms: 0,
       flush_ms_total: 0,
       last_lock_wait_ms: 0,
       max_lock_wait_ms: 0,
       lock_wait_ms_total: 0,
       last_write_ms: 0,
       max_write_ms: 0,
       write_ms_total: 0,
       camera_index_flushes: 0,
       camera_index_last_ms: 0,
       camera_index_max_ms: 0,
       camera_index_ms_total: 0,
       camera_index_load_last_ms: 0,
       camera_index_load_max_ms: 0,
       camera_index_load_ms_total: 0,
       camera_index_compact_last_ms: 0,
       camera_index_compact_max_ms: 0,
       camera_index_compact_ms_total: 0,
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
       volume_index_flushes: 0,
       volume_index_last_ms: 0,
       volume_index_max_ms: 0,
       volume_index_ms_total: 0,
       volume_index_skipped: 0,
       failures: 0,
       last_heap_shrink_ms: nil,
       heap_shrink_timer_ref: nil
     }}
  end

  @impl true
  def terminate(_reason, state) do
    case pending_catalog_updates(state) do
      [] ->
        :ok

      updates ->
        updates =
          Enum.map(updates, &put_shard_writer_opts(&1, state, true))

        FileContract.flush_archive_catalog_updates(updates)
    end

    :ok
  end

  @impl true
  def handle_cast({:enqueue, []}, state), do: {:noreply, state}

  def handle_cast({:enqueue, catalog_updates}, state) when is_list(catalog_updates) do
    state =
      state
      |> merge_catalog_updates(catalog_updates)
      |> schedule_or_start_catalog_flush()

    noreply_after_enqueue(state)
  end

  def handle_cast(:request_flush, state) do
    state =
      cond do
        not state.enabled ->
          cancel_timer(state)

        flush_running?(state) ->
          state
          |> cancel_timer()
          |> Map.put(:flush_requested?, true)

        true ->
          state
          |> cancel_timer()
          |> maybe_start_catalog_flush()
      end

    {:noreply, state}
  end

  def handle_cast({:prioritize_cameras, cameras}, state) do
    camera_names = normalize_priority_camera_names(cameras)

    state =
      state
      |> append_catalog_flush_priority_cameras(camera_names)
      |> maybe_start_priority_catalog_flush(camera_names)

    {:noreply, state}
  end

  @impl true
  def handle_call(:flush, from, state) do
    cond do
      not state.enabled ->
        reply_after_flush(:ok, cancel_timer(state))

      not flush_running?(state) and catalog_updates_pending(state.catalog_updates) == 0 ->
        state = cancel_timer(state)
        reply_after_flush(:ok, state)

      true ->
        state =
          state
          |> cancel_timer()
          |> add_flush_waiter(from)
          |> maybe_start_catalog_flush()

        {:noreply, state}
    end
  end

  def handle_call(:stats, _from, state) do
    pending = catalog_updates_pending(state.catalog_updates)
    active_pending = catalog_updates_pending(state.flush_inflight_updates)
    pending_cameras = catalog_updates_camera_count(state.catalog_updates)
    active_cameras = catalog_updates_camera_count(state.flush_inflight_updates)
    active_flush_ms = active_flush_ms(state)
    now_ms = System.monotonic_time(:millisecond)
    hour_index_cache = hour_index_cache_live_stats()

    {:reply,
     %{
       shardIndex: state.shard_index,
       shardCount: state.shard_count,
       pending: pending + active_pending,
       queuedPending: pending,
       activeFlushPending: active_pending,
       pendingCameras: pending_cameras + active_cameras,
       queuedPendingCameras: pending_cameras,
       activeFlushCameras: active_cameras,
       flushRunning: flush_running?(state),
       flushRequested: state.flush_requested?,
       priorityFlushRequested: state.priority_flush_requested?,
       catalogFlushPriorityCameras: length(state.catalog_flush_priority_cameras),
       running: true,
       catalogFlushes: state.flushes,
       catalogFlushDelayMs: state.catalog_flush_delay_ms,
       catalogForceFlushMs: state.catalog_force_flush_ms,
       lastFlushMs: state.last_flush_ms,
       maxFlushMs: state.max_flush_ms,
       flushMsTotal: state.flush_ms_total,
       catalogFlushLockWaitMs: state.last_lock_wait_ms,
       catalogFlushLockWaitMaxMs: state.max_lock_wait_ms,
       catalogFlushLockWaitMsTotal: state.lock_wait_ms_total,
       catalogFlushWriteMs: state.last_write_ms,
       catalogFlushWriteMaxMs: state.max_write_ms,
       catalogFlushWriteMsTotal: state.write_ms_total,
       cacheUpdatedCameras: state.cache_updated_cameras,
       cacheUpdatedHours: state.cache_updated_hours,
       hourIndexCachePayloadEntries: hour_index_cache.payload_entries,
       hourIndexCacheDeltaEntries: hour_index_cache.delta_entries,
       hourIndexCacheDeltaPendingCameras: hour_index_cache.delta_pending_cameras,
       hourIndexCacheDeltaPendingHours: hour_index_cache.delta_pending_hours,
       hourIndexCacheOldestPendingAgeMs: hour_index_cache.oldest_pending_age_ms,
       materializerEnqueuedCameras: state.cache_updated_cameras,
       materializerEnqueuedHours: state.cache_updated_hours,
       cameraIndexFlushes: state.camera_index_flushes,
       cameraIndexLastMs: state.camera_index_last_ms,
       cameraIndexMaxMs: state.camera_index_max_ms,
       cameraIndexTotalMs: state.camera_index_ms_total,
       cameraIndexLoadMs: state.camera_index_load_last_ms,
       cameraIndexLoadMaxMs: state.camera_index_load_max_ms,
       cameraIndexLoadTotalMs: state.camera_index_load_ms_total,
       cameraIndexCompactMs: state.camera_index_compact_last_ms,
       cameraIndexCompactMaxMs: state.camera_index_compact_max_ms,
       cameraIndexCompactTotalMs: state.camera_index_compact_ms_total,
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
       volumeIndexFlushes: state.volume_index_flushes,
       volumeIndexLastMs: state.volume_index_last_ms,
       volumeIndexMaxMs: state.volume_index_max_ms,
       volumeIndexTotalMs: state.volume_index_ms_total,
       volumeIndexSkipped: state.volume_index_skipped,
       activeFlushMs: active_flush_ms,
       enabled: state.enabled,
       catalogFlushMaxUpdates: state.catalog_flush_max_updates,
       catalogFlushShardMaxUpdates: catalog_flush_shard_max_updates(state),
       catalogFlushMaxCameras: state.catalog_flush_max_cameras,
       catalogFlushShardMaxCameras: catalog_flush_shard_max_cameras(state),
       volumeIndexFlushMs: state.volume_index_flush_ms,
       lastVolumeIndexFlushMs: state.last_volume_index_flush_ms,
       volumeIndexNextDueMs: volume_index_next_due_ms(state, now_ms),
       upsertedHours: state.upserted_hours,
       addedHours: state.added_hours,
       updatedHours: state.updated_hours,
       failures: state.failures,
       memoryBytes: process_info_value(self(), :memory, 0),
       mailboxPending: process_info_value(self(), :message_queue_len, 0)
     }, state}
  end

  def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
    {:reply, :ok, apply_runtime_updates(state, updates)}
  end

  @impl true
  def handle_info(:flush_catalog, state) do
    state =
      state
      |> Map.put(:timer_ref, nil)
      |> then(fn state ->
        if state.enabled, do: maybe_start_catalog_flush(state), else: state
      end)

    {:noreply, state}
  end

  def handle_info(:shrink_heap, state) do
    state =
      state
      |> Map.put(:heap_shrink_timer_ref, nil)
      |> force_shrink_heap()

    {:noreply, state, :hibernate}
  end

  def handle_info({:catalog_flush_done, pid, result}, %{flush_task_pid: pid} = state) do
    {:noreply, finish_catalog_flush(state, result)}
  end

  def handle_info({:catalog_flush_done, _pid, _result}, state), do: {:noreply, state}

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{flush_task_ref: ref} = state) do
    {:noreply, finish_catalog_flush(state, {:error, {:worker_down, reason}})}
  end

  def handle_info({:EXIT, pid, reason}, state) when is_pid(pid) do
    {:noreply, maybe_restart_auxiliary_shard(state, pid, reason)}
  end

  defp reply_after_flush(reply, state) do
    state = force_shrink_heap(state)
    {:reply, reply, state, :hibernate}
  end

  defp noreply_after_enqueue(state) do
    {state, shrink?} = maybe_shrink_heap(state)

    if shrink? do
      {:noreply, state, :hibernate}
    else
      {:noreply, state}
    end
  end

  defp merge_catalog_updates(state, catalog_updates) when is_list(catalog_updates) do
    Map.update!(state, :catalog_updates, fn existing ->
      Enum.reduce(catalog_updates, existing, fn catalog_update, acc ->
        Map.put(acc, catalog_update_key(catalog_update), catalog_update)
      end)
    end)
  end

  defp apply_runtime_updates(state, updates) do
    state =
      updates
      |> Map.take(@runtime_update_keys)
      |> Enum.reduce(state, fn {key, value}, acc ->
        cond do
          key == :enabled and is_boolean(value) -> Map.put(acc, key, value)
          key != :enabled and is_integer(value) -> Map.put(acc, key, value)
          true -> acc
        end
      end)

    cond do
      not state.enabled ->
        cancel_timer(state)

      flush_running?(state) ->
        state

      catalog_updates_pending(state.catalog_updates) > 0 ->
        state
        |> cancel_timer()
        |> schedule_or_start_catalog_flush()

      true ->
        cancel_timer(state)
    end
  end

  defp catalog_update_key(%{
         target: %{
           volume_id: volume_id,
           volume: %Volume{root: volume_root},
           camera: camera,
           hour_key: hour_key,
           hour_path: hour_path
         }
       }) do
    {volume_id, volume_root, camera, hour_key, hour_path}
  end

  defp catalog_update_key(other), do: {:unknown, :erlang.phash2(other)}

  defp catalog_update_camera_key(%{
         target: %{
           volume_id: volume_id,
           volume: %Volume{root: volume_root},
           camera: camera
         }
       }) do
    {volume_id, volume_root, camera}
  end

  defp catalog_update_camera_key(%{target: %{volume_id: volume_id, camera: camera}}),
    do: {volume_id, camera}

  defp catalog_update_camera_key(other), do: {:unknown, :erlang.phash2(other)}

  defp catalog_update_camera_name(%{target: %{camera: camera}}) when is_binary(camera),
    do: camera

  defp catalog_update_camera_name(_other), do: nil

  defp catalog_camera_key_name({_volume_id, _volume_root, camera}) when is_binary(camera),
    do: camera

  defp catalog_camera_key_name({_volume_id, camera}) when is_binary(camera), do: camera
  defp catalog_camera_key_name(_camera_key), do: nil

  defp split_catalog_updates_for_flush(state, catalog_updates) when is_map(catalog_updates) do
    max_cameras = catalog_flush_shard_max_cameras(state)
    camera_keys = catalog_updates_camera_keys(catalog_updates)
    priority_camera_keys = priority_catalog_camera_keys(camera_keys, state)
    priority_flush? = state.priority_flush_requested? and priority_camera_keys != []

    ordered_camera_keys =
      if priority_flush? do
        priority_camera_keys
      else
        priority_camera_keys ++
          (camera_keys
           |> reject_catalog_camera_keys(priority_camera_keys)
           |> rotate_catalog_camera_keys(state.catalog_flush_cursor_key))
      end

    cond do
      map_size(catalog_updates) == 0 ->
        {%{}, %{}, state.catalog_flush_cursor_key, false}

      max_cameras <= 0 or length(ordered_camera_keys) <= max_cameras ->
        selected_camera_keys = ordered_camera_keys

        selected_camera_keys =
          if selected_camera_keys == [] and not priority_flush?,
            do: camera_keys,
            else: selected_camera_keys

        split_catalog_updates_for_camera_keys(
          catalog_updates,
          camera_keys,
          selected_camera_keys,
          priority_flush?,
          state.catalog_flush_priority_cameras
        )

      true ->
        selected_camera_keys = Enum.take(ordered_camera_keys, max_cameras)

        split_catalog_updates_for_camera_keys(
          catalog_updates,
          camera_keys,
          selected_camera_keys,
          priority_flush?,
          state.catalog_flush_priority_cameras
        )
    end
  end

  defp split_catalog_updates_for_camera_keys(
         catalog_updates,
         camera_keys,
         selected_camera_keys,
         priority_flush?,
         priority_camera_names
       ) do
    selected_camera_key_set = MapSet.new(selected_camera_keys)

    {selected_updates, remaining_updates} =
      Enum.reduce(catalog_updates, {%{}, %{}}, fn {update_key, update}, {selected, remaining} ->
        if MapSet.member?(selected_camera_key_set, catalog_update_camera_key(update)) do
          {Map.put(selected, update_key, update), remaining}
        else
          {selected, Map.put(remaining, update_key, update)}
        end
      end)

    continue_pending? =
      catalog_flush_should_continue?(
        remaining_updates,
        priority_flush?,
        priority_camera_names
      )

    {selected_updates, remaining_updates,
     next_catalog_flush_cursor_key(camera_keys, selected_camera_keys), continue_pending?}
  end

  defp catalog_updates_camera_count(catalog_updates) when is_map(catalog_updates) do
    catalog_updates
    |> catalog_updates_camera_keys()
    |> length()
  end

  defp catalog_updates_camera_count(_catalog_updates), do: 0

  defp catalog_updates_camera_keys(catalog_updates) when is_map(catalog_updates) do
    catalog_updates
    |> Map.values()
    |> Enum.map(&catalog_update_camera_key/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp priority_catalog_camera_keys(camera_keys, state) do
    camera_keys_by_name = Enum.group_by(camera_keys, &catalog_camera_key_name/1)

    state.catalog_flush_priority_cameras
    |> Enum.flat_map(fn camera_name ->
      camera_keys_by_name
      |> Map.get(camera_name, [])
      |> Enum.sort()
    end)
    |> Enum.uniq()
  end

  defp reject_catalog_camera_keys(camera_keys, rejected_camera_keys) do
    rejected_camera_key_set = MapSet.new(rejected_camera_keys)
    Enum.reject(camera_keys, &MapSet.member?(rejected_camera_key_set, &1))
  end

  defp catalog_flush_should_continue?(remaining_updates, priority_flush?, priority_camera_names) do
    catalog_updates_pending(remaining_updates) > 0 and
      (not priority_flush? or
         prioritized_catalog_updates_pending?(remaining_updates, priority_camera_names))
  end

  defp prioritized_catalog_updates_pending?(catalog_updates, priority_camera_names)
       when is_map(catalog_updates) and is_list(priority_camera_names) do
    priority_camera_name_set = MapSet.new(priority_camera_names)

    catalog_updates
    |> Map.values()
    |> Enum.any?(fn update ->
      camera_name = catalog_update_camera_name(update)
      is_binary(camera_name) and MapSet.member?(priority_camera_name_set, camera_name)
    end)
  end

  defp prioritized_catalog_updates_pending?(_catalog_updates, _priority_camera_names), do: false

  defp append_catalog_flush_priority_cameras(state, []), do: state

  defp append_catalog_flush_priority_cameras(state, camera_names) do
    priority_cameras =
      state.catalog_flush_priority_cameras
      |> Kernel.++(camera_names)
      |> uniq_preserving_order()
      |> take_last(@catalog_flush_priority_max_cameras)

    %{state | catalog_flush_priority_cameras: priority_cameras}
  end

  defp maybe_start_priority_catalog_flush(state, []), do: state

  defp maybe_start_priority_catalog_flush(state, camera_names) do
    cond do
      not state.enabled ->
        state |> cancel_timer() |> Map.put(:priority_flush_requested?, false)

      not prioritized_catalog_updates_pending?(
        state.catalog_updates,
        state.catalog_flush_priority_cameras
      ) ->
        drop_catalog_flush_priority_camera_names(state, camera_names)

      flush_running?(state) ->
        state
        |> cancel_timer()
        |> Map.put(:flush_requested?, true)
        |> Map.put(:priority_flush_requested?, true)

      true ->
        state
        |> cancel_timer()
        |> Map.put(:priority_flush_requested?, true)
        |> maybe_start_catalog_flush()
    end
  end

  defp drop_selected_catalog_flush_priority_cameras(priority_cameras, selected_updates) do
    selected_camera_names =
      selected_updates
      |> Map.values()
      |> Enum.map(&catalog_update_camera_name/1)
      |> Enum.filter(&is_binary/1)
      |> MapSet.new()

    Enum.reject(priority_cameras, &MapSet.member?(selected_camera_names, &1))
  end

  defp drop_catalog_flush_priority_camera_names(state, camera_names) do
    camera_name_set = MapSet.new(camera_names)

    %{
      state
      | catalog_flush_priority_cameras:
          Enum.reject(
            state.catalog_flush_priority_cameras,
            &MapSet.member?(camera_name_set, &1)
          )
    }
  end

  defp normalize_priority_camera_names(cameras) when is_list(cameras) do
    cameras
    |> Enum.flat_map(fn
      %{name: name} when is_binary(name) -> [name]
      name when is_binary(name) -> [name]
      _other -> []
    end)
    |> uniq_preserving_order()
  end

  defp normalize_priority_camera_names(_cameras), do: []

  defp uniq_preserving_order(values) do
    values
    |> Enum.reduce({[], MapSet.new()}, fn value, {result, seen} ->
      if MapSet.member?(seen, value) do
        {result, seen}
      else
        {[value | result], MapSet.put(seen, value)}
      end
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  defp take_last(values, max_count)
       when is_list(values) and is_integer(max_count) and max_count > 0 do
    count = length(values)

    if count > max_count do
      Enum.drop(values, count - max_count)
    else
      values
    end
  end

  defp rotate_catalog_camera_keys(camera_keys, nil), do: camera_keys

  defp rotate_catalog_camera_keys(camera_keys, cursor_key) do
    {before_cursor, from_cursor} = Enum.split_while(camera_keys, &(&1 < cursor_key))
    from_cursor ++ before_cursor
  end

  defp next_catalog_flush_cursor_key([], _selected_camera_keys), do: nil
  defp next_catalog_flush_cursor_key(_camera_keys, []), do: nil

  defp next_catalog_flush_cursor_key(camera_keys, selected_camera_keys) do
    last_selected = List.last(selected_camera_keys)

    Enum.find(camera_keys, &(&1 > last_selected)) || List.first(camera_keys)
  end

  defp catalog_update_shard_index(_catalog_update, shard_count) when shard_count <= 1, do: 0

  defp catalog_update_shard_index(catalog_update, shard_count) do
    catalog_update
    |> catalog_update_camera_key()
    |> :erlang.phash2(shard_count)
  end

  defp maybe_start_catalog_flush(%{flush_task_ref: ref} = state) when not is_nil(ref), do: state

  defp maybe_start_catalog_flush(%{enabled: false} = state), do: cancel_timer(state)

  defp maybe_start_catalog_flush(%{catalog_updates: catalog_updates} = state)
       when map_size(catalog_updates) == 0 do
    maybe_reply_idle_flush_waiters(state)
  end

  defp maybe_start_catalog_flush(%{catalog_updates: catalog_updates} = state) do
    now_ms = System.monotonic_time(:millisecond)
    include_volume_index? = volume_index_flush_due?(state, now_ms)

    {flush_updates, remaining_updates, next_cursor_key, continue_pending?} =
      split_catalog_updates_for_flush(state, catalog_updates)

    updates =
      flush_updates
      |> Map.values()
      |> Enum.map(&put_shard_writer_opts(&1, state, include_volume_index?))

    priority_cameras =
      drop_selected_catalog_flush_priority_cameras(
        state.catalog_flush_priority_cameras,
        flush_updates
      )

    parent = self()

    # A shard still owns serialization for its catalog keys, but tmp-write and
    # atomic rename happen in this one-off writer so stats/enqueue calls do not
    # sit inside prim_file NIFs when the archive storage metadata path stalls.
    # The actual metadata write is serialized across shards. On large systems
    # dozens of parallel CameraIndex rewrites create a metadata storm; catalog
    # freshness can lag, but ingest must not lose CPU to competing index flushes.
    pid =
      spawn(fn ->
        result = handoff_catalog_updates(updates)
        send(parent, {:catalog_flush_done, self(), result})
      end)

    %{
      state
      | catalog_updates: remaining_updates,
        catalog_flush_cursor_key: next_cursor_key,
        catalog_flush_priority_cameras: priority_cameras,
        dirty_since_ms:
          if(map_size(remaining_updates) > 0, do: state.dirty_since_ms || now_ms, else: nil),
        flush_requested?: false,
        priority_flush_requested?: false,
        flush_task_pid: pid,
        flush_task_ref: Process.monitor(pid),
        flush_inflight_updates: flush_updates,
        flush_inflight_include_volume_index?: include_volume_index?,
        flush_inflight_partial?: continue_pending?,
        flush_inflight_remaining_updates?: map_size(remaining_updates) > 0,
        flush_inflight_started_ms: now_ms
    }
  end

  defp finish_catalog_flush(state, :ok), do: finish_catalog_flush(state, {:ok, %{}})

  defp finish_catalog_flush(state, {:ok, stats}) do
    partial? = state.flush_inflight_partial?
    remaining_updates? = state.flush_inflight_remaining_updates?

    state =
      state
      |> cancel_catalog_flush_down()
      |> record_flush_duration()
      |> record_catalog_phase_stats(stats)
      |> Map.merge(%{
        flush_task_pid: nil,
        flush_task_ref: nil,
        flush_inflight_updates: %{},
        flush_inflight_include_volume_index?: false,
        flush_inflight_partial?: false,
        flush_inflight_remaining_updates?: false,
        flush_inflight_started_ms: nil,
        last_volume_index_flush_ms:
          last_volume_index_flush_ms_after_success(
            state.last_volume_index_flush_ms,
            state.flush_inflight_started_ms,
            state.flush_inflight_include_volume_index? and not remaining_updates?
          ),
        flushes: state.flushes + 1,
        upserted_hours: state.upserted_hours + stat_int(stats, :upserted_hours),
        added_hours: state.added_hours + stat_int(stats, :added_hours),
        updated_hours: state.updated_hours + stat_int(stats, :updated_hours),
        cache_updated_cameras:
          state.cache_updated_cameras + stat_int(stats, :cache_updated_cameras),
        cache_updated_hours: state.cache_updated_hours + stat_int(stats, :cache_updated_hours)
      })

    cond do
      (partial? or state.flush_waiters != [] or state.flush_requested?) and
          catalog_updates_pending(state.catalog_updates) > 0 ->
        state
        |> Map.put(:flush_requested?, false)
        |> maybe_start_catalog_flush()

      catalog_updates_pending(state.catalog_updates) > 0 ->
        state
        |> Map.put(:flush_requested?, false)
        |> schedule_or_start_catalog_flush()

      true ->
        state
        |> Map.put(:flush_requested?, false)
        |> maybe_reply_idle_flush_waiters()
    end
  end

  defp finish_catalog_flush(state, {:error, reason}) do
    Logger.warning(
      "Archive catalog queue failed to flush global catalog reason=#{inspect(reason)} updates=#{catalog_updates_pending(state.flush_inflight_updates)}"
    )

    requeued_updates = Map.merge(state.flush_inflight_updates, state.catalog_updates)

    state =
      state
      |> cancel_catalog_flush_down()
      |> reply_flush_waiters({:error, reason})
      |> record_flush_duration()
      |> Map.merge(%{
        catalog_updates: requeued_updates,
        dirty_since_ms: state.dirty_since_ms || System.monotonic_time(:millisecond),
        flush_task_pid: nil,
        flush_task_ref: nil,
        flush_inflight_updates: %{},
        flush_inflight_include_volume_index?: false,
        flush_inflight_partial?: false,
        flush_inflight_remaining_updates?: false,
        flush_inflight_started_ms: nil,
        flush_requested?: false,
        failures: state.failures + 1
      })

    schedule_retry(state, state.retry_delay_ms)
  end

  defp finish_catalog_flush(state, other), do: finish_catalog_flush(state, {:error, other})

  defp record_flush_duration(%{flush_inflight_started_ms: started_ms} = state)
       when is_integer(started_ms) do
    elapsed_ms = max(System.monotonic_time(:millisecond) - started_ms, 0)

    state
    |> Map.put(:last_flush_ms, elapsed_ms)
    |> Map.update!(:max_flush_ms, &max(&1, elapsed_ms))
    |> Map.update!(:flush_ms_total, &(&1 + elapsed_ms))
  end

  defp record_flush_duration(state), do: state

  defp record_catalog_phase_stats(state, stats) when is_map(stats) do
    state
    |> record_single_timing(
      :last_lock_wait_ms,
      :max_lock_wait_ms,
      :lock_wait_ms_total,
      stats,
      :catalog_flush_lock_wait_ms
    )
    |> record_single_timing(
      :last_write_ms,
      :max_write_ms,
      :write_ms_total,
      stats,
      :catalog_flush_write_ms
    )
    |> record_phase_stats(
      :camera_index_flushes,
      :camera_index_last_ms,
      :camera_index_max_ms,
      :camera_index_ms_total,
      stats,
      :camera_index_flushes,
      :camera_index_last_ms,
      :camera_index_max_ms,
      :camera_index_ms_total
    )
    |> record_timing_phase_stats(:camera_index_load, stats)
    |> record_timing_phase_stats(:camera_index_compact, stats)
    |> record_timing_phase_stats(:camera_index_build, stats)
    |> record_timing_phase_stats(:camera_index_encode, stats)
    |> record_timing_phase_stats(:camera_index_write, stats)
    |> record_timing_phase_stats(:camera_index_rename, stats)
    |> record_timing_phase_stats(:camera_index_cache, stats)
    |> record_phase_stats(
      :volume_index_flushes,
      :volume_index_last_ms,
      :volume_index_max_ms,
      :volume_index_ms_total,
      stats,
      :volume_index_flushes,
      :volume_index_last_ms,
      :volume_index_max_ms,
      :volume_index_ms_total
    )
    |> Map.update!(:volume_index_skipped, &(&1 + stat_int(stats, :volume_index_skipped)))
  end

  defp record_catalog_phase_stats(state, _stats), do: state

  defp record_timing_phase_stats(state, prefix, stats) do
    state_last_key = :"#{prefix}_last_ms"
    state_max_key = :"#{prefix}_max_ms"
    state_total_key = :"#{prefix}_ms_total"
    stats_last_key = :"#{prefix}_last_ms"
    stats_max_key = :"#{prefix}_max_ms"
    stats_total_key = :"#{prefix}_ms_total"

    state
    |> Map.put(state_last_key, stat_int(stats, stats_last_key))
    |> Map.update!(state_max_key, &max(&1, stat_int(stats, stats_max_key)))
    |> Map.update!(state_total_key, &(&1 + stat_int(stats, stats_total_key)))
  end

  defp record_single_timing(state, last_key, max_key, total_key, stats, stat_key) do
    elapsed_ms = stat_int(stats, stat_key)

    state
    |> Map.put(last_key, elapsed_ms)
    |> Map.update!(max_key, &max(&1, elapsed_ms))
    |> Map.update!(total_key, &(&1 + elapsed_ms))
  end

  defp record_phase_stats(
         state,
         count_key,
         last_key,
         max_key,
         total_key,
         stats,
         stats_count_key,
         stats_last_key,
         stats_max_key,
         stats_total_key
       ) do
    count = stat_int(stats, stats_count_key)

    state =
      Map.update!(state, count_key, &(&1 + count))

    if count > 0 do
      state
      |> Map.put(last_key, stat_int(stats, stats_last_key))
      |> Map.update!(max_key, &max(&1, stat_int(stats, stats_max_key)))
      |> Map.update!(total_key, &(&1 + stat_int(stats, stats_total_key)))
    else
      state
    end
  end

  defp active_flush_ms(%{flush_inflight_started_ms: started_ms})
       when is_integer(started_ms) do
    max(System.monotonic_time(:millisecond) - started_ms, 0)
  end

  defp active_flush_ms(_state), do: 0

  defp handoff_catalog_updates(updates) do
    started_ms = System.monotonic_time(:millisecond)
    result = FileContract.flush_archive_catalog_updates_with_stats(updates)
    finished_ms = System.monotonic_time(:millisecond)
    put_catalog_handoff_timing(result, started_ms, finished_ms)
  end

  defp put_catalog_handoff_timing({:ok, stats}, started_ms, finished_ms)
       when is_map(stats) do
    write_ms = max(finished_ms - started_ms, 0)

    {:ok,
     stats
     |> Map.put(:catalog_flush_lock_wait_ms, 0)
     |> Map.put(:catalog_flush_write_ms, write_ms)}
  end

  defp put_catalog_handoff_timing(result, _started_ms, _finished_ms),
    do: result

  defp last_volume_index_flush_ms_after_success(_previous, started_ms, true), do: started_ms
  defp last_volume_index_flush_ms_after_success(previous, _started_ms, _include?), do: previous

  defp cancel_catalog_flush_down(%{flush_task_ref: nil} = state), do: state

  defp cancel_catalog_flush_down(state) do
    _ = Process.demonitor(state.flush_task_ref, [:flush])
    state
  end

  defp flush_running?(state), do: not is_nil(Map.get(state, :flush_task_ref))

  defp add_flush_waiter(state, from), do: %{state | flush_waiters: [from | state.flush_waiters]}

  defp maybe_reply_idle_flush_waiters(%{flush_waiters: []} = state), do: state

  defp maybe_reply_idle_flush_waiters(state), do: reply_flush_waiters(state, :ok)

  defp reply_flush_waiters(state, reply) do
    Enum.each(state.flush_waiters, &GenServer.reply(&1, reply))
    %{state | flush_waiters: []}
  end

  defp pending_catalog_updates(%{catalog_updates: catalog_updates})
       when is_map(catalog_updates) do
    Map.values(catalog_updates)
  end

  defp pending_catalog_updates(_state), do: []

  defp put_shard_writer_opts(
         %{target: %{volume: %Volume{} = volume}} = update,
         state,
         include_volume_index?
       ) do
    base_writer_id = HourIndex.writer_id_for_volume(volume)
    writer_id = "#{base_writer_id}-catalog-shard-#{state.shard_index}"

    opts =
      update
      |> Map.get(:opts, [])
      |> Keyword.put(:writer_id, writer_id)
      |> Keyword.put_new(:hour_index_writer_id, base_writer_id)
      # CameraIndex remains sharded by camera to keep independent logical
      # writers. VolumeIndex is only a volume-level summary; publishing one file
      # per catalog shard made every VolumeIndex.load merge 64 catalog summary
      # files per disk. The catalog flushes already run through a global writer
      # lock, so a compact volume writer is serialized without losing camera
      # index parallelism.
      |> Keyword.put(:volume_index_writer_id, "#{base_writer_id}-catalog")
      |> Keyword.put(:load_writer_only, true)
      |> Keyword.put(:skip_volume_index, not include_volume_index?)
      # Each catalog shard is the only writer for its shard writer_id. Keep its
      # own just-saved indexes warm across normal flush intervals.
      |> Keyword.put(:camera_index_cache_ttl_ms, catalog_writer_cache_ttl_ms(state))
      |> Keyword.put(:volume_index_cache_ttl_ms, catalog_writer_cache_ttl_ms(state))

    Map.put(update, :opts, opts)
  end

  defp put_shard_writer_opts(update, _state, _include_volume_index?), do: update

  defp volume_index_flush_due?(state, now_ms) do
    interval_ms = Map.get(state, :volume_index_flush_ms, @volume_index_flush_ms)

    cond do
      not is_integer(interval_ms) or interval_ms <= 0 ->
        true

      is_nil(state.last_volume_index_flush_ms) ->
        true

      now_ms - state.last_volume_index_flush_ms >= interval_ms ->
        true

      true ->
        false
    end
  end

  defp volume_index_next_due_ms(state, now_ms) do
    interval_ms = Map.get(state, :volume_index_flush_ms, @volume_index_flush_ms)

    cond do
      not is_integer(interval_ms) or interval_ms <= 0 ->
        0

      is_nil(state.last_volume_index_flush_ms) ->
        0

      true ->
        max(state.last_volume_index_flush_ms + interval_ms - now_ms, 0)
    end
  end

  defp initial_volume_index_flush_ms(_now_ms, interval_ms, _shard_index, _shard_count)
       when not is_integer(interval_ms) or interval_ms <= 0 do
    nil
  end

  defp initial_volume_index_flush_ms(now_ms, interval_ms, shard_index, shard_count) do
    shard_count = max(shard_count, 1)
    shard_index = shard_index |> max(0) |> min(shard_count - 1)
    offset_ms = div(interval_ms * shard_index, shard_count)

    now_ms - interval_ms + offset_ms
  end

  defp catalog_writer_cache_ttl_ms(state) do
    [
      @catalog_writer_cache_ttl_ms,
      state.catalog_flush_delay_ms * 4,
      state.catalog_force_flush_ms * 2
    ]
    |> Enum.filter(&is_integer/1)
    |> Enum.max()
  end

  defp catalog_updates_pending(catalog_updates) when is_map(catalog_updates),
    do: map_size(catalog_updates)

  defp catalog_updates_pending(_catalog_updates), do: 0

  defp schedule_or_start_catalog_flush(state) do
    cond do
      not state.enabled ->
        cancel_timer(state)

      catalog_flush_threshold_reached?(state) ->
        if flush_running?(state) do
          state
          |> cancel_timer()
          |> Map.put(:flush_requested?, true)
        else
          state
          |> cancel_timer()
          |> maybe_start_catalog_flush()
        end

      true ->
        schedule_flush(state, state.catalog_flush_delay_ms)
    end
  end

  defp catalog_flush_threshold_reached?(state) do
    max_updates = catalog_flush_shard_max_updates(state)
    max_updates > 0 and catalog_updates_pending(state.catalog_updates) >= max_updates
  end

  defp catalog_flush_shard_max_updates(%{
         catalog_flush_max_updates: max_updates
       }) do
    cond do
      not is_integer(max_updates) or max_updates <= 0 ->
        0

      true ->
        max_updates
    end
  end

  defp catalog_flush_shard_max_cameras(%{
         catalog_flush_max_cameras: max_cameras
       }) do
    cond do
      not is_integer(max_cameras) or max_cameras <= 0 ->
        0

      true ->
        max_cameras
    end
  end

  defp schedule_retry(state, delay_ms) do
    schedule_flush(state, delay_ms, force_window?: false)
  end

  defp schedule_flush(state, delay_ms, opts \\ [])

  defp schedule_flush(%{timer_ref: nil} = state, delay_ms, opts) do
    now_ms = System.monotonic_time(:millisecond)
    dirty_since_ms = state.dirty_since_ms || now_ms

    delay_ms =
      delay_ms
      |> normalize_int(state.catalog_flush_delay_ms, 0)
      |> flush_delay_with_force_window(
        now_ms,
        dirty_since_ms,
        state.catalog_force_flush_ms,
        Keyword.get(opts, :force_window?, true)
      )
      |> stagger_catalog_flush_delay_ms(state, now_ms, dirty_since_ms, opts)

    %{
      state
      | dirty_since_ms: dirty_since_ms,
        timer_ref: Process.send_after(self(), :flush_catalog, delay_ms)
    }
  end

  defp schedule_flush(state, _delay_ms, _opts), do: state

  defp flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, _force_ms, false),
    do: delay_ms

  defp flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, force_ms, true)
       when not is_integer(force_ms) or force_ms <= 0 do
    delay_ms
  end

  defp flush_delay_with_force_window(delay_ms, now_ms, dirty_since_ms, force_ms, true) do
    force_delay_ms = max(dirty_since_ms + force_ms - now_ms, 0)
    min(delay_ms, force_delay_ms)
  end

  defp stagger_catalog_flush_delay_ms(delay_ms, state, now_ms, dirty_since_ms, opts)
       when is_integer(delay_ms) and delay_ms > 0 do
    if Keyword.get(opts, :force_window?, true) do
      # After a service restart most cameras enqueue their first hierarchy
      # update in the same few seconds. Without this shard offset, all catalog
      # shards wake up together several minutes later and recreate the metadata
      # I/O spike we are trying to remove from the hot path.
      offset_window =
        delay_ms
        |> min(force_window_remaining_ms(state.catalog_force_flush_ms, now_ms, dirty_since_ms))
        |> max(0)

      delay_ms + div(offset_window * max(state.shard_index, 0), max(state.shard_count, 1))
    else
      delay_ms
    end
  end

  defp stagger_catalog_flush_delay_ms(delay_ms, _state, _now_ms, _dirty_since_ms, _opts),
    do: delay_ms

  defp force_window_remaining_ms(force_ms, now_ms, dirty_since_ms)
       when is_integer(force_ms) and force_ms > 0 do
    max(dirty_since_ms + force_ms - now_ms, 0)
  end

  defp force_window_remaining_ms(_force_ms, _now_ms, _dirty_since_ms), do: :infinity

  defp cancel_timer(%{timer_ref: nil} = state), do: state

  defp cancel_timer(%{timer_ref: timer_ref} = state) do
    _ = Process.cancel_timer(timer_ref)
    %{state | timer_ref: nil}
  end

  defp running_shards do
    0..(shard_count() - 1)
    |> Enum.map(fn index -> {index, Process.whereis(shard_name(index))} end)
    |> Enum.filter(fn {_index, pid} -> is_pid(pid) end)
  end

  defp call_shards(shards, message, timeout, fallback_fun, source) do
    task_timeout = normalize_int(timeout, 5_000, 1) + 100

    shards
    |> Task.async_stream(
      fn {index, pid} ->
        safe_call(index, pid, message, timeout, fallback_fun.(index, pid), source)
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
      queuedPending: sum_stats(stats, :queuedPending),
      activeFlushPending: sum_stats(stats, :activeFlushPending),
      pendingCameras: sum_stats(stats, :pendingCameras),
      queuedPendingCameras: sum_stats(stats, :queuedPendingCameras),
      activeFlushCameras: sum_stats(stats, :activeFlushCameras),
      flushRunning: Enum.any?(stats, &Map.get(&1, :flushRunning, false)),
      flushRequested: Enum.any?(stats, &Map.get(&1, :flushRequested, false)),
      priorityFlushRequested: Enum.any?(stats, &Map.get(&1, :priorityFlushRequested, false)),
      catalogFlushPriorityCameras: sum_stats(stats, :catalogFlushPriorityCameras),
      running: Enum.any?(stats, &Map.get(&1, :running, false)),
      enabled: Enum.all?(stats, &Map.get(&1, :enabled, true)),
      catalogFlushes: sum_stats(stats, :catalogFlushes),
      upsertedHours: sum_stats(stats, :upsertedHours),
      addedHours: sum_stats(stats, :addedHours),
      updatedHours: sum_stats(stats, :updatedHours),
      failures: sum_stats(stats, :failures),
      shardCount: length(stats),
      catalogFlushDelayMs: max_stats(stats, :catalogFlushDelayMs),
      catalogForceFlushMs: max_stats(stats, :catalogForceFlushMs),
      lastFlushMs: max_stats(stats, :lastFlushMs),
      maxFlushMs: max_stats(stats, :maxFlushMs),
      flushMsTotal: sum_stats(stats, :flushMsTotal),
      catalogFlushLockWaitMs: max_stats(stats, :catalogFlushLockWaitMs),
      catalogFlushLockWaitMaxMs: max_stats(stats, :catalogFlushLockWaitMaxMs),
      catalogFlushLockWaitMsTotal: sum_stats(stats, :catalogFlushLockWaitMsTotal),
      catalogFlushWriteMs: max_stats(stats, :catalogFlushWriteMs),
      catalogFlushWriteMaxMs: max_stats(stats, :catalogFlushWriteMaxMs),
      catalogFlushWriteMsTotal: sum_stats(stats, :catalogFlushWriteMsTotal),
      cacheUpdatedCameras: sum_stats(stats, :cacheUpdatedCameras),
      cacheUpdatedHours: sum_stats(stats, :cacheUpdatedHours),
      hourIndexCachePayloadEntries: max_stats(stats, :hourIndexCachePayloadEntries),
      hourIndexCacheDeltaEntries: max_stats(stats, :hourIndexCacheDeltaEntries),
      hourIndexCacheDeltaPendingCameras: max_stats(stats, :hourIndexCacheDeltaPendingCameras),
      hourIndexCacheDeltaPendingHours: max_stats(stats, :hourIndexCacheDeltaPendingHours),
      hourIndexCacheOldestPendingAgeMs: max_stats(stats, :hourIndexCacheOldestPendingAgeMs),
      materializerEnqueuedCameras: sum_stats(stats, :cacheUpdatedCameras),
      materializerEnqueuedHours: sum_stats(stats, :cacheUpdatedHours),
      cameraIndexFlushes: sum_stats(stats, :cameraIndexFlushes),
      cameraIndexLastMs: max_stats(stats, :cameraIndexLastMs),
      cameraIndexMaxMs: max_stats(stats, :cameraIndexMaxMs),
      cameraIndexTotalMs: sum_stats(stats, :cameraIndexTotalMs),
      cameraIndexLoadMs: max_stats(stats, :cameraIndexLoadMs),
      cameraIndexLoadMaxMs: max_stats(stats, :cameraIndexLoadMaxMs),
      cameraIndexLoadTotalMs: sum_stats(stats, :cameraIndexLoadTotalMs),
      cameraIndexCompactMs: max_stats(stats, :cameraIndexCompactMs),
      cameraIndexCompactMaxMs: max_stats(stats, :cameraIndexCompactMaxMs),
      cameraIndexCompactTotalMs: sum_stats(stats, :cameraIndexCompactTotalMs),
      cameraIndexBuildMs: max_stats(stats, :cameraIndexBuildMs),
      cameraIndexBuildMaxMs: max_stats(stats, :cameraIndexBuildMaxMs),
      cameraIndexBuildTotalMs: sum_stats(stats, :cameraIndexBuildTotalMs),
      cameraIndexEncodeMs: max_stats(stats, :cameraIndexEncodeMs),
      cameraIndexEncodeMaxMs: max_stats(stats, :cameraIndexEncodeMaxMs),
      cameraIndexEncodeTotalMs: sum_stats(stats, :cameraIndexEncodeTotalMs),
      cameraIndexWriteMs: max_stats(stats, :cameraIndexWriteMs),
      cameraIndexWriteMaxMs: max_stats(stats, :cameraIndexWriteMaxMs),
      cameraIndexWriteTotalMs: sum_stats(stats, :cameraIndexWriteTotalMs),
      cameraIndexRenameMs: max_stats(stats, :cameraIndexRenameMs),
      cameraIndexRenameMaxMs: max_stats(stats, :cameraIndexRenameMaxMs),
      cameraIndexRenameTotalMs: sum_stats(stats, :cameraIndexRenameTotalMs),
      cameraIndexCacheMs: max_stats(stats, :cameraIndexCacheMs),
      cameraIndexCacheMaxMs: max_stats(stats, :cameraIndexCacheMaxMs),
      cameraIndexCacheTotalMs: sum_stats(stats, :cameraIndexCacheTotalMs),
      volumeIndexFlushes: sum_stats(stats, :volumeIndexFlushes),
      volumeIndexLastMs: max_stats(stats, :volumeIndexLastMs),
      volumeIndexMaxMs: max_stats(stats, :volumeIndexMaxMs),
      volumeIndexTotalMs: sum_stats(stats, :volumeIndexTotalMs),
      volumeIndexSkipped: sum_stats(stats, :volumeIndexSkipped),
      activeFlushMs: max_stats(stats, :activeFlushMs),
      catalogFlushMaxUpdates: max_stats(stats, :catalogFlushMaxUpdates),
      catalogFlushShardMaxUpdates: max_stats(stats, :catalogFlushShardMaxUpdates),
      catalogFlushMaxCameras: max_stats(stats, :catalogFlushMaxCameras),
      catalogFlushShardMaxCameras: max_stats(stats, :catalogFlushShardMaxCameras),
      volumeIndexFlushMs: max_stats(stats, :volumeIndexFlushMs),
      volumeIndexNextDueMs: min_stats(stats, :volumeIndexNextDueMs),
      shards: stats
    }

    case Enum.find(stats, &Map.has_key?(&1, :error)) do
      nil -> aggregate
      error_stats -> Map.put(aggregate, :error, Map.get(error_stats, :error))
    end
  end

  defp normalize_shard_stats(%{} = stats), do: stats
  defp normalize_shard_stats(:ok), do: %{pending: 0, running: true, enabled: true}
  defp normalize_shard_stats(_other), do: %{pending: 0, running: false, error: :bad_stats}

  defp hour_index_cache_live_stats do
    delta_stats = HourIndexCache.camera_delta_stats()

    %{
      payload_entries: ets_table_size(@hour_index_cache_table),
      delta_entries: ets_table_size(@hour_index_cache_delta_table),
      delta_pending_cameras: stat_int(delta_stats, :pending_cameras),
      delta_pending_hours: stat_int(delta_stats, :pending_entries),
      oldest_pending_age_ms: stat_int(delta_stats, :oldest_pending_age_ms)
    }
  catch
    _kind, _reason ->
      %{
        payload_entries: 0,
        delta_entries: 0,
        delta_pending_cameras: 0,
        delta_pending_hours: 0,
        oldest_pending_age_ms: 0
      }
  end

  defp ets_table_size(table_name) do
    case :ets.whereis(table_name) do
      :undefined ->
        0

      table ->
        case :ets.info(table, :size) do
          size when is_integer(size) -> size
          _other -> 0
        end
    end
  end

  defp sum_stats(stats, key) do
    Enum.reduce(stats, 0, fn stat, acc ->
      acc + int_stat(stat, key)
    end)
  end

  defp max_stats(stats, key) do
    stats
    |> Enum.map(&int_stat(&1, key))
    |> Enum.max(fn -> 0 end)
  end

  defp min_stats(stats, key) do
    stats
    |> Enum.map(&int_stat(&1, key))
    |> Enum.min(fn -> 0 end)
  end

  defp int_stat(stat, key) when is_map(stat) do
    case Map.get(stat, key, 0) do
      value when is_integer(value) -> value
      _other -> 0
    end
  end

  defp int_stat(_stat, _key), do: 0

  defp stat_int(stats, key) when is_map(stats) do
    case Map.get(stats, key, 0) do
      value when is_integer(value) -> value
      _other -> 0
    end
  end

  defp stat_int(_stats, _key), do: 0

  defp shard_stats_fallback(index, pid) do
    %{
      shardIndex: index,
      pending: 0,
      running: is_pid(pid) and Process.alive?(pid),
      error: :timeout,
      mailboxPending: process_info_value(pid, :message_queue_len, 0),
      memory: process_info_value(pid, :memory, 0)
    }
  end

  defp shard_flush_fallback(_index, _pid), do: {:error, :timeout}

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
              "Archive catalog queue failed to start shard=#{index} reason=#{inspect(reason)}"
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
            "Archive catalog queue shard exited shard=#{index} reason=#{inspect(reason)}, restarting"
          )
        end

        case start_auxiliary_shard(index, state.shard_count, []) do
          {:ok, new_pid} ->
            put_in(state.auxiliary_shards[index], new_pid)

          {:error, start_reason} ->
            Logger.warning(
              "Archive catalog queue failed to restart shard=#{index} reason=#{inspect(start_reason)}"
            )

            update_in(state.auxiliary_shards, &Map.delete(&1, index))
        end

      nil ->
        state
    end
  end

  defp shard_count do
    :sesame_dvr
    |> Application.get_env(@shard_count_env, @default_shard_count)
    |> normalize_int(@default_shard_count, 1)
  end

  defp shard_name(0), do: __MODULE__

  defp shard_name(index) when is_integer(index) and index > 0 do
    Module.concat(__MODULE__, "Shard#{index}")
  end

  defp cast_shard(shard_index, message) do
    case Process.whereis(shard_name(shard_index)) || pid() do
      pid when is_pid(pid) -> GenServer.cast(pid, message)
      nil -> :ok
    end
  end

  defp option_ms(opts, key, default, min) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default, min)
  end

  defp option_bool(opts, key, default) do
    opts
    |> Keyword.get(key, default)
    |> normalize_bool(default)
  end

  defp env_int(name, default) do
    name
    |> System.get_env()
    |> normalize_int(default, 0)
  end

  defp safe_call(index, pid, message, timeout, fallback, source) when is_pid(pid) do
    GenServer.call(pid, message, timeout)
  catch
    :exit, {:timeout, _call} ->
      log_shard_call_fallback(index, pid, message, timeout, :timeout, source)
      fallback

    :exit, reason ->
      {:error, reason}
  end

  defp safe_call(index, pid, message, timeout, fallback, source) do
    log_shard_call_fallback(index, pid, message, timeout, :missing_pid, source)
    fallback
  end

  defp log_shard_call_fallback(index, pid, message, timeout, reason, source) do
    FallbackJournal.record(
      :archive_catalog_queue_call_fallback,
      "Archive catalog queue shard call fallback",
      shard_fallback_meta(index, pid, message, timeout, reason, source),
      key: {__MODULE__, :shard_call_fallback, source, message, reason}
    )
  end

  defp shard_fallback_meta(index, pid, message, timeout, reason, source) do
    snapshot = FallbackJournal.process_snapshot(pid)

    %{
      reason: reason,
      callSource: inspect(source),
      message: inspect(message),
      timeoutMs: timeout,
      component: "archive_catalog_queue",
      shardIndex: index,
      shardPid: Map.get(snapshot, :pid),
      shardAlive: Map.get(snapshot, :alive),
      shardRegisteredName: Map.get(snapshot, :registeredName),
      shardMessageQueueLen: Map.get(snapshot, :messageQueueLen),
      shardCurrentFunction: Map.get(snapshot, :currentFunction),
      shardStatus: Map.get(snapshot, :status),
      shardMemoryBytes: Map.get(snapshot, :memoryBytes),
      shardReductions: Map.get(snapshot, :reductions),
      shardInitialCall: Map.get(snapshot, :initialCall)
    }
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)

  defp normalize_int(value, default, min) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> max(parsed, min)
      _other -> max(default, min)
    end
  end

  defp normalize_int(_value, default, min), do: max(default, min)

  defp normalize_bool(value, _default) when is_boolean(value), do: value

  defp normalize_bool(value, _default) when is_binary(value),
    do: value in ["1", "true", "TRUE", "yes", "YES"]

  defp normalize_bool(_value, default), do: default

  defp force_shrink_heap(state) do
    state = cancel_heap_shrink_timer(state)

    case Process.info(self(), :memory) do
      {:memory, bytes} when is_integer(bytes) and bytes >= @heap_shrink_threshold_bytes ->
        :erlang.garbage_collect(self())
        %{state | last_heap_shrink_ms: System.monotonic_time(:millisecond)}

      _other ->
        state
    end
  end

  defp maybe_shrink_heap(state) do
    now_ms = System.monotonic_time(:millisecond)

    case Process.info(self(), :memory) do
      {:memory, bytes} when is_integer(bytes) and bytes >= @heap_shrink_threshold_bytes ->
        if heap_shrink_due?(state, now_ms) do
          # Catalog updates are intentionally delayed for minutes, so shards can
          # sit with pending state and never hit the post-flush hibernate path
          # during heavy ingest. Periodic hibernate keeps those delayed writers
          # from retaining old batch heaps while preserving the laggy I/O policy.
          :erlang.garbage_collect(self())
          {state |> cancel_heap_shrink_timer() |> Map.put(:last_heap_shrink_ms, now_ms), true}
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
      :archive_catalog_queue_heap_shrink_interval_ms,
      @heap_shrink_interval_ms
    )
    |> normalize_int(@heap_shrink_interval_ms, 1)
  end
end
