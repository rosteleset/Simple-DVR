defmodule SimpleMediaServer.Boot do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Camera.Manager
  alias SimpleMediaServer.Config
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
    :ok = File.mkdir_p(Config.segments_root(config))
    :ok = File.mkdir_p(Config.previews_root(config))

    Enum.each(config.cameras, fn camera ->
      :ok = File.mkdir_p(Config.segment_camera_path(config, camera.name))
      :ok = File.mkdir_p(Config.preview_camera_path(config, camera.name))
      :ok = Manager.ensure_started(camera)
    end)

    enabled_count = Enum.count(config.cameras, & &1.enabled)

    Logger.info(
      "SimpleMediaServer boot completed for #{length(config.cameras)} cameras " <>
        "(#{enabled_count} enabled)"
    )

    EventLogStore.append(
      :info,
      "Sesame DVR boot completed for #{length(config.cameras)} cameras (#{enabled_count} enabled)",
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
