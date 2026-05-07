defmodule SesameDvr.Ingest.ProducerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Ingest.FFmpegNifProducer
  alias SesameDvr.Ingest.FFmpegProducer
  alias SesameDvr.Ingest.Producer

  test "selects ffmpeg_nif by default when camera options are compatible" do
    config = %Config{}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "default ffmpeg_nif backend ignores legacy CLI-only options" do
    config = %Config{}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ffmpeg_input_args: ["-re"],
      ffmpeg_args: ["-vf", "scale=1280:720"]
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "selects ffmpeg with global override" do
    config = %Config{ingest_producer: "ffmpeg"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.module(config, camera) == FFmpegProducer
    assert Producer.name(config, camera) == "ffmpeg"
  end

  test "protected runtime rejects global ffmpeg override" do
    with_protected_version(fn ->
      config = %Config{ingest_producer: "ffmpeg"}
      camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

      assert_raise ArgumentError, ~r/ffmpeg ingest producer is not supported/, fn ->
        Producer.module(config, camera)
      end
    end)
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

  test "protected runtime rejects per-camera ffmpeg override" do
    with_protected_version(fn ->
      config = %Config{ingest_producer: "ffmpeg_nif"}
      camera = %Camera{name: "cam1", source: "rtsp://example.invalid", ingest_producer: "ffmpeg"}

      assert_raise ArgumentError, ~r/ffmpeg ingest producer is not supported/, fn ->
        Producer.module(config, camera)
      end
    end)
  end

  test "protected runtime validates unsupported ffmpeg settings in config" do
    with_protected_version(fn ->
      assert Producer.validate_config(%Config{ingest_producer: "ffmpeg"}) ==
               {:error, {:protected_ingest_producer_unsupported, ["global ingestProducer"]}}

      config = %Config{
        ingest_producer: "ffmpeg_nif",
        cameras: [
          %Camera{name: "cam1", source: "rtsp://example.invalid", ingest_producer: "ffmpeg"}
        ]
      }

      assert Producer.validate_config(config) ==
               {:error, {:protected_ingest_producer_unsupported, ["camera cam1 ingestProducer"]}}

      assert Producer.validate_config(%Config{ingest_producer: "ffmpeg_nif"}) == :ok
    end)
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

  test "treats old H.264 output args as ffmpeg_nif no-op" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ffmpeg_args: ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "keeps ffmpeg_nif when camera has arbitrary output args" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ffmpeg_args: ["-vf", "scale=1280:720"]
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "treats HEVC hvc1 tag args as ffmpeg_nif no-op without ffprobe" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "hevc_hvc1",
      source: "rtsp://example.invalid",
      ffmpeg_args: ["-tag:v", "hvc1"]
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
  end

  test "does not use ffprobe cache to gate hvc1 tag args" do
    config = %Config{ingest_producer: "ffmpeg_nif"}

    camera = %Camera{
      name: "h264_hvc1",
      source: "rtsp://example.invalid",
      ffmpeg_args: ["-tag:v", "hvc1"]
    }

    assert Producer.module(config, camera) == FFmpegNifProducer
    assert Producer.name(config, camera) == "ffmpeg_nif"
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
    config = %Config{ingest_producer: "ffmpeg"}

    camera = %Camera{
      name: "hls_cam",
      source: "https://example.invalid/index.m3u8",
      ingest_producer: "membrane"
    }

    assert_raise ArgumentError, ~r/invalid ingest producer/, fn ->
      Producer.module(config, camera)
    end
  end

  defp with_protected_version(fun) when is_function(fun, 0) do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_producer_version_#{System.unique_integer([:positive])}.json"
      )

    old_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")

    File.write!(
      path,
      Jason.encode!(%{
        "buildId" => "build-protected-test",
        "channel" => "protected",
        "protected" => true
      })
    )

    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)

    try do
      fun.()
    after
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_path)
      File.rm(path)
    end
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
