defmodule SesameDvr.Boot do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Camera.Manager
  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Retention.StartupExpiredHourScan
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.LegacyGlobalCatalogMigration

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
    writable_roots = ArchiveStorage.writable_roots(config)

    cleanup_ingest_archive_benchmark_dirs(config)

    ensure_boot_storage!(
      :base,
      config,
      ArchiveStorage.ensure_base_dirs(config, writable_roots: writable_roots)
    )

    start_storage_catalog_audit(config)
    enqueue_startup_expired_hour_deletes(config)

    Enum.each(config.cameras, fn camera ->
      ensure_boot_storage!(
        {:camera, camera.name},
        config,
        ArchiveStorage.ensure_camera_dirs(config, camera.name, writable_roots: writable_roots)
      )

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

  defp ensure_boot_storage!(_scope, _config, :ok), do: :ok

  defp ensure_boot_storage!(scope, %Config{} = config, {:error, reason}) do
    message = storage_boot_failure_message(scope, config, reason)
    Logger.error(message)
    raise RuntimeError, message
  end

  defp storage_boot_failure_message(scope, %Config{} = config, {:mkdir_failed, path, reason}) do
    [
      "Sesame DVR storage boot failed: cannot create directory #{path}",
      "(reason=#{inspect(reason)}#{scope_context(scope)}#{volume_context(config, path)}).",
      "Check that the configured DVR/storage path is mounted at the expected location",
      "and writable by the sesame-dvr service user; verify owner, group, mode, and mount options."
    ]
    |> Enum.join(" ")
  end

  defp storage_boot_failure_message(scope, %Config{} = _config, reason) do
    "Sesame DVR storage boot failed#{scope_context(scope)}: #{inspect(reason)}"
  end

  defp scope_context(:base), do: ""
  defp scope_context({:camera, camera_name}), do: " camera=#{camera_name}"

  defp volume_context(%Config{} = config, path) do
    expanded_path = Path.expand(path)

    config
    |> Config.storage_volumes()
    |> Enum.find(fn volume ->
      expanded_root = Path.expand(volume.root)
      expanded_path == expanded_root or String.starts_with?(expanded_path, expanded_root <> "/")
    end)
    |> case do
      nil -> ""
      volume -> " volume=#{volume.id} root=#{volume.root}"
    end
  end

  defp start_storage_catalog_audit(%Config{} = config) do
    config
    |> Config.storage_volumes()
    |> Enum.filter(& &1.enabled)
    |> Enum.filter(&LegacyGlobalCatalogMigration.legacy_present?/1)
    |> Enum.each(&migrate_legacy_storage_catalog/1)

    :ok
  end

  defp enqueue_startup_expired_hour_deletes(%Config{} = config) do
    _report = StartupExpiredHourScan.enqueue_expired_hour_deletes(config)
    :ok
  rescue
    error ->
      EventLogStore.append(:warning, "Retention startup expired hour scan failed", %{
        source: "retention",
        event: "retention_startup_expired_hour_scan_failed",
        reason: Exception.message(error)
      })

      :ok
  catch
    kind, reason ->
      EventLogStore.append(:warning, "Retention startup expired hour scan failed", %{
        source: "retention",
        event: "retention_startup_expired_hour_scan_failed",
        reason: inspect({kind, reason})
      })

      :ok
  end

  defp cleanup_ingest_archive_benchmark_dirs(%Config{} = config) do
    case ArchiveStorage.cleanup_ingest_archive_benchmark_dirs(config) do
      :ok ->
        :ok

      {:error, reason} ->
        Logger.warning("Failed to cleanup ingest archive benchmark dirs: #{inspect(reason)}")
        :ok
    end
  end

  defp migrate_legacy_storage_catalog(volume) do
    case LegacyGlobalCatalogMigration.migrate_volume(volume, compression_level: 0) do
      {:ok, _report} ->
        :ok

      :ok ->
        :ok

      {:error, reason} ->
        EventLogStore.append(:warning, "Storage catalog migration failed", %{
          source: "storage",
          event: "storage_catalog_migration_failed",
          volumeId: volume.id,
          root: volume.root,
          reason: inspect(reason)
        })
    end
  rescue
    error ->
      EventLogStore.append(:warning, "Storage catalog migration failed", %{
        source: "storage",
        event: "storage_catalog_migration_failed",
        volumeId: volume.id,
        root: volume.root,
        reason: Exception.message(error)
      })
  end
end
