defmodule SimpleMediaServer.Web.SessionController do
  @moduledoc false

  alias SimpleMediaServer.Native.FFmpegIngest
  alias SimpleMediaServer.Web.ControllerHelpers
  alias SimpleMediaServer.Web.HLSSessionStore
  alias SimpleMediaServer.Web.WebRTCSessionStore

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
