defmodule SimpleMediaServer.Camera.FFmpegRunnerTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.FFmpegRunner
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store

  test "ignores stale port messages" do
    state = %{port: nil, restart_timer: nil}

    assert {:noreply, ^state} = FFmpegRunner.handle_info({:old_port, {:data, "late log"}}, state)

    assert {:noreply, ^state} =
             FFmpegRunner.handle_info({:old_port, {:exit_status, 1}}, state)

    assert {:noreply, ^state} = FFmpegRunner.handle_info({:EXIT, :old_port, :normal}, state)
  end

  test "health check schedules restart when desired ffmpeg process is missing" do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream", enabled: true}
    config = %Config{ffmpeg_restart_delay_ms: 5_000}
    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    :sys.replace_state(Store, fn _state -> %{config | cameras: [camera]} end)

    state = %{
      camera: camera,
      config: config,
      recording_enabled: true,
      port: nil,
      os_pid: nil,
      restart_timer: nil,
      log_partial: ""
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert is_reference(next_state.restart_timer)
    assert next_state.port == nil
    assert next_state.os_pid == nil

    Process.cancel_timer(next_state.restart_timer)
  end
end
