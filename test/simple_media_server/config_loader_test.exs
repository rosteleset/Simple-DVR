defmodule SimpleMediaServer.Config.LoaderTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config.Loader

  test "loads source and legacy rtsp fields" do
    path = Path.join(System.tmp_dir!(), "sms_loader_#{System.unique_integer([:positive])}.json")

    File.write!(
      path,
      Jason.encode!(%{
        "dvrRoot" => "/var/custom",
        "segmentDuration" => 6,
        "liveWindow" => 10,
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
            "retentionDays" => 2,
            "disableAudio" => true
          },
          %{
            "name" => "cam2",
            "source" => "https://example.invalid/video.ts",
            "enabled" => false,
            "audioArgs" => ["-an"],
            "ffmpegInputArgs" => ["-re"],
            "ffmpegArgs" => ["-bsf:v", "dump_extra"],
            "rtmpPushUrl" => "rtmp://127.0.0.1/live/cam2"
          }
        ]
      })
    )

    assert {:ok, config} = Loader.load(path)
    assert config.dvr_root == "/var/custom"
    assert config.segment_duration == 6
    assert config.live_window == 10
    assert config.srs_api_url == "http://127.0.0.1:1985"
    assert config.srs_stream_monitor_enabled == true
    assert config.srs_stream_monitor_initial_delay_ms == 1_000
    assert config.srs_stream_monitor_interval_ms == 2_000
    assert config.srs_stream_monitor_missing_threshold == 2
    assert config.srs_stream_monitor_request_timeout_ms == 500
    assert config.srs_stream_monitor_restart_grace_ms == 3_000
    assert Enum.at(config.cameras, 0).source == "rtsp://legacy-source"
    assert Enum.at(config.cameras, 0).enabled == true
    assert Enum.at(config.cameras, 0).disable_audio == true
    assert Enum.at(config.cameras, 1).enabled == false
    assert Enum.at(config.cameras, 1).audio_args == ["-an"]
    assert Enum.at(config.cameras, 1).ffmpeg_input_args == ["-re"]
    assert Enum.at(config.cameras, 1).ffmpeg_args == ["-bsf:v", "dump_extra"]
    assert Enum.at(config.cameras, 1).rtmp_push_url == "rtmp://127.0.0.1/live/cam2"

    File.rm(path)
  end
end
