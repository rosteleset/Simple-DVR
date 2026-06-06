defmodule SesameDvr.Ingest.FFmpegNifProducerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Ingest.FFmpegNifProducer

  test "keeps configured segment duration for live-only static JPEG streams" do
    config = %Config{segment_duration: 4}
    camera = %Camera{name: "stub", source: "/var/dvr/static/stub.jpg", archive_enabled: false}

    assert FFmpegNifProducer.effective_segment_duration(config, camera, camera.source) == 4
  end

  test "uses static live output mode for live-only static JPEG streams" do
    camera = %Camera{name: "stub", source: "/var/dvr/static/stub.jpg", archive_enabled: false}

    assert FFmpegNifProducer.effective_output_mode(
             camera,
             camera.source,
             "archive_fmp4_direct"
           ) == "static_image_live"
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

  test "keeps configured segment duration for image source type without JPEG extension" do
    config = %Config{segment_duration: 4}

    camera = %Camera{
      name: "stub",
      source: "/var/dvr/static/stub.bin",
      source_type: "image",
      archive_enabled: false
    }

    assert FFmpegNifProducer.effective_segment_duration(config, camera, camera.source) == 4

    assert FFmpegNifProducer.effective_output_mode(
             camera,
             camera.source,
             "archive_fmp4_direct"
           ) == "static_image_live"
  end

  test "uses TCP RTSP transport by default" do
    with_rtsp_transport_env(nil, fn ->
      assert FFmpegNifProducer.effective_rtsp_transport("rtsp://example.invalid/stream") ==
               "tcp"
    end)
  end

  test "allows UDP RTSP transport canary through env" do
    with_rtsp_transport_env("udp", fn ->
      assert FFmpegNifProducer.effective_rtsp_transport("rtsp://example.invalid/stream") ==
               "udp"
    end)
  end

  test "keeps TCP when RTSP transport env is invalid" do
    with_rtsp_transport_env("invalid", fn ->
      assert FFmpegNifProducer.effective_rtsp_transport("rtsp://example.invalid/stream") ==
               "tcp"
    end)
  end

  test "ignores RTSP transport canary for non-RTSP sources" do
    with_rtsp_transport_env("udp", fn ->
      assert FFmpegNifProducer.effective_rtsp_transport("https://example.invalid/live.m3u8") ==
               "tcp"
    end)
  end

  defp with_rtsp_transport_env(value, fun) do
    key = "SESAME_DVR_FFMPEG_NIF_RTSP_TRANSPORT"
    previous = System.get_env(key)

    try do
      if is_nil(value), do: System.delete_env(key), else: System.put_env(key, value)
      fun.()
    after
      if is_nil(previous), do: System.delete_env(key), else: System.put_env(key, previous)
    end
  end
end
