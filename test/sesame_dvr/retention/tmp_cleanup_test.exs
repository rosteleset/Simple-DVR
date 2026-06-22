defmodule SesameDvr.Retention.TmpCleanupTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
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

  test "enqueue_native_tmp_deletes queues old native tmp files from archive hours" do
    root = tmp_root()
    volume_root = Path.join(root, "hdd01")
    hour_dir = Path.join([volume_root, "segments", "cam-1", "2026", "06", "21", "05"])
    fresh_hour_dir = Path.join([volume_root, "segments", "cam-1", "2026", "06", "21", "06"])
    File.mkdir_p!(hour_dir)
    File.mkdir_p!(fresh_hour_dir)
    on_exit(fn -> File.rm_rf(root) end)

    old_tmp = Path.join(hour_dir, ".1782018409546.fmp4.native-14.tmp")
    fresh_tmp = Path.join(fresh_hour_dir, ".1782018414666.fmp4.native-15.tmp")
    unrelated = Path.join(hour_dir, ".1782018419786.fmp4.native-16.tmp.lock")

    File.write!(old_tmp, "old-native-tmp")
    File.write!(fresh_tmp, "fresh-native-tmp")
    File.write!(unrelated, "ignore")
    File.touch!(old_tmp, @old_time)
    File.touch!(unrelated, @old_time)

    parent = self()

    report =
      TmpCleanup.enqueue_native_tmp_deletes(storage_config(root, volume_root),
        min_age_ms: 60_000,
        delete_queue_fun: fn tasks ->
          send(parent, {:delete_tasks, tasks})
          :ok
        end
      )

    assert_receive {:delete_tasks, tasks}
    assert Enum.map(tasks, & &1.path) == [old_tmp]
    assert Enum.all?(tasks, &(&1.type == :file))
    assert Enum.all?(tasks, &(&1.metric == :native_tmp))

    assert report.nativeTmpQueuedFiles == 1
    assert report.nativeTmpQueuedBytes == byte_size("old-native-tmp")
    assert report.nativeTmpSkippedFresh == 1
    assert report.nativeTmpErrors == 0
  end

  test "enqueue_legacy_camera_index_shard_deletes requires matching cidx" do
    root = tmp_root()
    volume_root = Path.join(root, "hdd01")
    camera_root = Path.join([volume_root, "segments", "cam-1"])
    File.mkdir_p!(camera_root)
    on_exit(fn -> File.rm_rf(root) end)

    cidx = Path.join(camera_root, ".camera_index.hdd01-abc.cidx")
    old_legacy = Path.join(camera_root, ".camera_index.hdd01-abc-catalog-shard-21.term")
    fresh_legacy = Path.join(camera_root, ".camera_index.hdd01-abc-catalog-shard-22.term")

    missing_cidx_legacy =
      Path.join(camera_root, ".camera_index.hdd01-missing-catalog-shard-21.term")

    primary_legacy = Path.join(camera_root, ".camera_index.hdd01-abc.term")

    preview_legacy =
      Path.join(camera_root, ".preview_camera_index.hdd01-abc-catalog-shard-21.term")

    File.write!(cidx, "cidx")
    File.write!(old_legacy, "legacy")
    File.write!(fresh_legacy, "fresh")
    File.write!(missing_cidx_legacy, "missing")
    File.write!(primary_legacy, "primary")
    File.write!(preview_legacy, "preview")
    File.touch!(old_legacy, @old_time)
    File.touch!(missing_cidx_legacy, @old_time)
    File.touch!(primary_legacy, @old_time)
    File.touch!(preview_legacy, @old_time)

    parent = self()

    report =
      TmpCleanup.enqueue_legacy_camera_index_shard_deletes(storage_config(root, volume_root),
        min_age_ms: 60_000,
        delete_queue_fun: fn tasks ->
          send(parent, {:delete_tasks, tasks})
          :ok
        end
      )

    assert_receive {:delete_tasks, tasks}
    assert Enum.map(tasks, & &1.path) == [old_legacy]
    assert Enum.all?(tasks, &(&1.type == :file))
    assert Enum.all?(tasks, &(&1.metric == :legacy_camera_index))

    assert report.legacyCameraIndexQueuedFiles == 1
    assert report.legacyCameraIndexQueuedBytes == byte_size("legacy")
    assert report.legacyCameraIndexSkippedFresh == 1
    assert report.legacyCameraIndexSkippedWithoutCidx == 1
    assert report.legacyCameraIndexErrors == 0
  end

  defp tmp_root do
    Path.join(System.tmp_dir!(), "sesame_tmp_cleanup_#{System.unique_integer([:positive])}")
  end

  defp storage_config(root, volume_root) do
    %Config{
      dvr_root: root,
      storage: %Storage{
        mode: "multi_volume",
        volumes: [
          %Volume{
            id: "hdd01",
            root: volume_root,
            enabled: true,
            writable: true,
            weight: 1,
            role: "primary"
          }
        ]
      }
    }
  end
end
