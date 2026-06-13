defmodule SesameDvr.Archive.OrphansTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Archive.Orphans
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Retention.Scheduler

  setup do
    root =
      Path.join(System.tmp_dir!(), "sesame_dvr_orphans_#{System.unique_integer([:positive])}")

    config = %Config{
      dvr_root: root,
      cameras: [%Camera{name: "cam1", source: "rtsp://example.invalid/stream"}]
    }

    on_exit(fn ->
      Orphans.clear_cache()
      File.rm_rf!(root)
    end)

    {:ok, root: root, config: config}
  end

  test "counts only archive and preview directories without a configured camera", %{
    root: root,
    config: config
  } do
    write_file([root, "segments", "cam1", "2026", "05", "05", "10", "active.fmp4"], "active")
    write_file([root, "segments", "cam-old", "2026", "05", "05", "10", "old.fmp4"], "old")
    write_file([root, "segments", "_ingest", "cam-old", "staged.fmp4"], "staged")
    write_file([root, "previews", "cam-old", "2026-05-05", "10", "old_preview.jpg"], "jpg")

    stats = Orphans.refresh_stats(config)

    assert stats.status == "ready"
    assert stats.archiveDirectoryCount == 1
    assert stats.previewDirectoryCount == 1
    assert stats.directoryCount == 2
    assert stats.archiveNames == ["cam-old"]
    assert stats.previewNames == ["cam-old"]
    assert stats.totalBytes > 0
  end

  test "does not scan archive size from cached stats call", %{root: root, config: config} do
    write_file([root, "segments", "cam-old", "2026", "05", "05", "10", "old.fmp4"], "old")

    stats = Orphans.stats(config)

    assert stats.status == "pending"
    assert stats.refreshing == false
    assert stats.totalBytes == nil
    assert stats.archiveDirectoryCount == 0
  end

  test "starts archive size scan explicitly", %{root: root, config: config} do
    write_file([root, "segments", "cam-old", "2026", "05", "05", "10", "old.fmp4"], "old")

    initial = Orphans.start_refresh(config)

    assert initial.status in ["pending", "ready"]
    assert wait_until(fn -> Orphans.stats(config).status == "ready" end)

    stats = Orphans.stats(config)
    assert stats.archiveDirectoryCount == 1
    assert stats.archiveNames == ["cam-old"]
    assert stats.totalBytes > 0
  end

  test "background scan survives the caller process exit", %{root: root, config: config} do
    write_file([root, "segments", "cam-old", "2026", "05", "05", "10", "old.fmp4"], "old")
    delete_state_table()

    parent = self()

    spawn(fn ->
      send(parent, {:started, Orphans.start_refresh(config)})
    end)

    assert_receive {:started, initial}, 1_000
    assert initial.status in ["pending", "ready"]
    assert wait_until(fn -> Orphans.stats(config).status == "ready" end)

    stats = Orphans.stats(config)
    assert stats.archiveDirectoryCount == 1
    assert stats.archiveNames == ["cam-old"]
    assert stats.totalBytes > 0
  end

  test "deletes orphan archive and preview directories without touching active cameras or staging",
       %{
         root: root,
         config: config
       } do
    active = Path.join([root, "segments", "cam1"])
    old_archive = Path.join([root, "segments", "cam-old"])
    ingest = Path.join([root, "segments", "_ingest"])
    old_preview = Path.join([root, "previews", "cam-old"])

    write_file([active, "2026", "05", "05", "10", "active.fmp4"], "active")
    write_file([old_archive, "2026", "05", "05", "10", "old.fmp4"], "old")
    write_file([ingest, "cam-old", "staged.fmp4"], "staged")
    write_file([old_preview, "2026-05-05", "10", "old_preview.jpg"], "jpg")

    initial = Orphans.delete(config)
    assert initial.status in ["pending", "ready", "deleting"]
    assert initial.deleting == true

    assert wait_until(fn ->
             Orphans.stats(config).status in ["deleted", "partial"]
           end)

    result = Orphans.stats(config)

    assert result.status == "deleted"
    assert result.deleting == false
    assert result.deleteConcurrency >= 1
    assert result.deleteCompletedEntryCount == result.deleteTotalEntryCount
    assert result.deletedDirectoryCount == 2
    assert result.deletedBytes > 0
    assert result.failed == []
    assert File.dir?(active)
    assert File.dir?(ingest)
    refute File.exists?(old_archive)
    refute File.exists?(old_preview)
  end

  test "does not delete an orphan entry that became active again", %{
    root: root,
    config: config
  } do
    old_archive = Path.join([root, "segments", "cam-old"])
    write_file([old_archive, "2026", "05", "05", "10", "old.fmp4"], "old")

    active_again_config = %{config | cameras: [%{hd(config.cameras) | name: "cam-old"}]}
    old_store_state = :sys.get_state(Store)

    :sys.replace_state(Store, fn _state -> active_again_config end)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
    end)

    initial = Orphans.delete(config)
    assert initial.deleting == true

    assert wait_until(fn ->
             Orphans.stats(config).status in ["deleted", "partial"]
           end)

    result = Orphans.stats(config)
    assert result.status == "deleted"
    assert result.skippedEntryCount == 1
    assert result.deletedEntryCount == 0
    assert File.dir?(old_archive)
  end

  test "counts and deletes loose stale files from active archive camera roots", %{
    root: root,
    config: config
  } do
    camera_root = Path.join([root, "segments", "cam1"])

    write_file([camera_root, "2026", "05", "10", "12", "1778328000000.fmp4"], "segment")
    write_file([camera_root, "index.m3u8"], "#EXTM3U\n")
    write_file([camera_root, ".segment_index.term"], "old-index")

    stats = Orphans.refresh_stats(config)

    assert stats.archiveFileCount == 2
    assert stats.fileCount == 2

    assert stats.archiveNames == [
             "cam1/.segment_index.term",
             "cam1/index.m3u8"
           ]

    initial = Orphans.delete(config)
    assert initial.deleting == true

    assert wait_until(fn ->
             Orphans.stats(config).status in ["deleted", "partial"]
           end)

    result = Orphans.stats(config)

    assert result.status == "deleted"
    assert result.deleting == false
    assert result.deletedFileCount == 2
    assert result.deletedDirectoryCount == 0
    assert result.deletedEntryCount == 2
    refute File.exists?(Path.join(camera_root, "index.m3u8"))
    refute File.exists?(Path.join(camera_root, ".segment_index.term"))
  end

  test "counts empty archive date parents inside active camera roots", %{
    root: root,
    config: config
  } do
    camera_root = Path.join([root, "segments", "cam1"])
    empty_day = Path.join([camera_root, "2026", "06", "02"])
    non_empty_day = Path.join([camera_root, "2026", "06", "03"])

    File.mkdir_p!(empty_day)
    write_file([non_empty_day, "10", "segment.fmp4"], "segment")

    stats = Orphans.refresh_stats(config)

    assert stats.emptyArchiveParentDirectoryCount == 1
    assert stats.archiveDirectoryCount == 1
    assert stats.archiveNames == ["cam1/2026/06/02"]
    assert stats.totalBytes == 0
  end

  test "retention scheduler enqueues orphan directories through delete queue", %{
    root: root,
    config: config
  } do
    old_store_state = :sys.get_state(Store)
    old_max_cameras = Application.get_env(:sesame_dvr, :retention_max_cameras_per_tick)
    old_startup_delay = Application.get_env(:sesame_dvr, :retention_startup_delay_ms)

    :sys.replace_state(Store, fn _state -> config end)
    Application.put_env(:sesame_dvr, :retention_max_cameras_per_tick, 1)
    Application.put_env(:sesame_dvr, :retention_startup_delay_ms, 3_600_000)

    unless Process.whereis(SesameDvr.RetentionTaskSupervisor) do
      start_supervised!({Task.Supervisor, name: SesameDvr.RetentionTaskSupervisor})
    end

    scheduler = start_supervised!(Scheduler)
    :sys.replace_state(scheduler, fn state -> %{state | retention_cursor: 1} end)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      restore_app_env(:retention_max_cameras_per_tick, old_max_cameras)
      restore_app_env(:retention_startup_delay_ms, old_startup_delay)
    end)

    old_archive = Path.join([root, "segments", "cam-old"])
    old_preview = Path.join([root, "previews", "cam-old"])
    other_archive = Path.join([root, "segments", "cam-z"])

    write_file([old_archive, "2026", "05", "05", "10", "old.fmp4"], "old")
    write_file([old_preview, "2026-05-05", "10", "old_preview.jpg"], "jpg")
    write_file([other_archive, "2026", "05", "05", "10", "other.fmp4"], "other")

    initial = Orphans.delete(config)
    assert initial.deleting == true

    send(scheduler, :tick)

    assert wait_until(fn ->
             metrics = Scheduler.metrics(200)
             get_in(metrics, [:orphans, :processedCameras]) == 1
           end)

    assert Scheduler.metrics(200).orphans.cursorComplete == 0
    assert :ok = DeleteQueue.flush(5_000)
    refute File.exists?(old_archive)
    refute File.exists?(old_preview)
    assert File.dir?(other_archive)

    send(scheduler, :tick)

    assert wait_until(fn ->
             metrics = Scheduler.metrics(200)
             get_in(metrics, [:orphans, :cursorComplete]) == 1
           end)

    assert :ok = DeleteQueue.flush(5_000)
    refute File.exists?(other_archive)
  end

  defp write_file(parts, content) when is_list(parts) do
    path = Path.join(parts)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
    path
  end

  defp delete_state_table do
    case :ets.whereis(SesameDvr.Archive.Orphans.State) do
      :undefined -> :ok
      table -> :ets.delete(table)
    end
  end

  defp wait_until(fun, attempts \\ 40)

  defp wait_until(fun, attempts) when attempts > 0 do
    if fun.() do
      true
    else
      Process.sleep(25)
      wait_until(fun, attempts - 1)
    end
  end

  defp wait_until(_fun, 0), do: false

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)
end
