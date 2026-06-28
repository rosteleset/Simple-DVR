defmodule SesameDvr.Storage.GlobalCatalog do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.RawFileIO

  @version 1
  @dir ".sesame-dvr"
  @filename "global_segment_catalog.term"
  @cache_table :sesame_dvr_global_catalog_cache
  @cache_max_size 64
  @catalog_rebuild_concurrency_env "SESAME_DVR_CATALOG_REBUILD_CONCURRENCY"
  @hidx_actual_catalog_rebuild_ttl_ms 5 * 60 * 1_000

  def path(%Volume{root: root}) when is_binary(root) do
    Path.join([root, @dir, @filename])
  end

  def load(%Volume{} = volume) do
    catalog_path = path(volume)

    with {:ok, fingerprint} <- file_fingerprint(catalog_path),
         :error <- cached_catalog(catalog_path, volume.id, fingerprint),
         {:ok, catalog} <- load_uncached(volume, catalog_path),
         :ok <- put_cached_catalog(catalog_path, volume.id, fingerprint, catalog) do
      {:ok, catalog}
    else
      {:ok, catalog} -> {:ok, catalog}
      _other -> load_uncached(volume, catalog_path)
    end
  end

  defp load_uncached(%Volume{} = volume, catalog_path) do
    with {:ok, body} <- RawFileIO.read(catalog_path, source: :global_catalog_load),
         {:ok, catalog} <- decode(body),
         :ok <- validate(catalog, volume.id) do
      {:ok, catalog}
    else
      _other -> :error
    end
  end

  def save(%Volume{} = volume, catalog, opts \\ []) when is_map(catalog) do
    catalog = catalog |> Map.put(:version, @version) |> Map.put(:volume_id, volume.id)
    catalog_path = path(volume)
    tmp_path = RawFileIO.tmp_path(catalog_path)
    compression_level = Keyword.get(opts, :compression_level, 6)
    payload = encode(catalog, compression_level)
    raw_opts = raw_source_opts(opts, :global_catalog_save)

    with :ok <- RawFileIO.mkdir_p(Path.dirname(catalog_path), raw_opts),
         :ok <- RawFileIO.write(tmp_path, payload, raw_opts),
         :ok <- RawFileIO.rename(tmp_path, catalog_path, raw_opts),
         :ok <- refresh_cached_catalog(catalog_path, volume.id, catalog),
         :ok <- maybe_clear_reader_view_cache(opts) do
      :ok
    else
      {:error, _reason} = error ->
        _ = RawFileIO.rm(tmp_path, raw_opts)
        error
    end
  end

  def rebuild(%Volume{} = volume, opts \\ []) do
    camera_names = catalog_camera_names(opts)
    catalog = build(volume, opts)
    emit_progress(Keyword.get(opts, :progress), %{phase: "save_started", volumeId: volume.id})

    with :ok <-
           with_write_lock(volume, fn ->
             catalog_to_save = catalog_for_rebuild_save(catalog, volume, camera_names)
             save(volume, catalog_to_save, opts)
           end) do
      emit_progress(Keyword.get(opts, :progress), %{phase: "save_completed", volumeId: volume.id})
      {:ok, catalog}
    end
  end

  def concurrency_limits(cameras_total \\ nil) do
    max = max_camera_concurrency(cameras_total)

    %{
      min: 1,
      max: max,
      default: default_camera_concurrency() |> min(max) |> max(1)
    }
  end

  def upsert_hour(
        %Volume{} = volume,
        camera,
        hour_key,
        hour_path,
        hour_index,
        opts \\ []
      )
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_map(hour_index) do
    upsert_hours(
      volume,
      [
        %{
          camera: camera,
          hour_key: hour_key,
          hour_path: hour_path,
          hour_index: hour_index
        }
      ],
      opts
    )
  end

  def upsert_hours(%Volume{} = volume, updates, opts \\ []) when is_list(updates) do
    updates = normalize_hour_updates(updates)

    if updates == [] do
      load(volume)
    else
      do_upsert_hours(volume, updates, opts)
    end
  end

  defp do_upsert_hours(%Volume{} = volume, updates, opts) do
    with_write_lock(volume, fn ->
      catalog =
        case load(volume) do
          {:ok, catalog} -> catalog
          :error -> empty_catalog(volume)
        end

      cameras = Enum.reduce(updates, catalog.cameras, &upsert_hour_update(volume, &1, &2))

      catalog =
        catalog
        |> Map.put(:updated_at_unix, System.system_time(:second))
        |> Map.put(:cameras, cameras)

      with :ok <- save(volume, catalog, opts) do
        {:ok, catalog}
      end
    end)
  end

  defp normalize_hour_updates(updates) do
    updates
    |> List.flatten()
    |> Enum.flat_map(fn
      %{
        camera: camera,
        hour_key: hour_key,
        hour_path: hour_path,
        hour_index: hour_index
      }
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_map(hour_index) ->
        [
          %{
            camera: camera,
            hour_key: hour_key,
            hour_path: hour_path,
            hour_index: hour_index
          }
        ]

      _other ->
        []
    end)
  end

  defp normalize_delete_hours_by_camera(deletes_by_camera) when is_map(deletes_by_camera) do
    Enum.reduce(deletes_by_camera, %{}, fn
      {camera, hour_keys}, acc when is_binary(camera) ->
        hour_key_set =
          hour_keys
          |> normalize_delete_hour_keys()
          |> MapSet.new()

        if MapSet.size(hour_key_set) == 0 do
          acc
        else
          Map.put(acc, camera, hour_key_set)
        end

      _other, acc ->
        acc
    end)
  end

  defp normalize_delete_hour_keys(%MapSet{} = hour_keys), do: MapSet.to_list(hour_keys)

  defp normalize_delete_hour_keys(hour_keys) when is_list(hour_keys),
    do: Enum.filter(hour_keys, &is_binary/1)

  defp normalize_delete_hour_keys(hour_key) when is_binary(hour_key), do: [hour_key]
  defp normalize_delete_hour_keys(_other), do: []

  defp apply_deleted_hours(cameras, deletes_by_camera) when is_map(cameras) do
    Enum.reduce(deletes_by_camera, cameras, fn {camera, hour_key_set}, cameras ->
      camera_hours =
        cameras
        |> Map.get(camera, %{})
        |> Map.drop(MapSet.to_list(hour_key_set))

      if map_size(camera_hours) == 0 do
        Map.delete(cameras, camera)
      else
        Map.put(cameras, camera, camera_hours)
      end
    end)
  end

  defp upsert_hour_update(
         %Volume{} = volume,
         %{camera: camera, hour_key: hour_key, hour_path: hour_path, hour_index: hour_index},
         cameras
       ) do
    placement = hour_placement(volume, hour_path, hour_index)

    Map.update(cameras, camera, %{hour_key => [placement]}, fn hours ->
      Map.put(hours, hour_key, [placement])
    end)
  end

  def delete_hours(%Volume{} = volume, camera, hour_keys)
      when is_binary(camera) and is_list(hour_keys) do
    hour_key_set =
      hour_keys
      |> Enum.filter(&is_binary/1)
      |> MapSet.new()

    if MapSet.size(hour_key_set) == 0 do
      :ok
    else
      with_write_lock(volume, fn ->
        case load(volume) do
          {:ok, catalog} ->
            camera_hours =
              catalog.cameras
              |> Map.get(camera, %{})
              |> Map.drop(MapSet.to_list(hour_key_set))

            cameras =
              if map_size(camera_hours) == 0 do
                Map.delete(catalog.cameras, camera)
              else
                Map.put(catalog.cameras, camera, camera_hours)
              end

            catalog =
              catalog
              |> Map.put(:updated_at_unix, System.system_time(:second))
              |> Map.put(:cameras, cameras)

            save(volume, catalog)

          :error ->
            :ok
        end
      end)
    end
  end

  def delete_camera(%Volume{} = volume, camera) when is_binary(camera) do
    with_write_lock(volume, fn ->
      case load(volume) do
        {:ok, catalog} ->
          catalog =
            catalog
            |> Map.put(:updated_at_unix, System.system_time(:second))
            |> Map.put(:cameras, Map.delete(catalog.cameras, camera))

          save(volume, catalog)

        :error ->
          :ok
      end
    end)
  end

  def apply_retention_changes(%Volume{} = volume, deletes_by_camera, hour_updates, opts \\ [])
      when is_map(deletes_by_camera) and is_list(hour_updates) do
    deletes_by_camera = normalize_delete_hours_by_camera(deletes_by_camera)
    hour_updates = normalize_hour_updates(hour_updates)

    if map_size(deletes_by_camera) == 0 and hour_updates == [] do
      :ok
    else
      with_write_lock(volume, fn ->
        catalog =
          case load(volume) do
            {:ok, catalog} -> catalog
            :error -> empty_catalog(volume)
          end

        cameras =
          catalog.cameras
          |> apply_deleted_hours(deletes_by_camera)
          |> then(fn cameras ->
            Enum.reduce(hour_updates, cameras, &upsert_hour_update(volume, &1, &2))
          end)

        catalog =
          catalog
          |> Map.put(:updated_at_unix, System.system_time(:second))
          |> Map.put(:cameras, cameras)

        save(volume, catalog, opts)
      end)
    end
  end

  def build(%Volume{} = volume, opts \\ []) do
    segments_root = ArchiveStorage.segments_root(volume)
    progress = Keyword.get(opts, :progress)
    camera_names = catalog_camera_names(opts)
    camera_filter = MapSet.new(camera_names)

    camera_infos =
      segments_root
      |> safe_ls()
      |> Enum.filter(fn camera ->
        MapSet.size(camera_filter) == 0 or MapSet.member?(camera_filter, camera)
      end)
      |> Enum.filter(fn camera ->
        RawFileIO.dir?(Path.join(segments_root, camera), source: :global_catalog_camera_dir)
      end)
      |> Enum.map(fn camera ->
        camera_path = Path.join(segments_root, camera)

        %{
          camera: camera,
          camera_path: camera_path,
          hour_dirs: StorageLayout.list_hour_dirs(camera_path)
        }
      end)

    cameras_total = length(camera_infos)
    hours_total = Enum.reduce(camera_infos, 0, fn info, acc -> acc + length(info.hour_dirs) end)
    concurrency = camera_concurrency(opts, cameras_total)
    concurrency_limits = concurrency_limits(cameras_total)

    emit_progress(progress, %{
      phase: "scan_started",
      volumeId: volume.id,
      camerasDone: 0,
      camerasTotal: cameras_total,
      catalogConcurrency: concurrency,
      catalogConcurrencyTarget: concurrency,
      catalogConcurrencyMin: concurrency_limits.min,
      catalogConcurrencyMax: concurrency_limits.max,
      catalogConcurrencyActive: 0,
      percent: 0,
      hours: 0,
      segments: 0
    })

    {cameras, _totals} =
      build_camera_catalogs(volume, camera_infos, hours_total, concurrency, opts)

    %{
      version: @version,
      volume_id: volume.id,
      updated_at_unix: System.system_time(:second),
      cameras: cameras
    }
  end

  def merge(catalogs) when is_list(catalogs) do
    Enum.reduce(catalogs, %{version: @version, cameras: %{}}, fn
      %{volume_id: volume_id, cameras: cameras}, acc when is_map(cameras) ->
        merged_cameras =
          Enum.reduce(cameras, acc.cameras, fn {camera, hours}, camera_acc ->
            Map.update(camera_acc, camera, tag_volume(hours, volume_id), fn existing ->
              Map.merge(existing, tag_volume(hours, volume_id), fn _hour, left, right ->
                left ++ right
              end)
            end)
          end)

        %{acc | cameras: merged_cameras}

      _other, acc ->
        acc
    end)
  end

  defp camera_catalog(volume, camera, camera_path, opts) do
    progress = Keyword.get(opts, :progress)
    progress_context = Keyword.get(opts, :progress_context, %{})

    hour_dirs =
      Keyword.get_lazy(opts, :hour_dirs, fn -> StorageLayout.list_hour_dirs(camera_path) end)

    camera_hours_total = length(hour_dirs)

    emit_progress(progress, %{
      phase: "camera_started",
      volumeId: volume.id,
      currentCamera: camera,
      camerasDone: Map.get(progress_context, :camerasDone, 0),
      camerasTotal: Map.get(progress_context, :camerasTotal, 0),
      cameraHoursDone: 0,
      cameraHoursTotal: camera_hours_total,
      percent:
        progress_percent(
          Map.get(progress_context, :camerasDone, 0),
          Map.get(progress_context, :camerasTotal, 0)
        ),
      hours: Map.get(progress_context, :hoursOffset, 0),
      segments: Map.get(progress_context, :segmentsOffset, 0)
    })

    {hours, counts} =
      do_camera_catalog(volume, camera, camera_path, hour_dirs, opts, fn phase,
                                                                         camera_counts,
                                                                         hour_index,
                                                                         _segment_delta ->
        emit_progress(progress, %{
          phase: phase,
          volumeId: volume.id,
          currentCamera: camera,
          camerasDone: Map.get(progress_context, :camerasDone, 0),
          camerasTotal: Map.get(progress_context, :camerasTotal, 0),
          cameraHoursDone: hour_index,
          cameraHoursTotal: camera_hours_total,
          percent:
            progress_percent(
              Map.get(progress_context, :camerasDone, 0),
              Map.get(progress_context, :camerasTotal, 0),
              hour_index,
              max(camera_hours_total, 1)
            ),
          hours: Map.get(progress_context, :hoursOffset, 0) + camera_counts.hours,
          segments: Map.get(progress_context, :segmentsOffset, 0) + camera_counts.segments
        })
      end)

    hours =
      Map.new(hours, fn {hour_key, placements} -> {hour_key, Enum.reverse(placements)} end)

    {hours, counts}
  end

  defp build_camera_catalogs(volume, camera_infos, _hours_total, concurrency, opts)
       when length(camera_infos) <= 1 do
    progress = Keyword.get(opts, :progress)
    cameras_total = length(camera_infos)
    concurrency_limits = concurrency_limits(cameras_total)

    camera_infos
    |> Enum.with_index()
    |> Enum.reduce({%{}, %{hours: 0, segments: 0}}, fn {info, index}, {acc, totals} ->
      camera_opts =
        opts
        |> Keyword.put(:hour_dirs, info.hour_dirs)
        |> Keyword.put(:progress_context, %{
          camerasDone: index,
          camerasTotal: cameras_total,
          hoursOffset: totals.hours,
          segmentsOffset: totals.segments
        })

      {camera_hours, camera_counts} =
        camera_catalog(volume, info.camera, info.camera_path, camera_opts)

      totals = %{
        hours: totals.hours + camera_counts.hours,
        segments: totals.segments + camera_counts.segments
      }

      emit_progress(progress, %{
        phase: "camera_done",
        volumeId: volume.id,
        currentCamera: info.camera,
        camerasDone: index + 1,
        camerasTotal: cameras_total,
        cameraHoursDone: camera_counts.hours,
        cameraHoursTotal: camera_counts.hours,
        catalogConcurrency: concurrency,
        catalogConcurrencyTarget: concurrency,
        catalogConcurrencyMin: concurrency_limits.min,
        catalogConcurrencyMax: concurrency_limits.max,
        catalogConcurrencyActive: 0,
        percent: progress_percent(index + 1, cameras_total),
        hours: totals.hours,
        segments: totals.segments
      })

      if camera_hours == %{} do
        {acc, totals}
      else
        {Map.put(acc, info.camera, camera_hours), totals}
      end
    end)
  end

  defp build_camera_catalogs(volume, camera_infos, hours_total, concurrency, opts) do
    progress = Keyword.get(opts, :progress)
    cameras_total = length(camera_infos)
    concurrency_limits = concurrency_limits(cameras_total)
    concurrency_provider = catalog_concurrency_provider(opts, cameras_total, concurrency)

    {:ok, counter} =
      Agent.start_link(fn ->
        %{
          cameras_done: 0,
          cameras_total: cameras_total,
          hours_done: 0,
          hours_total: hours_total,
          segments: 0,
          catalog_concurrency: concurrency,
          catalog_concurrency_target: concurrency,
          catalog_concurrency_min: concurrency_limits.min,
          catalog_concurrency_max: concurrency_limits.max,
          catalog_concurrency_active: 0
        }
      end)

    try do
      results =
        run_parallel_camera_catalogs(
          volume,
          camera_infos,
          %{},
          [],
          counter,
          progress,
          opts,
          concurrency_provider,
          concurrency
        )

      Enum.reduce(results, {%{}, %{hours: 0, segments: 0}}, fn {camera, camera_hours,
                                                                camera_counts},
                                                               {acc, totals} ->
        totals = %{
          hours: totals.hours + camera_counts.hours,
          segments: totals.segments + camera_counts.segments
        }

        if camera_hours == %{} do
          {acc, totals}
        else
          {Map.put(acc, camera, camera_hours), totals}
        end
      end)
    after
      Agent.stop(counter)
    end
  end

  defp run_parallel_camera_catalogs(
         volume,
         pending,
         running,
         results,
         counter,
         progress,
         opts,
         concurrency_provider,
         fallback_concurrency
       ) do
    {pending, running} =
      start_pending_camera_catalogs(
        volume,
        pending,
        running,
        counter,
        progress,
        opts,
        concurrency_provider,
        fallback_concurrency
      )

    if pending == [] and map_size(running) == 0 do
      Enum.reverse(results)
    else
      receive do
        {ref, {camera, camera_hours, camera_counts}} ->
          case Map.pop(running, ref) do
            {nil, running} ->
              run_parallel_camera_catalogs(
                volume,
                pending,
                running,
                results,
                counter,
                progress,
                opts,
                concurrency_provider,
                fallback_concurrency
              )

            {%Task{} = task, running} ->
              Process.demonitor(task.ref, [:flush])

              target_concurrency =
                current_catalog_concurrency(concurrency_provider, fallback_concurrency)

              update_counter_concurrency(counter, target_concurrency, map_size(running))
              emit_parallel_camera_done(counter, progress, volume.id, camera, camera_counts)

              run_parallel_camera_catalogs(
                volume,
                pending,
                running,
                [{camera, camera_hours, camera_counts} | results],
                counter,
                progress,
                opts,
                concurrency_provider,
                fallback_concurrency
              )
          end

        {:DOWN, ref, :process, _pid, reason} ->
          case Map.pop(running, ref) do
            {nil, running} ->
              run_parallel_camera_catalogs(
                volume,
                pending,
                running,
                results,
                counter,
                progress,
                opts,
                concurrency_provider,
                fallback_concurrency
              )

            {%Task{}, _running} ->
              raise "catalog camera rebuild failed: #{inspect(reason)}"
          end
      after
        500 ->
          run_parallel_camera_catalogs(
            volume,
            pending,
            running,
            results,
            counter,
            progress,
            opts,
            concurrency_provider,
            fallback_concurrency
          )
      end
    end
  end

  defp start_pending_camera_catalogs(
         volume,
         pending,
         running,
         counter,
         progress,
         opts,
         concurrency_provider,
         fallback_concurrency
       ) do
    target_concurrency = current_catalog_concurrency(concurrency_provider, fallback_concurrency)
    update_counter_concurrency(counter, target_concurrency, map_size(running))

    slots = max(target_concurrency - map_size(running), 0)
    {to_start, pending} = Enum.split(pending, slots)

    running =
      Enum.reduce(to_start, running, fn info, acc ->
        task = start_camera_catalog_task(volume, info, counter, progress, opts)
        acc = Map.put(acc, task.ref, task)
        update_counter_concurrency(counter, target_concurrency, map_size(acc))
        acc
      end)

    {pending, running}
  end

  defp start_camera_catalog_task(volume, info, counter, progress, opts) do
    Task.async(fn ->
      _old_priority = Process.flag(:priority, :low)

      camera_progress = fn phase, _camera_counts, hour_index, segment_delta ->
        update_parallel_progress(
          counter,
          progress,
          phase,
          volume.id,
          info.camera,
          hour_index,
          segment_delta,
          length(info.hour_dirs)
        )
      end

      camera_progress.("camera_started", %{hours: 0, segments: 0}, 0, 0)

      {camera_hours, camera_counts} =
        do_camera_catalog(
          volume,
          info.camera,
          info.camera_path,
          info.hour_dirs,
          opts,
          camera_progress
        )

      {info.camera, camera_hours, camera_counts}
    end)
  end

  defp do_camera_catalog(volume, camera, _camera_path, hour_dirs, opts, progress_fun) do
    {hours, counts} =
      hour_dirs
      |> Enum.with_index(1)
      |> Enum.reduce({%{}, %{hours: 0, segments: 0}}, fn {%{hour_key: hour_key, path: hour_path},
                                                          hour_index},
                                                         {acc, counts} ->
        hour_opts =
          opts
          |> Keyword.put_new(:hour_index_writer_id, HourIndex.writer_id_for_volume(volume))

        case load_catalog_hour_index(volume, camera, hour_key, hour_path, hour_opts) do
          {:ok, index} ->
            placement = hour_placement(volume, hour_path, index)
            segment_count = get_in(placement, [:summary, :count]) || 0

            counts = %{
              hours: counts.hours + 1,
              segments: counts.segments + segment_count
            }

            progress_fun.("hour_done", counts, hour_index, segment_count)
            {Map.update(acc, hour_key, [placement], &[placement | &1]), counts}

          {:error, _reason} ->
            progress_fun.("hour_skipped", counts, hour_index, 0)
            {acc, counts}
        end
      end)

    hours =
      Map.new(hours, fn {hour_key, placements} -> {hour_key, Enum.reverse(placements)} end)

    {hours, counts}
  end

  defp load_catalog_hour_index(%Volume{} = volume, camera, hour_key, hour_path, opts) do
    if actual_index_hour_read_enabled?(opts) do
      opts = Keyword.put_new(opts, :hidx_actual_ttl_ms, @hidx_actual_catalog_rebuild_ttl_ms)

      case ActualIndexState.hidx_hour_snapshot(volume, camera, hour_key, hour_path, opts) do
        {:ok, %{hour_index: index}} when is_map(index) ->
          {:ok, index}

        :unavailable ->
          legacy_catalog_hour_index(camera, hour_key, hour_path, opts)

        _other ->
          {:error, :actual_hour_index_missing}
      end
    else
      legacy_catalog_hour_index(camera, hour_key, hour_path, opts)
    end
  end

  defp actual_index_hour_read_enabled?(opts) do
    not Keyword.get(opts, :actual_index_internal?, false) and
      Keyword.get(opts, :read_from_actual_index?, true) != false
  end

  defp legacy_catalog_hour_index(camera, hour_key, hour_path, opts) do
    opts =
      opts
      |> Keyword.put(:actual_index_internal?, true)
      |> Keyword.put(:legacy_hour_index_read?, true)
      |> Keyword.put(:legacy_hour_index_write?, true)

    HourIndex.ensure(camera, hour_key, hour_path, opts)
  end

  defp update_parallel_progress(
         counter,
         progress,
         phase,
         volume_id,
         camera,
         hour_index,
         segment_delta,
         camera_hours_total
       ) do
    snapshot =
      Agent.get_and_update(counter, fn state ->
        state = %{
          state
          | hours_done: state.hours_done + progress_hour_increment(phase),
            segments: state.segments + progress_segment_increment(phase, segment_delta)
        }

        {state, state}
      end)

    emit_progress(
      progress,
      %{
        phase: phase,
        volumeId: volume_id,
        currentCamera: camera,
        camerasDone: snapshot.cameras_done,
        camerasTotal: snapshot.cameras_total,
        cameraHoursDone: hour_index,
        cameraHoursTotal: camera_hours_total,
        percent: progress_percent(snapshot.hours_done, max(snapshot.hours_total, 1)),
        hours: snapshot.hours_done,
        segments: snapshot.segments
      }
      |> Map.merge(concurrency_progress(snapshot))
    )
  end

  defp progress_hour_increment("hour_done"), do: 1
  defp progress_hour_increment("hour_skipped"), do: 1
  defp progress_hour_increment(_phase), do: 0

  defp progress_segment_increment("hour_done", segment_delta) when is_integer(segment_delta),
    do: segment_delta

  defp progress_segment_increment(_phase, _segment_delta), do: 0

  defp emit_parallel_camera_done(counter, progress, volume_id, camera, camera_counts) do
    snapshot =
      Agent.get_and_update(counter, fn state ->
        state = %{state | cameras_done: state.cameras_done + 1}
        {state, state}
      end)

    emit_progress(
      progress,
      %{
        phase: "camera_done",
        volumeId: volume_id,
        currentCamera: camera,
        camerasDone: snapshot.cameras_done,
        camerasTotal: snapshot.cameras_total,
        cameraHoursDone: Map.get(camera_counts, :hours, 0),
        cameraHoursTotal: Map.get(camera_counts, :hours, 0),
        percent: progress_percent(snapshot.hours_done, max(snapshot.hours_total, 1)),
        hours: snapshot.hours_done,
        segments: snapshot.segments
      }
      |> Map.merge(concurrency_progress(snapshot, include_target?: true))
    )
  end

  defp update_counter_concurrency(counter, target_concurrency, active_concurrency) do
    Agent.update(counter, fn state ->
      %{
        state
        | catalog_concurrency: target_concurrency,
          catalog_concurrency_target: target_concurrency,
          catalog_concurrency_active: active_concurrency
      }
    end)
  end

  defp concurrency_progress(snapshot, opts \\ []) do
    progress = %{
      catalogConcurrency: Map.get(snapshot, :catalog_concurrency),
      catalogConcurrencyMin: Map.get(snapshot, :catalog_concurrency_min),
      catalogConcurrencyMax: Map.get(snapshot, :catalog_concurrency_max),
      catalogConcurrencyActive: Map.get(snapshot, :catalog_concurrency_active)
    }

    if Keyword.get(opts, :include_target?, false) do
      Map.put(progress, :catalogConcurrencyTarget, Map.get(snapshot, :catalog_concurrency_target))
    else
      progress
    end
  end

  defp catalog_concurrency_provider(opts, cameras_total, fallback) do
    max_concurrency = max_camera_concurrency(cameras_total)

    case Keyword.get(opts, :catalog_camera_concurrency_provider) do
      provider when is_function(provider, 0) ->
        fn ->
          provider.()
          |> normalize_concurrency(fallback)
          |> min(max_concurrency)
          |> max(1)
        end

      _other ->
        fn -> fallback end
    end
  end

  defp current_catalog_concurrency(provider, fallback) when is_function(provider, 0) do
    provider.()
    |> normalize_concurrency(fallback)
    |> max(1)
  rescue
    _error -> fallback
  catch
    _kind, _reason -> fallback
  end

  defp camera_concurrency(_opts, cameras_total) when cameras_total <= 1, do: 1

  defp camera_concurrency(opts, cameras_total) do
    (Keyword.get(opts, :catalog_camera_concurrency) ||
       System.get_env(@catalog_rebuild_concurrency_env) ||
       default_camera_concurrency())
    |> normalize_concurrency(default_camera_concurrency())
    |> min(max_camera_concurrency(cameras_total))
    |> max(1)
  end

  defp max_camera_concurrency(cameras_total)
       when is_integer(cameras_total) and cameras_total > 0 do
    System.schedulers_online()
    |> max(1)
    |> min(cameras_total)
    |> max(1)
  end

  defp max_camera_concurrency(_cameras_total), do: max(System.schedulers_online(), 1)

  defp default_camera_concurrency do
    schedulers = System.schedulers_online()

    if schedulers <= 2 do
      1
    else
      schedulers
      |> ceil_div(4)
      |> max(2)
      |> min(32)
    end
  end

  defp ceil_div(value, divisor), do: div(value + divisor - 1, divisor)

  defp normalize_concurrency(value, fallback)

  defp normalize_concurrency(value, _fallback) when is_integer(value), do: value

  defp normalize_concurrency(value, fallback) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> parsed
      _other -> fallback
    end
  end

  defp normalize_concurrency(_value, fallback), do: fallback

  defp tag_volume(hours, volume_id) do
    Map.new(hours, fn {hour_key, placements} ->
      placements = Enum.map(placements, &Map.put(&1, :volume_id, volume_id))
      {hour_key, placements}
    end)
  end

  defp catalog_camera_names(opts) do
    opts
    |> Keyword.take([:camera, :camera_name, :cameras, :camera_names])
    |> Keyword.values()
    |> List.flatten()
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  defp catalog_for_rebuild_save(catalog, _volume, []), do: catalog

  defp catalog_for_rebuild_save(catalog, %Volume{} = volume, camera_names) do
    existing =
      case load(volume) do
        {:ok, existing_catalog} -> existing_catalog
        :error -> empty_catalog(volume)
      end

    cameras =
      existing.cameras
      |> Map.drop(camera_names)
      |> Map.merge(catalog.cameras)

    %{
      version: @version,
      volume_id: volume.id,
      updated_at_unix: System.system_time(:second),
      cameras: cameras
    }
  end

  defp empty_catalog(%Volume{id: volume_id}) do
    %{
      version: @version,
      volume_id: volume_id,
      updated_at_unix: System.system_time(:second),
      cameras: %{}
    }
  end

  defp with_write_lock(%Volume{} = volume, fun) when is_function(fun, 0) do
    :global.trans(write_lock_key(volume), fun, [node()])
  end

  defp write_lock_key(%Volume{id: id, root: root}) do
    {{__MODULE__, :write, id || "default", root || ""}, self()}
  end

  defp hour_placement(%Volume{root: root} = volume, hour_path, index) do
    %{
      hour_path: Path.relative_to(hour_path, root),
      index_file:
        HourIndex.filename(hour_index_writer_id: HourIndex.writer_id_for_volume(volume)),
      generation: index.generation,
      status: :online,
      retention_pending: false,
      fingerprint: index.folder_fingerprint,
      summary: index.summary
    }
  end

  defp encode(catalog, compression_level)
       when is_integer(compression_level) and compression_level > 0 do
    :erlang.term_to_binary(catalog, compressed: min(compression_level, 9))
  end

  defp encode(catalog, _compression_level), do: :erlang.term_to_binary(catalog)

  defp decode(body) do
    # DVR-owned local snapshots may contain atoms that are not preloaded in a
    # fresh helper VM. Validate the decoded shape immediately after reading.
    case :erlang.binary_to_term(body) do
      %{version: @version} = catalog -> {:ok, catalog}
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp validate(%{volume_id: volume_id, cameras: cameras}, volume_id) when is_map(cameras),
    do: :ok

  defp validate(_catalog, _volume_id), do: :error

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, source: :global_catalog_safe_ls) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp emit_progress(nil, _progress), do: :ok

  defp emit_progress(progress, update) when is_function(progress, 1) do
    progress.(update)
    :ok
  rescue
    _error -> :ok
  catch
    _kind, _reason -> :ok
  end

  defp emit_progress(_progress, _update), do: :ok

  defp progress_percent(_done, total) when total in [nil, 0], do: 100

  defp progress_percent(done, total) do
    done
    |> Kernel./(total)
    |> Kernel.*(100)
    |> min(100)
    |> Float.round(1)
  end

  defp progress_percent(done, total, current_done, current_total) do
    fractional =
      if current_total in [nil, 0] do
        0
      else
        current_done / current_total
      end

    progress_percent(done + fractional, total)
  end

  defp file_fingerprint(path) do
    case RawFileIO.stat(path, source: :global_catalog_file_fingerprint) do
      {:ok, stat} -> {:ok, {stat.size, stat.mtime, stat.ctime}}
      {:error, _reason} = error -> error
    end
  end

  defp raw_source_opts(opts, source) do
    Keyword.put_new(opts, :source, source)
  end

  defp cached_catalog(catalog_path, volume_id, fingerprint) do
    table = ensure_cache_table()
    key = {catalog_path, volume_id}

    case :ets.lookup(table, key) do
      [{^key, ^fingerprint, catalog, _inserted_at_ms}] -> {:ok, catalog}
      _other -> :error
    end
  end

  defp put_cached_catalog(catalog_path, volume_id, fingerprint, catalog) do
    table = ensure_cache_table()
    key = {catalog_path, volume_id}
    :ets.insert(table, {key, fingerprint, catalog, System.monotonic_time(:millisecond)})
    prune_cache(table)
    :ok
  end

  defp refresh_cached_catalog(catalog_path, volume_id, catalog) do
    case file_fingerprint(catalog_path) do
      {:ok, fingerprint} -> put_cached_catalog(catalog_path, volume_id, fingerprint, catalog)
      {:error, _reason} -> :ok
    end
  end

  defp maybe_clear_reader_view_cache(opts) do
    if Keyword.get(opts, :clear_reader_cache, true) do
      clear_reader_view_cache()
    else
      :ok
    end
  end

  defp clear_reader_view_cache do
    SesameDvr.Storage.CatalogReader.clear_cache()
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp ensure_cache_table do
    case :ets.whereis(@cache_table) do
      :undefined ->
        try do
          :ets.new(@cache_table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> @cache_table
        end

      table ->
        table
    end
  end

  defp prune_cache(table) do
    current_size = :ets.info(table, :size)

    if current_size > @cache_max_size do
      table
      |> :ets.tab2list()
      |> Enum.sort_by(fn {_key, _fingerprint, _catalog, inserted_at_ms} -> inserted_at_ms end)
      |> Enum.take(current_size - @cache_max_size)
      |> Enum.each(fn {key, _fingerprint, _catalog, _inserted_at_ms} ->
        :ets.delete(table, key)
      end)
    end

    :ok
  end
end
