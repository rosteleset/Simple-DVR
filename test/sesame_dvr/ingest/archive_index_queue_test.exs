defmodule SesameDvr.Ingest.ArchiveIndexQueueTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Ingest.ArchiveIndexQueue
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex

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
    refute File.exists?(GlobalCatalog.path(volume))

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

    refute File.exists?(GlobalCatalog.path(volume))
    assert :ok = ArchiveIndexQueue.flush()
    assert {:ok, catalog} = GlobalCatalog.load(volume)
    assert [%{summary: %{count: 2}}] = catalog.cameras["cam1"]["2024/06/15/14"]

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

    refute File.exists?(GlobalCatalog.path(volume))
    assert :ok = ArchiveIndexQueue.flush()
    assert {:ok, catalog} = GlobalCatalog.load(volume)
    assert [%{summary: %{count: 1}}] = catalog.cameras["cam1"]["2024/06/15/15"]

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

    refute File.exists?(GlobalCatalog.path(volume))
    assert :ok = ArchiveIndexQueue.flush()
    assert {:ok, catalog} = GlobalCatalog.load(volume)
    assert [%{summary: %{count: 1}}] = catalog.cameras["cam1"]["2024/06/15/16"]
    assert [%{summary: %{count: 1}}] = catalog.cameras["cam2"]["2024/06/15/16"]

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
    refute File.exists?(GlobalCatalog.path(volume))
    send(Process.whereis(ArchiveIndexQueue), :flush_catalog)
    assert_catalog_ready(volume, "cam1", "2024/06/15/17")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "force flushes dirty global catalog while ingest remains active" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 18:30:00Z], :millisecond)

    pid =
      if existing = Process.whereis(ArchiveIndexQueue) do
        :ok = ArchiveIndexQueue.flush()
        existing
      else
        start_supervised!(
          {ArchiveIndexQueue,
           first_drain_delay_ms: 60_000,
           catalog_flush_delay_ms: 60_000,
           catalog_force_flush_ms: 25}
        )
      end

    original_state = :sys.get_state(pid)

    :sys.replace_state(pid, fn state ->
      %{state | catalog_flush_delay_ms: 60_000, catalog_force_flush_ms: 25}
    end)

    on_exit(fn ->
      if Process.alive?(pid) do
        :sys.replace_state(pid, fn state ->
          %{
            state
            | catalog_flush_delay_ms: original_state.catalog_flush_delay_ms,
              catalog_force_flush_ms: original_state.catalog_force_flush_ms
          }
        end)
      end

      File.rm_rf(root)
    end)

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
    assert %{catalogUpdatesPending: 1, catalogForceFlushMs: 25} = ArchiveIndexQueue.stats()
    assert_catalog_ready(volume, "cam1", "2024/06/15/18")

    :ok
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_archive_index_queue_#{System.unique_integer([:positive])}")
  end

  defp assert_catalog_ready(volume, camera, hour_key, attempts \\ 40)

  defp assert_catalog_ready(volume, camera, hour_key, attempts) when attempts > 0 do
    case GlobalCatalog.load(volume) do
      {:ok, catalog} ->
        assert [%{summary: %{count: 1}}] = catalog.cameras[camera][hour_key]

      :error ->
        Process.sleep(10)
        assert_catalog_ready(volume, camera, hour_key, attempts - 1)
    end
  end

  defp assert_catalog_ready(volume, _camera, _hour_key, 0) do
    flunk("global catalog was not flushed for #{GlobalCatalog.path(volume)}")
  end
end
