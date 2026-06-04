defmodule SesameDvr.Storage.TimelapseCameraIndex do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexNaming
  alias SesameDvr.Storage.IndexWal
  alias SesameDvr.Storage.IndexWal.Mutation
  alias SesameDvr.Storage.IndexWal.Overlay
  alias SesameDvr.Storage.IndexWriteBudget
  alias SesameDvr.Storage.PreviewIndexCache
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.TimelapseHourIndex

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
    opts = Keyword.put(opts, :index_wal_overlay, true)

    {index, snapshot_loaded?} =
      case load(volume, camera_name, opts) do
        {:ok, index} -> {index, true}
        :error -> {empty_index(volume, camera_name, writer_id(volume, opts)), false}
      end

    logical_index = IndexWal.apply_timelapse_camera_index(volume, camera_name, index, opts)

    if not snapshot_loaded? and map_size(Map.get(logical_index, :hours, %{})) == 0 do
      :error
    else
      {:ok, logical_index}
    end
  end

  def save(%Volume{} = volume, camera_name, index, opts \\ [])
      when is_binary(camera_name) and is_map(index) do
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
         :ok <- RawFileIO.rename(tmp_path, index_path) do
      PreviewIndexCache.invalidate(index_path)
      PreviewIndexCache.invalidate_dir(Path.dirname(index_path))
      {:ok, index}
    else
      {:error, _reason} = error ->
        _ = File.rm(tmp_path)
        error
    end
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
      result = upsert_hour_summaries(volume, camera_name, hour_key, [summary], opts)
      maybe_append_wal_added(volume, camera_name, hour_key, kind, entry, opts)
      result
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
          Enum.each(grouped, &maybe_append_wal_deleted(volume, camera_name, hour_key, &1, opts))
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

  def apply_overlay(index, overlay, volume, camera_name, opts \\ [])

  def apply_overlay(index, %Overlay{} = overlay, %Volume{} = volume, camera_name, opts)
      when is_map(index) and is_binary(camera_name) do
    hours =
      index
      |> Map.get(:hours, %{})
      |> reject_overlay_deleted_entries(overlay, volume.id, camera_name)
      |> upsert_overlay_entries(overlay, volume, camera_name, opts)
      |> reject_empty_summaries()

    index
    |> put_camera_totals(hours)
    |> Map.put(:index_wal_overlay, true)
  end

  def apply_overlay(index, _overlay, _volume, _camera_name, _opts), do: index

  def materialize_mutations(%Volume{} = volume, camera_name, hour_key, mutations, opts \\ [])
      when is_binary(camera_name) and is_binary(hour_key) and is_list(mutations) do
    mutations
    |> Enum.group_by(fn mutation ->
      mutation
      |> mutation_entry_kind()
      |> case do
        :chunk -> :chunk
        _other -> :raw
      end
    end)
    |> Enum.reduce_while(:ok, fn {kind, grouped}, :ok ->
      hour_path = hour_path_for_kind(volume, camera_name, hour_key, kind)
      writer_opts = timelapse_index_opts(volume, opts)

      index =
        case TimelapseHourIndex.load(hour_path, writer_opts) do
          {:ok, index} -> index
          :error -> empty_hour_index(volume, camera_name, hour_key, hour_path, kind, writer_opts)
        end

      entries =
        Enum.reduce(grouped, Map.get(index, :entries, []), fn mutation, acc ->
          apply_mutation_entries(acc, volume, camera_name, hour_key, kind, mutation)
        end)

      case TimelapseHourIndex.save(
             hour_path,
             index
             |> Map.put(:kind, kind)
             |> Map.put(:hour_key, hour_key)
             |> put_hour_entries(entries),
             writer_opts
           ) do
        {:ok, hour_index} ->
          if Map.get(hour_index, :count, 0) > 0 do
            summary =
              TimelapseHourIndex.summary(volume, hour_path, hour_index, writer_id(volume, opts))

            _ = upsert_hour_summaries(volume, camera_name, hour_key, [summary], opts)
          else
            _ = refresh_hour(volume, camera_name, hour_key, opts)
          end

          {:cont, :ok}

        {:error, _reason} = error ->
          {:halt, error}
      end
    end)
  end

  defp upsert_built_hour(acc, volume, camera_name, hour_key, hour_path, kind, writer_id, opts) do
    if File.dir?(hour_path) do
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
    if File.dir?(hour_path) do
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
    if Keyword.get(opts, :validate_index_files, true), do: File.regular?(full_path), else: true
  end

  defp reject_overlay_deleted_entries(hours, overlay, volume_id, camera_name) do
    Map.new(hours, fn {hour_key, summaries} ->
      summaries =
        summaries
        |> List.wrap()
        |> Enum.map(fn summary ->
          entries =
            summary
            |> Map.get(:entries, [])
            |> Enum.reject(fn entry ->
              Overlay.segment_deleted?(
                overlay,
                volume_id,
                camera_name,
                hour_key,
                Map.get(entry, :filename),
                namespace: :timelapse
              )
            end)

          put_summary_entries(summary, entries)
        end)

      {hour_key, summaries}
    end)
  end

  defp upsert_overlay_entries(hours, overlay, volume, camera_name, opts) do
    overlay
    |> Overlay.segment_camera_hour_keys_for_volume(volume.id, namespace: :timelapse)
    |> Enum.filter(fn {overlay_camera, _hour_key} -> overlay_camera == camera_name end)
    |> Enum.reduce(hours, fn {_overlay_camera, hour_key}, acc ->
      mutations =
        Overlay.visible_segments(overlay, volume.id, camera_name, hour_key, namespace: :timelapse)

      Enum.reduce(mutations, acc, fn mutation, hour_acc ->
        kind = mutation_entry_kind(mutation)
        entry = mutation_to_entry(volume, camera_name, hour_key, kind, mutation, opts)
        summary = summary_for_overlay_entry(volume, camera_name, hour_key, kind, entry)

        Map.update(hour_acc, hour_key, [summary], fn existing ->
          upsert_summary_entry(existing, summary)
        end)
      end)
    end)
  end

  defp reject_empty_summaries(hours) do
    hours
    |> Enum.flat_map(fn {hour_key, summaries} ->
      summaries =
        summaries
        |> List.wrap()
        |> Enum.filter(fn summary -> Map.get(summary, :count, 0) > 0 end)

      if summaries == [], do: [], else: [{hour_key, summaries}]
    end)
    |> Map.new()
  end

  defp summary_for_overlay_entry(%Volume{} = volume, camera_name, hour_key, kind, entry) do
    hour_path = hour_path_for_kind(volume, camera_name, hour_key, kind)

    %{
      hour_key: hour_key,
      kind: kind,
      hour_dir: Path.relative_to(hour_path, volume.root),
      count: 1,
      bytes: Map.get(entry, :size, 0),
      from_unix_ms: entry_start_ms(entry),
      to_unix_ms: entry_end_ms(entry),
      entries: [entry]
    }
  end

  defp upsert_summary_entry(summaries, new_summary) do
    {same, other} =
      summaries
      |> List.wrap()
      |> Enum.split_with(&(Map.get(&1, :kind) == Map.get(new_summary, :kind)))

    merged =
      case same do
        [summary | _rest] ->
          entries =
            summary
            |> Map.get(:entries, [])
            |> Kernel.++(Map.get(new_summary, :entries, []))
            |> dedupe_entries()

          put_summary_entries(summary, entries)

        [] ->
          new_summary
      end

    [merged | other]
  end

  defp put_summary_entries(summary, entries) do
    summary
    |> Map.put(:entries, entries)
    |> Map.put(:count, length(entries))
    |> Map.put(:bytes, entries_bytes(entries))
    |> Map.put(:from_unix_ms, entries_from_unix_ms(entries))
    |> Map.put(:to_unix_ms, entries_to_unix_ms(entries))
  end

  defp empty_hour_index(volume, camera_name, hour_key, hour_path, kind, opts) do
    TimelapseHourIndex.build(
      volume,
      camera_name,
      hour_key,
      hour_path,
      kind,
      Keyword.merge(opts, write: false, scan_unindexed: false)
    )
    |> Map.put(:entries, [])
    |> Map.put(:count, 0)
  end

  defp put_hour_entries(index, entries) do
    entries = sort_entries(entries)

    index
    |> Map.put(:entries, entries)
    |> Map.put(:count, length(entries))
    |> Map.put(:bytes, entries_bytes(entries))
    |> Map.put(:from_unix_ms, entries_from_unix_ms(entries))
    |> Map.put(:to_unix_ms, entries_to_unix_ms(entries))
  end

  defp apply_mutation_entries(
         entries,
         volume,
         camera_name,
         hour_key,
         kind,
         %Mutation{} = mutation
       ) do
    case mutation.type do
      :timelapse_segment_added ->
        entry = mutation_to_entry(volume, camera_name, hour_key, kind, mutation, [])

        entries
        |> Enum.reject(&(entry_key(&1) == entry_key(entry)))
        |> Kernel.++([entry])
        |> sort_entries()

      :timelapse_segment_deleted ->
        key = entry_key(mutation_to_entry(volume, camera_name, hour_key, kind, mutation, []))
        Enum.reject(entries, &(entry_key(&1) == key))

      _other ->
        entries
    end
  end

  defp mutation_to_entry(
         %Volume{} = volume,
         camera_name,
         hour_key,
         kind,
         %Mutation{} = mutation,
         _opts
       ) do
    segment = Map.get(mutation, :segment) || %{}
    filename = mutation.filename

    relative =
      Map.get(segment, :relative) || Map.get(segment, "relative") ||
        relative_for_kind(hour_key, kind, filename)

    full_path = ArchiveStorage.timelapse_path(volume, camera_name, relative)

    segment
    |> normalize_segment_entry()
    |> Map.put(:kind, kind)
    |> Map.put(:filename, filename)
    |> Map.put(:relative, relative)
    |> Map.put_new(:unix_ms, mutation.unix_ms)
    |> Map.put_new(:unix, if(is_integer(mutation.unix_ms), do: div(mutation.unix_ms, 1_000)))
    |> Map.put_new(:generation, mutation.generation)
    |> Map.put_new(:status, :ready)
    |> maybe_stat_entry(full_path)
    |> drop_nil_values()
  end

  defp maybe_stat_entry(entry, full_path) when is_binary(full_path) do
    case RawFileIO.stat(full_path) do
      {:ok, stat} ->
        entry
        |> Map.put_new(:size, stat.size)
        |> Map.put_new(:mtime, stat.mtime)

      {:error, _reason} ->
        entry
    end
  end

  defp mutation_entry_kind(%Mutation{segment: segment, filename: filename}) do
    kind =
      cond do
        is_map(segment) -> Map.get(segment, :kind) || Map.get(segment, "kind")
        true -> nil
      end

    case kind do
      :chunk ->
        :chunk

      "chunk" ->
        :chunk

      _other ->
        if String.contains?(to_string(filename), "_timelapse_chunk."), do: :chunk, else: :raw
    end
  end

  defp normalize_segment_entry(segment) when is_map(segment) do
    Enum.reduce(segment, %{}, fn {key, value}, acc ->
      key =
        cond do
          is_atom(key) -> key
          is_binary(key) -> Macro.underscore(key) |> String.to_atom()
          true -> key
        end

      Map.put(acc, key, normalize_segment_value(value))
    end)
  end

  defp normalize_segment_entry(_segment), do: %{}

  defp normalize_segment_value(%{"offset" => offset, "length" => length})
       when is_integer(offset) and is_integer(length),
       do: %{offset: offset, length: length}

  defp normalize_segment_value(value), do: value

  defp maybe_append_wal_added(volume, camera_name, hour_key, kind, entry, opts) do
    if Keyword.get(opts, :append_wal, true) do
      mutation =
        wal_mutation(:timelapse_segment_added, volume, camera_name, hour_key, kind, entry, opts)

      IndexWal.append_best_effort([mutation], opts)
    end
  end

  defp maybe_append_wal_deleted(volume, camera_name, hour_key, entry, opts) do
    if Keyword.get(opts, :append_wal, true) do
      kind = Map.get(entry, :kind) || :raw

      mutation =
        wal_mutation(:timelapse_segment_deleted, volume, camera_name, hour_key, kind, entry, opts)

      IndexWal.append_best_effort([mutation], opts)
    end
  end

  defp wal_mutation(type, volume, camera_name, hour_key, kind, entry, opts) do
    filename =
      Map.get(entry, :filename) || (Map.get(entry, :relative) && Path.basename(entry.relative))

    generation = Keyword.get(opts, :generation, System.system_time(:millisecond))

    %{
      type: type,
      volume_id: volume.id,
      camera_name: camera_name,
      hour_key: hour_key,
      filename: filename,
      generation: generation,
      unix_ms: entry_start_ms(entry),
      segment:
        entry
        |> Map.drop([:full_path])
        |> Map.put(:kind, kind),
      metadata: %{source: :timelapse, volume_root: volume.root}
    }
  end

  defp relative_for_kind(hour_key, :chunk, filename),
    do: Path.join(["_chunks", @chunk_version, hour_key, filename])

  defp relative_for_kind(hour_key, _raw, filename), do: Path.join(hour_key, filename)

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
        if File.dir?(hour_path) do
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

  defp entry_key(entry), do: TimelapseHourIndex.entry_key(entry)

  defp dedupe_entries(entries) do
    entries
    |> Enum.reduce(%{}, fn entry, acc -> Map.put(acc, entry_key(entry), entry) end)
    |> Map.values()
    |> sort_entries()
  end

  defp sort_entries(entries) do
    Enum.sort_by(entries, fn entry ->
      {entry_start_ms(entry) || 0, Atom.to_string(Map.get(entry, :kind, :raw)),
       Map.get(entry, :relative) || ""}
    end)
  end

  defp entries_bytes(entries) do
    Enum.reduce(entries, 0, fn entry, acc ->
      case Map.get(entry, :size) do
        size when is_integer(size) and size > 0 -> acc + size
        _missing -> acc
      end
    end)
  end

  defp entries_from_unix_ms(entries) do
    entries
    |> Enum.map(&entry_start_ms/1)
    |> Enum.filter(&is_integer/1)
    |> Enum.min(fn -> nil end)
  end

  defp entries_to_unix_ms(entries) do
    entries |> Enum.map(&entry_end_ms/1) |> Enum.filter(&is_integer/1) |> Enum.max(fn -> nil end)
  end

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
      |> Path.join(".timelapse_camera_index*.term")
      |> Path.wildcard(match_dot: true)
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
               with {:ok, body} <- RawFileIO.read(index_path),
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
      RawFileIO.write(tmp_path, payload)
    else
      with :ok <- File.mkdir_p(index_dir) do
        RawFileIO.write(tmp_path, payload)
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

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
end
