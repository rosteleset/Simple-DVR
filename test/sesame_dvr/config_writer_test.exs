defmodule SesameDvr.Config.WriterTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Push
  alias SesameDvr.Config.Camera.SourceFallback
  alias SesameDvr.Config.OnvifDevice
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Writer

  test "serializes supported ingest settings without experimental membrane fields" do
    config = %Config{
      management_token_hash: "pbkdf2_sha256$1$c2FsdA$dmFsdWU",
      metrics_auth_mode: "basic",
      metrics_bearer_token_hash: "pbkdf2_sha256$1$c2FsdA$YmVhcmVy",
      metrics_basic_username: "prometheus",
      metrics_basic_password_hash: "pbkdf2_sha256$1$c2FsdA$YmFzaWM",
      preview_enabled: false,
      preview_mp4_cache_enabled: false,
      preview_jpeg_enabled: true,
      preview_jpeg_scale: "480p",
      preview_min_interval_ms: 45_000,
      ffprobe_max_concurrency: 4,
      onvif_event_pull_interval_ms: 7_000,
      event_archive_padding_before_ms: 8_000,
      event_archive_padding_after_ms: 12_000,
      whep_external_base_url: "https://whep.example.test/dvr",
      webrtc_udp_port_range: {40_000, 40_100},
      ingest_producer: "ffmpeg_nif",
      onvif_devices: [
        %OnvifDevice{
          id: "onvif1",
          name: "Gate",
          host: "10.0.0.10",
          port: 8899,
          username: "admin",
          password: "secret",
          manufacturer: "Acme",
          model: "Door",
          capabilities: %{"media" => %{"available" => true}},
          capabilities_status: "ok",
          capabilities_checked_at: "2026-05-01T12:00:00Z",
          events_enabled: true,
          events_retention_days: 3,
          events_pull_interval_ms: 10_000,
          source_streams: ["cam1"]
        }
      ],
      cameras: [
        %Camera{
          name: "cam1",
          source: "rtsp://example.invalid/stream",
          fallback_source: "rtsp://backup.example.invalid/stream",
          audio_codec: "aac",
          direct_archive_video_timeline_repair_mode: "always",
          retention_days: "180m",
          event_archive_retention_enabled: true,
          event_archive_max_bytes: 10_485_760,
          event_archive_max_duration: "12h",
          event_archive_max_age: "7d",
          event_archive_padding_before_ms: 3_000,
          event_archive_padding_after_ms: 9_000,
          timelapse_enabled: true,
          timelapse_frames_per_hour: 120,
          timelapse_retention_days: "6h",
          timelapse_playback_fps: 30,
          webrtc_fast_start: true,
          ingest_producer: "ffmpeg_nif"
        },
        %Camera{name: "cam2", source: "rtsp://example.invalid/stream2"}
      ]
    }

    encoded = Writer.to_map(config)
    global = Writer.global_to_map(config)

    assert encoded["ingestProducer"] == "ffmpeg_nif"
    assert encoded["managementTokenHash"] == "pbkdf2_sha256$1$c2FsdA$dmFsdWU"
    assert encoded["metricsAuthMode"] == "basic"
    assert encoded["metricsBearerTokenHash"] == "pbkdf2_sha256$1$c2FsdA$YmVhcmVy"
    assert encoded["metricsBasicUsername"] == "prometheus"
    assert encoded["metricsBasicPasswordHash"] == "pbkdf2_sha256$1$c2FsdA$YmFzaWM"
    refute Map.has_key?(encoded, "rtmpPushEnabled")
    assert encoded["previewEnabled"] == false
    assert encoded["previewMp4CacheEnabled"] == false
    assert encoded["previewJpegEnabled"] == true
    assert encoded["previewJpegScale"] == "480p"
    assert encoded["previewMinIntervalMs"] == 45_000
    assert encoded["ffprobeMaxConcurrency"] == 4
    assert encoded["onvifEventPullIntervalMs"] == 7_000
    assert encoded["eventArchivePaddingBeforeMs"] == 8_000
    assert encoded["eventArchivePaddingAfterMs"] == 12_000
    assert encoded["whepExternalBaseUrl"] == "https://whep.example.test/dvr"
    assert encoded["webrtcUdpPortRange"] == "40000-40100"
    assert Enum.at(encoded["cameras"], 0)["ingestProducer"] == "ffmpeg_nif"
    assert Enum.at(encoded["cameras"], 0)["audioCodec"] == "aac"

    assert Enum.at(encoded["cameras"], 0)["fallbackSource"] ==
             "rtsp://backup.example.invalid/stream"

    assert Enum.at(encoded["cameras"], 0)["directArchiveVideoTimelineRepairMode"] == "always"
    assert Enum.at(encoded["cameras"], 0)["retentionDays"] == "180m"
    assert Enum.at(encoded["cameras"], 0)["eventArchiveRetentionEnabled"] == true
    assert Enum.at(encoded["cameras"], 0)["eventArchiveMaxBytes"] == 10_485_760
    assert Enum.at(encoded["cameras"], 0)["eventArchiveMaxDuration"] == "12h"
    assert Enum.at(encoded["cameras"], 0)["eventArchiveMaxAge"] == "7d"
    assert Enum.at(encoded["cameras"], 0)["eventArchivePaddingBeforeMs"] == 3_000
    assert Enum.at(encoded["cameras"], 0)["eventArchivePaddingAfterMs"] == 9_000
    assert Enum.at(encoded["cameras"], 0)["timelapseEnabled"] == true
    assert Enum.at(encoded["cameras"], 0)["timelapseFramesPerHour"] == 120
    assert Enum.at(encoded["cameras"], 0)["timelapseRetentionDays"] == "6h"
    assert Enum.at(encoded["cameras"], 0)["timelapsePlaybackFps"] == 30
    assert Enum.at(encoded["cameras"], 0)["webrtcFastStart"] == true

    assert [
             %{
               "id" => "onvif1",
               "name" => "Gate",
               "host" => "10.0.0.10",
               "port" => 8899,
               "username" => "admin",
               "password" => "secret",
               "manufacturer" => "Acme",
               "model" => "Door",
               "capabilities" => %{"media" => %{"available" => true}},
               "capabilitiesStatus" => "ok",
               "capabilitiesCheckedAt" => "2026-05-01T12:00:00Z",
               "eventsEnabled" => true,
               "eventsRetentionDays" => 3,
               "eventsPullIntervalMs" => 10_000,
               "sourceStreams" => ["cam1"]
             }
           ] = encoded["onvifDevices"]

    refute Map.has_key?(global, "onvifDevices")
    refute Map.has_key?(global, "managementTokenHash")
    refute Map.has_key?(global, "metricsBearerTokenHash")
    refute Map.has_key?(global, "metricsBasicPasswordHash")
    assert global["adminUiPasswordConfigured"] == true
    assert global["adminUiPasswordChangeRequired"] == true
    assert global["managementTokenConfigured"] == true
    assert global["managementTokenSource"] == "config"
    assert global["metricsAuthMode"] == "basic"
    assert global["metricsBasicUsername"] == "prometheus"
    assert global["metricsBearerTokenConfigured"] == true
    assert global["metricsBasicPasswordConfigured"] == true
    assert global["previewMp4CacheEnabled"] == false
    assert global["previewJpegScale"] == "480p"
    assert global["eventArchivePaddingBeforeMs"] == 8_000
    assert global["eventArchivePaddingAfterMs"] == 12_000
    assert global["whepExternalBaseUrl"] == "https://whep.example.test/dvr"
    assert global["webrtcUdpPortRange"] == "40000-40100"
    refute Map.has_key?(encoded, legacy_key("MirrorEnabled"))
    refute Map.has_key?(encoded, legacy_key("PruneMirroredLegacyEnabled"))
    refute Map.has_key?(encoded, legacy_key("PruneMirroredLegacyMinAgeSeconds"))
    refute Map.has_key?(Enum.at(encoded["cameras"], 0), legacy_key("MirrorEnabled"))
    refute Map.has_key?(Enum.at(encoded["cameras"], 1), "membraneStorage")
    refute Map.has_key?(Enum.at(encoded["cameras"], 1), "membraneH265RepeatParameterSets")
  end

  test "serializes ordered typed fallback sources" do
    config = %Config{
      cameras: [
        %Camera{
          name: "cam1",
          source: "rtsp://primary.example.invalid/stream",
          fallback_sources: [
            %SourceFallback{
              id: "backup-rtsp",
              label: "backup RTSP",
              source_type: "direct",
              source: "rtsp://backup.example.invalid/stream",
              switch_after_input_absent_sec: 12,
              switch_after_video_absent_sec: 18
            },
            %SourceFallback{
              source_type: "hls_passthrough",
              source: "https://backup.example.invalid/live/index.m3u8"
            },
            %SourceFallback{
              source_type: "push",
              source: "push://backup-push",
              push: %Push{publisher_kind: "external", stream_name: "backup-push"}
            }
          ]
        }
      ]
    }

    [camera] = Writer.to_map(config)["cameras"]

    refute Map.has_key?(camera, "fallbackSource")

    assert [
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
               "source" => "https://backup.example.invalid/live/index.m3u8",
               "switchAfterInputAbsentSec" => 10,
               "switchAfterVideoAbsentSec" => 20
             },
             %{
               "sourceType" => "push",
               "source" => "push://backup-push",
               "switchAfterInputAbsentSec" => 10,
               "switchAfterVideoAbsentSec" => 20,
               "push" => %{
                 "publisherKind" => "external",
                 "streamName" => "backup-push"
               }
             }
           ] = camera["fallbackSources"]
  end

  test "serializes camera failover settings" do
    encoded =
      Writer.to_map(%Config{
        cameras: [
          %Camera{
            name: "cam1",
            source: "rtsp://example.invalid/main",
            failover: %Camera.Failover{
              mode: "master",
              peer_url:
                "https://backup.example.invalid/api/failover/streams/cam1-backup?token=secret",
              repair_enabled: true,
              repair_poll_interval_sec: 120,
              repair_lookback_hours: 48,
              repair_max_bandwidth_bytes_per_sec: 1_048_576,
              repair_delete_on_backup: true,
              repair_delete_grace_sec: 600,
              max_repair_concurrency: 2
            }
          }
        ]
      })

    assert [
             %{
               "failover" => %{
                 "mode" => "master",
                 "peerUrl" =>
                   "https://backup.example.invalid/api/failover/streams/cam1-backup?token=secret",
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
           ] = encoded["cameras"]
  end

  test "serializes backup failover hot buffer settings" do
    encoded =
      Writer.to_map(%Config{
        cameras: [
          %Camera{
            name: "cam1-backup",
            enabled: true,
            source: "rtsp://example.invalid/main",
            failover: %Camera.Failover{
              mode: "backup",
              peer_url: "https://master.example.invalid/api/failover/streams/cam1?token=secret",
              hot_buffer_enabled: true,
              hot_buffer_duration_sec: 180,
              hot_buffer_max_bytes: 104_857_600
            }
          }
        ]
      })

    assert [
             %{
               "failover" => %{
                 "mode" => "backup",
                 "peerUrl" =>
                   "https://master.example.invalid/api/failover/streams/cam1?token=secret",
                 "hotBuffer" => %{
                   "enabled" => true,
                   "durationSec" => 180,
                   "maxBytes" => 104_857_600
                 }
               }
             }
           ] = encoded["cameras"]
  end

  test "serializes storage config for default and explicit storage" do
    default_encoded = Writer.to_map(%Config{dvr_root: "/var/dvr"})

    assert default_encoded["storage"] == %{
             "mode" => "single_volume",
             "requireMountpoints" => false,
             "volumes" => [
               %{
                 "id" => "default",
                 "root" => "/var/dvr",
                 "enabled" => true,
                 "writable" => true,
                 "weight" => 1,
                 "role" => "primary"
               }
             ],
             "writePolicy" => %{
               "type" => "single",
               "scope" => "camera",
               "volumeId" => "default"
             }
           }

    encoded =
      Writer.to_map(%Config{
        dvr_root: "/var/dvr",
        storage: %Storage{
          mode: "multi_volume",
          require_mountpoints: true,
          volumes: [
            %Volume{
              id: "archive-a",
              root: "/mnt/archive-a",
              enabled: true,
              writable: true,
              weight: 2,
              min_free_bytes: 1_073_741_824,
              max_usage_percent: 92,
              role: "primary"
            }
          ],
          write_policy: %WritePolicy{
            type: "weighted_round_robin",
            scope: "camera_segment",
            volume_id: "archive-a",
            fallback: "readonly"
          }
        }
      })

    assert encoded["storage"] == %{
             "mode" => "multi_volume",
             "requireMountpoints" => true,
             "volumes" => [
               %{
                 "id" => "archive-a",
                 "root" => "/mnt/archive-a",
                 "enabled" => true,
                 "writable" => true,
                 "weight" => 2,
                 "minFreeBytes" => 1_073_741_824,
                 "maxUsagePercent" => 92,
                 "role" => "primary"
               }
             ],
             "writePolicy" => %{
               "type" => "weighted_round_robin",
               "scope" => "camera_segment",
               "volumeId" => "archive-a",
               "fallback" => "readonly"
             }
           }
  end

  defp legacy_key(suffix), do: "ems" <> "Lite" <> suffix
end
