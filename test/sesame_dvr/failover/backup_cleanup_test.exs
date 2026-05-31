defmodule SesameDvr.Failover.BackupCleanupTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.Store
  alias SesameDvr.Failover.BackupCleanup
  alias SesameDvr.Failover.EventStore

  @first_unix DateTime.to_unix(~U[2024-02-28 10:00:00Z])
  @second_unix @first_unix + 4
  @third_unix @first_unix + 8

  setup do
    dvr_root =
      Path.join(System.tmp_dir!(), "sesame_backup_cleanup_#{System.unique_integer([:positive])}")

    camera = %Camera{
      name: "cam1-backup",
      source: "rtsp://example.invalid/stream",
      enabled: false,
      retention_days: nil,
      failover: %Failover{
        mode: "backup",
        peer_url: "https://master.example.invalid/api/failover/streams/cam1?token=viewer-token"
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

    on_exit(fn ->
      FFmpegLogStore.clear(camera.name)
      File.rm_rf!(dvr_root)
    end)

    {:ok, camera: camera, config: config, segments_root: Config.segments_root(config)}
  end

  test "deletes acknowledged backup segments after grace", %{
    camera: camera,
    config: config,
    segments_root: segments_root
  } do
    first_relative = relative(@first_unix)
    second_relative = relative(@second_unix)

    first_path = write_fmp4(segments_root, camera.name, first_relative, 100)
    second_path = write_fmp4(segments_root, camera.name, second_relative, 200)

    event_state = %{
      "events" => [
        %{
          "kind" => "repair_ack",
          "timestamp" => "2024-02-28T10:00:10Z",
          "ranges" => [%{"from" => @first_unix, "to" => @second_unix + 4}],
          "payload" => %{"deleteGraceSec" => 5}
        }
      ]
    }

    assert {:ok, summary} =
             BackupCleanup.run_once(camera,
               config: config,
               now_unix: @second_unix + 20,
               event_state: event_state
             )

    assert summary.deletedSegments == 2
    assert summary.deleteReasons == %{acknowledged: 2}
    refute File.exists?(first_path)
    refute File.exists?(second_path)

    assert Enum.any?(FFmpegLogStore.list(camera.name, 10), fn entry ->
             Map.get(entry, :event) == "backup_cleanup_deleted" and
               Map.get(entry, :deletedSegments) == 2
           end)
  end

  test "deletes acknowledged segments even when they are inside hot-buffer tail", %{
    camera: camera,
    config: config,
    segments_root: segments_root
  } do
    camera = %{
      camera
      | failover: %{
          camera.failover
          | hot_buffer_enabled: true,
            hot_buffer_duration_sec: 60
        }
    }

    first_path = write_fmp4(segments_root, camera.name, relative(@first_unix), 100)
    second_path = write_fmp4(segments_root, camera.name, relative(@second_unix), 200)
    third_path = write_fmp4(segments_root, camera.name, relative(@third_unix), 300)

    event_state = %{
      "events" => [
        %{
          "kind" => "repair_ack",
          "timestamp" => "2024-02-28T10:00:10Z",
          "ranges" => [%{"from" => @first_unix, "to" => @second_unix + 4}],
          "payload" => %{"deleteGraceSec" => 5}
        }
      ]
    }

    assert {:ok, summary} =
             BackupCleanup.run_once(camera,
               config: %{config | cameras: [camera]},
               now_unix: @third_unix + 10,
               event_state: event_state
             )

    assert summary.deletedSegments == 2
    assert summary.deleteReasons == %{acknowledged: 2}
    refute File.exists?(first_path)
    refute File.exists?(second_path)
    assert File.exists?(third_path)
  end

  test "enforces backup byte quota while preserving hot buffer tail", %{
    camera: camera,
    config: config,
    segments_root: segments_root
  } do
    camera = %{
      camera
      | failover: %{
          camera.failover
          | backup_retention_max_bytes: 1,
            hot_buffer_enabled: true,
            hot_buffer_duration_sec: 6
        }
    }

    first_path = write_fmp4(segments_root, camera.name, relative(@first_unix), 100)
    second_path = write_fmp4(segments_root, camera.name, relative(@second_unix), 200)
    third_path = write_fmp4(segments_root, camera.name, relative(@third_unix), 300)

    assert {:ok, summary} =
             BackupCleanup.run_once(camera,
               config: %{config | cameras: [camera]},
               now_unix: @third_unix + 5,
               event_state: %{}
             )

    assert summary.deletedSegments == 2
    assert summary.deleteReasons == %{hot_buffer_age: 2, quota: 2}
    refute File.exists?(first_path)
    refute File.exists?(second_path)
    assert File.exists?(third_path)
  end

  test "trims standby hot-buffer by age without deleting pre-failover repair window", %{
    camera: camera,
    config: config,
    segments_root: segments_root
  } do
    camera = %{
      camera
      | failover: %{
          camera.failover
          | hot_buffer_enabled: true,
            hot_buffer_duration_sec: 6
        }
    }

    stale_path = write_fmp4(segments_root, camera.name, relative(@first_unix), 100)
    preroll_path = write_fmp4(segments_root, camera.name, relative(@second_unix), 200)
    active_path = write_fmp4(segments_root, camera.name, relative(@third_unix), 300)

    event_state = %{
      "events" => [
        %{
          "kind" => "state_transition",
          "state" => "recording_due_to_failover",
          "timestamp" => DateTime.from_unix!(@third_unix) |> DateTime.to_iso8601()
        }
      ]
    }

    assert {:ok, summary} =
             BackupCleanup.run_once(camera,
               config: %{config | cameras: [camera]},
               now_unix: @third_unix + 20,
               event_state: event_state
             )

    assert summary.deletedSegments == 1
    assert summary.deleteReasons == %{hot_buffer_age: 1}
    refute File.exists?(stale_path)
    assert File.exists?(preroll_path)
    assert File.exists?(active_path)
  end

  test "enforces separate hot-buffer byte quota", %{
    camera: camera,
    config: config,
    segments_root: segments_root
  } do
    camera = %{
      camera
      | failover: %{
          camera.failover
          | hot_buffer_enabled: true,
            hot_buffer_duration_sec: 60,
            hot_buffer_max_bytes: 110
        }
    }

    first_path = write_fmp4(segments_root, camera.name, relative(@first_unix), 100)
    second_path = write_fmp4(segments_root, camera.name, relative(@second_unix), 200)
    third_path = write_fmp4(segments_root, camera.name, relative(@third_unix), 300)

    assert {:ok, summary} =
             BackupCleanup.run_once(camera,
               config: %{config | cameras: [camera]},
               now_unix: @third_unix + 5,
               event_state: %{}
             )

    assert summary.deletedSegments == 2
    assert summary.deleteReasons == %{hot_buffer_quota: 2}
    assert summary.hotBufferMaxBytes == 110
    refute File.exists?(first_path)
    refute File.exists?(second_path)
    assert File.exists?(third_path)
  end

  test "reports backup archive usage by failover event intervals", %{
    camera: camera,
    config: config,
    segments_root: segments_root
  } do
    write_fmp4(segments_root, camera.name, relative(@first_unix), 100)
    write_fmp4(segments_root, camera.name, relative(@second_unix), 200)
    write_fmp4(segments_root, camera.name, relative(@third_unix), 300)

    event_state = %{
      "acknowledgedRanges" => [%{"from" => @first_unix, "to" => @second_unix + 1}],
      "events" => [
        %{
          "kind" => "state_transition",
          "state" => "recording_due_to_failover",
          "timestamp" => DateTime.from_unix!(@first_unix) |> DateTime.to_iso8601()
        },
        %{
          "kind" => "state_transition",
          "state" => "standby",
          "timestamp" => DateTime.from_unix!(@third_unix + 1) |> DateTime.to_iso8601()
        }
      ]
    }

    assert {:ok, summary} =
             BackupCleanup.run_once(camera,
               config: config,
               now_unix: @third_unix + 20,
               event_state: event_state
             )

    assert summary.deletedSegments == 0

    assert %{
             totalSegments: 3,
             totalBytes: 315,
             coveredFrom: @first_unix,
             coveredTo: covered_to,
             coveredDurationSec: 3,
             estimatedCoveredDowntimeSec: 3,
             failoverSegments: 3,
             failoverBytes: 315,
             acknowledgedSegments: 2,
             acknowledgedBytes: 210,
             unacknowledgedSegments: 1,
             unacknowledgedBytes: 105,
             unclassifiedSegments: 0,
             intervals: [
               %{
                 from: @first_unix,
                 to: interval_to,
                 durationSec: 9,
                 segments: 3,
                 bytes: 315,
                 coveredDurationSec: 3
               }
             ]
           } = summary.backupArchiveUsage

    assert covered_to == @third_unix + 1
    assert interval_to == @third_unix + 1

    assert %{
             "cleanupStatus" => %{
               "kind" => "cleanup",
               "status" => "ok",
               "meta" => %{
                 "backupArchiveUsage" => %{
                   "totalSegments" => 3,
                   "estimatedCoveredDowntimeSec" => 3
                 }
               }
             }
           } = EventStore.stream_state(camera.name)
  end

  defp relative(unix), do: "2024/02/28/10/#{unix * 1_000}.fmp4"

  defp write_fmp4(segments_root, camera_name, relative, base_decode_time) do
    path = Path.join([segments_root, camera_name, relative])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, fmp4_body(base_decode_time))
    path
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
