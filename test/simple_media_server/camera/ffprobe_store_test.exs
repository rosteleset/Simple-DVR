defmodule SimpleMediaServer.Camera.FFprobeStoreTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.FFprobeStore

  test "stores ffprobe info and throttles duplicate reservations" do
    name = "probe_store_#{System.unique_integer([:positive])}"
    source = "rtsp://example.invalid/stream"
    input_args = ["-rtsp_transport", "tcp"]
    info = %{status: "ok", streams: [%{"codec_name" => "h264"}]}

    on_exit(fn -> FFprobeStore.clear(name) end)

    assert FFprobeStore.get(name) == nil
    assert FFprobeStore.reserve(name, source, input_args, 60_000) == :ok
    assert FFprobeStore.reserve(name, source, input_args, 60_000) == {:skip, :running}

    assert :ok = FFprobeStore.complete(name, source, input_args, info)
    assert FFprobeStore.get(name) == info
    assert FFprobeStore.reserve(name, source, input_args, 60_000) == {:skip, :recent}
    assert FFprobeStore.reserve(name, "rtsp://example.invalid/other", input_args, 60_000) == :ok

    assert :ok = FFprobeStore.clear(name)
    assert FFprobeStore.get(name) == nil
  end
end
