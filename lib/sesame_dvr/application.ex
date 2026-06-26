defmodule SesameDvr.Application do
  @moduledoc false

  use Application

  require Logger

  @impl true
  def start(_type, _args) do
    SesameDvr.License.check_startup!()
    configure_logger()
    replay_hot_patches()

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
      {SesameDvr.Debug.TraceRegistry, []},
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
      {SesameDvr.Web.SegmentPartCache, []},
      {SesameDvr.Web.PlaybackWarningThrottle, []},
      {SesameDvr.Failover.EventStore, []},
      {SesameDvr.ReconciliationProfiler, []},
      {SesameDvr.Archive.Orphans, []},
      {SesameDvr.Storage.VolumeManager, []},
      {SesameDvr.Ingest.LiveBufferStartupCleanup, []},
      {SesameDvr.Storage.VolumeIndexCache, []},
      {SesameDvr.Storage.HourIndexCache, []},
      {SesameDvr.Storage.CameraIndexDirtyJournal, []},
      {SesameDvr.DiskIoScheduler, []},
      {SesameDvr.Storage.CameraIndexIntentFlusher, []},
      {SesameDvr.Timelapse.Cache, []},
      {SesameDvr.Previews.MemoryCache, []},
      {SesameDvr.Storage.PreviewIndexCache, []},
      {SesameDvr.Previews.NativeQueue, []},
      {SesameDvr.Storage.CatalogJobStore, []},
      {SesameDvr.Ingest.ArchiveCommitQueue, []},
      {SesameDvr.Ingest.ArchiveCacheDropQueue, []},
      {SesameDvr.Ingest.ArchiveTargetBroker, []},
      {SesameDvr.Storage.VolumeIndexMaterializer, []},
      {SesameDvr.Storage.CameraIndexMaterializer, []},
      {SesameDvr.Storage.ActualIndexMaterializer, []},
      {SesameDvr.Storage.RecordingStatusCache, []},
      {SesameDvr.Storage.TimelapseSegmentsCache, []},
      {SesameDvr.Onvif.MotionTimelineCache, []},
      {SesameDvr.Ingest.ArchiveCatalogQueue, []},
      {SesameDvr.Ingest.ArchiveIndexQueue, []},
      {SesameDvr.Retention.IndexMutationQueue, []},
      {SesameDvr.Retention.DeleteQueue, []},
      segment_index_state_store_child(),
      segment_index_shard_child(),
      {DynamicSupervisor, strategy: :one_for_one, name: SesameDvr.SegmentIndexDynamicSupervisor},
      {DynamicSupervisor, strategy: :one_for_one, name: SesameDvr.CameraDynamicSupervisor},
      {Task.Supervisor, name: SesameDvr.RetentionTaskSupervisor},
      {Task.Supervisor, name: SesameDvr.BulkTaskSupervisor},
      {SesameDvr.Camera.AsyncStopper, []},
      {Task.Supervisor, name: SesameDvr.ArchiveTaskSupervisor},
      {SesameDvr.Archive.StorageMap, []},
      {SesameDvr.Storage.CatalogRepairQueue, []},
      {Task.Supervisor, name: SesameDvr.PreviewTaskSupervisor},
      {Task.Supervisor, name: SesameDvr.FFprobeTaskSupervisor}
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp onvif_children do
    [
      {SesameDvr.Onvif.EventStore, []},
      {DynamicSupervisor, strategy: :one_for_one, name: SesameDvr.OnvifEventDynamicSupervisor}
    ]
  end

  defp segment_index_state_store_child do
    if SesameDvr.segment_index_sharded?(), do: {SesameDvr.DVR.SegmentIndexStateStore, []}
  end

  defp segment_index_shard_child do
    if SesameDvr.segment_index_sharded?(), do: {SesameDvr.DVR.SegmentIndexShard, []}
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
      {SesameDvr.Retention.Scheduler, []},
      retention_catalog_warmup_child(),
      {SesameDvr.Boot, []},
      {SesameDvr.Camera.RuntimeReconciler, []},
      {SesameDvr.Failover.BackupTrigger, []},
      {SesameDvr.Failover.BackupCleanupWorker, []},
      {SesameDvr.Failover.RepairWorker, []},
      {SesameDvr.Ingest.NativeThreadWatchdog, []},
      {SesameDvr.Retention.StartupCleanup, []},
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

  defp retention_catalog_warmup_child do
    if SesameDvr.Retention.CatalogWarmup.enabled?() do
      {SesameDvr.Retention.CatalogWarmup, []}
    else
      nil
    end
  end

  defp configure_logger do
    :logger.remove_primary_filter(:sesame_dvr_rtsp_connection_failure_reports)

    :logger.add_primary_filter(
      :sesame_dvr_rtsp_connection_failure_reports,
      {&drop_rtsp_connection_failure_report/2, []}
    )
  end

  defp replay_hot_patches do
    case SesameDvr.HotPatch.replay_journal() do
      {:ok, %{appliedCount: count, effectiveBuildId: build_id}} when count > 0 ->
        Logger.info("Replayed #{count} BEAM hot patches effective_build_id=#{build_id}")

      {:ok, _status} ->
        :ok

      {:error, reason, _status} ->
        Logger.warning("BEAM hot patch replay failed reason=#{inspect(reason)}")
    end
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
