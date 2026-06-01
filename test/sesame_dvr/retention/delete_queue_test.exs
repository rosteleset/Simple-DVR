defmodule SesameDvr.Retention.DeleteQueueTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Retention.DeleteQueue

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
end
