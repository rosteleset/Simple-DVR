defmodule SesameDvr.Storage.TimelapseCameraIndex do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexNaming
  alias SesameDvr.Storage.IndexWriteBudget
  alias SesameDvr.Storage.PreviewIndexCache
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.TimelapseHourIndex
  alias SesameDvr.Storage.TimelapseSegmentsCache

  @version 1
  @filename ".timelapse_camera_index.term"
  @filename_prefix ".timelapse_camera_index."
  @filename_suffix ".term"
  @chunk_version "v1"

  def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))

  def path(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    volume
    |> ArchiveStorage.timelapse_camera_path(camera_name)
    |> Path.join(filename(opts))
  end

  def paths(%Volume{} = volume, camera_name) when is_binary(camera_name) do
    volume
    |> ArchiveStorage.timelapse_camera_path(camera_name)
    |> index_paths()
  end

  def load(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    volume
    |> ArchiveStorage.timelapse_camera_path(camera_name)
    |> index_paths()
    |> Enum.flat_map(fn index_path ->
      case load_index_path(index_path, volume.id, camera_name, opts) do
        {:ok, index} -> [{index_path, index}]
        :error -> []
      end
    end)
    |> case do
      [] -> :error
      [{_path, index}] -> {:ok, index}
      loaded_indexes -> {:ok, merge_loaded_indexes(volume, camera_name, loaded_indexes)}
    end
  end

  def load_logical(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    load(volume, camera_name, opts)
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
    tmp_path = RawFileIO.tmp_path(index_path)
    payload = encode(index, Keyword.get(opts, :compression_level, 6))

    with :ok <- IndexWriteBudget.charge(opts, :timelapse_camera_index, byte_size(payload)),
         :ok <- write_tmp_index(index_path, tmp_path, payload, opts),
         :ok <- RawFileIO.rename(tmp_path, index_path, opts) do
      PreviewIndexCache.invalidate(index_path)
      PreviewIndexCache.invalidate_dir(Path.dirname(index_path))
      TimelapseSegmentsCache.invalidate(camera_name)
      {:ok, index}
    else
      {:error, _reason} = error ->
        _ = RawFileIO.rm(tmp_path, opts)
        error
    end
  end

  defp raw_io_opts(opts, volume) do
    opts
    |> Keyword.put_new(:io_lane, :timelapse)
    |> Keyword.put_new(:io_volume, volume)
  end

  def build(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    writer_id = writer_id(volume, opts)
    base = ArchiveStorage.timelapse_camera_path(volume, camera_name)

    raw_hours =
      base
      |> StorageLayout.list_hour_dirs()
      |> Enum.reduce(%{}, fn %{hour_key: hour_key, path: hour_path}, acc ->
        upsert_built_hour(acc, volume, camera_name, hour_key, hour_path, :raw, writer_id, opts)
      end)

    chunk_base = timelapse_chunks_base(volume, camera_name)

    hours =
      chunk_base
      |> StorageLayout.list_hour_dirs()
      |> Enum.reduce(raw_hours, fn %{hour_key: hour_key, path: hour_path}, acc ->
        upsert_built_hour(acc, volume, camera_name, hour_key, hour_path, :chunk, writer_id, opts)
      end)

    empty_index(volume, camera_name, writer_id)
    |> Map.put(:scan_complete, true)
    |> put_camera_totals(hours)
  end

  def rebuild(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    index = build(volume, camera_name, opts)
    save(volume, camera_name, index, opts)
  end

  def refresh_hour(%Volume{} = volume, camera_name, hour_key, opts \\ [])
      when is_binary(camera_name) and is_binary(hour_key) do
    writer_id = writer_id(volume, opts)

    raw_path = ArchiveStorage.timelapse_hour_path(volume, camera_name, hour_key)
    chunk_path = timelapse_chunk_hour_path(volume, camera_name, hour_key)

    raw_summary =
      refresh_hour_kind(volume, camera_name, hour_key, raw_path, :raw, writer_id, opts)

    chunk_summary =
      refresh_hour_kind(volume, camera_name, hour_key, chunk_path, :chunk, writer_id, opts)

    summaries =
      [raw_summary, chunk_summary]
      |> Enum.reject(&is_nil/1)

    if summaries == [] do
      delete_hours(volume, camera_name, [hour_key], opts)
    else
      upsert_hour_summaries(volume, camera_name, hour_key, summaries, opts)
    end
  end

  def upsert_entry(%Config{} = config, camera_name, kind, entry, opts \\ [])
      when is_binary(camera_name) and kind in [:raw, :chunk] and is_map(entry) do
    with volume_id when is_binary(volume_id) <- Map.get(entry, :volume_id),
         %Volume{} = volume <- Config.storage_volume(config, volume_id),
         hour_key when is_binary(hour_key) <- Map.get(entry, :hour_key),
         hour_path <- hour_path_for_kind(volume, camera_name, hour_key, kind),
         {:ok, hour_index} <-
           TimelapseHourIndex.upsert_entry(
             volume,
             camera_name,
             hour_key,
             hour_path,
             kind,
             entry,
             timelapse_index_opts(volume, opts)
           ) do
      summary = TimelapseHourIndex.summary(volume, hour_path, hour_index, writer_id(volume, opts))
      upsert_hour_summaries(volume, camera_name, hour_key, [summary], opts)
    else
      _other -> :ok
    end
  end

  def delete_entries(%Config{} = config, camera_name, entries, opts \\ [])
      when is_binary(camera_name) and is_list(entries) do
    entries
    |> Enum.group_by(fn entry ->
      {Map.get(entry, :volume_id), Map.get(entry, :hour_key), Map.get(entry, :kind)}
    end)
    |> Enum.each(fn
      {{volume_id, hour_key, kind}, grouped}
      when is_binary(volume_id) and is_binary(hour_key) and kind in [:raw, :chunk] ->
        with %Volume{} = volume <- Config.storage_volume(config, volume_id) do
          hour_path = hour_path_for_kind(volume, camera_name, hour_key, kind)

          :ok =
            TimelapseHourIndex.delete_entries(
              volume,
              camera_name,
              hour_key,
              hour_path,
              kind,
              grouped,
              timelapse_index_opts(volume, opts)
            )

          _ = refresh_hour(volume, camera_name, hour_key, opts)
        end

      _other ->
        :ok
    end)

    :ok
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

      case load(volume, camera_name, opts) do
        {:ok, index} ->
          hours =
            index
            |> Map.get(:hours, %{})
            |> Map.drop(hour_keys)

          index
          |> Map.put(:writer_id, writer_id)
          |> put_camera_totals(hours)
          |> then(&save(volume, camera_name, &1, opts))
          |> case do
            {:ok, _index} -> :ok
            {:error, _reason} = error -> error
          end

        :error ->
          :ok
      end
    end
  end

  def delete_hour_summaries(%Volume{} = volume, camera_name, summaries, opts \\ [])
      when is_binary(camera_name) and is_list(summaries) do
    summary_keys =
      summaries
      |> Enum.flat_map(fn summary ->
        with hour_key when is_binary(hour_key) <- Map.get(summary, :hour_key),
             kind when kind in [:raw, :chunk] <- Map.get(summary, :kind) do
          [{hour_key, kind}]
        else
          _other -> []
        end
      end)
      |> MapSet.new()

    if MapSet.size(summary_keys) == 0 do
      :ok
    else
      writer_id = writer_id(volume, opts)

      case load(volume, camera_name, opts) do
        {:ok, index} ->
          hours =
            index
            |> Map.get(:hours, %{})
            |> Enum.reduce(%{}, fn {hour_key, hour_summaries}, acc ->
              kept =
                hour_summaries
                |> List.wrap()
                |> Enum.reject(fn summary ->
                  MapSet.member?(summary_keys, {hour_key, Map.get(summary, :kind)})
                end)

              if kept == [] do
                acc
              else
                Map.put(acc, hour_key, kept)
              end
            end)

          index
          |> Map.put(:writer_id, writer_id)
          |> put_camera_totals(hours)
          |> then(&save(volume, camera_name, &1, opts))
          |> case do
            {:ok, _index} -> :ok
            {:error, _reason} = error -> error
          end

        :error ->
          :ok
      end
    end
  end

  def indexed_entries(%Config{} = config, camera_name, start_ms, end_ms, opts \\ [])
      when is_binary(camera_name) do
    case indexed_entries_with_meta(config, camera_name, start_ms, end_ms, opts) do
      {:ok, %{entries: entries}} when entries != [] -> {:ok, entries}
      _other -> :error
    end
  end

  def indexed_entries_with_meta(%Config{} = config, camera_name, start_ms, end_ms, opts \\ [])
      when is_binary(camera_name) do
    volumes =
      config
      |> storage_volumes(opts)

    loaded =
      Enum.flat_map(volumes, fn volume ->
        case load_logical(volume, camera_name, opts) do
          {:ok, index} -> [{volume, index}]
          :error -> []
        end
      end)

    entries =
      Enum.flat_map(loaded, fn {volume, index} ->
        index_entries(volume, camera_name, index, start_ms, end_ms, opts)
      end)

    if loaded == [] do
      :error
    else
      {:ok,
       %{
         entries: entries,
         scan_complete: Enum.all?(loaded, fn {_volume, index} -> scan_complete?(index) end)
       }}
    end
  end

  def indexed_entries_for_volume(%Volume{} = volume, camera_name, start_ms, end_ms, opts \\ [])
      when is_binary(camera_name) do
    case indexed_entries_for_volume_with_meta(volume, camera_name, start_ms, end_ms, opts) do
      {:ok, %{entries: entries}} when entries != [] -> {:ok, entries}
      _other -> :error
    end
  end

  def indexed_entries_for_volume_with_meta(
        %Volume{} = volume,
        camera_name,
        start_ms,
        end_ms,
        opts \\ []
      )
      when is_binary(camera_name) do
    case load_logical(volume, camera_name, opts) do
      {:ok, index} ->
        entries = index_entries(volume, camera_name, index, start_ms, end_ms, opts)
        {:ok, %{entries: entries, scan_complete: scan_complete?(index)}}

      :error ->
        :error
    end
  end

  def expired_entries(%Config{} = config, camera_name, cutoff_ms, opts \\ [])
      when is_binary(camera_name) and is_integer(cutoff_ms) do
    case indexed_entries(config, camera_name, nil, nil, opts) do
      {:ok, entries} ->
        entries =
          Enum.filter(entries, fn entry ->
            case entry_end_ms(entry) do
              value when is_integer(value) -> value < cutoff_ms
              _missing -> false
            end
          end)

        {:ok, entries}

      :error ->
        :error
    end
  end

  def expired_hour_summaries(%Config{} = config, camera_name, cutoff_ms, opts \\ [])
      when is_binary(camera_name) and is_integer(cutoff_ms) do
    volumes =
      config
      |> storage_volumes(opts)

    summaries =
      Enum.flat_map(volumes, fn volume ->
        case load_logical(volume, camera_name, opts) do
          {:ok, index} ->
            index
            |> Map.get(:hours, %{})
            |> Enum.flat_map(fn {_hour_key, hour_summaries} ->
              hour_summaries
              |> List.wrap()
              |> Enum.filter(&hour_fully_expired?(&1, cutoff_ms))
              |> Enum.map(&Map.put(&1, :volume_id, volume.id))
            end)

          :error ->
            []
        end
      end)

    if summaries == [], do: :error, else: {:ok, Enum.sort_by(summaries, & &1.hour_key)}
  end

  def expired_hour_summaries_for_volume(%Volume{} = volume, camera_name, cutoff_ms, opts \\ [])
      when is_binary(camera_name) and is_integer(cutoff_ms) do
    case expired_hour_summaries_for_volume_with_meta(volume, camera_name, cutoff_ms, opts) do
      {:ok, %{summaries: summaries}} -> {:ok, summaries}
      :error -> :error
    end
  end

  def expired_hour_summaries_for_volume_with_meta(
        %Volume{} = volume,
        camera_name,
        cutoff_ms,
        opts \\ []
      )
      when is_binary(camera_name) and is_integer(cutoff_ms) do
    case load_logical(volume, camera_name, opts) do
      {:ok, index} ->
        summaries =
          index
          |> Map.get(:hours, %{})
          |> Enum.flat_map(fn {_hour_key, hour_summaries} ->
            hour_summaries
            |> List.wrap()
            |> Enum.filter(&hour_fully_expired?(&1, cutoff_ms))
            |> Enum.map(&Map.put(&1, :volume_id, volume.id))
          end)
          |> Enum.sort_by(&{&1.hour_key, Atom.to_string(Map.get(&1, :kind, :raw))})

        {:ok, %{summaries: summaries, scan_complete: scan_complete?(index)}}

      :error ->
        :error
    end
  end

  defp upsert_built_hour(acc, volume, camera_name, hour_key, hour_path, kind, writer_id, opts) do
    if RawFileIO.dir?(hour_path, io_lane: :timelapse, source: :timelapse_timelapse_camera_index_dir) do
      case load_or_build_hour_index(volume, camera_name, hour_key, hour_path, kind, opts) do
        {:ok, %{count: count} = hour_index} when is_integer(count) and count > 0 ->
          Map.update(
            acc,
            hour_key,
            [TimelapseHourIndex.summary(volume, hour_path, hour_index, writer_id)],
            &[TimelapseHourIndex.summary(volume, hour_path, hour_index, writer_id) | &1]
          )

        _other ->
          acc
      end
    else
      acc
    end
  end

  defp refresh_hour_kind(volume, camera_name, hour_key, hour_path, kind, writer_id, opts) do
    if RawFileIO.dir?(hour_path, io_lane: :timelapse, source: :timelapse_timelapse_camera_index_dir) do
      case TimelapseHourIndex.rebuild(
             volume,
             camera_name,
             hour_key,
             hour_path,
             kind,
             timelapse_index_opts(volume, opts)
           ) do
        {:ok, %{count: count} = hour_index} when is_integer(count) and count > 0 ->
          TimelapseHourIndex.summary(volume, hour_path, hour_index, writer_id)

        _other ->
          nil
      end
    end
  end

  defp upsert_hour_summaries(volume, camera_name, hour_key, summaries, opts) do
    writer_id = writer_id(volume, opts)

    index =
      case load(volume, camera_name, opts) do
        {:ok, index} -> index
        :error -> empty_index(volume, camera_name, writer_id)
      end

    existing =
      index
      |> Map.get(:hours, %{})
      |> Map.get(hour_key, [])
      |> List.wrap()

    replace_kinds = summaries |> Enum.map(&Map.get(&1, :kind)) |> MapSet.new()

    kept =
      Enum.reject(existing, fn summary ->
        MapSet.member?(replace_kinds, Map.get(summary, :kind))
      end)

    hours =
      index
      |> Map.get(:hours, %{})
      |> Map.put(
        hour_key,
        Enum.sort_by(kept ++ summaries, &Atom.to_string(Map.get(&1, :kind, :raw)))
      )

    index
    |> Map.put(:writer_id, writer_id)
    |> put_camera_totals(hours)
    |> then(&save(volume, camera_name, &1, opts))
    |> case do
      {:ok, _index} -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp index_entries(volume, camera_name, index, start_ms, end_ms, opts) do
    index
    |> Map.get(:hours, %{})
    |> Enum.flat_map(fn {_hour_key, hour_summaries} ->
      hour_summaries
      |> List.wrap()
      |> Enum.filter(&hour_intersects?(&1, start_ms, end_ms))
      |> Enum.flat_map(&hour_entries(volume, camera_name, &1, start_ms, end_ms, opts))
    end)
    |> Enum.sort_by(fn entry ->
      {entry_start_ms(entry) || 0, Atom.to_string(Map.get(entry, :kind, :raw)),
       Map.get(entry, :relative) || ""}
    end)
  end

  defp hour_entries(volume, camera_name, hour_summary, start_ms, end_ms, opts) do
    with kind when kind in [:raw, :chunk] <- Map.get(hour_summary, :kind),
         hour_dir when is_binary(hour_dir) <- Map.get(hour_summary, :hour_dir),
         hour_key when is_binary(hour_key) <- Map.get(hour_summary, :hour_key),
         hour_path <- Path.join(volume.root, hour_dir),
         {:ok, hour_index} <-
           load_or_build_hour_index(
             volume,
             camera_name,
             hour_key,
             hour_path,
             kind,
             Keyword.put(opts, :write, false)
           ) do
      hour_index
      |> Map.get(:entries, [])
      |> Enum.filter(&entry_in_range?(&1, start_ms, end_ms))
      |> Enum.flat_map(&entry_for_read(volume, camera_name, kind, &1, opts))
      |> Enum.map(&Map.put_new(&1, :hour_key, hour_key))
    else
      _other -> []
    end
  end

  defp entry_for_read(volume, camera_name, :raw, entry, opts) do
    full_path = ArchiveStorage.timelapse_path(volume, camera_name, entry.relative)

    if valid_read_file?(full_path, opts) do
      [
        entry
        |> Map.put(:volume_id, volume.id)
        |> Map.put(:full_path, full_path)
        |> Map.put_new(:slot_unix_ms, Map.get(entry, :unix_ms))
        |> Map.put_new(:unix, div(Map.get(entry, :unix_ms, 0), 1_000))
      ]
    else
      []
    end
  end

  defp entry_for_read(volume, camera_name, :chunk, entry, opts) do
    full_path = ArchiveStorage.timelapse_path(volume, camera_name, entry.relative)

    cond do
      not valid_read_file?(full_path, opts) ->
        []

      is_map(Map.get(entry, :init_byterange)) and is_map(Map.get(entry, :segment_byterange)) ->
        [
          entry
          |> Map.put(:volume_id, volume.id)
          |> Map.put(:full_path, full_path)
        ]

      true ->
        []
    end
  end

  defp valid_read_file?(full_path, opts) do
    if Keyword.get(opts, :validate_index_files, true),
      do: RawFileIO.regular?(full_path, io_lane: :timelapse, source: :timelapse_camera_index_read_file_regular),
      else: true
  end

  defp hour_path_for_kind(volume, camera_name, hour_key, :chunk),
    do: timelapse_chunk_hour_path(volume, camera_name, hour_key)

  defp hour_path_for_kind(volume, camera_name, hour_key, _raw),
    do: ArchiveStorage.timelapse_hour_path(volume, camera_name, hour_key)

  defp timelapse_chunk_hour_path(volume, camera_name, hour_key) do
    Path.join([
      timelapse_chunks_base(volume, camera_name) | String.split(hour_key, "/", trim: true)
    ])
  end

  defp timelapse_chunks_base(volume, camera_name) do
    volume
    |> ArchiveStorage.timelapse_camera_path(camera_name)
    |> Path.join("_chunks")
    |> Path.join(@chunk_version)
  end

  defp load_or_build_hour_index(volume, camera_name, hour_key, hour_path, kind, opts) do
    case TimelapseHourIndex.load(hour_path, opts) do
      {:ok, index} ->
        {:ok, index}

      :error ->
        if RawFileIO.dir?(hour_path, io_lane: :timelapse, source: :timelapse_timelapse_camera_index_dir) do
          index =
            TimelapseHourIndex.build(
              volume,
              camera_name,
              hour_key,
              hour_path,
              kind,
              timelapse_index_opts(volume, opts)
            )

          if Keyword.get(opts, :write, true) == false or
               Keyword.get(opts, :read_only_indexes, false) do
            {:ok, index}
          else
            TimelapseHourIndex.save(hour_path, index, timelapse_index_opts(volume, opts))
          end
        else
          :error
        end
    end
  end

  defp hour_intersects?(_summary, nil, nil), do: true

  defp hour_intersects?(summary, start_ms, end_ms)
       when is_integer(start_ms) and is_integer(end_ms) do
    from_ms = Map.get(summary, :from_unix_ms)
    to_ms = Map.get(summary, :to_unix_ms)

    is_integer(from_ms) and is_integer(to_ms) and to_ms >= start_ms and from_ms < end_ms
  end

  defp hour_intersects?(_summary, _start_ms, _end_ms), do: false

  defp hour_fully_expired?(summary, cutoff_ms) do
    case Map.get(summary, :to_unix_ms) do
      value when is_integer(value) -> value < cutoff_ms
      _missing -> false
    end
  end

  defp entry_in_range?(_entry, nil, nil), do: true

  defp entry_in_range?(entry, start_ms, end_ms)
       when is_integer(start_ms) and is_integer(end_ms) do
    entry_end = entry_end_ms(entry)
    entry_start = entry_start_ms(entry)

    is_integer(entry_start) and is_integer(entry_end) and entry_end >= start_ms and
      entry_start < end_ms
  end

  defp entry_in_range?(_entry, _start_ms, _end_ms), do: false

  defp entry_start_ms(entry),
    do:
      Map.get(entry, :start_unix_ms) || Map.get(entry, :slot_unix_ms) || Map.get(entry, :unix_ms)

  defp entry_end_ms(entry), do: Map.get(entry, :end_unix_ms) || entry_start_ms(entry)

  defp put_camera_totals(index, hours) do
    totals = hour_totals(hours)

    index
    |> Map.put(:updated_at_unix, System.system_time(:second))
    |> Map.put(:hour_count, totals.hours)
    |> Map.put(:segment_count, totals.segments)
    |> Map.put(:bytes, totals.bytes)
    |> Map.put(:from_unix_ms, hours_from_unix_ms(hours))
    |> Map.put(:to_unix_ms, hours_to_unix_ms(hours))
    |> Map.put(:hours, hours)
  end

  defp hour_totals(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.reduce(%{hours: 0, segments: 0, bytes: 0}, fn summary, acc ->
      %{
        hours: acc.hours + 1,
        segments: acc.segments + Map.get(summary, :count, 0),
        bytes: acc.bytes + Map.get(summary, :bytes, 0)
      }
    end)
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

  defp empty_index(%Volume{id: volume_id}, camera_name, writer_id) do
    %{
      version: @version,
      volume_id: volume_id,
      writer_id: writer_id,
      camera: camera_name,
      updated_at_unix: System.system_time(:second),
      hour_count: 0,
      segment_count: 0,
      bytes: 0,
      scan_complete: false,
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

  defp merge_loaded_indexes(volume, camera_name, loaded_indexes) do
    indexes =
      loaded_indexes
      |> Enum.map(fn {_path, index} -> index end)
      |> Enum.filter(fn
        %{camera: ^camera_name, hours: hours} when is_map(hours) -> true
        _other -> false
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
    |> Map.put(:scan_complete, Enum.any?(indexes, &scan_complete?/1))
    |> put_camera_totals(hours)
  end

  defp scan_complete?(%{scan_complete: true}), do: true
  defp scan_complete?(_index), do: false

  defp index_paths(camera_path) do
    PreviewIndexCache.get_or_list_paths(:timelapse_camera_index_paths, camera_path, fn ->
      camera_path
      |> safe_ls()
      |> Enum.map(&Path.join(camera_path, &1))
      |> Enum.filter(&timelapse_camera_index_term_path?/1)
      |> Enum.sort_by(&index_path_sort_key/1)
    end)
  end

  defp timelapse_camera_index_term_path?(path) do
    name = Path.basename(path)

    name == @filename or
      (String.starts_with?(name, @filename_prefix) and String.ends_with?(name, @filename_suffix))
  end

  defp index_path_sort_key(path) do
    case Path.basename(path) do
      @filename -> {0, @filename}
      name -> {1, name}
    end
  end

  defp load_index_path(index_path, volume_id, camera_name, opts) do
    with {:ok, index} <-
           PreviewIndexCache.get_or_load(
             index_path,
             fn ->
               with {:ok, body} <- RawFileIO.read_optional(index_path, io_lane: :timelapse, source: :timelapse_timelapse_camera_index_read_optional),
                    {:ok, index} <- decode(body) do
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

  defp validate(%{camera: camera_name, hours: hours}, _volume_id, camera_name)
       when is_map(hours),
       do: :ok

  defp validate(_index, _volume_id, _camera_name), do: :error

  defp writer_id(%Volume{} = volume, opts) do
    Keyword.get_lazy(opts, :writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)
  end

  defp timelapse_index_opts(volume, opts) do
    Keyword.put_new(opts, :writer_id, writer_id(volume, opts))
  end

  defp filename_for_writer_id(writer_id),
    do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)

  defp write_tmp_index(index_path, tmp_path, payload, opts) do
    index_dir = Path.dirname(index_path)

    if Keyword.get(opts, :assume_index_dir_exists, false) do
      RawFileIO.write(tmp_path, payload, opts)
    else
      with :ok <- RawFileIO.mkdir_p(index_dir, io_lane: :timelapse, source: :timelapse_timelapse_camera_index_mkdir_p) do
        RawFileIO.write(tmp_path, payload, opts)
      end
    end
  end

  defp encode(index, compression_level)
       when is_integer(compression_level) and compression_level > 0,
       do: :erlang.term_to_binary(index, compressed: min(compression_level, 9))

  defp encode(index, _compression_level), do: :erlang.term_to_binary(index)

  defp decode(body) do
    case :erlang.binary_to_term(body) do
      %{version: @version} = index -> {:ok, index}
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, io_lane: :timelapse, source: :timelapse_timelapse_camera_index_ls_optional) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end
end
