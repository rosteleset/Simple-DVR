defmodule SesameDvr.Storage.RecordingStatusCacheTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Retention.PathDeleteBlockState
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.RecordingStatusCache

  setup do
    RecordingStatusCache.clear()
    PathDeleteBlockState.clear()

    on_exit(fn ->
      RecordingStatusCache.clear()
      PathDeleteBlockState.clear()
    end)
  end

  test "serves expired entries as stale while refreshing asynchronously when requested" do
    config = %Config{storage: %Storage{mode: "multi_volume", volumes: []}}

    assert [] =
             RecordingStatusCache.ranges(config, "cam1",
               status_snapshot: %{volumes: []},
               recording_status_cache_ttl_ms: 1
             )

    Process.sleep(2)

    assert [] =
             RecordingStatusCache.ranges(config, "cam1",
               status_snapshot: %{volumes: []},
               recording_status_cache_ttl_ms: 1,
               recording_status_cache_stale_while_revalidate: true,
               recording_status_cache_stale_ttl_ms: 60_000
             )

    assert %{staleHits: 1, cacheEntries: 1} = RecordingStatusCache.stats()
  end

  test "serves cached actual CIDX ranges without legacy delete overlay" do
    unique = System.unique_integer([:positive])
    camera_name = "recording_status_cache_cam_#{unique}"
    volume_root = Path.join(System.tmp_dir!(), "sesame-dvr-recording-status-cache-#{unique}")
    volume = %Volume{id: "recording-status-cache-#{unique}", root: volume_root}
    config = %Config{segment_duration: 4, storage: %Storage{volumes: [volume]}}
    hour_key = "2026/06/27/10"
    unix_ms = DateTime.to_unix(~U[2026-06-27 10:15:00Z], :millisecond)
    hour_path = Path.join([volume_root, "segments", camera_name | String.split(hour_key, "/")])
    segment_path = Path.join(hour_path, "#{unix_ms}.fmp4")
    status_snapshot = %{volumes: [%{id: volume.id, online: true}]}

    File.mkdir_p!(hour_path)
    File.write!(segment_path, "segment")

    on_exit(fn -> File.rm_rf(volume_root) end)

    assert :ok =
             ActualIndexState.segment_committed(
               volume,
               camera_name,
               hour_key,
               hour_path,
               segment_path,
               %{
                 unix_ms: unix_ms,
                 duration_ms: 4_000,
                 bytes: 7,
                 native_hour_index: %{generation: 1}
               }
             )

    assert [%{from: 1_782_555_300, duration: 4}] =
             RecordingStatusCache.ranges(config, camera_name,
               status_snapshot: status_snapshot,
               recording_status_cache_ttl_ms: 60_000
             )

    :ok =
      PathDeleteBlockState.mark_delete_queued(%{
        type: :file,
        path: segment_path,
        volume_id: volume.id,
        camera: camera_name,
        hour_key: hour_key,
        hour_path: hour_path
      })

    assert [%{from: 1_782_555_300, duration: 4}] =
             RecordingStatusCache.ranges(config, camera_name,
               status_snapshot: status_snapshot,
               recording_status_cache_ttl_ms: 60_000
             )

    assert %{hits: 1, misses: 1, cacheEntries: 1} = RecordingStatusCache.stats()
  end
end
