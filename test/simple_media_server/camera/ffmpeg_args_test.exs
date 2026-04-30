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
             "-hls_list_size",
             "120",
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

  test "does not create tee output when global rtmp push is disabled" do
    config = %Config{dvr_root: "/var/dvr", rtmp_push_enabled: false}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid/stream",
      rtmp_push_url: "rtmp://127.0.0.1/live/cam1"
    }

    assert {:ok, args} = FFmpegArgs.build(config, camera, "init-123.mp4")

    assert Enum.any?(Enum.chunk_every(args, 2, 1, :discard), &(&1 == ["-f", "hls"]))
    refute Enum.any?(Enum.chunk_every(args, 2, 1, :discard), &(&1 == ["-f", "tee"]))
    refute Enum.any?(args, &String.contains?(&1, "rtmp://127.0.0.1/live/cam1"))
  end
end
