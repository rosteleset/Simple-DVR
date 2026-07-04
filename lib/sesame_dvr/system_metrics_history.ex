defmodule SesameDvr.SystemMetricsHistory do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.IngestProfiler
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeIndexMaterializer
  alias SesameDvr.SystemMetrics

  @proc_root "/proc"
  @sample_timeout_ms 10_000
  @call_timeout_ms 5_000
  @snapshot_call_timeout_ms 100
  @file_rewrite_interval_ms :timer.hours(1)
  @history_chunk_dir_suffix ".d"
  @history_chunk_file_suffix ".jsonl"
  @history_storage_mode "daily_jsonl"
  @default_history_json_max_points 2_400
  @max_in_memory_samples @default_history_json_max_points
  @published_snapshot_max_samples 1_024
  @history_json_cache_clear_interval_ms 300_000
  @min_history_json_max_points 100
  @max_history_json_max_points 20_000
  @snapshot_table :sesame_dvr_system_metrics_history_snapshot
  @json_cache_table :sesame_dvr_system_metrics_history_json_cache
  @snapshot_key :snapshot
  @history_json_cache_last_clear_key :__last_clear__
  @nginx_pid_cache_key {__MODULE__, :nginx_pid_cache}
  @nginx_pid_cache_ttl_ms 60_000
  @default_range "1h"
  @ranges %{
    "1h" => 60 * 60,
    "6h" => 6 * 60 * 60,
    "24h" => 24 * 60 * 60,
    "1d" => 24 * 60 * 60,
    "7d" => 7 * 24 * 60 * 60,
    "week" => 7 * 24 * 60 * 60
  }
  @sample_keys MapSet.new([
                 "beamMemoryBytes",
                 "beamRuntimeBytes",
                 "beamCpuCorePercent",
                 "beamCpuPercent",
                 "beamCpuTimeJiffies",
                 "collectedAt",
                 "beamSchedulerDirtyCpuAvgPercent",
                 "beamSchedulerDirtyCpuCount",
                 "beamSchedulerDirtyCpuMaxPercent",
                 "beamSchedulerDirtyCpuSumPercent",
                 "beamSchedulerDirtyIoAvgPercent",
                 "beamSchedulerDirtyIoCount",
                 "beamSchedulerDirtyIoMaxPercent",
                 "beamSchedulerDirtyIoSumPercent",
                 "beamSchedulerNormalAvgPercent",
                 "beamSchedulerNormalCount",
                 "beamSchedulerNormalMaxPercent",
                 "beamSchedulerNormalSumPercent",
                 "beamSchedulerRunQueue",
                 "beamSchedulerTotalActiveTasks",
                 "beamSchedulerTotalRunQueueLengths",
                 "cpuBusy",
                 "cpuPercent",
                 "cpuTotal",
                 "disks",
                 "diskDeletedBytes",
                 "diskDeleteBytesPerSecond",
                 "diskWrittenBytes",
                 "diskWriteBytesPerSecond",
                 "kernelIoDirtyBytes",
                 "kernelIoMaxAquSz",
                 "kernelIoMaxUtilPercent",
                 "kernelIoMaxWriteAwaitMs",
                 "kernelIoNrDirtiedPerSecond",
                 "kernelIoNrWrittenPerSecond",
                 "kernelIoPressureFullMsPerSecond",
                 "kernelIoPressureSomeMsPerSecond",
                 "kernelIoPressureVolumes",
                 "kernelIoVmDirtyBytes",
                 "kernelIoVmWritebackBytes",
                 "kernelIoWritebackBytes",
                 "kernelIoWritebackTmpBytes",
                 "kernelIoWriteBytesPerSecond",
                 "kernelIoWritesPerSecond",
                 "deleteQueuePathBlockActiveFiles",
                 "deleteQueuePathBlockCameraEntries",
                 "deleteQueuePathBlockDeleteSkips",
                 "deleteQueuePathBlockEntries",
                 "deleteQueuePathBlockHourEntries",
                 "deleteQueuePathBlockQueuedFiles",
                 "deleteQueueCrashRecoveredCompletedDeletes",
                 "deleteQueueCrashRecoveredPendingDeletes",
                 "deleteQueueActiveDirDeletes",
                 "deleteQueueActiveFileDeletes",
                 "deleteQueueActiveTasks",
                 "deleteQueueActiveWorkers",
                 "deleteQueueFailures",
                 "deleteQueueFailuresPerSecond",
                 "deleteQueuePendingDirDeletes",
                 "deleteQueuePendingFileDeletes",
                 "deleteQueuePendingTasks",
                 "deleteQueueQueuedDirDeletes",
                 "deleteQueueQueuedFileDeletes",
                 "deleteQueueQueuedTasks",
                 "deleteQueueRetries",
                 "diskIoActive",
                 "diskIoArchivePressureThrottled",
                 "diskIoArchivePressureVolumes",
                 "diskIoArchiveWriteBytesPerSecond",
                 "diskIoArchiveWriteFilesPerSecond",
                 "diskIoCatalogCameraAvgRunMs",
                 "diskIoCatalogCameraCompleted",
                 "diskIoCatalogCameraOpsPerSecond",
                 "diskIoCatalogCameraRunMsPerSecond",
                 "diskIoCatalogCameraRunMsTotal",
                 "diskIoCatalogVolumeAvgRunMs",
                 "diskIoCatalogVolumeCompleted",
                 "diskIoCatalogVolumeOpsPerSecond",
                 "diskIoCatalogVolumeRunMsPerSecond",
                 "diskIoCatalogVolumeRunMsTotal",
                 "diskIoDeleteBytesPerSecond",
                 "diskIoDeleteDirsPerSecond",
                 "diskIoDeleteFilesPerSecond",
                 "diskIoLiveBufferDeleteBytesPerSecond",
                 "diskIoLiveBufferDeleteDirsPerSecond",
                 "diskIoLiveBufferDeleteFilesPerSecond",
                 "diskIoIndexHourAvgRunMs",
                 "diskIoIndexHourCompleted",
                 "diskIoIndexHourOpsPerSecond",
                 "diskIoIndexHourRunMsPerSecond",
                 "diskIoIndexHourRunMsTotal",
                 "diskIoQueued",
                 "diskIoRetentionAvgRunMs",
                 "diskIoRetentionCompleted",
                 "diskIoRetentionOpsPerSecond",
                 "diskIoRetentionRunMsPerSecond",
                 "diskIoRetentionRunMsTotal",
                 "diskIoVolumeIndexMaterializerAvgRunMs",
                 "diskIoVolumeIndexMaterializerCompleted",
                 "diskIoVolumeIndexMaterializerOpsPerSecond",
                 "diskIoVolumeIndexMaterializerRunMsPerSecond",
                 "diskIoVolumeIndexMaterializerRunMsTotal",
                 "hourIndexHidxAppendCommitAvgMs",
                 "hourIndexHidxAppendCommitCount",
                 "hourIndexHidxAppendCommitOpsPerSecond",
                 "hourIndexHidxAppendAvgMs",
                 "hourIndexHidxAppendCount",
                 "hourIndexHidxAppendOpsPerSecond",
                 "hourIndexHidxFallbackRewriteCount",
                 "hourIndexHidxFallbackRewriteOpsPerSecond",
                 "hourIndexHidxHeaderPatchAvgMs",
                 "hourIndexHidxHeaderPatchCount",
                 "hourIndexHidxHeaderPatchOpsPerSecond",
                 "hourIndexHidxNativeAppendRecordAvgMs",
                 "hourIndexHidxNativeAppendRecordCount",
                 "hourIndexHidxNativeAppendRecordOpsPerSecond",
                 "hourIndexHidxNativeCommitAvgMs",
                 "hourIndexHidxNativeCommitCount",
                 "hourIndexHidxNativeCommitOpsPerSecond",
                 "hourIndexHidxNativeCreateAvgMs",
                 "hourIndexHidxNativeCreateCount",
                 "hourIndexHidxNativeCreateOpsPerSecond",
                 "hourIndexHidxNativeFailures",
                 "hourIndexHidxNativeFailuresPerSecond",
                 "hourIndexHidxNativeFallbacks",
                 "hourIndexHidxNativeFallbacksPerSecond",
                 "hourIndexHidxNativeHeaderPatchAvgMs",
                 "hourIndexHidxNativeHeaderPatchCount",
                 "hourIndexHidxNativeHeaderPatchOpsPerSecond",
                 "hourIndexHidxNativePrefixTrimAvgMs",
                 "hourIndexHidxNativePrefixTrimCount",
                 "hourIndexHidxNativePrefixTrimOpsPerSecond",
                 "hourIndexHidxNativeQueueCoalescedGroups",
                 "hourIndexHidxNativeQueueCoalescedGroupsPerSecond",
                 "hourIndexHidxNativeQueueEnqueuedGroups",
                 "hourIndexHidxNativeQueueEnqueuedGroupsPerSecond",
                 "hourIndexHidxNativeQueueEnqueuedIntents",
                 "hourIndexHidxNativeQueueEnqueuedIntentsPerSecond",
                 "hourIndexHidxNativeQueueEnqueueCalls",
                 "hourIndexHidxNativeQueueEnqueueCallsPerSecond",
                 "hourIndexHidxNativeQueueFailedGroups",
                 "hourIndexHidxNativeQueueFailedGroupsPerSecond",
                 "hourIndexHidxNativeQueueFlushedGroups",
                 "hourIndexHidxNativeQueueFlushedGroupsPerSecond",
                 "hourIndexHidxNativeQueueFlushedIntents",
                 "hourIndexHidxNativeQueueFlushedIntentsPerSecond",
                 "hourIndexHidxNativeQueueFlushCalls",
                 "hourIndexHidxNativeQueueFlushCallsPerSecond",
                 "hourIndexHidxNativeQueueFlusherRunning",
                 "hourIndexHidxNativeQueueOldestQueuedMs",
                 "hourIndexHidxNativeQueuePendingGroups",
                 "hourIndexHidxNativeQueuePendingIntents",
                 "hourIndexHidxRewriteAvgMs",
                 "hourIndexHidxRewriteCount",
                 "hourIndexHidxRewriteOpsPerSecond",
                 "indexMaterializationLagCameraMs",
                 "indexMaterializationLagHourMs",
                 "indexMaterializationLagPreviewMs",
                 "indexMaterializationLagVolumeMs",
                 "actualHidxMaterializerAcks",
                 "actualHidxMaterializerAcksPerSecond",
                 "actualHidxMaterializerFailures",
                 "actualHidxMaterializerFailuresPerSecond",
                 "actualHidxMaterializerLastDurationMs",
                 "actualHidxMaterializerLastWritten",
                 "actualHidxMaterializerPendingDirtyHours",
                 "actualHidxMaterializerWrites",
                 "actualHidxMaterializerWritesPerSecond",
                 "actualCidxMaterializerAcks",
                 "actualCidxMaterializerAcksPerSecond",
                 "actualCidxMaterializerFailures",
                 "actualCidxMaterializerFailuresPerSecond",
                 "actualCidxMaterializerLastDurationMs",
                 "actualCidxMaterializerLastWritten",
                 "actualCidxMaterializerPendingCameras",
                 "actualCidxMaterializerPendingHours",
                 "actualCidxMaterializerWrites",
                 "actualCidxMaterializerWritesPerSecond",
                 "actualPidxMaterializerAcks",
                 "actualPidxMaterializerAcksPerSecond",
                 "actualPidxMaterializerFailures",
                 "actualPidxMaterializerFailuresPerSecond",
                 "actualPidxMaterializerLastAttempted",
                 "actualPidxMaterializerLastDurationMs",
                 "actualPidxMaterializerLastFailed",
                 "actualPidxMaterializerLastWritten",
                 "actualPidxMaterializerPendingCameras",
                 "actualPidxMaterializerPendingHours",
                 "actualPidxMaterializerPendingJobs",
                 "actualPidxMaterializerWrites",
                 "actualPidxMaterializerWritesPerSecond",
                 "cameraIndexCidxFallbackRewriteCount",
                 "cameraIndexCidxFallbackRewriteOpsPerSecond",
                 "cameraIndexCidxLoadAvgMs",
                 "cameraIndexCidxLoadCount",
                 "cameraIndexCidxLoadOpsPerSecond",
                 "cameraIndexCidxPatchAvgMs",
                 "cameraIndexCidxPatchBatchAvgMs",
                 "cameraIndexCidxPatchBatchAvgMsPerRequest",
                 "cameraIndexCidxPatchBatchAvgRequestsPerBatch",
                 "cameraIndexCidxPatchBatchCount",
                 "cameraIndexCidxPatchBatchOpsPerSecond",
                 "cameraIndexCidxPatchBatchRequestCount",
                 "cameraIndexCidxPatchCount",
                 "cameraIndexCidxPatchOpsPerSecond",
                 "cameraIndexCidxRewriteAvgMs",
                 "cameraIndexCidxRewriteCount",
                 "cameraIndexCidxRewriteOpsPerSecond",
                 "writeQueueCommitFailures",
                 "writeQueueCommitMailboxPending",
                 "writeQueueCommitPending",
                 "writeQueueCommitProcessed",
                 "writeQueueTargetAvgWaitMs",
                 "writeQueueTargetMailboxPending",
                 "writeQueueTargetMaxMailboxPending",
                 "writeQueueTargetMaxWaitMs",
                 "writeQueueTargetRequestsPerSecond",
                 "writeQueueTargetTimeoutsPerSecond",
                 "writeQueueTargetWaitMsPerSecond",
                 "dvrDiskPath",
                 "dvrDiskPercent",
                 "dvrDiskTotalBytes",
                 "dvrDiskUsedBytes",
                 "ingestCpuCorePercent",
                 "ingestCpuPercent",
                 "ingestNativeThreadCpuCorePercent",
                 "ingestNativeThreadCpuPercent",
                 "ingestNativeThreadCpuTimeJiffies",
                 "ingestNativeThreadStreams",
                 "ingestProcessCpuCorePercent",
                 "ingestProcessCpuPercent",
                 "ingestProcessStreams",
                 "ingestMemoryBytes",
                 "ingestNativeMemoryBytes",
                 "ingestProcessMemoryBytes",
                 "ingestInputReadCpuMsPerSecond",
                 "ingestInputReadCpuRatio",
                 "ingestInputReadCallsPerSecond",
                 "ingestInputReadCpuMsPerCall",
                 "ingestInputReadPacketsPerCall",
                 "ingestInputReadEmptyPerCall",
                 "ingestInputReadErrorsPerCall",
                 "ingestPacketProcessCpuMsPerSecond",
                 "ingestPacketProcessCpuRatio",
                 "ingestRunningStreams",
                 "ingestSampledCpuStreams",
                 "ingestUnknownCpuStreams",
                 "ingestAvgArchiveCommitNotifyMsPerSecond",
                 "ingestAvgArchiveTargetMkdirMsPerSecond",
                 "ingestAvgArchiveTargetWaitMsPerSecond",
                 "ingestAvgAudioTranscodeMsPerSecond",
                 "ingestAvgBitstreamFilterMsPerSecond",
                 "ingestAvgInputReadCallsPerSecond",
                 "ingestAvgInputReadCpuMsPerSecond",
                 "ingestAvgDirectMp4PatchMsPerSecond",
                 "ingestAvgDirectTfdtPatchMsPerSecond",
                 "ingestAvgDirectVideoTimelinePatchMsPerSecond",
                 "ingestAvgDirectContinuousTimelinePatchMsPerSecond",
                 "ingestAvgDirectMp4MetadataCapturePatchesPerSecond",
                 "ingestAvgDirectMp4MetadataCaptureFallbacksPerSecond",
                 "ingestAvgDirectMp4MetadataCapturePatchBytesPerSecond",
                 "ingestAvgDirectVideoTimelineRepairRunsPerSecond",
                 "ingestAvgDirectVideoTimelineRepairSkippedPerSecond",
                 "ingestAvgDirectVideoTimelineRepairSignalsPerSecond",
                 "ingestAvgDirectMuxFastMultiStreamMsPerSecond",
                 "ingestAvgDirectMuxFastMultiStreamCpuMsPerSecond",
                 "ingestAvgDirectMuxFastMultiStreamSelfMsPerSecond",
                 "ingestAvgDirectMuxReorderFallbackMsPerSecond",
                 "ingestAvgDirectMuxReorderFallbackCpuMsPerSecond",
                 "ingestAvgDirectMuxReorderFallbackSelfMsPerSecond",
                 "ingestAvgDirectMuxSelfMsPerSecond",
                 "ingestAvgDirectMuxSingleStreamMsPerSecond",
                 "ingestAvgDirectMuxSingleStreamCpuMsPerSecond",
                 "ingestAvgDirectMuxSingleStreamSelfMsPerSecond",
                 "ingestAvgDirectMuxTotalMsPerSecond",
                 "ingestAvgArchiveFmp4DirectMuxMsPerSecond",
                 "ingestAvgArchiveFmp4DirectAvioBytesPerSecond",
                 "ingestAvgArchiveFmp4DirectAvioCallbacksPerSecond",
                 "ingestAvgArchiveFmp4DirectWriteFileMsPerSecond",
                 "ingestAvgArchiveFmp4DirectWriteGatewayWaitMsPerSecond",
                 "ingestAvgArchiveFmp4DirectWriteMsPerSecond",
                 "ingestAvgArchiveFmp4DirectWriteSelfMsPerSecond",
                 "ingestAvgArchiveFmp4DirectFileWriteBytesPerSecond",
                 "ingestAvgArchiveFmp4LiveBufferMuxMsPerSecond",
                 "ingestAvgArchiveFmp4LiveBufferAvioBytesPerSecond",
                 "ingestAvgArchiveFmp4LiveBufferAvioCallbacksPerSecond",
                 "ingestAvgArchiveFmp4LiveBufferWriteFileMsPerSecond",
                 "ingestAvgArchiveFmp4LiveBufferWriteGatewayWaitMsPerSecond",
                 "ingestAvgArchiveFmp4LiveBufferWriteMsPerSecond",
                 "ingestAvgArchiveFmp4LiveBufferWriteSelfMsPerSecond",
                 "ingestAvgArchiveFmp4LiveBufferFileWriteBytesPerSecond",
                 "ingestArchiveFmp4DirectStreams",
                 "ingestArchiveFmp4DirectMuxTotalMsPerSecond",
                 "ingestArchiveFmp4DirectWriteFileTotalMsPerSecond",
                 "ingestArchiveFmp4DirectWriteGatewayWaitTotalMsPerSecond",
                 "ingestArchiveFmp4DirectWriteSelfTotalMsPerSecond",
                 "ingestArchiveFmp4DirectWriteTotalMsPerSecond",
                 "ingestArchiveFmp4LiveBufferStreams",
                 "ingestArchiveFmp4LiveBufferMuxTotalMsPerSecond",
                 "ingestArchiveFmp4LiveBufferWriteFileTotalMsPerSecond",
                 "ingestArchiveFmp4LiveBufferWriteGatewayWaitTotalMsPerSecond",
                 "ingestArchiveFmp4LiveBufferWriteSelfTotalMsPerSecond",
                 "ingestArchiveFmp4LiveBufferWriteTotalMsPerSecond",
                 "ingestAvgDirectOutputOpenMsPerSecond",
                 "ingestAvgDirectOutputWriteAvioAvgBytes",
                 "ingestAvgDirectOutputWriteAvioBytesPerSecond",
                 "ingestAvgDirectOutputWriteAvioCallbacksPerCall",
                 "ingestAvgDirectOutputWriteAvioCallbacksPerSecond",
                 "ingestAvgDirectOutputWriteBytesPerSecond",
                 "ingestAvgDirectOutputWriteCallsPerSecond",
                 "ingestAvgDirectOutputWriteCpuMsPerSecond",
                 "ingestAvgDirectOutputWriteFileMsPerSecond",
                 "ingestAvgDirectOutputWriteGatewayWaitMsPerSecond",
                 "ingestAvgDirectOutputWriteMsPerSecond",
                 "ingestAvgDirectOutputWriteSelfMsPerSecond",
                 "ingestAvgDirectOutputWriteSlowCallsPerSecond",
                 "ingestDirectOutputWriteMaxMs",
                 "ingestDirectOutputWriteP95Ms",
                 "ingestAvgDirectRenameMsPerSecond",
                 "ingestAvgDirectReorderMsPerSecond",
                 "ingestAvgDirectSegmentCloseMsPerSecond",
                 "ingestAvgDirectSegmentOpenMsPerSecond",
                 "ingestAvgDirectWriteHeaderMsPerSecond",
                 "ingestAvgDirectWriteTrailerMsPerSecond",
                 "ingestAvgInputReadMsPerSecond",
                 "ingestAvgPacketProcessCpuMsPerSecond",
                 "ingestAvgPacketProcessMsPerSecond",
                 "ingestAvgTimestampNormalizeMsPerSecond",
                 "ingestAvgWebrtcBroadcastMsPerSecond",
                 "ingestAvgWritePacketMsPerSecond",
                 "dvrMemoryBytes",
                 "memoryPercent",
                 "memoryTotalBytes",
                 "memoryUsedBytes",
                 "nginxCpuCorePercent",
                 "nginxCpuPercent",
                 "nginxCpuTimeJiffies",
                 "nginxMemoryBytes",
                 "onvifCpuCorePercent",
                 "onvifCpuPercent",
                 "onvifCpuTimeJiffies",
                 "onvifMemoryBytes",
                 "serviceBeamRssBytes",
                 "beamOtherCpuPercent",
                 "processCount",
                 "rootDiskPercent",
                 "rootDiskTotalBytes",
                 "rootDiskUsedBytes",
                 "rxBitsPerSecond",
                 "rxBytes",
                 "serviceCpuPercent",
                 "serviceOtherCpuPercent",
                 "serviceTotalRssBytes",
                 "streamArchiveNotWriting",
                 "streamArchiveWriting",
                 "streamConfigOff",
                 "streamConfigOn",
                 "streamLiveBufferActive",
                 "streamRuntimeOff",
                 "streamRuntimeOn",
                 "streamRuntimeStopping",
                 "storageArchiveSegments",
                 "storageArchiveWriteBytesPerSecond",
                 "storageArchiveWrittenBytes",
                 "storageMaxVolumeUsedPercent",
                 "storagePreviewFiles",
                 "storagePreviewTimelapseWriteBytesPerSecond",
                 "storagePreviewWrittenBytes",
                 "storagePressureVolumes",
                 "storageRetentionLogicalDeleteBytesPerSecond",
                 "storageRetentionLogicalDeletedBytes",
                 "storageRetentionPhysicalDeleteBytesPerSecond",
                 "storageRetentionPhysicalDeletedBytes",
                 "storageTimelapseFiles",
                 "storageTimelapseWriteBytesPerSecond",
                 "storageTimelapseWrittenBytes",
                 "storageTotalAvailableBytes",
                 "storageTotalBytes",
                 "storageVolumesAboveHighWatermark",
                 "storageVolumesFull",
                 "hostOtherMemoryBytes",
                 "hostOtherCpuPercent",
                 "networkRxDropped",
                 "networkRxDroppedPerSecond",
                 "networkRxErrors",
                 "networkRxErrorsPerSecond",
                 "networkRxPackets",
                 "networkRxPacketsPerSecond",
                 "networkSoftnetDropped",
                 "networkSoftnetDroppedPerSecond",
                 "networkSoftnetFlowLimitCount",
                 "networkSoftnetFlowLimitCountPerSecond",
                 "networkSoftnetProcessed",
                 "networkSoftnetProcessedPerSecond",
                 "networkSoftnetTimeSqueeze",
                 "networkSoftnetTimeSqueezePerSecond",
                 "networkTcpBacklogDrops",
                 "networkTcpBacklogDropsPerSecond",
                 "networkTcpInErrors",
                 "networkTcpInErrorsPerSecond",
                 "networkTcpInSegments",
                 "networkTcpInSegmentsPerSecond",
                 "networkTcpListenDrops",
                 "networkTcpListenDropsPerSecond",
                 "networkTcpListenOverflows",
                 "networkTcpListenOverflowsPerSecond",
                 "networkTcpOutSegments",
                 "networkTcpOutSegmentsPerSecond",
                 "networkTcpReceiveQueueDrops",
                 "networkTcpReceiveQueueDropsPerSecond",
                 "networkTcpRetransSegments",
                 "networkTcpRetransSegmentsPerSecond",
                 "networkTcpSynRetransmits",
                 "networkTcpSynRetransmitsPerSecond",
                 "networkTcpTimeouts",
                 "networkTcpTimeoutsPerSecond",
                 "networkTxDropped",
                 "networkTxDroppedPerSecond",
                 "networkTxErrors",
                 "networkTxErrorsPerSecond",
                 "networkTxPackets",
                 "networkTxPacketsPerSecond",
                 "systemContextSwitches",
                 "systemContextSwitchesPerSecond",
                 "systemInterrupts",
                 "systemInterruptsPerSecond",
                 "systemNetRxSoftirqs",
                 "systemNetRxSoftirqsPerSecond",
                 "systemNetTxSoftirqs",
                 "systemNetTxSoftirqsPerSecond",
                 "systemProcessesCreated",
                 "systemProcessesCreatedPerSecond",
                 "systemProcsBlocked",
                 "systemProcsRunning",
                 "systemSoftirqs",
                 "systemSoftirqsPerSecond",
                 "threadCount",
                 "txBitsPerSecond",
                 "txBytes",
                 "unixMs"
               ])
  @sample_key_atoms @sample_keys
                    |> Enum.map(fn key -> {key, String.to_atom(key)} end)
                    |> Map.new()
  @deprecated_sample_key_strings ~w[
    cameraIndexCidxNativeActiveFlushes
    cameraIndexCidxNativeAvgFlushMs
    cameraIndexCidxNativeErrors
    cameraIndexCidxNativeErrorsPerSecond
    cameraIndexCidxNativeFlushes
    cameraIndexCidxNativeFlushesPerSecond
    cameraIndexCidxNativeLastBatchSize
    cameraIndexCidxNativeLastFlushMs
    cameraIndexCidxNativeMaxActiveFlushes
    cameraIndexCidxNativeMaxBatchSize
    cameraIndexCidxNativeMaxFlushMs
    cameraIndexCidxNativeOldestAgeMs
    cameraIndexCidxNativePendingGroups
    cameraIndexCidxNativePendingHours
    cameraIndexCidxNativeReceivedIntents
    cameraIndexCidxNativeReceivedIntentsPerSecond
    cameraIndexCidxNativeReplacedIntents
    cameraIndexCidxNativeReplacedIntentsPerSecond
    cameraIndexCidxNativeRequests
    cameraIndexCidxNativeRequestsPerSecond
    cameraIndexCidxNativeWrittenPatches
    cameraIndexCidxNativeWrittenPatchesPerSecond
  ]
  @deprecated_sample_keys @deprecated_sample_key_strings ++
                            Enum.map(@deprecated_sample_key_strings, &String.to_atom/1)
  @base_history_keys MapSet.new(["collectedAt", "unixMs"])

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def history(range \\ @default_range) do
    GenServer.call(__MODULE__, {:history, range}, @call_timeout_ms)
  catch
    :exit, _reason -> history_from_file(range, max_points: false)
  end

  def history_json(range \\ @default_range, opts \\ []) do
    {:ok, json} = history_json_result(range, opts)
    json
  end

  def history_json_result(range \\ @default_range, opts \\ []) do
    {:ok, GenServer.call(__MODULE__, {:history_json, range, opts}, @snapshot_call_timeout_ms)}
  rescue
    error ->
      {:ok, history_json_from_snapshot(stale_history_snapshot(error), range, opts)}
  catch
    :exit, reason ->
      {:ok, history_json_from_snapshot(stale_history_snapshot(reason), range, opts)}
  end

  def record_now do
    GenServer.call(__MODULE__, :record_now, @sample_timeout_ms)
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  def sample_from_snapshot(snapshot, previous_sample \\ nil, opts \\ []) when is_map(snapshot) do
    collected_at = snapshot[:collectedAt] || snapshot["collectedAt"]
    unix_ms = unix_ms(collected_at)
    cpu = map_value(snapshot, :cpu)
    ingest_profile = map_value(snapshot, :ingestProfile)
    memory = map_value(snapshot, :memory)
    beam_schedulers = map_value(snapshot, :beamSchedulers)
    processes = map_value(snapshot, :processes)
    system_pressure = map_value(snapshot, :systemPressure)
    softirqs = map_value(system_pressure, :softirqs)
    service_processes = map_value(processes, :sesameDvr)
    dvr_processes = get_in_map(service_processes, [:byRole, :dvr])
    onvif_processes = get_in_map(service_processes, [:byRole, :onvif])
    network = map_value(snapshot, :network)
    network_tcp = map_value(network, :tcp)
    network_tcp_ext = map_value(network, :tcpExt)
    network_softnet = map_value(network, :softnet)
    disks = map_list(snapshot, :disks)
    kernel_io = history_kernel_io_snapshot(snapshot)
    disk_flow = map_value(snapshot, :diskFlow)
    disk_io = map_value(snapshot, :diskIoScheduler)
    hour_index_hidx = map_value(snapshot, :hourIndexHidx)
    native_hour_index_hidx = map_value(hour_index_hidx, :native)
    native_hour_index_hidx_queue = map_value(native_hour_index_hidx, :intentQueue)
    camera_index_cidx = map_value(snapshot, :cameraIndexCidx)
    cache = map_value(snapshot, :caches) || map_value(snapshot, :cache)
    actual_index_state = map_value(cache, :actualIndexState)
    actual_hidx_materializer = map_value(actual_index_state, :hidxMaterializer)
    actual_cidx_materializer = map_value(actual_index_state, :cidxMaterializer)
    actual_cidx_materializer_runtime = map_value(actual_cidx_materializer, :runtime)
    preview_scheduler = map_value(snapshot, :previewScheduler)
    pidx_actual = map_value(preview_scheduler, :pidxActual)
    native_pidx_actual = map_value(pidx_actual, :native)
    actual_pidx_materializer = map_value(native_pidx_actual, :materializer)
    write_queue = map_value(snapshot, :writeQueue)
    write_target_broker = map_value(write_queue, :targetBroker)
    write_commit_queue = map_value(write_queue, :commitQueue)
    retention = map_value(snapshot, :retention)
    delete_queue = map_value(retention, :deleteQueue)
    delete_queue_path_block = map_value(delete_queue, :pathDeleteBlockState)
    delete_pending_journal = map_value(delete_queue, :deletePendingJournal)
    volume_index_materializer = map_value(retention, :volumeIndexMaterializer)
    streams = map_value(snapshot, :streams)
    network_totals = network_totals(network)
    root_disk = disk_for_path(disks, "/")
    dvr_disk = disks |> Enum.reject(&disk_path?(&1, "/")) |> List.first()
    storage_pressure = storage_pressure(disks, retention)
    logical_cores = map_value(ingest_profile, :logicalCores) || map_value(cpu, :logicalCores)
    cpu_percent = cpu_percent(cpu, previous_sample)
    ingest_native_thread_cpu_sample = ingest_native_thread_cpu_sample(snapshot)
    ingest_native_thread_cpu_time = map_value(ingest_native_thread_cpu_sample, :cpu_time_jiffies)
    ingest_native_thread_count = map_value(ingest_native_thread_cpu_sample, :thread_count)

    previous_ingest_native_thread_cpu_sample =
      Keyword.get(opts, :previous_ingest_native_thread_cpu_sample) ||
        map_value(previous_sample, :ingestNativeThreadCpuSample) ||
        previous_ingest_native_thread_cpu_sample(previous_sample)

    beam_cpu_time =
      map_value(snapshot, :beamCpuTimeJiffies) ||
        map_value(service_processes, :beamCpuTimeJiffies) ||
        beam_cpu_time_jiffies()

    onvif_cpu_time =
      map_value(snapshot, :onvifCpuTimeJiffies) ||
        map_value(onvif_processes, :cpuTimeJiffies)

    nginx_cpu_time = map_value(snapshot, :nginxCpuTimeJiffies) || nginx_cpu_time_jiffies()

    beam_cpu_core_percent =
      beam_cpu_core_percent(beam_cpu_time, cpu, previous_sample, logical_cores)

    onvif_cpu_core_percent =
      process_cpu_core_percent(
        onvif_cpu_time,
        map_value(previous_sample, :onvifCpuTimeJiffies),
        get_in_map(cpu, [:aggregate, :total]),
        map_value(previous_sample, :cpuTotal),
        logical_cores
      )

    nginx_cpu_core_percent =
      nginx_cpu_core_percent(nginx_cpu_time, cpu, previous_sample, logical_cores)

    beam_cpu_percent = cpu_core_to_host_percent(beam_cpu_core_percent, logical_cores)
    onvif_cpu_percent = cpu_core_to_host_percent(onvif_cpu_core_percent, logical_cores)
    nginx_cpu_percent = cpu_core_to_host_percent(nginx_cpu_core_percent, logical_cores)

    ingest_native_thread_cpu_core_percent =
      native_thread_cpu_core_percent(
        ingest_native_thread_cpu_sample,
        previous_ingest_native_thread_cpu_sample,
        get_in_map(cpu, [:aggregate, :total]),
        map_value(previous_sample, :cpuTotal),
        logical_cores
      ) || get_in_map(ingest_profile, [:summary, :nativeThreadCpuPercent])

    ingest_process_cpu_core_percent = get_in_map(ingest_profile, [:summary, :processCpuPercent])

    ingest_native_thread_cpu_percent =
      cpu_core_to_host_percent(ingest_native_thread_cpu_core_percent, logical_cores)

    ingest_process_cpu_percent =
      cpu_core_to_host_percent(ingest_process_cpu_core_percent, logical_cores)

    ingest_cpu_core_percent =
      sum_cpu_core_percent([
        ingest_native_thread_cpu_core_percent,
        ingest_process_cpu_core_percent
      ])

    ingest_cpu_percent = cpu_core_to_host_percent(ingest_cpu_core_percent, logical_cores)

    service_beam_other_cpu_percent =
      service_other_cpu_percent(beam_cpu_percent, ingest_native_thread_cpu_percent)

    beam_other_cpu_percent =
      service_component_without(service_beam_other_cpu_percent, onvif_cpu_percent)

    service_cpu_percent =
      service_cpu_percent([
        ingest_native_thread_cpu_percent,
        ingest_process_cpu_percent,
        onvif_cpu_percent,
        beam_other_cpu_percent
      ])

    service_other_cpu_percent = beam_other_cpu_percent

    host_other_cpu_percent =
      host_other_cpu_percent(cpu_percent, [
        service_cpu_percent,
        nginx_cpu_percent
      ])

    beam_runtime_bytes =
      map_value(memory, :beamTotalBytes) || get_in_map(memory, [:erlangMemory, :total])

    beam_rss_bytes = map_value(memory, :serviceBeamRssBytes)

    ingest_memory_bytes =
      map_value(memory, :ingestMemoryBytes) || map_value(memory, :ingestRssBytes) ||
        get_in_map(dvr_processes, [:ingestMemoryBytes]) ||
        get_in_map(dvr_processes, [:ingestRssBytes])

    ingest_native_memory_bytes =
      map_value(memory, :ingestNativeMemoryBytes) || map_value(memory, :ingestNativeRssBytes)

    ingest_process_memory_bytes =
      map_value(memory, :ingestProcessMemoryBytes) || map_value(memory, :ingestProcessRssBytes)

    dvr_memory_bytes =
      (map_value(memory, :dvrMemoryBytes) || map_value(memory, :dvrRssBytes) ||
         subtract_bytes(
           get_in_map(dvr_processes, [:totalMemoryBytes]) ||
             get_in_map(dvr_processes, [:totalRssBytes]),
           ingest_memory_bytes
         ))
      |> service_memory_fallback(beam_rss_bytes, beam_runtime_bytes)

    onvif_memory_bytes =
      map_value(memory, :onvifMemoryBytes) || map_value(memory, :onvifRssBytes) ||
        get_in_map(onvif_processes, [:totalMemoryBytes]) ||
        get_in_map(onvif_processes, [:totalRssBytes])

    nginx_memory_bytes =
      map_value(memory, :nginxMemoryBytes) || map_value(memory, :nginxRssBytes) ||
        map_value(snapshot, :nginxMemoryBytes) || map_value(snapshot, :nginxRssBytes)

    host_other_memory_bytes =
      host_other_memory_bytes(map_value(memory, :usedBytes), [
        dvr_memory_bytes,
        ingest_memory_bytes,
        onvif_memory_bytes,
        nginx_memory_bytes
      ])

    %{
      collectedAt: collected_at || DateTime.utc_now() |> DateTime.to_iso8601(),
      unixMs: unix_ms,
      cpuPercent: cpu_percent,
      cpuTotal: get_in_map(cpu, [:aggregate, :total]),
      cpuBusy: get_in_map(cpu, [:aggregate, :busy]),
      beamCpuPercent: beam_cpu_percent,
      beamCpuCorePercent: beam_cpu_core_percent,
      beamCpuTimeJiffies: beam_cpu_time,
      onvifCpuPercent: onvif_cpu_percent,
      onvifCpuCorePercent: onvif_cpu_core_percent,
      onvifCpuTimeJiffies: onvif_cpu_time,
      nginxCpuPercent: nginx_cpu_percent,
      nginxCpuCorePercent: nginx_cpu_core_percent,
      nginxCpuTimeJiffies: nginx_cpu_time,
      ingestCpuPercent: ingest_cpu_percent,
      ingestCpuCorePercent: ingest_cpu_core_percent,
      ingestNativeThreadCpuPercent: ingest_native_thread_cpu_percent,
      ingestNativeThreadCpuCorePercent: ingest_native_thread_cpu_core_percent,
      ingestNativeThreadCpuTimeJiffies: ingest_native_thread_cpu_time,
      ingestProcessCpuPercent: ingest_process_cpu_percent,
      ingestProcessCpuCorePercent: ingest_process_cpu_core_percent,
      ingestRunningStreams: get_in_map(ingest_profile, [:summary, :runningStreams]),
      ingestSampledCpuStreams:
        ingest_native_thread_count || get_in_map(ingest_profile, [:summary, :sampledCpuStreams]),
      ingestNativeThreadStreams: get_in_map(ingest_profile, [:summary, :nativeThreadStreams]),
      ingestProcessStreams: get_in_map(ingest_profile, [:summary, :processStreams]),
      ingestUnknownCpuStreams: get_in_map(ingest_profile, [:summary, :unknownCpuStreams]),
      ingestAvgInputReadMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalInputReadMsPerSecond),
      ingestAvgInputReadCpuMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalInputReadCpuMsPerSecond),
      ingestAvgInputReadCallsPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalInputReadCallsPerSecond),
      ingestAvgPacketProcessMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalPacketProcessMsPerSecond),
      ingestAvgPacketProcessCpuMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalPacketProcessCpuMsPerSecond),
      ingestAvgTimestampNormalizeMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalTimestampNormalizeMsPerSecond),
      ingestAvgWritePacketMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalWritePacketMsPerSecond),
      ingestAvgBitstreamFilterMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalBitstreamFilterMsPerSecond),
      ingestAvgAudioTranscodeMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalAudioTranscodeMsPerSecond),
      ingestAvgWebrtcBroadcastMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalWebrtcBroadcastMsPerSecond),
      ingestAvgArchiveTargetWaitMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalArchiveTargetWaitMsPerSecond),
      ingestAvgArchiveTargetMkdirMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalArchiveTargetMkdirMsPerSecond),
      ingestAvgArchiveCommitNotifyMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalArchiveCommitNotifyMsPerSecond),
      ingestAvgDirectSegmentOpenMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectSegmentOpenMsPerSecond),
      ingestAvgDirectOutputOpenMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectOutputOpenMsPerSecond),
      ingestAvgDirectWriteHeaderMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectWriteHeaderMsPerSecond),
      ingestAvgDirectSegmentCloseMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectSegmentCloseMsPerSecond),
      ingestAvgDirectReorderMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectReorderMsPerSecond),
      ingestAvgDirectMuxTotalMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxTotalMsPerSecond),
      ingestAvgArchiveFmp4DirectMuxMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_direct",
          :directMuxTotalMsPerSecond
        ),
      ingestAvgArchiveFmp4DirectWriteMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_direct",
          :directOutputWriteMsPerSecond
        ),
      ingestAvgArchiveFmp4DirectWriteSelfMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_direct",
          :directOutputWriteSelfMsPerSecond
        ),
      ingestAvgArchiveFmp4DirectWriteFileMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_direct",
          :directOutputWriteFileMsPerSecond
        ),
      ingestAvgArchiveFmp4DirectWriteGatewayWaitMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_direct",
          :directOutputWriteGatewayWaitMsPerSecond
        ),
      ingestAvgArchiveFmp4DirectAvioCallbacksPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_direct",
          :directOutputWriteAvioCallbacksPerSecond
        ),
      ingestAvgArchiveFmp4DirectAvioBytesPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_direct",
          :directOutputWriteAvioBytesPerSecond
        ),
      ingestAvgArchiveFmp4DirectFileWriteBytesPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_direct",
          :directFileWriteBytesPerSecond
        ),
      ingestAvgArchiveFmp4DirectRealFileWriteMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_direct",
          :directFileWriteMsPerSecond
        ),
      ingestAvgArchiveFmp4DirectRealFileWriteCallsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_direct",
          :directFileWriteCallsPerSecond
        ),
      ingestArchiveFmp4DirectStreams:
        ingest_output_mode_streams(ingest_profile, "archive_fmp4_direct"),
      ingestArchiveFmp4DirectMuxTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_direct",
          :directMuxTotalMsPerSecond
        ),
      ingestArchiveFmp4DirectWriteTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_direct",
          :directOutputWriteMsPerSecond
        ),
      ingestArchiveFmp4DirectWriteSelfTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_direct",
          :directOutputWriteSelfMsPerSecond
        ),
      ingestArchiveFmp4DirectWriteFileTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_direct",
          :directOutputWriteFileMsPerSecond
        ),
      ingestArchiveFmp4DirectWriteGatewayWaitTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_direct",
          :directOutputWriteGatewayWaitMsPerSecond
        ),
      ingestArchiveFmp4DirectRealFileWriteTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_direct",
          :directFileWriteMsPerSecond
        ),
      ingestArchiveFmp4DirectRealFileWriteCallsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_direct",
          :directFileWriteCallsPerSecond
        ),
      ingestArchiveFmp4DirectRealFileWriteBytesPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_direct",
          :directFileWriteBytesPerSecond
        ),
      ingestAvgArchiveFmp4LiveBufferMuxMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directMuxTotalMsPerSecond
        ),
      ingestAvgArchiveFmp4LiveBufferWriteMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directOutputWriteMsPerSecond
        ),
      ingestAvgArchiveFmp4LiveBufferWriteSelfMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directOutputWriteSelfMsPerSecond
        ),
      ingestAvgArchiveFmp4LiveBufferWriteFileMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directOutputWriteFileMsPerSecond
        ),
      ingestAvgArchiveFmp4LiveBufferWriteGatewayWaitMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directOutputWriteGatewayWaitMsPerSecond
        ),
      ingestAvgArchiveFmp4LiveBufferAvioCallbacksPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directOutputWriteAvioCallbacksPerSecond
        ),
      ingestAvgArchiveFmp4LiveBufferAvioBytesPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directOutputWriteAvioBytesPerSecond
        ),
      ingestAvgArchiveFmp4LiveBufferFileWriteBytesPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directFileWriteBytesPerSecond
        ),
      ingestAvgArchiveFmp4LiveBufferRealFileWriteMsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directFileWriteMsPerSecond
        ),
      ingestAvgArchiveFmp4LiveBufferRealFileWriteCallsPerSecond:
        ingest_output_mode_avg_per_stream(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directFileWriteCallsPerSecond
        ),
      ingestArchiveFmp4LiveBufferStreams:
        ingest_output_mode_streams(ingest_profile, "archive_fmp4_live_buffer"),
      ingestArchiveFmp4LiveBufferMuxTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directMuxTotalMsPerSecond
        ),
      ingestArchiveFmp4LiveBufferWriteTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directOutputWriteMsPerSecond
        ),
      ingestArchiveFmp4LiveBufferWriteSelfTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directOutputWriteSelfMsPerSecond
        ),
      ingestArchiveFmp4LiveBufferWriteFileTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directOutputWriteFileMsPerSecond
        ),
      ingestArchiveFmp4LiveBufferWriteGatewayWaitTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directOutputWriteGatewayWaitMsPerSecond
        ),
      ingestArchiveFmp4LiveBufferRealFileWriteTotalMsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directFileWriteMsPerSecond
        ),
      ingestArchiveFmp4LiveBufferRealFileWriteCallsPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directFileWriteCallsPerSecond
        ),
      ingestArchiveFmp4LiveBufferRealFileWriteBytesPerSecond:
        ingest_output_mode_total(
          ingest_profile,
          "archive_fmp4_live_buffer",
          :directFileWriteBytesPerSecond
        ),
      ingestAvgDirectMuxSelfMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxSelfMsPerSecond),
      ingestAvgDirectOutputWriteMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectOutputWriteMsPerSecond),
      ingestAvgDirectOutputWriteSelfMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectOutputWriteSelfMsPerSecond),
      ingestAvgDirectOutputWriteFileMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectOutputWriteFileMsPerSecond),
      ingestAvgDirectOutputWriteGatewayWaitMsPerSecond:
        ingest_avg_ms_per_second(
          ingest_profile,
          :totalDirectOutputWriteGatewayWaitMsPerSecond
        ),
      ingestAvgDirectOutputWriteCallsPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalDirectOutputWriteCallsPerSecond),
      ingestAvgDirectOutputWriteBytesPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalDirectOutputWriteBytesPerSecond),
      ingestAvgDirectOutputWriteAvioCallbacksPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalDirectOutputWriteAvioCallbacksPerSecond),
      ingestAvgDirectOutputWriteAvioBytesPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalDirectOutputWriteAvioBytesPerSecond),
      ingestAvgDirectFileWriteMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectFileWriteMsPerSecond),
      ingestAvgDirectFileWriteCallsPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalDirectFileWriteCallsPerSecond),
      ingestAvgDirectFileWriteBytesPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalDirectFileWriteBytesPerSecond),
      ingestAvgDirectOutputWriteAvioAvgBytes:
        number_value(get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteAvioAvgBytes])),
      ingestAvgDirectOutputWriteAvioCallbacksPerCall:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteAvioCallbacksPerCall])
        ),
      ingestAvgDirectOutputWriteSlowCallsPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalDirectOutputWriteSlowCallsPerSecond),
      ingestAvgDirectOutputWriteCpuMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectOutputWriteCpuMsPerSecond),
      ingestAvgDirectMuxSingleStreamMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxSingleStreamMsPerSecond),
      ingestAvgDirectMuxSingleStreamSelfMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxSingleStreamSelfMsPerSecond),
      ingestAvgDirectMuxSingleStreamCpuMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxSingleStreamCpuMsPerSecond),
      ingestAvgDirectMuxFastMultiStreamMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxFastMultiStreamMsPerSecond),
      ingestAvgDirectMuxFastMultiStreamSelfMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxFastMultiStreamSelfMsPerSecond),
      ingestAvgDirectMuxFastMultiStreamCpuMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxFastMultiStreamCpuMsPerSecond),
      ingestAvgDirectMuxReorderFallbackMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxReorderFallbackMsPerSecond),
      ingestAvgDirectMuxReorderFallbackSelfMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxReorderFallbackSelfMsPerSecond),
      ingestAvgDirectMuxReorderFallbackCpuMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMuxReorderFallbackCpuMsPerSecond),
      ingestAvgDirectWriteTrailerMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectWriteTrailerMsPerSecond),
      ingestAvgDirectMp4PatchMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectMp4PatchMsPerSecond),
      ingestAvgDirectTfdtPatchMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectTfdtPatchMsPerSecond),
      ingestAvgDirectVideoTimelinePatchMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectVideoTimelinePatchMsPerSecond),
      ingestAvgDirectContinuousTimelinePatchMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectContinuousTimelinePatchMsPerSecond),
      ingestAvgDirectMp4MetadataCapturePatchesPerSecond:
        ingest_avg_per_stream(
          ingest_profile,
          :totalDirectMp4MetadataCapturePatchesPerSecond
        ),
      ingestAvgDirectMp4MetadataCaptureFallbacksPerSecond:
        ingest_avg_per_stream(
          ingest_profile,
          :totalDirectMp4MetadataCaptureFallbacksPerSecond
        ),
      ingestAvgDirectMp4MetadataCapturePatchBytesPerSecond:
        ingest_avg_per_stream(
          ingest_profile,
          :totalDirectMp4MetadataCapturePatchBytesPerSecond
        ),
      ingestAvgDirectVideoTimelineRepairRunsPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalDirectVideoTimelineRepairRunsPerSecond),
      ingestAvgDirectVideoTimelineRepairSkippedPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalDirectVideoTimelineRepairSkippedPerSecond),
      ingestAvgDirectVideoTimelineRepairSignalsPerSecond:
        ingest_avg_per_stream(ingest_profile, :totalDirectVideoTimelineRepairSignalsPerSecond),
      ingestAvgDirectRenameMsPerSecond:
        ingest_avg_ms_per_second(ingest_profile, :totalDirectRenameMsPerSecond),
      memoryPercent: percent(map_value(memory, :usedBytes), map_value(memory, :totalBytes)),
      memoryUsedBytes: map_value(memory, :usedBytes),
      memoryTotalBytes: map_value(memory, :totalBytes),
      dvrMemoryBytes: dvr_memory_bytes,
      ingestMemoryBytes: ingest_memory_bytes,
      ingestNativeMemoryBytes: ingest_native_memory_bytes,
      ingestProcessMemoryBytes: ingest_process_memory_bytes,
      onvifMemoryBytes: onvif_memory_bytes,
      nginxMemoryBytes: nginx_memory_bytes,
      hostOtherMemoryBytes: host_other_memory_bytes,
      beamRuntimeBytes: beam_runtime_bytes,
      beamMemoryBytes: beam_rss_bytes || beam_runtime_bytes,
      serviceBeamRssBytes: beam_rss_bytes,
      serviceTotalRssBytes: map_value(memory, :serviceTotalRssBytes),
      beamSchedulerNormalCount: get_in_map(beam_schedulers, [:pools, :normal, :count]),
      beamSchedulerNormalSumPercent: get_in_map(beam_schedulers, [:pools, :normal, :sumPercent]),
      beamSchedulerNormalMaxPercent: get_in_map(beam_schedulers, [:pools, :normal, :maxPercent]),
      beamSchedulerNormalAvgPercent: get_in_map(beam_schedulers, [:pools, :normal, :avgPercent]),
      beamSchedulerDirtyCpuCount: get_in_map(beam_schedulers, [:pools, :dirtyCpu, :count]),
      beamSchedulerDirtyCpuSumPercent:
        get_in_map(beam_schedulers, [:pools, :dirtyCpu, :sumPercent]),
      beamSchedulerDirtyCpuMaxPercent:
        get_in_map(beam_schedulers, [:pools, :dirtyCpu, :maxPercent]),
      beamSchedulerDirtyCpuAvgPercent:
        get_in_map(beam_schedulers, [:pools, :dirtyCpu, :avgPercent]),
      beamSchedulerDirtyIoCount: get_in_map(beam_schedulers, [:pools, :dirtyIo, :count]),
      beamSchedulerDirtyIoSumPercent:
        get_in_map(beam_schedulers, [:pools, :dirtyIo, :sumPercent]),
      beamSchedulerDirtyIoMaxPercent:
        get_in_map(beam_schedulers, [:pools, :dirtyIo, :maxPercent]),
      beamSchedulerDirtyIoAvgPercent:
        get_in_map(beam_schedulers, [:pools, :dirtyIo, :avgPercent]),
      beamSchedulerRunQueue: integer_value(map_value(beam_schedulers, :runQueue)),
      beamSchedulerTotalRunQueueLengths:
        integer_value(map_value(beam_schedulers, :totalRunQueueLengths)),
      beamSchedulerTotalActiveTasks: integer_value(map_value(beam_schedulers, :totalActiveTasks)),
      rxBytes: network_totals.rx_bytes,
      txBytes: network_totals.tx_bytes,
      rxBitsPerSecond: network_rate(:rx, unix_ms, network_totals, previous_sample),
      txBitsPerSecond: network_rate(:tx, unix_ms, network_totals, previous_sample),
      networkRxPackets: network_totals.rx_packets,
      networkTxPackets: network_totals.tx_packets,
      networkRxDropped: network_totals.rx_dropped,
      networkTxDropped: network_totals.tx_dropped,
      networkRxErrors: network_totals.rx_errors,
      networkTxErrors: network_totals.tx_errors,
      networkRxPacketsPerSecond:
        sample_counter_rate(
          network_totals.rx_packets,
          previous_sample,
          :networkRxPackets,
          unix_ms
        ),
      networkTxPacketsPerSecond:
        sample_counter_rate(
          network_totals.tx_packets,
          previous_sample,
          :networkTxPackets,
          unix_ms
        ),
      networkRxDroppedPerSecond:
        sample_counter_rate(
          network_totals.rx_dropped,
          previous_sample,
          :networkRxDropped,
          unix_ms
        ),
      networkTxDroppedPerSecond:
        sample_counter_rate(
          network_totals.tx_dropped,
          previous_sample,
          :networkTxDropped,
          unix_ms
        ),
      networkRxErrorsPerSecond:
        sample_counter_rate(network_totals.rx_errors, previous_sample, :networkRxErrors, unix_ms),
      networkTxErrorsPerSecond:
        sample_counter_rate(network_totals.tx_errors, previous_sample, :networkTxErrors, unix_ms),
      systemContextSwitches: counter_value(system_pressure, :contextSwitches),
      systemContextSwitchesPerSecond:
        sample_counter_rate(
          counter_value(system_pressure, :contextSwitches),
          previous_sample,
          :systemContextSwitches,
          unix_ms
        ),
      systemProcessesCreated: counter_value(system_pressure, :processesCreated),
      systemProcessesCreatedPerSecond:
        sample_counter_rate(
          counter_value(system_pressure, :processesCreated),
          previous_sample,
          :systemProcessesCreated,
          unix_ms
        ),
      systemInterrupts: counter_value(system_pressure, :interrupts),
      systemInterruptsPerSecond:
        sample_counter_rate(
          counter_value(system_pressure, :interrupts),
          previous_sample,
          :systemInterrupts,
          unix_ms
        ),
      systemProcsRunning: integer_value(map_value(system_pressure, :procsRunning)),
      systemProcsBlocked: integer_value(map_value(system_pressure, :procsBlocked)),
      systemSoftirqs: counter_value(softirqs, :total),
      systemSoftirqsPerSecond:
        sample_counter_rate(
          counter_value(softirqs, :total),
          previous_sample,
          :systemSoftirqs,
          unix_ms
        ),
      systemNetRxSoftirqs: counter_value(softirqs, :netRx),
      systemNetRxSoftirqsPerSecond:
        sample_counter_rate(
          counter_value(softirqs, :netRx),
          previous_sample,
          :systemNetRxSoftirqs,
          unix_ms
        ),
      systemNetTxSoftirqs: counter_value(softirqs, :netTx),
      systemNetTxSoftirqsPerSecond:
        sample_counter_rate(
          counter_value(softirqs, :netTx),
          previous_sample,
          :systemNetTxSoftirqs,
          unix_ms
        ),
      networkTcpInSegments: counter_value(network_tcp, :inSegments),
      networkTcpInSegmentsPerSecond:
        sample_counter_rate(
          counter_value(network_tcp, :inSegments),
          previous_sample,
          :networkTcpInSegments,
          unix_ms
        ),
      networkTcpOutSegments: counter_value(network_tcp, :outSegments),
      networkTcpOutSegmentsPerSecond:
        sample_counter_rate(
          counter_value(network_tcp, :outSegments),
          previous_sample,
          :networkTcpOutSegments,
          unix_ms
        ),
      networkTcpRetransSegments: counter_value(network_tcp, :retransSegments),
      networkTcpRetransSegmentsPerSecond:
        sample_counter_rate(
          counter_value(network_tcp, :retransSegments),
          previous_sample,
          :networkTcpRetransSegments,
          unix_ms
        ),
      networkTcpInErrors: counter_value(network_tcp, :inErrors),
      networkTcpInErrorsPerSecond:
        sample_counter_rate(
          counter_value(network_tcp, :inErrors),
          previous_sample,
          :networkTcpInErrors,
          unix_ms
        ),
      networkTcpListenOverflows: counter_value(network_tcp_ext, :listenOverflows),
      networkTcpListenOverflowsPerSecond:
        sample_counter_rate(
          counter_value(network_tcp_ext, :listenOverflows),
          previous_sample,
          :networkTcpListenOverflows,
          unix_ms
        ),
      networkTcpListenDrops: counter_value(network_tcp_ext, :listenDrops),
      networkTcpListenDropsPerSecond:
        sample_counter_rate(
          counter_value(network_tcp_ext, :listenDrops),
          previous_sample,
          :networkTcpListenDrops,
          unix_ms
        ),
      networkTcpBacklogDrops: counter_value(network_tcp_ext, :backlogDrops),
      networkTcpBacklogDropsPerSecond:
        sample_counter_rate(
          counter_value(network_tcp_ext, :backlogDrops),
          previous_sample,
          :networkTcpBacklogDrops,
          unix_ms
        ),
      networkTcpReceiveQueueDrops: counter_value(network_tcp_ext, :receiveQueueDrops),
      networkTcpReceiveQueueDropsPerSecond:
        sample_counter_rate(
          counter_value(network_tcp_ext, :receiveQueueDrops),
          previous_sample,
          :networkTcpReceiveQueueDrops,
          unix_ms
        ),
      networkTcpSynRetransmits: counter_value(network_tcp_ext, :synRetransmits),
      networkTcpSynRetransmitsPerSecond:
        sample_counter_rate(
          counter_value(network_tcp_ext, :synRetransmits),
          previous_sample,
          :networkTcpSynRetransmits,
          unix_ms
        ),
      networkTcpTimeouts: counter_value(network_tcp_ext, :timeouts),
      networkTcpTimeoutsPerSecond:
        sample_counter_rate(
          counter_value(network_tcp_ext, :timeouts),
          previous_sample,
          :networkTcpTimeouts,
          unix_ms
        ),
      networkSoftnetProcessed: counter_value(network_softnet, :processed),
      networkSoftnetProcessedPerSecond:
        sample_counter_rate(
          counter_value(network_softnet, :processed),
          previous_sample,
          :networkSoftnetProcessed,
          unix_ms
        ),
      networkSoftnetDropped: counter_value(network_softnet, :dropped),
      networkSoftnetDroppedPerSecond:
        sample_counter_rate(
          counter_value(network_softnet, :dropped),
          previous_sample,
          :networkSoftnetDropped,
          unix_ms
        ),
      networkSoftnetTimeSqueeze: counter_value(network_softnet, :timeSqueeze),
      networkSoftnetTimeSqueezePerSecond:
        sample_counter_rate(
          counter_value(network_softnet, :timeSqueeze),
          previous_sample,
          :networkSoftnetTimeSqueeze,
          unix_ms
        ),
      networkSoftnetFlowLimitCount: counter_value(network_softnet, :flowLimitCount),
      networkSoftnetFlowLimitCountPerSecond:
        sample_counter_rate(
          counter_value(network_softnet, :flowLimitCount),
          previous_sample,
          :networkSoftnetFlowLimitCount,
          unix_ms
        ),
      diskWrittenBytes: integer_value(map_value(disk_flow, :writtenBytes)),
      diskDeletedBytes: integer_value(map_value(disk_flow, :deletedBytes)),
      diskWriteBytesPerSecond:
        counter_rate(
          integer_value(map_value(disk_flow, :writtenBytes)),
          map_value(previous_sample, :diskWrittenBytes),
          unix_ms,
          map_value(previous_sample, :unixMs)
        ),
      diskDeleteBytesPerSecond:
        counter_rate(
          integer_value(map_value(disk_flow, :deletedBytes)),
          map_value(previous_sample, :diskDeletedBytes),
          unix_ms,
          map_value(previous_sample, :unixMs)
        ),
      kernelIoDirtyBytes: integer_value(get_in_map(kernel_io, [:memory, :dirtyBytes])),
      kernelIoWritebackBytes: integer_value(get_in_map(kernel_io, [:memory, :writebackBytes])),
      kernelIoWritebackTmpBytes:
        integer_value(get_in_map(kernel_io, [:memory, :writebackTmpBytes])),
      kernelIoVmDirtyBytes: integer_value(get_in_map(kernel_io, [:vm, :dirtyBytes])),
      kernelIoVmWritebackBytes: integer_value(get_in_map(kernel_io, [:vm, :writebackBytes])),
      kernelIoNrDirtiedPerSecond: number_value(get_in_map(kernel_io, [:vm, :nrDirtiedPerSecond])),
      kernelIoNrWrittenPerSecond: number_value(get_in_map(kernel_io, [:vm, :nrWrittenPerSecond])),
      kernelIoWriteBytesPerSecond:
        number_value(get_in_map(kernel_io, [:totals, :writeBytesPerSecond])),
      kernelIoWritesPerSecond: number_value(get_in_map(kernel_io, [:totals, :writesPerSecond])),
      kernelIoMaxWriteAwaitMs: number_value(get_in_map(kernel_io, [:totals, :maxWriteAwaitMs])),
      kernelIoMaxAquSz: number_value(get_in_map(kernel_io, [:totals, :maxAquSz])),
      kernelIoMaxUtilPercent: number_value(get_in_map(kernel_io, [:totals, :maxUtilPercent])),
      kernelIoPressureSomeMsPerSecond:
        number_value(get_in_map(kernel_io, [:pressure, :some, :msPerSecond])),
      kernelIoPressureFullMsPerSecond:
        number_value(get_in_map(kernel_io, [:pressure, :full, :msPerSecond])),
      kernelIoPressureVolumes: integer_value(get_in_map(kernel_io, [:totals, :pressureVolumes])),
      storageArchiveWrittenBytes: integer_value(map_value(disk_flow, :archiveWrittenBytes)),
      storageArchiveSegments: integer_value(map_value(disk_flow, :archiveSegments)),
      storageArchiveWriteBytesPerSecond:
        storage_archive_write_bytes_per_second(
          disk_flow,
          previous_sample,
          unix_ms
        ),
      storagePreviewWrittenBytes: integer_value(map_value(disk_flow, :previewWrittenBytes)),
      storagePreviewFiles: integer_value(map_value(disk_flow, :previewFiles)),
      storagePreviewTimelapseWriteBytesPerSecond:
        preview_timelapse_write_rate(disk_flow, previous_sample, unix_ms),
      storageTimelapseWrittenBytes: integer_value(map_value(disk_flow, :timelapseWrittenBytes)),
      storageTimelapseFiles: integer_value(map_value(disk_flow, :timelapseFiles)),
      storageTimelapseWriteBytesPerSecond:
        counter_rate(
          integer_value(map_value(disk_flow, :timelapseWrittenBytes)),
          map_value(previous_sample, :storageTimelapseWrittenBytes),
          unix_ms,
          map_value(previous_sample, :unixMs)
        ),
      storageRetentionLogicalDeletedBytes:
        integer_value(map_value(disk_flow, :retentionLogicalDeletedBytes)),
      storageRetentionLogicalDeleteBytesPerSecond:
        counter_rate(
          integer_value(map_value(disk_flow, :retentionLogicalDeletedBytes)),
          map_value(previous_sample, :storageRetentionLogicalDeletedBytes),
          unix_ms,
          map_value(previous_sample, :unixMs)
        ),
      storageRetentionPhysicalDeletedBytes: integer_value(map_value(disk_flow, :deletedBytes)),
      storageRetentionPhysicalDeleteBytesPerSecond:
        counter_rate(
          integer_value(map_value(disk_flow, :deletedBytes)),
          map_value(previous_sample, :storageRetentionPhysicalDeletedBytes),
          unix_ms,
          map_value(previous_sample, :unixMs)
        ),
      deleteQueuePathBlockEntries: integer_value(map_value(delete_queue_path_block, :entries)),
      deleteQueuePathBlockHourEntries:
        integer_value(map_value(delete_queue_path_block, :hourEntries)),
      deleteQueuePathBlockCameraEntries:
        integer_value(map_value(delete_queue_path_block, :cameraEntries)),
      deleteQueuePathBlockQueuedFiles:
        integer_value(map_value(delete_queue_path_block, :deleteQueuedFiles)),
      deleteQueuePathBlockActiveFiles:
        integer_value(map_value(delete_queue_path_block, :deleteActiveFiles)),
      deleteQueuePathBlockDeleteSkips:
        integer_value(map_value(delete_queue, :pathDeleteBlockSkips)),
      deleteQueueCrashRecoveredCompletedDeletes:
        integer_value(map_value(delete_pending_journal, :recoveredCompletedTasks)),
      deleteQueueCrashRecoveredPendingDeletes:
        integer_value(map_value(delete_pending_journal, :recoveredTasks)),
      deleteQueuePendingFileDeletes: integer_value(map_value(delete_queue, :pendingFileDeletes)),
      deleteQueuePendingDirDeletes: integer_value(map_value(delete_queue, :pendingDirDeletes)),
      deleteQueuePendingTasks: integer_value(map_value(delete_queue, :pending)),
      deleteQueueQueuedFileDeletes: integer_value(map_value(delete_queue, :queuedFileDeletes)),
      deleteQueueQueuedDirDeletes: integer_value(map_value(delete_queue, :queuedDirDeletes)),
      deleteQueueQueuedTasks: integer_value(map_value(delete_queue, :queuedDeletes)),
      deleteQueueActiveWorkers: integer_value(map_value(delete_queue, :activeDeletes)),
      deleteQueueActiveFileDeletes: integer_value(map_value(delete_queue, :activeFileDeletes)),
      deleteQueueActiveDirDeletes: integer_value(map_value(delete_queue, :activeDirDeletes)),
      deleteQueueActiveTasks: integer_value(map_value(delete_queue, :activeDeleteTasks)),
      deleteQueueFailures: integer_value(map_value(delete_queue, :failures)),
      deleteQueueFailuresPerSecond:
        counter_rate(
          integer_value(map_value(delete_queue, :failures)),
          map_value(previous_sample, :deleteQueueFailures),
          unix_ms,
          map_value(previous_sample, :unixMs)
        ),
      deleteQueueRetries: integer_value(map_value(delete_queue, :retries)),
      diskIoActive: integer_value(map_value(disk_io, :active)),
      diskIoQueued: integer_value(map_value(disk_io, :queued)),
      diskIoArchivePressureVolumes:
        integer_value(get_in_map(disk_io, [:archiveWritePressure, :volumes])),
      diskIoArchivePressureThrottled:
        integer_value(get_in_map(disk_io, [:archiveWritePressure, :throttled])),
      diskIoArchiveWriteBytesPerSecond:
        disk_io_lane_number(disk_io, "archive_write", :bytesPerSecond),
      diskIoArchiveWriteFilesPerSecond:
        disk_io_lane_number(disk_io, "archive_write", :filesPerSecond),
      diskIoIndexHourOpsPerSecond:
        disk_io_lane_number(disk_io, "archive_index_hour", :opsPerSecond),
      diskIoIndexHourRunMsTotal: disk_io_lane_integer(disk_io, "archive_index_hour", :runMsTotal),
      diskIoIndexHourCompleted: disk_io_lane_integer(disk_io, "archive_index_hour", :completed),
      diskIoIndexHourRunMsPerSecond:
        disk_io_lane_counter_rate(
          disk_io,
          "archive_index_hour",
          :runMsTotal,
          previous_sample,
          :diskIoIndexHourRunMsTotal,
          unix_ms
        ),
      diskIoIndexHourAvgRunMs:
        disk_io_lane_avg_run_ms(
          disk_io,
          "archive_index_hour",
          previous_sample,
          :diskIoIndexHourRunMsTotal,
          :diskIoIndexHourCompleted
        ),
      diskIoCatalogCameraOpsPerSecond:
        disk_io_lane_number(disk_io, "catalog_camera_index", :opsPerSecond),
      diskIoCatalogCameraRunMsTotal:
        disk_io_lane_integer(disk_io, "catalog_camera_index", :runMsTotal),
      diskIoCatalogCameraCompleted:
        disk_io_lane_integer(disk_io, "catalog_camera_index", :completed),
      diskIoCatalogCameraRunMsPerSecond:
        disk_io_lane_counter_rate(
          disk_io,
          "catalog_camera_index",
          :runMsTotal,
          previous_sample,
          :diskIoCatalogCameraRunMsTotal,
          unix_ms
        ),
      diskIoCatalogCameraAvgRunMs:
        disk_io_lane_avg_run_ms(
          disk_io,
          "catalog_camera_index",
          previous_sample,
          :diskIoCatalogCameraRunMsTotal,
          :diskIoCatalogCameraCompleted
        ),
      diskIoCatalogVolumeOpsPerSecond:
        disk_io_lane_number(disk_io, "catalog_volume_index", :opsPerSecond),
      diskIoCatalogVolumeRunMsTotal:
        disk_io_lane_integer(disk_io, "catalog_volume_index", :runMsTotal),
      diskIoCatalogVolumeCompleted:
        disk_io_lane_integer(disk_io, "catalog_volume_index", :completed),
      diskIoCatalogVolumeRunMsPerSecond:
        disk_io_lane_counter_rate(
          disk_io,
          "catalog_volume_index",
          :runMsTotal,
          previous_sample,
          :diskIoCatalogVolumeRunMsTotal,
          unix_ms
        ),
      diskIoCatalogVolumeAvgRunMs:
        disk_io_lane_avg_run_ms(
          disk_io,
          "catalog_volume_index",
          previous_sample,
          :diskIoCatalogVolumeRunMsTotal,
          :diskIoCatalogVolumeCompleted
        ),
      diskIoRetentionOpsPerSecond: disk_io_lane_number(disk_io, "retention_index", :opsPerSecond),
      diskIoRetentionRunMsTotal: disk_io_lane_integer(disk_io, "retention_index", :runMsTotal),
      diskIoRetentionCompleted: disk_io_lane_integer(disk_io, "retention_index", :completed),
      diskIoRetentionRunMsPerSecond:
        disk_io_lane_counter_rate(
          disk_io,
          "retention_index",
          :runMsTotal,
          previous_sample,
          :diskIoRetentionRunMsTotal,
          unix_ms
        ),
      diskIoRetentionAvgRunMs:
        disk_io_lane_avg_run_ms(
          disk_io,
          "retention_index",
          previous_sample,
          :diskIoRetentionRunMsTotal,
          :diskIoRetentionCompleted
        ),
      diskIoVolumeIndexMaterializerOpsPerSecond:
        disk_io_lane_number(disk_io, "volume_index_materializer", :opsPerSecond),
      diskIoVolumeIndexMaterializerRunMsTotal:
        disk_io_lane_integer(disk_io, "volume_index_materializer", :runMsTotal),
      diskIoVolumeIndexMaterializerCompleted:
        disk_io_lane_integer(disk_io, "volume_index_materializer", :completed),
      diskIoVolumeIndexMaterializerRunMsPerSecond:
        disk_io_lane_counter_rate(
          disk_io,
          "volume_index_materializer",
          :runMsTotal,
          previous_sample,
          :diskIoVolumeIndexMaterializerRunMsTotal,
          unix_ms
        ),
      diskIoVolumeIndexMaterializerAvgRunMs:
        disk_io_lane_avg_run_ms(
          disk_io,
          "volume_index_materializer",
          previous_sample,
          :diskIoVolumeIndexMaterializerRunMsTotal,
          :diskIoVolumeIndexMaterializerCompleted
        ),
      diskIoDeleteBytesPerSecond: disk_io_delete_rate(disk_io, :bytesPerSecond),
      diskIoDeleteFilesPerSecond: disk_io_delete_rate(disk_io, :filesPerSecond),
      diskIoDeleteDirsPerSecond: disk_io_delete_rate(disk_io, :dirsPerSecond),
      diskIoLiveBufferDeleteBytesPerSecond:
        disk_io_live_buffer_delete_rate(disk_io, :bytesPerSecond),
      diskIoLiveBufferDeleteFilesPerSecond:
        disk_io_live_buffer_delete_rate(disk_io, :filesPerSecond),
      diskIoLiveBufferDeleteDirsPerSecond:
        disk_io_live_buffer_delete_rate(disk_io, :dirsPerSecond),
      hourIndexHidxAppendCommitCount: index_format_op_count(hour_index_hidx, :appendCommit),
      hourIndexHidxAppendCommitOpsPerSecond:
        index_format_op_rate(
          hour_index_hidx,
          :appendCommit,
          previous_sample,
          :hourIndexHidxAppendCommitCount,
          unix_ms
        ),
      hourIndexHidxAppendCommitAvgMs:
        index_format_op_number(hour_index_hidx, :appendCommit, :avgMs),
      hourIndexHidxAppendCount: index_format_op_count(hour_index_hidx, :append),
      hourIndexHidxAppendOpsPerSecond:
        index_format_op_rate(
          hour_index_hidx,
          :append,
          previous_sample,
          :hourIndexHidxAppendCount,
          unix_ms
        ),
      hourIndexHidxAppendAvgMs: index_format_op_number(hour_index_hidx, :append, :avgMs),
      hourIndexHidxHeaderPatchCount: index_format_op_count(hour_index_hidx, :headerPatch),
      hourIndexHidxHeaderPatchOpsPerSecond:
        index_format_op_rate(
          hour_index_hidx,
          :headerPatch,
          previous_sample,
          :hourIndexHidxHeaderPatchCount,
          unix_ms
        ),
      hourIndexHidxHeaderPatchAvgMs:
        index_format_op_number(hour_index_hidx, :headerPatch, :avgMs),
      hourIndexHidxRewriteCount: index_format_op_count(hour_index_hidx, :rewrite),
      hourIndexHidxRewriteOpsPerSecond:
        index_format_op_rate(
          hour_index_hidx,
          :rewrite,
          previous_sample,
          :hourIndexHidxRewriteCount,
          unix_ms
        ),
      hourIndexHidxRewriteAvgMs: index_format_op_number(hour_index_hidx, :rewrite, :avgMs),
      hourIndexHidxFallbackRewriteCount:
        integer_value(map_value(hour_index_hidx, :fallbackRewriteCount)),
      hourIndexHidxFallbackRewriteOpsPerSecond:
        sample_counter_rate(
          integer_value(map_value(hour_index_hidx, :fallbackRewriteCount)),
          previous_sample,
          :hourIndexHidxFallbackRewriteCount,
          unix_ms
        ),
      hourIndexHidxNativeCommitCount: index_format_op_count(native_hour_index_hidx, :commit),
      hourIndexHidxNativeCommitOpsPerSecond:
        index_format_op_rate(
          native_hour_index_hidx,
          :commit,
          previous_sample,
          :hourIndexHidxNativeCommitCount,
          unix_ms
        ),
      hourIndexHidxNativeCommitAvgMs:
        index_format_op_number(native_hour_index_hidx, :commit, :avgMs),
      hourIndexHidxNativeCreateCount: index_format_op_count(native_hour_index_hidx, :create),
      hourIndexHidxNativeCreateOpsPerSecond:
        index_format_op_rate(
          native_hour_index_hidx,
          :create,
          previous_sample,
          :hourIndexHidxNativeCreateCount,
          unix_ms
        ),
      hourIndexHidxNativeCreateAvgMs:
        index_format_op_number(native_hour_index_hidx, :create, :avgMs),
      hourIndexHidxNativeAppendRecordCount:
        index_format_op_count(native_hour_index_hidx, :appendRecord),
      hourIndexHidxNativeAppendRecordOpsPerSecond:
        index_format_op_rate(
          native_hour_index_hidx,
          :appendRecord,
          previous_sample,
          :hourIndexHidxNativeAppendRecordCount,
          unix_ms
        ),
      hourIndexHidxNativeAppendRecordAvgMs:
        index_format_op_number(native_hour_index_hidx, :appendRecord, :avgMs),
      hourIndexHidxNativeHeaderPatchCount:
        index_format_op_count(native_hour_index_hidx, :headerPatch),
      hourIndexHidxNativeHeaderPatchOpsPerSecond:
        index_format_op_rate(
          native_hour_index_hidx,
          :headerPatch,
          previous_sample,
          :hourIndexHidxNativeHeaderPatchCount,
          unix_ms
        ),
      hourIndexHidxNativeHeaderPatchAvgMs:
        index_format_op_number(native_hour_index_hidx, :headerPatch, :avgMs),
      hourIndexHidxNativePrefixTrimCount:
        index_format_op_count(native_hour_index_hidx, :prefixTrim),
      hourIndexHidxNativePrefixTrimOpsPerSecond:
        index_format_op_rate(
          native_hour_index_hidx,
          :prefixTrim,
          previous_sample,
          :hourIndexHidxNativePrefixTrimCount,
          unix_ms
        ),
      hourIndexHidxNativePrefixTrimAvgMs:
        index_format_op_number(native_hour_index_hidx, :prefixTrim, :avgMs),
      hourIndexHidxNativeQueuePendingGroups:
        integer_value(map_value(native_hour_index_hidx_queue, :pendingGroups)),
      hourIndexHidxNativeQueuePendingIntents:
        integer_value(map_value(native_hour_index_hidx_queue, :pendingIntents)),
      hourIndexHidxNativeQueueOldestQueuedMs:
        integer_value(map_value(native_hour_index_hidx_queue, :oldestQueuedMs)),
      hourIndexHidxNativeQueueFlusherRunning:
        bool_int(map_value(native_hour_index_hidx_queue, :flusherRunning)),
      hourIndexHidxNativeQueueEnqueueCalls:
        integer_value(map_value(native_hour_index_hidx_queue, :enqueueCalls)),
      hourIndexHidxNativeQueueEnqueueCallsPerSecond:
        native_hidx_queue_counter_rate(
          native_hour_index_hidx_queue,
          :enqueueCalls,
          previous_sample,
          :hourIndexHidxNativeQueueEnqueueCalls,
          unix_ms
        ),
      hourIndexHidxNativeQueueEnqueuedGroups:
        integer_value(map_value(native_hour_index_hidx_queue, :enqueuedGroups)),
      hourIndexHidxNativeQueueEnqueuedGroupsPerSecond:
        native_hidx_queue_counter_rate(
          native_hour_index_hidx_queue,
          :enqueuedGroups,
          previous_sample,
          :hourIndexHidxNativeQueueEnqueuedGroups,
          unix_ms
        ),
      hourIndexHidxNativeQueueEnqueuedIntents:
        integer_value(map_value(native_hour_index_hidx_queue, :enqueuedIntents)),
      hourIndexHidxNativeQueueEnqueuedIntentsPerSecond:
        native_hidx_queue_counter_rate(
          native_hour_index_hidx_queue,
          :enqueuedIntents,
          previous_sample,
          :hourIndexHidxNativeQueueEnqueuedIntents,
          unix_ms
        ),
      hourIndexHidxNativeQueueCoalescedGroups:
        integer_value(map_value(native_hour_index_hidx_queue, :coalescedGroups)),
      hourIndexHidxNativeQueueCoalescedGroupsPerSecond:
        native_hidx_queue_counter_rate(
          native_hour_index_hidx_queue,
          :coalescedGroups,
          previous_sample,
          :hourIndexHidxNativeQueueCoalescedGroups,
          unix_ms
        ),
      hourIndexHidxNativeQueueFlushCalls:
        integer_value(map_value(native_hour_index_hidx_queue, :flushCalls)),
      hourIndexHidxNativeQueueFlushCallsPerSecond:
        native_hidx_queue_counter_rate(
          native_hour_index_hidx_queue,
          :flushCalls,
          previous_sample,
          :hourIndexHidxNativeQueueFlushCalls,
          unix_ms
        ),
      hourIndexHidxNativeQueueFlushedGroups:
        integer_value(map_value(native_hour_index_hidx_queue, :flushedGroups)),
      hourIndexHidxNativeQueueFlushedGroupsPerSecond:
        native_hidx_queue_counter_rate(
          native_hour_index_hidx_queue,
          :flushedGroups,
          previous_sample,
          :hourIndexHidxNativeQueueFlushedGroups,
          unix_ms
        ),
      hourIndexHidxNativeQueueFlushedIntents:
        integer_value(map_value(native_hour_index_hidx_queue, :flushedIntents)),
      hourIndexHidxNativeQueueFlushedIntentsPerSecond:
        native_hidx_queue_counter_rate(
          native_hour_index_hidx_queue,
          :flushedIntents,
          previous_sample,
          :hourIndexHidxNativeQueueFlushedIntents,
          unix_ms
        ),
      hourIndexHidxNativeQueueFailedGroups:
        integer_value(map_value(native_hour_index_hidx_queue, :failedGroups)),
      hourIndexHidxNativeQueueFailedGroupsPerSecond:
        native_hidx_queue_counter_rate(
          native_hour_index_hidx_queue,
          :failedGroups,
          previous_sample,
          :hourIndexHidxNativeQueueFailedGroups,
          unix_ms
        ),
      hourIndexHidxNativeFailures: integer_value(map_value(native_hour_index_hidx, :failures)),
      hourIndexHidxNativeFailuresPerSecond:
        sample_counter_rate(
          integer_value(map_value(native_hour_index_hidx, :failures)),
          previous_sample,
          :hourIndexHidxNativeFailures,
          unix_ms
        ),
      hourIndexHidxNativeFallbacks: integer_value(map_value(native_hour_index_hidx, :fallbacks)),
      hourIndexHidxNativeFallbacksPerSecond:
        sample_counter_rate(
          integer_value(map_value(native_hour_index_hidx, :fallbacks)),
          previous_sample,
          :hourIndexHidxNativeFallbacks,
          unix_ms
        ),
      cameraIndexCidxPatchCount: index_format_op_count(camera_index_cidx, :patch),
      cameraIndexCidxPatchOpsPerSecond:
        index_format_op_rate(
          camera_index_cidx,
          :patch,
          previous_sample,
          :cameraIndexCidxPatchCount,
          unix_ms
        ),
      cameraIndexCidxPatchAvgMs: index_format_op_number(camera_index_cidx, :patch, :avgMs),
      cameraIndexCidxPatchBatchCount: index_format_op_count(camera_index_cidx, :patchBatch),
      cameraIndexCidxPatchBatchOpsPerSecond:
        index_format_op_rate(
          camera_index_cidx,
          :patchBatch,
          previous_sample,
          :cameraIndexCidxPatchBatchCount,
          unix_ms
        ),
      cameraIndexCidxPatchBatchAvgMs:
        index_format_op_number(camera_index_cidx, :patchBatch, :avgMs),
      cameraIndexCidxPatchBatchRequestCount:
        index_format_op_count(camera_index_cidx, :patchBatch, :batchRequestCount),
      cameraIndexCidxPatchBatchAvgRequestsPerBatch:
        index_format_op_number(camera_index_cidx, :patchBatch, :avgRequestsPerBatch),
      cameraIndexCidxPatchBatchAvgMsPerRequest:
        index_format_op_number(camera_index_cidx, :patchBatch, :avgMsPerRequest),
      cameraIndexCidxRewriteCount: index_format_op_count(camera_index_cidx, :rewrite),
      cameraIndexCidxRewriteOpsPerSecond:
        index_format_op_rate(
          camera_index_cidx,
          :rewrite,
          previous_sample,
          :cameraIndexCidxRewriteCount,
          unix_ms
        ),
      cameraIndexCidxRewriteAvgMs: index_format_op_number(camera_index_cidx, :rewrite, :avgMs),
      cameraIndexCidxLoadCount: index_format_op_count(camera_index_cidx, :load),
      cameraIndexCidxLoadOpsPerSecond:
        index_format_op_rate(
          camera_index_cidx,
          :load,
          previous_sample,
          :cameraIndexCidxLoadCount,
          unix_ms
        ),
      cameraIndexCidxLoadAvgMs: index_format_op_number(camera_index_cidx, :load, :avgMs),
      cameraIndexCidxFallbackRewriteCount:
        integer_value(map_value(camera_index_cidx, :fallbackRewriteCount)),
      cameraIndexCidxFallbackRewriteOpsPerSecond:
        sample_counter_rate(
          integer_value(map_value(camera_index_cidx, :fallbackRewriteCount)),
          previous_sample,
          :cameraIndexCidxFallbackRewriteCount,
          unix_ms
        ),
      writeQueueTargetRequestsPerSecond:
        number_value(get_in_map(ingest_profile, [:summary, :totalArchiveTargetRequestsPerSecond])),
      writeQueueTargetLocalRequestsPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalArchiveTargetLocalRequestsPerSecond])
        ),
      writeQueueTargetWaitMsPerSecond:
        number_value(get_in_map(ingest_profile, [:summary, :totalArchiveTargetWaitMsPerSecond])),
      writeQueueTargetAvgWaitMs:
        number_value(get_in_map(ingest_profile, [:summary, :totalArchiveTargetAvgWaitMs])),
      writeQueueTargetMaxWaitMs:
        number_value(get_in_map(ingest_profile, [:summary, :archiveTargetMaxWaitMs])),
      writeQueueTargetTimeoutsPerSecond:
        number_value(get_in_map(ingest_profile, [:summary, :totalArchiveTargetTimeoutsPerSecond])),
      ingestInputReadCpuMsPerSecond:
        number_value(get_in_map(ingest_profile, [:summary, :totalInputReadCpuMsPerSecond])),
      ingestInputReadCpuRatio:
        number_value(get_in_map(ingest_profile, [:summary, :totalInputReadCpuRatio])),
      ingestInputReadCallsPerSecond:
        number_value(get_in_map(ingest_profile, [:summary, :totalInputReadCallsPerSecond])),
      ingestInputReadCpuMsPerCall:
        number_value(get_in_map(ingest_profile, [:summary, :totalInputReadCpuMsPerCall])),
      ingestInputReadPacketsPerCall:
        number_value(get_in_map(ingest_profile, [:summary, :totalInputReadPacketsPerCall])),
      ingestInputReadEmptyPerCall:
        number_value(get_in_map(ingest_profile, [:summary, :totalInputReadEmptyPerCall])),
      ingestInputReadErrorsPerCall:
        number_value(get_in_map(ingest_profile, [:summary, :totalInputReadErrorsPerCall])),
      ingestPacketProcessCpuMsPerSecond:
        number_value(get_in_map(ingest_profile, [:summary, :totalPacketProcessCpuMsPerSecond])),
      ingestPacketProcessCpuRatio:
        number_value(get_in_map(ingest_profile, [:summary, :totalPacketProcessCpuRatio])),
      ingestDirectOutputWriteMsPerSecond:
        number_value(get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteMsPerSecond])),
      ingestDirectOutputWriteCallsPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteCallsPerSecond])
        ),
      ingestDirectOutputWriteBytesPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteBytesPerSecond])
        ),
      ingestDirectOutputWriteSelfMsPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteSelfMsPerSecond])
        ),
      ingestDirectOutputWriteFileMsPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteFileMsPerSecond])
        ),
      ingestDirectOutputWriteGatewayWaitMsPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteGatewayWaitMsPerSecond])
        ),
      ingestDirectOutputWriteAvioCallbacksPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteAvioCallbacksPerSecond])
        ),
      ingestDirectOutputWriteAvioBytesPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteAvioBytesPerSecond])
        ),
      ingestDirectOutputWriteSlowCallsPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteSlowCallsPerSecond])
        ),
      ingestDirectFileWriteMsPerSecond:
        number_value(get_in_map(ingest_profile, [:summary, :totalDirectFileWriteMsPerSecond])),
      ingestDirectFileWriteCallsPerSecond:
        number_value(get_in_map(ingest_profile, [:summary, :totalDirectFileWriteCallsPerSecond])),
      ingestDirectFileWriteBytesPerSecond:
        number_value(get_in_map(ingest_profile, [:summary, :totalDirectFileWriteBytesPerSecond])),
      ingestDirectIoGatewayWriteWaitMsPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectIoGatewayWriteWaitMsPerSecond])
        ),
      ingestDirectIoGatewayWriteWaitsPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectIoGatewayWriteWaitsPerSecond])
        ),
      ingestDirectOutputWriteMaxMs:
        number_value(get_in_map(ingest_profile, [:summary, :directOutputWriteMaxMs])),
      ingestDirectOutputWriteP95Ms:
        number_value(
          get_in_map(ingest_profile, [:summary, :directOutputWriteP95Ms]) ||
            get_in_map(ingest_profile, [:summary, :streamStats, :directOutputWriteP95Ms, :p95])
        ),
      ingestDirectOutputWriteCpuMsPerSecond:
        number_value(
          get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteCpuMsPerSecond])
        ),
      ingestDirectOutputWriteCpuRatio:
        number_value(get_in_map(ingest_profile, [:summary, :totalDirectOutputWriteCpuRatio])),
      writeQueueTargetMailboxPending:
        integer_value(map_value(write_target_broker, :mailboxPending)),
      writeQueueTargetMaxMailboxPending:
        integer_value(map_value(write_target_broker, :maxMailboxPending)),
      writeQueueCommitPending: integer_value(map_value(write_commit_queue, :pending)),
      writeQueueCommitMailboxPending:
        integer_value(map_value(write_commit_queue, :mailboxPending)),
      writeQueueCommitProcessed: integer_value(map_value(write_commit_queue, :processed)),
      writeQueueCommitFailures: integer_value(map_value(write_commit_queue, :failures)),
      indexMaterializationLagHourMs: integer_value(map_value(actual_hidx_materializer, :lagMs)),
      indexMaterializationLagCameraMs: integer_value(map_value(actual_cidx_materializer, :lagMs)),
      indexMaterializationLagPreviewMs:
        integer_value(map_value(actual_pidx_materializer, :lagMs)),
      indexMaterializationLagVolumeMs:
        integer_value(map_value(volume_index_materializer, :oldestPendingAgeMs)),
      actualHidxMaterializerPendingDirtyHours:
        integer_value(map_value(actual_hidx_materializer, :pendingDirtyHours)),
      actualHidxMaterializerAcks: integer_value(map_value(actual_hidx_materializer, :acks)),
      actualHidxMaterializerAcksPerSecond:
        sample_counter_rate(
          integer_value(map_value(actual_hidx_materializer, :acks)),
          previous_sample,
          :actualHidxMaterializerAcks,
          unix_ms
        ),
      actualHidxMaterializerWrites: integer_value(map_value(actual_hidx_materializer, :writes)),
      actualHidxMaterializerWritesPerSecond:
        sample_counter_rate(
          integer_value(map_value(actual_hidx_materializer, :writes)),
          previous_sample,
          :actualHidxMaterializerWrites,
          unix_ms
        ),
      actualHidxMaterializerFailures:
        integer_value(map_value(actual_hidx_materializer, :failures)),
      actualHidxMaterializerFailuresPerSecond:
        sample_counter_rate(
          integer_value(map_value(actual_hidx_materializer, :failures)),
          previous_sample,
          :actualHidxMaterializerFailures,
          unix_ms
        ),
      actualHidxMaterializerLastDurationMs:
        integer_value(map_value(actual_hidx_materializer, :lastDurationMs)),
      actualHidxMaterializerLastWritten:
        integer_value(map_value(actual_hidx_materializer, :lastWritten)),
      actualCidxMaterializerPendingCameras:
        integer_value(map_value(actual_cidx_materializer, :pendingCameras)),
      actualCidxMaterializerPendingHours:
        integer_value(map_value(actual_cidx_materializer, :pendingHours)),
      actualCidxMaterializerAcks: integer_value(map_value(actual_cidx_materializer, :acks)),
      actualCidxMaterializerAcksPerSecond:
        sample_counter_rate(
          integer_value(map_value(actual_cidx_materializer, :acks)),
          previous_sample,
          :actualCidxMaterializerAcks,
          unix_ms
        ),
      actualCidxMaterializerWrites: integer_value(map_value(actual_cidx_materializer, :writes)),
      actualCidxMaterializerWritesPerSecond:
        sample_counter_rate(
          integer_value(map_value(actual_cidx_materializer, :writes)),
          previous_sample,
          :actualCidxMaterializerWrites,
          unix_ms
        ),
      actualCidxMaterializerFailures:
        integer_value(map_value(actual_cidx_materializer, :failures)),
      actualCidxMaterializerFailuresPerSecond:
        sample_counter_rate(
          integer_value(map_value(actual_cidx_materializer, :failures)),
          previous_sample,
          :actualCidxMaterializerFailures,
          unix_ms
        ),
      actualCidxMaterializerLastDurationMs:
        integer_value(map_value(actual_cidx_materializer_runtime, :lastDurationMs)),
      actualCidxMaterializerLastWritten:
        integer_value(map_value(actual_cidx_materializer_runtime, :lastWritten)),
      actualPidxMaterializerPendingCameras:
        integer_value(map_value(actual_pidx_materializer, :pendingCameras)),
      actualPidxMaterializerPendingHours:
        integer_value(map_value(actual_pidx_materializer, :pendingHours)),
      actualPidxMaterializerPendingJobs:
        sum_numbers([
          map_value(actual_pidx_materializer, :pendingHours),
          map_value(actual_pidx_materializer, :pendingCameras)
        ]),
      actualPidxMaterializerAcks: integer_value(map_value(actual_pidx_materializer, :acks)),
      actualPidxMaterializerAcksPerSecond:
        sample_counter_rate(
          integer_value(map_value(actual_pidx_materializer, :acks)),
          previous_sample,
          :actualPidxMaterializerAcks,
          unix_ms
        ),
      actualPidxMaterializerWrites: integer_value(map_value(actual_pidx_materializer, :writes)),
      actualPidxMaterializerWritesPerSecond:
        sample_counter_rate(
          integer_value(map_value(actual_pidx_materializer, :writes)),
          previous_sample,
          :actualPidxMaterializerWrites,
          unix_ms
        ),
      actualPidxMaterializerFailures:
        integer_value(map_value(actual_pidx_materializer, :failures)),
      actualPidxMaterializerFailuresPerSecond:
        sample_counter_rate(
          integer_value(map_value(actual_pidx_materializer, :failures)),
          previous_sample,
          :actualPidxMaterializerFailures,
          unix_ms
        ),
      actualPidxMaterializerLastDurationMs:
        integer_value(map_value(actual_pidx_materializer, :lastDurationMs)),
      actualPidxMaterializerLastAttempted:
        integer_value(map_value(actual_pidx_materializer, :lastAttempted)),
      actualPidxMaterializerLastWritten:
        integer_value(map_value(actual_pidx_materializer, :lastWritten)),
      actualPidxMaterializerLastFailed:
        integer_value(map_value(actual_pidx_materializer, :lastFailed)),
      storageTotalAvailableBytes: storage_pressure.total_available_bytes,
      storageTotalBytes: storage_pressure.total_bytes,
      storageMaxVolumeUsedPercent: storage_pressure.max_used_percent,
      storageVolumesAboveHighWatermark: storage_pressure.volumes_above_high_watermark,
      storageVolumesFull: storage_pressure.volumes_full,
      storagePressureVolumes: storage_pressure.volume_count,
      serviceCpuPercent: service_cpu_percent,
      beamOtherCpuPercent: beam_other_cpu_percent,
      serviceOtherCpuPercent: service_other_cpu_percent,
      hostOtherCpuPercent: host_other_cpu_percent,
      processCount: get_in_map(processes, [:summary, :total]),
      threadCount: get_in_map(processes, [:summary, :threads]),
      disks: history_disks(disks),
      rootDiskPercent: disk_percent(root_disk),
      rootDiskUsedBytes: map_value(root_disk, :usedBytes),
      rootDiskTotalBytes: map_value(root_disk, :totalBytes),
      dvrDiskPath: disk_path(dvr_disk),
      dvrDiskPercent: disk_percent(dvr_disk),
      dvrDiskUsedBytes: map_value(dvr_disk, :usedBytes),
      dvrDiskTotalBytes: map_value(dvr_disk, :totalBytes),
      streamConfigOn: integer_value(map_value(streams, :configOn)),
      streamConfigOff: integer_value(map_value(streams, :configOff)),
      streamRuntimeOn: integer_value(map_value(streams, :runtimeOn)),
      streamRuntimeOff: integer_value(map_value(streams, :runtimeOff)),
      streamRuntimeStopping: integer_value(map_value(streams, :runtimeStopping)),
      streamArchiveWriting: integer_value(map_value(streams, :archiveWriting)),
      streamArchiveNotWriting: integer_value(map_value(streams, :archiveNotWriting)),
      streamLiveBufferActive: integer_value(map_value(streams, :liveBufferActive))
    }
  end

  @impl true
  def init(opts) do
    Process.flag(:fullsweep_after, 10)
    ensure_history_tables()

    path = Keyword.get(opts, :path, SesameDvr.system_metrics_history_path())

    interval_ms =
      Keyword.get(opts, :interval_ms, SesameDvr.system_metrics_history_interval_ms())

    retention_ms =
      Keyword.get(opts, :retention_ms, SesameDvr.system_metrics_history_retention_ms())

    state =
      %{
        path: path,
        interval_ms: max(interval_ms, 1_000),
        retention_ms: max(retention_ms, 60_000),
        samples: [],
        ingest_native_thread_cpu_sample: nil,
        history_json_cache: %{},
        last_rewrite_ms: System.monotonic_time(:millisecond),
        history_load_status: "loading",
        history_load_error: nil,
        history_load_started_at_ms: System.monotonic_time(:millisecond),
        history_load_completed_at_ms: nil,
        history_load_file_count: 0,
        history_load_legacy_file: false,
        history_load_sample_count: 0,
        history_load_ref: nil,
        history_load_pid: nil
      }
      |> start_history_load()

    publish_history_snapshot(state)

    {:ok, schedule_sample(state, 1_000)}
  end

  @impl true
  def handle_call({:history, range}, _from, state) do
    state = maybe_record_empty_history_sample(state)
    {:reply, response(state, range, max_points: false), state}
  end

  def handle_call(:history_snapshot, _from, state) do
    {:reply, history_response_snapshot(state), state}
  end

  def handle_call({:history_json, range, opts}, _from, state) do
    state = maybe_record_empty_history_sample(state)
    {json, state} = response_json(state, range, opts)
    {:reply, json, state}
  end

  @impl true
  def handle_call(:record_now, _from, state) do
    state = record_sample(state)
    {:reply, {:ok, List.first(state.samples)}, state}
  end

  @impl true
  def handle_info({ref, {:ok, load_result}}, %{history_load_ref: ref} = state) do
    Process.demonitor(ref, [:flush])

    state =
      state
      |> finish_history_load(load_result)
      |> publish_and_return()

    {:noreply, state, :hibernate}
  end

  def handle_info({ref, {:error, reason}}, %{history_load_ref: ref} = state) do
    Process.demonitor(ref, [:flush])

    state =
      state
      |> fail_history_load(reason)
      |> publish_and_return()

    {:noreply, state, :hibernate}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{history_load_ref: ref} = state) do
    state =
      state
      |> fail_history_load(reason)
      |> publish_and_return()

    {:noreply, state, :hibernate}
  end

  def handle_info(:sample, state) do
    {:noreply, state |> record_sample() |> schedule_sample(), :hibernate}
  end

  defp schedule_sample(state, delay_ms \\ nil) do
    Process.send_after(self(), :sample, delay_ms || state.interval_ms)
    state
  end

  defp start_history_load(state) do
    task =
      Task.async(fn ->
        try do
          {:ok, load_history_storage(state.path, state.retention_ms)}
        rescue
          error -> {:error, Exception.message(error)}
        catch
          kind, reason -> {:error, inspect({kind, reason})}
        end
      end)

    %{state | history_load_ref: task.ref, history_load_pid: task.pid}
  end

  defp finish_history_load(state, result) do
    samples =
      state.samples
      |> merge_history_samples(Map.get(result, :samples, []), state.retention_ms)
      |> compact_in_memory_samples()

    legacy_file? = Map.get(result, :legacy_file, false)

    %{
      state
      | samples: samples,
        history_json_cache: %{},
        last_rewrite_ms: if(legacy_file?, do: 0, else: state.last_rewrite_ms),
        history_load_status: "ready",
        history_load_error: nil,
        history_load_completed_at_ms: System.monotonic_time(:millisecond),
        history_load_file_count: Map.get(result, :file_count, 0),
        history_load_legacy_file: legacy_file?,
        history_load_sample_count: length(samples),
        history_load_ref: nil,
        history_load_pid: nil
    }
  end

  defp fail_history_load(state, reason) do
    %{
      state
      | history_load_status: "failed",
        history_load_error: inspect(reason),
        history_load_completed_at_ms: System.monotonic_time(:millisecond),
        history_load_ref: nil,
        history_load_pid: nil
    }
  end

  defp publish_and_return(state) do
    publish_history_snapshot(state)
    clear_history_json_cache(:force)
    state
  end

  defp maybe_record_empty_history_sample(%{samples: [], history_load_status: "loading"} = state),
    do: state

  defp maybe_record_empty_history_sample(%{samples: []} = state), do: record_sample(state)
  defp maybe_record_empty_history_sample(state), do: state

  defp merge_history_samples(current_samples, loaded_samples, retention_ms) do
    current_samples
    |> List.wrap()
    |> Kernel.++(List.wrap(loaded_samples))
    |> Enum.reduce(%{}, fn sample, acc ->
      case map_value(sample, :unixMs) do
        unix_ms when is_number(unix_ms) -> Map.put(acc, round(unix_ms), sample)
        _other -> acc
      end
    end)
    |> Map.values()
    |> Enum.sort_by(&(map_value(&1, :unixMs) || 0), :desc)
    |> trim_samples(retention_ms)
  end

  defp ensure_history_tables do
    ensure_history_table(@snapshot_table, [
      :named_table,
      :public,
      :set,
      {:read_concurrency, true}
    ])

    ensure_history_table(@json_cache_table, [
      :named_table,
      :public,
      :set,
      {:read_concurrency, true},
      {:write_concurrency, true}
    ])
  end

  defp ensure_history_table(table, opts) do
    case :ets.whereis(table) do
      :undefined ->
        _ = :ets.new(table, opts)
        :ok

      _tid ->
        :ok
    end
  rescue
    ArgumentError -> :ok
  end

  defp stale_history_snapshot(reason) do
    snapshot =
      case published_history_snapshot() do
        {:ok, snapshot} -> snapshot
        :error -> history_from_file_snapshot()
      end

    mark_history_snapshot_stale(snapshot, reason)
  end

  defp history_response_snapshot(state, opts \\ []) do
    samples =
      if Keyword.get(opts, :published, false) do
        published_snapshot_samples(state.samples)
      else
        state.samples
      end

    %{
      path: state.path,
      interval_ms: state.interval_ms,
      retention_ms: state.retention_ms,
      historyStorage: history_storage_status(state),
      samples: samples
    }
  end

  defp published_snapshot_samples(samples) when is_list(samples) do
    Enum.take(samples, @published_snapshot_max_samples)
  end

  defp published_snapshot_samples(_samples), do: []

  defp history_storage_status(%{} = state) do
    %{
      mode: @history_storage_mode,
      legacyPath: state.path,
      chunkDir: history_chunk_dir(state.path),
      loadStatus: Map.get(state, :history_load_status, "ready"),
      loadError: Map.get(state, :history_load_error),
      loadFileCount: Map.get(state, :history_load_file_count, 0),
      loadLegacyFile: Map.get(state, :history_load_legacy_file, false),
      loadSampleCount:
        Map.get(state, :history_load_sample_count, length(Map.get(state, :samples, []))),
      loading: Map.get(state, :history_load_status) == "loading"
    }
  end

  defp publish_history_snapshot(state) do
    case :ets.whereis(@snapshot_table) do
      :undefined ->
        :ok

      _tid ->
        :ets.insert(
          @snapshot_table,
          {@snapshot_key, history_response_snapshot(state, published: true)}
        )

        :ok
    end
  rescue
    ArgumentError -> :ok
  end

  defp published_history_snapshot do
    case :ets.whereis(@snapshot_table) do
      :undefined ->
        :error

      _tid ->
        case :ets.lookup(@snapshot_table, @snapshot_key) do
          [{@snapshot_key, snapshot}] when is_map(snapshot) -> {:ok, snapshot}
          _other -> :error
        end
    end
  rescue
    ArgumentError -> :error
  end

  defp clear_history_json_cache(mode \\ :throttled)

  defp clear_history_json_cache(:force) do
    case :ets.whereis(@json_cache_table) do
      :undefined -> :ok
      tid -> clear_history_json_cache_now(tid)
    end
  rescue
    ArgumentError -> :ok
  end

  defp clear_history_json_cache(:throttled) do
    case :ets.whereis(@json_cache_table) do
      :undefined ->
        :ok

      tid ->
        now_ms = System.monotonic_time(:millisecond)

        case :ets.lookup(tid, @history_json_cache_last_clear_key) do
          [{@history_json_cache_last_clear_key, last_clear_ms}]
          when is_integer(last_clear_ms) and
                 now_ms - last_clear_ms < @history_json_cache_clear_interval_ms ->
            :ok

          _other ->
            clear_history_json_cache_now(tid, now_ms)
        end
    end
  rescue
    ArgumentError -> :ok
  end

  defp clear_history_json_cache_now(tid, now_ms \\ System.monotonic_time(:millisecond)) do
    :ets.delete_all_objects(tid)
    :ets.insert(tid, {@history_json_cache_last_clear_key, now_ms})
    :ok
  end

  defp record_sample(state) do
    snapshot =
      SystemMetrics.snapshot(
        cache_ttl_ms: SesameDvr.system_metrics_history_snapshot_cache_ttl_ms(),
        include_process_samples: false,
        # History sampling runs periodically and must stay cheap on hosts with
        # thousands of ffmpeg/RTSP helper processes. Full /proc process scans are
        # still available from the live metrics endpoint when explicitly needed.
        include_os_processes: false,
        include_beam_processes: false,
        include_beam_state_size: false,
        include_archive_orphans: false,
        # Kernel IO reads cheap /proc counters. Keep it gated by runtime debug,
        # but do not enable the full heavy debug diagnostics snapshot here.
        include_kernel_io: SesameDvr.debug_enabled?(),
        include_network_tuning: false
      )
      |> maybe_put_ingest_profile()
      |> maybe_put_materialization_lag_stats()

    ingest_native_thread_cpu_sample = ingest_native_thread_cpu_sample(snapshot)
    snapshot = Map.put(snapshot, :ingestNativeThreadCpuSample, ingest_native_thread_cpu_sample)
    previous = List.first(state.samples)

    sample =
      sample_from_snapshot(snapshot, previous,
        previous_ingest_native_thread_cpu_sample: Map.get(state, :ingest_native_thread_cpu_sample)
      )

    samples =
      [sample | state.samples]
      |> trim_samples(state.retention_ms)
      |> compact_in_memory_samples()

    state =
      state
      |> Map.put(:samples, samples)
      |> Map.put(:ingest_native_thread_cpu_sample, ingest_native_thread_cpu_sample)
      |> Map.put(:history_json_cache, %{})

    publish_history_snapshot(state)
    clear_history_json_cache()
    persist_sample(state, sample)
  rescue
    error ->
      Logger.warning("System metrics history sample failed: #{Exception.message(error)}")
      state
  catch
    kind, reason ->
      Logger.warning("System metrics history sample failed: #{inspect({kind, reason})}")
      state
  end

  defp maybe_put_materialization_lag_stats(snapshot) do
    snapshot
    |> maybe_put_volume_index_materializer_stats()
    |> maybe_put_actual_index_state_stats()
  end

  defp maybe_put_volume_index_materializer_stats(snapshot) do
    retention = map_value(snapshot, :retention)

    if map_value(retention, :volumeIndexMaterializer) do
      snapshot
    else
      # Regular history sampling intentionally keeps the full Retention/WAL
      # snapshot disabled; enabling it here would make every chart sample pay
      # for heavy retention diagnostics. The lag chart only needs cached ETS
      # stats from the autonomous materializers, so enrich the lightweight
      # snapshot with those narrow stats directly.
      retention =
        retention
        |> ensure_map()
        |> put_if_missing(
          :volumeIndexMaterializer,
          safe_materializer_stats(VolumeIndexMaterializer)
        )

      Map.put(snapshot, :retention, retention)
    end
  end

  defp maybe_put_actual_index_state_stats(snapshot) do
    caches = map_value(snapshot, :caches) || map_value(snapshot, :cache)

    if map_value(caches, :actualIndexState) do
      snapshot
    else
      caches =
        caches
        |> ensure_map()
        |> put_if_missing(:actualIndexState, safe_actual_index_state_stats())

      Map.put(snapshot, :caches, caches)
    end
  end

  defp safe_actual_index_state_stats do
    ActualIndexState.stats()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp safe_materializer_stats(module) do
    module.stats(50)
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp persist_sample(state, sample) do
    now_ms = System.monotonic_time(:millisecond)

    cond do
      state.samples == [] ->
        state

      now_ms - state.last_rewrite_ms >= @file_rewrite_interval_ms ->
        rewrite_file(state)
        %{state | last_rewrite_ms: now_ms}

      true ->
        append_sample(state, sample)
        state
    end
  end

  defp append_sample(state, sample) do
    path = history_chunk_path(state.path, sample)

    case write_file(path, Jason.encode!(sample) <> "\n", [:append]) do
      :ok ->
        :ok

      {:error, reason} ->
        Logger.warning("Failed to append system metrics history: #{inspect(reason)}")
    end
  rescue
    error ->
      Logger.warning("Failed to append system metrics history: #{Exception.message(error)}")
  end

  defp rewrite_file(state) do
    samples =
      state.path
      |> load_samples(state.retention_ms)
      |> merge_history_samples(state.samples, state.retention_ms)
      |> Enum.reverse()

    with :ok <- rewrite_history_chunks(state.path, samples),
         :ok <- cleanup_history_files(state.path, state.retention_ms) do
      :ok
    else
      {:error, reason} ->
        Logger.warning("Failed to rewrite system metrics history: #{inspect(reason)}")
    end
  rescue
    error ->
      Logger.warning("Failed to rewrite system metrics history: #{Exception.message(error)}")
  end

  defp rewrite_history_chunks(path, samples) do
    samples
    |> Enum.group_by(&history_chunk_path(path, &1))
    |> Enum.reduce_while(:ok, fn {chunk_path, chunk_samples}, :ok ->
      case write_history_chunk(chunk_path, chunk_samples) do
        :ok -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp write_history_chunk(path, samples) do
    tmp_path = "#{path}.tmp"
    content = Enum.map_join(samples, "", &(Jason.encode!(&1) <> "\n"))

    with :ok <- write_file(tmp_path, content, []),
         :ok <- RawFileIO.rename(tmp_path, path) do
      :ok
    else
      {:error, _reason} = error ->
        _ = RawFileIO.rm(tmp_path)
        error
    end
  end

  defp cleanup_history_files(path, retention_ms) do
    cutoff_ms = DateTime.utc_now() |> DateTime.to_unix(:millisecond) |> Kernel.-(retention_ms)
    cutoff_date = unix_ms_to_date(cutoff_ms)

    history_chunk_paths(path)
    |> Enum.filter(&history_chunk_file_older_than?(&1, cutoff_date))
    |> Enum.each(&File.rm/1)

    _ = File.rm(path)
    :ok
  rescue
    error -> {:error, Exception.message(error)}
  end

  defp history_chunk_file_older_than?(path, cutoff_date) do
    path
    |> Path.basename()
    |> String.trim_trailing(@history_chunk_file_suffix)
    |> Date.from_iso8601()
    |> case do
      {:ok, date} -> Date.compare(date, cutoff_date) == :lt
      _other -> false
    end
  end

  defp write_file(path, content, modes) do
    # The history directory is stable after startup. Avoid mkdir_p on every
    # periodic sample and only repair the directory when the write proves it is
    # missing.
    case raw_write_file(path, content, modes) do
      :ok ->
        :ok

      {:error, :enoent} ->
        with :ok <- RawFileIO.mkdir_p(Path.dirname(path)) do
          raw_write_file(path, content, modes)
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp raw_write_file(path, content, modes) do
    if :append in List.wrap(modes) do
      RawFileIO.append(path, content, source: :system_metrics_history_append)
    else
      RawFileIO.write(path, content)
    end
  end

  defp history_chunk_path(path, sample) do
    Path.join(
      history_chunk_dir(path),
      Date.to_iso8601(sample_date(sample)) <> @history_chunk_file_suffix
    )
  end

  defp history_chunk_dir(path), do: path <> @history_chunk_dir_suffix

  defp sample_date(sample), do: sample |> sample_unix_ms() |> unix_ms_to_date()

  defp sample_unix_ms(sample) do
    cond do
      is_number(map_value(sample, :unixMs)) ->
        round(map_value(sample, :unixMs))

      is_binary(map_value(sample, :collectedAt)) ->
        unix_ms(map_value(sample, :collectedAt))

      true ->
        DateTime.utc_now() |> DateTime.to_unix(:millisecond)
    end
  end

  defp unix_ms_to_date(unix_ms) when is_integer(unix_ms) do
    unix_ms
    |> div(1_000)
    |> DateTime.from_unix!(:second)
    |> DateTime.to_date()
  end

  defp response(state, range, opts) do
    {range_id, range_seconds} = normalize_range(range)
    now_ms = DateTime.utc_now() |> DateTime.to_unix(:millisecond)
    since_ms = now_ms - range_seconds * 1_000
    selection = history_selection(opts)

    raw_samples =
      state.samples
      |> Enum.filter(&(map_value(&1, :unixMs) >= since_ms))
      |> Enum.reverse()

    samples = downsample_samples(raw_samples, history_max_points(opts))
    selected_samples = Enum.map(samples, &select_history_sample(&1, selection))
    latest = raw_samples |> List.last() |> select_history_sample(selection)

    %{
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      range: %{id: range_id, seconds: range_seconds},
      ranges: ["1h", "6h", "24h", "7d"],
      intervalMs: state.interval_ms,
      retentionSeconds: div(state.retention_ms, 1_000),
      historyStorage: map_value(state, :historyStorage) || history_storage_status(state),
      groups: history_group_response(opts),
      latest: latest,
      sampleCount: length(raw_samples),
      returnedSampleCount: length(selected_samples),
      downsampled: length(samples) < length(raw_samples),
      samples: selected_samples
    }
  end

  defp response_json(state, range, opts) do
    {range_id, _range_seconds} = normalize_range(range)
    max_points = history_max_points(opts)

    cache_key =
      {range_id, latest_sample_key(state.samples), max_points, history_selection_cache_key(opts)}

    history_json_cache = Map.get(state, :history_json_cache, %{})

    case Map.get(history_json_cache, cache_key) do
      json when is_binary(json) ->
        {json, state}

      _other ->
        json =
          Jason.encode!(response(state, range_id, Keyword.put(opts, :max_points, max_points)))

        {json, Map.put(state, :history_json_cache, Map.put(history_json_cache, cache_key, json))}
    end
  end

  defp history_json_from_snapshot(snapshot, range, opts) do
    {range_id, _range_seconds} = normalize_range(range)
    max_points = history_max_points(opts)
    opts = Keyword.put(opts, :max_points, max_points)

    if Map.get(snapshot, :stale) do
      snapshot
      |> response(range_id, opts)
      |> mark_history_response_stale(snapshot)
      |> Jason.encode!()
    else
      cache_key =
        {range_id, latest_sample_key(Map.get(snapshot, :samples, [])), max_points,
         history_selection_cache_key(opts)}

      case lookup_history_json_cache(cache_key) do
        {:ok, json} ->
          json

        :miss ->
          json = Jason.encode!(response(snapshot, range_id, opts))
          put_history_json_cache(cache_key, json)
          json
      end
    end
  end

  defp lookup_history_json_cache(cache_key) do
    case :ets.whereis(@json_cache_table) do
      :undefined ->
        :miss

      _tid ->
        case :ets.lookup(@json_cache_table, cache_key) do
          [{^cache_key, json}] when is_binary(json) -> {:ok, json}
          _other -> :miss
        end
    end
  rescue
    ArgumentError -> :miss
  end

  defp put_history_json_cache(cache_key, json) when is_binary(json) do
    case :ets.whereis(@json_cache_table) do
      :undefined -> :ok
      _tid -> :ets.insert(@json_cache_table, {cache_key, json})
    end
  rescue
    ArgumentError -> :ok
  end

  defp history_from_file(range, opts) do
    path = Keyword.get(opts, :path, SesameDvr.system_metrics_history_path())
    retention_ms = SesameDvr.system_metrics_history_retention_ms()

    %{
      path: path,
      interval_ms: SesameDvr.system_metrics_history_interval_ms(),
      retention_ms: retention_ms,
      samples: path |> load_samples(retention_ms) |> Enum.reverse()
    }
    |> response(range, opts)
  end

  defp history_from_file_snapshot do
    path = SesameDvr.system_metrics_history_path()
    retention_ms = SesameDvr.system_metrics_history_retention_ms()

    %{
      path: path,
      interval_ms: SesameDvr.system_metrics_history_interval_ms(),
      retention_ms: retention_ms,
      samples: path |> load_samples(retention_ms) |> Enum.reverse()
    }
  end

  defp mark_history_snapshot_stale(snapshot, reason) do
    snapshot
    |> Map.put(:stale, true)
    |> Map.put(:staleReason, inspect(reason))
  end

  defp mark_history_response_stale(response, snapshot) do
    response
    |> Map.put(:status, "stale")
    |> Map.put(:stale, true)
    |> Map.put(:staleReason, Map.get(snapshot, :staleReason))
  end

  defp history_selection(opts) do
    groups = normalize_history_list(Keyword.get(opts, :groups))
    fields = normalize_history_list(Keyword.get(opts, :fields))

    cond do
      groups == [] and fields == [] ->
        nil

      "all" in groups ->
        nil

      true ->
        group_keys =
          groups
          |> Enum.flat_map(&history_group_keys/1)
          |> MapSet.new()

        field_keys =
          fields
          |> Enum.filter(&MapSet.member?(@sample_keys, &1))
          |> MapSet.new()

        @base_history_keys
        |> MapSet.union(group_keys)
        |> MapSet.union(field_keys)
    end
  end

  defp history_selection_cache_key(opts) do
    case history_selection(opts) do
      nil -> :all
      selection -> selection |> Enum.sort() |> List.to_tuple()
    end
  end

  defp history_group_response(opts) do
    groups = normalize_history_list(Keyword.get(opts, :groups))
    fields = normalize_history_list(Keyword.get(opts, :fields))

    %{
      requested: groups,
      fields: Enum.filter(fields, &MapSet.member?(@sample_keys, &1)),
      partial: groups != [] or fields != []
    }
  end

  defp normalize_history_list(nil), do: []
  defp normalize_history_list(""), do: []

  defp normalize_history_list(value) when is_binary(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  defp normalize_history_list(value) when is_list(value) do
    value
    |> Enum.flat_map(&normalize_history_list/1)
    |> Enum.uniq()
  end

  defp normalize_history_list(value), do: normalize_history_list(to_string(value))

  defp history_group_keys("base"), do: MapSet.to_list(@base_history_keys)

  defp history_group_keys("overview") do
    ["network", "cpu", "memory"]
    |> Enum.flat_map(&history_group_keys/1)
  end

  defp history_group_keys("io") do
    ["disk_flow", "disk_io", "kernel_io", "index_formats", "delete_queue"]
    |> Enum.flat_map(&history_group_keys/1)
  end

  defp history_group_keys("queues") do
    ["delete_queue", "write_queue"]
    |> Enum.flat_map(&history_group_keys/1)
  end

  defp history_group_keys("network") do
    history_keys_with_prefixes(["rx", "tx", "network", "systemNet"])
  end

  defp history_group_keys("cpu") do
    history_exact_keys([
      "cpuBusy",
      "cpuPercent",
      "cpuTotal",
      "serviceCpuPercent",
      "serviceOtherCpuPercent",
      "beamCpuCorePercent",
      "beamCpuPercent",
      "beamCpuTimeJiffies",
      "beamOtherCpuPercent",
      "ingestCpuCorePercent",
      "ingestCpuPercent",
      "ingestNativeThreadCpuCorePercent",
      "ingestNativeThreadCpuPercent",
      "ingestNativeThreadCpuTimeJiffies",
      "ingestProcessCpuCorePercent",
      "ingestProcessCpuPercent",
      "nginxCpuCorePercent",
      "nginxCpuPercent",
      "nginxCpuTimeJiffies",
      "onvifCpuCorePercent",
      "onvifCpuPercent",
      "onvifCpuTimeJiffies",
      "hostOtherCpuPercent"
    ])
  end

  defp history_group_keys("memory") do
    history_exact_keys([
      "memoryPercent",
      "memoryTotalBytes",
      "memoryUsedBytes",
      "dvrMemoryBytes",
      "ingestMemoryBytes",
      "ingestNativeMemoryBytes",
      "ingestProcessMemoryBytes",
      "onvifMemoryBytes",
      "nginxMemoryBytes",
      "hostOtherMemoryBytes",
      "serviceTotalRssBytes",
      "beamMemoryBytes",
      "beamRuntimeBytes",
      "serviceBeamRssBytes"
    ])
  end

  defp history_group_keys("beam"), do: history_keys_with_prefixes(["beam"])

  defp history_group_keys("disk") do
    history_keys_with_prefixes(["disks", "rootDisk", "dvrDisk"])
  end

  defp history_group_keys("disk_flow") do
    history_keys_with_prefixes([
      "diskWritten",
      "diskWrite",
      "diskDeleted",
      "diskDelete",
      "storageArchive",
      "storagePreview",
      "storageRetention",
      "storageTimelapse"
    ])
  end

  defp history_group_keys("disk_io") do
    history_keys_with_prefixes(["diskIo"])
  end

  defp history_group_keys("kernel_io") do
    history_keys_with_prefixes(["kernelIo"])
  end

  defp history_group_keys("index_formats") do
    history_keys_with_prefixes(["hourIndexHidx", "cameraIndexCidx"])
  end

  defp history_group_keys("delete_queue") do
    history_keys_with_prefixes(["deleteQueue"])
  end

  defp history_group_keys("write_queue") do
    history_keys_with_prefixes(["writeQueueTarget", "writeQueueCommit"])
  end

  defp history_group_keys("materialization_lag") do
    history_keys_with_prefixes([
      "indexMaterializationLag",
      "actualHidxMaterializer",
      "actualCidxMaterializer",
      "actualPidxMaterializer"
    ])
  end

  defp history_group_keys("ingest") do
    history_keys_with_prefixes(["ingest"])
  end

  defp history_group_keys("storage") do
    history_keys_with_prefixes(["storage"])
  end

  defp history_group_keys("streams") do
    history_keys_with_prefixes(["stream"])
  end

  defp history_group_keys(_unknown), do: []

  defp history_keys_with_prefixes(prefixes) do
    Enum.filter(@sample_keys, fn key -> String.starts_with?(key, prefixes) end)
  end

  defp history_exact_keys(keys) do
    Enum.filter(keys, &MapSet.member?(@sample_keys, &1))
  end

  defp select_history_sample(nil, _selection), do: nil

  defp select_history_sample(sample, nil) when is_map(sample),
    do: drop_deprecated_sample_keys(sample)

  defp select_history_sample(sample, selection) when is_map(sample) do
    Enum.reduce(selection, %{}, fn key, acc ->
      case Map.fetch(sample, Map.fetch!(@sample_key_atoms, key)) do
        {:ok, value} ->
          Map.put(acc, key, value)

        :error ->
          case Map.fetch(sample, key) do
            {:ok, value} -> Map.put(acc, key, value)
            :error -> acc
          end
      end
    end)
  end

  defp history_max_points(opts) do
    opts
    |> Keyword.get(:max_points, @default_history_json_max_points)
    |> normalize_history_max_points()
  end

  defp normalize_history_max_points(nil), do: @default_history_json_max_points
  defp normalize_history_max_points(false), do: nil

  defp normalize_history_max_points(value) when is_integer(value) and value > 0 do
    value
    |> max(@min_history_json_max_points)
    |> min(@max_history_json_max_points)
  end

  defp normalize_history_max_points(_value), do: @default_history_json_max_points

  defp downsample_samples(samples, nil), do: samples

  defp downsample_samples(samples, max_points) when is_integer(max_points) and max_points > 0 do
    total = length(samples)

    if total <= max_points do
      samples
    else
      bucket_count = max(div(max_points, 3), 1)
      bucket_size = max(ceil(total / bucket_count), 1)

      samples
      |> Enum.chunk_every(bucket_size)
      |> Enum.flat_map(&bucket_representative_samples/1)
      |> Enum.uniq_by(&map_value(&1, :unixMs))
      |> Enum.sort_by(&(map_value(&1, :unixMs) || 0))
    end
  end

  defp bucket_representative_samples([]), do: []
  defp bucket_representative_samples([sample]), do: [sample]

  defp bucket_representative_samples(samples) do
    [List.first(samples), max_pressure_sample(samples), List.last(samples)]
  end

  defp max_pressure_sample(samples) do
    Enum.max_by(samples, &sample_pressure_score/1, fn -> List.first(samples) end)
  end

  defp sample_pressure_score(sample) do
    [
      :cpuPercent,
      :serviceCpuPercent,
      :beamOtherCpuPercent,
      :ingestCpuPercent,
      :onvifCpuPercent,
      :nginxCpuPercent,
      :memoryPercent,
      :rootDiskPercent,
      :dvrDiskPercent,
      :diskWriteBytesPerSecond,
      :diskDeleteBytesPerSecond,
      :storageArchiveWriteBytesPerSecond,
      :storagePreviewTimelapseWriteBytesPerSecond,
      :storageRetentionLogicalDeleteBytesPerSecond,
      :storageRetentionPhysicalDeleteBytesPerSecond,
      :diskIoArchiveWriteBytesPerSecond,
      :diskIoDeleteBytesPerSecond,
      :diskIoLiveBufferDeleteBytesPerSecond,
      :diskIoQueued,
      :diskIoActive,
      :diskIoArchivePressureVolumes,
      :diskIoArchivePressureThrottled,
      :deleteQueuePendingTasks,
      :writeQueueTargetMailboxPending,
      :writeQueueTargetMaxMailboxPending,
      :writeQueueCommitPending,
      :writeQueueTargetAvgWaitMs,
      :writeQueueTargetMaxWaitMs,
      :storageMaxVolumeUsedPercent,
      :storageVolumesAboveHighWatermark
    ]
    |> Enum.map(&(map_value(sample, &1) || 0))
    |> Enum.filter(&is_number/1)
    |> Enum.max(fn -> 0 end)
  end

  defp latest_sample_key([]), do: nil

  defp latest_sample_key(samples), do: samples |> List.first() |> map_value(:unixMs)

  defp load_samples(path, retention_ms) do
    path
    |> load_history_storage(retention_ms)
    |> Map.get(:samples, [])
  end

  defp load_history_storage(path, retention_ms) do
    cutoff_ms = DateTime.utc_now() |> DateTime.to_unix(:millisecond) |> Kernel.-(retention_ms)
    legacy_files = if File.regular?(path), do: [path], else: []
    chunk_files = history_chunk_paths(path)
    files = legacy_files ++ chunk_files

    samples =
      files
      |> Enum.flat_map(&load_samples_from_file(&1, cutoff_ms))
      |> unique_history_samples()

    %{
      samples: samples,
      file_count: length(files),
      chunk_file_count: length(chunk_files),
      legacy_file: legacy_files != []
    }
  rescue
    _error -> %{samples: [], file_count: 0, chunk_file_count: 0, legacy_file: false}
  end

  defp load_samples_from_file(path, cutoff_ms) do
    path
    |> File.stream!([], :line)
    |> Stream.flat_map(&decode_sample/1)
    |> Enum.filter(&(map_value(&1, :unixMs) >= cutoff_ms))
  rescue
    _error -> []
  end

  defp history_chunk_paths(path) do
    dir = history_chunk_dir(path)

    case File.ls(dir) do
      {:ok, entries} ->
        entries
        |> Enum.filter(&String.ends_with?(&1, @history_chunk_file_suffix))
        |> Enum.map(&Path.join(dir, &1))
        |> Enum.filter(&File.regular?/1)
        |> Enum.sort()

      _other ->
        []
    end
  end

  defp unique_history_samples(samples) do
    samples
    |> Enum.reduce(%{}, fn sample, acc ->
      case map_value(sample, :unixMs) do
        unix_ms when is_number(unix_ms) -> Map.put(acc, round(unix_ms), sample)
        _other -> acc
      end
    end)
    |> Map.values()
    |> Enum.sort_by(&(map_value(&1, :unixMs) || 0))
  end

  defp decode_sample(line) do
    case Jason.decode(String.trim(line)) do
      {:ok, map} when is_map(map) -> [normalize_sample(map)]
      _other -> []
    end
  end

  defp normalize_sample(map) do
    map
    |> Map.new(fn {key, value} -> {normalize_key(key), value} end)
    |> drop_deprecated_sample_keys()
    |> ensure_unix_ms()
    |> ensure_sample_defaults()
  end

  defp drop_deprecated_sample_keys(sample) when is_map(sample) do
    Map.drop(sample, @deprecated_sample_keys)
  end

  defp ensure_unix_ms(%{unixMs: unix_ms} = sample) when is_number(unix_ms), do: sample
  defp ensure_unix_ms(sample), do: Map.put(sample, :unixMs, unix_ms(sample[:collectedAt]))

  defp ensure_sample_defaults(sample) do
    Map.merge(
      %{
        ingestCpuCorePercent: nil,
        ingestCpuPercent: nil,
        ingestNativeThreadCpuCorePercent: nil,
        ingestNativeThreadCpuPercent: nil,
        ingestNativeThreadCpuTimeJiffies: nil,
        ingestNativeThreadStreams: nil,
        ingestProcessCpuCorePercent: nil,
        ingestProcessCpuPercent: nil,
        ingestProcessStreams: nil,
        ingestMemoryBytes: nil,
        ingestNativeMemoryBytes: nil,
        ingestProcessMemoryBytes: nil,
        ingestInputReadCpuMsPerSecond: nil,
        ingestInputReadCpuRatio: nil,
        ingestInputReadCallsPerSecond: nil,
        ingestInputReadCpuMsPerCall: nil,
        ingestInputReadPacketsPerCall: nil,
        ingestInputReadEmptyPerCall: nil,
        ingestInputReadErrorsPerCall: nil,
        ingestPacketProcessCpuMsPerSecond: nil,
        ingestPacketProcessCpuRatio: nil,
        ingestRunningStreams: nil,
        ingestSampledCpuStreams: nil,
        ingestUnknownCpuStreams: nil,
        ingestAvgArchiveCommitNotifyMsPerSecond: nil,
        ingestAvgArchiveTargetMkdirMsPerSecond: nil,
        ingestAvgArchiveTargetWaitMsPerSecond: nil,
        ingestAvgAudioTranscodeMsPerSecond: nil,
        ingestAvgBitstreamFilterMsPerSecond: nil,
        ingestAvgInputReadCallsPerSecond: nil,
        ingestAvgInputReadCpuMsPerSecond: nil,
        ingestAvgDirectMp4PatchMsPerSecond: nil,
        ingestAvgDirectTfdtPatchMsPerSecond: nil,
        ingestAvgDirectVideoTimelinePatchMsPerSecond: nil,
        ingestAvgDirectContinuousTimelinePatchMsPerSecond: nil,
        ingestAvgDirectMp4MetadataCapturePatchesPerSecond: nil,
        ingestAvgDirectMp4MetadataCaptureFallbacksPerSecond: nil,
        ingestAvgDirectMp4MetadataCapturePatchBytesPerSecond: nil,
        ingestAvgDirectVideoTimelineRepairRunsPerSecond: nil,
        ingestAvgDirectVideoTimelineRepairSkippedPerSecond: nil,
        ingestAvgDirectVideoTimelineRepairSignalsPerSecond: nil,
        ingestAvgDirectMuxFastMultiStreamMsPerSecond: nil,
        ingestAvgDirectMuxFastMultiStreamCpuMsPerSecond: nil,
        ingestAvgDirectMuxFastMultiStreamSelfMsPerSecond: nil,
        ingestAvgDirectMuxReorderFallbackMsPerSecond: nil,
        ingestAvgDirectMuxReorderFallbackCpuMsPerSecond: nil,
        ingestAvgDirectMuxReorderFallbackSelfMsPerSecond: nil,
        ingestAvgDirectMuxSelfMsPerSecond: nil,
        ingestAvgArchiveFmp4DirectMuxMsPerSecond: nil,
        ingestAvgArchiveFmp4DirectAvioBytesPerSecond: nil,
        ingestAvgArchiveFmp4DirectAvioCallbacksPerSecond: nil,
        ingestAvgArchiveFmp4DirectWriteMsPerSecond: nil,
        ingestAvgArchiveFmp4DirectWriteFileMsPerSecond: nil,
        ingestAvgArchiveFmp4DirectWriteGatewayWaitMsPerSecond: nil,
        ingestAvgArchiveFmp4DirectWriteSelfMsPerSecond: nil,
        ingestAvgArchiveFmp4DirectFileWriteBytesPerSecond: nil,
        ingestAvgArchiveFmp4DirectRealFileWriteMsPerSecond: nil,
        ingestAvgArchiveFmp4DirectRealFileWriteCallsPerSecond: nil,
        ingestAvgArchiveFmp4LiveBufferMuxMsPerSecond: nil,
        ingestAvgArchiveFmp4LiveBufferAvioBytesPerSecond: nil,
        ingestAvgArchiveFmp4LiveBufferAvioCallbacksPerSecond: nil,
        ingestAvgArchiveFmp4LiveBufferWriteMsPerSecond: nil,
        ingestAvgArchiveFmp4LiveBufferWriteFileMsPerSecond: nil,
        ingestAvgArchiveFmp4LiveBufferWriteGatewayWaitMsPerSecond: nil,
        ingestAvgArchiveFmp4LiveBufferWriteSelfMsPerSecond: nil,
        ingestAvgArchiveFmp4LiveBufferFileWriteBytesPerSecond: nil,
        ingestAvgArchiveFmp4LiveBufferRealFileWriteMsPerSecond: nil,
        ingestAvgArchiveFmp4LiveBufferRealFileWriteCallsPerSecond: nil,
        ingestArchiveFmp4DirectStreams: nil,
        ingestArchiveFmp4DirectMuxTotalMsPerSecond: nil,
        ingestArchiveFmp4DirectWriteFileTotalMsPerSecond: nil,
        ingestArchiveFmp4DirectWriteGatewayWaitTotalMsPerSecond: nil,
        ingestArchiveFmp4DirectWriteSelfTotalMsPerSecond: nil,
        ingestArchiveFmp4DirectWriteTotalMsPerSecond: nil,
        ingestArchiveFmp4DirectRealFileWriteTotalMsPerSecond: nil,
        ingestArchiveFmp4DirectRealFileWriteCallsPerSecond: nil,
        ingestArchiveFmp4DirectRealFileWriteBytesPerSecond: nil,
        ingestArchiveFmp4LiveBufferStreams: nil,
        ingestArchiveFmp4LiveBufferMuxTotalMsPerSecond: nil,
        ingestArchiveFmp4LiveBufferWriteFileTotalMsPerSecond: nil,
        ingestArchiveFmp4LiveBufferWriteGatewayWaitTotalMsPerSecond: nil,
        ingestArchiveFmp4LiveBufferWriteSelfTotalMsPerSecond: nil,
        ingestArchiveFmp4LiveBufferWriteTotalMsPerSecond: nil,
        ingestArchiveFmp4LiveBufferRealFileWriteTotalMsPerSecond: nil,
        ingestArchiveFmp4LiveBufferRealFileWriteCallsPerSecond: nil,
        ingestArchiveFmp4LiveBufferRealFileWriteBytesPerSecond: nil,
        ingestAvgDirectMuxSingleStreamMsPerSecond: nil,
        ingestAvgDirectMuxSingleStreamCpuMsPerSecond: nil,
        ingestAvgDirectMuxSingleStreamSelfMsPerSecond: nil,
        ingestAvgDirectMuxTotalMsPerSecond: nil,
        ingestAvgDirectOutputOpenMsPerSecond: nil,
        ingestAvgDirectFileWriteBytesPerSecond: nil,
        ingestAvgDirectFileWriteCallsPerSecond: nil,
        ingestAvgDirectFileWriteMsPerSecond: nil,
        ingestAvgDirectOutputWriteAvioAvgBytes: nil,
        ingestAvgDirectOutputWriteAvioBytesPerSecond: nil,
        ingestAvgDirectOutputWriteAvioCallbacksPerCall: nil,
        ingestAvgDirectOutputWriteAvioCallbacksPerSecond: nil,
        ingestAvgDirectOutputWriteBytesPerSecond: nil,
        ingestAvgDirectOutputWriteCallsPerSecond: nil,
        ingestAvgDirectOutputWriteCpuMsPerSecond: nil,
        ingestAvgDirectOutputWriteFileMsPerSecond: nil,
        ingestAvgDirectOutputWriteGatewayWaitMsPerSecond: nil,
        ingestAvgDirectOutputWriteMsPerSecond: nil,
        ingestAvgDirectOutputWriteSelfMsPerSecond: nil,
        ingestAvgDirectOutputWriteSlowCallsPerSecond: nil,
        ingestDirectFileWriteBytesPerSecond: nil,
        ingestDirectFileWriteCallsPerSecond: nil,
        ingestDirectFileWriteMsPerSecond: nil,
        ingestDirectIoGatewayWriteWaitMsPerSecond: nil,
        ingestDirectIoGatewayWriteWaitsPerSecond: nil,
        ingestDirectOutputWriteMaxMs: nil,
        ingestDirectOutputWriteP95Ms: nil,
        ingestAvgDirectRenameMsPerSecond: nil,
        ingestAvgDirectReorderMsPerSecond: nil,
        ingestAvgDirectSegmentCloseMsPerSecond: nil,
        ingestAvgDirectSegmentOpenMsPerSecond: nil,
        ingestAvgDirectWriteHeaderMsPerSecond: nil,
        ingestAvgDirectWriteTrailerMsPerSecond: nil,
        ingestAvgInputReadMsPerSecond: nil,
        ingestAvgPacketProcessCpuMsPerSecond: nil,
        ingestAvgPacketProcessMsPerSecond: nil,
        ingestAvgTimestampNormalizeMsPerSecond: nil,
        ingestAvgWebrtcBroadcastMsPerSecond: nil,
        ingestAvgWritePacketMsPerSecond: nil,
        dvrMemoryBytes: nil,
        beamRuntimeBytes: nil,
        beamCpuCorePercent: nil,
        beamCpuPercent: nil,
        beamCpuTimeJiffies: nil,
        beamSchedulerNormalCount: nil,
        beamSchedulerNormalSumPercent: nil,
        beamSchedulerNormalMaxPercent: nil,
        beamSchedulerNormalAvgPercent: nil,
        beamSchedulerDirtyCpuCount: nil,
        beamSchedulerDirtyCpuSumPercent: nil,
        beamSchedulerDirtyCpuMaxPercent: nil,
        beamSchedulerDirtyCpuAvgPercent: nil,
        beamSchedulerDirtyIoCount: nil,
        beamSchedulerDirtyIoSumPercent: nil,
        beamSchedulerDirtyIoMaxPercent: nil,
        beamSchedulerDirtyIoAvgPercent: nil,
        beamSchedulerRunQueue: nil,
        beamSchedulerTotalRunQueueLengths: nil,
        beamSchedulerTotalActiveTasks: nil,
        onvifCpuCorePercent: nil,
        onvifCpuPercent: nil,
        onvifCpuTimeJiffies: nil,
        onvifMemoryBytes: nil,
        serviceBeamRssBytes: nil,
        serviceTotalRssBytes: nil,
        nginxCpuCorePercent: nil,
        nginxCpuPercent: nil,
        nginxCpuTimeJiffies: nil,
        nginxMemoryBytes: nil,
        serviceCpuPercent: nil,
        beamOtherCpuPercent: nil,
        serviceOtherCpuPercent: nil,
        hostOtherMemoryBytes: nil,
        hostOtherCpuPercent: nil,
        diskWrittenBytes: nil,
        diskDeletedBytes: nil,
        diskWriteBytesPerSecond: nil,
        diskDeleteBytesPerSecond: nil,
        kernelIoDirtyBytes: nil,
        kernelIoWritebackBytes: nil,
        kernelIoWritebackTmpBytes: nil,
        kernelIoVmDirtyBytes: nil,
        kernelIoVmWritebackBytes: nil,
        kernelIoNrDirtiedPerSecond: nil,
        kernelIoNrWrittenPerSecond: nil,
        kernelIoWriteBytesPerSecond: nil,
        kernelIoWritesPerSecond: nil,
        kernelIoMaxWriteAwaitMs: nil,
        kernelIoMaxAquSz: nil,
        kernelIoMaxUtilPercent: nil,
        kernelIoPressureSomeMsPerSecond: nil,
        kernelIoPressureFullMsPerSecond: nil,
        kernelIoPressureVolumes: nil,
        deleteQueuePathBlockEntries: nil,
        deleteQueuePathBlockHourEntries: nil,
        deleteQueuePathBlockCameraEntries: nil,
        deleteQueuePathBlockQueuedFiles: nil,
        deleteQueuePathBlockActiveFiles: nil,
        deleteQueuePathBlockDeleteSkips: nil,
        deleteQueueCrashRecoveredCompletedDeletes: nil,
        deleteQueueCrashRecoveredPendingDeletes: nil,
        deleteQueueActiveDirDeletes: nil,
        deleteQueueActiveFileDeletes: nil,
        deleteQueueActiveTasks: nil,
        deleteQueueActiveWorkers: nil,
        deleteQueueFailures: nil,
        deleteQueueFailuresPerSecond: nil,
        deleteQueuePendingDirDeletes: nil,
        deleteQueuePendingFileDeletes: nil,
        deleteQueuePendingTasks: nil,
        deleteQueueQueuedDirDeletes: nil,
        deleteQueueQueuedFileDeletes: nil,
        deleteQueueQueuedTasks: nil,
        deleteQueueRetries: nil,
        actualHidxMaterializerAcks: nil,
        actualHidxMaterializerAcksPerSecond: nil,
        actualHidxMaterializerFailures: nil,
        actualHidxMaterializerFailuresPerSecond: nil,
        actualHidxMaterializerLastDurationMs: nil,
        actualHidxMaterializerLastWritten: nil,
        actualHidxMaterializerPendingDirtyHours: nil,
        actualHidxMaterializerWrites: nil,
        actualHidxMaterializerWritesPerSecond: nil,
        actualCidxMaterializerAcks: nil,
        actualCidxMaterializerAcksPerSecond: nil,
        actualCidxMaterializerFailures: nil,
        actualCidxMaterializerFailuresPerSecond: nil,
        actualCidxMaterializerLastDurationMs: nil,
        actualCidxMaterializerLastWritten: nil,
        actualCidxMaterializerPendingCameras: nil,
        actualCidxMaterializerPendingHours: nil,
        actualCidxMaterializerWrites: nil,
        actualCidxMaterializerWritesPerSecond: nil,
        actualPidxMaterializerAcks: nil,
        actualPidxMaterializerAcksPerSecond: nil,
        actualPidxMaterializerFailures: nil,
        actualPidxMaterializerFailuresPerSecond: nil,
        actualPidxMaterializerLastAttempted: nil,
        actualPidxMaterializerLastDurationMs: nil,
        actualPidxMaterializerLastFailed: nil,
        actualPidxMaterializerLastWritten: nil,
        actualPidxMaterializerPendingCameras: nil,
        actualPidxMaterializerPendingHours: nil,
        actualPidxMaterializerPendingJobs: nil,
        actualPidxMaterializerWrites: nil,
        actualPidxMaterializerWritesPerSecond: nil,
        writeQueueCommitFailures: nil,
        writeQueueCommitMailboxPending: nil,
        writeQueueCommitPending: nil,
        writeQueueCommitProcessed: nil,
        writeQueueTargetAvgWaitMs: nil,
        writeQueueTargetMailboxPending: nil,
        writeQueueTargetMaxMailboxPending: nil,
        writeQueueTargetMaxWaitMs: nil,
        writeQueueTargetLocalRequestsPerSecond: nil,
        writeQueueTargetRequestsPerSecond: nil,
        writeQueueTargetTimeoutsPerSecond: nil,
        writeQueueTargetWaitMsPerSecond: nil,
        cameraIndexCidxPatchBatchCount: nil,
        cameraIndexCidxPatchBatchOpsPerSecond: nil,
        cameraIndexCidxPatchBatchAvgMs: nil,
        cameraIndexCidxPatchBatchRequestCount: nil,
        cameraIndexCidxPatchBatchAvgRequestsPerBatch: nil,
        cameraIndexCidxPatchBatchAvgMsPerRequest: nil,
        storageArchiveSegments: nil,
        storageArchiveWrittenBytes: nil,
        storageArchiveWriteBytesPerSecond: nil,
        storagePreviewFiles: nil,
        storagePreviewWrittenBytes: nil,
        storagePreviewTimelapseWriteBytesPerSecond: nil,
        storageRetentionLogicalDeletedBytes: nil,
        storageRetentionLogicalDeleteBytesPerSecond: nil,
        storageRetentionPhysicalDeletedBytes: nil,
        storageRetentionPhysicalDeleteBytesPerSecond: nil,
        storageTimelapseFiles: nil,
        storageTimelapseWrittenBytes: nil,
        storageTimelapseWriteBytesPerSecond: nil,
        storageTotalAvailableBytes: nil,
        storageTotalBytes: nil,
        storageMaxVolumeUsedPercent: nil,
        storageVolumesAboveHighWatermark: nil,
        storageVolumesFull: nil,
        storagePressureVolumes: nil,
        streamConfigOn: nil,
        streamConfigOff: nil,
        streamRuntimeOn: nil,
        streamRuntimeOff: nil,
        streamRuntimeStopping: nil,
        streamArchiveWriting: nil,
        streamArchiveNotWriting: nil,
        streamLiveBufferActive: nil
      },
      sample
    )
  end

  defp normalize_key(key) when is_binary(key) do
    if MapSet.member?(@sample_keys, key), do: String.to_existing_atom(key), else: key
  end

  defp normalize_key(key), do: key

  defp trim_samples(samples, retention_ms) do
    cutoff_ms = DateTime.utc_now() |> DateTime.to_unix(:millisecond) |> Kernel.-(retention_ms)
    Enum.filter(samples, &(map_value(&1, :unixMs) >= cutoff_ms))
  end

  defp compact_in_memory_samples(samples) when is_list(samples) do
    if length(samples) <= @max_in_memory_samples do
      samples
    else
      samples
      |> Enum.reverse()
      |> downsample_samples(@max_in_memory_samples)
      |> Enum.reverse()
    end
  end

  defp compact_in_memory_samples(_samples), do: []

  defp normalize_range(value) when is_binary(value) do
    id = if Map.has_key?(@ranges, value), do: value, else: @default_range
    {id, Map.fetch!(@ranges, id)}
  end

  defp normalize_range(_value), do: normalize_range(@default_range)

  defp cpu_percent(cpu, previous) do
    usage = get_in_map(cpu, [:aggregate, :usagePercent])

    cond do
      is_map(previous) ->
        total = get_in_map(cpu, [:aggregate, :total])
        busy = get_in_map(cpu, [:aggregate, :busy])
        previous_total = map_value(previous, :cpuTotal)
        previous_busy = map_value(previous, :cpuBusy)

        if is_integer(total) and is_integer(busy) and is_integer(previous_total) and
             is_integer(previous_busy) and total > previous_total do
          ((busy - previous_busy) / (total - previous_total) * 100)
          |> clamp(0, 100)
        end

      is_number(usage) ->
        usage

      true ->
        nil
    end
  end

  defp cpu_core_to_host_percent(total_cpu_percent, logical_cores) do
    if is_number(total_cpu_percent) and is_number(logical_cores) and logical_cores > 0 do
      total_cpu_percent
      |> Kernel./(logical_cores)
      |> clamp(0, 100)
    end
  end

  defp beam_cpu_core_percent(beam_cpu_time, cpu, previous, logical_cores) do
    process_cpu_core_percent(
      beam_cpu_time,
      map_value(previous, :beamCpuTimeJiffies),
      get_in_map(cpu, [:aggregate, :total]),
      map_value(previous, :cpuTotal),
      logical_cores
    )
  end

  defp nginx_cpu_core_percent(nginx_cpu_time, cpu, previous, logical_cores) do
    process_cpu_core_percent(
      nginx_cpu_time,
      map_value(previous, :nginxCpuTimeJiffies),
      get_in_map(cpu, [:aggregate, :total]),
      map_value(previous, :cpuTotal),
      logical_cores
    )
  end

  defp process_cpu_core_percent(current_time, previous_time, current_total, previous_total, cores)
       when is_integer(current_time) and is_integer(previous_time) and is_integer(current_total) and
              is_integer(previous_total) and current_time >= previous_time and
              current_total > previous_total and is_number(cores) and cores > 0 do
    current_time
    |> Kernel.-(previous_time)
    |> Kernel./(current_total - previous_total)
    |> Kernel.*(cores * 100)
    |> clamp(0, cores * 100)
  end

  defp process_cpu_core_percent(
         _current_time,
         _previous_time,
         _current_total,
         _previous_total,
         _cores
       ),
       do: nil

  defp native_thread_cpu_core_percent(
         current_sample,
         previous_sample,
         current_total,
         previous_total,
         cores
       )
       when is_map(current_sample) and is_map(previous_sample) and is_integer(current_total) and
              is_integer(previous_total) and current_total > previous_total and is_number(cores) and
              cores > 0 do
    case native_thread_cpu_delta(current_sample, previous_sample) do
      {:ok, delta} ->
        delta
        |> Kernel./(current_total - previous_total)
        |> Kernel.*(cores * 100)
        |> clamp(0, cores * 100)

      _other ->
        nil
    end
  end

  defp native_thread_cpu_core_percent(
         _current_sample,
         _previous_sample,
         _current_total,
         _previous_total,
         _cores
       ),
       do: nil

  defp native_thread_cpu_delta(current_sample, previous_sample) do
    case {map_value(current_sample, :by_tid), map_value(previous_sample, :by_tid)} do
      {current_by_tid, previous_by_tid} when is_map(current_by_tid) and is_map(previous_by_tid) ->
        native_thread_cpu_delta_by_tid(current_by_tid, previous_by_tid)

      _other ->
        native_thread_cpu_delta_by_sum(current_sample, previous_sample)
    end
  end

  defp native_thread_cpu_delta_by_tid(current_by_tid, previous_by_tid) do
    current_by_tid
    |> Enum.reduce({0, 0}, fn {tid, current_cpu}, {matched, total_delta} ->
      previous_cpu = Map.get(previous_by_tid, tid)

      if is_integer(current_cpu) and is_integer(previous_cpu) and current_cpu >= previous_cpu do
        {matched + 1, total_delta + current_cpu - previous_cpu}
      else
        {matched, total_delta}
      end
    end)
    |> case do
      {matched, total_delta} when matched > 0 and total_delta > 0 -> {:ok, total_delta}
      {matched, 0} when matched > 0 -> :zero_delta
      _other -> :no_match
    end
  end

  defp native_thread_cpu_delta_by_sum(current_sample, previous_sample) do
    current_cpu = map_value(current_sample, :cpu_time_jiffies)
    previous_cpu = map_value(previous_sample, :cpu_time_jiffies)

    cond do
      is_integer(current_cpu) and is_integer(previous_cpu) and current_cpu > previous_cpu ->
        {:ok, current_cpu - previous_cpu}

      is_integer(current_cpu) and is_integer(previous_cpu) and current_cpu == previous_cpu ->
        :zero_delta

      true ->
        :no_match
    end
  end

  defp previous_ingest_native_thread_cpu_sample(previous_sample) do
    case map_value(previous_sample, :ingestNativeThreadCpuTimeJiffies) do
      cpu_time when is_integer(cpu_time) -> %{cpu_time_jiffies: cpu_time}
      _other -> nil
    end
  end

  defp service_cpu_percent(components) when is_list(components) do
    values = Enum.filter(components, &is_number/1)

    case values do
      [] -> nil
      _values -> values |> Enum.sum() |> clamp(0, 100)
    end
  end

  defp service_other_cpu_percent(service_cpu_percent, ingest_cpu_percent)
       when is_number(service_cpu_percent) do
    service_cpu_percent
    |> Kernel.-(if(is_number(ingest_cpu_percent), do: ingest_cpu_percent, else: 0))
    |> clamp(0, 100)
  end

  defp service_other_cpu_percent(_service_cpu_percent, _ingest_cpu_percent), do: nil

  defp service_component_without(value, subtract) when is_number(value) and is_number(subtract) do
    value
    |> Kernel.-(subtract)
    |> clamp(0, 100)
  end

  defp service_component_without(value, _subtract), do: value

  defp sum_cpu_core_percent(values) when is_list(values) do
    values = Enum.filter(values, &is_number/1)

    case values do
      [] -> nil
      _values -> Enum.sum(values)
    end
  end

  defp history_kernel_io_snapshot(snapshot) do
    case map_value(snapshot, :kernelIo) do
      %{status: status} = kernel_io when status in ["ok", "warming"] ->
        kernel_io

      _other ->
        %{}
    end
  rescue
    _error -> %{}
  end

  defp ingest_avg_ms_per_second(ingest_profile, total_key) do
    ingest_avg_per_stream(ingest_profile, total_key)
  end

  defp ingest_avg_per_stream(ingest_profile, total_key) do
    total = number_value(get_in_map(ingest_profile, [:summary, total_key]))
    running_streams = number_value(get_in_map(ingest_profile, [:summary, :runningStreams]))

    if is_number(total) and is_number(running_streams) and running_streams > 0 do
      total / running_streams
    end
  end

  defp ingest_output_mode_avg_per_stream(ingest_profile, mode, metric_key)
       when is_binary(mode) do
    entry =
      ingest_profile
      |> get_in_map([:summary, :outputModeBreakdown])
      |> output_mode_entry(mode)

    total = number_value(map_value(entry, metric_key))
    streams = number_value(map_value(entry, :streams))

    if is_number(total) and is_number(streams) and streams > 0 do
      total / streams
    end
  end

  defp ingest_output_mode_total(ingest_profile, mode, metric_key) when is_binary(mode) do
    ingest_profile
    |> get_in_map([:summary, :outputModeBreakdown])
    |> output_mode_entry(mode)
    |> map_value(metric_key)
    |> number_value()
  end

  defp storage_archive_write_bytes_per_second(disk_flow, previous_sample, unix_ms) do
    counter_rate(
      integer_value(map_value(disk_flow, :archiveWrittenBytes)),
      map_value(previous_sample, :storageArchiveWrittenBytes),
      unix_ms,
      map_value(previous_sample, :unixMs)
    )
  end

  defp ingest_output_mode_streams(ingest_profile, mode) when is_binary(mode) do
    ingest_profile
    |> get_in_map([:summary, :outputModeBreakdown])
    |> output_mode_entry(mode)
    |> map_value(:streams)
    |> number_value()
  end

  defp output_mode_entry(map, mode) when is_map(map) and is_binary(mode) do
    Map.get(map, mode) ||
      Enum.find_value(map, fn
        {key, value} when is_atom(key) ->
          if Atom.to_string(key) == mode, do: value

        _other ->
          nil
      end)
  end

  defp output_mode_entry(_map, _mode), do: nil

  defp host_other_cpu_percent(cpu_percent, components)
       when is_number(cpu_percent) and is_list(components) do
    component_total =
      components
      |> Enum.filter(&is_number/1)
      |> Enum.sum()

    cpu_percent
    |> Kernel.-(component_total)
    |> clamp(0, 100)
  end

  defp host_other_cpu_percent(_cpu_percent, _components), do: nil

  defp subtract_bytes(total, subtract) when is_number(total) and is_number(subtract) do
    max(total - subtract, 0)
  end

  defp subtract_bytes(_total, _subtract), do: nil

  defp service_memory_fallback(value, beam_rss_bytes, beam_runtime_bytes) do
    cond do
      positive_number?(value) -> value
      positive_number?(beam_rss_bytes) -> beam_rss_bytes
      positive_number?(beam_runtime_bytes) -> beam_runtime_bytes
      true -> value
    end
  end

  defp positive_number?(value), do: is_number(value) and value > 0

  defp host_other_memory_bytes(used_bytes, components)
       when is_number(used_bytes) and is_list(components) do
    values = Enum.filter(components, &is_number/1)

    case values do
      [] -> nil
      _values -> max(used_bytes - Enum.sum(values), 0)
    end
  end

  defp host_other_memory_bytes(_used_bytes, _components), do: nil

  defp maybe_put_ingest_profile(snapshot) do
    case map_value(snapshot, :ingestProfile) do
      profile when is_map(profile) -> snapshot
      _other -> maybe_put_history_ingest_profile(snapshot)
    end
  end

  defp maybe_put_history_ingest_profile(snapshot) do
    case history_ingest_profile() do
      profile when is_map(profile) -> Map.put(snapshot, :ingestProfile, profile)
      _other -> snapshot
    end
  end

  defp history_ingest_profile do
    IngestProfiler.profile(
      source: :native_ingest_metrics,
      include_cpu: :cached,
      include_streams: false,
      cpu_sample_interval_ms: SesameDvr.system_metrics_history_native_cpu_sample_interval_ms()
    )
  rescue
    error ->
      Logger.warning("System metrics history ingest sample failed: #{Exception.message(error)}")
      nil
  catch
    kind, reason ->
      Logger.warning("System metrics history ingest sample failed: #{inspect({kind, reason})}")
      nil
  end

  defp ingest_native_thread_cpu_sample(snapshot) do
    case map_value(snapshot, :ingestNativeThreadCpuSample) do
      %{} = sample -> sample
      _other -> nil
    end
  rescue
    error ->
      Logger.warning(
        "System metrics history native ingest CPU sample failed: #{Exception.message(error)}"
      )

      nil
  catch
    kind, reason ->
      Logger.warning(
        "System metrics history native ingest CPU sample failed: #{inspect({kind, reason})}"
      )

      nil
  end

  defp preview_timelapse_write_rate(disk_flow, previous_sample, unix_ms) do
    current =
      sum_integer_values([
        map_value(disk_flow, :previewWrittenBytes),
        map_value(disk_flow, :timelapseWrittenBytes)
      ])

    previous =
      sum_integer_values([
        map_value(previous_sample, :storagePreviewWrittenBytes),
        map_value(previous_sample, :storageTimelapseWrittenBytes)
      ])

    counter_rate(current, previous, unix_ms, map_value(previous_sample, :unixMs))
  end

  defp storage_pressure(disks, retention) do
    storage_disks =
      disks
      |> Enum.filter(&storage_volume_disk?/1)
      |> Enum.reject(&(map_value(&1, :online) == false))

    computed_above_high =
      Enum.count(storage_disks, fn disk ->
        used_percent = disk_percent(disk)
        threshold = storage_volume_high_usage_threshold(disk)
        is_number(used_percent) and is_number(threshold) and used_percent >= threshold
      end)

    computed_full =
      Enum.count(storage_disks, fn disk ->
        storage_volume_full?(disk)
      end)

    %{
      total_available_bytes:
        sum_integer_values(Enum.map(storage_disks, &map_value(&1, :availableBytes))),
      total_bytes: sum_integer_values(Enum.map(storage_disks, &map_value(&1, :totalBytes))),
      max_used_percent:
        storage_disks
        |> Enum.map(&disk_percent/1)
        |> Enum.filter(&is_number/1)
        |> Enum.max(fn -> nil end),
      volumes_above_high_watermark:
        integer_value(get_in_map(retention, [:archive, :volumeHighUsage])) || computed_above_high,
      volumes_full:
        integer_value(get_in_map(retention, [:archive, :volumeFull])) || computed_full,
      volume_count: length(storage_disks)
    }
  end

  defp storage_volume_disk?(disk) do
    map_value(disk, :diskRole) == "storage_volume" and map_value(disk, :volumeEnabled) != false
  end

  defp storage_volume_high_usage_threshold(disk) do
    case map_value(disk, :volumeMaxUsagePercent) do
      value when is_integer(value) -> value / 1
      value when is_float(value) -> value
      _other -> 90.0
    end
  end

  defp storage_volume_full?(disk) do
    used_percent = disk_percent(disk)
    max_usage = map_value(disk, :volumeMaxUsagePercent)
    available_bytes = map_value(disk, :availableBytes)
    min_free_bytes = map_value(disk, :volumeMinFreeBytes)

    (is_number(used_percent) and is_number(max_usage) and used_percent >= max_usage) or
      (is_integer(available_bytes) and is_integer(min_free_bytes) and
         available_bytes <= min_free_bytes)
  end

  defp network_rate(direction, unix_ms, totals, previous) do
    previous_bytes =
      case direction do
        :rx -> map_value(previous, :rxBytes)
        :tx -> map_value(previous, :txBytes)
      end

    current_bytes =
      case direction do
        :rx -> totals.rx_bytes
        :tx -> totals.tx_bytes
      end

    previous_unix_ms = map_value(previous, :unixMs)

    if is_integer(current_bytes) and is_integer(previous_bytes) and is_number(previous_unix_ms) and
         unix_ms > previous_unix_ms and current_bytes >= previous_bytes do
      (current_bytes - previous_bytes) * 8 / ((unix_ms - previous_unix_ms) / 1000)
    end
  end

  defp counter_rate(current, previous, unix_ms, previous_unix_ms)
       when is_integer(current) and is_integer(previous) and is_number(unix_ms) and
              is_number(previous_unix_ms) and unix_ms > previous_unix_ms and current >= previous do
    (current - previous) / ((unix_ms - previous_unix_ms) / 1000)
  end

  defp counter_rate(_current, _previous, _unix_ms, _previous_unix_ms), do: nil

  defp number_counter_rate(current, previous, unix_ms, previous_unix_ms)
       when is_number(current) and is_number(previous) and is_number(unix_ms) and
              is_number(previous_unix_ms) and unix_ms > previous_unix_ms and current >= previous do
    (current - previous) / ((unix_ms - previous_unix_ms) / 1000)
  end

  defp number_counter_rate(_current, _previous, _unix_ms, _previous_unix_ms), do: nil

  defp sample_counter_rate(current, previous_sample, previous_key, unix_ms) do
    counter_rate(
      current,
      map_value(previous_sample, previous_key),
      unix_ms,
      map_value(previous_sample, :unixMs)
    )
  end

  defp counter_value(map, key), do: integer_value(map_value(map, key))

  defp network_totals(network) do
    interfaces =
      network
      |> map_list(:interfaces)
      |> Enum.reject(&(map_value(&1, :name) in ["lo", "lo0"]))

    %{
      rx_bytes: Enum.sum(Enum.map(interfaces, &(map_value(&1, :rxBytes) || 0))),
      tx_bytes: Enum.sum(Enum.map(interfaces, &(map_value(&1, :txBytes) || 0))),
      rx_packets: Enum.sum(Enum.map(interfaces, &(map_value(&1, :rxPackets) || 0))),
      tx_packets: Enum.sum(Enum.map(interfaces, &(map_value(&1, :txPackets) || 0))),
      rx_dropped: Enum.sum(Enum.map(interfaces, &(map_value(&1, :rxDropped) || 0))),
      tx_dropped: Enum.sum(Enum.map(interfaces, &(map_value(&1, :txDropped) || 0))),
      rx_errors: Enum.sum(Enum.map(interfaces, &(map_value(&1, :rxErrors) || 0))),
      tx_errors: Enum.sum(Enum.map(interfaces, &(map_value(&1, :txErrors) || 0)))
    }
  end

  defp sum_integer_values(values) do
    values
    |> Enum.map(&integer_value/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.sum()
  end

  defp beam_cpu_time_jiffies do
    proc_stat_cpu_time(Path.join([@proc_root, to_string(System.pid()), "stat"]))
  end

  defp nginx_cpu_time_jiffies do
    if RawFileIO.dir?(@proc_root, source: :system_metrics_history_proc_root_dir) do
      cached_nginx_pids()
      |> Enum.reduce(0, fn pid_text, acc ->
        case nginx_cached_process_cpu_time(pid_text) do
          cpu_time when is_integer(cpu_time) -> acc + cpu_time
          _other -> acc
        end
      end)
    else
      0
    end
  rescue
    _error -> 0
  end

  defp cached_nginx_pids do
    now_ms = System.monotonic_time(:millisecond)

    case :persistent_term.get(@nginx_pid_cache_key, nil) do
      %{cached_at_ms: cached_at_ms, pids: pids}
      when is_integer(cached_at_ms) and is_list(pids) ->
        if now_ms - cached_at_ms <= @nginx_pid_cache_ttl_ms and live_pid_list?(pids) do
          pids
        else
          refresh_nginx_pid_cache(now_ms)
        end

      _other ->
        refresh_nginx_pid_cache(now_ms)
    end
  end

  defp refresh_nginx_pid_cache(now_ms) do
    pids = scan_nginx_pids()
    :persistent_term.put(@nginx_pid_cache_key, %{cached_at_ms: now_ms, pids: pids})
    pids
  end

  defp live_pid_list?([]), do: false

  defp live_pid_list?(pids) do
    Enum.any?(
      pids,
      &RawFileIO.exists?(Path.join([@proc_root, &1, "stat"]),
        source: :system_metrics_history_live_pid_stat
      )
    )
  end

  defp scan_nginx_pids do
    case nginx_pids_from_command() do
      [_pid | _] = pids -> pids
      [] -> scan_nginx_pids_from_proc_stat()
    end
  rescue
    _error -> []
  end

  defp nginx_pids_from_command do
    with pgrep when is_binary(pgrep) <- System.find_executable("pgrep"),
         {output, 0} <- System.cmd(pgrep, ["-x", "nginx"], stderr_to_stdout: true) do
      output
      |> String.split(~r/\s+/, trim: true)
      |> Enum.filter(&numeric_text?/1)
    else
      _other -> []
    end
  rescue
    _error -> []
  end

  defp scan_nginx_pids_from_proc_stat do
    case RawFileIO.ls(@proc_root, source: :system_metrics_history_scan_nginx_proc) do
      {:ok, entries} -> Enum.filter(entries, &nginx_pid?/1)
      {:error, _reason} -> []
    end
  end

  defp nginx_pid?(pid_text) do
    with true <- numeric_text?(pid_text),
         {:ok, %{comm: "nginx"}} <- proc_stat_sample(Path.join([@proc_root, pid_text, "stat"])) do
      true
    else
      _other -> false
    end
  end

  defp nginx_cached_process_cpu_time(pid_text) do
    with true <- numeric_text?(pid_text),
         {:ok, %{comm: "nginx", cpu_time_jiffies: cpu_time}} <-
           proc_stat_sample(Path.join([@proc_root, pid_text, "stat"])) do
      cpu_time
    else
      _other -> nil
    end
  end

  defp proc_stat_cpu_time(path) do
    with {:ok, %{cpu_time_jiffies: cpu_time}} <- proc_stat_sample(path), do: cpu_time
  end

  defp proc_stat_sample(path) do
    with {:ok, content} <- RawFileIO.read(path, source: :system_metrics_history_proc_stat),
         [_pid, comm, rest] <-
           Regex.run(~r/^(\d+) \((.*)\) [A-Z] (.*)$/, content, capture: :all_but_first) do
      fields = String.split(rest, ~r/\s+/, trim: true)
      utime = fields |> Enum.at(10) |> parse_int()
      stime = fields |> Enum.at(11) |> parse_int()

      if is_integer(utime) or is_integer(stime) do
        {:ok, %{comm: comm, cpu_time_jiffies: (utime || 0) + (stime || 0)}}
      end
    else
      _other -> nil
    end
  end

  defp disk_for_path(disks, path), do: Enum.find(disks, &disk_path?(&1, path))

  defp disk_path?(disk, path), do: disk_path(disk) == path

  defp disk_path(nil), do: nil

  defp disk_path(disk),
    do: map_value(disk, :path) || map_value(disk, :volumeRoot) || map_value(disk, :mount)

  defp disk_percent(nil), do: nil

  defp disk_percent(disk),
    do:
      map_value(disk, :usedPercent) ||
        percent(map_value(disk, :usedBytes), map_value(disk, :totalBytes))

  defp history_disks(disks) do
    disks
    |> Enum.map(&history_disk/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq_by(
      &(map_value(&1, :volumeId) || map_value(&1, :path) || map_value(&1, :mount) ||
          map_value(&1, :filesystem))
    )
  end

  defp history_disk(disk) when is_map(disk) do
    %{
      path: disk_path(disk),
      mount: map_value(disk, :mount),
      filesystem: map_value(disk, :filesystem),
      diskRole: map_value(disk, :diskRole),
      volumeId: map_value(disk, :volumeId),
      volumeRoot: map_value(disk, :volumeRoot),
      volumeEnabled: map_value(disk, :volumeEnabled),
      volumeWritable: map_value(disk, :volumeWritable),
      volumeMaxUsagePercent: map_value(disk, :volumeMaxUsagePercent),
      volumeMinFreeBytes: map_value(disk, :volumeMinFreeBytes),
      online: map_value(disk, :online),
      usedPercent: disk_percent(disk),
      usedBytes: map_value(disk, :usedBytes),
      availableBytes: map_value(disk, :availableBytes),
      totalBytes: map_value(disk, :totalBytes)
    }
  end

  defp history_disk(_disk), do: nil

  defp disk_io_lane_number(disk_io, lane_name, key) do
    disk_io
    |> map_list(:lanes)
    |> Enum.find(&(map_value(&1, :lane) == lane_name))
    |> map_value(key)
    |> number_value()
  end

  defp disk_io_lane_integer(disk_io, lane_name, key) do
    disk_io
    |> map_list(:lanes)
    |> Enum.find(&(map_value(&1, :lane) == lane_name))
    |> map_value(key)
    |> integer_value()
  end

  defp disk_io_lane_counter_rate(
         disk_io,
         lane_name,
         lane_key,
         previous_sample,
         previous_key,
         unix_ms
       ) do
    disk_io
    |> disk_io_lane_number(lane_name, lane_key)
    |> number_counter_rate(
      map_value(previous_sample, previous_key),
      unix_ms,
      map_value(previous_sample, :unixMs)
    )
  end

  defp disk_io_lane_avg_run_ms(
         disk_io,
         lane_name,
         previous_sample,
         previous_run_key,
         previous_done_key
       ) do
    current_run_ms = disk_io_lane_number(disk_io, lane_name, :runMsTotal)
    current_done = disk_io_lane_integer(disk_io, lane_name, :completed)
    previous_run_ms = map_value(previous_sample, previous_run_key)
    previous_done = map_value(previous_sample, previous_done_key)

    cond do
      is_number(current_run_ms) and is_number(previous_run_ms) and is_integer(current_done) and
        is_integer(previous_done) and current_run_ms >= previous_run_ms and
          current_done > previous_done ->
        (current_run_ms - previous_run_ms) / (current_done - previous_done)

      is_number(current_run_ms) and is_integer(current_done) and current_done > 0 ->
        current_run_ms / current_done

      true ->
        nil
    end
  end

  defp disk_io_delete_rate(disk_io, key) do
    values =
      ["delete_file", "delete_dir"]
      |> Enum.map(&disk_io_lane_number(disk_io, &1, key))
      |> Enum.filter(&is_number/1)

    case values do
      [] -> nil
      values -> Enum.sum(values)
    end
  end

  defp disk_io_live_buffer_delete_rate(disk_io, key) do
    values =
      ["live_buffer_delete_file", "live_buffer_delete_dir"]
      |> Enum.map(&disk_io_lane_number(disk_io, &1, key))
      |> Enum.filter(&is_number/1)

    case values do
      [] -> nil
      values -> Enum.sum(values)
    end
  end

  defp index_format_op_count(stats, op) do
    stats
    |> map_value(op)
    |> map_value(:count)
    |> integer_value()
  end

  defp index_format_op_count(stats, op, key) do
    stats
    |> map_value(op)
    |> map_value(key)
    |> integer_value()
  end

  defp index_format_op_rate(stats, op, previous_sample, previous_key, unix_ms) do
    stats
    |> index_format_op_count(op)
    |> sample_counter_rate(previous_sample, previous_key, unix_ms)
  end

  defp index_format_op_number(stats, op, key) do
    stats
    |> map_value(op)
    |> map_value(key)
    |> number_value()
  end

  defp native_hidx_queue_counter_rate(queue, key, previous_sample, previous_key, unix_ms) do
    queue
    |> map_value(key)
    |> integer_value()
    |> sample_counter_rate(previous_sample, previous_key, unix_ms)
  end

  defp percent(used, total) when is_number(used) and is_number(total) and total > 0 do
    used / total * 100
  end

  defp percent(_used, _total), do: nil

  defp integer_value(value) when is_integer(value), do: value
  defp integer_value(value) when is_float(value), do: round(value)
  defp integer_value(_value), do: nil

  defp number_value(value) when is_number(value), do: value
  defp number_value(_value), do: nil

  defp bool_int(true), do: 1
  defp bool_int(false), do: 0
  defp bool_int(_value), do: nil

  defp sum_numbers(values) when is_list(values) do
    values
    |> Enum.map(&number_value/1)
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> nil
      numbers -> Enum.sum(numbers)
    end
  end

  defp map_list(nil, _key), do: []

  defp map_list(map, key) when is_map(map) do
    case map_value(map, key) do
      value when is_list(value) -> value
      _other -> []
    end
  end

  defp map_list(_map, _key), do: []

  defp ensure_map(map) when is_map(map), do: map
  defp ensure_map(_value), do: %{}

  defp put_if_missing(map, key, value) when is_map(map) do
    if map_value(map, key) do
      map
    else
      Map.put(map, key, value)
    end
  end

  defp map_value(nil, _key), do: nil

  defp map_value(map, key) when is_map(map) do
    string_key = Atom.to_string(key)

    cond do
      Map.has_key?(map, key) -> Map.get(map, key)
      Map.has_key?(map, string_key) -> Map.get(map, string_key)
      true -> nil
    end
  end

  defp map_value(_map, _key), do: nil

  defp get_in_map(map, keys) do
    Enum.reduce_while(keys, map, fn key, acc ->
      case map_value(acc, key) do
        nil -> {:halt, nil}
        value -> {:cont, value}
      end
    end)
  end

  defp unix_ms(nil), do: DateTime.utc_now() |> DateTime.to_unix(:millisecond)

  defp unix_ms(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> DateTime.to_unix(datetime, :millisecond)
      _other -> DateTime.utc_now() |> DateTime.to_unix(:millisecond)
    end
  end

  defp unix_ms(_value), do: DateTime.utc_now() |> DateTime.to_unix(:millisecond)

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, _rest} -> int
      :error -> nil
    end
  end

  defp parse_int(value) when is_integer(value), do: value
  defp parse_int(_value), do: nil

  defp numeric_text?(value) when is_binary(value) do
    case Integer.parse(value) do
      {_int, ""} -> true
      _other -> false
    end
  end

  defp numeric_text?(_value), do: false

  defp clamp(value, min, max), do: value |> Kernel.max(min) |> Kernel.min(max)
end
