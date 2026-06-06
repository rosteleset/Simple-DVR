defmodule SesameDvr.Ingest.ArchiveIndexQueueTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Ingest.ArchiveCatalogQueue
  alias SesameDvr.Ingest.ArchiveIndexQueue
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeIndex

  @env_names [
    "SESAME_DVR_ARCHIVE_INDEX_HOUR_FLUSH_DELAY_MS"
  ]

  setup do
    saved_env = Enum.map(@env_names, &{&1, System.get_env(&1)})
    Enum.each(@env_names, &System.delete_env/1)

    on_exit(fn ->
      Enum.each(saved_env, &restore_system_env/1)
    end)

    :ok
  end

  test "serializes deferred archive index writes through the queue" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)
    second_ms = first_ms + 4_000

    if Process.whereis(ArchiveIndexQueue) do
      :ok = ArchiveIndexQueue.flush()
    else
      start_supervised!(
        {ArchiveIndexQueue, first_drain_delay_ms: 60_000, catalog_flush_delay_ms: 60_000}
      )
    end

    {:ok, first_target} =
      FileContract.archive_segment_target(config, camera, first_ms,
        volume: volume,
        tmp_suffix: "first"
      )

    {:ok, second_target} =
      FileContract.archive_segment_target(config, camera, second_ms,
        volume: volume,
        tmp_suffix: "second"
      )

    {:ok, ^first_target} =
      FileContract.write_archive_segment(first_target, "segment-1", register_index: false)

    {:ok, ^second_target} =
      FileContract.write_archive_segment(second_target, "segment-2", register_index: false)

    :ok =
      ArchiveIndexQueue.enqueue([
        {first_target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]},
        {second_target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}
      ])

    assert %{pending: 2} = ArchiveIndexQueue.stats()
    refute File.exists?(HourIndex.path(first_target.hour_path))
    refute File.exists?(VolumeIndex.path(volume))

    %{batchesWritten: batches_before_drain} = ArchiveIndexQueue.stats()
    assert :ok = ArchiveIndexQueue.drain_once()

    assert %{pending: 0, batchesWritten: batches_after_drain, catalogUpdatesPending: 1} =
             ArchiveIndexQueue.stats()

    assert batches_after_drain == batches_before_drain + 1

    assert {:ok, hour_index} = HourIndex.load(first_target.hour_path)

    assert Enum.map(hour_index.segments, & &1.filename) == [
             "#{first_ms}.fmp4",
             "#{second_ms}.fmp4"
           ]

    refute File.exists?(VolumeIndex.path(volume))
    before_flush_stats = ArchiveIndexQueue.stats()
    assert :ok = ArchiveIndexQueue.flush()
    after_flush_stats = ArchiveIndexQueue.stats()

    assert after_flush_stats.catalogAddedHours -
             Map.get(before_flush_stats, :catalogAddedHours, 0) ==
             1

    assert after_flush_stats.catalogUpdatedHours -
             Map.get(before_flush_stats, :catalogUpdatedHours, 0) == 0

    assert after_flush_stats.catalogUpsertedHours -
             Map.get(before_flush_stats, :catalogUpsertedHours, 0) == 1

    assert {:ok, camera_index} = CameraIndex.load(volume, "cam1")
    assert [%{summary: %{count: 2}}] = camera_index.hours["2024/06/15/14"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "drops missing segment targets without blocking later index writes" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2024-06-15 15:30:00Z], :millisecond)
    second_ms = first_ms + 4_000

    if Process.whereis(ArchiveIndexQueue) do
      :ok = ArchiveIndexQueue.flush()
    else
      start_supervised!(
        {ArchiveIndexQueue, first_drain_delay_ms: 60_000, catalog_flush_delay_ms: 60_000}
      )
    end

    {:ok, missing_target} =
      FileContract.archive_segment_target(config, camera, first_ms,
        volume: volume,
        tmp_suffix: "missing"
      )

    {:ok, valid_target} =
      FileContract.archive_segment_target(config, camera, second_ms,
        volume: volume,
        tmp_suffix: "valid"
      )

    {:ok, ^valid_target} =
      FileContract.write_archive_segment(valid_target, "segment-2", register_index: false)

    :ok =
      ArchiveIndexQueue.enqueue([
        {missing_target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]},
        {valid_target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}
      ])

    assert %{pending: 2} = ArchiveIndexQueue.stats()
    assert :ok = ArchiveIndexQueue.drain_once()
    assert %{pending: 0, droppedMissing: dropped_missing} = ArchiveIndexQueue.stats()
    assert dropped_missing >= 1

    assert {:ok, hour_index} = HourIndex.load(valid_target.hour_path)
    assert Enum.map(hour_index.segments, & &1.filename) == ["#{second_ms}.fmp4"]

    refute File.exists?(VolumeIndex.path(volume))
    assert :ok = ArchiveIndexQueue.flush()
    assert {:ok, camera_index} = CameraIndex.load(volume, "cam1")
    assert [%{summary: %{count: 1}}] = camera_index.hours["2024/06/15/15"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "coalesces multiple camera hour keys into one drain batch" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 16:30:00Z], :millisecond)

    cameras = [
      %Camera{name: "cam1", source: "rtsp://example.invalid/1"},
      %Camera{name: "cam2", source: "rtsp://example.invalid/2"}
    ]

    if Process.whereis(ArchiveIndexQueue) do
      :ok = ArchiveIndexQueue.flush()
    else
      start_supervised!(
        {ArchiveIndexQueue, first_drain_delay_ms: 60_000, catalog_flush_delay_ms: 60_000}
      )
    end

    targets =
      Enum.map(cameras, fn camera ->
        {:ok, target} =
          FileContract.archive_segment_target(config, camera, unix_ms,
            volume: volume,
            tmp_suffix: camera.name
          )

        {:ok, ^target} =
          FileContract.write_archive_segment(target, "segment-#{camera.name}",
            register_index: false
          )

        target
      end)

    :ok =
      ArchiveIndexQueue.enqueue(
        Enum.map(targets, fn target ->
          {target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}
        end)
      )

    assert %{pending: 2} = ArchiveIndexQueue.stats()
    %{batchesWritten: batches_before_drain} = ArchiveIndexQueue.stats()

    assert :ok = ArchiveIndexQueue.drain_once()

    assert %{pending: 0, batchesWritten: batches_after_drain} = ArchiveIndexQueue.stats()
    assert batches_after_drain == batches_before_drain + 1

    refute File.exists?(VolumeIndex.path(volume))
    assert :ok = ArchiveIndexQueue.flush()
    assert {:ok, cam1_index} = CameraIndex.load(volume, "cam1")
    assert {:ok, cam2_index} = CameraIndex.load(volume, "cam2")
    assert [%{summary: %{count: 1}}] = cam1_index.hours["2024/06/15/16"]
    assert [%{summary: %{count: 1}}] = cam2_index.hours["2024/06/15/16"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "delays hour snapshot flush to coalesce hot ingest keys" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam-hour-delay", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2024-06-15 16:45:00Z], :millisecond)
    second_ms = first_ms + 4_000

    {:ok, pid} =
      ArchiveIndexQueue.start_link(
        name: Module.concat(__MODULE__, "HourDelayQueue#{System.unique_integer([:positive])}"),
        shard_count: 1,
        start_auxiliary_shards: false,
        first_drain_delay_ms: 0,
        hour_flush_delay_ms: 100,
        catalog_flush_delay_ms: 60_000
      )

    {:ok, first_target} =
      FileContract.archive_segment_target(config, camera, first_ms,
        volume: volume,
        tmp_suffix: "first"
      )

    {:ok, second_target} =
      FileContract.archive_segment_target(config, camera, second_ms,
        volume: volume,
        tmp_suffix: "second"
      )

    {:ok, ^first_target} =
      FileContract.write_archive_segment(first_target, "segment-1", register_index: false)

    {:ok, ^second_target} =
      FileContract.write_archive_segment(second_target, "segment-2", register_index: false)

    GenServer.cast(pid, {
      :enqueue,
      [{first_target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}]
    })

    Process.sleep(40)

    assert %{
             pending: 1,
             pendingKeys: 1,
             dueKeys: 0,
             hourFlushDelayMs: 100
           } = GenServer.call(pid, :stats)

    refute File.exists?(HourIndex.path(first_target.hour_path))

    GenServer.cast(pid, {
      :enqueue,
      [{second_target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}]
    })

    assert eventually(fn ->
             case GenServer.call(pid, :stats) do
               %{pending: 0, batchesWritten: 1} -> true
               _other -> false
             end
           end)

    assert {:ok, hour_index} = HourIndex.load(first_target.hour_path)

    assert Enum.map(hour_index.segments, & &1.filename) == [
             "#{first_ms}.fmp4",
             "#{second_ms}.fmp4"
           ]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "flushes deferred global catalog updates from flush message" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 17:30:00Z], :millisecond)

    if Process.whereis(ArchiveIndexQueue) do
      :ok = ArchiveIndexQueue.flush()
    else
      start_supervised!(
        {ArchiveIndexQueue, first_drain_delay_ms: 60_000, catalog_flush_delay_ms: 60_000}
      )
    end

    {:ok, target} =
      FileContract.archive_segment_target(config, camera, unix_ms,
        volume: volume,
        tmp_suffix: "timer"
      )

    {:ok, ^target} =
      FileContract.write_archive_segment(target, "segment-timer", register_index: false)

    :ok =
      ArchiveIndexQueue.enqueue([
        {target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}
      ])

    assert :ok = ArchiveIndexQueue.drain_once()
    assert {:ok, _hour_index} = HourIndex.load(target.hour_path)
    refute File.exists?(VolumeIndex.path(volume))
    send(Process.whereis(ArchiveIndexQueue), :flush_catalog)
    assert_camera_index_ready(volume, "cam1", "2024/06/15/17")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "flushes dirty catalog queue while ingest remains active" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 18:30:00Z], :millisecond)

    if Process.whereis(ArchiveIndexQueue) do
      :ok = ArchiveIndexQueue.flush()
    else
      start_supervised!(
        {ArchiveIndexQueue, first_drain_delay_ms: 60_000, catalog_flush_delay_ms: 60_000}
      )
    end

    on_exit(fn -> File.rm_rf(root) end)

    {:ok, target} =
      FileContract.archive_segment_target(config, camera, unix_ms,
        volume: volume,
        tmp_suffix: "force"
      )

    {:ok, ^target} =
      FileContract.write_archive_segment(target, "segment-force", register_index: false)

    :ok =
      ArchiveIndexQueue.enqueue([
        {target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}
      ])

    assert :ok = ArchiveIndexQueue.drain_once()
    assert :ok = ArchiveIndexQueue.flush()
    assert_camera_index_ready(volume, "cam1", "2024/06/15/18")

    :ok
  end

  test "catalog queue defaults keep production flush coalesced" do
    {:ok, pid} =
      ArchiveCatalogQueue.start_link(
        name:
          Module.concat(__MODULE__, "DefaultCatalogQueue#{System.unique_integer([:positive])}"),
        shard_count: 1
      )

    assert %{
             catalogFlushDelayMs: 600_000,
             catalogForceFlushMs: 1_200_000,
             lastFlushMs: 0,
             maxFlushMs: 0,
             flushMsTotal: 0,
             catalogFlushLockWaitMs: 0,
             catalogFlushLockWaitMaxMs: 0,
             catalogFlushLockWaitMsTotal: 0,
             catalogFlushWriteMs: 0,
             catalogFlushWriteMaxMs: 0,
             catalogFlushWriteMsTotal: 0,
             cameraIndexFlushes: 0,
             cameraIndexLastMs: 0,
             cameraIndexMaxMs: 0,
             cameraIndexTotalMs: 0,
             volumeIndexFlushes: 0,
             volumeIndexLastMs: 0,
             volumeIndexMaxMs: 0,
             volumeIndexTotalMs: 0,
             volumeIndexSkipped: 0,
             activeFlushMs: 0,
             catalogFlushMaxUpdates: 1_000,
             catalogFlushShardMaxUpdates: 1_000,
             catalogFlushMaxCameras: 25,
             catalogFlushShardMaxCameras: 25,
             volumeIndexFlushMs: 3_600_000,
             volumeIndexNextDueMs: next_due_ms
           } = GenServer.call(pid, :stats)

    assert is_integer(next_due_ms)
    assert next_due_ms >= 0
  end

  test "catalog queue flushes when distinct update threshold is reached" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 19:30:00Z], :millisecond)

    cameras = [
      %Camera{name: "cam-threshold-1", source: "rtsp://example.invalid/1"},
      %Camera{name: "cam-threshold-2", source: "rtsp://example.invalid/2"}
    ]

    updates =
      Enum.map(cameras, fn camera ->
        {:ok, target} =
          FileContract.archive_segment_target(config, camera, unix_ms,
            volume: volume,
            tmp_suffix: camera.name
          )

        {:ok, ^target} =
          FileContract.write_archive_segment(target, "segment-#{camera.name}",
            register_index: false
          )

        {:ok, [catalog_update]} =
          FileContract.register_archive_segments(
            [{target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}],
            defer_global_catalog: true
          )

        catalog_update
      end)

    {:ok, pid} =
      ArchiveCatalogQueue.start_link(
        name: Module.concat(__MODULE__, "ThresholdQueue#{System.unique_integer([:positive])}"),
        shard_count: 1,
        catalog_flush_delay_ms: 60_000,
        catalog_force_flush_ms: 60_000,
        catalog_flush_max_updates: 2
      )

    [first_update, second_update] = updates

    GenServer.cast(pid, {:enqueue, [first_update]})
    Process.sleep(20)

    assert %{
             queuedPending: 1,
             queuedPendingCameras: 1,
             flushRunning: false,
             catalogFlushMaxUpdates: 2,
             catalogFlushShardMaxUpdates: 2,
             catalogFlushMaxCameras: 25,
             catalogFlushShardMaxCameras: 25
           } = GenServer.call(pid, :stats)

    assert CameraIndex.load(volume, "cam-threshold-1") == :error

    GenServer.cast(pid, {:enqueue, [second_update]})

    assert eventually(fn ->
             case GenServer.call(pid, :stats) do
               %{catalogFlushes: flushes} when flushes >= 1 -> true
               _other -> false
             end
           end)

    stats = GenServer.call(pid, :stats)
    assert is_integer(stats.lastFlushMs)
    assert is_integer(stats.maxFlushMs)
    assert is_integer(stats.flushMsTotal)
    assert stats.maxFlushMs >= stats.lastFlushMs
    assert stats.flushMsTotal >= stats.lastFlushMs
    assert stats.catalogFlushLockWaitMsTotal >= stats.catalogFlushLockWaitMs
    assert stats.catalogFlushWriteMsTotal >= stats.catalogFlushWriteMs
    assert stats.cameraIndexFlushes >= 1
    assert stats.cameraIndexTotalMs >= stats.cameraIndexLastMs
    assert stats.cameraIndexMaxMs >= stats.cameraIndexLastMs
    assert stats.cameraIndexLoadTotalMs >= stats.cameraIndexLoadMs
    assert stats.cameraIndexLoadMaxMs >= stats.cameraIndexLoadMs
    assert stats.cameraIndexBuildTotalMs >= stats.cameraIndexBuildMs
    assert stats.cameraIndexBuildMaxMs >= stats.cameraIndexBuildMs
    assert stats.cameraIndexEncodeTotalMs >= stats.cameraIndexEncodeMs
    assert stats.cameraIndexEncodeMaxMs >= stats.cameraIndexEncodeMs
    assert stats.cameraIndexWriteTotalMs >= stats.cameraIndexWriteMs
    assert stats.cameraIndexWriteMaxMs >= stats.cameraIndexWriteMs
    assert stats.cameraIndexRenameTotalMs >= stats.cameraIndexRenameMs
    assert stats.cameraIndexRenameMaxMs >= stats.cameraIndexRenameMs
    assert stats.cameraIndexCacheTotalMs >= stats.cameraIndexCacheMs
    assert stats.cameraIndexCacheMaxMs >= stats.cameraIndexCacheMs
    assert stats.volumeIndexFlushes >= 1
    assert stats.volumeIndexTotalMs >= stats.volumeIndexLastMs
    assert stats.volumeIndexMaxMs >= stats.volumeIndexLastMs
    assert stats.volumeIndexSkipped == 0
    assert is_integer(stats.volumeIndexNextDueMs)
    assert stats.volumeIndexNextDueMs >= 0

    assert_camera_index_ready(volume, "cam-threshold-1", "2024/06/15/19")
    assert_camera_index_ready(volume, "cam-threshold-2", "2024/06/15/19")

    base_writer_id = HourIndex.writer_id_for_volume(volume)
    assert File.exists?(VolumeIndex.path(volume, writer_id: "#{base_writer_id}-catalog"))
    refute File.exists?(VolumeIndex.path(volume, writer_id: "#{base_writer_id}-catalog-shard-0"))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "catalog queue limits a flush batch by dirty camera count" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 19:45:00Z], :millisecond)

    updates =
      1..3
      |> Enum.map(fn index ->
        camera = %Camera{name: "cam-batch-#{index}", source: "rtsp://example.invalid/#{index}"}

        {:ok, target} =
          FileContract.archive_segment_target(config, camera, unix_ms,
            volume: volume,
            tmp_suffix: camera.name
          )

        {:ok, ^target} =
          FileContract.write_archive_segment(target, "segment-#{camera.name}",
            register_index: false
          )

        {:ok, [catalog_update]} =
          FileContract.register_archive_segments(
            [{target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}],
            defer_global_catalog: true
          )

        catalog_update
      end)

    {:ok, pid} =
      ArchiveCatalogQueue.start_link(
        name: Module.concat(__MODULE__, "CameraBatchQueue#{System.unique_integer([:positive])}"),
        shard_count: 1,
        catalog_flush_delay_ms: 60_000,
        catalog_force_flush_ms: 60_000,
        catalog_flush_max_updates: 3,
        catalog_flush_max_cameras: 1
      )

    GenServer.cast(pid, {:enqueue, updates})

    assert eventually(fn ->
             case GenServer.call(pid, :stats) do
               %{catalogFlushes: flushes, pending: 0} when flushes >= 3 -> true
               _other -> false
             end
           end)

    stats = GenServer.call(pid, :stats)
    assert stats.catalogFlushMaxCameras == 1
    assert stats.catalogFlushShardMaxCameras == 1
    assert stats.pendingCameras == 0
    assert stats.queuedPendingCameras == 0
    assert stats.activeFlushCameras == 0
    assert stats.cameraIndexFlushes >= 3

    assert_camera_index_ready(volume, "cam-batch-1", "2024/06/15/19")
    assert_camera_index_ready(volume, "cam-batch-2", "2024/06/15/19")
    assert_camera_index_ready(volume, "cam-batch-3", "2024/06/15/19")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "catalog queue priority flush only drains matching dirty cameras" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 19:55:00Z], :millisecond)

    updates =
      1..3
      |> Enum.map(fn index ->
        camera = %Camera{name: "cam-priority-#{index}", source: "rtsp://example.invalid/#{index}"}

        {:ok, target} =
          FileContract.archive_segment_target(config, camera, unix_ms,
            volume: volume,
            tmp_suffix: camera.name
          )

        {:ok, ^target} =
          FileContract.write_archive_segment(target, "segment-#{camera.name}",
            register_index: false
          )

        {:ok, [catalog_update]} =
          FileContract.register_archive_segments(
            [{target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}],
            defer_global_catalog: true
          )

        catalog_update
      end)

    {:ok, pid} =
      ArchiveCatalogQueue.start_link(
        name:
          Module.concat(__MODULE__, "PriorityCatalogQueue#{System.unique_integer([:positive])}"),
        shard_count: 1,
        catalog_flush_delay_ms: 60_000,
        catalog_force_flush_ms: 60_000,
        catalog_flush_max_updates: 100,
        catalog_flush_max_cameras: 10
      )

    GenServer.cast(pid, {:enqueue, updates})
    Process.sleep(20)

    assert %{queuedPending: 3, catalogFlushes: 0} = GenServer.call(pid, :stats)

    GenServer.cast(pid, {:prioritize_cameras, ["cam-priority-2"]})

    assert eventually(fn ->
             case GenServer.call(pid, :stats) do
               %{catalogFlushes: 1, pending: 2, flushRunning: false} -> true
               _other -> false
             end
           end)

    assert %{catalogFlushPriorityCameras: 0, priorityFlushRequested: false} =
             GenServer.call(pid, :stats)

    assert CameraIndex.load(volume, "cam-priority-1") == :error
    assert_camera_index_ready(volume, "cam-priority-2", "2024/06/15/19")
    assert CameraIndex.load(volume, "cam-priority-3") == :error

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_archive_index_queue_#{System.unique_integer([:positive])}")
  end

  defp restore_system_env({name, nil}), do: System.delete_env(name)
  defp restore_system_env({name, value}), do: System.put_env(name, value)

  defp eventually(fun, attempts \\ 50)

  defp eventually(fun, attempts) when attempts > 0 do
    if fun.() do
      true
    else
      Process.sleep(20)
      eventually(fun, attempts - 1)
    end
  end

  defp eventually(_fun, 0), do: false

  defp assert_camera_index_ready(volume, camera, hour_key, attempts \\ 40)

  defp assert_camera_index_ready(volume, camera, hour_key, attempts) when attempts > 0 do
    case CameraIndex.load(volume, camera) do
      {:ok, camera_index} ->
        assert [%{summary: %{count: 1}}] = camera_index.hours[hour_key]

      :error ->
        Process.sleep(10)
        assert_camera_index_ready(volume, camera, hour_key, attempts - 1)
    end
  end

  defp assert_camera_index_ready(volume, camera, _hour_key, 0) do
    flunk("camera index was not flushed for #{CameraIndex.path(volume, camera)}")
  end
end
