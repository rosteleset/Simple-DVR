defmodule SesameDvr.Camera.RuntimeReconcilerTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Camera.RuntimeReconciler
  alias SesameDvr.Config.Camera

  @now_ms 1_780_000_000_000
  @now_unix div(@now_ms, 1_000)
  @threshold 300

  test "archive stale restart only applies to archive-enabled streams" do
    assert RuntimeReconciler.archive_stale_restart_applicable?(%Camera{
             name: "archive",
             archive_enabled: true
           })

    refute RuntimeReconciler.archive_stale_restart_applicable?(%Camera{
             name: "live-only",
             archive_enabled: false
           })
  end

  test "does not restart stale archive before ffmpeg has passed the threshold" do
    runtime = runtime_status(uptime: @threshold - 1)

    refute RuntimeReconciler.archive_stale_for_restart?(
             runtime,
             @now_unix - @threshold - 60,
             @threshold,
             @now_ms
           )
  end

  test "restarts stale archive when the archive and input are both quiet" do
    runtime = runtime_status(uptime: @threshold + 1)

    assert RuntimeReconciler.archive_stale_for_restart?(
             runtime,
             @now_unix - @threshold - 1,
             @threshold,
             @now_ms
           )
  end

  test "gives a live ingest path extra time to finalize an archive segment" do
    runtime =
      runtime_status(
        uptime: @threshold + 1,
        ingest_stats: %{
          lastPacketUnixMs: @now_ms - 5_000,
          packetsTotal: 10,
          bytesIn: 1024,
          writePacketNs: 500_000
        }
      )

    refute RuntimeReconciler.archive_stale_for_restart?(
             runtime,
             @now_unix - @threshold - 60,
             @threshold,
             @now_ms
           )
  end

  test "still restarts live input when no archive segment finalizes beyond the grace window" do
    runtime =
      runtime_status(
        uptime: 2_000,
        ingest_stats: %{
          lastPacketUnixMs: @now_ms - 5_000,
          packetsTotal: 10,
          bytesIn: 1024,
          writePacketNs: 500_000
        }
      )

    assert RuntimeReconciler.archive_stale_for_restart?(
             runtime,
             @now_unix - 1_801,
             @threshold,
             @now_ms
           )
  end

  test "does not restart a no-segment stream while ingest packets are fresh within grace" do
    runtime =
      runtime_status(
        uptime: @threshold + 1,
        ingest_stats: %{
          "lastPacketUnixMs" => @now_ms - 1_000,
          "packetsTotal" => 1
        }
      )

    refute RuntimeReconciler.archive_stale_for_restart?(runtime, nil, @threshold, @now_ms)
  end

  test "restarts a no-segment stream when live ingest grace has elapsed" do
    runtime =
      runtime_status(
        uptime: 1_801,
        ingest_stats: %{
          lastPacketUnixMs: @now_ms - 1_000,
          packetsTotal: 1
        }
      )

    assert RuntimeReconciler.archive_stale_for_restart?(runtime, nil, @threshold, @now_ms)
  end

  test "does not restart archive while native producer is reconnecting" do
    runtime =
      runtime_status(
        uptime: 1_801,
        producer_status: "reconnecting",
        ingest_stats: %{}
      )

    refute RuntimeReconciler.archive_stale_for_restart?(runtime, nil, @threshold, @now_ms)
  end

  test "keeps archive stale watchdog active for running native producer" do
    runtime =
      runtime_status(
        uptime: @threshold + 1,
        producer_status: "running",
        ingest_stats: %{}
      )

    assert RuntimeReconciler.archive_stale_for_restart?(
             runtime,
             @now_unix - @threshold - 1,
             @threshold,
             @now_ms
           )
  end

  defp runtime_status(opts) do
    %{
      ffmpeg_uptime_seconds: Keyword.fetch!(opts, :uptime),
      producer_status: Keyword.get(opts, :producer_status),
      ingest_stats: Keyword.get(opts, :ingest_stats, %{})
    }
  end
end
