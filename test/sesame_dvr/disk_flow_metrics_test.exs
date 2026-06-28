defmodule SesameDvr.DiskFlowMetricsTest do
  use ExUnit.Case, async: false

  alias SesameDvr.DiskFlowMetrics

  setup do
    DiskFlowMetrics.reset!()
    :ok
  end

  test "tracks written and deleted byte counters" do
    DiskFlowMetrics.record_written_bytes(10)
    DiskFlowMetrics.record_deleted_bytes(4)
    DiskFlowMetrics.record_deleted_bytes(6)
    DiskFlowMetrics.record_retention_logical_delete(7)
    DiskFlowMetrics.record_retention_logical_delete_bytes(3)

    assert %{
             writtenBytes: 10,
             deletedBytes: 10,
             retentionLogicalDeletedBytes: 10,
             retentionLogicalDeleteTasks: 1
           } = DiskFlowMetrics.counters()
  end

  test "records archive commit freshness from segment writes" do
    path =
      Path.join(System.tmp_dir!(), "sesame-dvr-disk-flow-#{System.unique_integer([:positive])}")

    File.write!(path, "segment")

    on_exit(fn -> File.rm(path) end)

    before_ms = System.system_time(:millisecond)
    DiskFlowMetrics.record_archive_segment("cam1", path, 1_000)

    assert DiskFlowMetrics.archive_commit_unix_ms("cam1") >= before_ms
    assert DiskFlowMetrics.archive_writing?("cam1", 60_000)

    assert %{writtenBytes: 7, archiveWrittenBytes: 7, archiveSegments: 1} =
             DiskFlowMetrics.counters()

    assert [%{name: "cam1", bytes: 7, segments: 1, lastSegmentUnixMs: 1_000}] =
             DiskFlowMetrics.archive_stream_counters()
  end

  test "records per-stream archive byte counters without a file" do
    DiskFlowMetrics.record_archive_bytes("cam1", 10, 1_000)
    DiskFlowMetrics.record_archive_bytes("cam1", 5, 2_000)
    DiskFlowMetrics.record_archive_bytes("cam2", 3, 1_500)

    assert %{writtenBytes: 18, archiveWrittenBytes: 18, archiveSegments: 3} =
             DiskFlowMetrics.counters()

    assert [
             %{name: "cam1", bytes: 15, segments: 2, lastSegmentUnixMs: 2_000},
             %{name: "cam2", bytes: 3, segments: 1, lastSegmentUnixMs: 1_500}
           ] = DiskFlowMetrics.archive_stream_counters()
  end

  test "records archive byte counters from committed segment metadata" do
    before_ms = System.system_time(:millisecond)

    DiskFlowMetrics.record_archive_segment_metadata(
      "cam1",
      %{
        init_byterange: %{offset: 0, length: 120},
        segment_byterange: %{offset: 120, length: 880}
      },
      1_000
    )

    assert DiskFlowMetrics.archive_commit_unix_ms("cam1") >= before_ms

    assert %{writtenBytes: 1_000, archiveWrittenBytes: 1_000, archiveSegments: 1} =
             DiskFlowMetrics.counters()

    assert [%{name: "cam1", bytes: 1_000, segments: 1, lastSegmentUnixMs: 1_000}] =
             DiskFlowMetrics.archive_stream_counters()
  end

  test "records committed segment metrics before catalog registration result" do
    DiskFlowMetrics.record_archive_segment_commit(
      "cam1",
      "/tmp/nonexistent-segment.fmp4",
      %{size: 2_048},
      1_000
    )

    assert %{writtenBytes: 2_048, archiveWrittenBytes: 2_048, archiveSegments: 1} =
             DiskFlowMetrics.counters()

    assert DiskFlowMetrics.archive_writing?("cam1", 60_000)
  end

  test "records per-stream input retry counters" do
    DiskFlowMetrics.record_input_retry("cam1")
    DiskFlowMetrics.record_input_retry("cam1")
    DiskFlowMetrics.record_input_retry("cam2")

    assert [
             %{name: "cam1", retries: 2},
             %{name: "cam2", retries: 1}
           ] = DiskFlowMetrics.input_retry_counters()
  end

  test "tracks preview and timelapse write counters separately" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sesame-dvr-disk-flow-categories-#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf(root) end)

    preview_path = Path.join(root, "preview.jpg")
    timelapse_path = Path.join(root, "timelapse.fmp4")
    File.mkdir_p!(root)
    File.write!(preview_path, "preview")
    File.write!(timelapse_path, "timelapse")

    DiskFlowMetrics.record_preview_file_written(preview_path)
    DiskFlowMetrics.record_timelapse_file_written(timelapse_path)

    assert %{
             writtenBytes: 16,
             previewWrittenBytes: 7,
             previewFiles: 1,
             timelapseWrittenBytes: 9,
             timelapseFiles: 1
           } = DiskFlowMetrics.counters()
  end
end
