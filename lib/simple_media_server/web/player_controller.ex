defmodule SimpleMediaServer.Web.PlayerController do
  @moduledoc false

  import Plug.Conn

  alias SimpleMediaServer.Web.ControllerHelpers
  alias SimpleMediaServer.Web.PlaybackAuth

  @assets %{
    "app.js" => "application/javascript",
    "styles.css" => "text/css"
  }

  def index(conn, camera_name) do
    dvr? =
      conn
      |> fetch_query_params()
      |> Map.get(:params)
      |> Map.get("dvr", "true")
      |> String.downcase()
      |> dvr_enabled?()

    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", dvr?) do
          serve_file(conn, "index.html", "text/html")
        else
          {:error, conn, status, body} -> send_resp(conn, status, body)
        end

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  def asset(conn, filename) do
    case Map.fetch(@assets, filename) do
      {:ok, content_type} -> serve_file(conn, filename, content_type)
      :error -> send_resp(conn, 404, "Not found")
    end
  end

  defp serve_file(conn, filename, content_type) do
    path = Application.app_dir(:simple_media_server, Path.join(["priv", "player", filename]))

    if File.regular?(path) do
      conn
      |> put_resp_content_type(content_type)
      |> put_resp_header("cache-control", "no-cache")
      |> send_file(200, path)
    else
      send_resp(conn, 404, "Not found")
    end
  end

  defp dvr_enabled?("false"), do: false
  defp dvr_enabled?("0"), do: false
  defp dvr_enabled?("no"), do: false
  defp dvr_enabled?("off"), do: false
  defp dvr_enabled?(_value), do: true
end
