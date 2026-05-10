defmodule SesameDvr.Camera.FFmpegArgsTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Camera.FFmpegArgs
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera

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
             "-hls_flags",
             "second_level_segment_index",
             "-hls_segment_filename",
             "/var/dvr/segments/cam1/%Y-%m-%d/%H/%Y%m%d_%H%M%S_%%05d.m4s",
             "/var/dvr/segments/cam1/index.m3u8"
           ]
  end
end
