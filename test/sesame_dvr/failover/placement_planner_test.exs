defmodule SesameDvr.Failover.PlacementPlannerTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Failover.PlacementPlanner

  test "places backup stream on a node with enough storage outside the master host" do
    payload = %{
      nodes: [
        %{
          nodeId: "master-a",
          physicalHost: "host-a",
          storageWritableBytes: 10_000_000,
          cpuCores: 4
        },
        %{
          nodeId: "backup-same-host",
          physicalHost: "host-a",
          storageWritableBytes: 1_000_000_000,
          cpuCores: 4
        },
        %{
          nodeId: "backup-b",
          physicalHost: "host-b",
          storageWritableBytes: 10_000_000,
          cpuCores: 4
        }
      ],
      streams: [
        %{
          streamName: "cam1",
          masterNodeId: "master-a",
          bitrateBytesPerSec: 100_000,
          maxCoveredDowntimeSec: 60,
          safetyFactor: 1.0
        }
      ]
    }

    assert {:ok, plan} = PlacementPlanner.plan(payload, config: %Config{})

    assert [%{backupNodeId: "backup-b", requiredBackupBytes: 6_000_000, status: "assigned"}] =
             plan.assignments
  end

  test "reports storage and single-node-failure overload warnings" do
    payload = %{
      nodes: [
        %{nodeId: "master-a", physicalHost: "host-a", storageWritableBytes: 10_000_000},
        %{
          nodeId: "backup-b",
          physicalHost: "host-b",
          storageWritableBytes: 1_000_000,
          maxIngestCount: 1,
          activeIngestCount: 1
        }
      ],
      streams: [
        %{
          streamName: "cam1",
          masterNodeId: "master-a",
          bitrateBytesPerSec: 100_000,
          maxCoveredDowntimeSec: 60,
          safetyFactor: 1.0
        }
      ]
    }

    assert {:ok, plan} = PlacementPlanner.plan(payload, config: %Config{})
    assert [%{backupNodeId: "backup-b", status: "assigned_with_warnings"}] = plan.assignments

    warning_codes = Enum.map(plan.warnings, & &1.code)
    assert "insufficient_storage" in warning_codes
    assert "single_node_failure_storage_overload" in warning_codes
    assert "single_node_failure_ingest_overload" in warning_codes
  end

  test "can dry-run applying local patches" do
    payload = %{
      targetNodeId: "node-a",
      dryRun: true,
      patches: [
        %{
          nodeId: "node-a",
          operation: "updateStream",
          streamName: "cam1",
          patch: %{failover: %{mode: "master"}}
        },
        %{
          nodeId: "node-b",
          operation: "updateStream",
          streamName: "cam1-backup",
          patch: %{failover: %{mode: "backup"}}
        }
      ]
    }

    assert {:ok, result} = PlacementPlanner.apply(payload, config: %Config{})
    assert result.applied == 1
    assert result.skipped == 1
    assert result.failed == 0
  end
end
