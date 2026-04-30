defmodule SimpleMediaServer.Web.LiveController do
  @moduledoc false

  import Plug.Conn

  alias SimpleMediaServer.DVR.PlaylistEntries
  alias SimpleMediaServer.DVR.PlaylistBuilder
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.Profiling
  alias SimpleMediaServer.Web.ControllerHelpers
  alias SimpleMediaServer.Web.HLSSessionStore
  alias SimpleMediaServer.Web.HLSMasterPlaylist
  alias SimpleMediaServer.Web.PlaybackAuth

  def show(conn, camera_name) do
    show(conn, camera_name, "live.m3u8")
  end

  def show(conn, camera_name, resource) do
    Profiling.span("web.live_controller.show", %{camera: camera_name, resource: resource}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, config, camera} ->
          with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", false) do
            conn
            |> fetch_query_params()
            |> send_playlist(config, camera, camera_name, resource)
          else
            {:error, conn, status, body} -> send_resp(conn, status, body)
          end

        :error ->
          send_resp(conn, 404, "Camera not found")
      end
    end)
  end

  defp send_playlist(conn, config, camera, camera_name, resource) do
    if HLSMasterPlaylist.master_request?(conn, resource) do
      child_uri = HLSMasterPlaylist.media_playlist_uri(conn, camera_name, resource)

      case HLSMasterPlaylist.build(camera, child_uri) do
        {:ok, playlist} -> send_master_playlist(conn, camera_name, playlist)
        :error -> send_media_playlist(conn, config, camera_name)
      end
    else
      send_media_playlist(conn, config, camera_name)
    end
  end

  defp send_master_playlist(conn, camera_name, playlist) do
    HLSSessionStore.track(conn, camera_name, "live-master-playlist")

    conn
    |> put_resp_content_type("application/vnd.apple.mpegurl")
    |> put_resp_header("cache-control", "no-cache")
    |> send_resp(200, playlist)
  end

  defp send_media_playlist(conn, config, camera_name) do
    live_snapshot = SegmentIndex.live_entries(camera_name, config.live_window)
    media_sequence = live_snapshot.total_count - length(live_snapshot.entries)
    playlist_entries = PlaylistEntries.build(config, camera_name, live_snapshot.entries)

    playlist =
      PlaylistBuilder.build_entries(
        playlist_entries,
        :live,
        config.segment_duration,
        media_sequence
      )

    HLSSessionStore.track(conn, camera_name, "live-playlist")

    conn
    |> put_resp_content_type("application/vnd.apple.mpegurl")
    |> put_resp_header("cache-control", "no-cache")
    |> send_resp(200, playlist)
  end
end
