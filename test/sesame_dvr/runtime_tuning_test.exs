defmodule SesameDvr.RuntimeTuningTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Ingest.ArchiveCatalogQueue
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.RuntimeTuning
  alias SesameDvr.Storage.IndexWal
  alias SesameDvr.Storage.IndexWal.CompactorWorker

  setup do
    env_keys = [
      "SESAME_DVR_RETENTION_MAX_CAMERAS_PER_TICK",
      "SESAME_DVR_INDEX_WAL_BEST_EFFORT_APPEND_TIMEOUT_MS"
    ]

    old_env = Map.new(env_keys, &{&1, System.get_env(&1)})
    old_app_env = Application.fetch_env(:sesame_dvr, :retention_volume_cleanup_concurrency)
    old_delete_queue_state = :sys.get_state(DeleteQueue, 2_000)

    on_exit(fn ->
      RuntimeTuning.reset()
      restore_app_env(:retention_volume_cleanup_concurrency, old_app_env)
      :sys.replace_state(DeleteQueue, fn _state -> old_delete_queue_state end)

      Enum.each(old_env, fn
        {key, nil} -> System.delete_env(key)
        {key, value} -> System.put_env(key, value)
      end)
    end)

    :ok
  end

  test "patches delete queue state without restarting the queue" do
    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "deleteQueue" => %{
                   "max_workers" => 3,
                   "max_active_dirs" => 2,
                   "fast_drain_interval_ms" => 250
                 }
               }
             })

    assert %{max_workers: 3, max_active_dirs: 2, fast_drain_interval_ms: 250} =
             :sys.get_state(DeleteQueue, 2_000)

    assert "runtime_state" =
             snapshot
             |> field("deleteQueue", "max_workers")
             |> Map.fetch!(:source)

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "patches archive catalog queue flush settings across shards" do
    old_stats = ArchiveCatalogQueue.stats()
    assert old_stats.running

    assert {:ok, snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "archiveCatalogQueue" => %{
                   "catalog_flush_max_updates" => 7,
                   "catalog_flush_delay_ms" => 1_234,
                   "catalog_force_flush_ms" => 5_678,
                   "volume_index_flush_ms" => 9_999
                 }
               }
             })

    stats = ArchiveCatalogQueue.stats()
    assert stats.catalogFlushMaxUpdates == 7
    assert stats.catalogFlushShardMaxUpdates == 7
    assert stats.catalogFlushDelayMs == 1_234
    assert stats.catalogForceFlushMs == 5_678
    assert stats.volumeIndexFlushMs == 9_999

    assert Enum.all?(stats.shards, fn shard ->
             shard.catalogFlushMaxUpdates == 7 and
               shard.catalogFlushDelayMs == 1_234 and
               shard.catalogForceFlushMs == 5_678 and
               shard.volumeIndexFlushMs == 9_999
           end)

    assert "runtime_state" =
             snapshot
             |> field("archiveCatalogQueue", "catalog_flush_max_updates")
             |> Map.fetch!(:source)

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable

    restored = ArchiveCatalogQueue.stats()
    assert restored.catalogFlushMaxUpdates == old_stats.catalogFlushMaxUpdates
    assert restored.catalogFlushDelayMs == old_stats.catalogFlushDelayMs
    assert restored.catalogForceFlushMs == old_stats.catalogForceFlushMs
    assert restored.volumeIndexFlushMs == old_stats.volumeIndexFlushMs
  end

  test "applies scheduler and WAL env-style overrides only inside the current runtime" do
    assert {:ok, _snapshot} =
             RuntimeTuning.update(%{
               "values" => %{
                 "retentionScheduler" => %{"retention_max_cameras_per_tick" => "7"},
                 "indexWal" => %{"best_effort_append_timeout_ms" => "33"}
               }
             })

    assert System.get_env("SESAME_DVR_RETENTION_MAX_CAMERAS_PER_TICK") == "7"
    assert System.get_env("SESAME_DVR_INDEX_WAL_BEST_EFFORT_APPEND_TIMEOUT_MS") == "33"

    assert {:ok, reset_snapshot} = RuntimeTuning.reset()
    refute reset_snapshot.resetAvailable
  end

  test "rejects unknown tuning fields" do
    assert {:error, {:unknown_runtime_tuning_field, "deleteQueue", "anything"}} =
             RuntimeTuning.update(%{
               "values" => %{
                 "deleteQueue" => %{"anything" => 1}
               }
             })
  end

  test "summarizes unavailable runtime processes without raw GenServer exits" do
    snapshot = RuntimeTuning.snapshot()
    compactor = section(snapshot, "walCompactor")

    if Process.whereis(SesameDvr.Storage.IndexWal.CompactorWorker) == nil do
      assert compactor.status == "unavailable"
      assert compactor.unavailableReason == "process_not_running"

      assert Enum.all?(compactor.fields, fn field ->
               field.source == "unavailable" and field.error == "process_not_running"
             end)
    end
  end

  test "runs WAL compactor once with a JSON-safe unwrapped result" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sesame_runtime_tuning_wal_#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf(root) end)

    start_supervised!({IndexWal, root: root, shard_count: 1})
    start_supervised!({CompactorWorker, name: CompactorWorker, root: root, auto: false})

    assert {:ok, payload} = RuntimeTuning.run_wal_compactor_once()
    assert is_map(payload.result)
    assert payload.result.mutations == 0
    refute is_binary(payload.result)
    assert is_map(payload.runtimeTuning)
    assert Jason.encode!(payload)
  end

  defp field(snapshot, section_id, key) do
    snapshot
    |> section(section_id)
    |> Map.fetch!(:fields)
    |> Enum.find(&(&1.key == key))
  end

  defp section(snapshot, section_id) do
    Enum.find(snapshot.sections, &(&1.id == section_id))
  end

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
end
