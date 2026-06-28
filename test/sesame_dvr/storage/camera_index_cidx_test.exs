defmodule SesameDvr.Storage.CameraIndexCidxTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.CameraIndexDirtyJournal
  alias SesameDvr.Storage.CameraIndexIntentFlusher
  alias SesameDvr.Storage.CameraIndexMaterializer
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.RawFileIO

  setup do
    CameraIndexCidx.clear_layout_cache()
    CameraIndexCidx.reset_metrics()
    CameraIndexIntentFlusher.reset_stats()
    RawFileIO.reset_stats()

    on_exit(fn ->
      CameraIndexCidx.clear_layout_cache()
      CameraIndexCidx.reset_metrics()
      CameraIndexIntentFlusher.reset_stats()
      RawFileIO.reset_stats()
    end)

    :ok
  end

  test "cidx batch patch has no BEAM fallback for invalid native requests" do
    assert {:error, :native_cidx_patch_unavailable} =
             CameraIndexCidx.patch_hour_changes_batch([%{path: nil}])

    assert %{
             patch: %{count: 0},
             patchBatch: %{count: 0},
             patchPhases: %{pwrite: %{count: 0}},
             rewrite: %{count: 0}
           } = CameraIndexCidx.stats()
  end

  test "legacy cidx intent flusher stays disabled even when explicitly requested" do
    volume = %Volume{id: "dvr-a", root: tmp_dir()}

    request = %{
      volume: volume,
      camera: "cam1",
      deleted_hour_keys: ["2026/05/09/12"],
      updates: [],
      opts: [camera_index_intent_flusher: true]
    }

    assert :ignore = CameraIndexIntentFlusher.start_link(camera_index_intent_flusher: true)

    assert [{:error, :legacy_camera_index_intent_flusher_disabled}] =
             CameraIndexIntentFlusher.flush_requests([request],
               camera_index_intent_flusher: true,
               timeout: 1_000
             )

    assert %{
             receivedIntents: 0,
             replacedIntents: 0,
             writtenPatches: 0,
             errors: 0,
             running: false
           } = CameraIndexIntentFlusher.stats()

    assert %{patch: %{count: 0}, patchPhases: %{pwrite: %{count: 0}}} =
             CameraIndexCidx.stats()
  end

  test "actual cidx latest archive lookup returns max durable segment by camera" do
    root = tmp_dir()
    on_exit(fn -> File.rm_rf(root) end)

    unique = System.unique_integer([:positive])
    camera = "cam-cidx-latest-#{unique}"
    live_buffer_only_camera = "cam-cidx-live-buffer-#{unique}"
    missing_camera = "cam-cidx-missing-#{unique}"
    old_volume = %Volume{id: "dvr-cidx-latest-old-#{unique}", root: root}
    new_volume = %Volume{id: "dvr-cidx-latest-new-#{unique}", root: root}

    old_ms = DateTime.to_unix(~U[2026-06-26 10:00:00Z], :millisecond)
    new_ms = DateTime.to_unix(~U[2026-06-26 10:05:00Z], :millisecond)
    live_buffer_ms = DateTime.to_unix(~U[2026-06-26 10:10:00Z], :millisecond)

    ActualIndexState.segment_committed(
      old_volume,
      camera,
      "2026/06/26/10",
      Path.join([root, "segments", camera, "2026/06/26/10"]),
      "#{old_ms}.fmp4",
      %{unix_ms: old_ms, duration_ms: 4_000, bytes: 1}
    )

    ActualIndexState.segment_committed(
      new_volume,
      camera,
      "2026/06/26/10",
      Path.join([root, "segments", camera, "2026/06/26/10"]),
      "#{new_ms}.fmp4",
      %{unix_ms: new_ms, duration_ms: 4_000, bytes: 1}
    )

    ActualIndexState.live_buffer_segment_committed(
      new_volume,
      live_buffer_only_camera,
      "2026/06/26/10",
      Path.join([root, "live-buffer", live_buffer_only_camera, "2026/06/26/10"]),
      "#{live_buffer_ms}.fmp4",
      %{unix_ms: live_buffer_ms, duration_ms: 4_000, bytes: 1}
    )

    latest =
      ActualIndexState.latest_archive_unix_by_camera([
        camera,
        live_buffer_only_camera,
        missing_camera
      ])

    assert latest[camera] == div(new_ms, 1_000)
    refute Map.has_key?(latest, live_buffer_only_camera)
    refute Map.has_key?(latest, missing_camera)
  end

  test "cidx recovery hint deleted record recovers from absent HIDX, not journal delta" do
    root = tmp_dir()
    on_exit(fn -> File.rm_rf(root) end)

    unique = System.unique_integer([:positive])
    volume = %Volume{id: "dvr-native-dirty-#{unique}", root: root}
    camera = "cam-native-dirty-#{unique}"
    hour_key = "2026/06/26/15"
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    hidx_path = Path.join(hour_path, ".hour_index.test.hidx")
    journal_generation = 9_000_000_000

    write_cidx_recovery_hint!(
      root,
      :deleted,
      journal_generation,
      volume.id,
      camera,
      hour_key,
      hour_path,
      hidx_path
    )

    assert %{pendingCameras: 1, pendingHours: 1} =
             CameraIndexDirtyJournal.replay_volume(volume,
               native_cidx_materializer: true,
               camera_index_dirty_journal: true
             )

    assert [
             %{
               volume_id: volume_id,
               camera: ^camera,
               generation: actual_generation,
               entries: [entry]
             }
           ] = ActualIndexState.cidx_deltas([{volume.id, camera}])

    assert volume_id == volume.id
    assert is_integer(actual_generation)
    refute actual_generation == journal_generation
    assert entry.state == :deleted
    assert entry.hour_key == hour_key
    assert entry.hour_path == hour_path
    assert entry.generation == actual_generation
    assert entry.hidx_status == "hidx_materialized"

    refute File.exists?(
             Path.join([root, ".sesame-dvr", "camera-index-dirty", "cidx-hint-test.log"])
           )
  end

  test "cidx recovery hint present record reloads summary from HIDX file" do
    root = tmp_dir()
    on_exit(fn -> File.rm_rf(root) end)

    unique = System.unique_integer([:positive])
    volume = %Volume{id: "dvr-native-dirty-present-#{unique}", root: root}
    camera = "cam-native-dirty-present-#{unique}"
    hour_key = "2026/06/26/16"
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    writer_id = HourIndex.writer_id_for_volume(volume)
    File.mkdir_p!(hour_path)

    segment_ms = [
      DateTime.to_unix(~U[2026-06-26 16:00:00Z], :millisecond),
      DateTime.to_unix(~U[2026-06-26 16:01:00Z], :millisecond)
    ]

    Enum.with_index(segment_ms, 3)
    |> Enum.each(fn {unix_ms, bytes} ->
      File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), String.duplicate("x", bytes))
    end)

    assert {:ok, hidx_hour_index} =
             HourIndex.ensure(camera, hour_key, hour_path,
               hour_index_writer_id: writer_id,
               actual_index_internal?: true,
               compression_level: 0
             )

    actual_bytes = get_in(hidx_hour_index, [:summary, :bytes])
    journal_generation = 9_000_000_000

    write_term_dirty_record!(root, %{
      state: :present,
      volume_id: volume.id,
      volume_root: root,
      camera: camera,
      hour_key: hour_key,
      hour_path: hour_path,
      generation: journal_generation,
      hour_index: %{
        generation: journal_generation,
        summary: %{count: 999, bytes: 999_999},
        segments: []
      }
    })

    assert %{pendingCameras: 1, pendingHours: 1} =
             CameraIndexDirtyJournal.replay_volume(volume,
               native_cidx_materializer: true,
               camera_index_dirty_journal: true
             )

    assert [
             %{
               volume_id: volume_id,
               camera: ^camera,
               generation: actual_generation,
               entries: [entry]
             }
           ] = ActualIndexState.cidx_deltas([{volume.id, camera}])

    assert volume_id == volume.id
    assert is_integer(actual_generation)
    refute actual_generation == journal_generation
    assert entry.state == :present
    assert entry.generation == actual_generation
    assert entry.hour_key == hour_key
    assert entry.hour_path == hour_path
    assert entry.hidx_status == "hidx_materialized"
    assert get_in(entry, [:hour_index, :summary, :count]) == 2
    assert get_in(entry, [:hour_index, :summary, :bytes]) == actual_bytes

    refute File.exists?(
             Path.join([root, ".sesame-dvr", "camera-index-dirty", "cidx-term-test.log"])
           )
  end

  test "cidx recovery hint slice cleanup enqueues fixed files" do
    root = tmp_dir()
    on_exit(fn -> File.rm_rf(root) end)

    fixed_path = Path.join([root, ".sesame-dvr", "camera-index-dirty", "cidx-hint-fixed.log"])
    File.mkdir_p!(Path.dirname(fixed_path))
    File.write!(fixed_path, "fixed")

    test_pid = self()

    assert :ok =
             CameraIndexDirtyJournal.finish_materialization_slice(
               %{files: [fixed_path]},
               delete_queue_fun: fn tasks ->
                 send(test_pid, {:hint_delete_tasks, tasks})
                 :ok
               end
             )

    assert_receive {:hint_delete_tasks, [task]}
    assert task.path == fixed_path
    assert task.type == :file
    assert task.source == :cidx_recovery_hint_cleanup
  end

  test "materializer writes full actual cidx summary without hidx fallback read" do
    root = tmp_dir()
    on_exit(fn -> File.rm_rf(root) end)

    previous_enabled = Map.get(CameraIndexMaterializer.stats(500), :enabled)
    :ok = CameraIndexMaterializer.update_runtime(%{enabled: true}, 5_000)

    on_exit(fn ->
      if is_boolean(previous_enabled) do
        _ = CameraIndexMaterializer.update_runtime(%{enabled: previous_enabled}, 5_000)
      end
    end)

    unique = System.unique_integer([:positive])
    volume = %Volume{id: "dvr-cidx-full-#{unique}", root: root}
    camera = "cam-cidx-full-#{unique}"
    hour_key = "2026/06/26/17"
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    writer_id = HourIndex.writer_id_for_volume(volume)

    File.mkdir_p!(hour_path)

    segment_ms = [
      DateTime.to_unix(~U[2026-06-26 17:00:00Z], :millisecond),
      DateTime.to_unix(~U[2026-06-26 17:01:00Z], :millisecond),
      DateTime.to_unix(~U[2026-06-26 17:02:00Z], :millisecond)
    ]

    Enum.with_index(segment_ms, 1)
    |> Enum.each(fn {unix_ms, index} ->
      File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), String.duplicate("x", index))
    end)

    assert %{generation: _hidx_generation, summary: %{count: 3, bytes: full_bytes}} =
             hour_index = HourIndex.build(camera, hour_key, hour_path, segment_duration: 4)

    tail_ms = List.last(segment_ms)
    tail_path = Path.join(hour_path, "#{tail_ms}.fmp4")

    ActualIndexState.segment_committed(
      volume,
      camera,
      hour_key,
      hour_path,
      tail_path,
      %{
        unix_ms: tail_ms,
        duration_ms: 4_000,
        bytes: 3,
        native_hour_index: hour_index
      }
    )

    assert [
             %{
               disk_state: "new",
               entries: [
                 %{
                   hour_index: %{summary: %{count: 3, bytes: ^full_bytes}},
                   hidx_status: "hidx_materialized"
                 }
               ]
             }
           ] = ActualIndexState.cidx_deltas([{volume.id, camera}])

    fallback_reads_before = Map.get(CameraIndexMaterializer.stats(500), :fallbackHourReads, 0)
    assert :ok = CameraIndexMaterializer.flush(5_000)
    fallback_reads_after = Map.get(CameraIndexMaterializer.stats(500), :fallbackHourReads, 0)
    assert fallback_reads_after == fallback_reads_before

    cidx_path =
      volume
      |> CameraIndex.path(camera, writer_id: writer_id)
      |> CameraIndexCidx.path_for_term_path()

    assert {:ok, cidx} = CameraIndexCidx.load(cidx_path, volume.id, camera, writer_id)
    assert [%{segment_count: 3, bytes: ^full_bytes}] = Map.fetch!(cidx.hours, hour_key)

    assert {:ok, snapshot} = ActualIndexState.cidx_camera_snapshot(volume, camera)
    assert get_in(snapshot, [:hours, hour_key, :hour_index, :summary, :count]) == 3
    assert get_in(snapshot, [:hours, hour_key, :hour_index, :summary, :bytes]) == full_bytes

    next_hour_key = "2026/06/26/18"
    next_hour_path = Path.join([root, "segments", camera | String.split(next_hour_key, "/")])
    File.mkdir_p!(next_hour_path)
    next_ms = DateTime.to_unix(~U[2026-06-26 18:00:00Z], :millisecond)
    next_path = Path.join(next_hour_path, "#{next_ms}.fmp4")
    File.write!(next_path, "yyyy")

    assert %{summary: %{count: 1, bytes: 4}} =
             next_hour_index =
             HourIndex.build(camera, next_hour_key, next_hour_path, segment_duration: 4)

    ActualIndexState.segment_committed(
      volume,
      camera,
      next_hour_key,
      next_hour_path,
      next_path,
      %{
        unix_ms: next_ms,
        duration_ms: 4_000,
        bytes: 4,
        native_hour_index: next_hour_index
      }
    )

    assert [%{disk_state: "mirror", disk_header: disk_header}] =
             ActualIndexState.cidx_deltas([{volume.id, camera}])

    refute is_nil(disk_header)
    assert :ok = CameraIndexMaterializer.flush(5_000)
    assert {:ok, cidx} = CameraIndexCidx.load(cidx_path, volume.id, camera, writer_id)
    assert Map.has_key?(cidx.hours, hour_key)
    assert Map.has_key?(cidx.hours, next_hour_key)
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "camera_index_cidx_test_#{System.unique_integer([:positive])}")
  end

  defp write_cidx_recovery_hint!(
         root,
         state,
         generation,
         volume_id,
         camera,
         hour_key,
         hour_path,
         hidx_path,
         filename \\ "cidx-hint-test.log"
       ) do
    dir = Path.join([root, ".sesame-dvr", "camera-index-dirty"])
    File.mkdir_p!(dir)

    state_byte =
      case state do
        :present -> 1
        :deleted -> 2
      end

    strings = [volume_id, root, camera, hour_key, hour_path, hidx_path]
    sizes = Enum.map(strings, &byte_size/1)
    queued_ms = System.system_time(:millisecond)

    payload = [
      <<3, state_byte, generation::unsigned-64, queued_ms::signed-64>>,
      Enum.map(sizes, &<<&1::16>>),
      strings
    ]

    payload = IO.iodata_to_binary(payload)

    path = Path.join(dir, filename)
    File.write!(path, <<byte_size(payload)::32, payload::binary>>)
    path
  end

  defp write_term_dirty_record!(root, fields) when is_map(fields) do
    dir = Path.join([root, ".sesame-dvr", "camera-index-dirty"])
    File.mkdir_p!(dir)

    payload = :erlang.term_to_binary({:put, fields})

    File.write!(
      Path.join(dir, "cidx-term-test.log"),
      <<byte_size(payload)::32, payload::binary>>
    )
  end
end
