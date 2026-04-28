defmodule SimpleMediaServer.DVR.StorageLayoutTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.DVR.Timestamps

  test "recognizes legacy ffmpeg media-only m4s segments" do
    assert {:ok, entry} =
             StorageLayout.segment_entry_from_relative("2024-02-28/10/20240228_101530.m4s")

    assert entry.layout == :legacy_m4s
    assert entry.relative == "2024-02-28/10/20240228_101530.m4s"
    assert entry.hour_key == "2024-02-28/10"
    assert StorageLayout.self_initializing?(entry) == false
  end

  test "recognizes EMS-lite self-initializing fmp4 segments" do
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, entry} =
             StorageLayout.segment_entry_from_relative("2024/06/15/14/#{unix_ms}.fmp4")

    assert entry.layout == :ems_lite_fmp4
    assert entry.unix == div(unix_ms, 1_000)
    assert entry.unix_ms == unix_ms
    assert entry.hour_key == "2024/06/15/14"
    assert StorageLayout.self_initializing?(entry) == true
  end

  test "timestamps parse EMS-lite unix millisecond segment filenames" do
    unix_ms = 1_718_461_800_123
    assert Timestamps.parse_segment_filename("#{unix_ms}.fmp4") == {:ok, 1_718_461_800}
  end

  test "builds EMS-lite relative path from unix seconds" do
    unix = DateTime.to_unix(~U[2024-06-15 14:30:00Z])

    assert StorageLayout.ems_lite_relative_for_unix(unix) ==
             {:ok, "2024/06/15/14/#{unix * 1_000}.fmp4"}
  end
end
