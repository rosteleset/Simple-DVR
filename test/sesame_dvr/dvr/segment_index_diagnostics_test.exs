defmodule SesameDvr.DVR.SegmentIndexDiagnosticsTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.SegmentIndexDiagnostics

  setup do
    refresh_ms = Application.get_env(:sesame_dvr, :segment_index_refresh_ms)
    full_refresh_ms = Application.get_env(:sesame_dvr, :segment_index_full_refresh_ms)
    event_driven = Application.get_env(:sesame_dvr, :segment_index_event_driven)

    Application.put_env(:sesame_dvr, :segment_index_refresh_ms, 60_000)
    Application.put_env(:sesame_dvr, :segment_index_full_refresh_ms, 60_000)
    Application.put_env(:sesame_dvr, :segment_index_event_driven, false)

    root =
      Path.join(
        System.tmp_dir!(),
        "sms_segment_index_diagnostics_#{System.unique_integer([:positive])}"
      )

    camera = %Camera{
      name: "diag-cam-#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/diagnostics",
      retention_days: 1
    }

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cameras: [camera]
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    on_exit(fn ->
      restore_app_env(:segment_index_refresh_ms, refresh_ms)
      restore_app_env(:segment_index_full_refresh_ms, full_refresh_ms)
      restore_app_env(:segment_index_event_driven, event_driven)
      File.rm_rf(root)
    end)

    {:ok, config: config, camera: camera}
  end

  test "profiles running SegmentIndex processes", %{config: config, camera: camera} do
    write_segment(Config.segments_root(config), camera.name, ~N[2026-05-04 12:00:00])
    write_segment(Config.segments_root(config), camera.name, ~N[2026-05-04 12:00:04])

    start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 2)

    profile =
      SegmentIndexDiagnostics.profile(iterations: 1, range_seconds: 2, include_playlists: false)

    [camera_profile] = profile.cameras

    assert profile.schema == "sesame-dvr-segment-index-live-profile-v1"
    assert profile.summary.running == 1
    assert camera_profile.camera == camera.name
    assert camera_profile.running == true
    assert camera_profile.totalCount == 2
    assert camera_profile.operations.live_entries.ok == 1
    assert camera_profile.operations.entries_in_range.ok == 1
    assert camera_profile.operations.ranges.ok == 1
    assert camera_profile.operations.latest_entry.ok == 1
    refute Map.has_key?(camera_profile.operations, :archive_playlist)
  end

  test "does not require native resource for catalog storage mode", %{
    config: config,
    camera: camera
  } do
    root = Path.dirname(config.dvr_root)
    volume = %Volume{id: "default", root: root}

    config = %{
      config
      | dvr_root: root,
        storage: %Storage{
          mode: "single_volume",
          volumes: [volume],
          write_policy: %WritePolicy{type: "single", volume_id: "default"}
        }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    pid = start_supervised!({SegmentIndex, camera})
    assert :sys.get_state(pid).catalog_storage_mode == true

    profile = SegmentIndexDiagnostics.profile(iterations: 1, include_playlists: false)
    [camera_profile] = profile.cameras

    assert camera_profile.catalogStorageMode == true
    assert camera_profile.nativeResource == false
    assert camera_profile.nativeResourceExpected == false
    assert camera_profile.nativeResourceMissing == false
    assert profile.summary.nativeResourceExpected == 0
    assert profile.summary.nativeResourceMissing == 0
    assert profile.summary.allNativeResource == true
  end

  defp write_segment(dvr_root, camera_name, naive) do
    day_dir = [pad(naive.year, 4), pad(naive.month), pad(naive.day)]
    hour = naive.hour |> Integer.to_string() |> String.pad_leading(2, "0")
    dir = Path.join([dvr_root, camera_name | day_dir] ++ [hour])
    File.mkdir_p!(dir)

    path = Path.join(dir, "#{unix_ms!(naive)}.fmp4")
    File.write!(path, valid_fmp4())
    path
  end

  defp unix_ms!(%NaiveDateTime{} = naive) do
    naive
    |> DateTime.from_naive!("Etc/UTC")
    |> DateTime.to_unix(:millisecond)
  end

  defp pad(value, width \\ 2) do
    value
    |> Integer.to_string()
    |> String.pad_leading(width, "0")
  end

  defp valid_fmp4 do
    [
      box("ftyp", "isom"),
      box("moov", "metadata"),
      box("styp", "msdh"),
      box("moof", box("traf", box("tfdt", <<1, 0, 0, 0, 123::64>>))),
      box("mdat", "media")
    ]
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end

  defp wait_for_total_count(camera_name, expected_count, attempts \\ 40)

  defp wait_for_total_count(_camera_name, _expected_count, 0) do
    flunk("segment index did not reach expected count in time")
  end

  defp wait_for_total_count(camera_name, expected_count, attempts) do
    snapshot = SegmentIndex.live_entries(camera_name, 0)

    if snapshot.total_count == expected_count do
      :ok
    else
      Process.sleep(25)
      wait_for_total_count(camera_name, expected_count, attempts - 1)
    end
  end

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)
end
