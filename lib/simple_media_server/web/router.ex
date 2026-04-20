defmodule SimpleMediaServer.Web.Router do
  @moduledoc false

  use Plug.Router

  import Plug.Conn

  alias SimpleMediaServer.Web.ArchiveController
  alias SimpleMediaServer.Web.LiveController
  alias SimpleMediaServer.Web.PreviewController
  alias SimpleMediaServer.Web.StatusController

  @live_aliases MapSet.new([
                  "live.m3u8",
                  "index.m3u8",
                  "video.m3u8",
                  "live.fmp4.m3u8",
                  "index.fmp4.m3u8",
                  "video.fmp4.m3u8"
                ])

  plug(Plug.Logger)
  plug(Plug.Head)
  plug(:match)
  plug(:dispatch)

  get "/dvr/*path_parts" do
    dvr_root = SimpleMediaServer.Config.Store.get().dvr_root
    requested = Path.join(path_parts)
    full_path = Path.expand(Path.join(dvr_root, requested))
    expanded_root = Path.expand(dvr_root)

    cond do
      not inside_root?(full_path, expanded_root) ->
        send_resp(conn, 404, "Not found")

      not File.exists?(full_path) ->
        send_resp(conn, 404, "Not found")

      File.regular?(full_path) ->
        conn
        |> put_resp_header("cache-control", "no-cache")
        |> send_file(200, full_path)

      true ->
        send_resp(conn, 404, "Not found")
    end
  end

  get "/:camera/dvr.m3u8" do
    conn = fetch_query_params(conn)
    ArchiveController.playlist_from_query(conn, camera, conn.params)
  end

  get "/:camera/recording_status.json" do
    StatusController.show(conn, camera)
  end

  get "/:camera/preview.mp4" do
    PreviewController.latest(conn, camera)
  end

  get "/:camera/:year/:month/:day/:hour/:minute/:resource" do
    PreviewController.show(conn, camera, year, month, day, hour, minute, resource)
  end

  get "/:camera/:resource" do
    cond do
      MapSet.member?(@live_aliases, resource) ->
        LiveController.show(conn, camera)

      String.starts_with?(resource, "index-") ->
        ArchiveController.playlist_from_resource(conn, camera, resource)

      String.starts_with?(resource, "archive-") ->
        ArchiveController.export_mp4(conn, camera, resource)

      true ->
        send_resp(conn, 404, "Not found")
    end
  end

  match _ do
    send_resp(conn, 404, "Not found")
  end

  defp inside_root?(full_path, expanded_root) do
    full_path == expanded_root or String.starts_with?(full_path, expanded_root <> "/")
  end
end
