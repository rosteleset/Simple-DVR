defmodule SesameDvr.Web.LiveController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.DVR.PlaylistEntries
  alias SesameDvr.DVR.PlaylistBuilder
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Profiling
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.HLSMasterPlaylist
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackClientLimit

  def show(conn, camera_name) do
    show(conn, camera_name, "live.m3u8")
  end

  def show(conn, camera_name, resource) do
    Profiling.span("web.live_controller.show", %{camera: camera_name, resource: resource}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, config, camera} ->
          with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", false),
               {:ok, conn} <-
                 ControllerHelpers.authorize_license(conn, ["hls_playlist", "archive"]),
               :ok <- PlaybackClientLimit.authorize_hls(conn, camera.name) do
            conn
            |> fetch_query_params()
            |> send_playlist(config, camera, camera_name, resource)
          else
            {:error, conn, status, body} -> send_resp(conn, status, body)
            {:error, reason} -> ControllerHelpers.send_license_error(conn, reason)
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

    ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: true)
  end

  defp send_media_playlist(conn, config, camera_name) do
    case SegmentIndex.live_playlist(camera_name, config.live_window) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, camera_name, "live-playlist")
        ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: true)

      :error ->
        maybe_send_media_playlist_from_entries(conn, config, camera_name)
    end
  end

  defp maybe_send_media_playlist_from_entries(conn, config, camera_name) do
    if SesameDvr.segment_index_elixir_fallback_allowed?() do
      send_media_playlist_from_entries(conn, config, camera_name)
    else
      ControllerHelpers.send_license_error(
        conn,
        "segment_index_native_live_playlist_unavailable",
        500
      )
    end
  end

  defp send_media_playlist_from_entries(conn, config, camera_name) do
    live_snapshot = SegmentIndex.live_entries(camera_name, config.live_window)
    media_sequence = live_snapshot.total_count - length(live_snapshot.entries)
    playlist_entries = PlaylistEntries.build(config, camera_name, live_snapshot.entries)

    case PlaylistBuilder.build_entries_checked(
           playlist_entries,
           :live,
           config.segment_duration,
           media_sequence
         ) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, camera_name, "live-playlist")
        ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: true)

      {:error, reason} ->
        ControllerHelpers.send_license_error(conn, reason)
    end
  end
end
