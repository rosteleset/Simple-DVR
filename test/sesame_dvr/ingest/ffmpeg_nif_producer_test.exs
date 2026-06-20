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

  test "allows archive write discard canary through env" do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream"}

    with_archive_output_env("discard", nil, fn ->
      assert FFmpegNifProducer.effective_output_mode(
               camera,
               camera.source,
               "archive_fmp4_direct"
             ) == "archive_fmp4_discard"
    end)
  end

  test "allows archive temp-only canary through env" do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream"}

    with_archive_output_env("temp_only", nil, fn ->
      assert FFmpegNifProducer.effective_output_mode(
               camera,
               camera.source,
               "archive_fmp4_direct"
             ) == "archive_fmp4_temp_only"
    end)
  end

  test "marks live-only non-image streams separately from full archive direct mode" do
    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid/stream",
      archive_enabled: false
    }

    with_archive_output_env(nil, nil, fn ->
      assert FFmpegNifProducer.effective_output_mode(
               camera,
               camera.source,
               "archive_fmp4_direct"
             ) == "archive_fmp4_live_buffer"
    end)
  end

  test "archive write discard env flag wins over archive output mode" do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream"}

    with_archive_output_env("temp_only", "1", fn ->
      assert FFmpegNifProducer.effective_output_mode(
               camera,
               camera.source,
               "archive_fmp4_direct"
             ) == "archive_fmp4_discard"
    end)
  end

  test "does not apply archive output canary to live-only static JPEG streams" do
    camera = %Camera{name: "stub", source: "/var/dvr/static/stub.jpg", archive_enabled: false}

    with_archive_output_env("discard", nil, fn ->
      assert FFmpegNifProducer.effective_output_mode(
               camera,
               camera.source,
               "archive_fmp4_direct"
             ) == "static_image_live"
    end)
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

  test "allows live-only segment duration override through runtime env" do
    config = %Config{segment_duration: 8}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid/stream",
      archive_enabled: false
    }

    with_live_buffer_app_env([duration_ms: 2_000], fn ->
      assert FFmpegNifProducer.effective_segment_duration(config, camera, camera.source) == 2.0
    end)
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

  test "normalizes HLS source alias to HTTPS for native FFmpeg" do
    assert FFmpegNifProducer.normalize_ingest_source("hls://example.invalid/live.m3u8") ==
             "https://example.invalid/live.m3u8"

    assert FFmpegNifProducer.normalize_ingest_source("HLS://example.invalid/live.m3u8") ==
             "https://example.invalid/live.m3u8"

    assert FFmpegNifProducer.normalize_ingest_source("http://example.invalid/live.m3u8") ==
             "http://example.invalid/live.m3u8"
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

  defp with_archive_output_env(output_mode, disable_writes, fun) do
    output_key = "SESAME_DVR_INGEST_ARCHIVE_OUTPUT_MODE"
    disable_key = "SESAME_DVR_DISABLE_ARCHIVE_WRITES"
    previous_output = System.get_env(output_key)
    previous_disable = System.get_env(disable_key)

    try do
      set_env(output_key, output_mode)
      set_env(disable_key, disable_writes)
      fun.()
    after
      set_env(output_key, previous_output)
      set_env(disable_key, previous_disable)
    end
  end

  defp with_live_buffer_app_env(opts, fun) do
    previous_duration = Application.fetch_env(:sesame_dvr, :live_buffer_segment_duration_ms)

    try do
      if Keyword.has_key?(opts, :duration_ms) do
        Application.put_env(:sesame_dvr, :live_buffer_segment_duration_ms, opts[:duration_ms])
      end

      fun.()
    after
      restore_app_env(:live_buffer_segment_duration_ms, previous_duration)
    end
  end

  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)

  defp set_env(key, nil), do: System.delete_env(key)
  defp set_env(key, value), do: System.put_env(key, value)
end
