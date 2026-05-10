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

  defp online_status(volume) do
    %{volumes: [%{id: volume.id, online: true, writable: true}]}
  end

  defp write_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_storage_migration_#{System.unique_integer([:positive])}")
  end
end
