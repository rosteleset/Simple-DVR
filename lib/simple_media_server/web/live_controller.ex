defmodule SimpleMediaServer.Web.LiveController do
  @moduledoc false

  import Plug.Conn

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.DVR.PlaylistBuilder
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.Profiling
  alias SimpleMediaServer.Web.ControllerHelpers
  alias SimpleMediaServer.Web.HLSSessionStore
  alias SimpleMediaServer.Web.PlaybackAuth

  def show(conn, camera_name) do
    Profiling.span("web.live_controller.show", %{camera: camera_name}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, config, camera} ->
          with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", false) do
            send_playlist(conn, config, camera_name)
          else
            {:error, conn, status, body} -> send_resp(conn, status, body)
          end

        :error ->
          send_resp(conn, 404, "Camera not found")
      end
    end)
  end

  defp send_playlist(conn, config, camera_name) do
    live_snapshot = SegmentIndex.live_entries(camera_name, config.live_window)
    init_resolver = InitMap.resolver(Config.segments_root(config), camera_name)
    media_sequence = live_snapshot.total_count - length(live_snapshot.entries)

    playlist_entries =
      Enum.map(live_snapshot.entries, fn %{relative: relative, unix: unix} = entry ->
        %{
          segment_uri: "/dvr/#{camera_name}/#{relative}",
          init_uri: init_uri_for_entry(entry, init_resolver, unix),
          duration: Map.get(entry, :duration)
        }
      end)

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

  defp init_uri_for_entry(entry, init_resolver, unix) do
    if StorageLayout.self_initializing?(entry) do
      nil
    else
      InitMap.init_uri_for_segment(init_resolver, unix)
    end
  end
end
