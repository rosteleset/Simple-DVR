defmodule SesameDvr.Config.LoaderTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Loader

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

  test "normalizes ffmpeg_cli ingest producer alias" do
    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "ingestProducer" => "ffmpeg_cli",
        "cameras" => [
          %{
            "name" => "cam1",
            "source" => "rtsp://example.invalid",
            "ingestProducer" => "ffmpeg-cli"
          }
        ]
      })
    )

    assert {:ok, config} = Loader.load(path)
    assert config.ingest_producer == "ffmpeg"
    assert [%{ingest_producer: "ffmpeg"}] = config.cameras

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

  test "loads source and legacy rtsp fields" do
    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "dvrRoot" => "/var/custom",
        "previewEnabled" => false,
        "previewJpegEnabled" => true,
        "previewMinIntervalMs" => 45_000,
        "ffprobeMaxConcurrency" => 4,
        "onvifEventPullIntervalMs" => 7_000,
        "segmentDuration" => 6,
        "liveWindow" => 10,
        "ingestProducer" => "ffmpeg_nif",
        "interfaceLanguage" => "en",
        "rtmpPushEnabled" => false,
        "membraneStorage" => "blackhole",
        "membraneH265RepeatParameterSets" => false,
        legacy_key("MirrorEnabled") => true,
        legacy_key("PruneMirroredLegacyEnabled") => true,
        legacy_key("PruneMirroredLegacyMinAgeSeconds") => 120,
        "archiveStaleRestartEnabled" => false,
        "archiveStaleRestartAfterSeconds" => 180,
        "authBackendUrl" => "https://auth.example.test/play",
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
        "srsApiUrl" => "http://127.0.0.1:1985",
        "srsStreamMonitorEnabled" => true,
        "srsStreamMonitorInitialDelayMs" => 1_000,
        "srsStreamMonitorIntervalMs" => 2_000,
        "srsStreamMonitorMissingThreshold" => 2,
        "srsStreamMonitorRequestTimeoutMs" => 500,
        "srsStreamMonitorRestartGraceMs" => 3_000,
        "cameras" => [
          %{
            "name" => "cam1",
            "rtsp" => "rtsp://legacy-source",
            "retentionDays" => "3d",
            "disableAudio" => true
          },
          %{
            "name" => "cam2",
            "source" => "https://example.invalid/video.ts",
            "enabled" => false,
            "retentionDays" => "6h",
            "authMode" => "static",
            "authToken" => "secret-token",
            "audioArgs" => ["-an"],
            "ffmpegInputArgs" => ["-re"],
            "ffmpegArgs" => ["-bsf:v", "dump_extra"],
            "rtmpPushUrl" => "rtmp://127.0.0.1/live/cam2",
            "ingestProducer" => "ffmpeg",
            "membraneStorage" => "archive",
            "membraneH265RepeatParameterSets" => true,
            legacy_key("MirrorEnabled") => false
          },
          %{
            "name" => "cam.with.dot",
            "source" => "rtsp://example.invalid/minute-retention",
            "retensionDays" => "180m",
            "rtmpPushUrl" => "rtmp://127.0.0.1/live/cam.with.dot"
          }
        ]
      })
    )

    assert {:ok, config} = Loader.load(path)
    assert config.dvr_root == "/var/custom"
    assert Config.segments_root(config) == "/var/custom/segments"
    assert Config.previews_root(config) == "/var/custom/previews"
    assert config.preview_enabled == false
    assert config.preview_jpeg_enabled == true
    assert config.preview_min_interval_ms == 45_000
    assert config.ffprobe_max_concurrency == 4
    assert config.onvif_event_pull_interval_ms == 7_000
    assert config.segment_duration == 6
    assert config.live_window == 10
    assert config.ingest_producer == "ffmpeg_nif"
    assert config.interface_language == "en"
    refute Map.has_key?(Map.from_struct(config), :rtmp_push_enabled)
    refute Map.has_key?(Map.from_struct(config), :removed_archive_mirror_enabled)
    assert config.archive_stale_restart_enabled == false
    assert config.archive_stale_restart_after_seconds == 180
    assert config.auth_backend_url == "https://auth.example.test/play"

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
    refute Map.has_key?(Map.from_struct(config), :srs_api_url)
    refute Map.has_key?(Map.from_struct(config), :srs_stream_monitor_enabled)
    assert Enum.at(config.cameras, 0).source == "rtsp://legacy-source"
    assert Enum.at(config.cameras, 0).enabled == true
    assert Enum.at(config.cameras, 0).retention_days == 3
    assert Enum.at(config.cameras, 0).disable_audio == true
    assert Enum.at(config.cameras, 1).enabled == false
    assert Enum.at(config.cameras, 1).retention_days == 0.25
    assert Enum.at(config.cameras, 1).auth_mode == "static"
    assert Enum.at(config.cameras, 1).auth_token == "secret-token"
    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 1)), :audio_args)
    assert Enum.at(config.cameras, 1).ffmpeg_input_args == ["-re"]
    assert Enum.at(config.cameras, 1).ffmpeg_args == ["-bsf:v", "dump_extra"]
    refute Map.has_key?(Map.from_struct(Enum.at(config.cameras, 1)), :rtmp_push_url)
    assert Enum.at(config.cameras, 1).ingest_producer == "ffmpeg"

    refute Map.has_key?(
             Map.from_struct(Enum.at(config.cameras, 1)),
             :removed_archive_mirror_enabled
           )

    assert Enum.at(config.cameras, 2).retention_days == 0.125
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

  test "rejects undocumented ingest producer aliases" do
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

  test "migrates legacy ffmpegInputArgs to ffmpegArgs" do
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

    assert config.cameras |> Enum.at(0) |> Map.get(:ffmpeg_input_args) == []

    assert config.cameras |> Enum.at(0) |> Map.get(:ffmpeg_args) == [
             "-bsf:v",
             "dump_extra",
             "-max_interleave_delta",
             "0"
           ]

    assert config.cameras |> Enum.at(1) |> Map.get(:ffmpeg_input_args) == [
             "-re",
             "-timeout",
             "100"
           ]

    assert config.cameras |> Enum.at(1) |> Map.get(:ffmpeg_args) == ["-tag:v", "7"]
    assert config.cameras |> Enum.at(2) |> Map.get(:ffmpeg_input_args) == []

    assert config.cameras |> Enum.at(2) |> Map.get(:ffmpeg_args) == [
             "-bsf:v",
             "dump_extra",
             "-tag:v",
             "7",
             "-max_interleave_delta",
             "0"
           ]

    File.rm(path)
  end

  defp legacy_key(suffix), do: "ems" <> "Lite" <> suffix
end
