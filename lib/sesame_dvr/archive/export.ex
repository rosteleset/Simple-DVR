defmodule SesameDvr.Archive.Export do
  @moduledoc false

  require Logger

  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Web.InternalPlaybackToken

  def create(camera_name, from, duration, base_url, query_string \\ nil) do
    create_from_playlist(:archive, camera_name, from, duration, base_url, query_string)
  end

  def create_timelapse(camera_name, from, duration, base_url, query_string \\ nil) do
    create_from_playlist(:timelapse, camera_name, from, duration, base_url, query_string)
  end

  defp create_from_playlist(kind, camera_name, from, duration, base_url, query_string) do
    EventLogStore.append(:info, "#{export_label(kind)} MP4 export started: #{camera_name}", %{
      source: "archive_export",
      event: export_event(kind, "started"),
      camera: camera_name,
      from: from,
      duration: duration
    })

    query_string = InternalPlaybackToken.append_query(query_string, camera_name)
    playlist_url = playlist_url(kind, base_url, camera_name, from, duration, query_string)
    tmp_file = tmp_file(kind, camera_name)

    case export_with_nif(playlist_url, tmp_file) do
      :ok ->
        export_completed(kind, camera_name, from, duration, "ffmpeg_nif")
        {:ok, tmp_file}

      {:error, nif_reason} ->
        message =
          if FFmpegIngest.license_error?(nif_reason),
            do: "blocked by license",
            else: "failed in native runtime"

        fail_closed_export(kind, camera_name, tmp_file, nif_reason, message)
    end
  end

  defp export_with_nif(playlist_url, tmp_file) do
    case Application.get_env(:sesame_dvr, :archive_export_nif_fun) do
      fun when is_function(fun, 2) -> fun.(playlist_url, tmp_file)
      _other -> FFmpegIngest.export_mp4(playlist_url, tmp_file)
    end
  end

  defp fail_closed_export(kind, camera_name, tmp_file, nif_reason, message) do
    Logger.warning("#{export_name(kind)} export #{message}: #{inspect(nif_reason)}")

    EventLogStore.append(:error, "#{export_label(kind)} MP4 export #{message}: #{camera_name}", %{
      source: "archive_export",
      event: export_event(kind, "failed"),
      camera: camera_name,
      reason: inspect(nif_reason)
    })

    _ = File.rm(tmp_file)
    {:error, nif_reason}
  end

  defp export_completed(kind, camera_name, from, duration, backend) do
    EventLogStore.append(:info, "#{export_label(kind)} MP4 export completed: #{camera_name}", %{
      source: "archive_export",
      event: export_event(kind, "completed"),
      camera: camera_name,
      from: from,
      duration: duration,
      backend: backend
    })
  end

  defp tmp_file(kind, camera_name) do
    tmp_root = archive_tmp_root()
    File.mkdir_p!(tmp_root)

    Path.join(
      tmp_root,
      "#{export_name(kind)}_#{camera_name}_#{System.unique_integer([:positive])}.mp4"
    )
  end

  defp archive_tmp_root do
    Store.get()
    |> Map.fetch!(:dvr_root)
    |> Path.join("tmp")
  end

  defp playlist_url(:archive, base_url, camera_name, from, duration, query_string) do
    url = "#{base_url}/#{camera_name}/index-#{from}-#{duration}.fmp4.m3u8"

    case query_string do
      query when is_binary(query) and query != "" -> url <> "?" <> query
      _other -> url
    end
  end

  defp playlist_url(:timelapse, base_url, camera_name, from, duration, query_string) do
    query_string =
      query_string
      |> decode_query()
      |> Map.merge(%{
        "start" => unix_iso8601(from),
        "end" => unix_iso8601(from + duration)
      })
      |> URI.encode_query()

    "#{base_url}/#{camera_name}/timelapse.m3u8?#{query_string}"
  end

  defp decode_query(query) when is_binary(query) and query != "", do: URI.decode_query(query)
  defp decode_query(_query), do: %{}

  defp unix_iso8601(unix) do
    unix
    |> DateTime.from_unix!()
    |> DateTime.to_iso8601()
  end

  defp export_name(:timelapse), do: "timelapse"
  defp export_name(_kind), do: "archive"

  defp export_label(:timelapse), do: "Timelapse"
  defp export_label(_kind), do: "Archive"

  defp export_event(:timelapse, suffix), do: "timelapse_export_#{suffix}"
  defp export_event(_kind, suffix), do: "archive_export_#{suffix}"
end
