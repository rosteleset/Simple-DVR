defmodule SesameDvr.Config.WriterTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.OnvifDevice
  alias SesameDvr.Config.Writer

  test "serializes supported ingest settings without experimental membrane fields" do
    config = %Config{
      management_token_hash: "pbkdf2_sha256$1$c2FsdA$dmFsdWU",
      preview_enabled: false,
      preview_jpeg_enabled: true,
      preview_min_interval_ms: 45_000,
      ffprobe_max_concurrency: 4,
      onvif_event_pull_interval_ms: 7_000,
      ingest_producer: "ffmpeg_nif",
      onvif_devices: [
        %OnvifDevice{
          id: "onvif1",
          name: "Gate",
          host: "10.0.0.10",
          port: 8899,
          username: "admin",
          password: "secret",
          manufacturer: "Acme",
          model: "Door",
          capabilities: %{"media" => %{"available" => true}},
          capabilities_status: "ok",
          capabilities_checked_at: "2026-05-01T12:00:00Z",
          events_enabled: true,
          events_retention_days: 3,
          events_pull_interval_ms: 10_000,
          source_streams: ["cam1"]
        }
      ],
      cameras: [
        %Camera{
          name: "cam1",
          source: "rtsp://example.invalid/stream",
          ingest_producer: "ffmpeg"
        },
        %Camera{name: "cam2", source: "rtsp://example.invalid/stream2"}
      ]
    }

    encoded = Writer.to_map(config)
    global = Writer.global_to_map(config)

    assert encoded["ingestProducer"] == "ffmpeg_nif"
    assert encoded["managementTokenHash"] == "pbkdf2_sha256$1$c2FsdA$dmFsdWU"
    refute Map.has_key?(encoded, "rtmpPushEnabled")
    assert encoded["previewEnabled"] == false
    assert encoded["previewJpegEnabled"] == true
    assert encoded["previewMinIntervalMs"] == 45_000
    assert encoded["ffprobeMaxConcurrency"] == 4
    assert encoded["onvifEventPullIntervalMs"] == 7_000
    assert Enum.at(encoded["cameras"], 0)["ingestProducer"] == "ffmpeg"

    assert [
             %{
               "id" => "onvif1",
               "name" => "Gate",
               "host" => "10.0.0.10",
               "port" => 8899,
               "username" => "admin",
               "password" => "secret",
               "manufacturer" => "Acme",
               "model" => "Door",
               "capabilities" => %{"media" => %{"available" => true}},
               "capabilitiesStatus" => "ok",
               "capabilitiesCheckedAt" => "2026-05-01T12:00:00Z",
               "eventsEnabled" => true,
               "eventsRetentionDays" => 3,
               "eventsPullIntervalMs" => 10_000,
               "sourceStreams" => ["cam1"]
             }
           ] = encoded["onvifDevices"]

    refute Map.has_key?(global, "onvifDevices")
    refute Map.has_key?(global, "managementTokenHash")
    assert global["adminUiPasswordConfigured"] == true
    assert global["adminUiPasswordChangeRequired"] == true
    assert global["managementTokenConfigured"] == true
    assert global["managementTokenSource"] == "config"
    refute Map.has_key?(encoded, legacy_key("MirrorEnabled"))
    refute Map.has_key?(encoded, legacy_key("PruneMirroredLegacyEnabled"))
    refute Map.has_key?(encoded, legacy_key("PruneMirroredLegacyMinAgeSeconds"))
    refute Map.has_key?(Enum.at(encoded["cameras"], 0), legacy_key("MirrorEnabled"))
    refute Map.has_key?(Enum.at(encoded["cameras"], 1), "membraneStorage")
    refute Map.has_key?(Enum.at(encoded["cameras"], 1), "membraneH265RepeatParameterSets")
  end

  defp legacy_key(suffix), do: "ems" <> "Lite" <> suffix
end
