defmodule SesameDvr.Web.SessionController do
  @moduledoc false

  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.PlaybackClientLimit
  alias SesameDvr.Web.WebRTCSessionStore

  def index(conn) do
    native_webrtc_sessions = FFmpegIngest.webrtc_sessions()

    ControllerHelpers.send_json(conn, 200, %{
      webrtc: %{
        sessions: WebRTCSessionStore.list(native_webrtc_sessions)
      },
      hls: %{
        activeTtlSeconds: HLSSessionStore.active_ttl_seconds(),
        sessions: HLSSessionStore.list()
      },
      playbackClients: PlaybackClientLimit.status(native_webrtc_sessions)
    })
  end
end
