defmodule SimpleMediaServer.Web.ControllerHelpers do
  @moduledoc false

  import Plug.Conn

  alias SimpleMediaServer.Config.Store

  def fetch_camera(camera_name) do
    config = Store.get()

    case Store.fetch_camera(camera_name) do
      {:ok, camera} -> {:ok, config, camera}
      :error -> :error
    end
  end

  def send_json(conn, status, body) do
    json = Jason.encode!(body)

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, json)
  end
end
