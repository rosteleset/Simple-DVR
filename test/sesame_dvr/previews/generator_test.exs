defmodule SesameDvr.Previews.GeneratorTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Previews.Generator

  test "builds stable preview keys per minute" do
    assert Generator.preview_key(%{
             relative: "2026-04-20/18/20260420_183104.m4s",
             unix: 1_776_700_864
           }) == "2026-04-20/18/20260420_1831"

    assert Generator.preview_key(%{
             relative: "2026-04-20/18/20260420_183108.m4s",
             unix: 1_776_700_868
           }) == "2026-04-20/18/20260420_1831"
  end

  test "builds preview path from entry key" do
    config = %SesameDvr.Config{dvr_root: "/var/dvr"}

    assert Generator.preview_path(config, "cam2", %{
             relative: "2026-04-20/18/20260420_183104.m4s",
             unix: 1_776_700_864
           }) == "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.mp4"

    assert Generator.preview_path(
             config,
             "cam2",
             %{
               relative: "2026-04-20/18/20260420_183104.m4s",
               unix: 1_776_700_864
             },
             :jpg
           ) == "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg"
  end

  test "builds source-shard preview path for volume fmp4 entries" do
    config = %SesameDvr.Config{
      dvr_root: "/var/dvr",
      storage: %SesameDvr.Config.Storage{
        mode: "multi_volume",
        volumes: [
          %SesameDvr.Config.Storage.Volume{id: "archive-a", root: "/mnt/archive-a"}
        ],
        write_policy: %SesameDvr.Config.Storage.WritePolicy{
          type: "single",
          volume_id: "archive-a"
        }
      }
    }

    entry = %{
      relative: "2026/04/20/18/1776700864123.fmp4",
      hour_key: "2026/04/20/18",
      unix: 1_776_700_864,
      unix_ms: 1_776_700_864_123,
      layout: :archive_fmp4,
      volume_id: "archive-a"
    }

    assert Generator.preview_path(config, "cam2", entry, :jpg) ==
             "/mnt/archive-a/segments/cam2/2026/04/20/18/.previews/1776700864123_preview.jpg"
  end

  test "formats float duration arguments without scientific notation" do
    assert Generator.format_duration_arg(0.2) == "0.2"
    assert Generator.format_duration_arg(1.25) == "1.25"
    assert Generator.format_duration_arg(2.0) == "2"
  end

  test "builds preview ffmpeg args for h264 compatibility" do
    args =
      Generator.preview_ffmpeg_args(
        0.2,
        "/var/dvr/segments/cam2/init.mp4",
        "/var/dvr/segments/cam2/2026-04-20/18/20260420_1831.m4s",
        "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.mp4"
      )

    assert args == [
             "-nostdin",
             "-threads",
             "1",
             "-loglevel",
             "error",
             "-i",
             "concat:/var/dvr/segments/cam2/init.mp4|/var/dvr/segments/cam2/2026-04-20/18/20260420_1831.m4s",
             "-an",
             "-t",
             "0.2",
             "-c:v",
             "libx264",
             "-preset",
             "ultrafast",
             "-profile:v",
             "baseline",
             "-level",
             "3.1",
             "-pix_fmt",
             "yuv420p",
             "-tag:v",
             "avc1",
             "-movflags",
             "+faststart",
             "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.mp4"
           ]
  end

  test "builds preview ffmpeg args for self-initializing fmp4 segments" do
    args =
      Generator.self_initializing_preview_ffmpeg_args(
        0.2,
        "/var/dvr/segments/cam2/2026/04/20/18/1777390000000.fmp4",
        "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.mp4"
      )

    assert args == [
             "-nostdin",
             "-threads",
             "1",
             "-loglevel",
             "error",
             "-i",
             "/var/dvr/segments/cam2/2026/04/20/18/1777390000000.fmp4",
             "-an",
             "-t",
             "0.2",
             "-c:v",
             "libx264",
             "-preset",
             "ultrafast",
             "-profile:v",
             "baseline",
             "-level",
             "3.1",
             "-pix_fmt",
             "yuv420p",
             "-tag:v",
             "avc1",
             "-movflags",
             "+faststart",
             "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.mp4"
           ]
  end

  test "builds jpeg preview ffmpeg args" do
    args =
      Generator.preview_jpeg_ffmpeg_args(
        "/var/dvr/segments/cam2/init.mp4",
        "/var/dvr/segments/cam2/2026-04-20/18/20260420_1831.m4s",
        "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg"
      )

    assert args == [
             "-nostdin",
             "-threads",
             "1",
             "-loglevel",
             "error",
             "-i",
             "concat:/var/dvr/segments/cam2/init.mp4|/var/dvr/segments/cam2/2026-04-20/18/20260420_1831.m4s",
             "-an",
             "-frames:v",
             "1",
             "-q:v",
             "3",
             "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg"
           ]
  end

  test "builds jpeg preview ffmpeg args for self-initializing fmp4 segments" do
    args =
      Generator.self_initializing_preview_jpeg_ffmpeg_args(
        "/var/dvr/segments/cam2/2026/04/20/18/1777390000000.fmp4",
        "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg"
      )

    assert args == [
             "-nostdin",
             "-threads",
             "1",
             "-loglevel",
             "error",
             "-i",
             "/var/dvr/segments/cam2/2026/04/20/18/1777390000000.fmp4",
             "-an",
             "-frames:v",
             "1",
             "-q:v",
             "3",
             "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg"
           ]
  end
end
