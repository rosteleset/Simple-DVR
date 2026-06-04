defmodule SesameDvr.Timelapse.MetricsTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Timelapse.Metrics

  setup do
    Metrics.reset!()

    on_exit(fn -> Metrics.reset!() end)

    :ok
  end

  test "records generate, raw export, and chunk pack counters" do
    Metrics.record_generate_task_queued()
    Metrics.record_generate_attempt()
    Metrics.record_generate_result({:ok, "/tmp/frame.mp4"})
    Metrics.record_generate_result({:ok, :exists})
    Metrics.record_generate_result({:error, :failed})

    raw_started = Metrics.record_raw_export_start()
    Metrics.record_raw_export_success(raw_started)

    chunk_started = Metrics.record_chunk_pack_start()
    assert Metrics.snapshot().chunkPack.active == 1

    Metrics.record_chunk_pack_queued()
    Metrics.record_chunk_pack_result(chunk_started, {:error, :failed})

    assert %{
             generate: %{
               tasksQueued: 1,
               attempted: 1,
               succeeded: 1,
               skipped: 1,
               errors: 1
             },
             rawExport: %{
               attempted: 1,
               succeeded: 1,
               errors: 0,
               lastMs: raw_last_ms,
               maxMs: raw_max_ms,
               totalMs: raw_total_ms,
               avgMs: raw_avg_ms
             },
             chunkPack: %{
               queued: 1,
               active: 0,
               attempted: 1,
               succeeded: 0,
               errors: 1,
               lastMs: chunk_last_ms,
               maxMs: chunk_max_ms,
               totalMs: chunk_total_ms,
               avgMs: chunk_avg_ms
             }
           } = Metrics.snapshot()

    assert raw_last_ms >= 0
    assert raw_max_ms >= raw_last_ms
    assert raw_total_ms >= raw_last_ms
    assert raw_avg_ms >= 0

    assert chunk_last_ms >= 0
    assert chunk_max_ms >= chunk_last_ms
    assert chunk_total_ms >= chunk_last_ms
    assert chunk_avg_ms >= 0
  end
end
