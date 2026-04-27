defmodule SimpleMediaServer.Archive.Export do
  @moduledoc false

  require Logger

  alias SimpleMediaServer.EventLogStore

  def create(camera_name, from, duration, base_url) do
    EventLogStore.append(:info, "Archive MP4 export started: #{camera_name}", %{
      source: "archive_export",
      event: "archive_export_started",
      camera: camera_name,
      from: from,
      duration: duration
    })

    case System.find_executable("ffmpeg") do
      nil ->
        EventLogStore.append(:error, "Archive MP4 export failed: ffmpeg not found", %{
          source: "archive_export",
          event: "archive_export_failed",
          camera: camera_name,
          reason: "ffmpeg_not_found"
        })

        {:error, :ffmpeg_not_found}

      ffmpeg ->
        playlist_url = "#{base_url}/#{camera_name}/index-#{from}-#{duration}.fmp4.m3u8"

        tmp_file =
          Path.join(
            System.tmp_dir!(),
            "archive_#{camera_name}_#{System.unique_integer([:positive])}.mp4"
          )

        args = [
          "-loglevel",
          "error",
          "-fflags",
          "+genpts",
          "-i",
          playlist_url,
          "-c",
          "copy",
          "-movflags",
          "faststart",
          tmp_file
        ]

        case System.cmd(ffmpeg, args, stderr_to_stdout: true) do
          {_output, 0} ->
            EventLogStore.append(:info, "Archive MP4 export completed: #{camera_name}", %{
              source: "archive_export",
              event: "archive_export_completed",
              camera: camera_name,
              from: from,
              duration: duration
            })

            {:ok, tmp_file}

          {output, status} ->
            Logger.error("archive export ffmpeg failed (#{status}): #{String.trim(output)}")

            EventLogStore.append(
              :error,
              "Archive MP4 export failed for #{camera_name} (#{status}): #{String.trim(output)}",
              %{
                source: "archive_export",
                event: "archive_export_failed",
                camera: camera_name,
                status: status
              }
            )

            _ = File.rm(tmp_file)
            {:error, :export_failed}
        end
    end
  end
end
