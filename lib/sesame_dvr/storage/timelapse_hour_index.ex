defmodule SesameDvr.Storage.TimelapseHourIndex do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexNaming
  alias SesameDvr.Storage.IndexWriteBudget
  alias SesameDvr.Storage.PreviewIndexCache
  alias SesameDvr.Storage.RawFileIO

  @version 1
  @filename ".timelapse_index.term"
  @filename_prefix ".timelapse_index."
  @filename_suffix ".term"
  @raw_filename_regex ~r/^(\d+)_(\d+)_timelapse\.mp4$/
  @chunk_filename_regex ~r/^(\d+)_(\d+)_(\d+)_timelapse_chunk\.mp4$/
  @chunk_index_filename "chunks.index"
  @chunk_catalog_type "timelapse_chunk_catalog"

  def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))

  def path(hour_path, opts \\ []) when is_binary(hour_path) do
    Path.join(hour_path, filename(opts))
  end

  def paths(hour_path) when is_binary(hour_path) do
    PreviewIndexCache.get_or_list_paths(:timelapse_hour_index_paths, hour_path, fn ->
      hour_path
      |> safe_ls()
      |> Enum.map(&Path.join(hour_path, &1))
      |> Enum.filter(&timelapse_index_term_path?/1)
      |> Enum.sort_by(&index_path_sort_key/1)
    end)
  end

  def load(hour_path, opts \\ []) when is_binary(hour_path) do
    hour_path
    |> paths()
    |> Enum.flat_map(fn index_path ->
      case load_index_path(index_path, opts) do
        {:ok, index} -> [{index_path, index}]
        :error -> []
      end
    end)
    |> case do
      [] -> :error
      [{_path, index}] -> {:ok, index}
      loaded_indexes -> {:ok, merge_loaded_indexes(loaded_indexes)}
    end
  end

  def save(hour_path, index, opts \\ []) when is_binary(hour_path) and is_map(index) do
    writer_id = Keyword.get(opts, :writer_id)

    index =
      index
      |> Map.put(:version, @version)
      |> Map.put(:writer_id, writer_id)
      |> Map.put_new(:updated_at_unix, System.system_time(:second))

    index_path = path(hour_path, writer_id: writer_id)
    tmp_path = RawFileIO.tmp_path(index_path)
    payload = encode(index, Keyword.get(opts, :compression_level, 6))

    with :ok <- IndexWriteBudget.charge(opts, :timelapse_hour_index, byte_size(payload)),
         :ok <- write_tmp_index(hour_path, tmp_path, payload, opts),
         :ok <- RawFileIO.rename(tmp_path, index_path, opts) do
      PreviewIndexCache.invalidate(index_path)
      PreviewIndexCache.invalidate_dir(Path.dirname(index_path))
      {:ok, index}
    else
      {:error, _reason} = error ->
        _ = RawFileIO.rm(tmp_path, opts)
        error
    end
  end

  def build(%Volume{} = volume, camera_name, hour_key, hour_path, kind, opts \\ [])
      when is_binary(camera_name) and is_binary(hour_key) and is_binary(hour_path) and
             kind in [:raw, :chunk] do
    writer_id =
      Keyword.get_lazy(opts, :writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)

    entries =
      case kind do
        :raw -> build_raw_entries(volume, camera_name, hour_path)
        :chunk -> build_chunk_entries(volume, camera_name, hour_path, opts)
      end

    %{
      version: @version,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera_name,
      hour_key: hour_key,
      kind: kind,
      updated_at_unix: System.system_time(:second),
      hour_dir: Path.relative_to(hour_path, volume.root),
      count: length(entries),
      bytes: entries_bytes(entries),
      from_unix_ms: entries_from_unix_ms(entries),
      to_unix_ms: entries_to_unix_ms(entries),
      entries: entries
    }
  end

  def rebuild(%Volume{} = volume, camera_name, hour_key, hour_path, kind, opts \\ []) do
    index = build(volume, camera_name, hour_key, hour_path, kind, opts)
    save(hour_path, index, opts_for_save(index.writer_id, opts, volume))
  end

  def upsert_entry(%Volume{} = volume, camera_name, hour_key, hour_path, kind, entry, opts \\ [])
      when is_binary(camera_name) and is_binary(hour_key) and is_binary(hour_path) and
             kind in [:raw, :chunk] and is_map(entry) do
    writer_id =
      Keyword.get_lazy(opts, :writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)

    index =
      case load(hour_path, opts) do
        {:ok, index} ->
          index

        :error ->
          build(
            volume,
            camera_name,
            hour_key,
            hour_path,
            kind,
            Keyword.put(opts, :writer_id, writer_id)
          )
      end

    entry =
      entry
      |> normalize_entry(volume, camera_name, hour_path, kind)
      |> Map.put_new(:generation, Keyword.get(opts, :generation))
      |> drop_nil_values()

    entries =
      index
      |> Map.get(:entries, [])
      |> Enum.reject(&same_entry?(&1, entry))
      |> Kernel.++([entry])
      |> sort_entries()

    index
    |> Map.put(:volume_id, volume.id)
    |> Map.put(:writer_id, writer_id)
    |> Map.put(:camera, camera_name)
    |> Map.put(:hour_key, hour_key)
    |> Map.put(:kind, kind)
    |> Map.put(:updated_at_unix, System.system_time(:second))
    |> Map.put(:hour_dir, Path.relative_to(hour_path, volume.root))
    |> put_entries(entries)
    |> then(&save(hour_path, &1, opts_for_save(writer_id, opts, volume)))
  end

  def delete_entries(
        %Volume{} = volume,
        camera_name,
        hour_key,
        hour_path,
        kind,
        entries,
        opts \\ []
      )
      when is_binary(camera_name) and is_binary(hour_key) and is_binary(hour_path) and
             kind in [:raw, :chunk] and is_list(entries) do
    keys =
      entries
      |> Enum.map(&entry_key/1)
      |> Enum.reject(&is_nil/1)
      |> MapSet.new()

    if MapSet.size(keys) == 0 do
      :ok
    else
      writer_id =
        Keyword.get_lazy(opts, :writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)

      index =
        case load(hour_path, opts) do
          {:ok, index} ->
            index

          :error ->
            if RawFileIO.dir?(hour_path, io_lane: :timelapse, source: :timelapse_timelapse_hour_index_dir) do
              build(
                volume,
                camera_name,
                hour_key,
                hour_path,
                kind,
                Keyword.put(opts, :writer_id, writer_id)
              )
            else
              nil
            end
        end

      if is_nil(index) do
        :ok
      else
        remaining =
          index
          |> Map.get(:entries, [])
          |> Enum.reject(fn entry -> MapSet.member?(keys, entry_key(entry)) end)

        index =
          index
          |> Map.put(:writer_id, writer_id)
          |> Map.put(:updated_at_unix, System.system_time(:second))
          |> put_entries(remaining)

        save(hour_path, index, opts_for_save(writer_id, opts, volume))
        |> case do
          {:ok, _index} -> :ok
          {:error, _reason} = error -> error
        end
      end
    end
  end

  def summary(%Volume{root: root}, hour_path, index, writer_id) when is_map(index) do
    %{
      hour_key: Map.get(index, :hour_key),
      kind: Map.get(index, :kind),
      hour_dir: Path.relative_to(hour_path, root),
      index_file: filename(writer_id: writer_id),
      count: Map.get(index, :count, 0),
      bytes: Map.get(index, :bytes, 0),
      from_unix_ms: Map.get(index, :from_unix_ms),
      to_unix_ms: Map.get(index, :to_unix_ms),
      generation: Map.get(index, :generation),
      fingerprint: Map.get(index, :fingerprint)
    }
    |> drop_nil_values()
  end

  def entry_key(%{relative: relative}) when is_binary(relative), do: {:relative, relative}
  def entry_key(%{filename: filename}) when is_binary(filename), do: {:filename, filename}
  def entry_key(%{"relative" => relative}) when is_binary(relative), do: {:relative, relative}
  def entry_key(%{"filename" => filename}) when is_binary(filename), do: {:filename, filename}
  def entry_key(filename) when is_binary(filename), do: {:filename, filename}
  def entry_key(_entry), do: nil

  def relative_kind(relative) when is_binary(relative) do
    if String.starts_with?(relative, "_chunks/"), do: :chunk, else: :raw
  end

  defp build_raw_entries(%Volume{} = volume, camera_name, hour_path) do
    hour_path
    |> safe_ls()
    |> Enum.flat_map(&raw_entry_from_filename(volume, camera_name, hour_path, &1))
    |> sort_entries()
  end

  defp build_chunk_entries(%Volume{} = volume, camera_name, hour_path, opts) do
    index_records =
      hour_path
      |> read_chunk_index()
      |> Enum.reject(&chunk_catalog_header?/1)

    indexed =
      Enum.flat_map(
        index_records,
        &chunk_entry_from_index(volume, camera_name, hour_path, &1, opts)
      )

    scanned =
      if Keyword.get(opts, :scan_unindexed, true) do
        indexed_keys = indexed |> Enum.map(&entry_key/1) |> MapSet.new()

        hour_path
        |> safe_ls()
        |> Enum.flat_map(&chunk_entry_from_filename(volume, camera_name, hour_path, &1))
        |> Enum.reject(fn entry -> MapSet.member?(indexed_keys, entry_key(entry)) end)
      else
        []
      end

    (indexed ++ scanned)
    |> dedupe_entries()
    |> sort_entries()
  end

  defp raw_entry_from_filename(%Volume{} = volume, camera_name, hour_path, filename) do
    case Regex.run(@raw_filename_regex, filename, capture: :all_but_first) do
      [slot_string, source_string] ->
        with {slot_ms, ""} <- Integer.parse(slot_string),
             {source_ms, ""} <- Integer.parse(source_string),
             full_path <- Path.join(hour_path, filename),
             true <- RawFileIO.regular?(full_path, io_lane: :timelapse, source: :timelapse_hour_index_raw_regular),
             {:ok, stat} <- RawFileIO.stat_optional(full_path, io_lane: :timelapse, source: :timelapse_timelapse_hour_index_stat_optional) do
          [
            %{
              kind: :raw,
              filename: filename,
              relative:
                Path.relative_to(
                  full_path,
                  ArchiveStorage.timelapse_camera_path(volume, camera_name)
                ),
              slot_unix_ms: slot_ms,
              source_unix_ms: source_ms,
              unix_ms: slot_ms,
              unix: div(slot_ms, 1_000),
              size: stat.size,
              mtime: stat.mtime,
              status: :ready
            }
          ]
        else
          _other -> []
        end

      _other ->
        []
    end
  end

  defp chunk_entry_from_index(%Volume{} = volume, camera_name, hour_path, record, opts) do
    relative_prefix = chunk_relative_prefix(volume, camera_name, hour_path)

    with relative when is_binary(relative) <-
           Map.get(record, "relative") || index_record_relative(relative_prefix, record),
         full_path <- ArchiveStorage.timelapse_path(volume, camera_name, relative),
         true <- is_binary(full_path),
         true <- valid_index_file?(full_path, opts),
         start_unix_ms when is_integer(start_unix_ms) <- integer_value(record, "startUnixMs"),
         end_unix_ms when is_integer(end_unix_ms) <- integer_value(record, "endUnixMs"),
         frame_count when is_integer(frame_count) and frame_count > 0 <-
           integer_value(record, "frameCount"),
         {:ok, stat} <- RawFileIO.stat_optional(full_path, io_lane: :timelapse, source: :timelapse_timelapse_hour_index_stat_optional) do
      [
        %{
          kind: :chunk,
          filename: Path.basename(relative),
          relative: relative,
          frame_count: frame_count,
          start_unix_ms: start_unix_ms,
          last_slot_unix_ms:
            integer_value(record, "lastSlotUnixMs") || chunk_last_slot_from_relative(relative),
          end_unix_ms: end_unix_ms,
          unix_ms: start_unix_ms,
          unix: div(start_unix_ms, 1_000),
          duration: numeric_value(record, "duration"),
          init_byterange: byterange_value(record, "initByterange"),
          segment_byterange: byterange_value(record, "segmentByterange"),
          init_signature: Map.get(record, "initSignature"),
          encoding_mode: Map.get(record, "encodingMode"),
          encoding_version: integer_value(record, "encodingVersion"),
          encoding_codec: Map.get(record, "encodingCodec"),
          encoding_keyframe_policy: Map.get(record, "encodingKeyframePolicy"),
          encoding_max_width: integer_value(record, "encodingMaxWidth"),
          encoding_bit_rate: integer_value(record, "encodingBitRate"),
          encoding_crf: integer_value(record, "encodingCrf"),
          size: stat.size,
          mtime: stat.mtime,
          status: :ready
        }
        |> drop_nil_values()
      ]
    else
      _other -> []
    end
  end

  defp chunk_entry_from_filename(%Volume{} = volume, camera_name, hour_path, filename) do
    case Regex.run(@chunk_filename_regex, filename, capture: :all_but_first) do
      [start_string, last_slot_string, count_string] ->
        with {start_unix_ms, ""} <- Integer.parse(start_string),
             {last_slot_unix_ms, ""} <- Integer.parse(last_slot_string),
             {frame_count, ""} <- Integer.parse(count_string),
             true <- frame_count > 0,
             full_path <- Path.join(hour_path, filename),
             true <- RawFileIO.regular?(full_path, io_lane: :timelapse, source: :timelapse_hour_index_chunk_regular),
             {:ok, stat} <- RawFileIO.stat_optional(full_path, io_lane: :timelapse, source: :timelapse_timelapse_hour_index_stat_optional) do
          relative =
            Path.relative_to(full_path, ArchiveStorage.timelapse_camera_path(volume, camera_name))

          [
            %{
              kind: :chunk,
              filename: filename,
              relative: relative,
              frame_count: frame_count,
              start_unix_ms: start_unix_ms,
              last_slot_unix_ms: last_slot_unix_ms,
              unix_ms: start_unix_ms,
              unix: div(start_unix_ms, 1_000),
              size: stat.size,
              mtime: stat.mtime,
              status: :ready
            }
          ]
        else
          _other -> []
        end

      _other ->
        []
    end
  end

  defp normalize_entry(entry, %Volume{} = volume, camera_name, hour_path, kind) do
    full_path =
      case Map.get(entry, :full_path) || Map.get(entry, "full_path") do
        path when is_binary(path) -> path
        _missing -> nil
      end

    relative =
      Map.get(entry, :relative) || Map.get(entry, "relative") ||
        if(is_binary(full_path),
          do:
            Path.relative_to(full_path, ArchiveStorage.timelapse_camera_path(volume, camera_name))
        )

    filename =
      Map.get(entry, :filename) || Map.get(entry, "filename") ||
        if(is_binary(relative), do: Path.basename(relative))

    stat =
      cond do
        is_binary(full_path) ->
          case RawFileIO.stat_optional(full_path, io_lane: :timelapse, source: :timelapse_timelapse_hour_index_stat_optional) do
            {:ok, stat} -> stat
            {:error, _reason} -> nil
            _missing -> nil
          end

        is_binary(relative) ->
          case RawFileIO.stat_optional(
                 ArchiveStorage.timelapse_path(volume, camera_name, relative),
                 io_lane: :timelapse,
                 io_volume: volume,
                 source: :timelapse_hour_index_entry_stat
               ) do
            {:ok, stat} -> stat
            {:error, _reason} -> nil
            _missing -> nil
          end

        true ->
          nil
      end

    entry
    |> atomize_entry()
    |> Map.put(:kind, kind)
    |> Map.put(:filename, filename)
    |> Map.put(:relative, relative)
    |> Map.put_new(:unix_ms, entry_unix_ms(entry))
    |> Map.put_new(:unix, entry_unix(entry))
    |> Map.put_new(:status, :ready)
    |> maybe_put_stat(stat)
    |> Map.delete(:full_path)
    |> Map.put_new(:hour_dir, Path.relative_to(hour_path, volume.root))
    |> drop_nil_values()
  end

  defp maybe_put_stat(entry, nil), do: entry

  defp maybe_put_stat(entry, stat) do
    entry
    |> Map.put_new(:size, stat.size)
    |> Map.put_new(:mtime, stat.mtime)
  end

  defp atomize_entry(entry) when is_map(entry) do
    Enum.reduce(entry, %{}, fn {key, value}, acc ->
      key =
        cond do
          is_atom(key) -> key
          is_binary(key) -> Macro.underscore(key) |> String.to_atom()
          true -> key
        end

      Map.put(acc, key, value)
    end)
  end

  defp entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{"unix_ms" => unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{"unixMs" => unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{slot_unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{start_unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{"startUnixMs" => unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
  defp entry_unix_ms(_entry), do: nil

  defp entry_unix(entry) do
    case entry_unix_ms(entry) do
      unix_ms when is_integer(unix_ms) -> div(unix_ms, 1_000)
      _missing -> nil
    end
  end

  defp put_entries(index, entries) do
    entries = sort_entries(entries)

    index
    |> Map.put(:count, length(entries))
    |> Map.put(:bytes, entries_bytes(entries))
    |> Map.put(:from_unix_ms, entries_from_unix_ms(entries))
    |> Map.put(:to_unix_ms, entries_to_unix_ms(entries))
    |> Map.put(:entries, entries)
  end

  defp same_entry?(left, right), do: entry_key(left) == entry_key(right)

  defp dedupe_entries(entries) do
    entries
    |> Enum.reduce(%{}, fn entry, acc -> Map.put(acc, entry_key(entry), entry) end)
    |> Map.values()
  end

  defp sort_entries(entries) do
    Enum.sort_by(entries, fn entry ->
      {Map.get(entry, :unix_ms) || Map.get(entry, :start_unix_ms) || 0,
       Atom.to_string(Map.get(entry, :kind, :raw)), Map.get(entry, :relative) || ""}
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

  defp entry_start_ms(entry),
    do:
      Map.get(entry, :start_unix_ms) || Map.get(entry, :slot_unix_ms) || Map.get(entry, :unix_ms)

  defp entry_end_ms(entry), do: Map.get(entry, :end_unix_ms) || entry_start_ms(entry)

  defp read_chunk_index(hour_path) do
    index_path = Path.join(hour_path, @chunk_index_filename)

    case RawFileIO.read_optional(index_path, io_lane: :timelapse, source: :timelapse_timelapse_hour_index_read_optional) do
      {:ok, body} ->
        body
        |> String.split("\n", trim: true)
        |> Enum.flat_map(fn line ->
          case Jason.decode(line) do
            {:ok, record} -> [record]
            {:error, _reason} -> []
          end
        end)

      :missing ->
        []

      {:error, _reason} ->
        []
    end
  end

  defp chunk_catalog_header?(%{"type" => @chunk_catalog_type}), do: true
  defp chunk_catalog_header?(_record), do: false

  defp index_record_relative(relative_prefix, record) do
    cond do
      is_binary(Map.get(record, "relative")) ->
        Map.get(record, "relative")

      is_binary(Map.get(record, "filename")) ->
        Path.join(relative_prefix, Map.get(record, "filename"))

      true ->
        nil
    end
  end

  defp chunk_relative_prefix(%Volume{} = volume, camera_name, hour_path) do
    camera_base = ArchiveStorage.timelapse_camera_path(volume, camera_name)
    Path.relative_to(hour_path, camera_base)
  end

  defp valid_index_file?(full_path, opts) do
    if Keyword.get(opts, :validate_index_files, true),
      do: RawFileIO.regular?(full_path, io_lane: :timelapse, source: :timelapse_hour_index_read_file_regular),
      else: true
  end

  defp integer_value(map, key) when is_map(map) and is_binary(key) do
    case Map.get(map, key) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(value) do
          {integer, ""} -> integer
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp numeric_value(map, key) when is_map(map) and is_binary(key) do
    case Map.get(map, key) do
      value when is_number(value) ->
        value

      value when is_binary(value) ->
        case Float.parse(value) do
          {number, ""} -> number
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp byterange_value(map, key) when is_map(map) and is_binary(key) do
    case Map.get(map, key) do
      %{"offset" => offset, "length" => length} when is_integer(offset) and is_integer(length) ->
        %{offset: offset, length: length}

      %{offset: offset, length: length} when is_integer(offset) and is_integer(length) ->
        %{offset: offset, length: length}

      _other ->
        nil
    end
  end

  defp chunk_last_slot_from_relative(relative) when is_binary(relative) do
    case Regex.run(@chunk_filename_regex, Path.basename(relative), capture: :all_but_first) do
      [_start_string, last_slot_string, _count_string] ->
        case Integer.parse(last_slot_string) do
          {last_slot_ms, ""} -> last_slot_ms
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, io_lane: :timelapse, source: :timelapse_timelapse_hour_index_ls_optional) do
      {:ok, files} -> files
      {:error, _reason} -> []
    end
  end

  defp merge_loaded_indexes(loaded_indexes) do
    indexes = Enum.map(loaded_indexes, fn {_path, index} -> index end)

    entries =
      indexes
      |> Enum.flat_map(&Map.get(&1, :entries, []))
      |> dedupe_entries()
      |> sort_entries()

    base = List.first(indexes) || %{}

    base
    |> Map.put(:version, @version)
    |> Map.put(:updated_at_unix, System.system_time(:second))
    |> put_entries(entries)
  end

  defp timelapse_index_term_path?(path) do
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

  defp load_index_path(index_path, opts) do
    with {:ok, index} <-
           PreviewIndexCache.get_or_load(
             index_path,
             fn ->
               with {:ok, body} <- RawFileIO.read_optional(index_path, io_lane: :timelapse, source: :timelapse_timelapse_hour_index_read_optional),
                    {:ok, index} <- decode(body) do
                 {:ok, index}
               else
                 _other -> :error
               end
             end,
             opts
           ),
         :ok <- validate(index) do
      {:ok, index}
    else
      _other -> :error
    end
  end

  defp validate(%{entries: entries}) when is_list(entries), do: :ok
  defp validate(_index), do: :error

  defp opts_for_save(writer_id, opts, volume) do
    opts
    |> Keyword.put(:writer_id, writer_id)
    |> Keyword.put_new(:compression_level, 0)
    |> Keyword.put_new(:io_lane, :timelapse)
    |> Keyword.put_new(:io_volume, volume)
  end

  defp filename_for_writer_id(writer_id),
    do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)

  defp write_tmp_index(index_dir, tmp_path, payload, opts) do
    if Keyword.get(opts, :assume_index_dir_exists, false) do
      RawFileIO.write(tmp_path, payload, opts)
    else
      with :ok <- RawFileIO.mkdir_p(index_dir, io_lane: :timelapse, source: :timelapse_timelapse_hour_index_mkdir_p) do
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

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
end
