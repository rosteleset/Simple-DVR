defmodule SesameDvr.DVR.StorageLayoutTest do
  use ExUnit.Case, async: true

  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps

  test "rejects legacy HLS fMP4 media-only m4s segments" do
    assert StorageLayout.segment_entry_from_relative("2024-02-28/10/20240228_101530.m4s") ==
             :ignore
  end

  test "recognizes archive fMP4 self-initializing fmp4 segments" do
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, entry} =
             StorageLayout.segment_entry_from_relative("2024/06/15/14/#{unix_ms}.fmp4")

    assert entry.layout == :archive_fmp4
    assert entry.unix == div(unix_ms, 1_000)
    assert entry.unix_ms == unix_ms
    assert entry.hour_key == "2024/06/15/14"
    assert StorageLayout.self_initializing?(entry) == true
  end

  test "recognizes raw HLS passthrough ts segments" do
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, entry} =
             StorageLayout.segment_entry_from_relative("2024/06/15/14/#{unix_ms}.ts")

    assert entry.layout == :hls_passthrough
    assert entry.unix == div(unix_ms, 1_000)
    assert entry.unix_ms == unix_ms
    assert entry.hour_key == "2024/06/15/14"
    assert StorageLayout.self_initializing?(entry) == false
  end

  test "timestamps parse archive fMP4 unix millisecond segment filenames" do
    unix_ms = 1_718_461_800_123
    assert Timestamps.parse_segment_filename("#{unix_ms}.fmp4") == {:ok, 1_718_461_800}
  end

  test "builds archive fMP4 relative path from unix seconds" do
    unix = DateTime.to_unix(~U[2024-06-15 14:30:00Z])

    assert StorageLayout.archive_fmp4_relative_for_unix(unix) ==
             {:ok, "2024/06/15/14/#{unix * 1_000}.fmp4"}
  end

  test "builds archive fMP4 target parts from unix milliseconds" do
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00.123Z], :millisecond)

    assert StorageLayout.archive_fmp4_target_parts_for_unix_ms(unix_ms) ==
             {:ok,
              %{
                hour_key: "2024/06/15/14",
                filename: "#{unix_ms}.fmp4",
                relative: "2024/06/15/14/#{unix_ms}.fmp4"
              }}
  end

  test "builds HLS passthrough target parts from unix milliseconds" do
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00.123Z], :millisecond)

    assert StorageLayout.hls_passthrough_target_parts_for_unix_ms(unix_ms) ==
             {:ok,
              %{
                hour_key: "2024/06/15/14",
                filename: "#{unix_ms}.ts",
                relative: "2024/06/15/14/#{unix_ms}.ts"
              }}
  end
end
