defmodule SesameDvr.Storage.HourIndexCacheTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Storage.HourIndexCache

  setup do
    HourIndexCache.clear()
    on_exit(fn -> HourIndexCache.clear() end)
  end

  test "reuses cached hour index for the same volume path and generation" do
    parent = self()

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{generation: 1, segments: []}}
    end

    assert {:ok, %{generation: 1}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader)

    assert {:ok, %{generation: 1}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader)

    assert_receive :loaded
    refute_receive :loaded, 50
    assert HourIndexCache.size() == 1
  end

  test "invalidates cached hour index when generation changes" do
    parent = self()

    loader_v1 = fn ->
      send(parent, {:loaded, 1})
      {:ok, %{generation: 1, segments: []}}
    end

    loader_v2 = fn ->
      send(parent, {:loaded, 2})
      {:ok, %{generation: 2, segments: []}}
    end

    assert {:ok, %{generation: 1}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader_v1)

    assert {:ok, %{generation: 2}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 2, loader_v2)

    assert_receive {:loaded, 1}
    assert_receive {:loaded, 2}
    assert HourIndexCache.size() == 1
  end

  test "expires cached hour index entries by ttl" do
    parent = self()

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{generation: 1, segments: []}}
    end

    assert {:ok, %{generation: 1}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader,
               hour_index_cache_ttl_ms: 1
             )

    Process.sleep(5)

    assert {:ok, %{generation: 1}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader,
               hour_index_cache_ttl_ms: 1
             )

    assert_receive :loaded
    assert_receive :loaded
    assert HourIndexCache.size() == 1
  end

  test "does not cache placements without a generation" do
    parent = self()

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{segments: []}}
    end

    assert {:ok, %{segments: []}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", nil, loader)

    assert {:ok, %{segments: []}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", nil, loader)

    assert_receive :loaded
    assert_receive :loaded
    assert HourIndexCache.size() == 0
  end
end
