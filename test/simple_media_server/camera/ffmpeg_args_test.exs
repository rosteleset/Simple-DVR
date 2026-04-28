defmodule SimpleMediaServer.Camera.FFmpegArgsTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Camera.FFmpegArgs
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera

  test "builds hls args with a versioned init filename" do
    config = %Config{dvr_root: "/var/dvr", segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream"}

    assert {:ok, args} = FFmpegArgs.build(config, camera, "init-123.mp4")

    assert args == [
             "-hide_banner",
             "-loglevel",
             "warning",
             "-rtsp_transport",
             "tcp",
             "-i",
             "rtsp://example.invalid/stream",
             "-map",
             "0:v:0",
             "-c:v",
             "copy",
             "-c:a",
             "copy",
             "-f",
             "hls",
             "-hls_time",
             "4",
             "-hls_segment_type",
             "fmp4",
             "-hls_playlist_type",
             "event",
             "-hls_fmp4_init_filename",
             "init-123.mp4",
             "-strftime",
             "1",
             "-strftime_mkdir",
             "1",
             "-hls_segment_filename",
             "/var/dvr/segments/cam1/%Y-%m-%d/%H/%Y%m%d_%H%M%S.m4s",
             "/var/dvr/segments/cam1/index.m3u8"
           ]
  end

  test "writes ffmpeg hls output to ingest staging when EMS-lite mirror is active" do
    config = %Config{dvr_root: "/var/dvr", segment_duration: 4, ems_lite_mirror_enabled: true}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream"}

    assert {:ok, args} = FFmpegArgs.build(config, camera, "init-123.mp4")

    assert Enum.member?(
             args,
             "/var/dvr/segments/_ingest/cam1/%Y-%m-%d/%H/%Y%m%d_%H%M%S.m4s"
           )

    assert List.last(args) == "/var/dvr/segments/_ingest/cam1/index.m3u8"
  end

  test "uses per-camera EMS-lite mirror override for ingest staging" do
    config = %Config{dvr_root: "/var/dvr", segment_duration: 4, ems_lite_mirror_enabled: false}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid/stream",
      ems_lite_mirror_enabled: true
    }

    assert {:ok, args} = FFmpegArgs.build(config, camera, "init-123.mp4")

    assert Enum.member?(
             args,
             "/var/dvr/segments/_ingest/cam1/%Y-%m-%d/%H/%Y%m%d_%H%M%S.m4s"
           )
  end
end
