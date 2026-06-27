defmodule SesameDvr.Retention.DeletePendingJournalTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Retention.DeletePendingJournal

  setup do
    root = Path.join(System.tmp_dir!(), "sesame_delete_pending_journal_#{unique_id()}")
    File.rm_rf!(root)
    File.mkdir_p!(root)

    on_exit(fn -> File.rm_rf(root) end)

    %{root: root, volume_roots: [{"volume-a", root}]}
  end

  test "replays pending tasks and removes them after done", %{
    root: root,
    volume_roots: volume_roots
  } do
    path = Path.join(root, "segments/cam-a/2026/06/08/01/segment.fmp4")
    task = %{type: :file, path: path, bytes: 12, volume_id: "volume-a", camera: "cam-a"}

    assert :ok = DeletePendingJournal.put_pending(task, {:volume, "volume-a"}, volume_roots)

    assert %{
             records: 1,
             recoveredTasks: 1,
             compacted: 1,
             tasks: [%{type: :file, path: ^path, bytes: 12, volume_id: "volume-a"}]
           } = DeletePendingJournal.replay_volume_roots(volume_roots)

    assert :ok = DeletePendingJournal.put_done(task, volume_roots)

    assert %{
             recoveredTasks: 0,
             recoveredCompletedTasks: 1,
             tasks: [],
             completedTasks: [%{path: ^path}]
           } =
             DeletePendingJournal.replay_volume_roots(volume_roots)
  end

  test "routes done records by transient io volume key without persisting it", %{
    volume_roots: volume_roots
  } do
    path = "/outside-volume-root/cam-a/2026/06/08/01/segment.fmp4"
    task = %{type: :file, path: path, bytes: 12, io_volume_key: {:volume, "volume-a"}}

    assert :ok = DeletePendingJournal.put_done(task, volume_roots)

    assert %{
             recoveredCompletedTasks: 1,
             completedTasks: [%{path: ^path} = completed]
           } = DeletePendingJournal.replay_volume_roots(volume_roots)

    refute Map.has_key?(completed, :io_volume_key)
  end

  test "failed delete records do not replay retry-blocking pending work", %{
    root: root,
    volume_roots: volume_roots
  } do
    path = Path.join(root, "segments/cam-a/2026/06/08/02/segment.fmp4")
    task = %{type: :file, path: path, bytes: 12, volume_id: "volume-a"}

    assert :ok = DeletePendingJournal.put_pending(task, {:volume, "volume-a"}, volume_roots)
    assert :ok = DeletePendingJournal.put_failed(task, :enoent, volume_roots)

    assert %{recoveredTasks: 0, recoveredCompletedTasks: 0, tasks: [], completedTasks: []} =
             DeletePendingJournal.replay_volume_roots(volume_roots)
  end

  test "completed delete records expire from replay after their ttl", %{
    root: root,
    volume_roots: volume_roots
  } do
    path = Path.join(root, "segments/cam-a/2026/06/08/03/segment.fmp4")
    task = %{type: :file, path: path, bytes: 12, volume_id: "volume-a"}

    assert :ok = DeletePendingJournal.put_done(task, volume_roots, now_unix_ms: 1_000)

    assert %{recoveredCompletedTasks: 1, completedTasks: [%{path: ^path}]} =
             DeletePendingJournal.replay_volume_roots(volume_roots,
               now_unix_ms: 1_005,
               completed_ttl_ms: 10
             )

    assert %{recoveredCompletedTasks: 0, completedTasks: []} =
             DeletePendingJournal.replay_volume_roots(volume_roots,
               now_unix_ms: 1_011,
               completed_ttl_ms: 10
             )
  end

  test "covered child files are compacted out when a pending dir delete exists", %{
    root: root,
    volume_roots: volume_roots
  } do
    dir = Path.join(root, "segments/cam-a/2026/06/08/03")
    file = Path.join(dir, "segment.fmp4")

    file_task = %{type: :file, path: file, bytes: 12, volume_id: "volume-a"}
    dir_task = %{type: :dir, path: dir, bytes: :unknown, volume_id: "volume-a"}

    assert :ok = DeletePendingJournal.put_pending(file_task, {:volume, "volume-a"}, volume_roots)
    assert :ok = DeletePendingJournal.put_pending(dir_task, {:volume, "volume-a"}, volume_roots)

    assert %{recoveredTasks: 1, tasks: [%{type: :dir, path: ^dir}]} =
             DeletePendingJournal.replay_volume_roots(volume_roots)
  end

  defp unique_id do
    System.unique_integer([:positive, :monotonic])
  end
end
