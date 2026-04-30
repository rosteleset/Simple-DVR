defmodule SimpleMediaServer.IngestProfilerTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.RuntimeState
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.IngestProfiler

  test "profiles a running stream on the first sample without previous counters" do
    camera = %Camera{
      name: "ingest_profile_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/profile"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      restarting: false,
      ffmpeg_started_at_unix: System.system_time(:second),
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 999_999_999,
      native_thread_name: "dvr:test",
      ingest_stats: %{
        packetsTotal: 10,
        videoPackets: 9,
        audioPackets: 1,
        skippedPackets: 1,
        inputReadNs: 1_000_000,
        timestampNormalizeNs: 2_000_000,
        writePacketNs: 3_000_000
      },
      runner_pid: self()
    })

    profile = IngestProfiler.profile()

    assert profile.summary.runningStreams == 1
    assert [%{name: name, packetsTotal: 10, packetsPerSecond: nil}] = profile.streams
    assert name == camera.name
  end
end
