defmodule SimpleMediaServer.Ingest.ProducerTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Ingest.FFmpegNifProducer
  alias SimpleMediaServer.Ingest.FFmpegProducer
  alias SimpleMediaServer.Ingest.Producer

  test "selects ffmpeg_nif by default when camera options are compatible" do
    config = %Config{}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "default ffmpeg_nif backend falls back to ffmpeg for unsupported options" do
    config = %Config{}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid", ffmpeg_input_args: ["-re"]}

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "selects ffmpeg with global override" do
    config = %Config{ingest_producer: "ffmpeg"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "selects ffmpeg with ffmpeg_cli global alias" do
    config = %Config{ingest_producer: "ffmpeg_cli"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "selects ffmpeg with per-camera override" do
    config = %Config{ingest_producer: "ffmpeg_nif"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid", ingest_producer: "ffmpeg"}

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "selects ffmpeg_nif when requested and compatible" do
    config = %Config{ingest_producer: "ffmpeg"}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ingest_producer: "ffmpeg_nif"
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "selects ffmpeg_nif for compatible RTMP push cameras" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      audio_args: ["-an"],
      rtmp_push_url: "rtmp://127.0.0.1/live/cam1",
      ffmpeg_args: ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "falls back to ffmpeg when ffmpeg_nif RTMP camera has unsupported args" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      audio_args: ["-an"],
      rtmp_push_url: "rtmp://127.0.0.1/live/cam1",
      ffmpeg_args: ["-vf", "scale=1280:720"]
    }

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "treats HEVC hvc1 tag args as ffmpeg_nif no-op without RTMP push" do
    config = %Config{ingest_producer: "ffmpeg_nif"}
    name = unique_camera_name("hevc_hvc1")
    put_ffprobe_summary(name, [], "hevc")

    camera = %Camera{
      name: name,
      source: "rtsp://example.invalid",
      ffmpeg_args: ["-tag:v", "hvc1"]
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "does not treat hvc1 tag args as ffmpeg_nif-compatible for non-HEVC streams" do
    config = %Config{ingest_producer: "ffmpeg_nif"}
    name = unique_camera_name("h264_hvc1")
    put_ffprobe_summary(name, [], "h264")

    camera = %Camera{
      name: name,
      source: "rtsp://example.invalid",
      ffmpeg_args: ["-tag:v", "hvc1"]
    }

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "selects ffmpeg_nif when RTMP camera copies AAC audio" do
    config = %Config{ingest_producer: "ffmpeg_nif"}
    name = unique_camera_name("aac_audio")
    put_ffprobe_summary(name, [%{"codec_type" => "audio", "codec_name" => "aac"}])

    camera = %Camera{
      name: name,
      source: "rtsp://example.invalid",
      audio_args: [],
      rtmp_push_url: "rtmp://127.0.0.1/live/#{name}"
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "selects ffmpeg_nif when RTMP camera has no audio stream" do
    config = %Config{ingest_producer: "ffmpeg_nif"}
    name = unique_camera_name("no_audio")
    put_ffprobe_summary(name, [])

    camera = %Camera{
      name: name,
      source: "rtsp://example.invalid",
      audio_args: [],
      rtmp_push_url: "rtmp://127.0.0.1/live/#{name}"
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "falls back to ffmpeg when ffmpeg_nif RTMP camera would copy unknown audio" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: unique_camera_name("unknown_audio"),
      source: "rtsp://example.invalid",
      audio_args: [],
      rtmp_push_url: "rtmp://127.0.0.1/live/cam1"
    }

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "ignores RTMP-specific compatibility checks when global RTMP push is disabled" do
    config = %Config{ingest_producer: "ffmpeg_nif", rtmp_push_enabled: false}

    camera = %Camera{
      name: unique_camera_name("rtmp_disabled"),
      source: "rtsp://example.invalid",
      audio_args: [],
      rtmp_push_url: "rtmp://127.0.0.1/live/cam1",
      ffmpeg_args: ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "falls back to ffmpeg when ffmpeg_nif RTMP camera would copy non-AAC audio" do
    config = %Config{ingest_producer: "ffmpeg_nif"}
    name = unique_camera_name("pcma_audio")
    put_ffprobe_summary(name, [%{"codec_type" => "audio", "codec_name" => "pcm_alaw"}])

    camera = %Camera{
      name: name,
      source: "rtsp://example.invalid",
      audio_args: [],
      rtmp_push_url: "rtmp://127.0.0.1/live/#{name}"
    }

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "normalizes removed membrane setting to ffmpeg_nif default" do
    config = %Config{ingest_producer: "membrane"}
    camera = %Camera{name: "file_cam", source: "/tmp/missing-input.mp4"}

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "normalizes removed membrane per-camera setting to ffmpeg_nif default" do
    config = %Config{}

    camera = %Camera{
      name: "ts_cam",
      source: "https://example.invalid/video1.ts?token=secret",
      ingest_producer: "membrane"
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "normalizes invalid per-camera setting through supported global setting" do
    config = %Config{ingest_producer: "ffmpeg"}

    camera = %Camera{
      name: "hls_cam",
      source: "https://example.invalid/index.m3u8",
      ingest_producer: "membrane"
    }

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  defp unique_camera_name(prefix), do: "#{prefix}_#{System.unique_integer([:positive])}"

  defp put_ffprobe_summary(name, audio_streams, video_codec \\ "h264") do
    on_exit(fn -> FFprobeStore.clear(name) end)

    :ok =
      FFprobeStore.put(name, %{
        status: "ok",
        streams: [%{"codec_type" => "video", "codec_name" => video_codec} | audio_streams],
        format: %{}
      })
  end
end
