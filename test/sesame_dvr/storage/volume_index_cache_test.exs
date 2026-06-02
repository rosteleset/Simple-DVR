defmodule SesameDvr.Storage.VolumeIndexCacheTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Storage.VolumeIndexCache

  setup do
    VolumeIndexCache.clear()
    on_exit(fn -> VolumeIndexCache.clear() end)
  end

  test "reuses cached volume index loads" do
    parent = self()

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{cameras: %{"cam1" => %{}}}}
    end

    assert {:ok, %{cameras: %{"cam1" => %{}}}} =
             VolumeIndexCache.get_or_load("/tmp/volume/.sesame-dvr/volume_index.term", loader)

    assert {:ok, %{cameras: %{"cam1" => %{}}}} =
             VolumeIndexCache.get_or_load("/tmp/volume/.sesame-dvr/volume_index.term", loader)

    assert_receive :loaded
    refute_receive :loaded, 50
    assert VolumeIndexCache.size() == 1
  end

  test "invalidates cached volume index loads" do
    parent = self()

    loader = fn version ->
      fn ->
        send(parent, {:loaded, version})
        {:ok, %{version: version}}
      end
    end

    path = "/tmp/volume/.sesame-dvr/volume_index.term"

    assert {:ok, %{version: 1}} = VolumeIndexCache.get_or_load(path, loader.(1))
    VolumeIndexCache.invalidate(path)
    assert {:ok, %{version: 2}} = VolumeIndexCache.get_or_load(path, loader.(2))

    assert_receive {:loaded, 1}
    assert_receive {:loaded, 2}
  end

  test "reuses cached volume index path listings" do
    parent = self()
    dir = "/tmp/volume/.sesame-dvr"

    loader = fn ->
      send(parent, :listed)
      [Path.join(dir, "volume_index.term")]
    end

    assert ["/tmp/volume/.sesame-dvr/volume_index.term"] =
             VolumeIndexCache.get_or_list_paths(:volume_index_paths, dir, loader)

    assert ["/tmp/volume/.sesame-dvr/volume_index.term"] =
             VolumeIndexCache.get_or_list_paths(:volume_index_paths, dir, loader)

    assert_receive :listed
    refute_receive :listed, 50
    assert VolumeIndexCache.size() == 1
  end

  test "VolumeIndex.load uses cached path listing and decoded index" do
    root =
      Path.join(System.tmp_dir!(), "volume_index_cache_#{System.unique_integer([:positive])}")

    volume = %Volume{id: "volume-a", root: root}

    assert {:ok, _index} =
             VolumeIndex.save(volume, %{
               cameras: %{"cam1" => %{segment_count: 1, updated_at_unix: 1}}
             })

    VolumeIndexCache.clear()

    assert {:ok, %{cameras: %{"cam1" => %{segment_count: 1}}}} = VolumeIndex.load(volume)
    assert VolumeIndexCache.size() >= 2

    File.rm!(VolumeIndex.path(volume))

    assert {:ok, %{cameras: %{"cam1" => %{segment_count: 1}}}} = VolumeIndex.load(volume)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "VolumeIndex.load ignores shard summaries after compact writer exists" do
    root =
      Path.join(System.tmp_dir!(), "volume_index_compact_#{System.unique_integer([:positive])}")

    volume = %Volume{id: "volume-a", root: root}

    assert {:ok, _index} =
             VolumeIndex.save(
               volume,
               %{cameras: %{"stale" => %{segment_count: 1, updated_at_unix: 1}}},
               writer_id: "volume-a-catalog-shard-7"
             )

    VolumeIndexCache.clear()
    assert {:ok, %{cameras: %{"stale" => _}}} = VolumeIndex.load(volume)

    assert {:ok, _index} =
             VolumeIndex.save(
               volume,
               %{cameras: %{"fresh" => %{segment_count: 2, updated_at_unix: 2}}},
               writer_id: "volume-a-catalog"
             )

    VolumeIndexCache.clear()

    assert {:ok, %{cameras: cameras}} = VolumeIndex.load(volume)
    assert Map.has_key?(cameras, "fresh")
    refute Map.has_key?(cameras, "stale")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "save refreshes cached volume index loads" do
    root =
      Path.join(System.tmp_dir!(), "volume_index_cache_#{System.unique_integer([:positive])}")

    volume = %Volume{id: "volume-a", root: root}

    assert {:ok, _index} =
             VolumeIndex.save(volume, %{
               cameras: %{"cam1" => %{segment_count: 1, updated_at_unix: 1}}
             })

    assert {:ok, %{cameras: %{"cam1" => %{segment_count: 1}}}} = VolumeIndex.load(volume)

    assert {:ok, _index} =
             VolumeIndex.save(volume, %{
               cameras: %{"cam1" => %{segment_count: 2, updated_at_unix: 2}}
             })

    assert {:ok, %{cameras: %{"cam1" => %{segment_count: 2}}}} = VolumeIndex.load(volume)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "VolumeIndex cache_loaded_index keeps hierarchy index in shared ETS cache" do
    root =
      Path.join(
        System.tmp_dir!(),
        "volume_index_writer_cache_#{System.unique_integer([:positive])}"
      )

    volume = %Volume{id: "volume-a", root: root}
    opts = [writer_id: "writer-a", load_writer_only: true, cache_loaded_index: true]

    assert {:ok, _index} =
             VolumeIndex.save(
               volume,
               %{cameras: %{"cam1" => %{segment_count: 1, updated_at_unix: 1}}},
               opts
             )

    assert VolumeIndexCache.size() == 1
    refute Process.get({VolumeIndex, :writer_cache})

    assert {:ok, %{cameras: %{"cam1" => %{segment_count: 1}}}} = VolumeIndex.load(volume, opts)

    File.rm!(VolumeIndex.path(volume, writer_id: "writer-a"))

    assert {:ok, %{cameras: %{"cam1" => %{segment_count: 1}}}} = VolumeIndex.load(volume, opts)
    assert VolumeIndexCache.size() == 1
    refute Process.get({VolumeIndex, :writer_cache})

    on_exit(fn -> File.rm_rf(root) end)
  end
end
