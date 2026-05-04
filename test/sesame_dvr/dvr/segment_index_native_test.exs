defmodule SesameDvr.DVR.SegmentIndexNativeTest do
  use ExUnit.Case, async: true

  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Native.SegmentIndex

  test "native scan parses HLS fMP4 hour entries when NIF is available" do
    if SegmentIndex.enabled?() do
      root =
        Path.join(System.tmp_dir!(), "segment_index_native_#{System.unique_integer([:positive])}")

      camera_path = Path.join(root, "cam1")
      hour_key = "2026-05-04/12"
      hour_path = Path.join(camera_path, hour_key)
      filename = "20260504_120102.m4s"

      File.mkdir_p!(hour_path)
      File.write!(Path.join(hour_path, filename), "segment")

      assert {:ok, [entry]} = SegmentIndex.scan_hour_entries(camera_path, hour_key, hour_path)
      assert entry.layout == :hls_fmp4_m4s
      assert entry.relative == Path.join(hour_key, filename)
      assert entry.hour_key == hour_key
      assert {:ok, entry.unix} == Timestamps.parse_segment_filename(filename)
    else
      assert true
    end
  end
end
