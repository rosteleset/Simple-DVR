defmodule SesameDvr.Ingest.ProducerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Ingest.FFmpegNifProducer
  alias SesameDvr.Ingest.HlsPassthroughProducer
  alias SesameDvr.Ingest.Producer
  alias SesameDvr.Ingest.UdpMulticastPassthroughProducer

  test "selects ffmpeg_nif by default when camera options are compatible" do
    config = %Config{}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "rejects removed ffmpeg global override" do
    config = %Config{ingest_producer: "ffmpeg"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.validate_config(config) == {:error, :invalid_ingest_producer}

    assert_raise ArgumentError, ~r/invalid ingest producer/, fn ->
      Producer.module(config, camera)
    end
  end

  test "rejects removed ffmpeg_cli global alias" do
    config = %Config{ingest_producer: "ffmpeg_cli"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.validate_config(config) == {:error, :invalid_ingest_producer}

    assert_raise ArgumentError, ~r/invalid ingest producer/, fn ->
      Producer.module(config, camera)
    end
  end

  test "rejects removed ffmpeg per-camera override" do
    config = %Config{ingest_producer: "ffmpeg_nif"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid", ingest_producer: "ffmpeg"}

    config_with_camera = %{config | cameras: [camera]}

    assert Producer.validate_config(config_with_camera) == {:error, :invalid_ingest_producer}

    assert_raise ArgumentError, ~r/invalid ingest producer/, fn ->
      Producer.module(config, camera)
    end
  end

  test "selects ffmpeg_nif when requested and compatible" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ingest_producer: "ffmpeg_nif"
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "selects HLS passthrough producer for HLS passthrough source type" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "hls_cam",
      source: "https://example.invalid/index.m3u8",
      source_type: "hls_passthrough",
      ingest_producer: "ffmpeg_nif"
    }

    assert Producer.module(config, camera) == HlsPassthroughProducer
    assert Producer.name(config, camera) == "hls_passthrough"
  end

  test "selects UDP multicast passthrough producer for UDP multicast passthrough source type" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "udp_ts_cam",
      source: "udp://@239.10.10.10:5000",
      source_type: "udp_multicast_passthrough",
      ingest_producer: "ffmpeg_nif"
    }

    assert Producer.module(config, camera) == UdpMulticastPassthroughProducer
    assert Producer.name(config, camera) == "udp_multicast_passthrough"
  end

  test "rejects removed membrane global setting" do
    config = %Config{ingest_producer: "membrane"}
    camera = %Camera{name: "file_cam", source: "/tmp/missing-input.mp4"}

    assert_raise ArgumentError, ~r/invalid ingest producer/, fn ->
      Producer.module(config, camera)
    end
  end

  test "rejects removed membrane per-camera setting" do
    config = %Config{}

    camera = %Camera{
      name: "ts_cam",
      source: "https://example.invalid/video1.ts?token=secret",
      ingest_producer: "membrane"
    }

    assert_raise ArgumentError, ~r/invalid ingest producer/, fn ->
      Producer.module(config, camera)
    end
  end

  test "rejects invalid per-camera setting instead of falling back to global setting" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "hls_cam",
      source: "https://example.invalid/index.m3u8",
      ingest_producer: "membrane"
    }

    assert_raise ArgumentError, ~r/invalid ingest producer/, fn ->
      Producer.module(config, camera)
    end
  end
end
