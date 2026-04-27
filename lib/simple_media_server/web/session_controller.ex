defmodule SimpleMediaServer.Web.SessionController do
  @moduledoc false

  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.SRS.Client, as: SRSClient
  alias SimpleMediaServer.Web.ControllerHelpers
  alias SimpleMediaServer.Web.HLSSessionStore

  def index(conn) do
    config = Store.get()

    ControllerHelpers.send_json(conn, 200, %{
      srs: srs_sessions(config),
      hls: %{
        activeTtlSeconds: HLSSessionStore.active_ttl_seconds(),
        sessions: HLSSessionStore.list()
      }
    })
  end

  defp srs_sessions(config) do
    if srs_used?(config) do
      case SRSClient.list_clients(
             config.srs_api_url,
             config.srs_stream_monitor_request_timeout_ms
           ) do
        {:ok, sessions} ->
          %{
            sessions: SRSClient.playback_sessions(sessions),
            hiddenPublishers: SRSClient.publisher_session_count(sessions),
            error: nil
          }

        {:error, reason} ->
          %{sessions: [], hiddenPublishers: 0, error: inspect(reason)}
      end
    else
      %{sessions: [], hiddenPublishers: 0, error: nil}
    end
  end

  defp srs_used?(config) do
    Enum.any?(config.cameras, &is_binary(&1.rtmp_push_url))
  end
end
