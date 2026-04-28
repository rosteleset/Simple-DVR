defmodule SimpleMediaServer.Ingest.Membrane.TrackFingerprintTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Ingest.Membrane.TrackFingerprint

  test "builds a stable normalized track fingerprint" do
    tracks = [
      %{type: :video, control_path: "b", rtpmap: %{encoding: "H264", clock_rate: 90_000}},
      %{type: :audio, control_path: "a", rtpmap: %{encoding: "mpeg4-generic", clock_rate: 16_000}}
    ]

    assert TrackFingerprint.build(tracks) == [
             {:audio, "MPEG4-GENERIC", 16_000, "a"},
             {:video, "H264", 90_000, "b"}
           ]
  end
end
