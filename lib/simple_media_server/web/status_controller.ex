defmodule SimpleMediaServer.Web.StatusController do
  @moduledoc false

  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.Profiling
  alias SimpleMediaServer.Web.ControllerHelpers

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
end
