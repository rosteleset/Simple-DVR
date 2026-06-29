defmodule SesameDvr.Camera.FFmpegRunnerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.FFmpegRunner
  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.SourceFallback
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore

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
    def failure_reason(%{failure_reason: reason}), do: reason
    def failure_reason(_handle), do: nil

    def runtime_info(%{runtime_info: runtime_info}, _opts) when is_map(runtime_info) do
      Map.merge(default_runtime_info(), runtime_info)
    end

    def runtime_info(_handle, _opts) do
      default_runtime_info()
    end

    def runtime_info(handle), do: runtime_info(handle, [])

    defp default_runtime_info do
      %{
        native_thread_id: nil,
        native_thread_name: nil,
        metadata_persist_result: :skipped,
        ingest_stats: %{}
      }
    end
  end

  defmodule TestHealthProducer do
    def name, do: "ffmpeg_nif"
    def log_source, do: "ffmpeg_nif"
    def start(_config, _camera, _start_unix), do: {:error, :not_used}
    def stop(_handle, _timeout_ms, _signal_poll_ms), do: :ok
    def request_stop(_handle), do: :ok
    def alive?(_handle), do: raise("health check should use health/1")
    def failure_reason(_handle), do: nil

    def health(%{test_pid: pid, stats: stats}) do
      send(pid, :health_called)

      %{
        alive: true,
        status: "reconnecting",
        failure_reason: nil,
        native_thread_id: 123,
        native_thread_name: "native-test",
        ingest_stats: stats
      }
    end

    def runtime_info(%{test_pid: pid}, _opts) do
      send(pid, :runtime_info_called)
      raise "health check should not call runtime_info/2"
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

  test "starts through start gate without ffprobe preflight" do
    camera = %Camera{
      name: "cam_startup_probe",
      source: "rtsp://example.invalid/stream",
      enabled: true
    }

    old_config = Store.get()
    previous_probe_fun = Application.fetch_env(:sesame_dvr, :startup_ffprobe_start_fun)
    test_pid = self()

    Application.put_env(:sesame_dvr, :startup_ffprobe_start_fun, fn probe_camera, _opts ->
      send(test_pid, {:unexpected_startup_ffprobe, probe_camera.source})
      {:skip, :unexpected}
    end)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      restore_app_env(:startup_ffprobe_start_fun, previous_probe_fun)
    end)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    next_state =
      FFmpegRunner.handle_info(:start_ffmpeg, base_runner_state(camera))
      |> noreply_state()

    assert is_reference(next_state.start_gate_ref)
    SesameDvr.Camera.FFmpegStartGate.release(next_state.start_gate_ref)
    flush_start_gate_message()
    refute_receive {:unexpected_startup_ffprobe, _source}, 50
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

  test "health check uses compact producer health without full runtime info" do
    camera = %Camera{name: "cam_health", source: "rtsp://example.invalid/stream", enabled: true}
    old_config = Store.get()
    now_ms = System.system_time(:millisecond)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestHealthProducer,
      producer_handle: %{
        test_pid: self(),
        stats: %{
          packetsTotal: 42,
          bytesIn: 12_345,
          videoPackets: 40,
          audioPackets: 2,
          lastPacketUnixMs: now_ms
        }
      },
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second) - 5,
      restart_timer: nil,
      restart_delay_ms: 5_000,
      camera_stop_timeout_ms: 3_000,
      start_gate_ref: nil,
      source_failover_index: 0,
      source_health: %{index: 0, input_absent_since_ms: nil},
      metadata_persisted: true,
      metadata_persist_attempt_ms: nil
    }

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
    end)

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert next_state.recording_enabled == true
    assert_receive :health_called
    refute_received :runtime_info_called

    assert %{running: true, ingest_stats: stats} = RuntimeState.status(camera.name)
    assert RuntimeState.status(camera.name).producer_status == "reconnecting"
    assert stats.packetsTotal == 42
    assert stats.bytesIn == 12_345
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

  test "producer exit restarts current source without immediate fallback switch" do
    camera =
      camera_with_fallback("cam_source_exit_#{System.unique_integer([:positive])}")

    state = %{
      camera: camera,
      recording_enabled: true,
      port: :old_port,
      os_pid: nil,
      producer_handle: nil,
      ffmpeg_started_at_unix: nil,
      restart_timer: nil,
      restart_delay_ms: 1_000,
      source_failover_index: 0,
      log_partial: ""
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info({:EXIT, :old_port, :normal}, state)
    assert next_state.source_failover_index == 0
    assert is_reference(next_state.restart_timer)

    Process.cancel_timer(next_state.restart_timer)
  end

  test "health check does not switch to fallback before first source start" do
    camera =
      camera_with_fallback("cam_source_delayed_start_#{System.unique_integer([:positive])}")

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: nil,
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: nil,
      restart_timer: nil,
      restart_delay_ms: 1_000,
      camera_stop_timeout_ms: 3_000,
      source_failover_index: 0,
      source_health: %{index: 0, input_absent_since_ms: nil},
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert next_state.source_failover_index == 0
    refute Map.get(next_state, :last_source_failover_reason)

    if is_reference(next_state.restart_timer) do
      Process.cancel_timer(next_state.restart_timer)
    end
  end

  test "health check switches source after input has been absent for ten seconds" do
    camera =
      camera_with_fallback("cam_source_no_input_#{System.unique_integer([:positive])}")

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    now_unix_ms = System.system_time(:millisecond)

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: %{
        alive: true,
        runtime_info: %{
          ingest_stats: %{
            lastPacketUnixMs: now_unix_ms - 11_000,
            packetsTotal: 120,
            videoPackets: 120
          }
        }
      },
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second) - 30,
      restart_timer: nil,
      restart_delay_ms: 1_000,
      camera_stop_timeout_ms: 3_000,
      source_failover_index: 0,
      source_health: %{index: 0, input_absent_since_ms: nil, last_video_packets: 120},
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert next_state.source_failover_index == 1
    assert next_state.last_source_failover_reason == "no input packets for 11s"
    assert is_reference(next_state.restart_timer)

    Process.cancel_timer(next_state.restart_timer)
  end

  test "health check uses target fallback input absence threshold" do
    camera =
      camera_with_fallback("cam_source_custom_no_input_#{System.unique_integer([:positive])}",
        switch_after_input_absent_sec: 30
      )

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    now_unix_ms = System.system_time(:millisecond)

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: %{
        alive: true,
        runtime_info: %{
          ingest_stats: %{
            lastPacketUnixMs: now_unix_ms - 11_000,
            packetsTotal: 120,
            videoPackets: 120
          }
        }
      },
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second) - 30,
      restart_timer: nil,
      restart_delay_ms: 1_000,
      camera_stop_timeout_ms: 3_000,
      source_failover_index: 0,
      source_health: %{index: 0, input_absent_since_ms: nil, last_video_packets: 120},
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert next_state.source_failover_index == 0
    refute Map.get(next_state, :last_source_failover_reason)
  end

  test "health check does not use video absence threshold when input is fully stopped" do
    camera =
      camera_with_fallback("cam_source_stopped_input_#{System.unique_integer([:positive])}",
        switch_after_input_absent_sec: 30,
        switch_after_video_absent_sec: 20
      )

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    now_ms = System.monotonic_time(:millisecond)
    now_unix_ms = System.system_time(:millisecond)
    last_packet_unix_ms = now_unix_ms - 21_000

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: %{
        alive: true,
        runtime_info: %{
          ingest_stats: %{
            lastPacketUnixMs: last_packet_unix_ms,
            packetsTotal: 120,
            audioPackets: 100,
            videoPackets: 5
          }
        }
      },
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second) - 30,
      restart_timer: nil,
      restart_delay_ms: 1_000,
      camera_stop_timeout_ms: 3_000,
      source_failover_index: 0,
      source_health: %{
        index: 0,
        input_absent_since_ms: nil,
        last_input_packets: 120,
        last_audio_packets: 100,
        last_packet_unix_ms: last_packet_unix_ms,
        last_video_packets: 5,
        last_video_seen_at_ms: now_ms - 21_000
      },
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert next_state.source_failover_index == 0
    refute Map.get(next_state, :last_source_failover_reason)
  end

  test "health check does not use stale video absence older than current producer uptime" do
    camera =
      camera_with_fallback("cam_source_restart_video_#{System.unique_integer([:positive])}")

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    now_ms = System.monotonic_time(:millisecond)
    now_unix_ms = System.system_time(:millisecond)

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: %{
        alive: true,
        runtime_info: %{
          ingest_stats: %{
            lastPacketUnixMs: now_unix_ms,
            packetsTotal: 260,
            audioPackets: 255,
            videoPackets: 5
          }
        }
      },
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: div(now_unix_ms - 2_000, 1_000),
      restart_timer: nil,
      restart_delay_ms: 1_000,
      camera_stop_timeout_ms: 3_000,
      source_failover_index: 0,
      source_health: %{
        index: 0,
        input_absent_since_ms: nil,
        input_progressed: true,
        last_input_packets: 240,
        last_audio_packets: 235,
        last_packet_unix_ms: now_unix_ms - 30_000,
        last_video_packets: 5,
        last_video_seen_at_ms: now_ms - 30_000
      },
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert next_state.source_failover_index == 0
    refute Map.get(next_state, :last_source_failover_reason)
  end

  test "health check does not use stale input absence older than current producer uptime" do
    camera =
      camera_with_fallback("cam_source_restart_input_#{System.unique_integer([:positive])}")

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    now_ms = System.monotonic_time(:millisecond)
    now_unix_ms = System.system_time(:millisecond)

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: %{
        alive: true,
        runtime_info: %{ingest_stats: %{}}
      },
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: div(now_unix_ms - 2_000, 1_000),
      restart_timer: nil,
      restart_delay_ms: 1_000,
      camera_stop_timeout_ms: 3_000,
      source_failover_index: 0,
      source_health: %{
        index: 0,
        input_absent_since_ms: now_ms - 30_000,
        input_progressed: false,
        last_video_packets: 0,
        last_video_seen_at_ms: now_ms - 30_000
      },
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert next_state.source_failover_index == 0
    refute Map.get(next_state, :last_source_failover_reason)
  end

  test "health check switches source after video packets stop for twenty seconds" do
    camera =
      camera_with_fallback("cam_source_no_video_#{System.unique_integer([:positive])}")

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    now_ms = System.monotonic_time(:millisecond)
    now_unix_ms = System.system_time(:millisecond)

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: %{
        alive: true,
        runtime_info: %{
          ingest_stats: %{
            lastPacketUnixMs: now_unix_ms,
            packetsTotal: 240,
            audioPackets: 235,
            videoPackets: 5
          }
        }
      },
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second) - 30,
      restart_timer: nil,
      restart_delay_ms: 1_000,
      camera_stop_timeout_ms: 3_000,
      source_failover_index: 0,
      source_health: %{
        index: 0,
        input_absent_since_ms: nil,
        last_video_packets: 5,
        last_video_seen_at_ms: now_ms - 21_000
      },
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert next_state.source_failover_index == 1
    assert next_state.last_source_failover_reason == "no video packets for 21s"
    assert is_reference(next_state.restart_timer)

    Process.cancel_timer(next_state.restart_timer)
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

  test "leaves fast startup retry after repeated failures" do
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
      restart_failures: 3,
      restart_delay_ms: 30_000,
      log_partial: ""
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info({:EXIT, :old_port, :normal}, state)
    assert next_state.restart_failures == 4

    delay_ms = Process.read_timer(next_state.restart_timer)
    assert delay_ms > 200_000
    assert delay_ms <= 270_000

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

  test "looped video file EOF restarts immediately without increasing backoff" do
    camera = %Camera{
      name: "cam_loop_#{System.unique_integer([:positive])}",
      source: "/var/dvr/static/cam.loop.mp4",
      source_type: "video_file",
      enabled: true
    }

    old_config = Store.get()
    FFmpegLogStore.clear(camera.name)
    EventLogStore.clear()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      FFmpegLogStore.clear(camera.name)
      EventLogStore.clear()
    end)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: %{failure_reason: "video_file_eof"},
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second) - 7,
      restart_timer: nil,
      restart_failures: 16,
      restart_delay_ms: 20_000,
      camera_stop_timeout_ms: 3_000,
      source_failover_index: 0,
      source_health: %{index: 0, input_absent_since_ms: nil},
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert is_reference(next_state.restart_timer)
    assert next_state.restart_failures == 0
    assert next_state.last_producer_failure_reason == nil
    assert next_state.source_health.input_absent_since_ms == nil
    assert next_state.silent_looped_video_file_restart == true
    assert FFmpegLogStore.list(camera.name, 20) == []
    refute Enum.any?(EventLogStore.list(20), &String.contains?(&1.message, camera.name))

    delay_ms = Process.read_timer(next_state.restart_timer)
    assert delay_ms == false or delay_ms <= 10
    if is_integer(delay_ms), do: Process.cancel_timer(next_state.restart_timer)
    flush_start_ffmpeg_message()
  end

  test "looped video fallback keeps probing higher-priority source recovery while restarting" do
    camera = %Camera{
      name: "cam_loop_recovery_#{System.unique_integer([:positive])}",
      source: "rtsp://primary.example.invalid/stream",
      enabled: true,
      fallback_sources: [
        %SourceFallback{
          label: "video fallback",
          source: "/var/dvr/static/fallback.mp4",
          source_type: "video_file"
        }
      ]
    }

    old_config = Store.get()
    previous_probe_fun = Application.fetch_env(:sesame_dvr, :source_recovery_probe_fun)
    test_pid = self()

    Application.put_env(:sesame_dvr, :source_recovery_probe_fun, fn candidate, opts ->
      send(test_pid, {:source_recovery_probe_called, candidate.source, opts})
      %{status: "error", error: "still down"}
    end)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      restore_app_env(:source_recovery_probe_fun, previous_probe_fun)
    end)

    :sys.replace_state(Store, fn _state -> %{old_config | cameras: [camera]} end)

    state = %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: %{failure_reason: "video_file_eof"},
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second) - 7,
      restart_timer: nil,
      restart_failures: 3,
      restart_delay_ms: 20_000,
      camera_stop_timeout_ms: 3_000,
      source_failover_index: 1,
      last_source_recovery_probe_at_ms: nil,
      source_recovery_probe_ref: nil,
      source_health: %{index: 1, input_absent_since_ms: nil},
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil
    }

    assert {:noreply, next_state} = FFmpegRunner.handle_info(:health_check, state)
    assert next_state.source_failover_index == 1
    assert is_reference(next_state.restart_timer)
    assert is_reference(next_state.source_recovery_probe_ref)
    assert next_state.silent_looped_video_file_restart == true

    assert_receive {:source_recovery_probe_called, "rtsp://primary.example.invalid/stream", opts},
                   500

    assert opts[:timeout_ms] == 10_000
    assert_receive {ref, {:source_recovery_probe, nil}}, 500
    assert ref == next_state.source_recovery_probe_ref
    Process.demonitor(ref, [:flush])

    delay_ms = Process.read_timer(next_state.restart_timer)
    if is_integer(delay_ms), do: Process.cancel_timer(next_state.restart_timer)
    flush_start_ffmpeg_message()
  end

  defp camera_with_fallback(name, opts \\ []) do
    %Camera{
      name: name,
      source: "rtsp://primary.example.invalid/stream",
      enabled: true,
      fallback_sources: [
        %SourceFallback{
          label: "fallback 1",
          source: "udp://@239.10.10.10:5000",
          source_type: "udp_multicast",
          switch_after_input_absent_sec: Keyword.get(opts, :switch_after_input_absent_sec, 10),
          switch_after_video_absent_sec: Keyword.get(opts, :switch_after_video_absent_sec, 20)
        }
      ]
    }
  end

  defp flush_start_ffmpeg_message do
    receive do
      :start_ffmpeg -> :ok
    after
      0 -> :ok
    end
  end

  defp flush_start_gate_message do
    receive do
      {:ffmpeg_start_gate_granted, _ref} -> flush_start_gate_message()
    after
      0 -> :ok
    end
  end

  defp noreply_state({:noreply, state}), do: state
  defp noreply_state({:noreply, state, _timeout}), do: state

  defp base_runner_state(%Camera{} = camera) do
    %{
      camera: camera,
      recording_enabled: true,
      producer_module: TestProducer,
      producer_handle: nil,
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: nil,
      restart_timer: nil,
      restart_delay_ms: 1_000,
      camera_stop_timeout_ms: 3_000,
      start_gate_ref: nil,
      start_gate_granted_at_ms: nil,
      start_gate_release_timer: nil,
      stopping_for_restart: false,
      source_failover_index: 0,
      source_health: %{index: 0, input_absent_since_ms: nil},
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil
    }
  end

  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
end
