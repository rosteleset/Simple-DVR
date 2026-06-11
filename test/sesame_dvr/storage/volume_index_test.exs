defmodule SesameDvr.Storage.VolumeIndexTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.CameraIndexCache
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Storage.VolumeIndexMaterializer

  test "rebuild prefers existing camera indexes unless indexes are forced from files" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    camera = "cam1"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000

    write_segment(volume.root, camera, "2026/05/09/12", first_ms)
    second_path = write_segment(volume.root, camera, "2026/05/09/12", second_ms)

    assert {:ok, %{segment_count: 2}} = CameraIndex.rebuild(volume, camera)

    File.rm!(second_path)
    CameraIndexCache.clear()
    HourIndexCache.clear()

    assert {:ok, index} = VolumeIndex.rebuild(volume, rebuild_preview_indexes: false)
    assert %{segment_count: 2} = index.cameras[camera]

    CameraIndexCache.clear()
    HourIndexCache.clear()

    assert {:ok, forced_index} =
             VolumeIndex.rebuild(volume,
               rebuild_preview_indexes: false,
               rebuild_hour_indexes: true
             )

    assert %{segment_count: 1} = forced_index.cameras[camera]

    on_exit(fn ->
      CameraIndexCache.clear()
      HourIndexCache.clear()
      File.rm_rf(root)
    end)
  end

  test "rebuild falls back to existing hour indexes when camera index is missing" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    camera = "cam1"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000

    write_segment(volume.root, camera, "2026/05/09/12", first_ms)
    second_path = write_segment(volume.root, camera, "2026/05/09/12", second_ms)

    assert {:ok, %{segment_count: 2}} = CameraIndex.rebuild(volume, camera)

    volume
    |> CameraIndex.paths(camera)
    |> Enum.each(fn index_path ->
      File.rm(index_path)
      File.rm(CameraIndexCidx.path_for_term_path(index_path))
    end)

    File.rm!(second_path)
    CameraIndexCache.clear()
    HourIndexCache.clear()

    assert {:ok, index} = VolumeIndex.rebuild(volume, rebuild_preview_indexes: false)
    assert %{segment_count: 2} = index.cameras[camera]

    CameraIndexCache.clear()
    assert {:ok, %{segment_count: 2}} = CameraIndex.load(volume, camera)

    on_exit(fn ->
      CameraIndexCache.clear()
      HourIndexCache.clear()
      File.rm_rf(root)
    end)
  end

  test "camera rebuild can use hour summary header without loading segment payload" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    writer_id = HourIndex.writer_id_for_volume(volume)

    write_segment(volume.root, camera, hour_key, first_ms)
    write_segment(volume.root, camera, hour_key, second_ms)

    assert {:ok, %{segment_count: 2}} =
             CameraIndex.rebuild(volume, camera, hour_index_hidx_enabled: false)

    hour_path = Path.join([volume.root, "segments", camera | String.split(hour_key, "/")])
    index_path = HourIndex.path(hour_path, hour_index_writer_id: writer_id)
    payload = File.read!(index_path)
    magic = <<"SESAME_DVR_HOUR_INDEX_V2", 0>>
    magic_bytes = byte_size(magic)

    <<^magic::binary-size(magic_bytes), header_bytes::unsigned-big-integer-size(32),
      _rest::binary>> = payload

    File.write!(index_path, binary_part(payload, 0, magic_bytes + 4 + header_bytes))
    File.rm(HourIndex.hidx_path(hour_path, hour_index_writer_id: writer_id))

    assert {:ok, %{summary: %{count: 2}}} =
             HourIndex.load_summary(hour_path,
               hour_index_writer_id: writer_id,
               hour_index_hidx_enabled: false,
               load_writer_only: true
             )

    assert HourIndex.load(hour_path,
             hour_index_writer_id: writer_id,
             hour_index_hidx_enabled: false,
             load_writer_only: true
           ) == :error

    assert {:ok, %{segment_count: 2}} =
             CameraIndex.rebuild(volume, camera, hour_index_hidx_enabled: false)

    on_exit(fn ->
      CameraIndexCache.clear()
      HourIndexCache.clear()
      File.rm_rf(root)
    end)
  end

  test "camera index placements include event archive summary from hour index" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    writer_id = HourIndex.writer_id_for_volume(volume)

    write_segment(volume.root, camera, hour_key, first_ms)
    write_segment(volume.root, camera, hour_key, second_ms)

    hour_path = Path.join([volume.root, "segments", camera | String.split(hour_key, "/")])

    assert {:ok, _index} =
             HourIndex.upsert_event_range(
               camera,
               hour_key,
               hour_path,
               %{from_unix_ms: first_ms + 1_000, to_unix_ms: first_ms + 5_000},
               hour_index_writer_id: writer_id,
               validate_loaded_segments: false
             )

    assert {:ok, _camera_index} = CameraIndex.rebuild(volume, camera)
    assert {:ok, %{hours: %{^hour_key => [placement]}}} = CameraIndex.load(volume, camera)

    assert %{
             count: 1,
             from_unix_ms: event_from_ms,
             to_unix_ms: event_to_ms,
             duration_ms: 4_000,
             bytes: bytes
           } = placement.event_summary

    assert event_from_ms == first_ms + 1_000
    assert event_to_ms == first_ms + 5_000
    assert bytes > 0

    on_exit(fn ->
      CameraIndexCache.clear()
      HourIndexCache.clear()
      File.rm_rf(root)
    end)
  end

  test "strict hour-index camera rebuild does not scan segment files when summary is missing" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)

    segment_path = write_segment(volume.root, camera, hour_key, first_ms)
    hour_path = Path.dirname(segment_path)

    assert {:ok, %{segment_count: 1}} = CameraIndex.rebuild(volume, camera)

    hour_path
    |> HourIndex.paths()
    |> Enum.each(&File.rm!/1)

    CameraIndexCache.clear()
    HourIndexCache.clear()

    assert {:ok, %{hour_count: 0, segment_count: 0}} =
             CameraIndex.rebuild(volume, camera,
               prefer_existing_hour_indexes: true,
               strict_existing_hour_indexes: true
             )

    assert File.regular?(segment_path)
    assert HourIndex.paths(hour_path) == []

    on_exit(fn ->
      CameraIndexCache.clear()
      HourIndexCache.clear()
      File.rm_rf(root)
    end)
  end

  test "strict hour-index camera rebuild repairs stale hour summary ranges from indexed segments" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    writer_id = HourIndex.writer_id_for_volume(volume)

    first_path = write_segment(volume.root, camera, hour_key, first_ms)
    second_path = write_segment(volume.root, camera, hour_key, second_ms)
    hour_path = Path.dirname(first_path)

    assert {:ok, %{segment_count: 2}} =
             CameraIndex.rebuild(volume, camera, hour_index_hidx_enabled: false)

    assert {:ok, hour_index} =
             HourIndex.load(hour_path,
               hour_index_writer_id: writer_id,
               load_writer_only: true
             )

    stale_summary =
      hour_index.summary
      |> Map.put(:ranges, [
        %{from: div(first_ms, 1_000), duration: 4},
        %{from: div(second_ms, 1_000) + 60, duration: 4}
      ])

    stale_hour_index = Map.put(hour_index, :summary, stale_summary)

    assert :ok =
             HourIndex.save(hour_path, stale_hour_index,
               hour_index_writer_id: writer_id,
               hour_index_hidx_enabled: false,
               load_writer_only: true
             )

    File.rm!(first_path)
    File.rm!(second_path)
    CameraIndexCache.clear()
    HourIndexCache.clear()

    assert {:ok, rebuilt} =
             CameraIndex.rebuild(volume, camera,
               hour_index_hidx_enabled: false,
               prefer_existing_hour_indexes: true,
               strict_existing_hour_indexes: true,
               repair_existing_hour_index_summaries: true
             )

    [placement] = rebuilt.hours[hour_key]
    assert [%{from: from, duration: duration}] = placement.summary.ranges
    assert from == div(first_ms, 1_000)
    assert duration >= 8

    assert {:ok, repaired_hour} =
             HourIndex.load_summary(hour_path,
               hour_index_writer_id: writer_id,
               hour_index_hidx_enabled: false,
               load_writer_only: true
             )

    assert repaired_hour.summary.ranges == placement.summary.ranges

    on_exit(fn ->
      CameraIndexCache.clear()
      HourIndexCache.clear()
      File.rm_rf(root)
    end)
  end

  test "volume materializer uses pending camera summary without reloading CameraIndex" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    camera = "cam1"

    summary = %{
      camera: camera,
      from_unix_ms: 1_778_342_400_000,
      to_unix_ms: 1_778_342_404_000,
      latest_segment_unix_ms: 1_778_342_400_000,
      hour_count: 1,
      segment_count: 1,
      bytes: 123,
      generation: 7
    }

    CameraIndexCache.clear()
    HourIndexCache.clear()

    assert CameraIndex.load(volume, camera) == :error

    assert :ok =
             CameraIndexCache.mark_volume_index_pending(volume.id, camera, volume.root,
               camera_summary: summary
             )

    assert :ok = VolumeIndexMaterializer.flush(timeout: 5_000)
    assert {:ok, index} = VolumeIndex.load(volume)
    assert index.cameras[camera].bytes == 123
    assert index.cameras[camera].generation == 7

    on_exit(fn ->
      CameraIndexCache.clear()
      HourIndexCache.clear()
      File.rm_rf(root)
    end)
  end

  test "volume materializer cursor advances by volume before selecting oldest cameras" do
    root = tmp_dir()
    volume_a = %Volume{id: "archive-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "archive-b", root: Path.join(root, "b")}
    camera_a = "cam-a"
    camera_b = "cam-b"

    global_state =
      case Process.whereis(VolumeIndexMaterializer) do
        nil ->
          nil

        _pid ->
          state = :sys.get_state(VolumeIndexMaterializer, 2_000)
          :ok = VolumeIndexMaterializer.update_runtime(%{enabled: false}, 2_000)
          state
      end

    materializer_name =
      :"volume_index_materializer_cursor_test_#{System.unique_integer([:positive])}"

    {:ok, materializer} =
      VolumeIndexMaterializer.start_link(
        name: materializer_name,
        enabled: false,
        idle_delay_ms: 60_000,
        slice_delay_ms: 60_000,
        max_volumes_per_tick: 1,
        max_cameras_per_slice: 100
      )

    on_exit(fn ->
      stop_if_alive(materializer)

      if global_state do
        :sys.replace_state(VolumeIndexMaterializer, fn _state -> global_state end)
        _ = VolumeIndexMaterializer.update_runtime(%{}, 2_000)
      end

      CameraIndexCache.clear()
      HourIndexCache.clear()
      File.rm_rf(root)
    end)

    CameraIndexCache.clear()
    HourIndexCache.clear()

    assert :ok =
             CameraIndexCache.mark_volume_index_pending(volume_a.id, camera_a, volume_a.root,
               camera_summary: camera_summary(camera_a, 100, 1)
             )

    assert :ok =
             CameraIndexCache.mark_volume_index_pending(volume_b.id, camera_b, volume_b.root,
               camera_summary: camera_summary(camera_b, 200, 2)
             )

    assert :ok = GenServer.call(materializer, {:update_runtime, %{enabled: true}}, 2_000)

    wait_until(fn ->
      :sys.get_state(materializer, 2_000).flushes >= 1
    end)

    first_state = :sys.get_state(materializer, 2_000)
    assert first_state.last_slice_size == 1
    assert first_state.last_slice_cameras == 1
    assert first_state.pending_volumes == 1
    assert first_state.pending_cameras == 1
    assert first_state.last_cursor_total == 2

    first_loaded =
      [volume_a, volume_b]
      |> Enum.map(&VolumeIndex.load/1)
      |> Enum.count(&match?({:ok, _index}, &1))

    assert first_loaded == 1

    send(materializer, :materialize)

    wait_until(fn ->
      :sys.get_state(materializer, 2_000).flushes >= 2
    end)

    assert {:ok, index_a} = VolumeIndex.load(volume_a)
    assert {:ok, index_b} = VolumeIndex.load(volume_b)
    assert index_a.cameras[camera_a].bytes == 100
    assert index_b.cameras[camera_b].bytes == 200

    final_state = :sys.get_state(materializer, 2_000)
    assert final_state.pending_volumes == 0
    assert final_state.pending_cameras == 0
  end

  test "volume index applies camera summary upserts and deletes in one merge" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}

    current_index = %{
      version: 1,
      volume_id: volume.id,
      writer_id: HourIndex.writer_id_for_volume(volume),
      cameras: %{
        "cam1" => %{camera: "cam1", bytes: 10, hour_count: 1, segment_count: 1},
        "cam2" => %{camera: "cam2", bytes: 20, hour_count: 1, segment_count: 1}
      }
    }

    assert {:ok, index} =
             VolumeIndex.apply_camera_summary_changes(
               volume,
               current_index,
               %{"cam1" => %{camera: "cam1", bytes: 30, hour_count: 2, segment_count: 2}},
               ["cam2"]
             )

    assert index.cameras["cam1"].bytes == 30
    refute Map.has_key?(index.cameras, "cam2")
    assert index.deleted_cameras == ["cam2"]

    assert {:ok, loaded} = VolumeIndex.load(volume)
    assert loaded.cameras["cam1"].bytes == 30
    refute Map.has_key?(loaded.cameras, "cam2")
    assert loaded.deleted_cameras == ["cam2"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "rebuild reports progress while camera hours are being indexed" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    camera = "cam1"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = DateTime.to_unix(~U[2026-05-09 13:00:00Z], :millisecond)

    previous_interval =
      Application.get_env(:sesame_dvr, :storage_catalog_camera_progress_interval_ms)

    Application.put_env(:sesame_dvr, :storage_catalog_camera_progress_interval_ms, 0)
    {:ok, progress} = Agent.start(fn -> [] end)

    write_segment(volume.root, camera, "2026/05/09/12", first_ms)
    write_segment(volume.root, camera, "2026/05/09/13", second_ms)

    progress_fun = fn update ->
      Agent.update(progress, &[update | &1])
    end

    assert {:ok, index} =
             VolumeIndex.rebuild(volume,
               progress: progress_fun,
               rebuild_preview_indexes: false
             )

    assert %{segment_count: 2} = index.cameras[camera]

    updates = Agent.get(progress, & &1)

    assert Enum.any?(
             updates,
             &(Map.get(&1, :phase) == "hour_started" and
                 Map.get(&1, :currentHour) == "2026/05/09/12" and
                 Map.get(&1, :cameraHoursDone) == 0 and
                 Map.get(&1, :cameraHoursTotal) == 2 and
                 Map.get(&1, :cameraHourSegmentsTotal) == 1)
           )

    assert Enum.any?(updates, fn update ->
             schedulers = Map.get(update, :catalogSchedulerProgress, [])

             Enum.any?(
               schedulers,
               &(Map.get(&1, :cameraName) == camera and
                   Map.get(&1, :phase) == "hour_started" and
                   Map.get(&1, :currentHour) == "2026/05/09/12" and
                   Map.get(&1, :cameraHoursTotal) == 2)
             )
           end)

    assert Enum.any?(
             updates,
             &(Map.get(&1, :phase) == "hour_done" and
                 Map.get(&1, :cameraHoursDone) == 2 and
                 Map.get(&1, :segments) == 2)
           )

    on_exit(fn ->
      if is_nil(previous_interval) do
        Application.delete_env(:sesame_dvr, :storage_catalog_camera_progress_interval_ms)
      else
        Application.put_env(
          :sesame_dvr,
          :storage_catalog_camera_progress_interval_ms,
          previous_interval
        )
      end

      Agent.stop(progress)
      File.rm_rf(root)
    end)
  end

  test "rebuild reports active scheduler progress separately" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    {:ok, progress} = Agent.start(fn -> [] end)

    for camera <- ["cam1", "cam2"] do
      write_segment(volume.root, camera, "2026/05/09/12", first_ms)
    end

    progress_fun = fn update ->
      Agent.update(progress, &[update | &1])
    end

    assert {:ok, index} =
             VolumeIndex.rebuild(volume,
               catalog_camera_concurrency: 2,
               progress: progress_fun,
               rebuild_preview_indexes: false
             )

    assert Map.keys(index.cameras) |> Enum.sort() == ["cam1", "cam2"]

    updates = Agent.get(progress, & &1)

    assert Enum.any?(updates, fn update ->
             schedulers = Map.get(update, :catalogSchedulerProgress, [])
             names = schedulers |> Enum.map(&Map.get(&1, :cameraName)) |> Enum.sort()
             scheduler_indexes = Enum.map(schedulers, &Map.get(&1, :schedulerIndex))

             Map.get(update, :phase) == "camera_started" and
               names == ["cam1", "cam2"] and
               scheduler_indexes == [1, 2]
           end)

    assert Enum.any?(updates, fn update ->
             Map.get(update, :phase) == "camera_done" and
               Map.get(update, :camerasDone) == 2 and
               Map.get(update, :catalogSchedulerProgress) == []
           end)

    on_exit(fn ->
      Agent.stop(progress)
      File.rm_rf(root)
    end)
  end

  test "rebuild camera concurrency can be increased while running" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    target_concurrency = min(2, VolumeIndex.concurrency_limits(4).max)
    {:ok, progress} = Agent.start(fn -> [] end)
    {:ok, concurrency} = Agent.start(fn -> 1 end)

    for camera <- ["cam1", "cam2", "cam3", "cam4"] do
      write_segment(volume.root, camera, "2026/05/09/12", first_ms)
    end

    progress_fun = fn update ->
      if Map.get(update, :phase) == "camera_done" and Map.get(update, :camerasDone) == 1 do
        Agent.update(concurrency, fn _value -> target_concurrency end)
      end

      Agent.update(progress, &[update | &1])
    end

    assert {:ok, index} =
             VolumeIndex.rebuild(volume,
               catalog_camera_concurrency: 1,
               catalog_camera_concurrency_provider: fn -> Agent.get(concurrency, & &1) end,
               progress: progress_fun,
               rebuild_preview_indexes: false
             )

    assert Map.keys(index.cameras) |> Enum.sort() == ["cam1", "cam2", "cam3", "cam4"]

    updates = Agent.get(progress, & &1)
    assert Enum.any?(updates, &(Map.get(&1, :catalogConcurrencyTarget) == target_concurrency))
    assert Enum.any?(updates, &(Map.get(&1, :catalogConcurrencyActive) == target_concurrency))

    on_exit(fn ->
      Agent.stop(progress)
      Agent.stop(concurrency)
      File.rm_rf(root)
    end)
  end

  test "rebuild camera concurrency can be lowered while running" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    starting_concurrency = min(3, VolumeIndex.concurrency_limits(5).max)
    {:ok, progress} = Agent.start(fn -> [] end)
    {:ok, concurrency} = Agent.start(fn -> starting_concurrency end)

    for camera <- ["cam1", "cam2", "cam3", "cam4", "cam5"] do
      write_segment(volume.root, camera, "2026/05/09/12", first_ms)
    end

    progress_fun = fn update ->
      if Map.get(update, :phase) == "camera_started" and
           Map.get(update, :catalogConcurrencyActive) == starting_concurrency do
        Agent.update(concurrency, fn _value -> 1 end)
      end

      Agent.update(progress, &[update | &1])
    end

    assert {:ok, index} =
             VolumeIndex.rebuild(volume,
               catalog_camera_concurrency: starting_concurrency,
               catalog_camera_concurrency_provider: fn -> Agent.get(concurrency, & &1) end,
               progress: progress_fun,
               rebuild_preview_indexes: false
             )

    assert Map.keys(index.cameras) |> Enum.sort() == ["cam1", "cam2", "cam3", "cam4", "cam5"]

    updates = Agent.get(progress, & &1)
    assert Enum.any?(updates, &(Map.get(&1, :catalogConcurrencyTarget) == 1))

    assert Enum.any?(
             updates,
             &(Map.get(&1, :phase) == "camera_started" and
                 Map.get(&1, :catalogConcurrencyTarget) == 1 and
                 Map.get(&1, :catalogConcurrencyActive) == 1)
           )

    on_exit(fn ->
      Agent.stop(progress)
      Agent.stop(concurrency)
      File.rm_rf(root)
    end)
  end

  defp write_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    path = Path.join(hour_path, "#{unix_ms}.fmp4")
    File.write!(path, "segment")
    path
  end

  defp camera_summary(camera, bytes, generation) do
    %{
      camera: camera,
      from_unix_ms: 1_778_342_400_000,
      to_unix_ms: 1_778_342_404_000,
      latest_segment_unix_ms: 1_778_342_400_000,
      hour_count: 1,
      segment_count: 1,
      bytes: bytes,
      generation: generation
    }
  end

  defp wait_until(fun, attempts \\ 100)

  defp wait_until(fun, attempts) when attempts > 0 do
    if fun.() do
      :ok
    else
      Process.sleep(20)
      wait_until(fun, attempts - 1)
    end
  end

  defp wait_until(_fun, 0), do: flunk("condition was not met")

  defp stop_if_alive(pid) when is_pid(pid) do
    if Process.alive?(pid) do
      GenServer.stop(pid, :normal, 2_000)
    end
  catch
    :exit, _reason -> :ok
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_volume_index_#{System.unique_integer([:positive])}")
  end
end
