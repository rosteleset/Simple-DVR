defmodule SesameDvr.Failover.BackupTriggerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.Store
  alias SesameDvr.Failover.BackupTrigger
  alias SesameDvr.Failover.EventStore
  alias SesameDvr.LicenseGuard

  @backup_name "cam1-backup"

  setup do
    pid = ensure_worker_started()
    old_config = Store.get()
    old_health_fun = Application.fetch_env(:sesame_dvr, :failover_backup_peer_health_fun)
    old_start_fun = Application.fetch_env(:sesame_dvr, :failover_backup_runtime_start_fun)
    old_stop_fun = Application.fetch_env(:sesame_dvr, :failover_backup_runtime_stop_fun)
    old_license_guard = :sys.get_state(LicenseGuard)

    dvr_root =
      Path.join(
        System.tmp_dir!(),
        "sesame_dvr_backup_trigger_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(dvr_root)
    :sys.replace_state(pid, fn _state -> %{streams: %{}, timer: nil} end)
    clear_event_store()
    FFmpegLogStore.clear(@backup_name)

    on_exit(fn ->
      test_stream_names = current_config_stream_names()

      restore_app_env(:failover_backup_peer_health_fun, old_health_fun)
      restore_app_env(:failover_backup_runtime_start_fun, old_start_fun)
      restore_app_env(:failover_backup_runtime_stop_fun, old_stop_fun)
      :sys.replace_state(Store, fn _state -> old_config end)
      restore_license_guard(old_license_guard)

      if Process.alive?(pid) do
        :sys.replace_state(pid, fn _state -> %{streams: %{}, timer: nil} end)
      end

      Enum.each([@backup_name | test_stream_names], &RuntimeState.clear/1)
      FFmpegLogStore.clear(@backup_name)
      File.rm_rf!(dvr_root)
    end)

    {:ok, dvr_root: dvr_root, pid: pid}
  end

  test "uses failure and recovery hysteresis before start and stop", %{
    dvr_root: dvr_root,
    pid: pid
  } do
    parent = self()
    configure_backup_stream(dvr_root, poll_interval_sec: 0)
    configure_runtime_hooks(parent)

    outcomes =
      start_outcomes([
        {:error, :first_failure},
        {:error, :second_failure},
        {:ok, healthy_response()},
        {:ok, healthy_response()},
        {:ok, healthy_response()}
      ])

    Application.put_env(:sesame_dvr, :failover_backup_peer_health_fun, fn _peer_url, _failover ->
      next_outcome(outcomes)
    end)

    first = trigger_tick(pid)
    assert first.state == "probing_master"
    refute_receive {:backup_started, @backup_name}, 20

    second = trigger_tick(pid)
    assert second.state == "recording_due_to_failover"
    assert_receive {:backup_started, @backup_name}

    third = trigger_tick(pid)
    assert third.state == "recording_due_to_failover"
    refute_receive {:backup_stopped, @backup_name}, 20

    fourth = trigger_tick(pid)
    assert fourth.state == "master_recovery_observed"
    refute_receive {:backup_stopped, @backup_name}, 20

    fifth = trigger_tick(pid)
    assert fifth.state == "standby"
    assert_receive {:backup_stopped, @backup_name}
    wait_for_stream_log(@backup_name, "backup_recording_started")
    wait_for_stream_log(@backup_name, "backup_recording_stopped")
  end

  test "integration: stable master failure starts backup runtime", %{
    dvr_root: dvr_root,
    pid: pid
  } do
    parent = self()
    configure_backup_stream(dvr_root, poll_interval_sec: 0)
    configure_runtime_hooks(parent)

    outcomes = start_outcomes([{:error, :timeout}, {:error, :timeout}])

    Application.put_env(:sesame_dvr, :failover_backup_peer_health_fun, fn _peer_url, _failover ->
      next_outcome(outcomes)
    end)

    assert trigger_tick(pid).state == "probing_master"
    entry = trigger_tick(pid)

    assert entry.state == "recording_due_to_failover"
    assert entry.failureCount == 2
    assert RuntimeState.get(@backup_name) == :started
    assert_receive {:backup_started, @backup_name}
    wait_for_transition_event(@backup_name, "recording_due_to_failover")
  end

  test "integration: stable master recovery stops backup runtime after recovery hysteresis", %{
    dvr_root: dvr_root,
    pid: pid
  } do
    parent = self()
    configure_backup_stream(dvr_root, poll_interval_sec: 0)
    configure_runtime_hooks(parent)

    outcomes =
      start_outcomes([
        {:error, :timeout},
        {:error, :timeout},
        {:ok, healthy_response()},
        {:ok, healthy_response()},
        {:ok, healthy_response()}
      ])

    Application.put_env(:sesame_dvr, :failover_backup_peer_health_fun, fn _peer_url, _failover ->
      next_outcome(outcomes)
    end)

    assert trigger_tick(pid).state == "probing_master"
    assert trigger_tick(pid).state == "recording_due_to_failover"
    assert_receive {:backup_started, @backup_name}
    assert RuntimeState.get(@backup_name) == :started

    assert trigger_tick(pid).state == "recording_due_to_failover"
    assert trigger_tick(pid).state == "master_recovery_observed"
    entry = trigger_tick(pid)

    assert entry.state == "standby"
    assert RuntimeState.get(@backup_name) == nil
    assert_receive {:backup_stopped, @backup_name}
    wait_for_transition_event(@backup_name, "standby")
  end

  test "hot-buffer keeps backup runtime started while master is healthy and after recovery", %{
    dvr_root: dvr_root,
    pid: pid
  } do
    parent = self()

    configure_backup_stream(dvr_root,
      poll_interval_sec: 0,
      hot_buffer_enabled: true,
      hot_buffer_duration_sec: 300
    )

    configure_runtime_hooks(parent)

    outcomes =
      start_outcomes([
        {:ok, healthy_response()},
        {:error, :timeout},
        {:error, :timeout},
        {:ok, healthy_response()},
        {:ok, healthy_response()},
        {:ok, healthy_response()}
      ])

    Application.put_env(:sesame_dvr, :failover_backup_peer_health_fun, fn _peer_url, _failover ->
      next_outcome(outcomes)
    end)

    healthy_entry = trigger_tick(pid)
    assert healthy_entry.state == "standby"
    assert healthy_entry.hotBufferActive == true
    assert RuntimeState.get(@backup_name) == :started
    assert_receive {:backup_started, @backup_name}

    assert trigger_tick(pid).state == "probing_master"
    assert trigger_tick(pid).state == "recording_due_to_failover"
    refute_receive {:backup_started, @backup_name}, 20

    assert trigger_tick(pid).state == "recording_due_to_failover"
    assert trigger_tick(pid).state == "master_recovery_observed"
    recovered_entry = trigger_tick(pid)

    assert recovered_entry.state == "standby"
    assert recovered_entry.hotBufferActive == true
    assert RuntimeState.get(@backup_name) == :started
    refute_receive {:backup_stopped, @backup_name}, 20
  end

  test "load simulation: stable failure starts many backup runtimes on one node", %{
    dvr_root: dvr_root,
    pid: pid
  } do
    parent = self()
    stream_names = for index <- 1..50, do: "load-cam-#{index}-backup"

    configure_backup_streams(dvr_root, stream_names,
      poll_interval_sec: 0,
      failure_threshold: 1,
      recovery_threshold: 2
    )

    configure_runtime_hooks(parent)

    Application.put_env(:sesame_dvr, :failover_backup_peer_health_fun, fn _peer_url, _failover ->
      {:error, :node_down}
    end)

    send(pid, :tick)

    Enum.each(stream_names, fn stream_name ->
      assert wait_for_trigger_state(stream_name, "recording_due_to_failover")
      assert RuntimeState.get(stream_name) == :started
    end)

    started =
      for _ <- stream_names do
        assert_receive {:backup_started, stream_name}, 500
        stream_name
      end

    assert MapSet.new(started) == MapSet.new(stream_names)
  end

  test "stores a jittered next probe deadline after polling", %{dvr_root: dvr_root, pid: pid} do
    configure_backup_stream(dvr_root, poll_interval_sec: 10)

    outcomes = start_outcomes([{:error, :peer_timeout}])

    Application.put_env(:sesame_dvr, :failover_backup_peer_health_fun, fn _peer_url, _failover ->
      next_outcome(outcomes)
    end)

    entry = trigger_tick(pid)

    assert entry.state == "probing_master"
    assert is_integer(entry.lastPollJitterMs)
    assert entry.lastPollJitterMs in 0..2_000

    next_delay_ms = entry.nextProbeAtMs - entry.lastProbeAtMs
    assert next_delay_ms in 10_000..12_000
  end

  test "disabled failover license stops active backup runtime", %{dvr_root: dvr_root, pid: pid} do
    parent = self()

    configure_backup_stream(dvr_root,
      poll_interval_sec: 0,
      hot_buffer_enabled: true,
      hot_buffer_duration_sec: 300
    )

    configure_runtime_hooks(parent)

    assert {:ok, %{state: "recording_due_to_failover"}} = BackupTrigger.force_start(@backup_name)
    assert_receive {:backup_started, @backup_name}
    assert RuntimeState.get(@backup_name) == :started

    with_license_features(["protected"])
    entry = trigger_tick(pid)

    assert entry.state == "license_blocked"
    assert entry.lastError =~ "dvr_failover"
    assert RuntimeState.get(@backup_name) == nil
    assert_receive {:backup_stopped, @backup_name}

    assert {:error, {:feature_disabled, "dvr_failover"}} =
             BackupTrigger.force_start(@backup_name)
  end

  defp configure_backup_stream(dvr_root, opts) do
    configure_backup_streams(dvr_root, [@backup_name], opts)
  end

  defp configure_backup_streams(dvr_root, stream_names, opts) do
    poll_interval_sec = Keyword.fetch!(opts, :poll_interval_sec)
    failure_threshold = Keyword.get(opts, :failure_threshold, 2)
    recovery_threshold = Keyword.get(opts, :recovery_threshold, 2)
    hot_buffer_enabled = Keyword.get(opts, :hot_buffer_enabled, false)
    hot_buffer_duration_sec = Keyword.get(opts, :hot_buffer_duration_sec, 300)

    cameras =
      Enum.map(stream_names, fn stream_name ->
        peer_name = String.replace_suffix(stream_name, "-backup", "")

        failover = %Failover{
          mode: "backup",
          peer_url:
            "https://master.example.invalid/api/failover/streams/#{peer_name}?token=viewer-token",
          poll_interval_sec: poll_interval_sec,
          failure_threshold: failure_threshold,
          recovery_threshold: recovery_threshold,
          stable_recovery_duration_sec: 0,
          failover_start_cooldown_sec: 0,
          failover_stop_delay_sec: 0,
          hot_buffer_enabled: hot_buffer_enabled,
          hot_buffer_duration_sec: hot_buffer_duration_sec
        }

        %Camera{
          name: stream_name,
          source: "rtsp://example.invalid/#{stream_name}",
          enabled: false,
          failover: failover
        }
      end)

    config = %Config{
      dvr_root: dvr_root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: cameras
    }

    :sys.replace_state(Store, fn _state -> config end)
  end

  defp configure_runtime_hooks(parent) do
    Application.put_env(:sesame_dvr, :failover_backup_runtime_start_fun, fn camera ->
      send(parent, {:backup_started, camera.name})
      :ok
    end)

    Application.put_env(:sesame_dvr, :failover_backup_runtime_stop_fun, fn camera_name ->
      send(parent, {:backup_stopped, camera_name})
      :ok
    end)
  end

  defp trigger_tick(pid) do
    send(pid, :tick)
    BackupTrigger.status(@backup_name)
  end

  defp wait_for_trigger_state(camera_name, expected_state, attempts \\ 50)

  defp wait_for_trigger_state(camera_name, expected_state, 0) do
    flunk(
      "backup trigger state #{expected_state} did not appear for #{camera_name}: " <>
        inspect(BackupTrigger.status(camera_name))
    )
  end

  defp wait_for_trigger_state(camera_name, expected_state, attempts) do
    case BackupTrigger.status(camera_name) do
      %{state: ^expected_state} ->
        true

      _other ->
        Process.sleep(20)
        wait_for_trigger_state(camera_name, expected_state, attempts - 1)
    end
  end

  defp healthy_response do
    %{
      "recordingState" => "recording",
      "liveState" => "online",
      "archiveWritable" => true,
      "storageWritable" => true,
      "lastSegmentAgeSec" => 0,
      "updatedAt" => System.system_time(:second)
    }
  end

  defp start_outcomes(outcomes) do
    start_supervised!({Agent, fn -> outcomes end})
  end

  defp next_outcome(agent) do
    Agent.get_and_update(agent, fn
      [next | rest] -> {next, rest}
      [] -> {{:error, :unexpected_extra_probe}, []}
    end)
  end

  defp ensure_worker_started do
    case Process.whereis(BackupTrigger) do
      pid when is_pid(pid) -> pid
      _other -> start_supervised!({BackupTrigger, []})
    end
  end

  defp clear_event_store do
    case Process.whereis(EventStore) do
      pid when is_pid(pid) -> :sys.replace_state(pid, fn _state -> %{} end)
      _other -> :ok
    end
  end

  defp current_config_stream_names do
    case Store.get() do
      %Config{cameras: cameras} -> Enum.map(cameras, & &1.name)
      _other -> []
    end
  end

  defp wait_for_transition_event(camera_name, state, attempts \\ 50)

  defp wait_for_transition_event(camera_name, state, 0) do
    event_state = EventStore.stream_state(camera_name)
    flunk("transition event #{state} did not reach event store: #{inspect(event_state)}")
  end

  defp wait_for_transition_event(camera_name, state, attempts) do
    event_state = EventStore.stream_state(camera_name)

    if Enum.any?(
         Map.get(event_state, "events", []),
         &(&1["kind"] == "state_transition" and &1["state"] == state)
       ) do
      :ok
    else
      Process.sleep(20)
      wait_for_transition_event(camera_name, state, attempts - 1)
    end
  end

  defp wait_for_stream_log(camera_name, event, attempts \\ 50)

  defp wait_for_stream_log(camera_name, event, 0) do
    flunk(
      "stream log #{event} did not appear for #{camera_name}: " <>
        inspect(FFmpegLogStore.list(camera_name, 20))
    )
  end

  defp wait_for_stream_log(camera_name, event, attempts) do
    if Enum.any?(FFmpegLogStore.list(camera_name, 20), &(Map.get(&1, :event) == event)) do
      :ok
    else
      Process.sleep(20)
      wait_for_stream_log(camera_name, event, attempts - 1)
    end
  end

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)

  defp with_license_features(features) do
    fake_status = %{
      status: "valid",
      valid: true,
      license: %{features: features, limits: %{}},
      lease: %{valid: false, status: "not_configured"},
      effective: %{valid: true, reason: nil}
    }

    :persistent_term.put({LicenseGuard, :status}, fake_status)

    :sys.replace_state(LicenseGuard, fn state ->
      %{state | status: fake_status, refresh_interval_ms: 0, timer: nil}
    end)
  end

  defp restore_license_guard(old_state) do
    :sys.replace_state(LicenseGuard, fn _state -> %{old_state | timer: nil} end)

    case Map.get(old_state, :status) do
      status when is_map(status) -> :persistent_term.put({LicenseGuard, :status}, status)
      _other -> :persistent_term.erase({LicenseGuard, :status})
    end
  rescue
    ArgumentError -> :ok
  end
end
