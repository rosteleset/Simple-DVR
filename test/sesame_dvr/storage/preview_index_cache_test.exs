defmodule SesameDvr.Storage.PreviewIndexCacheTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Storage.PreviewIndexCache

  setup do
    PreviewIndexCache.clear()
    on_exit(fn -> PreviewIndexCache.clear() end)
  end

  test "preview index cache tables outlive caller processes" do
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

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_preview_index_cache_#{System.unique_integer([:positive])}")
  end
end
