defmodule SesameDvr.Timelapse.ManifestStore do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.PlaylistBuilder
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Timelapse.Generator

  @version 1
  @manifest_type "timelapse_manifest"
  @records_filename ".timelapse_manifest.records"
  @playlist_filename ".timelapse_manifest.m3u8"
  @legacy_chunk_encoding_mode "packet_copy"

  def playlist(%Config{} = config, %Camera{} = camera) do
    config
    |> playlist_path(camera.name)
    |> RawFileIO.read_optional(io_lane: :timelapse, source: :timelapse_manifest_playlist_read)
    |> case do
      {:ok, playlist} when is_binary(playlist) ->
        if String.contains?(playlist, "#EXTINF:") do
          {:ok, playlist}
        else
          {:error, :empty_timelapse}
        end

      :missing ->
        {:error, :empty_timelapse}

      {:error, _reason} ->
        {:error, :empty_timelapse}
    end
  end

  def playlist(%Config{} = config, %Camera{} = camera, start_unix, end_unix)
      when is_integer(start_unix) and is_integer(end_unix) and end_unix > start_unix do
    start_ms = start_unix * 1_000
    end_ms = end_unix * 1_000

    records =
      config
      |> read_records(camera.name)
      |> Enum.filter(&record_in_range?(&1, start_ms, end_ms))

    build_playlist(config, camera, records)
  end

  def add_chunk(%Config{} = config, %Camera{} = camera, record, opts \\ []) when is_map(record) do
    case normalize_record(record) do
      nil ->
        :ok

      normalized ->
        with_manifest_lock(camera.name, fn ->
          opts = opts |> Keyword.put(:config, config) |> Keyword.put(:camera, camera)

          records =
            config
            |> read_records(camera.name)
            |> reject_record_overlaps(normalized)
            |> Kernel.++([normalized])
            |> materialized_records(opts)

          write_materialized(config, camera, records)
        end)
    end
  end

  def rebuild(%Config{} = config, %Camera{} = camera, records, opts \\ [])
      when is_list(records) do
    with_manifest_lock(camera.name, fn ->
      opts = opts |> Keyword.put(:config, config) |> Keyword.put(:camera, camera)

      records =
        records
        |> Enum.flat_map(fn record ->
          case normalize_record(record) do
            nil -> []
            normalized -> [normalized]
          end
        end)
        |> materialized_records(opts)

      write_materialized(config, camera, records)
    end)
  end

  def prune(%Config{} = config, %Camera{} = camera, cutoff_ms, opts \\ [])
      when is_integer(cutoff_ms) do
    with_manifest_lock(camera.name, fn ->
      opts = opts |> Keyword.put(:config, config) |> Keyword.put(:camera, camera)

      records =
        config
        |> read_records(camera.name)
        |> materialized_records(Keyword.put(opts, :cutoff_ms, cutoff_ms))

      write_materialized(config, camera, records)
    end)
  end

  def read_records(%Config{} = config, camera_name) when is_binary(camera_name) do
    config
    |> records_path(camera_name)
    |> RawFileIO.read_optional(io_lane: :timelapse, source: :timelapse_manifest_records_read)
    |> case do
      {:ok, body} ->
        body
        |> String.split("\n", trim: true)
        |> Enum.flat_map(&decode_record_line/1)
        |> materialized_records([])

      :missing ->
        []

      {:error, _reason} ->
        []
    end
  end

  def records_path(%Config{} = config, camera_name) when is_binary(camera_name) do
    config
    |> manifest_volume()
    |> ArchiveStorage.timelapse_camera_path(camera_name)
    |> Path.join(@records_filename)
  end

  def playlist_path(%Config{} = config, camera_name) when is_binary(camera_name) do
    config
    |> manifest_volume()
    |> ArchiveStorage.timelapse_camera_path(camera_name)
    |> Path.join(@playlist_filename)
  end

  defp decode_record_line(line) do
    case Jason.decode(line) do
      {:ok, %{"type" => @manifest_type}} ->
        []

      {:ok, %{} = record} ->
        case normalize_record(record) do
          nil -> []
          normalized -> [normalized]
        end

      _other ->
        []
    end
  end

  defp materialized_records(records, opts) do
    records
    |> prune_by_cutoff(Keyword.get(opts, :cutoff_ms))
    |> prune_stale_paths(Keyword.get(opts, :stale_chunk_paths, MapSet.new()), opts)
    |> dedupe_records()
    |> sort_records()
  end

  defp prune_by_cutoff(records, cutoff_ms) when is_integer(cutoff_ms) do
    Enum.filter(records, fn record ->
      start_ms = Map.get(record, :start_unix_ms)
      is_integer(start_ms) and start_ms >= cutoff_ms
    end)
  end

  defp prune_by_cutoff(records, _cutoff_ms), do: records

  defp prune_stale_paths(records, stale_paths, opts) do
    validate_files? = Keyword.get(opts, :validate_files?, false)

    Enum.filter(records, fn record ->
      full_path = record_full_path(record, opts)

      stale? =
        is_binary(full_path) and MapSet.member?(stale_paths, full_path)

      file_ok? =
        not validate_files? or
          (is_binary(full_path) and
             RawFileIO.regular?(full_path, io_lane: :timelapse, source: :timelapse_manifest_entry_regular))

      not stale? and file_ok?
    end)
  end

  defp record_full_path(record, opts) do
    with %Config{} = config <- Keyword.get(opts, :config),
         %Camera{} = camera <- Keyword.get(opts, :camera),
         %Volume{} = volume <- ArchiveStorage.volume(config, record.volume_id) do
      ArchiveStorage.timelapse_path(volume, camera.name, record.relative)
    else
      _other -> Map.get(record, :full_path)
    end
  end

  defp write_materialized(%Config{} = config, %Camera{} = camera, records) do
    volume = manifest_volume(config)
    records_path = records_path(config, camera.name)
    playlist_path = playlist_path(config, camera.name)

    if records == [] do
      _ = RawFileIO.rm(records_path, io_opts(volume))
      _ = RawFileIO.rm(playlist_path, io_opts(volume))
      :ok
    else
      with {:ok, playlist} <- build_playlist(config, camera, records),
           :ok <- write_atomic(records_path, records_payload(records), volume),
           :ok <- write_atomic(playlist_path, playlist, volume) do
        :ok
      end
    end
  end

  defp build_playlist(%Config{} = config, %Camera{} = camera, records) do
    entries =
      records
      |> sort_records()
      |> Enum.map(&playlist_entry(config, camera, &1))
      |> Enum.reject(&is_nil/1)

    if entries == [] do
      {:error, :empty_timelapse}
    else
      PlaylistBuilder.build_entries_checked(entries, :vod, config.segment_duration)
    end
  end

  defp playlist_entry(%Config{} = config, %Camera{} = camera, record) do
    with %Volume{} = volume <- ArchiveStorage.volume(config, record.volume_id),
         init when is_map(init) <- Map.get(record, :init_byterange),
         media when is_map(media) <- Map.get(record, :segment_byterange) do
      segment_uri = ArchiveStorage.volume_timelapse_url(volume, camera.name, record.relative)

      %{
        segment_uri: segment_uri,
        init_uri: segment_uri,
        init_byterange: init,
        segment_byterange: media,
        duration:
          Map.get(record, :duration) || record.frame_count * Generator.frame_duration(camera),
        duration_exact: true,
        discontinuity: true,
        sort_unix_ms: record.start_unix_ms,
        init_discontinuity_key:
          "timelapse-chunk:#{record.start_unix_ms}:#{record.end_unix_ms}:#{Map.get(record, :init_signature) || record.relative}",
        program_date_time: program_date_time(record.start_unix_ms)
      }
    else
      _other -> nil
    end
  end

  defp records_payload(records) do
    header = %{"type" => @manifest_type, "version" => @version}

    [header | Enum.map(records, &record_to_json/1)]
    |> Enum.map_join("", &(Jason.encode!(&1) <> "\n"))
  end

  defp write_atomic(path, payload, %Volume{} = volume)
       when is_binary(path) and is_binary(payload) do
    tmp_path = RawFileIO.tmp_path(path)

    with :ok <- RawFileIO.mkdir_p(Path.dirname(path), io_opts(volume)),
         :ok <- RawFileIO.write(tmp_path, payload, io_opts(volume)),
         :ok <- RawFileIO.rename(tmp_path, path, io_opts(volume)) do
      :ok
    else
      {:error, _reason} = error ->
        _ = RawFileIO.rm(tmp_path, io_opts(volume))
        error
    end
  end

  defp normalize_record(record) when is_map(record) do
    volume_id = string_or_atom(record, "volumeId", :volume_id)
    relative = string_or_atom(record, "relative", :relative)
    frame_count = integer_value(record, "frameCount", :frame_count)
    start_unix_ms = integer_value(record, "startUnixMs", :start_unix_ms)
    end_unix_ms = integer_value(record, "endUnixMs", :end_unix_ms)
    init = byterange_value(record, "initByterange", :init_byterange)
    media = byterange_value(record, "segmentByterange", :segment_byterange)

    with volume_id when is_binary(volume_id) <- volume_id,
         relative when is_binary(relative) <- relative,
         frame_count when is_integer(frame_count) and frame_count > 0 <- frame_count,
         start_unix_ms when is_integer(start_unix_ms) <- start_unix_ms,
         end_unix_ms when is_integer(end_unix_ms) and end_unix_ms > start_unix_ms <- end_unix_ms,
         init when is_map(init) <- init,
         media when is_map(media) <- media do
      %{
        volume_id: volume_id,
        relative: relative,
        frame_count: frame_count,
        start_unix_ms: start_unix_ms,
        last_slot_unix_ms:
          integer_value(record, "lastSlotUnixMs", :last_slot_unix_ms) ||
            chunk_last_slot_from_relative(relative),
        end_unix_ms: end_unix_ms,
        duration: numeric_value(record, "duration", :duration),
        init_byterange: init,
        segment_byterange: media,
        init_signature: string_or_atom(record, "initSignature", :init_signature),
        encoding_mode:
          string_or_atom(record, "encodingMode", :encoding_mode) || @legacy_chunk_encoding_mode,
        encoding_version: integer_value(record, "encodingVersion", :encoding_version) || 0,
        encoding_codec: string_or_atom(record, "encodingCodec", :encoding_codec),
        encoding_keyframe_policy:
          string_or_atom(record, "encodingKeyframePolicy", :encoding_keyframe_policy),
        encoding_max_width: integer_value(record, "encodingMaxWidth", :encoding_max_width),
        encoding_bit_rate: integer_value(record, "encodingBitRate", :encoding_bit_rate),
        encoding_crf: integer_value(record, "encodingCrf", :encoding_crf),
        full_path: Map.get(record, :full_path)
      }
      |> drop_nil_values()
    else
      _other -> nil
    end
  end

  defp normalize_record(_record), do: nil

  defp record_to_json(record) do
    %{
      "version" => @version,
      "volumeId" => record.volume_id,
      "relative" => record.relative,
      "filename" => Path.basename(record.relative),
      "startUnixMs" => record.start_unix_ms,
      "lastSlotUnixMs" => Map.get(record, :last_slot_unix_ms),
      "endUnixMs" => record.end_unix_ms,
      "frameCount" => record.frame_count,
      "duration" => Map.get(record, :duration),
      "initByterange" => byterange_to_json(record.init_byterange),
      "segmentByterange" => byterange_to_json(record.segment_byterange),
      "initSignature" => Map.get(record, :init_signature),
      "encodingMode" => record.encoding_mode,
      "encodingVersion" => record.encoding_version,
      "encodingCodec" => Map.get(record, :encoding_codec),
      "encodingKeyframePolicy" => Map.get(record, :encoding_keyframe_policy),
      "encodingMaxWidth" => Map.get(record, :encoding_max_width),
      "encodingBitRate" => Map.get(record, :encoding_bit_rate),
      "encodingCrf" => Map.get(record, :encoding_crf)
    }
    |> drop_nil_values()
  end

  defp reject_record_overlaps(records, record) do
    Enum.reject(records, fn existing ->
      records_overlap?(existing, record) or existing.relative == record.relative
    end)
  end

  defp dedupe_records(records) do
    records
    |> Enum.sort_by(&record_sort_key/1)
    |> Enum.reduce([], &insert_record/2)
  end

  defp insert_record(record, records) do
    {overlapping, kept} = Enum.split_with(records, &records_overlap?(&1, record))

    case overlapping do
      [] ->
        [record | records]

      overlapping ->
        chosen = Enum.reduce(overlapping, record, &better_record/2)
        [chosen | kept]
    end
  end

  defp records_overlap?(left, right) do
    left.start_unix_ms < right.end_unix_ms and right.start_unix_ms < left.end_unix_ms
  end

  defp better_record(left, right) do
    if record_score(left) >= record_score(right), do: left, else: right
  end

  defp record_score(record) do
    {
      if(record.encoding_mode == "h264_transcode" and record.encoding_version == 1,
        do: 1,
        else: 0
      ),
      record.end_unix_ms - record.start_unix_ms,
      record.frame_count,
      Map.get(record, :duration) || 0,
      record.relative
    }
  end

  defp sort_records(records), do: Enum.sort_by(records, &record_sort_key/1)

  defp record_sort_key(record), do: {record.start_unix_ms, record.volume_id, record.relative}

  defp record_in_range?(record, start_ms, end_ms) do
    record.end_unix_ms > start_ms and record.start_unix_ms < end_ms
  end

  defp with_manifest_lock(camera_name, fun) when is_binary(camera_name) and is_function(fun, 0) do
    :global.trans({__MODULE__, camera_name}, fun, [node()], 30_000)
  catch
    :exit, _reason -> fun.()
  end

  defp manifest_volume(%Config{} = config), do: ArchiveStorage.default_write_volume(config)

  defp io_opts(%Volume{} = volume), do: [io_lane: :timelapse, io_volume: volume]

  defp program_date_time(unix_ms) do
    case DateTime.from_unix(unix_ms, :millisecond) do
      {:ok, datetime} -> DateTime.to_iso8601(datetime)
      _other -> nil
    end
  end

  defp chunk_last_slot_from_relative(relative) when is_binary(relative) do
    case Regex.run(~r/^(\d+)_(\d+)_(\d+)_timelapse_chunk\.mp4$/, Path.basename(relative),
           capture: :all_but_first
         ) do
      [_start_string, last_slot_string, _count_string] ->
        case Integer.parse(last_slot_string) do
          {value, ""} -> value
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp chunk_last_slot_from_relative(_relative), do: nil

  defp string_or_atom(record, string_key, atom_key) do
    Map.get(record, string_key) || Map.get(record, atom_key)
  end

  defp integer_value(record, string_key, atom_key) do
    case string_or_atom(record, string_key, atom_key) do
      value when is_integer(value) -> value
      value when is_binary(value) -> parse_integer(value)
      _other -> nil
    end
  end

  defp numeric_value(record, string_key, atom_key) do
    case string_or_atom(record, string_key, atom_key) do
      value when is_integer(value) or is_float(value) -> value
      value when is_binary(value) -> parse_float(value)
      _other -> nil
    end
  end

  defp byterange_value(record, string_key, atom_key) do
    case string_or_atom(record, string_key, atom_key) do
      %{"offset" => offset, "length" => length} when is_integer(offset) and is_integer(length) ->
        %{offset: offset, length: length}

      %{offset: offset, length: length} when is_integer(offset) and is_integer(length) ->
        %{offset: offset, length: length}

      _other ->
        nil
    end
  end

  defp byterange_to_json(%{offset: offset, length: length})
       when is_integer(offset) and is_integer(length) do
    %{"offset" => offset, "length" => length}
  end

  defp byterange_to_json(_range), do: nil

  defp parse_integer(value) do
    case Integer.parse(value) do
      {integer, ""} -> integer
      _other -> nil
    end
  end

  defp parse_float(value) do
    case Float.parse(value) do
      {float, ""} -> float
      _other -> nil
    end
  end

  defp drop_nil_values(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
