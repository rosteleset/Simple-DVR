defmodule SesameDvr.Retention.DeleteQueueTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Retention.PathDeleteBlockState
  alias SesameDvr.Retention.DeletePendingJournal
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.RawFileIO

  setup do
    env_keys = [
      "SESAME_DVR_RETENTION_DELETE_QUEUE_DRAIN_INTERVAL_MS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_OPS_PER_DRAIN",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DIRS_PER_DRAIN",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DRAIN_MS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_WORKERS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_TASKS_PER_WORKER",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DIRS_PER_WORKER",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_TASKS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_DIRS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_DIRS_PER_VOLUME",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_FAST_DRAIN_PENDING",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_FAST_DRAIN_INTERVAL_MS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_QUEUED_FILES",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_QUEUED_DIRS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_VOLUME_REFRESH_INTERVAL_MS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_COMPLETED_CACHE_TTL_MS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_COMPLETED_CACHE_MAX",
      "SESAME_DVR_RETENTION_DELETE_PENDING_JOURNAL_ENABLED"
    ]

    old_config = Store.get()
    old_env = Map.new(env_keys, &{&1, System.get_env(&1)})
    DiskFlowMetrics.reset!()
    PathDeleteBlockState.clear()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      DiskFlowMetrics.reset!()
      PathDeleteBlockState.clear()

      Enum.each(old_env, fn
        {key, nil} -> System.delete_env(key)
        {key, value} -> System.put_env(key, value)
      end)
    end)

    :ok
  end

  test "defaults drain retention backlogs before they grow large" do
    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}")}
      )

    assert %{
             drainIntervalMs: 15_000,
             fastDrainPending: 5_000,
             fastDrainIntervalMs: 3_000,
             maxOpsPerDrain: 5_000,
             maxDirsPerDrain: 256,
             maxDrainMs: 2_000,
             maxWorkers: 1,
             maxWorkersSource: "storage_volumes",
             maxTasksPerWorker: 256,
             maxDirsPerWorker: 16,
             maxActiveDeleteTasks: 256,
             effectiveMaxOpsPerDrain: 256,
             maxActiveDirDeletes: 1,
             maxActiveDirDeletesPerVolume: 1,
             effectiveMaxDirsPerDrain: 16,
             maxQueuedFiles: 0,
             maxQueuedDirs: 0,
             completedCacheTtlMs: 3_600_000,
             completedCacheMax: 200_000,
             completedCacheSize: 0,
             skippedCompleted: 0,
             skippedCoveredFiles: 0,
             pathDeleteBlockSkips: 0,
             pathDeleteBlockState: %{entries: 0},
             missingFiles: 0,
             missingDirs: 0,
             enqueuedFiles: 0,
             enqueuedDirs: 0,
             enqueuedBytes: 0,
             rejectedFiles: 0,
             rejectedDirs: 0,
             deletedBytesUnknownDirs: 0,
             deletedHours: 0,
             retries: 0
           } = GenServer.call(pid, :stats, 5_000)
  end

  test "stats include per-volume queue diagnostics" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_volume_stats_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}, {"volume-b", true}])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000}
      )

    volume_a_dir = Path.join(root, "volume-a/segments/cam-a/2026/06/08/01")
    volume_a_file = Path.join(root, "volume-a/segments/cam-a/2026/06/08/02/segment.fmp4")
    volume_b_file = Path.join(root, "volume-b/segments/cam-b/2026/06/08/01/segment.fmp4")

    :ok =
      GenServer.cast(
        pid,
        {:enqueue, %{type: :dir, path: volume_a_dir, bytes: :unknown, source: :cutoff_synthetic}}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: volume_a_file, bytes: 10}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: volume_b_file, bytes: 20}})

    assert %{
             volumeQueues: volume_queues,
             volumeQueuesLimit: 32,
             volumeQueuesTruncated: 0
           } = GenServer.call(pid, :stats, 5_000)

    by_volume = Map.new(volume_queues, &{&1.volumeKey, &1})

    assert %{
             queued: 2,
             queuedFiles: 1,
             queuedDirs: 1,
             headType: "dir",
             headSource: "cutoff_synthetic",
             inflightTasks: 0,
             blockedReason: "dispatchable",
             blockedReasons: ["dispatchable"]
           } = Map.fetch!(by_volume, "volume:volume-a")

    assert %{
             queued: 1,
             queuedFiles: 1,
             queuedDirs: 0,
             headType: "file",
             inflightTasks: 0,
             blockedReason: "dispatchable",
             blockedReasons: ["dispatchable"]
           } = Map.fetch!(by_volume, "volume:volume-b")
  end

  test "stats include queue breakdown by source" do
    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: "/tmp/source-default.fmp4"}})

    :ok =
      GenServer.cast(
        pid,
        {:enqueue, %{type: :file, path: "/tmp/source-live-buffer.fmp4", source: :live_buffer}}
      )

    :ok =
      GenServer.cast(
        pid,
        {:enqueue, %{type: :dir, path: "/tmp/source-orphan", source: :archive_orphans}}
      )

    assert %{
             pending: 3,
             plannerDeleteBacklogPending: 2,
             pendingBySource: %{
               "archive_orphans" => 1,
               "live_buffer" => 1,
               "retention" => 1
             },
             queuedBySource: %{
               "archive_orphans" => 1,
               "live_buffer" => 1,
               "retention" => 1
             },
             activeBySource: %{}
           } = GenServer.call(pid, :stats, 5_000)
  end

  test "merged live-buffer and retention tasks count as planner backlog" do
    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000}
      )

    path = "/tmp/source-merged.fmp4"

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, source: :live_buffer}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path}})

    assert %{
             pending: 1,
             plannerDeleteBacklogPending: 1,
             pendingBySource: %{"retention" => 1}
           } = GenServer.call(pid, :stats, 5_000)
  end

  test "dispatches directory deletes while same-volume file worker is active" do
    parent = self()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_volume_block_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 2,
         max_tasks_per_worker: 1,
         delete_fun: fn task ->
           send(parent, {:delete_started, self(), task})

           receive do
             :finish_delete ->
               case task.type do
                 :dir -> {:ok, %{files: 0, dirs: 1, bytes: 0, missing_files: 0, missing_dirs: 0}}
                 :file -> {:ok, %{files: 1, dirs: 0, bytes: 0, missing_files: 0, missing_dirs: 0}}
               end
           after
             5_000 ->
               {:error, :test_timeout}
           end
         end}
      )

    volume_file = Path.join(root, "volume-a/segments/cam-a/2026/06/08/01/segment.fmp4")
    volume_dir = Path.join(root, "volume-a/segments/cam-a/2026/06/08/02")

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: volume_file, bytes: 10}})
    send(pid, :drain)

    assert_receive {:delete_started, file_worker_pid, %{type: :file}}, 1_000

    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: volume_dir, bytes: :unknown}})
    send(pid, :drain)

    assert_receive {:delete_started, dir_worker_pid, %{type: :dir, path: ^volume_dir}}, 1_000

    assert %{
             pending: 2,
             queuedDeletes: 0,
             activeDeletes: 2,
             activeFileDeletes: 1,
             activeDirDeletes: 1,
             volumeQueues: volume_queues
           } = GenServer.call(pid, :stats, 5_000)

    assert [
             %{
               volumeKey: "volume:volume-a",
               queuedDirs: 0,
               inflightWorkers: 2,
               inflightTasks: 2,
               inflightFiles: 1,
               inflightDirs: 1
             }
           ] = volume_queues

    send(file_worker_pid, :finish_delete)
    send(dir_worker_pid, :finish_delete)
  end

  test "flush waits through async workers without blocking queue stats" do
    parent = self()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_async_flush_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         max_tasks_per_worker: 1,
         delete_fun: fn task ->
           send(parent, {:delete_started, self(), task})

           receive do
             :finish_delete ->
               {:ok, %{files: 1, dirs: 0, bytes: 0, missing_files: 0, missing_dirs: 0}}
           after
             5_000 ->
               {:ok, %{files: 1, dirs: 0, bytes: 0, missing_files: 0, missing_dirs: 0}}
           end
         end}
      )

    path = Path.join(root, "volume-a/segments/cam-a/2026/06/08/01/segment.fmp4")
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, bytes: 10}})

    flush_task = Task.async(fn -> GenServer.call(pid, :flush, 5_000) end)
    assert_receive {:delete_started, worker_pid, %{type: :file, path: ^path}}, 1_000

    # Flush is allowed to wait for the worker, but it must not delete inside the
    # GenServer itself. Keeping the server responsive lets update diagnostics and
    # delete_done messages make progress while a physical unlink is still active.
    assert %{pending: 1, activeDeleteTasks: 1} = GenServer.call(pid, :stats, 500)
    refute Task.yield(flush_task, 100)

    send(worker_pid, :finish_delete)
    assert Task.await(flush_task, 5_000) == :ok
  end

  test "tracks logical enqueue counters without double-counting duplicate tasks" do
    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000}
      )

    path = Path.join(System.tmp_dir!(), "delete-queue-logical.fmp4")

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, bytes: :unknown}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, bytes: 12}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, bytes: 10}})

    assert %{
             pending: 1,
             enqueuedFiles: 1,
             enqueuedDirs: 0,
             enqueuedBytes: 12
           } = GenServer.call(pid, :stats, 5_000)

    assert %{retentionLogicalDeletedBytes: 12, retentionLogicalDeleteTasks: 1} =
             DiskFlowMetrics.counters()
  end

  test "path delete block state suppresses stale file work after physical delete" do
    path = Path.join(System.tmp_dir!(), "delete-queue-actual-state.fmp4")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         delete_fun: fn %{type: :file, path: ^path} ->
           {:ok, %{files: 1, dirs: 0, bytes: 0, missing_files: 0, missing_dirs: 0}}
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, bytes: :unknown}})
    send(pid, :drain)

    assert wait_until(fn ->
             %{pending: pending, pathDeleteBlockState: %{deleted: deleted}} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and deleted == 1
           end)

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, bytes: :unknown}})

    assert wait_until(fn ->
             %{pending: pending, pathDeleteBlockSkips: skips} = GenServer.call(pid, :stats, 5_000)
             pending == 0 and skips == 1
           end)
  end

  test "tracks deleted unknown-size hour directory counters" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_hour_dir_stats_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    hour_dir = Path.join(root, "volume-a/segments/camera/2026/06/02/10")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         delete_fun: fn %{type: :dir} ->
           {:ok, %{files: 0, dirs: 1, bytes: 0, missing_files: 0, missing_dirs: 0}}
         end}
      )

    :ok =
      GenServer.cast(
        pid,
        {:enqueue, %{type: :dir, path: hour_dir, bytes: :unknown, metric: :hour_dir}}
      )

    send(pid, :drain)

    assert wait_until(fn ->
             %{
               pending: pending,
               deletedDirs: deleted_dirs,
               deletedBytesUnknownDirs: unknown_size_dirs,
               deletedHours: deleted_hours
             } = GenServer.call(pid, :stats, 5_000)

             pending == 0 and deleted_dirs == 1 and unknown_size_dirs == 1 and
               deleted_hours == 1
           end)
  end

  test "does not count batched directory byte estimates as confirmed physical delete" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_batch_dir_bytes_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    first_dir = Path.join(root, "volume-a/segments/camera/2026/06/02/10")
    second_dir = Path.join(root, "volume-a/segments/camera/2026/06/02/11")
    File.mkdir_p!(first_dir)
    File.mkdir_p!(second_dir)
    File.write!(Path.join(first_dir, "segment.fmp4"), "segment")
    File.write!(Path.join(second_dir, "segment.fmp4"), "segment")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         max_tasks_per_worker: 2,
         max_dirs_per_worker: 2}
      )

    :ok =
      GenServer.cast(pid, {
        :enqueue_many,
        [
          %{type: :dir, path: first_dir, bytes: 100, metric: :hour_dir},
          %{type: :dir, path: second_dir, bytes: 200, metric: :hour_dir}
        ]
      })

    send(pid, :drain)

    assert :ok = GenServer.call(pid, :flush, 5_000)

    assert %{deletedDirs: 2, deletedBytes: 300, enqueuedBytes: 300} =
             GenServer.call(pid, :stats, 5_000)

    assert %{
             deletedBytes: 0,
             retentionLogicalDeletedBytes: 300,
             retentionLogicalDeleteTasks: 2
           } = DiskFlowMetrics.counters()
  end

  test "counts catalog-confirmed hour directory estimates as physical delete" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_catalog_dir_bytes_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    first_dir = Path.join(root, "volume-a/segments/camera/2026/06/02/10")
    second_dir = Path.join(root, "volume-a/segments/camera/2026/06/02/11")
    File.mkdir_p!(first_dir)
    File.mkdir_p!(second_dir)
    File.write!(Path.join(first_dir, "segment-a.fmp4"), "segment-a")
    File.write!(Path.join(second_dir, "segment-b.fmp4"), "segment-b")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         max_tasks_per_worker: 2,
         max_dirs_per_worker: 2}
      )

    :ok =
      GenServer.cast(pid, {
        :enqueue_many,
        [
          %{
            type: :dir,
            path: first_dir,
            bytes: 100,
            metric: :hour_dir,
            files_estimate: 3,
            physical_bytes_estimate?: true
          },
          %{
            type: :dir,
            path: second_dir,
            bytes: 200,
            metric: :hour_dir,
            files_estimate: 4,
            physical_bytes_estimate?: true
          }
        ]
      })

    send(pid, :drain)

    assert :ok = GenServer.call(pid, :flush, 5_000)

    assert %{deletedFiles: 7, deletedDirs: 2, deletedBytes: 300, enqueuedBytes: 300} =
             GenServer.call(pid, :stats, 5_000)

    assert %{
             deletedBytes: 300,
             retentionLogicalDeletedBytes: 300,
             retentionLogicalDeleteTasks: 2
           } = DiskFlowMetrics.counters()
  end

  test "prunes empty date parents after deleting an hour directory" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_hour_parent_prune_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    camera_root = Path.join(root, "volume-a/segments/camera")
    hour_dir = Path.join(camera_root, "2026/06/02/10")
    File.mkdir_p!(hour_dir)
    File.write!(Path.join(hour_dir, "segment.fmp4"), "segment")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         max_tasks_per_worker: 1}
      )

    :ok =
      GenServer.cast(
        pid,
        {:enqueue,
         %{
           type: :dir,
           path: hour_dir,
           bytes: :unknown,
           metric: :hour_dir,
           hour_key: "2026/06/02/10"
         }}
      )

    send(pid, :drain)

    assert :ok = GenServer.call(pid, :flush, 5_000)
    refute File.exists?(hour_dir)
    refute File.exists?(Path.join(camera_root, "2026/06/02"))
    refute File.exists?(Path.join(camera_root, "2026/06"))
    refute File.exists?(Path.join(camera_root, "2026"))
    assert File.dir?(camera_root)
  end

  test "empty dir task removes only empty archive parents" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_empty_parent_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    camera_root = Path.join(root, "volume-a/segments/camera")
    empty_day = Path.join(camera_root, "2026/06/02")
    non_empty_day = Path.join(camera_root, "2026/06/03")

    File.mkdir_p!(empty_day)
    File.mkdir_p!(non_empty_day)
    File.write!(Path.join(non_empty_day, "segment.fmp4"), "segment")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         max_tasks_per_worker: 1}
      )

    :ok =
      GenServer.cast(
        pid,
        {:enqueue,
         %{
           type: :empty_dir,
           path: empty_day,
           stop_path: camera_root,
           bytes: 0,
           metric: :empty_archive_parent_dir
         }}
      )

    send(pid, :drain)

    assert :ok = GenServer.call(pid, :flush, 5_000)
    refute File.exists?(empty_day)
    assert File.dir?(Path.join(camera_root, "2026/06"))
    assert File.dir?(non_empty_day)
    assert File.exists?(Path.join(non_empty_day, "segment.fmp4"))
  end

  test "indexed dir task removes unindexed remainder after non-empty hour rmdir" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_indexed_dir_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    volume_root = Path.join(root, "volume-a")
    volume = %Config.Storage.Volume{id: "volume-a", root: volume_root}
    hour_dir = Path.join(volume_root, "segments/camera/2026/06/02/03")
    segment_path = Path.join(hour_dir, "20260602_030000.fmp4")
    index_path = Path.join(hour_dir, ".hour_index.volume-a.hidx")
    unexpected_path = Path.join(hour_dir, "unexpected.fmp4")

    File.mkdir_p!(hour_dir)
    File.write!(segment_path, "segment")
    File.write!(index_path, "index")
    File.write!(unexpected_path, "unexpected")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         max_tasks_per_worker: 1}
      )

    :ok =
      GenServer.cast(
        pid,
        {:enqueue,
         %{
           type: :indexed_dir,
           path: hour_dir,
           bytes: 7,
           metric: :hour_dir,
           hour_key: "2026/06/02/03",
           camera_name: "camera",
           volume: volume,
           files: [
             %{path: segment_path, bytes: 7},
             %{path: index_path, bytes: :unknown}
           ]
         }}
      )

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        send(pid, :drain)
        assert :ok = GenServer.call(pid, :flush, 5_000)
      end)

    refute File.exists?(segment_path)
    refute File.exists?(index_path)
    refute File.exists?(unexpected_path)
    refute File.dir?(hour_dir)

    assert log =~ "retention indexed hour dir not empty"
    assert log =~ "removing unindexed remainder"
    assert log =~ "camera=camera"
    assert log =~ "hour=\"2026/06/02/03\""
  end

  test "suppresses repeated completed file tasks through path delete block state" do
    parent = self()
    path = Path.join(System.tmp_dir!(), "delete-queue-completed-cache.fmp4")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         completed_cache_ttl_ms: 60_000,
         completed_cache_max: 10,
         delete_fun: fn task ->
           send(parent, {:delete_attempted, task.path})
           {:ok, %{files: 0, dirs: 0, bytes: 0, missing_files: 1, missing_dirs: 0}}
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, bytes: :unknown}})
    send(pid, :drain)

    assert_receive {:delete_attempted, ^path}, 1_000

    assert wait_until(fn ->
             %{
               pending: pending,
               missingFiles: missing_files,
               completedCacheSize: completed_cache_size
             } = GenServer.call(pid, :stats, 5_000)

             pending == 0 and missing_files == 1 and completed_cache_size == 0
           end)

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, bytes: :unknown}})
    send(pid, :drain)

    assert wait_until(fn ->
             %{
               pending: pending,
               missingFiles: missing_files,
               skippedCompleted: skipped_completed,
               enqueuedFiles: enqueued,
               completedCacheSize: completed_cache_size,
               pathDeleteBlockSkips: path_delete_block_skips,
               pathDeleteBlockState: %{deleted: deleted}
             } = GenServer.call(pid, :stats, 5_000)

             pending == 0 and missing_files == 1 and skipped_completed == 0 and enqueued == 1 and
               completed_cache_size == 0 and path_delete_block_skips == 1 and deleted == 1
           end)
  end

  test "missing hour directory does not synthesize index feedback and completed-cache blocks repeats" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_missing_hour_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    path = Path.join([root, "volume-a", "segments", "cam-a", "2026", "04", "27", "10"])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         completed_cache_ttl_ms: 60_000,
         completed_cache_max: 10}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: path, bytes: :unknown}})
    send(pid, :drain)

    assert wait_until(fn ->
             %{
               pending: pending,
               missingDirs: missing_dirs,
               deletedDirs: deleted_dirs,
               completedCacheSize: completed_cache_size
             } = GenServer.call(pid, :stats, 5_000)

             pending == 0 and missing_dirs == 0 and deleted_dirs == 1 and
               completed_cache_size == 1
           end)

    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: path, bytes: :unknown}})

    assert wait_until(fn ->
             %{pending: pending, skippedCompleted: skipped_completed} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and skipped_completed == 1
           end)
  end

  test "indexed file batch deletes physically and commits Actual state in native batch" do
    unique = unique_id()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_native_indexed_#{unique}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    volume = %Config.Storage.Volume{
      id: "volume-a",
      root: Path.join(root, "volume-a"),
      enabled: true,
      writable: true,
      role: "primary"
    }

    camera = "cam-native-indexed-#{unique}"
    hour_key = "2026/06/27/18"
    hour_path = Path.join([volume.root, "segments", camera, "2026", "06", "27", "18"])
    segment_path = Path.join(hour_path, "segment-#{unique}.fmp4")
    File.mkdir_p!(hour_path)
    File.write!(segment_path, "payload")

    assert :ok =
             ActualIndexState.segment_committed(
               volume,
               camera,
               hour_key,
               hour_path,
               segment_path,
               %{
                 unix_ms: DateTime.to_unix(~U[2026-06-27 18:00:00Z], :millisecond),
                 duration_ms: 1_000,
                 bytes: 7
               }
             )

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         max_tasks_per_worker: 16}
      )

    task = %{
      type: :file,
      path: segment_path,
      bytes: 7,
      volume_id: volume.id,
      camera_name: camera,
      hour_key: hour_key,
      segment_id: Path.basename(segment_path),
      actual_index_delete_task_id: "native-indexed-delete-#{unique}",
      source: :planner
    }

    :ok = GenServer.cast(pid, {:enqueue, task})
    send(pid, :drain)

    assert wait_until(fn ->
             %{pending: pending, deletedFiles: deleted_files} = GenServer.call(pid, :stats, 5_000)
             pending == 0 and deleted_files == 1 and not File.exists?(segment_path)
           end)

    assert {:ok, %{hour_index: %{summary: %{count: 0, bytes: 0}}}} =
             ActualIndexState.hidx_hour_snapshot(volume, camera, hour_key, hour_path,
               hidx_actual_ttl_ms: 60_000
             )
  end

  test "batched path-only hour directory deletes do not synthesize index feedback" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_dir_feedback_batch_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    volume_root = Path.join(root, "volume-a")

    paths = [
      Path.join([volume_root, "segments", "cam-a", "2026", "04", "27", "10"]),
      Path.join([volume_root, "segments", "cam-a", "2026", "04", "27", "11"]),
      Path.join([volume_root, "segments", "cam-b", "2026", "04", "27", "10"])
    ]

    File.mkdir_p!(hd(paths))

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         max_dirs_per_drain: 16,
         max_dirs_per_worker: 16,
         completed_cache_ttl_ms: 60_000,
         completed_cache_max: 10}
      )

    Enum.each(paths, fn path ->
      :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: path, bytes: :unknown}})
    end)

    send(pid, :drain)

    assert wait_until(fn ->
             %{
               pending: pending,
               deletedDirs: deleted_dirs,
               missingDirs: missing_dirs
             } = GenServer.call(pid, :stats, 5_000)

             pending == 0 and deleted_dirs == 3 and missing_dirs == 0
           end)
  end

  test "drops queued child file tasks when parent directory delete is queued" do
    parent = self()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_child_drop_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    hour_dir = Path.join(root, "volume-a/segments/camera/2026/06/02/10")
    file = Path.join(hour_dir, "segment.fmp4")
    preview = Path.join(hour_dir, ".previews/segment.jpg")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         delete_fun: fn task ->
           send(parent, {:delete_attempted, task.type, task.path})
           {:ok, %{files: 0, dirs: 1, bytes: 0, missing_files: 0, missing_dirs: 0}}
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: file, bytes: 11}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: preview, bytes: :unknown}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: hour_dir, bytes: :unknown}})

    assert %{
             pending: 1,
             pendingFileDeletes: 0,
             pendingDirDeletes: 1,
             queuedDeletes: 1,
             queuedFileDeletes: 0,
             queuedDirDeletes: 1,
             enqueuedFiles: 2,
             enqueuedDirs: 1,
             skippedCoveredFiles: 2
           } = GenServer.call(pid, :stats, 5_000)

    send(pid, :drain)
    assert_receive {:delete_attempted, :dir, ^hour_dir}, 1_000
    refute_receive {:delete_attempted, :file, _path}, 200
  end

  test "skips child file tasks covered by queued or completed parent directory delete" do
    parent = self()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_child_skip_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    hour_dir = Path.join(root, "volume-a/segments/camera/2026/06/02/11")
    first_file = Path.join(hour_dir, "first.fmp4")
    second_file = Path.join(hour_dir, "second.fmp4")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         delete_fun: fn task ->
           send(parent, {:delete_attempted, task.type, task.path})
           {:ok, %{files: 0, dirs: 1, bytes: 0, missing_files: 0, missing_dirs: 0}}
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: hour_dir, bytes: :unknown}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: first_file, bytes: 10}})

    assert %{pending: 1, skippedCoveredFiles: 1} = GenServer.call(pid, :stats, 5_000)

    send(pid, :drain)
    assert_receive {:delete_attempted, :dir, ^hour_dir}, 1_000

    assert wait_until(fn ->
             %{pending: pending, deletedDirs: deleted_dirs} = GenServer.call(pid, :stats, 5_000)
             pending == 0 and deleted_dirs == 1
           end)

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: second_file, bytes: 10}})

    assert wait_until(fn ->
             %{pending: pending, skippedCoveredFiles: skipped} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and skipped == 2
           end)

    refute_receive {:delete_attempted, :file, _path}, 200
  end

  test "enqueues many tasks with one queue message" do
    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000}
      )

    first = Path.join(System.tmp_dir!(), "delete-queue-batch-first.fmp4")
    second = Path.join(System.tmp_dir!(), "delete-queue-batch-second.fmp4")
    hour = Path.join(System.tmp_dir!(), "delete-queue-batch-hour")

    :ok =
      GenServer.cast(pid, {
        :enqueue_many,
        [
          %{type: :file, path: first, bytes: 10},
          %{type: :file, path: second, bytes: :unknown},
          %{type: :dir, path: hour, bytes: 100}
        ]
      })

    assert %{
             pending: 3,
             enqueuedFiles: 2,
             enqueuedDirs: 1,
             enqueuedBytes: 110
           } = GenServer.call(pid, :stats, 5_000)

    assert %{retentionLogicalDeletedBytes: 110, retentionLogicalDeleteTasks: 3} =
             DiskFlowMetrics.counters()
  end

  test "hard queue limits reject excess file and dir tasks" do
    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_queued_files: 1,
         max_queued_dirs: 1}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: "/tmp/delete-queue-limit-a.fmp4"}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: "/tmp/delete-queue-limit-b.fmp4"}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: "/tmp/delete-queue-limit-a"}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: "/tmp/delete-queue-limit-b"}})

    assert %{
             pending: 2,
             queuedFileDeletes: 1,
             queuedDirDeletes: 1,
             maxQueuedFiles: 1,
             maxQueuedDirs: 1,
             enqueuedFiles: 1,
             enqueuedDirs: 1,
             rejectedFiles: 1,
             rejectedDirs: 1
           } = GenServer.call(pid, :stats, 5_000)
  end

  test "enqueue_many reports partially rejected tasks when hard queue limits are hit" do
    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_queued_files: 1,
         max_queued_dirs: 1}
      )

    file_a = "/tmp/delete-queue-batch-limit-a.fmp4"
    file_b = "/tmp/delete-queue-batch-limit-b.fmp4"
    dir_a = "/tmp/delete-queue-batch-limit-a"
    dir_b = "/tmp/delete-queue-batch-limit-b"

    assert {:limited,
            %{
              accepted: 2,
              acceptedFiles: 1,
              acceptedDirs: 1,
              rejectedFiles: 1,
              rejectedDirs: 1,
              rejected: rejected
            }} =
             GenServer.call(
               pid,
               {:enqueue_many,
                [
                  %{type: :file, path: file_a},
                  %{type: :file, path: file_b},
                  %{type: :dir, path: dir_a},
                  %{type: :dir, path: dir_b}
                ]},
               5_000
             )

    assert Enum.map(rejected, & &1.path) == [Path.expand(file_b), Path.expand(dir_b)]

    assert %{
             pending: 2,
             queuedFileDeletes: 1,
             queuedDirDeletes: 1,
             rejectedFiles: 1,
             rejectedDirs: 1
           } = GenServer.call(pid, :stats, 5_000)
  end

  test "uses one background delete worker per enabled storage volume" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_volumes_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [
      {"volume-a", true},
      {"volume-b", true},
      {"volume-c", false}
    ])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}")}
      )

    assert %{maxWorkers: 2, maxWorkersSource: "storage_volumes"} =
             GenServer.call(pid, :stats, 5_000)
  end

  test "caches storage volume worker defaults between refresh intervals" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_cached_volumes_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [
      {"volume-a", true},
      {"volume-b", true}
    ])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         volume_refresh_interval_ms: 60_000}
      )

    assert %{maxWorkers: 2, volumeRefreshIntervalMs: 60_000} =
             GenServer.call(pid, :stats, 5_000)

    put_storage_volumes(root, [{"volume-a", true}])

    # Stats is called frequently by dashboard/benchmark paths. It should not
    # rebuild storage volume roots every time; runtime config changes are picked
    # up by the next refresh interval instead.
    assert %{maxWorkers: 2} = GenServer.call(pid, :stats, 5_000)
  end

  test "refreshes storage volume worker defaults after the refresh interval" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_refresh_volumes_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [
      {"volume-a", true},
      {"volume-b", true}
    ])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         volume_refresh_interval_ms: 1}
      )

    assert %{maxWorkers: 2, volumeRefreshIntervalMs: 1} = GenServer.call(pid, :stats, 5_000)

    put_storage_volumes(root, [{"volume-a", true}])
    Process.sleep(5)

    assert %{maxWorkers: 1} = GenServer.call(pid, :stats, 5_000)
  end

  test "dispatches at most one delete worker per storage volume" do
    parent = self()
    release_ref = make_ref()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_volume_gate_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [
      {"volume-a", true},
      {"volume-b", true}
    ])

    volume_a = Path.join(root, "volume-a")
    volume_b = Path.join(root, "volume-b")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_tasks_per_worker: 1,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.path, self()})

           receive do
             ^release_ref -> {:ok, %{files: 1, dirs: 0, bytes: 7}}
           after
             5_000 -> {:error, :test_timeout}
           end
         end}
      )

    a_first = Path.join(volume_a, "first.fmp4")
    a_second = Path.join(volume_a, "second.fmp4")
    b_first = Path.join(volume_b, "first.fmp4")

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: a_first, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: a_second, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: b_first, bytes: 7}})

    send(pid, :drain)

    started =
      1..2
      |> Enum.map(fn _index ->
        assert_receive {:delete_started, path, worker_pid}, 1_000
        {path, worker_pid}
      end)

    started_paths = Enum.map(started, &elem(&1, 0))
    assert a_first in started_paths
    assert b_first in started_paths
    refute a_second in started_paths

    assert %{
             pending: 3,
             pendingFileDeletes: 3,
             pendingDirDeletes: 0,
             queuedDeletes: 1,
             queuedFileDeletes: 1,
             queuedDirDeletes: 0,
             activeDeletes: 2,
             activeFileDeletes: 2,
             activeDirDeletes: 0,
             maxWorkers: 2
           } =
             GenServer.call(pid, :stats, 5_000)

    Enum.each(started, fn {_path, worker_pid} -> send(worker_pid, release_ref) end)

    assert_receive {:delete_started, ^a_second, worker_pid}, 1_000
    send(worker_pid, release_ref)

    assert wait_until(fn ->
             %{pending: pending, deletedFiles: deleted_files} = GenServer.call(pid, :stats, 5_000)
             pending == 0 and deleted_files == 3
           end)
  end

  test "batches same-volume deletes inside one worker" do
    parent = self()
    release_ref = make_ref()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_volume_batch_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [{"volume-a", true}])

    volume_a = Path.join(root, "volume-a")
    first = Path.join(volume_a, "first.fmp4")
    second = Path.join(volume_a, "second.fmp4")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_tasks_per_worker: 2,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.path, self()})

           receive do
             ^release_ref -> {:ok, %{files: 1, dirs: 0, bytes: 7}}
           after
             5_000 -> {:error, :test_timeout}
           end
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: first, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: second, bytes: 7}})

    send(pid, :drain)

    assert_receive {:delete_started, ^first, worker_pid}, 1_000

    assert %{
             pending: 2,
             pendingFileDeletes: 2,
             pendingDirDeletes: 0,
             queuedDeletes: 0,
             queuedFileDeletes: 0,
             queuedDirDeletes: 0,
             activeDeletes: 1,
             activeDeleteTasks: 2,
             activeFileDeletes: 2,
             activeDirDeletes: 0,
             maxTasksPerWorker: 2
           } = GenServer.call(pid, :stats, 5_000)

    send(worker_pid, release_ref)
    assert_receive {:delete_started, ^second, ^worker_pid}, 1_000
    send(worker_pid, release_ref)

    assert wait_until(fn ->
             %{pending: pending, activeDeletes: active_deletes, deletedFiles: deleted_files} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and active_deletes == 0 and deleted_files == 2
           end)
  end

  test "caps concurrently active file delete tasks across workers" do
    parent = self()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_active_cap_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [
      {"volume-a", true},
      {"volume-b", true}
    ])

    volume_a = Path.join(root, "volume-a")
    volume_b = Path.join(root, "volume-b")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 4,
         max_tasks_per_worker: 2,
         max_active_tasks: 3,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.path, self()})
           Process.sleep(500)
           {:ok, %{files: 1, dirs: 0, bytes: 7}}
         end}
      )

    tasks = [
      Path.join(volume_a, "a1.fmp4"),
      Path.join(volume_a, "a2.fmp4"),
      Path.join(volume_b, "b1.fmp4"),
      Path.join(volume_b, "b2.fmp4"),
      Path.join(volume_b, "b3.fmp4")
    ]

    Enum.each(tasks, fn path ->
      :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, bytes: 7}})
    end)

    send(pid, :drain)

    assert_receive {:delete_started, _path, _worker_pid}, 1_000
    assert_receive {:delete_started, _path, _worker_pid}, 1_000

    assert %{
             pending: 5,
             queuedDeletes: 2,
             activeDeletes: 2,
             activeDeleteTasks: 3,
             maxTasksPerWorker: 2,
             maxActiveDeleteTasks: 3
           } = GenServer.call(pid, :stats, 5_000)

    assert wait_until(
             fn ->
               %{pending: pending, queuedDeletes: queued_deletes, deletedFiles: deleted_files} =
                 GenServer.call(pid, :stats, 5_000)

               pending == 2 and queued_deletes == 2 and deleted_files == 3
             end,
             150
           )

    send(pid, :drain)

    assert wait_until(
             fn ->
               %{pending: pending, activeDeletes: active_deletes, deletedFiles: deleted_files} =
                 GenServer.call(pid, :stats, 5_000)

               pending == 0 and active_deletes == 0 and deleted_files == 5
             end,
             150
           )
  end

  test "caps background drain budget to active delete task cap" do
    parent = self()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_drain_cap_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [{"volume-a", true}])
    volume_a = Path.join(root, "volume-a")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         max_ops_per_drain: 10,
         max_tasks_per_worker: 10,
         max_active_tasks: 3,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.path})
           {:ok, %{files: 1, dirs: 0, bytes: 7}}
         end}
      )

    tasks = Enum.map(1..5, &Path.join(volume_a, "segment-#{&1}.fmp4"))

    Enum.each(tasks, fn path ->
      :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: path, bytes: 7}})
    end)

    send(pid, :drain)

    for _index <- 1..3 do
      assert_receive {:delete_started, _path}, 1_000
    end

    assert wait_until(fn ->
             %{
               pending: pending,
               queuedDeletes: queued_deletes,
               activeDeletes: active_deletes,
               deletedFiles: deleted_files,
               maxOpsPerDrain: max_ops_per_drain,
               maxActiveDeleteTasks: max_active_tasks,
               effectiveMaxOpsPerDrain: effective_max_ops
             } = GenServer.call(pid, :stats, 5_000)

             pending == 2 and queued_deletes == 2 and active_deletes == 0 and
               deleted_files == 3 and max_ops_per_drain == 10 and max_active_tasks == 3 and
               effective_max_ops == 3
           end)

    refute_receive {:delete_started, _path}, 50
  end

  test "caps concurrently active directory deletes" do
    parent = self()
    release_ref = make_ref()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_dir_cap_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [
      {"volume-a", true},
      {"volume-b", true}
    ])

    first = Path.join([root, "volume-a", "segments", "cam-a", "2026", "06", "04", "10"])
    second = Path.join([root, "volume-b", "segments", "cam-b", "2026", "06", "04", "10"])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 4,
         max_dirs_per_drain: 4,
         max_active_dirs: 1,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.path, self()})

           receive do
             ^release_ref -> {:ok, %{files: 0, dirs: 1, bytes: 7}}
           after
             5_000 -> {:error, :test_timeout}
           end
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: first, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: second, bytes: 7}})

    send(pid, :drain)

    assert_receive {:delete_started, ^first, worker_pid}, 1_000
    refute_receive {:delete_started, ^second, _worker_pid}, 100

    assert %{
             pending: 2,
             pendingFileDeletes: 0,
             pendingDirDeletes: 2,
             queuedDeletes: 1,
             queuedFileDeletes: 0,
             queuedDirDeletes: 1,
             activeDeletes: 1,
             activeDeleteTasks: 1,
             activeFileDeletes: 0,
             activeDirDeletes: 1,
             maxActiveDirDeletes: 1,
             effectiveMaxDirsPerDrain: 4
           } = GenServer.call(pid, :stats, 5_000)

    send(worker_pid, release_ref)

    assert_receive {:delete_started, ^second, worker_pid}, 1_000

    assert %{
             pending: 1,
             queuedDeletes: 0,
             activeDeletes: 1,
             deletedDirs: 1
           } = GenServer.call(pid, :stats, 5_000)

    send(worker_pid, release_ref)

    assert wait_until(fn ->
             %{pending: pending, activeDeletes: active_deletes, deletedDirs: deleted_dirs} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and active_deletes == 0 and deleted_dirs == 2
           end)
  end

  test "schedules another drain when only directories remain after directory budget is exhausted" do
    parent = self()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_dir_budget_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [{"volume-a", true}])

    dirs =
      Enum.map(1..3, fn index ->
        Path.join([root, "volume-a", "segments", "cam-#{index}", "2026", "06", "04", "10"])
      end)

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 20,
         max_workers: 1,
         max_active_dirs: 1,
         max_dirs_per_drain: 1,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.path})
           {:ok, %{files: 0, dirs: 1, bytes: 7}}
         end}
      )

    Enum.each(dirs, fn path ->
      :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: path, bytes: 7}})
    end)

    Enum.each(dirs, fn path ->
      assert_receive {:delete_started, ^path}, 1_000
    end)

    assert wait_until(fn ->
             %{pending: pending, activeDeletes: active_deletes, deletedDirs: deleted_dirs} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and active_deletes == 0 and deleted_dirs == 3
           end)
  end

  test "directory-only backlog below fast threshold keeps fast draining" do
    parent = self()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_dir_fast_tail_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [{"volume-a", true}])

    dirs =
      Enum.map(1..3, fn index ->
        Path.join([root, "volume-a", "segments", "cam-#{index}", "2026", "06", "04", "10"])
      end)

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         fast_drain_pending: 1_000,
         fast_drain_interval_ms: 10,
         max_workers: 1,
         max_active_dirs: 1,
         max_dirs_per_drain: 1,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.path})
           {:ok, %{files: 0, dirs: 1, bytes: 7}}
         end}
      )

    Enum.each(dirs, fn path ->
      :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: path, bytes: 7}})
    end)

    Enum.each(dirs, fn path ->
      assert_receive {:delete_started, ^path}, 1_000
    end)

    assert wait_until(fn ->
             %{pending: pending, activeDeletes: active_deletes, deletedDirs: deleted_dirs} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and active_deletes == 0 and deleted_dirs == 3
           end)
  end

  test "directory-only backlog refills freed directory slots before all workers finish" do
    parent = self()
    release_ref = make_ref()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_dir_refill_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [
      {"volume-a", true},
      {"volume-b", true}
    ])

    a_first = Path.join([root, "volume-a", "segments", "cam-a", "2026", "06", "04", "10"])
    a_second = Path.join([root, "volume-a", "segments", "cam-b", "2026", "06", "04", "10"])
    b_first = Path.join([root, "volume-b", "segments", "cam-c", "2026", "06", "04", "10"])
    b_second = Path.join([root, "volume-b", "segments", "cam-d", "2026", "06", "04", "10"])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         fast_drain_interval_ms: 10,
         max_workers: 2,
         max_active_dirs: 2,
         max_active_dirs_per_volume: 1,
         max_dirs_per_drain: 2,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.path, self()})

           receive do
             ^release_ref -> {:ok, %{files: 0, dirs: 1, bytes: 7}}
           after
             5_000 -> {:error, :test_timeout}
           end
         end}
      )

    Enum.each([a_first, b_first, a_second, b_second], fn path ->
      :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: path, bytes: 7}})
    end)

    send(pid, :drain)

    assert_receive {:delete_started, ^a_first, a_first_worker}, 1_000
    assert_receive {:delete_started, ^b_first, b_first_worker}, 1_000
    refute_receive {:delete_started, ^a_second, _pid}, 100

    send(a_first_worker, release_ref)
    assert_receive {:delete_started, ^a_second, a_second_worker}, 1_000

    send(b_first_worker, release_ref)
    assert_receive {:delete_started, ^b_second, b_second_worker}, 1_000

    send(a_second_worker, release_ref)
    send(b_second_worker, release_ref)

    assert wait_until(fn ->
             %{pending: pending, activeDeletes: active_deletes, deletedDirs: deleted_dirs} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and active_deletes == 0 and deleted_dirs == 4
           end)
  end

  test "directory cap does not block file deletes from other volumes" do
    parent = self()
    release_ref = make_ref()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_dir_skip_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [
      {"volume-a", true},
      {"volume-b", true},
      {"volume-c", true}
    ])

    first_dir = Path.join([root, "volume-a", "segments", "cam-a", "2026", "06", "04", "10"])
    blocked_dir = Path.join([root, "volume-b", "segments", "cam-b", "2026", "06", "04", "10"])
    file = Path.join([root, "volume-c", "segments", "cam-c", "2026", "06", "04", "10", "1.fmp4"])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 4,
         max_active_dirs: 1,
         max_dirs_per_drain: 4,
         delete_fun: fn
           %{type: :dir, path: path} = task ->
             send(parent, {:delete_started, task.type, path, self()})

             receive do
               ^release_ref -> {:ok, %{files: 0, dirs: 1, bytes: 7}}
             after
               5_000 -> {:error, :test_timeout}
             end

           %{type: :file, path: path} = task ->
             send(parent, {:delete_started, task.type, path, self()})
             {:ok, %{files: 1, dirs: 0, bytes: 5}}
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: first_dir, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: blocked_dir, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: file, bytes: 5}})

    send(pid, :drain)

    assert_receive {:delete_started, :dir, ^first_dir, worker_pid}, 1_000
    refute_receive {:delete_started, :dir, ^blocked_dir, _pid}, 100
    assert_receive {:delete_started, :file, ^file, _pid}, 1_000

    assert wait_until(fn ->
             %{deletedFiles: deleted_files, pending: pending, activeDirDeletes: active_dirs} =
               GenServer.call(pid, :stats, 5_000)

             deleted_files == 1 and pending == 2 and active_dirs == 1
           end)

    send(worker_pid, release_ref)

    assert wait_until(fn ->
             %{deletedDirs: deleted_dirs, pending: pending} = GenServer.call(pid, :stats, 5_000)
             deleted_dirs == 1 and pending == 1
           end)
  end

  test "allows concurrent directory deletes on the same volume up to directory cap" do
    parent = self()
    release_ref = make_ref()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_same_volume_dirs_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [{"volume-a", true}])

    first = Path.join([root, "volume-a", "segments", "cam-a", "2026", "06", "04", "10"])
    second = Path.join([root, "volume-a", "segments", "cam-b", "2026", "06", "04", "10"])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 4,
         max_active_dirs: 2,
         max_active_dirs_per_volume: 2,
         max_dirs_per_drain: 4,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.path, self()})

           receive do
             ^release_ref -> {:ok, %{files: 0, dirs: 1, bytes: 7}}
           after
             5_000 -> {:error, :test_timeout}
           end
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: first, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: second, bytes: 7}})

    send(pid, :drain)

    assert_receive {:delete_started, ^first, first_worker}, 1_000
    assert_receive {:delete_started, ^second, second_worker}, 1_000
    refute first_worker == second_worker

    assert %{
             pending: 2,
             activeDeletes: 2,
             activeDeleteTasks: 2,
             activeDirDeletes: 2
           } = GenServer.call(pid, :stats, 5_000)

    send(first_worker, release_ref)
    send(second_worker, release_ref)

    assert wait_until(fn ->
             %{pending: pending, activeDeletes: active_deletes, deletedDirs: deleted_dirs} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and active_deletes == 0 and deleted_dirs == 2
           end)
  end

  test "caps active directory deletes per volume while keeping other volumes dispatchable" do
    parent = self()
    release_ref = make_ref()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_dir_volume_cap_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [
      {"volume-a", true},
      {"volume-b", true}
    ])

    a_first = Path.join([root, "volume-a", "segments", "cam-a", "2026", "06", "04", "10"])
    a_second = Path.join([root, "volume-a", "segments", "cam-b", "2026", "06", "04", "10"])
    b_first = Path.join([root, "volume-b", "segments", "cam-c", "2026", "06", "04", "10"])

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 4,
         max_active_dirs: 4,
         max_active_dirs_per_volume: 1,
         max_dirs_per_drain: 4,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.path, self()})

           receive do
             ^release_ref -> {:ok, %{files: 0, dirs: 1, bytes: 7}}
           after
             5_000 -> {:error, :test_timeout}
           end
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: a_first, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: a_second, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: b_first, bytes: 7}})

    send(pid, :drain)

    assert_receive {:delete_started, ^a_first, first_worker}, 1_000
    assert_receive {:delete_started, ^b_first, second_worker}, 1_000
    refute_receive {:delete_started, ^a_second, _pid}, 100

    assert %{
             pending: 3,
             pendingFileDeletes: 0,
             pendingDirDeletes: 3,
             queuedDeletes: 1,
             queuedFileDeletes: 0,
             queuedDirDeletes: 1,
             activeDeletes: 2,
             activeFileDeletes: 0,
             activeDirDeletes: 2,
             maxActiveDirDeletes: 4,
             maxActiveDirDeletesPerVolume: 1
           } = GenServer.call(pid, :stats, 5_000)

    send(second_worker, release_ref)

    assert wait_until(fn ->
             %{pending: pending, activeDeletes: active_deletes, deletedDirs: deleted_dirs} =
               GenServer.call(pid, :stats, 5_000)

             pending == 2 and active_deletes == 1 and deleted_dirs == 1
           end)

    refute_receive {:delete_started, ^a_second, _pid}, 100

    send(first_worker, release_ref)
    assert_receive {:delete_started, ^a_second, last_worker}, 1_000
    send(last_worker, release_ref)

    assert wait_until(fn ->
             %{pending: pending, activeDeletes: active_deletes, deletedDirs: deleted_dirs} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and active_deletes == 0 and deleted_dirs == 3
           end)
  end

  test "default worker removes file batches without per-file missing checks" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_rm_batch_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [{"volume-a", true}])
    volume_a = Path.join(root, "volume-a")
    File.mkdir_p!(volume_a)

    first = Path.join(volume_a, "first.fmp4")
    second = Path.join(volume_a, "second.fmp4")
    missing = Path.join(volume_a, "already-gone.fmp4")

    File.write!(first, "segment")
    File.write!(second, "segment")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         max_tasks_per_worker: 3}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: first, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: second, bytes: 6}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: missing, bytes: 5}})

    send(pid, :drain)

    assert wait_until(fn ->
             %{
               pending: pending,
               deletedFiles: deleted_files,
               missingFiles: missing_files,
               deletedBytes: deleted_bytes
             } = GenServer.call(pid, :stats, 5_000)

             pending == 0 and deleted_files == 3 and missing_files == 0 and deleted_bytes == 18
           end)

    refute File.exists?(first)
    refute File.exists?(second)

    assert %{
             deletedBytes: 18,
             retentionLogicalDeletedBytes: 18,
             retentionLogicalDeleteTasks: 3
           } =
             DiskFlowMetrics.counters()
  end

  test "prioritizes directory deletes ahead of file batches" do
    parent = self()
    release_ref = make_ref()
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_dir_batch_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)

    put_storage_volumes(root, [{"volume-a", true}])

    volume_a = Path.join(root, "volume-a")
    file = Path.join(volume_a, "first.fmp4")
    dir = Path.join(volume_a, "hour")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_tasks_per_worker: 2,
         delete_fun: fn task ->
           send(parent, {:delete_started, task.type, task.path, self()})

           receive do
             ^release_ref ->
               case task.type do
                 :dir -> {:ok, %{files: 0, dirs: 1, bytes: 7}}
                 :file -> {:ok, %{files: 1, dirs: 0, bytes: 7}}
               end
           after
             5_000 -> {:error, :test_timeout}
           end
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: file, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: dir, bytes: :unknown}})

    send(pid, :drain)

    assert_receive {:delete_started, :dir, ^dir, worker_pid}, 1_000

    assert %{
             pending: 2,
             pendingFileDeletes: 1,
             pendingDirDeletes: 1,
             queuedDeletes: 1,
             queuedFileDeletes: 1,
             queuedDirDeletes: 0,
             activeDeletes: 1,
             activeDeleteTasks: 1,
             activeFileDeletes: 0,
             activeDirDeletes: 1
           } = GenServer.call(pid, :stats, 5_000)

    send(worker_pid, release_ref)
    assert_receive {:delete_started, :file, ^file, worker_pid}, 1_000
    send(worker_pid, release_ref)
  end

  test "flush drains all pending tasks without changing background batch limit" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sesame_delete_queue_#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf(root) end)

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_ops_per_drain: 2_000}
      )

    file = Path.join(root, "one.fmp4")
    File.mkdir_p!(root)
    File.write!(file, "segment")

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: file, bytes: 7}})
    assert :ok = GenServer.call(pid, :flush, 5_000)

    # A manual flush temporarily lifts the per-tick cap so operators can force a
    # full drain, but background retention must keep its configured batch size.
    assert %{maxOpsPerDrain: 2_000, pending: 0, deletedFiles: 1} =
             GenServer.call(pid, :stats, 5_000)

    refute File.exists?(file)
  end

  test "shortens the background drain timer while backlog is high" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sesame_delete_queue_fast_#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf(root) end)

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         fast_drain_pending: 2,
         fast_drain_interval_ms: 10,
         max_ops_per_drain: 1}
      )

    File.mkdir_p!(root)
    first = Path.join(root, "one.fmp4")
    second = Path.join(root, "two.fmp4")
    File.write!(first, "segment")
    File.write!(second, "segment")

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: first, bytes: 7}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: second, bytes: 7}})

    assert wait_until(fn ->
             %{pending: pending, deletedFiles: deleted_files} = GenServer.call(pid, :stats, 5_000)
             pending == 1 and deleted_files == 1
           end)
  end

  test "paces recursive directory deletes through bounded workers" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sesame_delete_queue_dirs_#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf(root) end)

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_ops_per_drain: 10,
         max_dirs_per_drain: 1,
         max_workers: 1,
         max_drain_ms: 0}
      )

    first = Path.join(root, "first")
    second = Path.join(root, "second")
    File.mkdir_p!(first)
    File.mkdir_p!(second)
    File.write!(Path.join(first, "one.fmp4"), "segment")
    File.write!(Path.join(second, "two.fmp4"), "segment")

    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: first, bytes: :unknown}})
    :ok = GenServer.cast(pid, {:enqueue, %{type: :dir, path: second, bytes: :unknown}})

    assert %{pending: 2} = GenServer.call(pid, :stats, 5_000)

    send(pid, :drain)

    assert wait_until(fn ->
             %{pending: pending, deletedDirs: deleted_dirs} = GenServer.call(pid, :stats, 5_000)
             pending == 1 and deleted_dirs == 1
           end)

    refute File.exists?(first)
    assert File.exists?(second)
  end

  test "stats stay responsive while a delete worker is busy" do
    parent = self()
    release_ref = make_ref()

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 60_000,
         max_workers: 1,
         delete_fun: fn _task ->
           send(parent, {:delete_started, self()})

           receive do
             ^release_ref -> {:ok, %{files: 1, dirs: 0, bytes: 7}}
           after
             5_000 -> {:error, :test_timeout}
           end
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: "/tmp/busy.fmp4", bytes: 7}})
    send(pid, :drain)

    assert_receive {:delete_started, worker_pid}, 1_000

    assert %{
             pending: 1,
             queuedDeletes: 0,
             activeDeletes: 1,
             maxWorkers: 1
           } = GenServer.call(pid, :stats, 100)

    send(worker_pid, release_ref)

    assert wait_until(fn ->
             %{pending: pending, activeDeletes: active_deletes, deletedFiles: deleted_files} =
               GenServer.call(pid, :stats, 5_000)

             pending == 0 and active_deletes == 0 and deleted_files == 1
           end)
  end

  test "public stats falls back to last cached snapshot on timeout" do
    name = Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}")

    pid =
      start_supervised!({DeleteQueue, name: name, drain_interval_ms: 60_000, max_workers: 1})

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: "/tmp/cached-stats.fmp4"}})

    assert %{pending: 1, stale: false} = DeleteQueue.stats_for(name, 5_000)

    :sys.suspend(pid)

    try do
      assert %{
               pending: 1,
               pendingFileDeletes: 1,
               pendingDirDeletes: 0,
               queuedDeletes: 1,
               queuedFileDeletes: 1,
               queuedDirDeletes: 0,
               activeFileDeletes: 0,
               activeDirDeletes: 0,
               stale: true,
               running: true,
               error: :timeout
             } = DeleteQueue.stats_for(name, 1)
    after
      :sys.resume(pid)
    end
  end

  test "light stats reads cached snapshot without calling queue process" do
    name = Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}")

    pid =
      start_supervised!({DeleteQueue, name: name, drain_interval_ms: 60_000, max_workers: 1})

    assert %{pending: 0, pathDeleteBlockState: %{sampled: false}} = DeleteQueue.light_stats(name)

    assert :ok =
             GenServer.call(
               pid,
               {:enqueue_many, [%{type: :file, path: "/tmp/light-stats.fmp4"}], []},
               5_000
             )

    assert %{pending: 1, queuedFileDeletes: 1, stale: false} = DeleteQueue.light_stats(name)

    :sys.suspend(pid)

    try do
      assert %{pending: 1, queuedFileDeletes: 1, stale: false} = DeleteQueue.light_stats(name)
    after
      :sys.resume(pid)
    end
  end

  test "failed deletes are retried later instead of spinning immediately" do
    parent = self()

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}"),
         drain_interval_ms: 1_000,
         fast_drain_interval_ms: 1_000,
         max_workers: 1,
         delete_fun: fn _task ->
           send(parent, :delete_attempted)
           {:error, :eacces}
         end}
      )

    :ok = GenServer.cast(pid, {:enqueue, %{type: :file, path: "/tmp/fail.fmp4", bytes: 7}})
    send(pid, :drain)

    assert_receive :delete_attempted, 1_000

    assert wait_until(fn ->
             %{pending: pending, activeDeletes: active_deletes, failures: failures} =
               GenServer.call(pid, :stats, 5_000)

             pending == 1 and active_deletes == 0 and failures == 1
           end)

    Process.sleep(50)
    refute_received :delete_attempted

    assert %{pending: 1, activeDeletes: 0, failures: 1} = GenServer.call(pid, :stats, 5_000)
  end

  test "restores pending delete tasks from journal after restart" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_journal_replay_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    volume_root = Path.join(root, "volume-a")
    file = Path.join(volume_root, "segments/cam-a/2026/06/08/04/segment.fmp4")
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, "segment")

    name = Module.concat(DeleteQueue, "JournalReplay#{unique_id()}")
    task = %{type: :file, path: file, bytes: 7, volume_id: "volume-a", camera: "cam-a"}

    {:ok, pid} = DeleteQueue.start_link(name: name, drain_interval_ms: 60_000)

    assert :ok = GenServer.call(pid, {:enqueue_many, [task]}, 5_000)

    assert %{pending: 1, deletePendingJournal: %{recoveredTasks: 0}} =
             GenServer.call(pid, :stats, 5_000)

    assert %{recoveredTasks: 1} =
             DeletePendingJournal.replay_volume_roots([{"volume-a", volume_root}])

    :ok = GenServer.stop(pid)
    PathDeleteBlockState.clear()

    {:ok, replayed_pid} = DeleteQueue.start_link(name: name, drain_interval_ms: 60_000)

    assert %{
             pending: 1,
             pathDeleteBlockState: %{deleteQueued: 1},
             deletePendingJournal: %{recoveredTasks: 1, restoredQueueTasks: 1}
           } = GenServer.call(replayed_pid, :stats, 5_000)

    assert :ok = GenServer.call(replayed_pid, :flush, 5_000)
    refute File.exists?(file)

    :ok = GenServer.stop(replayed_pid)
    PathDeleteBlockState.clear()

    {:ok, final_pid} =
      DeleteQueue.start_link(
        name: name,
        drain_interval_ms: 60_000
      )

    assert %{
             pending: 0,
             pathDeleteBlockState: %{deleted: 1},
             deletePendingJournal: %{
               recoveredTasks: 0,
               recoveredCompletedTasks: 1,
               restoredQueueTasks: 0,
               restoredCompletedTasks: 1
             }
           } =
             GenServer.call(final_pid, :stats, 5_000)

    :ok = GenServer.stop(final_pid)
  end

  test "enqueue_many batches pending journal append per volume" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_journal_batch_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    volume_root = Path.join(root, "volume-a")
    source = "delete_queue_batch_journal_#{unique_id()}"

    tasks =
      for segment <- 1..2 do
        file = Path.join(volume_root, "segments/cam-a/2026/06/08/04/segment-#{segment}.fmp4")
        File.mkdir_p!(Path.dirname(file))
        File.write!(file, "segment")

        %{
          type: :file,
          path: file,
          bytes: 7,
          volume_id: "volume-a",
          camera: "cam-a"
        }
      end

    name = Module.concat(DeleteQueue, "JournalBatch#{unique_id()}")
    {:ok, pid} = DeleteQueue.start_link(name: name, drain_interval_ms: 60_000)

    assert :ok = GenServer.call(pid, {:enqueue_many, tasks, [source: source]}, 5_000)

    assert %{
             pending: 2,
             pathDeleteBlockState: %{deleteQueued: 2}
           } = GenServer.call(pid, :stats, 5_000)

    assert %{recoveredTasks: 2} =
             DeletePendingJournal.replay_volume_roots([{"volume-a", volume_root}],
               compact?: false
             )

    assert %{calls: 1} =
             raw_file_io_source_row(:append, :other, source)

    assert %{calls: 1} =
             raw_file_io_source_row(:mkdir_p, :other, source)

    :ok = GenServer.stop(pid)
  end

  test "batched directory drain writes completed journal state once per volume" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_journal_done_batch_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    volume_root = Path.join(root, "volume-a")
    pending_source = "delete_queue_done_batch_pending_#{unique_id()}"

    tasks =
      for hour <- ["04", "05", "06"] do
        hour_dir = Path.join(volume_root, "segments/cam-a/2026/06/08/#{hour}")
        File.mkdir_p!(hour_dir)
        File.write!(Path.join(hour_dir, "#{hour}.fmp4"), "segment")

        %{type: :dir, path: hour_dir, bytes: :unknown}
      end

    name = Module.concat(DeleteQueue, "JournalDoneBatch#{unique_id()}")

    {:ok, pid} =
      DeleteQueue.start_link(
        name: name,
        drain_interval_ms: 60_000,
        max_workers: 1,
        max_tasks_per_worker: 3,
        max_dirs_per_worker: 3,
        max_active_tasks: 3,
        max_active_dirs: 3,
        max_active_dirs_per_volume: 0
      )

    assert :ok = GenServer.call(pid, {:enqueue_many, tasks, [source: pending_source]}, 5_000)
    RawFileIO.reset_stats()

    send(pid, :drain)

    assert wait_until(fn ->
             %{pending: pending, deletedDirs: deleted_dirs} = GenServer.call(pid, :stats, 5_000)
             pending == 0 and deleted_dirs == 3
           end)

    assert %{calls: 2} =
             raw_file_io_source_row(:append, :other, :retention_delete_pending_journal)

    :ok = GenServer.stop(pid)
  end

  test "indexed enqueue_many bypasses PathDeleteBlockState overlay and pending journal" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_indexed_actual_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    volume_root = Path.join(root, "volume-a")
    hour_dir = Path.join(volume_root, "segments/cam-a/2026/06/08/04")
    File.mkdir_p!(hour_dir)

    task = %{
      type: :dir,
      path: hour_dir,
      bytes: :unknown,
      metric: :hour_dir,
      volume_id: "volume-a",
      camera: "cam-a",
      hour_key: "2026/06/08/04"
    }

    name = Module.concat(DeleteQueue, "IndexedActual#{unique_id()}")
    {:ok, pid} = DeleteQueue.start_link(name: name, drain_interval_ms: 60_000)

    assert :ok = GenServer.call(pid, {:enqueue_many, [task]}, 5_000)

    assert %{
             pending: 1,
             pathDeleteBlockState: %{entries: 0, deleteQueued: 0}
           } = GenServer.call(pid, :stats, 5_000)

    assert %{recoveredTasks: 0, recoveredCompletedTasks: 0} =
             DeletePendingJournal.replay_volume_roots([{"volume-a", volume_root}],
               compact?: false
             )

    send(pid, :drain)

    assert wait_until(fn ->
             %{
               pending: pending,
               deletedDirs: deleted_dirs,
               completedCacheSize: completed_cache_size
             } = GenServer.call(pid, :stats, 5_000)

             pending == 0 and deleted_dirs == 1 and completed_cache_size == 0
           end)

    assert %{recoveredTasks: 0, recoveredCompletedTasks: 0} =
             DeletePendingJournal.replay_volume_roots([{"volume-a", volume_root}],
               compact?: false
             )

    :ok = GenServer.stop(pid)
  end

  test "indexed enqueue_many reports fast actual batch mark without journal work" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_indexed_report_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"other-volume", true}])

    volume_root = Path.join(root, "volume-a")

    tasks =
      for segment <- 1..2 do
        file = Path.join(volume_root, "segments/cam-a/2026/06/08/04/segment-#{segment}.fmp4")

        %{
          type: :file,
          path: file,
          bytes: 7,
          volume_id: "volume-a",
          camera: "cam-a",
          hour_key: "2026/06/08/04",
          segment_id: Path.basename(file),
          actual_index_delete_task_id: "indexed-report-#{segment}"
        }
      end

    name = Module.concat(DeleteQueue, "IndexedReport#{unique_id()}")
    {:ok, pid} = DeleteQueue.start_link(name: name, drain_interval_ms: 60_000)

    assert {:ok,
            %{
              accepted: 2,
              acceptedFiles: 2,
              actualMarkDeleteQueuedCount: 2,
              pendingJournalFlushCount: 0
            }} = GenServer.call(pid, {:enqueue_many, tasks, [report?: true]}, 5_000)

    assert %{
             pending: 2,
             pathDeleteBlockState: %{entries: 0, deleteQueued: 0},
             volumeQueues: [%{volumeKey: "volume:volume-a", queuedFiles: 2}]
           } = GenServer.call(pid, :stats, 5_000)

    assert %{recoveredTasks: 0, recoveredCompletedTasks: 0} =
             DeletePendingJournal.replay_volume_roots([{"volume-a", volume_root}],
               compact?: false
             )

    :ok = GenServer.stop(pid)
  end

  test "PIDX preview enqueue_many marks delete pending without path block or journal" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_pidx_actual_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    volume = %Config.Storage.Volume{id: "volume-a", root: Path.join(root, "volume-a")}
    camera = "cam-pidx-preview"
    hour_key = "2026/06/08/04"
    unix_ms = 1_781_063_100_000
    preview_dir = Path.join([volume.root, "segments", camera | String.split(hour_key, "/")])
    preview_dir = Path.join(preview_dir, ".previews")
    preview_path = Path.join(preview_dir, "#{unix_ms}_preview.jpg")

    File.mkdir_p!(preview_dir)
    File.write!(preview_path, "preview")

    assert :ok =
             PreviewActualIndex.preview_generated(
               volume.id,
               volume.root,
               HourIndex.writer_id_for_volume(volume),
               camera,
               hour_key,
               preview_path,
               unix_ms,
               :jpg,
               "",
               ""
             )

    assert [task] = PreviewActualIndex.retention_plan(volume, camera, unix_ms + 1, 10)

    name = Module.concat(DeleteQueue, "PidxActual#{unique_id()}")
    {:ok, pid} = DeleteQueue.start_link(name: name, drain_interval_ms: 60_000)

    assert {:ok,
            %{
              accepted: 1,
              acceptedFiles: 1,
              actualMarkDeleteQueuedCount: 1,
              pendingJournalFlushCount: 0
            }} = GenServer.call(pid, {:enqueue_many, [task], [report?: true]}, 5_000)

    assert [] = PreviewActualIndex.retention_plan(volume, camera, unix_ms + 1, 10)

    assert %{
             pending: 1,
             queuedFileDeletes: 1,
             pathDeleteBlockState: %{entries: 0, deleteQueued: 0}
           } = GenServer.call(pid, :stats, 5_000)

    assert %{recoveredTasks: 0, recoveredCompletedTasks: 0} =
             DeletePendingJournal.replay_volume_roots([{"volume-a", volume.root}],
               compact?: false
             )

    send(pid, :drain)

    assert wait_until(fn ->
             %{pending: pending, deletedFiles: deleted_files} = GenServer.call(pid, :stats, 5_000)
             pending == 0 and deleted_files == 1
           end)

    refute File.exists?(preview_path)

    assert {:ok, []} =
             PreviewActualIndex.hour_previews(
               volume,
               camera,
               hour_key,
               preview_dir,
               writer_id: HourIndex.writer_id_for_volume(volume)
             )

    :ok = GenServer.stop(pid)
  end

  test "live buffer deletes bypass PathDeleteBlockState overlay and pending journal" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_live_buffer_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    volume_root = Path.join(root, "volume-a")
    file = Path.join(volume_root, "live-buffer/cam-a/segment.fmp4")
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, "segment")

    task = %{
      type: :file,
      path: file,
      bytes: 7,
      source: :live_buffer,
      metric: :live_buffer
    }

    :ok = PathDeleteBlockState.mark_delete_queued(task)

    name = Module.concat(DeleteQueue, "LiveBufferJournal#{unique_id()}")
    {:ok, pid} = DeleteQueue.start_link(name: name, drain_interval_ms: 60_000)

    assert :ok = GenServer.call(pid, {:enqueue_many, [task]}, 5_000)

    assert %{pending: 1, pathDeleteBlockSkips: 0} = GenServer.call(pid, :stats, 5_000)

    assert %{recoveredTasks: 0, recoveredCompletedTasks: 0} =
             DeletePendingJournal.replay_volume_roots([{"volume-a", volume_root}],
               compact?: false
             )

    send(pid, :drain)

    assert wait_until(fn ->
             %{pending: pending, deletedFiles: deleted_files} = GenServer.call(pid, :stats, 5_000)
             pending == 0 and deleted_files == 1
           end)

    refute File.exists?(file)

    assert %{recoveredTasks: 0, recoveredCompletedTasks: 0} =
             DeletePendingJournal.replay_volume_roots([{"volume-a", volume_root}],
               compact?: false
             )

    :ok = GenServer.stop(pid)
  end

  test "does not restore completed actual index feedback from journal after restart" do
    root = Path.join(System.tmp_dir!(), "sesame_delete_queue_journal_done_dir_#{unique_id()}")
    on_exit(fn -> File.rm_rf(root) end)
    put_storage_volumes(root, [{"volume-a", true}])

    volume_root = Path.join(root, "volume-a")
    hour_dir = Path.join(volume_root, "segments/cam-a/2026/06/08/04")

    task = %{
      type: :dir,
      path: hour_dir,
      bytes: :unknown,
      metric: :hour_dir,
      volume_id: "volume-a",
      camera: "cam-a",
      hour_key: "2026/06/08/04"
    }

    assert :ok = DeletePendingJournal.put_done(task, [{"volume-a", volume_root}])
    PathDeleteBlockState.clear()

    name = Module.concat(DeleteQueue, "JournalDoneDir#{unique_id()}")

    {:ok, pid} =
      DeleteQueue.start_link(
        name: name,
        drain_interval_ms: 60_000
      )

    assert %{
             pending: 0,
             pathDeleteBlockState: %{entries: 0, deleted: 0},
             deletePendingJournal: %{
               recoveredCompletedTasks: 1,
               restoredCompletedTasks: 1
             }
           } = GenServer.call(pid, :stats, 5_000)

    :ok = GenServer.stop(pid)
  end

  test "reads background drain limits from runtime environment" do
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_DRAIN_INTERVAL_MS", "750")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_OPS_PER_DRAIN", "123")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DIRS_PER_DRAIN", "12")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DRAIN_MS", "0")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_WORKERS", "3")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_TASKS_PER_WORKER", "44")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DIRS_PER_WORKER", "5")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_TASKS", "88")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_DIRS", "2")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_DIRS_PER_VOLUME", "3")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_FAST_DRAIN_PENDING", "456")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_FAST_DRAIN_INTERVAL_MS", "250")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_COMPLETED_CACHE_TTL_MS", "1")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_COMPLETED_CACHE_MAX", "9")

    pid =
      start_supervised!(
        {DeleteQueue,
         name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}")}
      )

    assert %{
             drainIntervalMs: 750,
             maxOpsPerDrain: 123,
             maxDirsPerDrain: 12,
             maxDrainMs: 0,
             maxWorkers: 3,
             maxTasksPerWorker: 44,
             maxDirsPerWorker: 5,
             maxActiveDeleteTasks: 88,
             effectiveMaxOpsPerDrain: 88,
             maxActiveDirDeletes: 2,
             maxActiveDirDeletesPerVolume: 3,
             effectiveMaxDirsPerDrain: 2,
             fastDrainPending: 456,
             fastDrainIntervalMs: 250,
             completedCacheTtlMs: 1,
             completedCacheMax: 9,
             pending: 0
           } = GenServer.call(pid, :stats, 5_000)
  end

  defp put_storage_volumes(root, volume_specs) do
    volumes =
      Enum.map(volume_specs, fn {id, enabled} ->
        %Config.Storage.Volume{
          id: id,
          root: Path.join(root, id),
          enabled: enabled,
          writable: enabled,
          role: "primary"
        }
      end)

    storage = %Config.Storage{
      mode: "multi_volume",
      volumes: volumes,
      write_policy: %Config.Storage.WritePolicy{
        type: "weighted_round_robin",
        scope: "global",
        volume_id: List.first(volumes).id
      }
    }

    :sys.replace_state(Store, fn config -> %{config | storage: storage} end)
  end

  defp unique_id do
    System.unique_integer([:positive, :monotonic])
  end

  defp raw_file_io_source_row(operation, path_class, source) do
    RawFileIO.stats().sourceBreakdown
    |> Enum.find(fn row ->
      row.operation == Atom.to_string(operation) and
        row.pathClass == Atom.to_string(path_class) and
        row.source == to_string(source)
    end)
  end

  defp wait_until(fun, attempts \\ 50)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(20)
      wait_until(fun, attempts - 1)
    end
  end
end
