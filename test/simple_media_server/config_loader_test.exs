defmodule SimpleMediaServer.Config.LoaderTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Loader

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

  test "loads source and legacy rtsp fields" do
    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "dvrRoot" => "/var/custom",
        "previewEnabled" => false,
        "previewMinIntervalMs" => 45_000,
        "segmentDuration" => 6,
        "liveWindow" => 10,
        "ingestProducer" => "membrane",
        "membraneStorage" => "blackhole",
        "membraneH265RepeatParameterSets" => false,
        "emsLiteMirrorEnabled" => true,
        "emsLitePruneMirroredLegacyEnabled" => true,
        "emsLitePruneMirroredLegacyMinAgeSeconds" => 120,
        "archiveStaleRestartEnabled" => false,
        "archiveStaleRestartAfterSeconds" => 180,
        "authBackendUrl" => "https://auth.example.test/play",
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
            "emsLiteMirrorEnabled" => false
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
    assert config.preview_min_interval_ms == 45_000
    assert config.segment_duration == 6
    assert config.live_window == 10
    assert config.ingest_producer == "membrane"
    assert config.membrane_storage == "blackhole"
    assert config.membrane_h265_repeat_parameter_sets == false
    assert config.ems_lite_mirror_enabled == true
    assert config.ems_lite_prune_mirrored_legacy_enabled == true
    assert config.ems_lite_prune_mirrored_legacy_min_age_seconds == 120
    assert config.archive_stale_restart_enabled == false
    assert config.archive_stale_restart_after_seconds == 180
    assert config.auth_backend_url == "https://auth.example.test/play"
    assert config.srs_api_url == "http://127.0.0.1:1985"
    assert config.srs_stream_monitor_enabled == true
    assert config.srs_stream_monitor_initial_delay_ms == 1_000
    assert config.srs_stream_monitor_interval_ms == 2_000
    assert config.srs_stream_monitor_missing_threshold == 2
    assert config.srs_stream_monitor_request_timeout_ms == 500
    assert config.srs_stream_monitor_restart_grace_ms == 3_000
    assert Enum.at(config.cameras, 0).source == "rtsp://legacy-source"
    assert Enum.at(config.cameras, 0).enabled == true
    assert Enum.at(config.cameras, 0).retention_days == 3
    assert Enum.at(config.cameras, 0).disable_audio == true
    assert Enum.at(config.cameras, 1).enabled == false
    assert Enum.at(config.cameras, 1).retention_days == 0.25
    assert Enum.at(config.cameras, 1).auth_mode == "static"
    assert Enum.at(config.cameras, 1).auth_token == "secret-token"
    assert Enum.at(config.cameras, 1).audio_args == ["-an"]
    assert Enum.at(config.cameras, 1).ffmpeg_input_args == ["-re"]
    assert Enum.at(config.cameras, 1).ffmpeg_args == ["-bsf:v", "dump_extra"]
    assert Enum.at(config.cameras, 1).rtmp_push_url == "rtmp://127.0.0.1/live/cam2"
    assert Enum.at(config.cameras, 1).ingest_producer == "ffmpeg"
    assert Enum.at(config.cameras, 1).membrane_storage == "archive"
    assert Enum.at(config.cameras, 1).membrane_h265_repeat_parameter_sets == true
    assert Enum.at(config.cameras, 1).ems_lite_mirror_enabled == false

    assert Config.membrane_h265_repeat_parameter_sets?(config, Enum.at(config.cameras, 0)) ==
             false

    assert Config.membrane_h265_repeat_parameter_sets?(config, Enum.at(config.cameras, 1)) == true
    assert Config.membrane_storage_mode(config, Enum.at(config.cameras, 0)) == "blackhole"
    assert Config.membrane_storage_mode(config, Enum.at(config.cameras, 1)) == "archive"
    assert Config.ems_lite_mirror_enabled?(config, Enum.at(config.cameras, 0)) == true
    assert Config.ems_lite_mirror_enabled?(config, Enum.at(config.cameras, 1)) == false
    assert Enum.at(config.cameras, 2).retention_days == 0.125
    assert Enum.at(config.cameras, 2).rtmp_push_url == "rtmp://127.0.0.1/live/cam-with-dot"

    File.rm(path)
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
            "ffmpegInputArgs" => ["-bsf:v", "dump_extra", "-tag:v", "7", "-max_interleave_delta", "0"]
          }
        ]
      })
    )

    assert {:ok, config} = Loader.load(path)

    assert config.cameras |> Enum.at(0) |> Map.get(:ffmpeg_input_args) == []
    assert config.cameras |> Enum.at(0) |> Map.get(:ffmpeg_args) == ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
    assert config.cameras |> Enum.at(1) |> Map.get(:ffmpeg_input_args) == ["-re", "-timeout", "100"]
    assert config.cameras |> Enum.at(1) |> Map.get(:ffmpeg_args) == ["-tag:v", "7"]
    assert config.cameras |> Enum.at(2) |> Map.get(:ffmpeg_input_args) == []
    assert config.cameras |> Enum.at(2) |> Map.get(:ffmpeg_args) == ["-bsf:v", "dump_extra", "-tag:v", "7", "-max_interleave_delta", "0"]

    File.rm(path)
  end
end
