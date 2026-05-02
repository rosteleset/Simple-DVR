defmodule SimpleMediaServer.Web.StatusController do
  @moduledoc false

  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.Onvif
  alias SimpleMediaServer.Profiling
  alias SimpleMediaServer.Web.ControllerHelpers
  alias SimpleMediaServer.Web.PlaybackAuth

  def show(conn, camera_name) do
    Profiling.span("web.status_controller.show", %{camera: camera_name}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, _config, _camera} ->
          ranges = SegmentIndex.ranges(camera_name)

          if is_nil(ranges) do
            Plug.Conn.send_resp(conn, 404, "No segments")
          else
            ControllerHelpers.send_json(conn, 200, [
              %{
                stream: camera_name,
                ranges: ranges
              }
            ])
          end

        :error ->
          ControllerHelpers.send_json(conn, 404, %{error: "Camera not found"})
      end
    end)
  end

  def motion_events(conn, camera_name) do
    Profiling.span("web.status_controller.motion_events", %{camera: camera_name}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, _config, camera} ->
          with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", true) do
            conn =
              Plug.Conn.fetch_query_params(conn)

            ControllerHelpers.send_json(
              conn,
              200,
              Onvif.motion_timeline_for_stream(camera_name, conn.params)
            )
          else
            {:error, conn, status, body} -> Plug.Conn.send_resp(conn, status, body)
          end

        :error ->
          ControllerHelpers.send_json(conn, 404, %{error: "Camera not found"})
      end
    end)
  end
end
