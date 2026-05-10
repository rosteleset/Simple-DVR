defmodule SesameDvr.Storage.HourIndexTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Storage.HourIndex

  test "builds and persists an hour index for archive fMP4 segments" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment-1")
    File.write!(Path.join(hour_path, "#{second_ms}.fmp4"), "segment-2")

    assert {:ok, index} = HourIndex.rebuild("cam1", hour_key, hour_path, segment_duration: 4)
    assert File.regular?(Path.join(hour_path, ".hour_index.term"))
    assert index.camera == "cam1"
    assert index.hour_key == hour_key
    assert index.layout == :archive_fmp4
    assert index.summary.count == 2
    assert index.summary.from_unix_ms == first_ms
    assert index.summary.to_unix_ms == second_ms
    assert Enum.map(index.segments, & &1.filename) == ["#{first_ms}.fmp4", "#{second_ms}.fmp4"]

    assert {:ok, loaded} = HourIndex.load(hour_path)
    assert loaded.segments == index.segments

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "rebuilds stale index when hour folder content changes" do
    root = tmp_dir()
    hour_key = "2026/05/09/13"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 13:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment-1")

    assert {:ok, first_index} = HourIndex.ensure("cam1", hour_key, hour_path)
    assert first_index.summary.count == 1

    File.write!(Path.join(hour_path, "#{second_ms}.fmp4"), "segment-2")

    assert {:ok, rebuilt_index} = HourIndex.ensure("cam1", hour_key, hour_path)
    assert rebuilt_index.summary.count == 2

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "upserts exact metadata for a committed archive fMP4 segment" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 14:00:00Z], :millisecond)
    filename = "#{unix_ms}.fmp4"
    File.write!(Path.join(hour_path, filename), "segment")

    assert {:ok, index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{
                 filename: filename,
                 unix_ms: unix_ms,
                 duration: 4.125,
                 duration_exact: true,
                 codecs: %{video: "h264"},
                 source_timing: %{dts: 1000},
                 debug: %{writer: "test"}
               },
               segment_duration: 4
             )

    assert [
             %{
               filename: ^filename,
               duration: 4.125,
               duration_exact: true,
               codecs: %{video: "h264"},
               source_timing: %{dts: 1000},
               debug: %{writer: "test"},
               size: 7
             }
           ] = index.segments

    assert {:ok, loaded} = HourIndex.load(hour_path)
    assert loaded.segments == index.segments

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "converts legacy entries into the new hour index term shape" do
    assert index =
             HourIndex.from_legacy_entries("cam1", "2026-05-09/12", [
               %{
                 layout: :hls_fmp4_m4s,
                 relative: "2026-05-09/12/20260509_120000.m4s",
                 hour_key: "2026-05-09/12",
                 unix: 1_746_792_000,
                 duration: 4.0,
                 duration_exact: true,
                 size: 512
               },
               %{
                 layout: :hls_fmp4_m4s,
                 relative: "2026-05-09/13/20260509_130000.m4s",
                 hour_key: "2026-05-09/13",
                 unix: 1_746_795_600
               }
             ])

    assert index.layout == :hls_fmp4_m4s
    assert index.summary.count == 1

    assert [%{filename: "20260509_120000.m4s", size: 512, duration_exact: true}] =
             index.segments
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_hour_index_#{System.unique_integer([:positive])}")
  end
end
