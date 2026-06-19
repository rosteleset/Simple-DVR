defmodule SesameDvr.Retention.StartupExpiredHourScanTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Onvif.MotionEventRangeStore
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Retention.IndexMutationQueue
  alias SesameDvr.Retention.StartupExpiredHourScan
  alias SesameDvr.Storage.CameraIndex

  setup do
    _ = DeleteQueue.flush()
    _ = IndexMutationQueue.flush()

    root =
      Path.join(
        System.tmp_dir!(),
        "sms_startup_expired_hour_scan_#{System.unique_integer([:positive])}"
      )

    on_exit(fn ->
      _ = DeleteQueue.flush()
      _ = IndexMutationQueue.flush()
      File.rm_rf!(root)
    end)

    {:ok, root: root}
  end

  test "enqueues only hour dirs outside the retention cutoff", %{root: root} do
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}

    disabled_volume = %Volume{
      id: "archive-disabled",
      root: Path.join(root, "volume-disabled"),
      enabled: false
    }

    camera = %Camera{
      name: "cam-startup-expired",
      source: "rtsp://example.invalid",
      retention_days: "3h"
    }

    config = %Config{
      dvr_root: root,
      cameras: [camera],
      storage: %Storage{mode: "multi_volume", volumes: [volume, disabled_volume]}
    }

    old_day_hour = make_hour_dir(volume, camera.name, "2026", "04", "26", "23")
    cutoff_old_hour = make_hour_dir(volume, camera.name, "2026", "04", "27", "08")
    cutoff_live_hour = make_hour_dir(volume, camera.name, "2026", "04", "27", "09")
    retained_hour = make_hour_dir(volume, camera.name, "2026", "04", "27", "10")
    future_day_hour = make_hour_dir(volume, camera.name, "2026", "04", "28", "00")

    disabled_volume_old_hour =
      make_hour_dir(disabled_volume, camera.name, "2026", "04", "26", "23")

    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)

    assert %{
             enabled: true,
             expiredHourDirs: 2,
             queuedDirs: 2,
             enqueueFailures: 0
           } =
             StartupExpiredHourScan.enqueue_expired_hour_deletes(config, now_ms,
               retention_days_limit: nil,
               enqueue_batch_size: 1
             )

    assert File.dir?(old_day_hour)
    assert File.dir?(cutoff_old_hour)
    assert File.dir?(cutoff_live_hour)
    assert File.dir?(retained_hour)
    assert File.dir?(future_day_hour)

    assert :ok = DeleteQueue.flush()

    refute File.exists?(old_day_hour)
    refute File.exists?(cutoff_old_hour)
    assert File.dir?(cutoff_live_hour)
    assert File.dir?(retained_hour)
    assert File.dir?(future_day_hour)
    assert File.dir?(disabled_volume_old_hour)
  end

  test "does not enqueue expired hour dirs protected by event archive ranges", %{root: root} do
    with_license_features(["event_archive_retention"])

    motion_dir = Path.join(root, "motion-event-ranges")
    old_motion_dir = Application.get_env(:sesame_dvr, :motion_event_ranges_dir)

    Application.put_env(:sesame_dvr, :motion_event_ranges_dir, motion_dir)
    MotionEventRangeStore.reset_metrics!()

    on_exit(fn ->
      if is_nil(old_motion_dir) do
        Application.delete_env(:sesame_dvr, :motion_event_ranges_dir)
      else
        Application.put_env(:sesame_dvr, :motion_event_ranges_dir, old_motion_dir)
      end

      MotionEventRangeStore.reset_metrics!()
    end)

    volume = %Volume{id: "archive-events", root: Path.join(root, "volume-events")}

    camera = %Camera{
      name: "cam-startup-event-protected",
      source: "rtsp://example.invalid",
      retention_days: "3h",
      event_archive_retention_enabled: true,
      event_archive_max_age: "1d"
    }

    config = %Config{
      dvr_root: root,
      cameras: [camera],
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    expired_plain = make_hour_dir(volume, camera.name, "2026", "04", "27", "07")
    expired_event = make_hour_dir(volume, camera.name, "2026", "04", "27", "08")
    retained = make_hour_dir(volume, camera.name, "2026", "04", "27", "09")

    assert :ok =
             MotionEventRangeStore.append(camera.name, %{
               from_unix_ms: DateTime.to_unix(~U[2026-04-27 08:15:00Z], :millisecond),
               to_unix_ms: DateTime.to_unix(~U[2026-04-27 08:15:10Z], :millisecond)
             })

    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)

    assert %{
             enabled: true,
             expiredHourDirs: 2,
             protectedHourDirs: 1,
             queuedDirs: 1,
             enqueueFailures: 0
           } =
             StartupExpiredHourScan.enqueue_expired_hour_deletes(config, now_ms,
               retention_days_limit: nil
             )

    assert :ok = DeleteQueue.flush()

    refute File.exists?(expired_plain)
    assert File.dir?(expired_event)
    assert File.dir?(retained)
  end

  test "uses camera index bytes for startup expired hour dir delete tasks", %{root: root} do
    volume = %Volume{id: "archive-indexed-startup", root: Path.join(root, "volume-indexed")}

    camera = %Camera{
      name: "cam-startup-indexed-bytes",
      source: "rtsp://example.invalid",
      retention_days: "3h"
    }

    config = %Config{
      dvr_root: root,
      cameras: [camera],
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    hour_key = "2026/04/27/07"
    old_hour = make_hour_dir(volume, camera.name, "2026", "04", "27", "07")

    assert {:ok, _index} =
             CameraIndex.save(
               volume,
               camera.name,
               camera_index(volume, camera.name, [hour_key], bytes: 12_345),
               camera_index_cidx_retention_hours: 24
             )

    now_ms = DateTime.to_unix(~U[2026-04-27 12:30:00Z], :millisecond)

    assert %{queuedDirs: 1} =
             StartupExpiredHourScan.enqueue_expired_hour_deletes(config, now_ms,
               retention_days_limit: nil
             )

    before_stats = DeleteQueue.stats()
    assert :ok = DeleteQueue.flush()
    after_stats = DeleteQueue.stats()

    refute File.exists?(old_hour)
    assert after_stats.deletedBytes - before_stats.deletedBytes == 12_345
    assert after_stats.deletedBytesUnknownDirs - before_stats.deletedBytesUnknownDirs == 0
  end

  defp make_hour_dir(%Volume{} = volume, camera_name, year, month, day, hour) do
    path = Path.join([volume.root, "segments", camera_name, year, month, day, hour])
    File.mkdir_p!(path)
    File.write!(Path.join(path, "segment.fmp4"), "data")
    path
  end

  defp camera_index(%Volume{id: volume_id}, camera, hour_keys, opts) do
    hours =
      Map.new(hour_keys, fn hour_key ->
        from_unix = hour_start_unix(hour_key)
        duration = Keyword.get(opts, :duration, 8)
        bytes = Keyword.get(opts, :bytes, 1_000)
        from_ms = from_unix * 1_000
        to_ms = from_ms + duration * 1_000

        placement = %{
          hour_key: hour_key,
          hour_path: Path.join(["segments", camera | String.split(hour_key, "/")]),
          index_file: ".hour_index.#{volume_id}.term",
          from_unix_ms: from_ms,
          to_unix_ms: to_ms,
          segment_count: 1,
          bytes: bytes,
          latest_segment_unix_ms: to_ms,
          generation: 1,
          status: :online,
          retention_pending: false,
          summary: %{
            count: 1,
            from_unix_ms: from_ms,
            to_unix_ms: to_ms,
            ranges: [%{from: from_unix, duration: duration}],
            bytes: bytes
          }
        }

        {hour_key, [placement]}
      end)

    %{
      version: 1,
      volume_id: volume_id,
      writer_id: volume_id,
      camera: camera,
      updated_at_unix: System.system_time(:second),
      hour_count: map_size(hours),
      segment_count: map_size(hours),
      bytes: Keyword.get(opts, :bytes, 1_000) * map_size(hours),
      hours: hours
    }
  end

  defp hour_start_unix(hour_key) do
    [year, month, day, hour] = String.split(hour_key, "/")

    {:ok, date} =
      Date.new(
        String.to_integer(year),
        String.to_integer(month),
        String.to_integer(day)
      )

    {:ok, time} = Time.new(String.to_integer(hour), 0, 0)
    {:ok, datetime} = DateTime.new(date, time, "Etc/UTC")
    DateTime.to_unix(datetime)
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
end
