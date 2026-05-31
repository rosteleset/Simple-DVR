defmodule SesameDvr.Failover.RepairWorkerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Failover.RepairWorker
  alias SesameDvr.LicenseGuard

  setup do
    old_config = Store.get()
    old_repair_fun = Application.fetch_env(:sesame_dvr, :failover_repair_run_fun)
    old_license_guard = :sys.get_state(LicenseGuard)

    camera = %Camera{
      name: "repair-worker-cam-#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/stream",
      enabled: true,
      failover: %Failover{
        mode: "master",
        peer_url: "https://backup.example.invalid/api/failover/streams/cam-backup?token=t",
        repair_enabled: true,
        repair_poll_interval_sec: 1
      }
    }

    config = %Config{
      dvr_root: Path.join(System.tmp_dir!(), "sesame_repair_worker"),
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera]
    }

    :sys.replace_state(Store, fn _state -> config end)
    with_license_features(["dvr_failover"])

    on_exit(fn ->
      restore_app_env(:failover_repair_run_fun, old_repair_fun)
      :sys.replace_state(Store, fn _state -> old_config end)
      restore_license_guard(old_license_guard)
      RuntimeState.clear(camera.name)
      RuntimeState.clear_status(camera.name)
      DiskFlowMetrics.reset!()
    end)

    {:ok, camera: camera}
  end

  test "automatic repair pauses while master stream runtime is manually stopped", %{
    camera: camera
  } do
    parent = self()
    camera_name = camera.name

    Application.put_env(:sesame_dvr, :failover_repair_run_fun, fn repaired_camera, opts ->
      send(parent, {:repair_run, repaired_camera.name, Keyword.get(opts, :auto)})
      {:ok, %{results: []}}
    end)

    RuntimeState.set(camera.name, :stopped)

    assert {:noreply, state, :hibernate} =
             RepairWorker.handle_info(:tick, %{streams: %{}, timer: nil})

    refute_receive {:repair_run, ^camera_name, _auto}, 100
    assert get_in(state, [:streams, camera_name, :status]) == "paused"
    assert get_in(state, [:streams, camera_name, :reason]) == "runtime_stopped"

    RuntimeState.set(camera.name, :started)

    assert {:noreply, _state, :hibernate} = RepairWorker.handle_info(:tick, state)
    assert_receive {:repair_run, ^camera_name, true}, 100
  end

  test "automatic repair stays idle after master is caught up and healthy", %{
    camera: camera
  } do
    parent = self()
    camera_name = camera.name

    RuntimeState.put_status(camera.name, %{
      running: true,
      ffmpeg_started_at_unix: 1_700_000_000
    })

    DiskFlowMetrics.record_archive_bytes(camera.name, 1, System.system_time(:millisecond))

    Application.put_env(:sesame_dvr, :failover_repair_run_fun, fn repaired_camera, opts ->
      send(parent, {:repair_run, repaired_camera.name, Keyword.get(opts, :auto)})

      {:ok,
       %{
         remoteSegments: 0,
         missingSegments: 0,
         overlapSegments: 0,
         importedSegments: 0,
         skippedSegments: 0,
         failedSegments: 0,
         results: []
       }}
    end)

    assert {:noreply, state, :hibernate} =
             RepairWorker.handle_info(:tick, %{streams: %{}, timer: nil})

    assert_receive {:repair_run, ^camera_name, true}, 100
    assert get_in(state, [:streams, camera_name, :status]) == "caught_up"

    DiskFlowMetrics.record_archive_bytes(camera.name, 1, System.system_time(:millisecond))

    assert {:noreply, state, :hibernate} = RepairWorker.handle_info(:tick, state)

    refute_receive {:repair_run, ^camera_name, true}, 100
    assert get_in(state, [:streams, camera_name, :status]) == "caught_up"
    assert get_in(state, [:streams, camera_name, :reason]) == "master_current"
  end

  test "automatic repair follows up after importing segments before going idle", %{
    camera: camera
  } do
    parent = self()
    camera_name = camera.name

    RuntimeState.put_status(camera.name, %{
      running: true,
      ffmpeg_started_at_unix: 1_700_000_000
    })

    DiskFlowMetrics.record_archive_bytes(camera.name, 1, System.system_time(:millisecond))

    summaries =
      start_supervised!(
        {Agent,
         fn ->
           [
             %{
               remoteSegments: 2,
               missingSegments: 2,
               overlapSegments: 0,
               importedSegments: 2,
               skippedSegments: 0,
               failedSegments: 0,
               results: []
             },
             %{
               remoteSegments: 2,
               missingSegments: 0,
               overlapSegments: 2,
               importedSegments: 0,
               skippedSegments: 2,
               failedSegments: 0,
               results: []
             }
           ]
         end}
      )

    Application.put_env(:sesame_dvr, :failover_repair_run_fun, fn repaired_camera, opts ->
      summary =
        Agent.get_and_update(summaries, fn
          [next | rest] -> {next, rest}
          [] -> {flunk("repair should be idle after overlap-only confirmation"), []}
        end)

      send(parent, {:repair_run, repaired_camera.name, Keyword.get(opts, :auto), summary})
      {:ok, summary}
    end)

    assert {:noreply, state, :hibernate} =
             RepairWorker.handle_info(:tick, %{streams: %{}, timer: nil})

    assert_receive {:repair_run, ^camera_name, true, %{importedSegments: 2}}, 100
    assert get_in(state, [:streams, camera_name, :status]) == "ok"

    DiskFlowMetrics.record_archive_bytes(camera.name, 1, System.system_time(:millisecond))

    assert {:noreply, state, :hibernate} = RepairWorker.handle_info(:tick, state)

    assert_receive {:repair_run, ^camera_name, true, %{missingSegments: 0, overlapSegments: 2}}, 100
    assert get_in(state, [:streams, camera_name, :status]) == "caught_up"

    DiskFlowMetrics.record_archive_bytes(camera.name, 1, System.system_time(:millisecond))

    assert {:noreply, state, :hibernate} = RepairWorker.handle_info(:tick, state)

    refute_receive {:repair_run, ^camera_name, true, _summary}, 100
    assert get_in(state, [:streams, camera_name, :status]) == "caught_up"
    assert get_in(state, [:streams, camera_name, :reason]) == "master_current"
  end

  test "automatic repair waits through stale master writes and runs after recovery", %{
    camera: camera
  } do
    parent = self()
    camera_name = camera.name

    RuntimeState.put_status(camera.name, %{
      running: true,
      ffmpeg_started_at_unix: 1_700_000_000
    })

    DiskFlowMetrics.record_archive_bytes(camera.name, 1, System.system_time(:millisecond))

    Application.put_env(:sesame_dvr, :failover_repair_run_fun, fn repaired_camera, opts ->
      send(parent, {:repair_run, repaired_camera.name, Keyword.get(opts, :auto)})

      {:ok,
       %{
         remoteSegments: 0,
         missingSegments: 0,
         overlapSegments: 0,
         importedSegments: 0,
         skippedSegments: 0,
         failedSegments: 0,
         results: []
       }}
    end)

    assert {:noreply, state, :hibernate} =
             RepairWorker.handle_info(:tick, %{streams: %{}, timer: nil})

    assert_receive {:repair_run, ^camera_name, true}, 100

    DiskFlowMetrics.record_archive_bytes(
      camera.name,
      1,
      System.system_time(:millisecond) - 120_000
    )

    assert {:noreply, state, :hibernate} = RepairWorker.handle_info(:tick, state)

    refute_receive {:repair_run, ^camera_name, true}, 100
    assert get_in(state, [:streams, camera_name, :status]) == "waiting_master_recovery"
    assert get_in(state, [:streams, camera_name, :reason]) == "master_not_fresh"

    DiskFlowMetrics.record_archive_bytes(camera.name, 1, System.system_time(:millisecond))

    assert {:noreply, state, :hibernate} = RepairWorker.handle_info(:tick, state)

    assert_receive {:repair_run, ^camera_name, true}, 100
    assert get_in(state, [:streams, camera_name, :status]) == "caught_up"
  end

  test "automatic repair retries after backup transport errors", %{
    camera: camera
  } do
    parent = self()
    camera_name = camera.name

    RuntimeState.put_status(camera.name, %{
      running: true,
      ffmpeg_started_at_unix: 1_700_000_000
    })

    DiskFlowMetrics.record_archive_bytes(camera.name, 1, System.system_time(:millisecond))

    Application.put_env(:sesame_dvr, :failover_repair_run_fun, fn repaired_camera, opts ->
      send(parent, {:repair_run, repaired_camera.name, Keyword.get(opts, :auto)})
      {:error, :backup_unavailable}
    end)

    assert {:noreply, state, :hibernate} =
             RepairWorker.handle_info(:tick, %{streams: %{}, timer: nil})

    assert_receive {:repair_run, ^camera_name, true}, 100
    assert get_in(state, [:streams, camera_name, :status]) == "error"

    assert {:noreply, _state, :hibernate} = RepairWorker.handle_info(:tick, state)

    assert_receive {:repair_run, ^camera_name, true}, 100
  end

  test "automatic repair retries while imported segments still failed", %{
    camera: camera
  } do
    parent = self()
    camera_name = camera.name

    RuntimeState.put_status(camera.name, %{
      running: true,
      ffmpeg_started_at_unix: 1_700_000_000
    })

    DiskFlowMetrics.record_archive_bytes(camera.name, 1, System.system_time(:millisecond))

    Application.put_env(:sesame_dvr, :failover_repair_run_fun, fn repaired_camera, opts ->
      send(parent, {:repair_run, repaired_camera.name, Keyword.get(opts, :auto)})

      {:ok,
       %{
         remoteSegments: 1,
         missingSegments: 1,
         overlapSegments: 0,
         importedSegments: 0,
         skippedSegments: 0,
         failedSegments: 1,
         results: []
       }}
    end)

    assert {:noreply, state, :hibernate} =
             RepairWorker.handle_info(:tick, %{streams: %{}, timer: nil})

    assert_receive {:repair_run, ^camera_name, true}, 100
    assert get_in(state, [:streams, camera_name, :status]) == "ok"

    assert {:noreply, _state, :hibernate} = RepairWorker.handle_info(:tick, state)

    assert_receive {:repair_run, ^camera_name, true}, 100
  end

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

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)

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
