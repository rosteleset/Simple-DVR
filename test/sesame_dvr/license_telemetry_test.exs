defmodule SesameDvr.LicenseTelemetryTest do
  use ExUnit.Case, async: true

  alias SesameDvr.LicenseTelemetry

  test "builds aggregate runtime telemetry without stream secrets" do
    telemetry =
      LicenseTelemetry.snapshot(
        now: ~U[2026-05-06 09:00:00Z],
        version_info: %{
          appVersion: "0.1.0",
          buildId: "build-test",
          channel: "protected",
          protected: true,
          target: %{os: "linux", arch: "amd64"}
        },
        system_metrics:
          {:ok,
           %{
             host: %{hostname: "customer-host", uptimeSeconds: 1234},
             cpu: %{
               logicalCores: 8,
               aggregate: %{usagePercent: 12.5},
               loadAverage: %{oneMinute: 0.42}
             },
             memory: %{totalBytes: 8_589_934_592, usedBytes: 2_147_483_648},
             disks: [
               %{
                 path: "/var/dvr",
                 mount: "/var/dvr",
                 totalBytes: 1_099_511_627_776,
                 usedBytes: 274_877_906_944,
                 usedPercent: 25.0
               }
             ]
           }},
        streams:
          {:ok,
           [
             %{
               name: "cam-secret",
               source: "rtsp://user:pass@example.test/stream",
               authToken: "token-secret",
               enabled: true,
               runtimeDesired: true,
               running: true,
               restarting: false,
               effectiveIngestProducer: "ffmpeg_nif",
               onvifStatus: "on",
               archiveStatus: %{archiveFresh: true, activeWriting: true, reason: nil}
             },
             %{
               name: "cam-problem",
               source: "rtsp://admin:pass@example.test/stream",
               authToken: "another-secret",
               enabled: true,
               runtimeDesired: true,
               running: false,
               restarting: true,
               effectiveIngestProducer: "ffmpeg_nif",
               onvifStatus: "err",
               archiveStatus: %{
                 archiveFresh: false,
                 activeWriting: false,
                 reason: "archive_stale"
               }
             }
           ]}
      )

    assert telemetry["schema"] == "sesame-dvr-runtime-telemetry-v1"
    assert telemetry["collectedAt"] == "2026-05-06T09:00:00Z"
    assert telemetry["version"]["buildId"] == "build-test"
    assert telemetry["host"]["hostname"] == "customer-host"
    assert telemetry["system"]["cpu"]["usagePercent"] == 12.5
    assert telemetry["storage"]["disks"] |> hd() |> Map.get("path") == "/var/dvr"
    assert telemetry["streams"]["total"] == 2
    assert telemetry["streams"]["running"] == 1
    assert telemetry["streams"]["archiveWriting"] == 1
    assert telemetry["streams"]["archiveProblems"] == 1
    assert telemetry["streams"]["ingestProducers"] == %{"ffmpeg_nif" => 2}
    assert telemetry["streams"]["archiveProblemReasons"] == %{"archive_stale" => 1}

    encoded = Jason.encode!(telemetry)
    refute encoded =~ "rtsp://"
    refute encoded =~ "token-secret"
    refute encoded =~ "cam-secret"
  end
end
