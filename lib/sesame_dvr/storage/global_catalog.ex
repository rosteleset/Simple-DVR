defmodule SesameDvr.Storage.GlobalCatalog do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.SegmentIndexSnapshot
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex

  @version 1
  @dir ".sesame-dvr"
  @filename "global_segment_catalog.term"
  @cache_table :sesame_dvr_global_catalog_cache
  @cache_max_size 64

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
    with {:ok, body} <- File.read(catalog_path),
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
    tmp_path = catalog_path <> ".tmp"
    compression_level = Keyword.get(opts, :compression_level, 6)
    payload = encode(catalog, compression_level)

    with :ok <- File.mkdir_p(Path.dirname(catalog_path)),
         :ok <- File.write(tmp_path, payload),
         :ok <- File.rename(tmp_path, catalog_path),
         :ok <- refresh_cached_catalog(catalog_path, volume.id, catalog),
         :ok <- maybe_clear_reader_view_cache(opts) do
      :ok
    else
      {:error, _reason} = error ->
        _ = File.rm(tmp_path)
        error
    end
  end

  def rebuild(%Volume{} = volume, opts \\ []) do
    catalog = build(volume, opts)
    emit_progress(Keyword.get(opts, :progress), %{phase: "save_started", volumeId: volume.id})

    with :ok <- save(volume, catalog, opts) do
      emit_progress(Keyword.get(opts, :progress), %{phase: "save_completed", volumeId: volume.id})
      {:ok, catalog}
    end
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
    catalog =
      case load(volume) do
        {:ok, catalog} -> catalog
        :error -> empty_catalog(volume)
      end

    placement = hour_placement(volume, hour_path, hour_index)

    cameras =
      Map.update(catalog.cameras, camera, %{hour_key => [placement]}, fn hours ->
        Map.put(hours, hour_key, [placement])
      end)

    catalog =
      catalog
      |> Map.put(:updated_at_unix, System.system_time(:second))
      |> Map.put(:cameras, cameras)

    with :ok <- save(volume, catalog, opts) do
      {:ok, catalog}
    end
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
    end
  end

  def build(%Volume{} = volume, opts \\ []) do
    segments_root = ArchiveStorage.segments_root(volume)
    progress = Keyword.get(opts, :progress)

    camera_names =
      segments_root
      |> safe_ls()
      |> Enum.filter(fn camera ->
        File.dir?(Path.join(segments_root, camera))
      end)

    cameras_total = length(camera_names)

    emit_progress(progress, %{
      phase: "scan_started",
      volumeId: volume.id,
      camerasDone: 0,
      camerasTotal: cameras_total,
      percent: 0,
      hours: 0,
      segments: 0
    })

    {cameras, _totals} =
      camera_names
      |> Enum.with_index()
      |> Enum.reduce({%{}, %{hours: 0, segments: 0}}, fn {camera, index}, {acc, totals} ->
        camera_path = Path.join(segments_root, camera)

        camera_opts =
          opts
          |> Keyword.put(:progress_context, %{
            camerasDone: index,
            camerasTotal: cameras_total,
            hoursOffset: totals.hours,
            segmentsOffset: totals.segments
          })

        {camera_hours, camera_counts} = camera_catalog(volume, camera, camera_path, camera_opts)

        totals = %{
          hours: totals.hours + camera_counts.hours,
          segments: totals.segments + camera_counts.segments
        }

        emit_progress(progress, %{
          phase: "camera_done",
          volumeId: volume.id,
          currentCamera: camera,
          camerasDone: index + 1,
          camerasTotal: cameras_total,
          cameraHoursDone: camera_counts.hours,
          cameraHoursTotal: camera_counts.hours,
          percent: progress_percent(index + 1, cameras_total),
          hours: totals.hours,
          segments: totals.segments
        })

        if camera_hours == %{} do
          {acc, totals}
        else
          {Map.put(acc, camera, camera_hours), totals}
        end
      end)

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
    legacy_entries_by_hour = legacy_entries_by_hour(camera, camera_path, opts)
    progress = Keyword.get(opts, :progress)
    progress_context = Keyword.get(opts, :progress_context, %{})
    hour_dirs = StorageLayout.list_hour_dirs(camera_path)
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
      hour_dirs
      |> Enum.with_index(1)
      |> Enum.reduce({%{}, %{hours: 0, segments: 0}}, fn {%{hour_key: hour_key, path: hour_path},
                                                          hour_index},
                                                         {acc, counts} ->
        hour_opts =
          opts
          |> Keyword.put(:legacy_entries_by_hour, legacy_entries_by_hour)
          |> Keyword.put_new(:hour_index_writer_id, HourIndex.writer_id_for_volume(volume))

        case HourIndex.ensure(camera, hour_key, hour_path, hour_opts) do
          {:ok, index} ->
            placement = hour_placement(volume, hour_path, index)
            segment_count = get_in(placement, [:summary, :count]) || 0

            counts = %{
              hours: counts.hours + 1,
              segments: counts.segments + segment_count
            }

            emit_progress(progress, %{
              phase: "hour_done",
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
              hours: Map.get(progress_context, :hoursOffset, 0) + counts.hours,
              segments: Map.get(progress_context, :segmentsOffset, 0) + counts.segments
            })

            {Map.update(acc, hour_key, [placement], &[placement | &1]), counts}

          {:error, _reason} ->
            emit_progress(progress, %{
              phase: "hour_skipped",
              volumeId: volume.id,
              currentCamera: camera,
              camerasDone: Map.get(progress_context, :camerasDone, 0),
              camerasTotal: Map.get(progress_context, :camerasTotal, 0),
              cameraHoursDone: hour_index,
              cameraHoursTotal: camera_hours_total,
              hours: Map.get(progress_context, :hoursOffset, 0) + counts.hours,
              segments: Map.get(progress_context, :segmentsOffset, 0) + counts.segments
            })

            {acc, counts}
        end
      end)

    hours =
      Map.new(hours, fn {hour_key, placements} -> {hour_key, Enum.reverse(placements)} end)

    {hours, counts}
  end

  defp legacy_entries_by_hour(camera, camera_path, opts) do
    dvr_root = Keyword.get(opts, :dvr_root) || dvr_root_from_camera_path(camera_path)
    segment_duration = Keyword.get(opts, :segment_duration, 4)

    case SegmentIndexSnapshot.load(camera_path, camera, dvr_root, segment_duration) do
      {:ok, %{entries: entries}} ->
        Enum.group_by(entries, &Map.get(&1, :hour_key))

      :error ->
        %{}
    end
  end

  defp dvr_root_from_camera_path(camera_path) do
    camera_path
    |> Path.dirname()
    |> Path.dirname()
  end

  defp tag_volume(hours, volume_id) do
    Map.new(hours, fn {hour_key, placements} ->
      placements = Enum.map(placements, &Map.put(&1, :volume_id, volume_id))
      {hour_key, placements}
    end)
  end

  defp empty_catalog(%Volume{id: volume_id}) do
    %{
      version: @version,
      volume_id: volume_id,
      updated_at_unix: System.system_time(:second),
      cameras: %{}
    }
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
    case File.ls(path) do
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
    case File.stat(path) do
      {:ok, stat} -> {:ok, {stat.size, stat.mtime, stat.ctime}}
      {:error, _reason} = error -> error
    end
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
