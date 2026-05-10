defmodule SesameDvr.Storage.ArchiveStorageTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Storage.ArchiveStorage

  test "uses legacy dvr root as default storage volume" do
    config = %Config{dvr_root: "/srv/dvr"}

    assert [%Volume{id: "default", root: "/srv/dvr"}] = ArchiveStorage.volumes(config)
    assert ArchiveStorage.segments_root(config) == "/srv/dvr/segments"
    assert ArchiveStorage.camera_path(config, "cam1") == "/srv/dvr/segments/cam1"
  end

  test "uses configured write volume for new paths" do
    config = %Config{
      dvr_root: "/srv/dvr",
      storage: %Storage{
        mode: "multi_volume",
        volumes: [
          %Volume{id: "fast", root: "/mnt/fast"},
          %Volume{id: "slow", root: "/mnt/slow"}
        ],
        write_policy: %WritePolicy{type: "single", scope: "global", volume_id: "slow"}
      }
    }

    assert %Volume{id: "slow"} = ArchiveStorage.default_write_volume(config)
    assert ArchiveStorage.camera_path(config, "gate") == "/mnt/slow/segments/gate"

    assert ArchiveStorage.hour_path(
             ArchiveStorage.volume!(config, "fast"),
             "gate",
             "2026/05/09/10"
           ) ==
             "/mnt/fast/segments/gate/2026/05/09/10"
  end

  test "creates legacy runtime directories" do
    root = tmp_dir()
    config = %Config{dvr_root: root}

    assert ArchiveStorage.ensure_camera_dirs(config, "cam1") == :ok
    assert File.dir?(Path.join(root, "segments/cam1"))
    assert File.dir?(Path.join(root, "previews/cam1"))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "creates explicit storage runtime directories only on online volumes" do
    root = tmp_dir()
    volume_online = %Volume{id: "online", root: Path.join(root, "online")}
    volume_missing = %Volume{id: "missing", root: Path.join(root, "missing")}
    File.mkdir_p!(volume_online.root)

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume_online, volume_missing],
        write_policy: %WritePolicy{type: "single", scope: "global", volume_id: "online"}
      }
    }

    assert ArchiveStorage.ensure_camera_dirs(config, "cam1") == :ok
    assert File.dir?(Path.join(volume_online.root, "segments/cam1"))
    refute File.exists?(volume_missing.root)
    assert File.dir?(Path.join(config.dvr_root, "previews/cam1"))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "rejects relative traversal when resolving segment paths" do
    volume = %Volume{id: "v1", root: "/mnt/archive"}

    assert ArchiveStorage.segment_path(volume, "cam1", "2026/05/09/10/1.fmp4") ==
             "/mnt/archive/segments/cam1/2026/05/09/10/1.fmp4"

    assert ArchiveStorage.segment_path(volume, "cam1", "../cam2/secret.fmp4") == nil
  end

  test "generates volume-addressed media urls" do
    volume = %Volume{id: "archive-a", root: "/mnt/a"}

    assert ArchiveStorage.volume_media_url(volume, "cam 1", "2026/05/09/10/1.fmp4") ==
             "/dvr/v/archive-a/cam+1/2026/05/09/10/1.fmp4"
  end

  test "resolves source-shard previews for volume fmp4 entries" do
    config = %Config{
      dvr_root: "/srv/dvr",
      storage: %Storage{
        mode: "multi_volume",
        volumes: [%Volume{id: "archive-a", root: "/mnt/a"}],
        write_policy: %WritePolicy{type: "single", scope: "global", volume_id: "archive-a"}
      }
    }

    entry = %{
      relative: "2026/05/09/10/1778320800123.fmp4",
      hour_key: "2026/05/09/10",
      unix: 1_778_320_800,
      unix_ms: 1_778_320_800_123,
      layout: :archive_fmp4,
      volume_id: "archive-a"
    }

    assert ArchiveStorage.preview_path_for_entry(config, "cam1", entry, :jpg) ==
             "/mnt/a/segments/cam1/2026/05/09/10/.previews/1778320800123_preview.jpg"
  end

  test "keeps legacy previews in central preview root" do
    config = %Config{dvr_root: "/srv/dvr"}

    entry = %{
      relative: "2026-05-09/10/20260509_100000.m4s",
      unix: 1_778_320_800
    }

    assert ArchiveStorage.preview_path_for_entry(config, "cam1", entry, :mp4) ==
             "/srv/dvr/previews/cam1/2026-05-09/10/20260509_1000_preview.mp4"
  end

  test "resolves legacy init files through the active archive root" do
    config = %Config{dvr_root: "/srv/dvr"}

    assert ArchiveStorage.legacy_init_filename() == "init.mp4"
    assert ArchiveStorage.legacy_init_map_filename() == "init_map.json"

    assert ArchiveStorage.legacy_init_path(config, "cam1") ==
             "/srv/dvr/segments/cam1/init.mp4"

    assert ArchiveStorage.legacy_init_path(config, "cam1", "init-1778320800.mp4") ==
             "/srv/dvr/segments/cam1/init-1778320800.mp4"

    assert ArchiveStorage.legacy_init_map_path(config, "cam1") ==
             "/srv/dvr/segments/cam1/init_map.json"

    assert ArchiveStorage.legacy_init_uri("cam1", "init-1778320800.mp4") ==
             "/dvr/cam1/init-1778320800.mp4"
  end

  test "resolves legacy init files on explicit storage volumes" do
    volume = %Volume{id: "archive-a", root: "/mnt/a"}

    assert ArchiveStorage.legacy_init_path(volume, "cam1") ==
             "/mnt/a/segments/cam1/init.mp4"

    assert ArchiveStorage.legacy_init_map_path(volume, "cam1") ==
             "/mnt/a/segments/cam1/init_map.json"
  end

  test "rejects unsafe legacy init filenames" do
    config = %Config{dvr_root: "/srv/dvr"}

    refute ArchiveStorage.safe_legacy_init_filename?("")
    refute ArchiveStorage.safe_legacy_init_filename?("../init.mp4")
    refute ArchiveStorage.safe_legacy_init_filename?("nested/init.mp4")

    assert ArchiveStorage.legacy_init_path(config, "cam1", "../init.mp4") == nil
    assert ArchiveStorage.legacy_init_uri("cam1", "../init.mp4") == nil
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_archive_storage_#{System.unique_integer([:positive])}")
  end
end
