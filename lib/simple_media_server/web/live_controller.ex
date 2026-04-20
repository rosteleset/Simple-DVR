defmodule SimpleMediaServer.Web.LiveController do
  @moduledoc false

  import Plug.Conn

  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.DVR.PlaylistBuilder
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.Web.ControllerHelpers

  def show(conn, camera_name) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, config, _camera} ->
        snapshot = SegmentIndex.snapshot(camera_name)
        live_entries = Enum.take(snapshot.entries, -config.live_window)
        media_sequence = snapshot.total_count - length(live_entries)

        playlist_entries =
          Enum.map(live_entries, fn %{relative: relative, unix: unix} ->
            %{
              segment_uri: "/dvr/#{camera_name}/#{relative}",
              init_uri: InitMap.init_uri_for_segment(config.dvr_root, camera_name, unix)
            }
          end)

        playlist =
          PlaylistBuilder.build_entries(
            playlist_entries,
            :live,
            config.segment_duration,
            media_sequence
          )

        conn
        |> put_resp_content_type("application/vnd.apple.mpegurl")
        |> put_resp_header("cache-control", "no-cache")
        |> send_resp(200, playlist)

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end
end
