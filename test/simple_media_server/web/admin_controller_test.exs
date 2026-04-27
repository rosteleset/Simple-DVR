defmodule SimpleMediaServer.Web.AdminControllerTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test

  alias SimpleMediaServer.Web.Router

  test "serves admin panel shell" do
    conn = conn(:get, "/admin") |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["text/html; charset=utf-8"]
    assert conn.resp_body =~ "Simple DVR"
    assert conn.resp_body =~ "/admin/app.js"
    assert conn.resp_body =~ "WHEP base URL"
    assert conn.resp_body =~ ~s(aria-label="Новый поток")
    assert conn.resp_body =~ "Поиск по имени или URL"
    assert conn.resp_body =~ "API методы выбранного потока"
  end

  test "serves admin assets" do
    js_conn = conn(:get, "/admin/app.js") |> Router.call([])
    css_conn = conn(:get, "/admin/styles.css") |> Router.call([])

    assert js_conn.status == 200
    assert get_resp_header(js_conn, "content-type") == ["application/javascript; charset=utf-8"]
    assert js_conn.resp_body =~ "api/streams"
    assert js_conn.resp_body =~ "simple-dvr-whep-base"
    assert js_conn.resp_body =~ "applyQueryToken"
    assert js_conn.resp_body =~ "archiveSelectionStream"
    assert js_conn.resp_body =~ "filteredStreams"
    assert js_conn.resp_body =~ "apiGroups"
    assert js_conn.resp_body =~ "copyToClipboard"

    assert css_conn.status == 200
    assert get_resp_header(css_conn, "content-type") == ["text/css; charset=utf-8"]
    assert css_conn.resp_body =~ ".timeline"
    assert css_conn.resp_body =~ ".api-row"
  end
end
