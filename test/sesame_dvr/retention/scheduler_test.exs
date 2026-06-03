defmodule SesameDvr.Retention.SchedulerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Loader
  alias SesameDvr.Config.Store
  alias SesameDvr.Retention.Scheduler

  setup do
    unless Process.whereis(SesameDvr.RetentionTaskSupervisor) do
      start_supervised!({Task.Supervisor, name: SesameDvr.RetentionTaskSupervisor})
    end

    old_config = Store.get()
    old_config_path = System.get_env("SESAME_DVR_CONFIG_PATH")
    old_max_cameras = Application.get_env(:sesame_dvr, :retention_max_cameras_per_tick)
    old_catchup_delay = Application.get_env(:sesame_dvr, :retention_catchup_delay_ms)
    old_catchup_delay_env = System.get_env("SESAME_DVR_RETENTION_CATCHUP_DELAY_MS")
    old_cursor_delay = Application.get_env(:sesame_dvr, :retention_cursor_catchup_delay_ms)
    old_cursor_delay_env = System.get_env("SESAME_DVR_RETENTION_CURSOR_CATCHUP_DELAY_MS")
    old_startup_delay = Application.get_env(:sesame_dvr, :retention_startup_delay_ms)
    old_startup_delay_env = System.get_env("SESAME_DVR_RETENTION_STARTUP_DELAY_MS")

    old_pressure_delay =
      Application.get_env(:sesame_dvr, :retention_volume_pressure_cursor_catchup_delay_ms)

    old_pressure_delay_env =
      System.get_env("SESAME_DVR_RETENTION_VOLUME_PRESSURE_CURSOR_CATCHUP_DELAY_MS")

    old_backlog_delay =
      Application.get_env(:sesame_dvr, :retention_delete_backlog_cursor_catchup_delay_ms)

    old_backlog_delay_env =
      System.get_env("SESAME_DVR_RETENTION_DELETE_BACKLOG_CURSOR_CATCHUP_DELAY_MS")

    old_budget_delay =
      Application.get_env(:sesame_dvr, :retention_budget_cursor_catchup_delay_ms)

    old_budget_delay_env =
      System.get_env("SESAME_DVR_RETENTION_BUDGET_CURSOR_CATCHUP_DELAY_MS")

    old_backlog_pending =
      Application.get_env(:sesame_dvr, :retention_delete_backlog_pause_pending)

    old_backlog_pending_env =
      System.get_env("SESAME_DVR_RETENTION_DELETE_BACKLOG_PAUSE_PENDING")

    old_backlog_resume =
      Application.get_env(:sesame_dvr, :retention_delete_backlog_resume_pending)

    old_backlog_resume_env =
      System.get_env("SESAME_DVR_RETENTION_DELETE_BACKLOG_RESUME_PENDING")

    old_backlog_hard_pending =
      Application.get_env(:sesame_dvr, :retention_delete_backlog_hard_pause_pending)

    old_backlog_hard_pending_env =
      System.get_env("SESAME_DVR_RETENTION_DELETE_BACKLOG_HARD_PAUSE_PENDING")

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      restore_env("SESAME_DVR_CONFIG_PATH", old_config_path)
      restore_env("SESAME_DVR_RETENTION_CATCHUP_DELAY_MS", old_catchup_delay_env)
      restore_env("SESAME_DVR_RETENTION_CURSOR_CATCHUP_DELAY_MS", old_cursor_delay_env)
      restore_env("SESAME_DVR_RETENTION_STARTUP_DELAY_MS", old_startup_delay_env)

      restore_env(
        "SESAME_DVR_RETENTION_VOLUME_PRESSURE_CURSOR_CATCHUP_DELAY_MS",
        old_pressure_delay_env
      )

      restore_env(
        "SESAME_DVR_RETENTION_DELETE_BACKLOG_CURSOR_CATCHUP_DELAY_MS",
        old_backlog_delay_env
      )

      restore_env("SESAME_DVR_RETENTION_BUDGET_CURSOR_CATCHUP_DELAY_MS", old_budget_delay_env)
      restore_env("SESAME_DVR_RETENTION_DELETE_BACKLOG_PAUSE_PENDING", old_backlog_pending_env)
      restore_env("SESAME_DVR_RETENTION_DELETE_BACKLOG_RESUME_PENDING", old_backlog_resume_env)

      restore_env(
        "SESAME_DVR_RETENTION_DELETE_BACKLOG_HARD_PAUSE_PENDING",
        old_backlog_hard_pending_env
      )

      restore_app_env(:retention_max_cameras_per_tick, old_max_cameras)
      restore_app_env(:retention_catchup_delay_ms, old_catchup_delay)
      restore_app_env(:retention_cursor_catchup_delay_ms, old_cursor_delay)
      restore_app_env(:retention_startup_delay_ms, old_startup_delay)
      restore_app_env(:retention_volume_pressure_cursor_catchup_delay_ms, old_pressure_delay)
      restore_app_env(:retention_delete_backlog_cursor_catchup_delay_ms, old_backlog_delay)
      restore_app_env(:retention_budget_cursor_catchup_delay_ms, old_budget_delay)
      restore_app_env(:retention_delete_backlog_pause_pending, old_backlog_pending)
      restore_app_env(:retention_delete_backlog_resume_pending, old_backlog_resume)
      restore_app_env(:retention_delete_backlog_hard_pause_pending, old_backlog_hard_pending)
    end)

    :ok
  end

  test "owns retention catalog cache for cleanup tasks" do
    pid = start_supervised!(Scheduler)
    table = :ets.whereis(:sesame_dvr_retention_catalog_cache)

    assert table != :undefined
    assert :ets.info(table, :owner) == pid
  end

  test "uses stored config during cursor catch-up ticks" do
    root = Path.join(System.tmp_dir!(), "sesame-retention-scheduler-#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    config_path = Path.join(root, "config.json")
    File.mkdir_p!(root)

    config_json = %{
      "dvrRoot" => Path.join(root, "dvr"),
      "segmentDuration" => 4,
      "liveWindow" => 6,
      "cleanupIntervalMinutes" => 5,
      "cameras" => [
        %{"name" => "cam-a", "source" => "rtsp://example.invalid/a"},
        %{"name" => "cam-b", "source" => "rtsp://example.invalid/b"}
      ]
    }

    File.write!(config_path, Jason.encode!(config_json))
    System.put_env("SESAME_DVR_CONFIG_PATH", config_path)

    {:ok, config} = Loader.load(config_path)
    :sys.replace_state(Store, fn _state -> config end)

    Application.put_env(:sesame_dvr, :retention_max_cameras_per_tick, 10)
    pid = start_supervised!(Scheduler)

    send(pid, :tick)

    first_metrics =
      wait_for_metrics(fn metrics ->
        metrics.status == "ok" and metrics.configSource == "reload"
      end)

    assert first_metrics.configSource == "reload"
    assert first_metrics.archive.cameraCursor == 0
    assert first_metrics.archive.cursorComplete == 1

    Application.put_env(:sesame_dvr, :retention_max_cameras_per_tick, 1)
    :sys.replace_state(pid, fn state -> %{state | retention_cursor: 1} end)

    send(pid, :tick)

    second_metrics =
      wait_for_metrics(fn metrics ->
        metrics.status == "ok" and metrics.configSource == "store"
      end)

    assert second_metrics.configSource == "store"
    assert second_metrics.archive.cameraCursor == 1
    assert second_metrics.archive.cursorComplete == 1
  end

  test "runs timelapse cleanup outside archive cursor window" do
    root = Path.join(System.tmp_dir!(), "sesame-retention-scheduler-#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    config_path = Path.join(root, "config.json")
    File.mkdir_p!(root)

    cameras =
      [
        %{
          "name" => "timelapse-cam",
          "source" => "rtsp://example.invalid/timelapse",
          "timelapseEnabled" => true,
          "timelapseRetentionDays" => "1d"
        }
      ] ++
        for index <- 1..30 do
          %{"name" => "cam-#{index}", "source" => "rtsp://example.invalid/#{index}"}
        end

    config_json = %{
      "dvrRoot" => Path.join(root, "dvr"),
      "segmentDuration" => 4,
      "liveWindow" => 6,
      "cleanupIntervalMinutes" => 5,
      "cameras" => cameras
    }

    File.write!(config_path, Jason.encode!(config_json))
    System.put_env("SESAME_DVR_CONFIG_PATH", config_path)

    {:ok, config} = Loader.load(config_path)
    :sys.replace_state(Store, fn _state -> config end)

    Application.put_env(:sesame_dvr, :retention_max_cameras_per_tick, 1)
    pid = start_supervised!(Scheduler)

    :sys.replace_state(pid, fn state -> %{state | retention_cursor: 30} end)
    send(pid, :tick)

    metrics =
      wait_for_metrics(fn metrics ->
        metrics.status == "ok" and metrics.configSource == "store"
      end)

    assert metrics.archive.cameraCursor == 30
    assert metrics.archive.processedCameras == 1
    assert metrics.timelapse.cameraCursor == 0
    assert metrics.timelapse.totalCameras == 1
    assert metrics.timelapse.processedCameras == 1
    assert metrics.timelapse.cameras == 1
  end

  test "returns cached metrics while cleanup task is running" do
    pid = start_supervised!(Scheduler)
    ref = make_ref()
    started_at = System.monotonic_time()

    :sys.replace_state(pid, fn state ->
      state
      |> Map.put(:running_ref, ref)
      |> Map.put(:running_started_mono, started_at)
      |> Map.put(:last_metrics, %{status: "ok", marker: "last-complete"})
    end)

    metrics = Scheduler.metrics(50)

    assert metrics.status == "running"
    assert metrics.marker == "last-complete"
    assert is_integer(metrics.runningMs)
  end

  test "paces cursor catch-up under volume pressure" do
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor]) == 90_000
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :budget]) == 30_000
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :volume_high_usage]) == 30_000

    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :budget, :volume_high_usage]) ==
             30_000

    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :volume_full]) == 5_000
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :edquot]) == 5_000
  end

  test "allows budget cursor catch-up delay override from runtime environment" do
    Application.put_env(:sesame_dvr, :retention_budget_cursor_catchup_delay_ms, 45_000)
    System.put_env("SESAME_DVR_RETENTION_BUDGET_CURSOR_CATCHUP_DELAY_MS", "12000")

    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :budget]) == 12_000
  end

  test "slows cursor catch-up when physical delete backlog is already high" do
    assert Scheduler.cursor_catchup_delay_ms_for_test([
             :cursor,
             :budget,
             :volume_high_usage,
             :delete_backlog
           ]) == 30_000

    Application.put_env(:sesame_dvr, :retention_delete_backlog_cursor_catchup_delay_ms, 12_000)

    assert Scheduler.cursor_catchup_delay_ms_for_test([
             :cursor,
             :volume_high_usage,
             :delete_backlog
           ]) == 12_000
  end

  test "allows delete backlog catch-up delay override from runtime environment" do
    Application.put_env(:sesame_dvr, :retention_delete_backlog_cursor_catchup_delay_ms, 12_000)
    System.put_env("SESAME_DVR_RETENTION_DELETE_BACKLOG_CURSOR_CATCHUP_DELAY_MS", "45000")

    assert Scheduler.cursor_catchup_delay_ms_for_test([
             :cursor,
             :volume_high_usage,
             :delete_backlog
           ]) == 45_000
  end

  test "counts pressure catch-up delay from tick start" do
    assert Scheduler.catchup_schedule_delay_ms_for_test(30_000, 12_500, [
             :cursor,
             :volume_high_usage
           ]) == 17_500

    assert Scheduler.catchup_schedule_delay_ms_for_test(30_000, 35_000, [
             :cursor,
             :volume_high_usage
           ]) == 1_000
  end

  test "runs next cursor slice promptly when planner stops on its own budget" do
    config = %{cleanup_interval_minutes: 5}
    state = %{catchup_count: 0, retention_cursor: 120}

    assert {25_000, next_state, "cursor,budget,delete_work"} =
             Scheduler.next_schedule_for_test(
               config,
               %{
                 cursor_complete: 0,
                 next_camera_cursor: 145,
                 budget_exhausted: 1,
                 deleted_files: 100,
                 deleted_bytes: 0
               },
               state,
               5_000
             )

    assert next_state.catchup_count == 0
    assert next_state.retention_cursor == 145
  end

  test "runs next cursor slice promptly when partial cursor finds delete work" do
    config = %{cleanup_interval_minutes: 5}
    state = %{catchup_count: 0, retention_cursor: 25}

    assert {25_000, next_state, "cursor,delete_work"} =
             Scheduler.next_schedule_for_test(
               config,
               %{
                 cursor_complete: 0,
                 next_camera_cursor: 50,
                 budget_exhausted: 0,
                 deleted_dirs: 12,
                 deleted_bytes: 0
               },
               state,
               5_000
             )

    assert next_state.catchup_count == 0
    assert next_state.retention_cursor == 50
  end

  test "keeps delete backlog pause after tick completion" do
    assert Scheduler.catchup_schedule_delay_ms_for_test(120_000, 12_500, [
             :cursor,
             :volume_high_usage,
             :delete_backlog
           ]) == 120_000
  end

  test "keeps steady catch-up while completed cursor pass still deletes work" do
    Application.delete_env(:sesame_dvr, :retention_catchup_delay_ms)
    System.delete_env("SESAME_DVR_RETENTION_CATCHUP_DELAY_MS")

    config = %{cleanup_interval_minutes: 5}
    state = %{catchup_count: 99, retention_cursor: 0}

    assert {28_000, next_state, "delete_work"} =
             Scheduler.next_schedule_for_test(
               config,
               %{cursor_complete: 1, deleted_files: 1, deleted_bytes: 0},
               state,
               2_000
             )

    assert next_state.catchup_count == 0
    assert next_state.retention_cursor == 0
  end

  test "unknown directory delete work also keeps retention catch-up active" do
    Application.put_env(:sesame_dvr, :retention_catchup_delay_ms, 45_000)
    System.delete_env("SESAME_DVR_RETENTION_CATCHUP_DELAY_MS")

    assert {40_000, _next_state, "delete_work"} =
             Scheduler.next_schedule_for_test(
               %{cleanup_interval_minutes: 5},
               %{cursor_complete: 1, deleted_bytes_unknown_dirs: 1, deleted_bytes: 0},
               %{catchup_count: 0, retention_cursor: 0},
               5_000
             )
  end

  test "defaults pause planner before delete queue grows large" do
    refute Scheduler.delete_backlog_pressure_from_stats_for_test(%{pending: 4_999})
    assert Scheduler.delete_backlog_pressure_from_stats_for_test(%{pending: 5_000})
    assert Scheduler.delete_backlog_pressure_from_stats_for_test(%{pending: 50_000})

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 501},
             %{reason: "delete_backlog"}
           )

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 500},
             %{reason: "delete_backlog"}
           )
  end

  test "does not treat stale unknown directory cleanup as physical delete backlog" do
    refute Scheduler.delete_backlog_pressure_from_stats_for_test(%{
             pending: 20_000,
             queuedUnknownDirs: 18_500
           })

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(%{
             pending: 20_000,
             queuedUnknownDirs: 14_999
           })

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 20_000, queuedUnknownDirs: 19_600},
             %{reason: "delete_backlog"}
           )

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 4_000, queuedUnknownDirs: 4_000},
             %{reason: "delete_backlog"}
           )

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 20_000, queuedUnknownDirs: 17_000},
             %{reason: "delete_backlog"}
           )
  end

  test "does not extend backlog hysteresis from stale delete queue snapshots" do
    Application.put_env(:sesame_dvr, :retention_delete_backlog_pause_pending, 10_000)
    Application.put_env(:sesame_dvr, :retention_delete_backlog_resume_pending, 2_500)
    Application.put_env(:sesame_dvr, :retention_delete_backlog_hard_pause_pending, 50_000)

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(%{error: :timeout})

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{error: :timeout},
             %{reason: "delete_backlog"}
           )

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(%{
             error: :timeout,
             stale: true,
             pending: 50_000
           })

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(%{pending: 10_000})
    refute Scheduler.delete_backlog_pressure_from_stats_for_test(%{pending: 9_999})

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 9_999},
             %{catchupReason: "delete_backlog,cursor"}
           )

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 2_501},
             %{reason: "delete_backlog"}
           )

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 2_500},
             %{reason: "delete_backlog"}
           )

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 4_000, activeDeletes: 0, activeDeleteTasks: 0},
             %{reason: "delete_backlog"}
           )

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 4_000, activeDeletes: 1, activeDeleteTasks: 16},
             %{reason: "delete_backlog"}
           )

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 9_999, activeDeletes: 0, activeDeleteTasks: 0, stale: true},
             %{reason: "delete_backlog"}
           )

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 4_000, activeDeletes: 1, activeDeleteTasks: 16, stale: true},
             %{reason: "delete_backlog"}
           )
  end

  test "keeps backlog hysteresis until resume threshold" do
    Application.put_env(:sesame_dvr, :retention_delete_backlog_pause_pending, 10_000)
    Application.put_env(:sesame_dvr, :retention_delete_backlog_resume_pending, 2_500)
    Application.put_env(:sesame_dvr, :retention_delete_backlog_hard_pause_pending, 50_000)

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(%{
             pending: 12_000,
             maxWorkers: 12,
             pendingVolumeCount: 2
           })

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(%{
             pending: 12_000,
             maxWorkers: 12,
             pendingVolumeCount: 12
           })

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 4_000, maxWorkers: 12, pendingVolumeCount: 2},
             %{reason: "delete_backlog"}
           )

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 2_500, maxWorkers: 12, pendingVolumeCount: 2},
             %{reason: "delete_backlog"}
           )

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{pending: 4_000, maxWorkers: 12, pendingVolumeCount: 12},
             %{reason: "delete_backlog"}
           )

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(%{
             pending: 50_000,
             maxWorkers: 12,
             pendingVolumeCount: 1
           })
  end

  test "allows cursor catch-up delay override" do
    Application.put_env(:sesame_dvr, :retention_cursor_catchup_delay_ms, 2_500)

    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor]) == 2_500
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :volume_high_usage]) == 2_500
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :volume_full]) == 2_500

    Application.put_env(:sesame_dvr, :retention_cursor_catchup_delay_ms, 500)

    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor]) == 500
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :volume_high_usage]) == 500
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :volume_full]) == 500
  end

  test "allows cursor catch-up delay override from runtime environment" do
    Application.put_env(:sesame_dvr, :retention_cursor_catchup_delay_ms, 2_500)
    System.put_env("SESAME_DVR_RETENTION_CURSOR_CATCHUP_DELAY_MS", "1500")

    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor]) == 1_500
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :volume_full]) == 1_500
  end

  test "allows first cleanup tick delay override from runtime environment" do
    Application.put_env(:sesame_dvr, :retention_startup_delay_ms, 30_000)
    assert Scheduler.startup_delay_ms_for_test() == 30_000

    System.put_env("SESAME_DVR_RETENTION_STARTUP_DELAY_MS", "1500")
    assert Scheduler.startup_delay_ms_for_test() == 1_500
  end

  defp unique_id do
    System.unique_integer([:positive, :monotonic])
  end

  defp wait_for_metrics(predicate, timeout_ms \\ 5_000) when is_function(predicate, 1) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms
    wait_for_metrics(predicate, deadline, nil)
  end

  defp wait_for_metrics(predicate, deadline, last_metrics) do
    metrics = Scheduler.metrics(500)

    cond do
      predicate.(metrics) ->
        metrics

      System.monotonic_time(:millisecond) >= deadline ->
        flunk(
          "scheduler metrics did not match before timeout: #{inspect(metrics || last_metrics)}"
        )

      true ->
        Process.sleep(20)
        wait_for_metrics(predicate, deadline, metrics)
    end
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)
end
