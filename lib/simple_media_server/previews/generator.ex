defmodule SimpleMediaServer.Previews.Generator do
  @moduledoc false

  require Logger

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.DVR.Timestamps
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Profiling

  @ffmpeg_executable_key {__MODULE__, :ffmpeg_executable}
  @preview_minute_key_regex ~r/^\d{8}_\d{4}$/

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
    case preview_key(entry) do
      nil -> nil
      key -> Path.join(Config.preview_camera_path(config, camera_name), "#{key}_preview.mp4")
    end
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
          case preview_path(config, camera_name, entry) do
            nil ->
              :ok

            preview_path ->
              if File.exists?(preview_path) do
                :ok
              else
                with :ok <- File.mkdir_p(Path.dirname(preview_path)) do
                  run_self_initializing_preview_ffmpeg(
                    camera_name,
                    config.preview_duration,
                    full_path,
                    preview_path
                  )
                end
              end
          end
        else
          init_resolver = InitMap.resolver(Config.segments_root(config), camera_name)
          preview_path = preview_path(config, camera_name, entry)
          init_path = InitMap.init_path_for_segment(init_resolver, unix)

          cond do
            is_nil(preview_path) ->
              :ok

            File.exists?(preview_path) ->
              :ok

            not File.exists?(init_path) ->
              :ok

            true ->
              with :ok <- File.mkdir_p(Path.dirname(preview_path)) do
                run_preview_ffmpeg(
                  camera_name,
                  config.preview_duration,
                  init_path,
                  full_path,
                  preview_path
                )
              end
          end
        end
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

  defp run_preview_ffmpeg(camera_name, preview_duration, init_path, segment_path, preview_path) do
    args = preview_ffmpeg_args(preview_duration, init_path, segment_path, preview_path)
    run_ffmpeg_args(camera_name, args, segment_path, preview_path)
  end

  defp run_self_initializing_preview_ffmpeg(
         camera_name,
         preview_duration,
         segment_path,
         preview_path
       ) do
    args = self_initializing_preview_ffmpeg_args(preview_duration, segment_path, preview_path)
    run_ffmpeg_args(camera_name, args, segment_path, preview_path)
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
