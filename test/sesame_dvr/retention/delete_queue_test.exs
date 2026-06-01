defmodule SesameDvr.Retention.DeleteQueueTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Retention.DeleteQueue

  setup do
    env_keys = [
      "SESAME_DVR_RETENTION_DELETE_QUEUE_DRAIN_INTERVAL_MS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_OPS_PER_DRAIN",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DIRS_PER_DRAIN",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DRAIN_MS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_WORKERS",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_FAST_DRAIN_PENDING",
      "SESAME_DVR_RETENTION_DELETE_QUEUE_FAST_DRAIN_INTERVAL_MS"
    ]

    old_env = Map.new(env_keys, &{&1, System.get_env(&1)})

    on_exit(fn ->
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
             maxWorkers: 2
           } = GenServer.call(pid, :stats, 5_000)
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

  test "reads background drain limits from runtime environment" do
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_DRAIN_INTERVAL_MS", "750")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_OPS_PER_DRAIN", "123")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DIRS_PER_DRAIN", "12")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DRAIN_MS", "0")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_WORKERS", "3")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_FAST_DRAIN_PENDING", "456")
    System.put_env("SESAME_DVR_RETENTION_DELETE_QUEUE_FAST_DRAIN_INTERVAL_MS", "250")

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
             fastDrainPending: 456,
             fastDrainIntervalMs: 250,
             pending: 0
           } = GenServer.call(pid, :stats, 5_000)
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
