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

  match _ do
    conn
    |> ControllerHelpers.send_json(404, %{error: "not_found"})
    |> halt()
  end
end
