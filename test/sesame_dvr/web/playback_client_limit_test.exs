defmodule SesameDvr.Web.PlaybackClientLimitTest do
  use ExUnit.Case, async: false

  import Plug.Test

  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.PlaybackClientLimit
  alias SesameDvr.Web.WebRTCSessionStore

  setup do
    old_webrtc_sessions_fun = Application.get_env(:sesame_dvr, :webrtc_sessions_fun)

    HLSSessionStore.clear()
    WebRTCSessionStore.clear()

    on_exit(fn ->
      HLSSessionStore.clear()
      WebRTCSessionStore.clear()
      restore_env(:webrtc_sessions_fun, old_webrtc_sessions_fun)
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

  defp native_webrtc_session(id) do
    %{
      id: id,
      stream: "cam1",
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
