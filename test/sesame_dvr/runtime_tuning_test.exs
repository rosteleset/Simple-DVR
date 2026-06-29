defmodule SesameDvr.RuntimeTuningTest do
  use ExUnit.Case, async: false

  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Retention.Scheduler
  alias SesameDvr.RuntimeTuning
  alias SesameDvr.Storage.CameraIndexDirtyJournal
  alias SesameDvr.Storage.CameraIndexMaterializer
  alias SesameDvr.Storage.VolumeIndexMaterializer

  setup do
    env_keys = [
      "SESAME_DVR_DEBUG_ENABLED",
      "SESAME_DVR_STREAM_BULK_CONCURRENCY",
      "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE_WRITES",
      "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE_WRITES",
      "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED",
      "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED",
      "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES",
      "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES",
      "SESAME_DVR_NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT",
      "SESAME_DVR_NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT",
      "SESAME_DVR_NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT",
      "SESAME_DVR_NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT",
      "SESAME_DVR_NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT",
      "SESAME_DVR_NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT",
      "SESAME_DVR_NATIVE_DIRECT_WRITE_CPU_PROFILE_ENABLED",
      "SESAME_DVR_LIVE_BUFFER_MODE",
      "SESAME_DVR_LIVE_BUFFER_SEGMENT_DURATION_MS",
      "SESAME_DVR_LIVE_BUFFER_SEGMENT_COUNT",
      "SESAME_DVR_RETENTION_MAX_CAMERAS_PER_TICK",
      "SESAME_DVR_RETENTION_VOLUME_CLEANUP_CONCURRENCY",
      "SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_HEAD_TTL_MS",
      "SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_TAIL_TTL_MS",
      "SESAME_DVR_ACTUAL_INDEX_HIDX_DISK_MIRROR_TTL_MS",
      "SESAME_DVR_ACTUAL_INDEX_CIDX_ACTUAL_TTL_MS",
      "SESAME_DVR_ACTUAL_INDEX_CIDX_DISK_MIRROR_TTL_MS",
      "SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_MAX_ENTRIES",
      "SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_MAX_BYTES",
      "SESAME_DVR_ACTUAL_INDEX_HIDX_DISK_MIRROR_MAX_ENTRIES",
      "SESAME_DVR_ACTUAL_INDEX_HIDX_DISK_MIRROR_MAX_BYTES",
      "SESAME_DVR_ACTUAL_INDEX_CIDX_ACTUAL_MAX_ENTRIES",
      "SESAME_DVR_ACTUAL_INDEX_CIDX_ACTUAL_MAX_BYTES",
      "SESAME_DVR_ACTUAL_INDEX_CIDX_DISK_MIRROR_MAX_ENTRIES",
      "SESAME_DVR_ACTUAL_INDEX_CIDX_DISK_MIRROR_MAX_BYTES",
      "SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_ENABLED",
      "SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_INTERVAL_MS",
      "SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_LIMIT",
      "SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_ENABLED",
      "SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_INTERVAL_MS",
      "SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_LIMIT",
      "SESAME_DVR_RETENTION_SCHEDULER_ENABLED",
      "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_ENABLED",
      "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_IDLE_MS",
      "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_SLICE_DELAY_MS",
      "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_CAMERAS_PER_SLICE",
      "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS",
      "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME",
      "SESAME_DVR_CAMERA_INDEX_DIRTY_JOURNAL_FLUSH_INTERVAL_MS",
      "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_ENABLED",
      "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_IDLE_MS",
      "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_SLICE_DELAY_MS",
      "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_VOLUMES_PER_TICK",
      "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_CAMERAS_PER_SLICE",
      "SESAME_DVR_DISK_IO_SCHEDULER_ENABLED",
      "SESAME_DVR_DISK_IO_MAX_ACTIVE",
      "SESAME_DVR_DISK_IO_MAX_ACTIVE_PER_VOLUME",
      "SESAME_DVR_DISK_IO_ARCHIVE_INDEX_HOUR_WEIGHT",
      "SESAME_DVR_DISK_IO_ARCHIVE_INDEX_HOUR_MAX_ACTIVE",
      "SESAME_DVR_DISK_IO_ARCHIVE_INDEX_HOUR_MAX_PER_VOLUME",
      "SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_MAX_ACTIVE",
      "SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_MAX_PER_VOLUME",
      "SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_WEIGHT",
      "SESAME_DVR_DISK_IO_RETENTION_INDEX_WEIGHT",
      "SESAME_DVR_DISK_IO_RETENTION_INDEX_MAX_ACTIVE",
      "SESAME_DVR_DISK_IO_RETENTION_INDEX_MAX_PER_VOLUME",
      "SESAME_DVR_DISK_IO_DELETE_FILE_WEIGHT",
      "SESAME_DVR_DISK_IO_DELETE_FILE_MAX_ACTIVE",
      "SESAME_DVR_DISK_IO_DELETE_FILE_MAX_PER_VOLUME",
      "SESAME_DVR_DISK_IO_DELETE_DIR_WEIGHT",
      "SESAME_DVR_DISK_IO_DELETE_DIR_MAX_ACTIVE",
      "SESAME_DVR_DISK_IO_DELETE_DIR_MAX_PER_VOLUME",
      "SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH",
      "SESAME_DVR_ARCHIVE_INDEX_HOUR_FLUSH_DELAY_MS",
      "SESAME_DVR_ARCHIVE_CATALOG_QUEUE_ENABLED",
      "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_UPDATES",
      "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_CAMERAS",
      "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS",
      "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS",
      "SESAME_DVR_RETENTION_INDEX_MUTATION_FLUSH_MS",
      "SESAME_DVR_RETENTION_INDEX_MUTATION_FORCE_FLUSH_MS",
      "SESAME_DVR_NATIVE_DIRECT_ARCHIVE_HIDX_ENABLED"
    ]

    old_env = Map.new(env_keys, &{&1, System.get_env(&1)})

    old_app_env =
      Map.new(
        [
          :retention_volume_cleanup_concurrency,
          :actual_index_hidx_actual_head_ttl_ms,
          :actual_index_hidx_actual_tail_ttl_ms,
          :actual_index_hidx_disk_mirror_ttl_ms,
          :actual_index_cidx_actual_ttl_ms,
          :actual_index_cidx_disk_mirror_ttl_ms,
          :actual_index_hidx_actual_max_entries,
          :actual_index_hidx_actual_max_bytes,
          :actual_index_hidx_disk_mirror_max_entries,
          :actual_index_hidx_disk_mirror_max_bytes,
          :actual_index_cidx_actual_max_entries,
          :actual_index_cidx_actual_max_bytes,
          :actual_index_cidx_disk_mirror_max_entries,
          :actual_index_cidx_disk_mirror_max_bytes,
          :actual_index_hidx_materializer_enabled,
          :actual_index_hidx_materializer_interval_ms,
          :actual_index_hidx_materializer_limit,
          :actual_index_cidx_materializer_enabled,
          :actual_index_cidx_materializer_interval_ms,
          :actual_index_cidx_materializer_limit,
          :recording_status_cache_ttl_ms,
          :recording_status_cache_max_entries,
          :timelapse_segments_cache_ttl_ms,
          :timelapse_segments_cache_max_entries,
          :live_buffer_mode,
          :live_buffer_tmpfs_root,
          :live_buffer_segment_duration_ms,
          :live_buffer_segment_count,
          :stream_bulk_concurrency,
          :retention_scheduler_enabled,
          :camera_index_materializer_enabled,
          :camera_index_materializer_idle_ms,
          :camera_index_materializer_slice_delay_ms,
          :camera_index_materializer_max_cameras_per_slice,
          :camera_index_materializer_max_workers,
          :camera_index_materializer_max_workers_per_volume,
          :volume_index_materializer_enabled,
          :volume_index_materializer_idle_ms,
          :volume_index_materializer_slice_delay_ms,
          :volume_index_materializer_max_volumes_per_tick,
          :volume_index_materializer_max_cameras_per_slice
        ],
        &{&1, Application.fetch_env(:sesame_dvr, &1)}
      )

    ensure_retention_scheduler_started()
    ensure_disk_io_scheduler_started()
    ensure_camera_index_dirty_journal_started()
    old_scheduler_state = :sys.get_state(Scheduler, 2_000)
    old_delete_queue_state = :sys.get_state(DeleteQueue, 2_000)
    old_camera_materializer_state = :sys.get_state(CameraIndexMaterializer, 2_000)
    old_dirty_journal_state = :sys.get_state(CameraIndexDirtyJournal, 2_000)
    old_volume_materializer_state = :sys.get_state(VolumeIndexMaterializer, 2_000)
    old_disk_io_scheduler_state = :sys.get_state(DiskIoScheduler, 2_000)

    on_exit(fn ->
      RuntimeTuning.reset()

      Enum.each(old_app_env, fn {key, value} ->
        restore_app_env(key, value)
      end)

      replace_state_if_running(Scheduler, old_scheduler_state)
      :sys.replace_state(DeleteQueue, fn _state -> old_delete_queue_state end)
      :sys.replace_state(CameraIndexMaterializer, fn _state -> old_camera_materializer_state end)
      replace_state_if_running(CameraIndexDirtyJournal, old_dirty_journal_state)
      :sys.replace_state(VolumeIndexMaterializer, fn _state -> old_volume_materializer_state end)
      :sys.replace_state(DiskIoScheduler, fn _state -> old_disk_io_scheduler_state end)
      _ = Scheduler.update_runtime(%{}, 2_000)
      _ = CameraIndexMaterializer.update_runtime(%{}, 2_000)
      _ = VolumeIndexMaterializer.update_runtime(%{}, 2_000)
      _ = DiskIoScheduler.update_runtime(%{}, 2_000)

      Enum.each(old_env, fn
        {key, nil} -> System.delete_env(key)
        {key, value} -> System.put_env(key, value)
      end)
    end)

    :ok
  end

  defp ensure_retention_scheduler_started do
    case Process.whereis(Scheduler) do
      nil -> start_supervised!({Scheduler, []})
      pid -> pid
    end
  end

  defp ensure_disk_io_scheduler_started do
    case Process.whereis(DiskIoScheduler) do
      nil -> start_supervised!({DiskIoScheduler, []})
      pid -> pid
    end
  end

  defp ensure_camera_index_dirty_journal_started do
    case Process.whereis(CameraIndexDirtyJournal) do
      nil -> start_supervised!({CameraIndexDirtyJournal, [camera_index_dirty_journal: true]})
      pid -> pid
    end
  end

  defp replace_state_if_running(server, old_state) do
    case Process.whereis(server) do
      nil -> :ok
      _pid -> :sys.replace_state(server, fn _state -> old_state end)
    end
  end

  test "patches delete queue state without restarting the queue" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "deleteQueue" => %{
                   "max_workers" => 3,
                   "max_active_dirs" => 2,
                   "fast_drain_interval_ms" => 250
                 }
               }
             })

    assert %{max_workers: 3, max_active_dirs: 2, fast_drain_interval_ms: 250} =
             :sys.get_state(DeleteQueue, 2_000)

    assert "runtime_state" =
             snapshot
             |> field("deleteQueue", "max_workers")
             |> Map.fetch!(:source)

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "toggles debug diagnostics through runtime tuning" do
    System.put_env("SESAME_DVR_DEBUG_ENABLED", "1")
    assert SesameDvr.debug_enabled?()

    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "runtimeDiagnostics" => %{"debug_enabled" => false}
               }
             })

    refute SesameDvr.debug_enabled?()

    assert %{value: false, source: "runtime_env"} =
             field(snapshot, "runtimeDiagnostics", "debug_enabled")

    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "runtimeDiagnostics" => %{"debug_enabled" => true}
               }
             })

    assert SesameDvr.debug_enabled?()

    assert %{value: true, source: "env"} =
             field(snapshot, "runtimeDiagnostics", "debug_enabled")
  end

  test "patches stream bulk concurrency through runtime tuning" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "streamRuntime" => %{"stream_bulk_concurrency" => 48}
               }
             })

    assert Application.get_env(:sesame_dvr, :stream_bulk_concurrency) == 48
    assert SesameDvr.RuntimeEnv.app_env_int(:stream_bulk_concurrency, 20, 1) == 48

    assert %{value: 48, source: "runtime_app_env"} =
             field(snapshot, "streamRuntime", "stream_bulk_concurrency")

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "patches direct archive native repair mode through runtime tuning" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "directArchive" => %{
                   "direct_archive_video_timeline_repair_mode" => "always",
                   "direct_archive_segment_close_jitter_ms" => 8_000,
                   "native_direct_write_cpu_profile_enabled" => true
                 }
               }
             })

    assert System.get_env("SESAME_DVR_DIRECT_ARCHIVE_VIDEO_TIMELINE_REPAIR_MODE") == "always"
    assert System.get_env("SESAME_DVR_DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS") == "8000"
    assert System.get_env("SESAME_DVR_NATIVE_DIRECT_WRITE_CPU_PROFILE_ENABLED") == "1"

    assert %{value: "always", source: "runtime_env"} =
             field(snapshot, "directArchive", "direct_archive_video_timeline_repair_mode")

    assert %{value: 8_000, source: "runtime_env"} =
             field(snapshot, "directArchive", "direct_archive_segment_close_jitter_ms")

    assert %{value: true, source: "runtime_env"} =
             field(snapshot, "directArchive", "native_direct_write_cpu_profile_enabled")

    assert {:error,
            {:invalid_runtime_tuning_value, "directArchive",
             "direct_archive_video_timeline_repair_mode"}} =
             RuntimeTuning.update(%{
               "values" => %{
                 "directArchive" => %{
                   "direct_archive_video_timeline_repair_mode" => "sometimes"
                 }
               }
             })

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "toggles background workers through runtime tuning" do
    if is_nil(Process.whereis(Scheduler)) do
      start_supervised!({Scheduler, []})
    end

    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "retentionScheduler" => %{"enabled" => false},
                 "deleteQueue" => %{"enabled" => false},
                 "cameraIndexMaterializer" => %{"enabled" => false}
               }
             })

    assert %{value: false, source: "runtime_env"} =
             field(snapshot, "retentionScheduler", "enabled")

    assert Application.get_env(:sesame_dvr, :retention_scheduler_enabled) == false
    assert System.get_env("SESAME_DVR_RETENTION_SCHEDULER_ENABLED") == "0"
    assert %{enabled: false} = Scheduler.metrics(2_000)
    assert %{enabled: false, timer_ref: nil} = :sys.get_state(DeleteQueue, 2_000)
    assert %{enabled: false, timer_ref: nil} = :sys.get_state(CameraIndexMaterializer, 2_000)

    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "retentionScheduler" => %{"enabled" => true},
                 "deleteQueue" => %{"enabled" => true},
                 "cameraIndexMaterializer" => %{"enabled" => true}
               }
             })

    assert %{value: true, source: "runtime_env"} =
             field(snapshot, "retentionScheduler", "enabled")

    assert Application.get_env(:sesame_dvr, :retention_scheduler_enabled) == true
    assert System.get_env("SESAME_DVR_RETENTION_SCHEDULER_ENABLED") == "1"
    assert %{enabled: true} = Scheduler.metrics(2_000)
    assert %{enabled: true} = DeleteQueue.stats(2_000)
    assert %{enabled: true} = CameraIndexMaterializer.stats(2_000)
  end

  test "retention scheduler enabled stays configurable while scheduler metrics are unavailable" do
    System.delete_env("SESAME_DVR_RETENTION_SCHEDULER_ENABLED")
    Application.delete_env(:sesame_dvr, :retention_scheduler_enabled)

    pid = Process.whereis(Scheduler)
    :sys.suspend(pid)

    try do
      snapshot = RuntimeTuning.snapshot()
      field = field(snapshot, "retentionScheduler", "enabled")

      assert %{value: true, source: "default"} = field
      refute field[:error]
      refute section(snapshot, "retentionScheduler")[:status] == "unavailable"
    after
      :sys.resume(pid)
    end
  end

  test "patches autonomous materializer runtime settings" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "cameraIndexMaterializer" => %{
                   "idle_delay_ms" => 1_111,
                   "slice_delay_ms" => 22,
                   "max_cameras_per_slice" => 5,
                   "max_workers" => 3,
                   "max_workers_per_volume" => 2
                 }
               }
             })

    assert %{
             idle_delay_ms: 1_111,
             slice_delay_ms: 22,
             max_cameras_per_slice: 5,
             max_workers: 3,
             max_workers_per_volume: 2
           } =
             :sys.get_state(CameraIndexMaterializer, 2_000)

    assert %{maxCamerasPerSlice: 5, maxWorkers: 3, maxWorkersPerVolume: 2, status: nil} =
             CameraIndexMaterializer.stats(1) |> Map.put_new(:status, nil)

    assert "runtime_state" =
             snapshot
             |> field("cameraIndexMaterializer", "max_cameras_per_slice")
             |> Map.fetch!(:source)

    assert "runtime_state" =
             snapshot
             |> field("cameraIndexMaterializer", "max_workers")
             |> Map.fetch!(:source)

    assert "runtime_state" =
             snapshot
             |> field("cameraIndexMaterializer", "max_workers_per_volume")
             |> Map.fetch!(:source)

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "patches DiskIoScheduler global limits and weighted lane settings" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "cameraIndexMaterializer" => %{
                   "max_workers" => 14
                 },
                 "diskIoScheduler" => %{
                   "max_active" => 32,
                   "max_active_per_volume" => 4,
                   "camera_index_materializer_weight" => 11,
                   "camera_index_materializer_max_active" => 14,
                   "camera_index_materializer_max_per_volume" => 2,
                   "delete_file_weight" => 5
                 }
               }
             })

    assert %{max_workers: 14} = :sys.get_state(CameraIndexMaterializer, 2_000)

    stats = DiskIoScheduler.stats()
    assert stats.maxActive == 32
    assert stats.maxActivePerVolume == 4

    lane = disk_io_lane("camera_index_materializer")
    assert lane.weight == 11
    assert lane.maxActive == 14
    assert lane.maxPerVolume == 2

    delete_lane = disk_io_lane("delete_file")
    assert delete_lane.weight == 5

    assert %{value: 32, source: "runtime_state"} =
             field(snapshot, "diskIoScheduler", "max_active")

    assert %{value: 4, source: "runtime_state"} =
             field(snapshot, "diskIoScheduler", "max_active_per_volume")

    assert %{value: 11, source: "runtime_state"} =
             field(snapshot, "diskIoScheduler", "camera_index_materializer_weight")

    assert %{value: 14, source: "runtime_state"} =
             field(snapshot, "diskIoScheduler", "camera_index_materializer_max_active")

    assert %{value: 2, source: "runtime_state"} =
             field(snapshot, "diskIoScheduler", "camera_index_materializer_max_per_volume")

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "materializer stats return cached values while servers are busy" do
    assert :ok =
             CameraIndexMaterializer.update_runtime(
               %{max_cameras_per_slice: 9, max_workers: 4, max_workers_per_volume: 2},
               2_000
             )

    assert :ok =
             VolumeIndexMaterializer.update_runtime(
               %{max_volumes_per_tick: 3, max_cameras_per_slice: 11},
               2_000
             )

    camera_pid = Process.whereis(CameraIndexMaterializer)
    volume_pid = Process.whereis(VolumeIndexMaterializer)
    assert is_pid(camera_pid)
    assert is_pid(volume_pid)

    :sys.suspend(camera_pid)
    :sys.suspend(volume_pid)

    try do
      assert %{running: true, maxCamerasPerSlice: 9, maxWorkers: 4, maxWorkersPerVolume: 2} =
               CameraIndexMaterializer.stats(1)

      assert %{running: true, maxVolumesPerTick: 3, maxCamerasPerSlice: 11} =
               VolumeIndexMaterializer.stats(1)

      refute Map.get(CameraIndexMaterializer.stats(1), :status) == "timeout"
      refute Map.get(VolumeIndexMaterializer.stats(1), :status) == "timeout"
    after
      :sys.resume(camera_pid)
      :sys.resume(volume_pid)
    end
  end

  test "patches materializer runtime settings while servers are busy" do
    assert :ok =
             CameraIndexMaterializer.update_runtime(
               %{max_cameras_per_slice: 9, max_workers: 4, max_workers_per_volume: 2},
               2_000
             )

    camera_pid = Process.whereis(CameraIndexMaterializer)
    assert is_pid(camera_pid)

    :sys.suspend(camera_pid)

    try do
      assert {:ok, snapshot} =
               RuntimeTuning.update(%{
                 "values" => %{
                   "cameraIndexMaterializer" => %{
                     "max_cameras_per_slice" => 17,
                     "max_workers" => 5,
                     "max_workers_per_volume" => 3
                   }
                 }
               })

      assert %{value: 17, source: "runtime_state"} =
               field(snapshot, "cameraIndexMaterializer", "max_cameras_per_slice")

      assert %{value: 5, source: "runtime_state"} =
               field(snapshot, "cameraIndexMaterializer", "max_workers")

      assert %{value: 3, source: "runtime_state"} =
               field(snapshot, "cameraIndexMaterializer", "max_workers_per_volume")

      assert %{running: true, maxCamerasPerSlice: 17, maxWorkers: 5, maxWorkersPerVolume: 3} =
               CameraIndexMaterializer.stats(1)
    after
      :sys.resume(camera_pid)
    end
  end

  test "snapshot includes localized hint metadata for every field" do
    snapshot = RuntimeTuning.snapshot()

    for section <- snapshot.sections, field <- section.fields do
      assert is_binary(field.hint)
      assert field.hint != ""
      assert field.hintI18nKey == "runtimeTuningHint.#{section.id}.#{field.key}"
    end
  end

  test "applies scheduler env-style overrides only inside the current runtime" do
    assert {:ok, _snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "retentionScheduler" => %{"retention_max_cameras_per_tick" => "7"}
               }
             })

    assert System.get_env("SESAME_DVR_RETENTION_MAX_CAMERAS_PER_TICK") == "7"

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "patches live buffer app-env settings" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "liveBuffer" => %{
                   "live_buffer_mode" => "memory",
                   "live_segment_duration_ms" => "2000",
                   "live_segment_count" => 8
                 }
               }
             })

    assert Application.get_env(:sesame_dvr, :live_buffer_mode) == "memory"
    assert Application.get_env(:sesame_dvr, :live_buffer_segment_duration_ms) == 2_000
    assert Application.get_env(:sesame_dvr, :live_buffer_segment_count) == 8

    assert %{value: "memory", source: "runtime_app_env"} =
             field(snapshot, "liveBuffer", "live_buffer_mode")

    assert is_nil(field(snapshot, "liveBuffer", "live_buffer_tmpfs_root"))
  end

  test "patches native IO gateway env settings" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "nativeIoGateway" => %{
                   "native_io_gateway_global_max_active_writes" => 128,
                   "native_io_gateway_volume_max_active_writes" => 8,
                   "native_io_gateway_global_max_queued" => 512,
                   "native_io_gateway_volume_max_queued" => 32,
                   "native_io_gateway_global_max_queued_bytes" => 268_435_456,
                   "native_io_gateway_volume_max_queued_bytes" => 33_554_432,
                   "native_io_gateway_archive_write_weight" => 20,
                   "native_io_gateway_index_write_weight" => 5
                 }
               }
             })

    assert System.get_env("SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE_WRITES") == "128"
    assert System.get_env("SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE_WRITES") == "8"
    assert System.get_env("SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED") == "512"
    assert System.get_env("SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED") == "32"
    assert System.get_env("SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES") == "268435456"
    assert System.get_env("SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES") == "33554432"
    assert System.get_env("SESAME_DVR_NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT") == "20"
    assert System.get_env("SESAME_DVR_NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT") == "5"

    assert %{value: 512, source: "runtime_env"} =
             field(snapshot, "nativeIoGateway", "native_io_gateway_global_max_queued")

    assert %{value: 32, source: "runtime_env"} =
             field(snapshot, "nativeIoGateway", "native_io_gateway_volume_max_queued")

    assert %{value: 268_435_456, source: "runtime_env"} =
             field(snapshot, "nativeIoGateway", "native_io_gateway_global_max_queued_bytes")

    assert %{value: 33_554_432, source: "runtime_env"} =
             field(snapshot, "nativeIoGateway", "native_io_gateway_volume_max_queued_bytes")

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "reads app-env runtime tuning fields from system env when app env is unset" do
    Application.delete_env(:sesame_dvr, :retention_volume_cleanup_concurrency)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_actual_head_ttl_ms)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_materializer_interval_ms)
    Application.delete_env(:sesame_dvr, :actual_index_cidx_materializer_interval_ms)

    System.put_env("SESAME_DVR_RETENTION_VOLUME_CLEANUP_CONCURRENCY", "9")
    System.put_env("SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_HEAD_TTL_MS", "22222")
    System.put_env("SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_INTERVAL_MS", "1500")
    System.put_env("SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_INTERVAL_MS", "2500")

    snapshot = RuntimeTuning.snapshot()

    assert %{value: 9, source: "env"} =
             field(snapshot, "retentionScheduler", "retention_volume_cleanup_concurrency")

    assert %{value: 22_222, source: "env"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_actual_head_ttl_ms")

    assert %{value: 1_500, source: "env"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_materializer_interval_ms")

    assert %{value: 2_500, source: "env"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_materializer_interval_ms")

    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "actualIndexState" => %{
                   "actual_index_hidx_actual_head_ttl_ms" => 33_333,
                   "actual_index_hidx_materializer_enabled" => false,
                   "actual_index_hidx_materializer_interval_ms" => 1_000,
                   "actual_index_hidx_materializer_limit" => 16,
                   "actual_index_cidx_materializer_enabled" => false,
                   "actual_index_cidx_materializer_interval_ms" => 3_000,
                   "actual_index_cidx_materializer_limit" => 32
                 }
               }
             })

    assert %{value: 33_333, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_actual_head_ttl_ms")

    assert %{value: false, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_materializer_enabled")

    assert %{value: 1_000, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_materializer_interval_ms")

    assert %{value: 16, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_materializer_limit")

    assert %{value: false, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_materializer_enabled")

    assert %{value: 3_000, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_materializer_interval_ms")

    assert %{value: 32, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_materializer_limit")
  end

  test "uses production actual index defaults when app env and system env are unset" do
    Application.delete_env(:sesame_dvr, :actual_index_hidx_actual_head_ttl_ms)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_actual_tail_ttl_ms)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_disk_mirror_ttl_ms)
    Application.delete_env(:sesame_dvr, :actual_index_cidx_actual_ttl_ms)
    Application.delete_env(:sesame_dvr, :actual_index_cidx_disk_mirror_ttl_ms)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_actual_max_entries)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_actual_max_bytes)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_disk_mirror_max_entries)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_disk_mirror_max_bytes)
    Application.delete_env(:sesame_dvr, :actual_index_cidx_actual_max_entries)
    Application.delete_env(:sesame_dvr, :actual_index_cidx_actual_max_bytes)
    Application.delete_env(:sesame_dvr, :actual_index_cidx_disk_mirror_max_entries)
    Application.delete_env(:sesame_dvr, :actual_index_cidx_disk_mirror_max_bytes)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_materializer_enabled)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_materializer_interval_ms)
    Application.delete_env(:sesame_dvr, :actual_index_hidx_materializer_limit)
    Application.delete_env(:sesame_dvr, :actual_index_cidx_materializer_enabled)
    Application.delete_env(:sesame_dvr, :actual_index_cidx_materializer_interval_ms)
    Application.delete_env(:sesame_dvr, :actual_index_cidx_materializer_limit)

    System.delete_env("SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_HEAD_TTL_MS")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_TAIL_TTL_MS")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_HIDX_DISK_MIRROR_TTL_MS")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_CIDX_ACTUAL_TTL_MS")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_CIDX_DISK_MIRROR_TTL_MS")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_MAX_ENTRIES")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_MAX_BYTES")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_HIDX_DISK_MIRROR_MAX_ENTRIES")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_HIDX_DISK_MIRROR_MAX_BYTES")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_CIDX_ACTUAL_MAX_ENTRIES")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_CIDX_ACTUAL_MAX_BYTES")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_CIDX_DISK_MIRROR_MAX_ENTRIES")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_CIDX_DISK_MIRROR_MAX_BYTES")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_ENABLED")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_INTERVAL_MS")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_LIMIT")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_ENABLED")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_INTERVAL_MS")
    System.delete_env("SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_LIMIT")

    snapshot = RuntimeTuning.snapshot()

    assert %{value: 7_200_000, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_actual_head_ttl_ms")

    assert %{value: 0, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_actual_tail_ttl_ms")

    assert %{value: 7_200_000, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_disk_mirror_ttl_ms")

    assert %{value: 7_200_000, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_actual_ttl_ms")

    assert %{value: 7_200_000, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_disk_mirror_ttl_ms")

    assert %{value: 100_000, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_actual_max_entries")

    assert %{value: 536_870_912, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_actual_max_bytes")

    assert %{value: 250_000, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_actual_max_entries")

    assert %{value: 268_435_456, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_disk_mirror_max_bytes")

    assert %{value: true, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_materializer_enabled")

    assert %{value: 2_000, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_materializer_interval_ms")

    assert %{value: 256, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_materializer_limit")

    assert %{value: true, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_materializer_enabled")

    assert %{value: 5_000, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_materializer_interval_ms")

    assert %{value: 512, source: "default"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_materializer_limit")
  end

  test "persists current non-default runtime tuning to startup env file" do
    env_file =
      Path.join(
        System.tmp_dir!(),
        "sesame-dvr-runtime-tuning-#{System.unique_integer([:positive])}.env"
      )

    File.write!(env_file, """
    # keep unrelated settings
    OTHER_SETTING='1'
    SESAME_DVR_STORAGE_CAMERA_INDEX_CACHE_MAX_SIZE='999'
    SESAME_DVR_STORAGE_CAMERA_INDEX_CIDX_SAFETY_HOURS='8'
    SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_VOLUMES_PER_TICK='6'
    SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH='2000'
    SESAME_DVR_ARCHIVE_INDEX_HOUR_FLUSH_DELAY_MS='8000'
    SESAME_DVR_ARCHIVE_CATALOG_QUEUE_ENABLED='1'
    SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_UPDATES='1000'
    SESAME_DVR_NATIVE_DIRECT_ARCHIVE_HIDX_ENABLED='0'
    SESAME_DVR_RETENTION_MAX_CAMERAS_PER_TICK='99'
    """)

    on_exit(fn -> File.rm(env_file) end)

    assert {:ok, _snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "retentionScheduler" => %{
                   "retention_max_cameras_per_tick" => 7
                 },
                 "actualIndexState" => %{
                   "actual_index_hidx_actual_head_ttl_ms" => 12_345,
                   "actual_index_hidx_actual_max_entries" => 123_456,
                   "actual_index_cidx_actual_ttl_ms" => 222_222,
                   "actual_index_cidx_disk_mirror_max_entries" => 1_111,
                   "actual_index_hidx_materializer_enabled" => false,
                   "actual_index_hidx_materializer_interval_ms" => 1_500,
                   "actual_index_hidx_materializer_limit" => 64,
                   "actual_index_cidx_materializer_enabled" => false,
                   "actual_index_cidx_materializer_interval_ms" => 2_500,
                   "actual_index_cidx_materializer_limit" => 128
                 },
                 "cameraIndexMaterializer" => %{
                   "max_workers" => 13,
                   "max_workers_per_volume" => 2
                 },
                 "diskIoScheduler" => %{
                   "camera_index_materializer_max_active" => 13,
                   "camera_index_materializer_max_per_volume" => 1,
                   "delete_file_weight" => 5
                 },
                 "nativeIoGateway" => %{
                   "native_io_gateway_global_max_queued_bytes" => 268_435_456,
                   "native_io_gateway_volume_max_queued_bytes" => 33_554_432
                 },
                 "directArchive" => %{
                   "direct_archive_video_timeline_repair_mode" => "off",
                   "direct_archive_segment_close_jitter_ms" => 8_000,
                   "native_direct_write_cpu_profile_enabled" => true
                 }
               }
             })

    assert {:ok, result} = RuntimeTuning.persist_startup(env_file: env_file)

    assert result.startupConfig.path == env_file
    assert "SESAME_DVR_RETENTION_MAX_CAMERAS_PER_TICK" in result.startupConfig.writtenKeys
    assert "SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_HEAD_TTL_MS" in result.startupConfig.writtenKeys
    assert "SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_MAX_ENTRIES" in result.startupConfig.writtenKeys
    assert "SESAME_DVR_ACTUAL_INDEX_CIDX_ACTUAL_TTL_MS" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_ACTUAL_INDEX_CIDX_DISK_MIRROR_MAX_ENTRIES" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_ENABLED" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_INTERVAL_MS" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_LIMIT" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_ENABLED" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_INTERVAL_MS" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_LIMIT" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_MAX_ACTIVE" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_MAX_PER_VOLUME" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_DISK_IO_DELETE_FILE_WEIGHT" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_DIRECT_ARCHIVE_VIDEO_TIMELINE_REPAIR_MODE" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_NATIVE_DIRECT_WRITE_CPU_PROFILE_ENABLED" in result.startupConfig.writtenKeys

    assert "SESAME_DVR_STORAGE_CAMERA_INDEX_CACHE_MAX_SIZE" in result.startupConfig.removedKeys
    assert "SESAME_DVR_STORAGE_CAMERA_INDEX_CIDX_SAFETY_HOURS" in result.startupConfig.removedKeys

    assert "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_VOLUMES_PER_TICK" in result.startupConfig.removedKeys
    assert "SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH" in result.startupConfig.removedKeys
    assert "SESAME_DVR_ARCHIVE_INDEX_HOUR_FLUSH_DELAY_MS" in result.startupConfig.removedKeys
    assert "SESAME_DVR_ARCHIVE_CATALOG_QUEUE_ENABLED" in result.startupConfig.removedKeys

    assert "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_UPDATES" in result.startupConfig.removedKeys

    assert "SESAME_DVR_NATIVE_DIRECT_ARCHIVE_HIDX_ENABLED" in result.startupConfig.removedKeys

    data = File.read!(env_file)

    assert data =~ "OTHER_SETTING='1'"
    assert data =~ "SESAME_DVR_RETENTION_MAX_CAMERAS_PER_TICK='7'"
    assert data =~ "SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_HEAD_TTL_MS='12345'"
    assert data =~ "SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_MAX_ENTRIES='123456'"
    assert data =~ "SESAME_DVR_ACTUAL_INDEX_CIDX_ACTUAL_TTL_MS='222222'"
    assert data =~ "SESAME_DVR_ACTUAL_INDEX_CIDX_DISK_MIRROR_MAX_ENTRIES='1111'"
    assert data =~ "SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_ENABLED='0'"
    assert data =~ "SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_INTERVAL_MS='1500'"
    assert data =~ "SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_LIMIT='64'"
    assert data =~ "SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_ENABLED='0'"
    assert data =~ "SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_INTERVAL_MS='2500'"
    assert data =~ "SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_LIMIT='128'"
    assert data =~ "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS='13'"
    assert data =~ "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME='2'"
    assert data =~ "SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_MAX_ACTIVE='13'"
    assert data =~ "SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_MAX_PER_VOLUME='1'"
    assert data =~ "SESAME_DVR_DISK_IO_DELETE_FILE_WEIGHT='5'"
    assert data =~ "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES='268435456'"
    assert data =~ "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES='33554432'"
    assert data =~ "SESAME_DVR_DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS='8000'"
    assert data =~ "SESAME_DVR_NATIVE_DIRECT_WRITE_CPU_PROFILE_ENABLED='1'"
    refute data =~ "SESAME_DVR_STORAGE_CAMERA_INDEX_CACHE_MAX_SIZE"
    refute data =~ "SESAME_DVR_STORAGE_CAMERA_INDEX_CIDX_SAFETY_HOURS"
    refute data =~ "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_VOLUMES_PER_TICK"
    refute data =~ "SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH"
    refute data =~ "SESAME_DVR_ARCHIVE_INDEX_HOUR_FLUSH_DELAY_MS"
    refute data =~ "SESAME_DVR_ARCHIVE_CATALOG_QUEUE_ENABLED"
    refute data =~ "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_UPDATES"
    refute data =~ "SESAME_DVR_NATIVE_DIRECT_ARCHIVE_HIDX_ENABLED"
    refute data =~ "SESAME_DVR_RECORDING_STATUS_CACHE_MAX_ENTRIES"
  end

  test "state workers can start from system env defaults" do
    Application.delete_env(:sesame_dvr, :camera_index_materializer_enabled)
    Application.delete_env(:sesame_dvr, :camera_index_materializer_idle_ms)
    Application.delete_env(:sesame_dvr, :camera_index_materializer_slice_delay_ms)
    Application.delete_env(:sesame_dvr, :camera_index_materializer_max_cameras_per_slice)
    Application.delete_env(:sesame_dvr, :camera_index_materializer_max_workers)
    Application.delete_env(:sesame_dvr, :camera_index_materializer_max_workers_per_volume)
    Application.delete_env(:sesame_dvr, :volume_index_materializer_enabled)
    Application.delete_env(:sesame_dvr, :volume_index_materializer_idle_ms)
    Application.delete_env(:sesame_dvr, :volume_index_materializer_slice_delay_ms)
    Application.delete_env(:sesame_dvr, :volume_index_materializer_max_volumes_per_tick)
    Application.delete_env(:sesame_dvr, :volume_index_materializer_max_cameras_per_slice)

    System.put_env("SESAME_DVR_CAMERA_INDEX_MATERIALIZER_ENABLED", "0")
    System.put_env("SESAME_DVR_CAMERA_INDEX_MATERIALIZER_IDLE_MS", "1234")
    System.put_env("SESAME_DVR_CAMERA_INDEX_MATERIALIZER_SLICE_DELAY_MS", "56")
    System.put_env("SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_CAMERAS_PER_SLICE", "7")
    System.put_env("SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS", "6")
    System.put_env("SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME", "2")
    System.put_env("SESAME_DVR_VOLUME_INDEX_MATERIALIZER_ENABLED", "0")
    System.put_env("SESAME_DVR_VOLUME_INDEX_MATERIALIZER_IDLE_MS", "2222")
    System.put_env("SESAME_DVR_VOLUME_INDEX_MATERIALIZER_SLICE_DELAY_MS", "77")
    System.put_env("SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_VOLUMES_PER_TICK", "3")
    System.put_env("SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_CAMERAS_PER_SLICE", "8")

    camera_name = :"camera_index_materializer_env_test_#{System.unique_integer([:positive])}"
    volume_name = :"volume_index_materializer_env_test_#{System.unique_integer([:positive])}"

    {:ok, camera_pid} = CameraIndexMaterializer.start_link(name: camera_name)
    {:ok, volume_pid} = VolumeIndexMaterializer.start_link(name: volume_name)

    on_exit(fn ->
      stop_if_alive(camera_pid)
      stop_if_alive(volume_pid)
    end)

    assert %{
             enabled: false,
             idle_delay_ms: 1_234,
             slice_delay_ms: 56,
             max_cameras_per_slice: 7,
             max_workers: 6,
             max_workers_per_volume: 2
           } = :sys.get_state(camera_pid, 2_000)

    assert %{
             enabled: false,
             idle_delay_ms: 2_222,
             slice_delay_ms: 77,
             max_volumes_per_tick: 3,
             max_cameras_per_slice: 8
           } = :sys.get_state(volume_pid, 2_000)
  end

  test "patches actual index state app env settings" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "actualIndexState" => %{
                   "actual_index_hidx_actual_head_ttl_ms" => "12345",
                   "actual_index_hidx_actual_tail_ttl_ms" => 0,
                   "actual_index_hidx_disk_mirror_max_bytes" => 65_432_100,
                   "actual_index_cidx_actual_max_entries" => 321,
                   "actual_index_cidx_disk_mirror_ttl_ms" => "345000"
                 }
               }
             })

    assert Application.get_env(:sesame_dvr, :actual_index_hidx_actual_head_ttl_ms) == 12_345
    assert Application.get_env(:sesame_dvr, :actual_index_hidx_actual_tail_ttl_ms) == 0

    assert Application.get_env(:sesame_dvr, :actual_index_hidx_disk_mirror_max_bytes) ==
             65_432_100

    assert Application.get_env(:sesame_dvr, :actual_index_cidx_actual_max_entries) == 321
    assert Application.get_env(:sesame_dvr, :actual_index_cidx_disk_mirror_ttl_ms) == 345_000

    assert %{value: 12_345, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_actual_head_ttl_ms")

    assert %{value: 0, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_actual_tail_ttl_ms")

    assert %{value: 65_432_100, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_hidx_disk_mirror_max_bytes")

    assert %{value: 321, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_actual_max_entries")

    assert %{value: 345_000, source: "runtime_app_env"} =
             field(snapshot, "actualIndexState", "actual_index_cidx_disk_mirror_ttl_ms")

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "patches RecordingStatus cache app env settings" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "recordingStatusCache" => %{
                   "recording_status_cache_ttl_ms" => "23456",
                   "recording_status_cache_max_entries" => 123
                 }
               }
             })

    assert Application.get_env(:sesame_dvr, :recording_status_cache_ttl_ms) == 23_456
    assert Application.get_env(:sesame_dvr, :recording_status_cache_max_entries) == 123

    assert %{value: 23_456, source: "runtime_app_env"} =
             field(snapshot, "recordingStatusCache", "recording_status_cache_ttl_ms")

    assert %{value: 123, source: "runtime_app_env"} =
             field(snapshot, "recordingStatusCache", "recording_status_cache_max_entries")

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "patches TimelapseSegments cache app env settings" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "timelapseSegmentsCache" => %{
                   "timelapse_segments_cache_ttl_ms" => "34567",
                   "timelapse_segments_cache_max_entries" => 321
                 }
               }
             })

    assert Application.get_env(:sesame_dvr, :timelapse_segments_cache_ttl_ms) == 34_567
    assert Application.get_env(:sesame_dvr, :timelapse_segments_cache_max_entries) == 321

    assert %{value: 34_567, source: "runtime_app_env"} =
             field(snapshot, "timelapseSegmentsCache", "timelapse_segments_cache_ttl_ms")

    assert %{value: 321, source: "runtime_app_env"} =
             field(snapshot, "timelapseSegmentsCache", "timelapse_segments_cache_max_entries")

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "rejects unknown tuning fields" do
    assert {:error, {:unknown_runtime_tuning_field, "deleteQueue", "anything"}} =
             RuntimeTuning.update(%{
               "values" => %{
                 "deleteQueue" => %{"anything" => 1}
               }
             })

    assert {:error, :empty_runtime_tuning_changes} =
             RuntimeTuning.update(%{
               "values" => %{
                 "removedLegacyQueue" => %{"enabled" => false}
               }
             })
  end

  defp field(snapshot, section_id, key) do
    snapshot
    |> section(section_id)
    |> Map.fetch!(:fields)
    |> Enum.find(&(&1.key == key))
  end

  defp section(snapshot, section_id) do
    Enum.find(snapshot.sections, &(&1.id == section_id))
  end

  defp disk_io_lane(lane_name) do
    DiskIoScheduler.stats()
    |> Map.fetch!(:lanes)
    |> Enum.find(&(&1.lane == lane_name))
  end

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)

  defp stop_if_alive(pid) do
    if Process.alive?(pid) do
      GenServer.stop(pid)
    end
  catch
    :exit, _reason -> :ok
  end
end
