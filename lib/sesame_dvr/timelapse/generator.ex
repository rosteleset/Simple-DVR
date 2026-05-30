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
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CatalogReader

  @default_frames_per_hour 60
  @default_playback_fps 25
  @max_frames_per_hour 3_600
  @max_playback_fps 120
  @hour_ms 3_600_000
  @day_ms 86_400_000
  @filename_regex ~r/^(\d+)_(\d+)_timelapse\.mp4$/
  @chunk_filename_regex ~r/^(\d+)_(\d+)_(\d+)_timelapse_chunk\.mp4$/
  @chunk_version "v1"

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
      generate_enabled(config, camera, entry)
    else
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

    {cameras, window} = camera_window(config.cameras, opts)

    report =
      Enum.reduce(cameras, new_report(window), fn
        %Camera{} = camera, acc ->
          cleanup_camera(config, camera, now_ms, retention_days_limit, acc)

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
         false <- timelapse_slot_exists?(timelapse_path),
         false <- File.exists?(timelapse_path) do
      File.mkdir_p!(Path.dirname(timelapse_path))
      tmp_path = "#{timelapse_path}.#{System.unique_integer([:positive])}.tmp"

      case export_timelapse_fmp4(source_path, tmp_path, frame_duration(camera)) do
        :ok ->
          if File.exists?(timelapse_path) do
            _ = File.rm(tmp_path)
            {:ok, :exists}
          else
            File.rename!(tmp_path, timelapse_path)
            DiskFlowMetrics.record_file_written(timelapse_path)
            {:ok, timelapse_path}
          end

        {:error, reason} ->
          _ = File.rm(tmp_path)

          Logger.debug("timelapse fMP4 export failed for #{camera.name}: #{inspect(reason)}")
          {:error, reason}
      end
    else
      true -> {:ok, :exists}
      false -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp build_playlist(%Config{} = config, %Camera{} = camera, start_unix, end_unix) do
    start_ms = start_unix * 1_000
    end_ms = end_unix * 1_000

    existing = timelapse_entries(config, camera.name, start_ms, end_ms)

    config
    |> archive_entries_in_range(camera.name, start_unix, end_unix)
    |> ensure_timelapse_entries(config, camera, existing)

    entries =
      config
      |> timelapse_entries(camera.name, start_ms, end_ms)
      |> build_playlist_entries(config, camera)

    if entries == [] do
      {:error, :empty_timelapse}
    else
      PlaylistBuilder.build_entries_checked(entries, :vod, frame_duration(camera))
    end
  end

  defp build_full_playlist(%Config{} = config, %Camera{} = camera) do
    entries =
      config
      |> timelapse_entries(camera.name)
      |> build_playlist_entries(config, camera)

    if entries == [] do
      {:error, :empty_timelapse}
    else
      PlaylistBuilder.build_entries_checked(entries, :vod, frame_duration(camera))
    end
  end

  defp ensure_timelapse_entries(archive_entries, config, camera, existing_entries) do
    existing_slots = MapSet.new(existing_entries, & &1.slot_unix_ms)

    archive_entries
    |> Enum.filter(&StorageLayout.self_initializing?/1)
    |> Enum.reduce({existing_slots, []}, fn entry, {slots, selected} ->
      with unix_ms when is_integer(unix_ms) <- entry_unix_ms(entry),
           slot <- slot_unix_ms(unix_ms, frames_per_hour(config, camera)),
           false <- MapSet.member?(slots, slot) do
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

  defp archive_entries_in_range(config, camera_name, start_unix, end_unix) do
    entries =
      try do
        CatalogReader.entries_in_range(config, camera_name, start_unix, end_unix)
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

  defp timelapse_entries(config, camera_name) do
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

  defp build_playlist_entries(entries, config, camera) do
    entries
    |> dedupe_timelapse_entries()
    |> Enum.sort_by(&{&1.slot_unix_ms, &1.volume_id, &1.relative})
    |> timelapse_entry_chunks(config, camera)
    |> Enum.flat_map(&playlist_entries_for_chunk(config, camera, &1))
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
    basename = Path.basename(timelapse_path)

    case Regex.run(@filename_regex, basename, capture: :all_but_first) do
      [slot_string, _source_string] ->
        pattern = Path.join(Path.dirname(timelapse_path), "#{slot_string}_*_timelapse.mp4")

        pattern
        |> Path.wildcard()
        |> Enum.any?(&File.regular?/1)

      _other ->
        false
    end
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

  defp playlist_entries_for_chunk(config, camera, [entry]) do
    case playlist_entry(config, camera, entry) do
      nil -> []
      entry -> [entry]
    end
  end

  defp playlist_entries_for_chunk(config, camera, entries) when is_list(entries) do
    case playlist_chunk_entry(config, camera, entries) do
      nil ->
        entries
        |> Enum.map(&playlist_entry(config, camera, &1))
        |> Enum.reject(&is_nil/1)

      entry ->
        [entry]
    end
  end

  defp playlist_chunk_entry(config, %Camera{} = camera, entries) do
    with {:ok, chunk} <- ensure_timelapse_chunk(config, camera, entries),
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
        init_discontinuity_key:
          "timelapse-chunk:#{chunk.start_unix_ms}:#{chunk.end_unix_ms}:#{Map.get(info, :init_signature, chunk.relative)}",
        program_date_time: program_date_time(chunk.start_unix_ms)
      }
    else
      _other -> nil
    end
  end

  defp ensure_timelapse_chunk(_config, _camera, entries)
       when not is_list(entries) or entries == [],
       do: {:error, :empty_chunk}

  defp ensure_timelapse_chunk(%Config{} = config, %Camera{} = camera, entries) do
    first = hd(entries)
    last = List.last(entries)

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
        end_unix_ms: last.slot_unix_ms + timelapse_slot_duration_ms(config, camera)
      }

      if File.regular?(full_path) do
        {:ok, chunk}
      else
        build_timelapse_chunk(camera, entries, full_path, chunk)
      end
    else
      _other -> {:error, :invalid_chunk}
    end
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

  defp build_timelapse_chunk(%Camera{} = camera, entries, full_path, chunk) do
    input_paths = Enum.map(entries, & &1.full_path)

    if Enum.all?(input_paths, &File.regular?/1) do
      File.mkdir_p!(Path.dirname(full_path))
      tmp_path = "#{full_path}.#{System.unique_integer([:positive])}.tmp"

      case export_timelapse_chunk(input_paths, tmp_path, frame_duration(camera)) do
        :ok ->
          if File.exists?(full_path) do
            _ = File.rm(tmp_path)
            {:ok, chunk}
          else
            File.rename!(tmp_path, full_path)
            DiskFlowMetrics.record_file_written(full_path)
            {:ok, chunk}
          end

        {:error, reason} ->
          _ = File.rm(tmp_path)
          Logger.debug("timelapse chunk export failed for #{camera.name}: #{inspect(reason)}")
          {:error, reason}
      end
    else
      {:error, :missing_chunk_source}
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
         report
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
          cleanup_volume_camera(volume, camera.name, cutoff_ms, acc)
        end)
    end
  end

  defp cleanup_volume_camera(volume, camera_name, cutoff_ms, report) do
    base = ArchiveStorage.timelapse_camera_path(volume, camera_name)

    if File.dir?(base) do
      report =
        base
        |> list_hour_paths()
        |> Enum.reduce(report, fn hour_path, acc ->
          cleanup_timelapse_hour(hour_path, cutoff_ms, acc)
        end)

      cleanup_timelapse_chunks(base, cutoff_ms, report)
    else
      report
    end
  end

  defp cleanup_timelapse_hour(hour_path, cutoff_ms, report) do
    report =
      hour_path
      |> list_files()
      |> Enum.reduce(report, fn filename, acc ->
        cleanup_timelapse_file(hour_path, filename, cutoff_ms, acc)
      end)

    _ = remove_empty_dirs_up(hour_path, 4)
    report
  end

  defp cleanup_timelapse_file(hour_path, filename, cutoff_ms, report) do
    case Regex.run(@filename_regex, filename, capture: :all_but_first) do
      [slot_string, _source_string] ->
        with {slot_ms, ""} <- Integer.parse(slot_string),
             true <- slot_ms < cutoff_ms,
             full_path <- Path.join(hour_path, filename),
             {:ok, stat} <- File.stat(full_path),
             :ok <- File.rm(full_path) do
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

  defp cleanup_timelapse_chunks(base, cutoff_ms, report) do
    chunks_base = Path.join([base, "_chunks", @chunk_version])

    if File.dir?(chunks_base) do
      chunks_base
      |> list_hour_paths()
      |> Enum.reduce(report, fn hour_path, acc ->
        cleanup_timelapse_chunk_hour(hour_path, cutoff_ms, acc)
      end)
    else
      report
    end
  end

  defp cleanup_timelapse_chunk_hour(hour_path, cutoff_ms, report) do
    report =
      hour_path
      |> list_files()
      |> Enum.reduce(report, fn filename, acc ->
        cleanup_timelapse_chunk_file(hour_path, filename, cutoff_ms, acc)
      end)

    _ = remove_empty_dirs_up(hour_path, 5)
    report
  end

  defp cleanup_timelapse_chunk_file(hour_path, filename, cutoff_ms, report) do
    case Regex.run(@chunk_filename_regex, filename, capture: :all_but_first) do
      [start_string, _end_string, _count_string] ->
        with {start_ms, ""} <- Integer.parse(start_string),
             true <- start_ms < cutoff_ms,
             full_path <- Path.join(hour_path, filename),
             {:ok, stat} <- File.stat(full_path),
             :ok <- File.rm(full_path) do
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
      fun when is_function(fun, 3) -> fun.(input_paths, output_path, frame_duration)
      _other -> FFmpegIngest.export_fmp4_concat(input_paths, output_path, frame_duration)
    end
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
        month <- list_files(Path.join(base, year)),
        day <- list_files(Path.join([base, year, month])),
        hour <- list_files(Path.join([base, year, month, day])),
        path = Path.join([base, year, month, day, hour]),
        File.dir?(path) do
      path
    end
  end

  defp remove_empty_dirs_up(_path, 0), do: :ok

  defp remove_empty_dirs_up(path, remaining) do
    case File.rmdir(path) do
      :ok -> remove_empty_dirs_up(Path.dirname(path), remaining - 1)
      {:error, _reason} -> :ok
    end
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
