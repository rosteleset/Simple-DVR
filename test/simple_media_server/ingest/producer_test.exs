defmodule SimpleMediaServer.Ingest.ProducerTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Ingest.FFmpegNifProducer
  alias SimpleMediaServer.Ingest.FFmpegProducer
  alias SimpleMediaServer.Ingest.MembraneProducer
  alias SimpleMediaServer.Ingest.Producer

  test "selects the membrane producer by default" do
    config = %Config{}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.module(config, camera) == MembraneProducer
    assert Producer.name(config, camera) == "membrane"
  end

  test "selects ffmpeg with global override" do
    config = %Config{ingest_producer: "ffmpeg"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "selects ffmpeg with per-camera override" do
    config = %Config{ingest_producer: "membrane"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid", ingest_producer: "ffmpeg"}

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "selects ffmpeg_nif when requested and compatible" do
    config = %Config{ingest_producer: "membrane"}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ingest_producer: "ffmpeg_nif"
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "falls back to ffmpeg when ffmpeg_nif camera needs RTMP push" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      rtmp_push_url: "rtmp://127.0.0.1/live/cam1"
    }

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "falls back to ffmpeg for non-RTSP sources" do
    config = %Config{ingest_producer: "membrane"}
    camera = %Camera{name: "file_cam", source: "/tmp/missing-input.mp4"}

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "uses membrane for HTTP MPEG-TS sources" do
    config = %Config{ingest_producer: "membrane"}
    camera = %Camera{name: "ts_cam", source: "https://example.invalid/video1.ts?token=secret"}

    assert Producer.module(config, camera) == MembraneProducer
    assert Producer.name(config, camera) == "membrane"
  end

  test "falls back to ffmpeg for other HTTP sources" do
    config = %Config{ingest_producer: "membrane"}
    camera = %Camera{name: "hls_cam", source: "https://example.invalid/index.m3u8"}

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "uses membrane for RTSP RTMP push cameras" do
    config = %Config{ingest_producer: "membrane"}

    camera = %Camera{
      name: "srs_cam",
      source: "rtsp://example.invalid",
      rtmp_push_url: "rtmp://127.0.0.1/live/srs_cam"
    }

    assert Producer.module(config, camera) == MembraneProducer
    assert Producer.name(config, camera) == "membrane"
  end
end
