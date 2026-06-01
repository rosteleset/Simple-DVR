defmodule SesameDvr.Retention.DeleteQueueTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Retention.DeleteQueue

  test "defaults drain retention backlogs before they grow large" do
    pid =
      start_supervised!(
        {DeleteQueue, name: Module.concat(DeleteQueue, "Test#{System.unique_integer([:positive])}")}
      )

    assert %{
             drainIntervalMs: 15_000,
             fastDrainPending: 5_000,
             fastDrainIntervalMs: 1_000,
             maxDrainMs: 5_000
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
