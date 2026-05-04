defmodule SesameDvr.Web.SessionController do
  @moduledoc false

  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.WebRTCSessionStore

  def index(conn) do
    ControllerHelpers.send_json(conn, 200, %{
      webrtc: %{
        sessions: WebRTCSessionStore.list(FFmpegIngest.webrtc_sessions())
      },
      hls: %{
        activeTtlSeconds: HLSSessionStore.active_ttl_seconds(),
        sessions: HLSSessionStore.list()
      }
    })
  end
end
