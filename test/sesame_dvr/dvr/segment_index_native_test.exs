defmodule SesameDvr.DVR.SegmentIndexNativeTest do
  use ExUnit.Case, async: false

  alias SesameDvr.DVR.RangeBuilder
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

  test "native core infers entry durations for playlist batch boundary" do
    entries = [%{unix: 0}, %{unix: 4}, %{unix: 20, duration: 6.5}, %{unix: 24}]

    if SegmentIndex.enabled?() do
      on_exit(fn ->
        if Process.whereis(SesameDvr.LicenseGuard) do
          SesameDvr.LicenseGuard.refresh()
        end
      end)

      if FFmpegIngest.license_api_available?() do
        assert :ok = FFmpegIngest.license_clear()
      end

      assert {:ok, [4.0, 4.0, 6.5, 4.0]} =
               SegmentIndex.infer_entry_durations(entries, 4.0)
    end

    assert Enum.map(RangeBuilder.with_inferred_durations(entries, 4.0), & &1.duration) ==
             [4.0, 4.0, 6.5, 4.0]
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
      assert SegmentIndex.parse_segment_filename("20260504_120102_00042.m4s") == {:ok, unix}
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

  test "native resource keeps compact entries and query views without license guard" do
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
          "segment_index_resource_#{System.unique_integer([:positive])}"
        )

      assert {:ok, resource} = SegmentIndex.new("cam1", root, 4.0)

      paths = [
        "2026-05-04/12/20260504_120102.m4s",
        "2026-05-04/12/20260504_120106.m4s",
        "2026-05-04/12/20260504_120110.m4s",
        "2026-05-04/13/20260504_130000.m4s"
      ]

      assert {:ok, 4} = SegmentIndex.apply_relative_paths(resource, paths)

      assert %{"entries" => live_entries, "totalCount" => 4} =
               SegmentIndex.live_entries(resource, 2)

      assert Enum.map(live_entries, & &1.relative) == Enum.drop(paths, 2)

      first_unix = hd(live_entries).unix
      assert {:ok, ranged_entries} = SegmentIndex.entries_in_range(resource, 0, first_unix)
      assert Enum.map(ranged_entries, & &1.relative) == Enum.take(paths, 3)

      init_ranges = [
        %{from: 0, to: first_unix - 1, init: "init-old.mp4"},
        %{from: first_unix, to: nil, init: "init-new.mp4"}
      ]

      assert {:ok, archive_playlist} =
               SegmentIndex.archive_playlist(resource, "cam1", init_ranges, 0, first_unix, 4.0)

      assert archive_playlist =~ "#EXT-X-PLAYLIST-TYPE:VOD\n"
      assert archive_playlist =~ "#EXT-X-MAP:URI=\"/dvr/cam1/init-old.mp4\""
      assert archive_playlist =~ "#EXT-X-DISCONTINUITY\n#EXT-X-MAP:URI=\"/dvr/cam1/init-new.mp4\""
      assert archive_playlist =~ "/dvr/cam1/#{Enum.at(paths, 2)}"
      assert String.ends_with?(archive_playlist, "#EXT-X-ENDLIST")

      assert {:ok, live_playlist} =
               SegmentIndex.live_playlist(resource, "cam1", init_ranges, 2, 4.0)

      assert live_playlist =~ "#EXT-X-MEDIA-SEQUENCE:2\n"
      assert live_playlist =~ "/dvr/cam1/#{Enum.at(paths, 2)}"
      assert live_playlist =~ "/dvr/cam1/#{Enum.at(paths, 3)}"
      refute live_playlist =~ "#EXT-X-ENDLIST"

      assert {:ok, ranges} = SegmentIndex.ranges(resource)
      assert [%{from: _first_from, duration: 12}, %{from: _second_from, duration: 4}] = ranges

      assert {:ok, latest} = SegmentIndex.latest(resource)
      assert latest.relative == List.last(paths)

      assert {:ok, exact_entry} = SegmentIndex.entry_from_relative(hd(paths))

      exact_entry =
        exact_entry
        |> Map.put(:duration, 3.5)
        |> Map.put(:duration_exact, true)

      assert {:ok, 1} = SegmentIndex.apply_entries(resource, [exact_entry])

      assert %{"entries" => exact_entries} = SegmentIndex.snapshot(resource)
      assert Enum.find(exact_entries, &(&1.relative == hd(paths))).duration == 3.5
      assert Enum.find(exact_entries, &(&1.relative == hd(paths))).duration_exact == true

      replacement = ["2026-05-04/12/20260504_120200.m4s"]
      assert {:ok, replacement_entry} = SegmentIndex.entry_from_relative(hd(replacement))

      replacement_entry =
        replacement_entry
        |> Map.put(:duration, 5.25)
        |> Map.put(:duration_exact, true)

      assert {:ok, 1} =
               SegmentIndex.replace_hour_entries(resource, "2026-05-04/12", [replacement_entry])

      assert %{
               "cameraName" => "cam1",
               "totalCount" => 2,
               "relativePathCount" => 2,
               "entries" => entries,
               "ranges" => ranges_after_replace,
               "latestEntry" => latest_after_replace
             } = SegmentIndex.snapshot(resource)

      assert Enum.map(entries, & &1.relative) == replacement ++ [List.last(paths)]
      assert hd(entries).duration == 5.25
      assert hd(entries).duration_exact == true
      assert latest_after_replace.relative == List.last(paths)

      assert {:ok, restored} = SegmentIndex.from_entries("cam1", root, 4.0, entries)
      assert SegmentIndex.ranges(restored) == {:ok, ranges_after_replace}
      assert {:ok, restored_latest} = SegmentIndex.latest(restored)
      assert restored_latest.relative == latest_after_replace.relative

      entries_with_init_id = Enum.map(entries, &Map.put(&1, :init_id, 7))

      assert {:ok, restored_with_init_id} =
               SegmentIndex.from_entries("cam1", root, 4.0, entries_with_init_id)

      assert %{"entries" => init_entries, "latestEntry" => latest_with_init_id} =
               SegmentIndex.snapshot(restored_with_init_id)

      assert Enum.all?(init_entries, &(&1.init_id == 7))
      assert latest_with_init_id.init_id == 7

      archive_entry = %{
        layout: :archive_fmp4,
        relative: "2026/05/04/12/1777896062123.fmp4",
        unix: 1_777_896_062,
        unix_ms: 1_777_896_062_123,
        hour_key: "2026/05/04/12"
      }

      assert {:ok, archive_resource} =
               SegmentIndex.from_entries("cam1", root, 4.0, [archive_entry])

      assert SegmentIndex.archive_playlist(
               archive_resource,
               "cam1",
               [],
               0,
               9_999_999_999,
               4.0
             ) == :unsupported
    else
      assert true
    end
  end
end
