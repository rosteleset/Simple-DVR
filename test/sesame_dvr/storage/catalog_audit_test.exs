defmodule SesameDvr.Storage.CatalogAuditTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex

  test "rebuilds hour indexes and per-volume catalogs for online configured volumes" do
    root = tmp_dir()
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "b")}
    volume_off = %Volume{id: "dvr-off", root: Path.join(root, "off")}

    write_segment(volume_a.root, "cam1", "2026/05/09/12", 1_778_342_400_000)
    write_segment(volume_b.root, "cam1", "2026/05/09/13", 1_778_346_000_000)
    File.mkdir_p!(volume_off.root)

    config = %Config{
      storage: %Storage{
        mode: "multi_volume",
        require_mountpoints: true,
        volumes: [volume_a, volume_b, volume_off],
        write_policy: %WritePolicy{type: "weighted_round_robin", scope: "camera"}
      }
    }

    mountinfo = """
    1 0 8:1 / / rw,relatime - ext4 /dev/root rw
    2 1 8:2 / #{volume_a.root} rw,relatime - ext4 /dev/sdb1 rw
    3 1 8:3 / #{volume_b.root} rw,relatime - ext4 /dev/sdc1 rw
    """

    report =
      CatalogAudit.audit(config,
        mountinfo: mountinfo,
        df: fn
          path when path in [volume_a.root, volume_b.root, volume_off.root] ->
            {:ok, disk()}
        end
      )

    assert report.status == "ok"
    assert report.summary.audited == 2
    assert report.summary.skipped == 1
    assert report.summary.hours == 2
    assert report.summary.segments == 2

    assert File.regular?(
             Path.join([
               volume_a.root,
               "segments",
               "cam1",
               "2026",
               "05",
               "09",
               "12",
               HourIndex.filename()
             ])
           )

    assert {:ok, catalog_a} = GlobalCatalog.load(volume_a)
    assert get_in(catalog_a, [:cameras, "cam1", "2026/05/09/12"]) |> length() == 1

    assert %{status: "skipped", reason: "mountpoint_required"} = volume_report(report, "dvr-off")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "skips implicit legacy storage by default" do
    report = CatalogAudit.audit(%Config{dvr_root: tmp_dir()})

    assert report.status == "skipped"
    assert report.reason == "implicit_legacy_storage"
    assert report.volumes == []
  end

  defp volume_report(report, id), do: Enum.find(report.volumes, &(&1.id == id))

  defp write_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")
  end

  defp disk do
    %{
      filesystem: "/dev/test",
      availableBytes: 100_000,
      usedBytes: 100_000,
      totalBytes: 200_000,
      usedPercent: 50
    }
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_catalog_audit_#{System.unique_integer([:positive])}")
  end
end
