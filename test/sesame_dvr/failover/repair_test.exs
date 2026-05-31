defmodule SesameDvr.Failover.RepairTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Failover.EventStore
  alias SesameDvr.Failover.Repair

  @first_unix DateTime.to_unix(~U[2024-02-28 10:00:00Z])
  @second_unix @first_unix + 4
  @first_ms @first_unix * 1_000
  @second_ms @second_unix * 1_000
  @first_relative "2024/02/28/10/#{@first_ms}.fmp4"
  @second_relative "2024/02/28/10/#{@second_ms}.fmp4"
  @first_hls_relative "2024/02/28/10/#{@first_ms}.mp4"
  @second_hls_relative "2024/02/28/10/#{@second_ms}.mp4"

  setup do
    dvr_root = Path.join(System.tmp_dir!(), "sesame_repair_#{System.unique_integer([:positive])}")
    camera_name = "cam1-#{System.unique_integer([:positive])}"

    camera = %Camera{
      name: camera_name,
      source: "rtsp://example.invalid/#{camera_name}",
      retention_days: 1,
      failover: %Failover{
        mode: "master",
        peer_url:
          "https://backup.example.invalid:8443/api/failover/streams/cam1-backup?token=viewer-token",
        repair_enabled: true,
        repair_lookback_hours: 1
      }
    }

    config = %Config{
      dvr_root: dvr_root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera]
    }

    :sys.replace_state(Store, fn _old_state -> config end)
    FFmpegLogStore.clear(camera.name)

    segments_root = Config.segments_root(config)
    write_fmp4(segments_root, camera.name, @first_relative, 100)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_entries(camera.name, 1)

    on_exit(fn ->
      if Process.alive?(pid), do: GenServer.stop(pid)
      FFmpegLogStore.clear(camera.name)
      File.rm_rf!(dvr_root)
    end)

    {:ok, camera: camera, config: config, segments_root: segments_root}
  end

  test "imports missing backup segments through the normal archive registration path", %{
    camera: camera,
    config: config,
    segments_root: segments_root
  } do
    remote_segments = [
      %{
        "unix" => @first_unix,
        "unixMs" => @first_ms,
        "duration" => 4.0,
        "relative" => @first_relative,
        "mediaUrl" => "/dvr/cam1-backup/#{@first_hls_relative}"
      },
      %{
        "unix" => @second_unix,
        "unixMs" => @second_ms,
        "duration" => 4.0,
        "relative" => @second_relative,
        "mediaUrl" => "/dvr/cam1-backup/#{@second_hls_relative}",
        "baseDecodeTime" => 200
      }
    ]

    download_fun = fn url ->
      assert url ==
               "https://backup.example.invalid:8443/dvr/cam1-backup/#{@second_hls_relative}?token=viewer-token"

      {:ok, fmp4_body(200)}
    end

    assert {:ok, summary} =
             Repair.run_once(camera,
               config: config,
               now_unix: @second_unix + 10,
               fetch_segments_fun: fn _peer, _from, _to -> {:ok, remote_segments} end,
               download_fun: download_fun
             )

    assert summary.remoteSegments == 2
    assert summary.missingSegments == 1
    assert summary.importedSegments == 1
    assert summary.failedSegments == 0

    imported_path = Path.join([segments_root, camera.name, @second_relative])
    assert File.exists?(imported_path)

    wait_for_entries(camera.name, 2)

    entries = SegmentIndex.entries_in_range(camera.name, @first_unix, @second_unix + 8)
    assert Enum.any?(entries, &(&1.relative == @second_relative))
    wait_for_stream_log(camera.name, "failover_repair_started")
    wait_for_stream_log(camera.name, "failover_repair_completed")
  end

  test "acknowledges repaired and already-covered backup ranges when cleanup is enabled", %{
    camera: camera,
    config: config
  } do
    camera = %{
      camera
      | failover: %{
          camera.failover
          | repair_delete_on_backup: true,
            repair_delete_grace_sec: 10
        }
    }

    remote_segments = [
      %{
        "unix" => @first_unix,
        "unixMs" => @first_ms,
        "duration" => 4.0,
        "relative" => @first_relative,
        "mediaUrl" => "/dvr/cam1-backup/#{@first_hls_relative}"
      },
      %{
        "unix" => @second_unix,
        "unixMs" => @second_ms,
        "duration" => 4.0,
        "relative" => @second_relative,
        "mediaUrl" => "/dvr/cam1-backup/#{@second_hls_relative}"
      }
    ]

    ack_requests =
      start_supervised!(Supervisor.child_spec({Agent, fn -> [] end}, id: :repair_ack_requests))

    assert {:ok, summary} =
             Repair.run_once(camera,
               config: %{config | cameras: [camera]},
               now_unix: @second_unix + 10,
               fetch_segments_fun: fn _peer, _from, _to -> {:ok, remote_segments} end,
               download_fun: fn _url -> {:ok, fmp4_body(200)} end,
               post_repair_ack_fun: fn peer, payload ->
                 Agent.update(ack_requests, &[{peer, payload} | &1])
                 :ok
               end
             )

    assert summary.importedSegments == 1
    assert summary.overlapSegments == 1
    assert summary.repairAckStatus == "accepted"
    assert summary.repairAckRanges == [%{from: @first_unix, to: @second_unix + 4}]

    assert [{peer, payload}] = Agent.get(ack_requests, &Enum.reverse/1)
    assert peer.stream_name == "cam1-backup"
    assert payload.deleteGraceSec == 10
    assert payload.ranges == [%{from: @first_unix, to: @second_unix + 4}]

    wait_for_stream_log(camera.name, "failover_repair_ack_accepted")
  end

  test "automatic repair keeps overlap-only hot buffer quiet", %{
    camera: camera,
    config: config
  } do
    parent = self()

    camera = %{
      camera
      | failover: %{
          camera.failover
          | repair_delete_on_backup: true,
            repair_delete_grace_sec: 10
        }
    }

    remote_segments = [
      %{
        "unix" => @first_unix,
        "unixMs" => @first_ms,
        "duration" => 4.0,
        "relative" => @first_relative,
        "mediaUrl" => "/dvr/cam1-backup/#{@first_hls_relative}"
      }
    ]

    assert {:ok, summary} =
             Repair.run_once(camera,
               auto: true,
               config: %{config | cameras: [camera]},
               now_unix: @second_unix + 40,
               fetch_segments_fun: fn _peer, _from, _to -> {:ok, remote_segments} end,
               download_fun: fn _url -> flunk("overlapping segment must not be downloaded") end,
               post_repair_ack_fun: fn _peer, payload ->
                 send(parent, {:repair_ack, payload})
                 :ok
               end
             )

    assert summary.remoteSegments == 1
    assert summary.missingSegments == 0
    assert summary.overlapSegments == 1
    assert summary.splitBrainSuspected == false
    assert summary.repairAckStatus == "skipped_overlap_only"

    refute_receive {:repair_ack, _payload}, 100

    logs = FFmpegLogStore.list(camera.name, 20)
    refute Enum.any?(logs, &(Map.get(&1, :event) == "failover_repair_started"))
    refute Enum.any?(logs, &(Map.get(&1, :event) == "failover_repair_overlap_skipped"))
    refute Enum.any?(logs, &(Map.get(&1, :event) == "failover_repair_ack_accepted"))
    refute Enum.any?(logs, &(Map.get(&1, :event) == "failover_repair_completed"))
  end

  test "automatic repair leaves a settle window before the live edge", %{
    camera: camera,
    config: config
  } do
    parent = self()
    now_unix = @second_unix + 100

    assert {:ok, summary} =
             Repair.run_once(camera,
               auto: true,
               config: config,
               now_unix: now_unix,
               auto_repair_settle_sec: 30,
               fetch_segments_fun: fn _peer, from_unix, to_unix ->
                 send(parent, {:repair_window, from_unix, to_unix})
                 {:ok, []}
               end
             )

    assert_receive {:repair_window, from_unix, to_unix}, 100
    assert to_unix == now_unix - 30
    assert from_unix == max(0, to_unix - 3_600)
    assert summary.to == to_unix
    assert summary.remoteSegments == 0
    assert summary.missingSegments == 0
  end

  test "automatic repair defers backup segments crossing the settle boundary", %{
    camera: camera,
    config: config
  } do
    remote_segments = [
      %{
        "unix" => @first_unix,
        "unixMs" => @first_ms,
        "duration" => 4.0,
        "relative" => @first_relative,
        "mediaUrl" => "/dvr/cam1-backup/#{@first_hls_relative}"
      },
      %{
        "unix" => @second_unix,
        "unixMs" => @second_ms,
        "duration" => 10.0,
        "relative" => @second_relative,
        "mediaUrl" => "/dvr/cam1-backup/#{@second_hls_relative}"
      }
    ]

    now_unix = @second_unix + 33

    assert {:ok, summary} =
             Repair.run_once(camera,
               auto: true,
               config: config,
               now_unix: now_unix,
               auto_repair_settle_sec: 30,
               fetch_segments_fun: fn _peer, _from_unix, to_unix ->
                 assert to_unix == now_unix - 30
                 {:ok, remote_segments}
               end,
               download_fun: fn _url ->
                 flunk("segment crossing the settle boundary must not be downloaded")
               end
             )

    assert summary.to == now_unix - 30
    assert summary.remoteSegments == 1
    assert summary.missingSegments == 0
    assert summary.overlapSegments == 1
  end

  test "repair uses local coverage before the sliding window boundary", %{
    camera: camera,
    config: config
  } do
    camera = %{camera | failover: %{camera.failover | repair_lookback_hours: 1}}

    remote_segments = [
      %{
        "unix" => @first_unix + 1,
        "unixMs" => (@first_unix + 1) * 1_000,
        "duration" => 2.0,
        "relative" => "2024/02/28/10/#{(@first_unix + 1) * 1_000}.fmp4",
        "mediaUrl" => "/dvr/cam1-backup/2024/02/28/10/#{(@first_unix + 1) * 1_000}.mp4"
      }
    ]

    assert {:ok, summary} =
             Repair.run_once(camera,
               config: %{config | cameras: [camera]},
               now_unix: @first_unix + 3_601,
               fetch_segments_fun: fn _peer, from_unix, _to_unix ->
                 assert from_unix == @first_unix + 1
                 {:ok, remote_segments}
               end,
               download_fun: fn _url ->
                 flunk("covered boundary segment must not be downloaded")
               end
             )

    assert summary.remoteSegments == 1
    assert summary.missingSegments == 0
    assert summary.overlapSegments == 1
  end

  test "falls back to playback ranges and HLS playlist when segment manifest is unavailable", %{
    camera: camera,
    config: config
  } do
    recording_status = [
      %{
        "stream" => "cam1-backup",
        "ranges" => [
          %{"from" => @first_unix, "duration" => 8}
        ]
      }
    ]

    playlist = """
    #EXTM3U
    #EXT-X-VERSION:7
    #EXT-X-TARGETDURATION:4
    #EXT-X-MAP:URI="/dvr/cam1-backup/#{@second_hls_relative}?init=1",BYTERANGE="800@0"
    #EXTINF:4.000,
    /dvr/cam1-backup/#{@second_hls_relative}
    #EXT-X-ENDLIST
    """

    playlist_requests =
      start_supervised!(Supervisor.child_spec({Agent, fn -> [] end}, id: :playlist_requests))

    segment_manifest_requests =
      start_supervised!(
        Supervisor.child_spec({Agent, fn -> [] end}, id: :segment_manifest_requests)
      )

    fetch_segments_fun = fn _peer, from_unix, to_unix ->
      Agent.update(segment_manifest_requests, &[{from_unix, to_unix} | &1])
      {:error, :manifest_unavailable}
    end

    fetch_playlist_fun = fn _peer, from_unix, to_unix ->
      Agent.update(playlist_requests, &[{from_unix, to_unix} | &1])
      {:ok, playlist}
    end

    download_fun = fn url ->
      assert url ==
               "https://backup.example.invalid:8443/dvr/cam1-backup/#{@second_hls_relative}?token=viewer-token"

      {:ok, fmp4_body(200)}
    end

    assert {:ok, summary} =
             Repair.run_once(camera,
               config: config,
               now_unix: @second_unix + 10,
               fetch_segments_fun: fetch_segments_fun,
               fetch_recording_status_fun: fn _peer -> {:ok, recording_status} end,
               fetch_playlist_fun: fetch_playlist_fun,
               download_fun: download_fun,
               repair_retry_delay_ms: 0
             )

    assert summary.remoteSegments == 1
    assert summary.missingSegments == 1
    assert summary.importedSegments == 1
    assert summary.failedSegments == 0

    assert Agent.get(playlist_requests, &Enum.reverse/1) == [
             {@second_unix, @second_unix + 4}
           ]

    assert Agent.get(segment_manifest_requests, &Enum.reverse/1) ==
             List.duplicate({@second_unix + 10 - 3_600, @second_unix + 10}, 3)
  end

  test "plans only remote segments that do not overlap local archive entries" do
    local_entries = [%{unix: @first_unix, duration: 4.0, relative: @first_relative}]

    remote_segments = [
      %{
        "unix" => @first_unix,
        "duration" => 4.0,
        "relative" => @first_relative,
        "mediaUrl" => "/dvr/cam1/#{@first_hls_relative}"
      },
      %{
        "unix" => @second_unix,
        "duration" => 4.0,
        "relative" => @second_relative,
        "mediaUrl" => "/dvr/cam1/#{@second_hls_relative}"
      }
    ]

    assert [%{relative: @second_relative}] = Repair.plan_missing(local_entries, remote_segments)

    assert %{
             missing_segments: [%{relative: @second_relative}],
             overlapping_segments: [%{relative: @first_relative}]
           } = Repair.plan_segments(local_entries, remote_segments)
  end

  test "plans partially covered remote segments so they can fill local archive gaps" do
    third_unix = @second_unix + 4
    third_ms = third_unix * 1_000
    third_relative = "2024/02/28/10/#{third_ms}.fmp4"
    spanning_relative = "2024/02/28/10/#{@first_ms + 1}.fmp4"

    local_entries = [
      %{unix: @first_unix, duration: 4.0, relative: @first_relative},
      %{unix: third_unix, duration: 4.0, relative: third_relative}
    ]

    remote_segments = [
      %{
        "unix" => @first_unix,
        "duration" => 12.0,
        "relative" => spanning_relative,
        "mediaUrl" => "/dvr/cam1/2024/02/28/10/#{@first_ms + 1}.mp4"
      }
    ]

    assert [%{relative: ^spanning_relative}] = Repair.plan_missing(local_entries, remote_segments)

    assert %{
             missing_segments: [%{relative: ^spanning_relative}],
             overlapping_segments: []
           } = Repair.plan_segments(local_entries, remote_segments)
  end

  test "skips and reports overlapping backup segments instead of importing duplicates", %{
    camera: camera,
    config: config,
    segments_root: segments_root
  } do
    remote_segments = [
      %{
        "unix" => @first_unix,
        "unixMs" => @first_ms,
        "duration" => 4.0,
        "relative" => @first_relative,
        "mediaUrl" => "/dvr/cam1-backup/#{@first_hls_relative}"
      }
    ]

    download_fun = fn _url -> flunk("overlapping segment must not be downloaded") end

    assert {:ok, summary} =
             Repair.run_once(camera,
               config: config,
               now_unix: @second_unix + 10,
               fetch_segments_fun: fn _peer, _from, _to -> {:ok, remote_segments} end,
               download_fun: download_fun
             )

    assert summary.remoteSegments == 1
    assert summary.missingSegments == 0
    assert summary.overlapSegments == 1
    assert summary.splitBrainSuspected == true
    assert summary.importedSegments == 0
    assert summary.skippedSegments == 1
    assert summary.failedSegments == 0

    assert [
             %{
               status: :skipped,
               reason: :overlaps_local_archive,
               relative: @first_relative
             }
           ] = summary.results

    assert File.exists?(Path.join([segments_root, camera.name, @first_relative]))
    wait_for_repair_event(camera.name, "completed")
  end

  test "retries transient download failures before importing a missing segment", %{
    camera: camera,
    config: config
  } do
    remote_segments = [
      %{
        "unix" => @second_unix,
        "unixMs" => @second_ms,
        "duration" => 4.0,
        "relative" => @second_relative,
        "mediaUrl" => "/dvr/cam1-backup/#{@second_hls_relative}"
      }
    ]

    attempts =
      start_supervised!(
        {Agent,
         fn ->
           [
             {:error, :timeout},
             {:ok, fmp4_body(200)}
           ]
         end}
      )

    download_fun = fn _url ->
      Agent.get_and_update(attempts, fn
        [next | rest] -> {next, rest}
        [] -> {{:error, :unexpected_extra_download}, []}
      end)
    end

    assert {:ok, summary} =
             Repair.run_once(camera,
               config: config,
               now_unix: @second_unix + 10,
               fetch_segments_fun: fn _peer, _from, _to -> {:ok, remote_segments} end,
               download_fun: download_fun,
               repair_attempts: 2,
               repair_retry_delay_ms: 0
             )

    assert summary.importedSegments == 1
    assert summary.failedSegments == 0
    assert Agent.get(attempts, & &1) == []
  end

  test "resumes a partial segment download using the existing temp file offset", %{
    camera: camera,
    config: config,
    segments_root: segments_root
  } do
    remote_segments = [
      %{
        "unix" => @second_unix,
        "unixMs" => @second_ms,
        "duration" => 4.0,
        "relative" => @second_relative,
        "mediaUrl" => "/dvr/cam1-backup/#{@second_hls_relative}"
      }
    ]

    full_body = fmp4_body(200)
    first_size = div(byte_size(full_body), 2)
    first_part = binary_part(full_body, 0, first_size)
    second_part = binary_part(full_body, first_size, byte_size(full_body) - first_size)

    attempts =
      start_supervised!(
        {Agent,
         fn ->
           [
             {0, {:error, {:partial_body, first_part, :closed}}},
             {byte_size(first_part), {:ok, second_part}}
           ]
         end}
      )

    download_fun = fn _url, offset ->
      Agent.get_and_update(attempts, fn
        [{^offset, next} | rest] -> {next, rest}
        other -> {{:error, {:unexpected_offset, offset, other}}, other}
      end)
    end

    assert {:ok, summary} =
             Repair.run_once(camera,
               config: config,
               now_unix: @second_unix + 10,
               fetch_segments_fun: fn _peer, _from, _to -> {:ok, remote_segments} end,
               download_fun: download_fun,
               repair_attempts: 2,
               repair_retry_delay_ms: 0
             )

    assert summary.importedSegments == 1
    assert summary.failedSegments == 0
    assert Agent.get(attempts, & &1) == []

    imported_path = Path.join([segments_root, camera.name, @second_relative])
    assert File.read!(imported_path) == full_body
  end

  defp wait_for_repair_event(camera_name, status, attempts \\ 50)

  defp wait_for_repair_event(camera_name, status, 0) do
    state = EventStore.stream_state(camera_name)
    flunk("repair event #{status} did not reach event store: #{inspect(state)}")
  end

  defp wait_for_repair_event(camera_name, status, attempts) do
    state = EventStore.stream_state(camera_name)

    if Enum.any?(
         Map.get(state, "events", []),
         &(&1["kind"] == "repair" and &1["status"] == status)
       ) do
      :ok
    else
      Process.sleep(20)
      wait_for_repair_event(camera_name, status, attempts - 1)
    end
  end

  defp wait_for_stream_log(camera_name, event, attempts \\ 50)

  defp wait_for_stream_log(camera_name, event, 0) do
    flunk(
      "stream log #{event} did not appear for #{camera_name}: " <>
        inspect(FFmpegLogStore.list(camera_name, 20))
    )
  end

  defp wait_for_stream_log(camera_name, event, attempts) do
    if Enum.any?(FFmpegLogStore.list(camera_name, 20), &(Map.get(&1, :event) == event)) do
      :ok
    else
      Process.sleep(20)
      wait_for_stream_log(camera_name, event, attempts - 1)
    end
  end

  defp wait_for_entries(camera_name, expected_count, attempts \\ 50)

  defp wait_for_entries(_camera_name, _expected_count, 0),
    do: flunk("segment index did not update")

  defp wait_for_entries(camera_name, expected_count, attempts) do
    if SegmentIndex.entries_in_range(camera_name, @first_unix - 1, @second_unix + 60)
       |> length()
       |> Kernel.>=(expected_count) do
      :ok
    else
      Process.sleep(20)
      wait_for_entries(camera_name, expected_count, attempts - 1)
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
