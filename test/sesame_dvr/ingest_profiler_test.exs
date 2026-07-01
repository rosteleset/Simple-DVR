defmodule SesameDvr.IngestProfilerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.IngestProfiler

  setup do
    :persistent_term.erase({IngestProfiler, :usage_cache})
    :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
    :persistent_term.erase({IngestProfiler, :usage_native_ingest_cache})
    :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
    :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    :ok
  end

  test "native ingest metrics samples keep camera name and tolerate partial stats" do
    sample =
      IngestProfiler.native_ingest_metrics_sample_for_test(%{
        "cameraName" => "native-cam",
        "packetsTotal" => 10
      })

    assert sample.name == "native-cam"
    assert sample.source_id == "native-ingest-camera:native-cam"
    assert sample.stats.cameraName == "native-cam"

    assert IngestProfiler.native_ingest_metrics_sample_for_test(%{"packetsTotal" => 10}) == nil
  end

  test "profiles a running stream on the first sample without previous counters" do
    camera = %Camera{
      name: "ingest_profile_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      restarting: false,
      ffmpeg_started_at_unix: System.system_time(:second),
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_999,
      native_thread_name: "dvr:test",
      ingest_stats: %{
        packetsTotal: 10,
        videoPackets: 9,
        audioPackets: 1,
        skippedPackets: 1,
        inputReadNs: 1_000_000,
        timestampNormalizeNs: 2_000_000,
        writePacketNs: 3_000_000,
        directMuxMode: "fast",
        directMp4FragmentMode: "segment",
        rtspTransport: "udp",
        directReorderFallbacks: 0,
        directReorderFallbackMaxGapUs: 0
      },
      runner_pid: self()
    })

    profile = IngestProfiler.profile()

    assert profile.summary.runningStreams == 1
    assert profile.summary.directMuxModes == %{"fast" => 1}
    assert profile.summary.directMp4FragmentModes == %{"segment" => 1}
    assert profile.summary.rtspTransports == %{"udp" => 1}
    assert profile.summary.sourceSchemes == %{"rtsp" => 1}
    assert profile.summary.sourceBreakdown["rtsp"].streams == 1
    assert profile.summary.rtspTransportBreakdown["udp"].streams == 1

    assert [
             %{
               name: name,
               sourceScheme: "rtsp",
               packetsTotal: 10,
               packetsPerSecond: nil,
               ratesReady: false,
               stageSampleState: "warming",
               directMuxMode: "fast",
               directMp4FragmentMode: "segment",
               rtspTransport: "udp",
               directReorderFallbacks: 0
             }
           ] = profile.streams

    assert name == camera.name
  end

  test "omits per-stream details for summary-only profiles" do
    camera = %Camera{
      name: "ingest_profile_summary_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-summary"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_native_ingest_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      restarting: false,
      ffmpeg_started_at_unix: System.system_time(:second),
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_998,
      native_thread_name: "dvr:test-summary",
      ingest_stats: %{
        packetsTotal: 10,
        videoPackets: 9,
        audioPackets: 1,
        skippedPackets: 1,
        inputReadNs: 1_000_000,
        timestampNormalizeNs: 2_000_000,
        writePacketNs: 3_000_000
      },
      runner_pid: self()
    })

    profile = IngestProfiler.profile(include_streams: false)

    refute Map.has_key?(profile, :streams)
    assert profile.summary.runningStreams == 1
    assert profile.summary.sampledCpuStreams == 0
    assert profile.summary.nativeThreadStreams == 1
    assert profile.summary.totalPacketsPerSecond == 0
    assert profile.summary.totalInputRecoverableReadErrorsPerSecond == 0
  end

  test "reports input byte rates cpu per megabyte and video metadata" do
    camera = %Camera{
      name: "ingest_profile_input_bytes_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-input-bytes"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    metadata = %{
      streams: [
        %{
          "codec_type" => "video",
          "codec_name" => "h264",
          "width" => 1920,
          "height" => 1080,
          "avg_frame_rate" => "25/1",
          "bit_rate" => 4_000_000
        }
      ],
      format: %{"bit_rate" => 4_500_000}
    }

    put_ingest_profile_stats(camera, %{
      packetsTotal: 10,
      bytesIn: 1_000_000,
      packetSizeBuckets: %{"le512" => 2, "le4k" => 3},
      inputReadThreadCpuNs: 10_000_000,
      inputReadCalls: 10,
      inputReadPackets: 8,
      inputReadEmpty: 1,
      inputReadErrors: 1,
      inputOptions: %{
        "rtsp_transport" => "tcp",
        recv_buffer_size: "2097152"
      },
      packetProcessThreadCpuNs: 5_000_000,
      metadata: metadata
    })

    _first = IngestProfiler.profile(include_cpu: false)
    Process.sleep(5)

    put_ingest_profile_stats(camera, %{
      packetsTotal: 20,
      bytesIn: 3_000_000,
      packetSizeBuckets: %{"le512" => 4, "le4k" => 9, "gt64k" => 1},
      inputReadThreadCpuNs: 30_000_000,
      inputReadCalls: 30,
      inputReadPackets: 18,
      inputReadEmpty: 7,
      inputReadErrors: 5,
      inputOptions: %{
        "rtsp_transport" => "tcp",
        recv_buffer_size: "2097152"
      },
      packetProcessThreadCpuNs: 15_000_000,
      metadata: metadata
    })

    profile = IngestProfiler.profile(include_cpu: false)

    assert [
             %{
               avgInputPacketBytes: 200_000.0,
               videoCodec: "h264",
               videoWidth: 1920,
               videoHeight: 1080,
               videoFps: 25.0,
               videoBitRate: 4_000_000,
               inputFormatBitRate: 4_500_000,
               rtspInputOptions: %{
                 "rtsp_transport" => "tcp",
                 "recv_buffer_size" => "2097152"
               }
             } = stream
           ] = profile.streams

    assert stream.inputBytesPerSecond > 0
    assert stream.packetSizeBucketsPerSecond["le512"] > 0
    assert stream.packetSizeBucketsPerSecond["le4k"] > stream.packetSizeBucketsPerSecond["le512"]
    assert stream.packetSizeBucketsPerSecond["gt64k"] > 0
    assert_in_delta stream.inputReadCpuMsPerPacket, 2.0, 0.001
    assert_in_delta stream.inputReadCpuMsPerCall, 1.0, 0.001
    assert_in_delta stream.inputReadPacketsPerCall, 0.5, 0.001
    assert_in_delta stream.inputReadEmptyPerCall, 0.3, 0.001
    assert_in_delta stream.inputReadErrorsPerCall, 0.2, 0.001
    assert_in_delta stream.packetProcessCpuMsPerPacket, 1.0, 0.001
    assert_in_delta stream.inputReadCpuMsPerMegabyte, 10.48576, 0.001
    assert_in_delta stream.packetProcessCpuMsPerMegabyte, 5.24288, 0.001

    assert profile.summary.totalInputBytesPerSecond > 0
    assert profile.summary.totalPacketSizeBucketsPerSecond == stream.packetSizeBucketsPerSecond
    assert_in_delta profile.summary.totalAvgInputPacketBytes, 200_000.0, 0.001
    assert_in_delta profile.summary.totalInputReadCpuMsPerMegabyte, 10.48576, 0.001
    assert_in_delta profile.summary.totalInputReadCpuMsPerCall, 1.0, 0.001
    assert_in_delta profile.summary.totalInputReadPacketsPerCall, 0.5, 0.001
    assert_in_delta profile.summary.totalInputReadEmptyPerCall, 0.3, 0.001
    assert_in_delta profile.summary.totalInputReadErrorsPerCall, 0.2, 0.001
    assert_in_delta profile.summary.totalPacketProcessCpuMsPerMegabyte, 5.24288, 0.001

    assert profile.summary.videoProfileBreakdown["h264 1920x1080@25"].streams == 1

    assert_in_delta(
      profile.summary.videoProfileBreakdown["h264 1920x1080@25"].inputReadCpuMsPerMegabyte,
      10.48576,
      0.001
    )

    assert_in_delta(
      profile.summary.videoProfileBreakdown["h264 1920x1080@25"].inputReadCpuMsPerCall,
      1.0,
      0.001
    )
  end

  test "video profile breakdown ignores implausible fps buckets" do
    camera = %Camera{
      name: "ingest_profile_implausible_fps_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-implausible-fps"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    metadata = %{
      streams: [
        %{
          "codec_type" => "video",
          "codec_name" => "h264",
          "width" => 1920,
          "height" => 1080,
          "avg_frame_rate" => "90000/1"
        }
      ]
    }

    put_ingest_profile_stats(camera, %{
      packetsTotal: 10,
      bytesIn: 1_000_000,
      inputReadThreadCpuNs: 10_000_000,
      metadata: metadata
    })

    _first = IngestProfiler.profile(include_cpu: false)
    Process.sleep(5)

    put_ingest_profile_stats(camera, %{
      packetsTotal: 20,
      bytesIn: 3_000_000,
      inputReadThreadCpuNs: 30_000_000,
      metadata: metadata
    })

    profile = IngestProfiler.profile(include_cpu: false)

    assert profile.summary.videoProfileBreakdown["h264 1920x1080"].streams == 1
    refute Map.has_key?(profile.summary.videoProfileBreakdown, "h264 1920x1080@90000")
  end

  test "marks per-stream profile sample with no packet delta explicitly" do
    camera = %Camera{
      name: "ingest_profile_no_packet_delta_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-no-packet-delta"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_997,
      native_thread_name: "dvr:test-no-packet-delta",
      ingest_stats: %{packetsTotal: 10, directOutputWriteNs: 1_000_000}
    })

    _first = IngestProfiler.profile(include_cpu: false)
    Process.sleep(5)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_997,
      native_thread_name: "dvr:test-no-packet-delta",
      ingest_stats: %{packetsTotal: 10, directOutputWriteNs: 1_000_000}
    })

    profile = IngestProfiler.profile(include_cpu: false)

    assert [%{ratesReady: true, packetDelta: 0, stageSampleState: "no_packet_delta"}] =
             profile.streams
  end

  test "summarizes archive target wait metrics from native ingest stats" do
    camera = %Camera{
      name: "ingest_profile_target_wait_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-target-wait"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_994,
      native_thread_name: "dvr:test-target-wait",
      ingest_stats: %{
        packetsTotal: 10,
        inputReadNs: 100_000_000,
        inputReadThreadCpuNs: 10_000_000,
        packetProcessNs: 200_000_000,
        packetProcessThreadCpuNs: 40_000_000,
        bitstreamFilterNs: 20_000_000,
        audioTranscodeNs: 5_000_000,
        webrtcBroadcastNs: 10_000_000,
        archiveTargetRequests: 10,
        archiveTargetWaitNs: 100_000_000,
        archiveTargetTimeouts: 0,
        archiveTargetMaxWaitNs: 30_000_000,
        archiveTargetMkdirNs: 1_000_000,
        archiveCommitEvents: 2,
        archiveCommitNotifyNs: 2_000_000,
        directSegmentOpens: 1,
        directSegmentOpenNs: 7_000_000,
        directOutputOpenNs: 3_000_000,
        directWriteHeaderNs: 4_000_000,
        directSegmentCloseNs: 8_000_000,
        directReorderNs: 9_000_000,
        directOutputWriteNs: 6_000_000,
        directOutputWriteCalls: 3,
        directOutputWriteBytes: 3_000,
        directOutputWriteThreadCpuNs: 2_000_000,
        directOutputWriteSelfNs: 2_000_000,
        directOutputWriteFileNs: 3_000_000,
        directOutputWriteGatewayWaitNs: 1_000_000,
        directOutputWriteAvioCallbacks: 3,
        directOutputWriteAvioBytes: 3_000,
        directOutputWriteSlowCalls: 1,
        directOutputWriteMaxNs: 4_000_000,
        directOutputWriteDurationBucketUpperBoundsNs: [
          100_000,
          250_000,
          500_000,
          1_000_000,
          2_000_000,
          5_000_000,
          10_000_000,
          20_000_000
        ],
        directOutputWriteDurationBuckets: [0, 0, 0, 0, 1, 2, 0, 0],
        directOutputWriteSingleStreamNs: 1_000_000,
        directOutputWriteSingleStreamThreadCpuNs: 400_000,
        directOutputWriteFastMultiStreamNs: 1_000_000,
        directOutputWriteFastMultiStreamThreadCpuNs: 400_000,
        directOutputWriteReorderFallbackNs: 1_000_000,
        directOutputWriteReorderFallbackThreadCpuNs: 400_000,
        directFileWriteNs: 4_000_000,
        directFileWriteCalls: 2,
        directFileWriteBytes: 2_048,
        directFileSeekNs: 1_000_000,
        directFileSeekCalls: 1,
        directFileFlushNs: 2_000_000,
        directFileFlushCalls: 1,
        directFileOpenNs: 500_000,
        directFileCloseNs: 700_000,
        directFileAvioBufferSize: 262_144,
        directIoGatewayEnabled: true,
        directIoGatewayPermits: 2,
        directIoGatewayWaits: 1,
        directIoGatewayWaitNs: 2_000_000,
        directIoGatewayWritePermits: 1,
        directIoGatewayWriteWaits: 1,
        directIoGatewayWriteWaitNs: 2_000_000,
        directIoGatewayCommitPermits: 1,
        directIoGatewayCommitWaits: 0,
        directIoGatewayCommitWaitNs: 0,
        directIoGatewayGlobalQueuedBytesMax: 65_536,
        directIoGatewayVolumeQueuedBytesMax: 32_768,
        directIoGatewayGlobalInflightBytesMax: 131_072,
        directIoGatewayVolumeInflightBytesMax: 65_536,
        directOutputWriteCpuProfileEnabled: true,
        directMuxSingleStreamNs: 3_000_000,
        directMuxSingleStreamThreadCpuNs: 1_000_000,
        directMuxFastMultiStreamNs: 2_000_000,
        directMuxFastMultiStreamThreadCpuNs: 1_000_000,
        directMuxReorderFallbackNs: 1_000_000,
        directMuxReorderFallbackThreadCpuNs: 1_000_000,
        directMuxTotalNs: 10_000_000,
        directMuxSelfNs: 4_000_000,
        directMuxMode: "reorder_fallback",
        directMp4FragmentMode: "keyframe",
        outputMode: "archive_fmp4_live_buffer",
        directReorderFallbacks: 1,
        directReorderFallbackMaxGapUs: 2_000,
        directWriteTrailerNs: 10_000_000,
        directMp4PatchNs: 11_000_000,
        directRenameNs: 12_000_000
      }
    })

    _first = IngestProfiler.profile(include_cpu: false, include_streams: false)
    Process.sleep(5)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_994,
      native_thread_name: "dvr:test-target-wait",
      ingest_stats: %{
        packetsTotal: 20,
        inputReadNs: 250_000_000,
        inputReadThreadCpuNs: 25_000_000,
        packetProcessNs: 500_000_000,
        packetProcessThreadCpuNs: 120_000_000,
        bitstreamFilterNs: 50_000_000,
        audioTranscodeNs: 15_000_000,
        webrtcBroadcastNs: 40_000_000,
        archiveTargetRequests: 14,
        archiveTargetWaitNs: 180_000_000,
        archiveTargetTimeouts: 1,
        archiveTargetMaxWaitNs: 50_000_000,
        archiveTargetMkdirNs: 6_000_000,
        archiveCommitEvents: 5,
        archiveCommitNotifyNs: 8_000_000,
        directSegmentOpens: 3,
        directSegmentOpenNs: 17_000_000,
        directOutputOpenNs: 8_000_000,
        directWriteHeaderNs: 9_000_000,
        directSegmentCloseNs: 21_000_000,
        directReorderNs: 22_000_000,
        directOutputWriteNs: 16_000_000,
        directOutputWriteCalls: 8,
        directOutputWriteBytes: 11_000,
        directOutputWriteThreadCpuNs: 5_000_000,
        directOutputWriteSelfNs: 6_000_000,
        directOutputWriteFileNs: 8_000_000,
        directOutputWriteGatewayWaitNs: 2_000_000,
        directOutputWriteAvioCallbacks: 8,
        directOutputWriteAvioBytes: 11_000,
        directOutputWriteSlowCalls: 3,
        directOutputWriteMaxNs: 12_000_000,
        directOutputWriteDurationBucketUpperBoundsNs: [
          100_000,
          250_000,
          500_000,
          1_000_000,
          2_000_000,
          5_000_000,
          10_000_000,
          20_000_000
        ],
        directOutputWriteDurationBuckets: [0, 0, 0, 0, 1, 2, 1, 4],
        directOutputWriteSingleStreamNs: 3_000_000,
        directOutputWriteSingleStreamThreadCpuNs: 1_000_000,
        directOutputWriteFastMultiStreamNs: 3_000_000,
        directOutputWriteFastMultiStreamThreadCpuNs: 1_000_000,
        directOutputWriteReorderFallbackNs: 3_000_000,
        directOutputWriteReorderFallbackThreadCpuNs: 1_000_000,
        directFileWriteNs: 14_000_000,
        directFileWriteCalls: 7,
        directFileWriteBytes: 12_288,
        directFileSeekNs: 3_000_000,
        directFileSeekCalls: 3,
        directFileFlushNs: 7_000_000,
        directFileFlushCalls: 4,
        directFileOpenNs: 1_500_000,
        directFileCloseNs: 2_700_000,
        directFileAvioBufferSize: 262_144,
        directIoGatewayEnabled: true,
        directIoGatewayPermits: 10,
        directIoGatewayWaits: 4,
        directIoGatewayWaitNs: 14_000_000,
        directIoGatewayWritePermits: 8,
        directIoGatewayWriteWaits: 3,
        directIoGatewayWriteWaitNs: 8_000_000,
        directIoGatewayCommitPermits: 2,
        directIoGatewayCommitWaits: 1,
        directIoGatewayCommitWaitNs: 6_000_000,
        directIoGatewayGlobalQueuedBytesMax: 262_144,
        directIoGatewayVolumeQueuedBytesMax: 131_072,
        directIoGatewayGlobalInflightBytesMax: 524_288,
        directIoGatewayVolumeInflightBytesMax: 262_144,
        directOutputWriteCpuProfileEnabled: true,
        directMuxSingleStreamNs: 9_000_000,
        directMuxSingleStreamThreadCpuNs: 4_000_000,
        directMuxFastMultiStreamNs: 8_000_000,
        directMuxFastMultiStreamThreadCpuNs: 4_000_000,
        directMuxReorderFallbackNs: 7_000_000,
        directMuxReorderFallbackThreadCpuNs: 4_000_000,
        directMuxTotalNs: 40_000_000,
        directMuxSelfNs: 24_000_000,
        directMuxMode: "reorder_fallback",
        directMp4FragmentMode: "segment",
        outputMode: "archive_fmp4_live_buffer",
        directReorderFallbacks: 3,
        directReorderFallbackMaxGapUs: 5_000,
        directWriteTrailerNs: 23_000_000,
        directMp4PatchNs: 24_000_000,
        directRenameNs: 25_000_000
      }
    })

    profile = IngestProfiler.profile(include_cpu: false, include_streams: false)

    assert profile.summary.totalArchiveTargetRequestsPerSecond > 0
    assert profile.summary.totalArchiveTargetWaitMsPerSecond > 0
    assert_in_delta profile.summary.totalArchiveTargetAvgWaitMs, 20.0, 0.001
    assert profile.summary.totalArchiveTargetTimeoutsPerSecond > 0
    assert profile.summary.archiveTargetMaxWaitMs == 50.0
    assert profile.summary.totalInputReadCpuMsPerSecond > 0
    assert_in_delta profile.summary.totalInputReadCpuRatio, 0.1, 0.001
    assert profile.summary.totalPacketProcessMsPerSecond > 0
    assert profile.summary.totalPacketProcessCpuMsPerSecond > 0
    assert_in_delta profile.summary.totalPacketProcessCpuRatio, 0.267, 0.001
    assert profile.summary.totalBitstreamFilterMsPerSecond > 0
    assert profile.summary.totalAudioTranscodeMsPerSecond > 0
    assert profile.summary.totalWebrtcBroadcastMsPerSecond > 0
    assert profile.summary.totalArchiveTargetMkdirMsPerSecond > 0
    assert profile.summary.totalArchiveCommitEventsPerSecond > 0
    assert profile.summary.totalArchiveCommitNotifyMsPerSecond > 0
    assert profile.summary.totalDirectSegmentOpensPerSecond > 0
    assert profile.summary.totalDirectSegmentOpenMsPerSecond > 0
    assert profile.summary.totalDirectOutputOpenMsPerSecond > 0
    assert profile.summary.totalDirectWriteHeaderMsPerSecond > 0
    assert profile.summary.totalDirectSegmentCloseMsPerSecond > 0
    assert profile.summary.totalDirectReorderMsPerSecond > 0
    assert profile.summary.totalDirectMuxTotalMsPerSecond > 0
    assert profile.summary.totalDirectMuxSelfMsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteMsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteCallsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteBytesPerSecond > 0
    assert_in_delta profile.summary.totalDirectOutputWriteAvgBytes, 1_600.0, 0.001
    assert profile.summary.totalDirectOutputWriteSelfMsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteFileMsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteGatewayWaitMsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteAvioCallbacksPerSecond > 0
    assert profile.summary.totalDirectOutputWriteAvioBytesPerSecond > 0
    assert_in_delta profile.summary.totalDirectOutputWriteAvioAvgBytes, 1_600.0, 0.001
    assert_in_delta profile.summary.totalDirectOutputWriteAvioCallbacksPerCall, 1.0, 0.001
    assert profile.summary.totalDirectOutputWriteSlowCallsPerSecond > 0
    assert_in_delta profile.summary.directOutputWriteP95Ms, 20.0, 0.001
    assert_in_delta profile.summary.directOutputWriteMaxMs, 12.0, 0.001
    camera_name = camera.name

    assert [%{name: ^camera_name, p95Ms: 20.0, maxMs: 12.0} | _] =
             profile.summary.topDirectOutputWriteSlowStreams

    assert profile.summary.totalDirectOutputWriteCpuMsPerSecond > 0
    assert_in_delta profile.summary.totalDirectOutputWriteCpuRatio, 0.3, 0.001
    assert profile.summary.totalDirectFileWriteMsPerSecond > 0
    assert profile.summary.totalDirectFileWriteCallsPerSecond > 0
    assert profile.summary.totalDirectFileWriteBytesPerSecond > 0
    assert_in_delta profile.summary.totalDirectFileWriteAvgBytes, 2048.0, 0.001
    assert profile.summary.directIoGatewayStreams == 1
    assert profile.summary.totalDirectIoGatewayPermitsPerSecond > 0
    assert profile.summary.totalDirectIoGatewayWaitMsPerSecond > 0
    assert profile.summary.totalDirectIoGatewayWaitsPerSecond > 0
    assert_in_delta profile.summary.totalDirectIoGatewayAvgWaitMs, 4.0, 0.001
    assert profile.summary.totalDirectIoGatewayWritePermitsPerSecond > 0
    assert profile.summary.totalDirectIoGatewayWriteWaitMsPerSecond > 0
    assert profile.summary.totalDirectIoGatewayWriteWaitsPerSecond > 0
    assert_in_delta profile.summary.totalDirectIoGatewayWriteAvgWaitMs, 3.0, 0.001
    assert profile.summary.totalDirectIoGatewayCommitPermitsPerSecond > 0
    assert profile.summary.totalDirectIoGatewayCommitWaitMsPerSecond > 0
    assert profile.summary.totalDirectIoGatewayCommitWaitsPerSecond > 0
    assert_in_delta profile.summary.totalDirectIoGatewayCommitAvgWaitMs, 6.0, 0.001
    assert profile.summary.directIoGatewayGlobalQueuedBytesMax == 262_144
    assert profile.summary.directIoGatewayVolumeQueuedBytesMax == 131_072
    assert profile.summary.directIoGatewayGlobalInflightBytesMax == 524_288
    assert profile.summary.directIoGatewayVolumeInflightBytesMax == 262_144
    assert profile.summary.totalDirectFileSeekMsPerSecond > 0
    assert profile.summary.totalDirectFileSeekCallsPerSecond > 0
    assert profile.summary.totalDirectFileFlushMsPerSecond > 0
    assert profile.summary.totalDirectFileFlushCallsPerSecond > 0
    assert profile.summary.totalDirectFileOpenMsPerSecond > 0
    assert profile.summary.totalDirectFileCloseMsPerSecond > 0
    assert profile.summary.directOutputWriteCpuProfileStreams == 1
    assert profile.summary.totalDirectOutputWriteSingleStreamMsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteSingleStreamCpuMsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteFastMultiStreamMsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteFastMultiStreamCpuMsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteReorderFallbackMsPerSecond > 0
    assert profile.summary.totalDirectOutputWriteReorderFallbackCpuMsPerSecond > 0
    assert profile.summary.totalDirectMuxSingleStreamMsPerSecond > 0
    assert profile.summary.totalDirectMuxSingleStreamSelfMsPerSecond > 0
    assert profile.summary.totalDirectMuxSingleStreamCpuMsPerSecond > 0
    assert_in_delta profile.summary.totalDirectMuxSingleStreamCpuRatio, 0.4, 0.001
    assert profile.summary.totalDirectMuxFastMultiStreamMsPerSecond > 0
    assert profile.summary.totalDirectMuxFastMultiStreamSelfMsPerSecond > 0
    assert profile.summary.totalDirectMuxFastMultiStreamCpuMsPerSecond > 0
    assert_in_delta profile.summary.totalDirectMuxFastMultiStreamCpuRatio, 0.4, 0.001
    assert profile.summary.totalDirectMuxReorderFallbackMsPerSecond > 0
    assert profile.summary.totalDirectMuxReorderFallbackSelfMsPerSecond > 0
    assert profile.summary.totalDirectMuxReorderFallbackCpuMsPerSecond > 0
    assert_in_delta profile.summary.totalDirectMuxReorderFallbackCpuRatio, 0.4, 0.001
    assert profile.summary.directMuxModes == %{"reorder_fallback" => 1}
    assert profile.summary.directMp4FragmentModes == %{"segment" => 1}
    assert profile.summary.outputModes == %{"archive_fmp4_live_buffer" => 1}

    assert %{
             streams: 1,
             directMuxTotalMsPerSecond: mux_total,
             directOutputWriteMsPerSecond: output_write,
             directFileWriteBytesPerSecond: file_write_bytes
           } = profile.summary.outputModeBreakdown["archive_fmp4_live_buffer"]

    assert mux_total > 0
    assert output_write > 0
    assert file_write_bytes > 0
    assert profile.summary.totalDirectReorderFallbacksPerSecond > 0
    assert profile.summary.directReorderFallbackMaxGapMs == 5.0
    assert profile.summary.totalDirectWriteTrailerMsPerSecond > 0
    assert profile.summary.totalDirectMp4PatchMsPerSecond > 0
    assert profile.summary.totalDirectRenameMsPerSecond > 0
  end

  test "summarizes per-stream ingest metric distributions before stream limit" do
    cameras = [
      %Camera{
        name: "ingest_profile_stats_a_#{System.unique_integer([:positive])}",
        source: "rtsp://example.invalid/profile-stats-a"
      },
      %Camera{
        name: "ingest_profile_stats_b_#{System.unique_integer([:positive])}",
        source: "rtsp://example.invalid/profile-stats-b"
      }
    ]

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      Enum.each(cameras, &RuntimeState.clear_status(&1.name))
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: cameras} end)

    put_ingest_profile_stats(Enum.at(cameras, 0), %{
      packetsTotal: 10,
      packetProcessNs: 10_000_000,
      archiveTargetWaitNs: 20_000_000,
      directSegmentOpenNs: 30_000_000,
      directSegmentCloseNs: 40_000_000
    })

    put_ingest_profile_stats(Enum.at(cameras, 1), %{
      packetsTotal: 20,
      packetProcessNs: 30_000_000,
      archiveTargetWaitNs: 50_000_000,
      directSegmentOpenNs: 70_000_000,
      directSegmentCloseNs: 110_000_000
    })

    _first = IngestProfiler.profile(include_cpu: false, limit: 1)
    Process.sleep(5)

    put_ingest_profile_stats(Enum.at(cameras, 0), %{
      packetsTotal: 30,
      packetProcessNs: 30_000_000,
      archiveTargetWaitNs: 50_000_000,
      directSegmentOpenNs: 50_000_000,
      directSegmentCloseNs: 70_000_000
    })

    put_ingest_profile_stats(Enum.at(cameras, 1), %{
      packetsTotal: 80,
      packetProcessNs: 90_000_000,
      archiveTargetWaitNs: 120_000_000,
      directSegmentOpenNs: 130_000_000,
      directSegmentCloseNs: 200_000_000
    })

    profile = IngestProfiler.profile(include_cpu: false, limit: 1)

    assert length(profile.streams) == 1

    assert %{
             packetsPerSecond: %{count: 2, avg: packets_avg, min: packets_min, max: packets_max},
             packetProcessMsPerSecond: %{
               count: 2,
               avg: process_avg,
               min: process_min,
               max: process_max
             },
             archiveTargetWaitMsPerSecond: %{
               count: 2,
               avg: broker_avg,
               min: broker_min,
               max: broker_max
             },
             directSegmentMsPerSecond: %{
               count: 2,
               avg: segment_avg,
               min: segment_min,
               max: segment_max
             }
           } = profile.summary.streamStats

    assert packets_min < packets_avg
    assert packets_avg < packets_max
    assert process_min < process_avg
    assert process_avg < process_max
    assert broker_min < broker_avg
    assert broker_avg < broker_max
    assert segment_min < segment_avg
    assert segment_avg < segment_max
  end

  test "per-stream profile summarizes direct packet substage totals" do
    camera = %Camera{
      name: "ingest_profile_direct_packet_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-direct-packet"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    put_ingest_profile_stats(camera, %{
      packetsTotal: 10,
      packetProcessNs: 1_000_000_000,
      directPacketTimestampFillNs: 1_000_000,
      directPacketWebrtcSampleNs: 2_000_000,
      directPacketTemplateRepairNs: 3_000_000,
      directPacketHeaderReadyCheckNs: 4_000_000,
      directPacketRotateCheckNs: 5_000_000,
      directPacketHevcProbeNs: 6_000_000
    })

    _first = IngestProfiler.profile(include_cpu: false, limit: 1)
    Process.sleep(5)

    put_ingest_profile_stats(camera, %{
      packetsTotal: 20,
      packetProcessNs: 2_000_000_000,
      directPacketTimestampFillNs: 11_000_000,
      directPacketWebrtcSampleNs: 22_000_000,
      directPacketTemplateRepairNs: 33_000_000,
      directPacketHeaderReadyCheckNs: 44_000_000,
      directPacketRotateCheckNs: 55_000_000,
      directPacketHevcProbeNs: 66_000_000
    })

    profile = IngestProfiler.profile(include_cpu: false, limit: 1)

    assert [%{directPacketTemplateRepairMsPerSecond: repair_ms_per_second}] = profile.streams
    assert repair_ms_per_second > 0
    assert profile.summary.totalDirectPacketTimestampFillMsPerSecond > 0
    assert profile.summary.totalDirectPacketWebrtcSampleMsPerSecond > 0
    assert profile.summary.totalDirectPacketTemplateRepairMsPerSecond > 0
    assert profile.summary.totalDirectPacketHeaderReadyCheckMsPerSecond > 0
    assert profile.summary.totalDirectPacketRotateCheckMsPerSecond > 0
    assert profile.summary.totalDirectPacketHevcProbeMsPerSecond > 0
    assert profile.summary.totalDirectPacketProcessResidualMsPerSecond > 0
  end

  test "summarizes recent native ingest starts from ffmpeg uptime" do
    cameras = [
      %Camera{
        name: "ingest_profile_recent_start_a_#{System.unique_integer([:positive])}",
        source: "rtsp://example.invalid/profile-recent-start-a"
      },
      %Camera{
        name: "ingest_profile_recent_start_b_#{System.unique_integer([:positive])}",
        source: "rtsp://example.invalid/profile-recent-start-b"
      }
    ]

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      Enum.each(cameras, &RuntimeState.clear_status(&1.name))
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: cameras} end)

    now = System.system_time(:second)

    RuntimeState.put_status(Enum.at(cameras, 0).name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      ffmpeg_started_at_unix: now - 30,
      ingest_stats: %{packetsTotal: 10}
    })

    RuntimeState.put_status(Enum.at(cameras, 1).name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      ffmpeg_started_at_unix: now - 600,
      ingest_stats: %{packetsTotal: 20}
    })

    profile = IngestProfiler.profile(include_cpu: false, limit: 1)

    assert profile.summary.recentFfmpegStarts1m == 1
    assert profile.summary.recentFfmpegStarts5m == 1
    assert profile.summary.recentFfmpegStarts15m == 2
    assert_in_delta profile.summary.ffmpegUptimeMinSeconds, 30, 2
    assert_in_delta profile.summary.ffmpegUptimeAvgSeconds, 315, 2
    assert_in_delta profile.summary.ffmpegUptimeMaxSeconds, 600, 2
  end

  test "can collect summary without per-stream proc cpu reads" do
    camera = %Camera{
      name: "ingest_profile_no_cpu_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-no-cpu"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      os_pid: String.to_integer(System.pid()),
      ingest_stats: %{packetsTotal: 10}
    })

    profile = IngestProfiler.profile(include_cpu: false)

    assert profile.summary.runningStreams == 1
    assert profile.summary.sampledCpuStreams == 0
    assert [%{cpuTimeJiffies: nil, sourceKind: "process"}] = profile.streams
  end

  test "sorts stream rows by stage pressure when per-stream CPU is unavailable" do
    low = %Camera{
      name: "ingest_profile_low_stage_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-low-stage"
    }

    high = %Camera{
      name: "ingest_profile_high_stage_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-high-stage"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(low.name)
      RuntimeState.clear_status(high.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [low, high]} end)

    RuntimeState.put_status(low.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_991,
      ingest_stats: %{packetsTotal: 100, packetProcessNs: 10_000_000}
    })

    RuntimeState.put_status(high.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_992,
      ingest_stats: %{packetsTotal: 10, packetProcessNs: 10_000_000}
    })

    _first = IngestProfiler.profile(include_cpu: false)
    Process.sleep(5)

    RuntimeState.put_status(low.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_991,
      ingest_stats: %{packetsTotal: 200, packetProcessNs: 20_000_000}
    })

    RuntimeState.put_status(high.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_992,
      ingest_stats: %{packetsTotal: 20, packetProcessNs: 250_000_000}
    })

    profile = IngestProfiler.profile(include_cpu: false)

    assert [%{name: first_name}, %{name: second_name}] = profile.streams
    assert first_name == high.name
    assert second_name == low.name
  end

  test "cached cpu mode reuses the last cpu summary without per-stream cpu reads" do
    camera = %Camera{
      name: "ingest_profile_cached_cpu_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-cached-cpu"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      os_pid: String.to_integer(System.pid()),
      ingest_stats: %{packetsTotal: 10}
    })

    :persistent_term.put({IngestProfiler, :usage_cpu_summary_cache}, %{
      collected_at_ms: System.monotonic_time(:millisecond),
      summary: %{
        sampledCpuStreams: 1,
        totalCpuPercent: 42.0,
        nativeThreadCpuPercent: 0,
        processCpuPercent: 42.0
      }
    })

    profile =
      IngestProfiler.profile(
        include_cpu: :cached,
        include_streams: false,
        cpu_sample_interval_ms: 60_000
      )

    assert profile.summary.runningStreams == 1
    assert profile.summary.sampledCpuStreams == 1
    assert profile.summary.totalCpuPercent == 42.0
    assert profile.summary.processCpuPercent == 42.0
  end

  test "cached cpu mode does not keep stale ingest CPU when no streams are running" do
    camera = %Camera{
      name: "ingest_profile_idle_cached_cpu_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-idle-cached-cpu"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    :persistent_term.put({IngestProfiler, :usage_cpu_summary_cache}, %{
      collected_at_ms: System.monotonic_time(:millisecond),
      summary: %{
        sampledCpuStreams: 1157,
        totalCpuPercent: 635.12,
        nativeThreadCpuPercent: 635.12,
        processCpuPercent: 0
      }
    })

    profile =
      IngestProfiler.profile(
        include_cpu: :cached,
        include_streams: false,
        cpu_sample_interval_ms: 60_000
      )

    assert profile.summary.runningStreams == 0
    assert profile.summary.sampledCpuStreams == 0
    assert profile.summary.totalCpuPercent == 0
    assert profile.summary.nativeThreadCpuPercent == 0

    assert %{
             summary: %{
               sampledCpuStreams: 0,
               totalCpuPercent: 0,
               nativeThreadCpuPercent: 0
             }
           } = :persistent_term.get({IngestProfiler, :usage_cpu_summary_cache})
  end

  test "aggregate cpu mode keeps cached CPU summary when native task scan is transiently empty" do
    camera = %Camera{
      name: "ingest_profile_empty_native_scan_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-empty-native-scan"
    }

    old_config = Store.get()

    previous_aggregate = %{
      thread_count: 10,
      cpu_time_jiffies: 100_000,
      collected_at_ms: System.monotonic_time(:millisecond) - 60_000,
      aggregate_total: 1_000_000
    }

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_997,
      native_thread_name: "dvr:test-empty-scan",
      ingest_stats: %{packetsTotal: 10}
    })

    :persistent_term.put({IngestProfiler, :usage_aggregate_cpu_cache}, previous_aggregate)

    :persistent_term.put({IngestProfiler, :usage_cpu_summary_cache}, %{
      collected_at_ms: System.monotonic_time(:millisecond) - 60_000,
      summary: %{
        sampledCpuStreams: 10,
        totalCpuPercent: 12.34,
        nativeThreadCpuPercent: 12.34,
        processCpuPercent: 0
      }
    })

    profile = IngestProfiler.profile(include_cpu: :aggregate, include_streams: false)

    assert profile.summary.runningStreams == 1
    assert profile.summary.sampledCpuStreams == 10
    assert profile.summary.totalCpuPercent == 12.34
    assert profile.summary.nativeThreadCpuPercent == 12.34

    assert :persistent_term.get({IngestProfiler, :usage_aggregate_cpu_cache}) ==
             previous_aggregate
  end

  test "aggregate cpu mode resets cached CPU summary when native tasks and streams are gone" do
    camera = %Camera{
      name: "ingest_profile_idle_aggregate_cpu_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-idle-aggregate-cpu"
    }

    old_config = Store.get()

    previous_aggregate = %{
      thread_count: 10,
      cpu_time_jiffies: 100_000,
      collected_at_ms: System.monotonic_time(:millisecond) - 60_000,
      aggregate_total: 1_000_000
    }

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)
    :persistent_term.put({IngestProfiler, :usage_aggregate_cpu_cache}, previous_aggregate)

    :persistent_term.put({IngestProfiler, :usage_cpu_summary_cache}, %{
      collected_at_ms: System.monotonic_time(:millisecond) - 60_000,
      summary: %{
        sampledCpuStreams: 10,
        totalCpuPercent: 12.34,
        nativeThreadCpuPercent: 12.34,
        processCpuPercent: 0
      }
    })

    profile = IngestProfiler.profile(include_cpu: :aggregate, include_streams: false)

    assert profile.summary.runningStreams == 0
    assert profile.summary.sampledCpuStreams == 0
    assert profile.summary.totalCpuPercent == 0
    assert profile.summary.nativeThreadCpuPercent == 0
  end

  test "aggregate cpu mode does not report a false zero before a valid CPU delta" do
    camera = %Camera{
      name: "ingest_profile_no_previous_aggregate_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-no-previous-aggregate"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_996,
      native_thread_name: "dvr:test-no-previous-aggregate",
      ingest_stats: %{packetsTotal: 10}
    })

    profile = IngestProfiler.profile(include_cpu: :aggregate, include_streams: false)

    assert profile.summary.runningStreams == 1
    assert is_nil(profile.summary.totalCpuPercent)
    assert is_nil(profile.summary.nativeThreadCpuPercent)
    refute :persistent_term.get({IngestProfiler, :usage_cpu_summary_cache}, nil)
  end

  test "aggregate cpu mode reuses cached CPU summary when aggregate delta is invalid" do
    camera = %Camera{
      name: "ingest_profile_invalid_delta_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-invalid-delta"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_995,
      native_thread_name: "dvr:test-invalid-delta",
      ingest_stats: %{packetsTotal: 10}
    })

    cached_summary = %{
      sampledCpuStreams: 10,
      totalCpuPercent: 12.34,
      nativeThreadCpuPercent: 12.34,
      processCpuPercent: 0
    }

    :persistent_term.put({IngestProfiler, :usage_cpu_summary_cache}, %{
      collected_at_ms: System.monotonic_time(:millisecond) - 60_000,
      summary: cached_summary
    })

    :persistent_term.put({IngestProfiler, :usage_aggregate_cpu_cache}, %{
      thread_count: 10,
      cpu_time_jiffies: 100_000,
      collected_at_ms: System.monotonic_time(:millisecond) - 60_000,
      aggregate_total: 9_999_999_999_999
    })

    profile = IngestProfiler.profile(include_cpu: :aggregate, include_streams: false)

    assert profile.summary.runningStreams == 1
    assert profile.summary.totalCpuPercent == 12.34
    assert profile.summary.nativeThreadCpuPercent == 12.34
    assert profile.summary.sampledCpuStreams == 10
  end

  test "aggregate cpu mode reuses cached CPU summary when previous aggregate sample is too recent" do
    camera = %Camera{
      name: "ingest_profile_recent_aggregate_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile-recent-aggregate"
    }

    old_config = Store.get()
    now_ms = System.monotonic_time(:millisecond)

    previous_aggregate = %{
      thread_count: 10,
      cpu_time_jiffies: 100_000,
      by_tid: %{101 => 10_000},
      collected_at_ms: now_ms,
      aggregate_total: 1_000_000
    }

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
      :persistent_term.erase({IngestProfiler, :usage_cache})
      :persistent_term.erase({IngestProfiler, :usage_no_cpu_cache})
      :persistent_term.erase({IngestProfiler, :usage_cpu_summary_cache})
      :persistent_term.erase({IngestProfiler, :usage_aggregate_cpu_cache})
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_994,
      native_thread_name: "dvr:test-recent-aggregate",
      ingest_stats: %{packetsTotal: 10}
    })

    cached_summary = %{
      sampledCpuStreams: 10,
      totalCpuPercent: 23.45,
      nativeThreadCpuPercent: 23.45,
      processCpuPercent: 0
    }

    :persistent_term.put({IngestProfiler, :usage_cpu_summary_cache}, %{
      collected_at_ms: now_ms - 60_000,
      summary: cached_summary
    })

    :persistent_term.put({IngestProfiler, :usage_aggregate_cpu_cache}, previous_aggregate)

    profile = IngestProfiler.profile(include_cpu: :aggregate, include_streams: false)

    assert profile.summary.runningStreams == 1
    assert profile.summary.totalCpuPercent == 23.45
    assert profile.summary.nativeThreadCpuPercent == 23.45
    assert profile.summary.sampledCpuStreams == 10

    assert :persistent_term.get({IngestProfiler, :usage_aggregate_cpu_cache}) ==
             previous_aggregate
  end

  test "aggregate native CPU sums positive per-thread deltas when the active thread set changes" do
    previous_sample = %{
      thread_count: 2,
      cpu_time_jiffies: 1_100,
      by_tid: %{101 => 100, 102 => 1_000}
    }

    current_sample = %{
      thread_count: 2,
      cpu_time_jiffies: 160,
      by_tid: %{101 => 130, 103 => 30}
    }

    assert IngestProfiler.native_thread_cpu_percent_for_test(
             current_sample,
             previous_sample,
             2_000,
             1_000,
             4
           ) == 12.0

    assert is_nil(
             IngestProfiler.native_thread_cpu_percent_for_test(
               %{thread_count: 1, cpu_time_jiffies: 10, by_tid: %{201 => 10}},
               previous_sample,
               2_000,
               1_000,
               4
             )
           )
  end

  test "aggregate native CPU treats matched zero delta as invalid" do
    previous_sample = %{
      thread_count: 2,
      cpu_time_jiffies: 1_100,
      by_tid: %{101 => 100, 102 => 1_000}
    }

    current_sample = %{
      thread_count: 2,
      cpu_time_jiffies: 1_100,
      by_tid: %{101 => 100, 102 => 1_000}
    }

    assert is_nil(
             IngestProfiler.native_thread_cpu_percent_for_test(
               current_sample,
               previous_sample,
               2_000,
               1_000,
               4
             )
           )
  end

  defp put_ingest_profile_stats(%Camera{} = camera, stats) do
    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_900 + :erlang.phash2(camera.name, 99),
      native_thread_name: "dvr:test-stats",
      ingest_stats: stats
    })
  end
end
