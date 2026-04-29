defmodule SimpleMediaServer.Config.WriterTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Writer

  test "serializes Membrane H265 repeat parameter set flags" do
    config = %Config{
      preview_enabled: false,
      preview_min_interval_ms: 45_000,
      membrane_storage: "blackhole",
      membrane_h265_repeat_parameter_sets: false,
      cameras: [
        %Camera{
          name: "cam1",
          source: "rtsp://example.invalid/stream",
          membrane_storage: "archive",
          membrane_h265_repeat_parameter_sets: true
        },
        %Camera{name: "cam2", source: "rtsp://example.invalid/stream2"}
      ]
    }

    encoded = Writer.to_map(config)

    assert encoded["membraneH265RepeatParameterSets"] == false
    assert encoded["membraneStorage"] == "blackhole"
    assert encoded["previewEnabled"] == false
    assert encoded["previewMinIntervalMs"] == 45_000
    assert Enum.at(encoded["cameras"], 0)["membraneStorage"] == "archive"
    assert Enum.at(encoded["cameras"], 0)["membraneH265RepeatParameterSets"] == true
    refute Map.has_key?(Enum.at(encoded["cameras"], 1), "membraneStorage")
    refute Map.has_key?(Enum.at(encoded["cameras"], 1), "membraneH265RepeatParameterSets")
  end
end
