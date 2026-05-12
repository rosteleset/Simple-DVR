defmodule SesameDvr.Web.OnvifRuntimeRouter do
  @moduledoc false

  use Plug.Router

  import Plug.Conn

  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.LogController
  alias SesameDvr.Web.OnvifController
  alias SesameDvr.Web.SystemController

  plug(Plug.Head)
  plug(SesameDvr.Web.ManagementAuth)
  plug(:maybe_authorize_onvif_license)
  plug(:match)
  plug(:dispatch)

  get "/api/onvif/events/subscriptions" do
    OnvifController.event_collectors(conn)
  end

  get "/api/logs" do
    LogController.index(conn)
  end

  get "/api/system/beam_profile" do
    SystemController.beam_profile(conn)
  end

  get "/api/onvif/devices/:id/events/status" do
    OnvifController.event_status(conn, id)
  end

  post "/api/onvif/runtime/config/reload" do
    OnvifController.reload_runtime_config(conn)
  end

  post "/api/onvif/runtime/devices/:id/events/subscribe" do
    OnvifController.subscribe_events_runtime(conn, id)
  end

  post "/api/onvif/runtime/devices/:id/events/unsubscribe" do
    OnvifController.unsubscribe_events_runtime(conn, id)
  end

  defp maybe_authorize_onvif_license(%Plug.Conn{path_info: ["api", "onvif" | _]} = conn, _opts) do
    case ControllerHelpers.authorize_license(conn, ["onvif"]) do
      {:ok, conn} ->
        conn

      {:error, conn, status, message} ->
        conn
        |> send_resp(status, message)
        |> halt()
    end
  end

  defp maybe_authorize_onvif_license(conn, _opts), do: conn

  match _ do
    conn
    |> ControllerHelpers.send_json(404, %{error: "not_found"})
    |> halt()
  end
end
