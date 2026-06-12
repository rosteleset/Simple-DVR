defmodule SesameDvr.Retention.TmpCleanupTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Retention.TmpCleanup

  @old_time {{2020, 1, 1}, {0, 0, 0}}

  test "enqueue_export_tmp_deletes queues only old MP4 exports through delete queue" do
    root = tmp_root()
    tmp = Path.join(root, "tmp")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf(root) end)

    old_archive = Path.join(tmp, "archive_cam_1.mp4")
    old_timelapse = Path.join(tmp, "timelapse_cam_2.mp4")
    fresh_archive = Path.join(tmp, "archive_cam_fresh.mp4")
    unrelated = Path.join(tmp, "archive_cam_3.txt")

    File.write!(old_archive, "archive")
    File.write!(old_timelapse, "timelapse")
    File.write!(fresh_archive, "fresh")
    File.write!(unrelated, "ignore")
    File.touch!(old_archive, @old_time)
    File.touch!(old_timelapse, @old_time)

    parent = self()

    report =
      TmpCleanup.enqueue_export_tmp_deletes(%Config{dvr_root: root},
        min_age_ms: 60_000,
        delete_queue_fun: fn tasks ->
          send(parent, {:delete_tasks, tasks})
          :ok
        end
      )

    assert_receive {:delete_tasks, tasks}
    assert Enum.map(tasks, & &1.path) == [old_archive, old_timelapse]
    assert Enum.all?(tasks, &(&1.type == :file))
    assert Enum.all?(tasks, &(&1.metric == :export_tmp))

    assert report.exportQueuedFiles == 2
    assert report.exportQueuedBytes == byte_size("archive") + byte_size("timelapse")
    assert report.exportSkippedFresh == 1
    assert report.exportErrors == 0
  end

  test "cleanup_startup_tmp removes old startup artifacts but keeps fresh and unrelated entries" do
    root = tmp_root()
    tmp = Path.join(root, "tmp")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf(root) end)

    old_dir = Path.join(tmp, "sesame-dvr-artifact-old")
    old_file = Path.join(tmp, "post-update-old.json")
    fresh_dir = Path.join(tmp, "sesame-dvr-release-test-fresh")
    unrelated = Path.join(tmp, "keep-me.json")

    File.mkdir_p!(old_dir)
    File.write!(Path.join(old_dir, "payload"), "old")
    File.write!(old_file, "old-json")
    File.mkdir_p!(fresh_dir)
    File.write!(unrelated, "keep")

    File.touch!(Path.join(old_dir, "payload"), @old_time)
    File.touch!(old_dir, @old_time)
    File.touch!(old_file, @old_time)

    report = TmpCleanup.cleanup_startup_tmp(%Config{dvr_root: root}, min_age_ms: 60_000)

    refute File.exists?(old_dir)
    refute File.exists?(old_file)
    assert File.exists?(fresh_dir)
    assert File.exists?(unrelated)

    assert report.startupDeleted == 2
    assert report.startupSkippedFresh == 1
    assert report.startupErrors == 0
  end

  defp tmp_root do
    Path.join(System.tmp_dir!(), "sesame_tmp_cleanup_#{System.unique_integer([:positive])}")
  end
end
