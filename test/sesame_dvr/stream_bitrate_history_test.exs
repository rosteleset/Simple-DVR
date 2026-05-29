defmodule SesameDvr.StreamBitrateHistoryTest do
  use ExUnit.Case, async: false

  alias SesameDvr.StreamBitrateHistory

  test "builds per-stream bitrate sample from archive byte counter deltas" do
    previous = [
      %{name: "cam1", bytes: 1_000, segments: 1, lastSegmentUnixMs: 10_000},
      %{name: "cam2", bytes: 2_000, segments: 2, lastSegmentUnixMs: 10_000}
    ]

    current = [
      %{name: "cam1", bytes: 5_000, segments: 3, lastSegmentUnixMs: 12_000},
      %{name: "cam2", bytes: 3_000, segments: 3, lastSegmentUnixMs: 12_000},
      %{name: "cam3", bytes: 10_000, segments: 5, lastSegmentUnixMs: 12_000}
    ]

    sample = StreamBitrateHistory.sample_from_counters(current, previous, 1_000, 3_000)

    assert sample.intervalMs == 2_000
    assert sample.streamCount == 3
    assert sample.trackedStreamCount == 3
    assert sample.totalDeltaBytes == 15_000
    assert sample.totalBytesPerSecond == 7_500
    assert sample.totalBitsPerSecond == 60_000

    assert [
             %{
               name: "cam3",
               deltaBytes: 10_000,
               bytesPerSecond: 5_000,
               bitsPerSecond: 40_000
             },
             %{name: "cam1", deltaBytes: 4_000, bytesPerSecond: 2_000},
             %{name: "cam2", deltaBytes: 1_000, bytesPerSecond: 500}
           ] = sample.streams
  end

  test "does not report negative deltas after counter reset" do
    previous = [%{name: "cam1", bytes: 10_000, segments: 10}]
    current = [%{name: "cam1", bytes: 1_000, segments: 1}]

    sample = StreamBitrateHistory.sample_from_counters(current, previous, 1_000, 2_000)

    assert sample.streamCount == 0
    assert sample.totalDeltaBytes == 0
    assert sample.totalBitsPerSecond == 0
    assert sample.streams == []
  end

  test "limits returned stream details without changing aggregate counters" do
    previous = [
      %{name: "cam1", bytes: 1_000, segments: 1},
      %{name: "cam2", bytes: 1_000, segments: 1},
      %{name: "cam3", bytes: 1_000, segments: 1}
    ]

    current = [
      %{name: "cam1", bytes: 3_000, segments: 2},
      %{name: "cam2", bytes: 5_000, segments: 2},
      %{name: "cam3", bytes: 7_000, segments: 2}
    ]

    sample =
      StreamBitrateHistory.sample_from_counters(current, previous, 1_000, 2_000, stream_limit: 2)

    assert sample.streamCount == 3
    assert sample.returnedStreamCount == 2
    assert sample.totalDeltaBytes == 12_000
    assert Enum.map(sample.streams, & &1.name) == ["cam3", "cam2"]
  end
end
