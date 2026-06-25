defmodule SesameDvr.Web.DashboardController do
  @moduledoc false

  import Plug.Conn
  alias SesameDvr.HotPatch
  alias SesameDvr.Storage.RawFileIO

  @assets %{
    "app.js" => "application/javascript",
    "styles.css" => "text/css"
  }

  def index(conn) do
    target =
      case conn.query_string do
        "" -> "/admin#dashboard"
        query_string -> "/admin?#{query_string}#dashboard"
      end

    conn
    |> put_resp_header("location", target)
    |> send_resp(302, "")
  end

  def asset(conn, filename) do
    case Map.fetch(@assets, filename) do
      {:ok, content_type} -> serve_file(conn, filename, content_type)
      :error -> send_resp(conn, 404, "Not found")
    end
  end

  defp serve_file(conn, filename, content_type) do
    path = HotPatch.static_asset_path("dashboard", filename)

    if RawFileIO.regular?(path, source: :dashboard_controller_asset_regular) do
      conn
      |> put_resp_content_type(content_type)
      |> put_resp_header("cache-control", "no-cache")
      |> send_file(200, path)
    else
      send_resp(conn, 404, "Not found")
    end
  end
end
