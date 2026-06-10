defmodule SesameDvr.Previews.Generator do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Profiling
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.PreviewCameraIndex
  alias SesameDvr.Storage.RawFileIO

  @jpeg_preview_widths %{
    "240p" => 240,
    "320p" => 320,
    "480p" => 480,
    "720p" => 720,
    "1080p" => 1080,
    "original" => nil
  }

  def generate(camera_name) when is_binary(camera_name) do
    Profiling.span("previews.generator.generate", %{camera: camera_name}, fn ->
      do_generate(camera_name)
    end)
  end

  def generate(camera_name, %{relative: _relative, full_path: _full_path} = entry)
      when is_binary(camera_name) do
    Profiling.span("previews.generator.generate", %{camera: camera_name}, fn ->
      do_generate(camera_name, entry)
    end)
  end

  def generate(camera_name, %{relative: _relative, full_path: _full_path} = entry, format)
      when is_binary(camera_name) and format in [:mp4, :jpg] do
    Profiling.span("previews.generator.generate", %{camera: camera_name, format: format}, fn ->
      do_generate(camera_name, entry, [format])
    end)
  end

  def preview_key(%{relative: relative, unix: unix})
      when is_binary(relative) and is_integer(unix) do
    if StorageLayout.self_initializing?(relative) do
      preview_key_from_unix(unix)
    end
  end

  def preview_key(_entry), do: nil

  def preview_path(%Config{} = config, camera_name, entry) when is_binary(camera_name) do
    preview_path(config, camera_name, entry, :mp4)
  end

  def preview_path(%Config{} = config, camera_name, entry, format)
      when is_binary(camera_name) and format in [:mp4, :jpg] do
    ArchiveStorage.preview_path_for_entry(config, camera_name, entry, format)
  end

  defp do_generate(camera_name) do
    case SegmentIndex.latest_entry(camera_name) do
      nil ->
        :ok

      %{relative: _relative, full_path: _full_path} = entry ->
        do_generate(camera_name, entry)
    end
  end

  defp do_generate(camera_name, %{relative: _relative, full_path: _full_path} = entry) do
    do_generate(camera_name, entry, [:jpg, :mp4])
  end

  defp do_generate(camera_name, %{relative: relative, full_path: full_path} = entry, formats) do
    config = Store.get()

    if StorageLayout.self_initializing?(relative) do
      generate_self_initializing_previews(config, camera_name, full_path, entry, formats)
    else
      :ok
    end
  end

  defp preview_key_from_unix(unix) do
    with {:ok, datetime} <- DateTime.from_unix(unix),
         {:ok, preview_parts} <-
           Timestamps.preview_local_from_utc_parts(
             datetime.year,
             datetime.month,
             datetime.day,
             datetime.hour,
             datetime.minute,
             datetime.second
           ) do
      Path.join([preview_parts.day_dir, preview_parts.hour_dir, preview_parts.minute_key])
    else
      _other -> nil
    end
  end

  def jpeg_preview_width(%Config{preview_jpeg_scale: preview_jpeg_scale}) do
    jpeg_preview_width(preview_jpeg_scale)
  end

  def jpeg_preview_width(preview_jpeg_scale) when is_binary(preview_jpeg_scale) do
    Map.get(@jpeg_preview_widths, String.downcase(preview_jpeg_scale), 320)
  end

  def jpeg_preview_width(_preview_jpeg_scale), do: 320

  defp generate_self_initializing_previews(config, camera_name, segment_path, entry, formats) do
    formats = MapSet.new(formats)

    mp4_path =
      if MapSet.member?(formats, :mp4) and config.preview_mp4_cache_enabled do
        preview_path(config, camera_name, entry, :mp4)
      end

    jpg_path =
      if MapSet.member?(formats, :jpg) and config.preview_jpeg_enabled do
        preview_path(config, camera_name, entry, :jpg)
      end

    output_paths =
      [
        mp4_path,
        jpg_path
      ]
      |> Enum.filter(&is_binary/1)

    if output_paths == [] do
      :ok
    else
      with :ok <- ensure_preview_dirs(output_paths) do
        jpg_result =
          if is_binary(jpg_path) do
            maybe_run_self_initializing_preview_jpeg_ffmpeg(
              config,
              camera_name,
              segment_path,
              jpg_path
            )
          else
            :ok
          end

        mp4_result =
          if config.preview_mp4_cache_enabled and is_binary(mp4_path) do
            maybe_run_self_initializing_preview_ffmpeg(
              camera_name,
              config.preview_duration,
              segment_path,
              mp4_path
            )
          else
            :ok
          end

        maybe_index_preview(config, camera_name, entry, :jpg, jpg_path, jpg_result)
        maybe_index_preview(config, camera_name, entry, :mp4, mp4_path, mp4_result)

        combined_result([mp4_result, jpg_result])
      end
    end
  end

  defp maybe_index_preview(config, camera_name, entry, format, preview_path, :ok)
       when is_binary(preview_path) and format in [:mp4, :jpg] do
    if RawFileIO.regular?(preview_path) do
      PreviewCameraIndex.upsert_preview(config, camera_name, entry, format, preview_path,
        assume_index_dir_exists: true,
        compression_level: 0,
        settings_hash: preview_settings_hash(config, format)
      )
    end

    :ok
  rescue
    error ->
      Logger.debug(
        "preview #{format} index update failed for #{camera_name}: #{Exception.message(error)}"
      )

      :ok
  catch
    kind, reason ->
      Logger.debug(
        "preview #{format} index update failed for #{camera_name}: #{inspect({kind, reason})}"
      )

      :ok
  end

  defp maybe_index_preview(_config, _camera_name, _entry, _format, _preview_path, _result),
    do: :ok

  defp preview_settings_hash(%Config{} = config, :mp4) do
    :erlang.phash2({:mp4, config.preview_duration})
    |> Integer.to_string(36)
  end

  defp preview_settings_hash(%Config{} = config, :jpg) do
    :erlang.phash2({:jpg, config.preview_jpeg_scale, jpeg_preview_width(config)})
    |> Integer.to_string(36)
  end

  defp ensure_preview_dirs(paths) do
    paths
    |> Enum.map(&Path.dirname/1)
    |> Enum.uniq()
    |> Enum.reduce_while(:ok, fn dir, :ok ->
      case RawFileIO.mkdir_p(dir) do
        :ok -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp combined_result(results) do
    if Enum.all?(results, &(&1 == :ok)), do: :ok, else: :error
  end

  defp maybe_run_self_initializing_preview_ffmpeg(
         camera_name,
         preview_duration,
         segment_path,
         preview_path
       ) do
    if RawFileIO.exists?(preview_path) do
      :ok
    else
      run_self_initializing_preview_ffmpeg(
        camera_name,
        preview_duration,
        segment_path,
        preview_path
      )
    end
  end

  defp maybe_run_self_initializing_preview_jpeg_ffmpeg(
         config,
         camera_name,
         segment_path,
         preview_path
       ) do
    if RawFileIO.exists?(preview_path) do
      :ok
    else
      run_self_initializing_preview_jpeg_ffmpeg(config, camera_name, segment_path, preview_path)
    end
  end

  defp run_self_initializing_preview_ffmpeg(
         camera_name,
         preview_duration,
         segment_path,
         preview_path
       ) do
    run_mp4_export(
      camera_name,
      segment_path,
      segment_path,
      preview_path,
      preview_duration
    )
  end

  defp run_self_initializing_preview_jpeg_ffmpeg(config, camera_name, segment_path, preview_path) do
    run_jpeg_export(
      camera_name,
      segment_path,
      segment_path,
      preview_path,
      jpeg_preview_width(config)
    )
  end

  defp run_mp4_export(
         camera_name,
         input_url,
         segment_path,
         preview_path,
         preview_duration
       ) do
    if preview_mp4_export_available?() do
      Profiling.span(
        "previews.generator.ffmpeg_nif_mp4",
        %{segment_path: segment_path, preview_path: preview_path},
        fn ->
          case preview_mp4_export(input_url, preview_path, preview_duration) do
            :ok ->
              DiskFlowMetrics.record_preview_file_written(preview_path)
              :ok

            {:error, reason} ->
              Logger.debug("preview ffmpeg_nif mp4 failed for #{camera_name}: #{inspect(reason)}")

              _ = File.rm(preview_path)
              :error
          end
        end
      )
    else
      Logger.debug("preview ffmpeg_nif mp4 unavailable for #{camera_name}")

      _ = File.rm(preview_path)
      :error
    end
  end

  defp preview_mp4_export_available? do
    match?(
      fun when is_function(fun, 3),
      Application.get_env(:sesame_dvr, :preview_mp4_export_fun)
    ) or
      FFmpegIngest.available?()
  end

  defp preview_mp4_export(input_url, preview_path, preview_duration) do
    case Application.get_env(:sesame_dvr, :preview_mp4_export_fun) do
      fun when is_function(fun, 3) -> fun.(input_url, preview_path, preview_duration)
      _other -> FFmpegIngest.export_mp4_preview(input_url, preview_path, preview_duration)
    end
  end

  defp run_jpeg_export(
         camera_name,
         input_url,
         segment_path,
         preview_path,
         preview_jpeg_width
       ) do
    if preview_jpeg_export_available?() do
      Profiling.span(
        "previews.generator.ffmpeg_nif_jpeg",
        %{segment_path: segment_path, preview_path: preview_path},
        fn ->
          case preview_jpeg_export(input_url, preview_path, preview_jpeg_width || 0) do
            :ok ->
              DiskFlowMetrics.record_preview_file_written(preview_path)
              :ok

            {:error, reason} ->
              Logger.debug(
                "preview ffmpeg_nif jpeg failed for #{camera_name}: #{inspect(reason)}"
              )

              _ = File.rm(preview_path)
              :error
          end
        end
      )
    else
      Logger.debug("preview ffmpeg_nif jpeg unavailable for #{camera_name}")

      _ = File.rm(preview_path)
      :error
    end
  end

  defp preview_jpeg_export_available? do
    match?(
      fun when is_function(fun, 3),
      Application.get_env(:sesame_dvr, :preview_jpeg_export_fun)
    ) or
      FFmpegIngest.available?()
  end

  defp preview_jpeg_export(input_url, preview_path, preview_jpeg_width) do
    case Application.get_env(:sesame_dvr, :preview_jpeg_export_fun) do
      fun when is_function(fun, 3) -> fun.(input_url, preview_path, preview_jpeg_width)
      _other -> FFmpegIngest.export_jpeg(input_url, preview_path, preview_jpeg_width)
    end
  end
end
