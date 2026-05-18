defmodule SesameDvr.DVR.TimestampsTest do
  use ExUnit.Case, async: true

  alias SesameDvr.DVR.Timestamps

  test "parses archive fmp4 segment filenames" do
    assert Timestamps.parse_segment_filename("1777896062123.fmp4") == {:ok, 1_777_896_062}
    assert Timestamps.parse_segment_filename_unix_ms("1777896062123.fmp4") == {:ok, 1_777_896_062_123}
  end

  test "rejects legacy m4s segment filenames" do
    assert Timestamps.parse_segment_filename("20240228_101530.m4s") == {:error, :bad_filename}
    assert Timestamps.parse_segment_filename_unix_ms("20240228_101530_00042.m4s") == {:error, :bad_filename}
  end

  test "parses iso8601 datetimes with offsets" do
    assert {:ok, unix} = Timestamps.parse_request_time("2024-02-28T10:15:30Z")
    assert unix == DateTime.to_unix(~U[2024-02-28 10:15:30Z])
  end

  test "builds preview key from utc path parts" do
    assert {:ok, preview_parts} = Timestamps.preview_local_from_utc_parts(2024, 2, 28, 10, 15, 0)
    assert String.match?(preview_parts.minute_key, ~r/^\d{8}_\d{4}$/)
    assert String.match?(preview_parts.day_dir, ~r/^\d{4}-\d{2}-\d{2}$/)
  end
end
