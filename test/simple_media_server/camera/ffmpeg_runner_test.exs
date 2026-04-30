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

  test "reports ffmpeg started time and uptime while port is alive" do
    cat = System.find_executable("cat")
    assert is_binary(cat)

    started_at_unix = System.system_time(:second) - 65
    port = Port.open({:spawn_executable, cat}, [:binary])

    state = %{
      recording_enabled: true,
      port: port,
      restart_timer: nil,
      os_pid: 123,
      ffmpeg_started_at_unix: started_at_unix,
      last_args: []
    }

    assert {:reply, status, ^state} = FFmpegRunner.handle_call(:status, self(), state)
    assert status.running == true
    assert status.ffmpeg_started_at_unix == started_at_unix
    assert status.ffmpeg_uptime_seconds >= 65

    Port.close(port)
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
    assert next_state.restart_failures == 1
    assert next_state.port == nil
    assert next_state.os_pid == nil

    Process.cancel_timer(next_state.restart_timer)
  end

  test "backs off repeated restart scheduling" do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream", enabled: true}

    state = %{
      camera: camera,
      recording_enabled: true,
      port: :old_port,
      os_pid: nil,
      producer_handle: nil,
      ffmpeg_started_at_unix: nil,
      restart_timer: nil,
      restart_delay_ms: 1_000,
      log_partial: ""
    }

    assert {:noreply, first_state} = FFmpegRunner.handle_info({:EXIT, :old_port, :normal}, state)
    assert first_state.restart_failures == 1
    assert Process.read_timer(first_state.restart_timer) <= 1_000
    Process.cancel_timer(first_state.restart_timer)

    second_input = %{first_state | port: :old_port, restart_timer: nil}

    assert {:noreply, second_state} =
             FFmpegRunner.handle_info({:EXIT, :old_port, :normal}, second_input)

    assert second_state.restart_failures == 2
    assert Process.read_timer(second_state.restart_timer) > 1_000
    Process.cancel_timer(second_state.restart_timer)
  end
end
