defmodule SesameDvr.Boot do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Camera.Manager
  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Storage.CatalogAudit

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
    start_storage_catalog_audit(config)

    Enum.each(config.cameras, fn camera ->
      :ok = File.mkdir_p(Config.segment_camera_path(config, camera.name))
      :ok = File.mkdir_p(Config.preview_camera_path(config, camera.name))
      log_start_result(camera.name, Manager.ensure_started(camera))
    end)

    enabled_count = Enum.count(config.cameras, & &1.enabled)

    Logger.info(
      "SesameDvr boot completed for #{length(config.cameras)} cameras " <>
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

  defp log_start_result(_camera_name, :ok), do: :ok

  defp log_start_result(camera_name, {:error, reason}) do
    EventLogStore.append(
      :warning,
      "Camera runtime not started during boot: #{camera_name}",
      %{
        source: "boot",
        event: "camera_runtime_boot_start_blocked",
        camera: camera_name,
        reason: inspect(reason)
      }
    )
  end

  defp start_storage_catalog_audit(%Config{storage: nil}), do: :ok

  defp start_storage_catalog_audit(%Config{} = config) do
    case CatalogAudit.start_async(config) do
      {:ok, _pid} ->
        :ok

      :ok ->
        :ok

      {:error, reason} ->
        EventLogStore.append(:warning, "Storage catalog audit was not started", %{
          source: "storage",
          event: "storage_catalog_audit_start_failed",
          reason: inspect(reason)
        })
    end
  end
end
