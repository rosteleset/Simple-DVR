defmodule SimpleMediaServer.Archive.Export do
  @moduledoc false

  require Logger

  def create(camera_name, from, duration, base_url) do
    case System.find_executable("ffmpeg") do
      nil ->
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
            {:ok, tmp_file}

          {output, status} ->
            Logger.error("archive export ffmpeg failed (#{status}): #{String.trim(output)}")
            _ = File.rm(tmp_file)
            {:error, :export_failed}
        end
    end
  end
end
