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
end
