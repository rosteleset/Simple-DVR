defmodule SesameDvr.Storage.MigrationTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.SegmentIndexSnapshot
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.Migration

  test "audit is read-only and rebuild-catalog writes catalog files" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    write_segment(volume.root, "cam1", "2026/05/09/12", 1_778_342_400_000)
    config = %Config{storage: %Storage{mode: "multi_volume", volumes: [volume]}}

    assert {:ok, audit} = Migration.run(config, :audit, status_snapshot: online_status(volume))
    assert audit.status == "ok"
    assert audit.dryRun == true
    refute File.exists?(GlobalCatalog.path(volume))

    assert {:ok, rebuild} =
             Migration.run(config, :rebuild_catalog, status_snapshot: online_status(volume))

    assert rebuild.status == "ok"
    assert rebuild.dryRun == false
    assert File.regular?(GlobalCatalog.path(volume))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "dry-run rebuild keeps catalog files untouched" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    write_segment(volume.root, "cam1", "2026/05/09/12", 1_778_342_400_000)
    config = %Config{storage: %Storage{mode: "multi_volume", volumes: [volume]}}

    assert {:ok, report} =
             Migration.run(config, :rebuild_catalog,
               dry_run: true,
               status_snapshot: online_status(volume)
             )

    assert report.dryRun == true
    refute File.exists?(GlobalCatalog.path(volume))

    refute File.exists?(
             HourIndex.path(
               Path.join([volume.root, "segments", "cam1", "2026", "05", "09", "12"])
             )
           )

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "smoke reports catalog-backed camera archive status" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    first = write_segment(volume.root, "cam1", "2026/05/09/12", 1_778_342_400_000)
    write_segment(volume.root, "cam1", "2026/05/09/12", 1_778_342_404_000)

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]},
      cameras: [%Camera{name: "cam1", source: "rtsp://example.invalid"}]
    }

    assert {:ok, rebuild} =
             Migration.run(config, :rebuild_catalog, status_snapshot: online_status(volume))

    assert rebuild.status == "ok"

    assert {:ok, report} =
             Migration.run(config, :smoke, status_snapshot: online_status(volume))

    assert report.status == "ok"
    assert report.dryRun == true
    assert report.volumeStatus == %{online: 1, total: 1, writable: 1}
    assert report.summary.camerasWithArchive == 1
    assert report.summary.camerasWithoutArchive == 0
    assert report.summary.missingLatestFiles == 0

    assert [
             %{
               name: "cam1",
               status: "ok",
               latestVolumeId: "dvr-a",
               latestPathExists: true,
               gapCount: 0
             } = camera
           ] = report.cameras

    assert camera.latestPath != first

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "smoke reports stale catalog latest entry with missing segment file" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    latest = write_segment(volume.root, "cam1", "2026/05/09/12", 1_778_342_400_000)

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]},
      cameras: [%Camera{name: "cam1", source: "rtsp://example.invalid"}]
    }

    assert {:ok, rebuild} =
             Migration.run(config, :rebuild_catalog, status_snapshot: online_status(volume))

    assert rebuild.status == "ok"
    File.rm!(latest)

    assert {:ok, report} =
             Migration.run(config, :smoke, status_snapshot: online_status(volume))

    assert report.status == "error"
    assert report.summary.missingLatestFiles == 1

    assert [
             %{
               name: "cam1",
               status: "missing_latest_file",
               latestPath: ^latest,
               latestPathExists: false
             }
           ] = report.cameras

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "smoke reports catalog range without readable hour entries" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    write_segment(volume.root, "cam1", "2026/05/09/12", 1_778_342_400_000)
    hour_path = Path.join([volume.root, "segments", "cam1", "2026", "05", "09", "12"])

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]},
      cameras: [%Camera{name: "cam1", source: "rtsp://example.invalid"}]
    }

    assert {:ok, rebuild} =
             Migration.run(config, :rebuild_catalog, status_snapshot: online_status(volume))

    assert rebuild.status == "ok"
    Enum.each(HourIndex.paths(hour_path), &File.rm!/1)

    assert {:ok, report} =
             Migration.run(config, :smoke, status_snapshot: online_status(volume))

    assert report.status == "error"
    assert report.summary.staleCatalogCameras == 1
    assert [%{name: "cam1", status: "stale_catalog"}] = report.cameras

    assert HourIndex.paths(hour_path) == []

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "smoke reports production layout readiness without changing health status" do
    root = tmp_dir()
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "b")}

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume_a, volume_b]},
      cameras: []
    }

    same_filesystem =
      production_status([
        %{id: "dvr-a", filesystem: "/dev/sda1", mountpoint: volume_a.root},
        %{id: "dvr-b", filesystem: "/dev/sda1", mountpoint: volume_b.root}
      ])

    assert {:ok, soft_report} =
             Migration.run(config, :smoke, status_snapshot: same_filesystem)

    assert soft_report.status == "ok"
    assert soft_report.productionReadiness.ready == false
    assert "volumes_share_filesystem" in soft_report.productionReadiness.reasons

    distinct_filesystems =
      production_status([
        %{id: "dvr-a", filesystem: "/dev/sda1", mountpoint: volume_a.root},
        %{id: "dvr-b", filesystem: "/dev/sdb1", mountpoint: volume_b.root}
      ])

    assert {:ok, ready_report} =
             Migration.run(config, :smoke, status_snapshot: distinct_filesystems)

    assert ready_report.status == "ok"
    assert ready_report.productionReadiness.ready == true
    assert ready_report.productionReadiness.distinctFilesystems == 2

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "migrates implicit legacy SingleVolume into catalog read path" do
    root = tmp_dir()
    camera = "cam1"
    camera_path = Path.join([root, "segments", camera])
    relative = Path.join(["2026-05-09", "12", "20260509_120000.m4s"])
    segment_path = Path.join(camera_path, relative)
    File.mkdir_p!(Path.dirname(segment_path))
    File.write!(segment_path, "legacy")

    unix =
      DateTime.new!(~D[2026-05-09], ~T[12:00:00], "Etc/UTC")
      |> DateTime.to_unix()

    entries = [
      %{
        relative: relative,
        unix: unix,
        hour_key: "2026-05-09/12",
        duration: 3.75,
        layout: :hls_fmp4_m4s
      }
    ]

    assert :ok = SegmentIndexSnapshot.save(camera_path, camera, root, 4, entries, %{})

    default_volume = %Volume{id: "default", root: root}
    legacy_config = %Config{dvr_root: root, segment_duration: 4}

    assert {:ok, rebuild} =
             Migration.run(legacy_config, :rebuild_catalog,
               include_implicit_legacy?: true,
               status_snapshot: online_status(default_volume)
             )

    assert rebuild.status == "ok"
    assert rebuild.summary.segments == 1

    migrated_config = %Config{
      dvr_root: root,
      segment_duration: 4,
      storage: %Storage{mode: "single_volume", volumes: [default_volume]}
    }

    assert [
             %{
               relative: ^relative,
               full_path: ^segment_path,
               volume_id: "default",
               duration: 3.75,
               layout: :hls_fmp4_m4s
             }
           ] =
             CatalogReader.entries_in_range(migrated_config, camera, unix - 1, unix + 5,
               status_snapshot: online_status(default_volume)
             )

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "reverse-merge report detects identical duplicates and content conflicts" do
    root = tmp_dir()
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "b")}

    write_segment(volume_a.root, "cam1", "2026/05/09/12", 1_778_342_400_000, "same")
    write_segment(volume_b.root, "cam1", "2026/05/09/12", 1_778_342_400_000, "same")
    write_segment(volume_a.root, "cam1", "2026/05/09/13", 1_778_346_000_000, "left")
    write_segment(volume_b.root, "cam1", "2026/05/09/13", 1_778_346_000_000, "right")

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume_a, volume_b]}
    }

    assert {:ok, report} =
             Migration.run(config, :reverse_merge_report,
               target_volume_id: "dvr-a",
               status_snapshot: online_status(volume_a, volume_b)
             )

    assert report.status == "conflict"
    assert report.targetVolumeId == "dvr-a"
    assert report.summary.segments == 4
    assert report.summary.duplicateGroups == 2
    assert report.summary.identicalDuplicates == 1
    assert report.summary.conflicts == 1

    assert [%{key: "cam1/2026/05/09/12/1778342400000.fmp4", status: "duplicate_identical"}] =
             report.duplicates

    assert [
             %{
               key: "cam1/2026/05/09/13/1778346000000.fmp4",
               status: "conflict",
               entries: entries
             }
           ] = report.conflicts

    assert Enum.map(entries, & &1.volumeId) == ["dvr-a", "dvr-b"]
    assert entries |> Enum.map(& &1.sha256) |> Enum.uniq() |> length() == 2

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "reverse-merge copies non-conflicting segments into target volume" do
    root = tmp_dir()
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "b")}
    first_unix_ms = 1_778_342_400_000
    second_unix_ms = 1_778_342_404_000

    first = write_segment(volume_a.root, "cam1", "2026/05/09/12", first_unix_ms, "left")
    second = write_segment(volume_b.root, "cam1", "2026/05/09/12", second_unix_ms, "right")

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume_a, volume_b]}
    }

    assert {:ok, report} =
             Migration.run(config, :reverse_merge,
               target_volume_id: "dvr-a",
               status_snapshot: online_status(volume_a, volume_b)
             )

    target_second =
      Path.join([
        volume_a.root,
        "segments",
        "cam1",
        "2026",
        "05",
        "09",
        "12",
        "#{second_unix_ms}.fmp4"
      ])

    assert report.status == "ok"
    assert report.summary.copied == 1
    assert report.summary.kept == 1
    assert [%{sourcePath: ^second, targetPath: ^target_second}] = report.copied
    assert [%{sourcePath: ^first}] = report.kept
    assert File.read!(target_second) == "right"

    assert {:ok, catalog} = GlobalCatalog.load(volume_a)
    assert [%{summary: %{count: 2}}] = get_in(catalog, [:cameras, "cam1", "2026/05/09/12"])

    target_config = %Config{
      storage: %Storage{mode: "single_volume", volumes: [volume_a]}
    }

    assert [%{from: 1_778_342_400, duration: 8}] =
             CatalogReader.ranges(target_config, "cam1", status_snapshot: online_status(volume_a))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "reverse-merge does not copy when content conflicts exist" do
    root = tmp_dir()
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "b")}
    unix_ms = 1_778_342_400_000

    write_segment(volume_a.root, "cam1", "2026/05/09/12", unix_ms, "left")
    write_segment(volume_b.root, "cam1", "2026/05/09/12", unix_ms, "right")

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume_a, volume_b]}
    }

    assert {:ok, report} =
             Migration.run(config, :reverse_merge,
               target_volume_id: "dvr-a",
               status_snapshot: online_status(volume_a, volume_b)
             )

    assert report.status == "conflict"
    assert report.summary.conflicts == 1
    assert report.copied == []
    assert report.copyErrors == []

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "reverse-merge refuses to run while writers are active" do
    root = tmp_dir()
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "b")}
    second_unix_ms = 1_778_342_404_000

    write_segment(volume_a.root, "cam1", "2026/05/09/12", 1_778_342_400_000, "left")
    second = write_segment(volume_b.root, "cam1", "2026/05/09/12", second_unix_ms, "right")

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume_a, volume_b]}
    }

    assert {:ok, report} =
             Migration.run(config, :reverse_merge,
               target_volume_id: "dvr-a",
               status_snapshot: online_status(volume_a, volume_b),
               active_writes: [
                 %{cameraName: "cam1", volumeId: "dvr-b", path: second, running: true}
               ]
             )

    target_second =
      Path.join([
        volume_a.root,
        "segments",
        "cam1",
        "2026",
        "05",
        "09",
        "12",
        "#{second_unix_ms}.fmp4"
      ])

    assert report.status == "active_writes"
    assert [%{cameraName: "cam1", volumeId: "dvr-b"}] = report.activeWrites
    assert report.copied == []
    refute File.exists?(target_second)

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp online_status(%Volume{} = volume) do
    online_status([volume])
  end

  defp online_status(volumes) when is_list(volumes) do
    %{volumes: Enum.map(volumes, &%{id: &1.id, online: true, writable: true})}
  end

  defp online_status(first, second) do
    online_status([first, second])
  end

  defp production_status(volumes) when is_list(volumes) do
    %{
      summary: %{
        total: length(volumes),
        online: Enum.count(volumes, &Map.get(&1, :online, true)),
        writable: Enum.count(volumes, &Map.get(&1, :writable, true))
      },
      volumes:
        Enum.map(volumes, fn volume ->
          %{
            id: Map.fetch!(volume, :id),
            enabled: Map.get(volume, :enabled, true),
            online: Map.get(volume, :online, true),
            writable: Map.get(volume, :writable, true),
            exactMountpoint: Map.get(volume, :exactMountpoint, true),
            mountpoint: Map.get(volume, :mountpoint),
            filesystem: Map.get(volume, :filesystem)
          }
        end)
    }
  end

  defp write_segment(root, camera, hour_key, unix_ms, body \\ "segment") do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    path = Path.join(hour_path, "#{unix_ms}.fmp4")
    File.mkdir_p!(hour_path)
    File.write!(path, body)
    path
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_storage_migration_#{System.unique_integer([:positive])}")
  end
end
