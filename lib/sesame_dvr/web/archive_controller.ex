defmodule SesameDvr.Web.ArchiveController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Archive.Export
  alias SesameDvr.DVR.PlaylistEntries
  alias SesameDvr.DVR.PlaylistBuilder
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Profiling
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.HLSMasterPlaylist
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackClientLimit

  @mp4_export_cleanup_delay_ms :timer.minutes(30)

  def playlist_from_query(conn, camera_name, params) do
    case {Map.get(params, "start"), Map.get(params, "end")} do
      {nil, _end_at} ->
        send_resp(conn, 400, "start and end required")

      {_start_at, nil} ->
        send_resp(conn, 400, "start and end required")

      {start_at, end_at} ->
        with {:ok, start_unix} <- Timestamps.parse_request_time(start_at),
             {:ok, end_unix} <- Timestamps.parse_request_time(end_at) do
          playlist(conn, camera_name, start_unix, end_unix, "dvr.m3u8")
        else
          {:error, _reason} -> send_resp(conn, 400, "Invalid timestamp")
        end
    end
  end

  def playlist_from_resource(conn, camera_name, resource) do
    case Regex.run(~r/^index-(\d+)-(\d+)(?:\.fmp4)?\.m3u8$/, resource, capture: :all_but_first) do
      [from, duration] ->
        case {Integer.parse(from), Integer.parse(duration)} do
          {{from, ""}, {duration, ""}} ->
            playlist(conn, camera_name, from, from + duration, resource)

          _other ->
            send_resp(conn, 400, "Invalid timestamp")
        end

      _other ->
        send_resp(conn, 404, "Not found")
    end
  end

  def export_mp4(conn, camera_name, resource) do
    case Regex.run(~r/^archive-(\d+)-(\d+)\.mp4$/, resource, capture: :all_but_first) do
      [from, duration] ->
        case {Integer.parse(from), Integer.parse(duration)} do
          {{from, ""}, {duration, ""}} ->
            do_export_mp4(conn, camera_name, from, duration)

          _other ->
            send_resp(conn, 400, "Invalid parameters")
        end

      _other ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp playlist(conn, camera_name, start_unix, end_unix, resource) do
    Profiling.span(
      "web.archive_controller.playlist",
      %{camera: camera_name, from_unix: start_unix, to_unix: end_unix},
      fn ->
        case ControllerHelpers.fetch_camera(camera_name) do
          {:ok, config, camera} ->
            with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", true),
                 {:ok, conn} <-
                   ControllerHelpers.authorize_license(conn, ["hls_playlist", "archive"]),
                 :ok <- PlaybackClientLimit.authorize_hls(conn, camera.name) do
              conn
              |> fetch_query_params()
              |> send_playlist(config, camera, camera_name, start_unix, end_unix, resource)
            else
              {:error, conn, status, body} -> send_resp(conn, status, body)
              {:error, reason} -> ControllerHelpers.send_license_error(conn, reason)
            end

          :error ->
            send_resp(conn, 404, "Camera not found")
        end
      end
    )
  end

  defp send_playlist(conn, config, camera, camera_name, start_unix, end_unix, resource) do
    if HLSMasterPlaylist.master_request?(conn, resource) do
      child_uri = HLSMasterPlaylist.media_playlist_uri(conn, camera_name, resource)

      case HLSMasterPlaylist.build(camera, child_uri, at_unix: start_unix) do
        {:ok, playlist} -> send_master_playlist(conn, camera_name, playlist)
        :error -> send_media_playlist(conn, config, camera_name, start_unix, end_unix)
      end
    else
      send_media_playlist(conn, config, camera_name, start_unix, end_unix)
    end
  end

  defp send_master_playlist(conn, camera_name, playlist) do
    HLSSessionStore.track(conn, camera_name, "archive-master-playlist")

    ControllerHelpers.send_hls_playlist(conn, playlist)
  end

  defp send_media_playlist(conn, config, camera_name, start_unix, end_unix) do
    case SegmentIndex.archive_playlist(camera_name, start_unix, end_unix) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, camera_name, "archive-playlist")
        ControllerHelpers.send_hls_playlist(conn, playlist)

      :error ->
        maybe_send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix)
    end
  end

  defp maybe_send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix) do
    if SesameDvr.segment_index_elixir_fallback_allowed?() do
      send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix)
    else
      ControllerHelpers.send_license_error(
        conn,
        "segment_index_native_archive_playlist_unavailable",
        500
      )
    end
  end

  defp send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix) do
    selected_entries = SegmentIndex.entries_in_range(camera_name, start_unix, end_unix)
    playlist_entries = PlaylistEntries.build(config, camera_name, selected_entries)

    case PlaylistBuilder.build_entries_checked(playlist_entries, :vod, config.segment_duration) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, camera_name, "archive-playlist")
        ControllerHelpers.send_hls_playlist(conn, playlist)

      {:error, reason} ->
        ControllerHelpers.send_license_error(conn, reason)
    end
  end

  defp do_export_mp4(conn, camera_name, from, duration) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", true),
             {:ok, conn} <- ControllerHelpers.authorize_license(conn, ["mp4_export", "archive"]) do
          send_mp4_export(conn, camera_name, from, duration)
        else
          {:error, conn, status, body} -> send_resp(conn, status, body)
        end

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  defp send_mp4_export(conn, camera_name, from, duration) do
    query_string = conn.query_string

    task =
      Task.Supervisor.async_nolink(SesameDvr.ArchiveTaskSupervisor, fn ->
        Export.create(
          camera_name,
          from,
          duration,
          SesameDvr.archive_base_url(),
          query_string
        )
      end)

    case Task.await(task, :infinity) do
      {:ok, tmp_file} ->
        with {:ok, stats} <- File.stat(tmp_file) do
          conn =
            conn
            |> put_resp_content_type("video/mp4", nil)
            |> put_resp_header(
              "content-disposition",
              ~s(attachment; filename="#{camera_name}-#{from}-#{duration}.mp4")
            )
            |> put_resp_header("content-length", Integer.to_string(stats.size))
            |> send_file(200, tmp_file)

          Task.start(fn ->
            Process.sleep(@mp4_export_cleanup_delay_ms)
            _ = File.rm(tmp_file)
          end)

          conn
        else
          {:error, _reason} ->
            send_resp(conn, 500, "Error")
        end

      {:error, _reason} ->
        send_resp(conn, 500, "Error")
    end
  end
end
