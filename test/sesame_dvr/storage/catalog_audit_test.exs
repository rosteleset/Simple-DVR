defmodule SesameDvr.Storage.CatalogAuditTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexHidx
  alias SesameDvr.Storage.VolumeIndex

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
               |> String.replace_suffix(".term", HourIndexHidx.extension())
             ])
           )

    assert {:ok, camera_index_a} = CameraIndex.load(volume_a, "cam1")
    assert camera_index_a.hours["2026/05/09/12"] |> length() == 1

    assert {:ok, volume_index_a} = VolumeIndex.load(volume_a)
    assert %{hour_count: 1, segment_count: 1} = volume_index_a.cameras["cam1"]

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

    assert {:ok, camera_index} = CameraIndex.load(volume, camera)

    assert [%{summary: %{count: 2}}] = camera_index.hours[hour_key]

    assert {:ok, volume_index} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 2} = volume_index.cameras[camera]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "rebuild can recover camera and volume indexes from existing hour indexes" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    hour_path = Path.join([volume.root, "segments", camera | String.split(hour_key, "/")])
    unix_ms = 1_778_342_400_000
    segment_path = Path.join(hour_path, "#{unix_ms}.fmp4")
    write_segment(volume.root, camera, hour_key, unix_ms)

    config = %Config{
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

    assert {:ok, %{summary: %{count: 1}}} =
             HourIndex.rebuild(camera, hour_key, hour_path)

    File.rm!(segment_path)

    assert %{status: "ok", summary: %{hours: 1, segments: 1}} =
             CatalogAudit.audit(config,
               status_snapshot: status_snapshot,
               catalog_rebuild_mode: "indexes",
               force_camera_index_rebuild: true,
               prefer_existing_hour_indexes: true
             )

    assert {:ok, camera_index} =
             CameraIndex.load(volume, camera, validate_loaded_placements: false)

    assert [%{summary: %{count: 1}}] = camera_index.hours[hour_key]

    assert {:ok, volume_index} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 1} = volume_index.cameras[camera]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "hour-index rebuild only uses existing hour indexes and skips raw segment-only hours" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    indexed_camera = "cam-indexed"
    raw_camera = "cam-raw"
    indexed_hour_key = "2026/05/09/12"
    raw_hour_key = "2026/05/09/13"

    indexed_hour_path =
      Path.join([volume.root, "segments", indexed_camera | String.split(indexed_hour_key, "/")])

    indexed_unix_ms = 1_778_342_400_000
    raw_unix_ms = 1_778_346_000_000
    indexed_segment_path = Path.join(indexed_hour_path, "#{indexed_unix_ms}.fmp4")

    write_segment(volume.root, indexed_camera, indexed_hour_key, indexed_unix_ms)
    write_segment(volume.root, raw_camera, raw_hour_key, raw_unix_ms)

    config = %Config{
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

    assert {:ok, %{summary: %{count: 1}}} =
             HourIndex.rebuild(indexed_camera, indexed_hour_key, indexed_hour_path)

    File.rm!(indexed_segment_path)

    assert %{status: "ok", summary: %{cameras: 1, hours: 1, segments: 1}} =
             CatalogAudit.audit(config,
               status_snapshot: status_snapshot,
               catalog_rebuild_mode: "hour-indexes",
               force_camera_index_rebuild: true,
               prefer_existing_hour_indexes: true,
               strict_existing_hour_indexes: true,
               rebuild_hour_indexes: false,
               include_mp4_info: false
             )

    assert {:ok, camera_index} =
             CameraIndex.load(volume, indexed_camera, validate_loaded_placements: false)

    assert [%{summary: %{count: 1}}] = camera_index.hours[indexed_hour_key]
    assert CameraIndex.load(volume, raw_camera, validate_loaded_placements: false) == :error

    assert {:ok, volume_index} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 1} = volume_index.cameras[indexed_camera]
    refute Map.has_key?(volume_index.cameras, raw_camera)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "rebuild repairs missing bytes in existing writer camera indexes" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    payload = "segment"

    write_segment(volume.root, camera, hour_key, 1_778_342_400_000, payload)

    config = %Config{
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert {:ok, camera_index} = CameraIndex.load(volume, camera)
    assert [placement] = camera_index.hours[hour_key]
    assert placement.bytes == byte_size(payload)

    writer_id = "#{HourIndex.writer_id_for_volume(volume)}-catalog-shard-7"

    stale_placement =
      placement
      |> drop_placement_bytes()
      |> Map.put(:generation, (Map.get(placement, :generation) || 0) + 1)

    stale_index =
      camera_index
      |> Map.put(:writer_id, writer_id)
      |> Map.put(:deleted_hours, ["2026/05/09/11"])
      |> put_in([:hours, hour_key], [stale_placement])
      |> Map.put(:bytes, 0)

    assert {:ok, _index} = CameraIndex.save(volume, camera, stale_index, writer_id: writer_id)

    assert {:ok, dirty_index} =
             CameraIndex.load(volume, camera, validate_loaded_placements: false)

    assert unknown_camera_bytes(dirty_index) == 1

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert {:ok, healed_index} =
             CameraIndex.load(volume, camera, validate_loaded_placements: false)

    assert unknown_camera_bytes(healed_index) == 0
    assert [healed_placement] = healed_index.hours[hour_key]
    assert healed_placement.bytes == byte_size(payload)

    assert {:ok, healed_shard} =
             CameraIndex.load(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert healed_shard.deleted_hours == ["2026/05/09/11"]
    assert [healed_shard_placement] = healed_shard.hours[hour_key]
    assert healed_shard_placement.bytes == byte_size(payload)
    assert get_in(healed_shard_placement, [:summary, :bytes]) == byte_size(payload)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "audits raw configs through default storage" do
    report = CatalogAudit.audit(%Config{dvr_root: tmp_dir()})

    assert report.status == "skipped"
    assert report.mode == "single_volume"
    assert [%{id: "default", reason: "root_missing"}] = report.volumes
  end

  test "audits loader default single-volume storage" do
    root = tmp_dir()
    File.mkdir_p!(Path.join([root, "segments", "cam1", "2026", "05", "09", "12"]))

    File.write!(
      Path.join([root, "segments", "cam1", "2026", "05", "09", "12", "1778342400000.fmp4"]),
      "segment"
    )

    assert {:ok, config} = SesameDvr.Config.Loader.from_map(%{"dvrRoot" => root, "cameras" => []})

    report =
      CatalogAudit.audit(config,
        status_snapshot: %{volumes: [%{id: "default", online: true, writable: true}]}
      )

    assert report.status == "ok"
    assert report.summary.segments == 1

    volume = %Volume{id: "default", root: root}

    assert {:ok, camera_index} = CameraIndex.load(volume, "cam1")
    assert [%{summary: %{count: 1}}] = camera_index.hours["2026/05/09/12"]

    assert {:ok, volume_index} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 1} = volume_index.cameras["cam1"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp volume_report(report, id), do: Enum.find(report.volumes, &(&1.id == id))

  defp write_segment(root, camera, hour_key, unix_ms, payload \\ "segment") do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), payload)
  end

  defp drop_placement_bytes(placement) do
    placement = Map.delete(placement, :bytes)

    case Map.get(placement, :summary) do
      summary when is_map(summary) -> Map.put(placement, :summary, Map.delete(summary, :bytes))
      _other -> placement
    end
  end

  defp unknown_camera_bytes(%{hours: hours}) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.count(fn placement ->
      case Map.get(placement, :bytes) do
        bytes when is_integer(bytes) and bytes > 0 -> false
        _other -> true
      end
    end)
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
