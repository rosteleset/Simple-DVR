defmodule SesameDvr.Camera.RuntimeStateTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Camera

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

  test "tracks running ffmpeg_nif count without scanning runtime statuses" do
    camera_name = "runtime_state_count_cam_#{System.unique_integer([:positive])}"
    other_name = "#{camera_name}_other"
    base_count = RuntimeState.running_ffmpeg_nif_count()

    on_exit(fn ->
      RuntimeState.clear_status(camera_name)
      RuntimeState.clear_status(other_name)
    end)

    RuntimeState.put_status(camera_name, %{
      running: true,
      ingest_producer: "ffmpeg_nif"
    })

    assert RuntimeState.running_ffmpeg_nif_count() == base_count + 1

    RuntimeState.put_status(camera_name, %{
      running: true,
      ingest_producer: "hls_passthrough"
    })

    assert RuntimeState.running_ffmpeg_nif_count() == base_count

    RuntimeState.put_status(other_name, %{
      running: false,
      ingest_producer: "ffmpeg_nif"
    })

    assert RuntimeState.running_ffmpeg_nif_count() == base_count

    RuntimeState.put_status(camera_name, %{
      running: true,
      ingest_producer: "ffmpeg_nif"
    })

    assert RuntimeState.running_ffmpeg_nif_count() == base_count + 1

    RuntimeState.clear_status(camera_name)

    assert RuntimeState.running_ffmpeg_nif_count() == base_count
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

  test "runtime autostart guard blocks config default but not explicit overrides" do
    old_env = System.get_env("SESAME_DVR_CAMERA_RUNTIME_AUTOSTART")
    old_app = Application.fetch_env(:sesame_dvr, :camera_runtime_autostart)
    camera_name = "runtime_state_autostart_cam_#{System.unique_integer([:positive])}"
    camera = %Camera{name: camera_name, source: "rtsp://example.invalid/stream", enabled: true}

    on_exit(fn ->
      restore_env("SESAME_DVR_CAMERA_RUNTIME_AUTOSTART", old_env)
      restore_app_env(:camera_runtime_autostart, old_app)
      RuntimeState.clear(camera_name)
      RuntimeState.clear_status(camera_name)
    end)

    System.put_env("SESAME_DVR_CAMERA_RUNTIME_AUTOSTART", "0")
    Application.put_env(:sesame_dvr, :camera_runtime_autostart, true)

    refute RuntimeState.runtime_enabled?(camera_name, true)
    status = RuntimeState.runtime_statuses([camera]) |> Map.fetch!(camera_name)
    assert status.runtime_desired == false
    assert status.runtime_override == nil

    RuntimeState.set(camera_name, :started)
    assert RuntimeState.runtime_enabled?(camera_name, true)
    status = RuntimeState.runtime_statuses([camera]) |> Map.fetch!(camera_name)
    assert status.runtime_desired == true
    assert status.runtime_override == "started"

    RuntimeState.set(camera_name, :stopped)
    refute RuntimeState.runtime_enabled?(camera_name, true)
    status = RuntimeState.runtime_statuses([camera]) |> Map.fetch!(camera_name)
    assert status.runtime_desired == false
    assert status.runtime_override == "stopped"
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
end
