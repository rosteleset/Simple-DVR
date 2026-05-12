defmodule SesameDvr.Storage.CatalogAuditTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.DVR.SegmentIndexSnapshot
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
    assert report.summary.cameras == 2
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
               HourIndex.filename(hour_index_writer_id: HourIndex.writer_id_for_volume(volume_a))
             ])
           )

    assert {:ok, catalog_a} = GlobalCatalog.load(volume_a)
    assert get_in(catalog_a, [:cameras, "cam1", "2026/05/09/12"]) |> length() == 1

    assert %{status: "audited", cameras: 1} = volume_report(report, "dvr-a")

    assert %{status: "skipped", reason: "mountpoint_required", cameras: 0} =
             volume_report(report, "dvr-off")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "recovers stale active hour after a crash before index flush" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    hour_path = Path.join([volume.root, "segments", camera | String.split(hour_key, "/")])

    write_segment(volume.root, camera, hour_key, 1_778_342_400_000)

    config = %Config{
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

    assert %{status: "ok", summary: %{segments: 1}} =
             CatalogAudit.audit(config, status_snapshot: status_snapshot)

    write_segment(volume.root, camera, hour_key, 1_778_342_404_000)

    assert %{status: "ok", summary: %{hours: 1, segments: 2}} =
             CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert {:ok, hour_index} = HourIndex.load(hour_path)

    assert Enum.map(hour_index.segments, & &1.filename) == [
             "1778342400000.fmp4",
             "1778342404000.fmp4"
           ]

    assert {:ok, catalog} = GlobalCatalog.load(volume)
    assert [%{summary: %{count: 2}}] = get_in(catalog, [:cameras, camera, hour_key])

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "skips raw implicit legacy storage fixtures by default" do
    report = CatalogAudit.audit(%Config{dvr_root: tmp_dir()})

    assert report.status == "skipped"
    assert report.reason == "implicit_legacy_storage"
    assert report.volumes == []
  end

  test "audits loader default single-volume storage" do
    root = tmp_dir()
    File.mkdir_p!(Path.join([root, "segments", "cam1", "2026-05-09", "12"]))

    File.write!(
      Path.join([root, "segments", "cam1", "2026-05-09", "12", "20260509_120000.m4s"]),
      "segment"
    )

    assert {:ok, config} = SesameDvr.Config.Loader.from_map(%{"dvrRoot" => root, "cameras" => []})

    report =
      CatalogAudit.audit(config,
        status_snapshot: %{volumes: [%{id: "default", online: true, writable: true}]}
      )

    assert report.status == "ok"
    assert report.summary.segments == 1

    assert {:ok, catalog} = GlobalCatalog.load(%Volume{id: "default", root: root})
    assert [%{summary: %{count: 1}}] = get_in(catalog, [:cameras, "cam1", "2026-05-09/12"])

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "imports legacy segment snapshots when auditing implicit legacy storage" do
    root = tmp_dir()
    camera = "cam1"
    camera_path = Path.join([root, "segments", camera])
    relative = Path.join(["2026-05-09", "12", "20260509_120000.m4s"])
    hour_path = Path.dirname(Path.join(camera_path, relative))
    File.mkdir_p!(hour_path)
    File.write!(Path.join(camera_path, relative), "segment")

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

    report =
      CatalogAudit.audit(%Config{dvr_root: root, segment_duration: 4},
        include_implicit_legacy?: true,
        status_snapshot: %{volumes: [%{id: "default", online: true, writable: true}]}
      )

    assert report.status == "ok"
    assert report.summary.hours == 1
    assert report.summary.segments == 1

    assert {:ok, hour_index} = HourIndex.load(hour_path)
    assert [%{filename: "20260509_120000.m4s", duration: 3.75}] = hour_index.segments

    assert {:ok, catalog} = GlobalCatalog.load(%Volume{id: "default", root: root})
    assert [%{summary: %{count: 1}}] = get_in(catalog, [:cameras, camera, "2026-05-09/12"])

    on_exit(fn -> File.rm_rf(root) end)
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
