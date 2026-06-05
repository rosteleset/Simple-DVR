defmodule SesameDvr.Application do
  @moduledoc false

  use Application

  require Logger

  @impl true
  def start(_type, _args) do
    SesameDvr.License.check_startup!()
    configure_logger()

    role = SesameDvr.runtime_role()

    Logger.info("Starting Sesame DVR role=#{role}")

    base_children = [
      {SesameDvr.Config.Store, []},
      {SesameDvr.LicenseGuard, []},
      {SesameDvr.EventLogStore, []},
      {Registry, keys: :unique, name: SesameDvr.Registry}
    ]

    children =
      base_children ++ role_children(role) ++ runtime_children(role)

    opts = [strategy: :one_for_one, name: SesameDvr.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp role_children(:onvif) do
    onvif_children()
  end

  defp role_children(:dvr) do
    [{SesameDvr.Onvif.EventStore, []} | dvr_children()]
  end

  defp role_children(:all) do
    onvif_children() ++ dvr_children()
  end

  defp dvr_children do
    [
      {SesameDvr.Camera.RuntimeState, []},
      {SesameDvr.Camera.FFmpegStartGate, []},
      {SesameDvr.Camera.FFmpegLogStore, []},
      {SesameDvr.Camera.FFprobeStore, []},
      {SesameDvr.EdgeAgents.AuthRateLimiter, []},
      {SesameDvr.EdgeAgents.Registry, []},
      {SesameDvr.EdgeAgents.PublishTokens, []},
      {SesameDvr.Ingest.PushSessionRegistry, []},
      {SesameDvr.Ingest.SrtRouter, []},
      {SesameDvr.SystemMetricsHistory, []},
      {SesameDvr.StreamBitrateHistory, []},
      {SesameDvr.Streams.BulkJobStore, []},
      {SesameDvr.Web.HLSSessionStore, []},
      {SesameDvr.Web.HLSLiveRewriteStore, []},
      {SesameDvr.Web.WebRTCSessionStore, []},
      {SesameDvr.Web.PlaybackAuthCache, []},
      {SesameDvr.Web.PlaybackWarningThrottle, []},
      {SesameDvr.Failover.EventStore, []},
      {SesameDvr.ReconciliationProfiler, []},
      {SesameDvr.Archive.Orphans, []},
      {SesameDvr.Storage.VolumeManager, []},
      {SesameDvr.Storage.VolumeIndexCache, []},
      {SesameDvr.Timelapse.Cache, []},
      {SesameDvr.Storage.PreviewIndexCache, []},
      {SesameDvr.Storage.CatalogJobStore, []},
      index_wal_child(),
      index_wal_compactor_child(),
      {SesameDvr.Ingest.ArchiveCommitQueue, []},
      {SesameDvr.Ingest.ArchiveCacheDropQueue, []},
      {SesameDvr.Ingest.ArchiveTargetBroker, []},
      {SesameDvr.Ingest.ArchiveCatalogQueue, []},
      {SesameDvr.Ingest.ArchiveIndexQueue, []},
      {SesameDvr.Retention.DeleteQueue, []},
      {SesameDvr.Retention.IndexMutationQueue, []},
      {DynamicSupervisor, strategy: :one_for_one, name: SesameDvr.SegmentIndexDynamicSupervisor},
      {DynamicSupervisor, strategy: :one_for_one, name: SesameDvr.CameraDynamicSupervisor},
      {Task.Supervisor, name: SesameDvr.RetentionTaskSupervisor},
      {Task.Supervisor, name: SesameDvr.BulkTaskSupervisor},
      {Task.Supervisor, name: SesameDvr.ArchiveTaskSupervisor},
      {SesameDvr.Storage.CatalogRepairQueue, []},
      {Task.Supervisor, name: SesameDvr.PreviewTaskSupervisor},
      {Task.Supervisor, name: SesameDvr.FFprobeTaskSupervisor}
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp index_wal_child do
    if index_wal_enabled?() do
      {SesameDvr.Storage.IndexWal,
       [
         maintain_overlay: index_wal_maintain_overlay_enabled?(),
         startup_max_overlay_heap_bytes: index_wal_startup_max_overlay_heap_bytes(),
         refresh_max_overlay_heap_bytes: index_wal_refresh_max_overlay_heap_bytes()
       ]}
    else
      nil
    end
  end

  defp index_wal_compactor_child do
    if index_wal_enabled?() and index_wal_compactor_enabled?() do
      {SesameDvr.Storage.IndexWal.CompactorWorker,
       [refresh_overlay: index_wal_compactor_refresh_overlay_enabled?()]}
    else
      nil
    end
  end

  defp index_wal_enabled? do
    Application.get_env(:sesame_dvr, :index_wal_enabled, false) == true or
      env_truthy?("SESAME_DVR_INDEX_WAL_ENABLED")
  end

  defp index_wal_compactor_enabled? do
    Application.get_env(:sesame_dvr, :index_wal_compactor_enabled, false) == true or
      env_truthy?("SESAME_DVR_INDEX_WAL_COMPACTOR_ENABLED")
  end

  defp index_wal_read_overlay_enabled? do
    Application.get_env(:sesame_dvr, :index_wal_read_overlay, false) == true or
      env_truthy?("SESAME_DVR_INDEX_WAL_READ_OVERLAY")
  end

  defp index_wal_maintain_overlay_enabled? do
    app_or_env_bool(
      :index_wal_maintain_overlay,
      "SESAME_DVR_INDEX_WAL_MAINTAIN_OVERLAY",
      index_wal_read_overlay_enabled?()
    )
  end

  defp index_wal_compactor_refresh_overlay_enabled? do
    app_or_env_bool(
      :index_wal_compactor_refresh_overlay,
      "SESAME_DVR_INDEX_WAL_COMPACTOR_REFRESH_OVERLAY",
      index_wal_read_overlay_enabled?()
    )
  end

  defp index_wal_startup_max_overlay_heap_bytes do
    app_or_env_int(
      :index_wal_startup_max_overlay_heap_bytes,
      "SESAME_DVR_INDEX_WAL_STARTUP_MAX_OVERLAY_HEAP_BYTES",
      1
    )
  end

  defp index_wal_refresh_max_overlay_heap_bytes do
    app_or_env_int(
      :index_wal_refresh_max_overlay_heap_bytes,
      "SESAME_DVR_INDEX_WAL_REFRESH_MAX_OVERLAY_HEAP_BYTES",
      256 * 1024 * 1024
    )
  end

  defp app_or_env_bool(app_key, env_name, default) do
    case System.get_env(env_name) do
      nil ->
        case Application.fetch_env(:sesame_dvr, app_key) do
          {:ok, value} when is_boolean(value) -> value
          _missing_or_invalid -> default
        end

      _value ->
        env_truthy?(env_name)
    end
  end

  defp app_or_env_int(app_key, env_name, default) do
    case System.get_env(env_name) do
      nil ->
        Application.get_env(:sesame_dvr, app_key, default)

      value ->
        value
    end
    |> normalize_non_negative_int(default)
  end

  defp normalize_non_negative_int(value, _default) when is_integer(value) and value >= 0,
    do: value

  defp normalize_non_negative_int(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} when parsed >= 0 -> parsed
      _invalid -> default
    end
  end

  defp normalize_non_negative_int(_value, default), do: default

  defp env_truthy?(name) do
    System.get_env(name) in ["1", "true", "TRUE", "yes", "YES", "on", "ON"]
  end

  defp onvif_children do
    [
      {SesameDvr.Onvif.EventStore, []},
      {DynamicSupervisor, strategy: :one_for_one, name: SesameDvr.OnvifEventDynamicSupervisor}
    ]
  end

  defp runtime_children(role) do
    if Application.get_env(:sesame_dvr, :start_runtime, true) do
      runtime_children_for_role(role)
    else
      []
    end
  end

  defp runtime_children_for_role(:onvif), do: onvif_runtime_children()

  defp runtime_children_for_role(:dvr), do: dvr_runtime_children()

  defp runtime_children_for_role(:all),
    do: dvr_runtime_children() ++ [{SesameDvr.Onvif.Boot, []}]

  defp dvr_runtime_children do
    [
      web_child(),
      {SesameDvr.Boot, []},
      {SesameDvr.Camera.RuntimeReconciler, []},
      {SesameDvr.Failover.BackupTrigger, []},
      {SesameDvr.Failover.BackupCleanupWorker, []},
      {SesameDvr.Failover.RepairWorker, []},
      {SesameDvr.Ingest.NativeThreadWatchdog, []},
      {SesameDvr.Retention.StartupCleanup, []},
      retention_scheduler_child(),
      {SesameDvr.Previews.Scheduler, []}
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp web_child do
    {Bandit, plug: {SesameDvr.Web.Router, []}, scheme: :http, port: SesameDvr.app_port()}
  end

  defp onvif_runtime_children do
    [
      {SesameDvr.Onvif.Boot, []},
      {Bandit,
       plug: {SesameDvr.Web.OnvifRuntimeRouter, []},
       scheme: :http,
       ip: {127, 0, 0, 1},
       port: SesameDvr.onvif_runtime_port()}
    ]
  end

  defp retention_scheduler_child do
    if retention_scheduler_enabled?() do
      {SesameDvr.Retention.Scheduler, []}
    else
      nil
    end
  end

  defp retention_scheduler_enabled? do
    Application.get_env(:sesame_dvr, :retention_scheduler_enabled, true) != false and
      System.get_env("SESAME_DVR_RETENTION_SCHEDULER_ENABLED") not in [
        "0",
        "false",
        "FALSE",
        "no",
        "NO"
      ]
  end

  defp configure_logger do
    :logger.remove_primary_filter(:sesame_dvr_rtsp_connection_failure_reports)

    :logger.add_primary_filter(
      :sesame_dvr_rtsp_connection_failure_reports,
      {&drop_rtsp_connection_failure_report/2, []}
    )
  end

  defp drop_rtsp_connection_failure_report(%{level: :error, msg: msg}, _config) do
    if logger_message_contains?(msg, "RTSP connection failed, reason:"), do: :stop, else: :ignore
  end

  defp drop_rtsp_connection_failure_report(_event, _config), do: :ignore

  defp logger_message_contains?(msg, needle) do
    msg
    |> logger_message_to_binary()
    |> String.contains?(needle)
  rescue
    _error -> false
  end

  defp logger_message_to_binary({:string, message}), do: IO.iodata_to_binary(message)

  defp logger_message_to_binary({:format, format, args}),
    do: IO.iodata_to_binary(:io_lib.format(format, args))

  defp logger_message_to_binary({:report, report}), do: inspect(report)
  defp logger_message_to_binary(message) when is_binary(message), do: message
  defp logger_message_to_binary(message) when is_list(message), do: IO.iodata_to_binary(message)
  defp logger_message_to_binary(message), do: inspect(message)
end
