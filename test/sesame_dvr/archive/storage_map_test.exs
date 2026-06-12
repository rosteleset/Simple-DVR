defmodule SesameDvr.Archive.StorageMapTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Archive.StorageMap
  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexCache
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Storage.VolumeIndexCache

  setup do
    CameraIndexCache.clear()
    VolumeIndexCache.clear()

    on_exit(fn ->
      CameraIndexCache.clear()
      VolumeIndexCache.clear()
    end)

    :ok
  end

  test "builds an archive storage map from camera index hour summaries" do
    root = tmp_dir()
    volume_a = %Volume{id: "volume-a", root: Path.join(root, "volume-a")}
    volume_b = %Volume{id: "volume-b", root: Path.join(root, "volume-b")}

    assert {:ok, _index} =
             CameraIndex.save(
               volume_a,
               "cam-a",
               camera_index(volume_a, "cam-a", [
                 hour("2026/06/10/12", 1_000, 10),
                 hour("2026/06/10/13", 2_000, 20)
               ])
             )

    assert {:ok, _index} =
             CameraIndex.save(
               volume_b,
               "cam-b",
               camera_index(volume_b, "cam-b", [
                 hour("2026/06/10/12", 4_000, 40)
               ])
             )

    assert {:ok, _index} =
             VolumeIndex.save(volume_a, %{
               cameras: %{
                 "cam-a" => %{camera: "cam-a", hour_count: 2, segment_count: 30, bytes: 3_000}
               }
             })

    assert {:ok, _index} =
             VolumeIndex.save(volume_b, %{
               cameras: %{
                 "cam-b" => %{camera: "cam-b", hour_count: 1, segment_count: 40, bytes: 4_000}
               }
             })

    config = config(root, [volume_a, volume_b])

    assert {:ok, snapshot} = StorageMap.build_snapshot(config)

    assert snapshot.status == "ready"
    assert snapshot.volumeCount == 2
    assert snapshot.loadedVolumes == 2
    assert snapshot.cameraIndexCount == 2
    assert snapshot.hourCount == 2
    assert snapshot.cameraHourCount == 3
    assert snapshot.segmentCount == 70
    assert snapshot.bytes == 7_000

    assert %{
             hourKey: "2026/06/10/12",
             bytes: 5_000,
             segmentCount: 50,
             placementCount: 2,
             cameraCount: 2,
             volumeCount: 2
           } = Enum.find(snapshot.hours, &(&1.hourKey == "2026/06/10/12"))

    assert %{
             hourKey: "2026/06/10/13",
             bytes: 2_000,
             segmentCount: 20,
             placementCount: 1,
             cameraCount: 1,
             volumeCount: 1
           } = Enum.find(snapshot.hours, &(&1.hourKey == "2026/06/10/13"))

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp config(root, volumes) do
    %Config{
      dvr_root: root,
      storage: %Storage{
        mode: "multi_volume",
        volumes: volumes,
        write_policy: %WritePolicy{type: "single", volume_id: hd(volumes).id}
      }
    }
  end

  defp camera_index(%Volume{id: volume_id}, camera, hours) do
    hour_map =
      hours
      |> Enum.with_index(1)
      |> Map.new(fn {hour, generation} ->
        placement =
          hour
          |> Map.merge(%{
            hour_path: Path.join(["segments", camera | String.split(hour.hour_key, "/")]),
            index_file: ".hour_index.term",
            latest_segment_unix_ms: hour.to_unix_ms,
            generation: generation,
            status: :online,
            retention_pending: false,
            summary: %{
              count: hour.segment_count,
              bytes: hour.bytes,
              from_unix_ms: hour.from_unix_ms,
              to_unix_ms: hour.to_unix_ms,
              ranges: [%{from: div(hour.from_unix_ms, 1_000), duration: 3_600}]
            }
          })

        {hour.hour_key, [placement]}
      end)

    %{
      version: 1,
      volume_id: volume_id,
      camera: camera,
      updated_at_unix: System.system_time(:second),
      hour_count: map_size(hour_map),
      segment_count: Enum.reduce(hours, 0, &(&1.segment_count + &2)),
      bytes: Enum.reduce(hours, 0, &(&1.bytes + &2)),
      from_unix_ms: hours |> Enum.map(& &1.from_unix_ms) |> Enum.min(),
      to_unix_ms: hours |> Enum.map(& &1.to_unix_ms) |> Enum.max(),
      latest_segment_unix_ms: hours |> Enum.map(& &1.to_unix_ms) |> Enum.max(),
      hours: hour_map
    }
  end

  defp hour(hour_key, bytes, segment_count) do
    from_unix_ms = hour_key_unix_ms(hour_key)

    %{
      hour_key: hour_key,
      from_unix_ms: from_unix_ms,
      to_unix_ms: from_unix_ms + 3_600_000,
      bytes: bytes,
      segment_count: segment_count
    }
  end

  defp hour_key_unix_ms(hour_key) do
    [year, month, day, hour] =
      hour_key
      |> String.split("/")
      |> Enum.map(&String.to_integer/1)

    DateTime.new!(Date.new!(year, month, day), Time.new!(hour, 0, 0), "Etc/UTC")
    |> DateTime.to_unix(:millisecond)
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sesame_dvr_storage_map_#{System.unique_integer([:positive])}")
  end
end
