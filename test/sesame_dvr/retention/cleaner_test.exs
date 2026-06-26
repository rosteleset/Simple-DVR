defmodule SesameDvr.Retention.CleanerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Onvif.MotionEventRangeStore
  alias SesameDvr.Retention.ActualDeleteState
  alias SesameDvr.Retention.Cleaner
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Retention.Diagnostics
  alias SesameDvr.Retention.IndexMutationQueue
  alias SesameDvr.Retention.Scheduler
  alias SesameDvr.Retention.StartupCleanup
  alias SesameDvr.Retention.TombstoneCleanup
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexCache
  alias SesameDvr.Storage.CameraIndexMaterializer
  alias SesameDvr.Storage.CatalogRepairQueue
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.PreviewCameraIndex
  alias SesameDvr.Storage.PreviewIndexCache
  alias SesameDvr.Storage.PreviewHourIndex
  alias SesameDvr.Storage.VolumeIndex

  setup do
    _ = DeleteQueue.flush()
    _ = IndexMutationQueue.flush()
    _ = CameraIndexMaterializer.flush()

    DiskFlowMetrics.reset!()
    Cleaner.reset_retention_catalog_cache_metrics_for_test()
    ActualDeleteState.clear()
    CameraIndexCache.clear()
    HourIndexCache.clear()
    PreviewIndexCache.clear()

    dvr_root =
      Path.join(System.tmp_dir!(), "sms_retention_cleaner_#{System.unique_integer([:positive])}")

    on_exit(fn ->
      File.rm_rf!(dvr_root)
      ActualDeleteState.clear()
      CameraIndexCache.clear()
    end)

    {:ok, dvr_root: dvr_root}
  end

  test "removes expired segments inside a partially retained hour", %{dvr_root: dvr_root} do
    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid/stream",
      retention_days: "180m"
    }

    now = ~N[2026-04-27 12:30:00]
    now_ms = unix_ms!(now)

    expired = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:29:00])
    retained = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:31:00])

    Cleaner.cleanup(dvr_root, [camera], now_ms)

    refute File.exists?(expired)
    assert File.exists?(retained)
  end

  test "caps archive cleanup by license retention limit", %{dvr_root: dvr_root} do
    with_license_retention_limit(0.125)

    camera = %Camera{
      name: "licensed-cap",
      source: "rtsp://example.invalid/stream",
      retention_days: 10
    }

    now_ms = unix_ms!(~N[2026-04-27 12:30:00])

    expired = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:29:00])
    retained = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:31:00])

    Cleaner.cleanup(dvr_root, [camera], now_ms)

    refute File.exists?(expired)
    assert File.exists?(retained)
  end

  test "uses license retention when stream retention is unset", %{dvr_root: dvr_root} do
    with_license_retention_limit(0.125)

    camera = %Camera{
      name: "licensed-default",
      source: "rtsp://example.invalid/stream",
      retention_days: nil
    }

    now_ms = unix_ms!(~N[2026-04-27 12:30:00])

    expired = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:29:00])
    retained = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:31:00])

    Cleaner.cleanup(dvr_root, [camera], now_ms)

    refute File.exists?(expired)
    assert File.exists?(retained)
  end

  test "still removes whole day and hour directories that are fully expired", %{
    dvr_root: dvr_root
  } do
    camera = %Camera{name: "cam2", source: "rtsp://example.invalid/stream", retention_days: 0.125}
    now = ~N[2026-04-27 12:30:00]
    now_ms = unix_ms!(now)

    old_day_segment = write_segment(dvr_root, camera.name, ~N[2026-04-26 23:59:00])
    old_hour_segment = write_segment(dvr_root, camera.name, ~N[2026-04-27 08:59:00])
    retained = write_segment(dvr_root, camera.name, ~N[2026-04-27 10:00:00])

    Cleaner.cleanup(dvr_root, [camera], now_ms)

    refute File.exists?(old_day_segment)
    refute File.exists?(old_hour_segment)
    assert File.exists?(retained)
  end

  test "removes expired previews from the separate preview root", %{dvr_root: dvr_root} do
    camera = %Camera{name: "cam3", source: "rtsp://example.invalid/stream", retention_days: 0.125}
    now = ~N[2026-04-27 12:30:00]
    now_ms = unix_ms!(now)

    expired = write_preview(dvr_root, camera.name, ~N[2026-04-27 09:29:00])
    expired_jpg = write_preview(dvr_root, camera.name, ~N[2026-04-27 09:29:00], "jpg")
    retained = write_preview(dvr_root, camera.name, ~N[2026-04-27 09:31:00])

    report = Cleaner.cleanup_previews_with_report(dvr_root, [camera], now_ms)

    refute File.exists?(expired)
    refute File.exists?(expired_jpg)
    assert File.exists?(retained)

    assert %{
             mode: :previews,
             cameras: 1,
             deleted_files: 2,
             deleted_bytes: 14,
             deleted_segments: 0
           } = report

    assert %{deletedBytes: 14} = DiskFlowMetrics.counters()
  end

  test "removes expired archive fmp4 segments", %{dvr_root: dvr_root} do
    camera = %Camera{name: "cam4", source: "rtsp://example.invalid/stream", retention_days: 0.125}
    now = ~U[2026-04-27 12:30:00Z]
    now_ms = DateTime.to_unix(now, :millisecond)

    expired = write_archive_fmp4_segment(dvr_root, camera.name, ~U[2026-04-27 09:29:00Z])
    retained = write_archive_fmp4_segment(dvr_root, camera.name, ~U[2026-04-27 09:31:00Z])

    Cleaner.cleanup(dvr_root, [camera], now_ms)

    refute File.exists?(expired)
    assert File.exists?(retained)
  end

  test "skips cameras with archive disabled in storage retention cycle", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    archived_camera = %Camera{
      name: "archive-enabled",
      source: "rtsp://example.invalid/archive",
      retention_days: 0.125,
      archive_enabled: true
    }

    live_only_camera = %Camera{
      name: "archive-disabled",
      source: "rtsp://example.invalid/live",
      retention_days: 0.125,
      archive_enabled: false
    }

    config = storage_config(volume, [archived_camera, live_only_camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)

    segments_root = Path.join(volume.root, "segments")

    archived_expired =
      write_archive_fmp4_segment(segments_root, archived_camera.name, ~U[2026-04-27 09:29:00Z])

    live_only_expired =
      write_archive_fmp4_segment(segments_root, live_only_camera.name, ~U[2026-04-27 09:29:00Z])

    assert {:ok, %{cameras: cameras}} = VolumeIndex.rebuild(volume)
    assert Map.has_key?(cameras, archived_camera.name)
    assert Map.has_key?(cameras, live_only_camera.name)

    report = cleanup_with_report(config, now_ms)

    refute File.exists?(archived_expired)
    assert File.exists?(live_only_expired)

    assert %{
             cameras: 1,
             total_cameras: 1,
             processed_cameras: 1,
             cursor_complete: 1
           } = report
  end

  test "scheduler priority slice excludes cameras with archive disabled" do
    config = %Config{
      cameras: [
        %Camera{name: "archive-a", source: "rtsp://example.invalid/a", archive_enabled: true},
        %Camera{name: "live-only", source: "rtsp://example.invalid/b", archive_enabled: false},
        %Camera{name: "archive-b", source: "rtsp://example.invalid/c", archive_enabled: true}
      ]
    }

    assert Scheduler.archive_catalog_priority_camera_names_for_test(config,
             camera_cursor: 0,
             max_cameras: 10
           ) == ["archive-a", "archive-b"]
  end

  test "removes expired multi-volume segments and adjacent previews", %{dvr_root: dvr_root} do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-mv",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)

    segments_root = Path.join(volume.root, "segments")
    expired = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])
    retained = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])
    expired_preview = write_adjacent_preview(expired, "jpg")
    retained_preview = write_adjacent_preview(retained, "jpg")

    assert {:ok, %{cameras: %{"cam-mv" => _summary}}} = VolumeIndex.rebuild(volume)
    expired_unix = DateTime.to_unix(~U[2026-04-27 09:29:00Z])

    assert PreviewCameraIndex.nearest_preview_path(config, camera.name, expired_unix, :jpg) ==
             {:ok, expired_preview}

    report = cleanup_with_report(config, now_ms)

    refute File.exists?(expired)
    refute File.exists?(expired_preview)
    assert File.exists?(retained)
    assert File.exists?(retained_preview)

    assert %{
             mode: :storage,
             cameras: 1,
             volume_placements: 1,
             online_placements: 1,
             pending_placements: 0,
             deleted_files: 1,
             deleted_bytes: 16,
             deleted_segments: 1,
             deleted_hours: 0,
             changed_hours: 1
           } = report

    assert %{deletedBytes: 23} = DiskFlowMetrics.counters()

    hour_path = Path.dirname(retained)
    assert {:ok, %{segments: [%{filename: filename}]}} = HourIndex.load(hour_path)
    assert filename == Path.basename(retained)

    assert :ok = CameraIndexMaterializer.flush()
    assert {:ok, %{hours: hours}} = CameraIndex.load(volume, camera.name)
    assert [%{summary: %{count: 1}}] = Map.fetch!(hours, "2026/04/27/09")

    assert {:ok, %{previews: previews}} = PreviewHourIndex.load(Path.dirname(retained_preview))
    assert Enum.map(previews, & &1.path) == [Path.relative_to(retained_preview, volume.root)]

    assert {:ok, %{hours: preview_hours}} = PreviewCameraIndex.load(volume, camera.name)
    assert [%{counts: %{jpg: 1}}] = Map.fetch!(preview_hours, "2026/04/27/09")

    assert [
             %{
               relative: "2026/04/27/09/1777282260000.fmp4",
               full_path: ^retained,
               volume_id: "archive-a"
             }
           ] =
             CatalogReader.entries_in_range(config, camera.name, 1_777_282_200, 1_777_282_300)
  end

  test "removes adjacent preview indexed by relative source segment", %{dvr_root: dvr_root} do
    volume = %Volume{id: "archive-relative-preview", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-relative-preview",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)

    segments_root = Path.join(volume.root, "segments")
    expired = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])
    retained = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])
    expired_preview = write_adjacent_preview(expired, "jpg")
    preview_dir = Path.dirname(expired_preview)
    expired_ms = DateTime.to_unix(~U[2026-04-27 09:29:00Z], :millisecond)

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    assert {:ok, _preview_index} =
             PreviewHourIndex.save(preview_dir, %{
               volume_id: volume.id,
               camera: camera.name,
               hour_key: "2026/04/27/09",
               preview_dir: Path.relative_to(preview_dir, volume.root),
               previews: [
                 %{
                   unix_ms: expired_ms,
                   format: :jpg,
                   path: Path.relative_to(expired_preview, volume.root),
                   source_segment_unix_ms: expired_ms,
                   source_segment_relative: Path.relative_to(expired, volume.root),
                   status: :ready
                 }
               ]
             })

    PreviewIndexCache.clear()

    report = cleanup_with_report(config, now_ms)

    refute File.exists?(expired)
    refute File.exists?(expired_preview)
    assert File.exists?(retained)
    assert %{deleted_files: 1, changed_hours: 1} = report
  end

  test "does not scan preview directory when preview hour index is absent", %{dvr_root: dvr_root} do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-mv-no-preview-index",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)

    segments_root = Path.join(volume.root, "segments")
    expired = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])
    retained = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])
    expired_preview = write_adjacent_preview(expired, "jpg")

    camera_name = camera.name

    assert {:ok, %{cameras: %{^camera_name => _summary}}} =
             VolumeIndex.rebuild(volume, rebuild_preview_indexes: false)

    Path.dirname(expired_preview)
    |> Path.join(".preview_index*.term")
    |> Path.wildcard()
    |> Enum.each(&File.rm/1)

    PreviewIndexCache.clear()

    report = cleanup_with_report(config, now_ms)

    refute File.exists?(expired)
    assert File.exists?(expired_preview)
    assert File.exists?(retained)
    assert %{deleted_files: 1, changed_hours: 1} = report
  end

  test "sync multi-volume retention records physical file deletes through disk IO scheduler", %{
    dvr_root: dvr_root
  } do
    scheduler = Module.concat(__MODULE__, "DiskIo#{System.unique_integer([:positive])}")
    start_supervised!({DiskIoScheduler, name: scheduler})

    volume = %Volume{id: "archive-sync-scheduler", root: Path.join(dvr_root, "volume-sync")}

    camera = %Camera{
      name: "cam-sync-scheduler",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")
    expired = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])
    retained = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])

    assert {:ok, _index} = CameraIndex.rebuild(volume, camera.name)
    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    report = cleanup_with_report(config, now_ms, disk_io_scheduler: scheduler)

    refute File.exists?(expired)
    assert File.exists?(retained)
    assert %{deleted_files: 1, deleted_segments: 1} = report

    assert_wait_until(fn ->
      stats = DiskIoScheduler.stats_for(scheduler)
      file_lane = Enum.find(stats.lanes, &(&1.lane == "delete_file"))

      assert file_lane.completed == 1
      assert file_lane.files == 1
      assert file_lane.ops == 1
    end)
  end

  test "deletes expired event archive segments without camera motion ranges", %{
    dvr_root: dvr_root
  } do
    with_license_features(["event_archive_retention"])

    volume = %Volume{id: "archive-events", root: Path.join(dvr_root, "volume-events")}

    camera = %Camera{
      name: "cam-event-retention",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125,
      event_archive_retention_enabled: true,
      event_archive_max_age: "1d",
      event_archive_max_duration: "1m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired_plain =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:20:00Z])

    expired_event_over_duration =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:25:00Z])

    expired_event =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])

    retained = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])

    assert {:ok, _index} = CameraIndex.rebuild(volume, camera.name)
    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    _report = cleanup_with_report(config, now_ms)

    refute File.exists?(expired_plain)
    refute File.exists?(expired_event_over_duration)
    refute File.exists?(expired_event)
    assert File.exists?(retained)
  end

  test "keeps expired archive segments covered by camera motion range store", %{
    dvr_root: dvr_root
  } do
    with_license_features(["event_archive_retention"])

    volume = %Volume{
      id: "archive-motion-events",
      root: Path.join(dvr_root, "volume-motion-events")
    }

    camera = %Camera{
      name: "cam-motion-event-retention",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125,
      event_archive_retention_enabled: true,
      event_archive_max_age: "1d",
      event_archive_max_duration: "1m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired_plain =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:20:00Z])

    expired_event_over_duration =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:25:00Z])

    expired_event_over_duration_tail =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:25:20Z])

    expired_event =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])

    retained = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    motion_dir = Path.join(dvr_root, "motion-event-ranges")
    old_motion_dir = Application.get_env(:sesame_dvr, :motion_event_ranges_dir)

    Application.put_env(:sesame_dvr, :motion_event_ranges_dir, motion_dir)

    on_exit(fn ->
      if is_nil(old_motion_dir) do
        Application.delete_env(:sesame_dvr, :motion_event_ranges_dir)
      else
        Application.put_env(:sesame_dvr, :motion_event_ranges_dir, old_motion_dir)
      end
    end)

    event_ms = DateTime.to_unix(~U[2026-04-27 09:29:00Z], :millisecond)

    assert :ok =
             MotionEventRangeStore.append(camera.name, %{
               from_unix_ms: DateTime.to_unix(~U[2026-04-27 09:25:00Z], :millisecond),
               to_unix_ms: DateTime.to_unix(~U[2026-04-27 09:26:00Z], :millisecond)
             })

    assert :ok =
             MotionEventRangeStore.append(camera.name, %{
               from_unix_ms: event_ms,
               to_unix_ms: event_ms + 1_000
             })

    _report = cleanup_with_report(config, now_ms)

    refute File.exists?(expired_plain)
    refute File.exists?(expired_event_over_duration)
    refute File.exists?(expired_event_over_duration_tail)
    assert File.exists?(expired_event)
    assert File.exists?(retained)
  end

  test "keeps event archive segment when only segment tail overlaps left padding", %{
    dvr_root: dvr_root
  } do
    with_license_features(["event_archive_retention"])

    volume = %Volume{
      id: "archive-motion-left-padding",
      root: Path.join(dvr_root, "volume-motion-left-padding")
    }

    camera = %Camera{
      name: "cam-motion-left-padding",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125,
      event_archive_retention_enabled: true,
      event_archive_max_age: "1d",
      event_archive_max_duration: "1m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired_plain =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:28:00Z])

    overlapping_left_padding =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:04Z])

    hour_key = "2026/04/27/09"
    hour_path = Path.dirname(overlapping_left_padding)
    segment_ms = DateTime.to_unix(~U[2026-04-27 09:29:04Z], :millisecond)

    assert {:ok, _index} = CameraIndex.rebuild(volume, camera.name)
    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    assert {:ok, _index} =
             HourIndex.upsert_segments(
               camera.name,
               hour_key,
               hour_path,
               [
                 %{
                   filename: Path.basename(overlapping_left_padding),
                   unix_ms: segment_ms
                 }
               ],
               segment_duration: 4,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               validate_loaded_segments: false
             )

    motion_dir = Path.join(dvr_root, "motion-event-ranges")
    old_motion_dir = Application.get_env(:sesame_dvr, :motion_event_ranges_dir)

    Application.put_env(:sesame_dvr, :motion_event_ranges_dir, motion_dir)

    on_exit(fn ->
      if is_nil(old_motion_dir) do
        Application.delete_env(:sesame_dvr, :motion_event_ranges_dir)
      else
        Application.put_env(:sesame_dvr, :motion_event_ranges_dir, old_motion_dir)
      end
    end)

    event_ms = DateTime.to_unix(~U[2026-04-27 09:29:10Z], :millisecond)

    assert :ok =
             MotionEventRangeStore.append(camera.name, %{
               from_unix_ms: event_ms,
               to_unix_ms: event_ms + 1_000
             })

    _report = cleanup_with_report(config, now_ms)

    refute File.exists?(expired_plain)
    assert File.exists?(overlapping_left_padding)
  end

  test "expires ONVIF motion event range files through day index without repeat enqueue", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "motion-index-retention", root: Path.join(dvr_root, "volume")}

    camera = %Camera{
      name: "cam-motion-index-retention",
      source: "rtsp://example.invalid/stream",
      retention_days: 30
    }

    config =
      volume
      |> storage_config([camera])
      |> Map.put(:onvif_devices, [
        %Config.OnvifDevice{
          id: "motion-index-retention-device",
          host: "camera.local",
          events_enabled: true,
          events_retention_days: 1,
          source_streams: [camera.name]
        }
      ])

    motion_dir = Path.join(dvr_root, "motion-event-ranges")
    old_motion_dir = Application.get_env(:sesame_dvr, :motion_event_ranges_dir)

    Application.put_env(:sesame_dvr, :motion_event_ranges_dir, motion_dir)

    on_exit(fn ->
      restore_app_env(:motion_event_ranges_dir, old_motion_dir)
    end)

    old_ms = DateTime.to_unix(~U[2026-05-01 12:00:00Z], :millisecond)
    retained_ms = DateTime.to_unix(~U[2026-05-02 18:00:00Z], :millisecond)
    now_ms = DateTime.to_unix(~U[2026-05-03 12:00:00Z], :millisecond)

    assert :ok =
             MotionEventRangeStore.append(camera.name, %{
               from_unix_ms: old_ms,
               to_unix_ms: old_ms + 1_000
             })

    assert :ok =
             MotionEventRangeStore.append(camera.name, %{
               from_unix_ms: retained_ms,
               to_unix_ms: retained_ms + 1_000
             })

    old_path = Path.join(MotionEventRangeStore.camera_dir(camera.name), "2026-05-01.mev")
    retained_path = Path.join(MotionEventRangeStore.camera_dir(camera.name), "2026-05-02.mev")

    assert File.exists?(old_path)
    assert File.exists?(retained_path)

    report = cleanup_with_report(config, now_ms)
    assert report.onvif_motion_range_files == 1

    assert :ok = DeleteQueue.flush()

    refute File.exists?(old_path)
    assert File.exists?(retained_path)

    assert {:ok, %{entries: entries}} = MotionEventRangeStore.load_index(camera.name)
    assert Enum.sort(Map.keys(entries)) == ["2026-05-02"]

    second_report = cleanup_with_report(config, now_ms)
    assert second_report.onvif_motion_range_files == 0
  end

  test "async multi-volume retention patches primary hour index before physical delete", %{
    dvr_root: dvr_root
  } do
    assert :ok = IndexMutationQueue.flush()
    assert :ok = CameraIndexMaterializer.flush()
    HourIndexCache.clear()

    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-async-retention",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])
    retained = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    report =
      cleanup_with_report(config, now_ms,
        retention_delete_mode: :async,
        retention_index_flush_mode: :async
      )

    assert %{deleted_files: 1, deleted_segments: 1, changed_hours: 1} = report
    assert File.exists?(expired)
    assert File.exists?(retained)
    assert %{deletedBytes: 0, retentionLogicalDeletedBytes: 16} = DiskFlowMetrics.counters()

    extra_retained_at = ~U[2026-04-27 09:31:04Z]
    extra_retained = write_archive_fmp4_segment(segments_root, camera.name, extra_retained_at)
    hour_path = Path.dirname(retained)

    assert {:ok, extra_hour_index = %{summary: %{count: 2}}} =
             HourIndex.upsert_segment(
               camera.name,
               "2026/04/27/09",
               hour_path,
               %{
                 filename: Path.basename(extra_retained),
                 unix_ms: DateTime.to_unix(extra_retained_at, :millisecond),
                 duration: 4.0
               },
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               load_writer_only: true,
               validate_loaded_segments: false,
               fingerprint_dir_stat: false,
               fingerprint_samples: false
             )

    HourIndexCache.put_latest(volume.id, hour_path, extra_hour_index)

    before_index_stats = IndexMutationQueue.stats()
    before_camera_materializer_stats = CameraIndexMaterializer.stats()
    assert :ok = IndexMutationQueue.flush()
    assert :ok = CameraIndexMaterializer.flush()
    after_index_stats = IndexMutationQueue.stats()
    after_camera_materializer_stats = CameraIndexMaterializer.stats()

    assert after_index_stats.upsertedHours - before_index_stats.upsertedHours == 1

    assert after_index_stats.cameraMaterializerEnqueues -
             before_index_stats.cameraMaterializerEnqueues == 1

    assert after_camera_materializer_stats.upsertedHours -
             before_camera_materializer_stats.upsertedHours >= 1

    assert after_camera_materializer_stats.updatedHours -
             before_camera_materializer_stats.updatedHours >= 1

    assert {:ok, %{segments: segments}} = HourIndex.load(hour_path)

    assert segments |> Enum.map(& &1.filename) |> MapSet.new() ==
             MapSet.new([Path.basename(retained), Path.basename(extra_retained)])

    assert {:ok, fresh_hour_index = %{summary: %{count: 2}}} = HourIndex.load_summary(hour_path)

    HourIndexCache.put_latest(volume.id, hour_path, fresh_hour_index,
      camera: camera.name,
      hour_key: "2026/04/27/09",
      io_volume: volume
    )

    assert :ok = CameraIndexMaterializer.flush()

    assert {:ok, %{hours: hours}} = CameraIndex.load(volume, camera.name)
    assert [%{summary: %{count: 2}}] = Map.fetch!(hours, "2026/04/27/09")

    assert %{queuedFiles: 0, hourTombstoneFiles: 0} =
             TombstoneCleanup.enqueue_stale_deletes(config)

    assert :ok = DeleteQueue.flush()
    refute File.exists?(expired)
    assert File.exists?(retained)
    assert File.exists?(extra_retained)
    assert %{deletedBytes: 16, retentionLogicalDeletedBytes: 16} = DiskFlowMetrics.counters()
  end

  test "camera index materializer uses cached HourIndex summaries", %{dvr_root: dvr_root} do
    assert :ok = CameraIndexMaterializer.flush()
    HourIndexCache.clear()

    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    camera = "cam-cache-materializer"
    hour_key = "2026/04/27/09"
    hour_path = Path.join([volume.root, "segments", camera | String.split(hour_key, "/")])
    writer_id = HourIndex.writer_id_for_volume(volume)

    stale_summary = hour_summary(1, 100, 1_777_281_000_000)
    fresh_summary = hour_summary(2, 200, 1_777_281_004_000)

    File.mkdir_p!(hour_path)

    HourIndexCache.put_latest(
      volume.id,
      hour_path,
      Map.merge(stale_summary, %{camera: camera, hour_key: hour_key, hour_path: hour_path}),
      io_volume: volume
    )

    assert :ok = CameraIndexMaterializer.flush()

    assert {:ok, %{hours: hours}} =
             CameraIndex.load(volume, camera,
               writer_id: writer_id,
               validate_loaded_placements: false
             )

    assert [%{summary: %{count: 1}}] = Map.fetch!(hours, hour_key)

    HourIndexCache.put_latest(
      volume.id,
      hour_path,
      Map.merge(fresh_summary, %{camera: camera, hour_key: hour_key, hour_path: hour_path}),
      io_volume: volume
    )

    assert :ok = CameraIndexMaterializer.flush()

    assert {:ok, %{hours: hours}} =
             CameraIndex.load(volume, camera,
               writer_id: writer_id,
               validate_loaded_placements: false
             )

    assert [%{summary: %{count: 2}}] = Map.fetch!(hours, hour_key)

    HourIndexCache.mark_latest_deleted(volume.id, hour_path,
      camera: camera,
      hour_key: hour_key,
      io_volume: volume
    )

    assert :ok = CameraIndexMaterializer.flush()

    assert {:ok, %{hours: hours}} =
             CameraIndex.load(volume, camera,
               writer_id: writer_id,
               validate_loaded_placements: false
             )

    refute Map.has_key?(hours, hour_key)
  end

  test "camera index materializer ignores upserts without cached HourIndex summary",
       %{
         dvr_root: dvr_root
       } do
    assert :ok = CameraIndexMaterializer.flush()
    HourIndexCache.clear()

    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    camera = "cam-cache-fallback-materializer"
    hour_key = "2026/04/27/09"
    hour_path = Path.join([volume.root, "segments", camera | String.split(hour_key, "/")])

    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-04-27 09:00:00Z], :millisecond)

    for offset <- [0, 4_000, 8_000] do
      File.write!(Path.join(hour_path, "#{first_ms + offset}.fmp4"), "segment")
    end

    assert {:ok, %{summary: %{count: 3}}} =
             HourIndex.rebuild(camera, hour_key, hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               segment_duration: 4
             )

    HourIndexCache.clear()
    before_stats = CameraIndexMaterializer.stats()

    assert :ok =
             CameraIndexMaterializer.enqueue(%{
               volume: volume,
               camera: camera,
               delete_hours: [],
               upserts: [%{camera: camera, hour_key: hour_key, hour_path: hour_path}]
             })

    assert :ok = CameraIndexMaterializer.flush()

    after_stats = CameraIndexMaterializer.stats()

    assert after_stats.fallbackHourReads - Map.get(before_stats, :fallbackHourReads, 0) == 0

    assert after_stats.missingHourSummaries - Map.get(before_stats, :missingHourSummaries, 0) == 0

    assert after_stats.upsertedHours - Map.get(before_stats, :upsertedHours, 0) == 0

    assert :error =
             CameraIndex.load(volume, camera,
               writer_id: HourIndex.writer_id_for_volume(volume),
               validate_loaded_placements: false
             )
  end

  test "startup cleanup after unclean restart ignores hour tombstones", %{
    dvr_root: dvr_root
  } do
    # A previous retention test can leave delete work that enqueues missing-dir
    # index feedback through the current Store. Drain it before this test swaps
    # Store to its isolated config, otherwise startup cleanup can see an extra
    # tombstone file under this test's volume.
    assert :ok = DeleteQueue.flush()
    assert :ok = IndexMutationQueue.flush()
    assert :ok = CameraIndexMaterializer.flush()

    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-startup-cleanup",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125
    }

    config = storage_config(volume, [camera])
    old_config = :sys.get_state(Store)

    :sys.replace_state(Store, fn _state -> config end)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    marker_path = Path.join(dvr_root, "runtime.marker")
    File.mkdir_p!(Path.dirname(marker_path))
    File.write!(marker_path, "unclean")

    segments_root = Path.join(volume.root, "segments")
    expired = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])

    stale_hour_dir =
      Path.join([segments_root, camera.name, "2026", "04", "27", "08"])

    File.mkdir_p!(stale_hour_dir)
    File.write!(Path.join(stale_hour_dir, "old.fmp4"), "stale")

    hour_tombstone_path =
      Path.join(Path.dirname(expired), ".hour_index.archive-a-retention-shard-0.term")

    File.write!(
      hour_tombstone_path,
      :erlang.term_to_binary(%{deleted_filenames: [Path.basename(expired), "../escape.fmp4"]})
    )

    camera_tombstone_path =
      Path.join([segments_root, camera.name, ".camera_index.archive-a-retention-shard-0.term"])

    File.write!(
      camera_tombstone_path,
      :erlang.term_to_binary(%{deleted_hours: ["2026/04/27/08", "../../bad"]})
    )

    assert :ok = DeleteQueue.flush()

    name = Module.concat(StartupCleanup, "Test#{System.unique_integer([:positive])}")

    previous_cleanup_enabled =
      Application.get_env(:sesame_dvr, :retention_startup_cleanup_enabled)

    Application.put_env(:sesame_dvr, :retention_startup_cleanup_enabled, true)

    on_exit(fn ->
      if is_nil(previous_cleanup_enabled) do
        Application.delete_env(:sesame_dvr, :retention_startup_cleanup_enabled)
      else
        Application.put_env(
          :sesame_dvr,
          :retention_startup_cleanup_enabled,
          previous_cleanup_enabled
        )
      end
    end)

    pid =
      start_supervised!({StartupCleanup, name: name, marker_path: marker_path, delay_ms: 0})

    assert %{
             cleanupStarted: true,
             cleanupReport: %{hourTombstoneFiles: 0, queuedFiles: 1, queuedDirs: 1}
           } = wait_for_startup_cleanup(pid)

    # Startup recovery only enqueues best-effort physical work. The delete queue
    # owns the actual rm/rm_rf calls so ingest startup is not blocked by stale
    # tombstones left by an unclean stop.
    assert File.exists?(expired)
    assert File.dir?(stale_hour_dir)

    assert :ok = DeleteQueue.flush()

    assert File.exists?(expired)
    assert File.exists?(hour_tombstone_path)
    refute File.exists?(camera_tombstone_path)
    refute File.exists?(stale_hour_dir)
  end

  test "startup cleanup is disabled by default", %{dvr_root: dvr_root} do
    previous_cleanup_enabled =
      Application.get_env(:sesame_dvr, :retention_startup_cleanup_enabled)

    previous_env = System.get_env("SESAME_DVR_RETENTION_STARTUP_CLEANUP_ENABLED")

    Application.delete_env(:sesame_dvr, :retention_startup_cleanup_enabled)
    System.delete_env("SESAME_DVR_RETENTION_STARTUP_CLEANUP_ENABLED")

    on_exit(fn ->
      if is_nil(previous_cleanup_enabled) do
        Application.delete_env(:sesame_dvr, :retention_startup_cleanup_enabled)
      else
        Application.put_env(
          :sesame_dvr,
          :retention_startup_cleanup_enabled,
          previous_cleanup_enabled
        )
      end

      if is_nil(previous_env) do
        System.delete_env("SESAME_DVR_RETENTION_STARTUP_CLEANUP_ENABLED")
      else
        System.put_env("SESAME_DVR_RETENTION_STARTUP_CLEANUP_ENABLED", previous_env)
      end
    end)

    marker_path = Path.join(dvr_root, "runtime.marker")
    File.mkdir_p!(Path.dirname(marker_path))
    File.write!(marker_path, "unclean")

    name = Module.concat(StartupCleanup, "DefaultTest#{System.unique_integer([:positive])}")

    pid =
      start_supervised!({StartupCleanup, name: name, marker_path: marker_path, delay_ms: 0})

    Process.sleep(50)

    assert %{cleanupStarted: false, cleanupReport: nil} = GenServer.call(pid, :stats)
  end

  test "marks offline multi-volume placements retention pending", %{dvr_root: dvr_root} do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    disabled_volume = %{volume | enabled: false}

    camera = %Camera{
      name: "cam-offline",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125
    }

    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)

    expired =
      write_archive_fmp4_segment(
        Path.join(volume.root, "segments"),
        camera.name,
        ~U[2026-04-27 09:29:00Z]
      )

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    report = cleanup_with_report(storage_config(disabled_volume, [camera]), now_ms)

    assert %{
             mode: :storage,
             cameras: 1,
             volume_placements: 1,
             online_placements: 0,
             pending_placements: 1,
             deleted_files: 0,
             deleted_segments: 0
           } = report

    assert :ok = CameraIndexMaterializer.flush()
    assert {:ok, %{hours: hours}} = CameraIndex.load(volume, camera.name)
    assert [%{retention_pending: true}] = Map.fetch!(hours, "2026/04/27/09")

    cleanup(storage_config(volume, [camera]), now_ms)

    refute File.exists?(expired)
    assert :ok = CameraIndexMaterializer.flush()
    assert {:ok, %{hours: hours}} = CameraIndex.load(volume, camera.name)

    assert [
             %{
               retention_pending: false,
               summary: %{count: 0}
             }
           ] = Map.fetch!(hours, "2026/04/27/09")
  end

  test "cleans expired segments inside current and previous multi-volume hours", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-active-hour-retention",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.01
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    old = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:59:00Z])
    previous = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 11:59:00Z])

    current_expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 12:01:00Z])

    current_retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 12:20:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    cleanup(config, now_ms)

    refute File.exists?(old)
    refute File.exists?(previous)
    refute File.exists?(current_expired)
    assert File.exists?(current_retained)

    assert {:ok, %{hours: hours}} = CameraIndex.load(volume, camera.name)

    refute Map.has_key?(hours, "2026/04/27/10")
    assert Map.has_key?(hours, "2026/04/27/12")
  end

  test "processes multi-volume cleanup by camera cursor", %{dvr_root: dvr_root} do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    cameras =
      for idx <- 1..3 do
        %Camera{
          name: "cam-cursor-#{idx}",
          source: "rtsp://example.invalid/#{idx}",
          retention_days: 0.01
        }
      end

    config = storage_config(volume, cameras)
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    segments =
      Map.new(cameras, fn camera ->
        {camera.name,
         write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])}
      end)

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    report =
      cleanup_with_report(config, now_ms,
        camera_cursor: 0,
        max_cameras: 2
      )

    assert %{
             total_cameras: 3,
             camera_cursor: 0,
             processed_cameras: 2,
             next_camera_cursor: 2,
             cursor_complete: 0,
             cameras: 2,
             deleted_hours: 2
           } = report

    refute File.exists?(segments["cam-cursor-1"])
    refute File.exists?(segments["cam-cursor-2"])
    assert File.exists?(segments["cam-cursor-3"])

    report =
      cleanup_with_report(config, now_ms,
        camera_cursor: report.next_camera_cursor,
        max_cameras: 2
      )

    assert %{
             total_cameras: 3,
             camera_cursor: 2,
             processed_cameras: 1,
             next_camera_cursor: 0,
             cursor_complete: 1,
             cameras: 1,
             deleted_hours: 1
           } = report

    refute File.exists?(segments["cam-cursor-3"])
  end

  test "loads retention catalog lazily across cursor cleanup flushes", %{dvr_root: dvr_root} do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    cameras =
      for idx <- 1..2 do
        %Camera{
          name: "cam-catalog-cache-#{idx}",
          source: "rtsp://example.invalid/#{idx}",
          retention_days: 0.01
        }
      end

    config = storage_config(volume, cameras)
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    segments =
      Map.new(cameras, fn camera ->
        {camera.name,
         write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])}
      end)

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    report =
      cleanup_with_report(config, now_ms,
        camera_cursor: 0,
        max_cameras: 1
      )

    refute File.exists?(segments["cam-catalog-cache-1"])
    assert File.exists?(segments["cam-catalog-cache-2"])

    CameraIndexCache.clear()

    report =
      cleanup_with_report(config, now_ms,
        camera_cursor: report.next_camera_cursor,
        max_cameras: 1
      )

    assert %{deleted_hours: 1} = report
    refute File.exists?(segments["cam-catalog-cache-2"])
  end

  test "treats high max-usage volumes as pressure before the write-stop boundary" do
    old_headroom = Application.get_env(:sesame_dvr, :retention_volume_pressure_headroom_percent)
    old_min = Application.get_env(:sesame_dvr, :retention_volume_pressure_min_percent)

    Application.put_env(:sesame_dvr, :retention_volume_pressure_headroom_percent, 12)
    Application.put_env(:sesame_dvr, :retention_volume_pressure_min_percent, 85)

    on_exit(fn ->
      restore_app_env(:retention_volume_pressure_headroom_percent, old_headroom)
      restore_app_env(:retention_volume_pressure_min_percent, old_min)
    end)

    assert Cleaner.volume_high_usage_threshold_for_test(%{maxUsagePercent: 98}) == 86.0
    assert Cleaner.volume_high_usage_for_test?(%{maxUsagePercent: 98}, 86.0)
    refute Cleaner.volume_high_usage_for_test?(%{maxUsagePercent: 98}, 85.9)

    assert Cleaner.volume_high_usage_threshold_for_test(%{maxUsagePercent: 90}) == 85.0
    assert Cleaner.volume_high_usage_threshold_for_test(%{maxUsagePercent: 80}) == 80.0
    assert Cleaner.volume_high_usage_threshold_for_test(%{}) == 90.0
  end

  test "uses volume summaries and caches only changed hour summaries", %{
    dvr_root: dvr_root
  } do
    old_catalog_ttl = Application.get_env(:sesame_dvr, :retention_catalog_cache_ttl_ms)
    old_camera_ttl = Application.get_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms)

    Application.put_env(:sesame_dvr, :retention_catalog_cache_ttl_ms, 300_000)
    Application.put_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms, 500)

    on_exit(fn ->
      restore_app_env(:retention_catalog_cache_ttl_ms, old_catalog_ttl)
      restore_app_env(:retention_catalog_camera_cache_ttl_ms, old_camera_ttl)
    end)

    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    cameras =
      for idx <- 1..2 do
        %Camera{
          name: "cam-catalog-hour-cache-#{idx}",
          source: "rtsp://example.invalid/#{idx}",
          retention_days: "180m"
        }
      end

    config = storage_config(volume, cameras)
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    segments =
      Map.new(cameras, fn camera ->
        {camera.name,
         %{
           expired:
             write_archive_fmp4_segment(
               segments_root,
               camera.name,
               ~U[2026-04-27 09:29:00Z]
             ),
           retained:
             write_archive_fmp4_segment(
               segments_root,
               camera.name,
               ~U[2026-04-27 09:31:00Z]
             )
         }}
      end)

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    report =
      cleanup_with_report(config, now_ms,
        camera_cursor: 0,
        max_cameras: 1
      )

    refute File.exists?(segments["cam-catalog-hour-cache-1"].expired)
    assert File.exists?(segments["cam-catalog-hour-cache-1"].retained)

    assert retention_catalog_hour_cache_names(volume) == ["cam-catalog-hour-cache-1"]

    Process.sleep(550)

    _report =
      cleanup_with_report(config, now_ms,
        camera_cursor: report.next_camera_cursor,
        max_cameras: 1
      )

    refute File.exists?(segments["cam-catalog-hour-cache-2"].expired)
    assert File.exists?(segments["cam-catalog-hour-cache-2"].retained)

    # Expired changed-hour entries are not globally pruned on every cleanup tick:
    # the hot path rejects them on lookup and relies on bounded memory-pressure
    # pruning for physical ETS removal.
    assert retention_catalog_hour_cache_names(volume) == [
             "cam-catalog-hour-cache-1",
             "cam-catalog-hour-cache-2"
           ]
  end

  test "reuses retention camera workset without reloading CameraIndex", %{
    dvr_root: dvr_root
  } do
    old_catalog_ttl = Application.get_env(:sesame_dvr, :retention_catalog_cache_ttl_ms)
    old_camera_ttl = Application.get_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms)

    Application.put_env(:sesame_dvr, :retention_catalog_cache_ttl_ms, 300_000)
    Application.put_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms, 300_000)

    on_exit(fn ->
      restore_app_env(:retention_catalog_cache_ttl_ms, old_catalog_ttl)
      restore_app_env(:retention_catalog_camera_cache_ttl_ms, old_camera_ttl)
    end)

    volume = %Volume{id: "archive-cache-stats", root: Path.join(dvr_root, "volume-cache-stats")}

    camera = %Camera{
      name: "cam-cache-stats",
      source: "rtsp://example.invalid/stream",
      retention_days: "180m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])

    retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    first = cleanup_with_report(config, now_ms)

    refute File.exists?(expired)
    assert File.exists?(retained)
    assert %{changed_hours: 1, deleted_files: 1} = first

    first_stats = Cleaner.retention_catalog_cache_stats()
    assert first_stats.summaryHit >= 1
    assert first_stats.hoursEmpty >= 1
    assert first_stats.camera.hits >= 1
    assert first_stats.hours.empty >= 1
    assert first_stats.loadOk >= 1
    assert first_stats.cameraEntries == 1
    assert first_stats.hourEntries == 1
    assert first_stats.changedHourEntries == 1
    assert first_stats.legacyHourEntries == 0
    assert first_stats.memoryBytes > 0
    assert retention_catalog_camera_workset_names(volume) == [camera.name]

    second = cleanup_with_report(config, now_ms)

    assert %{changed_hours: 0, deleted_files: 0} = second

    second_stats = Cleaner.retention_catalog_cache_stats()
    assert second_stats.loadOk == first_stats.loadOk
    assert second_stats.summaryHit > first_stats.summaryHit
    assert second_stats.hoursLookupHit > first_stats.hoursLookupHit
    assert second_stats.hoursHit > first_stats.hoursHit
    assert second_stats.camera.hits > first_stats.camera.hits
    assert second_stats.hours.hits > first_stats.hours.hits
    assert second_stats.hours.entriesHit > first_stats.hours.entriesHit
    assert second_stats.hits > first_stats.hits
    assert second_stats.lookups > first_stats.lookups
    assert is_number(second_stats.hitRatePercent)
    assert is_number(second_stats.camera.hitRatePercent)
    assert is_number(second_stats.hours.hitRatePercent)
    assert second_stats.loadAvgMs >= 0
    assert second_stats.hours.estimatedSavedMsTotal >= 0
    assert second_stats.estimatedSavedMsTotal >= 0
  end

  test "delete feedback removes expired hour from retention camera workset", %{
    dvr_root: dvr_root
  } do
    old_catalog_ttl = Application.get_env(:sesame_dvr, :retention_catalog_cache_ttl_ms)
    old_camera_ttl = Application.get_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms)

    Application.put_env(:sesame_dvr, :retention_catalog_cache_ttl_ms, 300_000)
    Application.put_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms, 300_000)

    on_exit(fn ->
      restore_app_env(:retention_catalog_cache_ttl_ms, old_catalog_ttl)
      restore_app_env(:retention_catalog_camera_cache_ttl_ms, old_camera_ttl)
    end)

    volume = %Volume{
      id: "archive-cache-delete-feedback",
      root: Path.join(dvr_root, "volume-cache-delete-feedback")
    }

    camera = %Camera{
      name: "cam-cache-delete-feedback",
      source: "rtsp://example.invalid/stream",
      retention_days: "180m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    _expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])

    _retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    _first =
      cleanup_with_report(config, now_ms,
        retention_delete_mode: :async,
        retention_index_flush_mode: :async
      )

    assert retention_catalog_camera_workset_hours(volume, camera.name) == ["2026/04/27/09"]

    assert :ok =
             Cleaner.record_retention_catalog_deleted_hours(volume, camera.name, [
               "2026/04/27/09"
             ])

    assert retention_catalog_camera_workset_hours(volume, camera.name) == []

    stats_after_delete = Cleaner.retention_catalog_cache_stats()
    assert stats_after_delete.deletedHoursEntries == 1
    assert stats_after_delete.deletedHoursWrites >= 1

    age_retention_catalog_camera_workset(volume, camera.name, 61_000)

    second =
      cleanup_with_report(config, now_ms,
        retention_delete_mode: :async,
        retention_index_flush_mode: :async
      )

    assert %{deleted_dirs: 0, deleted_hours: 0} = second

    stats_after_second = Cleaner.retention_catalog_cache_stats()
    assert stats_after_second.loadOk == stats_after_delete.loadOk
    assert stats_after_second.worksetExpired == stats_after_delete.worksetExpired
  end

  test "normal volume summary cleanup plans existing cidx hours without workset load", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{
      id: "archive-summary-cutoff-workset",
      root: Path.join(dvr_root, "volume-summary-cutoff-workset")
    }

    camera = %Camera{
      name: "cam-summary-cutoff-workset",
      source: "rtsp://example.invalid/stream",
      retention_days: "64h"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-06-12 08:42:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    far_expired_edge =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-09 05:15:00Z])

    cutoff_previous =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-09 15:15:00Z])

    cutoff_expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-09 16:15:00Z])

    cutoff_retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-09 16:50:00Z])

    fresh_tail =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-12 08:15:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    assert :ok = Cleaner.clear_retention_catalog_cache(volume)

    report = cleanup_with_report(config, now_ms, retention_filesystem_fallback_enabled: false)

    refute File.exists?(Path.dirname(far_expired_edge))
    refute File.exists?(Path.dirname(cutoff_previous))
    refute File.exists?(cutoff_expired)
    assert File.exists?(cutoff_retained)
    assert File.exists?(fresh_tail)

    assert %{deleted_dirs: 2, deleted_hours: 2} = report
    assert report.camera_workset_load_count >= 1
    assert report.workset_loaded_full == 0
    assert report.workset_loaded_requested_hours >= 1

    first_stats = Cleaner.retention_catalog_cache_stats()

    expire_retention_catalog_camera_workset(volume, camera.name)

    second_report =
      cleanup_with_report(config, now_ms, retention_filesystem_fallback_enabled: false)

    assert %{deleted_dirs: 0, deleted_hours: 0} = second_report
    assert second_report.workset_cache_expired >= 1

    second_stats = Cleaner.retention_catalog_cache_stats()
    assert second_stats.worksetExpired > first_stats.worksetExpired
    assert second_stats.worksetLoadedRequestedHours == first_stats.worksetLoadedRequestedHours
  end

  test "normal volume summary cleanup falls back to hidx for stale CameraIndex edge hours", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{
      id: "archive-summary-edge-hidx",
      root: Path.join(dvr_root, "volume-summary-edge-hidx")
    }

    camera = %Camera{
      name: "cam-summary-edge-hidx",
      source: "rtsp://example.invalid/stream",
      retention_days: "64h"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-06-12 08:42:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-09 16:15:00Z])

    retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-09 16:50:00Z])

    fresh_tail =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-12 08:15:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    assert {:ok, %{hours: built_hours} = built_index} =
             CameraIndex.load(volume, camera.name, validate_loaded_placements: false)

    stale_hours = Map.take(built_hours, ["2026/06/12/08"])
    assert map_size(stale_hours) == 1

    assert {:ok, _stale_index} =
             CameraIndex.save(
               volume,
               camera.name,
               Map.put(built_index, :hours, stale_hours),
               clear_reader_cache: true
             )

    assert :ok = Cleaner.clear_retention_catalog_cache(volume)

    report = cleanup_with_report(config, now_ms, retention_filesystem_fallback_enabled: false)

    refute File.exists?(expired)
    assert File.exists?(retained)
    assert File.exists?(fresh_tail)

    assert %{deleted_files: 1, changed_hours: 1} = report
    assert report.filesystem_fallback_count == 0
    assert report.camera_workset_load_count >= 1
    assert report.workset_loaded_requested_hours >= 1
  end

  test "event volume summary cleanup can load summary edge hours without full camera index", %{
    dvr_root: dvr_root
  } do
    with_license_features(["event_archive_retention"])

    volume = %Volume{
      id: "event-summary-edge-workset",
      root: Path.join(dvr_root, "event-summary-edge-workset")
    }

    camera = %Camera{
      name: "cam-event-summary-edge-workset",
      source: "rtsp://example.invalid/stream",
      retention_days: "64h",
      event_archive_retention_enabled: true,
      event_archive_max_age: "1d",
      event_archive_max_duration: "1m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-06-12 08:42:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    far_expired_edge =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-09 05:15:00Z])

    fresh_tail =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-12 08:15:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    assert :ok = Cleaner.clear_retention_catalog_cache(volume)

    report = cleanup_with_report(config, now_ms, retention_filesystem_fallback_enabled: false)

    refute File.exists?(Path.dirname(far_expired_edge))
    assert File.exists?(fresh_tail)

    assert %{deleted_dirs: 1, deleted_hours: 1} = report
    assert report.camera_workset_load_count >= 1
    assert report.workset_loaded_full == 0
    assert report.workset_loaded_requested_hours >= 1

    negative_hours = retention_catalog_negative_workset_hours(volume, camera.name)
    workset_hours = retention_catalog_camera_workset_all_hours(volume, camera.name)

    assert negative_hours != []
    assert Enum.all?(negative_hours, &(&1 not in workset_hours))
  end

  test "requested retention edge hours fall back to hidx when CameraIndex is stale", %{
    dvr_root: dvr_root
  } do
    with_license_features(["event_archive_retention"])

    volume = %Volume{
      id: "event-summary-edge-hidx",
      root: Path.join(dvr_root, "event-summary-edge-hidx")
    }

    camera = %Camera{
      name: "cam-event-summary-edge-hidx",
      source: "rtsp://example.invalid/stream",
      retention_days: "64h",
      event_archive_retention_enabled: true,
      event_archive_max_age: "1d",
      event_archive_max_duration: "1m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-06-12 08:42:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-09 05:15:00Z])

    retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-12 08:15:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    assert :ok = CameraIndex.delete_camera(volume, camera.name)
    assert :ok = Cleaner.clear_retention_catalog_cache(volume)

    report = cleanup_with_report(config, now_ms, retention_filesystem_fallback_enabled: false)

    refute File.exists?(Path.dirname(expired))
    assert File.exists?(retained)

    assert %{deleted_dirs: 1, deleted_hours: 1} = report
    assert report.camera_workset_load_count >= 1
    assert report.workset_loaded_requested_hours >= 1

    assert retention_catalog_camera_workset_hours(volume, camera.name) == ["2026/06/12/08"]
    assert "2026/06/09/05" not in retention_catalog_negative_workset_hours(volume, camera.name)
  end

  test "requested retention edge hours prefer HourIndexCache actual state before stale indexes",
       %{
         dvr_root: dvr_root
       } do
    with_license_features(["event_archive_retention"])

    volume = %Volume{
      id: "event-summary-edge-cache-state",
      root: Path.join(dvr_root, "event-summary-edge-cache-state")
    }

    camera = %Camera{
      name: "cam-event-summary-edge-cache-state",
      source: "rtsp://example.invalid/stream",
      retention_days: "64h",
      event_archive_retention_enabled: true,
      event_archive_max_age: "1d",
      event_archive_max_duration: "1m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-06-12 08:42:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-09 05:15:00Z])

    retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-12 08:15:00Z])

    expired_hour_path = Path.dirname(expired)

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    expired_hour_index =
      hour_summary(
        1,
        File.stat!(expired).size,
        DateTime.to_unix(~U[2026-06-09 05:15:00Z], :millisecond)
      )

    assert :ok =
             HourIndexCache.put_latest(volume.id, expired_hour_path, expired_hour_index,
               camera: camera.name,
               hour_key: "2026/06/09/05",
               io_volume: volume
             )

    assert :ok = CameraIndex.delete_camera(volume, camera.name)

    expired_hour_path
    |> Path.join(".hour_index*")
    |> Path.wildcard()
    |> Enum.each(&File.rm!/1)

    assert :ok = Cleaner.clear_retention_catalog_cache(volume)

    report = cleanup_with_report(config, now_ms, retention_filesystem_fallback_enabled: false)

    refute File.exists?(expired_hour_path)
    assert File.exists?(retained)

    assert %{deleted_dirs: 1, deleted_hours: 1} = report
    assert report.camera_workset_load_count >= 1
    assert report.workset_loaded_requested_hours >= 1

    assert retention_catalog_camera_workset_hours(volume, camera.name) == ["2026/06/12/08"]
    assert "2026/06/09/05" not in retention_catalog_negative_workset_hours(volume, camera.name)
  end

  test "requested retention edge hours clear negative cache when actual state appears", %{
    dvr_root: dvr_root
  } do
    with_license_features(["event_archive_retention"])

    volume = %Volume{
      id: "event-summary-edge-negative-cache",
      root: Path.join(dvr_root, "event-summary-edge-negative-cache")
    }

    camera = %Camera{
      name: "cam-event-summary-edge-negative-cache",
      source: "rtsp://example.invalid/stream",
      retention_days: "64h",
      event_archive_retention_enabled: true,
      event_archive_max_age: "1d",
      event_archive_max_duration: "1m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-06-12 08:42:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-09 05:15:00Z])

    retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-06-12 08:15:00Z])

    expired_hour_path = Path.dirname(expired)

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    expired_hour_index =
      hour_summary(
        1,
        File.stat!(expired).size,
        DateTime.to_unix(~U[2026-06-09 05:15:00Z], :millisecond)
      )

    assert :ok = CameraIndex.delete_camera(volume, camera.name)
    assert :ok = Cleaner.clear_retention_catalog_cache(volume)
    put_retention_catalog_negative_workset_hour(volume, camera.name, "2026/06/09/05")

    assert :ok =
             HourIndexCache.put_latest(volume.id, expired_hour_path, expired_hour_index,
               camera: camera.name,
               hour_key: "2026/06/09/05",
               io_volume: volume
             )

    expired_hour_path
    |> Path.join(".hour_index*")
    |> Path.wildcard()
    |> Enum.each(&File.rm!/1)

    report = cleanup_with_report(config, now_ms, retention_filesystem_fallback_enabled: false)

    refute File.exists?(expired_hour_path)
    assert File.exists?(retained)

    assert %{deleted_dirs: 1, deleted_hours: 1} = report
    assert report.workset_loaded_requested_hours >= 1
    assert "2026/06/09/05" not in retention_catalog_negative_workset_hours(volume, camera.name)
  end

  test "warms retention catalog camera worksets from indexes before cleanup", %{
    dvr_root: dvr_root
  } do
    old_catalog_ttl = Application.get_env(:sesame_dvr, :retention_catalog_cache_ttl_ms)
    old_camera_ttl = Application.get_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms)

    Application.put_env(:sesame_dvr, :retention_catalog_cache_ttl_ms, 300_000)
    Application.put_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms, 300_000)

    on_exit(fn ->
      restore_app_env(:retention_catalog_cache_ttl_ms, old_catalog_ttl)
      restore_app_env(:retention_catalog_camera_cache_ttl_ms, old_camera_ttl)
    end)

    volume = %Volume{id: "archive-warmup", root: Path.join(dvr_root, "volume-warmup")}

    cameras =
      for idx <- 1..2 do
        %Camera{
          name: "cam-warmup-#{idx}",
          source: "rtsp://example.invalid/#{idx}",
          retention_days: "180m"
        }
      end

    config = storage_config(volume, cameras)
    segments_root = Path.join(volume.root, "segments")

    Enum.each(cameras, fn camera ->
      _tail = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])
      _middle = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:31:00Z])
      _head = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 11:31:00Z])
    end)

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    assert :ok = Cleaner.clear_retention_catalog_cache(volume)
    assert retention_catalog_known_camera_cache_names(volume) == []
    assert retention_catalog_camera_workset_names(volume) == []

    report = Cleaner.warm_retention_catalog_cache(config, max_concurrency: 2)

    assert %{
             enabled: true,
             volumes: 1,
             volumeErrors: 0,
             cameras: 2,
             loadedCameras: 2,
             failedCameras: 0
           } = report

    assert report.hours == 4

    assert retention_catalog_known_camera_cache_names(volume) ==
             Enum.map(cameras, & &1.name)

    assert retention_catalog_camera_workset_names(volume) ==
             Enum.map(cameras, & &1.name)

    Enum.each(cameras, fn camera ->
      assert retention_catalog_camera_workset_hours(volume, camera.name) ==
               ["2026/04/27/09", "2026/04/27/11"]
    end)

    stats = Cleaner.retention_catalog_cache_stats()
    assert stats.loadOk >= 2
    assert stats.knownCameraEntries >= 2
    assert stats.cameraEntries >= 2
  end

  test "limits retention catalog cache bytes by pruning changed hour entries", %{
    dvr_root: dvr_root
  } do
    old_catalog_ttl = Application.get_env(:sesame_dvr, :retention_catalog_cache_ttl_ms)
    old_camera_ttl = Application.get_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms)
    old_max_bytes = Application.get_env(:sesame_dvr, :retention_catalog_cache_max_bytes)
    old_prune_batch = Application.get_env(:sesame_dvr, :retention_catalog_cache_prune_batch)
    old_env_max = System.get_env("SESAME_DVR_RETENTION_CATALOG_CACHE_MAX_BYTES")

    Application.put_env(:sesame_dvr, :retention_catalog_cache_ttl_ms, 300_000)
    Application.put_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms, 300_000)
    Application.put_env(:sesame_dvr, :retention_catalog_cache_max_bytes, 1_000_000_000)
    Application.put_env(:sesame_dvr, :retention_catalog_cache_prune_batch, 10)
    System.put_env("SESAME_DVR_RETENTION_CATALOG_CACHE_MAX_BYTES", "1")

    on_exit(fn ->
      restore_app_env(:retention_catalog_cache_ttl_ms, old_catalog_ttl)
      restore_app_env(:retention_catalog_camera_cache_ttl_ms, old_camera_ttl)
      restore_app_env(:retention_catalog_cache_max_bytes, old_max_bytes)
      restore_app_env(:retention_catalog_cache_prune_batch, old_prune_batch)
      restore_env("SESAME_DVR_RETENTION_CATALOG_CACHE_MAX_BYTES", old_env_max)
    end)

    volume = %Volume{id: "archive-cache-limit", root: Path.join(dvr_root, "volume-cache-limit")}

    camera = %Camera{
      name: "cam-cache-limit",
      source: "rtsp://example.invalid/stream",
      retention_days: "180m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])

    retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    report = cleanup_with_report(config, now_ms)

    assert %{changed_hours: 1, deleted_files: 1, deleted_hours: 0} = report
    refute File.exists?(expired)
    assert File.exists?(retained)

    assert retention_catalog_known_camera_cache_names(volume) == [camera.name]
    assert retention_catalog_hour_cache_names(volume) == []
  end

  test "uses hour index size estimate when deleting an expired multi-volume hour", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-index-size",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.01
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])

    expired_preview = write_adjacent_preview(expired, "jpg")

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    assert {:ok, %{hours: preview_hours}} = PreviewCameraIndex.load(volume, camera.name)
    assert Map.has_key?(preview_hours, "2026/04/27/10")

    report = cleanup_with_report(config, now_ms)

    refute File.exists?(expired)
    refute File.exists?(expired_preview)

    assert %{
             deleted_dirs: 1,
             deleted_hours: 1,
             deleted_bytes: 16,
             deleted_bytes_unknown_dirs: 0
           } = report

    assert %{deletedBytes: 16} = DiskFlowMetrics.counters()

    assert {:ok, %{hours: preview_hours}} = PreviewCameraIndex.load(volume, camera.name)
    refute Map.has_key?(preview_hours, "2026/04/27/10")
  end

  test "passes catalog hour size estimate to async delete queue", %{dvr_root: dvr_root} do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-async-index-size",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.01
    }

    config = storage_config(volume, [camera])
    put_store_config(config)
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    report =
      cleanup_with_report(config, now_ms,
        retention_delete_mode: :async,
        retention_index_flush_mode: :async
      )

    assert File.exists?(expired)

    assert %{
             deleted_dirs: 1,
             deleted_hours: 0,
             deleted_bytes: 16,
             deleted_bytes_unknown_dirs: 0
           } = report

    assert %{deletedBytes: 0, retentionLogicalDeletedBytes: 16} = DiskFlowMetrics.counters()

    assert :ok = DeleteQueue.flush()
    assert :ok = CameraIndexMaterializer.flush()
    refute File.exists?(expired)
    assert %{deletedBytes: 16, retentionLogicalDeletedBytes: 16} = DiskFlowMetrics.counters()

    assert {:ok, %{hours: hours_after_flush, deleted_hours: deleted_hours}} =
             CameraIndex.load(volume, camera.name, validate_loaded_placements: false)

    refute Map.has_key?(hours_after_flush, "2026/04/27/10")
    assert "2026/04/27/10" in deleted_hours
  end

  test "async retention tombstones indexed hour even when physical dir is already missing", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-missing-dir", root: Path.join(dvr_root, "volume-missing-dir")}

    camera = %Camera{
      name: "cam-async-missing-dir",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.01
    }

    config = storage_config(volume, [camera])
    put_store_config(config)
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])

    hour_path = Path.dirname(expired)

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    File.rm_rf!(hour_path)

    before_delete = DeleteQueue.stats()

    report =
      cleanup_with_report(config, now_ms,
        retention_delete_mode: :async,
        retention_index_flush_mode: :async
      )

    assert %{deleted_dirs: 1, deleted_hours: 0} = report

    assert {:ok, %{hours: hours_before_flush}} =
             CameraIndex.load(volume, camera.name, validate_loaded_placements: false)

    assert Map.has_key?(hours_before_flush, "2026/04/27/10")

    assert :ok = DeleteQueue.flush()
    after_delete = DeleteQueue.stats()
    assert after_delete.deletedDirs > before_delete.deletedDirs
    assert after_delete.missingDirIndexEnqueues > before_delete.missingDirIndexEnqueues

    assert :ok = CameraIndexMaterializer.flush()

    assert {:ok, %{hours: hours_after_flush, deleted_hours: deleted_hours}} =
             CameraIndex.load(volume, camera.name, validate_loaded_placements: false)

    refute Map.has_key?(hours_after_flush, "2026/04/27/10")
    assert "2026/04/27/10" in deleted_hours
  end

  test "does not replan pending async hour before physical delete feedback", %{
    dvr_root: dvr_root
  } do
    old_catalog_ttl = Application.get_env(:sesame_dvr, :retention_catalog_cache_ttl_ms)
    old_camera_ttl = Application.get_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms)

    Application.put_env(:sesame_dvr, :retention_catalog_cache_ttl_ms, 300_000)
    Application.put_env(:sesame_dvr, :retention_catalog_camera_cache_ttl_ms, 300_000)

    on_exit(fn ->
      restore_app_env(:retention_catalog_cache_ttl_ms, old_catalog_ttl)
      restore_app_env(:retention_catalog_camera_cache_ttl_ms, old_camera_ttl)
    end)

    volume = %Volume{id: "archive-async", root: Path.join(dvr_root, "volume-async")}

    camera = %Camera{
      name: "cam-async-logical-delete",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.01
    }

    config = storage_config(volume, [camera])
    put_store_config(config)
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    first =
      cleanup_with_report(config, now_ms,
        retention_delete_mode: :async,
        retention_index_flush_mode: :async
      )

    assert %{deleted_dirs: 1, deleted_hours: 0} = first
    assert File.exists?(expired)

    assert {:ok, %{hours: hours}} =
             CameraIndex.load(volume, camera.name, validate_loaded_placements: false)

    assert Map.has_key?(hours, "2026/04/27/10")

    second =
      cleanup_with_report(config, now_ms,
        retention_delete_mode: :async,
        retention_index_flush_mode: :async
      )

    assert %{deleted_dirs: 0, deleted_hours: 0} = second

    assert :ok = IndexMutationQueue.flush()
    assert :ok = CameraIndexMaterializer.flush()

    assert {:ok, %{hours: hours}} =
             CameraIndex.load(volume, camera.name, validate_loaded_placements: false)

    assert Map.has_key?(hours, "2026/04/27/10")

    assert :ok = DeleteQueue.flush()
    assert :ok = CameraIndexMaterializer.flush()
    refute File.exists?(expired)

    assert {:ok, %{hours: hours}} =
             CameraIndex.load(volume, camera.name, validate_loaded_placements: false)

    refute Map.has_key?(hours, "2026/04/27/10")
  end

  test "camera index upsert stats distinguish new and updated hours", %{dvr_root: dvr_root} do
    volume = %Volume{id: "archive-upsert-stats", root: Path.join(dvr_root, "volume-upsert")}
    camera_name = "cam-upsert-stats"
    segments_root = Path.join(volume.root, "segments")

    first = write_archive_fmp4_segment(segments_root, camera_name, ~U[2026-04-27 10:00:00Z])
    second = write_archive_fmp4_segment(segments_root, camera_name, ~U[2026-04-27 11:00:00Z])

    first_update = hour_update(camera_name, "2026/04/27/10", Path.dirname(first))
    second_update = hour_update(camera_name, "2026/04/27/11", Path.dirname(second))

    assert {:ok, %{stats: %{added_hours: 1, updated_hours: 0, upserted_hours: 1}}} =
             CameraIndex.upsert_hours_with_stats(volume, [first_update])

    assert {:ok, %{stats: %{added_hours: 1, updated_hours: 1, upserted_hours: 2}}} =
             CameraIndex.upsert_hours_with_stats(volume, [first_update, second_update])

    assert {:ok, %{hours: hours}} =
             CameraIndex.load(volume, camera_name, validate_loaded_placements: false)

    assert [%{summary: %{ranges: ranges}} = placement] = Map.fetch!(hours, "2026/04/27/10")
    assert is_list(ranges)
    refute Map.has_key?(placement, :ranges)
  end

  test "camera index diagnostics count volume index summaries", %{dvr_root: dvr_root} do
    volume = %Volume{id: "archive-diagnostics", root: Path.join(dvr_root, "volume-diagnostics")}
    camera = %Camera{name: "cam-diagnostics", source: "rtsp://example.invalid/stream"}
    segments_root = Path.join(volume.root, "segments")

    write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])
    write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 11:00:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    assert %{
             source: "volume_index_summaries",
             status: "ok",
             volumes: 1,
             loadedVolumes: 1,
             cameraCount: 1,
             totalHours: 2
           } = Diagnostics.camera_index_totals(storage_config(volume, [camera]))
  end

  test "short multi-volume retention trusts hour index and avoids filesystem scan", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-stale-hour-index",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.01
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 12:20:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    expired_after_index =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 12:01:00Z])

    cleanup(config, now_ms)

    assert File.exists?(expired_after_index)
    assert File.exists?(retained)

    assert {:ok, %{segments: [%{filename: filename}]}} = HourIndex.load(Path.dirname(retained))
    assert filename == Path.basename(retained)

    assert {:ok, _index} =
             HourIndex.rebuild(camera.name, "2026/04/27/12", Path.dirname(retained),
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume)
             )

    cleanup(config, now_ms)

    refute File.exists?(expired_after_index)
    assert File.exists?(retained)
  end

  test "retention trusts stale hour index entries instead of validating every file", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-stale-index-entry",
      source: "rtsp://example.invalid/stream",
      retention_days: "180m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])

    retained =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:31:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    File.rm!(expired)

    report =
      cleanup_with_report(config, now_ms,
        retention_delete_mode: :async,
        retention_index_flush_mode: :async
      )

    assert %{deleted_files: 1, deleted_segments: 1, changed_hours: 1} = report
    assert File.exists?(retained)

    assert :ok = IndexMutationQueue.flush()
    assert :ok = CameraIndexMaterializer.flush()

    assert {:ok, %{hours: hours}} =
             CameraIndex.load(volume, camera.name, validate_loaded_placements: false)

    assert [%{summary: %{count: 1, ranges: ranges}} = placement] =
             Map.fetch!(hours, "2026/04/27/09")

    assert is_list(ranges)
    refute Map.has_key?(placement, :ranges)
  end

  test "multi-volume retention scans filesystem by default and honors disabled override", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-no-catalog-fallback",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.01
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])

    cleanup(config, now_ms, retention_filesystem_fallback_enabled: false)

    assert File.exists?(expired)

    cleanup(config, now_ms)

    refute File.exists?(expired)
  end

  test "directory delete queue budget limits async dir enqueue per tick", %{
    dvr_root: dvr_root
  } do
    old_limit = Application.get_env(:sesame_dvr, :retention_directory_delete_queue_limit)

    old_dirs = Application.get_env(:sesame_dvr, :retention_max_expired_dirs_per_camera)

    Application.put_env(:sesame_dvr, :retention_directory_delete_queue_limit, 1)
    Application.put_env(:sesame_dvr, :retention_max_expired_dirs_per_camera, 100)

    on_exit(fn ->
      restore_app_env(:retention_directory_delete_queue_limit, old_limit)
      restore_app_env(:retention_max_expired_dirs_per_camera, old_dirs)
      DeleteQueue.flush()
    end)

    volume_a = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    volume_b = %Volume{id: "archive-b", root: Path.join(dvr_root, "volume-b")}

    camera = %Camera{
      name: "cam-fallback-budget",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.01
    }

    config = %Config{
      dvr_root: dvr_root,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume_a, volume_b],
        write_policy: %WritePolicy{type: "round_robin"}
      }
    }

    put_store_config(config)

    for volume <- [volume_a, volume_b] do
      segments_root = Path.join(volume.root, "segments")
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:00:00Z])
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])
    end

    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    before_stats = DeleteQueue.stats()

    report =
      cleanup_with_report(config, now_ms,
        retention_delete_mode: :async,
        retention_index_flush_mode: :async
      )

    after_stats = DeleteQueue.stats()

    assert report.deleted_dirs == 1
    assert report.directory_enqueue_limited > 0
    assert report.budget_exhausted > 0
    assert after_stats.enqueuedDirs - before_stats.enqueuedDirs == 1
  end

  test "directory delete queue budget also limits catalog-planned dirs with fallback disabled", %{
    dvr_root: dvr_root
  } do
    old_limit = Application.get_env(:sesame_dvr, :retention_directory_delete_queue_limit)
    old_dirs = Application.get_env(:sesame_dvr, :retention_max_expired_dirs_per_camera)

    Application.put_env(:sesame_dvr, :retention_directory_delete_queue_limit, 1)
    Application.put_env(:sesame_dvr, :retention_max_expired_dirs_per_camera, 100)

    on_exit(fn ->
      restore_app_env(:retention_directory_delete_queue_limit, old_limit)
      restore_app_env(:retention_max_expired_dirs_per_camera, old_dirs)
      DeleteQueue.flush()
    end)

    volume_a = %Volume{id: "catalog-a", root: Path.join(dvr_root, "catalog-a")}
    volume_b = %Volume{id: "catalog-b", root: Path.join(dvr_root, "catalog-b")}

    camera = %Camera{
      name: "cam-catalog-budget",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.01
    }

    config = %Config{
      dvr_root: dvr_root,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume_a, volume_b],
        write_policy: %WritePolicy{type: "round_robin"}
      }
    }

    put_store_config(config)

    for volume <- [volume_a, volume_b] do
      segments_root = Path.join(volume.root, "segments")
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 11:00:00Z])
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 12:20:00Z])
      assert {:ok, _index} = VolumeIndex.rebuild(volume)
    end

    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    before_stats = DeleteQueue.stats()

    report =
      cleanup_with_report(config, now_ms,
        retention_delete_mode: :async,
        retention_index_flush_mode: :async,
        retention_filesystem_fallback_enabled: false
      )

    after_stats = DeleteQueue.stats()

    assert report.filesystem_fallback_count == 0
    assert report.deleted_dirs == 1
    assert report.directory_enqueue_limited > 0
    assert report.budget_exhausted > 0
    assert after_stats.enqueuedDirs - before_stats.enqueuedDirs == 1
  end

  test "queues catalog repair instead of scanning filesystem when catalog misses a camera", %{
    dvr_root: dvr_root
  } do
    old_enqueue_fun = Application.get_env(:sesame_dvr, :storage_catalog_repair_enqueue_fun)

    test_pid = self()

    Application.put_env(:sesame_dvr, :storage_catalog_repair_enqueue_fun, fn volume,
                                                                             camera_name,
                                                                             opts ->
      send(test_pid, {:catalog_repair_enqueued, volume.id, camera_name, opts})
      {:ok, :queued}
    end)

    on_exit(fn ->
      restore_app_env(:storage_catalog_repair_enqueue_fun, old_enqueue_fun)
    end)

    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-missing-volume-index",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.01
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])

    assert {:ok, _camera_index} = CameraIndex.rebuild(volume, camera.name)
    assert {:ok, _volume_index} = VolumeIndex.save(volume, %{cameras: %{}})

    # This test isolates the catalog-repair path. Production defaults allow filesystem
    # fallback to recover cleanup, so keep it explicitly disabled here.
    report =
      Cleaner.cleanup_with_report(config, now_ms,
        retention_catalog_lookup_enabled: true,
        retention_filesystem_fallback_enabled: false
      )

    assert File.exists?(expired)
    assert %{deleted_files: 0, deleted_segments: 0, deleted_hours: 0} = report

    assert_receive {:catalog_repair_enqueued, "archive-a", "cam-missing-volume-index",
                    [reason: :missing_retention_catalog_camera]}
  end

  test "catalog repair restores volume index from an existing camera index", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    camera = %Camera{name: "cam-repair-index", source: "rtsp://example.invalid/stream"}
    segments_root = Path.join(volume.root, "segments")

    _segment = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])

    assert {:ok, _camera_index} = CameraIndex.rebuild(volume, camera.name)
    assert {:ok, _volume_index} = VolumeIndex.save(volume, %{cameras: %{}})

    assert {:ok, %{source: "camera_index", hours: 1, segments: 1}} =
             CatalogRepairQueue.repair(volume, camera.name)

    assert {:ok, %{cameras: cameras}} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 1} = Map.fetch!(cameras, camera.name)
  end

  test "catalog repair can rebuild a missing camera index from files", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    camera = %Camera{name: "cam-repair-files", source: "rtsp://example.invalid/stream"}
    segments_root = Path.join(volume.root, "segments")

    _segment = write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 10:00:00Z])

    assert {:ok, _volume_index} = VolumeIndex.save(volume, %{cameras: %{}})

    assert {:ok, %{source: "rebuild", hours: 1, segments: 1}} =
             CatalogRepairQueue.repair(volume, camera.name)

    assert {:ok, %{hours: camera_hours}} = CameraIndex.load(volume, camera.name)
    assert Map.has_key?(camera_hours, "2026/04/27/10")

    assert {:ok, %{cameras: cameras}} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 1} = Map.fetch!(cameras, camera.name)
  end

  test "does not delete from stale volume summary without camera index", %{
    dvr_root: dvr_root
  } do
    old_enqueue_fun = Application.get_env(:sesame_dvr, :storage_catalog_repair_enqueue_fun)
    test_pid = self()

    Application.put_env(:sesame_dvr, :storage_catalog_repair_enqueue_fun, fn volume,
                                                                             camera_name,
                                                                             opts ->
      send(test_pid, {:catalog_repair_enqueued, volume.id, camera_name, opts})
      :ok
    end)

    on_exit(fn ->
      restore_app_env(:storage_catalog_repair_enqueue_fun, old_enqueue_fun)
    end)

    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-summary-retention",
      source: "rtsp://example.invalid/stream",
      retention_days: "120m"
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    expired =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:00:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    assert :ok = CameraIndex.delete_camera(volume, camera.name)

    # Keep filesystem fallback off so stale summary data cannot be "fixed" by a scan
    # while this test verifies that missing camera indexes queue catalog repair.
    report =
      cleanup_with_report(config, now_ms, retention_filesystem_fallback_enabled: false)

    assert File.exists?(expired)
    assert %{deleted_dirs: 0, deleted_hours: 0, hour_dir_lookup_count: 1} = report

    assert_receive {:catalog_repair_enqueued, "archive-a", "cam-summary-retention",
                    [reason: :missing_retention_catalog_camera]}
  end

  test "keeps expired multi-volume hour while writer has an active segment there", %{
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}

    camera = %Camera{
      name: "cam-active-write",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125
    }

    config = storage_config(volume, [camera])
    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)
    segments_root = Path.join(volume.root, "segments")

    active =
      write_archive_fmp4_segment(segments_root, camera.name, ~U[2026-04-27 09:29:00Z])

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    cleanup(config, now_ms,
      active_writes: [
        %{
          cameraName: camera.name,
          volumeId: volume.id,
          path: active,
          running: true
        }
      ]
    )

    assert File.exists?(active)
    assert {:ok, %{hours: hours}} = CameraIndex.load(volume, camera.name)
    assert Map.has_key?(hours, "2026/04/27/09")

    cleanup(config, now_ms, active_writes: [])

    refute File.exists?(active)
  end

  test "limits expired file deletions per camera and resumes on the next cleanup", %{
    dvr_root: dvr_root
  } do
    old_files = Application.get_env(:sesame_dvr, :retention_max_expired_files_per_camera)
    old_dirs = Application.get_env(:sesame_dvr, :retention_max_expired_dirs_per_camera)

    Application.put_env(:sesame_dvr, :retention_max_expired_files_per_camera, 2)
    Application.put_env(:sesame_dvr, :retention_max_expired_dirs_per_camera, 100)

    on_exit(fn ->
      restore_app_env(:retention_max_expired_files_per_camera, old_files)
      restore_app_env(:retention_max_expired_dirs_per_camera, old_dirs)
    end)

    camera = %Camera{
      name: "cam-budget",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125
    }

    now = ~N[2026-04-27 12:30:00]
    now_ms = unix_ms!(now)

    expired_a = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:29:00])
    expired_b = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:29:04])
    expired_c = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:29:08])
    retained = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:31:00])

    Cleaner.cleanup(dvr_root, [camera], now_ms)

    refute File.exists?(expired_a)
    refute File.exists?(expired_b)
    assert File.exists?(expired_c)
    assert File.exists?(retained)

    Cleaner.cleanup(dvr_root, [camera], now_ms)

    refute File.exists?(expired_c)
    assert File.exists?(retained)
  end

  test "reads expired file budget from runtime environment", %{dvr_root: dvr_root} do
    old_app_files = Application.get_env(:sesame_dvr, :retention_max_expired_files_per_camera)
    old_env_files = System.get_env("SESAME_DVR_RETENTION_MAX_EXPIRED_FILES_PER_CAMERA")

    Application.put_env(:sesame_dvr, :retention_max_expired_files_per_camera, 100)
    System.put_env("SESAME_DVR_RETENTION_MAX_EXPIRED_FILES_PER_CAMERA", "1")

    on_exit(fn ->
      restore_app_env(:retention_max_expired_files_per_camera, old_app_files)
      restore_env("SESAME_DVR_RETENTION_MAX_EXPIRED_FILES_PER_CAMERA", old_env_files)
    end)

    camera = %Camera{
      name: "cam-env-budget",
      source: "rtsp://example.invalid/stream",
      retention_days: 0.125
    }

    now_ms = unix_ms!(~N[2026-04-27 12:30:00])

    expired_a = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:29:00])
    expired_b = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:29:04])
    retained = write_segment(dvr_root, camera.name, ~N[2026-04-27 09:31:00])

    Cleaner.cleanup(dvr_root, [camera], now_ms)

    refute File.exists?(expired_a)
    assert File.exists?(expired_b)
    assert File.exists?(retained)
  end

  defp write_segment(dvr_root, camera_name, naive) do
    day_dir = [
      pad(naive.year, 4),
      pad(naive.month),
      pad(naive.day)
    ]

    hour_dir = naive.hour |> Integer.to_string() |> String.pad_leading(2, "0")
    segment_dir = Path.join([dvr_root, camera_name | day_dir] ++ [hour_dir])

    File.mkdir_p!(segment_dir)

    segment_path = Path.join(segment_dir, segment_filename(naive))
    File.write!(segment_path, "segment")
    segment_path
  end

  defp segment_filename(naive) do
    "#{unix_ms!(naive)}.fmp4"
  end

  defp write_preview(dvr_root, camera_name, naive, extension \\ "mp4") do
    day_dir = Date.to_iso8601(NaiveDateTime.to_date(naive))
    hour_dir = naive.hour |> Integer.to_string() |> String.pad_leading(2, "0")
    preview_dir = Path.join([dvr_root, camera_name, day_dir, hour_dir])

    File.mkdir_p!(preview_dir)

    preview_path = Path.join(preview_dir, preview_filename(naive, extension))
    File.write!(preview_path, "preview")
    preview_path
  end

  defp write_archive_fmp4_segment(dvr_root, camera_name, %DateTime{} = datetime) do
    segment_dir =
      Path.join([
        dvr_root,
        camera_name,
        pad(datetime.year, 4),
        pad(datetime.month),
        pad(datetime.day),
        pad(datetime.hour)
      ])

    File.mkdir_p!(segment_dir)

    segment_path = Path.join(segment_dir, "#{DateTime.to_unix(datetime, :millisecond)}.fmp4")
    File.write!(segment_path, "ftypmoovmoofmdat")
    segment_path
  end

  defp hour_summary(count, bytes, latest_ms) do
    from_ms = latest_ms - max(count - 1, 0) * 4_000

    %{
      generation: System.unique_integer([:positive]),
      folder_fingerprint: %{entries: count},
      summary: %{
        count: count,
        bytes: bytes,
        from_unix_ms: from_ms,
        to_unix_ms: latest_ms,
        ranges: [%{from_unix_ms: from_ms, to_unix_ms: latest_ms, count: count}]
      }
    }
  end

  defp write_adjacent_preview(segment_path, extension) do
    preview_dir = Path.join(Path.dirname(segment_path), ".previews")
    File.mkdir_p!(preview_dir)

    preview_path =
      Path.join(preview_dir, "#{Path.basename(segment_path, ".fmp4")}_preview.#{extension}")

    File.write!(preview_path, "preview")
    preview_path
  end

  defp storage_config(%Volume{} = volume, cameras) do
    %Config{
      dvr_root: Path.dirname(volume.root),
      cameras: cameras,
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }
  end

  defp put_store_config(%Config{} = config) do
    old_public = :persistent_term.get({Store, :public_config}, :__missing__)
    old_indexed = :persistent_term.get({Store, :indexed_config}, :__missing__)
    old_store_state = replace_store_config(config)

    old_refresh =
      Application.get_env(:sesame_dvr, :retention_delete_queue_volume_refresh_interval_ms)

    :persistent_term.put({Store, :public_config}, config)
    Application.put_env(:sesame_dvr, :retention_delete_queue_volume_refresh_interval_ms, 0)
    old_delete_queue_state = replace_delete_queue_volume_roots(config)

    on_exit(fn ->
      restore_delete_queue_volume_roots(old_delete_queue_state)
      restore_store_config(old_store_state)
      restore_persistent_term({Store, :public_config}, old_public)
      restore_persistent_term({Store, :indexed_config}, old_indexed)
      restore_app_env(:retention_delete_queue_volume_refresh_interval_ms, old_refresh)
    end)
  end

  defp replace_store_config(%Config{} = config) do
    case Process.whereis(Store) do
      nil ->
        nil

      pid ->
        old = :sys.get_state(pid)
        :sys.replace_state(pid, fn _state -> config end)
        {pid, old}
    end
  end

  defp restore_store_config({pid, old}) when is_pid(pid) do
    if Process.alive?(pid) do
      :sys.replace_state(pid, fn _state -> old end)
    end
  end

  defp restore_store_config(_old), do: :ok

  defp replace_delete_queue_volume_roots(%Config{} = config) do
    roots =
      config
      |> Config.storage_volumes()
      |> Enum.map(&{&1.id, Path.expand(&1.root)})

    case Process.whereis(DeleteQueue) do
      nil ->
        nil

      pid ->
        old =
          pid
          |> :sys.get_state()
          |> Map.take([:volume_roots, :volume_roots_refreshed_ms, :volume_refresh_interval_ms])

        :sys.replace_state(pid, fn state ->
          %{
            state
            | volume_roots: roots,
              volume_roots_refreshed_ms: System.monotonic_time(:millisecond),
              volume_refresh_interval_ms: 0
          }
        end)

        {pid, old}
    end
  end

  defp restore_delete_queue_volume_roots({pid, old}) when is_pid(pid) and is_map(old) do
    if Process.alive?(pid) do
      :sys.replace_state(pid, fn state -> Map.merge(state, old) end)
    end
  end

  defp restore_delete_queue_volume_roots(_old), do: :ok

  defp restore_persistent_term(key, :__missing__), do: :persistent_term.erase(key)
  defp restore_persistent_term(key, value), do: :persistent_term.put(key, value)

  defp cleanup_with_report(%Config{} = config, now_ms, opts \\ []) do
    Cleaner.cleanup_with_report(config, now_ms, deterministic_volume_status_opts(opts))
  end

  defp cleanup(%Config{} = config, now_ms, opts \\ []) do
    Cleaner.cleanup(config, now_ms, deterministic_volume_status_opts(opts))
  end

  defp deterministic_volume_status_opts(opts) do
    Keyword.put_new(opts, :df, &low_usage_df/1)
  end

  defp low_usage_df(_root) do
    {:ok, %{availableBytes: 800, usedBytes: 200, totalBytes: 1_000, usedPercent: 20}}
  end

  defp hour_update(camera_name, hour_key, hour_path) do
    assert {:ok, hour_index} = HourIndex.ensure(camera_name, hour_key, hour_path)

    %{
      camera: camera_name,
      hour_key: hour_key,
      hour_path: hour_path,
      hour_index: hour_index
    }
  end

  defp preview_filename(naive, extension) do
    date = pad(naive.year, 4) <> pad(naive.month) <> pad(naive.day)
    time = pad(naive.hour) <> pad(naive.minute)
    "#{date}_#{time}_preview.#{extension}"
  end

  defp unix_ms!(naive) do
    {:ok, unix} = Timestamps.local_naive_to_unix(naive)
    unix * 1_000
  end

  defp pad(value, size \\ 2) do
    value
    |> Integer.to_string()
    |> String.pad_leading(size, "0")
  end

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)
  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp retention_catalog_hour_cache_names(%Volume{} = volume) do
    key = {volume.id, volume.root}

    case :ets.whereis(:sesame_dvr_retention_catalog_cache) do
      :undefined ->
        []

      table ->
        changed_names =
          table
          |> :ets.match({{:changed_hours, key, :"$1"}, :_})
          |> Enum.map(fn [camera_name] -> camera_name end)

        legacy_names =
          table
          |> :ets.match_object({{:hour, key, :_, :_}, :_})
          |> Enum.map(fn {{:hour, ^key, camera_name, _hour_key}, _entry} -> camera_name end)

        (changed_names ++ legacy_names)
        |> Enum.uniq()
        |> Enum.sort()
    end
  end

  defp retention_catalog_camera_workset_names(%Volume{} = volume) do
    key = {volume.id, volume.root}

    case :ets.whereis(:sesame_dvr_retention_catalog_cache) do
      :undefined ->
        []

      table ->
        table
        |> :ets.match({{:camera, key, :"$1"}, :_})
        |> Enum.map(fn [camera_name] -> camera_name end)
        |> Enum.sort()
    end
  end

  defp retention_catalog_camera_workset_hours(%Volume{} = volume, camera_name) do
    key = {volume.id, volume.root}

    case :ets.whereis(:sesame_dvr_retention_catalog_cache) do
      :undefined ->
        []

      table ->
        case :ets.lookup(table, {:camera, key, camera_name}) do
          [{{:camera, ^key, ^camera_name}, {:hours, _loaded_at_ms, hours}}] when is_map(hours) ->
            hours |> non_empty_workset_hour_keys()

          [{{:camera, ^key, ^camera_name}, {:hours, _loaded_at_ms, _expires_at_ms, hours}}]
          when is_map(hours) ->
            hours |> non_empty_workset_hour_keys()

          _missing ->
            []
        end
    end
  end

  defp retention_catalog_camera_workset_all_hours(%Volume{} = volume, camera_name) do
    key = {volume.id, volume.root}

    case :ets.whereis(:sesame_dvr_retention_catalog_cache) do
      :undefined ->
        []

      table ->
        case :ets.lookup(table, {:camera, key, camera_name}) do
          [{{:camera, ^key, ^camera_name}, {:hours, _loaded_at_ms, hours}}] when is_map(hours) ->
            hours |> Map.keys() |> Enum.sort()

          [{{:camera, ^key, ^camera_name}, {:hours, _loaded_at_ms, _expires_at_ms, hours}}]
          when is_map(hours) ->
            hours |> Map.keys() |> Enum.sort()

          _missing ->
            []
        end
    end
  end

  defp retention_catalog_negative_workset_hours(%Volume{} = volume, camera_name) do
    key = {volume.id, volume.root}

    case :ets.whereis(:sesame_dvr_retention_catalog_cache) do
      :undefined ->
        []

      table ->
        case :ets.lookup(table, {:negative_hours, key, camera_name}) do
          [{{:negative_hours, ^key, ^camera_name}, {:negative_hours, _loaded_at_ms, hours}}]
          when is_map(hours) ->
            hours |> Map.keys() |> Enum.sort()

          _missing ->
            []
        end
    end
  end

  defp put_retention_catalog_negative_workset_hour(%Volume{} = volume, camera_name, hour_key) do
    key = {volume.id, volume.root}
    Cleaner.ensure_retention_catalog_cache!()
    table = :ets.whereis(:sesame_dvr_retention_catalog_cache)
    now_ms = System.monotonic_time(:millisecond)

    true =
      :ets.insert(
        table,
        {{:negative_hours, key, camera_name},
         {:negative_hours, now_ms, %{hour_key => now_ms + 60_000}}}
      )

    :ok
  end

  defp non_empty_workset_hour_keys(hours) when is_map(hours) do
    hours
    |> Enum.reject(fn {_hour_key, placements} -> List.wrap(placements) == [] end)
    |> Enum.map(fn {hour_key, _placements} -> hour_key end)
    |> Enum.sort()
  end

  defp age_retention_catalog_camera_workset(%Volume{} = volume, camera_name, age_ms) do
    key = {volume.id, volume.root}
    camera_key = {:camera, key, camera_name}
    now_ms = System.monotonic_time(:millisecond)

    case :ets.whereis(:sesame_dvr_retention_catalog_cache) do
      :undefined ->
        flunk("retention catalog cache table is missing")

      table ->
        case :ets.lookup(table, camera_key) do
          [{^camera_key, {:hours, _loaded_at_ms, expires_at_ms, hours}}]
          when is_integer(expires_at_ms) and is_map(hours) ->
            :ets.insert(
              table,
              {camera_key, {:hours, now_ms - age_ms, max(expires_at_ms, now_ms + age_ms), hours}}
            )

          [{^camera_key, {:hours, _loaded_at_ms, hours}}] when is_map(hours) ->
            :ets.insert(table, {camera_key, {:hours, now_ms - age_ms, hours}})

          _missing ->
            flunk("retention catalog camera workset is missing")
        end
    end
  end

  defp expire_retention_catalog_camera_workset(%Volume{} = volume, camera_name) do
    key = {volume.id, volume.root}
    camera_key = {:camera, key, camera_name}
    now_ms = System.monotonic_time(:millisecond)

    case :ets.whereis(:sesame_dvr_retention_catalog_cache) do
      :undefined ->
        flunk("retention catalog cache table is missing")

      table ->
        case :ets.lookup(table, camera_key) do
          [{^camera_key, {:hours, loaded_at_ms, _expires_at_ms, hours}}]
          when is_integer(loaded_at_ms) and is_map(hours) ->
            :ets.insert(table, {camera_key, {:hours, loaded_at_ms, now_ms - 1, hours}})

          [{^camera_key, {:hours, loaded_at_ms, hours}}]
          when is_integer(loaded_at_ms) and is_map(hours) ->
            :ets.insert(table, {camera_key, {:hours, loaded_at_ms, now_ms - 1, hours}})

          _missing ->
            flunk("retention catalog camera workset is missing")
        end
    end
  end

  defp retention_catalog_known_camera_cache_names(%Volume{} = volume) do
    key = {volume.id, volume.root}

    case :ets.whereis(:sesame_dvr_retention_catalog_cache) do
      :undefined ->
        []

      table ->
        table
        |> :ets.match({{:known_camera, key, :"$1"}, :_})
        |> Enum.map(fn [camera_name] -> camera_name end)
        |> Enum.sort()
    end
  end

  defp with_license_retention_limit(limit) do
    old_state = :sys.get_state(LicenseGuard)
    cancel_guard_timer(old_state.timer)

    fake_status = %{
      status: "valid",
      valid: true,
      license: %{limits: %{"retentionDays" => limit}},
      lease: %{valid: false, status: "not_configured"},
      effective: %{valid: true, reason: nil}
    }

    :sys.replace_state(LicenseGuard, fn state ->
      %{state | status: fake_status, refresh_interval_ms: 0, timer: nil}
    end)

    on_exit(fn ->
      :sys.replace_state(LicenseGuard, fn _state -> %{old_state | timer: nil} end)
      LicenseGuard.refresh()
    end)
  end

  defp with_license_features(features) when is_list(features) do
    old_state = :sys.get_state(LicenseGuard)
    old_cached_status = :persistent_term.get({LicenseGuard, :status}, nil)
    cancel_guard_timer(old_state.timer)

    fake_status = %{
      status: "valid",
      valid: true,
      license: %{features: features, limits: %{}},
      lease: %{valid: false, status: "not_configured"},
      effective: %{valid: true, reason: nil}
    }

    :persistent_term.put({LicenseGuard, :status}, fake_status)

    :sys.replace_state(LicenseGuard, fn state ->
      %{state | status: fake_status, refresh_interval_ms: 0, timer: nil}
    end)

    on_exit(fn ->
      :sys.replace_state(LicenseGuard, fn _state -> %{old_state | timer: nil} end)

      case old_cached_status do
        status when is_map(status) -> :persistent_term.put({LicenseGuard, :status}, status)
        _other -> :persistent_term.erase({LicenseGuard, :status})
      end

      LicenseGuard.refresh()
    end)
  end

  defp cancel_guard_timer(timer) when is_reference(timer), do: Process.cancel_timer(timer)
  defp cancel_guard_timer(_timer), do: :ok

  defp wait_for_startup_cleanup(pid, attempts \\ 50)

  defp wait_for_startup_cleanup(_pid, 0) do
    flunk("startup cleanup did not run")
  end

  defp wait_for_startup_cleanup(pid, attempts) do
    case GenServer.call(pid, :stats) do
      %{cleanupStarted: true} = stats ->
        stats

      _stats ->
        Process.sleep(10)
        wait_for_startup_cleanup(pid, attempts - 1)
    end
  end

  defp assert_wait_until(fun, timeout_ms \\ 1_000) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms
    assert_wait_until(fun, deadline, nil)
  end

  defp assert_wait_until(fun, deadline, _last_error) do
    try do
      fun.()
      :ok
    rescue
      error ->
        if System.monotonic_time(:millisecond) >= deadline do
          reraise error, __STACKTRACE__
        else
          Process.sleep(10)
          assert_wait_until(fun, deadline, error)
        end
    end
  end
end
