defmodule SesameDvr.Retention.ActualDeleteStateTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Retention.ActualDeleteState

  setup do
    ActualDeleteState.clear()
    on_exit(&ActualDeleteState.clear/0)
    :ok
  end

  test "queued directory blocks child file planner work" do
    dir = Path.join(System.tmp_dir!(), "actual-delete-state-dir")
    file = Path.join(dir, "segment.fmp4")

    :ok = ActualDeleteState.mark_delete_queued(%{type: :dir, path: dir})

    assert ActualDeleteState.delete_blocked?(%{type: :dir, path: dir})
    assert ActualDeleteState.delete_blocked?(%{type: :file, path: file})
    assert ActualDeleteState.blocking_status(%{type: :file, path: file}) == :delete_queued

    assert %{entries: 1, deleteQueued: 1, deleteActive: 0, deleted: 0, deleteFailed: 0} =
             ActualDeleteState.stats()
  end

  test "failed delete does not block a retry" do
    path = Path.join(System.tmp_dir!(), "actual-delete-state-failed.fmp4")
    task = %{type: :file, path: path}

    :ok = ActualDeleteState.mark_delete_active(task)
    assert ActualDeleteState.delete_blocked?(task)

    :ok = ActualDeleteState.mark_delete_failed(task, :eacces)

    refute ActualDeleteState.delete_blocked?(task)
    assert ActualDeleteState.blocking_status(task) == nil
    assert %{entries: 1, deleteFailed: 1} = ActualDeleteState.stats()
  end

  test "stats aggregate actual hour camera and dirty materialization counters" do
    hour_path = Path.join(System.tmp_dir!(), "actual-delete-state-hour/2026/06/26/10")
    file = Path.join(hour_path, "segment.fmp4")

    task = %{
      type: :file,
      path: file,
      volume_id: "archive-a",
      camera: "cam-1",
      hour_key: "2026/06/26/10",
      hour_path: hour_path
    }

    :ok = ActualDeleteState.mark_delete_done(task)

    assert %{
             entries: 1,
             actualHourEntries: 1,
             actualCameraEntries: 1,
             deleted: 1,
             deletedNotMaterializedSegments: 1,
             dirtyHidxHours: 1,
             dirtyCidxHours: 1
           } = ActualDeleteState.stats()
  end

  test "hidden ranges expose queued file and whole-hour deletes for status overlay" do
    hour_path =
      Path.join(System.tmp_dir!(), "actual-delete-state-ranges/segments/cam-1/2026/06/26/10")

    file = Path.join(hour_path, "1782468015000.fmp4")

    :ok =
      ActualDeleteState.mark_delete_queued(%{
        type: :file,
        path: file,
        volume_id: "archive-a",
        camera: "cam-1",
        hour_key: "2026/06/26/10",
        hour_path: hour_path
      })

    assert [%{from: 1_782_468_015, duration: 4}] =
             ActualDeleteState.hidden_ranges("archive-a", "cam-1", 4)

    :ok =
      ActualDeleteState.mark_delete_done(%{
        type: :dir,
        path: hour_path,
        volume_id: "archive-a",
        camera: "cam-1",
        hour_key: "2026/06/26/10",
        hour_path: hour_path
      })

    assert [
             %{from: 1_782_468_000, duration: 3_600},
             %{from: 1_782_468_015, duration: 4}
           ] = ActualDeleteState.hidden_ranges("archive-a", "cam-1", 4)
  end

  test "expired entries are pruned during reads" do
    path = Path.join(System.tmp_dir!(), "actual-delete-state-expired.fmp4")
    task = %{type: :file, path: path}

    :ok = ActualDeleteState.mark_delete_done(task, now_ms: 1_000, deleted_ttl_ms: 10)

    assert ActualDeleteState.delete_blocked?(task, now_ms: 1_005)
    refute ActualDeleteState.delete_blocked?(task, now_ms: 1_011)
    assert %{entries: 0} = ActualDeleteState.stats(now_ms: 1_011)
  end
end
