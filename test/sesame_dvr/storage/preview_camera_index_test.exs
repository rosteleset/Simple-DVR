defmodule SesameDvr.Storage.PreviewCameraIndexTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.IndexWriteBudget
  alias SesameDvr.Storage.PreviewCameraIndex
  alias SesameDvr.Storage.PreviewHourIndex
  alias SesameDvr.Storage.PreviewIndexCache
  alias SesameDvr.Storage.VolumeIndex

  setup do
    PreviewIndexCache.clear()
    on_exit(fn -> PreviewIndexCache.clear() end)
  end

  test "volume catalog rebuild writes preview camera and hour indexes" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_400_000
    write_segment(volume.root, camera, hour_key, unix_ms)
    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    assert PreviewCameraIndex.paths(volume, camera) != []
    assert PreviewHourIndex.paths(Path.dirname(preview_path)) != []

    assert PreviewCameraIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:ok, preview_path}

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "preview index write budget stops snapshot writes" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_400_000
    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")

    assert {:error,
            {:budget_exhausted,
             %{phase: :preview_hour_index, written_bytes: 0, max_written_bytes: 1}}} =
             PreviewHourIndex.upsert_preview(
               volume,
               camera,
               hour_key,
               preview_path,
               %{unix_ms: unix_ms, format: :jpg},
               index_write_budget: IndexWriteBudget.new(1)
             )

    assert PreviewHourIndex.paths(Path.dirname(preview_path)) == []

    assert {:error,
            {:budget_exhausted,
             %{phase: :preview_camera_index, written_bytes: 0, max_written_bytes: 1}}} =
             PreviewCameraIndex.save(volume, camera, %{hours: %{}},
               index_write_budget: IndexWriteBudget.new(1)
             )

    assert PreviewCameraIndex.paths(volume, camera) == []

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "preview upsert writes pidx indexes and reloads them after cache clear" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    first_unix_ms = 1_778_342_400_000
    second_unix_ms = first_unix_ms + 10_000

    first_preview_path =
      write_adjacent_preview(volume.root, camera, hour_key, first_unix_ms, "jpg")

    second_preview_path =
      write_adjacent_preview(volume.root, camera, hour_key, second_unix_ms, "jpg")

    first_segment_path = write_segment(volume.root, camera, hour_key, first_unix_ms)
    second_segment_path = write_segment(volume.root, camera, hour_key, second_unix_ms)

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    first_entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: first_unix_ms,
      full_path: first_segment_path
    }

    assert :ok =
             PreviewCameraIndex.upsert_preview(
               config,
               camera,
               first_entry,
               :jpg,
               first_preview_path
             )

    [hour_index_path] = PreviewHourIndex.paths(Path.dirname(first_preview_path))
    [camera_index_path] = PreviewCameraIndex.paths(volume, camera)

    assert Path.extname(hour_index_path) == ".pidx"
    assert Path.extname(camera_index_path) == ".pidx"
    assert File.exists?(hour_index_path)
    assert File.exists?(camera_index_path)
    refute File.exists?(Path.join(Path.dirname(hour_index_path), ".preview_index.term"))
    refute File.exists?(Path.join(Path.dirname(camera_index_path), ".preview_camera_index.term"))

    second_entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: second_unix_ms,
      full_path: second_segment_path
    }

    assert :ok =
             PreviewCameraIndex.upsert_preview(
               config,
               camera,
               second_entry,
               :jpg,
               second_preview_path
             )

    PreviewIndexCache.clear()

    assert PreviewCameraIndex.nearest_preview_path(
             config,
             camera,
             div(second_unix_ms, 1_000),
             :jpg
           ) == {:ok, second_preview_path}

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "legacy preview term indexes migrate to pidx on first read" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    writer_id = "writer-a"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_400_000

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    _segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    preview_dir = Path.dirname(preview_path)

    hour_index =
      PreviewHourIndex.build(volume, camera, hour_key, preview_dir, writer_id: writer_id)

    hour_term_path =
      String.replace_suffix(
        PreviewHourIndex.path(preview_dir, writer_id: writer_id),
        ".pidx",
        ".term"
      )

    hour_pidx_path = PreviewHourIndex.path(preview_dir, writer_id: writer_id)
    File.write!(hour_term_path, :erlang.term_to_binary(hour_index))

    assert {:ok, loaded_hour} = PreviewHourIndex.load(preview_dir, writer_id: writer_id)
    assert loaded_hour.counts.jpg == 1
    assert File.regular?(hour_pidx_path)

    PreviewIndexCache.clear()
    File.rm(hour_term_path)

    assert {:ok, loaded_hour_from_pidx} = PreviewHourIndex.load(preview_dir, writer_id: writer_id)
    assert loaded_hour_from_pidx.counts.jpg == 1

    camera_index = PreviewCameraIndex.build(volume, camera, writer_id: writer_id)

    camera_term_path =
      String.replace_suffix(
        PreviewCameraIndex.path(volume, camera, writer_id: writer_id),
        ".pidx",
        ".term"
      )

    camera_pidx_path = PreviewCameraIndex.path(volume, camera, writer_id: writer_id)
    File.write!(camera_term_path, :erlang.term_to_binary(camera_index))

    PreviewIndexCache.clear()

    assert {:ok, loaded_camera} = PreviewCameraIndex.load(volume, camera, writer_id: writer_id)
    assert Map.has_key?(loaded_camera.hours, hour_key)
    assert File.regular?(camera_pidx_path)

    PreviewIndexCache.clear()
    File.rm(camera_term_path)

    assert {:ok, loaded_camera_from_pidx} =
             PreviewCameraIndex.load(volume, camera, writer_id: writer_id)

    assert Map.has_key?(loaded_camera_from_pidx.hours, hour_key)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "preview lookup does not rebuild whole-camera index on read-path miss" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_400_000
    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    assert PreviewCameraIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:error, :preview_not_found}

    assert PreviewCameraIndex.paths(volume, camera) == []
    assert PreviewHourIndex.paths(Path.dirname(preview_path)) == []

    assert {:ok, _index} = PreviewCameraIndex.rebuild(volume, camera)

    assert PreviewCameraIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:ok, preview_path}

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "fallback preview lookup returns the newest older preview without a time window" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    first_unix_ms = 1_778_342_400_000
    older_unix_ms = first_unix_ms + 20_000
    future_unix_ms = first_unix_ms + 7_200_000

    first_path = write_adjacent_preview(volume.root, camera, hour_key, first_unix_ms, "jpg")
    older_path = write_adjacent_preview(volume.root, camera, hour_key, older_unix_ms, "jpg")

    _future_path =
      write_adjacent_preview(volume.root, camera, "2026/05/09/14", future_unix_ms, "jpg")

    write_segment(volume.root, camera, hour_key, first_unix_ms)
    write_segment(volume.root, camera, hour_key, older_unix_ms)
    write_segment(volume.root, camera, "2026/05/09/14", future_unix_ms)

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    assert {:ok, _index} = VolumeIndex.rebuild(volume)

    assert PreviewCameraIndex.fallback_preview_path(
             config,
             camera,
             div(first_unix_ms, 1_000) + 3_600,
             :jpg
           ) == {:ok, older_path}

    assert PreviewCameraIndex.fallback_preview_path(
             config,
             camera,
             div(first_unix_ms, 1_000) - 60,
             :jpg
           ) == {:error, :preview_not_found}

    assert PreviewCameraIndex.fallback_preview_path(
             config,
             camera,
             div(first_unix_ms, 1_000),
             :jpg
           ) == {:ok, first_path}

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "preview lookup caches decoded camera and hour preview indexes" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_400_000
    write_segment(volume.root, camera, hour_key, unix_ms)
    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    PreviewIndexCache.clear()
    assert PreviewIndexCache.size() == 0

    assert PreviewCameraIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:ok, preview_path}

    assert PreviewIndexCache.size() >= 2

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "preview index cache tables outlive caller processes" do
    PreviewIndexCache.clear()

    task =
      Task.async(fn ->
        assert ["index.term"] =
                 PreviewIndexCache.get_or_list_paths(:test_paths, "/tmp/preview-cache-test", fn ->
                   ["index.term"]
                 end)

        :ok
      end)

    assert :ok = Task.await(task)

    assert PreviewIndexCache.size() == 1
  end

  test "preview index cache can be refreshed after save without directory invalidation" do
    PreviewIndexCache.clear()

    dir = Path.join(tmp_dir(), "preview-cache-refresh")
    index_path = Path.join(dir, ".preview_index.writer.term")
    index = %{camera: "cam1", previews: []}

    assert [] =
             PreviewIndexCache.get_or_list_paths(:preview_hour_index_paths, dir, fn ->
               []
             end)

    assert :ok = PreviewIndexCache.put_loaded(index_path, {:ok, index})

    assert :ok =
             PreviewIndexCache.remember_listed_path(
               :preview_hour_index_paths,
               dir,
               index_path
             )

    assert [^index_path] =
             PreviewIndexCache.get_or_list_paths(:preview_hour_index_paths, dir, fn ->
               flunk("path cache should be refreshed by save")
             end)

    assert {:ok, ^index} =
             PreviewIndexCache.get_or_load(index_path, fn ->
               flunk("decoded index cache should be refreshed by save")
             end)
  end

  test "preview index cache stats split pidx legacy and negative entries" do
    PreviewIndexCache.clear()

    dir = Path.join(tmp_dir(), "preview-cache-stats")
    pidx_path = Path.join(dir, ".preview_index.writer.pidx")
    legacy_path = Path.join(dir, ".preview_index.writer.term")
    missing_pidx_path = Path.join(dir, ".preview_index.missing.pidx")

    assert :ok = PreviewIndexCache.put_loaded(pidx_path, {:ok, %{format: :pidx}})
    assert :ok = PreviewIndexCache.put_loaded(legacy_path, {:ok, %{format: :legacy}})

    assert :error =
             PreviewIndexCache.get_or_load(
               missing_pidx_path,
               fn -> :error end,
               preview_index_cache_errors: true
             )

    assert :ok = PreviewIndexCache.remember_listed_path(:preview_hour_index_paths, dir, pidx_path)

    stats = PreviewIndexCache.stats()

    assert stats.entries == 4
    assert stats.indexEntries == 3
    assert stats.pathEntries == 1
    assert stats.pidxEntries == 2
    assert stats.pidxOkEntries == 1
    assert stats.pidxErrorEntries == 1
    assert stats.legacyEntries == 1
    assert stats.legacyOkEntries == 1
    assert stats.errorEntries == 1
    assert stats.okEntries == 2
    assert stats.index.pidxErrorEntries == 1
    assert stats.paths.entries == 1
  end

  test "preview index cache caps cached error entries separately from positive entries" do
    PreviewIndexCache.clear()

    dir = Path.join(tmp_dir(), "preview-cache-error-cap")
    ok_path = Path.join(dir, ".preview_index.writer.pidx")
    assert :ok = PreviewIndexCache.put_loaded(ok_path, {:ok, %{format: :pidx}})

    for index <- 1..3 do
      missing_path = Path.join(dir, ".preview_index.missing-#{index}.pidx")

      assert :error =
               PreviewIndexCache.get_or_load(
                 missing_path,
                 fn -> :error end,
                 preview_index_cache_errors: true,
                 preview_index_cache_error_max_size: 1
               )
    end

    stats = PreviewIndexCache.stats(preview_index_cache_error_max_size: 1)

    assert stats.okEntries == 1
    assert stats.errorEntries == 1
    assert stats.index.errorMaxEntries == 1
  end

  test "preview index cache clear is safe during concurrent reads" do
    PreviewIndexCache.clear()

    tasks =
      for worker <- 1..8 do
        Task.async(fn ->
          for iteration <- 1..40 do
            if rem(iteration, 5) == 0, do: PreviewIndexCache.clear()

            assert [_path] =
                     PreviewIndexCache.get_or_list_paths(
                       :test_paths,
                       "/tmp/preview-cache-test-#{worker}",
                       fn -> ["#{worker}-#{iteration}.term"] end
                     )

            assert {:ok, %{worker: ^worker}} =
                     PreviewIndexCache.get_or_load(
                       "/tmp/preview-cache-test-#{worker}.term",
                       fn -> {:ok, %{worker: worker, iteration: iteration}} end
                     )
          end
        end)
      end

    Enum.each(tasks, &Task.await(&1, 5_000))
  end

  test "preview index cache is refreshed after preview upsert" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    first_unix_ms = 1_778_342_400_000
    second_unix_ms = first_unix_ms + 10_000

    first_preview_path =
      write_adjacent_preview(volume.root, camera, hour_key, first_unix_ms, "jpg")

    second_preview_path =
      write_adjacent_preview(volume.root, camera, hour_key, second_unix_ms, "jpg")

    write_segment(volume.root, camera, hour_key, first_unix_ms)
    second_segment_path = write_segment(volume.root, camera, hour_key, second_unix_ms)

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    PreviewIndexCache.clear()

    assert PreviewCameraIndex.nearest_preview_path(
             config,
             camera,
             div(first_unix_ms, 1_000),
             :jpg
           ) ==
             {:ok, first_preview_path}

    entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: second_unix_ms,
      full_path: second_segment_path
    }

    assert :ok =
             PreviewCameraIndex.upsert_preview(config, camera, entry, :jpg, second_preview_path)

    assert PreviewCameraIndex.nearest_preview_path(
             config,
             camera,
             div(second_unix_ms, 1_000),
             :jpg
           ) ==
             {:ok, second_preview_path}

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp write_adjacent_preview(root, camera, hour_key, unix_ms, extension) do
    preview_dir =
      Path.join([root, "segments", camera | String.split(hour_key, "/") ++ [".previews"]])

    File.mkdir_p!(preview_dir)
    path = Path.join(preview_dir, "#{unix_ms}_preview.#{extension}")
    File.write!(path, "preview")
    path
  end

  defp write_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    path = Path.join(hour_path, "#{unix_ms}.fmp4")
    File.write!(path, "segment")
    path
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_preview_camera_index_#{System.unique_integer([:positive])}")
  end
end
