defmodule SimpleMediaServer.Web.StatusController do
  @moduledoc false

  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.Web.ControllerHelpers

  def show(conn, camera_name) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, _camera} ->
        snapshot = SegmentIndex.snapshot(camera_name)

        if is_nil(snapshot.ranges) do
          Plug.Conn.send_resp(conn, 404, "No segments")
        else
          ControllerHelpers.send_json(conn, 200, [
            %{
              stream: camera_name,
              ranges: snapshot.ranges
            }
          ])
        end

      :error ->
        ControllerHelpers.send_json(conn, 404, %{error: "Camera not found"})
    end
  end
end
