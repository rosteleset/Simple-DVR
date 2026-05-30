defmodule SesameDvr.Failover.HealthTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Failover.Health

  test "reports healthy online state for a running stream with a fresh archive segment" do
    now_unix = System.system_time(:second)

    %{camera: camera, config: config} =
      configure_camera(segment_unix: now_unix, running: true, enabled: true)

    snapshot = Health.snapshot(config, camera)

    assert snapshot.recordingState == "recording"
    assert snapshot.liveState == "online"
    assert snapshot.archiveWritable == true
    assert snapshot.storageWritable == true
    assert snapshot.lastSegmentUnixMs == now_unix * 1_000
    assert snapshot.lastSegmentAgeSec in 0..2
    refute Map.has_key?(snapshot, :currentError)
  end

  test "reports degraded state when archive segments are stale" do
    now_unix = System.system_time(:second)

    %{camera: camera, config: config} =
      configure_camera(
        segment_unix: now_unix - 600,
        running: true,
        enabled: true,
        archive_stale_restart_after_seconds: 60
      )

    snapshot = Health.snapshot(config, camera)

    assert snapshot.recordingState == "recording"
    assert snapshot.liveState == "degraded"
    assert snapshot.currentError == "archive_stale"
    assert snapshot.lastSegmentAgeSec >= 600
  end

  test "reports offline state for a disabled standby stream" do
    %{camera: camera, config: config} = configure_camera(enabled: false, running: false)

    snapshot = Health.snapshot(config, camera)

    assert snapshot.recordingState == "stopped"
    assert snapshot.liveState == "offline"
    assert snapshot.runtimeDesired == false
    assert snapshot.currentError == "ingest_not_running"
  end

  test "reports starting/error state when runtime is desired but ingest is not running" do
    %{camera: camera, config: config} = configure_camera(enabled: true, running: false)

    snapshot = Health.snapshot(config, camera)

    assert snapshot.recordingState == "starting"
    assert snapshot.liveState == "offline"
    assert snapshot.runtimeDesired == true
    assert snapshot.currentError == "ingest_not_running"
  end

  defp configure_camera(opts) do
    name = "health-cam-#{System.unique_integer([:positive])}"
    old_config = Store.get()
    dvr_root = Path.join(System.tmp_dir!(), "sesame_health_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dvr_root)

    camera = %Camera{
      name: name,
      source: "rtsp://example.invalid/#{name}",
      enabled: Keyword.get(opts, :enabled, true),
      retention_days: 1
    }

    config = %Config{
      dvr_root: dvr_root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      archive_stale_restart_after_seconds:
        Keyword.get(opts, :archive_stale_restart_after_seconds, 300),
      cameras: [camera]
    }

    :sys.replace_state(Store, fn _state -> config end)

    pid =
      case Keyword.fetch(opts, :segment_unix) do
        {:ok, unix} ->
          write_fmp4(Config.segments_root(config), camera.name, relative_for_unix(unix), 100)
          pid = start_supervised!({SegmentIndex, camera})
          wait_for_latest(camera.name, unix)
          pid

        :error ->
          nil
      end

    if Keyword.get(opts, :running, false) do
      RuntimeState.put_status(camera.name, %{
        running: true,
        ffmpeg_started_at_unix: System.system_time(:second) - 10
      })
    else
      RuntimeState.clear_status(camera.name)
    end

    on_exit(fn ->
      RuntimeState.clear(camera.name)
      RuntimeState.clear_status(camera.name)

      if is_pid(pid) and Process.alive?(pid) do
        GenServer.stop(pid)
      end

      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf!(dvr_root)
    end)

    %{camera: camera, config: config}
  end

  defp relative_for_unix(unix) do
    unix
    |> DateTime.from_unix!()
    |> then(fn dt ->
      [
        pad(dt.year, 4),
        pad(dt.month, 2),
        pad(dt.day, 2),
        pad(dt.hour, 2),
        "#{unix * 1_000}.fmp4"
      ]
    end)
    |> Path.join()
  end

  defp pad(value, count), do: value |> Integer.to_string() |> String.pad_leading(count, "0")

  defp wait_for_latest(camera_name, unix, attempts \\ 50)

  defp wait_for_latest(_camera_name, _unix, 0), do: flunk("latest segment did not reach index")

  defp wait_for_latest(camera_name, unix, attempts) do
    case SegmentIndex.latest_entry(camera_name) do
      %{unix: ^unix} ->
        :ok

      _other ->
        Process.sleep(20)
        wait_for_latest(camera_name, unix, attempts - 1)
    end
  end

  defp write_fmp4(segments_root, camera_name, relative, base_decode_time) do
    path = Path.join([segments_root, camera_name, relative])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, fmp4_body(base_decode_time))
    :ok
  end

  defp fmp4_body(base_decode_time) do
    ftyp = box("ftyp", "isom")
    moov = box("moov", "metadata")
    styp = box("styp", "msdh")

    moof =
      box(
        "moof",
        box("mfhd", <<0, 0, 0, 0, 1::32>>) <>
          box("traf", box("tfdt", <<1, 0, 0, 0, base_decode_time::64>>))
      )

    mdat = box("mdat", "media")
    IO.iodata_to_binary([ftyp, moov, styp, moof, mdat])
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end
end
