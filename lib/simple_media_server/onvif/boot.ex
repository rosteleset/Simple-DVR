defmodule SimpleMediaServer.Onvif.Boot do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Onvif

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(state) do
    send(self(), :boot)
    {:ok, state}
  end

  @impl true
  def handle_info(:boot, state) do
    _ = Store.reload()

    results = Onvif.start_configured_event_collectors()
    started = Enum.count(results, & &1.ok)
    failed = length(results) - started

    Logger.info(
      "SimpleDVR ONVIF boot completed: #{started} event collectors started, #{failed} failed"
    )

    EventLogStore.append(:info, "SimpleDVR ONVIF boot completed", %{
      source: "onvif",
      event: "onvif_boot_completed",
      onvifEventCollectors: started,
      onvifEventCollectorFailures: failed
    })

    {:noreply, state}
  end
end
