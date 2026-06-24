defmodule SesameDvr.Ingest.SourceCandidatesTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Push
  alias SesameDvr.Config.Camera.SourceFallback
  alias SesameDvr.Ingest.SourceCandidates

  test "builds ordered candidates and camera views" do
    camera = %Camera{
      name: "cam1",
      source_type: "direct",
      source: "rtsp://primary.example.invalid/stream",
      fallback_sources: [
        %SourceFallback{
          id: "backup-rtsp",
          label: "Backup RTSP",
          source_type: "direct",
          source: "rtsp://backup.example.invalid/stream",
          switch_after_input_absent_sec: 12,
          switch_after_video_absent_sec: 18
        },
        %SourceFallback{
          source_type: "hls_passthrough",
          source: "https://backup.example.invalid/live.m3u8"
        },
        %SourceFallback{
          source_type: "udp_multicast_passthrough",
          source: "udp://@239.10.10.10:5000"
        },
        %SourceFallback{
          source_type: "push",
          source: "push://backup-push",
          push: %Push{publisher_kind: "external", stream_name: "backup-push"}
        }
      ]
    }

    assert [
             %{index: 0, role: :primary, source_type: "direct"},
             %{index: 1, role: :fallback, label: "Backup RTSP"},
             %{index: 2, role: :fallback, source_type: "hls_passthrough"},
             %{index: 3, role: :fallback, source_type: "udp_multicast_passthrough"},
             %{index: 4, role: :fallback, source_type: "push"}
           ] = SourceCandidates.candidates(camera)

    assert %{
             switchAfterInputAbsentSec: 12,
             switchAfterVideoAbsentSec: 18
           } = SourceCandidates.candidate_status(camera, 1)

    assert %{
             activeIndex: 2,
             activeRole: "fallback",
             activeLabel: "fallback 2",
             activeSourceType: "hls_passthrough",
             switchAfterInputAbsentSec: 10,
             switchAfterVideoAbsentSec: 20,
             candidateCount: 5
           } = SourceCandidates.candidate_status(camera, 2)

    assert %Camera{
             name: "cam1",
             source_type: "hls_passthrough",
             source: "https://backup.example.invalid/live.m3u8",
             push: nil,
             fallback_source: nil,
             fallback_sources: []
           } = SourceCandidates.camera_for_index(camera, 2)

    assert %Camera{
             source_type: "udp_multicast_passthrough",
             source: "udp://@239.10.10.10:5000",
             fallback_sources: []
           } = SourceCandidates.camera_for_index(camera, 3)

    assert %Camera{
             source_type: "push",
             source: "push://backup-push",
             push: %Push{stream_name: "backup-push"},
             fallback_sources: []
           } = SourceCandidates.camera_for_index(camera, 4)

    assert SourceCandidates.next_index(camera, 0) == 1
    assert SourceCandidates.next_index(camera, 4) == 4
    assert SourceCandidates.higher_priority_indices(4) == [0, 1, 2, 3]
  end

  test "ignores incomplete fallback candidates" do
    camera = %Camera{
      name: "cam1",
      source_type: "direct",
      source: "rtsp://primary.example.invalid/stream",
      fallback_sources: [
        %SourceFallback{source_type: "push", source: "push://missing-push", push: nil},
        %SourceFallback{source_type: "direct", source: nil}
      ]
    }

    assert [%{index: 0, role: :primary}] = SourceCandidates.candidates(camera)
    assert SourceCandidates.count(camera) == 1
  end
end
