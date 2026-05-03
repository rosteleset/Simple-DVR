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

  test "fills cache from runtime libavformat metadata" do
    name = "probe_store_runtime_#{System.unique_integer([:positive])}"
    source = "rtsp://example.invalid/stream"
    input_args = []

    on_exit(fn -> FFprobeStore.clear(name) end)

    assert :stored =
             FFprobeStore.put_runtime_metadata(name, source, input_args, %{
               streams: [
                 %{
                   "codec_type" => "video",
                   "codec_name" => "hevc",
                   "profile" => "Main",
                   "level" => 123,
                   "width" => 1920,
                   "height" => 1080,
                   "avg_frame_rate" => "25/1",
                   "bit_rate" => 3_000_000
                 },
                 %{"codec_type" => "audio", "codec_name" => "aac", "bit_rate" => 128_000}
               ],
               format: %{"bit_rate" => 3_128_000}
             })

    assert :current =
             FFprobeStore.put_runtime_metadata(name, source, input_args, %{
               streams: [%{"codec_type" => "video", "codec_name" => "h264"}],
               format: %{}
             })

    camera = %Camera{name: name, source: source, ffmpeg_input_args: input_args}

    assert %{status: "ok", streams: streams, format: %{"bit_rate" => 3_128_000}} =
             FFprobeStore.get_current(camera)

    assert [%{"codec_name" => "hevc"} | _] = streams

    assert FFprobeStore.summary_current(camera) == %{
             status: "ok",
             timestamp: FFprobeStore.summary_current(camera).timestamp,
             videoCodec: "hevc",
             videoWidth: 1920,
             videoHeight: 1080,
             videoFps: 25.0,
             audioCodec: "aac",
             bitRate: 3_128_000
           }
  end

  test "limits active reservations globally" do
    source = "rtsp://example.invalid/stream"
    input_args = ["-rtsp_transport", "tcp"]
    names = Enum.map(1..3, &"probe_store_limit_#{&1}_#{System.unique_integer([:positive])}")

    on_exit(fn -> Enum.each(names, &FFprobeStore.clear/1) end)

    assert FFprobeStore.reserve(Enum.at(names, 0), source, input_args, 60_000, 2) == :ok
    assert FFprobeStore.reserve(Enum.at(names, 1), source, input_args, 60_000, 2) == :ok

    assert FFprobeStore.reserve(Enum.at(names, 2), source, input_args, 60_000, 2) ==
             {:skip, :busy}

    assert :ok = FFprobeStore.complete(Enum.at(names, 0), source, input_args, %{status: "ok"})
    assert FFprobeStore.reserve(Enum.at(names, 2), source, input_args, 60_000, 2) == :ok
  end
end
