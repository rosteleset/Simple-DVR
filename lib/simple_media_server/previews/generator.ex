defmodule SimpleMediaServer.Previews.Generator do
  @moduledoc false

  require Logger

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Profiling

  def generate(camera_name) when is_binary(camera_name) do
    Profiling.span("previews.generator.generate", %{camera: camera_name}, fn ->
      do_generate(camera_name)
    end)
  end

  defp do_generate(camera_name) do
    config = Store.get()

    case SegmentIndex.latest_entry(camera_name) do
      nil ->
        :ok

      %{relative: relative, full_path: full_path, unix: unix} ->
        if StorageLayout.self_initializing?(relative) do
          :ok
        else
          init_resolver = InitMap.resolver(Config.segments_root(config), camera_name)
          base_name = Path.basename(relative, ".m4s")
          minute_key = String.slice(base_name, 0, 13)
          preview_name = "#{minute_key}_preview.mp4"
          camera_path = Config.preview_camera_path(config, camera_name)
          preview_dir = Path.join(camera_path, Path.dirname(relative))
          preview_path = Path.join(preview_dir, preview_name)
          init_path = InitMap.init_path_for_segment(init_resolver, unix)

          cond do
            File.exists?(preview_path) ->
              :ok

            not File.exists?(init_path) ->
              :ok

            true ->
              with :ok <- File.mkdir_p(preview_dir) do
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
      "concat:#{init_path}|#{segment_path}",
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
    case System.find_executable("ffmpeg") do
      nil ->
        Logger.error("ffmpeg executable not found while generating preview")

        EventLogStore.append(:error, "Preview ffmpeg executable not found: #{camera_name}", %{
          source: "preview_generator",
          event: "preview_ffmpeg_not_found",
          camera: camera_name
        })

        :error

      ffmpeg ->
        args = preview_ffmpeg_args(preview_duration, init_path, segment_path, preview_path)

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
