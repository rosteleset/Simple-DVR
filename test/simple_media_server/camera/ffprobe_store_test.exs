defmodule SimpleMediaServer.Camera.FFprobeStoreTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.FFprobeStore

  test "stores ffprobe info and throttles duplicate reservations" do
    name = "probe_store_#{System.unique_integer([:positive])}"
    source = "rtsp://example.invalid/stream"
    input_args = ["-rtsp_transport", "tcp"]

    info = %{
      status: "ok",
      streams: [
        %{"codec_type" => "video", "codec_name" => "h264", "bit_rate" => "3000000"},
        %{"codec_type" => "audio", "codec_name" => "aac", "bit_rate" => "128000"}
      ],
      format: %{"bit_rate" => "3128000"}
    }

    on_exit(fn -> FFprobeStore.clear(name) end)

    assert FFprobeStore.get(name) == nil
    assert FFprobeStore.reserve(name, source, input_args, 60_000) == :ok
    assert FFprobeStore.reserve(name, source, input_args, 60_000) == {:skip, :running}

    assert :ok = FFprobeStore.complete(name, source, input_args, info)
    assert FFprobeStore.get(name) == info

    assert FFprobeStore.summary(name) == %{
             status: "ok",
             timestamp: nil,
             videoCodec: "h264",
             videoWidth: nil,
             videoHeight: nil,
             videoFps: nil,
             audioCodec: "aac",
             bitRate: 3_128_000
           }

    assert FFprobeStore.summaries([name]) == %{
             name => %{
               status: "ok",
               timestamp: nil,
               videoCodec: "h264",
               videoWidth: nil,
               videoHeight: nil,
               videoFps: nil,
               audioCodec: "aac",
               bitRate: 3_128_000
             }
           }

    assert FFprobeStore.reserve(name, source, input_args, 60_000) == {:skip, :recent}
    assert FFprobeStore.reserve(name, "rtsp://example.invalid/other", input_args, 60_000) == :ok

    assert :ok = FFprobeStore.clear(name)
    assert FFprobeStore.get(name) == nil
  end
end
