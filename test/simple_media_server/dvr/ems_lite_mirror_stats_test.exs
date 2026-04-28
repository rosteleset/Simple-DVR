defmodule SimpleMediaServer.DVR.EmsLiteMirrorStatsTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.DVR.EmsLiteMirrorStats

  setup do
    EmsLiteMirrorStats.clear()
    :ok
  end

  test "records per-camera mirror successes" do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_ems_lite_stats_#{System.unique_integer([:positive])}.fmp4"
      )

    File.write!(path, "fmp4")

    assert :ok = EmsLiteMirrorStats.record_success("cam1", "/tmp/source.m4s", path)
    Process.sleep(10)

    stats = EmsLiteMirrorStats.get("cam1")

    assert stats.successCount == 1
    assert stats.failureCount == 0
    assert stats.lastSourcePath == "/tmp/source.m4s"
    assert stats.lastOutputPath == path
    assert stats.lastOutputBytes == 4
    assert is_binary(stats.lastSuccessAt)

    File.rm(path)
  end

  test "records per-camera mirror failures" do
    assert :ok = EmsLiteMirrorStats.record_failure("cam1", "/tmp/source.m4s", :init_not_found)
    Process.sleep(10)

    stats = EmsLiteMirrorStats.get("cam1")

    assert stats.successCount == 0
    assert stats.failureCount == 1
    assert stats.lastSourcePath == "/tmp/source.m4s"
    assert stats.lastError == ":init_not_found"
    assert is_binary(stats.lastFailureAt)
  end
end
