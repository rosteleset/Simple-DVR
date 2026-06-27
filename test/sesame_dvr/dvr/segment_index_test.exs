defmodule SesameDvr.DVR.SegmentIndexTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.EventLogStore
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Native.SegmentIndex, as: NativeSegmentIndex
  alias SesameDvr.ReconciliationProfiler
  alias SesameDvr.Retention.Cleaner
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.RawFileIO

  setup do
    EventLogStore.clear()

    refresh_ms = Application.get_env(:sesame_dvr, :segment_index_refresh_ms)
    full_refresh_ms = Application.get_env(:sesame_dvr, :segment_index_full_refresh_ms)
    event_driven = Application.get_env(:sesame_dvr, :segment_index_event_driven)

    reconcile_pause_ms =
      Application.get_env(:sesame_dvr, :segment_index_reconcile_pause_ms)

    reconcile_check_ms =
      Application.get_env(:sesame_dvr, :segment_index_reconcile_check_ms)

    recent_reconciliation_enabled =
      Application.get_env(:sesame_dvr, :segment_index_recent_reconciliation_enabled)

    recent_mtime_grace_ms =
      Application.get_env(:sesame_dvr, :segment_index_recent_mtime_grace_ms)

    heap_shrink_after_ms =
      Application.get_env(:sesame_dvr, :segment_index_heap_shrink_after_ms)

    heap_shrink_threshold_bytes =
      Application.get_env(:sesame_dvr, :segment_index_heap_shrink_threshold_bytes)

    Application.put_env(:sesame_dvr, :segment_index_refresh_ms, 50)
    Application.put_env(:sesame_dvr, :segment_index_full_refresh_ms, 120)
    Application.put_env(:sesame_dvr, :segment_index_event_driven, true)
    Application.put_env(:sesame_dvr, :segment_index_reconcile_pause_ms, 1)
    Application.put_env(:sesame_dvr, :segment_index_reconcile_check_ms, 50)
    Application.put_env(:sesame_dvr, :segment_index_heap_shrink_after_ms, 60_000)

    Application.put_env(
      :sesame_dvr,
      :segment_index_heap_shrink_threshold_bytes,
      1_000_000_000_000
    )

    root =
      Path.join(System.tmp_dir!(), "sms_segment_index_#{System.unique_integer([:positive])}")

    camera_name = "cam#{System.unique_integer([:positive])}"

    camera = %Camera{
      name: camera_name,
      source: "rtsp://example.invalid/stream",
      retention_days: 1
    }

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera]
    }

    dvr_root = Config.segments_root(config)

    :sys.replace_state(Store, fn _old_state -> config end)

    on_exit(fn ->
      restore_app_env(:segment_index_refresh_ms, refresh_ms)
      restore_app_env(:segment_index_full_refresh_ms, full_refresh_ms)
      restore_app_env(:segment_index_event_driven, event_driven)
      restore_app_env(:segment_index_reconcile_pause_ms, reconcile_pause_ms)
      restore_app_env(:segment_index_reconcile_check_ms, reconcile_check_ms)
      restore_app_env(:segment_index_recent_reconciliation_enabled, recent_reconciliation_enabled)
      restore_app_env(:segment_index_recent_mtime_grace_ms, recent_mtime_grace_ms)
      restore_app_env(:segment_index_heap_shrink_after_ms, heap_shrink_after_ms)
      restore_app_env(:segment_index_heap_shrink_threshold_bytes, heap_shrink_threshold_bytes)
      rm_rf_retry!(root)
    end)

    {:ok, dvr_root: dvr_root, camera: camera}
  end

  test "picks up new segments from file-system events without a recent-hour rescan", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    current_hour = local_hour_dir(0)

    write_segment(dvr_root, camera.name, current_hour, 0)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 1)

    new_segment_path = write_segment(dvr_root, camera.name, current_hour, 4)
    SegmentIndex.segment_created(camera.name, new_segment_path)
    wait_for_total_count(camera.name, 2)

    latest_entry = SegmentIndex.latest_entry(camera.name)

    assert latest_entry.relative =~ "/#{segment_filename(current_hour, 4)}"

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "ignores duplicate segment events", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    current_hour = local_hour_dir(0)

    first_segment_path = write_segment(dvr_root, camera.name, current_hour, 0)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 1)

    second_segment_path = write_segment(dvr_root, camera.name, current_hour, 4)
    SegmentIndex.segment_created(camera.name, second_segment_path)
    SegmentIndex.segment_created(camera.name, second_segment_path)
    SegmentIndex.segment_created(camera.name, first_segment_path)

    wait_for_total_count(camera.name, 2)
    Process.sleep(25)

    assert total_count(camera.name) == 2

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "schedules delayed heap shrink when process memory is above threshold", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    Application.put_env(:sesame_dvr, :segment_index_heap_shrink_after_ms, 25)
    Application.put_env(:sesame_dvr, :segment_index_heap_shrink_threshold_bytes, 1)

    current_hour = local_hour_dir(0)
    write_segment(dvr_root, camera.name, current_hour, 0)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 1)

    assert %{entries: [_entry], total_count: 1} = SegmentIndex.live_entries(camera.name, 1)

    state = :sys.get_state(pid)
    assert is_reference(state.heap_shrink_timer_ref)
    assert is_reference(state.heap_shrink_token)

    wait_for_heap_shrink_timer_cleared(pid)

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "appends monotonic recent segments without rebuilding the full index", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    current_hour = current_hour_base()

    first_segment_path = write_segment(dvr_root, camera.name, current_hour, 60)
    write_segment(dvr_root, camera.name, current_hour, 64)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 2)

    third_segment_path = write_segment(dvr_root, camera.name, current_hour, 68)
    SegmentIndex.segment_created(camera.name, third_segment_path)
    wait_for_total_count(camera.name, 3)

    {:ok, first_unix} = Timestamps.parse_segment_filename(Path.basename(first_segment_path))
    state = :sys.get_state(pid)
    entries = :array.to_list(state.entries_array)

    assert Enum.map(entries, &Path.basename(&1.relative)) == [
             Path.basename(first_segment_path),
             segment_filename(current_hour, 64),
             Path.basename(third_segment_path)
           ]

    assert SegmentIndex.ranges(camera.name) == [%{from: first_unix, duration: 12}]

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "appends monotonic recent segments after a gap as a new range", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    current_hour = current_hour_base()

    first_segment_path = write_segment(dvr_root, camera.name, current_hour, 60)
    write_segment(dvr_root, camera.name, current_hour, 64)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 2)

    gap_segment_path = write_segment(dvr_root, camera.name, current_hour, 120)
    SegmentIndex.segment_created(camera.name, gap_segment_path)
    wait_for_total_count(camera.name, 3)

    {:ok, first_unix} = Timestamps.parse_segment_filename(Path.basename(first_segment_path))
    {:ok, gap_unix} = Timestamps.parse_segment_filename(Path.basename(gap_segment_path))

    assert SegmentIndex.ranges(camera.name) == [
             %{from: first_unix, duration: 8},
             %{from: gap_unix, duration: 4}
           ]

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "serves explicit storage archive reads from catalog/hour indexes", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "volume-a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "volume-b")}
    first_unix = 1_778_342_400
    second_unix = first_unix + 4

    write_archive_fmp4_segment_at_unix(
      Path.join(volume_a.root, "segments"),
      camera.name,
      first_unix
    )

    write_archive_fmp4_segment_at_unix(
      Path.join(volume_b.root, "segments"),
      camera.name,
      second_unix
    )

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume_a, volume_b],
        write_policy: %WritePolicy{type: "weighted_round_robin", scope: "camera"}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    assert %{status: "ok"} =
             CatalogAudit.audit(config, status_snapshot: online_status([volume_a, volume_b]))

    pid = start_supervised!({SegmentIndex, camera})
    state = :sys.get_state(pid)

    assert state.catalog_storage_mode == true
    assert state.total_count == 0
    assert :array.to_list(state.entries_array) == []

    assert SegmentIndex.ranges(camera.name) == [%{from: first_unix, duration: 8}]

    assert [
             %{unix: ^first_unix, volume_id: "dvr-a"},
             %{unix: ^second_unix, volume_id: "dvr-b"}
           ] = SegmentIndex.entries_in_range(camera.name, first_unix - 1, second_unix + 5)

    assert %{
             total_count: 2,
             entries: [
               %{unix: ^first_unix, volume_id: "dvr-a"},
               %{unix: ^second_unix, volume_id: "dvr-b"}
             ]
           } = SegmentIndex.live_entries(camera.name, 2)

    assert {:ok, playlist} =
             SegmentIndex.archive_playlist(camera.name, first_unix - 1, second_unix + 5)

    assert playlist =~ "/dvr/v/dvr-a/#{camera.name}/"
    assert playlist =~ "/dvr/v/dvr-b/#{camera.name}/"
    assert playlist =~ "1778342400000.mp4"
    assert playlist =~ "1778342404000.mp4"

    assert {:ok, live_playlist} = SegmentIndex.live_playlist(camera.name, 2)
    assert live_playlist =~ "#EXT-X-MEDIA-SEQUENCE:0\n"
    assert live_playlist =~ "/dvr/v/dvr-a/#{camera.name}/"
    assert live_playlist =~ "/dvr/v/dvr-b/#{camera.name}/"
    refute live_playlist =~ "#EXT-X-ENDLIST"

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "keeps catalog live media sequence anchored to overlapping entries", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume = %Volume{id: "dvr-a", root: Path.join(root, "volume-a")}
    first_unix = 1_778_342_400

    for offset <- [0, 4, 8] do
      write_archive_fmp4_segment_at_unix(
        Path.join(volume.root, "segments"),
        camera.name,
        first_unix + offset
      )
    end

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "single_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: online_status([volume]))

    pid = start_supervised!({SegmentIndex, camera})

    assert {:ok, playlist} = SegmentIndex.live_playlist(camera.name, 2)
    assert playlist =~ "#EXT-X-MEDIA-SEQUENCE:1\n"

    assert %{entries: [_first_entry, second_entry]} = SegmentIndex.live_entries(camera.name, 2)

    :sys.replace_state(pid, fn state ->
      %{
        state
        | live_sequence_by_identity: %{{:relative, second_entry.relative} => 99},
          live_sequence_next: 100
      }
    end)

    assert {:ok, anchored_playlist} = SegmentIndex.live_playlist(camera.name, 2)
    assert anchored_playlist =~ "#EXT-X-MEDIA-SEQUENCE:98\n"

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "rebases catalog live HLS timeline per playlist session", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume = %Volume{id: "dvr-a", root: Path.join(root, "volume-a")}
    first_unix = 1_778_342_400
    second_unix = first_unix + 4
    third_unix = second_unix + 4
    segments_root = Path.join(volume.root, "segments")

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "single_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    pid = start_supervised!({SegmentIndex, camera})

    first_path =
      write_archive_fmp4_segment_at_unix(segments_root, camera.name, first_unix, 123)

    second_path =
      write_archive_fmp4_segment_at_unix(segments_root, camera.name, second_unix, 4_000_123)

    notify_committed_archive_fmp4(camera, volume, first_path, first_unix)
    notify_committed_archive_fmp4(camera, volume, second_path, second_unix)
    wait_for_total_count(camera.name, 2)

    assert {:ok, first_playlist} =
             SegmentIndex.live_playlist(camera.name, 2, live_hls_session: "session-alpha1")

    first_hls_relative = live_hls_relative(volume, camera.name, first_path)
    second_hls_relative = live_hls_relative(volume, camera.name, second_path)

    assert first_playlist =~
             "/dvr/v/#{volume.id}/#{camera.name}/#{first_hls_relative}?base_us=0&frag_seq=0"

    assert first_playlist =~
             "/dvr/v/#{volume.id}/#{camera.name}/#{second_hls_relative}?base_us=4000000&frag_seq=1"

    third_path =
      write_archive_fmp4_segment_at_unix(segments_root, camera.name, third_unix, 8_000_123)

    notify_committed_archive_fmp4(camera, volume, third_path, third_unix)
    wait_for_total_count(camera.name, 3)

    assert {:ok, reload_playlist} =
             SegmentIndex.live_playlist(camera.name, 2, live_hls_session: "session-alpha1")

    third_hls_relative = live_hls_relative(volume, camera.name, third_path)

    refute reload_playlist =~ first_hls_relative

    assert reload_playlist =~
             "/dvr/v/#{volume.id}/#{camera.name}/#{second_hls_relative}?base_us=4000000&frag_seq=1"

    assert reload_playlist =~
             "/dvr/v/#{volume.id}/#{camera.name}/#{third_hls_relative}?base_us=8000000&frag_seq=2"

    assert {:ok, new_session_playlist} =
             SegmentIndex.live_playlist(camera.name, 2, live_hls_session: "session-bravo1")

    refute new_session_playlist =~ first_hls_relative

    assert new_session_playlist =~
             "/dvr/v/#{volume.id}/#{camera.name}/#{second_hls_relative}?base_us=0&frag_seq=0"

    assert new_session_playlist =~
             "/dvr/v/#{volume.id}/#{camera.name}/#{third_hls_relative}?base_us=4000000&frag_seq=1"

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "uses catalog storage mode for explicit default and multi-volume storage", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    default_root = Path.dirname(dvr_root)
    default_config = Store.get() |> Map.put(:storage, Config.default_storage(default_root))

    :sys.replace_state(Store, fn _old_state -> default_config end)

    {:ok, default_pid} = SegmentIndex.start_link(camera)
    assert :sys.get_state(default_pid).catalog_storage_mode == true
    if Process.alive?(default_pid), do: GenServer.stop(default_pid)

    volume = %Volume{id: "dvr-a", root: Path.join(default_root, "volume-a")}
    segment_unix = 1_778_342_400

    write_archive_fmp4_segment_at_unix(
      Path.join(volume.root, "segments"),
      camera.name,
      segment_unix
    )

    config = %Config{
      dvr_root: default_root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: online_status([volume]))

    pid = start_supervised!({SegmentIndex, camera})

    assert :sys.get_state(pid).catalog_storage_mode == true
    assert SegmentIndex.ranges(camera.name) == [%{from: segment_unix, duration: 4}]

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "updates explicit storage local cache before deferred catalog files are written", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume = %Volume{id: "dvr-a", root: Path.join(root, "volume-a")}
    segment_unix = 1_778_342_400

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    pid = start_supervised!({SegmentIndex, camera})
    assert :sys.get_state(pid).catalog_storage_mode == true

    segment_path =
      write_archive_fmp4_segment_at_unix(
        Path.join(volume.root, "segments"),
        camera.name,
        segment_unix
      )

    relative =
      Path.relative_to(segment_path, Path.join([volume.root, "segments", camera.name]))

    SegmentIndex.segment_created_pid(pid, segment_path, %{
      relative: relative,
      volume_id: volume.id,
      layout: :archive_fmp4,
      duration: 4,
      duration_exact: true
    })

    wait_for_total_count(camera.name, 1)

    refute File.exists?(GlobalCatalog.path(volume))

    assert %{unix: ^segment_unix, volume_id: "dvr-a", full_path: ^segment_path} =
             SegmentIndex.latest_entry(camera.name)

    assert %{total_count: 1, entries: [%{unix: ^segment_unix, volume_id: "dvr-a"}]} =
             SegmentIndex.live_entries(camera.name, 6)

    assert SegmentIndex.ranges(camera.name) == [%{from: segment_unix, duration: 4}]

    assert {:ok, playlist} =
             SegmentIndex.archive_playlist(camera.name, segment_unix - 1, segment_unix + 5)

    assert playlist =~ "/dvr/v/dvr-a/#{camera.name}/"

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "keeps live-buffer memory payload in local entries", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume = %Volume{id: LiveBuffer.memory_volume_id(), root: Path.join(root, "memory")}
    segment_unix = 1_778_342_400
    {:ok, relative} = SesameDvr.DVR.StorageLayout.archive_fmp4_relative_for_unix(segment_unix)

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    pid = start_supervised!({SegmentIndex, camera})
    payload = IO.iodata_to_binary(valid_fmp4())
    segment_path = Path.join([volume.root, "segments", camera.name, relative])

    File.mkdir_p!(Path.dirname(segment_path))
    File.write!(segment_path, payload)

    SegmentIndex.segment_created_pid(pid, segment_path, %{
      relative: relative,
      volume_id: volume.id,
      layout: :archive_fmp4,
      duration: 4,
      duration_exact: true,
      writer_committed: true,
      payload: payload,
      init_byterange: %{offset: 0, length: 16},
      segment_byterange: %{offset: 16, length: byte_size(payload) - 16}
    })

    wait_for_total_count(camera.name, 1)

    assert [
             %{
               payload: ^payload,
               init_byterange: %{offset: 0, length: 16},
               segment_byterange: %{offset: 16}
             }
           ] = segment_index_state_entries(pid)

    RawFileIO.reset_stats()

    SegmentIndex.retention_deleted(camera.name, %{
      segment_paths: [segment_path]
    })

    wait_for_state_total_count(pid, 0)
    assert [] = segment_index_state_entries(pid)

    refute Enum.any?(RawFileIO.stats().sourceBreakdown, fn row ->
             row.operation == "stat" and
               row.source == "segment_index_retention_hour_metadata"
           end)

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "releases live-buffer native payload refs when runtime stops", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume = %Volume{id: LiveBuffer.memory_volume_id(), root: Path.join(root, "memory")}
    segment_unix = 1_778_342_400
    {:ok, relative} = SesameDvr.DVR.StorageLayout.archive_fmp4_relative_for_unix(segment_unix)

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    previous_probe = Application.get_env(:sesame_dvr, :live_buffer_payload_release_probe)

    on_exit(fn ->
      restore_app_env(:live_buffer_payload_release_probe, previous_probe)
    end)

    Application.put_env(:sesame_dvr, :live_buffer_payload_release_probe, self())

    pid = start_supervised!({SegmentIndex, camera})
    payload_ref = "native-runtime-stop-ref"
    payload_bytes = 34
    segment_path = Path.join([volume.root, "segments", camera.name, relative])
    File.mkdir_p!(Path.dirname(segment_path))
    File.write!(segment_path, IO.iodata_to_binary(valid_fmp4()))

    SegmentIndex.segment_created_pid(pid, segment_path, %{
      relative: relative,
      volume_id: volume.id,
      layout: :archive_fmp4,
      duration: 4,
      duration_exact: true,
      writer_committed: true,
      payload_ref: payload_ref,
      payload_bytes: payload_bytes,
      init_byterange: %{offset: 0, length: 16},
      segment_byterange: %{offset: 16, length: payload_bytes - 16}
    })

    wait_for_state_total_count(pid, 1)

    state_entries =
      pid
      |> :sys.get_state()
      |> Map.fetch!(:entries_array)
      |> :array.to_list()
      |> Enum.reject(&is_nil/1)

    assert [%{payload_ref: ^payload_ref}] = state_entries

    GenServer.cast(pid, :runtime_stopped)
    assert_receive {FFmpegIngest, :live_buffer_payload_release, ^payload_ref}, 1_000
    wait_for_state_total_count(pid, 0)

    state_entries =
      pid
      |> :sys.get_state()
      |> Map.fetch!(:entries_array)
      |> :array.to_list()
      |> Enum.reject(&is_nil/1)

    assert state_entries == []

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "runtime stop strips native payload refs from archived entries without dropping them", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume = %Volume{id: "dvr-a", root: Path.join(root, "dvr-a")}
    segment_unix = 1_778_342_400
    {:ok, relative} = SesameDvr.DVR.StorageLayout.archive_fmp4_relative_for_unix(segment_unix)

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    previous_probe = Application.get_env(:sesame_dvr, :live_buffer_payload_release_probe)

    on_exit(fn ->
      restore_app_env(:live_buffer_payload_release_probe, previous_probe)
    end)

    Application.put_env(:sesame_dvr, :live_buffer_payload_release_probe, self())

    pid = start_supervised!({SegmentIndex, camera})
    payload_ref = "native-runtime-stop-archive-ref"
    payload_bytes = 34
    segment_path = Path.join([volume.root, "segments", camera.name, relative])
    File.mkdir_p!(Path.dirname(segment_path))
    File.write!(segment_path, IO.iodata_to_binary(valid_fmp4()))

    SegmentIndex.segment_created_pid(pid, segment_path, %{
      relative: relative,
      volume_id: volume.id,
      layout: :archive_fmp4,
      duration: 4,
      duration_exact: true,
      writer_committed: true,
      payload_ref: payload_ref,
      payload_bytes: payload_bytes,
      init_byterange: %{offset: 0, length: 16},
      segment_byterange: %{offset: 16, length: payload_bytes - 16}
    })

    wait_for_state_total_count(pid, 1)

    GenServer.cast(pid, :runtime_stopped)
    assert_receive {FFmpegIngest, :live_buffer_payload_release, ^payload_ref}, 1_000
    wait_for_state_total_count(pid, 1)

    state_entries =
      pid
      |> :sys.get_state()
      |> Map.fetch!(:entries_array)
      |> :array.to_list()
      |> Enum.reject(&is_nil/1)

    assert [%{volume_id: "dvr-a", relative: ^relative}] = state_entries
    refute Map.has_key?(hd(state_entries), :payload_ref)
    assert :sys.get_state(pid).ranges == [%{from: segment_unix, duration: 4}]

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "drops disk live-buffer paths from local entries when pruned", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume = %Volume{id: "live-buffer-disk:dvr-a", root: Path.join(root, "dvr-a/live-buffer")}
    segment_unix = 1_778_342_400
    {:ok, relative} = SesameDvr.DVR.StorageLayout.archive_fmp4_relative_for_unix(segment_unix)

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    pid = start_supervised!({SegmentIndex, camera})
    segment_path = Path.join([volume.root, "segments", camera.name, relative])

    File.mkdir_p!(Path.dirname(segment_path))
    File.write!(segment_path, valid_fmp4())

    SegmentIndex.segment_created_pid(pid, segment_path, %{
      relative: relative,
      volume_id: volume.id,
      layout: :archive_fmp4,
      duration: 4,
      duration_exact: true,
      writer_committed: true,
      init_byterange: %{offset: 0, length: 16},
      segment_byterange: %{offset: 16, length: 32}
    })

    wait_for_total_count(camera.name, 1)

    assert %{total_count: 1, entries: [%{relative: ^relative}]} =
             SegmentIndex.live_entries(camera.name, 6)

    File.rm!(segment_path)

    SegmentIndex.retention_deleted(camera.name, %{
      segment_paths: [segment_path]
    })

    wait_for_total_count(camera.name, 0)
    assert %{total_count: 0, entries: []} = SegmentIndex.live_entries(camera.name, 6)

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "builds live playlists for hls passthrough local entries without fmp4 rewrite", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)

    camera = %{
      camera
      | source_type: "hls_passthrough",
        source: "https://example.invalid/live.m3u8",
        archive_enabled: false
    }

    volume = %Volume{id: "dvr-a", root: Path.join(root, "volume-a")}
    unix_ms = System.system_time(:millisecond)

    assert {:ok, %{relative: relative, hour_key: hour_key}} =
             SesameDvr.DVR.StorageLayout.hls_passthrough_target_parts_for_unix_ms(unix_ms)

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    pid = start_supervised!({SegmentIndex, camera})
    segment_path = Path.join([volume.root, "segments", camera.name, relative])

    File.mkdir_p!(Path.dirname(segment_path))
    File.write!(segment_path, "ts-segment")

    SegmentIndex.segment_created_pid(pid, segment_path, %{
      relative: relative,
      volume_id: volume.id,
      layout: :hls_passthrough,
      duration: 5.12,
      duration_exact: true,
      unix_ms: unix_ms,
      hour_key: hour_key
    })

    wait_for_total_count(camera.name, 1)

    assert %{entries: [%{layout: :hls_passthrough, relative: ^relative}], total_count: 1} =
             SegmentIndex.live_entries(camera.name, 6)

    assert {:ok, playlist} = SegmentIndex.live_playlist(camera.name, 6, live_hls_session: "test")
    assert playlist =~ "/dvr/v/#{volume.id}/#{camera.name}/#{relative}"
    assert playlist =~ "#EXTINF:5.120"
    refute playlist =~ "#EXT-X-MAP"
    refute playlist =~ "#EXT-X-BYTERANGE"
    refute playlist =~ "hls_session="

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "drops retention-deleted explicit storage local entries", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume = %Volume{id: "dvr-a", root: Path.join(root, "volume-a")}
    segment_unix = 1_778_342_400

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    pid = start_supervised!({SegmentIndex, camera})
    assert :sys.get_state(pid).catalog_storage_mode == true

    segment_path =
      write_archive_fmp4_segment_at_unix(
        Path.join(volume.root, "segments"),
        camera.name,
        segment_unix
      )

    relative =
      Path.relative_to(segment_path, Path.join([volume.root, "segments", camera.name]))

    SegmentIndex.segment_created(camera.name, segment_path, %{
      relative: relative,
      volume_id: volume.id,
      layout: :archive_fmp4,
      duration: 4,
      duration_exact: true
    })

    wait_for_total_count(camera.name, 1)
    assert :sys.get_state(pid).ranges == [%{from: segment_unix, duration: 4}]

    File.rm!(segment_path)

    SegmentIndex.retention_deleted(camera.name, %{
      hour_keys: [Path.dirname(relative)],
      segment_paths: [segment_path]
    })

    wait_for_total_count(camera.name, 0)
    assert :sys.get_state(pid).ranges == []

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "dedupes catalog entries and local live entries by segment path", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume = %Volume{id: "dvr-a", root: Path.join(root, "volume-a")}
    segment_unix_ms = 1_778_342_400_707
    segment_unix = div(segment_unix_ms, 1_000)

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    segment_path =
      write_archive_fmp4_segment_at_unix_ms(
        Path.join(volume.root, "segments"),
        camera.name,
        segment_unix_ms
      )

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: online_status([volume]))

    pid = start_supervised!({SegmentIndex, camera})
    assert :sys.get_state(pid).catalog_storage_mode == true

    relative =
      Path.relative_to(segment_path, Path.join([volume.root, "segments", camera.name]))

    SegmentIndex.segment_created(camera.name, segment_path, %{
      writer_committed: true,
      relative: relative,
      volume_id: volume.id,
      layout: :archive_fmp4,
      unix: segment_unix,
      hour_key: Path.dirname(relative),
      duration: 4,
      duration_exact: true
    })

    wait_for_total_count(camera.name, 1)

    assert %{total_count: 1, entries: [%{relative: ^relative}]} =
             SegmentIndex.live_entries(camera.name, 6)

    assert {:ok, playlist} = SegmentIndex.live_playlist(camera.name, 6)

    media_basename =
      relative
      |> Path.basename()
      |> String.replace_suffix(".fmp4", ".mp4")

    assert playlist
           |> String.split("\n", trim: true)
           |> Enum.filter(&(not String.starts_with?(&1, "#")))
           |> Enum.count(&String.contains?(&1, media_basename)) == 1

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "syncs lazy recent entries before inserting an out-of-order segment", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    current_hour = current_hour_base()

    first_segment_path = write_segment(dvr_root, camera.name, current_hour, 60)
    write_segment(dvr_root, camera.name, current_hour, 64)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 2)

    fourth_segment_path = write_segment(dvr_root, camera.name, current_hour, 72)
    SegmentIndex.segment_created(camera.name, fourth_segment_path)
    wait_for_total_count(camera.name, 3)

    third_segment_path = write_segment(dvr_root, camera.name, current_hour, 68)
    SegmentIndex.segment_created(camera.name, third_segment_path)
    wait_for_total_count(camera.name, 4)

    {:ok, first_unix} = Timestamps.parse_segment_filename(Path.basename(first_segment_path))
    state = :sys.get_state(pid)
    entries = :array.to_list(state.entries_array)

    assert state.recent_hour_entries_dirty == false

    assert Enum.map(entries, &Path.basename(&1.relative)) == [
             Path.basename(first_segment_path),
             segment_filename(current_hour, 64),
             Path.basename(third_segment_path),
             Path.basename(fourth_segment_path)
           ]

    assert SegmentIndex.ranges(camera.name) == [%{from: first_unix, duration: 16}]

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "keeps explicit storage local live cache bounded before catalog files are written", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    root = Path.dirname(dvr_root)
    volume = %Volume{id: "dvr-a", root: Path.join(root, "volume-a")}
    first_unix = 1_778_342_400

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _old_state -> config end)

    pid = start_supervised!({SegmentIndex, camera})
    assert :sys.get_state(pid).catalog_storage_mode == true

    last_path =
      0..70
      |> Enum.reduce(nil, fn index, _last_path ->
        segment_path =
          write_archive_fmp4_segment_at_unix(
            Path.join(volume.root, "segments"),
            camera.name,
            first_unix + index * 4
          )

        relative =
          Path.relative_to(segment_path, Path.join([volume.root, "segments", camera.name]))

        SegmentIndex.segment_created(camera.name, segment_path, %{
          relative: relative,
          volume_id: volume.id,
          layout: :archive_fmp4,
          duration: 4,
          duration_exact: true
        })

        segment_path
      end)

    wait_for_latest_basename(camera.name, Path.basename(last_path))

    state = :sys.get_state(pid)
    entries = :array.to_list(state.entries_array)

    assert state.total_count == length(entries)
    assert length(entries) <= 128

    assert Path.basename(SegmentIndex.latest_entry(camera.name).relative) ==
             Path.basename(last_path)

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "inserts out-of-order recent segments in sorted order", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    Application.put_env(:sesame_dvr, :segment_index_full_refresh_ms, 60_000)
    Application.put_env(:sesame_dvr, :segment_index_reconcile_check_ms, 60_000)

    historical_hour = local_hour_dir(-3 * 3_600)
    current_hour = current_hour_base()

    historical_path = write_segment(dvr_root, camera.name, historical_hour, 0)
    first_path = write_segment(dvr_root, camera.name, current_hour, 60)
    third_path = write_segment(dvr_root, camera.name, current_hour, 68)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 3)
    wait_for_index_idle(pid)

    before_state = :sys.get_state(pid)
    before_historical_entries = before_state.historical_entries

    before_historical_basenames =
      Enum.map(before_historical_entries, &Path.basename(&1.relative))

    assert Path.basename(historical_path) in before_historical_basenames

    second_path = write_segment(dvr_root, camera.name, current_hour, 64)
    SegmentIndex.segment_created(camera.name, second_path)
    wait_for_total_count(camera.name, 4)

    state = :sys.get_state(pid)
    entries = :array.to_list(state.entries_array)

    historical_basenames = Enum.map(state.historical_entries, &Path.basename(&1.relative))
    assert Path.basename(historical_path) in historical_basenames

    assert Enum.map(entries, &Path.basename(&1.relative)) == [
             Path.basename(historical_path),
             Path.basename(first_path),
             Path.basename(second_path),
             Path.basename(third_path)
           ]

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "defers recent metadata reconciliation while segment event is still within mtime grace",
       %{
         dvr_root: dvr_root,
         camera: camera
       } do
    Application.put_env(:sesame_dvr, :segment_index_full_refresh_ms, 60_000)
    Application.put_env(:sesame_dvr, :segment_index_recent_reconciliation_enabled, true)
    Application.put_env(:sesame_dvr, :segment_index_reconcile_check_ms, 25)
    Application.put_env(:sesame_dvr, :segment_index_recent_mtime_grace_ms, 5_000)

    current_hour = current_hour_base()

    write_segment(dvr_root, camera.name, current_hour, 60)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 1)
    wait_for_index_idle(pid)

    second_segment_path = write_segment(dvr_root, camera.name, current_hour, 64)
    Process.sleep(150)

    assert total_count(camera.name) == 1

    refute Enum.any?(
             EventLogStore.list(200),
             &(&1.event == "segment_index_recent_reconcile_needed" and
                 &1.camera == camera.name)
           )

    SegmentIndex.segment_created(camera.name, second_segment_path)
    wait_for_total_count(camera.name, 2)
    Process.sleep(100)

    refute Enum.any?(
             EventLogStore.list(200),
             &(&1.event == "segment_index_recent_reconcile_needed" and
                 &1.camera == camera.name)
           )

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "keeps disabled camera indexes idle until runtime starts", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    Application.put_env(:sesame_dvr, :segment_index_full_refresh_ms, 60_000)
    Application.put_env(:sesame_dvr, :segment_index_reconcile_check_ms, 25)

    camera = %{camera | enabled: false}
    current_hour = local_hour_dir(0)

    write_segment(dvr_root, camera.name, current_hour, 0)

    pid = start_supervised!({SegmentIndex, camera})
    Process.sleep(100)

    assert total_count(camera.name) == 0
    assert :sys.get_state(pid).runtime_active == false

    SegmentIndex.archive_changed(camera.name, "manual archive notification")
    Process.sleep(100)

    assert total_count(camera.name) == 0
    assert :sys.get_state(pid).runtime_active == false

    SegmentIndex.archive_changed(camera.name, :runtime_start)
    wait_for_total_count(camera.name, 1)

    assert :sys.get_state(pid).runtime_active == true

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "runtime_stopped disables missed-event reconciliation until runtime starts again", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    Application.put_env(:sesame_dvr, :segment_index_full_refresh_ms, 60_000)
    Application.put_env(:sesame_dvr, :segment_index_reconcile_check_ms, 25)

    current_hour = local_hour_dir(0)

    write_segment(dvr_root, camera.name, current_hour, 0)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 1)
    wait_for_index_idle(pid)

    SegmentIndex.runtime_stopped(camera.name)
    Process.sleep(1_100)
    write_segment(dvr_root, camera.name, current_hour, 4)
    Process.sleep(100)

    assert total_count(camera.name) == 1
    assert :sys.get_state(pid).runtime_active == false

    SegmentIndex.archive_changed(camera.name, :runtime_start)
    wait_for_total_count(camera.name, 2)

    assert :sys.get_state(pid).runtime_active == true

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

    entries = SegmentIndex.entries_in_range(camera.name, 0, 9_999_999_999)

    assert Enum.all?(entries, fn entry ->
             not String.ends_with?(entry.relative, Path.basename(historical_path))
           end)

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "drops retention-deleted segments after cleanup notification", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    Application.put_env(:sesame_dvr, :segment_index_full_refresh_ms, 60_000)

    now = NaiveDateTime.local_now() |> NaiveDateTime.truncate(:second)
    old_path = write_segment(dvr_root, camera.name, NaiveDateTime.add(now, -120, :second), 0)
    retained_path = write_segment(dvr_root, camera.name, NaiveDateTime.add(now, -10, :second), 0)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 2)
    wait_for_index_idle(pid)
    EventLogStore.clear()
    ReconciliationProfiler.reset()

    retention_camera = %{camera | retention_days: 60 / 86_400}

    Cleaner.cleanup(dvr_root, [retention_camera], System.system_time(:millisecond))

    refute File.exists?(old_path)
    assert File.exists?(retained_path)
    wait_for_total_count(camera.name, 1)

    entries = SegmentIndex.entries_in_range(camera.name, 0, 9_999_999_999)
    assert Enum.map(entries, &Path.basename(&1.relative)) == [Path.basename(retained_path)]

    assert wait_for_log_event("segment_index_retention_delete_applied", camera.name)

    refute Enum.any?(
             EventLogStore.list(200),
             &(&1.event == "segment_index_reconcile_started" and &1.camera == camera.name)
           )

    profile = ReconciliationProfiler.profile(limit: 10)
    refute Enum.any?(profile.byStage, &(&1.stage in ["queue", "work_scan", "apply_scan"]))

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

  test "keeps compact entries in GenServer state while hydrating public responses", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    current_hour = local_hour_dir(0)

    segment_path = write_segment(dvr_root, camera.name, current_hour, 0)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 1)

    state = :sys.get_state(pid)
    entries = :array.to_list(state.entries_array)

    refute Map.has_key?(state, :segment_relatives)
    assert [%{relative: relative} = compact_entry] = entries
    refute Map.has_key?(compact_entry, :full_path)
    assert Enum.all?(state.historical_entries, &(not Map.has_key?(&1, :full_path)))

    assert [%{full_path: ^segment_path, relative: ^relative}] =
             SegmentIndex.entries_in_range(camera.name, 0, 9_999_999_999)

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "builds HLS media playlists directly from native resource when available", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    if NativeSegmentIndex.enabled?() do
      current_hour = local_hour_dir(0)
      first_path = write_segment(dvr_root, camera.name, current_hour, 0)
      second_path = write_segment(dvr_root, camera.name, current_hour, 4)
      third_path = write_segment(dvr_root, camera.name, current_hour, 8)
      {:ok, first_unix} = Timestamps.parse_segment_filename(Path.basename(first_path))
      {:ok, third_unix} = Timestamps.parse_segment_filename(Path.basename(third_path))

      pid = start_supervised!({SegmentIndex, camera})
      wait_for_total_count(camera.name, 3)

      assert {:ok, archive_playlist} =
               SegmentIndex.archive_playlist(camera.name, first_unix, third_unix)

      assert archive_playlist =~ "#EXT-X-PLAYLIST-TYPE:VOD\n"
      assert archive_playlist =~ "#EXT-X-MAP:URI=\"/dvr/#{camera.name}/init.mp4\""

      assert archive_playlist =~
               "/dvr/#{camera.name}/#{Path.relative_to(first_path, Path.join(dvr_root, camera.name))}"

      assert archive_playlist =~
               "/dvr/#{camera.name}/#{Path.relative_to(second_path, Path.join(dvr_root, camera.name))}"

      assert archive_playlist =~
               "/dvr/#{camera.name}/#{Path.relative_to(third_path, Path.join(dvr_root, camera.name))}"

      assert String.ends_with?(archive_playlist, "#EXT-X-ENDLIST")

      assert {:ok, live_playlist} = SegmentIndex.live_playlist(camera.name, 2)
      assert live_playlist =~ "#EXT-X-MEDIA-SEQUENCE:1\n"
      refute live_playlist =~ "#EXT-X-ENDLIST"

      if Process.alive?(pid), do: GenServer.stop(pid)
    else
      assert true
    end
  end

  test "indexes archive fMP4 self-initializing fmp4 segments", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    base = DateTime.utc_now() |> DateTime.truncate(:second)
    first_path = write_archive_fmp4_segment(dvr_root, camera.name, base, 0)
    second_path = write_archive_fmp4_segment(dvr_root, camera.name, base, 4)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 2)

    live_snapshot = SegmentIndex.live_entries(camera.name, 2)

    assert Enum.map(live_snapshot.entries, &Path.basename(&1.relative)) == [
             Path.basename(first_path),
             Path.basename(second_path)
           ]

    first_unix = DateTime.to_unix(base)

    assert [%{relative: relative, layout: :archive_fmp4} | _rest] =
             SegmentIndex.entries_in_range(camera.name, first_unix, first_unix + 4)

    assert relative =~ ".fmp4"

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "ignores init-only archive fMP4 fmp4 segments", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    base = DateTime.utc_now() |> DateTime.truncate(:second)
    valid_path = write_archive_fmp4_segment(dvr_root, camera.name, base, 0)
    init_only_path = write_init_only_archive_fmp4_segment(dvr_root, camera.name, base, 4)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 1)

    assert %{entries: [%{relative: relative}], total_count: 1} =
             SegmentIndex.live_entries(camera.name, 10)

    assert Path.basename(relative) == Path.basename(valid_path)

    SegmentIndex.segment_created(camera.name, init_only_path)
    Process.sleep(25)
    assert SegmentIndex.live_entries(camera.name, 10).total_count == 1

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "trusts writer-committed archive fMP4 segment events", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    unix = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_unix()
    segment_path = write_archive_fmp4_segment_at_unix(dvr_root, camera.name, unix)
    relative = Path.relative_to(segment_path, Path.join(dvr_root, camera.name))
    hour_key = relative |> Path.split() |> Enum.take(4) |> Path.join()
    File.write!(segment_path, "already validated by writer")

    pid = start_supervised!({SegmentIndex, camera})
    Process.sleep(25)
    assert SegmentIndex.live_entries(camera.name, 10).total_count == 0

    SegmentIndex.segment_created(camera.name, segment_path, %{
      duration: 4.0,
      duration_exact: true,
      writer_committed: true,
      relative: relative,
      layout: :archive_fmp4,
      unix: unix,
      hour_key: hour_key
    })

    wait_for_total_count(camera.name, 1)

    assert %{relative: relative, layout: :archive_fmp4, duration: 4.0} =
             SegmentIndex.latest_entry(camera.name)

    assert Path.basename(relative) == Path.basename(segment_path)

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "applies retention deletes for historical prefix without losing newer entries", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    historical_hour = local_hour_dir(-3 * 3_600)
    current_hour = local_hour_dir(0)

    first = write_segment(dvr_root, camera.name, historical_hour, 0)
    second = write_segment(dvr_root, camera.name, historical_hour, 4)
    third = write_segment(dvr_root, camera.name, historical_hour, 8)
    current = write_segment(dvr_root, camera.name, current_hour, 0)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 4)
    wait_for_index_idle(pid)

    File.rm!(first)
    File.rm!(second)
    SegmentIndex.retention_deleted(camera.name, %{segment_paths: [first, second]})

    wait_for_total_count(camera.name, 2)

    assert Enum.map(
             SegmentIndex.live_entries(camera.name, 2).entries,
             &Path.basename(&1.relative)
           ) ==
             [Path.basename(third), Path.basename(current)]

    {:ok, third_unix} = Timestamps.parse_segment_filename(Path.basename(third))
    assert [%{from: ^third_unix} | _rest] = SegmentIndex.ranges(camera.name)

    state = :sys.get_state(pid)
    assert state.total_count == 2

    historical_basenames = Enum.map(state.historical_entries, &Path.basename(&1.relative))
    assert Path.basename(third) in historical_basenames
    refute Path.basename(first) in historical_basenames
    refute Path.basename(second) in historical_basenames

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "retention delete falls back for non-prefix historical removals", %{
    dvr_root: dvr_root,
    camera: camera
  } do
    historical_hour = local_hour_dir(-3 * 3_600)

    first = write_segment(dvr_root, camera.name, historical_hour, 0)
    second = write_segment(dvr_root, camera.name, historical_hour, 4)
    third = write_segment(dvr_root, camera.name, historical_hour, 8)

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_total_count(camera.name, 3)
    wait_for_index_idle(pid)

    File.rm!(second)
    SegmentIndex.retention_deleted(camera.name, %{segment_paths: [second]})

    wait_for_total_count(camera.name, 2)

    assert Enum.map(
             SegmentIndex.live_entries(camera.name, 3).entries,
             &Path.basename(&1.relative)
           ) ==
             [Path.basename(first), Path.basename(third)]

    if Process.alive?(pid), do: GenServer.stop(pid)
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

  defp total_count(camera_name) do
    camera_name
    |> SegmentIndex.live_entries(0)
    |> Map.fetch!(:total_count)
  end

  defp wait_for_state_total_count(pid, expected_count, attempts \\ 40)

  defp wait_for_state_total_count(_pid, _expected_count, 0) do
    flunk("segment index state did not reach expected count in time")
  end

  defp wait_for_state_total_count(pid, expected_count, attempts) do
    %{total_count: total_count} = :sys.get_state(pid)

    if total_count == expected_count do
      :ok
    else
      Process.sleep(25)
      wait_for_state_total_count(pid, expected_count, attempts - 1)
    end
  end

  defp segment_index_state_entries(pid) do
    pid
    |> :sys.get_state()
    |> Map.fetch!(:entries_array)
    |> :array.to_list()
    |> Enum.reject(&is_nil/1)
  end

  defp wait_for_log_event(event_name, camera_name, attempts \\ 40)

  defp wait_for_log_event(event_name, camera_name, 0) do
    flunk("event #{event_name} for #{camera_name} was not logged in time")
  end

  defp wait_for_log_event(event_name, camera_name, attempts) do
    case Enum.find(
           EventLogStore.list(200),
           &(&1.event == event_name and &1.camera == camera_name)
         ) do
      nil ->
        Process.sleep(25)
        wait_for_log_event(event_name, camera_name, attempts - 1)

      event ->
        event
    end
  end

  defp wait_for_latest_basename(camera_name, basename, attempts \\ 40)

  defp wait_for_latest_basename(_camera_name, basename, 0) do
    flunk("segment index did not expose latest entry #{basename} in time")
  end

  defp wait_for_latest_basename(camera_name, basename, attempts) do
    case SegmentIndex.latest_entry(camera_name) do
      %{relative: relative} when is_binary(relative) ->
        if Path.basename(relative) == basename do
          :ok
        else
          Process.sleep(25)
          wait_for_latest_basename(camera_name, basename, attempts - 1)
        end

      _other ->
        Process.sleep(25)
        wait_for_latest_basename(camera_name, basename, attempts - 1)
    end
  end

  defp wait_for_index_idle(pid, attempts \\ 40)

  defp wait_for_index_idle(_pid, 0) do
    flunk("segment index did not become idle in time")
  end

  defp wait_for_index_idle(pid, attempts) do
    state = :sys.get_state(pid)

    if state.refresh_in_progress == false and state.reconciliation_in_progress == false and
         state.reconcile_current == nil and state.reconcile_queue == [] do
      :ok
    else
      Process.sleep(25)
      wait_for_index_idle(pid, attempts - 1)
    end
  end

  defp wait_for_heap_shrink_timer_cleared(pid, attempts \\ 40)

  defp wait_for_heap_shrink_timer_cleared(_pid, 0) do
    flunk("segment index heap shrink timer did not fire in time")
  end

  defp wait_for_heap_shrink_timer_cleared(pid, attempts) do
    state = :sys.get_state(pid)

    if state.heap_shrink_timer_ref == nil and state.heap_shrink_token == nil do
      :ok
    else
      Process.sleep(25)
      wait_for_heap_shrink_timer_cleared(pid, attempts - 1)
    end
  end

  defp local_hour_dir(offset_seconds) do
    NaiveDateTime.local_now()
    |> NaiveDateTime.add(offset_seconds, :second)
    |> NaiveDateTime.truncate(:second)
  end

  defp current_hour_base do
    now = NaiveDateTime.local_now() |> NaiveDateTime.truncate(:second)
    %{now | minute: 0, second: 0}
  end

  defp write_segment(dvr_root, camera_name, naive, second_offset) do
    segment_time = NaiveDateTime.add(naive, second_offset, :second)
    day_dir = [pad(segment_time.year, 4), pad(segment_time.month), pad(segment_time.day)]
    hour_dir = segment_time.hour |> Integer.to_string() |> String.pad_leading(2, "0")
    segment_dir = Path.join([dvr_root, camera_name | day_dir] ++ [hour_dir])

    File.mkdir_p!(segment_dir)

    segment_path = Path.join(segment_dir, segment_filename(segment_time, 0))
    File.write!(segment_path, valid_fmp4())
    segment_path
  end

  defp write_archive_fmp4_segment(dvr_root, camera_name, %DateTime{} = datetime, second_offset) do
    segment_time = DateTime.add(datetime, second_offset, :second)
    write_archive_fmp4_segment_at_unix(dvr_root, camera_name, DateTime.to_unix(segment_time))
  end

  defp write_archive_fmp4_segment_at_unix(dvr_root, camera_name, unix) do
    write_archive_fmp4_segment_at_unix_ms(dvr_root, camera_name, unix * 1_000)
  end

  defp write_archive_fmp4_segment_at_unix(dvr_root, camera_name, unix, base_decode_time) do
    write_archive_fmp4_segment_at_unix_ms(dvr_root, camera_name, unix * 1_000, base_decode_time)
  end

  defp write_archive_fmp4_segment_at_unix_ms(
         dvr_root,
         camera_name,
         unix_ms,
         base_decode_time \\ 123
       ) do
    segment_time = DateTime.from_unix!(unix_ms, :millisecond)

    segment_dir =
      Path.join([
        dvr_root,
        camera_name,
        pad(segment_time.year, 4),
        pad(segment_time.month),
        pad(segment_time.day),
        pad(segment_time.hour)
      ])

    File.mkdir_p!(segment_dir)

    segment_path = Path.join(segment_dir, "#{unix_ms}.fmp4")
    File.write!(segment_path, valid_fmp4(base_decode_time))
    segment_path
  end

  defp live_hls_relative(%Volume{} = volume, camera_name, segment_path) do
    segment_path
    |> Path.relative_to(Path.join([volume.root, "segments", camera_name]))
    |> String.replace(~r/\.fmp4\z/, ".mp4")
  end

  defp notify_committed_archive_fmp4(%Camera{} = camera, %Volume{} = volume, segment_path, unix) do
    relative = Path.relative_to(segment_path, Path.join([volume.root, "segments", camera.name]))

    SegmentIndex.segment_created(camera.name, segment_path, %{
      relative: relative,
      volume_id: volume.id,
      layout: :archive_fmp4,
      unix: unix,
      unix_ms: unix * 1_000,
      hour_key: Path.dirname(relative),
      duration: 4,
      duration_exact: true,
      fragment_count: 1,
      writer_committed: true
    })
  end

  defp write_init_only_archive_fmp4_segment(
         dvr_root,
         camera_name,
         %DateTime{} = datetime,
         second_offset
       ) do
    segment_time = DateTime.add(datetime, second_offset, :second)

    segment_dir =
      Path.join([
        dvr_root,
        camera_name,
        pad(segment_time.year, 4),
        pad(segment_time.month),
        pad(segment_time.day),
        pad(segment_time.hour)
      ])

    File.mkdir_p!(segment_dir)

    segment_path = Path.join(segment_dir, "#{DateTime.to_unix(segment_time, :millisecond)}.fmp4")
    File.write!(segment_path, init_only_fmp4())
    segment_path
  end

  defp segment_filename(naive, second_offset) do
    segment_time = NaiveDateTime.add(naive, second_offset, :second)
    {:ok, unix} = Timestamps.local_naive_to_unix(segment_time)
    "#{unix * 1_000}.fmp4"
  end

  defp pad(value, size \\ 2) do
    value
    |> Integer.to_string()
    |> String.pad_leading(size, "0")
  end

  defp valid_fmp4(base_decode_time \\ 123) do
    [
      box("ftyp", "isom"),
      box("moov", "metadata"),
      box("styp", "msdh"),
      box("moof", box("traf", box("tfdt", <<1, 0, 0, 0, base_decode_time::64>>))),
      box("mdat", "media")
    ]
  end

  defp init_only_fmp4 do
    [box("ftyp", "isom"), box("moov", "metadata"), box("styp", "msdh")]
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end

  defp online_status(volumes) do
    %{volumes: Enum.map(volumes, &%{id: &1.id, online: true, writable: true})}
  end

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)

  defp rm_rf_retry!(path, attempts \\ 20)

  defp rm_rf_retry!(path, 0), do: File.rm_rf!(path)

  defp rm_rf_retry!(path, attempts) do
    case File.rm_rf(path) do
      {:ok, _removed} ->
        :ok

      {:error, _file, _reason} ->
        Process.sleep(25)
        rm_rf_retry!(path, attempts - 1)
    end
  end
end
