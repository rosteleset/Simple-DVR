defmodule SesameDvr.Storage.CameraIndexMaterializer do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.VolumeIndexMaterializer

  @flush_delay_ms 10 * 60 * 1_000
  @force_flush_ms 20 * 60 * 1_000
  @retry_delay_ms 5_000
  @slice_delay_ms 250
  @max_cameras_per_slice 12

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def enqueue(changes) do
    changes = normalize_changes(changes)

    cond do
      changes == [] ->
        :ok

      is_pid(pid()) ->
        GenServer.call(__MODULE__, {:enqueue, changes}, 5_000)

      true ->
        case apply_changes(changes) do
          {:ok, _stats, volume_changes} -> VolumeIndexMaterializer.enqueue(volume_changes)
          {:error, _reason} = error -> error
        end
    end
  end

  def enqueue_deferred(changes) do
    changes = normalize_changes(changes)

    cond do
      changes == [] ->
        :ok

      is_pid(pid()) ->
        GenServer.call(__MODULE__, {:enqueue, changes}, 5_000)

      true ->
        {:error, :not_running}
    end
  end

  def flush(timeout_or_opts \\ 60_000)

  def flush(opts) when is_list(opts) do
    timeout = Keyword.get(opts, :timeout, 60_000)
    cascade? = Keyword.get(opts, :cascade, true)
    flush(timeout, cascade?)
  end

  def flush(timeout), do: flush(timeout, true)

  def flush(timeout, cascade?) do
    reply =
      case pid() do
        nil -> :ok
        _pid -> GenServer.call(__MODULE__, :flush, timeout)
      end

    case {reply, cascade?} do
      {:ok, true} -> VolumeIndexMaterializer.flush(timeout: timeout)
      _other -> reply
    end
  end

  def stats(timeout \\ 5_000) do
    case pid() do
      nil -> %{running: false, pending: 0}
      _pid -> GenServer.call(__MODULE__, :stats, timeout)
    end
  catch
    :exit, _reason -> %{running: true, status: "timeout"}
  end

  def pid, do: Process.whereis(__MODULE__)

  @impl true
  def init(opts) do
    {:ok,
     %{
       changes: %{},
       timer_ref: nil,
       dirty_since_ms: nil,
       flush_delay_ms:
         option_int(
           opts,
           :flush_delay_ms,
           Application.get_env(:sesame_dvr, :camera_index_materializer_flush_ms, @flush_delay_ms),
           0
         ),
       force_flush_ms:
         option_int(
           opts,
           :force_flush_ms,
           Application.get_env(
             :sesame_dvr,
             :camera_index_materializer_force_flush_ms,
             @force_flush_ms
           ),
           0
         ),
       slice_delay_ms:
         option_int(
           opts,
           :slice_delay_ms,
           Application.get_env(
             :sesame_dvr,
             :camera_index_materializer_slice_delay_ms,
             @slice_delay_ms
           ),
           0
         ),
       max_cameras_per_slice:
         option_int(
           opts,
           :max_cameras_per_slice,
           Application.get_env(
             :sesame_dvr,
             :camera_index_materializer_max_cameras_per_slice,
             @max_cameras_per_slice
           ),
           1
         ),
       retry_delay_ms: option_int(opts, :retry_delay_ms, @retry_delay_ms, 0),
       flushes: 0,
       failures: 0,
       materialized_cameras: 0,
       enqueued_volume_cameras: 0,
       upserted_hours: 0,
       added_hours: 0,
       updated_hours: 0,
       deleted_hours: 0,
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
       last_cursor: nil
     }}
  end

  @impl true
  def terminate(_reason, state) do
    case flush_changes(state) do
      {:ok, _state, volume_changes} -> _ = VolumeIndexMaterializer.enqueue(volume_changes)
      _other -> :ok
    end

    :ok
  end

  @impl true
  def handle_call({:enqueue, changes}, _from, state) when is_list(changes) do
    state =
      state
      |> merge_changes(changes)
      |> schedule_flush(state.flush_delay_ms)

    {:reply, :ok, state}
  end

  def handle_call(:flush, _from, state) do
    state = cancel_timer(state)

    case flush_changes(state) do
      {:ok, state, volume_changes} ->
        case VolumeIndexMaterializer.enqueue(volume_changes) do
          :ok ->
            {:reply, :ok, maybe_hibernate(state)}

          {:error, _reason} = error ->
            {:reply, error, state}
        end

      {{:error, _reason} = error, state} ->
        {:reply, error,
         state
         |> Map.update!(:failures, &(&1 + 1))
         |> schedule_flush(state.retry_delay_ms)}
    end
  end

  def handle_call(:stats, _from, state) do
    {:reply, public_stats(state), state}
  end

  @impl true
  def handle_cast({:enqueue, changes}, state) when is_list(changes) do
    state =
      state
      |> merge_changes(changes)
      |> schedule_flush(state.flush_delay_ms)

    {:noreply, state}
  end

  @impl true
  def handle_info(:flush, state) do
    state = %{state | timer_ref: nil}

    case flush_slice(state) do
      {:ok, state, volume_changes, batch} ->
        case VolumeIndexMaterializer.enqueue(volume_changes) do
          :ok ->
            {:noreply, state |> schedule_next_slice() |> maybe_hibernate()}

          {:error, reason} ->
            {:noreply, state |> requeue_batch(batch) |> retry_failed_enqueue(reason)}
        end

      {{:error, reason}, state} ->
        {:noreply, retry_failed_enqueue(state, reason)}
    end
  end

  defp retry_failed_enqueue(state, reason) do
    Logger.warning(
      "camera index materializer failed reason=#{inspect(reason)} pending=#{map_size(state.changes)}"
    )

    state
    |> Map.update!(:failures, &(&1 + 1))
    |> schedule_flush(state.retry_delay_ms)
  end

  defp public_stats(state) do
    now_ms = monotonic_ms()

    %{
      running: true,
      pending: map_size(state.changes),
      pendingCameras: map_size(state.changes),
      pendingUpserts: pending_upsert_count(state.changes),
      pendingDeletes: pending_delete_count(state.changes),
      oldestPendingAgeMs: oldest_pending_age_ms(state.changes, now_ms),
      flushDelayMs: state.flush_delay_ms,
      forceFlushMs: state.force_flush_ms,
      sliceDelayMs: state.slice_delay_ms,
      maxCamerasPerSlice: state.max_cameras_per_slice,
      flushes: state.flushes,
      failures: state.failures,
      materializedCameras: state.materialized_cameras,
      enqueuedVolumeCameras: state.enqueued_volume_cameras,
      upsertedHours: state.upserted_hours,
      addedHours: state.added_hours,
      updatedHours: state.updated_hours,
      deletedHours: state.deleted_hours,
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
      lastCursor: state.last_cursor
    }
  end

  defp merge_changes(state, changes) do
    now_ms = monotonic_ms()

    changes =
      Enum.reduce(changes, state.changes, fn change, acc ->
        Map.update(acc, camera_key(change), put_first_queued_ms(change, now_ms), fn existing ->
          merge_camera_change(existing, change, now_ms)
        end)
      end)

    %{state | changes: changes}
  end

  defp merge_camera_change(existing, change, now_ms) do
    %{
      existing
      | delete_hours: MapSet.union(existing.delete_hours, change.delete_hours),
        upserts: Map.merge(existing.upserts, change.upserts),
        skip_volume_index?: existing.skip_volume_index? and change.skip_volume_index?,
        first_queued_ms: min(existing.first_queued_ms, queued_ms(change, now_ms))
    }
  end

  defp flush_changes(%{changes: changes} = state) when map_size(changes) == 0,
    do: {:ok, state, []}

  defp flush_changes(%{changes: changes} = state) do
    started_ms = monotonic_ms()
    lag_ms = oldest_pending_age_ms(changes, started_ms)
    changes = changes |> Map.values() |> Enum.sort_by(&camera_key/1)

    case apply_changes(changes) do
      {:ok, stats, volume_changes} ->
        elapsed_ms = elapsed_ms(started_ms)

        {:ok,
         state
         |> Map.merge(%{changes: %{}, dirty_since_ms: nil})
         |> record_flush_stats(stats, elapsed_ms, lag_ms)
         |> record_slice_stats(length(changes), 0, last_camera_cursor(changes)), volume_changes}

      {:error, _reason} = error ->
        {error, state}
    end
  end

  defp flush_slice(%{changes: changes} = state) when map_size(changes) == 0,
    do: {:ok, state |> Map.put(:dirty_since_ms, nil) |> record_slice_stats(0, 0, nil), [], []}

  defp flush_slice(%{changes: changes} = state) do
    started_ms = monotonic_ms()
    {batch, batch_keys} = materializer_slice(changes, state.max_cameras_per_slice)
    lag_ms = oldest_change_age_ms(batch, started_ms)

    case apply_changes(batch) do
      {:ok, stats, volume_changes} ->
        elapsed_ms = elapsed_ms(started_ms)
        remaining_changes = Map.drop(changes, batch_keys)

        {:ok,
         state
         |> Map.merge(%{
           changes: remaining_changes,
           dirty_since_ms: dirty_since_ms_for_changes(remaining_changes)
         })
         |> record_flush_stats(stats, elapsed_ms, lag_ms)
         |> record_slice_stats(
           length(batch),
           map_size(remaining_changes),
           last_camera_cursor(batch)
         ), volume_changes, batch}

      {:error, _reason} = error ->
        {error, state}
    end
  end

  defp apply_changes(changes) when is_list(changes) do
    Enum.reduce_while(changes, {:ok, empty_apply_stats(), %{}}, fn change,
                                                                   {:ok, stats, volume_changes} ->
      case apply_camera_change(change) do
        {:ok, change_stats} ->
          volume_changes = maybe_put_volume_change(volume_changes, change)
          {:cont, {:ok, merge_apply_stats(stats, change_stats), volume_changes}}

        {:error, _reason} = error ->
          {:halt, error}
      end
    end)
    |> case do
      {:ok, stats, volume_changes} -> {:ok, stats, Map.values(volume_changes)}
      {:error, _reason} = error -> error
    end
  end

  defp apply_camera_change(%{volume: %Volume{} = volume} = change) do
    DiskIoScheduler.run(
      :camera_index_materializer,
      volume,
      fn ->
        with {:ok, current_upserts, current_deleted_hours} <- current_hour_changes(change) do
          CameraIndex.apply_hour_changes_with_stats(
            volume,
            change.camera,
            MapSet.union(change.delete_hours, current_deleted_hours),
            current_upserts,
            camera_index_opts(change)
          )
        end
      end,
      metrics: &disk_metrics/1
    )
    |> case do
      {:ok, _camera_index, stats} -> {:ok, materializer_stats(change, stats)}
      {:error, _reason} = error -> error
      :error -> {:error, :camera_index_materializer_failed}
    end
  end

  defp current_hour_changes(%{upserts: upserts} = change) when is_map(upserts) do
    opts = hour_index_summary_opts(change)

    upserts
    |> Map.values()
    |> Enum.sort_by(&{&1.camera, &1.hour_key, &1.hour_path})
    |> Enum.reduce_while({:ok, [], MapSet.new()}, fn upsert, {:ok, upserts, deletes} ->
      case current_hour_change(change.volume, upsert, opts) do
        {:ok, upsert} ->
          {:cont, {:ok, [upsert | upserts], deletes}}

        {:deleted, hour_key} ->
          {:cont, {:ok, upserts, MapSet.put(deletes, hour_key)}}

        :missing ->
          {:cont, {:ok, upserts, deletes}}
      end
    end)
    |> case do
      {:ok, upserts, deletes} -> {:ok, Enum.reverse(upserts), deletes}
      {:error, _reason} = error -> error
    end
  end

  defp current_hour_change(
         %Volume{id: volume_id},
         %{camera: camera, hour_key: hour_key, hour_path: hour_path},
         opts
       )
       when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) and
              is_binary(hour_path) do
    case HourIndexCache.latest_state(volume_id, hour_path, opts) do
      {:present, hour_index} ->
        {:ok, hour_upsert(camera, hour_key, hour_path, hour_index)}

      :deleted ->
        {:deleted, hour_key}

      :miss ->
        current_hour_change_from_disk(camera, hour_key, hour_path, opts)
    end
  end

  defp current_hour_change(_volume, _upsert, _opts), do: :missing

  defp current_hour_change_from_disk(camera, hour_key, hour_path, opts) do
    case HourIndex.load_summary(hour_path, opts) do
      {:ok, hour_index} ->
        {:ok, hour_upsert(camera, hour_key, hour_path, hour_index)}

      :error ->
        :missing
    end
  end

  defp hour_upsert(camera, hour_key, hour_path, hour_index) do
    %{
      camera: camera,
      hour_key: hour_key,
      hour_path: hour_path,
      hour_index: hour_index
    }
  end

  defp camera_index_opts(%{volume: %Volume{} = volume} = change) do
    [
      writer_id:
        Map.get(change, :writer_id) || "#{HourIndex.writer_id_for_volume(volume)}-retention",
      hour_index_writer_id:
        Map.get(change, :hour_index_writer_id) || HourIndex.writer_id_for_volume(volume),
      io_lane: :camera_index_materializer,
      io_volume: volume,
      load_writer_only: true,
      validate_loaded_placements: false,
      compression_level: 0,
      clear_reader_cache: false
    ]
  end

  defp hour_index_summary_opts(%{volume: %Volume{} = volume} = change) do
    [
      hour_index_writer_id:
        Map.get(change, :hour_index_writer_id) || HourIndex.writer_id_for_volume(volume),
      io_lane: :camera_index_materializer,
      io_volume: volume,
      load_writer_only: false,
      validate_loaded_segments: false,
      fingerprint_dir_stat: false,
      fingerprint_samples: false
    ]
  end

  defp disk_metrics({:ok, _camera_index, stats}) when is_map(stats) do
    %{
      files: Map.get(stats, :camera_index_flushes, 0),
      ops: Map.get(stats, :upserted_hours, 0) + Map.get(stats, :deleted_hours, 0)
    }
  end

  defp disk_metrics(_result), do: %{}

  defp materializer_stats(change, stats) do
    stats
    |> Map.put(:materialized_cameras, 1)
    |> Map.put(
      :enqueued_volume_cameras,
      if(Map.get(change, :skip_volume_index?, false), do: 0, else: 1)
    )
  end

  defp maybe_put_volume_change(volume_changes, %{skip_volume_index?: true}), do: volume_changes

  defp maybe_put_volume_change(volume_changes, change) do
    put_volume_change(volume_changes, change)
  end

  defp put_volume_change(volume_changes, %{volume: %Volume{} = volume, camera: camera}) do
    Map.update(
      volume_changes,
      volume_key(volume),
      %{volume: volume, cameras: MapSet.new([camera])},
      fn existing -> %{existing | cameras: MapSet.put(existing.cameras, camera)} end
    )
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

  defp record_slice_stats(state, size, remaining, cursor) do
    %{state | last_slice_size: size, last_slice_remaining: remaining, last_cursor: cursor}
  end

  defp empty_apply_stats do
    %{
      materialized_cameras: 0,
      enqueued_volume_cameras: 0,
      upserted_hours: 0,
      added_hours: 0,
      updated_hours: 0,
      deleted_hours: 0,
      camera_index_load_last_ms: 0,
      camera_index_build_last_ms: 0,
      camera_index_encode_last_ms: 0,
      camera_index_write_last_ms: 0,
      camera_index_rename_last_ms: 0,
      camera_index_cache_last_ms: 0
    }
  end

  defp merge_apply_stats(left, right) do
    %{
      materialized_cameras: sum_stat(left, right, :materialized_cameras),
      enqueued_volume_cameras: sum_stat(left, right, :enqueued_volume_cameras),
      upserted_hours: sum_stat(left, right, :upserted_hours),
      added_hours: sum_stat(left, right, :added_hours),
      updated_hours: sum_stat(left, right, :updated_hours),
      deleted_hours: sum_stat(left, right, :deleted_hours),
      camera_index_load_last_ms: Map.get(right, :camera_index_load_last_ms, 0),
      camera_index_build_last_ms: Map.get(right, :camera_index_build_last_ms, 0),
      camera_index_encode_last_ms: Map.get(right, :camera_index_encode_last_ms, 0),
      camera_index_write_last_ms: Map.get(right, :camera_index_write_last_ms, 0),
      camera_index_rename_last_ms: Map.get(right, :camera_index_rename_last_ms, 0),
      camera_index_cache_last_ms: Map.get(right, :camera_index_cache_last_ms, 0)
    }
  end

  defp sum_stat(left, right, key), do: Map.get(left, key, 0) + Map.get(right, key, 0)

  defp normalize_changes(changes) when is_list(changes),
    do: Enum.flat_map(changes, &normalize_change/1)

  defp normalize_changes(change), do: normalize_change(change)

  defp normalize_change(%{volume: %Volume{} = volume, camera: camera} = change)
       when is_binary(camera) do
    upserts =
      change
      |> Map.get(:upserts, [])
      |> normalize_upserts()
      |> Map.new(fn upsert -> {{upsert.camera, upsert.hour_key, upsert.hour_path}, upsert} end)

    delete_hours = change |> Map.get(:delete_hours, []) |> hour_key_set()

    if map_size(upserts) == 0 and MapSet.size(delete_hours) == 0 do
      []
    else
      [
        %{
          volume: volume,
          camera: camera,
          writer_id: Map.get(change, :writer_id),
          hour_index_writer_id: Map.get(change, :hour_index_writer_id),
          skip_volume_index?: Map.get(change, :skip_volume_index?, false),
          delete_hours: delete_hours,
          upserts: upserts
        }
      ]
    end
  end

  defp normalize_change(_change), do: []

  defp normalize_upserts(upserts) when is_map(upserts),
    do: upserts |> Map.values() |> normalize_upserts()

  defp normalize_upserts(upserts) when is_list(upserts) do
    Enum.flat_map(upserts, fn
      %{camera: camera, hour_key: hour_key, hour_path: hour_path} = update
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) ->
        case Map.get(update, :hour_index, %{}) do
          hour_index when is_map(hour_index) ->
            [
              %{
                camera: camera,
                hour_key: hour_key,
                hour_path: hour_path
              }
            ]

          _other ->
            []
        end

      _other ->
        []
    end)
  end

  defp normalize_upserts(_upserts), do: []

  defp hour_key_set(%MapSet{} = hour_keys), do: hour_keys |> MapSet.to_list() |> hour_key_set()

  defp hour_key_set(hour_keys) when is_list(hour_keys) do
    hour_keys
    |> Enum.filter(&is_binary/1)
    |> MapSet.new()
  end

  defp hour_key_set(hour_key) when is_binary(hour_key), do: MapSet.new([hour_key])
  defp hour_key_set(_hour_keys), do: MapSet.new()

  defp put_first_queued_ms(change, now_ms) do
    Map.put_new(change, :first_queued_ms, queued_ms(change, now_ms))
  end

  defp queued_ms(%{first_queued_ms: value}, _now_ms) when is_integer(value), do: value
  defp queued_ms(_change, now_ms), do: now_ms

  defp pending_upsert_count(changes) do
    changes
    |> Map.values()
    |> Enum.reduce(0, fn change, acc -> acc + map_size(change.upserts) end)
  end

  defp pending_delete_count(changes) do
    changes
    |> Map.values()
    |> Enum.reduce(0, fn change, acc -> acc + MapSet.size(change.delete_hours) end)
  end

  defp oldest_pending_age_ms(changes, _now_ms) when map_size(changes) == 0, do: 0

  defp oldest_pending_age_ms(changes, now_ms) do
    changes
    |> Map.values()
    |> Enum.map(&queued_ms(&1, now_ms))
    |> Enum.min(fn -> now_ms end)
    |> then(&(now_ms - &1))
    |> max(0)
  end

  defp oldest_change_age_ms([], _now_ms), do: 0

  defp oldest_change_age_ms(changes, now_ms) do
    changes
    |> Enum.map(&queued_ms(&1, now_ms))
    |> Enum.min(fn -> now_ms end)
    |> then(&(now_ms - &1))
    |> max(0)
  end

  defp dirty_since_ms_for_changes(changes) when map_size(changes) == 0, do: nil

  defp dirty_since_ms_for_changes(changes) do
    changes
    |> Map.values()
    |> Enum.map(&queued_ms(&1, monotonic_ms()))
    |> Enum.min(fn -> nil end)
  end

  defp materializer_slice(changes, limit) do
    batch =
      changes
      |> Map.values()
      |> Enum.sort_by(&camera_key/1)
      |> Enum.take(max(limit, 1))

    {batch, Enum.map(batch, &camera_key/1)}
  end

  defp requeue_batch(state, []), do: state

  defp requeue_batch(%{changes: changes} = state, batch) do
    changes =
      Enum.reduce(batch, changes, fn change, acc ->
        Map.put(acc, camera_key(change), change)
      end)

    %{state | changes: changes, dirty_since_ms: dirty_since_ms_for_changes(changes)}
  end

  defp schedule_next_slice(%{changes: changes} = state) when map_size(changes) == 0,
    do: %{state | dirty_since_ms: nil}

  defp schedule_next_slice(state), do: schedule_flush(state, state.slice_delay_ms)

  defp schedule_flush(%{timer_ref: timer_ref} = state, _delay_ms) when not is_nil(timer_ref),
    do: state

  defp schedule_flush(state, delay_ms) do
    now_ms = monotonic_ms()
    dirty_since_ms = state.dirty_since_ms || now_ms

    delay_ms =
      delay_ms
      |> option_int(state.flush_delay_ms, 0)
      |> delay_with_force_window(now_ms, dirty_since_ms, state.force_flush_ms)

    %{
      state
      | dirty_since_ms: dirty_since_ms,
        timer_ref: Process.send_after(self(), :flush, delay_ms)
    }
  end

  defp delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, force_ms)
       when not is_integer(force_ms) or force_ms <= 0,
       do: delay_ms

  defp delay_with_force_window(delay_ms, now_ms, dirty_since_ms, force_ms) do
    min(delay_ms, max(dirty_since_ms + force_ms - now_ms, 0))
  end

  defp cancel_timer(%{timer_ref: nil} = state), do: state

  defp cancel_timer(%{timer_ref: timer_ref} = state) do
    _ = Process.cancel_timer(timer_ref)
    %{state | timer_ref: nil}
  end

  defp maybe_hibernate(%{changes: changes} = state) when map_size(changes) == 0, do: state
  defp maybe_hibernate(state), do: state

  defp camera_key(%{volume: %Volume{} = volume, camera: camera}),
    do: {volume.id, volume.root, camera}

  defp volume_key(%Volume{id: id, root: root}), do: {id, root}

  defp last_camera_cursor([]), do: nil

  defp last_camera_cursor(changes) do
    case List.last(changes) do
      %{volume: %Volume{id: volume_id}, camera: camera} -> "#{volume_id}/#{camera}"
      _other -> nil
    end
  end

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

  defp monotonic_ms, do: System.monotonic_time(:millisecond)
  defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
end
