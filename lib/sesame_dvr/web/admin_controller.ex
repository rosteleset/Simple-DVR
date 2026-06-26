defmodule SesameDvr.Web.AdminController do
  @moduledoc false

  import Plug.Conn
  alias SesameDvr.Web.StaticAsset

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
    StaticAsset.send_no_cache(conn, "admin", filename, content_type, :admin_controller_asset)
  end
end
