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

  test "reports the directory path when storage directory creation fails" do
    root = tmp_dir()
    blocked = Path.join(root, "blocked")
    segments_root = Path.join(blocked, "segments")

    File.mkdir_p!(root)
    File.write!(blocked, "not a directory")

    config = %Config{dvr_root: Path.join(root, "legacy")}

    assert {:error, {:mkdir_failed, ^segments_root, reason}} =
             ArchiveStorage.ensure_base_dirs(config, writable_roots: [segments_root])

    assert reason in [:enotdir, :eexist]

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

  test "builds ingest archive benchmark tmp paths under volume root" do
    volume = %Volume{id: "archive-a", root: "/mnt/a"}

    assert ArchiveStorage.ingest_archive_benchmark_tmp_path(
             volume,
             "cam1",
             "2026/05/09/10",
             ".1778320800123.fmp4.42.tmp"
           ) ==
             "/mnt/a/ingest-archive-benchmark/cam1/2026/05/09/10/.1778320800123.fmp4.42.tmp"
  end

  test "cleans ingest archive benchmark dirs for configured volumes" do
    root = tmp_dir()
    volume_a = %Volume{id: "a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "b", root: Path.join(root, "b")}

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume_a, volume_b],
        write_policy: %WritePolicy{type: "weighted_round_robin", scope: "camera_segment"}
      }
    }

    benchmark_a = ArchiveStorage.ingest_archive_benchmark_root(volume_a)
    benchmark_b = ArchiveStorage.ingest_archive_benchmark_root(volume_b)
    regular_file = Path.join(volume_a.root, "segments/cam1/keep.fmp4")

    File.mkdir_p!(benchmark_a)
    File.mkdir_p!(benchmark_b)
    File.write!(Path.join(benchmark_a, "old.tmp"), "old")
    File.write!(Path.join(benchmark_b, "old.tmp"), "old")
    File.mkdir_p!(Path.dirname(regular_file))
    File.write!(regular_file, "keep")

    assert ArchiveStorage.cleanup_ingest_archive_benchmark_dirs(config) == :ok
    refute File.exists?(benchmark_a)
    refute File.exists?(benchmark_b)
    assert File.exists?(regular_file)

    on_exit(fn -> File.rm_rf(root) end)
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

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_archive_storage_#{System.unique_integer([:positive])}")
  end
end
