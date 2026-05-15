defmodule SesameDvr.Previews.Generator do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DVR.InitMap
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.EventLogStore
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Profiling
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Version

  @ffmpeg_executable_key {__MODULE__, :ffmpeg_executable}
  @preview_minute_key_regex ~r/^\d{8}_\d{4}$/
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

  def preview_key(%{relative: relative, unix: unix})
      when is_binary(relative) and is_integer(unix) do
    if StorageLayout.self_initializing?(relative) do
      preview_key_from_unix(unix)
    else
      preview_key_from_relative(relative)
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

  def ffmpeg_executable do
    case :persistent_term.get(@ffmpeg_executable_key, :unset) do
      :unset ->
        case System.find_executable("ffmpeg") do
          nil ->
            nil

          executable ->
            :persistent_term.put(@ffmpeg_executable_key, executable)
            executable
        end

      executable ->
        executable
    end
  end

  defp do_generate(camera_name) do
    config = Store.get()

    case SegmentIndex.latest_entry(camera_name) do
      nil ->
        :ok

      %{relative: relative, full_path: full_path, unix: unix} = entry ->
        if StorageLayout.self_initializing?(relative) do
          generate_self_initializing_previews(config, camera_name, full_path, entry)
        else
          init_path = legacy_init_path_for_entry(config, camera_name, entry, unix)
          preview_path = preview_path(config, camera_name, entry)

          cond do
            is_nil(preview_path) ->
              :ok

            not File.exists?(init_path) ->
              :ok

            true ->
              with :ok <- File.mkdir_p(Path.dirname(preview_path)) do
                generate_previews(config, camera_name, init_path, full_path, entry)
              end
          end
        end
    end
  end

  defp legacy_init_path_for_entry(_config, _camera_name, %{init_path: init_path}, _unix)
       when is_binary(init_path) do
    init_path
  end

  defp legacy_init_path_for_entry(config, camera_name, entry, unix) do
    init_filename = Map.get(entry, :init_filename, ArchiveStorage.legacy_init_filename())

    case Map.get(entry, :volume_id) do
      volume_id when is_binary(volume_id) ->
        case ArchiveStorage.volume(config, volume_id) do
          %SesameDvr.Config.Storage.Volume{} = volume ->
            ArchiveStorage.legacy_init_path(volume, camera_name, init_filename)

          nil ->
            fallback_legacy_init_path(config, camera_name, unix)
        end

      _other ->
        fallback_legacy_init_path(config, camera_name, unix)
    end
  end

  defp fallback_legacy_init_path(config, camera_name, unix) do
    config
    |> ArchiveStorage.segments_root()
    |> InitMap.resolver(camera_name)
    |> InitMap.init_path_for_segment(unix)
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

  defp preview_key_from_relative(relative) do
    minute_key =
      relative
      |> Path.basename(".m4s")
      |> String.slice(0, 13)

    if String.match?(minute_key, @preview_minute_key_regex) do
      Path.join(Path.dirname(relative), minute_key)
    end
  end

  def format_duration_arg(value) when is_integer(value), do: Integer.to_string(value)

  def format_duration_arg(value) when is_float(value) do
    value
    |> :erlang.float_to_binary(decimals: 6)
    |> String.trim_trailing("0")
    |> String.trim_trailing(".")
  end

  def preview_ffmpeg_args(preview_duration, init_path, segment_path, preview_path) do
    [
      "-nostdin",
      "-threads",
      "1",
      "-loglevel",
      "error",
      "-i",
      "concat:#{init_path}|#{segment_path}"
    ] ++ preview_output_args(preview_duration, preview_path)
  end

  def self_initializing_preview_ffmpeg_args(preview_duration, segment_path, preview_path) do
    [
      "-nostdin",
      "-threads",
      "1",
      "-loglevel",
      "error",
      "-i",
      segment_path
    ] ++ preview_output_args(preview_duration, preview_path)
  end

  def preview_jpeg_ffmpeg_args(
        init_path,
        segment_path,
        preview_path,
        preview_jpeg_scale \\ "320p"
      ) do
    [
      "-nostdin",
      "-threads",
      "1",
      "-loglevel",
      "error",
      "-i",
      "concat:#{init_path}|#{segment_path}"
    ] ++ preview_jpeg_output_args(preview_path, preview_jpeg_scale)
  end

  def self_initializing_preview_jpeg_ffmpeg_args(
        segment_path,
        preview_path,
        preview_jpeg_scale \\ "320p"
      ) do
    [
      "-nostdin",
      "-threads",
      "1",
      "-loglevel",
      "error",
      "-i",
      segment_path
    ] ++ preview_jpeg_output_args(preview_path, preview_jpeg_scale)
  end

  def jpeg_preview_width(%Config{preview_jpeg_scale: preview_jpeg_scale}) do
    jpeg_preview_width(preview_jpeg_scale)
  end

  def jpeg_preview_width(preview_jpeg_scale) when is_binary(preview_jpeg_scale) do
    Map.get(@jpeg_preview_widths, String.downcase(preview_jpeg_scale), 320)
  end

  def jpeg_preview_width(_preview_jpeg_scale), do: 320

  defp preview_output_args(preview_duration, preview_path) do
    [
      "-an",
      "-t",
      format_duration_arg(preview_duration),
      "-c:v",
      "libx264",
      "-preset",
      "ultrafast",
      "-profile:v",
      "baseline",
      "-level",
      "3.1",
      "-pix_fmt",
      "yuv420p",
      "-tag:v",
      "avc1",
      "-movflags",
      "+faststart",
      preview_path
    ]
  end

  defp preview_jpeg_output_args(preview_path, preview_jpeg_scale) do
    scale_args =
      case jpeg_preview_width(preview_jpeg_scale) do
        width when is_integer(width) and width > 0 -> ["-vf", "scale=#{width}:-2"]
        _original -> []
      end

    [
      "-an",
      scale_args,
      "-frames:v",
      "1",
      "-q:v",
      "3",
      preview_path
    ]
    |> List.flatten()
  end

  defp generate_previews(config, camera_name, init_path, segment_path, entry) do
    jpg_result =
      if config.preview_jpeg_enabled do
        case preview_path(config, camera_name, entry, :jpg) do
          nil ->
            :ok

          path ->
            maybe_run_preview_jpeg_ffmpeg(config, camera_name, init_path, segment_path, path)
        end
      else
        :ok
      end

    mp4_result =
      case preview_path(config, camera_name, entry, :mp4) do
        nil ->
          :ok

        path ->
          maybe_run_preview_ffmpeg(
            camera_name,
            config.preview_duration,
            init_path,
            segment_path,
            path
          )
      end

    combined_result([mp4_result, jpg_result])
  end

  defp generate_self_initializing_previews(config, camera_name, segment_path, entry) do
    preview_path = preview_path(config, camera_name, entry, :mp4)

    if is_nil(preview_path) do
      :ok
    else
      with :ok <- File.mkdir_p(Path.dirname(preview_path)) do
        jpg_result =
          if config.preview_jpeg_enabled do
            case preview_path(config, camera_name, entry, :jpg) do
              nil ->
                :ok

              path ->
                maybe_run_self_initializing_preview_jpeg_ffmpeg(
                  config,
                  camera_name,
                  segment_path,
                  path
                )
            end
          else
            :ok
          end

        mp4_result =
          maybe_run_self_initializing_preview_ffmpeg(
            camera_name,
            config.preview_duration,
            segment_path,
            preview_path
          )

        combined_result([mp4_result, jpg_result])
      end
    end
  end

  defp combined_result(results) do
    if Enum.all?(results, &(&1 == :ok)), do: :ok, else: :error
  end

  defp maybe_run_preview_ffmpeg(
         camera_name,
         preview_duration,
         init_path,
         segment_path,
         preview_path
       ) do
    if File.exists?(preview_path) do
      :ok
    else
      run_preview_ffmpeg(camera_name, preview_duration, init_path, segment_path, preview_path)
    end
  end

  defp maybe_run_self_initializing_preview_ffmpeg(
         camera_name,
         preview_duration,
         segment_path,
         preview_path
       ) do
    if File.exists?(preview_path) do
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

  defp maybe_run_preview_jpeg_ffmpeg(config, camera_name, init_path, segment_path, preview_path) do
    if File.exists?(preview_path) do
      :ok
    else
      run_preview_jpeg_ffmpeg(config, camera_name, init_path, segment_path, preview_path)
    end
  end

  defp maybe_run_self_initializing_preview_jpeg_ffmpeg(
         config,
         camera_name,
         segment_path,
         preview_path
       ) do
    if File.exists?(preview_path) do
      :ok
    else
      run_self_initializing_preview_jpeg_ffmpeg(config, camera_name, segment_path, preview_path)
    end
  end

  defp run_preview_ffmpeg(camera_name, preview_duration, init_path, segment_path, preview_path) do
    run_mp4_export(
      camera_name,
      "concat:#{init_path}|#{segment_path}",
      segment_path,
      preview_path,
      preview_duration,
      fn -> preview_ffmpeg_args(preview_duration, init_path, segment_path, preview_path) end
    )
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
      preview_duration,
      fn ->
        self_initializing_preview_ffmpeg_args(preview_duration, segment_path, preview_path)
      end
    )
  end

  defp run_preview_jpeg_ffmpeg(config, camera_name, init_path, segment_path, preview_path) do
    run_jpeg_export(
      camera_name,
      "concat:#{init_path}|#{segment_path}",
      segment_path,
      preview_path,
      jpeg_preview_width(config),
      fn ->
        preview_jpeg_ffmpeg_args(init_path, segment_path, preview_path, config.preview_jpeg_scale)
      end
    )
  end

  defp run_self_initializing_preview_jpeg_ffmpeg(config, camera_name, segment_path, preview_path) do
    run_jpeg_export(
      camera_name,
      segment_path,
      segment_path,
      preview_path,
      jpeg_preview_width(config),
      fn ->
        self_initializing_preview_jpeg_ffmpeg_args(
          segment_path,
          preview_path,
          config.preview_jpeg_scale
        )
      end
    )
  end

  defp run_mp4_export(
         camera_name,
         input_url,
         segment_path,
         preview_path,
         preview_duration,
         fallback_args_fun
       ) do
    cond do
      preview_mp4_export_available?() ->
        Profiling.span(
          "previews.generator.ffmpeg_nif_mp4",
          %{segment_path: segment_path, preview_path: preview_path},
          fn ->
            case preview_mp4_export(input_url, preview_path, preview_duration) do
              :ok ->
                DiskFlowMetrics.record_file_written(preview_path)
                :ok

              {:error, reason} ->
                if FFmpegIngest.license_error?(reason) or protected_runtime?() do
                  Logger.debug(
                    "preview ffmpeg_nif mp4 blocked for #{camera_name}: #{inspect(reason)}"
                  )

                  _ = File.rm(preview_path)
                  :error
                else
                  Logger.debug(
                    "preview ffmpeg_nif mp4 failed for #{camera_name}, falling back to CLI: #{inspect(reason)}"
                  )

                  _ = File.rm(preview_path)
                  run_ffmpeg_args(camera_name, fallback_args_fun.(), segment_path, preview_path)
                end
            end
          end
        )

      protected_runtime?() ->
        Logger.debug("preview ffmpeg_nif mp4 unavailable in protected runtime for #{camera_name}")

        _ = File.rm(preview_path)
        :error

      true ->
        run_ffmpeg_args(camera_name, fallback_args_fun.(), segment_path, preview_path)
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
         preview_jpeg_width,
         fallback_args_fun
       ) do
    if FFmpegIngest.available?() do
      Profiling.span(
        "previews.generator.ffmpeg_nif_jpeg",
        %{segment_path: segment_path, preview_path: preview_path},
        fn ->
          case FFmpegIngest.export_jpeg(input_url, preview_path, preview_jpeg_width || 0) do
            :ok ->
              DiskFlowMetrics.record_file_written(preview_path)
              :ok

            {:error, reason} ->
              if FFmpegIngest.license_error?(reason) or protected_runtime?() do
                Logger.debug(
                  "preview ffmpeg_nif jpeg blocked for #{camera_name}: #{inspect(reason)}"
                )

                _ = File.rm(preview_path)
                :error
              else
                Logger.debug(
                  "preview ffmpeg_nif jpeg failed for #{camera_name}, falling back to CLI: #{inspect(reason)}"
                )

                _ = File.rm(preview_path)
                run_ffmpeg_args(camera_name, fallback_args_fun.(), segment_path, preview_path)
              end
          end
        end
      )
    else
      if protected_runtime?() do
        Logger.debug(
          "preview ffmpeg_nif jpeg unavailable in protected runtime for #{camera_name}"
        )

        _ = File.rm(preview_path)
        :error
      else
        run_ffmpeg_args(camera_name, fallback_args_fun.(), segment_path, preview_path)
      end
    end
  end

  defp protected_runtime? do
    Version.protected?()
  end

  defp run_ffmpeg_args(camera_name, args, segment_path, preview_path) do
    case ffmpeg_executable() do
      nil ->
        Logger.error("ffmpeg executable not found while generating preview")

        EventLogStore.append(:error, "Preview ffmpeg executable not found: #{camera_name}", %{
          source: "preview_generator",
          event: "preview_ffmpeg_not_found",
          camera: camera_name
        })

        :error

      ffmpeg ->
        Profiling.span(
          "previews.generator.ffmpeg",
          %{segment_path: segment_path, preview_path: preview_path},
          fn ->
            case System.cmd(ffmpeg, args, stderr_to_stdout: true) do
              {_output, 0} ->
                DiskFlowMetrics.record_file_written(preview_path)
                :ok

              {output, status} ->
                Logger.error("preview ffmpeg failed (#{status}): #{String.trim(output)}")

                EventLogStore.append(
                  :error,
                  "Preview ffmpeg failed for #{camera_name} (#{status}): #{String.trim(output)}",
                  %{
                    source: "preview_generator",
                    event: "preview_ffmpeg_failed",
                    camera: camera_name,
                    status: status
                  }
                )

                :error
            end
          end
        )
    end
  end
end
