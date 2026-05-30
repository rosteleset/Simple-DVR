defmodule SesameDvr.Web.MetricsControllerTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Web.AdminPassword
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.ManagementToken
  alias SesameDvr.Web.Router

  setup do
    name = "metrics_cam_#{System.unique_integer([:positive])}"
    camera = %Camera{name: name, source: "rtsp://example.invalid/stream"}
    config = %Config{cameras: [camera], segment_duration: 4, live_window: 6}

    :sys.replace_state(Store, fn _old_state -> config end)
    DiskFlowMetrics.reset!()
    HLSSessionStore.clear()
    FFprobeStore.clear(name)

    now_ms = System.system_time(:millisecond)

    RuntimeState.put_status(name, %{
      enabled: true,
      running: true,
      restarting: false,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second),
      ingest_stats: %{
        bytesIn: 8192,
        packetsTotal: 12,
        videoPackets: 10,
        audioPackets: 2,
        skippedPackets: 1,
        lastPacketUnixMs: now_ms
      },
      runner_pid: self()
    })

    FFprobeStore.complete(name, camera.source, %{
      status: "ok",
      streams: [%{"codec_type" => "video", "codec_name" => "h264"}],
      format: %{"bit_rate" => "3128000"}
    })

    DiskFlowMetrics.record_archive_bytes(name, 1024, now_ms - 5_000)
    DiskFlowMetrics.record_input_retry(name)
    HLSSessionStore.track(conn(:get, "/#{name}/live.m3u8"), name, "live-playlist")

    on_exit(fn ->
      RuntimeState.clear_status(name)
      FFprobeStore.clear(name)
      DiskFlowMetrics.reset!()
      HLSSessionStore.clear()
    end)

    {:ok, camera: camera}
  end

  test "serves Flussonic-compatible OpenMetrics stream metrics", %{camera: camera} do
    conn = conn(:get, "/metrics") |> Router.call([])

    assert conn.status == 200

    assert get_resp_header(conn, "content-type") == [
             "application/openmetrics-text; version=1.0.0; charset=utf-8"
           ]

    body = conn.resp_body
    assert body =~ "# TYPE ts_delay gauge"
    assert body =~ "# TYPE stream_bitrate gauge"
    assert body =~ "# TYPE stream_bytes_in counter"
    assert body =~ "# TYPE stream_input_retries counter"
    assert body =~ "# TYPE stream_online_clients gauge"
    assert body =~ "# TYPE play_bytes counter"
    assert body =~ "# EOF\n"

    assert body =~
             ~r/stream_bitrate\{name="#{camera.name}",server_id="[^"]+"\} 3128000/

    assert body =~
             ~r/stream_bytes_in\{name="#{camera.name}",server_id="[^"]+"\} 8192/

    assert body =~
             ~r/stream_input_retries\{name="#{camera.name}",server_id="[^"]+"\} 1/

    assert body =~
             ~r/stream_online_clients\{name="#{camera.name}",server_id="[^"]+"\} 1/

    assert body =~
             ~r/sesame_dvr_stream_input_packets_total\{name="#{camera.name}",server_id="[^"]+"\} 12/
  end

  test "returns not found when metrics endpoint is disabled" do
    :sys.replace_state(Store, fn config -> %{config | metrics_auth_mode: "disabled"} end)

    conn = conn(:get, "/metrics") |> Router.call([])

    assert conn.status == 404
    assert conn.resp_body == "Not Found\n"
  end

  test "supports bearer auth for metrics", %{camera: camera} do
    token = "metrics-token"

    :sys.replace_state(Store, fn config ->
      %{
        config
        | metrics_auth_mode: "bearer",
          metrics_bearer_token_hash: ManagementToken.hash_token(token)
      }
    end)

    assert conn(:get, "/metrics") |> Router.call([]) |> Map.fetch!(:status) == 401

    denied =
      conn(:get, "/metrics")
      |> put_req_header("authorization", "Bearer wrong")
      |> Router.call([])

    assert denied.status == 401

    allowed =
      conn(:get, "/metrics")
      |> put_req_header("authorization", "Bearer #{token}")
      |> Router.call([])

    assert allowed.status == 200
    assert allowed.resp_body =~ ~r/stream_bytes_in\{name="#{camera.name}",server_id="[^"]+"\}/
  end

  test "supports basic auth for metrics" do
    :sys.replace_state(Store, fn config ->
      %{
        config
        | metrics_auth_mode: "basic",
          metrics_basic_username: "prometheus",
          metrics_basic_password_hash: AdminPassword.hash_password("metrics-password")
      }
    end)

    assert conn(:get, "/metrics") |> Router.call([]) |> Map.fetch!(:status) == 401

    allowed =
      conn(:get, "/metrics")
      |> put_req_header(
        "authorization",
        "Basic " <> Base.encode64("prometheus:metrics-password")
      )
      |> Router.call([])

    assert allowed.status == 200
  end
end
