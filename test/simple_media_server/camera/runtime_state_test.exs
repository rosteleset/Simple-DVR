defmodule SimpleMediaServer.Camera.RuntimeStateTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.RuntimeState
  alias SimpleMediaServer.Config.Camera

  test "builds runtime status snapshots from ETS status and overrides" do
    camera_name = "runtime_state_cam_#{System.unique_integer([:positive])}"
    camera = %Camera{name: camera_name, source: "rtsp://example.invalid/stream", enabled: false}
    started_at_unix = System.system_time(:second) - 5

    on_exit(fn ->
      RuntimeState.clear(camera_name)
      RuntimeState.clear_status(camera_name)
    end)

    RuntimeState.set(camera_name, :started)

    RuntimeState.put_status(camera_name, %{
      enabled: true,
      running: true,
      restarting: false,
      os_pid: 1234,
      ffmpeg_started_at_unix: started_at_unix,
      last_args: ["ffmpeg_nif", "--source", camera_name],
      ingest_producer: "ffmpeg_nif",
      native_thread_id: 4567,
      native_thread_name: "dvr:cam1",
      ingest_stats: %{packetsTotal: 12, writePacketNs: 34}
    })

    status = RuntimeState.runtime_statuses([camera]) |> Map.fetch!(camera_name)

    assert status.running == true
    assert status.restarting == false
    assert status.supervisor_running == true
    assert status.runtime_desired == true
    assert status.runtime_override == "started"
    assert status.os_pid == 1234
    assert status.ffmpeg_started_at_unix == started_at_unix
    assert status.ffmpeg_uptime_seconds >= 5
    assert status.last_args == ["ffmpeg_nif", "--source", camera_name]
    assert status.ingest_producer == "ffmpeg_nif"
    assert status.native_thread_id == 4567
    assert status.native_thread_name == "dvr:cam1"
    assert status.ingest_stats == %{packetsTotal: 12, writePacketNs: 34}
    refute Map.has_key?(status, :runner_pid)
  end

  test "falls back to stopped status when no runner snapshot exists" do
    camera_name = "runtime_state_missing_cam_#{System.unique_integer([:positive])}"
    camera = %Camera{name: camera_name, source: "rtsp://example.invalid/stream", enabled: true}

    on_exit(fn ->
      RuntimeState.clear(camera_name)
      RuntimeState.clear_status(camera_name)
    end)

    RuntimeState.set(camera_name, :stopped)

    status = RuntimeState.runtime_statuses([camera]) |> Map.fetch!(camera_name)

    assert status.running == false
    assert status.restarting == false
    assert status.supervisor_running == false
    assert status.runtime_desired == false
    assert status.runtime_override == "stopped"
    assert status.ffmpeg_started_at_unix == nil
    assert status.ffmpeg_uptime_seconds == nil
  end
end
