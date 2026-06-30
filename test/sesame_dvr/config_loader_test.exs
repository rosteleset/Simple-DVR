defmodule SesameDvr.Config.LoaderTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Loader
  alias SesameDvr.Config.Writer

  test "defaults to ffmpeg_nif ingest producer" do
    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "cameras" => [
          %{
            "name" => "cam1",
            "source" => "rtsp://example.invalid"
          }
        ]
      })
    )

    assert {:ok, config} = Loader.load(path)
    assert config.ingest_producer == "ffmpeg_nif"
    assert config.interface_language == "ru"
    assert config.storage.mode == "single_volume"
    assert [%{id: "default", root: "/var/dvr"}] = config.storage.volumes
    assert [%{ingest_producer: nil}] = config.cameras

    File.rm(path)
  end

  test "normalizes ffmpeg_nif ingest producer" do
    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "ingestProducer" => "ffmpeg_nif",
        "cameras" => [
          %{
            "name" => "cam1",
            "source" => "rtsp://example.invalid",
            "ingestProducer" => "ffmpeg-nif"
          }
        ]
      })
    )

    assert {:ok, config} = Loader.load(path)
    assert config.ingest_producer == "ffmpeg_nif"
    assert [%{ingest_producer: "ffmpeg_nif"}] = config.cameras

    File.rm(path)
  end

  test "rejects removed ffmpeg_cli ingest producer alias" do
    assert {:error, :invalid_ingest_producer} =
             Loader.from_map(%{"ingestProducer" => "ffmpeg_cli", "cameras" => []})

    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "ingestProducer" => "ffmpeg_nif",
        "cameras" => [
          %{
            "name" => "cam1",
            "source" => "rtsp://example.invalid",
            "ingestProducer" => "ffmpeg-cli"
          }
        ]
      })
    )

    assert {:error, {:invalid_camera, 0, :invalid_ingest_producer}} = Loader.load(path)

    File.rm(path)
  end

  test "loads management token hash" do
    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "managementTokenHash" => "pbkdf2_sha256$1$c2FsdA$dmFsdWU"
      })
    )

    assert {:ok, config} = Loader.load(path)
    assert config.management_token_hash == "pbkdf2_sha256$1$c2FsdA$dmFsdWU"

    File.rm(path)
  end

  test "loads metrics auth config and hashes plain metrics secrets" do
    assert {:ok, config} =
             Loader.from_map(%{
               "metricsAuthMode" => "basic",
               "metricsBasicUsername" => "prometheus",
               "metricsBasicPassword" => "basic-secret",
               "metricsBearerToken" => "bearer-secret"
             })

    assert config.metrics_auth_mode == "basic"
    assert config.metrics_basic_username == "prometheus"

    assert SesameDvr.Web.AdminPassword.verify_password(
             "basic-secret",
             config.metrics_basic_password_hash
           )

    assert SesameDvr.Web.ManagementToken.verify_token(
             "bearer-secret",
             config.metrics_bearer_token_hash
           )
  end

  test "loads disabled metrics endpoint mode" do
    assert {:ok, config} = Loader.from_map(%{"metricsAuthMode" => "disabled"})

    assert config.metrics_auth_mode == "disabled"
  end

  test "rejects camera names with slash" do
    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "cameras" => [
          %{
            "name" => "building/floor1",
            "source" => "rtsp://example.invalid"
          }
        ]
      })
    )

    assert {:error, {:invalid_camera, 0, :invalid_name}} = Loader.load(path)

    File.rm(path)
  end

  test "accepts camera names with dots" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "camera.test-1",
                   "source" => "rtsp://example.invalid"
                 }
               ]
             })

    assert [%{name: "camera.test-1"}] = config.cameras
  end

  test "rejects camera names unsafe for nginx path segments" do
    for name <- [
          "cam 1",
          "cam%31",
          "cam?1",
          "cam#1",
          "_hidden",
          String.duplicate("a", 129)
        ] do
      assert {:error, {:invalid_camera, 0, :invalid_name}} =
               Loader.from_map(%{
                 "cameras" => [
                   %{
                     "name" => name,
                     "source" => "rtsp://example.invalid"
                   }
                 ]
               })
    end
  end

  test "loads unicode stream names from existing configs" do
    refute Config.valid_stream_name?("Тест1")
    assert Config.legacy_valid_stream_name?("Тест1")

    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "Тест1",
                   "source" => "rtsp://example.invalid/main"
                 }
               ],
               "multiBitrateStreams" => [
                 %{
                   "name" => "авто",
                   "variants" => [%{"name" => "основной", "streamName" => "Тест1"}]
                 }
               ]
             })

    assert [%{name: "Тест1"}] = config.cameras

    assert [
             %{
               name: "авто",
               variants: [%{name: "основной", stream_name: "Тест1"}]
             }
           ] = config.multi_bitrate_streams
  end

  test "loads and writes human-readable display names" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "cam1",
                   "displayName" => "Камера у входа",
                   "source" => "rtsp://example.invalid/main"
                 }
               ],
               "multiBitrateStreams" => [
                 %{
                   "name" => "cam-auto",
                   "displayName" => "Авто качество",
                   "variants" => [%{"name" => "main", "streamName" => "cam1"}]
                 }
               ]
             })

    assert [%{display_name: "Камера у входа"}] = config.cameras
    assert [%{display_name: "Авто качество"}] = config.multi_bitrate_streams

    assert %{
             "cameras" => [%{"displayName" => "Камера у входа"}],
             "multiBitrateStreams" => [%{"displayName" => "Авто качество"}]
           } = Writer.to_map(config)
  end

  test "loads failover master peer url and repair settings" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "cam1",
                   "source" => "rtsp://example.invalid/main",
                   "failover" => %{
                     "mode" => "master",
                     "peerUrl" =>
                       "https://backup.example.invalid:8443/api/failover/streams/cam1-backup?token=secret",
                     "repair" => %{
                       "enabled" => true,
                       "pollIntervalSec" => 120,
                       "lookbackHours" => 48,
                       "maxBandwidthBytesPerSec" => 1_048_576,
                       "maxConcurrentDownloads" => 2,
                       "deleteOnBackup" => true,
                       "deleteGraceSec" => 600
                     }
                   }
                 }
               ]
             })

    assert [
             %{
               failover: %{
                 mode: "master",
                 peer_url:
                   "https://backup.example.invalid:8443/api/failover/streams/cam1-backup?token=secret",
                 repair_enabled: true,
                 repair_poll_interval_sec: 120,
                 repair_lookback_hours: 48,
                 repair_max_bandwidth_bytes_per_sec: 1_048_576,
                 repair_delete_on_backup: true,
                 repair_delete_grace_sec: 600,
                 max_repair_concurrency: 2
               }
             }
           ] = config.cameras
  end

  test "loads disabled backup failover stream without hot buffer" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "cam1-backup",
                   "enabled" => false,
                   "source" => "rtsp://example.invalid/main",
                   "failover" => %{
                     "mode" => "backup",
                     "peerUrl" =>
                       "https://master.example.invalid:8443/api/failover/streams/cam1?token=secret",
                     "failureThreshold" => 2,
                     "recoveryThreshold" => 5,
                     "recoveryMinStableSec" => 20,
                     "masterFreshSegmentMaxAgeSec" => 15,
                     "failoverStopDelaySec" => 30
                   }
                 }
               ]
             })

    assert [
             %{
               enabled: false,
               failover: %{
                 mode: "backup",
                 failure_threshold: 2,
                 recovery_threshold: 5,
                 stable_recovery_duration_sec: 20,
                 master_fresh_segment_max_age_sec: 15,
                 failover_stop_delay_sec: 30
               }
             }
           ] = config.cameras
  end

  test "loads backup failover hot buffer settings" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "cam1-backup",
                   "enabled" => true,
                   "source" => "rtsp://example.invalid/main",
                   "failover" => %{
                     "mode" => "backup",
                     "peerUrl" =>
                       "https://master.example.invalid:8443/api/failover/streams/cam1?token=secret",
                     "hotBuffer" => %{
                       "enabled" => true,
                       "durationSec" => 180,
                       "maxBytes" => 104_857_600
                     }
                   }
                 }
               ]
             })

    assert [
             %{
               enabled: true,
               failover: %{
                 mode: "backup",
                 hot_buffer_enabled: true,
                 hot_buffer_duration_sec: 180,
                 hot_buffer_max_bytes: 104_857_600
               }
             }
           ] = config.cameras
  end

  test "rejects enabled backup failover stream without hot buffer" do
    assert {:error,
            {:invalid_camera, 0, :failover_backup_requires_disabled_stream_when_hot_buffer_off}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "cam1-backup",
                   "source" => "rtsp://example.invalid/main",
                   "failover" => %{
                     "mode" => "backup",
                     "peerUrl" =>
                       "https://master.example.invalid:8443/api/failover/streams/cam1?token=secret"
                   }
                 }
               ]
             })
  end

  test "rejects failover peer self reference" do
    assert {:error, {:invalid_camera, 0, :failover_peer_stream_self_reference}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "cam1",
                   "source" => "rtsp://example.invalid/main",
                   "failover" => %{
                     "mode" => "master",
                     "peerUrl" => "https://peer.example.invalid/api/failover/streams/cam1"
                   }
                 }
               ]
             })
  end

  test "loads static JPEG image stream config" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "static-cam",
                   "sourceType" => "image",
                   "source" => "/var/dvr/static-sources/static-cam.jpg"
                 }
               ]
             })

    assert [
             %{
               name: "static-cam",
               source_type: "image",
               source: "/var/dvr/static-sources/static-cam.jpg",
               archive_enabled: false,
               push: nil
             }
           ] = config.cameras
  end

  test "loads looped video file stream config" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "video-cam",
                   "sourceType" => "video_file",
                   "source" => "/var/dvr/static-sources/video-cam.loop.mp4",
                   "archiveEnabled" => true,
                   "eventArchiveRetentionEnabled" => true,
                   "timelapseEnabled" => true
                 }
               ]
             })

    assert [
             %{
               name: "video-cam",
               source_type: "video_file",
               source: "/var/dvr/static-sources/video-cam.loop.mp4",
               archive_enabled: false,
               event_archive_retention_enabled: false,
               timelapse_enabled: false,
               push: nil
             }
           ] = config.cameras
  end

  test "loads UDP multicast stream config" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "multicast-cam",
                   "sourceType" => "udp_multicast",
                   "source" =>
                     "udp://@239.10.10.10:5000?localaddr=192.168.0.1&overrun_nonfatal=1&fifo_size=5000000"
                 }
               ]
             })

    assert [
             %{
               name: "multicast-cam",
               source_type: "udp_multicast",
               source:
                 "udp://@239.10.10.10:5000?localaddr=192.168.0.1&overrun_nonfatal=1&fifo_size=5000000",
               archive_enabled: true,
               push: nil
             }
           ] = config.cameras
  end

  test "loads HLS passthrough stream config" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "raw-hls-cam",
                   "sourceType" => "hls_passthrough",
                   "source" => "hls://example.invalid/live/index.m3u8",
                   "fallbackSource" => "hls://backup.example.invalid/live/index.m3u8",
                   "timelapseEnabled" => true,
                   "eventArchiveRetentionEnabled" => true
                 }
               ]
             })

    assert [
             %{
               name: "raw-hls-cam",
               source_type: "hls_passthrough",
               source: "https://example.invalid/live/index.m3u8",
               fallback_source: "https://backup.example.invalid/live/index.m3u8",
               archive_enabled: true,
               timelapse_enabled: false,
               event_archive_retention_enabled: false,
               push: nil
             }
           ] = config.cameras
  end

  test "loads UDP multicast passthrough stream config" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "udp-ts-cam",
                   "sourceType" => "udp_multicast_passthrough",
                   "source" => "udp://@239.10.10.10:5000",
                   "timelapseEnabled" => true,
                   "eventArchiveRetentionEnabled" => true
                 }
               ]
             })

    assert [
             %{
               name: "udp-ts-cam",
               source_type: "udp_multicast_passthrough",
               source: "udp://@239.10.10.10:5000",
               archive_enabled: true,
               timelapse_enabled: false,
               event_archive_retention_enabled: false,
               push: nil
             }
           ] = config.cameras
  end

  test "loads fallback source for direct RTSP or HTTP stream config" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "fallback-cam",
                   "source" => "rtsp://primary.example.invalid/stream",
                   "fallbackSource" => "https://backup.example.invalid/live.m3u8"
                 }
               ]
             })

    assert [
             %{
               name: "fallback-cam",
               source_type: "direct",
               source: "rtsp://primary.example.invalid/stream",
               fallback_source: "https://backup.example.invalid/live.m3u8"
             }
           ] = config.cameras
  end

  test "normalizes hls source aliases to https for direct streams" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "hls-cam",
                   "source" => "hls://primary.example.invalid/live.m3u8",
                   "fallbackSource" => "HLS://backup.example.invalid/live.m3u8"
                 }
               ]
             })

    assert [
             %{
               name: "hls-cam",
               source_type: "direct",
               source: "https://primary.example.invalid/live.m3u8",
               fallback_source: "https://backup.example.invalid/live.m3u8"
             }
           ] = config.cameras
  end

  test "loads typed fallback sources for any primary source type" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "multicast-cam",
                   "sourceType" => "udp_multicast",
                   "source" => "udp://@239.10.10.10:5000",
                   "fallbackSources" => [
                     %{
                       "id" => "backup-rtsp",
                       "label" => "backup RTSP",
                       "sourceType" => "direct",
                       "source" => "rtsp://backup.example.invalid/stream",
                       "switchAfterInputAbsentSec" => 12,
                       "switchAfterVideoAbsentSec" => 18
                     },
                     %{
                       "sourceType" => "hls_passthrough",
                       "source" => "hls://backup.example.invalid/live/index.m3u8"
                     },
                     %{
                       "sourceType" => "udp_multicast_passthrough",
                       "source" => "udp://@239.10.10.11:5000"
                     },
                     %{
                       "sourceType" => "push",
                       "source" => "push://fallback-push"
                     },
                     %{
                       "sourceType" => "video_file",
                       "source" => "/var/dvr/static-sources/backup.loop.mp4"
                     }
                   ]
                 }
               ]
             })

    assert [
             %{
               source_type: "udp_multicast",
               fallback_source: nil,
               fallback_sources: [
                 %{
                   id: "backup-rtsp",
                   label: "backup RTSP",
                   source_type: "direct",
                   source: "rtsp://backup.example.invalid/stream",
                   push: nil,
                   switch_after_input_absent_sec: 12,
                   switch_after_video_absent_sec: 18
                 },
                 %{
                   source_type: "hls_passthrough",
                   source: "https://backup.example.invalid/live/index.m3u8",
                   push: nil,
                   switch_after_input_absent_sec: 10,
                   switch_after_video_absent_sec: 20
                 },
                 %{
                   source_type: "udp_multicast_passthrough",
                   source: "udp://@239.10.10.11:5000",
                   push: nil
                 },
                 %{
                   source_type: "push",
                   source: "push://fallback-push",
                   push: %{publisher_kind: "external", stream_name: "fallback-push"}
                 },
                 %{
                   source_type: "video_file",
                   source: "/var/dvr/static-sources/backup.loop.mp4",
                   push: nil
                 }
               ]
             }
           ] = config.cameras
  end

  test "rejects invalid typed fallback source" do
    assert {:error,
            {:invalid_camera, 0, {:invalid_fallback_source, 0, :invalid_hls_passthrough_source}}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "raw-hls-cam",
                   "sourceType" => "hls_passthrough",
                   "source" => "https://primary.example.invalid/live.m3u8",
                   "fallbackSources" => [
                     %{
                       "sourceType" => "hls_passthrough",
                       "source" => "rtsp://backup.example.invalid/stream"
                     }
                   ]
                 }
               ]
             })
  end

  test "rejects invalid fallback source switch thresholds" do
    assert {:error,
            {:invalid_camera, 0,
             {:invalid_fallback_source, 0, :invalid_fallback_switch_after_input_absent_sec}}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "raw-rtsp-cam",
                   "source" => "rtsp://primary.example.invalid/stream",
                   "fallbackSources" => [
                     %{
                       "source" => "rtsp://backup.example.invalid/stream",
                       "switchAfterInputAbsentSec" => 0
                     }
                   ]
                 }
               ]
             })
  end

  test "rejects UDP multicast stream config with unicast address" do
    assert {:error, {:invalid_camera, 0, :invalid_udp_multicast_source}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "bad-multicast-cam",
                   "sourceType" => "udp_multicast",
                   "source" => "udp://192.168.8.10:5000"
                 }
               ]
             })
  end

  test "rejects HLS passthrough stream config with non HTTP source" do
    assert {:error, {:invalid_camera, 0, :invalid_hls_passthrough_source}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "bad-raw-hls-cam",
                   "sourceType" => "hls_passthrough",
                   "source" => "rtsp://example.invalid/live"
                 }
               ]
             })
  end

  test "rejects UDP multicast passthrough stream config with unicast address" do
    assert {:error, {:invalid_camera, 0, :invalid_udp_multicast_passthrough_source}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "bad-udp-ts-cam",
                   "sourceType" => "udp_multicast_passthrough",
                   "source" => "udp://192.168.8.10:5000"
                 }
               ]
             })
  end

  test "loads multibitrate streams in the shared playback namespace" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{"name" => "cam-main", "source" => "rtsp://example.invalid/main"},
                 %{"name" => "cam-sub", "source" => "rtsp://example.invalid/sub"}
               ],
               "multiBitrateStreams" => [
                 %{
                   "name" => "cam-auto",
                   "authMode" => "static",
                   "authToken" => "group-token",
                   "variants" => [
                     %{
                       "name" => "main",
                       "streamName" => "cam-main",
                       "bandwidth" => 4_000_000,
                       "resolution" => "1920x1080"
                     },
                     %{
                       "name" => "sub",
                       "stream" => "cam-sub",
                       "averageBandwidth" => 450_000,
                       "frameRate" => "12.5"
                     }
                   ]
                 }
               ]
             })

    assert [
             %{
               name: "cam-auto",
               auth_mode: "static",
               auth_token: "group-token",
               variants: [
                 %{name: "main", stream_name: "cam-main", bandwidth: 4_000_000},
                 %{name: "sub", stream_name: "cam-sub", average_bandwidth: 450_000}
               ]
             }
           ] = config.multi_bitrate_streams

    assert %{"multiBitrateStreams" => [%{"name" => "cam-auto"}]} = Writer.to_map(config)
  end

  test "rejects multibitrate streams that collide with canonical stream names" do
    assert {:error, :duplicate_playback_stream_name} =
             Loader.from_map(%{
               "cameras" => [%{"name" => "cam1", "source" => "rtsp://example.invalid/main"}],
               "multiBitrateStreams" => [
                 %{
                   "name" => "cam1",
                   "variants" => [%{"name" => "main", "streamName" => "cam1"}]
                 }
               ]
             })
  end

  test "rejects multibitrate variants that reference unknown canonical streams" do
    assert {:error, {:unknown_variant_stream, "cam-auto", "missing-cam"}} =
             Loader.from_map(%{
               "cameras" => [%{"name" => "cam1", "source" => "rtsp://example.invalid/main"}],
               "multiBitrateStreams" => [
                 %{
                   "name" => "cam-auto",
                   "variants" => [%{"name" => "main", "streamName" => "missing-cam"}]
                 }
               ]
             })
  end

  test "rejects unsafe multibitrate stream and variant names" do
    assert {:error, {:invalid_multi_bitrate_stream, 0, :invalid_name}} =
             Loader.from_map(%{
               "cameras" => [%{"name" => "cam1", "source" => "rtsp://example.invalid/main"}],
               "multiBitrateStreams" => [
                 %{
                   "name" => "cam auto",
                   "variants" => [%{"name" => "main", "streamName" => "cam1"}]
                 }
               ]
             })

    assert {:error, {:invalid_multi_bitrate_stream, 0, {:invalid_variant, 0, :invalid_name}}} =
             Loader.from_map(%{
               "cameras" => [%{"name" => "cam1", "source" => "rtsp://example.invalid/main"}],
               "multiBitrateStreams" => [
                 %{
                   "name" => "cam-auto",
                   "variants" => [%{"name" => "main stream", "streamName" => "cam1"}]
                 }
               ]
             })
  end

  test "loads edge agents and push stream config" do
    assert {:ok, config} =
             Loader.from_map(%{
               "agents" => [
                 %{
                   "id" => "agt-nanopi-1",
                   "name" => "NanoPi 1",
                   "enabled" => true,
                   "passwordHash" => "pbkdf2_sha256$1$c2FsdA$dmFsdWU",
                   "secretHash" => "pbkdf2_sha256$1$c2FsdA$dmFsdWU",
                   "version" => "0.1.0",
                   "capabilities" => ["rtmp_push", "onvif_events"]
                 }
               ],
               "agentCameras" => [
                 %{
                   "agentId" => "agt-nanopi-1",
                   "agentCameraId" => "front-yard",
                   "name" => "Front yard",
                   "sourceKind" => "rtsp",
                   "rtspUrlRedacted" => "rtsp://camera.local/..."
                 }
               ],
               "cameras" => [
                 %{
                   "name" => "agent-front-yard",
                   "sourceType" => "push",
                   "push" => %{
                     "transport" => "rtmp",
                     "publisherKind" => "agent",
                     "streamName" => "agent-front-yard",
                     "agentId" => "agt-nanopi-1",
                     "agentCameraId" => "front-yard",
                     "requested" => true,
                     "onvifEventsRequested" => true
                   }
                 }
               ]
             })

    assert [%{id: "agt-nanopi-1", capabilities: ["rtmp_push", "onvif_events"]}] = config.agents

    assert [
             %{
               agent_id: "agt-nanopi-1",
               agent_camera_id: "front-yard",
               rtsp_url_redacted: "rtsp://camera.local/..."
             }
           ] = config.agent_cameras

    assert [
             %{
               source: "push://agent-front-yard",
               source_type: "push",
               push: %{
                 transport: "rtmp",
                 publisher_kind: "agent",
                 agent_id: "agt-nanopi-1",
                 agent_camera_id: "front-yard",
                 requested: true,
                 onvif_events_requested: true
               }
             }
           ] = config.cameras
  end

  test "rejects push cameras without agent binding" do
    assert {:error, {:invalid_camera, 0, :missing_push_agent_id}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "agent-front-yard",
                   "sourceType" => "push",
                   "push" => %{
                     "transport" => "rtmp",
                     "publisherKind" => "agent",
                     "streamName" => "agent-front-yard"
                   }
                 }
               ]
             })
  end

  test "loads SRT push transport" do
    assert {:ok, config} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "srt-push",
                   "sourceType" => "push",
                   "push" => %{
                     "transport" => "srt",
                     "publisherKind" => "external",
                     "streamName" => "srt-push"
                   }
                 }
               ]
             })

    assert [%{source: "push://srt-push", push: %{transport: "srt"}}] = config.cameras
  end

  test "rejects unknown playback auth mode" do
    assert {:error, {:invalid_camera, 0, :invalid_auth_mode}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "cam1",
                   "source" => "rtsp://example.invalid",
                   "authMode" => "surprise"
                 }
               ]
             })
  end

  test "loads canonical stream and onvif config fields" do
    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "dvrRoot" => "/var/custom",
        "previewEnabled" => false,
        "previewMp4CacheEnabled" => false,
        "previewJpegEnabled" => true,
        "previewJpegScale" => "720p",
        "previewMinIntervalMs" => 45_000,
        "ffprobeMaxConcurrency" => 4,
        "onvifEventPullIntervalMs" => 7_000,
        "eventArchivePaddingBeforeMs" => 8_000,
        "eventArchivePaddingAfterMs" => 12_000,
        "segmentDuration" => 6,
        "liveWindow" => 10,
        "ingestProducer" => "ffmpeg_nif",
        "interfaceLanguage" => "en",
        "membraneStorage" => "blackhole",
        "membraneH265RepeatParameterSets" => false,
        legacy_key("MirrorEnabled") => true,
        legacy_key("PruneMirroredLegacyEnabled") => true,
        legacy_key("PruneMirroredLegacyMinAgeSeconds") => 120,
        "archiveStaleRestartEnabled" => false,
        "archiveStaleRestartAfterSeconds" => 180,
        "authBackendUrl" => "https://auth.example.test/play",
        "whepExternalBaseUrl" => "https://whep.example.test/dvr",
        "webrtcUdpPortRange" => "40000-40100",
        "onvifDevices" => [
          %{
            "host" => "CAMERA-1.local",
            "port" => "8899",
            "path" => "onvif/device_service",
            "username" => "admin",
            "password" => "secret",
            "manufacturer" => "Acme",
            "model" => "Door",
            "capabilities" => %{
              "media" => %{"available" => true, "xaddr" => "http://camera-1.local/onvif/media"}
            },
            "capabilitiesStatus" => "ok",
            "capabilitiesCheckedAt" => "2026-05-01T12:00:00Z",
            "eventsEnabled" => true,
            "eventsRetentionDays" => "3d",
            "eventsPullIntervalMs" => "10000"
          },
          %{
            "host" => "camera-1.local",
            "port" => 8899,
            "path" => "/onvif/device_service",
            "username" => "admin",
            "password" => "secret"
          }
        ],
        "cameras" => [
          %{
            "name" => "cam1",
            "source" => "rtsp://camera-source",
            "retentionDays" => "3d",
            "eventArchiveRetentionEnabled" => true,
            "eventArchiveMaxBytes" => 10_485_760,
            "eventArchiveMaxDuration" => "12h",
            "eventArchiveMaxAge" => "7d",
            "eventArchivePaddingBeforeMs" => 3_000,
            "eventArchivePaddingAfterMs" => 9_000,
            "timelapseEnabled" => true,
            "timelapseFramesPerHour" => 120,
            "timelapseRetentionDays" => "6h",
            "timelapsePlaybackFps" => 30,
            "disableAudio" => true,
            "webrtcFastStart" => true,
            "audioCodec" => "aac",
            "directArchiveVideoTimelineRepairMode" => "off"
          },
          %{
            "name" => "cam2",
            "source" => "https://example.invalid/video.ts",
            "enabled" => false,
            "archiveEnabled" => false,
            "retentionDays" => "6h",
            "authMode" => "static",
            "authToken" => "secret-token",
            "audioArgs" => ["-an"],
            "ffmpegInputArgs" => ["-re"],
            "ffmpegArgs" => ["-bsf:v", "dump_extra"],
            "rtmpPushUrl" => "rtmp://127.0.0.1/live/cam2",
            "ingestProducer" => "ffmpeg_nif",
            "membraneStorage" => "archive",
            "membraneH265RepeatParameterSets" => true,
            legacy_key("MirrorEnabled") => false
          },
          %{
            "name" => "cam.with.dot",
            "source" => "rtsp://example.invalid/minute-retention",
            "retentionDays" => "180m",
            "rtmpPushUrl" => "rtmp://127.0.0.1/live/cam.with.dot"
          }
        ]
      })
    )

    assert {:ok, config} = Loader.load(path)
    assert config.dvr_root == "/var/custom"
    assert Config.segments_root(config) == "/var/custom/segments"
    assert Enum.at(config.cameras, 0).webrtc_fast_start == true
    assert Enum.at(config.cameras, 1).webrtc_fast_start == false
    assert config.preview_enabled == false
    assert config.preview_mp4_cache_enabled == false
    assert config.preview_jpeg_enabled == true
    assert config.preview_jpeg_scale == "720p"
    assert config.preview_min_interval_ms == 45_000
    assert config.ffprobe_max_concurrency == 4
    assert config.onvif_event_pull_interval_ms == 7_000
    assert config.event_archive_padding_before_ms == 8_000
    assert config.event_archive_padding_after_ms == 12_000
    assert config.segment_duration == 6
    assert config.live_window == 10
    assert config.ingest_producer == "ffmpeg_nif"
    assert config.interface_language == "en"
    refute Map.has_key?(Map.from_struct(config), :rtmp_push_enabled)
    refute Map.has_key?(Map.from_struct(config), :removed_archive_mirror_enabled)
    assert config.archive_stale_restart_enabled == false
    assert config.archive_stale_restart_after_seconds == 180
    assert config.auth_backend_url == "https://auth.example.test/play"
    assert config.whep_external_base_url == "https://whep.example.test/dvr"
    assert config.webrtc_udp_port_range == {40_000, 40_100}

    assert [
             %{
               event_archive_retention_enabled: true,
               event_archive_max_bytes: 10_485_760,
               event_archive_max_duration: "12h",
               event_archive_max_age: "7d",
               event_archive_padding_before_ms: 3_000,
               event_archive_padding_after_ms: 9_000
             },
             _,
             _
           ] = config.cameras

    assert [
             %{
               id: id,
               host: "camera-1.local",
               port: 8899,
               path: "/onvif/device_service",
               username: "admin",
               password: "secret",
               manufacturer: "Acme",
               model: "Door",
               capabilities: %{
                 "media" => %{"available" => true, "xaddr" => "http://camera-1.local/onvif/media"}
               },
               capabilities_status: "ok",
               capabilities_checked_at: "2026-05-01T12:00:00Z",
               events_enabled: true,
               events_retention_days: 3,
               events_pull_interval_ms: 10_000
             }
           ] = config.onvif_devices

    assert is_binary(id)
    assert Enum.at(config.cameras, 0).source == "rtsp://camera-source"
    assert Enum.at(config.cameras, 0).enabled == true
    assert Enum.at(config.cameras, 0).archive_enabled == true
    assert Enum.at(config.cameras, 0).retention_days == "3d"
    assert Enum.at(config.cameras, 0).timelapse_enabled == true
    assert Enum.at(config.cameras, 0).timelapse_frames_per_hour == 120
    assert Enum.at(config.cameras, 0).timelapse_retention_days == "6h"
    assert Enum.at(config.cameras, 0).timelapse_playback_fps == 30
    assert Enum.at(config.cameras, 0).disable_audio == true
    assert Enum.at(config.cameras, 0).audio_codec == "aac"
    assert Enum.at(config.cameras, 0).direct_archive_video_timeline_repair_mode == "off"
    assert Enum.at(config.cameras, 1).enabled == false
    assert Enum.at(config.cameras, 1).archive_enabled == false
    assert Enum.at(config.cameras, 1).retention_days == "6h"
    assert Enum.at(config.cameras, 1).auth_mode == "static"
    assert Enum.at(config.cameras, 1).auth_token == "secret-token"
    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 1)), :audio_args)
    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 1)), :ffmpeg_input_args)
    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 1)), :ffmpeg_args)
    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 1)), :rtmp_push_url)
    assert Enum.at(config.cameras, 1).ingest_producer == "ffmpeg_nif"

    refute Map.has_key?(
             Map.from_struct(Enum.at(config.cameras, 1)),
             :removed_archive_mirror_enabled
           )

    assert Enum.at(config.cameras, 2).retention_days == "180m"
    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 2)), :rtmp_push_url)

    File.rm(path)
  end

  test "rejects unknown global ingest producer" do
    assert {:error, :invalid_ingest_producer} =
             Loader.from_map(%{
               "ingestProducer" => "membrane",
               "cameras" => []
             })
  end

  test "rejects invalid WebRTC UDP port range" do
    for value <- ["40100-40000", "0-40100", "40000", "40000:40100", "40000-70000"] do
      assert {:error, :invalid_webrtc_udp_port_range} =
               Loader.from_map(%{
                 "webrtcUdpPortRange" => value,
                 "cameras" => []
               })
    end

    assert {:error, :invalid_webrtc_udp_port_range} =
             Loader.from_map(%{"webrtcUdpPortRange" => 40_000, "cameras" => []})
  end

  test "rejects undocumented ingest producer aliases" do
    assert {:error, :invalid_ingest_producer} =
             Loader.from_map(%{"ingestProducer" => "ffmpeg"})

    assert {:error, :invalid_ingest_producer} =
             Loader.from_map(%{"ingestProducer" => "ffmpeg_cli"})

    assert {:error, :invalid_ingest_producer} =
             Loader.from_map(%{"ingestProducer" => "ffmpegcli"})

    assert {:error, {:invalid_camera, 0, :invalid_ingest_producer}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "cam1",
                   "source" => "rtsp://example.invalid",
                   "ingestProducer" => "ffmpegnif"
                 }
               ]
             })
  end

  test "rejects unsupported camera audio codec" do
    assert {:error, {:invalid_camera, 0, :invalid_audio_codec}} =
             Loader.from_map(%{
               "cameras" => [
                 %{
                   "name" => "cam1",
                   "source" => "rtsp://camera-source",
                   "audioCodec" => "opus"
                 }
               ]
             })
  end

  test "ignores removed ffmpegInputArgs and ffmpegArgs" do
    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "cameras" => [
          %{
            "name" => "cam1",
            "source" => "rtsp://example.invalid",
            "ffmpegInputArgs" => ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
          },
          %{
            "name" => "cam2",
            "source" => "rtsp://example.invalid",
            "ffmpegInputArgs" => ["-re", "-timeout", "100"],
            "ffmpegArgs" => ["-tag:v", "7"]
          },
          %{
            "name" => "cam3",
            "source" => "rtsp://example.invalid",
            "ffmpegInputArgs" => [
              "-bsf:v",
              "dump_extra",
              "-tag:v",
              "7",
              "-max_interleave_delta",
              "0"
            ]
          }
        ]
      })
    )

    assert {:ok, config} = Loader.load(path)

    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 0)), :ffmpeg_input_args)
    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 0)), :ffmpeg_args)

    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 1)), :ffmpeg_input_args)
    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 1)), :ffmpeg_args)

    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 2)), :ffmpeg_input_args)
    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 2)), :ffmpeg_args)

    File.rm(path)
  end

  test "loads multi-volume storage config" do
    assert {:ok, config} =
             Loader.from_map(%{
               "dvrRoot" => "/var/dvr",
               "storage" => %{
                 "mode" => "multi-volume",
                 "requireMountpoints" => true,
                 "volumes" => [
                   %{
                     "id" => "archive-a",
                     "root" => "/mnt/archive-a",
                     "enabled" => true,
                     "writable" => true,
                     "weight" => "2",
                     "minFreeBytes" => "1073741824",
                     "maxUsagePercent" => "92",
                     "role" => "primary"
                   },
                   %{
                     "id" => "archive-b",
                     "root" => "/mnt/archive-b",
                     "enabled" => false,
                     "writable" => false,
                     "role" => "readonly"
                   }
                 ],
                 "writePolicy" => %{
                   "type" => "weighted-round-robin",
                   "scope" => "camera",
                   "volumeId" => "archive-a",
                   "fallback" => "readonly"
                 }
               },
               "cameras" => []
             })

    assert config.storage.mode == "multi_volume"
    assert config.storage.require_mountpoints == true
    assert Enum.map(config.storage.volumes, & &1.id) == ["archive-a", "archive-b"]
    assert hd(config.storage.volumes).weight == 2
    assert hd(config.storage.volumes).min_free_bytes == 1_073_741_824
    assert hd(config.storage.volumes).max_usage_percent == 92
    assert Enum.at(config.storage.volumes, 1).enabled == false
    assert Enum.at(config.storage.volumes, 1).writable == false
    assert config.storage.write_policy.type == "weighted_round_robin"
    assert config.storage.write_policy.scope == "camera"
    assert config.storage.write_policy.volume_id == "archive-a"
    assert config.storage.write_policy.fallback == "readonly"
  end

  test "loads per-camera segment storage policy scope" do
    assert {:ok, config} =
             Loader.from_map(%{
               "storage" => %{
                 "volumes" => [%{"id" => "archive-a", "root" => "/mnt/archive-a"}],
                 "writePolicy" => %{
                   "type" => "round-robin",
                   "scope" => "camera-segment",
                   "volumeId" => "archive-a"
                 }
               }
             })

    assert config.storage.write_policy.type == "round_robin"
    assert config.storage.write_policy.scope == "camera_segment"
  end

  test "rejects invalid storage config" do
    assert {:error, {:invalid_storage_volume, 0, :invalid_root}} =
             Loader.from_map(%{
               "storage" => %{
                 "volumes" => [
                   %{"id" => "archive-a", "root" => "relative/path"}
                 ]
               }
             })

    assert {:error, :duplicate_storage_volume_id} =
             Loader.from_map(%{
               "storage" => %{
                 "volumes" => [
                   %{"id" => "archive-a", "root" => "/mnt/a"},
                   %{"id" => "archive-a", "root" => "/mnt/b"}
                 ]
               }
             })

    assert {:error, :invalid_storage_write_policy_volume} =
             Loader.from_map(%{
               "storage" => %{
                 "volumes" => [%{"id" => "archive-a", "root" => "/mnt/a"}],
                 "writePolicy" => %{"volumeId" => "missing"}
               }
             })
  end

  defp legacy_key(suffix), do: "ems" <> "Lite" <> suffix
end
