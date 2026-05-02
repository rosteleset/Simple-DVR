defmodule SimpleMediaServer.Web.AdminController do
  @moduledoc false

  import Plug.Conn

  @assets %{
    "app.js" => "application/javascript",
    "brand-mark.svg" => "image/svg+xml",
    "favicon.svg" => "image/svg+xml",
    "icons.svg" => "image/svg+xml",
    "logo.svg" => "image/svg+xml",
    "timeline.js" => "application/javascript",
    "styles.css" => "text/css"
  }

  def index(conn) do
    serve_file(conn, "index.html", "text/html")
  end

  def asset(conn, filename) do
    case Map.fetch(@assets, filename) do
      {:ok, content_type} -> serve_file(conn, filename, content_type)
      :error -> send_resp(conn, 404, "Not found")
    end
  end

  defp serve_file(conn, filename, content_type) do
    path = Application.app_dir(:simple_media_server, Path.join(["priv", "admin", filename]))

    if File.regular?(path) do
      conn
      |> put_resp_content_type(content_type)
      |> put_resp_header("cache-control", "no-cache")
      |> send_file(200, path)
    else
      send_resp(conn, 404, "Not found")
    end
  end
end
