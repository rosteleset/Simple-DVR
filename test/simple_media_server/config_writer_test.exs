defmodule SimpleMediaServer.Config.WriterTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.OnvifDevice
  alias SimpleMediaServer.Config.Writer

  test "serializes supported ingest settings without experimental membrane fields" do
    config = %Config{
      preview_enabled: false,
      preview_jpeg_enabled: true,
      preview_min_interval_ms: 45_000,
      ffprobe_max_concurrency: 4,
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

    assert encoded["ingestProducer"] == "ffmpeg_nif"
    refute Map.has_key?(encoded, "rtmpPushEnabled")
    assert encoded["previewEnabled"] == false
    assert encoded["previewJpegEnabled"] == true
    assert encoded["previewMinIntervalMs"] == 45_000
    assert encoded["ffprobeMaxConcurrency"] == 4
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
               "sourceStreams" => ["cam1"]
             }
           ] = encoded["onvifDevices"]

    refute Map.has_key?(Writer.global_to_map(config), "onvifDevices")
    refute Map.has_key?(encoded, legacy_key("MirrorEnabled"))
    refute Map.has_key?(encoded, legacy_key("PruneMirroredLegacyEnabled"))
    refute Map.has_key?(encoded, legacy_key("PruneMirroredLegacyMinAgeSeconds"))
    refute Map.has_key?(Enum.at(encoded["cameras"], 0), legacy_key("MirrorEnabled"))
    refute Map.has_key?(Enum.at(encoded["cameras"], 1), "membraneStorage")
    refute Map.has_key?(Enum.at(encoded["cameras"], 1), "membraneH265RepeatParameterSets")
  end

  defp legacy_key(suffix), do: "ems" <> "Lite" <> suffix
end
