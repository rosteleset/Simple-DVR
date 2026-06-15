defmodule SesameDvr.Storage.CameraIndexMaterializerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.CameraIndexCache
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.CameraIndexDirtyJournal
  alias SesameDvr.Storage.CameraIndexMaterializer
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.RawFileIO

  setup do
    HourIndexCache.clear()
    CameraIndexCache.clear()
    CameraIndexCidx.clear_layout_cache()
    CameraIndexCidx.reset_metrics()
    RawFileIO.reset_stats()

    old_materializer_state = pause_global_materializer()
    {dirty_journal_started?, old_dirty_journal_state} = ensure_dirty_journal_started()

    on_exit(fn ->
      HourIndexCache.clear()
      CameraIndexCache.clear()
      CameraIndexCidx.clear_layout_cache()
      CameraIndexCidx.reset_metrics()
      RawFileIO.reset_stats()

      restore_global_materializer(old_materializer_state)
      restore_dirty_journal(dirty_journal_started?, old_dirty_journal_state)
    end)

    :ok
  end

  test "materializes a frozen dirty journal cycle in bounded slices" do
    root = tmp_dir()
    volume = %Volume{id: "default", root: root, enabled: true, writable: true, role: "primary"}

    put_store_config(%Config{dvr_root: root, storage: Config.default_storage(root)})

    materializer =
      start_supervised!(
        {CameraIndexMaterializer,
         name: :"camera_index_materializer_chunk_test_#{System.unique_integer([:positive])}",
         enabled: false,
         max_cameras_per_slice: 2,
         max_workers: 1,
         idle_delay_ms: 60_000,
         slice_delay_ms: 60_000}
      )

    cameras = for index <- 1..5, do: "cam-#{index}"
    hour_key = "2026/06/06/13"

    Enum.each(cameras, fn camera ->
      {hour_path, hour_index} = persisted_hour_index(volume, camera, hour_key)

      assert :ok =
               HourIndexCache.put_latest(volume.id, hour_path, hour_index,
                 io_volume: volume,
                 camera: camera,
                 hour_key: hour_key,
                 skip_volume_index: true
               )
    end)

    assert length(HourIndexCache.camera_delta_keys(order: :oldest)) == 5

    :sys.replace_state(materializer, fn state ->
      %{state | enabled: true, max_cameras_per_slice: 2, max_workers: 1}
    end)

    assert :ok = GenServer.call(materializer, :drain_once, 20_000)

    assert %{last_slice_size: 2, active_dirty_journal_cycle: %{remaining_keys: remaining}} =
             :sys.get_state(materializer, 2_000)

    assert length(remaining) == 3
    assert length(HourIndexCache.camera_delta_keys(order: :oldest)) == 3

    assert :ok = GenServer.call(materializer, :drain_once, 20_000)

    assert %{last_slice_size: 2, active_dirty_journal_cycle: %{remaining_keys: remaining}} =
             :sys.get_state(materializer, 2_000)

    assert length(remaining) == 1
    assert length(HourIndexCache.camera_delta_keys(order: :oldest)) == 1

    assert :ok = GenServer.call(materializer, :drain_once, 20_000)

    assert %{last_slice_size: 1, active_dirty_journal_cycle: nil} =
             :sys.get_state(materializer, 2_000)

    assert [] = HourIndexCache.camera_delta_keys(order: :oldest)

    HourIndexCache.clear()
    assert %{pendingCameras: 0, pendingHours: 0} = CameraIndexDirtyJournal.replay_volume(volume)

    File.rm_rf!(root)
  end

  defp pause_global_materializer do
    case Process.whereis(CameraIndexMaterializer) do
      nil ->
        nil

      pid ->
        old_state = :sys.get_state(pid, 2_000)

        :sys.replace_state(pid, fn state ->
          %{state | enabled: false, timer_ref: nil, active_dirty_journal_cycle: nil}
        end)

        old_state
    end
  end

  defp restore_global_materializer(nil), do: :ok

  defp restore_global_materializer(old_state) do
    case Process.whereis(CameraIndexMaterializer) do
      nil ->
        :ok

      _pid ->
        :sys.replace_state(CameraIndexMaterializer, fn _state -> old_state end)
        _ = CameraIndexMaterializer.update_runtime(%{}, 2_000)
        :ok
    end
  end

  defp ensure_dirty_journal_started do
    case Process.whereis(CameraIndexDirtyJournal) do
      nil ->
        start_supervised!({CameraIndexDirtyJournal, []})
        {true, nil}

      pid ->
        {false, :sys.get_state(pid, 2_000)}
    end
  end

  defp restore_dirty_journal(true, _old_state), do: :ok

  defp restore_dirty_journal(false, old_state) do
    case Process.whereis(CameraIndexDirtyJournal) do
      nil -> :ok
      _pid -> :sys.replace_state(CameraIndexDirtyJournal, fn _state -> old_state end)
    end
  end

  defp put_store_config(%Config{} = config) do
    old_public = :persistent_term.get({Store, :public_config}, :__missing__)
    old_indexed = :persistent_term.get({Store, :indexed_config}, :__missing__)

    old_state =
      case Process.whereis(Store) do
        nil -> nil
        pid -> :sys.get_state(pid, 2_000)
      end

    :persistent_term.put({Store, :public_config}, config)
    :persistent_term.put({Store, :indexed_config}, config)

    case Process.whereis(Store) do
      nil -> :ok
      _pid -> :sys.replace_state(Store, fn _state -> config end)
    end

    on_exit(fn ->
      restore_persistent_term({Store, :public_config}, old_public)
      restore_persistent_term({Store, :indexed_config}, old_indexed)

      case {Process.whereis(Store), old_state} do
        {nil, _old_state} -> :ok
        {_pid, nil} -> :ok
        {_pid, old_state} -> :sys.replace_state(Store, fn _state -> old_state end)
      end
    end)
  end

  defp restore_persistent_term(key, :__missing__), do: :persistent_term.erase(key)
  defp restore_persistent_term(key, value), do: :persistent_term.put(key, value)

  defp persisted_hour_index(%Volume{} = volume, camera, hour_key) do
    hour_path = Path.join([volume.root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-06-06 13:00:00Z], :millisecond)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")

    assert {:ok, hour_index} =
             HourIndex.ensure(camera, hour_key, hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               compression_level: 0
             )

    {hour_path, hour_index}
  end

  defp tmp_dir do
    Path.join(
      System.tmp_dir!(),
      "sms_camera_index_materializer_#{System.unique_integer([:positive])}"
    )
  end
end
