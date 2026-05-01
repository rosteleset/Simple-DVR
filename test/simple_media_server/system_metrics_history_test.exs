defmodule SimpleMediaServer.SystemMetricsHistoryTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.SystemMetricsHistory

  test "builds compact sample with CPU, RAM, network rates and disks" do
    previous = %{
      unixMs: 1_000,
      cpuTotal: 100,
      cpuBusy: 25,
      rxBytes: 1_000,
      txBytes: 2_000
    }

    snapshot = %{
      collectedAt: "1970-01-01T00:00:03Z",
      cpu: %{logicalCores: 4, aggregate: %{total: 200, busy: 50}},
      ingestProfile: %{
        logicalCores: 4,
        summary: %{
          totalCpuPercent: 200.0,
          runningStreams: 10,
          sampledCpuStreams: 8,
          nativeThreadStreams: 7,
          processStreams: 1,
          unknownCpuStreams: 2
        }
      },
      memory: %{usedBytes: 250, totalBytes: 1_000, beamTotalBytes: 128},
      processes: %{summary: %{total: 12, threads: 34}},
      network: %{
        interfaces: [
          %{name: "lo", rxBytes: 10_000, txBytes: 10_000},
          %{name: "eth0", rxBytes: 2_000, txBytes: 3_000}
        ]
      },
      disks: [
        %{path: "/", usedBytes: 10, totalBytes: 100},
        %{path: "/var/dvr", usedBytes: 25, totalBytes: 100}
      ]
    }

    sample = SystemMetricsHistory.sample_from_snapshot(snapshot, previous)

    assert sample.cpuPercent == 25.0
    assert sample.ingestCpuPercent == 50.0
    assert sample.ingestCpuCorePercent == 200.0
    assert sample.ingestRunningStreams == 10
    assert sample.ingestSampledCpuStreams == 8
    assert sample.ingestNativeThreadStreams == 7
    assert sample.ingestProcessStreams == 1
    assert sample.ingestUnknownCpuStreams == 2
    assert sample.memoryPercent == 25.0
    assert sample.beamMemoryBytes == 128
    assert sample.rxBytes == 2_000
    assert sample.txBytes == 3_000
    assert sample.rxBitsPerSecond == 4_000.0
    assert sample.txBitsPerSecond == 4_000.0
    assert sample.processCount == 12
    assert sample.threadCount == 34
    assert [
             %{path: "/", usedPercent: 10.0},
             %{path: "/var/dvr", usedPercent: 25.0}
           ] = sample.disks
    assert sample.rootDiskPercent == 10.0
    assert sample.dvrDiskPath == "/var/dvr"
    assert sample.dvrDiskPercent == 25.0
  end
end
