defmodule SimpleMediaServer.Onvif.Boot do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Onvif

  @compact_memory_threshold_bytes 1_000_000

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
      "Sesame DVR ONVIF boot completed: #{started} event collectors started, #{failed} failed"
    )

    EventLogStore.append(:info, "Sesame DVR ONVIF boot completed", %{
      source: "onvif",
      event: "onvif_boot_completed",
      onvifEventCollectors: started,
      onvifEventCollectorFailures: failed
    })

    if large_process_heap?() do
      {:noreply, state, :hibernate}
    else
      {:noreply, state}
    end
  end

  defp large_process_heap? do
    case Process.info(self(), :memory) do
      {:memory, bytes} when bytes >= @compact_memory_threshold_bytes -> true
      _other -> false
    end
  end
end
