defmodule SesameDvr.Retention.StartupExpiredHourScanTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Retention.IndexMutationQueue
  alias SesameDvr.Retention.StartupExpiredHourScan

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

  defp make_hour_dir(%Volume{} = volume, camera_name, year, month, day, hour) do
    path = Path.join([volume.root, "segments", camera_name, year, month, day, hour])
    File.mkdir_p!(path)
    File.write!(Path.join(path, "segment.fmp4"), "data")
    path
  end
end
