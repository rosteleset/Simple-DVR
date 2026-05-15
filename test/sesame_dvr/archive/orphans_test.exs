defmodule SesameDvr.Archive.OrphansTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Archive.Orphans
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera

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
    write_file([root, "segments", "cam1", "2026-05-05", "10", "active.m4s"], "active")
    write_file([root, "segments", "cam-old", "2026-05-05", "10", "old.m4s"], "old")
    write_file([root, "segments", "_ingest", "cam-old", "staged.m4s"], "staged")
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
    write_file([root, "segments", "cam-old", "2026-05-05", "10", "old.m4s"], "old")

    stats = Orphans.stats(config)

    assert stats.status == "pending"
    assert stats.refreshing == false
    assert stats.totalBytes == nil
    assert stats.archiveDirectoryCount == 0
  end

  test "starts archive size scan explicitly", %{root: root, config: config} do
    write_file([root, "segments", "cam-old", "2026-05-05", "10", "old.m4s"], "old")

    initial = Orphans.start_refresh(config)

    assert initial.status in ["pending", "ready"]
    assert wait_until(fn -> Orphans.stats(config).status == "ready" end)

    stats = Orphans.stats(config)
    assert stats.archiveDirectoryCount == 1
    assert stats.archiveNames == ["cam-old"]
    assert stats.totalBytes > 0
  end

  test "background scan survives the caller process exit", %{root: root, config: config} do
    write_file([root, "segments", "cam-old", "2026-05-05", "10", "old.m4s"], "old")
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

    write_file([active, "2026-05-05", "10", "active.m4s"], "active")
    write_file([old_archive, "2026-05-05", "10", "old.m4s"], "old")
    write_file([ingest, "cam-old", "staged.m4s"], "staged")
    write_file([old_preview, "2026-05-05", "10", "old_preview.jpg"], "jpg")

    result = Orphans.delete(config)

    assert result.status == "deleted"
    assert result.deletedDirectoryCount == 2
    assert result.deletedBytes > 0
    assert result.failed == []
    assert File.dir?(active)
    assert File.dir?(ingest)
    refute File.exists?(old_archive)
    refute File.exists?(old_preview)
  end

  test "counts and deletes loose stale files from active archive camera roots", %{
    root: root,
    config: config
  } do
    camera_root = Path.join([root, "segments", "cam1"])

    write_file([camera_root, "2026", "05", "10", "12", "1778328000000.m4s"], "segment")
    write_file([camera_root, "index.m3u8"], "#EXTM3U\n")
    write_file([camera_root, ".segment_index.term"], "old-index")

    write_file(
      [camera_root, "init_map.json"],
      Jason.encode!([%{"from" => 1, "init" => "init-1.mp4"}])
    )

    write_file([camera_root, "init-1.mp4"], "referenced-init")
    write_file([camera_root, "init-2.mp4"], "unreferenced-init")
    write_file([camera_root, "init-3.mp4"], "")

    stats = Orphans.refresh_stats(config)

    assert stats.archiveFileCount == 4
    assert stats.fileCount == 4

    assert stats.archiveNames == [
             "cam1/.segment_index.term",
             "cam1/index.m3u8",
             "cam1/init-2.mp4",
             "cam1/init-3.mp4"
           ]

    result = Orphans.delete(config)

    assert result.status == "deleted"
    assert result.deletedFileCount == 4
    assert result.deletedDirectoryCount == 0
    assert result.deletedEntryCount == 4
    refute File.exists?(Path.join(camera_root, "index.m3u8"))
    refute File.exists?(Path.join(camera_root, ".segment_index.term"))
    refute File.exists?(Path.join(camera_root, "init-2.mp4"))
    refute File.exists?(Path.join(camera_root, "init-3.mp4"))
    assert File.exists?(Path.join(camera_root, "init_map.json"))
    assert File.exists?(Path.join(camera_root, "init-1.mp4"))
  end

  test "counts old volume root camera directories outside segments root", %{
    root: root,
    config: config
  } do
    legacy_root = Path.join(root, "cam1")
    write_file([legacy_root, "old.m4s"], "legacy")
    write_file([root, "tmp", "debug.log"], "tmp")

    stats = Orphans.refresh_stats(config)

    assert stats.archiveDirectoryCount == 1
    assert stats.archiveNames == ["cam1"]

    result = Orphans.delete(config)

    assert result.deletedDirectoryCount == 1
    assert result.deletedFileCount == 0
    refute File.exists?(legacy_root)
    assert File.exists?(Path.join(root, "tmp/debug.log"))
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
end
