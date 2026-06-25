defmodule SesameDvr.Storage.PreviewCameraIndex do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexNaming
  alias SesameDvr.Storage.PreviewHourIndex
  alias SesameDvr.Storage.PreviewIndexCache
  alias SesameDvr.Storage.PreviewPidx
  alias SesameDvr.Storage.RawFileIO

  @version 1
  @filename ".preview_camera_index.pidx"
  @filename_prefix ".preview_camera_index."
  @filename_suffix ".pidx"
  @legacy_filename ".preview_camera_index.term"
  @legacy_filename_suffix ".term"
  @path_cache_key :preview_camera_index_paths_v2

  def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))

  def path(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    volume
    |> ArchiveStorage.camera_path(camera_name)
    |> Path.join(filename(opts))
  end

  def remember_index_path(index_path, opts \\ []) when is_binary(index_path) do
    PreviewIndexCache.remember_listed_path(
      @path_cache_key,
      Path.dirname(index_path),
      index_path,
      opts
    )
  end

  def paths(%Volume{} = volume, camera_name) when is_binary(camera_name) do
    volume
    |> ArchiveStorage.camera_path(camera_name)
    |> index_paths()
  end

  def load(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    volume
    |> load_candidates(camera_name, opts)
    |> case do
      [] -> :error
      [{_path, index}] -> {:ok, index}
      loaded_indexes -> {:ok, merge_loaded_indexes(volume, camera_name, loaded_indexes, opts)}
    end
  end

  defp load_candidates(%Volume{} = volume, camera_name, opts) do
    volume
    |> ArchiveStorage.camera_path(camera_name)
    |> index_paths()
    |> Enum.flat_map(fn index_path ->
      case load_index_path(index_path, volume, camera_name, opts) do
        {:ok, index} -> [{index_path, index}]
        :error -> []
      end
    end)
  end

  def save(%Volume{} = volume, camera_name, index, opts \\ [])
      when is_binary(camera_name) and is_map(index) do
    opts = raw_io_opts(opts, volume)
    writer_id = writer_id(volume, opts)

    index =
      index
      |> Map.put(:version, @version)
      |> Map.put(:volume_id, volume.id)
      |> Map.put(:writer_id, writer_id)
      |> Map.put(:camera, camera_name)
      |> Map.put_new(:updated_at_unix, System.system_time(:second))

    index_path = path(volume, camera_name, writer_id: writer_id)

    with {:ok, index} <-
           PreviewPidx.write_snapshot(
             index_path,
             :preview_camera,
             index,
             :preview_camera_index,
             opts
           ) do
      PreviewIndexCache.put_loaded(index_path, {:ok, index}, opts)

      PreviewIndexCache.remember_listed_path(
        @path_cache_key,
        Path.dirname(index_path),
        index_path,
        opts
      )

      {:ok, index}
    else
      {:error, _reason} = error -> error
    end
  end

  defp raw_io_opts(opts, volume) do
    opts
    |> Keyword.put_new(:io_lane, :preview)
    |> Keyword.put_new(:io_volume, volume)
    |> Keyword.put_new(:source, :preview_camera_index_save)
  end

  def build(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    camera_path = ArchiveStorage.camera_path(volume, camera_name)
    writer_id = writer_id(volume, opts)

    hours =
      camera_path
      |> StorageLayout.list_hour_dirs()
      |> Enum.reduce(%{}, fn %{hour_key: hour_key, path: hour_path}, acc ->
        preview_dir = ArchiveStorage.preview_dir_for_hour(hour_path)

        case load_or_build_hour_preview_index(volume, camera_name, hour_key, preview_dir, opts) do
          {:ok, %{counts: counts} = hour_index} when is_map(counts) ->
            if preview_counts_total(counts) > 0 do
              Map.put(acc, hour_key, [hour_summary(volume, preview_dir, hour_index, writer_id)])
            else
              acc
            end

          _other ->
            acc
        end
      end)

    empty_index(volume, camera_name, writer_id)
    |> put_camera_totals(hours)
  end

  def rebuild(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    index = build(volume, camera_name, opts)
    save(volume, camera_name, index, opts)
  end

  def refresh_hour(%Volume{} = volume, camera_name, hour_key, opts \\ [])
      when is_binary(camera_name) and is_binary(hour_key) do
    preview_dir =
      volume
      |> ArchiveStorage.hour_path(camera_name, hour_key)
      |> ArchiveStorage.preview_dir_for_hour()

    if RawFileIO.dir?(preview_dir, source: :preview_camera_index_refresh_hour_dir) do
      case PreviewHourIndex.rebuild(
             volume,
             camera_name,
             hour_key,
             preview_dir,
             preview_index_opts(volume, opts)
           ) do
        {:ok, %{counts: counts} = hour_index} when is_map(counts) ->
          if preview_counts_total(counts) > 0 do
            upsert_hour(volume, camera_name, hour_key, preview_dir, hour_index, opts)
          else
            delete_hours(volume, camera_name, [hour_key], opts)
          end

        {:ok, _hour_index} ->
          delete_hours(volume, camera_name, [hour_key], opts)

        {:error, _reason} = error ->
          error
      end
    else
      delete_hours(volume, camera_name, [hour_key], opts)
    end
  end

  def delete_hours(%Volume{} = volume, camera_name, hour_keys, opts \\ [])
      when is_binary(camera_name) and is_list(hour_keys) do
    hour_keys =
      hour_keys
      |> Enum.filter(&is_binary/1)
      |> Enum.uniq()

    if hour_keys == [] do
      :ok
    else
      writer_id = writer_id(volume, opts)

      case load_candidates(volume, camera_name, opts) do
        [{source_path, index} | _rest] ->
          hours =
            index
            |> Map.get(:hours, %{})
            |> Map.drop(hour_keys)

          index = index |> Map.put(:writer_id, writer_id) |> put_camera_totals(hours)

          if pidx_source_path?(source_path) do
            append_camera_record(
              source_path,
              index,
              %{type: :delete_hours, hour_keys: hour_keys},
              opts
            )
          else
            case save(volume, camera_name, index, opts) do
              {:ok, _index} -> :ok
              {:error, _reason} = error -> error
            end
          end

        [] ->
          :ok
      end
    end
  end

  def upsert_preview(%Config{} = config, camera_name, entry, format, preview_path, opts \\ [])
      when is_binary(camera_name) and is_map(entry) and format in [:mp4, :jpg] and
             is_binary(preview_path) do
    with volume_id when is_binary(volume_id) <- Map.get(entry, :volume_id),
         %Volume{} = volume <- Config.storage_volume(config, volume_id),
         hour_key when is_binary(hour_key) <- Map.get(entry, :hour_key),
         unix_ms when is_integer(unix_ms) <- entry_unix_ms(entry),
         {:ok, hour_index} <-
           PreviewHourIndex.upsert_preview(
             volume,
             camera_name,
             hour_key,
             preview_path,
             %{
               unix_ms: unix_ms,
               format: format,
               source_segment_unix_ms: unix_ms,
               source_segment_path: Map.get(entry, :full_path),
               settings_hash: Keyword.get(opts, :settings_hash)
             },
             preview_index_opts(volume, opts)
           ) do
      upsert_hour(volume, camera_name, hour_key, Path.dirname(preview_path), hour_index, opts)
    else
      _other -> :ok
    end
  end

  def latest_preview_path(%Config{} = config, camera_name, format, opts \\ [])
      when is_binary(camera_name) and format in [:mp4, :jpg] do
    config
    |> storage_volumes(opts)
    |> Enum.flat_map(fn volume ->
      case load_or_build_readonly(volume, camera_name, opts) do
        {:ok, index} ->
          case latest_index_candidate(volume, camera_name, index, format, opts) do
            nil -> []
            candidate -> [candidate]
          end

        :error ->
          []
      end
    end)
    |> Enum.max_by(fn {unix_ms, _path} -> unix_ms end, fn -> nil end)
    |> case do
      {_unix_ms, path} -> {:ok, path}
      nil -> {:error, :preview_not_found}
    end
  end

  def nearest_preview_path(%Config{} = config, camera_name, unix, format, opts \\ [])
      when is_binary(camera_name) and is_integer(unix) and format in [:mp4, :jpg] do
    window = Keyword.get(opts, :window_seconds, 600)
    requested_unix_ms = unix * 1_000

    config
    |> storage_volumes(opts)
    |> Enum.flat_map(fn volume ->
      case load_or_build_readonly(volume, camera_name, opts) do
        {:ok, index} ->
          index.hours
          |> Enum.flat_map(fn {_hour_key, hour_summaries} ->
            hour_summaries
            |> List.wrap()
            |> Enum.filter(&hour_intersects?(&1, requested_unix_ms, window * 1_000, format))
            |> Enum.flat_map(&hour_candidates(volume, camera_name, &1, format, opts))
          end)

        :error ->
          []
      end
    end)
    |> Enum.filter(fn {unix_ms, _path} -> abs(unix_ms - requested_unix_ms) <= window * 1_000 end)
    |> Enum.min_by(
      fn {unix_ms, _path} -> {abs(unix_ms - requested_unix_ms), -unix_ms} end,
      fn -> nil end
    )
    |> case do
      {_unix_ms, path} -> {:ok, path}
      nil -> {:error, :preview_not_found}
    end
  end

  def fallback_preview_path(%Config{} = config, camera_name, unix, format, opts \\ [])
      when is_binary(camera_name) and is_integer(unix) and format in [:mp4, :jpg] do
    requested_unix_ms = unix * 1_000

    config
    |> storage_volumes(opts)
    |> Enum.flat_map(fn volume ->
      case load_or_build_readonly(volume, camera_name, opts) do
        {:ok, index} ->
          index.hours
          |> Enum.flat_map(fn {_hour_key, hour_summaries} ->
            hour_summaries
            |> List.wrap()
            |> Enum.filter(&hour_has_format?(&1, format))
            |> Enum.flat_map(&hour_candidates(volume, camera_name, &1, format, opts))
          end)

        :error ->
          []
      end
    end)
    |> fallback_candidate(requested_unix_ms)
    |> case do
      {_unix_ms, path} -> {:ok, path}
      nil -> {:error, :preview_not_found}
    end
  end

  defp latest_index_candidate(volume, camera_name, index, format, opts) do
    index
    |> latest_summary_candidates(format)
    |> Enum.reduce_while(nil, fn {unix_ms, path, hour_summary}, _acc ->
      full_path = preview_full_path(volume, path)

      cond do
        RawFileIO.exists?(full_path, source: :preview_camera_index_latest_exists) ->
          {:halt, {unix_ms, full_path}}

        is_map(hour_summary) ->
          case latest_hour_candidate(volume, camera_name, hour_summary, format, opts) do
            nil -> {:cont, nil}
            candidate -> {:halt, candidate}
          end

        true ->
          {:cont, nil}
      end
    end)
  end

  defp latest_summary_candidates(%{latest_by_format: latest_by_format} = index, format)
       when is_map(latest_by_format) do
    direct =
      latest_by_format
      |> format_map_get(format)
      |> preview_summary_candidate(nil)

    hour_candidates =
      index
      |> Map.get(:hours, %{})
      |> Map.values()
      |> List.flatten()
      |> Enum.flat_map(fn hour_summary ->
        hour_summary
        |> Map.get(:latest_by_format, %{})
        |> format_map_get(format)
        |> preview_summary_candidate(hour_summary)
        |> List.wrap()
      end)

    (hour_candidates ++ List.wrap(direct))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq_by(fn {unix_ms, path, _hour_summary} -> {unix_ms, path} end)
    |> Enum.sort_by(fn {unix_ms, _path, _hour_summary} -> unix_ms end, :desc)
  end

  defp latest_summary_candidates(index, format) do
    latest_summary_candidates(Map.put(index, :latest_by_format, %{}), format)
  end

  defp preview_summary_candidate(%{unix_ms: unix_ms, path: path}, hour_summary)
       when is_integer(unix_ms) and is_binary(path) do
    {unix_ms, path, hour_summary}
  end

  defp preview_summary_candidate(_preview, _hour_summary), do: nil

  defp format_map_get(map, format) when is_map(map) do
    Map.get(map, format) || Map.get(map, Atom.to_string(format))
  end

  defp format_map_get(_map, _format), do: nil

  defp preview_full_path(%Volume{root: root}, path) when is_binary(path) do
    case Path.type(path) do
      :absolute -> path
      _relative -> Path.join(root, path)
    end
  end

  defp upsert_hour(%Volume{} = volume, camera_name, hour_key, preview_dir, hour_index, opts) do
    writer_id = writer_id(volume, opts)

    {source_path, index} =
      case load_candidates(volume, camera_name, opts) do
        [{source_path, index} | _rest] -> {source_path, index}
        [] -> {nil, empty_index(volume, camera_name, writer_id)}
      end

    summary = hour_summary(volume, preview_dir, hour_index, writer_id)
    hours = Map.put(Map.get(index, :hours, %{}), hour_key, [summary])

    index = put_camera_totals(index, hours)

    if pidx_source_path?(source_path) do
      append_camera_record(
        source_path,
        index,
        %{type: :upsert_hour, hour_key: hour_key, summary: summary},
        opts
      )
    else
      save(volume, camera_name, index, opts)
      |> case do
        {:ok, _index} -> :ok
        {:error, _reason} = error -> error
      end
    end
  end

  defp load_or_build_readonly(volume, camera_name, opts) do
    case load(volume, camera_name, opts) do
      {:ok, index} ->
        {:ok, index}

      :error ->
        maybe_build_readonly(volume, camera_name, opts)
    end
  end

  defp maybe_build_readonly(volume, camera_name, opts) do
    if Keyword.get(opts, :allow_read_path_rebuild, false) do
      index =
        build(
          volume,
          camera_name,
          opts
          |> Keyword.put(:write, false)
          |> Keyword.put(:read_only_indexes, true)
        )

      if map_size(index.hours) == 0, do: :error, else: {:ok, index}
    else
      :error
    end
  end

  defp load_or_build_hour_preview_index(volume, camera_name, hour_key, preview_dir, opts) do
    case PreviewHourIndex.load(preview_dir, opts) do
      {:ok, index} ->
        {:ok, index}

      :error ->
        if RawFileIO.dir?(preview_dir, source: :preview_camera_index_hour_dir) do
          index =
            PreviewHourIndex.build(
              volume,
              camera_name,
              hour_key,
              preview_dir,
              preview_index_opts(volume, opts)
            )

          if Keyword.get(opts, :write, true) == false or
               Keyword.get(opts, :read_only_indexes, false) do
            {:ok, index}
          else
            PreviewHourIndex.save(preview_dir, index, preview_index_opts(volume, opts))
          end
        else
          :error
        end
    end
  end

  defp latest_hour_candidate(volume, camera_name, hour_summary, format, opts) do
    hour_candidates(volume, camera_name, hour_summary, format, opts)
    |> Enum.max_by(fn {unix_ms, _path} -> unix_ms end, fn -> nil end)
  end

  defp hour_candidates(volume, camera_name, hour_summary, format, opts) do
    with preview_dir when is_binary(preview_dir) <- preview_dir(volume, hour_summary),
         hour_key when is_binary(hour_key) <- Map.get(hour_summary, :hour_key),
         {:ok, hour_index} <-
           load_or_build_hour_preview_index(
             volume,
             camera_name,
             hour_key,
             preview_dir,
             Keyword.put(opts, :write, false)
           ) do
      hour_index
      |> Map.get(:previews, [])
      |> Enum.filter(&(&1.format == format))
      |> Enum.flat_map(fn preview ->
        path = Path.join(volume.root, preview.path)

        if RawFileIO.exists?(path, source: :preview_camera_index_hour_candidate_exists),
          do: [{preview.unix_ms, path}],
          else: []
      end)
    else
      _other -> []
    end
  end

  defp hour_intersects?(hour_summary, requested_unix_ms, window_ms, format) do
    counts = Map.get(hour_summary, :counts, %{})
    count = Map.get(counts, format, 0)
    from_ms = Map.get(hour_summary, :from_unix_ms)
    to_ms = Map.get(hour_summary, :to_unix_ms)

    count > 0 and is_integer(from_ms) and is_integer(to_ms) and
      from_ms <= requested_unix_ms + window_ms and to_ms >= requested_unix_ms - window_ms
  end

  defp hour_has_format?(hour_summary, format) do
    hour_summary
    |> Map.get(:counts, %{})
    |> Map.get(format, 0)
    |> Kernel.>(0)
  end

  defp fallback_candidate(candidates, requested_unix_ms) do
    candidates
    |> Enum.filter(fn {unix_ms, _path} -> unix_ms <= requested_unix_ms end)
    |> Enum.max_by(fn {unix_ms, _path} -> unix_ms end, fn -> nil end)
  end

  defp hour_summary(%Volume{root: root}, preview_dir, hour_index, writer_id) do
    %{
      hour_key: Map.get(hour_index, :hour_key),
      preview_dir: Path.relative_to(preview_dir, root),
      index_file: PreviewHourIndex.filename(writer_id: writer_id),
      from_unix_ms: Map.get(hour_index, :from_unix_ms),
      to_unix_ms: Map.get(hour_index, :to_unix_ms),
      counts: Map.get(hour_index, :counts, %{}),
      latest_by_format: Map.get(hour_index, :latest_by_format, %{}),
      generation: Map.get(hour_index, :generation),
      fingerprint: Map.get(hour_index, :fingerprint)
    }
    |> drop_nil_values()
  end

  defp preview_dir(%Volume{root: root}, %{preview_dir: preview_dir}) when is_binary(preview_dir),
    do: Path.join(root, preview_dir)

  defp preview_dir(_volume, _hour_summary), do: nil

  defp put_camera_totals(index, hours) do
    totals = hour_totals(hours)

    index
    |> Map.put(:updated_at_unix, System.system_time(:second))
    |> Map.put(:hour_count, totals.hours)
    |> Map.put(:preview_count, totals.previews)
    |> Map.put(:from_unix_ms, hours_from_unix_ms(hours))
    |> Map.put(:to_unix_ms, hours_to_unix_ms(hours))
    |> Map.put(:latest_by_format, hours_latest_by_format(hours))
    |> Map.put(:hours, hours)
  end

  defp empty_index(%Volume{id: volume_id}, camera_name, writer_id) do
    %{
      version: @version,
      volume_id: volume_id,
      writer_id: writer_id,
      camera: camera_name,
      updated_at_unix: System.system_time(:second),
      hour_count: 0,
      preview_count: 0,
      hours: %{}
    }
  end

  defp storage_volumes(%Config{} = config, opts) do
    online_ids = online_volume_ids(Keyword.get(opts, :status_snapshot))

    config
    |> Config.storage_volumes()
    |> Enum.filter(fn volume ->
      volume.enabled != false and (is_nil(online_ids) or MapSet.member?(online_ids, volume.id))
    end)
  end

  defp online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
    volumes
    |> Enum.filter(&Map.get(&1, :online))
    |> MapSet.new(& &1.id)
  end

  defp online_volume_ids(_status_snapshot), do: nil

  defp hour_totals(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.reduce(%{hours: 0, previews: 0}, fn summary, acc ->
      counts = Map.get(summary, :counts, %{})
      previews = Map.get(counts, :mp4, 0) + Map.get(counts, :jpg, 0)
      %{hours: acc.hours + 1, previews: acc.previews + previews}
    end)
  end

  defp preview_counts_total(counts) when is_map(counts) do
    Map.get(counts, :mp4, 0) + Map.get(counts, :jpg, 0)
  end

  defp hours_from_unix_ms(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.map(&Map.get(&1, :from_unix_ms))
    |> Enum.filter(&is_integer/1)
    |> Enum.min(fn -> nil end)
  end

  defp hours_to_unix_ms(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.map(&Map.get(&1, :to_unix_ms))
    |> Enum.filter(&is_integer/1)
    |> Enum.max(fn -> nil end)
  end

  defp hours_latest_by_format(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.flat_map(fn summary ->
      summary
      |> Map.get(:latest_by_format, %{})
      |> Enum.map(fn {format, preview} -> {format, preview} end)
    end)
    |> Enum.reduce(%{}, fn {format, preview}, acc ->
      Map.update(acc, format, preview, fn existing ->
        if Map.get(preview, :unix_ms, 0) >= Map.get(existing, :unix_ms, 0),
          do: preview,
          else: existing
      end)
    end)
  end

  defp merge_loaded_indexes(volume, camera_name, loaded_indexes, _opts) do
    indexes =
      loaded_indexes
      |> Enum.map(fn {_path, index} -> index end)
      |> Enum.filter(fn
        %{camera: ^camera_name, hours: hours} when is_map(hours) ->
          true

        _other ->
          false
      end)

    hours =
      Enum.reduce(indexes, %{}, fn %{hours: hours}, acc ->
        Map.merge(acc, hours, fn _hour_key, left, right ->
          List.wrap(left) ++ List.wrap(right)
        end)
      end)

    writer_ids =
      indexes
      |> Enum.map(&Map.get(&1, :writer_id))
      |> Enum.filter(&is_binary/1)
      |> Enum.uniq()

    empty_index(volume, camera_name, Enum.join(writer_ids, "+"))
    |> put_camera_totals(hours)
  end

  defp index_paths(camera_path) do
    PreviewIndexCache.get_or_list_paths(@path_cache_key, camera_path, fn ->
      paths =
        camera_path
        |> safe_ls()
        |> Enum.map(&Path.join(camera_path, &1))

      pidx_paths =
        paths
        |> Enum.filter(&preview_camera_index_pidx_path?/1)
        |> Enum.sort_by(&index_path_sort_key/1)

      case pidx_paths do
        [] ->
          paths
          |> Enum.filter(&preview_camera_index_legacy_path?/1)
          |> Enum.sort_by(&index_path_sort_key/1)

        _pidx_paths ->
          pidx_paths
      end
    end)
  end

  defp preview_camera_index_pidx_path?(path) do
    name = Path.basename(path)

    name == @filename or
      (String.starts_with?(name, @filename_prefix) and String.ends_with?(name, @filename_suffix))
  end

  defp preview_camera_index_legacy_path?(path) do
    name = Path.basename(path)

    name == @legacy_filename or
      (String.starts_with?(name, @filename_prefix) and
         String.ends_with?(name, @legacy_filename_suffix))
  end

  defp index_path_sort_key(path) do
    case Path.basename(path) do
      @filename -> {0, @filename}
      name -> {1, name}
    end
  end

  defp load_index_path(index_path, %Volume{} = volume, camera_name, opts) do
    if PreviewPidx.pidx_path?(index_path) do
      load_pidx_index_path(index_path, volume.id, camera_name, opts)
    else
      load_legacy_index_path(index_path, volume, camera_name, opts)
    end
  end

  defp load_pidx_index_path(index_path, volume_id, camera_name, opts) do
    with {:ok, index} <-
           PreviewIndexCache.get_or_load(
             index_path,
             fn ->
               with {:ok, %{records: records}} <-
                      PreviewPidx.load_records(index_path, :preview_camera, opts),
                    {:ok, index} <- materialize_pidx_records(records) do
                 {:ok, index}
               else
                 _other -> :error
               end
             end,
             opts
           ),
         :ok <- validate(index, volume_id, camera_name) do
      {:ok, index}
    else
      _other -> :error
    end
  end

  defp load_legacy_index_path(index_path, %Volume{} = volume, camera_name, opts) do
    with {:ok, index} <-
           PreviewIndexCache.get_or_load(
             index_path,
             fn ->
               with {:ok, body} <-
                      RawFileIO.read(index_path, source: :preview_camera_index_load),
                    {:ok, index} <- decode(body) do
                 {:ok, index}
               else
                 _other -> :error
               end
             end,
             opts
           ),
         :ok <- validate(index, volume.id, camera_name) do
      {:ok, maybe_migrate_legacy_term_to_pidx(index_path, index, volume, opts)}
    else
      _other -> :error
    end
  end

  defp validate(%{camera: camera_name, hours: hours}, _volume_id, camera_name)
       when is_map(hours),
       do: :ok

  defp validate(_index, _volume_id, _camera_name), do: :error

  defp materialize_pidx_records(records) do
    records
    |> Enum.reduce_while(nil, fn
      %{type: :snapshot, index: index}, _acc when is_map(index) ->
        {:cont, index}

      %{type: :upsert_hour, hour_key: hour_key, summary: summary} = record, index
      when is_binary(hour_key) and is_map(summary) ->
        index = index || empty_pidx_index(record)
        hours = Map.put(Map.get(index, :hours, %{}), hour_key, [summary])
        {:cont, put_camera_totals(index, hours)}

      %{type: :upsert_preview, hour_key: hour_key, entry: entry} = record, index
      when is_binary(hour_key) and is_map(entry) ->
        index = index || empty_pidx_index(record)

        existing_summary =
          index
          |> Map.get(:hours, %{})
          |> Map.get(hour_key, [])
          |> List.wrap()
          |> List.first()

        summary = upsert_preview_summary(existing_summary, record, entry)
        hours = Map.put(Map.get(index, :hours, %{}), hour_key, [summary])
        {:cont, put_camera_totals(index, hours)}

      %{type: :delete_hours, hour_keys: hour_keys}, index when is_list(hour_keys) ->
        if is_map(index) do
          hours = index |> Map.get(:hours, %{}) |> Map.drop(hour_keys)
          {:cont, put_camera_totals(index, hours)}
        else
          {:cont, index}
        end

      _record, index ->
        {:cont, index}
    end)
    |> case do
      nil -> :error
      index -> {:ok, index}
    end
  end

  defp upsert_preview_summary(summary, record, entry) do
    format = Map.get(entry, :format)
    unix_ms = Map.get(entry, :unix_ms)
    counts = Map.get(summary || %{}, :counts, %{})
    latest_by_format = Map.get(summary || %{}, :latest_by_format, %{})

    counts =
      if format in [:mp4, :jpg] do
        Map.update(counts, format, 1, &(&1 + 1))
      else
        counts
      end

    latest_by_format =
      if format in [:mp4, :jpg] and is_integer(unix_ms) do
        Map.update(latest_by_format, format, entry, fn existing ->
          if Map.get(entry, :unix_ms, 0) >= Map.get(existing, :unix_ms, 0),
            do: entry,
            else: existing
        end)
      else
        latest_by_format
      end

    (summary || %{})
    |> Map.put(:hour_key, hour_key_from_summary(summary, record))
    |> Map.put(:preview_dir, preview_dir_from_summary(summary, record))
    |> Map.put(
      :index_file,
      Map.get(summary || %{}, :index_file) ||
        PreviewHourIndex.filename(writer_id: Map.get(record, :writer_id))
    )
    |> Map.put(:counts, counts)
    |> Map.put(:latest_by_format, latest_by_format)
    |> maybe_min_integer(:from_unix_ms, unix_ms)
    |> maybe_max_integer(:to_unix_ms, unix_ms)
    |> drop_nil_values()
  end

  defp hour_key_from_summary(%{hour_key: hour_key}, _record) when is_binary(hour_key),
    do: hour_key

  defp hour_key_from_summary(_summary, record), do: Map.get(record, :hour_key)

  defp preview_dir_from_summary(%{preview_dir: preview_dir}, _record) when is_binary(preview_dir),
    do: preview_dir

  defp preview_dir_from_summary(_summary, record), do: Map.get(record, :preview_dir)

  defp maybe_min_integer(map, _key, value) when not is_integer(value), do: map

  defp maybe_min_integer(map, key, value) do
    case Map.get(map, key) do
      existing when is_integer(existing) -> Map.put(map, key, min(existing, value))
      _other -> Map.put(map, key, value)
    end
  end

  defp maybe_max_integer(map, _key, value) when not is_integer(value), do: map

  defp maybe_max_integer(map, key, value) do
    case Map.get(map, key) do
      existing when is_integer(existing) -> Map.put(map, key, max(existing, value))
      _other -> Map.put(map, key, value)
    end
  end

  defp empty_pidx_index(record) do
    %{
      version: @version,
      volume_id: Map.get(record, :volume_id),
      writer_id: Map.get(record, :writer_id),
      camera: Map.get(record, :camera),
      hours: %{}
    }
  end

  defp append_camera_record(index_path, index, record, opts) do
    record =
      record
      |> Map.put(:volume_id, Map.get(index, :volume_id))
      |> Map.put(:writer_id, Map.get(index, :writer_id))
      |> Map.put(:camera, Map.get(index, :camera))

    case PreviewPidx.append_record(
           index_path,
           :preview_camera,
           record,
           :preview_camera_index,
           opts
         ) do
      :ok ->
        camera_path = Path.dirname(index_path)
        PreviewIndexCache.put_loaded(index_path, {:ok, index}, opts)
        PreviewIndexCache.remember_listed_path(@path_cache_key, camera_path, index_path, opts)
        :ok

      {:error, :pidx_not_found} ->
        {:error, :pidx_not_found}

      {:error, _reason} = error ->
        error
    end
  end

  defp pidx_source_path?(path) when is_binary(path), do: PreviewPidx.pidx_path?(path)
  defp pidx_source_path?(_path), do: false

  defp maybe_migrate_legacy_term_to_pidx(index_path, index, %Volume{} = volume, opts) do
    if legacy_migration_allowed?(opts) do
      pidx_path = pidx_path_for_legacy_path(index_path)

      raw_opts =
        raw_io_opts(
          Keyword.put_new(opts, :source, :preview_camera_index_legacy_migration),
          volume
        )

      case PreviewPidx.write_snapshot(
             pidx_path,
             :preview_camera,
             index,
             :preview_camera_index,
             raw_opts
           ) do
        {:ok, migrated_index} ->
          camera_path = Path.dirname(index_path)
          PreviewIndexCache.invalidate(index_path)
          PreviewIndexCache.invalidate_dir(camera_path)
          PreviewIndexCache.put_loaded(pidx_path, {:ok, migrated_index}, raw_opts)

          PreviewIndexCache.remember_listed_path(
            @path_cache_key,
            camera_path,
            pidx_path,
            raw_opts
          )

          maybe_enqueue_legacy_term_delete(index_path, :preview_camera_index_legacy_term_migrated)
          migrated_index

        _other ->
          index
      end
    else
      index
    end
  rescue
    _error -> index
  catch
    :exit, _reason -> index
  end

  defp pidx_path_for_legacy_path(index_path) do
    if String.ends_with?(index_path, @legacy_filename_suffix) do
      String.replace_suffix(index_path, @legacy_filename_suffix, @filename_suffix)
    else
      Path.join(Path.dirname(index_path), @filename)
    end
  end

  defp legacy_migration_allowed?(opts) do
    Keyword.get(opts, :write, true) != false and
      not Keyword.get(opts, :read_only_indexes, false)
  end

  defp maybe_enqueue_legacy_term_delete(index_path, source) when is_binary(index_path) do
    task = %{
      type: :file,
      path: index_path,
      bytes: :unknown,
      metric: :legacy_index,
      source: source
    }

    case DeleteQueue.enqueue(task, bypass_queue_limits?: true) do
      :ok -> :ok
      {:error, _reason} -> :ok
      _other -> :ok
    end
  catch
    :exit, _reason -> :ok
  end

  defp writer_id(%Volume{} = volume, opts) do
    Keyword.get_lazy(opts, :writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)
  end

  defp preview_index_opts(volume, opts) do
    Keyword.put_new(opts, :writer_id, writer_id(volume, opts))
  end

  defp filename_for_writer_id(writer_id),
    do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)

  defp entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
  defp entry_unix_ms(_entry), do: nil

  defp decode(body) do
    case :erlang.binary_to_term(body) do
      %{version: @version} = index -> {:ok, index}
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, source: :preview_camera_index_safe_ls) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
end
