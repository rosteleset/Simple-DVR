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

  defp write_file(parts, content) when is_list(parts) do
    path = Path.join(parts)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
    path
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
