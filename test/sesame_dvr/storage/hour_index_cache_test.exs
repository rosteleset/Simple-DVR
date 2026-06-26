defmodule SesameDvr.Storage.HourIndexCacheTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.CameraIndexDirtyJournal
  alias SesameDvr.Storage.HourIndex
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

  test "recreates cache table if it disappears while loading a miss" do
    parent = self()
    table_name = :sesame_dvr_storage_hour_index_cache

    loader = fn ->
      send(parent, :loaded)
      :ets.delete(table_name)
      {:ok, %{generation: 1, segments: []}}
    end

    assert {:ok, %{generation: 1}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader)

    assert_receive :loaded
    assert HourIndexCache.size() == 1
    assert :ets.whereis(table_name) != :undefined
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

  test "prunes oldest cached hour index entries by max size" do
    parent = self()

    loader = fn path ->
      fn ->
        send(parent, {:loaded, path})
        {:ok, %{path: path, generation: 1, segments: []}}
      end
    end

    assert {:ok, %{path: "12"}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader.("12"),
               hour_index_cache_max_size: 2
             )

    Process.sleep(2)

    assert {:ok, %{path: "13"}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/13", 1, loader.("13"),
               hour_index_cache_max_size: 2
             )

    Process.sleep(2)

    assert {:ok, %{path: "14"}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/14", 1, loader.("14"),
               hour_index_cache_max_size: 2
             )

    assert HourIndexCache.size() == 2

    assert_receive {:loaded, "12"}
    assert_receive {:loaded, "13"}
    assert_receive {:loaded, "14"}

    assert {:ok, %{path: "12"}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader.("12"),
               hour_index_cache_max_size: 2
             )

    assert_receive {:loaded, "12"}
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

  test "can cache latest loaded index when lookup generation is missing" do
    parent = self()
    volume_id = "dvr-a"
    hour_path = "segments/cam1/2026/05/09/12"

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{generation: 7, segments: ["segment.mp4"]}}
    end

    opts = [cache_latest_without_generation?: true]

    assert {:ok, %{generation: 7, segments: ["segment.mp4"]}} =
             HourIndexCache.get_or_load(volume_id, hour_path, nil, loader, opts)

    assert {:ok, %{generation: 7, segments: ["segment.mp4"]}} =
             HourIndexCache.get_or_load(volume_id, hour_path, nil, loader, opts)

    assert_receive :loaded
    refute_receive :loaded
    assert HourIndexCache.size() == 1
  end

  test "latest cache lookup prefers newest loaded generation" do
    parent = self()
    volume_id = "dvr-a"
    hour_path = "segments/cam1/2026/05/09/12"

    assert :ok =
             HourIndexCache.put_loaded(volume_id, hour_path, 6, %{
               generation: 6,
               path: "old"
             })

    assert :ok =
             HourIndexCache.put_loaded(volume_id, hour_path, 8, %{
               generation: 8,
               path: "new"
             })

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{generation: 9, path: "loaded"}}
    end

    assert {:ok, %{generation: 8, path: "new"}} =
             HourIndexCache.get_or_load(volume_id, hour_path, nil, loader,
               cache_latest_without_generation?: true
             )

    refute_receive :loaded
  end

  test "generation lookup can reuse newer latest cached index on miss" do
    parent = self()
    volume_id = "dvr-a"
    hour_path = "segments/cam1/2026/05/09/12"

    assert :ok =
             HourIndexCache.put_loaded(volume_id, hour_path, 8, %{
               generation: 8,
               segments: ["fresh.mp4"]
             })

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{generation: 9, segments: ["loaded.mp4"]}}
    end

    assert {:ok, %{generation: 8, segments: ["fresh.mp4"]}} =
             HourIndexCache.get_or_load(volume_id, hour_path, 6, loader,
               prefer_latest_on_generation_miss?: true
             )

    refute_receive :loaded
  end

  test "generation lookup does not reuse older latest cached index on miss" do
    parent = self()
    volume_id = "dvr-a"
    hour_path = "segments/cam1/2026/05/09/12"

    assert :ok =
             HourIndexCache.put_loaded(volume_id, hour_path, 6, %{
               generation: 6,
               segments: ["old.mp4"]
             })

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{generation: 9, segments: ["loaded.mp4"]}}
    end

    assert {:ok, %{generation: 9, segments: ["loaded.mp4"]}} =
             HourIndexCache.get_or_load(volume_id, hour_path, 8, loader,
               prefer_latest_on_generation_miss?: true
             )

    assert_receive :loaded
  end

  test "does not cache loaded index without generation even when lookup generation is present" do
    parent = self()

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{segments: []}}
    end

    assert {:ok, %{segments: []}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader)

    assert {:ok, %{segments: []}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader)

    assert_receive :loaded
    assert_receive :loaded
    assert HourIndexCache.size() == 0
  end

  test "does not accept explicit loaded cache entries without generation" do
    parent = self()
    volume_id = "dvr-a"
    hour_path = "segments/cam1/2026/05/09/12"

    assert :ok = HourIndexCache.put_loaded(volume_id, hour_path, 1, %{segments: []})

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{generation: 1, segments: []}}
    end

    assert {:ok, %{generation: 1}} = HourIndexCache.get_or_load(volume_id, hour_path, 1, loader)
    assert_receive :loaded
  end

  test "does not create latest camera delta without generation" do
    volume_id = "dvr-a"
    camera = "cam1"
    hour_key = "2026/06/06/13"
    hour_path = "segments/#{camera}/#{hour_key}"

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               hour_path,
               %{
                 camera: camera,
                 hour_key: hour_key,
                 hour_path: hour_path,
                 summary: %{bytes: 10},
                 segments: []
               }
             )

    assert [] = HourIndexCache.camera_delta_keys()
  end

  test "can update and drop a cached loaded hour index" do
    parent = self()
    volume_id = "dvr-a"
    hour_path = "segments/cam1/2026/05/09/12"

    loader = fn ->
      send(parent, :loaded)
      {:ok, %{generation: 1, segments: [%{filename: "old.fmp4"}]}}
    end

    assert :ok =
             HourIndexCache.put_loaded(
               volume_id,
               hour_path,
               2,
               %{generation: 2, segments: [%{filename: "new.fmp4"}]}
             )

    assert {:ok, %{generation: 2, segments: [%{filename: "new.fmp4"}]}} =
             HourIndexCache.get_or_load(volume_id, hour_path, 2, loader)

    refute_receive :loaded, 50

    assert :ok = HourIndexCache.drop(volume_id, hour_path)

    assert {:ok, %{generation: 1, segments: [%{filename: "old.fmp4"}]}} =
             HourIndexCache.get_or_load(volume_id, hour_path, 1, loader)

    assert_receive :loaded
  end

  test "reads max size from system env when app env is unset" do
    old_env = System.get_env("SESAME_DVR_STORAGE_HOUR_INDEX_CACHE_MAX_SIZE")
    old_app_env = Application.fetch_env(:sesame_dvr, :storage_hour_index_cache_max_size)

    on_exit(fn ->
      restore_env("SESAME_DVR_STORAGE_HOUR_INDEX_CACHE_MAX_SIZE", old_env)
      restore_app_env(:storage_hour_index_cache_max_size, old_app_env)
    end)

    Application.delete_env(:sesame_dvr, :storage_hour_index_cache_max_size)
    System.put_env("SESAME_DVR_STORAGE_HOUR_INDEX_CACHE_MAX_SIZE", "1")

    parent = self()

    loader = fn path ->
      fn ->
        send(parent, {:loaded, path})
        {:ok, %{path: path, generation: 1, segments: []}}
      end
    end

    assert {:ok, %{path: "12"}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/12", 1, loader.("12"))

    assert {:ok, %{path: "13"}} =
             HourIndexCache.get_or_load("dvr-a", "segments/cam1/2026/05/09/13", 1, loader.("13"))

    assert_receive {:loaded, "12"}
    assert_receive {:loaded, "13"}
    refute_receive {:loaded, _path}, 50
    assert HourIndexCache.size() == 1
  end

  test "acks camera deltas independently from latest hour cache" do
    volume_id = "dvr-a"
    volume_root = "/archive-a"
    camera = "cam1"
    hour_key = "2026/06/06/13"
    hour_path = "segments/#{camera}/#{hour_key}"

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               hour_path,
               %{
                 camera: camera,
                 hour_key: hour_key,
                 hour_path: hour_path,
                 generation: 1,
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    assert [{^volume_id, ^camera}] = HourIndexCache.camera_delta_keys()

    assert :ok = HourIndexCache.ack_camera_delta(volume_id, camera, 1)
    assert [] = HourIndexCache.camera_delta_keys()
  end

  test "native cidx enqueue still updates in-memory actual state" do
    volume_id = "dvr-a"
    volume_root = "/archive-a"
    camera = "cam1"
    hour_key = "2026/06/06/13"
    hour_path = "segments/#{camera}/#{hour_key}"

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               hour_path,
               %{
                 camera: camera,
                 hour_key: hour_key,
                 hour_path: hour_path,
                 generation: 1,
                 summary: %{bytes: 10},
                 segments: []
               },
               io_volume: %{root: volume_root},
               native_cidx_already_enqueued: true
             )

    assert [{^volume_id, ^camera}] = HourIndexCache.camera_delta_keys()
    assert [] = HourIndexCache.camera_delta_keys(materializable_only?: true)

    assert %{
             generation: 1,
             entries: [
               %{
                 generation: 1,
                 hour_key: ^hour_key,
                 native_cidx_enqueued?: true,
                 hour_index: %{generation: 1, summary: %{bytes: 10}}
               }
             ]
           } = HourIndexCache.camera_delta(volume_id, camera)

    assert %{entries: []} =
             HourIndexCache.camera_delta(volume_id, camera, materializable_only?: true)

    assert [] =
             HourIndexCache.camera_deltas([{volume_id, camera}], materializable_only?: true)

    assert %{pending_cameras: 1, pending_entries: 1} = HourIndexCache.camera_delta_stats()

    assert %{pending_cameras: 0, pending_entries: 0} =
             HourIndexCache.camera_delta_stats(materializable_only?: true)
  end

  test "reads camera deltas in batch without including acked generations" do
    volume_id = "dvr-a"
    volume_root = "/archive-a"
    hour_13 = "2026/06/06/13"
    hour_14 = "2026/06/06/14"

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               "segments/cam-a/#{hour_13}",
               %{
                 camera: "cam-a",
                 hour_key: hour_13,
                 hour_path: "segments/cam-a/#{hour_13}",
                 generation: 1,
                 summary: %{bytes: 10},
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               "segments/cam-b/#{hour_13}",
               %{
                 camera: "cam-b",
                 hour_key: hour_13,
                 hour_path: "segments/cam-b/#{hour_13}",
                 generation: 1,
                 summary: %{bytes: 20},
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    assert [
             %{camera: "cam-a", generation: 1, entries: [%{hour_key: ^hour_13}]},
             %{camera: "cam-b", generation: 1, entries: [%{hour_key: ^hour_13}]}
           ] =
             HourIndexCache.camera_deltas([
               {volume_id, "cam-a"},
               {volume_id, "cam-b"},
               {volume_id, "missing"}
             ])

    assert :ok = HourIndexCache.ack_camera_delta(volume_id, "cam-a", 1)

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               "segments/cam-b/#{hour_14}",
               %{
                 camera: "cam-b",
                 hour_key: hour_14,
                 hour_path: "segments/cam-b/#{hour_14}",
                 generation: 1,
                 summary: %{bytes: 30},
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    assert [
             %{
               camera: "cam-b",
               generation: 2,
               entries: [%{hour_key: ^hour_13}, %{hour_key: ^hour_14}]
             }
           ] =
             HourIndexCache.camera_deltas([
               {volume_id, "cam-a"},
               {volume_id, "cam-b"}
             ])
  end

  test "orders camera delta keys by oldest pending entry when requested" do
    volume_id = "dvr-a"
    volume_root = "/archive-a"

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               "segments/cam-b/2026/06/06/13",
               %{
                 camera: "cam-b",
                 hour_key: "2026/06/06/13",
                 hour_path: "segments/cam-b/2026/06/06/13",
                 generation: 1,
                 summary: %{bytes: 10},
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    Process.sleep(5)

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               "segments/cam-a/2026/06/06/13",
               %{
                 camera: "cam-a",
                 hour_key: "2026/06/06/13",
                 hour_path: "segments/cam-a/2026/06/06/13",
                 generation: 1,
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    assert [{^volume_id, "cam-a"}, {^volume_id, "cam-b"}] = HourIndexCache.camera_delta_keys()

    assert [{^volume_id, "cam-b"}, {^volume_id, "cam-a"}] =
             HourIndexCache.camera_delta_keys(order: :oldest)

    assert %{
             generation: 1,
             entries: [
               %{
                 generation: 1,
                 hour_index:
                   %{
                     generation: 1,
                     summary: %{bytes: 10}
                   } = first_hour_index,
                 queued_ms: first_queued_ms
               }
             ]
           } =
             HourIndexCache.camera_delta(volume_id, "cam-b")

    refute Map.has_key?(first_hour_index, :segments)
    assert is_integer(first_queued_ms)

    Process.sleep(5)

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               "segments/cam-b/2026/06/06/13",
               %{
                 camera: "cam-b",
                 hour_key: "2026/06/06/13",
                 hour_path: "segments/cam-b/2026/06/06/13",
                 generation: 2,
                 summary: %{bytes: 20},
                 segments: [%{path: "should-not-be-stored"}]
               },
               io_volume: %{root: volume_root}
             )

    assert [{^volume_id, "cam-b"}, {^volume_id, "cam-a"}] =
             HourIndexCache.camera_delta_keys(order: :oldest)

    assert %{
             generation: 2,
             entries: [
               %{
                 generation: 2,
                 hour_index:
                   %{
                     generation: 2,
                     summary: %{bytes: 20}
                   } = second_hour_index,
                 queued_ms: ^first_queued_ms
               }
             ]
           } =
             HourIndexCache.camera_delta(volume_id, "cam-b")

    refute Map.has_key?(second_hour_index, :segments)

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               "segments/cam-b/2026/06/06/13",
               %{
                 camera: "cam-b",
                 hour_key: "2026/06/06/13",
                 hour_path: "segments/cam-b/2026/06/06/13",
                 generation: 1,
                 summary: %{bytes: 5},
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    assert %{
             generation: 2,
             entries: [
               %{
                 generation: 2,
                 hour_index: %{generation: 2, summary: %{bytes: 20}},
                 queued_ms: ^first_queued_ms
               }
             ]
           } =
             HourIndexCache.camera_delta(volume_id, "cam-b")

    assert %{
             count: 2,
             oldest_age_ms: oldest_age_ms,
             avg_age_ms: avg_age_ms,
             newest_age_ms: newest_age_ms
           } =
             HourIndexCache.camera_delta_key_age_stats(
               HourIndexCache.camera_delta_keys(order: :oldest)
             )

    assert oldest_age_ms >= avg_age_ms
    assert avg_age_ms >= newest_age_ms
  end

  test "camera delta cache is independent from full HourIndex read cache size" do
    volume_id = "dvr-a"
    camera = "cam-no-full-cache"
    hour_key = "2026/06/06/13"
    hour_path = "segments/#{camera}/#{hour_key}"

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               hour_path,
               %{
                 camera: camera,
                 hour_key: hour_key,
                 hour_path: hour_path,
                 generation: 1,
                 summary: %{bytes: 10},
                 segments: [%{path: "not-stored"}]
               },
               hour_index_cache_max_size: 0,
               hour_index_cache_delta_max_size: 10
             )

    assert [{^volume_id, ^camera}] = HourIndexCache.camera_delta_keys()

    assert %{
             entries: [
               %{
                 hour_index: hour_index
               }
             ]
           } = HourIndexCache.camera_delta(volume_id, camera)

    assert hour_index.summary == %{bytes: 10}
    refute Map.has_key?(hour_index, :segments)
    assert HourIndexCache.size() == 1
  end

  test "coalesces repeated latest updates with the same hour generation" do
    volume_id = "dvr-a"
    volume_root = "/archive-a"
    camera = "cam-a"
    hour_key = "2026/06/06/13"
    hour_path = "segments/#{camera}/#{hour_key}"

    hour_index = %{
      camera: camera,
      hour_key: hour_key,
      hour_path: hour_path,
      generation: 7,
      summary: %{bytes: 10},
      segments: []
    }

    assert :ok =
             HourIndexCache.put_latest(volume_id, hour_path, hour_index,
               io_volume: %{root: volume_root}
             )

    assert %{
             generation: 1,
             entries: [%{generation: 1, queued_ms: queued_ms}]
           } = HourIndexCache.camera_delta(volume_id, camera)

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               hour_path,
               %{hour_index | summary: %{bytes: 10}},
               io_volume: %{root: volume_root}
             )

    assert %{
             generation: 1,
             entries: [%{generation: 1, queued_ms: ^queued_ms, hour_index: %{generation: 7}}]
           } = HourIndexCache.camera_delta(volume_id, camera)

    assert %{delta: %{skippedCovered: 1, skippedOldGeneration: 0}} = HourIndexCache.stats()
  end

  test "does not coalesce same generation when compact hour payload differs" do
    volume_id = "dvr-a"
    volume_root = "/archive-a"
    camera = "cam-a"
    hour_key = "2026/06/06/13"
    hour_path = "segments/#{camera}/#{hour_key}"

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               hour_path,
               %{
                 camera: camera,
                 hour_key: hour_key,
                 hour_path: hour_path,
                 generation: 7,
                 summary: %{bytes: 10},
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               hour_path,
               %{
                 camera: camera,
                 hour_key: hour_key,
                 hour_path: hour_path,
                 generation: 7,
                 summary: %{bytes: 20},
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    assert %{
             generation: 2,
             entries: [%{generation: 2, hour_index: %{summary: %{bytes: 20}}}]
           } = HourIndexCache.camera_delta(volume_id, camera)

    assert %{delta: %{skippedCovered: 0}} = HourIndexCache.stats()
  end

  test "coalesces repeated latest deletes for the same hour" do
    volume_id = "dvr-a"
    camera = "cam-a"
    hour_key = "2026/06/06/13"
    hour_path = "segments/#{camera}/#{hour_key}"

    assert :ok =
             HourIndexCache.mark_latest_deleted(volume_id, hour_path,
               camera: camera,
               hour_key: hour_key
             )

    assert %{
             generation: 1,
             entries: [%{state: :deleted, generation: 1, queued_ms: queued_ms}]
           } = HourIndexCache.camera_delta(volume_id, camera)

    assert :ok =
             HourIndexCache.mark_latest_deleted(volume_id, hour_path,
               camera: camera,
               hour_key: hour_key
             )

    assert %{
             generation: 1,
             entries: [%{state: :deleted, generation: 1, queued_ms: ^queued_ms}]
           } = HourIndexCache.camera_delta(volume_id, camera)

    assert %{delta: %{skippedCovered: 1}} = HourIndexCache.stats()
  end

  test "ack camera delta prunes applied entries and keeps newer coalesced updates" do
    volume_id = "dvr-a"
    volume_root = "/archive-a"
    camera = "cam-a"
    hour_13 = "2026/06/06/13"
    hour_14 = "2026/06/06/14"

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               "segments/#{camera}/#{hour_13}",
               %{
                 camera: camera,
                 hour_key: hour_13,
                 hour_path: "segments/#{camera}/#{hour_13}",
                 generation: 1,
                 summary: %{bytes: 10},
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    assert :ok =
             HourIndexCache.put_latest(
               volume_id,
               "segments/#{camera}/#{hour_14}",
               %{
                 camera: camera,
                 hour_key: hour_14,
                 hour_path: "segments/#{camera}/#{hour_14}",
                 generation: 1,
                 summary: %{bytes: 20},
                 segments: []
               },
               io_volume: %{root: volume_root}
             )

    assert %{generation: 2, entries: entries} = HourIndexCache.camera_delta(volume_id, camera)
    assert Enum.map(entries, & &1.hour_key) == [hour_13, hour_14]

    assert :ok = HourIndexCache.ack_camera_delta(volume_id, camera, 1)

    assert %{generation: 2, entries: [remaining]} = HourIndexCache.camera_delta(volume_id, camera)
    assert remaining.hour_key == hour_14

    assert :ok = HourIndexCache.ack_camera_delta(volume_id, camera, 2)
    assert [] = HourIndexCache.camera_delta_keys()
  end

  test "dirty journal replays pending camera delta summary after cache loss" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam-a"
    hour_key = "2026/06/06/13"
    {hour_path, hour_index} = persisted_hour_index(volume, camera, hour_key)

    assert :ok =
             HourIndexCache.put_latest(volume.id, hour_path, hour_index,
               io_volume: volume,
               camera: camera,
               hour_key: hour_key
             )

    assert %{generation: generation, entries: [%{hour_key: ^hour_key}]} =
             HourIndexCache.camera_delta(volume.id, camera)

    HourIndexCache.clear()

    File.rm!(
      HourIndex.hidx_path(hour_path, hour_index_writer_id: HourIndex.writer_id_for_volume(volume))
    )

    assert [] = HourIndexCache.camera_delta_keys()

    assert %{pendingCameras: 1, pendingHours: 1} = CameraIndexDirtyJournal.replay_volume(volume)

    assert [{volume.id, camera}] == HourIndexCache.camera_delta_keys()

    assert %{generation: ^generation, entries: [entry]} =
             HourIndexCache.camera_delta(volume.id, camera)

    assert entry.state == :present
    assert entry.hour_key == hour_key
    assert entry.hour_path == hour_path
    assert get_in(entry, [:hour_index, :summary, :count]) == 1
    assert get_in(entry, [:hour_index, :segments]) == nil

    File.rm_rf!(root)
  end

  test "dirty journal replays native camera delta into CIDX actual state" do
    root = tmp_dir()
    on_exit(fn -> File.rm_rf(root) end)

    unique = System.unique_integer([:positive])
    volume = %Volume{id: "dvr-actual-#{unique}", root: root}
    camera = "cam-actual-#{unique}"
    hour_key = "2026/06/06/13"
    {hour_path, hour_index} = persisted_hour_index(volume, camera, hour_key)

    assert :ok =
             HourIndexCache.put_latest(volume.id, hour_path, hour_index,
               io_volume: volume,
               camera: camera,
               hour_key: hour_key
             )

    assert %{generation: generation, entries: [%{hour_key: ^hour_key}]} =
             HourIndexCache.camera_delta(volume.id, camera)

    HourIndexCache.clear()

    assert %{pendingCameras: 1, pendingHours: 1} =
             CameraIndexDirtyJournal.replay_volume(volume, native_cidx_materializer: true)

    assert [] = HourIndexCache.camera_delta_keys()

    assert [
             %{
               volume_id: volume_id,
               camera: ^camera,
               generation: ^generation,
               entries: [entry]
             }
           ] = ActualIndexState.cidx_deltas([{volume.id, camera}])

    assert volume_id == volume.id
    assert entry.state == :present
    assert entry.hour_key == hour_key
    assert entry.hour_path == hour_path
    assert entry.generation == generation
    assert entry.hidx_status == "hidx_materialized"
    assert get_in(entry, [:hour_index, :summary, :count]) == 1
    assert get_in(entry, [:hour_index, :segments]) == nil

    File.rm_rf!(root)
  end

  test "dirty journal replays native deleted hour into CIDX actual state" do
    root = tmp_dir()
    on_exit(fn -> File.rm_rf(root) end)

    unique = System.unique_integer([:positive])
    volume = %Volume{id: "dvr-actual-delete-#{unique}", root: root}
    camera = "cam-actual-delete-#{unique}"
    hour_key = "2026/06/06/14"
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])

    assert :ok =
             HourIndexCache.mark_latest_deleted(volume.id, hour_path,
               io_volume: volume,
               camera: camera,
               hour_key: hour_key
             )

    assert %{generation: generation, entries: [%{state: :deleted, hour_key: ^hour_key}]} =
             HourIndexCache.camera_delta(volume.id, camera)

    HourIndexCache.clear()

    assert %{pendingCameras: 1, pendingHours: 1} =
             CameraIndexDirtyJournal.replay_volume(volume, native_cidx_materializer: true)

    assert [] = HourIndexCache.camera_delta_keys()

    assert [
             %{
               volume_id: volume_id,
               camera: ^camera,
               generation: ^generation,
               entries: [entry]
             }
           ] = ActualIndexState.cidx_deltas([{volume.id, camera}])

    assert volume_id == volume.id
    assert entry.state == :deleted
    assert entry.hour_key == hour_key
    assert entry.hour_path == hour_path
    assert entry.generation == generation
    assert entry.hidx_status == "hidx_materialized"
    assert get_in(entry, [:hour_index, :summary, :count]) == 0

    File.rm_rf!(root)
  end

  test "dirty journal cycle finish removes materialized dirty pointers" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam-a"
    hour_key = "2026/06/06/13"
    {hour_path, hour_index} = persisted_hour_index(volume, camera, hour_key)

    assert :ok =
             HourIndexCache.put_latest(volume.id, hour_path, hour_index,
               io_volume: volume,
               camera: camera,
               hour_key: hour_key
             )

    assert %{generation: _generation, entries: [_entry]} =
             HourIndexCache.camera_delta(volume.id, camera)

    volume_id = volume.id

    assert %{files: [_file], keys: [{^volume_id, ^camera}]} =
             cycle = CameraIndexDirtyJournal.begin_cycle([volume])

    assert :ok = CameraIndexDirtyJournal.finish_cycle(cycle)

    HourIndexCache.clear()

    assert %{pendingCameras: 0, pendingHours: 0} = CameraIndexDirtyJournal.replay_volume(volume)
    assert [] = HourIndexCache.camera_delta_keys()

    File.rm_rf!(root)
  end

  test "dirty journal keeps post-rotation updates in the next cycle file" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam-a"
    hour_13 = "2026/06/06/13"
    hour_14 = "2026/06/06/14"
    {hour_13_path, hour_13_index} = persisted_hour_index(volume, camera, hour_13)
    {hour_14_path, hour_14_index} = persisted_hour_index(volume, camera, hour_14)

    assert :ok =
             HourIndexCache.put_latest(volume.id, hour_13_path, hour_13_index,
               io_volume: volume,
               camera: camera,
               hour_key: hour_13
             )

    volume_id = volume.id

    assert %{files: [_file], keys: [{^volume_id, ^camera}]} =
             cycle = CameraIndexDirtyJournal.begin_cycle([volume])

    assert :ok =
             HourIndexCache.put_latest(volume.id, hour_14_path, hour_14_index,
               io_volume: volume,
               camera: camera,
               hour_key: hour_14
             )

    assert :ok = CameraIndexDirtyJournal.finish_cycle(cycle)

    HourIndexCache.clear()

    assert %{pendingCameras: 1, pendingHours: 1} = CameraIndexDirtyJournal.replay_volume(volume)
    assert %{entries: [%{hour_key: ^hour_14}]} = HourIndexCache.camera_delta(volume.id, camera)

    File.rm_rf!(root)
  end

  test "dirty journal rotate checkpoints files without freezing materializer keys" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam-a"
    hour_13 = "2026/06/06/13"
    hour_14 = "2026/06/06/14"
    {hour_13_path, hour_13_index} = persisted_hour_index(volume, camera, hour_13)
    {hour_14_path, hour_14_index} = persisted_hour_index(volume, camera, hour_14)

    assert :ok =
             HourIndexCache.put_latest(volume.id, hour_13_path, hour_13_index,
               io_volume: volume,
               camera: camera,
               hour_key: hour_13
             )

    assert %{files: [_file], keys: []} = cycle = CameraIndexDirtyJournal.rotate_cycle([volume])
    assert [{volume.id, camera}] == HourIndexCache.camera_delta_keys()

    assert :ok =
             HourIndexCache.put_latest(volume.id, hour_14_path, hour_14_index,
               io_volume: volume,
               camera: camera,
               hour_key: hour_14
             )

    assert :ok = CameraIndexDirtyJournal.finish_cycle(cycle)

    HourIndexCache.clear()

    assert %{pendingCameras: 1, pendingHours: 1} = CameraIndexDirtyJournal.replay_volume(volume)
    assert %{entries: [%{hour_key: ^hour_14}]} = HourIndexCache.camera_delta(volume.id, camera)

    File.rm_rf!(root)
  end

  defp restore_env(key, nil), do: System.delete_env(key)
  defp restore_env(key, value), do: System.put_env(key, value)

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)

  defp persisted_hour_index(%Volume{} = volume, camera, hour_key) do
    hour_path = Path.join([volume.root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-06-06 13:00:00Z], :millisecond)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")

    assert {:ok, hour_index} =
             HourIndex.ensure(camera, hour_key, hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               compression_level: 0
             )

    {hour_path, hour_index}
  end

  defp tmp_dir do
    Path.join(
      System.tmp_dir!(),
      "sms_hour_index_dirty_journal_#{System.unique_integer([:positive])}"
    )
  end
end
