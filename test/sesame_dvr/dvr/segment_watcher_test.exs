defmodule SesameDvr.DVR.SegmentWatcherTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.DVR.SegmentWatcher

  test "is disabled for catalog storage mode" do
    assert SegmentWatcher.enabled_for_config?(%Config{}) == true
    assert SegmentWatcher.enabled_for_config?(%Config{storage: %Storage{}}) == false
  end

  test "routes segment events from DVR root to camera name" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/cam1/2026-04-28/07/2026-04-28T07-00-04.m4s"

    assert SegmentWatcher.route_segment_event(dvr_root, path, [:modified, :closed]) ==
             {:ok, "cam1", path}
  end

  test "ignores early segment create and modify events" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/cam1/2026-04-28/07/2026-04-28T07-00-04.m4s"

    assert SegmentWatcher.route_segment_event(dvr_root, path, [:created]) == :ignore
    assert SegmentWatcher.route_segment_event(dvr_root, path, [:modified]) == :ignore
  end

  test "accepts moved-to segment events" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/abon-1/2026-04-28/07/2026-04-28T07-00-04.m4s"

    assert SegmentWatcher.route_segment_event(dvr_root, path, [:moved_from, :moved_to]) ==
             {:ok, "abon-1", path}
  end

  test "ignores archive fmp4 segment events because producers index them directly" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/cam1/2026/04/28/07/1777363204000.fmp4"

    assert SegmentWatcher.route_segment_event(dvr_root, path, [:closed]) == :ignore
  end

  test "ignores archive fmp4 segment events for renamed camera paths" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/af.50let109_1-domofon-p1/2026/04/28/07/1777363204000.fmp4"

    assert SegmentWatcher.route_segment_event(dvr_root, path, [:moved_to]) == :ignore
  end

  test "ignores removed ffmpeg ingest staging segment events" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/_ingest/cam1/2026-04-28/07/20260428_070004.m4s"

    assert SegmentWatcher.route_segment_event(dvr_root, path, [:closed]) == :ignore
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

  test "routes hour directory creation events" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/cam1/2026-04-28/09"

    assert SegmentWatcher.route_file_event(dvr_root, path, [:created, :isdir]) ==
             {:hour_dir, "cam1", "2026-04-28/09"}
  end

  test "routes archive fmp4 hour directory creation events" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/cam1/2026/04/28/09"

    assert SegmentWatcher.route_file_event(dvr_root, path, [:created, :isdir]) ==
             {:hour_dir, "cam1", "2026/04/28/09"}
  end

  test "ignores camera directory creation events" do
    dvr_root = "/var/dvr/segments"
    path = "/var/dvr/segments/cam1"

    assert SegmentWatcher.route_file_event(dvr_root, path, [:created, :isdir]) == :ignore
  end
end
