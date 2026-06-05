defmodule SesameDvr.Storage.IndexWalTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Storage.IndexWal
  alias SesameDvr.Storage.IndexWal.CompactorWorker
  alias SesameDvr.Storage.IndexWal.Mutation
  alias SesameDvr.Storage.IndexWal.Overlay
  alias SesameDvr.Storage.IndexWal.Shard
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Retention.IndexMutationQueue
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexCache
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.PreviewCameraIndex
  alias SesameDvr.Storage.PreviewHourIndex
  alias SesameDvr.Storage.PreviewIndexCache
  alias SesameDvr.Storage.TimelapseCameraIndex
  alias SesameDvr.Storage.VolumeIndex

  setup do
    root = Path.join(System.tmp_dir!(), "sesame_index_wal_#{System.unique_integer([:positive])}")

    CameraIndexCache.clear()
    HourIndexCache.clear()
    PreviewIndexCache.clear()

    on_exit(fn -> File.rm_rf(root) end)

    {:ok, root: root}
  end

  test "builds stable idempotency ids for equivalent mutations" do
    attrs = %{
      type: :segment_added,
      volume_id: "vol-a",
      camera_name: "cam-1",
      hour_key: "2026/06/03/10",
      filename: "1000.fmp4",
      generation: 1,
      segment: %{path: "/archive/1000.fmp4", start_unix_ms: 1_000}
    }

    assert {:ok, first} = Mutation.new(attrs)
    assert {:ok, second} = Mutation.new(Map.put(attrs, "metadata", %{"source" => "test"}))
    assert first.id == second.id
    assert Mutation.index_key(first) == {:hour, "vol-a", "cam-1", "2026/06/03/10"}
  end

  test "appends mutations to sharded WAL and replays them into an overlay", %{root: root} do
    name = Module.concat(__MODULE__, "Wal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 4})

    mutations = [
      mutation(:segment_added, generation: 1, filename: "1000.fmp4"),
      mutation(:segment_added, generation: 1, filename: "2000.fmp4"),
      mutation(:hour_summary_upsert, generation: 1, summary: %{count: 2, bytes: 20})
    ]

    assert {:ok, %{mutations: 3, shards: shard_count}} = IndexWal.append(name, mutations, [])
    assert shard_count > 0

    assert %{
             appendedMutations: 3,
             appendedBytes: bytes,
             shardCount: 4,
             appendCount: 1,
             appendTotalMicros: append_total_us,
             appendAvgMicros: append_avg_us,
             appendMaxMicros: append_max_us,
             lastAppendMicros: last_append_us,
             lastAppendAtMs: last_append_at_ms,
             lastAppendShards: last_append_shards,
             walBacklog: wal_backlog,
             shards: shard_stats
           } = IndexWal.stats(name)

    assert bytes > 0
    assert wal_backlog.fileBytes == bytes
    assert wal_backlog.checkpointedBytes == 0
    assert wal_backlog.pendingBytes == bytes
    assert wal_backlog.pendingShardCount == last_append_shards
    assert wal_backlog.maxPendingBytes > 0
    assert length(wal_backlog.topShards) <= 10
    assert append_total_us >= 0
    assert append_avg_us >= 0
    assert append_max_us >= last_append_us
    assert last_append_at_ms > 0
    assert last_append_shards == shard_count

    assert Enum.any?(shard_stats, fn shard ->
             shard.appendCount > 0 and shard.appendTotalMicros >= 0 and
               shard.appendAvgMicros >= 0 and shard.appendMaxMicros >= shard.lastAppendMicros and
               shard.lastAppendAtMs > 0
           end)

    assert %{
             overlay: %{
               segments: 2,
               hourSummaries: 1,
               totalEntries: 3,
               hourKeys: 1,
               cameraKeys: 1,
               heapBytes: heap_bytes,
               mutationStats: %{applied: 3},
               topHourKeys: [
                 %{
                   volumeId: "vol-a",
                   cameraName: "cam-1",
                   hourKey: "2026/06/03/10",
                   total: 3
                 }
               ],
               topCameraKeys: [
                 %{volumeId: "vol-a", cameraName: "cam-1", total: 3}
               ]
             }
           } = IndexWal.stats(name, top_limit: 10)

    # Runtime stats avoid walking the full overlay unless a heap budget is configured.
    assert heap_bytes == 0

    assert %{overlay: %{topHourKeys: [], topCameraKeys: []}} = IndexWal.stats(name)

    assert %{shardStatsIncluded: false} =
             compact_stats = IndexWal.stats(name, include_shards: false)

    refute Map.has_key?(compact_stats, :shards)
    assert compact_stats.walBacklog.pendingBytes > 0

    assert {:ok, %{mutations: replayed, overlay: overlay, stats: stats}} =
             IndexWal.replay(root, into: :overlay)

    assert length(replayed) == 3
    assert stats.mutations == 3
    assert stats.invalidRecords == 0
    assert stats.partialRecords == 0

    assert Enum.map(
             Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10"),
             & &1.filename
           ) ==
             ["1000.fmp4", "2000.fmp4"]

    assert Overlay.hour_summary(overlay, "vol-a", "cam-1", "2026/06/03/10") == %{
             count: 2,
             bytes: 20
           }

    replay_name = Module.concat(__MODULE__, "ReplayWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: replay_name, root: root, shard_count: 4})

    assert %{replay: %{mutations: 3}, overlay: %{segments: 2, hourSummaries: 1}} =
             IndexWal.stats(replay_name)
  end

  test "can skip hot-path overlay maintenance while keeping WAL durable", %{root: root} do
    name = Module.concat(__MODULE__, "NoOverlayWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 4, maintain_overlay: false})

    mutations = [
      mutation(:segment_added, generation: 1, filename: "1000.fmp4"),
      mutation(:hour_summary_upsert, generation: 1, summary: %{count: 1, bytes: 10})
    ]

    assert {:ok, %{mutations: 2, bytes: bytes}} = IndexWal.append(name, mutations, [])
    assert bytes > 0

    assert %{
             maintainOverlay: false,
             appendedMutations: 2,
             overlay: %{totalEntries: 0, segments: 0, hourSummaries: 0},
             walBacklog: %{fileBytes: ^bytes, pendingBytes: ^bytes}
           } = IndexWal.stats(name)

    assert {:ok, %{skipped: true, reason: :overlay_not_maintained}} =
             IndexWal.refresh_overlay(name)

    assert %{
             maintainOverlay: false,
             overlay: %{totalEntries: 0, segments: 0, hourSummaries: 0}
           } = IndexWal.stats(name)

    assert {:ok, %{mutations: replayed, overlay: overlay, stats: %{mutations: 2}}} =
             IndexWal.replay(root, into: :overlay)

    assert length(replayed) == 2
    assert Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10") != []

    replay_name =
      Module.concat(__MODULE__, "NoOverlayReplayWal#{System.unique_integer([:positive])}")

    start_supervised!(
      {IndexWal, name: replay_name, root: root, shard_count: 4, maintain_overlay: false}
    )

    assert %{
             maintainOverlay: false,
             replay: %{mutations: 0},
             overlay: %{totalEntries: 0},
             walBacklog: %{fileBytes: ^bytes, pendingBytes: ^bytes}
           } = IndexWal.stats(replay_name)
  end

  test "append refuses batches above configured byte budget before writing WAL", %{root: root} do
    name = Module.concat(__MODULE__, "AppendBudgetWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 1, max_append_bytes: 1})

    assert {:error, {:append_too_large, %{bytes: bytes, max_append_bytes: 1, shard: 0}}} =
             IndexWal.append(name, mutation(:segment_added, generation: 1, filename: "1000.fmp4"))

    assert bytes > 1

    assert %{
             appendErrors: 1,
             appendedMutations: 0,
             maxAppendBytes: 1,
             shards: [%{appendErrors: 1, appendedMutations: 0, maxAppendBytes: 1}]
           } = IndexWal.stats(name)

    assert {:ok, %{mutations: []}} = IndexWal.replay(root)
  end

  test "append refuses records above configured byte budget before writing WAL", %{root: root} do
    name = Module.concat(__MODULE__, "RecordBudgetWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 1, max_record_bytes: 1})

    assert {:error, {:record_too_large, %{bytes: bytes, max_record_bytes: 1, shard: 0}}} =
             IndexWal.append(name, mutation(:segment_added, generation: 1, filename: "1000.fmp4"))

    assert bytes > 1

    assert %{
             appendErrors: 1,
             appendedMutations: 0,
             maxRecordBytes: 1,
             shards: [%{appendErrors: 1, appendedMutations: 0, maxRecordBytes: 1}]
           } = IndexWal.stats(name)

    assert {:ok, %{mutations: []}} = IndexWal.replay(root)
  end

  test "append refuses overlay above configured heap budget before writing WAL", %{root: root} do
    name = Module.concat(__MODULE__, "OverlayBudgetWal#{System.unique_integer([:positive])}")
    limit = Overlay.heap_bytes(Overlay.new()) + 1

    start_supervised!(
      {IndexWal, name: name, root: root, shard_count: 1, max_overlay_heap_bytes: limit}
    )

    assert {:error,
            {:overlay_too_large,
             %{
               heap_bytes: heap_bytes,
               max_overlay_heap_bytes: ^limit,
               total_entries: 1,
               applied_ids: 1
             }}} =
             IndexWal.append(name, mutation(:segment_added, generation: 1, filename: "1000.fmp4"))

    assert heap_bytes > 1

    assert %{
             appendErrors: 1,
             appendedMutations: 0,
             maxOverlayHeapBytes: ^limit,
             overlayLimitErrors: 1,
             overlayLimitExceeded: false,
             overlay: %{totalEntries: 0}
           } = IndexWal.stats(name)

    assert {:ok, %{mutations: []}} = IndexWal.replay(root)
  end

  test "startup replay stops before growing overlay above configured heap budget", %{root: root} do
    name =
      Module.concat(__MODULE__, "ReplayOverlayBudgetWal#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, name: name, root: root, shard_count: 1})

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(name, mutation(:segment_added, generation: 1, filename: "1000.fmp4"))

    assert :ok = stop_supervised(name)

    limit = Overlay.heap_bytes(Overlay.new()) + 1

    replay_name =
      Module.concat(__MODULE__, "ReplayOverlayBudgetRestart#{System.unique_integer([:positive])}")

    start_supervised!(
      {IndexWal, name: replay_name, root: root, shard_count: 1, max_overlay_heap_bytes: limit}
    )

    assert %{
             maxOverlayHeapBytes: ^limit,
             overlayReady: false,
             overlayLimitExceeded: true,
             overlay: %{totalEntries: 0},
             replay: %{
               mutations: 0,
               truncated: true,
               overlayLimitExceeded: true,
               maxOverlayHeapBytes: ^limit,
               rejectedOverlayHeapBytes: rejected_heap_bytes,
               rejectedOverlayTotalEntries: 1,
               rejectedOverlayAppliedIds: 1,
               tailBytes: tail_bytes
             }
           } = IndexWal.stats(replay_name)

    assert rejected_heap_bytes > limit
    assert tail_bytes > 0
    refute IndexWal.overlay_ready?(replay_name)

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(
               replay_name,
               mutation(:segment_added, generation: 2, filename: "2000.fmp4")
             )

    assert %{overlayReady: false, overlay: %{totalEntries: 0}} = IndexWal.stats(replay_name)
  end

  test "startup replay applies configured replay record byte budget", %{root: root} do
    name =
      Module.concat(__MODULE__, "ReplayRecordBudgetWal#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, name: name, root: root, shard_count: 1})

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(name, mutation(:segment_added, generation: 1, filename: "1000.fmp4"))

    assert :ok = stop_supervised(name)

    replay_name =
      Module.concat(__MODULE__, "ReplayRecordBudgetRestart#{System.unique_integer([:positive])}")

    start_supervised!(
      {IndexWal, name: replay_name, root: root, shard_count: 1, max_replay_record_bytes: 1}
    )

    assert %{
             maxReplayRecordBytes: 1,
             overlay: %{totalEntries: 0},
             replay: %{
               maxRecordBytes: 1,
               mutations: 0,
               oversizedRecords: 1,
               truncated: true,
               completeRecordBytes: 0,
               tailBytes: tail_bytes
             },
             walBacklog: %{pendingBytes: pending_bytes}
           } = IndexWal.stats(replay_name)

    assert tail_bytes > 0
    assert pending_bytes > 0
  end

  test "replay into overlay stops before returning mutations above heap budget", %{root: root} do
    name =
      Module.concat(__MODULE__, "ReplayIntoOverlayBudgetWal#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, name: name, root: root, shard_count: 1})

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(name, mutation(:segment_added, generation: 1, filename: "1000.fmp4"))

    limit = Overlay.heap_bytes(Overlay.new()) + 1

    assert {:ok,
            %{
              mutations: [],
              overlay: %Overlay{},
              stats: %{
                mutations: 0,
                truncated: true,
                overlayLimitExceeded: true,
                maxOverlayHeapBytes: ^limit,
                rejectedOverlayHeapBytes: rejected_heap_bytes,
                tailBytes: tail_bytes
              }
            }} = IndexWal.replay(root, into: :overlay, max_overlay_heap_bytes: limit)

    assert rejected_heap_bytes > limit
    assert tail_bytes > 0
  end

  test "append preflights multi-shard byte budgets before writing any shard", %{root: root} do
    {small, large} = different_shard_budget_mutations(2)
    small_bytes = IO.iodata_length(Shard.encode_record!(small))
    large_bytes = IO.iodata_length(Shard.encode_record!(large))
    max_record_bytes = small_bytes + 1

    assert max_record_bytes < large_bytes

    name = Module.concat(__MODULE__, "PreflightBudgetWal#{System.unique_integer([:positive])}")

    start_supervised!(
      {IndexWal, name: name, root: root, shard_count: 2, max_record_bytes: max_record_bytes}
    )

    assert {:error,
            {:record_too_large,
             %{bytes: ^large_bytes, max_record_bytes: ^max_record_bytes, shard: shard}}} =
             IndexWal.append(name, [small, large])

    assert is_integer(shard)

    assert %{appendErrors: 1, appendedMutations: 0, shards: shard_stats} = IndexWal.stats(name)
    assert Enum.any?(shard_stats, &(&1.appendErrors == 1))
    assert Enum.all?(shard_stats, &(&1.appendedMutations == 0))
    assert {:ok, %{mutations: []}} = IndexWal.replay(root)
  end

  test "append reports the current shard write failure after previous success", %{root: root} do
    name = Module.concat(__MODULE__, "AppendFailureWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 1})

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(name, mutation(:segment_added, generation: 1, filename: "1000.fmp4"))

    shard_path = Shard.shard_path(root, 0)
    File.rm!(shard_path)
    File.mkdir_p!(shard_path)

    assert {:error, :append_failed} =
             IndexWal.append(name, mutation(:segment_added, generation: 2, filename: "2000.fmp4"))

    assert %{appendErrors: 1, appendedMutations: 1, shards: [%{appendErrors: 1}]} =
             IndexWal.stats(name)
  end

  test "best effort append caps caller timeout for direct shard writes", %{root: root} do
    old_env = System.get_env("SESAME_DVR_INDEX_WAL_BEST_EFFORT_APPEND_TIMEOUT_MS")
    System.put_env("SESAME_DVR_INDEX_WAL_BEST_EFFORT_APPEND_TIMEOUT_MS", "25")
    on_exit(fn -> restore_env("SESAME_DVR_INDEX_WAL_BEST_EFFORT_APPEND_TIMEOUT_MS", old_env) end)

    name = Module.concat(__MODULE__, "BestEffortTimeoutWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 1})
    shard_pid = wal_shard_pid(name, 0)

    :ok = :sys.suspend(shard_pid)

    try do
      started_ms = System.monotonic_time(:millisecond)

      assert :ok =
               IndexWal.append_best_effort(
                 mutation(:segment_added, generation: 1, filename: "1000.fmp4"),
                 name: name,
                 timeout: 30_000
               )

      assert System.monotonic_time(:millisecond) - started_ms < 500
    after
      :sys.resume(shard_pid)
    end
  end

  test "stats returns when a shard stats call is unavailable", %{root: root} do
    name = Module.concat(__MODULE__, "StatsTimeoutWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 1})
    shard_pid = wal_shard_pid(name, 0)

    :ok = :sys.suspend(shard_pid)

    try do
      started_ms = System.monotonic_time(:millisecond)
      stats = IndexWal.stats(name, timeout: 1_000, shard_timeout: 25)

      assert System.monotonic_time(:millisecond) - started_ms < 500
      assert stats.shardStatsTimeoutMs == 25
      assert stats.shardStatsTimeouts == 1
      assert [%{shard: 0, status: "unavailable", timeout: true}] = stats.shards
    after
      :sys.resume(shard_pid)
    end
  end

  test "replay tolerates a partial tail record", %{root: root} do
    good = mutation(:segment_added, generation: 1)
    path = Shard.shard_path(root, 0)

    File.mkdir_p!(root)
    File.write!(path, [Shard.encode_record!(good), <<0, 0, 1>>], [:binary])

    assert {:ok, %{mutations: [replayed], stats: stats}} = IndexWal.replay(root)
    assert replayed.id == good.id
    assert stats.mutations == 1
    assert stats.partialRecords == 1
  end

  test "replay stops before buffering a record above configured byte budget", %{root: root} do
    path = Shard.shard_path(root, 0)

    File.mkdir_p!(root)
    File.write!(path, [<<1_000::32>>, "partial-payload"], [:binary])

    assert {:ok, %{mutations: [], stats: stats}} = IndexWal.replay(root, max_record_bytes: 16)

    assert stats.maxRecordBytes == 16
    assert stats.oversizedRecords == 1
    assert stats.truncated == true
    assert stats.completeRecordBytes == 0
    assert stats.tailBytes == stats.bytes
    assert [%{oversizedRecords: 1, maxRecordBytes: 16}] = stats.shards
  end

  test "checkpoints let replay skip compacted WAL prefixes", %{root: root} do
    name = Module.concat(__MODULE__, "CheckpointWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 1})

    assert {:ok, %{mutations: 2}} =
             IndexWal.append(name, [
               mutation(:segment_added, generation: 1, filename: "1000.fmp4"),
               mutation(:hour_summary_upsert, generation: 1, summary: %{count: 1, bytes: 10})
             ])

    assert {:ok, %{mutations: full_replay, stats: full_stats}} = IndexWal.replay(root)
    assert length(full_replay) == 2
    assert full_stats.completeRecordBytes > 0

    assert :ok =
             IndexWal.checkpoint(name, 0, full_stats.completeRecordBytes,
               metadata: %{snapshot: "camera/hour"}
             )

    assert %{0 => %{offset: offset, metadata: %{snapshot: "camera/hour"}}} =
             IndexWal.checkpoints(name)

    assert offset == full_stats.completeRecordBytes
    assert %{walBacklog: %{pendingBytes: 0, checkpointedBytes: ^offset}} = IndexWal.stats(name)

    assert {:ok, %{mutations: [], stats: checkpoint_stats}} =
             IndexWal.replay(root, from_checkpoint: true)

    assert checkpoint_stats.skippedBytes == offset
    assert checkpoint_stats.mutations == 0

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(name, mutation(:segment_added, generation: 2, filename: "2000.fmp4"))

    assert {:ok, %{mutations: [tail], stats: tail_stats}} =
             IndexWal.replay(root, from_checkpoint: true)

    assert tail.filename == "2000.fmp4"
    assert tail_stats.skippedBytes == offset
    assert tail_stats.mutations == 1

    assert {:ok, %{mutations: all_mutations}} = IndexWal.replay(root)

    assert Enum.map(all_mutations, & &1.type) == [
             :segment_added,
             :hour_summary_upsert,
             :segment_added
           ]

    assert [first_segment, _summary, second_segment] = all_mutations
    assert first_segment.filename == "1000.fmp4"
    assert second_segment.filename == "2000.fmp4"
  end

  test "startup overlay replays only unchecked WAL tail by default", %{root: root} do
    name = Module.concat(__MODULE__, "StartupCheckpointWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 1})

    first = mutation(:segment_added, generation: 1, filename: "1000.fmp4")
    second = mutation(:segment_added, generation: 2, filename: "2000.fmp4")
    first_bytes = IO.iodata_length(Shard.encode_record!(first))

    assert {:ok, %{mutations: 2}} = IndexWal.append(name, [first, second])
    assert :ok = IndexWal.checkpoint(name, 0, first_bytes, metadata: %{snapshot: "first"})

    assert :ok = stop_supervised(name)

    replay_name =
      Module.concat(__MODULE__, "StartupCheckpointReplay#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, name: replay_name, root: root, shard_count: 1})

    assert %{replay: %{mutations: 1, skippedBytes: ^first_bytes}, overlay: %{segments: 1}} =
             IndexWal.stats(replay_name)

    assert {:ok, overlay, _stats} = IndexWal.replay_overlay(root, from_checkpoint: true)

    assert Enum.map(
             Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10"),
             & &1.filename
           ) ==
             ["2000.fmp4"]
  end

  test "trim compacted WAL prefix keeps only unchecked tail", %{root: root} do
    name = Module.concat(__MODULE__, "TrimWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 1})

    first = mutation(:segment_added, generation: 1, filename: "1000.fmp4")
    second = mutation(:segment_added, generation: 2, filename: "2000.fmp4")
    first_bytes = IO.iodata_length(Shard.encode_record!(first))

    assert {:ok, %{mutations: 2}} = IndexWal.append(name, [first, second])
    assert :ok = IndexWal.checkpoint(name, 0, first_bytes, metadata: %{snapshot: "first"})

    assert {:ok, %{trimmedBytes: ^first_bytes, tailBytes: tail_bytes}} =
             IndexWal.trim_compacted(name, min_bytes: 1)

    assert tail_bytes > 0
    assert %{walBacklog: %{fileBytes: ^tail_bytes}} = IndexWal.stats(name)
    assert %{0 => %{offset: 0, metadata: trim_metadata}} = IndexWal.checkpoints(name)
    assert trim_metadata.source == :index_wal_trim
    assert trim_metadata.previous_offset == first_bytes

    assert {:ok, %{mutations: [tail], stats: stats}} =
             IndexWal.replay(root, from_checkpoint: true)

    assert tail.filename == "2000.fmp4"
    assert stats.skippedBytes == 0

    third = mutation(:segment_added, generation: 3, filename: "3000.fmp4")
    assert {:ok, %{mutations: 1}} = IndexWal.append(name, third)

    assert {:ok, %{mutations: [tail, appended]}} = IndexWal.replay(root, from_checkpoint: true)
    assert tail.filename == "2000.fmp4"
    assert appended.filename == "3000.fmp4"
  end

  test "trim below min_bytes preserves WAL backlog stats", %{root: root} do
    name = Module.concat(__MODULE__, "TrimSkippedWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 1, maintain_overlay: false})

    first = mutation(:segment_added, generation: 1, filename: "1000.fmp4")
    second = mutation(:segment_added, generation: 2, filename: "2000.fmp4")
    first_bytes = IO.iodata_length(Shard.encode_record!(first))

    assert {:ok, %{mutations: 2, bytes: total_bytes}} = IndexWal.append(name, [first, second])
    assert :ok = IndexWal.checkpoint(name, 0, first_bytes, metadata: %{snapshot: "first"})

    assert {:ok,
            %{
              trimmedBytes: 0,
              tailBytes: ^total_bytes,
              trimmedShards: 0,
              results: [
                %{
                  fileBytes: ^total_bytes,
                  trimmedBytes: 0,
                  tailBytes: ^total_bytes,
                  checkpointReset: false
                }
              ]
            }} = IndexWal.trim_compacted(name, min_bytes: first_bytes + 1)

    pending_bytes = total_bytes - first_bytes

    assert %{
             walBacklog: %{
               fileBytes: ^total_bytes,
               checkpointedBytes: ^first_bytes,
               pendingBytes: ^pending_bytes
             }
           } = IndexWal.stats(name, include_shards: false)

    assert %{0 => %{offset: ^first_bytes, metadata: %{snapshot: "first"}}} =
             IndexWal.checkpoints(name)
  end

  test "trim compacted WAL resets stale checkpoint when shard file is missing", %{root: root} do
    name = Module.concat(__MODULE__, "TrimMissingWal#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: name, root: root, shard_count: 1})

    assert :ok = IndexWal.checkpoint(name, 0, 100, metadata: %{snapshot: "missing"})

    assert {:ok, %{trimmedBytes: 0, tailBytes: 0, trimmedShards: 1}} =
             IndexWal.trim_compacted(name)

    assert %{0 => %{offset: 0, metadata: trim_metadata}} = IndexWal.checkpoints(name)
    assert trim_metadata.source == :index_wal_trim
    assert trim_metadata.previous_offset == 100
  end

  test "overlay makes hour tombstones stronger than old segment snapshots" do
    segment = mutation(:segment_added, generation: 1)
    tombstone = mutation(:hour_deleted, generation: 1)

    overlay =
      Overlay.new()
      |> Overlay.apply(segment)
      |> Overlay.apply(tombstone)
      |> Overlay.apply(tombstone)

    assert Overlay.hour_deleted?(overlay, "vol-a", "cam-1", "2026/06/03/10")
    assert Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10") == []
    assert overlay.stats.applied == 2
    assert overlay.stats.skipped_duplicates == 1
  end

  test "overlay skips duplicate segment adds without duplicating visible state" do
    segment =
      mutation(:segment_added,
        generation: 1,
        filename: "1000.fmp4",
        segment: %{filename: "1000.fmp4", size: 7}
      )

    overlay =
      Overlay.new()
      |> Overlay.apply(segment)
      |> Overlay.apply(segment)

    assert [visible] = Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10")
    assert visible.filename == "1000.fmp4"
    assert get_in(visible.segment, [:size]) == 7

    assert [{"2026/06/03/10", summary}] =
             Overlay.segment_hour_summaries_for_camera(overlay, "vol-a", "cam-1",
               segment_duration: 4
             )

    assert summary.count == 1
    assert summary.bytes == 7
    assert overlay.stats.applied == 1
    assert overlay.stats.skipped_duplicates == 1
  end

  test "overlay requires newer generation for segment add after hour tombstone" do
    tombstone = mutation(:hour_deleted, generation: 2)
    stale_add = mutation(:segment_added, generation: 2, filename: "stale.fmp4")
    fresh_add = mutation(:segment_added, generation: 3, filename: "fresh.fmp4")

    overlay =
      Overlay.new()
      |> Overlay.apply(tombstone)
      |> Overlay.apply(stale_add)

    assert Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10") == []

    overlay = Overlay.apply(overlay, fresh_add)

    assert [visible] = Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10")
    assert visible.filename == "fresh.fmp4"
    assert visible.generation == 3
  end

  test "out-of-order segment tombstones hide same-generation adds but allow newer generation" do
    delete = mutation(:segment_deleted, generation: 2)
    old_add = mutation(:segment_added, generation: 2)
    new_add = mutation(:segment_added, generation: 3)

    overlay =
      Overlay.new()
      |> Overlay.apply(delete)
      |> Overlay.apply(old_add)

    assert Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10") == []

    overlay = Overlay.apply(overlay, new_add)

    assert [visible] = Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10")
    assert visible.generation == 3
  end

  test "overlay keeps archive preview and timelapse segment namespaces separate" do
    archive_add = mutation(:segment_added, generation: 1, filename: "1000.fmp4")
    preview_add = mutation(:preview_added, generation: 1, filename: "1000.fmp4")
    preview_delete = mutation(:preview_deleted, generation: 2, filename: "1000.fmp4")
    timelapse_add = mutation(:timelapse_segment_added, generation: 1, filename: "1000.fmp4")
    archive_delete = mutation(:segment_deleted, generation: 2, filename: "1000.fmp4")

    overlay =
      Overlay.new()
      |> Overlay.apply(archive_add)
      |> Overlay.apply(preview_add)
      |> Overlay.apply(preview_delete)
      |> Overlay.apply(timelapse_add)

    assert [visible_archive] =
             Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10")

    assert visible_archive.type == :segment_added

    assert [] =
             Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10",
               namespace: :preview
             )

    assert [visible_timelapse] =
             Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10",
               namespace: :timelapse
             )

    assert visible_timelapse.type == :timelapse_segment_added

    overlay = Overlay.apply(overlay, archive_delete)

    assert [] = Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10")

    assert [visible_timelapse] =
             Overlay.visible_segments(overlay, "vol-a", "cam-1", "2026/06/03/10",
               namespace: :timelapse
             )

    assert visible_timelapse.type == :timelapse_segment_added
  end

  test "ingest mirrors segment and hour summary mutations into WAL", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})

    dvr_root = Path.join(root, "dvr")
    config = %Config{dvr_root: dvr_root, segment_duration: 4}
    camera = %Camera{name: "cam-wal-ingest", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)

    {:ok, target} =
      FileContract.archive_segment_target(config, camera, unix_ms,
        volume: volume,
        tmp_suffix: "wal"
      )

    assert {:ok, ^target} =
             FileContract.write_archive_segment(target, "segment",
               segment_metadata: %{duration: 4.0, size: 7}
             )

    assert %{overlay: %{segments: 1, hourSummaries: 1}} = IndexWal.stats()
    assert {:ok, overlay, %{mutations: 2}} = IndexWal.replay_overlay(root)

    assert [segment] =
             Overlay.visible_segments(overlay, "archive-a", "cam-wal-ingest", "2026/06/03/10")

    assert segment.type == :segment_added
    assert segment.filename == "#{unix_ms}.fmp4"
    assert get_in(segment.segment, [:size]) == 7

    assert %{count: 1} =
             Overlay.hour_summary(overlay, "archive-a", "cam-wal-ingest", "2026/06/03/10")
  end

  test "retention index mutations mirror tombstones into WAL", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})
    assert :ok = IndexMutationQueue.flush()
    before_stats = IndexMutationQueue.stats()

    volume = %Volume{id: "archive-r", root: Path.join(root, "volume-r")}

    hour_path =
      Path.join([volume.root, "segments", "cam-wal-retention", "2026", "06", "03", "10"])

    File.mkdir_p!(hour_path)

    change = %{
      volume: volume,
      deletes_by_camera: %{"cam-wal-retention" => MapSet.new(["2026/06/03/09"])},
      upserts: [
        %{
          camera: "cam-wal-retention",
          hour_key: "2026/06/03/10",
          hour_path: hour_path,
          hour_index: %{generation: 10, summary: %{count: 0, bytes: 0}},
          deleted_filenames: ["1000.fmp4"]
        }
      ]
    }

    assert :ok = IndexMutationQueue.enqueue([change])
    assert :ok = IndexMutationQueue.flush()
    after_stats = IndexMutationQueue.stats()

    assert after_stats.walMirrorMutations - before_stats.walMirrorMutations == 3
    assert after_stats.walMirrorHourDeletes - before_stats.walMirrorHourDeletes == 1
    assert after_stats.walMirrorSegmentDeletes - before_stats.walMirrorSegmentDeletes == 1
    assert after_stats.walMirrorHourSummaries - before_stats.walMirrorHourSummaries == 1
    assert is_integer(after_stats.lastFlushMs)
    assert is_integer(after_stats.maxFlushMs)
    assert is_integer(after_stats.flushMsTotal)
    assert after_stats.maxFlushMs >= after_stats.lastFlushMs
    assert after_stats.flushMsTotal >= after_stats.lastFlushMs

    assert {:ok, overlay, %{mutations: mutation_count}} = IndexWal.replay_overlay(root)
    assert mutation_count == 3

    assert Overlay.hour_deleted?(overlay, "archive-r", "cam-wal-retention", "2026/06/03/09")

    assert Overlay.visible_segments(overlay, "archive-r", "cam-wal-retention", "2026/06/03/10") ==
             []

    assert %{count: 0, bytes: 0} =
             Overlay.hour_summary(overlay, "archive-r", "cam-wal-retention", "2026/06/03/10")
  end

  test "retention enqueue mirrors tombstones into WAL before index flush", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})
    assert :ok = IndexMutationQueue.flush()

    volume = %Volume{id: "archive-r-enqueue", root: Path.join(root, "volume-r-enqueue")}

    change = %{
      volume: volume,
      deletes_by_camera: %{"cam-wal-retention-enqueue" => MapSet.new(["2026/06/03/09"])},
      upserts: []
    }

    assert :ok = IndexMutationQueue.enqueue([change])
    assert %{} = IndexMutationQueue.stats()

    assert {:ok, overlay, %{mutations: mutation_count}} = IndexWal.replay_overlay(root)
    assert mutation_count == 1

    assert Overlay.hour_deleted?(
             overlay,
             "archive-r-enqueue",
             "cam-wal-retention-enqueue",
             "2026/06/03/09"
           )

    assert :ok = IndexMutationQueue.flush()
  end

  test "retention index queue bypasses snapshot writes in WAL compaction mode", %{root: root} do
    wal_name = Module.concat(__MODULE__, "RetentionWal#{System.unique_integer([:positive])}")
    queue_name = Module.concat(__MODULE__, "RetentionQueue#{System.unique_integer([:positive])}")
    start_supervised!({IndexWal, name: wal_name, root: root, shard_count: 1})

    {:ok, queue_pid} =
      IndexMutationQueue.start_link(
        name: queue_name,
        shard_count: 1,
        start_auxiliary_shards: false,
        index_wal_name: wal_name,
        wal_compaction_bypass: true
      )

    on_exit(fn -> stop_if_alive(queue_pid) end)

    volume = %Volume{id: "archive-retention-bypass", root: Path.join(root, "volume-bypass")}
    camera_name = "cam-retention-bypass"
    hour_key = "2026/06/03/10"
    hour_path = Path.join([volume.root, "segments", camera_name, "2026", "06", "03", "10"])
    File.mkdir_p!(hour_path)

    mutation = %{
      volume: volume,
      camera: camera_name,
      delete_hours: MapSet.new(["2026/06/03/09"]),
      upserts: [
        %{
          camera: camera_name,
          hour_key: hour_key,
          hour_path: hour_path,
          hour_index: %{generation: 10, summary: %{count: 0, bytes: 0}},
          deleted_filenames: ["1000.fmp4"]
        }
      ],
      wal_generation: 10
    }

    GenServer.cast(queue_pid, {:enqueue, [mutation]})
    stats = GenServer.call(queue_pid, :stats)

    assert stats.pending == 0
    assert stats.walCompactionBypass == true
    assert stats.walCompactionBypassSource == "option"
    assert stats.walAppendMode == :required
    assert stats.walAppendFailures == 0
    assert stats.bypassedMutations == 1
    assert stats.walMirrorMutations == 3
    assert stats.walMirrorHourDeletes == 1
    assert stats.walMirrorSegmentDeletes == 1
    assert stats.walMirrorHourSummaries == 1

    assert CameraIndex.load(volume, camera_name, validate_loaded_placements: false) == :error
    assert VolumeIndex.load(volume) == :error
    assert HourIndex.load(hour_path, validate_loaded_segments: false) == :error

    assert {:ok, overlay, %{mutations: 3}} = IndexWal.replay_overlay(root)
    assert Overlay.hour_deleted?(overlay, volume.id, camera_name, "2026/06/03/09")
    assert Overlay.visible_segments(overlay, volume.id, camera_name, hour_key) == []

    assert Overlay.hour_summary(overlay, volume.id, camera_name, hour_key) == %{
             count: 0,
             bytes: 0
           }
  end

  test "retention index queue auto bypass requires ready WAL overlay", %{root: root} do
    with_wal_first_app_flags(fn ->
      refute IndexWal.overlay_ready?()

      bootstrap_default_queue =
        Module.concat(
          __MODULE__,
          "RetentionBootstrapDefaultQueue#{System.unique_integer([:positive])}"
        )

      {:ok, bootstrap_default_pid} =
        IndexMutationQueue.start_link(
          name: bootstrap_default_queue,
          shard_count: 1,
          start_auxiliary_shards: false
        )

      on_exit(fn -> stop_if_alive(bootstrap_default_pid) end)

      assert %{
               walCompactionBypass: false,
               walCompactionBypassSource: "default",
               walAppendMode: :disabled
             } = GenServer.call(bootstrap_default_pid, :stats)

      not_ready_queue =
        Module.concat(
          __MODULE__,
          "RetentionAutoNotReadyQueue#{System.unique_integer([:positive])}"
        )

      {:ok, not_ready_pid} =
        IndexMutationQueue.start_link(
          name: not_ready_queue,
          shard_count: 1,
          start_auxiliary_shards: false,
          wal_compaction_bypass: :auto
        )

      on_exit(fn -> stop_if_alive(not_ready_pid) end)

      assert %{
               walCompactionBypass: false,
               walCompactionBypassSource: "option:auto_disabled",
               walAppendMode: :disabled
             } = GenServer.call(not_ready_pid, :stats)

      forced_queue =
        Module.concat(
          __MODULE__,
          "RetentionAutoForcedMirrorQueue#{System.unique_integer([:positive])}"
        )

      {:ok, forced_pid} =
        IndexMutationQueue.start_link(
          name: forced_queue,
          shard_count: 1,
          start_auxiliary_shards: false,
          wal_compaction_bypass: :auto,
          index_wal_append: :best_effort
        )

      on_exit(fn -> stop_if_alive(forced_pid) end)

      assert %{
               walCompactionBypass: false,
               walCompactionBypassSource: "option:auto_disabled",
               walAppendMode: :best_effort
             } = GenServer.call(forced_pid, :stats)

      start_supervised!({IndexWal, root: Path.join(root, "wal-auto-retention"), shard_count: 1})
      assert IndexWal.overlay_ready?()

      ready_queue =
        Module.concat(__MODULE__, "RetentionAutoReadyQueue#{System.unique_integer([:positive])}")

      {:ok, ready_pid} =
        IndexMutationQueue.start_link(
          name: ready_queue,
          shard_count: 1,
          start_auxiliary_shards: false,
          wal_compaction_bypass: :auto
        )

      on_exit(fn -> stop_if_alive(ready_pid) end)

      assert %{
               walCompactionBypass: true,
               walCompactionBypassSource: "option:auto",
               walAppendMode: :required
             } = GenServer.call(ready_pid, :stats)
    end)
  end

  test "retention index queue falls back to snapshots when required WAL is unavailable", %{
    root: root
  } do
    missing_wal_name =
      Module.concat(__MODULE__, "MissingRetentionWal#{System.unique_integer([:positive])}")

    queue_name =
      Module.concat(__MODULE__, "RetentionFallbackQueue#{System.unique_integer([:positive])}")

    {:ok, queue_pid} =
      IndexMutationQueue.start_link(
        name: queue_name,
        shard_count: 1,
        start_auxiliary_shards: false,
        index_wal_name: missing_wal_name,
        wal_compaction_bypass: true
      )

    on_exit(fn -> stop_if_alive(queue_pid) end)

    volume = %Volume{id: "archive-retention-fallback", root: Path.join(root, "volume-fallback")}
    camera_name = "cam-retention-fallback"

    mutation = %{
      volume: volume,
      camera: camera_name,
      delete_hours: MapSet.new(["2026/06/03/09"]),
      upserts: [],
      wal_generation: 10
    }

    GenServer.cast(queue_pid, {:enqueue, [mutation]})
    stats = GenServer.call(queue_pid, :stats)

    assert stats.pending == 1
    assert stats.walCompactionBypass == true
    assert stats.walAppendMode == :required
    assert stats.walAppendFailures == 1
    assert stats.bypassedMutations == 0
    assert stats.walMirrorMutations == 0

    assert :ok = GenServer.call(queue_pid, :flush, 60_000)
    stats = GenServer.call(queue_pid, :stats)

    assert stats.pending == 0
    assert stats.appliedMutations == 1
    assert stats.deletedHours == 1

    assert {:ok, camera_index} =
             CameraIndex.load(volume, camera_name, validate_loaded_placements: false)

    assert "2026/06/03/09" in Map.get(camera_index, :deleted_hours, [])
  end

  test "retention index queue keeps snapshot path when WAL append is disabled", %{root: root} do
    queue_name =
      Module.concat(__MODULE__, "RetentionDisabledWalQueue#{System.unique_integer([:positive])}")

    {:ok, queue_pid} =
      IndexMutationQueue.start_link(
        name: queue_name,
        shard_count: 1,
        start_auxiliary_shards: false,
        wal_compaction_bypass: true,
        index_wal_append: :disabled
      )

    on_exit(fn -> stop_if_alive(queue_pid) end)

    volume = %Volume{id: "archive-retention-disabled", root: Path.join(root, "volume-disabled")}
    camera_name = "cam-retention-disabled"

    mutation = %{
      volume: volume,
      camera: camera_name,
      delete_hours: MapSet.new(["2026/06/03/09"]),
      upserts: [],
      wal_generation: 10
    }

    GenServer.cast(queue_pid, {:enqueue, [mutation]})
    stats = GenServer.call(queue_pid, :stats)

    assert stats.pending == 1
    assert stats.walCompactionBypass == true
    assert stats.walAppendMode == :disabled
    assert stats.walAppendFailures == 0
    assert stats.bypassedMutations == 0
    assert stats.walMirrorMutations == 0

    assert :ok = GenServer.call(queue_pid, :flush, 60_000)

    assert {:ok, camera_index} =
             CameraIndex.load(volume, camera_name, validate_loaded_placements: false)

    assert "2026/06/03/09" in Map.get(camera_index, :deleted_hours, [])
  end

  test "camera ranges can opt into WAL hour tombstones", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})

    volume = %Volume{id: "archive-view", root: Path.join(root, "volume-view")}
    config = config_with_volume(root, volume)
    hour_key = "2026/06/03/10"
    from_unix = DateTime.to_unix(~U[2026-06-03 10:00:00Z])

    assert {:ok, _index} =
             CameraIndex.save(volume, "cam-view", %{
               hours: %{
                 hour_key => [
                   %{
                     hour_key: hour_key,
                     hour_path: Path.join(["segments", "cam-view", hour_key]),
                     segment_count: 1,
                     bytes: 7,
                     from_unix_ms: from_unix * 1_000,
                     to_unix_ms: from_unix * 1_000,
                     latest_segment_unix_ms: from_unix * 1_000,
                     ranges: [%{from: from_unix, duration: 4}],
                     summary: %{
                       count: 1,
                       bytes: 7,
                       from_unix_ms: from_unix * 1_000,
                       to_unix_ms: from_unix * 1_000,
                       ranges: [%{from: from_unix, duration: 4}]
                     }
                   }
                 ]
               }
             })

    assert [%{from: ^from_unix, duration: 4}] =
             CameraIndex.ranges(config, "cam-view",
               use_volume_index: false,
               validate_loaded_placements: false
             )

    assert {:ok, _} =
             IndexWal.append([
               %{
                 type: :hour_deleted,
                 volume_id: volume.id,
                 camera_name: "cam-view",
                 hour_key: hour_key,
                 generation: 1
               }
             ])

    assert [] =
             CameraIndex.ranges(config, "cam-view",
               use_volume_index: false,
               validate_loaded_placements: false,
               index_wal_overlay: true
             )
  end

  test "camera ranges restore WAL hour tombstones after WAL process restart", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})

    volume = %Volume{
      id: "archive-view-delete-restart",
      root: Path.join(root, "volume-view-delete-restart")
    }

    config = config_with_volume(root, volume)
    camera_name = "cam-view-delete-restart"
    hour_key = "2026/06/03/10"
    from_unix = DateTime.to_unix(~U[2026-06-03 10:00:00Z])

    assert {:ok, _index} =
             CameraIndex.save(volume, camera_name, %{
               hours: %{
                 hour_key => [
                   %{
                     hour_key: hour_key,
                     hour_path: Path.join(["segments", camera_name, hour_key]),
                     segment_count: 1,
                     bytes: 7,
                     from_unix_ms: from_unix * 1_000,
                     to_unix_ms: from_unix * 1_000,
                     latest_segment_unix_ms: from_unix * 1_000,
                     ranges: [%{from: from_unix, duration: 4}],
                     summary: %{
                       count: 1,
                       bytes: 7,
                       from_unix_ms: from_unix * 1_000,
                       to_unix_ms: from_unix * 1_000,
                       ranges: [%{from: from_unix, duration: 4}]
                     }
                   }
                 ]
               }
             })

    assert {:ok, _} =
             IndexWal.append([
               %{
                 type: :hour_deleted,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 generation: 1
               }
             ])

    assert [] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false,
               index_wal_overlay: true
             )

    assert [%{from: ^from_unix, duration: 4}] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false
             )

    assert :ok = stop_supervised(IndexWal)
    start_supervised!({IndexWal, root: root, shard_count: 4})

    assert [] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false,
               index_wal_overlay: true
             )

    assert [%{from: ^from_unix, duration: 4}] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false
             )
  end

  test "logical camera load applies WAL tombstones without changing snapshot load", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})

    volume = %Volume{id: "archive-logical-load", root: Path.join(root, "volume-logical-load")}
    hour_key = "2026/06/03/10"
    from_unix = DateTime.to_unix(~U[2026-06-03 10:00:00Z])

    assert {:ok, _index} =
             CameraIndex.save(volume, "cam-logical-load", %{
               hours: %{
                 hour_key => [
                   %{
                     hour_key: hour_key,
                     hour_path: Path.join(["segments", "cam-logical-load", hour_key]),
                     segment_count: 1,
                     bytes: 7,
                     from_unix_ms: from_unix * 1_000,
                     to_unix_ms: from_unix * 1_000,
                     ranges: [%{from: from_unix, duration: 4}]
                   }
                 ]
               }
             })

    assert {:ok, %{hours: %{^hour_key => [_placement]}}} =
             CameraIndex.load(volume, "cam-logical-load", validate_loaded_placements: false)

    assert {:ok, _} =
             IndexWal.append([
               %{
                 type: :hour_deleted,
                 volume_id: volume.id,
                 camera_name: "cam-logical-load",
                 hour_key: hour_key,
                 generation: 1
               }
             ])

    assert {:ok, %{hours: %{^hour_key => [_placement]}}} =
             CameraIndex.load(volume, "cam-logical-load", validate_loaded_placements: false)

    assert {:ok, %{hours: hours}} =
             CameraIndex.load_logical(volume, "cam-logical-load",
               validate_loaded_placements: false
             )

    assert hours == %{}
  end

  test "camera ranges can opt into WAL-only hour summaries", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})

    volume = %Volume{id: "archive-view-new", root: Path.join(root, "volume-view-new")}
    config = config_with_volume(root, volume)
    hour_key = "2026/06/03/10"
    from_unix = DateTime.to_unix(~U[2026-06-03 10:00:00Z])
    hour_path = Path.join([volume.root, "segments", "cam-view-new", hour_key])

    assert [] =
             CameraIndex.ranges(config, "cam-view-new",
               use_volume_index: false,
               validate_loaded_placements: false
             )

    assert {:ok, _} =
             IndexWal.append([
               %{
                 type: :hour_summary_upsert,
                 volume_id: volume.id,
                 camera_name: "cam-view-new",
                 hour_key: hour_key,
                 generation: 1,
                 summary: %{
                   count: 1,
                   bytes: 7,
                   from_unix_ms: from_unix * 1_000,
                   to_unix_ms: from_unix * 1_000,
                   ranges: [%{from: from_unix, duration: 4}]
                 },
                 metadata: %{hour_path: hour_path}
               }
             ])

    assert [%{from: ^from_unix, duration: 4}] =
             CameraIndex.ranges(config, "cam-view-new",
               use_volume_index: false,
               validate_loaded_placements: false,
               index_wal_overlay: true
             )
  end

  test "camera ranges restore WAL-only hour summaries after WAL process restart", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})

    volume = %Volume{id: "archive-view-restart", root: Path.join(root, "volume-view-restart")}
    config = config_with_volume(root, volume)
    camera_name = "cam-view-restart"
    hour_key = "2026/06/03/10"
    from_unix = DateTime.to_unix(~U[2026-06-03 10:00:00Z])
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert {:ok, _} =
             IndexWal.append([
               %{
                 type: :hour_summary_upsert,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 generation: 1,
                 summary: %{
                   count: 1,
                   bytes: 7,
                   from_unix_ms: from_unix * 1_000,
                   to_unix_ms: from_unix * 1_000,
                   ranges: [%{from: from_unix, duration: 4}]
                 },
                 metadata: %{hour_path: hour_path}
               }
             ])

    assert :ok = stop_supervised(IndexWal)
    start_supervised!({IndexWal, root: root, shard_count: 4})

    assert [%{from: ^from_unix, duration: 4}] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false,
               index_wal_overlay: true
             )
  end

  test "logical volume load exposes WAL-only camera summaries", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})

    volume = %Volume{id: "archive-volume-view", root: Path.join(root, "volume-volume-view")}
    camera_name = "cam-volume-view"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert :error = VolumeIndex.load(volume)

    assert {:ok, _} =
             IndexWal.append([
               %{
                 type: :hour_summary_upsert,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 generation: 3,
                 summary: %{
                   count: 2,
                   bytes: 17,
                   from_unix_ms: unix_ms,
                   to_unix_ms: unix_ms + 4_000
                 },
                 metadata: %{hour_path: hour_path, volume_root: volume.root}
               }
             ])

    assert {:ok, %{cameras: %{^camera_name => summary}, index_wal_overlay: true}} =
             VolumeIndex.load_logical(volume)

    assert summary.camera == camera_name
    assert summary.hour_count == 1
    assert summary.segment_count == 2
    assert summary.bytes == 17
    assert summary.latest_segment_unix_ms == unix_ms + 4_000

    assert :error = VolumeIndex.load(volume)
  end

  test "volume-index prefilter can opt into WAL logical view", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})

    volume = %Volume{id: "archive-volume-filter", root: Path.join(root, "volume-volume-filter")}
    config = config_with_volume(root, volume)
    camera_name = "cam-volume-filter"
    hour_key = "2026/06/03/10"
    from_unix = DateTime.to_unix(~U[2026-06-03 10:00:00Z])
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert [] =
             CameraIndex.ranges(config, camera_name, validate_loaded_placements: false)

    assert {:ok, _} =
             IndexWal.append([
               %{
                 type: :hour_summary_upsert,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 generation: 1,
                 summary: %{
                   count: 1,
                   bytes: 7,
                   from_unix_ms: from_unix * 1_000,
                   to_unix_ms: from_unix * 1_000,
                   ranges: [%{from: from_unix, duration: 4}]
                 },
                 metadata: %{hour_path: hour_path, volume_root: volume.root}
               }
             ])

    assert [%{from: ^from_unix, duration: 4}] =
             CameraIndex.ranges(config, camera_name,
               validate_loaded_placements: false,
               index_wal_overlay: true
             )
  end

  test "entries in range can opt into WAL segment tombstones", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})

    volume = %Volume{id: "archive-hour-view", root: Path.join(root, "volume-hour-view")}
    config = config_with_volume(root, volume)
    hour_key = "2026/06/03/10"
    camera_name = "cam-hour-view"
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
    first_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"

    assert {:ok, hour_index} =
             HourIndex.upsert_segments(
               camera_name,
               hour_key,
               hour_path,
               [
                 %{filename: first_filename, duration: 4.0, size: 7},
                 %{filename: second_filename, duration: 4.0, size: 9}
               ],
               segment_duration: 4
             )

    assert {:ok, _indexes} =
             CameraIndex.upsert_hours(
               volume,
               [
                 %{
                   camera: camera_name,
                   hour_key: hour_key,
                   hour_path: hour_path,
                   hour_index: hour_index
                 }
               ],
               segment_duration: 4
             )

    assert [first_entry, second_entry] =
             CameraIndex.entries_in_range(
               config,
               camera_name,
               div(first_ms, 1_000),
               div(second_ms, 1_000) + 4,
               use_volume_index: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false,
               segment_duration: 4
             )

    assert Path.basename(first_entry.relative) == first_filename
    assert Path.basename(second_entry.relative) == second_filename

    assert {:ok, _} =
             IndexWal.append([
               %{
                 type: :segment_deleted,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 filename: first_filename,
                 generation: 1
               }
             ])

    assert [remaining] =
             CameraIndex.entries_in_range(
               config,
               camera_name,
               div(first_ms, 1_000),
               div(second_ms, 1_000) + 4,
               use_volume_index: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false,
               segment_duration: 4,
               index_wal_overlay: true
             )

    assert Path.basename(remaining.relative) == second_filename
  end

  test "entries in range restore WAL segment tombstones after WAL process restart", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 4})

    volume = %Volume{
      id: "archive-hour-view-restart",
      root: Path.join(root, "volume-hour-view-restart")
    }

    config = config_with_volume(root, volume)
    hour_key = "2026/06/03/10"
    camera_name = "cam-hour-view-restart"
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
    first_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"

    assert {:ok, hour_index} =
             HourIndex.upsert_segments(
               camera_name,
               hour_key,
               hour_path,
               [
                 %{filename: first_filename, duration: 4.0, size: 7},
                 %{filename: second_filename, duration: 4.0, size: 9}
               ],
               segment_duration: 4
             )

    assert {:ok, _indexes} =
             CameraIndex.upsert_hours(
               volume,
               [
                 %{
                   camera: camera_name,
                   hour_key: hour_key,
                   hour_path: hour_path,
                   hour_index: hour_index
                 }
               ],
               segment_duration: 4
             )

    assert {:ok, _} =
             IndexWal.append([
               %{
                 type: :segment_deleted,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 filename: first_filename,
                 generation: 1
               }
             ])

    assert [remaining] =
             CameraIndex.entries_in_range(
               config,
               camera_name,
               div(first_ms, 1_000),
               div(second_ms, 1_000) + 4,
               use_volume_index: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false,
               segment_duration: 4,
               index_wal_overlay: true
             )

    assert Path.basename(remaining.relative) == second_filename

    assert :ok = stop_supervised(IndexWal)
    start_supervised!({IndexWal, root: root, shard_count: 4})

    assert [remaining_after_restart] =
             CameraIndex.entries_in_range(
               config,
               camera_name,
               div(first_ms, 1_000),
               div(second_ms, 1_000) + 4,
               use_volume_index: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false,
               segment_duration: 4,
               index_wal_overlay: true
             )

    assert Path.basename(remaining_after_restart.relative) == second_filename

    assert [first_entry, second_entry] =
             CameraIndex.entries_in_range(
               config,
               camera_name,
               div(first_ms, 1_000),
               div(second_ms, 1_000) + 4,
               use_volume_index: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false,
               segment_duration: 4
             )

    assert Path.basename(first_entry.relative) == first_filename
    assert Path.basename(second_entry.relative) == second_filename
  end

  test "WAL-only ingest registers archive segments without hot-path hour index writes", %{
    root: root
  } do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-wal-only", root: Path.join(root, "volume-wal-only")}
    config = config_with_volume(root, volume)
    camera = %Camera{name: "cam-wal-only", source: "rtsp://example.invalid"}
    camera_name = camera.name
    first_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_unix = div(first_ms, 1_000)
    writer_id = HourIndex.writer_id_for_volume(volume)

    assert {:ok, first_target} =
             FileContract.archive_segment_target(config, camera, first_ms,
               volume: volume,
               tmp_suffix: "wal-only-first"
             )

    assert {:ok, second_target} =
             FileContract.archive_segment_target(config, camera, second_ms,
               volume: volume,
               tmp_suffix: "wal-only-second"
             )

    assert {:ok, ^first_target} =
             FileContract.write_archive_segment(first_target, "segment-1",
               register_index: false,
               segment_metadata: %{duration: 4.0, duration_exact: true, size: 9}
             )

    assert {:ok, ^second_target} =
             FileContract.write_archive_segment(second_target, "segment-2",
               register_index: false,
               segment_metadata: %{duration: 4.0, duration_exact: true, size: 9}
             )

    assert {:ok, [catalog_update]} =
             FileContract.register_archive_segments(
               [
                 {first_target,
                  [segment_duration: 4, segment_metadata: %{duration: 4.0, size: 9}]},
                 {second_target,
                  [segment_duration: 4, segment_metadata: %{duration: 4.0, size: 9}]}
               ],
               defer_global_catalog: true,
               index_wal_catalog_bypass: true,
               index_wal_ingest_index: :wal_only,
               segment_duration: 4
             )

    refute File.exists?(
             HourIndex.path(first_target.hour_path,
               hour_index_writer_id: writer_id
             )
           )

    assert CameraIndex.load(volume, camera_name) == :error
    assert VolumeIndex.load(volume) == :error

    assert %{summary: %{count: 2, bytes: 18}, generation: generation} =
             catalog_update.hour_index

    assert is_integer(generation)
    refute Map.has_key?(catalog_update.hour_index, :segments)

    assert %{
             appendedMutations: 2,
             overlay: %{segments: 2, hourSummaries: 0}
           } = IndexWal.stats()

    assert {:ok, %{cameras: %{^camera_name => volume_summary}}} =
             VolumeIndex.load_logical(volume,
               index_wal_name: IndexWal,
               segment_duration: 4
             )

    assert volume_summary.hour_count == 1
    assert volume_summary.segment_count == 2
    assert volume_summary.bytes == 18

    logical_camera =
      IndexWal.apply_camera_index(
        volume,
        camera_name,
        %{camera: camera_name, hours: %{}, hour_count: 0, segment_count: 0, bytes: 0},
        index_wal_overlay: true,
        segment_duration: 4
      )

    assert [
             %{
               segment_count: 2,
               bytes: 18,
               ranges: [%{from: ^first_unix, duration: duration}]
             }
           ] = logical_camera.hours[first_target.hour_key]

    assert duration == 8 or duration == 8.0

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.materialized.saved_hour_indexes == 1
    assert result.materialized.upserted_hours == 1
    assert result.materialized.saved_volume_indexes == 1
    assert result.materialized.upserted_cameras == 1

    assert {:ok, hour_index} =
             HourIndex.load(first_target.hour_path,
               hour_index_writer_id: writer_id,
               load_writer_only: true
             )

    assert Enum.map(hour_index.segments, & &1.filename) == [
             "#{first_ms}.fmp4",
             "#{second_ms}.fmp4"
           ]

    assert {:ok, %{cameras: %{^camera_name => compacted_summary}}} = VolumeIndex.load(volume)
    assert compacted_summary.hour_count == 1
    assert compacted_summary.segment_count == 2
  end

  test "compactor materializes archive WAL tail into hour and camera indexes", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-compact", root: Path.join(root, "volume-compact")}
    config = config_with_volume(root, volume)
    camera_name = "cam-compact"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    unix = div(unix_ms, 1_000)
    filename = "#{unix_ms}.fmp4"
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert [] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false
             )

    assert {:ok, %{mutations: 2}} =
             IndexWal.append([
               %{
                 type: :segment_added,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 filename: filename,
                 unix_ms: unix_ms,
                 generation: 1,
                 segment: %{filename: filename, unix_ms: unix_ms, duration: 4.0, size: 7},
                 metadata: %{volume_root: volume.root, hour_path: hour_path}
               },
               %{
                 type: :hour_summary_upsert,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 generation: 1,
                 summary: %{
                   count: 1,
                   bytes: 7,
                   from_unix_ms: unix_ms,
                   to_unix_ms: unix_ms,
                   ranges: [%{from: unix, duration: 4}]
                 },
                 metadata: %{volume_root: volume.root, hour_path: hour_path}
               }
             ])

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.materialized.saved_hour_indexes == 1
    assert result.materialized.upserted_hours == 1
    assert result.materialized.saved_volume_indexes == 1
    assert result.materialized.upserted_cameras == 1
    assert is_integer(result.materialized.phase_micros.archive_hours)
    assert is_integer(result.materialized.phase_micros.volume_indexes)
    refute Map.has_key?(result.materialized, :camera_indexes)

    assert File.exists?(
             HourIndex.path(hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume)
             )
           )

    assert {:ok, %{cameras: %{^camera_name => camera_summary}}} = VolumeIndex.load(volume)
    assert camera_summary.hour_count == 1
    assert camera_summary.segment_count == 1

    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    checkpoints = Map.values(IndexWal.checkpoints(root))
    assert [_checkpoint] = checkpoints
    checkpoint_materialized = checkpoints |> hd() |> get_in([:metadata, :materialized])
    assert is_map(checkpoint_materialized.phase_micros)
    refute Map.has_key?(checkpoint_materialized, :camera_indexes)

    assert [%{from: ^unix, duration: duration}] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false
             )

    assert duration == 4 or duration == 4.0

    assert [entry] =
             CameraIndex.entries_in_range(config, camera_name, unix, unix + 4,
               use_volume_index: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false,
               segment_duration: 4
             )

    assert Path.basename(entry.relative) == filename
  end

  test "compactor skips rewriting snapshot-covered ingest mirror hour indexes", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-compact-snapshot-covered",
      root: Path.join(root, "volume-snapshot-covered")
    }

    config = config_with_volume(root, volume)
    camera_name = "cam-snapshot-covered"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    second_unix_ms = unix_ms + 4_000
    unix = div(unix_ms, 1_000)
    filename = "#{unix_ms}.fmp4"
    second_filename = "#{second_unix_ms}.fmp4"
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
    writer_id = HourIndex.writer_id_for_volume(volume)

    assert {:ok, hour_index} =
             HourIndex.upsert_segments(
               camera_name,
               hour_key,
               hour_path,
               [
                 %{filename: filename, unix_ms: unix_ms, duration: 4.0, size: 7},
                 %{filename: second_filename, unix_ms: second_unix_ms, duration: 4.0, size: 11}
               ],
               segment_duration: 4,
               hour_index_writer_id: writer_id
             )

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :segment_added,
               volume_id: volume.id,
               camera_name: camera_name,
               hour_key: hour_key,
               filename: filename,
               unix_ms: unix_ms,
               generation: hour_index.generation,
               segment: %{filename: filename, unix_ms: unix_ms, duration: 4.0, size: 7},
               metadata: %{source: :ingest, volume_root: volume.root, hour_path: hour_path}
             })

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.materialized.saved_hour_indexes == 0
    assert result.materialized.snapshot_covered_hour_indexes == 1
    assert result.materialized.snapshot_covered_camera_indexes == 0
    assert result.materialized.snapshot_covered_hierarchy_indexes == 0
    assert result.materialized.upserted_hours == 1
    assert result.materialized.saved_volume_indexes == 1
    assert result.materialized.upserted_cameras == 1
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    assert [%{from: ^unix, duration: duration}] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false
             )

    assert duration == 8 or duration == 8.0

    assert [entry] =
             CameraIndex.entries_in_range(config, camera_name, unix, unix + 4,
               use_volume_index: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false,
               segment_duration: 4
             )

    assert Path.basename(entry.relative) == filename
  end

  test "compactor checkpoints snapshot-covered ingest mirror when hierarchy already covers it", %{
    root: root
  } do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-compact-snapshot-hierarchy-covered",
      root: Path.join(root, "volume-snapshot-hierarchy-covered")
    }

    config = config_with_volume(root, volume)
    camera_name = "cam-snapshot-hierarchy-covered"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    unix = div(unix_ms, 1_000)
    filename = "#{unix_ms}.fmp4"
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
    writer_id = HourIndex.writer_id_for_volume(volume)

    assert {:ok, hour_index} =
             HourIndex.upsert_segments(
               camera_name,
               hour_key,
               hour_path,
               [%{filename: filename, unix_ms: unix_ms, duration: 4.0, size: 7}],
               segment_duration: 4,
               hour_index_writer_id: writer_id
             )

    assert {:ok, %{indexes: %{^camera_name => camera_index}}} =
             CameraIndex.upsert_hours_with_stats(
               volume,
               [
                 %{
                   camera: camera_name,
                   hour_key: hour_key,
                   hour_path: hour_path,
                   hour_index: hour_index
                 }
               ],
               segment_duration: 4,
               writer_id: "#{writer_id}-catalog-shard-0",
               hour_index_writer_id: writer_id,
               validate_loaded_placements: false
             )

    assert {:ok, _volume_index} =
             VolumeIndex.upsert_cameras(
               volume,
               %{camera_name => camera_index},
               writer_id: "#{writer_id}-catalog",
               load_writer_only: true,
               validate_loaded_placements: false
             )

    assert {:ok, %{mutations: 2}} =
             IndexWal.append([
               %{
                 type: :segment_added,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 filename: filename,
                 unix_ms: unix_ms,
                 generation: hour_index.generation,
                 segment: %{filename: filename, unix_ms: unix_ms, duration: 4.0, size: 7},
                 metadata: %{source: :ingest, volume_root: volume.root, hour_path: hour_path}
               },
               %{
                 type: :hour_summary_upsert,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 generation: hour_index.generation,
                 summary: hour_index.summary,
                 metadata: %{source: :ingest, volume_root: volume.root, hour_path: hour_path}
               }
             ])

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.materialized.saved_hour_indexes == 0
    assert result.materialized.snapshot_covered_hour_indexes == 1
    assert result.materialized.snapshot_covered_camera_indexes == 1
    assert result.materialized.snapshot_covered_hierarchy_indexes == 1
    assert result.materialized.upserted_hours == 0
    assert result.materialized.saved_volume_indexes == 0
    assert result.materialized.upserted_cameras == 0
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    refute File.exists?(CameraIndex.path(volume, camera_name, writer_id: writer_id))
    refute File.exists?(VolumeIndex.path(volume, writer_id: writer_id))

    assert [%{from: ^unix, duration: duration}] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false
             )

    assert duration == 4 or duration == 4.0

    assert [entry] =
             CameraIndex.entries_in_range(config, camera_name, unix, unix + 4,
               use_volume_index: false,
               validate_loaded_placements: false,
               validate_loaded_segments: false,
               segment_duration: 4
             )

    assert Path.basename(entry.relative) == filename
  end

  test "compactor reuses hierarchy coverage indexes within one archive materialization run", %{
    root: root
  } do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-compact-snapshot-hierarchy-cache",
      root: Path.join(root, "volume-snapshot-hierarchy-cache")
    }

    camera_name = "cam-snapshot-hierarchy-cache"
    writer_id = HourIndex.writer_id_for_volume(volume)

    hours = [
      {"2026/06/03/10", DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)},
      {"2026/06/03/11", DateTime.to_unix(~U[2026-06-03 11:00:00Z], :millisecond)}
    ]

    hour_entries =
      Enum.map(hours, fn {hour_key, unix_ms} ->
        filename = "#{unix_ms}.fmp4"
        hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

        assert {:ok, hour_index} =
                 HourIndex.upsert_segments(
                   camera_name,
                   hour_key,
                   hour_path,
                   [%{filename: filename, unix_ms: unix_ms, duration: 4.0, size: 7}],
                   segment_duration: 4,
                   hour_index_writer_id: writer_id
                 )

        %{
          camera: camera_name,
          hour_key: hour_key,
          hour_path: hour_path,
          hour_index: hour_index,
          filename: filename,
          unix_ms: unix_ms
        }
      end)

    assert {:ok, %{indexes: %{^camera_name => camera_index}}} =
             CameraIndex.upsert_hours_with_stats(
               volume,
               hour_entries,
               segment_duration: 4,
               writer_id: "#{writer_id}-catalog-shard-0",
               hour_index_writer_id: writer_id,
               validate_loaded_placements: false
             )

    assert {:ok, _volume_index} =
             VolumeIndex.upsert_cameras(
               volume,
               %{camera_name => camera_index},
               writer_id: "#{writer_id}-catalog",
               load_writer_only: true,
               validate_loaded_placements: false
             )

    mutations =
      Enum.map(hour_entries, fn entry ->
        %{
          type: :segment_added,
          volume_id: volume.id,
          camera_name: camera_name,
          hour_key: entry.hour_key,
          filename: entry.filename,
          unix_ms: entry.unix_ms,
          generation: entry.hour_index.generation,
          segment: %{filename: entry.filename, unix_ms: entry.unix_ms, duration: 4.0, size: 7},
          metadata: %{source: :ingest, volume_root: volume.root, hour_path: entry.hour_path}
        }
      end)

    assert {:ok, %{mutations: 2}} = IndexWal.append(mutations)

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.materialized.saved_hour_indexes == 0
    assert result.materialized.snapshot_covered_hour_indexes == 2
    assert result.materialized.snapshot_covered_camera_indexes == 2
    assert result.materialized.snapshot_covered_hierarchy_indexes == 2
    assert result.materialized.upserted_hours == 0
    assert result.materialized.saved_volume_indexes == 0
    assert result.materialized.upserted_cameras == 0
    assert result.materialized.hierarchy_camera_index_loads == 1
    assert result.materialized.hierarchy_camera_index_cache_hits == 1
    assert result.materialized.hierarchy_volume_index_loads == 1
    assert result.materialized.hierarchy_volume_index_cache_hits == 1
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)
  end

  test "compactor skips covered camera rewrite while syncing missing volume index", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-compact-snapshot-camera-covered",
      root: Path.join(root, "volume-snapshot-camera-covered")
    }

    camera_name = "cam-snapshot-camera-covered"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    filename = "#{unix_ms}.fmp4"
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
    writer_id = HourIndex.writer_id_for_volume(volume)

    assert {:ok, hour_index} =
             HourIndex.upsert_segments(
               camera_name,
               hour_key,
               hour_path,
               [%{filename: filename, unix_ms: unix_ms, duration: 4.0, size: 7}],
               segment_duration: 4,
               hour_index_writer_id: writer_id
             )

    assert {:ok, %{indexes: %{^camera_name => _camera_index}}} =
             CameraIndex.upsert_hours_with_stats(
               volume,
               [
                 %{
                   camera: camera_name,
                   hour_key: hour_key,
                   hour_path: hour_path,
                   hour_index: hour_index
                 }
               ],
               segment_duration: 4,
               writer_id: "#{writer_id}-catalog-shard-0",
               hour_index_writer_id: writer_id,
               validate_loaded_placements: false
             )

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :segment_added,
               volume_id: volume.id,
               camera_name: camera_name,
               hour_key: hour_key,
               filename: filename,
               unix_ms: unix_ms,
               generation: hour_index.generation,
               segment: %{filename: filename, unix_ms: unix_ms, duration: 4.0, size: 7},
               metadata: %{source: :ingest, volume_root: volume.root, hour_path: hour_path}
             })

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.materialized.saved_hour_indexes == 0
    assert result.materialized.snapshot_covered_hour_indexes == 1
    assert result.materialized.snapshot_covered_camera_indexes == 1
    assert result.materialized.snapshot_covered_hierarchy_indexes == 0
    assert result.materialized.upserted_hours == 0
    assert result.materialized.saved_volume_indexes == 1
    assert result.materialized.upserted_cameras == 1
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    refute File.exists?(CameraIndex.path(volume, camera_name, writer_id: writer_id))
    assert File.exists?(VolumeIndex.path(volume, writer_id: writer_id))
  end

  test "compactor accepts camera placement that covers WAL mutation but not latest hour", %{
    root: root
  } do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-compact-snapshot-camera-stale-current-hour",
      root: Path.join(root, "volume-snapshot-camera-stale-current-hour")
    }

    camera_name = "cam-snapshot-camera-stale-current-hour"
    hour_key = "2026/06/03/10"
    first_unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    second_unix_ms = first_unix_ms + 4_000
    first_filename = "#{first_unix_ms}.fmp4"
    second_filename = "#{second_unix_ms}.fmp4"
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
    writer_id = HourIndex.writer_id_for_volume(volume)

    assert {:ok, first_hour_index} =
             HourIndex.upsert_segments(
               camera_name,
               hour_key,
               hour_path,
               [%{filename: first_filename, unix_ms: first_unix_ms, duration: 4.0, size: 7}],
               segment_duration: 4,
               hour_index_writer_id: writer_id
             )

    assert {:ok, %{indexes: %{^camera_name => _camera_index}}} =
             CameraIndex.upsert_hours_with_stats(
               volume,
               [
                 %{
                   camera: camera_name,
                   hour_key: hour_key,
                   hour_path: hour_path,
                   hour_index: first_hour_index
                 }
               ],
               segment_duration: 4,
               writer_id: "#{writer_id}-catalog-shard-0",
               hour_index_writer_id: writer_id,
               validate_loaded_placements: false
             )

    assert {:ok, latest_hour_index} =
             HourIndex.upsert_segments(
               camera_name,
               hour_key,
               hour_path,
               [
                 %{filename: first_filename, unix_ms: first_unix_ms, duration: 4.0, size: 7},
                 %{filename: second_filename, unix_ms: second_unix_ms, duration: 4.0, size: 11}
               ],
               segment_duration: 4,
               hour_index_writer_id: writer_id
             )

    assert latest_hour_index.generation > first_hour_index.generation
    assert get_in(latest_hour_index, [:summary, :count]) == 2

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :segment_added,
               volume_id: volume.id,
               camera_name: camera_name,
               hour_key: hour_key,
               filename: first_filename,
               unix_ms: first_unix_ms,
               generation: first_hour_index.generation,
               segment: %{
                 filename: first_filename,
                 unix_ms: first_unix_ms,
                 duration: 4.0,
                 size: 7
               },
               metadata: %{source: :ingest, volume_root: volume.root, hour_path: hour_path}
             })

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.materialized.saved_hour_indexes == 0
    assert result.materialized.snapshot_covered_hour_indexes == 1
    assert result.materialized.snapshot_covered_camera_indexes == 1
    assert result.materialized.snapshot_covered_hierarchy_indexes == 0
    assert result.materialized.upserted_hours == 0
    assert result.materialized.saved_volume_indexes == 1
    assert result.materialized.upserted_cameras == 1
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    refute File.exists?(CameraIndex.path(volume, camera_name, writer_id: writer_id))
    assert File.exists?(VolumeIndex.path(volume, writer_id: writer_id))
  end

  test "compactor ignores stale temp snapshot files from interrupted writes", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-compact-stale-tmp", root: Path.join(root, "volume-stale-tmp")}
    config = config_with_volume(root, volume)
    camera_name = "cam-stale-tmp"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    unix = div(unix_ms, 1_000)
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
    writer_id = HourIndex.writer_id_for_volume(volume)

    [
      HourIndex.path(hour_path, hour_index_writer_id: writer_id),
      CameraIndex.path(volume, camera_name, writer_id: writer_id),
      VolumeIndex.path(volume, writer_id: writer_id)
    ]
    |> Enum.each(fn path ->
      stale_tmp_path = "#{path}.stale.tmp"
      File.mkdir_p!(Path.dirname(stale_tmp_path))
      File.write!(stale_tmp_path, "interrupted write")
    end)

    assert {:ok, %{mutations: 2}} =
             IndexWal.append([
               segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms),
               hour_summary_mutation(volume, camera_name, hour_key, hour_path, unix_ms)
             ])

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.materialized.saved_hour_indexes == 1
    assert result.materialized.saved_volume_indexes == 1

    assert [%{from: ^unix, duration: duration}] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false
             )

    assert duration == 4 or duration == 4.0
  end

  test "compactor materializes camera summary upserts into volume index", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-compact-camera", root: Path.join(root, "volume-compact-camera")}
    camera_name = "cam-compact-camera"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)

    assert :ok = VolumeIndex.tombstone_cameras(volume, [camera_name])
    assert {:ok, %{cameras: cameras, deleted_cameras: [^camera_name]}} = VolumeIndex.load(volume)
    refute Map.has_key?(cameras, camera_name)

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :camera_summary_upsert,
               volume_id: volume.id,
               camera_name: camera_name,
               generation: 2,
               summary: %{
                 from_unix_ms: unix_ms,
                 to_unix_ms: unix_ms + 12_000,
                 latest_segment_unix_ms: unix_ms + 12_000,
                 hour_count: 2,
                 segment_count: 4,
                 bytes: 128,
                 retention_pending_count: 1
               },
               metadata: %{volume_root: volume.root}
             })

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.materialized.saved_volume_indexes == 1
    assert result.materialized.upserted_cameras == 1
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    assert {:ok, %{cameras: %{^camera_name => summary}} = volume_index} =
             VolumeIndex.load(volume)

    refute Map.has_key?(volume_index, :deleted_cameras)
    assert summary.camera == camera_name
    assert summary.hour_count == 2
    assert summary.segment_count == 4
    assert summary.bytes == 128
    assert summary.retention_pending_count == 1
    assert summary.generation == 2
  end

  test "compactor checkpoints bounded mutation batches and leaves WAL tail", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-compact-budget", root: Path.join(root, "volume-compact-budget")}
    camera_name = "cam-compact-budget"

    first_hour_key = "2026/06/03/10"
    second_hour_key = "2026/06/03/11"
    first_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    second_ms = DateTime.to_unix(~U[2026-06-03 11:00:00Z], :millisecond)

    first_path = Path.join([volume.root, "segments", camera_name, first_hour_key])
    second_path = Path.join([volume.root, "segments", camera_name, second_hour_key])

    assert {:ok, %{mutations: 4}} =
             IndexWal.append([
               segment_added_mutation(volume, camera_name, first_hour_key, first_path, first_ms),
               hour_summary_mutation(volume, camera_name, first_hour_key, first_path, first_ms),
               segment_added_mutation(
                 volume,
                 camera_name,
                 second_hour_key,
                 second_path,
                 second_ms
               ),
               hour_summary_mutation(volume, camera_name, second_hour_key, second_path, second_ms)
             ])

    assert {:ok, first_result} =
             IndexWal.compact_once(root, segment_duration: 4, max_mutations: 2)

    assert first_result.checkpointed
    assert first_result.replay.mutations == 2
    assert first_result.replay.truncated == true
    assert first_result.replay.tailBytes > 0

    assert {:ok, %{mutations: remaining}} = IndexWal.replay(root, from_checkpoint: true)
    assert Enum.map(remaining, & &1.hour_key) == [second_hour_key, second_hour_key]

    assert {:ok, %{hours: %{^first_hour_key => [_placement]}}} =
             CameraIndex.load(volume, camera_name, validate_loaded_placements: false)

    assert {:ok, %{cameras: %{^camera_name => %{hour_count: 1}}}} = VolumeIndex.load(volume)

    assert {:ok, second_result} =
             IndexWal.compact_once(root, segment_duration: 4, max_mutations: 2)

    assert second_result.checkpointed
    assert second_result.replay.mutations == 2
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    assert {:ok, %{hours: hours}} =
             CameraIndex.load(volume, camera_name, validate_loaded_placements: false)

    assert Map.has_key?(hours, first_hour_key)
    assert Map.has_key?(hours, second_hour_key)
  end

  test "compactor treats max_hours as a checkpointable WAL prefix budget", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-compact-hour-budget",
      root: Path.join(root, "volume-hour-budget")
    }

    camera_name = "cam-compact-hour-budget"

    hour_keys = ["2026/06/03/10", "2026/06/03/11", "2026/06/03/12"]

    mutations =
      hour_keys
      |> Enum.with_index()
      |> Enum.map(fn {hour_key, index} ->
        unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond) + index * 3_600_000
        hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
        segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms)
      end)

    assert {:ok, %{mutations: 3}} = IndexWal.append(mutations)

    assert {:ok, first_result} =
             IndexWal.compact_once(root,
               segment_duration: 4,
               max_mutations: 100,
               max_hours: 2
             )

    assert first_result.checkpointed
    assert first_result.hours == 2
    assert first_result.replay.mutations == 2
    assert first_result.replay.truncated == true
    assert first_result.replay.compactionKeyBudgetExceeded == true
    assert first_result.replay.compactionHourKeys == 2
    assert first_result.replay.maxCompactionHourKeys == 2
    assert first_result.replay.rejectedCompactionKey.hourKey == "2026/06/03/12"

    assert {:ok, %{mutations: remaining}} = IndexWal.replay(root, from_checkpoint: true)
    assert Enum.map(remaining, & &1.hour_key) == ["2026/06/03/12"]

    assert {:ok, %{hours: materialized_hours}} =
             CameraIndex.load(volume, camera_name, validate_loaded_placements: false)

    assert materialized_hours |> Map.keys() |> Enum.sort() == [
             "2026/06/03/10",
             "2026/06/03/11"
           ]

    assert {:ok, second_result} =
             IndexWal.compact_once(root,
               segment_duration: 4,
               max_mutations: 100,
               max_hours: 2
             )

    assert second_result.checkpointed
    assert second_result.hours == 1
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    assert {:ok, %{hours: materialized_hours}} =
             CameraIndex.load(volume, camera_name, validate_loaded_placements: false)

    assert materialized_hours |> Map.keys() |> Enum.sort() == hour_keys
  end

  test "compactor gives retention hour tombstones a separate prefix budget", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-compact-delete-hour-budget",
      root: Path.join(root, "volume-delete-hour-budget")
    }

    camera_name = "cam-compact-delete-hour-budget"
    base_unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)

    delete_mutations =
      ["2026/06/03/07", "2026/06/03/08", "2026/06/03/09"]
      |> Enum.map(fn hour_key ->
        %{
          type: :hour_deleted,
          volume_id: volume.id,
          camera_name: camera_name,
          hour_key: hour_key,
          generation: 2,
          metadata: %{source: :retention, volume_root: volume.root}
        }
      end)

    first_segment =
      segment_added_mutation(
        volume,
        camera_name,
        "2026/06/03/10",
        Path.join([volume.root, "segments", camera_name, "2026/06/03/10"]),
        base_unix_ms
      )

    second_segment =
      segment_added_mutation(
        volume,
        camera_name,
        "2026/06/03/11",
        Path.join([volume.root, "segments", camera_name, "2026/06/03/11"]),
        base_unix_ms + 3_600_000
      )

    assert {:ok, %{mutations: 5}} =
             IndexWal.append(delete_mutations ++ [first_segment, second_segment])

    assert {:ok, result} =
             IndexWal.compact_once(root,
               segment_duration: 4,
               max_mutations: 100,
               max_hours: 1,
               max_delete_hours: 3
             )

    assert result.checkpointed
    assert result.replay.mutations == 4
    assert result.hours == 4
    assert result.replay.compactionDeleteHourKeys == 3
    assert result.replay.maxCompactionDeleteHourKeys == 3
    assert result.replay.compactionHourKeys == 1
    assert result.replay.maxCompactionHourKeys == 1
    assert result.replay.compactionKeyBudgetExceeded == true
    assert result.replay.rejectedCompactionKey.kind == :hour
    assert result.replay.rejectedCompactionKey.hourKey == "2026/06/03/11"

    assert {:ok, %{mutations: [remaining]}} = IndexWal.replay(root, from_checkpoint: true)
    assert remaining.hour_key == "2026/06/03/11"
  end

  test "compactor key budget is applied per shard so later shards are not starved", %{
    root: root
  } do
    shard_count = 2
    start_supervised!({IndexWal, root: root, shard_count: shard_count})

    volume = %Volume{
      id: "archive-compact-shard-budget",
      root: Path.join(root, "volume-shard-budget")
    }

    mutations =
      budgeted_segment_mutations_for_shard(volume, 0, shard_count, 2) ++
        budgeted_segment_mutations_for_shard(volume, 1, shard_count, 2)

    assert Enum.map(mutations, &(Mutation.normalize!(&1) |> test_shard_index(shard_count))) ==
             [0, 0, 1, 1]

    assert {:ok, %{mutations: 4}} = IndexWal.append(mutations)

    assert {:ok, result} =
             IndexWal.compact_once(root,
               segment_duration: 4,
               max_mutations: 100,
               max_hours: 1
             )

    assert result.checkpointed
    assert result.checkpointed_shards == 2
    assert result.hours == 2
    assert result.replay.compactionKeyBudgetExceeded == true

    checkpointed_shards =
      result.replay.shards
      |> Enum.filter(&(&1.completeRecordBytes > 0))
      |> Enum.map(& &1.shard)
      |> Enum.sort()

    assert checkpointed_shards == [0, 1]

    assert {:ok, %{mutations: remaining}} = IndexWal.replay(root, from_checkpoint: true)
    assert length(remaining) == 2
    assert Enum.map(remaining, &test_shard_index(&1, shard_count)) |> Enum.sort() == [0, 1]
  end

  test "compactor max_shards bounds multi-shard materialization per run", %{root: root} do
    shard_count = 2
    start_supervised!({IndexWal, root: root, shard_count: shard_count})

    volume = %Volume{
      id: "archive-compact-max-shards",
      root: Path.join(root, "volume-max-shards")
    }

    mutations =
      budgeted_segment_mutations_for_shard(volume, 0, shard_count, 2) ++
        budgeted_segment_mutations_for_shard(volume, 1, shard_count, 2)

    assert {:ok, %{mutations: 4}} = IndexWal.append(mutations)

    assert {:ok, result} =
             IndexWal.compact_once(root,
               segment_duration: 4,
               max_mutations: 100,
               max_hours: 1,
               max_shards: 1
             )

    assert result.checkpointed
    assert result.checkpointed_shards == 1
    assert result.hours == 1
    assert result.replay.files == 1

    assert {:ok, %{mutations: remaining}} = IndexWal.replay(root, from_checkpoint: true)
    assert length(remaining) == 3
  end

  test "compactor wall budget stops before checkpointing WAL tail", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-compact-wall-budget",
      root: Path.join(root, "volume-wall-budget")
    }

    camera_name = "cam-compact-wall-budget"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert {:ok, %{mutations: 2}} =
             IndexWal.append([
               segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms),
               hour_summary_mutation(volume, camera_name, hour_key, hour_path, unix_ms)
             ])

    started_at_ms = System.monotonic_time(:millisecond) - 10

    assert {:error, {:budget_exhausted, %{phase: :replay, max_wall_ms: 1}}} =
             IndexWal.compact_once(root,
               segment_duration: 4,
               max_wall_ms: 1,
               started_at_ms: started_at_ms
             )

    assert IndexWal.checkpoints(root) == %{}
    assert {:ok, %{mutations: pending}} = IndexWal.replay(root, from_checkpoint: true)
    assert length(pending) == 2

    refute File.exists?(
             HourIndex.path(hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume)
             )
           )
  end

  test "compactor written byte budget stops before checkpointing WAL tail", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-compact-write-budget",
      root: Path.join(root, "volume-write-budget")
    }

    camera_name = "cam-compact-write-budget"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert {:ok, %{mutations: 2}} =
             IndexWal.append([
               segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms),
               hour_summary_mutation(volume, camera_name, hour_key, hour_path, unix_ms)
             ])

    assert {:error,
            {:budget_exhausted, %{phase: :hour_index, written_bytes: 0, max_written_bytes: 1}}} =
             IndexWal.compact_once(root, segment_duration: 4, max_written_bytes: 1)

    assert IndexWal.checkpoints(root) == %{}
    assert {:ok, %{mutations: pending}} = IndexWal.replay(root, from_checkpoint: true)
    assert length(pending) == 2

    refute File.exists?(
             HourIndex.path(hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume)
             )
           )
  end

  test "compactor refuses to checkpoint when overlay replay exceeds heap budget", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-compact-overlay-budget",
      root: Path.join(root, "volume-overlay-budget")
    }

    camera_name = "cam-compact-overlay-budget"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(
               segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms)
             )

    limit = Overlay.heap_bytes(Overlay.new()) + 1

    assert {:error,
            {:overlay_too_large,
             %{
               max_overlay_heap_bytes: ^limit,
               rejected_overlay_heap_bytes: rejected_heap_bytes,
               rejected_overlay_total_entries: 1,
               tail_bytes: tail_bytes
             }}} =
             IndexWal.compact_once(root, segment_duration: 4, max_overlay_heap_bytes: limit)

    assert rejected_heap_bytes > limit
    assert tail_bytes > 0
    assert IndexWal.checkpoints(root) == %{}
    assert {:ok, %{mutations: [_still_pending]}} = IndexWal.replay(root, from_checkpoint: true)
  end

  test "compactor refuses media WAL mutations without volume metadata", %{root: root} do
    for type <- [:preview_added, :timelapse_segment_added] do
      wal_root = Path.join(root, "missing-media-meta-#{type}")

      wal_name =
        Module.concat(__MODULE__, "MissingMediaMeta#{type}#{System.unique_integer([:positive])}")

      start_supervised!({IndexWal, name: wal_name, root: wal_root, shard_count: 1})

      assert {:ok, %{mutations: 1}} =
               IndexWal.append(
                 wal_name,
                 %{
                   type: type,
                   volume_id: "archive-compact-media",
                   camera_name: "cam-compact-media",
                   hour_key: "2026/06/03/10",
                   filename: "1000.fmp4",
                   generation: 1
                 }
               )

      assert {:error, {:missing_compaction_metadata, %{type: ^type}}} =
               IndexWal.compact_once(wal_root, segment_duration: 4)

      assert IndexWal.checkpoints(wal_root) == %{}
      assert {:ok, %{mutations: [pending]}} = IndexWal.replay(wal_root, from_checkpoint: true)
      assert pending.type == type
    end
  end

  test "compactor materializes preview WAL tail into preview indexes", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-compact-preview", root: Path.join(root, "volume-preview")}
    config = config_with_volume(root, volume)
    camera_name = "cam-compact-preview"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    unix = div(unix_ms, 1_000)
    preview_dir = Path.join([volume.root, "segments", camera_name, hour_key, ".previews"])
    preview_filename = "#{unix_ms}_preview.jpg"
    preview_path = Path.join(preview_dir, preview_filename)

    File.mkdir_p!(preview_dir)
    File.write!(preview_path, "preview")

    assert PreviewCameraIndex.nearest_preview_path(config, camera_name, unix, :jpg) ==
             {:error, :preview_not_found}

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :preview_added,
               volume_id: volume.id,
               camera_name: camera_name,
               hour_key: hour_key,
               filename: preview_filename,
               unix_ms: unix_ms,
               generation: 1,
               segment: %{filename: preview_filename, unix_ms: unix_ms, size: 7},
               metadata: %{volume_root: volume.root, preview_dir: preview_dir}
             })

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.preview_hours == 1
    assert result.materialized.refreshed_preview_hours == 1
    assert result.materialized.scan_backed_timelapse_hours == 0
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    assert {:ok, %{previews: [preview]}} = PreviewHourIndex.load(preview_dir)
    assert preview.path == Path.relative_to(preview_path, volume.root)

    assert PreviewCameraIndex.nearest_preview_path(config, camera_name, unix, :jpg) ==
             {:ok, preview_path}

    File.rm!(preview_path)

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :preview_deleted,
               volume_id: volume.id,
               camera_name: camera_name,
               hour_key: hour_key,
               filename: preview_filename,
               unix_ms: unix_ms,
               generation: 2,
               metadata: %{volume_root: volume.root, preview_dir: preview_dir}
             })

    assert {:ok, delete_result} = IndexWal.compact_once(root, segment_duration: 4)
    assert delete_result.checkpointed
    assert delete_result.preview_hours == 1
    assert delete_result.materialized.refreshed_preview_hours == 1
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    assert PreviewCameraIndex.nearest_preview_path(config, camera_name, unix, :jpg) ==
             {:error, :preview_not_found}
  end

  test "compactor materializes timelapse WAL tail into timelapse indexes", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-compact-timelapse", root: Path.join(root, "volume-timelapse")}
    camera_name = "cam-compact-timelapse"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    filename = "#{unix_ms}_#{unix_ms}_timelapse.mp4"
    relative = Path.join(hour_key, filename)

    timelapse_path =
      volume
      |> SesameDvr.Storage.ArchiveStorage.timelapse_hour_path(camera_name, hour_key)
      |> Path.join(filename)

    File.mkdir_p!(Path.dirname(timelapse_path))
    File.write!(timelapse_path, "timelapse")

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :timelapse_segment_added,
               volume_id: volume.id,
               camera_name: camera_name,
               hour_key: hour_key,
               filename: filename,
               unix_ms: unix_ms,
               generation: 1,
               segment: %{
                 kind: :raw,
                 filename: filename,
                 relative: relative,
                 slot_unix_ms: unix_ms,
                 source_unix_ms: unix_ms,
                 unix_ms: unix_ms,
                 size: 9
               },
               metadata: %{volume_root: volume.root}
             })

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.timelapse_hours == 1
    assert result.materialized.materialized_timelapse_hours == 1
    assert result.materialized.scan_backed_timelapse_hours == 0
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    assert {:ok, camera_index} = TimelapseCameraIndex.load(volume, camera_name)
    assert [%{kind: :raw, count: 1, from_unix_ms: ^unix_ms}] = camera_index.hours[hour_key]

    assert {:ok, [entry]} =
             TimelapseCameraIndex.indexed_entries_for_volume(volume, camera_name, nil, nil)

    assert entry.filename == filename
    assert entry.relative == relative

    File.rm!(timelapse_path)

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :timelapse_segment_deleted,
               volume_id: volume.id,
               camera_name: camera_name,
               hour_key: hour_key,
               filename: filename,
               unix_ms: unix_ms,
               generation: 2,
               segment: %{kind: :raw, filename: filename, relative: relative, unix_ms: unix_ms},
               metadata: %{volume_root: volume.root}
             })

    assert {:ok, delete_result} = IndexWal.compact_once(root, segment_duration: 4)
    assert delete_result.checkpointed
    assert delete_result.timelapse_hours == 1
    assert delete_result.materialized.materialized_timelapse_hours == 1
    assert delete_result.materialized.scan_backed_timelapse_hours == 0
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    assert TimelapseCameraIndex.indexed_entries_for_volume(volume, camera_name, nil, nil) ==
             :error
  end

  test "compactor materializes hour tombstones into camera index", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-compact-delete", root: Path.join(root, "volume-compact-delete")}
    config = config_with_volume(root, volume)
    camera_name = "cam-compact-delete"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    unix = div(unix_ms, 1_000)
    filename = "#{unix_ms}.fmp4"
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert {:ok, hour_index} =
             HourIndex.upsert_segments(
               camera_name,
               hour_key,
               hour_path,
               [%{filename: filename, duration: 4.0, size: 7}],
               segment_duration: 4
             )

    assert {:ok, _indexes} =
             CameraIndex.upsert_hours(
               volume,
               [
                 %{
                   camera: camera_name,
                   hour_key: hour_key,
                   hour_path: hour_path,
                   hour_index: hour_index
                 }
               ],
               segment_duration: 4
             )

    assert {:ok, _volume_index} =
             VolumeIndex.upsert_cameras(
               volume,
               %{
                 camera_name => %{
                   camera: camera_name,
                   hours: %{
                     hour_key => [
                       %{
                         hour_key: hour_key,
                         hour_path: Path.join(["segments", camera_name, hour_key]),
                         segment_count: 1
                       }
                     ]
                   }
                 }
               },
               validate_loaded_placements: false
             )

    assert [%{from: ^unix, duration: duration}] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false
             )

    assert duration == 4 or duration == 4.0

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :hour_deleted,
               volume_id: volume.id,
               camera_name: camera_name,
               hour_key: hour_key,
               generation: 2,
               metadata: %{volume_root: volume.root, hour_path: hour_path}
             })

    assert {:ok, result} = IndexWal.compact_once(root, segment_duration: 4)
    assert result.checkpointed
    assert result.materialized.deleted_hours == 1
    assert result.materialized.deleted_cameras == 1
    assert result.materialized.saved_volume_indexes == 1
    refute Map.has_key?(result.materialized, :camera_indexes)
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    checkpoint_materialized =
      root
      |> IndexWal.checkpoints()
      |> Map.values()
      |> hd()
      |> get_in([:metadata, :materialized])

    refute Map.has_key?(checkpoint_materialized, :camera_indexes)

    assert [] =
             CameraIndex.ranges(config, camera_name,
               use_volume_index: false,
               validate_loaded_placements: false
             )

    assert {:ok, %{cameras: cameras, deleted_cameras: [^camera_name]}} =
             VolumeIndex.load(volume)

    refute Map.has_key?(cameras, camera_name)
  end

  test "compactor refuses to checkpoint archive mutations without volume metadata", %{root: root} do
    start_supervised!({IndexWal, root: root, shard_count: 1})

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :segment_added,
               volume_id: "archive-missing-meta",
               camera_name: "cam-missing-meta",
               hour_key: "2026/06/03/10",
               filename: "1000.fmp4",
               generation: 1
             })

    assert {:error, {:missing_compaction_metadata, _metadata}} = IndexWal.compact_once(root)

    assert {:ok, %{mutations: [_still_pending]}} = IndexWal.replay(root, from_checkpoint: true)
    assert IndexWal.checkpoints(root) == %{}
  end

  test "compactor worker can materialize WAL tail on demand", %{root: root} do
    worker_name =
      Module.concat(__MODULE__, "CompactorWorker#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-worker", root: Path.join(root, "volume-worker")}
    camera_name = "cam-worker"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    filename = "#{unix_ms}.fmp4"
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert {:ok, %{mutations: 2}} =
             IndexWal.append([
               %{
                 type: :segment_added,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 filename: filename,
                 unix_ms: unix_ms,
                 generation: 1,
                 segment: %{filename: filename, unix_ms: unix_ms, duration: 4.0, size: 7},
                 metadata: %{volume_root: volume.root, hour_path: hour_path}
               },
               %{
                 type: :hour_summary_upsert,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 generation: 1,
                 summary: %{count: 1, bytes: 7, from_unix_ms: unix_ms, to_unix_ms: unix_ms},
                 metadata: %{volume_root: volume.root, hour_path: hour_path}
               }
             ])

    start_supervised!(
      {CompactorWorker,
       name: worker_name,
       root: root,
       auto: false,
       max_mutations: 100,
       max_hours: 100,
       max_wall_ms: 60_000,
       max_written_bytes: 1_000_000,
       trim_wal: true,
       trim_min_bytes: 1}
    )

    assert {:ok, result} = CompactorWorker.run_once(worker_name)
    assert result.checkpointed
    assert result.trim.trimmedBytes > 0
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)
    assert %{0 => %{offset: 0, metadata: %{source: :index_wal_trim}}} = IndexWal.checkpoints(root)

    stats = CompactorWorker.stats(worker_name)
    assert stats.auto == false
    assert stats.runs == 1
    assert stats.failures == 0
    assert stats.trimFailures == 0
    assert stats.maxWallMs == 60_000
    assert stats.maxWrittenBytes == 1_000_000
    assert stats.lastResult.checkpointed == true
    assert stats.lastTrimResult.trimmedBytes == result.trim.trimmedBytes
    assert is_integer(stats.lastDurationMs)
    assert is_integer(stats.lastFinishedAtMs)
  end

  test "compactor worker uses live-safe compaction defaults", %{root: root} do
    worker_name =
      Module.concat(__MODULE__, "DefaultCompactorWorker#{System.unique_integer([:positive])}")

    start_supervised!({CompactorWorker, name: worker_name, root: root, auto: false})

    stats = CompactorWorker.stats(worker_name)

    assert stats.intervalMs == 60_000
    assert stats.maxHours == 5
    assert stats.maxCameras == 5
    assert stats.maxShards == 2
    assert stats.trimWal == false
    assert stats.maxDeleteQueuePending == 1_000
    assert stats.resumeDeleteQueuePending == 250
    assert stats.pressureIntervalMs == 30_000
    assert stats.maxPressureWalBacklogBytes == 128 * 1024 * 1024
  end

  test "compactor worker stats stringify timeout tuples before JSON encoding", %{root: root} do
    worker_name =
      Module.concat(__MODULE__, "StatsSafeCompactorWorker#{System.unique_integer([:positive])}")

    start_supervised!({CompactorWorker, name: worker_name, root: root, auto: false})

    :sys.replace_state(worker_name, fn state ->
      %{
        state
        | last_trim_result: %{
            error: {:exit, {:timeout, {GenServer, :call, [IndexWal, :trim_compacted, 60_000]}}}
          },
          last_error: {:wal_compactor_exit, {:timeout, :trim_compacted}}
      }
    end)

    stats = CompactorWorker.stats(worker_name)

    assert is_binary(stats.lastTrimResult.error)
    assert is_binary(stats.lastError)
    assert Jason.encode!(stats)
  end

  test "compactor worker drains max_hours budgeted WAL tails over repeated runs", %{root: root} do
    worker_name =
      Module.concat(__MODULE__, "HourBudgetCompactorWorker#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-worker-hour-budget",
      root: Path.join(root, "volume-worker-hour")
    }

    camera_name = "cam-worker-hour-budget"

    mutations =
      ["2026/06/03/10", "2026/06/03/11", "2026/06/03/12"]
      |> Enum.with_index()
      |> Enum.map(fn {hour_key, index} ->
        unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond) + index * 3_600_000
        hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
        segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms)
      end)

    assert {:ok, %{mutations: 3}} = IndexWal.append(mutations)

    start_supervised!(
      {CompactorWorker,
       name: worker_name,
       root: root,
       auto: false,
       max_mutations: 100,
       max_hours: 1,
       trim_wal: false}
    )

    assert {:ok, first_result} = CompactorWorker.run_once(worker_name)
    assert first_result.hours == 1
    assert first_result.replay.compactionKeyBudgetExceeded == true

    assert {:ok, second_result} = CompactorWorker.run_once(worker_name)
    assert second_result.hours == 1
    assert second_result.replay.compactionKeyBudgetExceeded == true

    assert {:ok, third_result} = CompactorWorker.run_once(worker_name)
    assert third_result.hours == 1
    assert third_result.replay.compactionKeyBudgetExceeded == false
    assert {:ok, %{mutations: []}} = IndexWal.replay(root, from_checkpoint: true)

    stats = CompactorWorker.stats(worker_name)
    assert stats.runs == 3
    assert stats.failures == 0
    assert stats.materializedTotals.savedHourIndexes == 3
  end

  test "compactor worker exposes cumulative media materialization counters", %{root: root} do
    worker_name =
      Module.concat(__MODULE__, "MediaCompactorWorker#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-worker-media", root: Path.join(root, "volume-worker-media")}
    camera_name = "cam-worker-media"
    hour_key = "2026/06/03/10"
    preview_unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    timelapse_unix_ms = DateTime.to_unix(~U[2026-06-03 10:05:00Z], :millisecond)
    preview_dir = Path.join([volume.root, "segments", camera_name, hour_key, ".previews"])
    preview_filename = "#{preview_unix_ms}_preview.jpg"

    File.mkdir_p!(preview_dir)
    File.write!(Path.join(preview_dir, preview_filename), "preview")

    assert {:ok, %{mutations: 2}} =
             IndexWal.append([
               %{
                 type: :preview_added,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 filename: preview_filename,
                 unix_ms: preview_unix_ms,
                 generation: 1,
                 segment: %{filename: preview_filename, unix_ms: preview_unix_ms, size: 7},
                 metadata: %{volume_root: volume.root, preview_dir: preview_dir}
               },
               %{
                 type: :timelapse_segment_added,
                 volume_id: volume.id,
                 camera_name: camera_name,
                 hour_key: hour_key,
                 filename: "#{timelapse_unix_ms}_#{timelapse_unix_ms}_timelapse.mp4",
                 unix_ms: timelapse_unix_ms,
                 generation: 1,
                 metadata: %{volume_root: volume.root}
               }
             ])

    start_supervised!({CompactorWorker, name: worker_name, root: root, auto: false})

    assert {:ok, result} = CompactorWorker.run_once(worker_name)
    assert result.checkpointed
    assert result.preview_hours == 1
    assert result.timelapse_hours == 1
    assert result.materialized.refreshed_preview_hours == 1
    assert result.materialized.materialized_timelapse_hours == 1
    assert result.materialized.scan_backed_timelapse_hours == 0

    stats = CompactorWorker.stats(worker_name)
    assert stats.materializedTotals.refreshedPreviewHours == 1
    assert stats.materializedTotals.materializedTimelapseHours == 1
    assert stats.materializedTotals.scanBackedTimelapseHours == 0
    assert stats.materializedTotals.savedHourIndexes == 0
    assert stats.lastResult.materialized.refreshed_preview_hours == 1
    assert stats.lastResult.materialized.materialized_timelapse_hours == 1
    assert stats.lastResult.materialized.scan_backed_timelapse_hours == 0

    assert {:ok, empty_result} = CompactorWorker.run_once(worker_name)
    assert empty_result.mutations == 0

    stats = CompactorWorker.stats(worker_name)
    assert stats.runs == 2
    assert stats.materializedTotals.refreshedPreviewHours == 1
    assert stats.materializedTotals.materializedTimelapseHours == 1
    assert stats.materializedTotals.scanBackedTimelapseHours == 0
  end

  test "compactor worker refreshes in-memory overlay after checkpointed trim", %{root: root} do
    worker_name =
      Module.concat(__MODULE__, "RefreshCompactorWorker#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{id: "archive-worker-refresh", root: Path.join(root, "volume-worker-refresh")}
    camera_name = "cam-worker-refresh"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert {:ok, %{mutations: 2}} =
             IndexWal.append([
               segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms),
               hour_summary_mutation(volume, camera_name, hour_key, hour_path, unix_ms)
             ])

    assert %{overlay: %{segments: 1, hourSummaries: 1}} = IndexWal.stats()

    start_supervised!(
      {CompactorWorker,
       name: worker_name, root: root, auto: false, trim_wal: true, trim_min_bytes: 1}
    )

    assert {:ok, result} = CompactorWorker.run_once(worker_name)
    assert result.checkpointed
    assert result.trim.trimmedShards == 1
    assert result.overlayRefresh.overlay.segments == 0
    assert result.overlayRefresh.overlay.hourSummaries == 0

    assert %{
             overlay: %{segments: 0, hourSummaries: 0},
             walBacklog: %{pendingBytes: 0}
           } = IndexWal.stats()

    stats = CompactorWorker.stats(worker_name)
    assert stats.refreshFailures == 0
    assert stats.lastRefreshResult.overlay.segments == 0
  end

  test "compactor worker skips overlay refresh after truncated checkpoint prefix", %{root: root} do
    worker_name =
      Module.concat(
        __MODULE__,
        "TruncatedRefreshCompactorWorker#{System.unique_integer([:positive])}"
      )

    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-worker-refresh-truncated",
      root: Path.join(root, "volume-worker-refresh-truncated")
    }

    camera_name = "cam-worker-refresh-truncated"

    mutations =
      ["2026/06/03/10", "2026/06/03/11", "2026/06/03/12"]
      |> Enum.with_index()
      |> Enum.map(fn {hour_key, index} ->
        unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond) + index * 3_600_000
        hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
        segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms)
      end)

    assert {:ok, %{mutations: 3}} = IndexWal.append(mutations)

    start_supervised!(
      {CompactorWorker,
       name: worker_name,
       root: root,
       auto: false,
       max_mutations: 100,
       max_hours: 1,
       trim_wal: true,
       trim_min_bytes: 1,
       refresh_overlay: true}
    )

    assert {:ok, result} = CompactorWorker.run_once(worker_name)
    assert result.checkpointed
    assert result.hours == 1
    assert result.replay.truncated == true
    assert result.replay.compactionKeyBudgetExceeded == true
    assert result.overlayRefresh.skipped == true
    assert result.overlayRefresh.reason == :truncated_replay
    assert result.overlayRefresh.replay.truncated == true
    assert result.overlayRefresh.replay.compactionKeyBudgetExceeded == true
    refute Map.has_key?(result.overlayRefresh, :overlay)

    stats = CompactorWorker.stats(worker_name)
    assert stats.refreshFailures == 0
    assert stats.lastRefreshResult.skipped == true
    assert stats.lastRefreshResult.reason == :truncated_replay
  end

  test "compactor worker passes overlay heap budget to compaction replay", %{root: root} do
    worker_name =
      Module.concat(__MODULE__, "OverlayBudgetWorker#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-worker-overlay-budget",
      root: Path.join(root, "volume-worker-overlay-budget")
    }

    camera_name = "cam-worker-overlay-budget"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(
               segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms)
             )

    limit = Overlay.heap_bytes(Overlay.new()) + 1

    start_supervised!(
      {CompactorWorker, name: worker_name, root: root, auto: false, max_overlay_heap_bytes: limit}
    )

    assert {:error,
            {:overlay_too_large,
             %{max_overlay_heap_bytes: ^limit, rejected_overlay_total_entries: 1}}} =
             CompactorWorker.run_once(worker_name)

    assert IndexWal.checkpoints(root) == %{}
    assert {:ok, %{mutations: [_still_pending]}} = IndexWal.replay(root, from_checkpoint: true)

    stats = CompactorWorker.stats(worker_name)
    assert stats.maxOverlayHeapBytes == limit
    assert stats.failures == 1
    assert is_binary(stats.lastError)
    assert stats.lastError =~ ":overlay_too_large"
  end

  test "compactor worker passes replay record budget without consuming oversized records", %{
    root: root
  } do
    worker_name =
      Module.concat(__MODULE__, "ReplayRecordBudgetWorker#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-worker-record-budget",
      root: Path.join(root, "volume-worker-record-budget")
    }

    camera_name = "cam-worker-record-budget"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(
               segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms)
             )

    start_supervised!(
      {CompactorWorker, name: worker_name, root: root, auto: false, max_replay_record_bytes: 1}
    )

    assert {:ok, result} = CompactorWorker.run_once(worker_name)
    assert result.checkpointed == false
    assert result.replay.oversizedRecords == 1
    assert IndexWal.checkpoints(root) == %{}
    assert {:ok, %{mutations: [_still_pending]}} = IndexWal.replay(root, from_checkpoint: true)

    stats = CompactorWorker.stats(worker_name)
    assert stats.maxReplayRecordBytes == 1
    assert stats.runs == 1
    assert stats.failures == 0
  end

  test "compactor worker skips auto ticks while pressure is active", %{root: root} do
    worker_name =
      Module.concat(__MODULE__, "PressureCompactorWorker#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, root: root, shard_count: 1})

    volume = %Volume{
      id: "archive-worker-pressure",
      root: Path.join(root, "volume-worker-pressure")
    }

    camera_name = "cam-worker-pressure"
    hour_key = "2026/06/03/10"
    unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)
    hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
    parent = self()

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :hour_summary_upsert,
               volume_id: volume.id,
               camera_name: camera_name,
               hour_key: hour_key,
               generation: 1,
               summary: %{count: 1, bytes: 7, from_unix_ms: unix_ms, to_unix_ms: unix_ms},
               metadata: %{volume_root: volume.root, hour_path: hour_path}
             })

    pressure_check_fun = fn _state ->
      send(parent, :pressure_checked)
      {:pressure, %{source: :test, reason: :busy}}
    end

    start_supervised!(
      {CompactorWorker,
       name: worker_name,
       root: root,
       auto: true,
       initial_delay_ms: 1,
       interval_ms: 5,
       pressure_interval_ms: 5,
       pressure_check_fun: pressure_check_fun}
    )

    assert_receive :pressure_checked, 200
    Process.sleep(20)

    stats = CompactorWorker.stats(worker_name)
    assert stats.runs == 0
    assert stats.pressureSkips >= 1
    assert stats.pressureActive == true
    assert stats.lastPressure == %{source: :test, reason: :busy}
    assert is_integer(stats.lastPressureAtMs)
    assert {:ok, %{mutations: [_still_pending]}} = IndexWal.replay(root, from_checkpoint: true)
  end

  test "compactor worker bypasses delete pressure when WAL backlog reaches cap" do
    state = %{
      pressure_check_fun: nil,
      last_wal_backlog: %{pendingBytes: 127},
      max_pressure_wal_backlog_bytes: 128,
      max_delete_queue_pending: 1,
      resume_delete_queue_pending: 0,
      pressure_active?: false,
      delete_queue_stats_timeout_ms: 5
    }

    assert {:pressure,
            %{
              source: :delete_queue,
              reason: :max_pending,
              pending: 2,
              maxPending: 1,
              resumePending: 0
            }} =
             CompactorWorker.pressure_status_for_test(state, %{
               pending: 2,
               running: true,
               stale: false
             })

    assert :ok =
             state
             |> Map.put(:last_wal_backlog, %{pendingBytes: 128})
             |> CompactorWorker.pressure_status_for_test(%{
               pending: 2,
               running: true,
               stale: false
             })
  end

  test "compactor worker skips empty WAL auto ticks but keeps run_once forced", %{root: root} do
    worker_name =
      Module.concat(__MODULE__, "EmptyCompactorWorker#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, root: root, shard_count: 1})

    start_supervised!(
      {CompactorWorker,
       name: worker_name, root: root, auto: true, initial_delay_ms: 1, interval_ms: 1_000}
    )

    Process.sleep(20)

    stats = CompactorWorker.stats(worker_name)
    assert stats.runs == 0
    assert stats.emptySkips >= 1
    assert stats.lastWalBacklog.pendingBytes == 0
    assert is_integer(stats.lastEmptyAtMs)

    assert {:ok, result} = CompactorWorker.run_once(worker_name)
    assert result.mutations == 0

    stats = CompactorWorker.stats(worker_name)
    assert stats.runs == 1
  end

  test "compactor worker records failures without checkpointing", %{root: root} do
    worker_name =
      Module.concat(__MODULE__, "BadCompactorWorker#{System.unique_integer([:positive])}")

    start_supervised!({IndexWal, root: root, shard_count: 1})

    assert {:ok, %{mutations: 1}} =
             IndexWal.append(%{
               type: :segment_added,
               volume_id: "archive-worker-missing-meta",
               camera_name: "cam-worker-missing-meta",
               hour_key: "2026/06/03/10",
               filename: "1000.fmp4",
               generation: 1
             })

    start_supervised!({CompactorWorker, name: worker_name, root: root, auto: false})

    assert {:error, {:missing_compaction_metadata, _metadata}} =
             CompactorWorker.run_once(worker_name)

    assert {:ok, %{mutations: [_still_pending]}} = IndexWal.replay(root, from_checkpoint: true)
    assert IndexWal.checkpoints(root) == %{}

    stats = CompactorWorker.stats(worker_name)
    assert stats.runs == 0
    assert stats.failures == 1
    assert is_binary(stats.lastError)
    assert stats.lastError =~ ":missing_compaction_metadata"
    assert is_integer(stats.lastDurationMs)
  end

  defp mutation(type, opts) do
    attrs =
      %{
        type: type,
        volume_id: "vol-a",
        camera_name: "cam-1",
        hour_key: "2026/06/03/10",
        filename: Keyword.get(opts, :filename, "1000.fmp4"),
        generation: Keyword.get(opts, :generation, 0),
        unix_ms: Keyword.get(opts, :unix_ms, 1_000),
        segment: Keyword.get(opts, :segment, %{path: "/archive/1000.fmp4"}),
        summary: Keyword.get(opts, :summary, %{})
      }

    Mutation.normalize!(attrs)
  end

  defp different_shard_budget_mutations(shard_count) do
    small =
      Mutation.normalize!(%{
        type: :hour_deleted,
        volume_id: "vol-a",
        camera_name: "budget-small",
        hour_key: "2026/06/03/10",
        generation: 1
      })

    Enum.find_value(1..100, fn index ->
      large =
        Mutation.normalize!(%{
          type: :segment_added,
          volume_id: "vol-a",
          camera_name: "budget-large-#{index}",
          hour_key: "2026/06/03/10",
          filename: "1000.fmp4",
          generation: 1,
          segment: %{path: String.duplicate("x", 2_048)}
        })

      if test_shard_index(small, shard_count) != test_shard_index(large, shard_count) do
        {small, large}
      end
    end)
  end

  defp test_shard_index(%Mutation{} = mutation, shard_count) do
    mutation
    |> Mutation.index_key()
    |> :erlang.phash2(shard_count)
  end

  defp budgeted_segment_mutations_for_shard(%Volume{} = volume, shard, shard_count, count) do
    Enum.map(1..count, fn index ->
      budgeted_segment_mutation_for_shard(volume, shard, shard_count, index)
    end)
  end

  defp budgeted_segment_mutation_for_shard(%Volume{} = volume, shard, shard_count, index) do
    base_unix_ms = DateTime.to_unix(~U[2026-06-03 10:00:00Z], :millisecond)

    Enum.find_value(1..10_000, fn attempt ->
      camera_name = "cam-budget-shard-#{shard}-#{index}-#{attempt}"
      hour_key = "2026/06/03/10"
      hour_path = Path.join([volume.root, "segments", camera_name, hour_key])
      unix_ms = base_unix_ms + index * 1_000 + attempt
      mutation = segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms)

      if mutation |> Mutation.normalize!() |> test_shard_index(shard_count) == shard do
        mutation
      end
    end) || flunk("failed to find mutation for shard #{shard}")
  end

  defp wal_shard_pid(name, index) do
    name
    |> :sys.get_state()
    |> Map.fetch!(:shards)
    |> Map.fetch!(index)
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp with_wal_first_app_flags(fun) when is_function(fun, 0) do
    keys = [:index_wal_enabled, :index_wal_compactor_enabled, :index_wal_read_overlay]
    saved = Enum.map(keys, fn key -> {key, Application.fetch_env(:sesame_dvr, key)} end)
    Enum.each(keys, &Application.put_env(:sesame_dvr, &1, true))

    try do
      fun.()
    after
      Enum.each(saved, &restore_app_env/1)
    end
  end

  defp restore_app_env({key, :error}), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env({key, {:ok, value}}), do: Application.put_env(:sesame_dvr, key, value)

  defp segment_added_mutation(volume, camera_name, hour_key, hour_path, unix_ms) do
    filename = "#{unix_ms}.fmp4"

    %{
      type: :segment_added,
      volume_id: volume.id,
      camera_name: camera_name,
      hour_key: hour_key,
      filename: filename,
      unix_ms: unix_ms,
      generation: 1,
      segment: %{filename: filename, unix_ms: unix_ms, duration: 4.0, size: 7},
      metadata: %{volume_root: volume.root, hour_path: hour_path}
    }
  end

  defp hour_summary_mutation(volume, camera_name, hour_key, hour_path, unix_ms) do
    %{
      type: :hour_summary_upsert,
      volume_id: volume.id,
      camera_name: camera_name,
      hour_key: hour_key,
      generation: 1,
      summary: %{
        count: 1,
        bytes: 7,
        from_unix_ms: unix_ms,
        to_unix_ms: unix_ms,
        ranges: [%{from: div(unix_ms, 1_000), duration: 4}]
      },
      metadata: %{volume_root: volume.root, hour_path: hour_path}
    }
  end

  defp stop_if_alive(pid) when is_pid(pid) do
    if Process.alive?(pid), do: GenServer.stop(pid)
  catch
    :exit, _reason -> :ok
  end

  defp config_with_volume(root, %Volume{} = volume) do
    %Config{
      dvr_root: Path.join(root, "dvr"),
      segment_duration: 4,
      storage: %Config.Storage{volumes: [volume]}
    }
  end
end
