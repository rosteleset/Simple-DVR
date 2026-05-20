defmodule SesameDvr.Ingest.FFmpegNifProducerTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Ingest.FFmpegNifProducer

  test "uses short segments for live-only static JPEG streams" do
    config = %Config{segment_duration: 4}
    camera = %Camera{name: "stub", source: "/var/dvr/static/stub.jpg", archive_enabled: false}

    assert FFmpegNifProducer.effective_segment_duration(config, camera, camera.source) == 1.0
  end

  test "keeps configured duration for archived static JPEG streams" do
    config = %Config{segment_duration: 4}
    camera = %Camera{name: "stub", source: "file:///var/dvr/static/stub.jpeg"}

    assert FFmpegNifProducer.effective_segment_duration(config, camera, camera.source) == 4
  end

  test "keeps configured duration for live-only non-image streams" do
    config = %Config{segment_duration: 4}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid/stream",
      archive_enabled: false
    }

    assert FFmpegNifProducer.effective_segment_duration(config, camera, camera.source) == 4
  end

  test "uses short segments for image source type without JPEG extension" do
    config = %Config{segment_duration: 4}

    camera = %Camera{
      name: "stub",
      source: "/var/dvr/static/stub.bin",
      source_type: "image",
      archive_enabled: false
    }

    assert FFmpegNifProducer.effective_segment_duration(config, camera, camera.source) == 1.0
  end
end
