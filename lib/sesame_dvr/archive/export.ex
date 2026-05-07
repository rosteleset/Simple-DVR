defmodule SesameDvr.Archive.Export do
  @moduledoc false

  require Logger

  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Version

  def create(camera_name, from, duration, base_url, query_string \\ nil) do
    EventLogStore.append(:info, "Archive MP4 export started: #{camera_name}", %{
      source: "archive_export",
      event: "archive_export_started",
      camera: camera_name,
      from: from,
      duration: duration
    })

    playlist_url = playlist_url(base_url, camera_name, from, duration, query_string)
    tmp_file = tmp_file(camera_name)

    case export_with_nif(playlist_url, tmp_file) do
      :ok ->
        export_completed(camera_name, from, duration, "ffmpeg_nif")
        {:ok, tmp_file}

      {:error, nif_reason} ->
        cond do
          FFmpegIngest.license_error?(nif_reason) ->
            fail_closed_export(camera_name, tmp_file, nif_reason, "blocked by license")

          Version.protected?() ->
            fail_closed_export(
              camera_name,
              tmp_file,
              nif_reason,
              "failed in protected runtime"
            )

          true ->
            Logger.warning(
              "archive export ffmpeg_nif failed, falling back to CLI: #{inspect(nif_reason)}"
            )

            _ = File.rm(tmp_file)
            export_with_cli(camera_name, from, duration, playlist_url, tmp_file, nif_reason)
        end
    end
  end

  defp export_with_nif(playlist_url, tmp_file) do
    case Application.get_env(:sesame_dvr, :archive_export_nif_fun) do
      fun when is_function(fun, 2) -> fun.(playlist_url, tmp_file)
      _other -> FFmpegIngest.export_mp4(playlist_url, tmp_file)
    end
  end

  defp fail_closed_export(camera_name, tmp_file, nif_reason, message) do
    Logger.warning("archive export #{message}: #{inspect(nif_reason)}")

    EventLogStore.append(:error, "Archive MP4 export #{message}: #{camera_name}", %{
      source: "archive_export",
      event: "archive_export_failed",
      camera: camera_name,
      reason: inspect(nif_reason)
    })

    _ = File.rm(tmp_file)
    {:error, nif_reason}
  end

  defp export_with_cli(camera_name, from, duration, playlist_url, tmp_file, fallback_reason) do
    case System.find_executable("ffmpeg") do
      nil ->
        EventLogStore.append(:error, "Archive MP4 export failed: ffmpeg not found", %{
          source: "archive_export",
          event: "archive_export_failed",
          camera: camera_name,
          reason: "ffmpeg_not_found",
          fallback_reason: inspect(fallback_reason)
        })

        {:error, :ffmpeg_not_found}

      ffmpeg ->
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
            export_completed(camera_name, from, duration, "ffmpeg_cli")
            {:ok, tmp_file}

          {output, status} ->
            trimmed_output = String.trim(output)
            Logger.error("archive export ffmpeg failed (#{status}): #{trimmed_output}")

            EventLogStore.append(
              :error,
              "Archive MP4 export failed for #{camera_name} (#{status}): #{trimmed_output}",
              %{
                source: "archive_export",
                event: "archive_export_failed",
                camera: camera_name,
                status: status,
                fallback_reason: inspect(fallback_reason)
              }
            )

            _ = File.rm(tmp_file)
            {:error, :export_failed}
        end
    end
  end

  defp export_completed(camera_name, from, duration, backend) do
    EventLogStore.append(:info, "Archive MP4 export completed: #{camera_name}", %{
      source: "archive_export",
      event: "archive_export_completed",
      camera: camera_name,
      from: from,
      duration: duration,
      backend: backend
    })
  end

  defp tmp_file(camera_name) do
    tmp_root = archive_tmp_root()
    File.mkdir_p!(tmp_root)

    Path.join(tmp_root, "archive_#{camera_name}_#{System.unique_integer([:positive])}.mp4")
  end

  defp archive_tmp_root do
    Store.get()
    |> Map.fetch!(:dvr_root)
    |> Path.join("tmp")
  end

  defp playlist_url(base_url, camera_name, from, duration, query_string) do
    url = "#{base_url}/#{camera_name}/index-#{from}-#{duration}.fmp4.m3u8"

    case query_string do
      query when is_binary(query) and query != "" -> url <> "?" <> query
      _other -> url
    end
  end
end
