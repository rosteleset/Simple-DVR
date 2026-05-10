defmodule SesameDvr.Storage.MigrationTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.GlobalCatalog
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

  defp online_status(%Volume{} = volume) do
    online_status([volume])
  end

  defp online_status(volumes) when is_list(volumes) do
    %{volumes: Enum.map(volumes, &%{id: &1.id, online: true, writable: true})}
  end

  defp online_status(first, second) do
    online_status([first, second])
  end

  defp write_segment(root, camera, hour_key, unix_ms, body \\ "segment") do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), body)
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_storage_migration_#{System.unique_integer([:positive])}")
  end
end
