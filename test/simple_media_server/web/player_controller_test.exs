defmodule SimpleMediaServer.Web.PlayerControllerTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.Web.Router

  setup do
    config = %Config{
      dvr_root: Path.join(System.tmp_dir!(), "sms_player_#{System.unique_integer([:positive])}"),
      cameras: [
        %Camera{name: "cam1", source: "rtsp://example.invalid/stream", retention_days: 1}
      ]
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    :ok
  end

  test "serves user embed player shell" do
    conn = conn(:get, "/cam1/embed.html?dvr=true") |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["text/html; charset=utf-8"]
    assert conn.resp_body =~ "Simple DVR Player"
    assert conn.resp_body =~ ~s(id="player-video")
    assert conn.resp_body =~ ~s(id="preview-canvas")
    assert conn.resp_body =~ ~s(id="timeline-selection")
    assert conn.resp_body =~ ~s(id="selection-start")
    assert conn.resp_body =~ ~s(id="selection-end")
    assert conn.resp_body =~ "/player/app.js"
    assert conn.resp_body =~ "/player/styles.css"
  end

  test "serves user player assets" do
    js_conn = conn(:get, "/player/app.js") |> Router.call([])
    css_conn = conn(:get, "/player/styles.css") |> Router.call([])

    assert js_conn.status == 200
    assert get_resp_header(js_conn, "content-type") == ["application/javascript; charset=utf-8"]
    assert js_conn.resp_body =~ "playArchiveAt"
    assert js_conn.resp_body =~ "recording_status.json"
    assert js_conn.resp_body =~ "withPlaybackToken"
    assert js_conn.resp_body =~ "updateExportSelection"
    assert js_conn.resp_body =~ "formatDuration"
    assert js_conn.resp_body =~ "loadInitialPreview"
    assert js_conn.resp_body =~ "/preview.jpg"

    assert css_conn.status == 200
    assert get_resp_header(css_conn, "content-type") == ["text/css; charset=utf-8"]
    assert css_conn.resp_body =~ ".timeline"
    assert css_conn.resp_body =~ ".timeline-selection"
    assert css_conn.resp_body =~ ".timeline-handle"
    assert css_conn.resp_body =~ ".center-play"
    assert css_conn.resp_body =~ ".preview-canvas.is-visible"
  end

  test "requires playback auth for static-token embed player" do
    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: "cam1"} = camera -> %{camera | auth_mode: "static", auth_token: "secret-token"}
          camera -> camera
        end)

      %{config | cameras: updated_cameras}
    end)

    denied_conn = conn(:get, "/cam1/embed.html?dvr=true") |> Router.call([])
    allowed_conn = conn(:get, "/cam1/embed.html?dvr=true&token=secret-token") |> Router.call([])

    assert denied_conn.status == 403
    assert allowed_conn.status == 200
  end

  test "returns 404 for missing camera embed player" do
    conn = conn(:get, "/missing/embed.html") |> Router.call([])

    assert conn.status == 404
  end
end
