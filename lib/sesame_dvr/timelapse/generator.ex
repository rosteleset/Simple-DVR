defmodule SesameDvr.Timelapse.Generator do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.RetentionDuration
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.PlaylistBuilder
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Profiling
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.TimelapseCameraIndex
  alias SesameDvr.Timelapse.Cache, as: TimelapseCache
  alias SesameDvr.Timelapse.Metrics, as: TimelapseMetrics
  alias SesameDvr.Timelapse.TranscodeLimiter

  @default_frames_per_hour 60
  @default_playback_fps 25
  @max_frames_per_hour 3_600
  @max_playback_fps 120
  @hour_ms 3_600_000
  @day_ms 86_400_000
  @filename_regex ~r/^(\d+)_(\d+)_timelapse\.mp4$/
  @chunk_filename_regex ~r/^(\d+)_(\d+)_(\d+)_timelapse_chunk\.mp4$/
  @chunk_version "v1"
  @chunk_index_filename "chunks.index"
  @chunk_index_version 1
  @chunk_catalog_type "timelapse_chunk_catalog"
  @chunk_catalog_version 1
  # Timelapse raw frames are one-keyframe fMP4 files. Packet-copy chunks preserve that
  # all-keyframe structure and make playback download far more data than needed, so new
  # chunks are transcoded with a normal chunk-sized GOP and tagged in chunks.index.
  @chunk_encoding_mode "h264_transcode"
  @chunk_encoding_version 1
  @chunk_encoding_codec "h264"
  @chunk_encoding_keyframe_policy "chunk_gop"
  @chunk_encoding_max_width 1280
  @chunk_encoding_bit_rate 0
  @chunk_encoding_crf 30
  @legacy_chunk_encoding_mode "packet_copy"
  @slot_claim_table :sesame_dvr_timelapse_slot_claims
  @chunk_claim_table :sesame_dvr_timelapse_chunk_claims
  @slot_presence_table :sesame_dvr_timelapse_slot_presence
  @prepared_dir_table :sesame_dvr_timelapse_prepared_dirs
  @slot_claim_ttl_ms 2 * @hour_ms
  @chunk_claim_ttl_ms 10 * 60 * 1_000
  @slot_presence_cache_ttl_ms @hour_ms

  def enabled?(%Camera{timelapse_enabled: true, source_type: source_type})
      when source_type not in ["image", "multi_bitrate_hls"],
      do: true

  def enabled?(_camera), do: false

  def frames_per_hour(%Camera{} = camera) do
    camera.timelapse_frames_per_hour
    |> positive_integer(@default_frames_per_hour)
    |> min(@max_frames_per_hour)
  end

  def frames_per_hour(%Config{} = config, %Camera{} = camera) do
    min(frames_per_hour(camera), max_frames_per_hour_for_config(config))
  end

  def playback_fps(%Camera{} = camera) do
    camera.timelapse_playback_fps
    |> positive_integer(@default_playback_fps)
    |> min(@max_playback_fps)
  end

  def frame_duration(%Camera{} = camera), do: 1.0 / playback_fps(camera)

  def slot_unix_ms(unix_ms, frames_per_hour) when is_integer(unix_ms) do
    frames_per_hour =
      frames_per_hour |> positive_integer(@default_frames_per_hour) |> min(@max_frames_per_hour)

    slot_ms = max(div(@hour_ms, frames_per_hour), 1)
    hour_start = div(unix_ms, @hour_ms) * @hour_ms
    hour_start + div(unix_ms - hour_start, slot_ms) * slot_ms
  end

  def generate(%Config{} = config, %Camera{} = camera, entry) when is_map(entry) do
    if enabled?(camera) and StorageLayout.self_initializing?(entry) do
      TimelapseMetrics.record_generate_attempt()

      try do
        result = generate_enabled(config, camera, entry)
        TimelapseMetrics.record_generate_result(result)
        result
      rescue
        error ->
          TimelapseMetrics.record_generate_error()
          reraise error, __STACKTRACE__
      end
    else
      TimelapseMetrics.record_generate_skipped()
      :ok
    end
  end

  def generate(_config, _camera, _entry), do: :ok

  def playlist(%Config{} = config, %Camera{} = camera) do
    if enabled?(camera) do
      Profiling.span(
        "timelapse.generator.playlist_all",
        %{camera: camera.name},
        fn -> build_full_playlist(config, camera) end
      )
    else
      {:error, :timelapse_disabled}
    end
  end

  def playlist(%Config{} = config, %Camera{} = camera, start_unix, end_unix)
      when is_integer(start_unix) and is_integer(end_unix) and end_unix > start_unix do
    if enabled?(camera) do
      Profiling.span(
        "timelapse.generator.playlist",
        %{camera: camera.name, from_unix: start_unix, to_unix: end_unix},
        fn -> build_playlist(config, camera, start_unix, end_unix) end
      )
    else
      {:error, :timelapse_disabled}
    end
  end

  def playlist(_config, _camera, _start_unix, _end_unix), do: {:error, :empty_timelapse}

  def cleanup_with_report(%Config{} = config, now_ms, opts \\ [])
      when is_integer(now_ms) and is_list(opts) do
    retention_days_limit = LicenseGuard.retention_days_limit()

    timelapse_cameras = Enum.filter(config.cameras, &enabled?/1)
    {cameras, window} = camera_window(timelapse_cameras, opts)

    report =
      Enum.reduce(cameras, new_report(window), fn
        %Camera{} = camera, acc ->
          cleanup_camera(config, camera, now_ms, retention_days_limit, acc, opts)

        _other, acc ->
          acc
      end)

    report
  end

  def cleanup(%Config{} = config, now_ms, opts \\ []) do
    _report = cleanup_with_report(config, now_ms, opts)
    :ok
  end

  defp generate_enabled(%Config{} = config, %Camera{} = camera, entry) do
    with {:ok, source_path} <- entry_full_path(config, camera.name, entry),
         true <- File.regular?(source_path),
         {:ok, timelapse_path} <- timelapse_path_for_entry(config, camera, entry),
         {:ok, slot_key} <- timelapse_slot_claim_key(camera.name, timelapse_path),
         {:slot_claim, true} <- {:slot_claim, claim_timelapse_slot(slot_key)} do
      result = generate_claimed_slot(config, camera, source_path, timelapse_path)

      if release_timelapse_slot?(result), do: release_timelapse_slot(slot_key)

      result
    else
      {:slot_claim, false} -> {:ok, :exists}
      false -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp generate_claimed_slot(config, camera, source_path, timelapse_path) do
    with false <- timelapse_slot_exists?(timelapse_path),
         false <- timelapse_slot_packed?(config, camera, timelapse_path),
         false <- File.exists?(timelapse_path),
         :ok <- ensure_timelapse_dir(Path.dirname(timelapse_path)) do
      tmp_path = "#{timelapse_path}.#{System.unique_integer([:positive])}.tmp"

      case export_timelapse_fmp4_with_metrics(source_path, tmp_path, frame_duration(camera)) do
        :ok ->
          if File.exists?(timelapse_path) do
            _ = RawFileIO.rm(tmp_path, timelapse_io_opts(tmp_path))
            {:ok, :exists}
          else
            :ok = RawFileIO.rename(tmp_path, timelapse_path, timelapse_io_opts(timelapse_path))
            mark_timelapse_slot_present(timelapse_path)
            DiskFlowMetrics.record_timelapse_file_written(timelapse_path)
            record_timelapse_raw_added(config, camera, timelapse_path)
            maybe_pack_completed_timelapse_chunk(config, camera, timelapse_path)
            {:ok, timelapse_path}
          end

        {:error, reason} ->
          _ = RawFileIO.rm(tmp_path, timelapse_io_opts(tmp_path))

          Logger.debug("timelapse fMP4 export failed for #{camera.name}: #{inspect(reason)}")
          {:error, reason}
      end
    else
      true -> {:ok, :exists}
      false -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp export_timelapse_fmp4_with_metrics(source_path, tmp_path, duration) do
    started_ms = TimelapseMetrics.record_raw_export_start()

    try do
      result = export_timelapse_fmp4(source_path, tmp_path, duration)

      case result do
        :ok -> TimelapseMetrics.record_raw_export_success(started_ms)
        {:error, _reason} -> TimelapseMetrics.record_raw_export_error(started_ms)
        _other -> TimelapseMetrics.record_raw_export_error(started_ms)
      end

      result
    rescue
      error ->
        TimelapseMetrics.record_raw_export_error(started_ms)
        reraise error, __STACKTRACE__
    end
  end

  defp record_timelapse_raw_added(%Config{} = config, %Camera{} = camera, timelapse_path)
       when is_binary(timelapse_path) do
    with {:ok, slot_ms} <- timelapse_slot_ms(timelapse_path),
         %Config.Storage.Volume{} = volume <- timelapse_volume_for_path(config, timelapse_path),
         hour_key <- hour_key_from_unix_ms(slot_ms),
         relative <-
           Path.relative_to(
             timelapse_path,
             ArchiveStorage.timelapse_camera_path(volume, camera.name)
           ) do
      TimelapseCameraIndex.upsert_entry(
        config,
        camera.name,
        :raw,
        %{
          volume_id: volume.id,
          hour_key: hour_key,
          relative: relative,
          full_path: timelapse_path,
          filename: Path.basename(timelapse_path),
          slot_unix_ms: slot_ms,
          source_unix_ms: timelapse_source_ms(timelapse_path),
          unix_ms: slot_ms,
          unix: div(slot_ms, 1_000)
        }
      )
    else
      _other -> :ok
    end
  end

  defp record_timelapse_chunk_added(%Config{} = config, %Camera{} = camera, chunk, record)
       when is_map(chunk) and is_map(record) do
    with volume_id when is_binary(volume_id) <- Map.get(chunk, :volume_id),
         hour_key <- hour_key_from_unix_ms(chunk.start_unix_ms) do
      TimelapseCameraIndex.upsert_entry(
        config,
        camera.name,
        :chunk,
        %{
          volume_id: volume_id,
          hour_key: hour_key,
          relative: chunk.relative,
          full_path: chunk.full_path,
          filename: Path.basename(chunk.relative),
          frame_count: chunk.frame_count,
          start_unix_ms: chunk.start_unix_ms,
          last_slot_unix_ms: chunk.last_slot_unix_ms,
          end_unix_ms: chunk.end_unix_ms,
          unix_ms: chunk.start_unix_ms,
          unix: div(chunk.start_unix_ms, 1_000),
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
          encoding_crf: integer_value(record, "encodingCrf")
        }
      )
    else
      _other -> :ok
    end
  end

  defp timelapse_source_ms(timelapse_path) do
    case Regex.run(@filename_regex, Path.basename(timelapse_path), capture: :all_but_first) do
      [_slot_string, source_string] ->
        case Integer.parse(source_string) do
          {source_ms, ""} -> source_ms
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp timelapse_volume_for_path(%Config{} = config, path) do
    Enum.find(Config.storage_volumes(config), fn volume ->
      camera_root = ArchiveStorage.timelapse_root(volume)
      String.starts_with?(Path.expand(path), Path.expand(camera_root) <> "/")
    end)
  end

  defp build_playlist(%Config{} = config, %Camera{} = camera, start_unix, end_unix) do
    start_ms = start_unix * 1_000
    end_ms = end_unix * 1_000

    if playlist_backfill_enabled?() do
      existing = timelapse_entries(config, camera.name, start_ms, end_ms)
      existing_chunks = timelapse_chunk_records(config, camera, start_ms, end_ms)

      maybe_backfill_timelapse_entries(
        config,
        camera,
        start_unix,
        end_unix,
        existing,
        existing_chunks
      )
    end

    entries = build_playlist_entries(config, camera, start_ms, end_ms)

    if entries == [] do
      {:error, :empty_timelapse}
    else
      PlaylistBuilder.build_entries_checked(entries, :vod, frame_duration(camera))
    end
  end

  defp build_full_playlist(%Config{} = config, %Camera{} = camera) do
    entries = build_playlist_entries(config, camera, nil, nil)

    if entries == [] do
      {:error, :empty_timelapse}
    else
      PlaylistBuilder.build_entries_checked(entries, :vod, frame_duration(camera))
    end
  end

  defp ensure_timelapse_entries(
         archive_entries,
         config,
         camera,
         existing_entries,
         existing_chunks
       ) do
    existing_slots = MapSet.new(existing_entries, & &1.slot_unix_ms)

    archive_entries
    |> Enum.filter(&StorageLayout.self_initializing?/1)
    |> Enum.reduce({existing_slots, []}, fn entry, {slots, selected} ->
      with unix_ms when is_integer(unix_ms) <- entry_unix_ms(entry),
           slot <- slot_unix_ms(unix_ms, frames_per_hour(config, camera)),
           false <- MapSet.member?(slots, slot),
           false <- slot_covered_by_chunk_records?(slot, existing_chunks) do
        {MapSet.put(slots, slot), [entry | selected]}
      else
        _other -> {slots, selected}
      end
    end)
    |> elem(1)
    |> Enum.each(fn entry ->
      _ = generate(config, camera, entry)
    end)
  end

  defp maybe_backfill_timelapse_entries(
         config,
         camera,
         start_unix,
         end_unix,
         existing,
         chunks
       ) do
    if playlist_backfill_enabled?() do
      config
      |> archive_entries_in_range(camera.name, start_unix, end_unix)
      |> ensure_timelapse_entries(config, camera, existing, chunks)
    else
      :ok
    end
  end

  defp archive_entries_in_range(config, camera_name, start_unix, end_unix) do
    entries =
      try do
        CatalogReader.entries_in_range(
          config,
          camera_name,
          start_unix,
          end_unix,
          playback_catalog_reader_opts()
        )
      rescue
        _error -> []
      catch
        :exit, _reason -> []
      end

    if entries == [] do
      safe_segment_index_entries(camera_name, start_unix, end_unix)
    else
      entries
    end
  end

  defp playback_catalog_reader_opts do
    [
      # Timelapse playlist generation runs in the same user-facing media path as
      # archive HLS. It may inspect many archive hours to decide which completed
      # chunks are visible, so it must not validate each indexed segment with
      # File.regular?/1. Orphan/stale-file cleanup is handled by retention/audit
      # paths, not by playlist requests.
      validate_loaded_placements: false,
      validate_loaded_segments: false,
      direct_hour_index_lookup: true,
      log_conflicts: false
    ]
  end

  defp safe_segment_index_entries(camera_name, start_unix, end_unix) do
    SegmentIndex.entries_in_range(camera_name, start_unix, end_unix)
  catch
    :exit, _reason -> []
  end

  defp playlist_entry(config, %Camera{} = camera, entry) do
    with %Config.Storage.Volume{} = volume <- ArchiveStorage.volume(config, entry.volume_id),
         {:ok, info} <- MP4SegmentInfo.for_file(entry.full_path),
         %{init: init, media: media} <- info do
      segment_uri = ArchiveStorage.volume_timelapse_url(volume, camera.name, entry.relative)

      %{
        segment_uri: segment_uri,
        init_uri: segment_uri,
        init_byterange: init,
        segment_byterange: media,
        duration: frame_duration(camera),
        duration_exact: true,
        discontinuity: true,
        sort_unix_ms: entry.slot_unix_ms,
        init_discontinuity_key:
          "timelapse:#{entry.slot_unix_ms}:#{Map.get(info, :init_signature, entry.relative)}",
        program_date_time: program_date_time(entry.slot_unix_ms)
      }
    else
      _other -> nil
    end
  end

  defp timelapse_path_for_entry(config, %Camera{} = camera, entry) do
    with %Config.Storage.Volume{} = volume <- entry_volume(config, entry),
         unix_ms when is_integer(unix_ms) <- entry_unix_ms(entry),
         slot_ms <- slot_unix_ms(unix_ms, frames_per_hour(config, camera)),
         hour_key <- hour_key_from_unix_ms(slot_ms) do
      filename = "#{slot_ms}_#{unix_ms}_timelapse.mp4"

      {:ok,
       volume
       |> ArchiveStorage.timelapse_hour_path(camera.name, hour_key)
       |> Path.join(filename)}
    else
      _other -> {:error, :invalid_timelapse_entry}
    end
  end

  defp timelapse_entries(config, camera_name, start_ms, end_ms) do
    case indexed_timelapse_entries(config, camera_name, start_ms, end_ms, :raw) do
      {:ok, entries, true} ->
        entries

      {:ok, entries, false} ->
        entries
        |> Kernel.++(scan_timelapse_entries(config, camera_name, start_ms, end_ms))
        |> dedupe_timelapse_entries()

      :error ->
        scan_timelapse_entries(config, camera_name, start_ms, end_ms)
    end
  end

  defp indexed_timelapse_entries(config, camera_name, start_ms, end_ms, kind, opts \\ [])
       when kind in [:raw, :chunk] do
    case TimelapseCameraIndex.indexed_entries_with_meta(
           config,
           camera_name,
           start_ms,
           end_ms,
           opts
         ) do
      {:ok, %{entries: entries, scan_complete: scan_complete?}} ->
        entries =
          entries
          |> Enum.filter(&(Map.get(&1, :kind) == kind))
          |> Enum.map(&normalize_indexed_timelapse_entry/1)

        {:ok, entries, scan_complete?}

      :error ->
        :error
    end
  end

  defp normalize_indexed_timelapse_entry(%{kind: :raw} = entry) do
    entry
    |> Map.put_new(:slot_unix_ms, Map.get(entry, :unix_ms))
    |> Map.put_new(:source_unix_ms, Map.get(entry, :unix_ms))
    |> Map.put_new(:unix, div(Map.get(entry, :unix_ms, 0), 1_000))
  end

  defp normalize_indexed_timelapse_entry(%{kind: :chunk} = entry), do: entry

  defp scan_timelapse_entries(config, camera_name, nil, nil) do
    scan_timelapse_entries(config, camera_name)
  end

  defp scan_timelapse_entries(config, camera_name, start_ms, end_ms) do
    scan_timelapse_entries_in_range(config, camera_name, start_ms, end_ms)
  end

  defp scan_timelapse_entries_in_range(config, camera_name, start_ms, end_ms) do
    config
    |> Config.storage_volumes()
    |> Enum.flat_map(fn volume ->
      volume
      |> timelapse_hour_keys(start_ms, end_ms)
      |> Enum.flat_map(fn hour_key ->
        hour_path = ArchiveStorage.timelapse_hour_path(volume, camera_name, hour_key)
        relative_prefix = hour_key

        hour_path
        |> list_files()
        |> Enum.flat_map(fn filename ->
          timelapse_entry_from_file(
            volume,
            hour_path,
            relative_prefix,
            filename,
            start_ms,
            end_ms
          )
        end)
      end)
    end)
  end

  defp scan_timelapse_entries(config, camera_name) do
    config
    |> Config.storage_volumes()
    |> Enum.flat_map(fn volume ->
      base = ArchiveStorage.timelapse_camera_path(volume, camera_name)

      base
      |> list_hour_paths()
      |> Enum.flat_map(fn hour_path ->
        relative_prefix = Path.relative_to(hour_path, base)

        hour_path
        |> list_files()
        |> Enum.flat_map(fn filename ->
          timelapse_entry_from_file(volume, hour_path, relative_prefix, filename)
        end)
      end)
    end)
  end

  defp build_playlist_entries(config, camera, start_ms, end_ms) do
    chunk_records =
      timelapse_chunk_records(config, camera, start_ms, end_ms,
        prefer_catalog: true,
        seed_catalog: true,
        scan_unindexed: false,
        validate_index_files: false
      )
      |> available_timelapse_chunk_records()

    raw_entries =
      config
      |> timelapse_entries(camera.name, start_ms, end_ms)
      |> reject_timelapse_entries_covered_by_chunks(chunk_records)

    chunk_entries =
      chunk_records
      |> Enum.sort_by(&{&1.start_unix_ms, &1.volume_id, &1.relative})
      |> Enum.map(&playlist_chunk_record_entry(config, camera, &1))
      |> Enum.reject(&is_nil/1)

    raw_entry_chunks =
      raw_entries
      |> dedupe_timelapse_entries()
      |> Enum.sort_by(&{&1.slot_unix_ms, &1.volume_id, &1.relative})
      |> timelapse_entry_chunks(config, camera)

    raw_entries =
      raw_entry_chunks
      |> Enum.flat_map(fn entries ->
        playlist_entries_for_chunk(config, camera, entries,
          closed?:
            closed_timelapse_entry_chunk?(
              entries,
              raw_entry_chunks,
              chunk_records,
              config,
              camera
            )
        )
      end)

    (chunk_entries ++ raw_entries)
    |> Enum.sort_by(&Map.get(&1, :sort_unix_ms, 0))
  end

  defp available_timelapse_chunk_records(records) when is_list(records) do
    Enum.filter(records, fn
      %{full_path: full_path} when is_binary(full_path) -> File.regular?(full_path)
      _other -> false
    end)
  end

  defp timelapse_entry_from_file(volume, hour_path, relative_prefix, filename) do
    timelapse_entry_from_file(volume, hour_path, relative_prefix, filename, nil, nil)
  end

  defp dedupe_timelapse_entries(entries) do
    entries
    |> Enum.sort_by(&{&1.slot_unix_ms, &1.source_unix_ms, &1.volume_id, &1.relative})
    |> Enum.reduce({MapSet.new(), []}, fn entry, {seen, acc} ->
      if MapSet.member?(seen, entry.slot_unix_ms) do
        {seen, acc}
      else
        {MapSet.put(seen, entry.slot_unix_ms), [entry | acc]}
      end
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp timelapse_slot_exists?(timelapse_path) when is_binary(timelapse_path) do
    with {:ok, slot_ms} <- timelapse_slot_ms(timelapse_path) do
      timelapse_path
      |> Path.dirname()
      |> timelapse_hour_slots()
      |> MapSet.member?(slot_ms)
    else
      _other -> false
    end
  end

  defp timelapse_slot_claim_key(camera_name, timelapse_path)
       when is_binary(camera_name) and is_binary(timelapse_path) do
    case Regex.run(@filename_regex, Path.basename(timelapse_path), capture: :all_but_first) do
      [slot_string, _source_string] ->
        case Integer.parse(slot_string) do
          {slot_ms, ""} -> {:ok, {camera_name, slot_ms}}
          _other -> {:error, :invalid_timelapse_slot}
        end

      _other ->
        {:error, :invalid_timelapse_slot}
    end
  end

  defp claim_timelapse_slot(slot_key) do
    now_ms = System.monotonic_time(:millisecond)
    expires_at_ms = now_ms + @slot_claim_ttl_ms

    cond do
      ets_insert_new(@slot_claim_table, {slot_key, expires_at_ms}) ->
        true

      expired_timelapse_slot_claim?(slot_key, now_ms) ->
        ets_delete(@slot_claim_table, slot_key)
        ets_insert_new(@slot_claim_table, {slot_key, expires_at_ms})

      true ->
        false
    end
  end

  defp expired_timelapse_slot_claim?(slot_key, now_ms) do
    case ets_lookup(@slot_claim_table, slot_key) do
      [{^slot_key, expires_at_ms}] when is_integer(expires_at_ms) -> expires_at_ms <= now_ms
      _other -> true
    end
  end

  defp release_timelapse_slot?({:error, _reason}), do: true
  defp release_timelapse_slot?(_result), do: false

  defp release_timelapse_slot(slot_key) do
    ets_delete(@slot_claim_table, slot_key)
    :ok
  end

  defp timelapse_hour_slots(hour_path) do
    # Live timelapse generation checks whether a slot already has a raw frame
    # for every archive segment it sees. The hour directory is writer-owned, so
    # one cached listing per hour avoids wildcard/stat churn while still being
    # refreshed after the cache ages out or this module records deletions.
    now_ms = System.monotonic_time(:millisecond)

    case ets_lookup(@slot_presence_table, hour_path) do
      [{^hour_path, slots, cached_at_ms}]
      when is_integer(cached_at_ms) and now_ms - cached_at_ms <= @slot_presence_cache_ttl_ms ->
        slots

      _miss_or_stale ->
        slots = scan_timelapse_hour_slots(hour_path)
        ets_insert(@slot_presence_table, {hour_path, slots, now_ms})
        slots
    end
  end

  defp scan_timelapse_hour_slots(hour_path) do
    hour_path
    |> list_files()
    |> Enum.flat_map(fn filename ->
      case Regex.run(@filename_regex, filename, capture: :all_but_first) do
        [slot_string, _source_string] ->
          case Integer.parse(slot_string) do
            {slot_ms, ""} -> [slot_ms]
            _other -> []
          end

        _other ->
          []
      end
    end)
    |> MapSet.new()
  end

  defp mark_timelapse_slot_present(timelapse_path) do
    with {:ok, slot_ms} <- timelapse_slot_ms(timelapse_path) do
      hour_path = Path.dirname(timelapse_path)
      now_ms = System.monotonic_time(:millisecond)

      slots =
        case ets_lookup(@slot_presence_table, hour_path) do
          [{^hour_path, existing_slots, _cached_at_ms}] -> existing_slots
          _other -> MapSet.new()
        end

      ets_insert(@slot_presence_table, {hour_path, MapSet.put(slots, slot_ms), now_ms})
    end

    :ok
  end

  defp mark_timelapse_slot_absent(timelapse_path) do
    with {:ok, slot_ms} <- timelapse_slot_ms(timelapse_path),
         hour_path <- Path.dirname(timelapse_path),
         [{^hour_path, slots, cached_at_ms}] <- ets_lookup(@slot_presence_table, hour_path) do
      ets_insert(@slot_presence_table, {hour_path, MapSet.delete(slots, slot_ms), cached_at_ms})
    end

    :ok
  end

  defp timelapse_slot_ms(timelapse_path) when is_binary(timelapse_path) do
    case Regex.run(@filename_regex, Path.basename(timelapse_path), capture: :all_but_first) do
      [slot_string, _source_string] ->
        case Integer.parse(slot_string) do
          {slot_ms, ""} -> {:ok, slot_ms}
          _other -> {:error, :invalid_timelapse_slot}
        end

      _other ->
        {:error, :invalid_timelapse_slot}
    end
  end

  defp ensure_timelapse_dir(dir) when is_binary(dir) do
    if ets_member(@prepared_dir_table, dir) do
      :ok
    else
      # Timelapse generation writes many files into a small set of hour
      # directories. Remember prepared dirs so live ingest does not pay mkdir_p
      # metadata cost for every generated frame/chunk.
      with :ok <- File.mkdir_p(dir) do
        ets_insert(@prepared_dir_table, {dir, true})
        :ok
      end
    end
  end

  defp ensure_named_table(table_name) do
    TimelapseCache.ensure_table(table_name)
  end

  defp ets_lookup(table_name, key), do: with_named_table(table_name, &:ets.lookup(&1, key))
  defp ets_member(table_name, key), do: with_named_table(table_name, &:ets.member(&1, key))
  defp ets_delete(table_name, key), do: with_named_table(table_name, &:ets.delete(&1, key))
  defp ets_insert(table_name, entry), do: with_named_table(table_name, &:ets.insert(&1, entry))

  defp ets_insert_new(table_name, entry),
    do: with_named_table(table_name, &:ets.insert_new(&1, entry))

  defp with_named_table(table_name, fun) do
    table = ensure_named_table(table_name)

    fun.(table)
  rescue
    ArgumentError ->
      # The cache is an optimization, not a source of truth. If a release
      # upgrade or an old short-lived owner removes the ETS table between
      # whereis/lookup and the actual operation, recreate it and retry once so
      # timelapse chunk generation keeps moving.
      table = ensure_named_table(table_name)
      fun.(table)
  end

  defp timelapse_entry_from_file(volume, hour_path, relative_prefix, filename, start_ms, end_ms) do
    case Regex.run(@filename_regex, filename, capture: :all_but_first) do
      [slot_string, source_string] ->
        with {slot_ms, ""} <- Integer.parse(slot_string),
             {source_ms, ""} <- Integer.parse(source_string),
             true <- timelapse_entry_in_range?(slot_ms, start_ms, end_ms),
             full_path <- Path.join(hour_path, filename),
             true <- File.regular?(full_path) do
          [
            %{
              slot_unix_ms: slot_ms,
              source_unix_ms: source_ms,
              unix: div(slot_ms, 1_000),
              unix_ms: slot_ms,
              volume_id: volume.id,
              relative: Path.join(relative_prefix, filename),
              full_path: full_path
            }
          ]
        else
          _other -> []
        end

      _other ->
        []
    end
  end

  defp timelapse_chunk_records(config, camera, start_ms, end_ms) do
    timelapse_chunk_records(config, camera, start_ms, end_ms, [])
  end

  defp timelapse_chunk_records(%Config{} = config, %Camera{} = camera, nil, nil, opts) do
    case indexed_timelapse_entries(config, camera.name, nil, nil, :chunk, opts) do
      {:ok, records, true} ->
        records

      {:ok, records, false} ->
        records
        |> Kernel.++(scan_timelapse_chunk_records(config, camera, nil, nil, opts))
        |> dedupe_timelapse_chunk_records()

      :error ->
        scan_timelapse_chunk_records(config, camera, nil, nil, opts)
    end
  end

  defp timelapse_chunk_records(%Config{} = config, %Camera{} = camera, start_ms, end_ms, opts) do
    case indexed_timelapse_entries(config, camera.name, start_ms, end_ms, :chunk, opts) do
      {:ok, records, true} ->
        records

      {:ok, records, false} ->
        records
        |> Kernel.++(scan_timelapse_chunk_records(config, camera, start_ms, end_ms, opts))
        |> dedupe_timelapse_chunk_records()

      :error ->
        scan_timelapse_chunk_records(config, camera, start_ms, end_ms, opts)
    end
  end

  defp scan_timelapse_chunk_records(config, camera, start_ms, end_ms, opts) do
    config
    |> Config.storage_volumes()
    |> Enum.flat_map(fn volume ->
      timelapse_chunk_records_for_playlist_volume(
        config,
        camera,
        volume,
        start_ms,
        end_ms,
        opts
      )
    end)
    |> dedupe_timelapse_chunk_records()
  end

  defp timelapse_chunk_records_for_playlist_volume(
         %Config{} = config,
         %Camera{} = camera,
         volume,
         start_ms,
         end_ms,
         opts
       ) do
    cond do
      Keyword.get(opts, :prefer_catalog, false) ->
        case timelapse_chunk_records_from_catalog(config, camera, volume, start_ms, end_ms, opts) do
          {:ok, records} ->
            records

          :error ->
            records =
              timelapse_chunk_records_from_volume_hours(
                config,
                camera,
                volume,
                start_ms,
                end_ms,
                opts
              )

            maybe_seed_timelapse_chunk_catalog(config, camera, volume, records, opts)
            records
        end

      true ->
        timelapse_chunk_records_from_volume_hours(config, camera, volume, start_ms, end_ms, opts)
    end
  end

  defp timelapse_chunk_records_from_volume_hours(config, camera, volume, nil, nil, opts) do
    base = ArchiveStorage.timelapse_camera_path(volume, camera.name)
    chunks_base = timelapse_chunks_base(volume, camera.name)

    chunks_base
    |> list_hour_paths()
    |> Enum.flat_map(fn hour_path ->
      relative_prefix = Path.relative_to(hour_path, base)

      timelapse_chunk_records_from_hour(
        config,
        camera,
        volume,
        hour_path,
        relative_prefix,
        nil,
        nil,
        opts
      )
    end)
  end

  defp timelapse_chunk_records_from_volume_hours(config, camera, volume, start_ms, end_ms, opts) do
    volume
    |> timelapse_hour_keys(start_ms, end_ms)
    |> Enum.flat_map(fn hour_key ->
      hour_path =
        Path.join([
          timelapse_chunks_base(volume, camera.name) | String.split(hour_key, "/", trim: true)
        ])

      relative_prefix = Path.join(["_chunks", @chunk_version, hour_key])

      timelapse_chunk_records_from_hour(
        config,
        camera,
        volume,
        hour_path,
        relative_prefix,
        start_ms,
        end_ms,
        opts
      )
    end)
  end

  defp timelapse_chunk_records_from_catalog(config, camera, volume, start_ms, end_ms, opts) do
    chunks_base = timelapse_chunks_base(volume, camera.name)

    with {:ok, index_records} <- read_timelapse_chunk_catalog_index(chunks_base) do
      records =
        index_records
        |> Enum.flat_map(
          &timelapse_chunk_record_from_index(
            config,
            camera,
            volume,
            chunks_base,
            Path.join(["_chunks", @chunk_version]),
            &1,
            start_ms,
            end_ms,
            opts
          )
        )
        |> dedupe_timelapse_chunk_records()

      {:ok, records}
    end
  end

  defp timelapse_chunk_records_from_hour(
         config,
         camera,
         volume,
         hour_path,
         relative_prefix,
         start_ms,
         end_ms,
         opts
       ) do
    config
    |> timelapse_chunk_records_from_hour_raw(
      camera,
      volume,
      hour_path,
      relative_prefix,
      start_ms,
      end_ms,
      opts
    )
    |> dedupe_timelapse_chunk_records()
  end

  defp timelapse_chunk_records_from_hour_raw(
         config,
         camera,
         volume,
         hour_path,
         relative_prefix,
         start_ms,
         end_ms,
         opts
       ) do
    index_records = read_timelapse_chunk_index(hour_path)
    scan_unindexed? = Keyword.get(opts, :scan_unindexed, true)

    indexed =
      index_records
      |> Enum.flat_map(
        &timelapse_chunk_record_from_index(
          config,
          camera,
          volume,
          hour_path,
          relative_prefix,
          &1,
          start_ms,
          end_ms,
          opts
        )
      )

    indexed_filenames =
      index_records
      |> Enum.flat_map(fn record ->
        [
          Map.get(record, "filename"),
          Map.get(record, "relative") && Path.basename(record["relative"])
        ]
      end)
      |> Enum.reject(&is_nil/1)
      |> MapSet.new()

    scanned =
      if scan_unindexed? do
        hour_path
        |> list_files()
        |> Enum.reject(&MapSet.member?(indexed_filenames, &1))
        |> Enum.flat_map(
          &timelapse_chunk_record_from_file(
            config,
            camera,
            volume,
            hour_path,
            relative_prefix,
            &1,
            start_ms,
            end_ms
          )
        )
      else
        []
      end

    indexed ++ scanned
  end

  defp timelapse_chunk_records_for_volume(%Config{} = config, %Camera{} = camera, volume) do
    base = ArchiveStorage.timelapse_camera_path(volume, camera.name)
    chunks_base = Path.join([base, "_chunks", @chunk_version])

    chunks_base
    |> list_hour_paths()
    |> Enum.flat_map(fn hour_path ->
      relative_prefix = Path.relative_to(hour_path, base)

      timelapse_chunk_records_from_hour_raw(
        config,
        camera,
        volume,
        hour_path,
        relative_prefix,
        nil,
        nil,
        []
      )
    end)
  end

  defp timelapse_chunk_record_from_index(
         config,
         camera,
         volume,
         hour_path,
         relative_prefix,
         record,
         start_ms,
         end_ms,
         opts
       ) do
    with relative when is_binary(relative) <-
           Map.get(record, "relative") || index_record_relative(relative_prefix, record),
         full_path <- ArchiveStorage.timelapse_path(volume, camera.name, relative),
         true <- is_binary(full_path),
         true <- timelapse_chunk_index_file_valid?(full_path, opts),
         start_unix_ms when is_integer(start_unix_ms) <- integer_value(record, "startUnixMs"),
         end_unix_ms when is_integer(end_unix_ms) <- integer_value(record, "endUnixMs"),
         true <- timelapse_chunk_in_range?(start_unix_ms, end_unix_ms, start_ms, end_ms),
         frame_count when is_integer(frame_count) and frame_count > 0 <-
           integer_value(record, "frameCount"),
         init <- byterange_value(record, "initByterange"),
         media <- byterange_value(record, "segmentByterange"),
         true <- is_map(init) and is_map(media) do
      [
        %{
          volume_id: volume.id,
          relative: relative,
          full_path: full_path,
          frame_count: frame_count,
          start_unix_ms: start_unix_ms,
          last_slot_unix_ms:
            integer_value(record, "lastSlotUnixMs") || chunk_last_slot_from_relative(relative),
          end_unix_ms: end_unix_ms,
          duration: numeric_value(record, "duration"),
          init_byterange: init,
          segment_byterange: media,
          init_signature: Map.get(record, "initSignature"),
          encoding_mode: Map.get(record, "encodingMode") || @legacy_chunk_encoding_mode,
          encoding_version: integer_value(record, "encodingVersion") || 0,
          encoding_codec: Map.get(record, "encodingCodec"),
          encoding_keyframe_policy: Map.get(record, "encodingKeyframePolicy"),
          encoding_max_width: integer_value(record, "encodingMaxWidth"),
          encoding_bit_rate: integer_value(record, "encodingBitRate"),
          encoding_crf: integer_value(record, "encodingCrf")
        }
      ]
    else
      _other ->
        # If an indexed record is incomplete, fall back to scanning the chunk file in the hour.
        filename =
          Map.get(record, "filename") ||
            (Map.get(record, "relative") && Path.basename(record["relative"]))

        if Keyword.get(opts, :scan_unindexed, true) and is_binary(filename) do
          timelapse_chunk_record_from_file(
            config,
            camera,
            volume,
            hour_path,
            relative_prefix,
            filename,
            start_ms,
            end_ms
          )
        else
          []
        end
    end
  end

  defp timelapse_chunk_index_file_valid?(full_path, opts) when is_binary(full_path) do
    if Keyword.get(opts, :validate_index_files, true) do
      File.regular?(full_path)
    else
      true
    end
  end

  defp timelapse_chunk_index_file_valid?(_full_path, _opts), do: false

  defp timelapse_chunk_record_from_file(
         config,
         camera,
         volume,
         hour_path,
         relative_prefix,
         filename,
         start_ms,
         end_ms
       ) do
    case Regex.run(@chunk_filename_regex, filename, capture: :all_but_first) do
      [start_string, last_slot_string, count_string] ->
        with {start_unix_ms, ""} <- Integer.parse(start_string),
             {last_slot_unix_ms, ""} <- Integer.parse(last_slot_string),
             {frame_count, ""} <- Integer.parse(count_string),
             true <- frame_count > 0,
             end_unix_ms <- last_slot_unix_ms + timelapse_slot_duration_ms(config, camera),
             true <- timelapse_chunk_in_range?(start_unix_ms, end_unix_ms, start_ms, end_ms),
             full_path <- Path.join(hour_path, filename),
             true <- File.regular?(full_path),
             {:ok, info} <- MP4SegmentInfo.for_file(full_path),
             %{init: init, media: media} <- info do
          [
            %{
              volume_id: volume.id,
              relative: Path.join(relative_prefix, filename),
              full_path: full_path,
              frame_count: frame_count,
              start_unix_ms: start_unix_ms,
              last_slot_unix_ms: last_slot_unix_ms,
              end_unix_ms: end_unix_ms,
              duration: frame_count * frame_duration(camera),
              init_byterange: init,
              segment_byterange: media,
              init_signature: Map.get(info, :init_signature),
              encoding_mode: @legacy_chunk_encoding_mode,
              encoding_version: 0
            }
          ]
        else
          _other -> []
        end

      _other ->
        []
    end
  end

  defp timelapse_chunk_in_range?(_start_unix_ms, _end_unix_ms, nil, nil), do: true

  defp timelapse_chunk_in_range?(start_unix_ms, end_unix_ms, start_ms, end_ms)
       when is_integer(start_unix_ms) and is_integer(end_unix_ms) and is_integer(start_ms) and
              is_integer(end_ms) do
    end_unix_ms > start_ms and start_unix_ms < end_ms
  end

  defp timelapse_chunk_in_range?(_start_unix_ms, _end_unix_ms, _start_ms, _end_ms), do: false

  defp dedupe_timelapse_chunk_records(records) do
    records
    |> Enum.group_by(&Map.get(&1, :volume_id))
    |> Enum.flat_map(fn {_volume_id, volume_records} ->
      volume_records
      |> Enum.sort_by(
        &{
          Map.get(&1, :start_unix_ms) || 0,
          Map.get(&1, :end_unix_ms) || 0,
          Map.get(&1, :relative) || ""
        }
      )
      |> Enum.reduce([], &insert_timelapse_chunk_record/2)
    end)
    |> Enum.sort_by(fn record ->
      {
        Map.get(record, :start_unix_ms) || 0,
        Map.get(record, :volume_id) || "",
        Map.get(record, :relative) || ""
      }
    end)
  end

  defp insert_timelapse_chunk_record(record, records) do
    {overlapping, kept} =
      Enum.split_with(records, &timelapse_chunk_records_overlap?(&1, record))

    case overlapping do
      [] ->
        [record | records]

      overlapping ->
        chosen =
          Enum.reduce(overlapping, record, fn existing, best ->
            better_timelapse_chunk_record(existing, best)
          end)

        [chosen | kept]
    end
  end

  defp timelapse_chunk_records_overlap?(left, right) do
    with true <- Map.get(left, :volume_id) == Map.get(right, :volume_id),
         left_start when is_integer(left_start) <- Map.get(left, :start_unix_ms),
         left_end when is_integer(left_end) <- Map.get(left, :end_unix_ms),
         right_start when is_integer(right_start) <- Map.get(right, :start_unix_ms),
         right_end when is_integer(right_end) <- Map.get(right, :end_unix_ms) do
      left_start < right_end and right_start < left_end
    else
      _other -> false
    end
  end

  defp better_timelapse_chunk_record(left, right) do
    if timelapse_chunk_record_score(left) >= timelapse_chunk_record_score(right) do
      left
    else
      right
    end
  end

  defp timelapse_chunk_record_score(record) do
    encoding_score =
      if Map.get(record, :encoding_mode) == @chunk_encoding_mode and
           Map.get(record, :encoding_version) == @chunk_encoding_version do
        1
      else
        0
      end

    duration_ms =
      with start_unix_ms when is_integer(start_unix_ms) <- Map.get(record, :start_unix_ms),
           end_unix_ms when is_integer(end_unix_ms) <- Map.get(record, :end_unix_ms),
           true <- end_unix_ms > start_unix_ms do
        end_unix_ms - start_unix_ms
      else
        _other -> 0
      end

    duration =
      case Map.get(record, :duration) do
        value when is_number(value) -> value
        _other -> 0
      end

    {
      encoding_score,
      duration_ms,
      Map.get(record, :frame_count) || 0,
      duration,
      Map.get(record, :relative) || ""
    }
  end

  defp timelapse_chunk_index_record_overlaps?(record, chunk) do
    with volume_id <- Map.get(record, "volumeId") || chunk.volume_id,
         true <- volume_id == chunk.volume_id,
         start_unix_ms when is_integer(start_unix_ms) <- integer_value(record, "startUnixMs"),
         end_unix_ms when is_integer(end_unix_ms) <- integer_value(record, "endUnixMs") do
      start_unix_ms < chunk.end_unix_ms and chunk.start_unix_ms < end_unix_ms
    else
      _other -> false
    end
  end

  defp stale_timelapse_chunk_index_record?(record, chunk) do
    Map.get(record, "relative") == chunk.relative or
      timelapse_chunk_index_record_overlaps?(record, chunk)
  end

  defp timelapse_chunk_index_record_key(record) do
    {
      Map.get(record, "volumeId") || "",
      integer_value(record, "startUnixMs") || 0,
      integer_value(record, "endUnixMs") || 0,
      Map.get(record, "relative") || ""
    }
  end

  defp dedupe_timelapse_chunk_index_records(records) do
    records
    |> Enum.reduce(%{}, fn record, acc ->
      Map.put(acc, timelapse_chunk_index_record_key(record), record)
    end)
    |> Map.values()
  end

  defp reject_timelapse_entries_covered_by_chunks(entries, chunk_records) do
    Enum.reject(entries, &slot_covered_by_chunk_records?(&1.slot_unix_ms, chunk_records))
  end

  defp slot_covered_by_chunk_records?(slot_ms, chunk_records) when is_integer(slot_ms) do
    Enum.any?(chunk_records, fn record ->
      slot_ms >= record.start_unix_ms and slot_ms < record.end_unix_ms
    end)
  end

  defp slot_covered_by_chunk_records?(_slot_ms, _chunk_records), do: false

  defp timelapse_entry_chunks(entries, _config, _camera) when entries == [], do: []

  defp timelapse_entry_chunks(entries, %Config{} = config, %Camera{} = camera) do
    max_count = timelapse_chunk_frame_count(config, camera)
    slot_ms = timelapse_slot_duration_ms(config, camera)

    entries
    |> Enum.reduce([], fn entry, chunks ->
      case chunks do
        [] ->
          [[entry]]

        [current | rest] ->
          previous = List.last(current)

          if length(current) < max_count and contiguous_timelapse_slots?(previous, entry, slot_ms) do
            [current ++ [entry] | rest]
          else
            [[entry], current | rest]
          end
      end
    end)
    |> Enum.reverse()
  end

  defp contiguous_timelapse_slots?(previous, entry, slot_ms)
       when is_map(previous) and is_map(entry) and is_integer(slot_ms) and slot_ms > 0 do
    entry.slot_unix_ms == previous.slot_unix_ms + slot_ms
  end

  defp contiguous_timelapse_slots?(_previous, _entry, _slot_ms), do: false

  defp closed_timelapse_entry_chunk?(entries, all_entry_chunks, chunk_records, config, camera)
       when is_list(entries) do
    max_count = timelapse_chunk_frame_count(config, camera)

    cond do
      length(entries) >= max_count ->
        true

      entries == [] ->
        false

      true ->
        # Partial timelapse runs are only packed once later timelapse content exists.
        # That later content proves this run ended because of an archive/timelapse gap,
        # not because we are looking at the live tail that may still receive frames.
        last = List.last(entries)
        chunk_end_ms = last.slot_unix_ms + timelapse_slot_duration_ms(config, camera)

        later_timelapse_content_exists?(all_entry_chunks, chunk_records, chunk_end_ms)
    end
  end

  defp closed_timelapse_entry_chunk?(
         _entries,
         _all_entry_chunks,
         _chunk_records,
         _config,
         _camera
       ),
       do: false

  defp later_timelapse_content_exists?(entry_chunks, chunk_records, chunk_end_ms) do
    Enum.any?(entry_chunks, fn
      [%{slot_unix_ms: first_slot_ms} | _rest] when is_integer(first_slot_ms) ->
        first_slot_ms >= chunk_end_ms

      _other ->
        false
    end) or
      Enum.any?(chunk_records, fn record ->
        start_ms = Map.get(record, :start_unix_ms)
        is_integer(start_ms) and start_ms >= chunk_end_ms
      end)
  end

  defp playlist_entries_for_chunk(config, camera, entries, opts) when is_list(entries) do
    max_count = timelapse_chunk_frame_count(config, camera)
    closed? = Keyword.get(opts, :closed?, false)

    cond do
      max_count <= 1 ->
        raw_playlist_entries(config, camera, entries)

      length(entries) == max_count or closed? ->
        case playlist_chunk_entry(config, camera, entries) do
          nil -> []
          entry -> [entry]
        end

      true ->
        []
    end
  end

  defp raw_playlist_entries(config, camera, entries) do
    entries
    |> Enum.map(&playlist_entry(config, camera, &1))
    |> Enum.reject(&is_nil/1)
  end

  defp playlist_chunk_entry(config, %Camera{} = camera, entries) do
    pack_mode = timelapse_playlist_chunk_pack_mode()

    with {:ok, chunk} <-
           ensure_timelapse_chunk(config, camera, entries, pack?: pack_mode == :sync),
         %Config.Storage.Volume{} = volume <- ArchiveStorage.volume(config, chunk.volume_id),
         {:ok, info} <- MP4SegmentInfo.for_file(chunk.full_path),
         %{init: init, media: media} <- info do
      segment_uri = ArchiveStorage.volume_timelapse_url(volume, camera.name, chunk.relative)

      %{
        segment_uri: segment_uri,
        init_uri: segment_uri,
        init_byterange: init,
        segment_byterange: media,
        duration: chunk.frame_count * frame_duration(camera),
        duration_exact: true,
        discontinuity: true,
        sort_unix_ms: chunk.start_unix_ms,
        init_discontinuity_key:
          "timelapse-chunk:#{chunk.start_unix_ms}:#{chunk.end_unix_ms}:#{Map.get(info, :init_signature, chunk.relative)}",
        program_date_time: program_date_time(chunk.start_unix_ms)
      }
    else
      {:error, :chunk_not_ready} ->
        schedule_timelapse_chunk_pack(config, camera, entries)
        nil

      _other ->
        nil
    end
  end

  defp ensure_timelapse_chunk(_config, _camera, entries)
       when not is_list(entries) or entries == [],
       do: {:error, :empty_chunk}

  defp ensure_timelapse_chunk(%Config{} = config, %Camera{} = camera, entries, opts \\ []) do
    first = hd(entries)
    last = List.last(entries)
    pack? = Keyword.get(opts, :pack?, true)

    with %Config.Storage.Volume{} = volume <- ArchiveStorage.volume(config, first.volume_id),
         {:ok, relative} <- timelapse_chunk_relative(first, last, length(entries)),
         full_path when is_binary(full_path) <-
           ArchiveStorage.timelapse_path(volume, camera.name, relative) do
      chunk = %{
        volume_id: volume.id,
        relative: relative,
        full_path: full_path,
        frame_count: length(entries),
        start_unix_ms: first.slot_unix_ms,
        last_slot_unix_ms: last.slot_unix_ms,
        end_unix_ms: last.slot_unix_ms + timelapse_slot_duration_ms(config, camera)
      }

      # Existing packet-copy chunks are playable but inefficient. Rebuild them only while
      # the raw source frames still exist; after successful packing those raw files are
      # deleted, so legacy chunks must remain usable instead of being discarded.
      cond do
        not File.regular?(full_path) and pack? ->
          build_timelapse_chunk(config, camera, entries, full_path, chunk)

        not File.regular?(full_path) ->
          {:error, :chunk_not_ready}

        not pack? ->
          {:ok, chunk}

        current_timelapse_chunk?(chunk) ->
          ensure_timelapse_chunk_index_and_sources(config, camera, entries, chunk)
          {:ok, chunk}

        timelapse_chunk_sources_available?(entries) ->
          build_timelapse_chunk(config, camera, entries, full_path, chunk,
            replace_existing?: true
          )

        true ->
          legacy_chunk = Map.put(chunk, :encoding, legacy_timelapse_chunk_encoding())
          ensure_timelapse_chunk_index_and_sources(config, camera, entries, legacy_chunk)
          {:ok, chunk}
      end
    else
      _other -> {:error, :invalid_chunk}
    end
  end

  defp schedule_timelapse_chunk_pack(%Config{} = config, %Camera{} = camera, entries)
       when is_list(entries) do
    with {:ok, key} <- timelapse_chunk_claim_key(camera, entries),
         true <- claim_timelapse_chunk(key) do
      TimelapseMetrics.record_chunk_pack_queued()

      fun = fn ->
        try do
          _ = ensure_timelapse_chunk(config, camera, entries, pack?: true)
        after
          release_timelapse_chunk(key)
        end
      end

      # Timelapse playlist is a media request path. Packing a closed partial run
      # can take seconds, so the request only schedules background work and keeps
      # returning already indexed chunks until the packer finishes.
      case Process.whereis(SesameDvr.PreviewTaskSupervisor) do
        nil -> Task.start(fun)
        _pid -> Task.Supervisor.start_child(SesameDvr.PreviewTaskSupervisor, fun)
      end

      :ok
    else
      _other -> :ok
    end
  end

  defp schedule_timelapse_chunk_pack(_config, _camera, _entries), do: :ok

  defp timelapse_chunk_claim_key(%Camera{} = camera, entries) when is_list(entries) do
    with first when is_map(first) <- List.first(entries),
         last when is_map(last) <- List.last(entries),
         {:ok, relative} <- timelapse_chunk_relative(first, last, length(entries)) do
      {:ok, {camera.name, relative}}
    else
      _other -> {:error, :invalid_chunk_claim}
    end
  end

  defp claim_timelapse_chunk(chunk_key) do
    now_ms = System.monotonic_time(:millisecond)
    expires_at_ms = now_ms + @chunk_claim_ttl_ms

    cond do
      ets_insert_new(@chunk_claim_table, {chunk_key, expires_at_ms}) ->
        true

      expired_timelapse_chunk_claim?(chunk_key, now_ms) ->
        ets_delete(@chunk_claim_table, chunk_key)
        ets_insert_new(@chunk_claim_table, {chunk_key, expires_at_ms})

      true ->
        false
    end
  end

  defp expired_timelapse_chunk_claim?(chunk_key, now_ms) do
    case ets_lookup(@chunk_claim_table, chunk_key) do
      [{^chunk_key, expires_at_ms}] when is_integer(expires_at_ms) -> expires_at_ms <= now_ms
      _other -> true
    end
  end

  defp release_timelapse_chunk(chunk_key) do
    ets_delete(@chunk_claim_table, chunk_key)
    :ok
  end

  defp timelapse_chunk_relative(first, last, count)
       when is_map(first) and is_map(last) and is_integer(count) and count > 0 do
    with start_ms when is_integer(start_ms) <- Map.get(first, :slot_unix_ms),
         end_ms when is_integer(end_ms) <- Map.get(last, :slot_unix_ms),
         hour_key <- hour_key_from_unix_ms(start_ms) do
      filename = "#{start_ms}_#{end_ms}_#{count}_timelapse_chunk.mp4"
      {:ok, Path.join(["_chunks", @chunk_version, hour_key, filename])}
    else
      _other -> {:error, :invalid_chunk}
    end
  end

  defp build_timelapse_chunk(
         %Config{} = config,
         %Camera{} = camera,
         entries,
         full_path,
         chunk,
         opts \\ []
       ) do
    started_ms = TimelapseMetrics.record_chunk_pack_start()

    try do
      result = do_build_timelapse_chunk(config, camera, entries, full_path, chunk, opts)
      TimelapseMetrics.record_chunk_pack_result(started_ms, result)
      result
    rescue
      error ->
        TimelapseMetrics.record_chunk_pack_error(started_ms)
        reraise error, __STACKTRACE__
    end
  end

  defp do_build_timelapse_chunk(config, camera, entries, full_path, chunk, opts) do
    input_paths = Enum.map(entries, & &1.full_path)

    if Enum.all?(input_paths, &File.regular?/1) and
         ensure_timelapse_dir(Path.dirname(full_path)) == :ok do
      tmp_path = "#{full_path}.#{System.unique_integer([:positive])}.tmp"

      case export_timelapse_chunk(input_paths, tmp_path, frame_duration(camera)) do
        :ok ->
          replace_existing? = Keyword.get(opts, :replace_existing?, false)

          cond do
            File.exists?(full_path) and not replace_existing? ->
              _ = RawFileIO.rm(tmp_path, timelapse_io_opts(tmp_path))
              ensure_timelapse_chunk_index_and_sources(config, camera, entries, chunk)
              {:ok, chunk}

            true ->
              if File.exists?(full_path),
                do: :ok = RawFileIO.rm(full_path, timelapse_io_opts(full_path))

              :ok = RawFileIO.rename(tmp_path, full_path, timelapse_io_opts(full_path))
              DiskFlowMetrics.record_timelapse_file_written(full_path)
              ensure_timelapse_chunk_index_and_sources(config, camera, entries, chunk)
              {:ok, chunk}
          end

        {:error, reason} ->
          _ = RawFileIO.rm(tmp_path, timelapse_io_opts(tmp_path))
          Logger.debug("timelapse chunk export failed for #{camera.name}: #{inspect(reason)}")
          {:error, reason}
      end
    else
      {:error, :missing_chunk_source}
    end
  end

  defp playlist_chunk_record_entry(config, %Camera{} = camera, record) do
    with %Config.Storage.Volume{} = volume <- ArchiveStorage.volume(config, record.volume_id) do
      segment_uri = ArchiveStorage.volume_timelapse_url(volume, camera.name, record.relative)

      %{
        segment_uri: segment_uri,
        init_uri: segment_uri,
        init_byterange: record.init_byterange,
        segment_byterange: record.segment_byterange,
        duration: record.duration || record.frame_count * frame_duration(camera),
        duration_exact: true,
        discontinuity: true,
        sort_unix_ms: record.start_unix_ms,
        init_discontinuity_key:
          "timelapse-chunk:#{record.start_unix_ms}:#{record.end_unix_ms}:#{record.init_signature || record.relative}",
        program_date_time: program_date_time(record.start_unix_ms)
      }
    else
      _other -> nil
    end
  end

  defp ensure_timelapse_chunk_index_and_sources(
         %Config{} = config,
         %Camera{} = camera,
         entries,
         chunk
       ) do
    with {:ok, info} <- MP4SegmentInfo.for_file(chunk.full_path) do
      write_timelapse_chunk_index(config, camera, chunk, info)
      deleted_entries = delete_timelapse_chunk_sources(entries)
      delete_timelapse_chunk_source_indexes(config, camera, deleted_entries)
    else
      _other -> :ok
    end
  end

  defp write_timelapse_chunk_index(%Config{} = config, %Camera{} = camera, chunk, info) do
    hour_path = Path.dirname(chunk.full_path)
    record = timelapse_chunk_index_record(config, camera, chunk, info)

    records =
      hour_path
      |> read_timelapse_chunk_index()
      |> Enum.reject(&stale_timelapse_chunk_index_record?(&1, chunk))
      |> Kernel.++([record])
      |> dedupe_timelapse_chunk_index_records()
      |> Enum.sort_by(&(integer_value(&1, "startUnixMs") || 0))

    :ok = write_timelapse_chunk_index_file(hour_path, records)
    maybe_update_timelapse_chunk_catalog(config, camera, chunk, record)
    record_timelapse_chunk_added(config, camera, chunk, record)
  rescue
    error ->
      Logger.debug(
        "timelapse chunk index write failed for #{camera.name}: #{Exception.message(error)}"
      )

      :ok
  end

  defp maybe_update_timelapse_chunk_catalog(config, camera, chunk, record) do
    with %Config.Storage.Volume{} = volume <- ArchiveStorage.volume(config, chunk.volume_id),
         chunks_base <- timelapse_chunks_base(volume, camera.name) do
      records =
        case read_timelapse_chunk_catalog_index(chunks_base) do
          {:ok, records} -> records
          :error -> []
        end

      records =
        records
        |> Enum.reject(&stale_timelapse_chunk_index_record?(&1, chunk))
        |> Kernel.++([record])
        |> dedupe_timelapse_chunk_index_records()
        |> Enum.sort_by(&(integer_value(&1, "startUnixMs") || 0))

      write_timelapse_chunk_index_file(chunks_base, records, catalog?: true)
    else
      _other -> :ok
    end
  end

  defp maybe_seed_timelapse_chunk_catalog(config, camera, volume, records, opts) do
    if Keyword.get(opts, :seed_catalog, false) and records != [] do
      write_timelapse_chunk_catalog(config, camera, volume, records)
    end

    :ok
  end

  defp write_timelapse_chunk_catalog(config, camera, volume, records) when is_list(records) do
    index_records =
      records
      |> Enum.map(&timelapse_chunk_catalog_record(config, camera, &1))
      |> dedupe_timelapse_chunk_index_records()
      |> Enum.sort_by(&(integer_value(&1, "startUnixMs") || 0))

    write_timelapse_chunk_index_file(timelapse_chunks_base(volume, camera.name), index_records,
      catalog?: true
    )
  end

  defp timelapse_chunk_catalog_record(%Config{} = config, %Camera{} = camera, record)
       when is_map(record) do
    %{
      "version" => @chunk_index_version,
      "volumeId" => record.volume_id,
      "relative" => record.relative,
      "filename" => Path.basename(record.relative),
      "startUnixMs" => record.start_unix_ms,
      "lastSlotUnixMs" => record.last_slot_unix_ms,
      "endUnixMs" => record.end_unix_ms,
      "frameCount" => record.frame_count,
      "duration" => record.duration || record.frame_count * frame_duration(camera),
      "frameDuration" => frame_duration(camera),
      "framesPerHour" => frames_per_hour(config, camera),
      "playbackFps" => playback_fps(camera),
      "segmentDuration" => config.segment_duration,
      "initByterange" => byterange_to_json(record.init_byterange),
      "segmentByterange" => byterange_to_json(record.segment_byterange),
      "initSignature" => Map.get(record, :init_signature),
      "encodingMode" => Map.get(record, :encoding_mode) || @legacy_chunk_encoding_mode,
      "encodingVersion" => Map.get(record, :encoding_version) || 0,
      "encodingCodec" => Map.get(record, :encoding_codec),
      "encodingKeyframePolicy" => Map.get(record, :encoding_keyframe_policy),
      "encodingMaxWidth" => Map.get(record, :encoding_max_width),
      "encodingBitRate" => Map.get(record, :encoding_bit_rate),
      "encodingCrf" => Map.get(record, :encoding_crf)
    }
  end

  defp write_timelapse_chunk_index_file(index_dir, records, opts \\ []) do
    index_path = Path.join(index_dir, @chunk_index_filename)
    tmp_path = "#{index_path}.#{System.unique_integer([:positive])}.tmp"

    records =
      if Keyword.get(opts, :catalog?, false) do
        [timelapse_chunk_catalog_header() | records]
      else
        records
      end

    content = Enum.map_join(records, "", &(Jason.encode!(&1) <> "\n"))

    with :ok <- ensure_timelapse_dir(index_dir) do
      case RawFileIO.write(tmp_path, content, timelapse_io_opts(tmp_path)) do
        :ok ->
          RawFileIO.rename(tmp_path, index_path, timelapse_io_opts(index_path))

        {:error, reason} ->
          _ = RawFileIO.rm(tmp_path, timelapse_io_opts(tmp_path))

          Logger.debug("timelapse chunk index write failed: #{inspect(reason)}")
          :ok
      end
    end
  end

  defp timelapse_chunk_catalog_header do
    %{
      "type" => @chunk_catalog_type,
      "version" => @chunk_catalog_version
    }
  end

  defp timelapse_chunk_index_record(%Config{} = config, %Camera{} = camera, chunk, info) do
    encoding = Map.get(chunk, :encoding) || current_timelapse_chunk_encoding()

    %{
      "version" => @chunk_index_version,
      "volumeId" => chunk.volume_id,
      "relative" => chunk.relative,
      "filename" => Path.basename(chunk.relative),
      "startUnixMs" => chunk.start_unix_ms,
      "lastSlotUnixMs" => chunk.last_slot_unix_ms,
      "endUnixMs" => chunk.end_unix_ms,
      "frameCount" => chunk.frame_count,
      "duration" => chunk.frame_count * frame_duration(camera),
      "frameDuration" => frame_duration(camera),
      "framesPerHour" => frames_per_hour(config, camera),
      "playbackFps" => playback_fps(camera),
      "segmentDuration" => config.segment_duration,
      "initByterange" => byterange_to_json(Map.get(info, :init)),
      "segmentByterange" => byterange_to_json(Map.get(info, :media)),
      "initSignature" => Map.get(info, :init_signature),
      "encodingMode" => encoding.mode,
      "encodingVersion" => encoding.version,
      "encodingCodec" => encoding.codec,
      "encodingKeyframePolicy" => encoding.keyframe_policy,
      "encodingMaxWidth" => encoding.max_width,
      "encodingBitRate" => encoding.bit_rate,
      "encodingCrf" => encoding.crf
    }
  end

  defp current_timelapse_chunk?(chunk) do
    chunk.full_path
    |> Path.dirname()
    |> read_timelapse_chunk_index()
    |> Enum.any?(fn record ->
      (Map.get(record, "relative") == chunk.relative or
         Map.get(record, "filename") == Path.basename(chunk.relative)) and
        Map.get(record, "encodingMode") == @chunk_encoding_mode and
        integer_value(record, "encodingVersion") == @chunk_encoding_version
    end)
  end

  defp timelapse_chunk_sources_available?(entries) do
    Enum.all?(entries, fn
      %{full_path: path} when is_binary(path) -> File.regular?(path)
      _other -> false
    end)
  end

  defp current_timelapse_chunk_encoding do
    %{
      mode: @chunk_encoding_mode,
      version: @chunk_encoding_version,
      codec: @chunk_encoding_codec,
      keyframe_policy: @chunk_encoding_keyframe_policy,
      max_width: @chunk_encoding_max_width,
      bit_rate: @chunk_encoding_bit_rate,
      crf: @chunk_encoding_crf
    }
  end

  defp legacy_timelapse_chunk_encoding do
    %{
      mode: @legacy_chunk_encoding_mode,
      version: 0,
      codec: nil,
      keyframe_policy: nil,
      max_width: nil,
      bit_rate: nil,
      crf: nil
    }
  end

  defp read_timelapse_chunk_index(hour_path) do
    index_path = Path.join(hour_path, @chunk_index_filename)

    case File.read(index_path) do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.flat_map(fn line ->
          case Jason.decode(line) do
            {:ok, %{} = record} -> [record]
            _other -> []
          end
        end)

      {:error, _reason} ->
        []
    end
  end

  defp read_timelapse_chunk_catalog_index(chunks_base) do
    records = read_timelapse_chunk_index(chunks_base)

    if Enum.any?(records, &timelapse_chunk_catalog_header?/1) do
      {:ok, Enum.reject(records, &timelapse_chunk_catalog_header?/1)}
    else
      :error
    end
  end

  defp timelapse_chunk_catalog_header?(%{"type" => @chunk_catalog_type}), do: true
  defp timelapse_chunk_catalog_header?(_record), do: false

  defp prune_timelapse_chunk_index(hour_path, cutoff_ms, stale_chunk_paths, opts \\ []) do
    index_path = Path.join(hour_path, @chunk_index_filename)
    records = read_timelapse_chunk_index(hour_path)
    validate_files? = Keyword.get(opts, :validate_files?, true)

    if records != [] do
      kept =
        Enum.filter(records, fn record ->
          start_ms = integer_value(record, "startUnixMs")

          filename =
            Map.get(record, "filename") ||
              (Map.get(record, "relative") && Path.basename(record["relative"]))

          is_integer(start_ms) and start_ms >= cutoff_ms and is_binary(filename) and
            not MapSet.member?(stale_chunk_paths, Path.join(hour_path, filename)) and
            (not validate_files? or File.regular?(Path.join(hour_path, filename)))
        end)

      cond do
        kept == records ->
          :ok

        kept == [] ->
          _ = RawFileIO.rm(index_path, timelapse_io_opts(index_path))
          :ok

        true ->
          tmp_path = "#{index_path}.#{System.unique_integer([:positive])}.tmp"
          content = Enum.map_join(kept, "", &(Jason.encode!(&1) <> "\n"))

          case RawFileIO.write(tmp_path, content, timelapse_io_opts(tmp_path)) do
            :ok -> RawFileIO.rename(tmp_path, index_path, timelapse_io_opts(index_path))
            {:error, _reason} -> _ = RawFileIO.rm(tmp_path, timelapse_io_opts(tmp_path))
          end
      end
    end
  rescue
    _error -> :ok
  end

  defp prune_timelapse_chunk_catalog_index(camera_base, cutoff_ms, stale_chunk_paths, opts \\ []) do
    chunks_base = Path.join([camera_base, "_chunks", @chunk_version])
    index_path = Path.join(chunks_base, @chunk_index_filename)
    validate_files? = Keyword.get(opts, :validate_files?, true)

    with {:ok, records} <- read_timelapse_chunk_catalog_index(chunks_base) do
      kept =
        Enum.filter(records, fn record ->
          start_ms = integer_value(record, "startUnixMs")
          relative = Map.get(record, "relative")
          full_path = if is_binary(relative), do: Path.join(camera_base, relative), else: nil

          is_integer(start_ms) and start_ms >= cutoff_ms and is_binary(full_path) and
            not MapSet.member?(stale_chunk_paths, full_path) and
            (not validate_files? or File.regular?(full_path))
        end)

      cond do
        kept == records ->
          :ok

        kept == [] ->
          _ = RawFileIO.rm(index_path, timelapse_io_opts(index_path))
          :ok

        true ->
          write_timelapse_chunk_index_file(chunks_base, kept, catalog?: true)
      end
    else
      _other -> :ok
    end
  rescue
    _error -> :ok
  end

  defp delete_timelapse_chunk_sources(entries) do
    Enum.flat_map(entries, fn
      %{full_path: path} = entry when is_binary(path) ->
        bytes =
          case File.stat(path) do
            {:ok, stat} -> Map.get(stat, :size, 0)
            {:error, _reason} -> 0
          end

        case RawFileIO.rm(path, timelapse_io_opts(path)) do
          :ok ->
            mark_timelapse_slot_absent(path)
            if bytes > 0, do: DiskFlowMetrics.record_deleted_bytes(bytes)
            _ = remove_empty_dirs_up(Path.dirname(path), 4)
            [Map.put(entry, :kind, :raw)]

          {:error, :enoent} ->
            mark_timelapse_slot_absent(path)
            [Map.put(entry, :kind, :raw)]

          {:error, _reason} ->
            []
        end

      entry ->
        case Map.get(entry, :full_path) do
          path when is_binary(path) -> [Map.put(entry, :kind, :raw)]
          _missing -> []
        end
    end)
  end

  defp delete_timelapse_chunk_source_indexes(%Config{} = config, %Camera{} = camera, entries)
       when is_list(entries) do
    entries =
      entries
      |> Enum.map(&timelapse_source_delete_entry/1)
      |> Enum.reject(&is_nil/1)

    if entries != [] do
      TimelapseCameraIndex.delete_entries(config, camera.name, entries)
    else
      :ok
    end
  end

  defp timelapse_source_delete_entry(entry) when is_map(entry) do
    slot_ms = Map.get(entry, :slot_unix_ms) || Map.get(entry, :unix_ms)
    relative = Map.get(entry, :relative)
    full_path = Map.get(entry, :full_path)
    volume_id = Map.get(entry, :volume_id)

    with slot_ms when is_integer(slot_ms) <- slot_ms,
         volume_id when is_binary(volume_id) <- volume_id,
         relative when is_binary(relative) <- relative do
      entry
      |> Map.put(:kind, :raw)
      |> Map.put(:volume_id, volume_id)
      |> Map.put(:hour_key, Map.get(entry, :hour_key) || hour_key_from_unix_ms(slot_ms))
      |> Map.put(:relative, relative)
      |> Map.put(:filename, Map.get(entry, :filename) || Path.basename(relative))
      |> Map.put(:slot_unix_ms, slot_ms)
      |> Map.put(:unix_ms, slot_ms)
    else
      _missing ->
        with path when is_binary(path) <- full_path,
             {:ok, slot_ms} <- timelapse_slot_ms(path),
             volume_id when is_binary(volume_id) <- volume_id do
          relative = Map.get(entry, :relative) || Path.basename(path)

          entry
          |> Map.put(:kind, :raw)
          |> Map.put(:volume_id, volume_id)
          |> Map.put(:hour_key, Map.get(entry, :hour_key) || hour_key_from_unix_ms(slot_ms))
          |> Map.put(:relative, relative)
          |> Map.put(:filename, Map.get(entry, :filename) || Path.basename(relative))
          |> Map.put(:slot_unix_ms, slot_ms)
          |> Map.put(:unix_ms, slot_ms)
        else
          _other -> nil
        end
    end
  end

  defp timelapse_source_delete_entry(_entry), do: nil

  defp maybe_pack_completed_timelapse_chunk(
         %Config{} = config,
         %Camera{} = camera,
         timelapse_path
       )
       when is_binary(timelapse_path) do
    max_count = timelapse_chunk_frame_count(config, camera)

    with true <- max_count > 1,
         [slot_string, _source_string] <-
           Regex.run(@filename_regex, Path.basename(timelapse_path), capture: :all_but_first),
         {slot_ms, ""} <- Integer.parse(slot_string),
         slot_duration <- timelapse_slot_duration_ms(config, camera),
         slot_index <- div(slot_ms, slot_duration),
         true <- rem(slot_index + 1, max_count) == 0,
         window_start <- slot_ms - (max_count - 1) * slot_duration,
         window_end <- slot_ms + slot_duration,
         chunk_records <-
           timelapse_chunk_records(config, camera, window_start, window_end,
             prefer_catalog: true,
             seed_catalog: true,
             scan_unindexed: true,
             validate_index_files: false
           ),
         entries <-
           config
           |> timelapse_entries(camera.name, window_start, window_end)
           |> reject_timelapse_entries_covered_by_chunks(chunk_records)
           |> dedupe_timelapse_entries()
           |> Enum.sort_by(& &1.slot_unix_ms),
         true <- length(entries) == max_count,
         [entries] <- timelapse_entry_chunks(entries, config, camera) do
      _ = ensure_timelapse_chunk(config, camera, entries)
      :ok
    else
      _other -> :ok
    end
  end

  defp timelapse_slot_packed?(%Config{} = config, %Camera{} = camera, timelapse_path) do
    with [slot_string, _source_string] <-
           Regex.run(@filename_regex, Path.basename(timelapse_path), capture: :all_but_first),
         {slot_ms, ""} <- Integer.parse(slot_string),
         hour_key <- hour_key_from_unix_ms(slot_ms) do
      Enum.any?(Config.storage_volumes(config), fn volume ->
        volume
        |> timelapse_chunk_hour_path(camera.name, hour_key)
        |> timelapse_chunk_hour_covers_slot?(slot_ms)
      end)
    else
      _other -> false
    end
  end

  defp timelapse_chunk_hour_covers_slot?(hour_path, slot_ms) do
    indexed? =
      hour_path
      |> read_timelapse_chunk_index()
      |> Enum.any?(fn record ->
        start_ms = integer_value(record, "startUnixMs")
        end_ms = integer_value(record, "endUnixMs")
        is_integer(start_ms) and is_integer(end_ms) and slot_ms >= start_ms and slot_ms < end_ms
      end)

    indexed? or
      hour_path
      |> list_files()
      |> Enum.any?(fn filename ->
        case Regex.run(@chunk_filename_regex, filename, capture: :all_but_first) do
          [start_string, last_slot_string, _count_string] ->
            with {start_ms, ""} <- Integer.parse(start_string),
                 {last_slot_ms, ""} <- Integer.parse(last_slot_string) do
              slot_ms >= start_ms and slot_ms <= last_slot_ms
            else
              _other -> false
            end

          _other ->
            false
        end
      end)
  end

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

  defp index_record_relative(relative_prefix, record) do
    cond do
      is_binary(Map.get(record, "filename")) ->
        Path.join(relative_prefix, Map.get(record, "filename"))

      is_binary(Map.get(record, "relative")) ->
        Map.get(record, "relative")

      true ->
        nil
    end
  end

  defp chunk_last_slot_from_relative(relative) when is_binary(relative) do
    case Regex.run(@chunk_filename_regex, Path.basename(relative), capture: :all_but_first) do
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

  defp byterange_to_json(%{offset: offset, length: length})
       when is_integer(offset) and is_integer(length) do
    %{"offset" => offset, "length" => length}
  end

  defp byterange_to_json(_range), do: nil

  defp byterange_value(record, key) do
    case Map.get(record, key) do
      %{"offset" => offset, "length" => length}
      when is_integer(offset) and is_integer(length) ->
        %{offset: offset, length: length}

      %{offset: offset, length: length} when is_integer(offset) and is_integer(length) ->
        %{offset: offset, length: length}

      _other ->
        nil
    end
  end

  defp integer_value(record, key) when is_map(record) do
    case Map.get(record, key) do
      value when is_integer(value) -> value
      value when is_binary(value) -> parse_integer(value)
      _other -> nil
    end
  end

  defp numeric_value(record, key) when is_map(record) do
    case Map.get(record, key) do
      value when is_integer(value) or is_float(value) -> value
      value when is_binary(value) -> parse_float(value)
      _other -> nil
    end
  end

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

  defp timelapse_chunk_frame_count(%Config{} = config, %Camera{} = camera) do
    segment_duration =
      case config.segment_duration do
        duration when is_number(duration) and duration > 0 -> duration
        _other -> default_segment_duration()
      end

    max(1, round(segment_duration * playback_fps(camera)))
  end

  defp default_segment_duration do
    struct(Config).segment_duration
  end

  defp timelapse_slot_duration_ms(%Config{} = config, %Camera{} = camera) do
    max(div(@hour_ms, frames_per_hour(config, camera)), 1)
  end

  defp timelapse_entry_in_range?(_slot_ms, nil, nil), do: true

  defp timelapse_entry_in_range?(slot_ms, start_ms, end_ms)
       when is_integer(slot_ms) and is_integer(start_ms) and is_integer(end_ms) do
    slot_ms >= start_ms and slot_ms < end_ms
  end

  defp timelapse_entry_in_range?(_slot_ms, _start_ms, _end_ms), do: false

  defp cleanup_camera(
         %Config{} = config,
         %Camera{} = camera,
         now_ms,
         retention_days_limit,
         report,
         opts
       ) do
    retention_days = effective_timelapse_retention_days(camera, retention_days_limit)

    cond do
      not enabled?(camera) ->
        increment(report, :retention_skipped_cameras, 1)

      is_nil(retention_days) ->
        increment(report, :retention_skipped_cameras, 1)

      true ->
        cutoff_ms = now_ms - trunc(retention_days * @day_ms)

        config
        |> Config.storage_volumes()
        |> Enum.reduce(increment(report, :cameras, 1), fn volume, acc ->
          if bounded_timelapse_cleanup?(opts) do
            cleanup_volume_camera(
              config,
              volume,
              camera.name,
              cutoff_ms,
              [],
              MapSet.new(),
              acc,
              opts
            )
          else
            all_chunk_records = timelapse_chunk_records_for_volume(config, camera, volume)
            kept_chunk_records = dedupe_timelapse_chunk_records(all_chunk_records)

            stale_chunk_paths =
              all_chunk_records
              |> timelapse_chunk_path_set()
              |> MapSet.difference(timelapse_chunk_path_set(kept_chunk_records))

            cleanup_volume_camera(
              config,
              volume,
              camera.name,
              cutoff_ms,
              kept_chunk_records,
              stale_chunk_paths,
              acc,
              opts
            )
          end
        end)
    end
  end

  defp cleanup_volume_camera(
         config,
         volume,
         camera_name,
         cutoff_ms,
         chunk_records,
         stale_chunk_paths,
         report,
         opts
       ) do
    base = ArchiveStorage.timelapse_camera_path(volume, camera_name)

    case cleanup_volume_camera_indexed(config, volume, camera_name, cutoff_ms, report, opts) do
      {:ok, indexed_report} ->
        indexed_report

      :error ->
        cond do
          not File.dir?(base) ->
            report

          bounded_timelapse_cleanup?(opts) ->
            cleanup_volume_camera_bounded(base, cutoff_ms, report, opts)

          true ->
            report =
              base
              |> list_hour_paths()
              |> Enum.reduce(report, fn hour_path, acc ->
                cleanup_timelapse_hour(hour_path, cutoff_ms, chunk_records, acc)
              end)

            cleanup_timelapse_chunks(base, cutoff_ms, stale_chunk_paths, report)
        end
    end
  end

  defp cleanup_volume_camera_indexed(config, volume, camera_name, cutoff_ms, report, opts) do
    if bounded_timelapse_cleanup?(opts) do
      cleanup_volume_camera_indexed_bounded(
        config,
        volume,
        camera_name,
        cutoff_ms,
        report,
        opts
      )
    else
      cleanup_volume_camera_indexed_full(
        config,
        volume,
        camera_name,
        cutoff_ms,
        report,
        opts
      )
    end
  end

  defp cleanup_volume_camera_indexed_full(config, volume, camera_name, cutoff_ms, report, opts) do
    with {:ok, %{entries: indexed_entries, scan_complete: true}} <-
           TimelapseCameraIndex.indexed_entries_for_volume_with_meta(
             volume,
             camera_name,
             nil,
             nil,
             opts
           ) do
      max_hours = Keyword.get(opts, :max_hours_per_volume)

      expired_hour_summaries =
        case TimelapseCameraIndex.expired_hour_summaries_for_volume(
               volume,
               camera_name,
               cutoff_ms,
               opts
             ) do
          {:ok, summaries} ->
            summaries
            |> Enum.sort_by(&{&1.hour_key, Atom.to_string(Map.get(&1, :kind, :raw))})
            |> Enum.take(positive_integer(max_hours, length(summaries)))

          :error ->
            []
        end

      deleted_summary_keys =
        expired_hour_summaries
        |> Enum.map(&{Map.get(&1, :hour_key), Map.get(&1, :kind)})
        |> MapSet.new()

      deleted_dir_entries =
        Enum.filter(indexed_entries, fn entry ->
          MapSet.member?(deleted_summary_keys, {Map.get(entry, :hour_key), Map.get(entry, :kind)})
        end)

      report =
        Enum.reduce(expired_hour_summaries, report, fn summary, acc ->
          summary
          |> Map.get(:hour_dir)
          |> case do
            hour_dir when is_binary(hour_dir) ->
              delete_timelapse_dir(Path.join(volume.root, hour_dir), acc, opts)

            _missing ->
              acc
          end
        end)

      if deleted_summary_keys != MapSet.new() do
        if deleted_dir_entries != [] do
          _ = TimelapseCameraIndex.delete_entries(config, camera_name, deleted_dir_entries)
        end
      end

      deleted_entry_keys =
        deleted_dir_entries
        |> Enum.map(&timelapse_index_entry_key/1)
        |> Enum.reject(&is_nil/1)
        |> MapSet.new()

      indexed_entries =
        Enum.reject(indexed_entries, fn entry ->
          MapSet.member?(deleted_entry_keys, timelapse_index_entry_key(entry))
        end)

      chunk_records = Enum.filter(indexed_entries, &(Map.get(&1, :kind) == :chunk))

      expired_entries =
        Enum.filter(indexed_entries, fn
          %{kind: :raw} = entry ->
            timelapse_index_entry_expired?(entry, cutoff_ms) or
              slot_covered_by_chunk_records?(Map.get(entry, :slot_unix_ms), chunk_records)

          entry ->
            timelapse_index_entry_expired?(entry, cutoff_ms)
        end)

      report =
        Enum.reduce(expired_entries, report, fn entry, acc ->
          entry
          |> Map.get(:full_path)
          |> case do
            path when is_binary(path) -> delete_timelapse_file(path, acc, opts)
            _missing -> acc
          end
        end)

      if expired_entries != [] do
        _ = TimelapseCameraIndex.delete_entries(config, camera_name, expired_entries)
      end

      {:ok, report}
    else
      _missing_index -> :error
    end
  end

  defp cleanup_volume_camera_indexed_bounded(
         _config,
         volume,
         camera_name,
         cutoff_ms,
         report,
         opts
       ) do
    max_hours = Keyword.get(opts, :max_hours_per_volume)

    with {:ok, %{summaries: expired_hour_summaries, scan_complete: true}} <-
           TimelapseCameraIndex.expired_hour_summaries_for_volume_with_meta(
             volume,
             camera_name,
             cutoff_ms,
             opts
           ) do
      expired_hour_summaries =
        expired_hour_summaries
        |> Enum.sort_by(&{&1.hour_key, Atom.to_string(Map.get(&1, :kind, :raw))})
        |> Enum.take(positive_integer(max_hours, length(expired_hour_summaries)))

      report =
        Enum.reduce(expired_hour_summaries, report, fn summary, acc ->
          summary
          |> Map.get(:hour_dir)
          |> case do
            hour_dir when is_binary(hour_dir) ->
              delete_timelapse_dir(Path.join(volume.root, hour_dir), acc, opts)

            _missing ->
              acc
          end
        end)

      if expired_hour_summaries != [] do
        _ =
          TimelapseCameraIndex.delete_hour_summaries(
            volume,
            camera_name,
            expired_hour_summaries,
            opts
          )
      end

      {:ok, report}
    else
      _missing_index -> :error
    end
  end

  defp timelapse_index_entry_expired?(entry, cutoff_ms) do
    start_ms =
      Map.get(entry, :start_unix_ms) || Map.get(entry, :slot_unix_ms) || Map.get(entry, :unix_ms)

    is_integer(start_ms) and start_ms < cutoff_ms
  end

  defp timelapse_index_entry_key(entry) when is_map(entry) do
    cond do
      is_binary(Map.get(entry, :relative)) ->
        {Map.get(entry, :kind), :relative, Map.get(entry, :relative)}

      is_binary(Map.get(entry, :filename)) ->
        {Map.get(entry, :kind), :filename, Map.get(entry, :filename)}

      true ->
        nil
    end
  end

  defp timelapse_index_entry_key(_entry), do: nil

  defp bounded_timelapse_cleanup?(opts) do
    Keyword.get(opts, :delete_mode) == :async or
      match?(limit when is_integer(limit) and limit > 0, Keyword.get(opts, :max_hours_per_volume))
  end

  defp cleanup_volume_camera_bounded(base, cutoff_ms, report, opts) do
    max_hours = Keyword.get(opts, :max_hours_per_volume)

    # Production retention ticks must not rebuild the whole timelapse chunk
    # catalog for every camera. In bounded mode we only touch oldest expired
    # hour directories and queue physical deletes outside the scheduler task.
    report =
      base
      |> list_hour_paths()
      |> Enum.sort()
      |> cleanup_timelapse_hour_paths_bounded(cutoff_ms, max_hours, report, opts, :raw)

    chunks_base = Path.join([base, "_chunks", @chunk_version])

    if File.dir?(chunks_base) do
      report =
        chunks_base
        |> list_hour_paths()
        |> Enum.sort()
        |> cleanup_timelapse_hour_paths_bounded(cutoff_ms, max_hours, report, opts, :chunk)

      prune_timelapse_chunk_catalog_index(base, cutoff_ms, MapSet.new(), validate_files?: false)
      report
    else
      report
    end
  end

  defp cleanup_timelapse_hour_paths_bounded(
         hour_paths,
         cutoff_ms,
         max_hours,
         report,
         opts,
         type
       ) do
    limit = positive_integer(max_hours, length(hour_paths))

    {_left, report} =
      Enum.reduce_while(hour_paths, {limit, report}, fn hour_path, {left, acc} ->
        cond do
          left <= 0 ->
            {:halt, {left, acc}}

          not timelapse_hour_before_cutoff?(hour_path, cutoff_ms) ->
            {:halt, {left, acc}}

          true ->
            {:cont,
             {left - 1, cleanup_timelapse_hour_bounded(hour_path, cutoff_ms, acc, opts, type)}}
        end
      end)

    report
  end

  defp cleanup_timelapse_hour_bounded(hour_path, cutoff_ms, report, opts, :raw) do
    if timelapse_hour_fully_expired?(hour_path, cutoff_ms) do
      delete_timelapse_dir(hour_path, report, opts)
    else
      cleanup_timelapse_partial_raw_hour(hour_path, cutoff_ms, report, opts)
    end
  end

  defp cleanup_timelapse_hour_bounded(hour_path, cutoff_ms, report, opts, :chunk) do
    if timelapse_hour_fully_expired?(hour_path, cutoff_ms) do
      delete_timelapse_dir(hour_path, report, opts)
    else
      report =
        hour_path
        |> list_files()
        |> Enum.reduce(report, fn filename, acc ->
          cleanup_timelapse_chunk_file(hour_path, filename, cutoff_ms, MapSet.new(), acc, opts)
        end)

      prune_timelapse_chunk_index(hour_path, cutoff_ms, MapSet.new(), validate_files?: false)
      report
    end
  end

  defp cleanup_timelapse_partial_raw_hour(hour_path, cutoff_ms, report, opts) do
    hour_path
    |> list_files()
    |> Enum.reduce(report, fn filename, acc ->
      case Regex.run(@filename_regex, filename, capture: :all_but_first) do
        [slot_string, _source_string] ->
          with {slot_ms, ""} <- Integer.parse(slot_string),
               true <- slot_ms < cutoff_ms,
               full_path <- Path.join(hour_path, filename) do
            delete_timelapse_file(full_path, acc, opts)
          else
            _other -> acc
          end

        _other ->
          acc
      end
    end)
  end

  defp cleanup_timelapse_hour(hour_path, cutoff_ms, chunk_records, report) do
    report =
      hour_path
      |> list_files()
      |> Enum.reduce(report, fn filename, acc ->
        cleanup_timelapse_file(hour_path, filename, cutoff_ms, chunk_records, acc)
      end)

    _ = remove_empty_dirs_up(hour_path, 4)
    report
  end

  defp cleanup_timelapse_file(hour_path, filename, cutoff_ms, chunk_records, report) do
    case Regex.run(@filename_regex, filename, capture: :all_but_first) do
      [slot_string, _source_string] ->
        with {slot_ms, ""} <- Integer.parse(slot_string),
             true <- slot_ms < cutoff_ms or slot_covered_by_chunk_records?(slot_ms, chunk_records),
             full_path <- Path.join(hour_path, filename),
             {:ok, stat} <- File.stat(full_path),
             :ok <- RawFileIO.rm(full_path, timelapse_io_opts(full_path)) do
          mark_timelapse_slot_absent(full_path)

          report
          |> increment(:deleted_files, 1)
          |> increment(:deleted_bytes, Map.get(stat, :size, 0))
        else
          _other -> report
        end

      _other ->
        report
    end
  end

  defp cleanup_timelapse_chunks(base, cutoff_ms, stale_chunk_paths, report) do
    chunks_base = Path.join([base, "_chunks", @chunk_version])

    if File.dir?(chunks_base) do
      report =
        chunks_base
        |> list_hour_paths()
        |> Enum.reduce(report, fn hour_path, acc ->
          cleanup_timelapse_chunk_hour(hour_path, cutoff_ms, stale_chunk_paths, acc)
        end)

      prune_timelapse_chunk_catalog_index(base, cutoff_ms, stale_chunk_paths)
      report
    else
      report
    end
  end

  defp cleanup_timelapse_chunk_hour(hour_path, cutoff_ms, stale_chunk_paths, report) do
    report =
      hour_path
      |> list_files()
      |> Enum.reduce(report, fn filename, acc ->
        cleanup_timelapse_chunk_file(hour_path, filename, cutoff_ms, stale_chunk_paths, acc)
      end)

    prune_timelapse_chunk_index(hour_path, cutoff_ms, stale_chunk_paths)
    _ = remove_empty_dirs_up(hour_path, 5)
    report
  end

  defp cleanup_timelapse_chunk_file(hour_path, filename, cutoff_ms, stale_chunk_paths, report) do
    cleanup_timelapse_chunk_file(hour_path, filename, cutoff_ms, stale_chunk_paths, report, [])
  end

  defp cleanup_timelapse_chunk_file(
         hour_path,
         filename,
         cutoff_ms,
         stale_chunk_paths,
         report,
         opts
       ) do
    case Regex.run(@chunk_filename_regex, filename, capture: :all_but_first) do
      [start_string, _end_string, _count_string] ->
        with {start_ms, ""} <- Integer.parse(start_string),
             full_path <- Path.join(hour_path, filename),
             true <- start_ms < cutoff_ms or MapSet.member?(stale_chunk_paths, full_path) do
          delete_timelapse_file(full_path, report, opts)
        else
          _other -> report
        end

      _other ->
        report
    end
  end

  defp delete_timelapse_file(path, report, opts) do
    case Keyword.get(opts, :delete_mode, :sync) do
      :async ->
        case DeleteQueue.enqueue_file(path, :unknown) do
          :ok ->
            mark_timelapse_slot_absent(path)

            report
            |> increment(:deleted_files, 1)
            |> increment(:file_rm_count, 1)

          {:error, _reason} ->
            increment(report, :file_rm_errors, 1)
        end

      _other ->
        with {:ok, stat} <- File.stat(path),
             :ok <- RawFileIO.rm(path, timelapse_io_opts(path)) do
          mark_timelapse_slot_absent(path)
          bytes = Map.get(stat, :size, 0)
          if bytes > 0, do: DiskFlowMetrics.record_deleted_bytes(bytes)

          report
          |> increment(:deleted_files, 1)
          |> increment(:deleted_bytes, bytes)
          |> increment(:file_rm_count, 1)
        else
          _other -> report
        end
    end
  end

  defp delete_timelapse_dir(path, report, opts) do
    case Keyword.get(opts, :delete_mode, :sync) do
      :async ->
        case DeleteQueue.enqueue_dir(path, :unknown) do
          :ok ->
            report
            |> increment(:deleted_dirs, 1)
            |> increment(:deleted_bytes_unknown_dirs, 1)
            |> increment(:dir_rm_count, 1)

          {:error, _reason} ->
            report
        end

      _other ->
        case RawFileIO.rm_rf(path, timelapse_io_opts(path)) do
          :ok ->
            report
            |> increment(:deleted_dirs, 1)
            |> increment(:dir_rm_count, 1)

          _other ->
            report
        end
    end
  end

  defp timelapse_chunk_path_set(records) do
    records
    |> Enum.map(&Map.get(&1, :full_path))
    |> Enum.filter(&is_binary/1)
    |> MapSet.new()
  end

  defp effective_timelapse_retention_days(%Camera{} = camera, license_limit_days) do
    configured_days = RetentionDuration.to_days(camera.timelapse_retention_days)
    license_days = RetentionDuration.to_days(license_limit_days)

    cond do
      valid_retention_days?(configured_days) and valid_retention_days?(license_days) ->
        min(configured_days, license_days)

      valid_retention_days?(configured_days) ->
        configured_days

      valid_retention_days?(license_days) ->
        license_days

      true ->
        nil
    end
  end

  defp valid_retention_days?(days), do: is_number(days) and days >= 0

  defp entry_full_path(_config, _camera_name, %{full_path: full_path}) when is_binary(full_path),
    do: {:ok, full_path}

  defp entry_full_path(config, camera_name, %{volume_id: volume_id, relative: relative})
       when is_binary(volume_id) and is_binary(relative) do
    case ArchiveStorage.volume(config, volume_id) do
      %Config.Storage.Volume{} = volume ->
        case ArchiveStorage.segment_path(volume, camera_name, relative) do
          path when is_binary(path) -> {:ok, path}
          nil -> {:error, :invalid_path}
        end

      nil ->
        {:error, :unknown_volume}
    end
  end

  defp entry_full_path(_config, _camera_name, _entry), do: {:error, :invalid_entry}

  defp entry_volume(config, %{volume_id: volume_id}) when is_binary(volume_id) do
    ArchiveStorage.volume(config, volume_id)
  end

  defp entry_volume(_config, _entry), do: nil

  defp entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
  defp entry_unix_ms(_entry), do: nil

  defp export_timelapse_fmp4(input_url, output_path, duration) do
    case Application.get_env(:sesame_dvr, :timelapse_fmp4_export_fun) do
      fun when is_function(fun, 3) -> fun.(input_url, output_path, duration)
      _other -> FFmpegIngest.export_fmp4_preview(input_url, output_path, duration)
    end
  end

  defp export_timelapse_chunk(input_paths, output_path, frame_duration) do
    case Application.get_env(:sesame_dvr, :timelapse_chunk_export_fun) do
      fun when is_function(fun, 3) ->
        fun.(input_paths, output_path, frame_duration)

      _other ->
        # Keep timelapse transcodes serialized by default: chunk packing is background work,
        # and multiple concurrent H.264 encoders can otherwise compete with live ingest.
        TranscodeLimiter.run(fn ->
          FFmpegIngest.export_fmp4_timelapse_transcode(
            input_paths,
            output_path,
            frame_duration,
            timelapse_chunk_encoding_opts()
          )
        end)
    end
  end

  defp timelapse_playlist_chunk_pack_mode do
    case Application.get_env(:sesame_dvr, :timelapse_playlist_chunk_pack_mode, :async) do
      :sync -> :sync
      "sync" -> :sync
      _other -> :async
    end
  end

  defp playlist_backfill_enabled? do
    # Request-time backfill transcodes archive segments into timelapse frames.
    # Keep it opt-in for migrations/debugging: normal live ingest already
    # creates timelapse frames, and media endpoints must stay bounded even when
    # a user opens an old range with missing timelapse material.
    Application.get_env(:sesame_dvr, :timelapse_playlist_backfill, false) == true
  end

  defp timelapse_chunk_encoding_opts do
    # CRF-only is intentional here. Copying the source bitrate would keep timelapse chunks
    # close to the live stream size even though the output contains only sparse frames.
    [
      max_width: @chunk_encoding_max_width,
      bit_rate: @chunk_encoding_bit_rate,
      crf: @chunk_encoding_crf
    ]
  end

  defp timelapse_hour_keys(_volume, start_ms, end_ms) do
    first_hour = div(start_ms, @hour_ms) * @hour_ms
    last_hour = div(max(end_ms - 1, start_ms), @hour_ms) * @hour_ms

    first_hour
    |> Stream.iterate(&(&1 + @hour_ms))
    |> Enum.take_while(&(&1 <= last_hour))
    |> Enum.map(&hour_key_from_unix_ms/1)
  end

  defp hour_key_from_unix_ms(unix_ms) do
    {:ok, datetime} = DateTime.from_unix(unix_ms, :millisecond)

    [
      Integer.to_string(datetime.year),
      pad2(datetime.month),
      pad2(datetime.day),
      pad2(datetime.hour)
    ]
    |> Path.join()
  end

  defp program_date_time(unix_ms) do
    case DateTime.from_unix(unix_ms, :millisecond) do
      {:ok, datetime} -> DateTime.to_iso8601(datetime)
      _other -> nil
    end
  end

  defp list_files(path) do
    case File.ls(path) do
      {:ok, files} -> files
      {:error, _reason} -> []
    end
  end

  defp list_hour_paths(base) do
    for year <- list_files(base),
        valid_date_part?(year, 4),
        month <- list_files(Path.join(base, year)),
        valid_date_part?(month, 2),
        day <- list_files(Path.join([base, year, month])),
        valid_date_part?(day, 2),
        hour <- list_files(Path.join([base, year, month, day])),
        valid_date_part?(hour, 2),
        path = Path.join([base, year, month, day, hour]),
        File.dir?(path) do
      path
    end
  end

  defp timelapse_hour_before_cutoff?(hour_path, cutoff_ms) do
    case timelapse_hour_start_ms(hour_path) do
      hour_start_ms when is_integer(hour_start_ms) -> hour_start_ms < cutoff_ms
      nil -> false
    end
  end

  defp timelapse_hour_fully_expired?(hour_path, cutoff_ms) do
    case timelapse_hour_start_ms(hour_path) do
      hour_start_ms when is_integer(hour_start_ms) -> hour_start_ms + @hour_ms <= cutoff_ms
      nil -> false
    end
  end

  defp timelapse_hour_start_ms(hour_path) do
    case Path.split(hour_path) |> Enum.take(-4) do
      [year, month, day, hour] ->
        with {year, ""} <- Integer.parse(year),
             {month, ""} <- Integer.parse(month),
             {day, ""} <- Integer.parse(day),
             {hour, ""} <- Integer.parse(hour),
             {:ok, date} <- Date.new(year, month, day),
             {:ok, time} <- Time.new(hour, 0, 0),
             {:ok, datetime} <- DateTime.new(date, time, "Etc/UTC") do
          DateTime.to_unix(datetime, :millisecond)
        else
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp valid_date_part?(value, length) when is_binary(value) do
    byte_size(value) == length and String.match?(value, ~r/^\d+$/)
  end

  defp valid_date_part?(_value, _length), do: false

  defp remove_empty_dirs_up(_path, 0), do: :ok

  defp remove_empty_dirs_up(path, remaining) do
    case RawFileIO.rmdir(path, timelapse_io_opts(path)) do
      :ok -> remove_empty_dirs_up(Path.dirname(path), remaining - 1)
      {:error, _reason} -> :ok
    end
  end

  defp timelapse_io_opts(path) do
    # Timelapse export itself may write large media bytes in native code. Only
    # the final file operations around completed tmp files and cleanup go
    # through the low-priority timelapse lane, avoiding a BEAM queue per packet
    # while still preventing chunk/index/delete work from bypassing IO pressure.
    [io_lane: :timelapse, io_volume: {:path, Path.expand(path)}]
  end

  defp camera_window(cameras, opts) do
    case Keyword.get(opts, :max_cameras) do
      limit when is_integer(limit) and limit > 0 ->
        cursor = Keyword.get(opts, :camera_cursor, 0)
        selected = cameras |> Enum.drop(cursor) |> Enum.take(limit)
        processed = length(selected)
        next_cursor = cursor + processed
        complete? = next_cursor >= length(cameras)

        {selected,
         %{
           total_cameras: length(cameras),
           camera_cursor: cursor,
           processed_cameras: processed,
           next_camera_cursor: if(complete?, do: 0, else: next_cursor),
           cursor_complete: if(complete?, do: 1, else: 0)
         }}

      _other ->
        {cameras,
         %{
           total_cameras: length(cameras),
           camera_cursor: 0,
           processed_cameras: length(cameras),
           next_camera_cursor: 0,
           cursor_complete: 1
         }}
    end
  end

  defp new_report(window) do
    %{
      mode: :timelapse,
      cameras: 0,
      retention_skipped_cameras: 0,
      volume_placements: 0,
      online_placements: 0,
      pending_placements: 0,
      deleted_dirs: 0,
      deleted_files: 0,
      deleted_bytes: 0,
      deleted_hours: 0,
      deleted_segments: 0,
      changed_hours: 0,
      budget_exhausted: 0,
      deleted_bytes_unknown_dirs: 0,
      index_write_errors: 0,
      catalog_write_errors: 0,
      edquot_errors: 0,
      volume_high_usage: 0,
      volume_full: 0,
      volume_max_used_percent: 0.0,
      total_cameras: window.total_cameras,
      camera_cursor: window.camera_cursor,
      processed_cameras: window.processed_cameras,
      next_camera_cursor: window.next_camera_cursor,
      cursor_complete: window.cursor_complete,
      file_stat_ms: 0,
      file_stat_count: 0,
      file_stat_skipped_count: 0,
      file_rm_ms: 0,
      file_rm_count: 0,
      file_rm_errors: 0,
      adjacent_preview_stat_ms: 0,
      adjacent_preview_stat_count: 0,
      adjacent_preview_rm_ms: 0,
      adjacent_preview_rm_count: 0,
      adjacent_preview_rm_errors: 0,
      dir_rm_ms: 0,
      dir_rm_count: 0,
      hour_index_load_ms: 0,
      hour_index_load_count: 0,
      hour_index_update_ms: 0,
      hour_index_update_count: 0,
      catalog_flush_ms: 0,
      catalog_flush_count: 0
    }
  end

  defp increment(report, key, value) do
    Map.update(report, key, value, &(&1 + value))
  end

  defp positive_integer(value, _default) when is_integer(value) and value > 0, do: value
  defp positive_integer(_value, default), do: default

  defp max_frames_per_hour_for_config(%Config{segment_duration: duration})
       when is_number(duration) and duration > 0 do
    @hour_ms
    |> div(1_000)
    |> div(max(ceil(duration), 1))
    |> max(1)
    |> min(@max_frames_per_hour)
  end

  defp max_frames_per_hour_for_config(_config), do: @max_frames_per_hour

  defp pad2(value), do: value |> Integer.to_string() |> String.pad_leading(2, "0")
end
