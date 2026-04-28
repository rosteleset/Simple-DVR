defmodule SimpleMediaServer.DVR.SegmentWatcherTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.DVR.SegmentWatcher

  test "routes segment events from DVR root to camera name" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/cam1/2026-04-28/07/2026-04-28T07-00-04.m4s"

    assert SegmentWatcher.route_segment_event(dvr_root, path, [:modified]) ==
             {:ok, "cam1", path}
  end

  test "accepts moved-to segment events" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/abon-1/2026-04-28/07/2026-04-28T07-00-04.m4s"

    assert SegmentWatcher.route_segment_event(dvr_root, path, [:moved_from, :moved_to]) ==
             {:ok, "abon-1", path}
  end

  test "ignores delete-only and invalid segment events" do
    dvr_root = "/var/dvr/segments"

    assert SegmentWatcher.route_segment_event(
             dvr_root,
             "/var/dvr/segments/cam1/2026-04-28/07/2026-04-28T07-00-04.m4s",
             [:deleted]
           ) == :ignore

    assert SegmentWatcher.route_segment_event(
             dvr_root,
             "/var/dvr/segments/cam1/2026-04-28/07/index.m3u8",
             [:modified]
           ) == :ignore

    assert SegmentWatcher.route_segment_event(
             dvr_root,
             "/var/dvr/previews/cam1/2026-04-28/07/2026-04-28T07-00-04.m4s",
             [:modified]
           ) == :ignore
  end
end
