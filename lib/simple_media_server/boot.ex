defmodule SimpleMediaServer.Boot do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Camera.Manager
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.EventLogStore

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
    config = Store.get()

    :ok = File.mkdir_p(config.dvr_root)

    Enum.each(config.cameras, fn camera ->
      :ok = File.mkdir_p(Path.join(config.dvr_root, camera.name))
      :ok = Manager.ensure_started(camera)
    end)

    enabled_count = Enum.count(config.cameras, & &1.enabled)

    Logger.info(
      "SimpleMediaServer boot completed for #{length(config.cameras)} cameras " <>
        "(#{enabled_count} enabled)"
    )

    EventLogStore.append(
      :info,
      "SimpleDVR boot completed for #{length(config.cameras)} cameras (#{enabled_count} enabled)",
      %{
        source: "boot",
        event: "boot_completed",
        cameras: length(config.cameras),
        enabled: enabled_count
      }
    )

    {:noreply, state}
  end
end
