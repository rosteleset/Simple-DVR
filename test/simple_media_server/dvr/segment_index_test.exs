defmodule SimpleMediaServer.DVR.SegmentIndexTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.DVR.Timestamps

  setup do
    refresh_ms = Application.get_env(:simple_media_server, :segment_index_refresh_ms)
    full_refresh_ms = Application.get_env(:simple_media_server, :segment_index_full_refresh_ms)

    Application.put_env(:simple_media_server, :segment_index_refresh_ms, 50)
    Application.put_env(:simple_media_server, :segment_index_full_refresh_ms, 120)

    dvr_root =
      Path.join(System.tmp_dir!(), "sms_segment_index_#{System.unique_integer([:positive])}")

    camera_name = "cam#{System.unique_integer([:positive])}"

    camera = %Camera{
      name: camera_name,
      source: "rtsp://example.invalid/stream",
      retention_days: 1
    }

    config = %Config{
      dvr_root: dvr_root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera]
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    on_exit(fn ->
      restore_app_env(:segment_index_refresh_ms, refresh_ms)
      restore_app_env(:segment_index_full_refresh_ms, full_refresh_ms)
      File.rm_rf!(dvr_root)
    end)

    {:ok, dvr_root: dvr_root, camera: camera}
  end

  test "picks up new segments from the active hour without a full rescan", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    current_hour = local_hour_dir(0)

    write_segment(dvr_root, camera.name, current_hour, 0)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 1)

    write_segment(dvr_root, camera.name, current_hour, 4)
    wait_for_total_count(camera.name, 2)

    latest_entry = SegmentIndex.latest_entry(camera.name)

    assert latest_entry.relative =~ "/#{segment_filename(current_hour, 4)}"

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "drops deleted historical segments on the periodic full refresh", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    historical_hour = local_hour_dir(-3 * 3_600)
    current_hour = local_hour_dir(0)

    historical_path = write_segment(dvr_root, camera.name, historical_hour, 0)
    write_segment(dvr_root, camera.name, current_hour, 0)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 2)

    File.rm!(historical_path)
    wait_for_total_count(camera.name, 1, 80)

    snapshot = SegmentIndex.snapshot(camera.name)

    assert Enum.all?(snapshot.entries, fn entry ->
             not String.ends_with?(entry.relative, Path.basename(historical_path))
           end)

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "serves targeted live and range queries without exposing the full snapshot", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    previous_hour = local_hour_dir(-3_600)
    current_hour = local_hour_dir(0)

    write_segment(dvr_root, camera.name, previous_hour, 0)
    current_a = write_segment(dvr_root, camera.name, current_hour, 0)
    current_b = write_segment(dvr_root, camera.name, current_hour, 4)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 3)

    live_snapshot = SegmentIndex.live_entries(camera.name, 2)

    assert live_snapshot.total_count == 3

    assert Enum.map(live_snapshot.entries, &Path.basename(&1.relative)) == [
             Path.basename(current_a),
             Path.basename(current_b)
           ]

    {:ok, start_unix} = Timestamps.parse_segment_filename(Path.basename(current_a))
    {:ok, end_unix} = Timestamps.parse_segment_filename(Path.basename(current_b))

    assert Enum.map(
             SegmentIndex.entries_in_range(camera.name, start_unix, end_unix),
             &Path.basename(&1.relative)
           ) == [
             Path.basename(current_a),
             Path.basename(current_b)
           ]

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  defp wait_for_total_count(camera_name, expected_count, attempts \\ 40)

  defp wait_for_total_count(_camera_name, _expected_count, 0) do
    flunk("segment index did not reach expected count in time")
  end

  defp wait_for_total_count(camera_name, expected_count, attempts) do
    snapshot = SegmentIndex.snapshot(camera_name)

    if snapshot.total_count == expected_count do
      :ok
    else
      Process.sleep(25)
      wait_for_total_count(camera_name, expected_count, attempts - 1)
    end
  end

  defp local_hour_dir(offset_seconds) do
    NaiveDateTime.local_now()
    |> NaiveDateTime.add(offset_seconds, :second)
    |> NaiveDateTime.truncate(:second)
  end

  defp write_segment(dvr_root, camera_name, naive, second_offset) do
    segment_time = NaiveDateTime.add(naive, second_offset, :second)
    day_dir = Date.to_iso8601(NaiveDateTime.to_date(segment_time))
    hour_dir = segment_time.hour |> Integer.to_string() |> String.pad_leading(2, "0")
    segment_dir = Path.join([dvr_root, camera_name, day_dir, hour_dir])

    File.mkdir_p!(segment_dir)

    segment_path = Path.join(segment_dir, segment_filename(segment_time, 0))
    File.write!(segment_path, "segment")
    segment_path
  end

  defp segment_filename(naive, second_offset) do
    segment_time = NaiveDateTime.add(naive, second_offset, :second)
    date = pad(segment_time.year, 4) <> pad(segment_time.month) <> pad(segment_time.day)
    time = pad(segment_time.hour) <> pad(segment_time.minute) <> pad(segment_time.second)
    "#{date}_#{time}.m4s"
  end

  defp pad(value, size \\ 2) do
    value
    |> Integer.to_string()
    |> String.pad_leading(size, "0")
  end

  defp restore_app_env(key, nil), do: Application.delete_env(:simple_media_server, key)
  defp restore_app_env(key, value), do: Application.put_env(:simple_media_server, key, value)
end
