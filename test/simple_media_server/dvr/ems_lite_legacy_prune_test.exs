defmodule SimpleMediaServer.DVR.EmsLiteLegacyPruneTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.EmsLiteLegacyPrune
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.DVR.Timestamps
  alias SimpleMediaServer.Ingest.FileContract

  test "dry-runs and deletes only legacy segments with EMS-lite mirrors" do
    root = tmp_root()
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    config = %Config{dvr_root: root, cameras: [camera]}
    camera_path = Config.segment_camera_path(config, camera.name)

    File.mkdir_p!(camera_path)
    mirrored = write_legacy_segment(camera_path, "2024-02-28", "10", "20240228_101530.m4s")
    missing_mirror = write_legacy_segment(camera_path, "2024-02-28", "10", "20240228_101534.m4s")
    File.write!(mirrored_path(camera_path, mirrored), "self-initializing")

    assert %{
             dryRun: true,
             planned: 1,
             deleted: 0,
             skipped: 1,
             errors: 0
           } = EmsLiteLegacyPrune.run(config)

    assert File.exists?(mirrored)
    assert File.exists?(missing_mirror)

    assert %{
             dryRun: false,
             planned: 0,
             deleted: 1,
             skipped: 1,
             errors: 0
           } = EmsLiteLegacyPrune.run(config, dry_run: false)

    refute File.exists?(mirrored)
    assert File.exists?(missing_mirror)
    assert File.exists?(mirrored_path(camera_path, mirrored))

    File.rm_rf!(root)
  end

  test "keeps mirrored legacy segments younger than min age" do
    root = tmp_root()
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    config = %Config{dvr_root: root, cameras: [camera]}
    camera_path = Config.segment_camera_path(config, camera.name)

    File.mkdir_p!(camera_path)
    segment = write_legacy_segment(camera_path, "2024-02-28", "10", "20240228_101530.m4s")
    File.write!(mirrored_path(camera_path, segment), "self-initializing")

    {:ok, unix} = Timestamps.parse_segment_filename(Path.basename(segment))

    assert %{
             planned: 0,
             skipped: 1
           } = EmsLiteLegacyPrune.run(config, min_age_seconds: 60, now_unix: unix + 59)

    assert %{
             planned: 1,
             skipped: 0
           } = EmsLiteLegacyPrune.run(config, min_age_seconds: 60, now_unix: unix + 60)

    File.rm_rf!(root)
  end

  test "prunes one mirrored legacy path" do
    root = tmp_root()
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    config = %Config{dvr_root: root, cameras: [camera]}
    camera_path = Config.segment_camera_path(config, camera.name)

    File.mkdir_p!(camera_path)
    segment = write_legacy_segment(camera_path, "2024-02-28", "10", "20240228_101530.m4s")
    File.write!(mirrored_path(camera_path, segment), "self-initializing")

    assert EmsLiteLegacyPrune.prune_path(config, camera, segment) == :deleted
    refute File.exists?(segment)

    File.rm_rf!(root)
  end

  test "prunes one mirrored ingest staging path" do
    root = tmp_root()
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    config = %Config{dvr_root: root, cameras: [camera]}
    ingest_path = FileContract.transient_camera_path(config, camera)
    archive_path = Config.segment_camera_path(config, camera.name)

    File.mkdir_p!(ingest_path)
    segment = write_legacy_segment(ingest_path, "2024-02-28", "10", "20240228_101530.m4s")
    File.write!(mirrored_path(archive_path, segment), "self-initializing")

    assert EmsLiteLegacyPrune.prune_path(config, camera, segment) == :deleted
    refute File.exists?(segment)

    File.rm_rf!(root)
  end

  test "keeps one legacy path until the mirror and min age exist" do
    root = tmp_root()
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    config = %Config{dvr_root: root, cameras: [camera]}
    camera_path = Config.segment_camera_path(config, camera.name)

    File.mkdir_p!(camera_path)
    segment = write_legacy_segment(camera_path, "2024-02-28", "10", "20240228_101530.m4s")

    {:ok, unix} = Timestamps.parse_segment_filename(Path.basename(segment))

    assert EmsLiteLegacyPrune.prune_path(config, camera, segment) == :kept
    assert File.exists?(segment)

    File.write!(mirrored_path(camera_path, segment), "self-initializing")

    assert EmsLiteLegacyPrune.prune_path(config, camera, segment,
             min_age_seconds: 60,
             now_unix: unix + 59
           ) == :kept

    assert File.exists?(segment)

    assert EmsLiteLegacyPrune.prune_path(config, camera, segment,
             min_age_seconds: 60,
             now_unix: unix + 60
           ) == :deleted

    refute File.exists?(segment)

    File.rm_rf!(root)
  end

  defp write_legacy_segment(camera_path, day, hour, filename) do
    segment_dir = Path.join([camera_path, day, hour])
    File.mkdir_p!(segment_dir)

    path = Path.join(segment_dir, filename)
    File.write!(path, "media")
    path
  end

  defp mirrored_path(camera_path, legacy_path) do
    {:ok, unix} = Timestamps.parse_segment_filename(Path.basename(legacy_path))
    {:ok, relative} = StorageLayout.ems_lite_relative_for_unix(unix)
    path = Path.join(camera_path, relative)
    File.mkdir_p!(Path.dirname(path))
    path
  end

  defp tmp_root do
    Path.join(
      System.tmp_dir!(),
      "sms_ems_lite_legacy_prune_#{System.unique_integer([:positive])}"
    )
  end
end
