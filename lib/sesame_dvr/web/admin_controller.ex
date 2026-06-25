defmodule SesameDvr.Web.AdminController do
  @moduledoc false

  import Plug.Conn
  alias SesameDvr.HotPatch
  alias SesameDvr.Storage.RawFileIO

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

  def status_icon(conn, variant, filename) when variant in ["plain", "tile"] do
    if Regex.match?(~r/\A[a-z0-9-]+\.svg\z/, filename) do
      serve_file(conn, Path.join(["status-icons", variant, filename]), "image/svg+xml")
    else
      send_resp(conn, 404, "Not found")
    end
  end

  def status_icon(conn, _variant, _filename), do: send_resp(conn, 404, "Not found")

  defp serve_file(conn, filename, content_type) do
    path = HotPatch.static_asset_path("admin", filename)

    if RawFileIO.regular?(path, source: :admin_controller_asset_regular) do
      conn
      |> put_resp_content_type(content_type)
      |> put_resp_header("cache-control", "no-cache")
      |> send_file(200, path)
    else
      send_resp(conn, 404, "Not found")
    end
  end
end
