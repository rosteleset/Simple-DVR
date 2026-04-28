defmodule SimpleMediaServer.Camera.FFmpegLogStoreTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.FFmpegLogStore

  @camera_name "ffmpeg_log_bound_test"

  setup do
    FFmpegLogStore.clear(@camera_name)

    on_exit(fn ->
      FFmpegLogStore.clear(@camera_name)
    end)

    :ok
  end

  test "bounds per-stream logs by byte size" do
    message = String.duplicate("x", 4_000)

    for index <- 1..300 do
      FFmpegLogStore.append(@camera_name, :info, "#{index}:#{message}", %{source: "test"})
    end

    %{streams: streams} = :sys.get_state(FFmpegLogStore)
    %{entries: entries, bytes: bytes} = Map.fetch!(streams, @camera_name)

    assert length(entries) < 120
    assert bytes <= 256_000
  end
end
