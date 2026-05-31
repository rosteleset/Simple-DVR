defmodule SesameDvr.Web.PlaybackClientLimitTest do
  use ExUnit.Case, async: false

  import Plug.Test

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.PlaybackClientLimit
  alias SesameDvr.Web.WebRTCSessionStore

  setup do
    old_webrtc_sessions_fun = Application.get_env(:sesame_dvr, :webrtc_sessions_fun)
    old_config = Store.get()

    HLSSessionStore.clear()
    WebRTCSessionStore.clear()

    on_exit(fn ->
      HLSSessionStore.clear()
      WebRTCSessionStore.clear()
      restore_env(:webrtc_sessions_fun, old_webrtc_sessions_fun)
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    :ok
  end

  test "status counts the same browser once across HLS and WebRTC" do
    conn =
      conn(:get, "/cam1/live.m3u8")
      |> Plug.Conn.put_req_header("x-forwarded-for", "198.51.100.20")
      |> Plug.Conn.put_req_header("user-agent", "same-browser")

    HLSSessionStore.track(conn, "cam1", "live-playlist")
    WebRTCSessionStore.track(conn, "cam1", "rtc-1")

    Application.put_env(:sesame_dvr, :webrtc_sessions_fun, fn ->
      [native_webrtc_session("rtc-1")]
    end)

    assert %{
             hls: 1,
             identity: "ip_user_agent",
             total: 1,
             webrtc: 1
           } = PlaybackClientLimit.status()
  end

  test "backup failover streams are excluded from playback client accounting" do
    backup_name = "cam-backup"

    :sys.replace_state(Store, fn _state ->
      %Config{
        cameras: [
          %Camera{
            name: backup_name,
            source: "rtsp://example.invalid/backup",
            failover: %Camera.Failover{mode: "backup"}
          }
        ]
      }
    end)

    conn =
      conn(:get, "/#{backup_name}/live.m3u8")
      |> Plug.Conn.put_req_header("x-forwarded-for", "198.51.100.21")
      |> Plug.Conn.put_req_header("user-agent", "service-client")

    HLSSessionStore.track(conn, backup_name, "live-playlist")
    WebRTCSessionStore.track(conn, backup_name, "rtc-backup")

    Application.put_env(:sesame_dvr, :webrtc_sessions_fun, fn ->
      [native_webrtc_session("rtc-backup", backup_name)]
    end)

    assert %{
             hls: 0,
             total: 0,
             webrtc: 0
           } = PlaybackClientLimit.status()
  end

  defp native_webrtc_session(id, stream \\ "cam1") do
    %{
      id: id,
      stream: stream,
      createdUnixMs: 0,
      ageMs: 1_000,
      closed: false,
      samplePlanKey: "",
      samplePlanAnchorBacked: false
    }
  end

  defp restore_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_env(key, value), do: Application.put_env(:sesame_dvr, key, value)
end
