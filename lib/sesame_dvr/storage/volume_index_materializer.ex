defmodule SesameDvr.Storage.VolumeIndexMaterializer do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeIndex

  @flush_delay_ms 10 * 60 * 1_000
  @force_flush_ms 20 * 60 * 1_000
  @retry_delay_ms 5_000
  @slice_delay_ms 250
  @max_volumes_per_slice 2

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
          {:ok, _stats} -> :ok
          {:error, _reason} = error -> error
        end
    end
  end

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
           Application.get_env(:sesame_dvr, :volume_index_materializer_flush_ms, @flush_delay_ms),
           0
         ),
       force_flush_ms:
         option_int(
           opts,
           :force_flush_ms,
           Application.get_env(
             :sesame_dvr,
             :volume_index_materializer_force_flush_ms,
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
             :volume_index_materializer_slice_delay_ms,
             @slice_delay_ms
           ),
           0
         ),
       max_volumes_per_slice:
         option_int(
           opts,
           :max_volumes_per_slice,
           Application.get_env(
             :sesame_dvr,
             :volume_index_materializer_max_volumes_per_slice,
             @max_volumes_per_slice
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
       last_slice_size: 0,
       last_slice_remaining: 0,
       last_cursor: nil
     }}
  end

  @impl true
  def terminate(_reason, state) do
    _ = flush_changes(state)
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
      {:ok, state} ->
        {:reply, :ok, maybe_hibernate(state)}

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
      {:ok, state} ->
        {:noreply, state |> schedule_next_slice() |> maybe_hibernate()}

      {{:error, reason}, state} ->
        Logger.warning(
          "volume index materializer failed reason=#{inspect(reason)} pending=#{map_size(state.changes)}"
        )

        {:noreply,
         state
         |> Map.update!(:failures, &(&1 + 1))
         |> schedule_flush(state.retry_delay_ms)}
    end
  end

  defp public_stats(state) do
    now_ms = monotonic_ms()

    %{
      running: true,
      pending: map_size(state.changes),
      pendingVolumes: map_size(state.changes),
      pendingCameras: pending_camera_count(state.changes),
      oldestPendingAgeMs: oldest_pending_age_ms(state.changes, now_ms),
      flushDelayMs: state.flush_delay_ms,
      forceFlushMs: state.force_flush_ms,
      sliceDelayMs: state.slice_delay_ms,
      maxVolumesPerSlice: state.max_volumes_per_slice,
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
      lastCursor: state.last_cursor
    }
  end

  defp merge_changes(state, changes) do
    now_ms = monotonic_ms()

    changes =
      Enum.reduce(changes, state.changes, fn change, acc ->
        Map.update(
          acc,
          volume_key(change.volume),
          put_first_queued_ms(change, now_ms),
          fn existing ->
            %{
              existing
              | cameras: MapSet.union(existing.cameras, change.cameras),
                first_queued_ms: min(existing.first_queued_ms, queued_ms(change, now_ms))
            }
          end
        )
      end)

    %{state | changes: changes}
  end

  defp flush_changes(%{changes: changes} = state) when map_size(changes) == 0,
    do: {:ok, state}

  defp flush_changes(%{changes: changes} = state) do
    started_ms = monotonic_ms()
    lag_ms = oldest_pending_age_ms(changes, started_ms)
    changes = changes |> Map.values() |> Enum.sort_by(&volume_key(&1.volume))

    case apply_changes(changes) do
      {:ok, stats} ->
        elapsed_ms = elapsed_ms(started_ms)

        {:ok,
         state
         |> Map.merge(%{changes: %{}, dirty_since_ms: nil})
         |> record_flush_stats(stats, elapsed_ms, lag_ms)
         |> record_slice_stats(length(changes), 0, last_volume_cursor(changes))}

      {:error, _reason} = error ->
        {error, state}
    end
  end

  defp flush_slice(%{changes: changes} = state) when map_size(changes) == 0,
    do: {:ok, state |> Map.put(:dirty_since_ms, nil) |> record_slice_stats(0, 0, nil)}

  defp flush_slice(%{changes: changes} = state) do
    started_ms = monotonic_ms()
    {batch, batch_keys} = materializer_slice(changes, state.max_volumes_per_slice)
    lag_ms = oldest_change_age_ms(batch, started_ms)

    case apply_changes(batch) do
      {:ok, stats} ->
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
           last_volume_cursor(batch)
         )}

      {:error, _reason} = error ->
        {error, state}
    end
  end

  defp apply_changes(changes) when is_list(changes) do
    Enum.reduce_while(changes, {:ok, empty_apply_stats()}, fn change, {:ok, acc} ->
      case apply_volume_change(change) do
        {:ok, stats} -> {:cont, {:ok, merge_apply_stats(acc, stats)}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp apply_volume_change(%{volume: %Volume{} = volume, cameras: cameras}) do
    DiskIoScheduler.run(
      :volume_index_materializer,
      volume,
      fn -> do_apply_volume_change(volume, MapSet.to_list(cameras)) end,
      metrics: &disk_metrics/1
    )
  end

  defp do_apply_volume_change(%Volume{} = volume, cameras) do
    cameras = cameras |> Enum.filter(&is_binary/1) |> Enum.sort()
    load_started_ms = monotonic_ms()
    {camera_indexes, deleted_cameras} = volume_camera_updates(volume, cameras)
    load_ms = elapsed_ms(load_started_ms)

    write_started_ms = monotonic_ms()

    with {:ok, upsert_writes} <- upsert_volume_cameras(volume, camera_indexes),
         {:ok, tombstone_writes} <- tombstone_volume_cameras(volume, deleted_cameras) do
      {:ok,
       %{
         materialized_volumes: 1,
         materialized_cameras: length(cameras),
         upserted_cameras: map_size(camera_indexes),
         deleted_cameras: length(deleted_cameras),
         volume_index_writes: upsert_writes + tombstone_writes,
         load_camera_last_ms: load_ms,
         write_last_ms: elapsed_ms(write_started_ms)
       }}
    end
  end

  defp volume_camera_updates(%Volume{} = volume, cameras) do
    Enum.reduce(cameras, {%{}, []}, fn camera, {camera_indexes, deleted_cameras} ->
      case CameraIndex.load(volume, camera, validate_loaded_placements: false) do
        {:ok, %{hours: hours} = camera_index} when is_map(hours) and map_size(hours) > 0 ->
          {Map.put(camera_indexes, camera, camera_index), deleted_cameras}

        _empty_or_missing ->
          {camera_indexes, [camera | deleted_cameras]}
      end
    end)
    |> then(fn {camera_indexes, deleted_cameras} ->
      {camera_indexes, Enum.sort(deleted_cameras)}
    end)
  end

  defp upsert_volume_cameras(_volume, camera_indexes) when map_size(camera_indexes) == 0,
    do: {:ok, 0}

  defp upsert_volume_cameras(volume, camera_indexes) do
    case VolumeIndex.upsert_cameras(volume, camera_indexes, volume_index_opts(volume)) do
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

  defp volume_index_opts(volume) do
    [
      writer_id: materializer_writer_id(volume),
      io_lane: :volume_index_materializer,
      io_volume: volume,
      load_writer_only: true,
      validate_loaded_placements: false,
      compression_level: 0
    ]
  end

  defp materializer_writer_id(%Volume{} = volume) do
    "#{HourIndex.writer_id_for_volume(volume)}-retention-materializer"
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

  defp record_slice_stats(state, size, remaining, cursor) do
    %{state | last_slice_size: size, last_slice_remaining: remaining, last_cursor: cursor}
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

  defp normalize_changes(changes) when is_list(changes),
    do: Enum.flat_map(changes, &normalize_change/1)

  defp normalize_changes(change), do: normalize_change(change)

  defp normalize_change(%{volume: %Volume{} = volume, cameras: cameras}) do
    camera_set = camera_set(cameras)
    if MapSet.size(camera_set) == 0, do: [], else: [%{volume: volume, cameras: camera_set}]
  end

  defp normalize_change(%{volume: %Volume{} = volume, camera: camera}) when is_binary(camera),
    do: [%{volume: volume, cameras: MapSet.new([camera])}]

  defp normalize_change(_change), do: []

  defp camera_set(%MapSet{} = cameras), do: cameras |> MapSet.to_list() |> camera_set()

  defp camera_set(cameras) when is_list(cameras) do
    cameras
    |> Enum.filter(&is_binary/1)
    |> MapSet.new()
  end

  defp camera_set(camera) when is_binary(camera), do: MapSet.new([camera])
  defp camera_set(_cameras), do: MapSet.new()

  defp put_first_queued_ms(change, now_ms) do
    Map.put_new(change, :first_queued_ms, queued_ms(change, now_ms))
  end

  defp queued_ms(%{first_queued_ms: value}, _now_ms) when is_integer(value), do: value
  defp queued_ms(_change, now_ms), do: now_ms

  defp pending_camera_count(changes) do
    changes
    |> Map.values()
    |> Enum.reduce(0, fn change, acc -> acc + MapSet.size(change.cameras) end)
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
      |> Enum.sort_by(&volume_key(&1.volume))
      |> Enum.take(max(limit, 1))

    {batch, Enum.map(batch, &volume_key(&1.volume))}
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

  defp volume_key(%Volume{id: id, root: root}), do: {id, root}

  defp last_volume_cursor([]), do: nil

  defp last_volume_cursor(changes) do
    case List.last(changes) do
      %{volume: %Volume{id: volume_id}} -> volume_id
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
