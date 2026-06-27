defmodule SesameDvr.SystemMetricsHistoryTest do
  use ExUnit.Case, async: false

  alias SesameDvr.SystemMetrics
  alias SesameDvr.SystemMetricsHistory

  test "starts before parsing persisted history and loads legacy plus chunks asynchronously" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_system_metrics_history_#{System.unique_integer([:positive])}"
      )

    path = Path.join(root, "system-metrics-history.jsonl")
    chunk_dir = path <> ".d"
    now = DateTime.utc_now()
    now_ms = DateTime.to_unix(now, :millisecond)
    chunk_name = now |> DateTime.to_date() |> Date.to_iso8601()

    legacy_sample = %{
      collectedAt: DateTime.to_iso8601(now),
      unixMs: now_ms - 2_000,
      cpuPercent: 1.0
    }

    duplicate_legacy = %{
      collectedAt: DateTime.to_iso8601(now),
      unixMs: now_ms - 1_000,
      cpuPercent: 2.0
    }

    duplicate_chunk = %{
      collectedAt: DateTime.to_iso8601(now),
      unixMs: now_ms - 1_000,
      cpuPercent: 3.0
    }

    chunk_sample = %{collectedAt: DateTime.to_iso8601(now), unixMs: now_ms, cpuPercent: 4.0}

    File.mkdir_p!(chunk_dir)

    File.write!(
      path,
      Enum.map_join([legacy_sample, duplicate_legacy], "\n", &Jason.encode!/1) <> "\n"
    )

    File.write!(
      Path.join(chunk_dir, chunk_name <> ".jsonl"),
      Enum.map_join([duplicate_chunk, chunk_sample], "\n", &Jason.encode!/1) <> "\n"
    )

    on_exit(fn -> File.rm_rf!(root) end)

    assert {:ok, state} =
             SystemMetricsHistory.init(path: path, interval_ms: 60_000, retention_ms: 60_000)

    assert state.samples == []
    assert state.history_load_status == "loading"
    assert is_reference(state.history_load_ref)

    ref = state.history_load_ref

    result =
      receive do
        {^ref, {:ok, result}} -> result
      after
        1_000 -> flunk("history load task did not finish")
      end

    assert result.file_count == 2
    assert result.legacy_file == true

    assert {:noreply, loaded_state} =
             SystemMetricsHistory.handle_info({ref, {:ok, result}}, state)

    assert loaded_state.history_load_status == "ready"
    assert loaded_state.history_load_legacy_file == true
    assert loaded_state.last_rewrite_ms == 0
    assert length(loaded_state.samples) == 3

    duplicate = Enum.find(loaded_state.samples, &(Map.get(&1, :unixMs) == now_ms - 1_000))
    assert duplicate.cpuPercent == 3.0
  end

  test "builds compact sample with CPU, RAM, network rates and disks" do
    previous = %{
      unixMs: 1_000,
      cpuTotal: 100,
      cpuBusy: 25,
      beamCpuTimeJiffies: 10,
      ingestNativeThreadCpuTimeJiffies: 100,
      nginxCpuTimeJiffies: 5,
      rxBytes: 1_000,
      txBytes: 2_000,
      networkRxPackets: 100,
      networkTxPackets: 200,
      networkRxDropped: 1,
      networkTxDropped: 2,
      networkRxErrors: 0,
      networkTxErrors: 1,
      systemContextSwitches: 1_000,
      systemProcessesCreated: 10,
      systemInterrupts: 500,
      systemSoftirqs: 300,
      systemNetRxSoftirqs: 100,
      systemNetTxSoftirqs: 50,
      networkTcpInSegments: 1_000,
      networkTcpOutSegments: 2_000,
      networkTcpRetransSegments: 10,
      networkTcpInErrors: 1,
      networkTcpListenOverflows: 2,
      networkTcpListenDrops: 3,
      networkTcpBacklogDrops: 4,
      networkTcpReceiveQueueDrops: 5,
      networkTcpSynRetransmits: 6,
      networkTcpTimeouts: 7,
      networkSoftnetProcessed: 100,
      networkSoftnetDropped: 2,
      networkSoftnetTimeSqueeze: 3,
      networkSoftnetFlowLimitCount: 4,
      diskWrittenBytes: 1_000,
      diskDeletedBytes: 300,
      storageArchiveWrittenBytes: 1_000,
      storagePreviewWrittenBytes: 200,
      storageTimelapseWrittenBytes: 50,
      storageRetentionLogicalDeletedBytes: 400,
      storageRetentionPhysicalDeletedBytes: 300,
      deleteQueueFailures: 1,
      diskIoIndexHourRunMsTotal: 20,
      diskIoIndexHourCompleted: 2,
      diskIoCatalogCameraRunMsTotal: 30,
      diskIoCatalogCameraCompleted: 3,
      diskIoCatalogVolumeRunMsTotal: 40,
      diskIoCatalogVolumeCompleted: 4,
      diskIoRetentionRunMsTotal: 50,
      diskIoRetentionCompleted: 5,
      diskIoCameraIndexMaterializerRunMsTotal: 60,
      diskIoCameraIndexMaterializerCompleted: 6,
      diskIoVolumeIndexMaterializerRunMsTotal: 70,
      diskIoVolumeIndexMaterializerCompleted: 7,
      hourIndexHidxAppendCommitCount: 12,
      hourIndexHidxAppendCount: 10,
      hourIndexHidxHeaderPatchCount: 20,
      hourIndexHidxRewriteCount: 30,
      hourIndexHidxFallbackRewriteCount: 1,
      cameraIndexCidxPatchCount: 100,
      cameraIndexCidxPatchBatchCount: 10,
      cameraIndexCidxPatchBatchRequestCount: 100,
      cameraIndexCidxRewriteCount: 50,
      cameraIndexCidxLoadCount: 80,
      cameraIndexCidxFallbackRewriteCount: 4,
      writeQueueCatalogFlushLockWaitMsTotal: 100,
      writeQueueCatalogFlushWriteMsTotal: 200,
      writeQueueCatalogCameraIndexTotalMs: 50,
      writeQueueCatalogVolumeIndexTotalMs: 20
    }

    snapshot = %{
      collectedAt: "1970-01-01T00:00:03Z",
      beamCpuTimeJiffies: 40,
      nginxCpuTimeJiffies: 10,
      cpu: %{logicalCores: 4, aggregate: %{total: 200, busy: 75}},
      systemPressure: %{
        contextSwitches: 1_200,
        processesCreated: 14,
        interrupts: 560,
        procsRunning: 5,
        procsBlocked: 1,
        softirqs: %{
          total: 400,
          netRx: 140,
          netTx: 70
        }
      },
      ingestNativeThreadCpuSample: %{thread_count: 8, cpu_time_jiffies: 115},
      ingestProfile: %{
        logicalCores: 4,
        summary: %{
          totalCpuPercent: 80.0,
          nativeThreadCpuPercent: 60.0,
          processCpuPercent: 20.0,
          runningStreams: 10,
          sampledCpuStreams: 8,
          nativeThreadStreams: 7,
          processStreams: 1,
          unknownCpuStreams: 2,
          totalArchiveTargetRequestsPerSecond: 12.0,
          totalArchiveTargetLocalRequestsPerSecond: 34.0,
          totalArchiveTargetWaitMsPerSecond: 240.0,
          totalArchiveTargetAvgWaitMs: 20.0,
          totalArchiveTargetTimeoutsPerSecond: 0.5,
          archiveTargetMaxWaitMs: 55.0,
          totalInputReadMsPerSecond: 100.0,
          totalInputReadCpuMsPerSecond: 10.0,
          totalInputReadCpuRatio: 0.1,
          totalInputReadCallsPerSecond: 500.0,
          totalInputReadCpuMsPerCall: 0.02,
          totalInputReadPacketsPerCall: 0.5,
          totalInputReadEmptyPerCall: 0.1,
          totalInputReadErrorsPerCall: 0.01,
          totalPacketProcessMsPerSecond: 200.0,
          totalPacketProcessCpuMsPerSecond: 40.0,
          totalPacketProcessCpuRatio: 0.2,
          totalTimestampNormalizeMsPerSecond: 30.0,
          totalWritePacketMsPerSecond: 400.0,
          totalBitstreamFilterMsPerSecond: 170.0,
          totalAudioTranscodeMsPerSecond: 180.0,
          totalWebrtcBroadcastMsPerSecond: 190.0,
          totalArchiveTargetMkdirMsPerSecond: 20.0,
          totalArchiveCommitNotifyMsPerSecond: 30.0,
          totalDirectSegmentOpenMsPerSecond: 50.0,
          totalDirectOutputOpenMsPerSecond: 70.0,
          totalDirectWriteHeaderMsPerSecond: 80.0,
          totalDirectSegmentCloseMsPerSecond: 60.0,
          totalDirectReorderMsPerSecond: 90.0,
          totalDirectMuxTotalMsPerSecond: 90.0,
          totalDirectMuxSelfMsPerSecond: 30.0,
          totalDirectOutputWriteMsPerSecond: 100.0,
          totalDirectOutputWriteCallsPerSecond: 250.0,
          totalDirectOutputWriteBytesPerSecond: 12_500_000.0,
          totalDirectOutputWriteSelfMsPerSecond: 10.0,
          totalDirectOutputWriteFileMsPerSecond: 70.0,
          totalDirectOutputWriteGatewayWaitMsPerSecond: 20.0,
          totalDirectOutputWriteAvioCallbacksPerSecond: 500.0,
          totalDirectOutputWriteAvioBytesPerSecond: 12_500_000.0,
          totalDirectOutputWriteAvioAvgBytes: 25_000.0,
          totalDirectOutputWriteAvioCallbacksPerCall: 2.0,
          totalDirectOutputWriteSlowCallsPerSecond: 3.0,
          directOutputWriteP95Ms: 20.0,
          directOutputWriteMaxMs: 40.0,
          totalDirectOutputWriteCpuMsPerSecond: 25.0,
          totalDirectOutputWriteCpuRatio: 0.25,
          totalDirectMuxSingleStreamMsPerSecond: 110.0,
          totalDirectMuxSingleStreamSelfMsPerSecond: 31.0,
          totalDirectMuxSingleStreamCpuMsPerSecond: 55.0,
          totalDirectMuxFastMultiStreamMsPerSecond: 120.0,
          totalDirectMuxFastMultiStreamSelfMsPerSecond: 32.0,
          totalDirectMuxFastMultiStreamCpuMsPerSecond: 60.0,
          totalDirectMuxReorderFallbackMsPerSecond: 130.0,
          totalDirectMuxReorderFallbackSelfMsPerSecond: 33.0,
          totalDirectMuxReorderFallbackCpuMsPerSecond: 65.0,
          totalDirectWriteTrailerMsPerSecond: 140.0,
          totalDirectMp4PatchMsPerSecond: 150.0,
          totalDirectRenameMsPerSecond: 160.0,
          outputModeBreakdown: %{
            "archive_fmp4_direct" => %{
              streams: 8,
              directMuxTotalMsPerSecond: 64.0,
              directOutputWriteMsPerSecond: 80.0,
              directOutputWriteSelfMsPerSecond: 8.0,
              directOutputWriteFileMsPerSecond: 60.0,
              directOutputWriteGatewayWaitMsPerSecond: 12.0,
              directOutputWriteAvioCallbacksPerSecond: 400.0,
              directOutputWriteAvioBytesPerSecond: 10_000_000.0,
              directFileWriteBytesPerSecond: 8_000_000.0
            },
            "archive_fmp4_live_buffer" => %{
              streams: 2,
              directMuxTotalMsPerSecond: 26.0,
              directOutputWriteMsPerSecond: 20.0,
              directOutputWriteSelfMsPerSecond: 2.0,
              directOutputWriteFileMsPerSecond: 10.0,
              directOutputWriteGatewayWaitMsPerSecond: 8.0,
              directOutputWriteAvioCallbacksPerSecond: 100.0,
              directOutputWriteAvioBytesPerSecond: 2_500_000.0,
              directFileWriteBytesPerSecond: 4_000_000.0
            }
          }
        }
      },
      memory: %{
        usedBytes: 250,
        totalBytes: 1_000,
        beamTotalBytes: 128,
        serviceBeamRssBytes: 256,
        serviceTotalRssBytes: 512,
        dvrMemoryBytes: 190,
        ingestMemoryBytes: 35,
        ingestNativeMemoryBytes: 30,
        ingestProcessMemoryBytes: 5,
        onvifMemoryBytes: 25,
        nginxMemoryBytes: 5,
        dvrRssBytes: 200,
        ingestRssBytes: 40,
        onvifRssBytes: 30,
        nginxRssBytes: 10
      },
      processes: %{summary: %{total: 12, threads: 34}},
      network: %{
        tcp: %{
          inSegments: 1_300,
          outSegments: 2_600,
          retransSegments: 18,
          inErrors: 5
        },
        tcpExt: %{
          listenOverflows: 4,
          listenDrops: 9,
          backlogDrops: 8,
          receiveQueueDrops: 7,
          synRetransmits: 14,
          timeouts: 11
        },
        softnet: %{
          processed: 300,
          dropped: 8,
          timeSqueeze: 5,
          flowLimitCount: 10
        },
        interfaces: [
          %{name: "lo", rxBytes: 10_000, txBytes: 10_000},
          %{
            name: "eth0",
            rxBytes: 2_000,
            rxPackets: 300,
            rxDropped: 5,
            rxErrors: 2,
            txBytes: 3_000,
            txPackets: 600,
            txDropped: 6,
            txErrors: 5
          }
        ]
      },
      disks: [
        %{path: "/", usedBytes: 10, totalBytes: 100},
        %{path: "/var/dvr", usedBytes: 25, totalBytes: 100}
      ],
      kernelIo: %{
        status: "ok",
        memory: %{dirtyBytes: 1_000, writebackBytes: 2_000, writebackTmpBytes: 3_000},
        vm: %{
          dirtyBytes: 4_000,
          writebackBytes: 5_000,
          nrDirtiedPerSecond: 6.0,
          nrWrittenPerSecond: 7.0
        },
        totals: %{
          writeBytesPerSecond: 8.0,
          writesPerSecond: 9.0,
          maxWriteAwaitMs: 10.0,
          maxAquSz: 11.0,
          maxUtilPercent: 12.0,
          pressureVolumes: 13
        },
        pressure: %{
          some: %{msPerSecond: 14.0},
          full: %{msPerSecond: 15.0}
        }
      },
      diskFlow: %{
        writtenBytes: 3_000,
        deletedBytes: 900,
        archiveWrittenBytes: 2_600,
        archiveSegments: 10,
        previewWrittenBytes: 600,
        previewFiles: 3,
        timelapseWrittenBytes: 150,
        timelapseFiles: 2,
        retentionLogicalDeletedBytes: 1_000
      },
      diskIoScheduler: %{
        active: 5,
        queued: 6,
        archiveWritePressure: %{volumes: 2, throttled: 3},
        lanes: [
          %{lane: "archive_write", bytesPerSecond: 700.5, filesPerSecond: 10.0},
          %{lane: "archive_index_hour", opsPerSecond: 11.0, runMsTotal: 50, completed: 5},
          %{lane: "catalog_camera_index", opsPerSecond: 12.0, runMsTotal: 70, completed: 7},
          %{lane: "catalog_volume_index", opsPerSecond: 13.0, runMsTotal: 90, completed: 9},
          %{lane: "retention_index", opsPerSecond: 14.0, runMsTotal: 110, completed: 11},
          %{
            lane: "camera_index_materializer",
            opsPerSecond: 15.0,
            runMsTotal: 130,
            completed: 13
          },
          %{
            lane: "volume_index_materializer",
            opsPerSecond: 16.0,
            runMsTotal: 150,
            completed: 15
          },
          %{lane: "delete_file", bytesPerSecond: 400.0, filesPerSecond: 20.0, dirsPerSecond: 0.0},
          %{lane: "delete_dir", bytesPerSecond: 300.0, filesPerSecond: 0.0, dirsPerSecond: 3.0},
          %{
            lane: "live_buffer_delete_file",
            bytesPerSecond: 90.0,
            filesPerSecond: 6.0,
            dirsPerSecond: 0.0
          },
          %{
            lane: "live_buffer_delete_dir",
            bytesPerSecond: 10.0,
            filesPerSecond: 0.0,
            dirsPerSecond: 1.0
          }
        ]
      },
      hourIndexHidx: %{
        appendCommit: %{count: 18, avgMs: 3},
        append: %{count: 16, avgMs: 2},
        headerPatch: %{count: 24, avgMs: 1},
        rewrite: %{count: 32, avgMs: 12},
        fallbackRewriteCount: 3
      },
      cameraIndexCidx: %{
        patch: %{count: 110, avgMs: 3},
        patchBatch: %{
          count: 14,
          avgMs: 30,
          batchRequestCount: 110,
          avgRequestsPerBatch: 7.9,
          avgMsPerRequest: 3.8
        },
        rewrite: %{count: 54, avgMs: 14},
        load: %{count: 86, avgMs: 1},
        fallbackRewriteCount: 6
      },
      writeQueue: %{
        targetBroker: %{
          mailboxPending: 4,
          maxMailboxPending: 7
        },
        commitQueue: %{
          pending: 5,
          mailboxPending: 6,
          processed: 70,
          failures: 1
        },
        indexQueue: %{
          pending: 8,
          catalogUpdatesPending: 9,
          oldestPendingAgeMs: 1_500,
          failures: 2
        },
        catalogQueue: %{
          pending: 10,
          queuedPending: 11,
          activeFlushPending: 12,
          failures: 3,
          catalogFlushLockWaitMsTotal: 140,
          catalogFlushWriteMsTotal: 320,
          cameraIndexTotalMs: 110,
          volumeIndexTotalMs: 80
        }
      },
      retention: %{
        deleteQueue: %{
          pending: 30,
          queuedDeletes: 20,
          activeDeletes: 2,
          activeDeleteTasks: 10,
          failures: 3,
          retries: 4,
          actualDeleteSkips: 5,
          actualDeleteState: %{
            entries: 6,
            actualHourEntries: 7,
            actualCameraEntries: 8,
            deleteQueuedSegments: 9,
            deleteActiveSegments: 10,
            deletedNotMaterializedSegments: 11,
            dirtyHidxHours: 12,
            dirtyCidxHours: 13
          },
          deletePendingJournal: %{
            recoveredTasks: 14,
            recoveredCompletedTasks: 15,
            restoredCompletedIndexTombstones: 16
          }
        },
        cameraIndexMaterializer: %{
          oldestPendingAgeMs: 2_500,
          cidxIntentFlusher: %{
            flushes: 12,
            requests: 1_300,
            receivedIntents: 1_500,
            replacedIntents: 250,
            writtenPatches: 1_300,
            errors: 3,
            flushMsTotal: 240,
            lastFlushMs: 30,
            maxFlushMs: 40,
            lastBatchSize: 200,
            maxBatchSize: 250,
            activeFlushes: 1,
            maxActiveFlushes: 4
          }
        },
        volumeIndexMaterializer: %{
          oldestPendingAgeMs: 3_500
        }
      },
      streams: %{
        configOn: 8,
        configOff: 2,
        runtimeOn: 7,
        runtimeOff: 3,
        archiveWriting: 6,
        archiveNotWriting: 1
      }
    }

    sample = SystemMetricsHistory.sample_from_snapshot(snapshot, previous)

    assert sample.cpuPercent == 50.0
    assert sample.beamCpuPercent == 30.0
    assert sample.beamCpuCorePercent == 120.0
    assert sample.beamCpuTimeJiffies == 40
    assert sample.ingestCpuPercent == 20.0
    assert sample.ingestCpuCorePercent == 80.0
    assert sample.ingestNativeThreadCpuPercent == 15.0
    assert sample.ingestNativeThreadCpuCorePercent == 60.0
    assert sample.ingestNativeThreadCpuTimeJiffies == 115
    assert sample.ingestProcessCpuPercent == 5.0
    assert sample.ingestProcessCpuCorePercent == 20.0
    assert sample.nginxCpuPercent == 5.0
    assert sample.nginxCpuCorePercent == 20.0
    assert sample.nginxCpuTimeJiffies == 10
    assert sample.onvifCpuPercent == nil
    assert sample.onvifCpuCorePercent == nil
    assert sample.onvifCpuTimeJiffies == nil
    assert sample.serviceCpuPercent == 35.0
    assert sample.beamOtherCpuPercent == 15.0
    assert sample.serviceOtherCpuPercent == 15.0
    assert sample.hostOtherCpuPercent == 10.0
    assert sample.ingestRunningStreams == 10
    assert sample.ingestSampledCpuStreams == 8
    assert sample.ingestNativeThreadStreams == 7
    assert sample.ingestProcessStreams == 1
    assert sample.ingestUnknownCpuStreams == 2
    assert sample.memoryPercent == 25.0
    assert sample.beamRuntimeBytes == 128
    assert sample.beamMemoryBytes == 256
    assert sample.serviceBeamRssBytes == 256
    assert sample.serviceTotalRssBytes == 512
    assert sample.dvrMemoryBytes == 190
    assert sample.ingestMemoryBytes == 35
    assert sample.ingestNativeMemoryBytes == 30
    assert sample.ingestProcessMemoryBytes == 5
    assert sample.onvifMemoryBytes == 25
    assert sample.nginxMemoryBytes == 5
    assert sample.hostOtherMemoryBytes == 0
    assert sample.rxBytes == 2_000
    assert sample.txBytes == 3_000
    assert sample.rxBitsPerSecond == 4_000.0
    assert sample.txBitsPerSecond == 4_000.0
    assert sample.networkRxPackets == 300
    assert sample.networkTxPackets == 600
    assert sample.networkRxPacketsPerSecond == 100.0
    assert sample.networkTxPacketsPerSecond == 200.0
    assert sample.networkRxDropped == 5
    assert sample.networkTxDropped == 6
    assert sample.networkRxDroppedPerSecond == 2.0
    assert sample.networkTxDroppedPerSecond == 2.0
    assert sample.networkRxErrors == 2
    assert sample.networkTxErrors == 5
    assert sample.networkRxErrorsPerSecond == 1.0
    assert sample.networkTxErrorsPerSecond == 2.0
    assert sample.systemContextSwitches == 1_200
    assert sample.systemContextSwitchesPerSecond == 100.0
    assert sample.systemProcessesCreated == 14
    assert sample.systemProcessesCreatedPerSecond == 2.0
    assert sample.systemInterrupts == 560
    assert sample.systemInterruptsPerSecond == 30.0
    assert sample.systemProcsRunning == 5
    assert sample.systemProcsBlocked == 1
    assert sample.systemSoftirqs == 400
    assert sample.systemSoftirqsPerSecond == 50.0
    assert sample.systemNetRxSoftirqs == 140
    assert sample.systemNetRxSoftirqsPerSecond == 20.0
    assert sample.systemNetTxSoftirqs == 70
    assert sample.systemNetTxSoftirqsPerSecond == 10.0
    assert sample.networkTcpInSegments == 1_300
    assert sample.networkTcpInSegmentsPerSecond == 150.0
    assert sample.networkTcpOutSegments == 2_600
    assert sample.networkTcpOutSegmentsPerSecond == 300.0
    assert sample.networkTcpRetransSegments == 18
    assert sample.networkTcpRetransSegmentsPerSecond == 4.0
    assert sample.networkTcpInErrors == 5
    assert sample.networkTcpInErrorsPerSecond == 2.0
    assert sample.networkTcpListenOverflows == 4
    assert sample.networkTcpListenOverflowsPerSecond == 1.0
    assert sample.networkTcpListenDrops == 9
    assert sample.networkTcpListenDropsPerSecond == 3.0
    assert sample.networkTcpBacklogDrops == 8
    assert sample.networkTcpBacklogDropsPerSecond == 2.0
    assert sample.networkTcpReceiveQueueDrops == 7
    assert sample.networkTcpReceiveQueueDropsPerSecond == 1.0
    assert sample.networkTcpSynRetransmits == 14
    assert sample.networkTcpSynRetransmitsPerSecond == 4.0
    assert sample.networkTcpTimeouts == 11
    assert sample.networkTcpTimeoutsPerSecond == 2.0
    assert sample.networkSoftnetProcessed == 300
    assert sample.networkSoftnetProcessedPerSecond == 100.0
    assert sample.networkSoftnetDropped == 8
    assert sample.networkSoftnetDroppedPerSecond == 3.0
    assert sample.networkSoftnetTimeSqueeze == 5
    assert sample.networkSoftnetTimeSqueezePerSecond == 1.0
    assert sample.networkSoftnetFlowLimitCount == 10
    assert sample.networkSoftnetFlowLimitCountPerSecond == 3.0
    assert sample.diskWrittenBytes == 3_000
    assert sample.diskDeletedBytes == 900
    assert sample.diskWriteBytesPerSecond == 1_000.0
    assert sample.diskDeleteBytesPerSecond == 300.0
    assert sample.kernelIoDirtyBytes == 1_000
    assert sample.kernelIoWritebackBytes == 2_000
    assert sample.kernelIoWritebackTmpBytes == 3_000
    assert sample.kernelIoVmDirtyBytes == 4_000
    assert sample.kernelIoVmWritebackBytes == 5_000
    assert sample.kernelIoNrDirtiedPerSecond == 6.0
    assert sample.kernelIoNrWrittenPerSecond == 7.0
    assert sample.kernelIoWriteBytesPerSecond == 8.0
    assert sample.kernelIoWritesPerSecond == 9.0
    assert sample.kernelIoMaxWriteAwaitMs == 10.0
    assert sample.kernelIoMaxAquSz == 11.0
    assert sample.kernelIoMaxUtilPercent == 12.0
    assert sample.kernelIoPressureVolumes == 13
    assert sample.kernelIoPressureSomeMsPerSecond == 14.0
    assert sample.kernelIoPressureFullMsPerSecond == 15.0
    assert sample.storageArchiveWrittenBytes == 2_600
    assert sample.storageArchiveSegments == 10
    assert sample.storageArchiveWriteBytesPerSecond == 800.0
    assert sample.storagePreviewWrittenBytes == 600
    assert sample.storagePreviewFiles == 3
    assert sample.storageTimelapseWrittenBytes == 150
    assert sample.storageTimelapseFiles == 2
    assert sample.storagePreviewTimelapseWriteBytesPerSecond == 250.0
    assert sample.storageTimelapseWriteBytesPerSecond == 50.0
    assert sample.storageRetentionLogicalDeletedBytes == 1_000
    assert sample.storageRetentionLogicalDeleteBytesPerSecond == 300.0
    assert sample.storageRetentionPhysicalDeletedBytes == 900
    assert sample.storageRetentionPhysicalDeleteBytesPerSecond == 300.0
    assert sample.deleteQueueActualEntries == 6
    assert sample.deleteQueueActualHourEntries == 7
    assert sample.deleteQueueActualCameraEntries == 8
    assert sample.deleteQueueDeleteQueuedSegments == 9
    assert sample.deleteQueueDeleteActiveSegments == 10
    assert sample.deleteQueueDeletedNotMaterializedSegments == 11
    assert sample.deleteQueueActualDirtyHidxHours == 12
    assert sample.deleteQueueActualDirtyCidxHours == 13
    assert sample.deleteQueueActualDeleteSkips == 5
    assert sample.deleteQueueCrashRecoveredPendingDeletes == 14
    assert sample.deleteQueueCrashRecoveredCompletedDeletes == 15
    assert sample.deleteQueueCrashRestoredCompletedIndexTombstones == 16
    assert sample.deleteQueuePendingTasks == 30
    assert sample.deleteQueueQueuedTasks == 20
    assert sample.deleteQueueActiveWorkers == 2
    assert sample.deleteQueueActiveTasks == 10
    assert sample.deleteQueueFailures == 3
    assert sample.deleteQueueFailuresPerSecond == 1.0
    assert sample.deleteQueueRetries == 4
    assert sample.diskIoActive == 5
    assert sample.diskIoQueued == 6
    assert sample.diskIoArchivePressureVolumes == 2
    assert sample.diskIoArchivePressureThrottled == 3
    assert sample.diskIoArchiveWriteBytesPerSecond == 700.5
    assert sample.diskIoArchiveWriteFilesPerSecond == 10.0
    assert sample.diskIoIndexHourOpsPerSecond == 11.0
    assert sample.diskIoIndexHourRunMsTotal == 50
    assert sample.diskIoIndexHourCompleted == 5
    assert sample.diskIoIndexHourRunMsPerSecond == 15.0
    assert sample.diskIoIndexHourAvgRunMs == 10.0
    assert sample.diskIoCatalogCameraOpsPerSecond == 12.0
    assert sample.diskIoCatalogCameraRunMsTotal == 70
    assert sample.diskIoCatalogCameraCompleted == 7
    assert sample.diskIoCatalogCameraRunMsPerSecond == 20.0
    assert sample.diskIoCatalogCameraAvgRunMs == 10.0
    assert sample.diskIoCatalogVolumeOpsPerSecond == 13.0
    assert sample.diskIoCatalogVolumeRunMsTotal == 90
    assert sample.diskIoCatalogVolumeCompleted == 9
    assert sample.diskIoCatalogVolumeRunMsPerSecond == 25.0
    assert sample.diskIoCatalogVolumeAvgRunMs == 10.0
    assert sample.diskIoRetentionOpsPerSecond == 14.0
    assert sample.diskIoRetentionRunMsTotal == 110
    assert sample.diskIoRetentionCompleted == 11
    assert sample.diskIoRetentionRunMsPerSecond == 30.0
    assert sample.diskIoRetentionAvgRunMs == 10.0
    assert sample.diskIoCameraIndexMaterializerOpsPerSecond == 15.0
    assert sample.diskIoCameraIndexMaterializerRunMsTotal == 130
    assert sample.diskIoCameraIndexMaterializerCompleted == 13
    assert sample.diskIoCameraIndexMaterializerRunMsPerSecond == 35.0
    assert sample.diskIoCameraIndexMaterializerAvgRunMs == 10.0
    assert sample.diskIoVolumeIndexMaterializerOpsPerSecond == 16.0
    assert sample.diskIoVolumeIndexMaterializerRunMsTotal == 150
    assert sample.diskIoVolumeIndexMaterializerCompleted == 15
    assert sample.diskIoVolumeIndexMaterializerRunMsPerSecond == 40.0
    assert sample.diskIoVolumeIndexMaterializerAvgRunMs == 10.0
    assert sample.diskIoDeleteBytesPerSecond == 700.0
    assert sample.diskIoDeleteFilesPerSecond == 20.0
    assert sample.diskIoDeleteDirsPerSecond == 3.0
    assert sample.diskIoLiveBufferDeleteBytesPerSecond == 100.0
    assert sample.diskIoLiveBufferDeleteFilesPerSecond == 6.0
    assert sample.diskIoLiveBufferDeleteDirsPerSecond == 1.0
    assert sample.hourIndexHidxAppendCommitCount == 18
    assert sample.hourIndexHidxAppendCommitOpsPerSecond == 3.0
    assert sample.hourIndexHidxAppendCommitAvgMs == 3
    assert sample.hourIndexHidxAppendCount == 16
    assert sample.hourIndexHidxAppendOpsPerSecond == 3.0
    assert sample.hourIndexHidxAppendAvgMs == 2
    assert sample.hourIndexHidxHeaderPatchCount == 24
    assert sample.hourIndexHidxHeaderPatchOpsPerSecond == 2.0
    assert sample.hourIndexHidxHeaderPatchAvgMs == 1
    assert sample.hourIndexHidxRewriteCount == 32
    assert sample.hourIndexHidxRewriteOpsPerSecond == 1.0
    assert sample.hourIndexHidxRewriteAvgMs == 12
    assert sample.hourIndexHidxFallbackRewriteCount == 3
    assert sample.hourIndexHidxFallbackRewriteOpsPerSecond == 1.0
    assert sample.cameraIndexCidxPatchCount == 110
    assert sample.cameraIndexCidxPatchOpsPerSecond == 5.0
    assert sample.cameraIndexCidxPatchAvgMs == 3
    assert sample.cameraIndexCidxPatchBatchCount == 14
    assert sample.cameraIndexCidxPatchBatchOpsPerSecond == 2.0
    assert sample.cameraIndexCidxPatchBatchAvgMs == 30
    assert sample.cameraIndexCidxPatchBatchRequestCount == 110
    assert sample.cameraIndexCidxPatchBatchAvgRequestsPerBatch == 7.9
    assert sample.cameraIndexCidxPatchBatchAvgMsPerRequest == 3.8
    assert sample.cameraIndexCidxRewriteCount == 54
    assert sample.cameraIndexCidxRewriteOpsPerSecond == 2.0
    assert sample.cameraIndexCidxRewriteAvgMs == 14
    assert sample.cameraIndexCidxLoadCount == 86
    assert sample.cameraIndexCidxLoadOpsPerSecond == 3.0
    assert sample.cameraIndexCidxLoadAvgMs == 1
    assert sample.cameraIndexCidxFallbackRewriteCount == 6
    assert sample.cameraIndexCidxFallbackRewriteOpsPerSecond == 1.0
    assert sample.writeQueueTargetRequestsPerSecond == 12.0
    assert sample.writeQueueTargetLocalRequestsPerSecond == 34.0
    assert sample.writeQueueTargetWaitMsPerSecond == 240.0
    assert sample.writeQueueTargetAvgWaitMs == 20.0
    assert sample.writeQueueTargetMaxWaitMs == 55.0
    assert sample.writeQueueTargetTimeoutsPerSecond == 0.5
    assert sample.ingestAvgInputReadMsPerSecond == 10.0
    assert sample.ingestAvgInputReadCpuMsPerSecond == 1.0
    assert sample.ingestAvgInputReadCallsPerSecond == 50.0
    assert sample.ingestInputReadCpuMsPerSecond == 10.0
    assert sample.ingestInputReadCpuRatio == 0.1
    assert sample.ingestInputReadCallsPerSecond == 500.0
    assert sample.ingestInputReadCpuMsPerCall == 0.02
    assert sample.ingestInputReadPacketsPerCall == 0.5
    assert sample.ingestInputReadEmptyPerCall == 0.1
    assert sample.ingestInputReadErrorsPerCall == 0.01
    assert sample.ingestAvgPacketProcessMsPerSecond == 20.0
    assert sample.ingestAvgPacketProcessCpuMsPerSecond == 4.0
    assert sample.ingestPacketProcessCpuMsPerSecond == 40.0
    assert sample.ingestPacketProcessCpuRatio == 0.2
    assert sample.ingestAvgTimestampNormalizeMsPerSecond == 3.0
    assert sample.ingestAvgWritePacketMsPerSecond == 40.0
    assert sample.ingestAvgBitstreamFilterMsPerSecond == 17.0
    assert sample.ingestAvgAudioTranscodeMsPerSecond == 18.0
    assert sample.ingestAvgWebrtcBroadcastMsPerSecond == 19.0
    assert sample.ingestAvgArchiveTargetWaitMsPerSecond == 24.0
    assert sample.ingestAvgArchiveTargetMkdirMsPerSecond == 2.0
    assert sample.ingestAvgArchiveCommitNotifyMsPerSecond == 3.0
    assert sample.ingestAvgDirectSegmentOpenMsPerSecond == 5.0
    assert sample.ingestAvgDirectOutputOpenMsPerSecond == 7.0
    assert sample.ingestAvgDirectWriteHeaderMsPerSecond == 8.0
    assert sample.ingestAvgDirectSegmentCloseMsPerSecond == 6.0
    assert sample.ingestAvgDirectReorderMsPerSecond == 9.0
    assert sample.ingestAvgDirectOutputWriteMsPerSecond == 10.0
    assert sample.ingestAvgDirectOutputWriteCallsPerSecond == 25.0
    assert sample.ingestAvgDirectOutputWriteBytesPerSecond == 1_250_000.0
    assert sample.ingestAvgDirectOutputWriteSelfMsPerSecond == 1.0
    assert sample.ingestAvgDirectOutputWriteFileMsPerSecond == 7.0
    assert sample.ingestAvgDirectOutputWriteGatewayWaitMsPerSecond == 2.0
    assert sample.ingestAvgDirectOutputWriteAvioCallbacksPerSecond == 50.0
    assert sample.ingestAvgDirectOutputWriteAvioBytesPerSecond == 1_250_000.0
    assert sample.ingestAvgDirectOutputWriteAvioAvgBytes == 25_000.0
    assert sample.ingestAvgDirectOutputWriteAvioCallbacksPerCall == 2.0
    assert sample.ingestAvgDirectOutputWriteSlowCallsPerSecond == 0.3
    assert sample.ingestDirectOutputWriteP95Ms == 20.0
    assert sample.ingestDirectOutputWriteMaxMs == 40.0
    assert sample.ingestAvgDirectOutputWriteCpuMsPerSecond == 2.5
    assert sample.ingestDirectOutputWriteCallsPerSecond == 250.0
    assert sample.ingestDirectOutputWriteBytesPerSecond == 12_500_000.0
    assert sample.ingestDirectOutputWriteSelfMsPerSecond == 10.0
    assert sample.ingestDirectOutputWriteFileMsPerSecond == 70.0
    assert sample.ingestDirectOutputWriteGatewayWaitMsPerSecond == 20.0
    assert sample.ingestDirectOutputWriteAvioCallbacksPerSecond == 500.0
    assert sample.ingestDirectOutputWriteAvioBytesPerSecond == 12_500_000.0
    assert sample.ingestDirectOutputWriteSlowCallsPerSecond == 3.0
    assert sample.ingestDirectOutputWriteCpuMsPerSecond == 25.0
    assert sample.ingestDirectOutputWriteCpuRatio == 0.25
    assert sample.ingestAvgDirectMuxTotalMsPerSecond == 9.0
    assert sample.ingestAvgArchiveFmp4DirectMuxMsPerSecond == 8.0
    assert sample.ingestAvgArchiveFmp4DirectWriteMsPerSecond == 10.0
    assert sample.ingestAvgArchiveFmp4DirectWriteSelfMsPerSecond == 1.0
    assert sample.ingestAvgArchiveFmp4DirectWriteFileMsPerSecond == 7.5
    assert sample.ingestAvgArchiveFmp4DirectWriteGatewayWaitMsPerSecond == 1.5
    assert sample.ingestAvgArchiveFmp4DirectAvioCallbacksPerSecond == 50.0
    assert sample.ingestAvgArchiveFmp4DirectAvioBytesPerSecond == 1_250_000.0
    assert sample.ingestAvgArchiveFmp4DirectFileWriteBytesPerSecond == 1_000_000.0
    assert sample.ingestArchiveFmp4DirectStreams == 8
    assert sample.ingestArchiveFmp4DirectMuxTotalMsPerSecond == 64.0
    assert sample.ingestArchiveFmp4DirectWriteTotalMsPerSecond == 80.0
    assert sample.ingestArchiveFmp4DirectWriteSelfTotalMsPerSecond == 8.0
    assert sample.ingestArchiveFmp4DirectWriteFileTotalMsPerSecond == 60.0
    assert sample.ingestArchiveFmp4DirectWriteGatewayWaitTotalMsPerSecond == 12.0
    assert sample.ingestAvgArchiveFmp4LiveBufferMuxMsPerSecond == 13.0
    assert sample.ingestAvgArchiveFmp4LiveBufferWriteMsPerSecond == 10.0
    assert sample.ingestAvgArchiveFmp4LiveBufferWriteSelfMsPerSecond == 1.0
    assert sample.ingestAvgArchiveFmp4LiveBufferWriteFileMsPerSecond == 5.0
    assert sample.ingestAvgArchiveFmp4LiveBufferWriteGatewayWaitMsPerSecond == 4.0
    assert sample.ingestAvgArchiveFmp4LiveBufferAvioCallbacksPerSecond == 50.0
    assert sample.ingestAvgArchiveFmp4LiveBufferAvioBytesPerSecond == 1_250_000.0
    assert sample.ingestAvgArchiveFmp4LiveBufferFileWriteBytesPerSecond == 2_000_000.0
    assert sample.ingestArchiveFmp4LiveBufferStreams == 2
    assert sample.ingestArchiveFmp4LiveBufferMuxTotalMsPerSecond == 26.0
    assert sample.ingestArchiveFmp4LiveBufferWriteTotalMsPerSecond == 20.0
    assert sample.ingestArchiveFmp4LiveBufferWriteSelfTotalMsPerSecond == 2.0
    assert sample.ingestArchiveFmp4LiveBufferWriteFileTotalMsPerSecond == 10.0
    assert sample.ingestArchiveFmp4LiveBufferWriteGatewayWaitTotalMsPerSecond == 8.0
    assert sample.ingestAvgDirectMuxSelfMsPerSecond == 3.0
    assert sample.ingestAvgDirectMuxSingleStreamMsPerSecond == 11.0
    assert sample.ingestAvgDirectMuxSingleStreamSelfMsPerSecond == 3.1
    assert sample.ingestAvgDirectMuxSingleStreamCpuMsPerSecond == 5.5
    assert sample.ingestAvgDirectMuxFastMultiStreamMsPerSecond == 12.0
    assert sample.ingestAvgDirectMuxFastMultiStreamSelfMsPerSecond == 3.2
    assert sample.ingestAvgDirectMuxFastMultiStreamCpuMsPerSecond == 6.0
    assert sample.ingestAvgDirectMuxReorderFallbackMsPerSecond == 13.0
    assert sample.ingestAvgDirectMuxReorderFallbackSelfMsPerSecond == 3.3
    assert sample.ingestAvgDirectMuxReorderFallbackCpuMsPerSecond == 6.5
    assert sample.ingestAvgDirectWriteTrailerMsPerSecond == 14.0
    assert sample.ingestAvgDirectMp4PatchMsPerSecond == 15.0
    assert sample.ingestAvgDirectRenameMsPerSecond == 16.0
    assert sample.writeQueueTargetMailboxPending == 4
    assert sample.writeQueueTargetMaxMailboxPending == 7
    assert sample.writeQueueCommitPending == 5
    assert sample.writeQueueCommitMailboxPending == 6
    assert sample.writeQueueCommitProcessed == 70
    assert sample.writeQueueCommitFailures == 1
    assert sample.writeQueueIndexPending == 8
    assert sample.writeQueueIndexCatalogUpdatesPending == 9
    assert sample.writeQueueIndexFailures == 2
    assert sample.indexMaterializationLagHourMs == 1_500
    assert sample.indexMaterializationLagCameraMs == 2_500
    assert sample.indexMaterializationLagVolumeMs == 3_500
    assert sample.indexMaterializationLagTotalMs == 7_500
    assert sample.writeQueueCatalogPending == 10
    assert sample.writeQueueCatalogQueuedPending == 11
    assert sample.writeQueueCatalogActiveFlushPending == 12
    assert sample.writeQueueCatalogFlushLockWaitMsTotal == 140
    assert sample.writeQueueCatalogFlushLockWaitMsPerSecond == 20.0
    assert sample.writeQueueCatalogFlushWriteMsTotal == 320
    assert sample.writeQueueCatalogFlushWriteMsPerSecond == 60.0
    assert sample.writeQueueCatalogCameraIndexTotalMs == 110
    assert sample.writeQueueCatalogCameraIndexMsPerSecond == 30.0
    assert sample.writeQueueCatalogVolumeIndexTotalMs == 80
    assert sample.writeQueueCatalogVolumeIndexMsPerSecond == 30.0
    assert sample.writeQueueCatalogFailures == 3
    assert sample.streamConfigOn == 8
    assert sample.streamConfigOff == 2
    assert sample.streamRuntimeOn == 7
    assert sample.streamRuntimeOff == 3
    assert sample.streamArchiveWriting == 6
    assert sample.streamArchiveNotWriting == 1
    assert sample.processCount == 12
    assert sample.threadCount == 34

    assert [
             %{path: "/", usedPercent: 10.0},
             %{path: "/var/dvr", usedPercent: 25.0}
           ] = sample.disks

    assert sample.rootDiskPercent == 10.0
    assert sample.dvrDiskPath == "/var/dvr"
    assert sample.dvrDiskPercent == 25.0
  end

  test "uses synchronized native ingest CPU counters instead of cached profile CPU" do
    previous = %{
      unixMs: 1_000,
      cpuTotal: 1_000,
      cpuBusy: 200,
      beamCpuTimeJiffies: 100,
      ingestNativeThreadCpuTimeJiffies: 40
    }

    snapshot = %{
      collectedAt: "1970-01-01T00:01:03Z",
      beamCpuTimeJiffies: 130,
      cpu: %{
        logicalCores: 4,
        aggregate: %{total: 1_100, busy: 250, usagePercent: 5.0}
      },
      ingestNativeThreadCpuSample: %{thread_count: 10, cpu_time_jiffies: 55},
      ingestProfile: %{
        logicalCores: 4,
        summary: %{
          totalCpuPercent: 360.0,
          nativeThreadCpuPercent: 340.0,
          processCpuPercent: nil,
          runningStreams: 10,
          sampledCpuStreams: 10
        }
      },
      memory: %{},
      processes: %{},
      network: %{interfaces: []},
      disks: []
    }

    sample = SystemMetricsHistory.sample_from_snapshot(snapshot, previous)

    assert sample.cpuPercent == 50.0
    assert sample.ingestCpuCorePercent == 60.0
    assert sample.ingestCpuPercent == 15.0
    assert sample.ingestNativeThreadCpuCorePercent == 60.0
    assert sample.ingestNativeThreadCpuPercent == 15.0
    assert sample.ingestNativeThreadCpuTimeJiffies == 55
    assert sample.serviceCpuPercent == 30.0
    assert sample.hostOtherCpuPercent == 20.0
  end

  test "keeps native ingest CPU when native thread total decreases after restarts" do
    previous = %{
      unixMs: 1_000,
      cpuTotal: 1_000,
      cpuBusy: 200,
      beamCpuTimeJiffies: 100,
      ingestNativeThreadCpuTimeJiffies: 1_100
    }

    previous_native_sample = %{
      thread_count: 2,
      cpu_time_jiffies: 1_100,
      by_tid: %{101 => 100, 102 => 1_000}
    }

    snapshot = %{
      collectedAt: "1970-01-01T00:01:03Z",
      beamCpuTimeJiffies: 150,
      cpu: %{
        logicalCores: 4,
        aggregate: %{total: 1_100, busy: 280, usagePercent: 5.0}
      },
      ingestNativeThreadCpuSample: %{
        thread_count: 2,
        cpu_time_jiffies: 160,
        by_tid: %{101 => 130, 103 => 30}
      },
      ingestProfile: %{
        logicalCores: 4,
        summary: %{
          processCpuPercent: nil,
          runningStreams: 2,
          sampledCpuStreams: 2,
          nativeThreadStreams: 2
        }
      },
      memory: %{},
      processes: %{},
      network: %{interfaces: []},
      disks: []
    }

    sample =
      SystemMetricsHistory.sample_from_snapshot(snapshot, previous,
        previous_ingest_native_thread_cpu_sample: previous_native_sample
      )

    assert sample.cpuPercent == 80.0
    assert sample.ingestNativeThreadCpuTimeJiffies == 160
    assert sample.ingestNativeThreadCpuCorePercent == 120.0
    assert sample.ingestNativeThreadCpuPercent == 30.0
    assert sample.ingestCpuCorePercent == 120.0
    assert sample.ingestCpuPercent == 30.0
    assert sample.beamOtherCpuPercent == 20.0
  end

  test "uses aggregated Sesame DVR BEAM CPU time when snapshot includes split services" do
    previous = %{
      unixMs: 1_000,
      cpuTotal: 100,
      cpuBusy: 25,
      beamCpuTimeJiffies: 10,
      onvifCpuTimeJiffies: 2
    }

    snapshot = %{
      collectedAt: "1970-01-01T00:00:03Z",
      cpu: %{logicalCores: 4, aggregate: %{total: 200, busy: 75}},
      memory: %{usedBytes: 250, totalBytes: 1_000, beamTotalBytes: 128},
      processes: %{
        sesameDvr: %{
          beamCpuTimeJiffies: 50,
          byRole: %{
            dvr: %{
              totalMemoryBytes: 180,
              totalRssBytes: 200,
              ingestMemoryBytes: 20,
              ingestRssBytes: 40
            },
            onvif: %{cpuTimeJiffies: 12, totalMemoryBytes: 70, totalRssBytes: 90}
          }
        },
        summary: %{total: 12, threads: 34}
      },
      network: %{interfaces: []},
      disks: []
    }

    sample = SystemMetricsHistory.sample_from_snapshot(snapshot, previous)

    assert sample.beamCpuTimeJiffies == 50
    assert sample.beamCpuCorePercent == 160.0
    assert sample.beamCpuPercent == 40.0
    assert sample.onvifCpuTimeJiffies == 12
    assert sample.onvifCpuCorePercent == 40.0
    assert sample.onvifCpuPercent == 10.0
    assert sample.beamOtherCpuPercent == 30.0
    assert sample.serviceCpuPercent == 40.0
  end

  test "attributes all-in-one runtime role to the DVR memory bucket" do
    previous_role = Application.get_env(:sesame_dvr, :runtime_role)
    Application.put_env(:sesame_dvr, :runtime_role, "all")

    on_exit(fn ->
      case previous_role do
        nil -> Application.delete_env(:sesame_dvr, :runtime_role)
        value -> Application.put_env(:sesame_dvr, :runtime_role, value)
      end
    end)

    snapshot =
      SystemMetrics.snapshot(
        cache_ttl_ms: 0,
        include_process_samples: false,
        include_os_processes: false,
        include_beam_processes: false,
        include_beam_state_size: false,
        include_archive_orphans: false
      )

    dvr_role = get_in(snapshot, [:processes, :sesameDvr, :byRole, :dvr])

    assert dvr_role.total >= 1
    assert snapshot.memory.dvrMemoryBytes > 0
  end

  test "uses BEAM RSS as DVR history memory when the role breakdown is empty" do
    snapshot = %{
      collectedAt: "1970-01-01T00:00:03Z",
      cpu: %{aggregate: %{total: 200, busy: 75}},
      memory: %{
        usedBytes: 1_000,
        totalBytes: 2_000,
        beamTotalBytes: 300,
        serviceBeamRssBytes: 400,
        dvrMemoryBytes: 0,
        ingestMemoryBytes: 0,
        onvifMemoryBytes: 0,
        nginxMemoryBytes: 0
      },
      network: %{interfaces: []},
      disks: []
    }

    sample = SystemMetricsHistory.sample_from_snapshot(snapshot)

    assert sample.beamRuntimeBytes == 300
    assert sample.beamMemoryBytes == 400
    assert sample.dvrMemoryBytes == 400
    assert sample.hostOtherMemoryBytes == 600
  end

  test "keeps storage volume identity in compact disk history" do
    snapshot = %{
      collectedAt: "1970-01-01T00:00:03Z",
      cpu: %{aggregate: %{total: 200, busy: 75}},
      memory: %{usedBytes: 250, totalBytes: 1_000},
      network: %{interfaces: []},
      disks: [
        %{
          path: "/mnt/archive-a",
          mount: "/mnt/archive-a",
          filesystem: "/dev/sdb1",
          diskRole: "storage_volume",
          volumeId: "archive-a",
          volumeRoot: "/mnt/archive-a",
          volumeEnabled: true,
          volumeWritable: true,
          online: true,
          usedBytes: 40,
          totalBytes: 100
        },
        %{
          path: "/mnt/archive-b",
          diskRole: "storage_volume",
          volumeId: "archive-b",
          volumeRoot: "/mnt/archive-b",
          volumeEnabled: true,
          volumeWritable: false,
          online: false
        }
      ]
    }

    sample = SystemMetricsHistory.sample_from_snapshot(snapshot)

    assert [
             %{
               path: "/mnt/archive-a",
               volumeId: "archive-a",
               diskRole: "storage_volume",
               online: true,
               usedPercent: 40.0
             },
             %{
               path: "/mnt/archive-b",
               volumeId: "archive-b",
               diskRole: "storage_volume",
               online: false,
               usedPercent: nil
             }
           ] = sample.disks
  end

  test "builds storage pressure fields from storage volume disks" do
    snapshot = %{
      collectedAt: "1970-01-01T00:00:03Z",
      cpu: %{aggregate: %{total: 200, busy: 75}},
      memory: %{usedBytes: 250, totalBytes: 1_000},
      network: %{interfaces: []},
      disks: [
        %{
          path: "/mnt/archive-a",
          diskRole: "storage_volume",
          volumeId: "archive-a",
          volumeEnabled: true,
          online: true,
          usedBytes: 40,
          availableBytes: 60,
          totalBytes: 100,
          usedPercent: 40.0,
          volumeMaxUsagePercent: 90
        },
        %{
          path: "/mnt/archive-b",
          diskRole: "storage_volume",
          volumeId: "archive-b",
          volumeEnabled: true,
          online: true,
          usedBytes: 95,
          availableBytes: 5,
          totalBytes: 100,
          usedPercent: 95.0,
          volumeMaxUsagePercent: 90,
          volumeMinFreeBytes: 10
        },
        %{
          path: "/mnt/archive-c",
          diskRole: "storage_volume",
          volumeId: "archive-c",
          volumeEnabled: false,
          online: true,
          usedBytes: 99,
          availableBytes: 1,
          totalBytes: 100,
          usedPercent: 99.0
        }
      ],
      retention: %{archive: %{volumeHighUsage: 1, volumeFull: 1}}
    }

    sample = SystemMetricsHistory.sample_from_snapshot(snapshot)

    assert sample.storageTotalAvailableBytes == 65
    assert sample.storageTotalBytes == 200
    assert sample.storageMaxVolumeUsedPercent == 95.0
    assert sample.storageVolumesAboveHighWatermark == 1
    assert sample.storageVolumesFull == 1
    assert sample.storagePressureVolumes == 2
  end

  test "history json downsamples long ranges while preserving CPU spikes and latest sample" do
    pid =
      Process.whereis(SystemMetricsHistory) ||
        start_supervised!({SystemMetricsHistory, interval_ms: 60_000})

    previous_state = :sys.get_state(pid)

    on_exit(fn ->
      if is_pid(pid) and Process.alive?(pid) do
        :sys.replace_state(pid, fn _state -> previous_state end)
      end
    end)

    now_ms = DateTime.utc_now() |> DateTime.to_unix(:millisecond)

    samples =
      0..999
      |> Enum.map(fn index ->
        %{
          collectedAt: DateTime.from_unix!(div(now_ms, 1_000)) |> DateTime.to_iso8601(),
          unixMs: now_ms - (999 - index) * 1_000,
          cpuPercent: if(index == 555, do: 99.0, else: 1.0),
          retentionWalMirrorMutationsPerSecond: if(index == 600, do: 250.0, else: 0.0)
        }
      end)

    :sys.replace_state(pid, fn state ->
      %{state | samples: Enum.reverse(samples), history_json_cache: %{}}
    end)

    decoded =
      "24h"
      |> SystemMetricsHistory.history_json(max_points: 120)
      |> Jason.decode!()

    assert decoded["sampleCount"] == 1_000
    assert decoded["returnedSampleCount"] <= 120
    assert decoded["downsampled"] == true
    assert get_in(decoded, ["latest", "unixMs"]) == List.last(samples).unixMs

    assert Enum.any?(decoded["samples"], fn sample ->
             sample["unixMs"] == Enum.at(samples, 555).unixMs and sample["cpuPercent"] == 99.0
           end)

    assert Enum.any?(decoded["samples"], fn sample ->
             sample["unixMs"] == Enum.at(samples, 600).unixMs and
               sample["retentionWalMirrorMutationsPerSecond"] == 250.0
           end)
  end

  test "history json returns stale snapshot instead of busy while server is occupied" do
    pid =
      Process.whereis(SystemMetricsHistory) ||
        start_supervised!({SystemMetricsHistory, interval_ms: 60_000})

    :sys.suspend(pid)

    on_exit(fn ->
      if is_pid(pid) and Process.alive?(pid) do
        :sys.resume(pid)
      end
    end)

    decoded =
      "1h"
      |> SystemMetricsHistory.history_json(max_points: 120)
      |> Jason.decode!()

    assert decoded["status"] == "stale"
    assert decoded["stale"] == true
    refute decoded["error"] == "history_busy"
    assert is_list(decoded["samples"])
  end

  test "history json can return only requested metric groups" do
    pid =
      Process.whereis(SystemMetricsHistory) ||
        start_supervised!({SystemMetricsHistory, interval_ms: 60_000})

    previous_state = :sys.get_state(pid)

    on_exit(fn ->
      if is_pid(pid) and Process.alive?(pid) do
        :sys.replace_state(pid, fn _state -> previous_state end)
      end
    end)

    now_ms = DateTime.utc_now() |> DateTime.to_unix(:millisecond)

    samples = [
      %{
        collectedAt: DateTime.from_unix!(div(now_ms, 1_000)) |> DateTime.to_iso8601(),
        unixMs: now_ms,
        cpuPercent: 42.0,
        ingestCpuPercent: 11.0,
        rxBitsPerSecond: 1_000_000,
        diskIoQueued: 7,
        kernelIoDirtyBytes: 1_000,
        kernelIoWritebackBytes: 2_000,
        kernelIoWriteBytesPerSecond: 8.0,
        kernelIoMaxWriteAwaitMs: 10.0,
        hourIndexHidxAppendCommitOpsPerSecond: 4.0,
        hourIndexHidxAppendOpsPerSecond: 3.0,
        cameraIndexCidxPatchOpsPerSecond: 5.0,
        cameraIndexCidxPatchBatchOpsPerSecond: 12.0,
        indexMaterializationLagTotalMs: 6_000,
        indexMaterializationLagHourMs: 1_000,
        indexMaterializationLagCameraMs: 2_000,
        indexMaterializationLagVolumeMs: 3_000,
        storageTotalBytes: 123
      }
    ]

    :sys.replace_state(pid, fn state ->
      %{state | samples: Enum.reverse(samples), history_json_cache: %{}}
    end)

    decoded =
      "1h"
      |> SystemMetricsHistory.history_json(max_points: 120, groups: ["cpu"])
      |> Jason.decode!()

    sample = List.first(decoded["samples"])

    assert sample["unixMs"] == now_ms
    assert sample["cpuPercent"] == 42.0
    assert sample["ingestCpuPercent"] == 11.0
    refute Map.has_key?(sample, "rxBitsPerSecond")
    refute Map.has_key?(sample, "diskIoQueued")
    refute Map.has_key?(sample, "storageTotalBytes")

    assert get_in(decoded, ["groups", "partial"]) == true
    assert get_in(decoded, ["latest", "cpuPercent"]) == 42.0
    refute Map.has_key?(decoded["latest"], "rxBitsPerSecond")

    decoded =
      "1h"
      |> SystemMetricsHistory.history_json(max_points: 120, groups: ["index_formats"])
      |> Jason.decode!()

    sample = List.first(decoded["samples"])

    assert sample["hourIndexHidxAppendCommitOpsPerSecond"] == 4.0
    assert sample["hourIndexHidxAppendOpsPerSecond"] == 3.0
    assert sample["cameraIndexCidxPatchOpsPerSecond"] == 5.0
    assert sample["cameraIndexCidxPatchBatchOpsPerSecond"] == 12.0
    refute Map.has_key?(sample, "cpuPercent")
    refute Map.has_key?(sample, "diskIoQueued")

    decoded =
      "1h"
      |> SystemMetricsHistory.history_json(max_points: 120, groups: ["io"])
      |> Jason.decode!()

    sample = List.first(decoded["samples"])

    assert sample["diskIoQueued"] == 7
    assert sample["kernelIoDirtyBytes"] == 1_000
    assert sample["kernelIoMaxWriteAwaitMs"] == 10.0
    assert sample["hourIndexHidxAppendCommitOpsPerSecond"] == 4.0
    assert sample["hourIndexHidxAppendOpsPerSecond"] == 3.0
    assert sample["cameraIndexCidxPatchOpsPerSecond"] == 5.0
    assert sample["cameraIndexCidxPatchBatchOpsPerSecond"] == 12.0

    decoded =
      "1h"
      |> SystemMetricsHistory.history_json(max_points: 120, groups: ["kernel_io"])
      |> Jason.decode!()

    sample = List.first(decoded["samples"])

    assert sample["kernelIoDirtyBytes"] == 1_000
    assert sample["kernelIoWritebackBytes"] == 2_000
    assert sample["kernelIoWriteBytesPerSecond"] == 8.0
    assert sample["kernelIoMaxWriteAwaitMs"] == 10.0
    refute Map.has_key?(sample, "diskIoQueued")
    refute Map.has_key?(sample, "cpuPercent")

    decoded =
      "1h"
      |> SystemMetricsHistory.history_json(max_points: 120, groups: ["materialization_lag"])
      |> Jason.decode!()

    sample = List.first(decoded["samples"])

    assert sample["indexMaterializationLagTotalMs"] == 6_000
    assert sample["indexMaterializationLagHourMs"] == 1_000
    assert sample["indexMaterializationLagCameraMs"] == 2_000
    assert sample["indexMaterializationLagVolumeMs"] == 3_000
    refute Map.has_key?(sample, "cpuPercent")
  end
end
