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
    old_scheduler_enabled = Application.get_env(:sesame_dvr, :retention_scheduler_enabled)
    old_scheduler_enabled_env = System.get_env("SESAME_DVR_RETENTION_SCHEDULER_ENABLED")
    old_max_cameras = Application.get_env(:sesame_dvr, :retention_max_cameras_per_tick)
    old_cursor_delay = Application.get_env(:sesame_dvr, :retention_cursor_catchup_delay_ms)
    old_cursor_delay_env = System.get_env("SESAME_DVR_RETENTION_CURSOR_CATCHUP_DELAY_MS")
    old_startup_delay = Application.get_env(:sesame_dvr, :retention_startup_delay_ms)
    old_startup_delay_env = System.get_env("SESAME_DVR_RETENTION_STARTUP_DELAY_MS")

    old_timelapse_cleanup_interval =
      Application.get_env(:sesame_dvr, :retention_timelapse_cleanup_interval_ms)

    old_timelapse_cleanup_interval_env =
      System.get_env("SESAME_DVR_RETENTION_TIMELAPSE_CLEANUP_INTERVAL_MS")

    old_pressure_delay =
      Application.get_env(:sesame_dvr, :retention_volume_pressure_cursor_catchup_delay_ms)

    old_pressure_delay_env =
      System.get_env("SESAME_DVR_RETENTION_VOLUME_PRESSURE_CURSOR_CATCHUP_DELAY_MS")

    old_backlog_delay =
      Application.get_env(:sesame_dvr, :retention_delete_backlog_cursor_catchup_delay_ms)

    old_backlog_delay_env =
      System.get_env("SESAME_DVR_RETENTION_DELETE_BACKLOG_CURSOR_CATCHUP_DELAY_MS")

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

    old_legacy_preview_root_cleanup =
      Application.get_env(:sesame_dvr, :legacy_preview_root_cleanup_enabled)

    old_legacy_preview_root_cleanup_env =
      System.get_env("SESAME_DVR_LEGACY_PREVIEW_ROOT_CLEANUP_ENABLED")

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      restore_env("SESAME_DVR_CONFIG_PATH", old_config_path)
      restore_env("SESAME_DVR_RETENTION_SCHEDULER_ENABLED", old_scheduler_enabled_env)
      restore_env("SESAME_DVR_RETENTION_CURSOR_CATCHUP_DELAY_MS", old_cursor_delay_env)
      restore_env("SESAME_DVR_RETENTION_STARTUP_DELAY_MS", old_startup_delay_env)

      restore_env(
        "SESAME_DVR_RETENTION_TIMELAPSE_CLEANUP_INTERVAL_MS",
        old_timelapse_cleanup_interval_env
      )

      restore_env(
        "SESAME_DVR_RETENTION_VOLUME_PRESSURE_CURSOR_CATCHUP_DELAY_MS",
        old_pressure_delay_env
      )

      restore_env(
        "SESAME_DVR_RETENTION_DELETE_BACKLOG_CURSOR_CATCHUP_DELAY_MS",
        old_backlog_delay_env
      )

      restore_env("SESAME_DVR_RETENTION_DELETE_BACKLOG_PAUSE_PENDING", old_backlog_pending_env)
      restore_env("SESAME_DVR_RETENTION_DELETE_BACKLOG_RESUME_PENDING", old_backlog_resume_env)

      restore_env(
        "SESAME_DVR_RETENTION_DELETE_BACKLOG_HARD_PAUSE_PENDING",
        old_backlog_hard_pending_env
      )

      restore_env(
        "SESAME_DVR_LEGACY_PREVIEW_ROOT_CLEANUP_ENABLED",
        old_legacy_preview_root_cleanup_env
      )

      restore_app_env(:retention_scheduler_enabled, old_scheduler_enabled)
      restore_app_env(:retention_max_cameras_per_tick, old_max_cameras)
      restore_app_env(:retention_cursor_catchup_delay_ms, old_cursor_delay)
      restore_app_env(:retention_startup_delay_ms, old_startup_delay)
      restore_app_env(:retention_timelapse_cleanup_interval_ms, old_timelapse_cleanup_interval)
      restore_app_env(:retention_volume_pressure_cursor_catchup_delay_ms, old_pressure_delay)
      restore_app_env(:retention_delete_backlog_cursor_catchup_delay_ms, old_backlog_delay)
      restore_app_env(:retention_delete_backlog_pause_pending, old_backlog_pending)
      restore_app_env(:retention_delete_backlog_resume_pending, old_backlog_resume)
      restore_app_env(:retention_delete_backlog_hard_pause_pending, old_backlog_hard_pending)
      restore_app_env(:legacy_preview_root_cleanup_enabled, old_legacy_preview_root_cleanup)
    end)

    :ok
  end

  test "owns retention catalog cache for cleanup tasks" do
    pid = start_supervised!(Scheduler)
    table = :ets.whereis(:sesame_dvr_retention_catalog_cache)

    assert table != :undefined
    assert :ets.info(table, :owner) == pid
  end

  test "starts as runtime-disabled from environment but remains available" do
    Application.delete_env(:sesame_dvr, :retention_scheduler_enabled)
    System.put_env("SESAME_DVR_RETENTION_SCHEDULER_ENABLED", "0")

    pid = start_supervised!(Scheduler)

    assert Process.alive?(pid)
    assert %{enabled: false, status: "disabled"} = Scheduler.metrics(500)

    assert :ok = Scheduler.update_runtime(%{enabled: true}, 500)
    assert %{enabled: true} = Scheduler.metrics(500)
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
    assert first_metrics.previews.cleanupSkipped == 1
    assert first_metrics.previews.skipReason == "legacy_preview_root_disabled"
    assert first_metrics.previewsMs == 0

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

  test "starts archive cursor pass from random offset and wraps before completing" do
    root = Path.join(System.tmp_dir!(), "sesame-retention-scheduler-#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    config_path = Path.join(root, "config.json")
    File.mkdir_p!(root)

    config_json = %{
      "dvrRoot" => Path.join(root, "dvr"),
      "segmentDuration" => 4,
      "liveWindow" => 6,
      "cleanupIntervalMinutes" => 5,
      "cameras" =>
        for index <- 0..4 do
          %{"name" => "cam-#{index}", "source" => "rtsp://example.invalid/#{index}"}
        end
    }

    File.write!(config_path, Jason.encode!(config_json))
    System.put_env("SESAME_DVR_CONFIG_PATH", config_path)

    {:ok, config} = Loader.load(config_path)
    :sys.replace_state(Store, fn _state -> config end)

    Application.put_env(:sesame_dvr, :retention_max_cameras_per_tick, 2)
    pid = start_supervised!(Scheduler)

    :sys.replace_state(pid, fn state -> %{state | retention_cursor: {:startup_random, 3}} end)
    send(pid, :tick)

    first_metrics =
      wait_for_metrics(fn metrics ->
        metrics.status == "ok" and get_in(metrics, [:archive, :cameraCursor]) == 3
      end)

    assert first_metrics.configSource == "reload"
    assert first_metrics.archive.processedCameras == 2
    assert first_metrics.archive.nextCameraCursor == 0
    assert first_metrics.archive.cursorComplete == 0

    send(pid, :tick)

    second_metrics =
      wait_for_metrics(fn metrics ->
        metrics.status == "ok" and get_in(metrics, [:archive, :cameraCursor]) == 0
      end)

    assert second_metrics.configSource == "store"
    assert second_metrics.archive.processedCameras == 2
    assert second_metrics.archive.nextCameraCursor == 2
    assert second_metrics.archive.cursorComplete == 0

    send(pid, :tick)

    third_metrics =
      wait_for_metrics(fn metrics ->
        metrics.status == "ok" and get_in(metrics, [:archive, :cameraCursor]) == 2
      end)

    assert third_metrics.configSource == "store"
    assert third_metrics.maxCamerasPerTick == 1
    assert third_metrics.archive.processedCameras == 1
    assert third_metrics.archive.nextCameraCursor == 0
    assert third_metrics.archive.cursorComplete == 1

    scheduler_state = :sys.get_state(pid)
    assert scheduler_state.retention_cursor == 0
    refute Map.has_key?(scheduler_state, :retention_cursor_wrap_to)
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

  test "keeps delete backlog pause visible while retry task is running" do
    pid = start_supervised!(Scheduler)
    ref = make_ref()
    started_at = System.monotonic_time()

    :sys.replace_state(pid, fn state ->
      state
      |> Map.put(:running_ref, ref)
      |> Map.put(:running_started_mono, started_at)
      |> Map.put(:last_metrics, %{
        status: "paused",
        reason: "delete_backlog",
        archive: %{processedCameras: 12, cameraCursor: 120, nextCameraCursor: 132}
      })
    end)

    metrics = Scheduler.metrics(50)

    assert metrics.status == "paused"
    assert metrics.running == true
    assert metrics.reason == "delete_backlog"
    assert metrics.archive.processedCameras == 12
    assert is_integer(metrics.runningMs)
  end

  test "delete backlog pause preserves previous planner work metrics" do
    metrics = %{
      status: "paused",
      reason: "delete_backlog",
      archive: %{},
      orphans: %{},
      previews: %{},
      timelapse: %{}
    }

    previous = %{
      archive: %{processedCameras: 25, cameraCursor: 50, nextCameraCursor: 75},
      orphans: %{processedCameras: 2},
      previews: %{deletedFiles: 3},
      timelapse: %{skipReason: "interval"}
    }

    carried = Scheduler.carry_deferred_work_metrics_for_test(metrics, previous)

    assert carried.archive == previous.archive
    assert carried.orphans == previous.orphans
    assert carried.previews == previous.previews
    assert carried.timelapse == previous.timelapse
    assert carried.reason == "delete_backlog"
  end

  test "paces cursor catch-up under volume pressure" do
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor]) == 5_000
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :volume_high_usage]) == 5_000
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :volume_full]) == 5_000
    assert Scheduler.cursor_catchup_delay_ms_for_test([:cursor, :edquot]) == 5_000
  end

  test "slows cursor catch-up when physical delete backlog is already high" do
    assert Scheduler.cursor_catchup_delay_ms_for_test([
             :cursor,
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

  test "paces high-usage catch-up from tick finish" do
    assert Scheduler.catchup_schedule_delay_ms_for_test(30_000, 12_500, [
             :cursor,
             :volume_high_usage
           ]) == 30_000

    assert Scheduler.catchup_schedule_delay_ms_for_test(30_000, 35_000, [
             :cursor,
             :volume_high_usage
           ]) == 30_000
  end

  test "keeps emergency pressure catch-up on start-to-start cadence" do
    assert Scheduler.catchup_schedule_delay_ms_for_test(30_000, 12_500, [
             :cursor,
             :volume_full
           ]) == 17_500

    assert Scheduler.catchup_schedule_delay_ms_for_test(30_000, 35_000, [
             :cursor,
             :edquot
           ]) == 1_000
  end

  test "keeps delete backlog pause after tick completion" do
    assert Scheduler.catchup_schedule_delay_ms_for_test(120_000, 12_500, [
             :cursor,
             :volume_high_usage,
             :delete_backlog
           ]) == 120_000
  end

  test "uses stale delete queue snapshots for backlog pressure" do
    Application.put_env(:sesame_dvr, :retention_delete_backlog_pause_pending, 10_000)
    Application.put_env(:sesame_dvr, :retention_delete_backlog_resume_pending, 2_500)
    Application.put_env(:sesame_dvr, :retention_delete_backlog_hard_pause_pending, 50_000)

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(%{error: :timeout})

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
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
  end

  test "ignores live-buffer delete backlog for retention planner pressure" do
    Application.put_env(:sesame_dvr, :retention_delete_backlog_pause_pending, 10_000)
    Application.put_env(:sesame_dvr, :retention_delete_backlog_resume_pending, 2_500)
    Application.put_env(:sesame_dvr, :retention_delete_backlog_hard_pause_pending, 50_000)

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(%{
             pending: 100_000,
             pendingBySource: %{"live_buffer" => 100_000}
           })

    refute Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{
               pending: 100_000,
               pendingBySource: %{"live_buffer" => 97_500, "retention" => 2_500}
             },
             %{reason: "delete_backlog"}
           )

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(
             %{
               pending: 100_000,
               pendingBySource: %{"live_buffer" => 97_499, "retention" => 2_501}
             },
             %{reason: "delete_backlog"}
           )

    assert Scheduler.delete_backlog_pressure_from_stats_for_test(%{
             pending: 100_000,
             pendingBySource: %{"live_buffer" => 89_999, "archive_orphans" => 10_001}
           })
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

  test "paces timelapse cleanup between archive catch-up ticks" do
    Application.put_env(:sesame_dvr, :retention_timelapse_cleanup_interval_ms, 60_000)

    now = System.monotonic_time()
    thirty_seconds = System.convert_time_unit(30_000, :millisecond, :native)
    sixty_seconds = System.convert_time_unit(60_000, :millisecond, :native)

    assert Scheduler.timelapse_cleanup_due_for_test(%{}, now)

    refute Scheduler.timelapse_cleanup_due_for_test(
             %{last_timelapse_cleanup_mono: now - thirty_seconds},
             now
           )

    assert Scheduler.timelapse_cleanup_due_for_test(
             %{last_timelapse_cleanup_mono: now - sixty_seconds},
             now
           )
  end

  test "allows timelapse cleanup interval override from runtime environment" do
    Application.put_env(:sesame_dvr, :retention_timelapse_cleanup_interval_ms, 60_000)
    assert Scheduler.timelapse_cleanup_interval_ms_for_test() == 60_000

    System.put_env("SESAME_DVR_RETENTION_TIMELAPSE_CLEANUP_INTERVAL_MS", "0")
    assert Scheduler.timelapse_cleanup_interval_ms_for_test() == 0
    assert Scheduler.timelapse_cleanup_due_for_test(%{last_timelapse_cleanup_mono: 0}, 0)
  end

  test "disables legacy preview root cleanup by default" do
    Application.delete_env(:sesame_dvr, :legacy_preview_root_cleanup_enabled)
    System.delete_env("SESAME_DVR_LEGACY_PREVIEW_ROOT_CLEANUP_ENABLED")

    refute Scheduler.legacy_preview_root_cleanup_enabled_for_test()
  end

  test "allows legacy preview root cleanup override" do
    Application.put_env(:sesame_dvr, :legacy_preview_root_cleanup_enabled, true)
    assert Scheduler.legacy_preview_root_cleanup_enabled_for_test()

    Application.delete_env(:sesame_dvr, :legacy_preview_root_cleanup_enabled)
    System.put_env("SESAME_DVR_LEGACY_PREVIEW_ROOT_CLEANUP_ENABLED", "yes")
    assert Scheduler.legacy_preview_root_cleanup_enabled_for_test()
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
