defmodule SesameDvr.Onvif.MotionTimelineCacheTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Onvif.MotionTimelineCache

  setup do
    MotionTimelineCache.clear()

    old_ttl = Application.get_env(:sesame_dvr, :motion_timeline_cache_ttl_ms)
    old_max = Application.get_env(:sesame_dvr, :motion_timeline_cache_max_entries)

    Application.put_env(:sesame_dvr, :motion_timeline_cache_ttl_ms, 60_000)
    Application.put_env(:sesame_dvr, :motion_timeline_cache_max_entries, 16)

    on_exit(fn ->
      restore_app_env(:motion_timeline_cache_ttl_ms, old_ttl)
      restore_app_env(:motion_timeline_cache_max_entries, old_max)
      MotionTimelineCache.clear()
    end)

    :ok
  end

  test "caches identical motion timeline windows" do
    {:ok, agent} = Agent.start_link(fn -> 0 end)

    builder = fn ->
      Agent.update(agent, &(&1 + 1))

      %{
        stream: "cam1",
        from: 1_000,
        to: 2_000,
        bucketSeconds: 60,
        devices: [%{id: "dev1"}],
        intervals: [%{deviceId: "dev1", state: "motion", from: 1_000, to: 1_060}]
      }
    end

    assert %{intervals: [_]} = MotionTimelineCache.get("cam1", 1_000, 2_000, 60, 123, builder)
    assert %{intervals: [_]} = MotionTimelineCache.get("cam1", 1_000, 2_000, 60, 123, builder)

    assert Agent.get(agent, & &1) == 1

    assert %{
             cacheEntries: 1,
             hits: 1,
             misses: 1,
             syncBuilds: 1,
             syncBuildMsMin: min_ms,
             syncBuildMsMax: max_ms
           } = MotionTimelineCache.stats()

    assert is_integer(min_ms)
    assert is_integer(max_ms)
  end

  test "expires cached motion timeline windows by ttl" do
    Application.put_env(:sesame_dvr, :motion_timeline_cache_ttl_ms, 1)
    {:ok, agent} = Agent.start_link(fn -> 0 end)

    builder = fn ->
      Agent.update(agent, &(&1 + 1))
      %{stream: "cam1", intervals: []}
    end

    MotionTimelineCache.get("cam1", 1_000, 2_000, 0, 123, builder)
    Process.sleep(5)
    MotionTimelineCache.get("cam1", 1_000, 2_000, 0, 123, builder)

    assert Agent.get(agent, & &1) == 2
    assert %{misses: 2, expired: expired} = MotionTimelineCache.stats()
    assert expired >= 1
  end

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)
end
