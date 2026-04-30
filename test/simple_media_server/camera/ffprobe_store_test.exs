defmodule SimpleMediaServer.Camera.FFprobeStoreTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Config.Camera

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

  test "returns current cache only for unchanged source and input args" do
    name = "probe_store_current_#{System.unique_integer([:positive])}"
    source = "rtsp://example.invalid/stream"
    input_args = ["-rtsp_transport", "tcp"]
    info = %{status: "ok", streams: [%{"codec_type" => "video", "codec_name" => "h264"}]}

    on_exit(fn -> FFprobeStore.clear(name) end)

    assert :ok = FFprobeStore.complete(name, source, input_args, info)

    current_camera = %Camera{name: name, source: source, ffmpeg_input_args: input_args}

    changed_source = %Camera{
      name: name,
      source: "rtsp://example.invalid/other",
      ffmpeg_input_args: input_args
    }

    changed_args = %Camera{name: name, source: source, ffmpeg_input_args: []}

    assert FFprobeStore.get_current(current_camera) == info
    assert FFprobeStore.summary_current(current_camera).videoCodec == "h264"
    assert FFprobeStore.get_current(changed_source) == nil
    assert FFprobeStore.summary_current(changed_args) == nil
  end
end
