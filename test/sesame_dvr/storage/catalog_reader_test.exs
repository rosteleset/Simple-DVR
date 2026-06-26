defmodule SesameDvr.Storage.CatalogReaderTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeIndex

  test "reads online ranges and entries across volume catalogs" do
    root = tmp_dir()
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "b")}

    write_segment(volume_a.root, "cam1", "2026/05/09/16", 1_778_342_400_000)
    write_segment(volume_b.root, "cam1", "2026/05/09/16", 1_778_342_404_000)
    write_segment(volume_b.root, "cam1", "2026/05/09/17", 1_778_346_000_000)

    config = config([volume_a, volume_b])
    status_snapshot = online_status([volume_a, volume_b])

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert [
             %{from: 1_778_342_400, duration: 8},
             %{from: 1_778_346_000, duration: 4}
           ] = CatalogReader.ranges(config, "cam1", status_snapshot: status_snapshot)

    entries =
      CatalogReader.entries_in_range(config, "cam1", 1_778_342_399, 1_778_342_410,
        status_snapshot: status_snapshot,
        read_from_actual_index?: false
      )

    assert Enum.map(entries, & &1.volume_id) == ["dvr-a", "dvr-b"]

    assert Enum.map(entries, & &1.relative) == [
             "2026/05/09/16/1778342400000.fmp4",
             "2026/05/09/16/1778342404000.fmp4"
           ]

    assert Enum.map(entries, & &1.full_path) == [
             Path.join([
               volume_a.root,
               "segments",
               "cam1",
               "2026",
               "05",
               "09",
               "16",
               "1778342400000.fmp4"
             ]),
             Path.join([
               volume_b.root,
               "segments",
               "cam1",
               "2026",
               "05",
               "09",
               "16",
               "1778342404000.fmp4"
             ])
           ]

    assert %{volume_id: "dvr-b", relative: "2026/05/09/17/1778346000000.fmp4"} =
             CatalogReader.latest_entry(config, "cam1",
               status_snapshot: status_snapshot,
               read_from_actual_index?: false
             )

    assert %{volume_id: "dvr-b", unix: 1_778_346_000, unix_ms: 1_778_346_000_000} =
             CatalogReader.latest_summary_entry(config, "cam1", status_snapshot: status_snapshot)

	    assert %{
	             total_count: 3,
	             entries: [
	               %{relative: "2026/05/09/16/1778342404000.fmp4"},
	               %{relative: "2026/05/09/17/1778346000000.fmp4"}
	             ]
	           } =
	             CatalogReader.live_entries(config, "cam1", 2,
	               status_snapshot: status_snapshot,
	               read_from_actual_index?: false
	             )

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "excludes offline volume catalogs from read view" do
    root = tmp_dir()
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "b")}

    write_segment(volume_a.root, "cam1", "2026/05/09/16", 1_778_342_400_000)
    write_segment(volume_b.root, "cam1", "2026/05/09/17", 1_778_346_000_000)

    config = config([volume_a, volume_b])

    assert %{status: "ok"} =
             CatalogAudit.audit(config, status_snapshot: online_status([volume_a, volume_b]))

    offline_snapshot = %{volumes: [%{id: "dvr-a", online: true}, %{id: "dvr-b", online: false}]}
    view = CatalogReader.load(config, status_snapshot: offline_snapshot)

    assert [%{id: "dvr-b", state: "offline"}] = view.unavailableVolumes

    assert [
             %{
               reason: "volume_offline",
               camera: "cam1",
               volumeId: "dvr-b",
               state: "offline",
               detail: "offline"
             }
           ] = CatalogReader.gap_reasons(config, "cam1", view: view)

    assert [%{from: 1_778_342_400, duration: 4}] =
             CatalogReader.ranges(config, "cam1", status_snapshot: offline_snapshot)

    entries =
      CatalogReader.entries_in_range(config, "cam1", 1_778_342_000, 1_778_350_000,
        status_snapshot: offline_snapshot,
        read_from_actual_index?: false
      )

    assert Enum.map(entries, & &1.volume_id) == ["dvr-a"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "recovers a missing volume index when audited" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}

    write_segment(volume.root, "cam1", "2026/05/09/16", 1_778_342_400_000)

    config = config([volume])
    status_snapshot = online_status([volume])

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert [%{from: 1_778_342_400, duration: 4}] =
             CatalogReader.ranges(config, "cam1", status_snapshot: status_snapshot)

    assert File.regular?(VolumeIndex.path(volume))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "dedupes duplicate segments and marks size conflicts" do
    root = tmp_dir()
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "b")}
    unix_ms = 1_778_342_400_000

    write_segment(volume_a.root, "cam1", "2026/05/09/16", unix_ms, "same")
    write_segment(volume_b.root, "cam1", "2026/05/09/16", unix_ms, "same")

    config = config([volume_a, volume_b])
    status_snapshot = online_status([volume_a, volume_b])

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert [%{volume_id: "dvr-a", conflict: nil}] =
             CatalogReader.entries_in_range(config, "cam1", 1_778_342_399, 1_778_342_405,
               log_conflicts: false,
               read_from_actual_index?: false
             )
             |> Enum.map(&Map.put_new(&1, :conflict, nil))

    write_segment(volume_b.root, "cam1", "2026/05/09/16", unix_ms, "diff")
    remove_hour_indexes(hour_path(volume_b.root, "cam1", "2026/05/09/16"))

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert [
             %{
               volume_id: "dvr-a",
               conflict: true,
               conflict_alternatives: equal_size_alternatives
             }
           ] =
             CatalogReader.entries_in_range(config, "cam1", 1_778_342_399, 1_778_342_405,
               log_conflicts: false,
               read_from_actual_index?: false
             )

    assert Enum.map(equal_size_alternatives, & &1.size) == [4, 4]
    assert equal_size_alternatives |> Enum.map(& &1.checksum) |> Enum.uniq() |> length() == 2

    write_segment(volume_b.root, "cam1", "2026/05/09/16", unix_ms, "different-size")
    remove_hour_indexes(hour_path(volume_b.root, "cam1", "2026/05/09/16"))

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert [
             %{
               volume_id: "dvr-a",
               conflict: true,
               conflict_alternatives: alternatives
             }
           ] =
             CatalogReader.entries_in_range(config, "cam1", 1_778_342_399, 1_778_342_405,
               log_conflicts: false,
               read_from_actual_index?: false
             )

    assert Enum.map(alternatives, & &1.size) == [4, 14]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "normalizes duplicate camera index placements before reading entries" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    unix_ms = 1_778_342_400_000

    write_segment(volume.root, "cam1", "2026/05/09/16", unix_ms)

    config = config([volume])
    status_snapshot = online_status([volume])

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)
    assert {:ok, camera_index} = CameraIndex.load(volume, "cam1")
    assert [placement] = camera_index.hours["2026/05/09/16"]

    duplicated_index = put_in(camera_index, [:hours, "2026/05/09/16"], [placement, placement])
    assert {:ok, _index} = CameraIndex.save(volume, "cam1", duplicated_index)

    assert {:ok, normalized_index} = CameraIndex.load(volume, "cam1")
    assert [_placement] = normalized_index.hours["2026/05/09/16"]

    assert [%{relative: "2026/05/09/16/1778342400000.fmp4", volume_id: "dvr-a"}] =
             CatalogReader.entries_in_range(config, "cam1", 1_778_342_399, 1_778_342_405,
               status_snapshot: status_snapshot,
               read_from_actual_index?: false
             )

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "deletes hours from every camera index shard" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}

    write_segment(volume.root, "cam1", "2026/05/09/16", 1_778_342_400_000)
    write_segment(volume.root, "cam1", "2026/05/09/17", 1_778_346_000_000)

    config = config([volume])
    status_snapshot = online_status([volume])

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)
    assert {:ok, camera_index} = CameraIndex.load(volume, "cam1")

    assert {:ok, _index} =
             CameraIndex.save(volume, "cam1", camera_index, writer_id: "dvr-a-catalog-shard-7")

    assert :ok = CameraIndex.delete_hours(volume, "cam1", ["2026/05/09/16"])

    assert {:ok, cleaned_index} = CameraIndex.load(volume, "cam1")
    refute Map.has_key?(cleaned_index.hours, "2026/05/09/16")
    assert Map.has_key?(cleaned_index.hours, "2026/05/09/17")

    assert [%{from: 1_778_346_000, duration: 4}] =
             CatalogReader.ranges(config, "cam1", status_snapshot: status_snapshot)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "catalog upsert compacts retention tombstoned hours from writer shard" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    base_writer_id = HourIndex.writer_id_for_volume(volume)
    catalog_writer_id = "#{base_writer_id}-catalog-shard-7"
    retention_writer_id = "#{base_writer_id}-retention-shard-7"
    expired_hour = "2026/05/09/16"
    retained_hour = "2026/05/09/17"

    write_segment(volume.root, camera, expired_hour, 1_778_342_400_000)
    write_segment(volume.root, camera, retained_hour, 1_778_346_000_000)

    expired_update = hour_update(volume, camera, expired_hour)
    retained_update = hour_update(volume, camera, retained_hour)

    catalog_opts = [
      writer_id: catalog_writer_id,
      hour_index_writer_id: base_writer_id,
      load_writer_only: true,
      validate_loaded_placements: false,
      compression_level: 0
    ]

    assert {:ok, _result} =
             CameraIndex.upsert_hours_with_stats(
               volume,
               [expired_update, retained_update],
               catalog_opts
             )

    assert {:ok, stale_index} = CameraIndex.load(volume, camera, catalog_opts)

    stale_index =
      update_in(stale_index, [:hours], fn hours ->
        Map.new(hours, fn {hour_key, placements} ->
          placements =
            Enum.map(List.wrap(placements), fn placement ->
              Map.put(placement, :ranges, get_in(placement, [:summary, :ranges]) || [])
            end)

          {hour_key, placements}
        end)
      end)

    assert {:ok, _index} = CameraIndex.save(volume, camera, stale_index, catalog_opts)

    assert :ok =
             CameraIndex.tombstone_hours(volume, camera, [expired_hour],
               writer_id: retention_writer_id,
               hour_index_writer_id: base_writer_id,
               load_writer_only: true,
               validate_loaded_placements: false,
               compression_level: 0
             )

    assert {:ok, _result} =
             CameraIndex.upsert_hours_with_stats(
               volume,
               [retained_update],
               Keyword.put(catalog_opts, :compact_retention_tombstones, true)
             )

    assert {:ok, compacted_index} = CameraIndex.load(volume, camera, catalog_opts)
    refute Map.has_key?(compacted_index.hours, expired_hour)

    assert [%{summary: %{ranges: ranges}} = placement] =
             Map.fetch!(compacted_index.hours, retained_hour)

    assert is_list(ranges)
    refute Map.has_key?(placement, :ranges)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "catalog upsert can skip retention tombstone compaction and stay logically correct" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    base_writer_id = HourIndex.writer_id_for_volume(volume)
    catalog_writer_id = "#{base_writer_id}-catalog-shard-7"
    retention_writer_id = "#{base_writer_id}-retention-shard-7"
    expired_hour = "2026/05/09/16"
    retained_hour = "2026/05/09/17"

    write_segment(volume.root, camera, expired_hour, 1_778_342_400_000)
    write_segment(volume.root, camera, retained_hour, 1_778_346_000_000)

    expired_update = hour_update(volume, camera, expired_hour)
    retained_update = hour_update(volume, camera, retained_hour)

    catalog_opts = [
      writer_id: catalog_writer_id,
      hour_index_writer_id: base_writer_id,
      load_writer_only: true,
      validate_loaded_placements: false,
      compression_level: 0
    ]

    assert {:ok, _result} =
             CameraIndex.upsert_hours_with_stats(
               volume,
               [expired_update, retained_update],
               catalog_opts
             )

    assert {:ok, _retention_index, _stats} =
             CameraIndex.apply_hour_changes_with_stats(
               volume,
               camera,
               [expired_hour],
               [],
               writer_id: retention_writer_id,
               hour_index_writer_id: base_writer_id,
               load_writer_only: true,
               validate_loaded_placements: false,
               compression_level: 0
             )

    assert {:ok, _result} =
             CameraIndex.upsert_hours_with_stats(
               volume,
               [retained_update],
               catalog_opts
             )

    assert {:ok, catalog_writer_index} = CameraIndex.load(volume, camera, catalog_opts)
    assert Map.has_key?(catalog_writer_index.hours, expired_hour)

    assert {:ok, logical_index} =
             CameraIndex.load(volume, camera, validate_loaded_placements: false)

    refute Map.has_key?(logical_index.hours, expired_hour)
    assert Map.has_key?(logical_index.hours, retained_hour)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "can read archive range directly from hour indexes without camera or volume index" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    hour_key = "2026/05/09/16"
    unix_ms = 1_778_342_400_000

    write_segment(volume.root, "cam1", hour_key, unix_ms)

    config = config([volume])
    status_snapshot = online_status([volume])
    hour_path = hour_path(volume.root, "cam1", hour_key)

    assert {:ok, _index} = HourIndex.rebuild("cam1", hour_key, hour_path)
    assert {:ok, _index} = VolumeIndex.rebuild(volume, camera_names: ["cam1"])
    _ = File.rm(CameraIndex.path(volume, "cam1"))
    _ = File.rm(VolumeIndex.path(volume))

    assert [
             %{relative: "2026/05/09/16/1778342400000.fmp4", volume_id: "dvr-a"}
           ] =
             CatalogReader.entries_in_range(config, "cam1", 1_778_342_399, 1_778_342_405,
               status_snapshot: status_snapshot,
               direct_hour_index_lookup: true,
               read_from_actual_index?: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false
             )

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "camera range reads can skip rebuilding missing camera indexes from hour dirs" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    hour_key = "2026/05/09/16"
    unix_ms = 1_778_342_400_000
    unix = div(unix_ms, 1_000)

    hour_path = hour_path(volume.root, "cam1", hour_key)
    config = config([volume])
    status_snapshot = online_status([volume])

    assert :ok =
             HourIndex.save(
               hour_path,
               %{
                 camera: "cam1",
                 hour_key: hour_key,
                 hour_path: hour_path,
                 generation: 1,
                 segments: [],
                 summary: %{
                   count: 1,
                   bytes: 7,
                   ranges: [%{from: unix, duration: 4}],
                   from_unix_ms: unix_ms,
                   to_unix_ms: unix_ms
                 }
               },
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume)
             )

    refute File.exists?(CameraIndex.path(volume, "cam1"))

    assert [] =
             CameraIndex.ranges(config, "cam1",
               status_snapshot: status_snapshot,
               rebuild_missing_camera_index: false,
               read_from_actual_index?: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false
             )

    assert [%{from: ^unix, duration: 4}] =
             CameraIndex.ranges(config, "cam1",
               status_snapshot: status_snapshot,
               read_from_actual_index?: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false
             )

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "ignores stale camera index placements without segment files" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    hour_key = "2026/05/09/16"
    unix_ms = 1_778_342_400_000

    write_segment(volume.root, "cam1", hour_key, unix_ms)

    config = config([volume])
    status_snapshot = online_status([volume])

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert [%{from: 1_778_342_400, duration: 4}] =
             CatalogReader.ranges(config, "cam1", status_snapshot: status_snapshot)

    File.rm!(Path.join(hour_path(volume.root, "cam1", hour_key), "#{unix_ms}.fmp4"))

    assert {:ok, hot_index} = CameraIndex.load(volume, "cam1", validate_loaded_placements: false)
    assert Map.has_key?(hot_index.hours, hour_key)

    assert {:ok, cleaned_index} = CameraIndex.load(volume, "cam1")
    refute Map.has_key?(cleaned_index.hours, hour_key)

    assert [] = CatalogReader.ranges(config, "cam1", status_snapshot: status_snapshot)

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp config(volumes) do
    %Config{
      segment_duration: 4,
      storage: %Storage{
        mode: "multi_volume",
        volumes: volumes,
        write_policy: %WritePolicy{type: "weighted_round_robin", scope: "camera"}
      }
    }
  end

  defp online_status(volumes) do
    %{volumes: Enum.map(volumes, &%{id: &1.id, online: true, writable: true})}
  end

  defp write_segment(root, camera, hour_key, unix_ms, body \\ "segment") do
    path = hour_path(root, camera, hour_key)
    File.mkdir_p!(path)
    File.write!(Path.join(path, "#{unix_ms}.fmp4"), body)
  end

  defp hour_update(%Volume{} = volume, camera, hour_key) do
    hour_path = hour_path(volume.root, camera, hour_key)

    assert {:ok, hour_index} =
             HourIndex.ensure(camera, hour_key, hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               compression_level: 0
             )

    %{
      camera: camera,
      hour_key: hour_key,
      hour_path: hour_path,
      hour_index: hour_index
    }
  end

  defp hour_path(root, camera, hour_key) do
    Path.join([root, "segments", camera | String.split(hour_key, "/")])
  end

  defp remove_hour_indexes(hour_path) do
    hour_path
    |> HourIndex.paths()
    |> Enum.each(&File.rm/1)
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_catalog_reader_#{System.unique_integer([:positive])}")
  end
end
