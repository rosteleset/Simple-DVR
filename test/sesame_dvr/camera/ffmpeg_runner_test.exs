defmodule SesameDvr.Camera.FFmpegRunnerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.FFmpegRunner
  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store

  defmodule TestProducer do
    def name, do: "ffmpeg_nif"
    def log_source, do: "ffmpeg_nif"
    def start(_config, _camera, _start_unix), do: {:error, :not_used}
    def stop(_handle, _timeout_ms, _signal_poll_ms), do: :ok

    def request_stop(%{test_pid: pid}) do
      send(pid, :producer_stop_requested)
      :ok
    end

    def request_stop(_handle), do: :ok
    def alive?(%{alive: true}), do: true
    def alive?(_handle), do: false

    def runtime_info(_handle, _opts) do
      %{
        native_thread_id: nil,
        native_thread_name: nil,
        metadata_persist_result: :skipped,
        ingest_stats: %{}
      }
    end

    def runtime_info(handle), do: runtime_info(handle, [])
  end

  test "ignores stale port messages" do
    state = %{port: nil, restart_timer: nil}

    assert {:noreply, ^state} = FFmpegRunner.handle_info({:old_port, {:data, "late log"}}, state)

    assert {:noreply, ^state} =
             FFmpegRunner.handle_info({:old_port, {:exit_status, 1}}, state)

    assert {:noreply, ^state} = FFmpegRunner.handle_info({:EXIT, :old_port, :normal}, state)
  end

  test "ignores dropped process alias messages" do
    state = %{port: nil, restart_timer: nil}

    assert {:noreply, ^state} =
             FFmpegRunner.handle_info({[:alias | make_ref()], :dropped}, state)
  end

  test "reports ingest started time and uptime while producer is alive" do
    started_at_unix = System.system_time(:second) - 65

    state = %{
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: %{alive: true},
      port: nil,
      restart_timer: nil,
      os_pid: 123,
      ffmpeg_started_at_unix: started_at_unix,
      last_args: []
    }

    assert {:reply, status, ^state} = FFmpegRunner.handle_call(:status, self(), state)
    assert status.running == true
    assert status.ffmpeg_started_at_unix == started_at_unix
    assert status.ffmpeg_uptime_seconds >= 65
  end

  test "request stop asks producer to stop without blocking runner termination" do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream", enabled: true}

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: %{alive: true, test_pid: self()},
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second),
      restart_timer: make_ref(),
      restart_delay_ms: 5_000,
      camera_stop_timeout_ms: 3_000,
      start_gate_ref: nil,
      start_gate_granted_at_ms: nil,
      start_gate_release_timer: nil,
      stopping_for_restart: false,
      log_partial: ""
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_cast(:request_stop, state)
    assert_received :producer_stop_requested
    assert next_state.recording_enabled == false
    assert next_state.restart_timer == nil
    assert next_state.stop_requested == true

    assert {:reply, status, _state} = FFmpegRunner.handle_call(:status, self(), next_state)
    assert status.running == true
    assert status.stopping == true
  end

  test "redacts credentialed source URLs from captured ffmpeg logs" do
    camera_name = "ffmpeg_runner_redact_#{System.unique_integer([:positive])}"
    FFmpegLogStore.clear(camera_name)

    on_exit(fn ->
      FFmpegLogStore.clear(camera_name)
    end)

    port = make_ref()

    state = %{
      camera: %Camera{name: camera_name, source: "rtsp://video:secret@10.0.0.1/stream"},
      port: port,
      os_pid: 123,
      log_partial: ""
    }

    assert {:noreply, _state} =
             FFmpegRunner.handle_info(
               {port, {:data, "open rtsp://video:secret@10.0.0.1/stream failed\n"}},
               state
             )

    [entry] = FFmpegLogStore.list(camera_name)
    assert entry.message == "open rtsp://<redacted>@10.0.0.1/stream failed"
    refute entry.message =~ "secret"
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
    assert Process.read_timer(first_state.restart_timer) <= 2_000
    Process.cancel_timer(first_state.restart_timer)

    second_input = %{first_state | port: :old_port, restart_timer: nil}

    assert {:noreply, second_state} =
             FFmpegRunner.handle_info({:EXIT, :old_port, :normal}, second_input)

    assert second_state.restart_failures == 2
    assert Process.read_timer(second_state.restart_timer) > 1_000
    assert Process.read_timer(second_state.restart_timer) <= 3_000
    Process.cancel_timer(second_state.restart_timer)
  end

  test "caps configured restart backoff during runner startup recovery window" do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream", enabled: true}

    state = %{
      camera: camera,
      recording_enabled: true,
      port: :old_port,
      os_pid: nil,
      producer_handle: nil,
      ffmpeg_started_at_unix: nil,
      runner_started_at_ms: System.monotonic_time(:millisecond),
      restart_timer: nil,
      restart_failures: 2,
      restart_delay_ms: 30_000,
      log_partial: ""
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info({:EXIT, :old_port, :normal}, state)
    assert next_state.restart_failures == 3

    delay_ms = Process.read_timer(next_state.restart_timer)
    assert delay_ms >= 20_000
    assert delay_ms <= 25_000

    Process.cancel_timer(next_state.restart_timer)
  end

  test "returns to normal restart backoff after startup recovery window" do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream", enabled: true}

    state = %{
      camera: camera,
      recording_enabled: true,
      port: :old_port,
      os_pid: nil,
      producer_handle: nil,
      ffmpeg_started_at_unix: nil,
      runner_started_at_ms: System.monotonic_time(:millisecond) - 11 * 60_000,
      restart_timer: nil,
      restart_failures: 2,
      restart_delay_ms: 30_000,
      log_partial: ""
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info({:EXIT, :old_port, :normal}, state)
    assert next_state.restart_failures == 3

    delay_ms = Process.read_timer(next_state.restart_timer)
    assert delay_ms > 100_000
    assert delay_ms <= 150_000

    Process.cancel_timer(next_state.restart_timer)
  end
end
