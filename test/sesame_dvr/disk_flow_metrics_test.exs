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

    assert %{writtenBytes: 10, deletedBytes: 10} = DiskFlowMetrics.counters()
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
    assert %{writtenBytes: 7} = DiskFlowMetrics.counters()
  end
end
