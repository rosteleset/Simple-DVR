defmodule SesameDvr.Storage.CameraIndexCacheTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Storage.CameraIndexCache

  setup do
    CameraIndexCache.clear()
    on_exit(fn -> CameraIndexCache.clear() end)
  end

  test "reuses cached camera index loads" do
    parent = self()

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{camera: "cam1", hours: %{}}}
    end

    assert {:ok, %{camera: "cam1"}} =
             CameraIndexCache.get_or_load("/tmp/cam1/.camera_index.term", loader)

    assert {:ok, %{camera: "cam1"}} =
             CameraIndexCache.get_or_load("/tmp/cam1/.camera_index.term", loader)

    assert_receive :loaded
    refute_receive :loaded, 50
    assert CameraIndexCache.size() == 1
  end

  test "invalidates cached camera index loads" do
    parent = self()

    loader = fn version ->
      fn ->
        send(parent, {:loaded, version})
        {:ok, %{version: version}}
      end
    end

    path = "/tmp/cam1/.camera_index.term"

    assert {:ok, %{version: 1}} = CameraIndexCache.get_or_load(path, loader.(1))
    CameraIndexCache.invalidate(path)
    assert {:ok, %{version: 2}} = CameraIndexCache.get_or_load(path, loader.(2))

    assert_receive {:loaded, 1}
    assert_receive {:loaded, 2}
  end

  test "put updates cached camera index loads without calling loader" do
    parent = self()
    path = "/tmp/cam1/.camera_index.term"

    CameraIndexCache.put(path, {:ok, %{version: 2}})

    assert {:ok, %{version: 2}} =
             CameraIndexCache.get_or_load(path, fn ->
               send(parent, :loaded)
               {:ok, %{version: 1}}
             end)

    refute_receive :loaded, 50
  end

  test "prunes camera index loads by memory pressure" do
    opts = [camera_index_cache_max_size: 10, camera_index_cache_max_bytes: 1]

    for version <- 1..3 do
      path = "/tmp/cam#{version}/.camera_index.term"
      index = %{version: version, hours: bulky_hours(version)}

      CameraIndexCache.put(path, {:ok, index}, opts)
    end

    assert CameraIndexCache.size() == 1
    assert CameraIndexCache.memory_bytes() > 0

    assert {:ok, %{version: 3}} =
             CameraIndexCache.get_or_load(
               "/tmp/cam3/.camera_index.term",
               fn -> flunk("newest entry should stay cached under byte pressure") end,
               opts
             )
  end

  test "reuses cached camera index path listings" do
    parent = self()
    dir = "/tmp/cam1"

    loader = fn ->
      send(parent, :listed)
      [Path.join(dir, ".camera_index.term")]
    end

    assert ["/tmp/cam1/.camera_index.term"] =
             CameraIndexCache.get_or_list_paths(:camera_index_paths, dir, loader)

    assert ["/tmp/cam1/.camera_index.term"] =
             CameraIndexCache.get_or_list_paths(:camera_index_paths, dir, loader)

    assert_receive :listed
    refute_receive :listed, 50
    assert CameraIndexCache.size() == 1
  end

  test "invalidates cached camera index path listings by directory" do
    parent = self()
    dir = "/tmp/cam1"

    loader = fn paths ->
      fn ->
        send(parent, {:listed, paths})
        paths
      end
    end

    assert ["a"] = CameraIndexCache.get_or_list_paths(:camera_index_paths, dir, loader.(["a"]))
    CameraIndexCache.invalidate_dir(dir)
    assert ["b"] = CameraIndexCache.get_or_list_paths(:camera_index_paths, dir, loader.(["b"]))

    assert_receive {:listed, ["a"]}
    assert_receive {:listed, ["b"]}
  end

  defp bulky_hours(version) do
    Map.new(1..200, fn hour ->
      {Integer.to_string(hour),
       [%{summary: %{count: version, padding: String.duplicate("x", 200)}}]}
    end)
  end
end
