defmodule SesameDvr.Storage.CameraIndexCacheTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexCache
  alias SesameDvr.Storage.CameraIndexCidx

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
        {:ok, %{version: version, hours: %{}}}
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

    CameraIndexCache.put(path, {:ok, %{version: 2, hours: %{}}})

    assert {:ok, %{version: 2, hours: %{}}} =
             CameraIndexCache.get_or_load(path, fn ->
               send(parent, :loaded)
               {:ok, %{version: 1, hours: %{}}}
             end)

    refute_receive :loaded, 50
  end

  test "does not cache camera index placements without generation" do
    parent = self()
    path = "/tmp/cam1/.camera_index.term"

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{camera: "cam1", hours: %{"2026/06/10/12" => [%{summary: %{count: 1}}]}}}
    end

    assert {:ok, %{camera: "cam1"}} = CameraIndexCache.get_or_load(path, loader)
    assert {:ok, %{camera: "cam1"}} = CameraIndexCache.get_or_load(path, loader)

    assert_receive :loaded
    assert_receive :loaded
    assert CameraIndexCache.size() == 0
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

  test "CameraIndex cache_loaded_index keeps hierarchy index in shared ETS cache" do
    root =
      Path.join(
        System.tmp_dir!(),
        "camera_index_writer_cache_#{System.unique_integer([:positive])}"
      )

    volume = %Volume{id: "volume-a", root: root}

    opts = [
      writer_id: "writer-a",
      load_writer_only: true,
      cache_loaded_index: true
    ]

    assert {:ok, _index} = CameraIndex.save(volume, "cam1", %{hours: %{}}, opts)
    assert CameraIndexCache.size() == 1
    refute Process.get({CameraIndex, :writer_cache})

    assert {:ok, %{camera: "cam1"}} = CameraIndex.load(volume, "cam1", opts)

    volume
    |> CameraIndex.path("cam1", writer_id: "writer-a")
    |> CameraIndexCidx.path_for_term_path()
    |> File.rm!()

    assert {:ok, %{camera: "cam1"}} = CameraIndex.load(volume, "cam1", opts)
    assert CameraIndexCache.size() == 1
    refute Process.get({CameraIndex, :writer_cache})

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "tracks cidx layout cache separately from full CameraIndex loads" do
    root =
      Path.join(
        System.tmp_dir!(),
        "camera_index_layout_cache_#{System.unique_integer([:positive])}"
      )

    volume = %Volume{id: "volume-a", root: root}
    opts = [writer_id: "writer-a", load_writer_only: true]

    assert {:ok, _index} = CameraIndex.save(volume, "cam1", %{hours: %{}}, opts)

    assert %{layout: %{entries: 1, memoryBytes: layout_bytes}} = CameraIndexCache.stats()
    assert layout_bytes > 0
    assert CameraIndexCache.size() == 1

    CameraIndexCidx.clear_layout_cache()
    assert %{layout: %{entries: 0}} = CameraIndexCache.stats()
    assert CameraIndexCache.size() == 1

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "tracks pending VolumeIndex camera summaries independently from CameraIndex loads" do
    volume_id = "dvr-a"
    volume_root = "/archive-a"
    camera = "cam1"
    summary = %{camera: camera, bytes: 10, segment_count: 2}

    assert [] = CameraIndexCache.volume_delta_keys()

    assert :ok =
             CameraIndexCache.mark_volume_index_pending(volume_id, camera, volume_root,
               camera_summary: summary
             )

    assert [{^volume_id, ^volume_root, ^camera, 1, queued_ms, :upsert, ^summary}] =
             CameraIndexCache.volume_delta_keys()

    assert is_integer(queued_ms)

    assert %{
             pending_cameras: 1,
             pending_volumes: 1,
             oldest_pending_age_ms: oldest_pending_age_ms
           } = CameraIndexCache.volume_delta_stats()

    assert is_integer(oldest_pending_age_ms)

    updated_summary = %{camera: camera, bytes: 20, segment_count: 3}

    assert :ok =
             CameraIndexCache.mark_volume_index_pending(volume_id, camera, volume_root,
               camera_summary: updated_summary
             )

    assert [{^volume_id, ^volume_root, ^camera, 2, _queued_ms, :upsert, ^updated_summary}] =
             CameraIndexCache.volume_delta_keys()

    assert :ok = CameraIndexCache.ack_volume_index_delta(volume_id, camera, 1)

    assert [{^volume_id, ^volume_root, ^camera, 2, _queued_ms, :upsert, ^updated_summary}] =
             CameraIndexCache.volume_delta_keys()

    assert :ok = CameraIndexCache.ack_volume_index_delta(volume_id, camera, 2)
    assert [] = CameraIndexCache.volume_delta_keys()
  end

  test "orders pending VolumeIndex camera summaries by oldest pending camera" do
    volume_id = "dvr-a"
    volume_root = "/archive-a"

    assert :ok =
             CameraIndexCache.mark_volume_index_pending(volume_id, "cam-b", volume_root,
               camera_summary: %{camera: "cam-b", bytes: 1}
             )

    Process.sleep(5)

    assert :ok =
             CameraIndexCache.mark_volume_index_pending(volume_id, "cam-a", volume_root,
               camera_summary: %{camera: "cam-a", bytes: 2}
             )

    assert [
             {^volume_id, ^volume_root, "cam-a", 1, _queued_a, :upsert, %{camera: "cam-a"}},
             {^volume_id, ^volume_root, "cam-b", 1, _queued_b, :upsert, %{camera: "cam-b"}}
           ] = CameraIndexCache.volume_delta_keys()

    assert [
             {^volume_id, ^volume_root, "cam-b", 1, queued_b, :upsert, %{camera: "cam-b"}},
             {^volume_id, ^volume_root, "cam-a", 1, queued_a, :upsert, %{camera: "cam-a"}}
           ] = CameraIndexCache.volume_delta_keys(order: :oldest)

    assert queued_b <= queued_a
  end

  defp bulky_hours(version) do
    Map.new(1..200, fn hour ->
      {Integer.to_string(hour),
       [%{generation: version, summary: %{count: version, padding: String.duplicate("x", 200)}}]}
    end)
  end
end
