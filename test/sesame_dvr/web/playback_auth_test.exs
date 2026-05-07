defmodule SesameDvr.Web.PlaybackAuthTest do
  use ExUnit.Case, async: true

  import Plug.Test

  alias SesameDvr.Config.Camera
  alias SesameDvr.Web.PlaybackAuth

  test "builds Flussonic-compatible auth backend parameters with placeholders" do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid", auth_mode: "authBackend"}

    conn =
      conn(:get, "/cam1/live.m3u8?token=user-token")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Map.put(:host, "video.example.test")
      |> Plug.Conn.put_req_header("user-agent", "test-player")
      |> Plug.Conn.put_req_header("referer", "https://example.test/page")

    params = PlaybackAuth.auth_backend_params(conn, camera, "hls", false)

    assert params["name"] == "cam1"
    assert params["proto"] == "hls"
    assert params["ip"] == "203.0.113.10"
    assert params["request_type"] == "new_session"
    assert params["request_number"] == "0"
    assert params["stream_clients"] == "NonAvailable"
    assert params["total_clients"] == "NonAvailable"
    assert params["token"] == "user-token"
    assert params["duration"] == "NonAvailable"
    assert params["bytes"] == "NonAvailable"
    assert params["qs"] == "token=user-token"
    assert params["dvr"] == "false"
    assert params["user_agent"] == "test-player"
    assert params["referer"] == "https://example.test/page"
    assert params["host"] == "video.example.test"
    assert params["session_id"] =~ ~r/^[a-f0-9-]{36}$/
  end

  test "rejects unknown playback auth mode" do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid", auth_mode: "unexpected"}
    conn = conn(:get, "/cam1/live.m3u8")

    assert {:error, ^conn, 403, "Forbidden"} = PlaybackAuth.authorize(conn, camera, "hls", false)
  end
end
