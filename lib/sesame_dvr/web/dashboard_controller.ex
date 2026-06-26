defmodule SesameDvr.Web.DashboardController do
  @moduledoc false

  import Plug.Conn
  alias SesameDvr.Web.StaticAsset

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
    StaticAsset.send_no_cache(
      conn,
      "dashboard",
      filename,
      content_type,
      :dashboard_controller_asset
    )
  end
end
