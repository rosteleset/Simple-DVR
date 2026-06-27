defmodule SesameDvr.Retention.PathDeleteBlockStateTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Retention.PathDeleteBlockState

  setup do
    PathDeleteBlockState.clear()
    on_exit(&PathDeleteBlockState.clear/0)
    :ok
  end

  test "queued directory blocks child file planner work" do
    dir = Path.join(System.tmp_dir!(), "path-delete-block-state-dir")
    file = Path.join(dir, "segment.fmp4")

    :ok = PathDeleteBlockState.mark_delete_queued(%{type: :dir, path: dir})

    assert PathDeleteBlockState.delete_blocked?(%{type: :dir, path: dir})
    assert PathDeleteBlockState.delete_blocked?(%{type: :file, path: file})
    assert PathDeleteBlockState.blocking_status(%{type: :file, path: file}) == :delete_queued

    assert %{entries: 1, deleteQueued: 1, deleteActive: 0, deleted: 0, deleteFailed: 0} =
             PathDeleteBlockState.stats()
  end

  test "failed delete does not block a retry" do
    path = Path.join(System.tmp_dir!(), "path-delete-block-state-failed.fmp4")
    task = %{type: :file, path: path}

    :ok = PathDeleteBlockState.mark_delete_active(task)
    assert PathDeleteBlockState.delete_blocked?(task)

    :ok = PathDeleteBlockState.mark_delete_failed(task, :eacces)

    refute PathDeleteBlockState.delete_blocked?(task)
    assert PathDeleteBlockState.blocking_status(task) == nil
    assert %{entries: 1, deleteFailed: 1} = PathDeleteBlockState.stats()
  end

  test "stats aggregate path hour camera and file counters" do
    hour_path = Path.join(System.tmp_dir!(), "path-delete-block-state-hour/2026/06/26/10")
    file = Path.join(hour_path, "segment.fmp4")

    task = %{
      type: :file,
      path: file,
      volume_id: "archive-a",
      camera: "cam-1",
      hour_key: "2026/06/26/10",
      hour_path: hour_path
    }

    :ok = PathDeleteBlockState.mark_delete_queued(task)

    assert %{
             entries: 1,
             hourEntries: 1,
             cameraEntries: 1,
             deleteQueued: 1,
             deleteQueuedFiles: 1
           } = PathDeleteBlockState.stats()
  end

  test "expired entries are pruned during reads" do
    path = Path.join(System.tmp_dir!(), "path-delete-block-state-expired.fmp4")
    task = %{type: :file, path: path}

    :ok = PathDeleteBlockState.mark_delete_done(task, now_ms: 1_000, deleted_ttl_ms: 10)

    assert PathDeleteBlockState.delete_blocked?(task, now_ms: 1_005)
    refute PathDeleteBlockState.delete_blocked?(task, now_ms: 1_011)
    assert %{entries: 0} = PathDeleteBlockState.stats(now_ms: 1_011)
  end
end
