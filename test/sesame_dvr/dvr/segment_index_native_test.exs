defmodule SesameDvr.DVR.SegmentIndexNativeTest do
  use ExUnit.Case, async: false

  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Native.FFmpegIngest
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

  test "native core range builder does not require loaded license guard" do
    if SegmentIndex.enabled?() do
      on_exit(fn ->
        if Process.whereis(SesameDvr.LicenseGuard) do
          SesameDvr.LicenseGuard.refresh()
        end
      end)

      if FFmpegIngest.license_api_available?() do
        assert :ok = FFmpegIngest.license_clear()
      end

      entries = [%{unix: 0}, %{unix: 10}, %{unix: 20}, %{unix: 30}]

      assert {:ok, [%{from: 0, duration: 40}]} =
               SegmentIndex.ranges_from_entries(entries, 4.0)

      if FFmpegIngest.license_api_available?() do
        assert {:error, _reason} = FFmpegIngest.segment_index_ranges_from_entries(entries, 4.0)
      end
    else
      assert true
    end
  end

  test "native core relative entry parser does not require loaded license guard" do
    if SegmentIndex.enabled?() do
      on_exit(fn ->
        if Process.whereis(SesameDvr.LicenseGuard) do
          SesameDvr.LicenseGuard.refresh()
        end
      end)

      if FFmpegIngest.license_api_available?() do
        assert :ok = FFmpegIngest.license_clear()
      end

      unix_ms = 1_777_896_062_123

      assert {:ok, hls} =
               SegmentIndex.entry_from_relative("2026-05-04/12/20260504_120102.m4s")

      assert hls.layout == :hls_fmp4_m4s
      assert hls.hour_key == "2026-05-04/12"

      assert {:ok, archive} =
               SegmentIndex.entry_from_relative("2026/05/04/12/#{unix_ms}.fmp4")

      assert archive.layout == :archive_fmp4
      assert archive.unix == div(unix_ms, 1_000)
      assert archive.unix_ms == unix_ms
      assert archive.hour_key == "2026/05/04/12"
    else
      assert true
    end
  end

  test "native core segment filename parser does not require loaded license guard" do
    if SegmentIndex.enabled?() do
      on_exit(fn ->
        if Process.whereis(SesameDvr.LicenseGuard) do
          SesameDvr.LicenseGuard.refresh()
        end
      end)

      if FFmpegIngest.license_api_available?() do
        assert :ok = FFmpegIngest.license_clear()
      end

      assert SegmentIndex.parse_segment_filename("1777896062123.fmp4") ==
               {:ok, 1_777_896_062}

      assert {:ok, unix} = SegmentIndex.parse_segment_filename("20260504_120102.m4s")
      assert is_integer(unix)
      assert SegmentIndex.parse_segment_filename("bad.txt") == {:error, :bad_filename}
    else
      assert true
    end
  end

  test "native core path parser does not require loaded license guard" do
    if SegmentIndex.enabled?() do
      on_exit(fn ->
        if Process.whereis(SesameDvr.LicenseGuard) do
          SesameDvr.LicenseGuard.refresh()
        end
      end)

      if FFmpegIngest.license_api_available?() do
        assert :ok = FFmpegIngest.license_clear()
      end

      root =
        Path.join(
          System.tmp_dir!(),
          "segment_index_core_path_#{System.unique_integer([:positive])}"
        )

      on_exit(fn -> File.rm_rf(root) end)

      camera_path = Path.join(root, "cam1")
      full_path = Path.join(camera_path, "2026-05-04/12/20260504_120102.m4s")

      File.mkdir_p!(Path.dirname(full_path))
      File.write!(full_path, "segment")

      assert {:ok, entry} = SegmentIndex.entry_from_path(camera_path, full_path)
      assert entry.layout == :hls_fmp4_m4s
      assert entry.relative == "2026-05-04/12/20260504_120102.m4s"

      if FFmpegIngest.license_api_available?() do
        assert {:error, _reason} =
                 FFmpegIngest.segment_index_entry_from_path(camera_path, full_path)
      end
    else
      assert true
    end
  end
end
