defmodule SimpleMediaServer.Retention.CleanerTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.DVR.Timestamps
  alias SimpleMediaServer.Retention.Cleaner

  setup do
    dvr_root =
      Path.join(System.tmp_dir!(), "sms_retention_cleaner_#{System.unique_integer([:positive])}")

    on_exit(fn ->
      File.rm_rf!(dvr_root)
    end)

    {:ok, dvr_root: dvr_root}
  end

  test "removes expired segments inside a partially retained hour", %{dvr_root: dvr_root} do
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream", retention_days: 0.125}
    now = ~N[2026-04-27 12:30:00]
    now_ms = unix_ms!(now)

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
    retained = write_preview(dvr_root, camera.name, ~N[2026-04-27 09:31:00])

    Cleaner.cleanup_previews(dvr_root, [camera], now_ms)

    refute File.exists?(expired)
    assert File.exists?(retained)
  end

  test "removes expired EMS-lite fmp4 segments", %{dvr_root: dvr_root} do
    camera = %Camera{name: "cam4", source: "rtsp://example.invalid/stream", retention_days: 0.125}
    now = ~U[2026-04-27 12:30:00Z]
    now_ms = DateTime.to_unix(now, :millisecond)

    expired = write_ems_lite_segment(dvr_root, camera.name, ~U[2026-04-27 09:29:00Z])
    retained = write_ems_lite_segment(dvr_root, camera.name, ~U[2026-04-27 09:31:00Z])

    Cleaner.cleanup(dvr_root, [camera], now_ms)

    refute File.exists?(expired)
    assert File.exists?(retained)
  end

  test "limits expired file deletions per camera and resumes on the next cleanup", %{
    dvr_root: dvr_root
  } do
    old_files = Application.get_env(:simple_media_server, :retention_max_expired_files_per_camera)
    old_dirs = Application.get_env(:simple_media_server, :retention_max_expired_dirs_per_camera)

    Application.put_env(:simple_media_server, :retention_max_expired_files_per_camera, 2)
    Application.put_env(:simple_media_server, :retention_max_expired_dirs_per_camera, 100)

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

  test "prunes mirrored legacy segments for mirror-enabled cameras when configured", %{
    dvr_root: dvr_root
  } do
    mirrored_camera = %Camera{
      name: "cam5",
      source: "rtsp://example.invalid/stream",
      ems_lite_mirror_enabled: true
    }

    mirror_disabled_camera = %Camera{
      name: "cam6",
      source: "rtsp://example.invalid/stream",
      ems_lite_mirror_enabled: false
    }

    config = %Config{
      dvr_root: dvr_root,
      ems_lite_prune_mirrored_legacy_enabled: true,
      ems_lite_prune_mirrored_legacy_min_age_seconds: 60,
      cameras: [mirrored_camera, mirror_disabled_camera]
    }

    segments_root = Config.segments_root(config)
    now = ~N[2026-04-27 12:30:00]
    now_ms = unix_ms!(now)

    old_mirrored = write_segment(segments_root, mirrored_camera.name, ~N[2026-04-27 12:28:00])
    young_mirrored = write_segment(segments_root, mirrored_camera.name, ~N[2026-04-27 12:29:30])

    old_disabled =
      write_segment(segments_root, mirror_disabled_camera.name, ~N[2026-04-27 12:28:00])

    old_mirror =
      write_mirrored_segment(
        Config.segment_camera_path(config, mirrored_camera.name),
        old_mirrored
      )

    young_mirror =
      write_mirrored_segment(
        Config.segment_camera_path(config, mirrored_camera.name),
        young_mirrored
      )

    disabled_mirror =
      write_mirrored_segment(
        Config.segment_camera_path(config, mirror_disabled_camera.name),
        old_disabled
      )

    Cleaner.cleanup_mirrored_legacy(config, now_ms)

    refute File.exists?(old_mirrored)
    assert File.exists?(old_mirror)
    assert File.exists?(young_mirrored)
    assert File.exists?(young_mirror)
    assert File.exists?(old_disabled)
    assert File.exists?(disabled_mirror)
  end

  defp write_segment(dvr_root, camera_name, naive) do
    day_dir = Date.to_iso8601(NaiveDateTime.to_date(naive))
    hour_dir = naive.hour |> Integer.to_string() |> String.pad_leading(2, "0")
    segment_dir = Path.join([dvr_root, camera_name, day_dir, hour_dir])

    File.mkdir_p!(segment_dir)

    segment_path = Path.join(segment_dir, segment_filename(naive))
    File.write!(segment_path, "segment")
    segment_path
  end

  defp write_mirrored_segment(camera_path, legacy_path) do
    {:ok, %{unix: unix}} = StorageLayout.segment_entry_from_path(camera_path, legacy_path)
    {:ok, relative} = StorageLayout.ems_lite_relative_for_unix(unix)
    mirrored_path = Path.join(camera_path, relative)
    File.mkdir_p!(Path.dirname(mirrored_path))
    File.write!(mirrored_path, "ftypmoovmoofmdat")
    mirrored_path
  end

  defp segment_filename(naive) do
    date = pad(naive.year, 4) <> pad(naive.month) <> pad(naive.day)
    time = pad(naive.hour) <> pad(naive.minute) <> pad(naive.second)
    "#{date}_#{time}.m4s"
  end

  defp write_preview(dvr_root, camera_name, naive) do
    day_dir = Date.to_iso8601(NaiveDateTime.to_date(naive))
    hour_dir = naive.hour |> Integer.to_string() |> String.pad_leading(2, "0")
    preview_dir = Path.join([dvr_root, camera_name, day_dir, hour_dir])

    File.mkdir_p!(preview_dir)

    preview_path = Path.join(preview_dir, preview_filename(naive))
    File.write!(preview_path, "preview")
    preview_path
  end

  defp write_ems_lite_segment(dvr_root, camera_name, %DateTime{} = datetime) do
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

  defp preview_filename(naive) do
    date = pad(naive.year, 4) <> pad(naive.month) <> pad(naive.day)
    time = pad(naive.hour) <> pad(naive.minute)
    "#{date}_#{time}_preview.mp4"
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

  defp restore_app_env(key, nil), do: Application.delete_env(:simple_media_server, key)
  defp restore_app_env(key, value), do: Application.put_env(:simple_media_server, key, value)
end
