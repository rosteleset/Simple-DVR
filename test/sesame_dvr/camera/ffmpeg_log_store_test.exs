defmodule SesameDvr.Camera.FFmpegLogStoreTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.FFmpegLogStore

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

  test "runtime toggle disables appends and reads" do
    previous = Application.fetch_env(:sesame_dvr, :ffmpeg_log_store_enabled)
    Application.put_env(:sesame_dvr, :ffmpeg_log_store_enabled, false)

    on_exit(fn ->
      restore_app_env(:ffmpeg_log_store_enabled, previous)
      FFmpegLogStore.clear(@camera_name)
    end)

    FFmpegLogStore.append(@camera_name, :warning, "disabled ffmpeg event", %{source: "test"})

    assert [] = FFmpegLogStore.list(@camera_name, 10)
    assert %{streams: streams} = :sys.get_state(FFmpegLogStore)
    refute Map.has_key?(streams, @camera_name)
  end

  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
end
