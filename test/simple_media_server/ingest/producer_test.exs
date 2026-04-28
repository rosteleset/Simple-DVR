defmodule SimpleMediaServer.Ingest.ProducerTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Ingest.FFmpegProducer
  alias SimpleMediaServer.Ingest.Producer

  test "selects the ffmpeg producer by default" do
    config = %Config{}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert Producer.module(config, camera) == FFmpegProducer
  end
end
