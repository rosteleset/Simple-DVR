defmodule SesameDvr.Storage.CameraIndexCidxTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexCache
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.CameraIndexIntentFlusher
  alias SesameDvr.Storage.RawFileIO

  setup do
    CameraIndexCidx.clear_layout_cache()
    CameraIndexCidx.reset_metrics()
    CameraIndexIntentFlusher.reset_stats()
    CameraIndexCache.clear()
    RawFileIO.reset_stats()

    on_exit(fn ->
      CameraIndexCidx.clear_layout_cache()
      CameraIndexCidx.reset_metrics()
      CameraIndexIntentFlusher.reset_stats()
      CameraIndexCache.clear()
      RawFileIO.reset_stats()
    end)

    :ok
  end

  test "writes and loads a fixed-slot camera index" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    index = camera_index(volume, camera, writer_id, ["2026/05/09/12", "2026/05/09/13"])

    assert {:ok, saved} =
             save_camera_index(volume, camera, index,
               writer_id: writer_id,
               camera_index_cidx_retention_hours: 64
             )

    term_path = CameraIndex.path(volume, camera, writer_id: writer_id)
    cidx_path = CameraIndexCidx.path_for_term_path(term_path)

    refute File.exists?(term_path)
    assert File.regular?(cidx_path)
    assert saved.hour_count == 2

    CameraIndexCache.clear()

    assert {:ok, loaded} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert loaded.writer_id == writer_id
    assert loaded.hour_count == 2
    assert loaded.segment_count == 20
    assert loaded.bytes == 2_000
    assert Map.keys(loaded.hours) == ["2026/05/09/12", "2026/05/09/13"]

    assert [%{summary: %{ranges: [%{from: first_from, duration: 8}]}}] =
             loaded.hours["2026/05/09/12"]

    assert first_from == unix(~U[2026-05-09 12:00:00Z])

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "uses explicit retention hours only as a low-level cidx capacity override" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    index = camera_index(volume, camera, writer_id, ["2026/05/09/12", "2026/05/09/13"])

    assert {:ok, _saved} =
             save_camera_index(volume, camera, index,
               writer_id: writer_id,
               camera_index_cidx_retention_hours: 12,
               camera_index_cidx_safety_hours: 2
             )

    term_path = CameraIndex.path(volume, camera, writer_id: writer_id)
    cidx_path = CameraIndexCidx.path_for_term_path(term_path)

    assert File.stat!(cidx_path).size == 65_536 * 2 + 14 * 1_024

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "loads camera summary from cidx header without materializing hours" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    index = camera_index(volume, camera, writer_id, ["2026/05/09/12", "2026/05/09/13"])

    assert {:ok, _saved} =
             save_camera_index(volume, camera, index, writer_id: writer_id)

    term_path = CameraIndex.path(volume, camera, writer_id: writer_id)
    refute File.exists?(term_path)

    RawFileIO.reset_stats()

    assert {:ok, summary} =
             camera_index_summary(volume, camera,
               writer_id: writer_id,
               load_writer_only: true
             )

    assert summary.camera == camera
    assert summary.hour_count == 2
    assert summary.segment_count == 20
    assert summary.bytes == 2_000
    assert summary.from_unix_ms == unix_ms(~U[2026-05-09 12:00:00Z])
    assert summary.to_unix_ms == unix_ms(~U[2026-05-09 13:00:08Z])
    assert summary.latest_segment_unix_ms == unix_ms(~U[2026-05-09 13:00:08Z])
    assert raw_op_calls("regular") == 0

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "loads selected hours without cidx layout cache" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    index = camera_index(volume, camera, writer_id, ["2026/05/09/12", "2026/05/09/13"])

    assert {:ok, _saved} =
             save_camera_index(volume, camera, index, writer_id: writer_id)

    CameraIndexCidx.clear_layout_cache()
    CameraIndexCidx.reset_metrics()

    assert {:ok, hours} =
             load_camera_hours(volume, camera, ["2026/05/09/12"],
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert Map.keys(hours) == ["2026/05/09/12"]

    assert %{
             layoutCache: %{hits: 0, misses: 1},
             load: %{count: 1, bytes: first_load_bytes}
           } = CameraIndexCidx.stats()

    assert first_load_bytes >= 65_536 * 2

    assert {:ok, hours} =
             load_camera_hours(volume, camera, ["2026/05/09/13"],
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert Map.keys(hours) == ["2026/05/09/13"]

    assert %{
             layoutCache: %{hits: 0, misses: 2},
             load: %{count: 2, bytes: total_load_bytes}
           } = CameraIndexCidx.stats()

    assert total_load_bytes == first_load_bytes * 2

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "prefers cidx over stale legacy term sibling" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    fresh = camera_index(volume, camera, writer_id, ["2026/05/09/12", "2026/05/09/13"])
    stale = camera_index(volume, camera, writer_id, ["2026/05/09/12"])

    assert {:ok, _saved} =
             save_camera_index(volume, camera, fresh, writer_id: writer_id)

    term_path = CameraIndex.path(volume, camera, writer_id: writer_id)
    File.write!(term_path, :erlang.term_to_binary(stale))

    CameraIndexCache.clear()

    assert {:ok, loaded} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert Map.keys(loaded.hours) == ["2026/05/09/12", "2026/05/09/13"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "falls back to legacy term when cidx is corrupt" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    fresh = camera_index(volume, camera, writer_id, ["2026/05/09/12", "2026/05/09/13"])
    legacy = camera_index(volume, camera, writer_id, ["2026/05/09/12"])

    assert {:ok, _saved} =
             save_camera_index(volume, camera, fresh, writer_id: writer_id)

    term_path = CameraIndex.path(volume, camera, writer_id: writer_id)
    cidx_path = CameraIndexCidx.path_for_term_path(term_path)
    File.write!(term_path, :erlang.term_to_binary(legacy))
    File.write!(cidx_path, "bad-cidx")

    CameraIndexCache.clear()

    assert {:ok, loaded} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert Map.keys(loaded.hours) == ["2026/05/09/12"]
    assert File.regular?(cidx_path)

    File.rm(term_path)
    CameraIndexCache.clear()
    CameraIndexCidx.clear_layout_cache()

    assert {:ok, loaded_from_cidx} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert Map.keys(loaded_from_cidx.hours) == ["2026/05/09/12"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "preserves deleted hour tombstones" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    index =
      volume
      |> camera_index(camera, writer_id, ["2026/05/09/13"])
      |> Map.put(:deleted_hours, ["2026/05/09/12"])

    assert {:ok, _saved} =
             save_camera_index(volume, camera, index, writer_id: writer_id)

    CameraIndexCache.clear()

    assert {:ok, loaded} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert loaded.deleted_hours == ["2026/05/09/12"]
    assert Map.keys(loaded.hours) == ["2026/05/09/13"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "patches changed hours in existing cidx without full rewrite" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    index = camera_index(volume, camera, writer_id, ["2026/05/09/12", "2026/05/09/13"])

    assert {:ok, _saved} =
             save_camera_index(volume, camera, index, writer_id: writer_id)

    CameraIndexCidx.reset_metrics()
    RawFileIO.reset_stats()

    updated_hour =
      hour_index(camera, "2026/05/09/13", 42,
        count: 25,
        bytes: 2_500,
        duration: 20
      )

    assert {:ok, patched, stats} =
             apply_camera_hour_changes_with_stats(
               volume,
               camera,
               [],
               [
                 %{
                   camera: camera,
                   hour_key: "2026/05/09/13",
                   hour_path: Path.join([root, "segments", camera, "2026", "05", "09", "13"]),
                   hour_index: updated_hour
                 }
               ],
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert patched.segment_count == 35
    assert patched.bytes == 3_500
    assert stats.camera_index_write_bytes > 0

    assert %{patch: %{count: 1}, rewrite: %{count: 0}} = CameraIndexCidx.stats()

    CameraIndexCache.clear()

    assert {:ok, loaded} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert [%{segment_count: 25, bytes: 2_500, generation: 42}] = loaded.hours["2026/05/09/13"]
    assert loaded.segment_count == 35
    assert loaded.bytes == 3_500

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "fast patches materializer hour changes without loading full cidx" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    index = camera_index(volume, camera, writer_id, ["2026/05/09/12", "2026/05/09/13"])

    assert {:ok, _saved} =
             save_camera_index(volume, camera, index, writer_id: writer_id)

    CameraIndexCidx.reset_metrics()

    updated_hour =
      hour_index(camera, "2026/05/09/13", 42,
        count: 25,
        bytes: 2_500,
        duration: 20
      )

    assert {:ok, patched, stats} =
             apply_camera_hour_changes_fast_with_stats(
               volume,
               camera,
               [],
               [
                 %{
                   camera: camera,
                   hour_key: "2026/05/09/13",
                   hour_path: Path.join([root, "segments", camera, "2026", "05", "09", "13"]),
                   hour_index: updated_hour
                 }
               ],
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert patched.hours == %{}
    assert patched.segment_count == 35
    assert patched.bytes == 3_500
    assert stats.updated_hours == 1
    assert stats.added_hours == 0
    assert stats.camera_summary.segment_count == 35
    assert stats.camera_index_write_bytes > 0
    assert stats.camera_index_write_bytes < 16_384
    assert raw_op_calls("regular") == 0

    assert %{
             patch: %{count: 1},
             patchPhases: %{
               prepare: %{count: 1},
               readHeader: %{count: 1},
               decodeTable: %{count: 1},
               encode: %{count: 1},
               pwrite: %{count: 1}
             },
             layoutCache: %{hits: 0, misses: 1, memoryBytes: 0},
             load: %{count: 0},
             rewrite: %{count: 0}
           } = CameraIndexCidx.stats()

    CameraIndexCache.clear()

    assert {:ok, loaded} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert [%{segment_count: 25, bytes: 2_500, generation: 42}] = loaded.hours["2026/05/09/13"]
    assert loaded.segment_count == 35
    assert loaded.bytes == 3_500

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "fast patches multiple camera indexes through one cidx batch" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    writer_id = "writer-a"
    cameras = ["cam1", "cam2"]

    for camera <- cameras do
      index = camera_index(volume, camera, writer_id, ["2026/05/09/12"])
      assert {:ok, _saved} = save_camera_index(volume, camera, index, writer_id: writer_id)
    end

    CameraIndexCidx.reset_metrics()
    RawFileIO.reset_stats()

    requests =
      for {camera, count} <- Enum.zip(cameras, [25, 30]) do
        %{
          volume: volume,
          camera: camera,
          deleted_hour_keys: [],
          updates: [
            %{
              camera: camera,
              hour_key: "2026/05/09/12",
              hour_path: Path.join([root, "segments", camera, "2026", "05", "09", "12"]),
              hour_index: hour_index(camera, "2026/05/09/12", 42, count: count)
            }
          ],
          opts: [
            writer_id: writer_id,
            load_writer_only: true,
            validate_loaded_placements: false,
            io_lane: :camera_index_materializer,
            io_volume: volume
          ]
        }
      end

    assert [{:ok, patched1, stats1}, {:ok, patched2, stats2}] =
             apply_camera_hour_changes_fast_batch_with_stats(requests)

    assert patched1.segment_count == 25
    assert patched2.segment_count == 30
    assert stats1.updated_hours == 1
    assert stats2.updated_hours == 1

    assert %{
             patch: %{count: 2},
             patchBatch: %{count: 1, batchRequestCount: 2},
             patchPhases: %{
               prepare: %{count: 2}
             },
             rewrite: %{count: 0}
           } = stats = CameraIndexCidx.stats()

    assert stats.patchPhases.pwrite.count in [0, 1]

    CameraIndexCache.clear()

    for {camera, count} <- Enum.zip(cameras, [25, 30]) do
      assert {:ok, loaded} =
               load_camera_index(volume, camera,
                 writer_id: writer_id,
                 load_writer_only: true,
                 validate_loaded_placements: false
               )

      assert loaded.segment_count == count
    end

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "cidx batch patch returns tagged ok result list" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    writer_id = "writer-a"
    camera = "cam1"

    index = camera_index(volume, camera, writer_id, ["2026/05/09/12"])
    assert {:ok, _saved} = save_camera_index(volume, camera, index, writer_id: writer_id)

    cidx_path =
      volume
      |> CameraIndex.path(camera, writer_id: writer_id)
      |> CameraIndexCidx.path_for_term_path()

    request = %{
      path: cidx_path,
      volume_id: volume.id,
      camera: camera,
      writer_id: writer_id,
      deleted_hour_keys: [],
      updates: [
        %{
          camera: camera,
          hour_key: "2026/05/09/12",
          hour_path: Path.join([root, "segments", camera, "2026", "05", "09", "12"]),
          hour_index: hour_index(camera, "2026/05/09/12", 42, count: 25)
        }
      ],
      opts: [writer_id: writer_id, io_lane: :camera_index_materializer, io_volume: volume]
    }

    assert {:ok, [{:ok, %{index: patched, summary: summary, updated_hours: 1}}]} =
             CameraIndexCidx.patch_hour_changes_batch([request],
               io_lane: :camera_index_materializer,
               io_volume: volume
             )

    assert patched.segment_count == 25
    assert summary.segment_count == 25

    assert %{
             patch: %{count: 1},
             patchBatch: %{count: 1, batchRequestCount: 1}
           } = CameraIndexCidx.stats()

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "legacy cidx intent flusher is disabled by default" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    writer_id = "writer-a"
    camera = "cam1"

    index = camera_index(volume, camera, writer_id, ["2026/05/09/12"])
    assert {:ok, _saved} = save_camera_index(volume, camera, index, writer_id: writer_id)

    CameraIndexCidx.reset_metrics()
    CameraIndexIntentFlusher.reset_stats()

    request = fn count ->
      %{
        volume: volume,
        camera: camera,
        deleted_hour_keys: [],
        updates: [
          %{
            camera: camera,
            hour_key: "2026/05/09/12",
            hour_path: Path.join([root, "segments", camera, "2026", "05", "09", "12"]),
            hour_index: hour_index(camera, "2026/05/09/12", 42, count: count)
          }
        ],
        opts: [
          writer_id: writer_id,
          load_writer_only: true,
          validate_loaded_placements: false,
          io_lane: :camera_index_materializer,
          io_volume: volume
        ]
      }
    end

    assert [
             {:error, :legacy_camera_index_intent_flusher_disabled},
             {:error, :legacy_camera_index_intent_flusher_disabled}
           ] = CameraIndexIntentFlusher.flush_requests([request.(25), request.(30)])

    assert %{
             receivedIntents: 0,
             replacedIntents: 0,
             writtenPatches: 0,
             errors: 0,
             lastBatchSize: 0
           } = CameraIndexIntentFlusher.stats()

    assert %{patch: %{count: 0}, patchPhases: %{pwrite: %{count: 0}}} =
             CameraIndexCidx.stats()

    CameraIndexCache.clear()

    assert {:ok, loaded} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert loaded.segment_count == 10

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "keeps legacy cidx layout cache disabled despite runtime max size" do
    old_ttl = Application.fetch_env(:sesame_dvr, :storage_camera_index_cidx_layout_cache_ttl_ms)
    old_max = Application.fetch_env(:sesame_dvr, :storage_camera_index_cidx_layout_cache_max_size)

    Application.put_env(:sesame_dvr, :storage_camera_index_cidx_layout_cache_ttl_ms, 60_000)
    Application.put_env(:sesame_dvr, :storage_camera_index_cidx_layout_cache_max_size, 1)

    on_exit(fn ->
      restore_app_env(:storage_camera_index_cidx_layout_cache_ttl_ms, old_ttl)
      restore_app_env(:storage_camera_index_cidx_layout_cache_max_size, old_max)
    end)

    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    writer_id = "writer-a"

    assert {:ok, _saved} =
             save_camera_index(
               volume,
               "cam1",
               camera_index(volume, "cam1", writer_id, ["2026/05/09/12"]),
               writer_id: writer_id
             )

    assert {:ok, _saved} =
             save_camera_index(
               volume,
               "cam2",
               camera_index(volume, "cam2", writer_id, ["2026/05/09/12"]),
               writer_id: writer_id
             )

    assert %{
             entries: 0,
             enabled: false,
             maxEntries: 0,
             prunedOverLimit: 0
           } = CameraIndexCidx.stats().layoutCache

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "does not store cidx layout through legacy CameraIndexCache" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    assert {:ok, _saved} =
             save_camera_index(
               volume,
               camera,
               camera_index(volume, camera, writer_id, ["2026/05/09/12", "2026/05/09/13"]),
               writer_id: writer_id
             )

    cidx_path =
      volume
      |> CameraIndex.path(camera, writer_id: writer_id)
      |> CameraIndexCidx.path_for_term_path()

    case :ets.whereis(:sesame_dvr_storage_camera_index_layout_cache) do
      :undefined -> :ok
      table -> assert :ets.lookup(table, cidx_path) == []
    end

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "reports disabled cidx layout cache when runtime max size is zero" do
    old_ttl = Application.fetch_env(:sesame_dvr, :storage_camera_index_cidx_layout_cache_ttl_ms)
    old_max = Application.fetch_env(:sesame_dvr, :storage_camera_index_cidx_layout_cache_max_size)

    Application.put_env(:sesame_dvr, :storage_camera_index_cidx_layout_cache_ttl_ms, 60_000)
    Application.put_env(:sesame_dvr, :storage_camera_index_cidx_layout_cache_max_size, 0)

    on_exit(fn ->
      restore_app_env(:storage_camera_index_cidx_layout_cache_ttl_ms, old_ttl)
      restore_app_env(:storage_camera_index_cidx_layout_cache_max_size, old_max)
    end)

    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    assert {:ok, _saved} =
             save_camera_index(
               volume,
               camera,
               camera_index(volume, camera, writer_id, ["2026/05/09/12"]),
               writer_id: writer_id
             )

    assert %{
             entries: 0,
             enabled: false,
             maxEntries: 0,
             skipped: skipped
           } = CameraIndexCidx.stats().layoutCache

    assert skipped >= 1

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "patches deleted hours as tombstones in existing cidx" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"

    index = camera_index(volume, camera, writer_id, ["2026/05/09/12", "2026/05/09/13"])

    assert {:ok, _saved} =
             save_camera_index(volume, camera, index, writer_id: writer_id)

    CameraIndexCidx.reset_metrics()

    assert {:ok, patched, _stats} =
             apply_camera_hour_changes_with_stats(
               volume,
               camera,
               ["2026/05/09/12"],
               [],
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert Map.keys(patched.hours) == ["2026/05/09/13"]
    assert patched.deleted_hours == ["2026/05/09/12"]
    assert %{patch: %{count: 1}, rewrite: %{count: 0}} = CameraIndexCidx.stats()

    CameraIndexCache.clear()

    assert {:ok, loaded} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert Map.keys(loaded.hours) == ["2026/05/09/13"]
    assert loaded.deleted_hours == ["2026/05/09/12"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "loaded placement validation is opt-in for repair callers" do
    old_fallback = Application.fetch_env(:sesame_dvr, :retention_filesystem_fallback_enabled)
    on_exit(fn -> restore_app_env(:retention_filesystem_fallback_enabled, old_fallback) end)

    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"
    hour_key = "2026/05/09/12"

    index = camera_index(volume, camera, writer_id, [hour_key])

    assert {:ok, _saved} =
             save_camera_index(volume, camera, index, writer_id: writer_id)

    Application.put_env(:sesame_dvr, :retention_filesystem_fallback_enabled, false)
    CameraIndexCache.clear()

    assert {:ok, trusted_index} =
             load_camera_index(volume, camera, writer_id: writer_id, load_writer_only: true)

    assert Map.has_key?(trusted_index.hours, hour_key)

    Application.put_env(:sesame_dvr, :retention_filesystem_fallback_enabled, true)
    CameraIndexCache.clear()

    assert {:ok, still_trusted_index} =
             load_camera_index(volume, camera, writer_id: writer_id, load_writer_only: true)

    assert Map.has_key?(still_trusted_index.hours, hour_key)

    Application.put_env(:sesame_dvr, :retention_filesystem_fallback_enabled, false)
    CameraIndexCache.clear()

    assert {:ok, explicit_validation_index} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               load_writer_only: true,
               validate_loaded_placements: true
             )

    refute Map.has_key?(explicit_validation_index.hours, hour_key)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "primary cidx shadows stale legacy catalog shard during logical load" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: root}
    camera = "cam1"
    writer_id = "writer-a"
    stale_writer_id = "#{writer_id}-catalog-shard-27"
    stale_hour = "2026/05/09/12"
    live_hour = "2026/05/09/13"

    assert {:ok, _saved} =
             save_camera_index(
               volume,
               camera,
               camera_index(volume, camera, writer_id, [live_hour]),
               writer_id: writer_id
             )

    stale_index = camera_index(volume, camera, stale_writer_id, [stale_hour, live_hour])
    stale_term_path = CameraIndex.path(volume, camera, writer_id: stale_writer_id)
    File.mkdir_p!(Path.dirname(stale_term_path))
    File.write!(stale_term_path, :erlang.term_to_binary(stale_index))

    CameraIndexCache.clear()

    assert {:ok, logical_index} =
             load_camera_index(volume, camera,
               writer_id: writer_id,
               validate_loaded_placements: false
             )

    refute Map.has_key?(logical_index.hours, stale_hour)
    assert Map.has_key?(logical_index.hours, live_hour)

    assert {:ok, legacy_shard} =
             load_camera_index(volume, camera,
               writer_id: stale_writer_id,
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert Map.has_key?(legacy_shard.hours, stale_hour)

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp save_camera_index(volume, camera, index, opts) do
    CameraIndex.save(volume, camera, index, legacy_write_opts(opts))
  end

  defp load_camera_index(volume, camera, opts) do
    CameraIndex.load(volume, camera, legacy_read_opts(opts))
  end

  defp load_camera_hours(volume, camera, hour_keys, opts) do
    CameraIndex.load_hours(volume, camera, hour_keys, legacy_read_opts(opts))
  end

  defp camera_index_summary(volume, camera, opts) do
    CameraIndex.camera_summary(volume, camera, legacy_read_opts(opts))
  end

  defp apply_camera_hour_changes_with_stats(volume, camera, deleted_hours, updates, opts) do
    CameraIndex.apply_hour_changes_with_stats(
      volume,
      camera,
      deleted_hours,
      updates,
      legacy_write_opts(opts)
    )
  end

  defp apply_camera_hour_changes_fast_with_stats(
         volume,
         camera,
         deleted_hours,
         updates,
         opts
       ) do
    CameraIndex.apply_hour_changes_fast_with_stats(
      volume,
      camera,
      deleted_hours,
      updates,
      legacy_write_opts(opts)
    )
  end

  defp apply_camera_hour_changes_fast_batch_with_stats(requests) do
    requests
    |> Enum.map(fn
      %{opts: opts} = request when is_list(opts) -> %{request | opts: legacy_write_opts(opts)}
      request -> request
    end)
    |> CameraIndex.apply_hour_changes_fast_batch_with_stats()
  end

  defp legacy_write_opts(opts) do
    opts
    |> Keyword.put(:legacy_camera_index_write?, true)
    |> Keyword.put(:legacy_camera_index_read?, true)
  end

  defp legacy_read_opts(opts) do
    Keyword.put(opts, :legacy_camera_index_read?, true)
  end

  defp camera_index(%Volume{id: volume_id, root: root}, camera, writer_id, hour_keys) do
    hours =
      hour_keys
      |> Enum.with_index()
      |> Map.new(fn {hour_key, index} ->
        generation = index + 1
        hour_index = hour_index(camera, hour_key, generation)

        placement = %{
          hour_key: hour_key,
          hour_path: Path.join(["segments", camera | String.split(hour_key, "/")]),
          index_file: ".hour_index.#{writer_id}.term",
          from_unix_ms: get_in(hour_index, [:summary, :from_unix_ms]),
          to_unix_ms: get_in(hour_index, [:summary, :to_unix_ms]),
          segment_count: get_in(hour_index, [:summary, :count]),
          bytes: get_in(hour_index, [:summary, :bytes]),
          latest_segment_unix_ms: get_in(hour_index, [:summary, :to_unix_ms]),
          generation: generation,
          status: :online,
          retention_pending: false,
          summary: hour_index.summary
        }

        {hour_key, [placement]}
      end)

    %{
      version: 1,
      volume_id: volume_id,
      writer_id: writer_id,
      camera: camera,
      updated_at_unix: System.system_time(:second),
      hour_count: map_size(hours),
      segment_count: map_size(hours) * 10,
      bytes: map_size(hours) * 1_000,
      from_unix_ms: hours_from_ms(hours),
      to_unix_ms: hours_to_ms(hours),
      latest_segment_unix_ms: hours_to_ms(hours),
      hours: hours,
      root: root
    }
    |> Map.delete(:root)
  end

  defp hour_index(camera, hour_key, generation, opts \\ []) do
    from_unix = hour_key |> hour_start() |> unix()
    from_ms = from_unix * 1_000
    duration = Keyword.get(opts, :duration, 8)
    count = Keyword.get(opts, :count, 10)
    bytes = Keyword.get(opts, :bytes, 1_000)
    to_ms = from_ms + duration * 1_000

    %{
      camera: camera,
      hour_key: hour_key,
      hour_path: Path.join(["segments", camera | String.split(hour_key, "/")]),
      generation: generation,
      summary: %{
        count: count,
        from_unix_ms: from_ms,
        to_unix_ms: to_ms,
        ranges: [%{from: from_unix, duration: duration}],
        bytes: bytes
      }
    }
  end

  defp hour_start(hour_key) do
    [year, month, day, hour] = String.split(hour_key, "/")

    {:ok, date} =
      Date.new(
        String.to_integer(year),
        String.to_integer(month),
        String.to_integer(day)
      )

    {:ok, time} = Time.new(String.to_integer(hour), 0, 0)
    {:ok, datetime} = DateTime.new(date, time, "Etc/UTC")
    datetime
  end

  defp unix(%DateTime{} = datetime), do: DateTime.to_unix(datetime)
  defp unix_ms(%DateTime{} = datetime), do: DateTime.to_unix(datetime, :millisecond)

  defp hours_from_ms(hours) do
    hours
    |> Enum.map(fn {_hour_key, [placement]} -> placement.from_unix_ms end)
    |> Enum.min(fn -> nil end)
  end

  defp hours_to_ms(hours) do
    hours
    |> Enum.map(fn {_hour_key, [placement]} -> placement.to_unix_ms end)
    |> Enum.max(fn -> nil end)
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "camera_index_cidx_test_#{System.unique_integer([:positive])}")
  end

  defp raw_op_calls(operation) do
    RawFileIO.stats().operations
    |> Enum.find_value(0, fn row ->
      if row.operation == operation, do: row.calls
    end)
  end

  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
end
