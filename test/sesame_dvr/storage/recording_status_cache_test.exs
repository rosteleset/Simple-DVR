defmodule SesameDvr.Storage.RecordingStatusCacheTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Storage.RecordingStatusCache

  setup do
    RecordingStatusCache.clear()
    on_exit(fn -> RecordingStatusCache.clear() end)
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
end
