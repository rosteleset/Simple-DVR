defmodule SesameDvr.Storage.VolumeStatusTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Storage.ActiveWrites
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Storage.VolumeStatus

  test "reports runtime state for configured volumes" do
    root = tmp_dir()
    root_a = Path.join(root, "a")
    root_b = Path.join(root, "b")
    root_c = Path.join(root, "c")
    root_d = Path.join(root, "d")
    volume_a = %Volume{id: "dvr-a", root: root_a, min_free_bytes: 100}
    volume_b = %Volume{id: "dvr-b", root: root_b}
    volume_c = %Volume{id: "dvr-c", root: root_c, max_usage_percent: 90}
    volume_d = %Volume{id: "dvr-d", root: root_d, enabled: false}

    Enum.each([volume_a, volume_b, volume_c, volume_d], &File.mkdir_p!(&1.root))

    assert {:ok, _index} =
             VolumeIndex.save(volume_a, %{
               cameras: %{
                 "cam1" => %{
                   hour_count: 2,
                   segment_count: 2,
                   retention_pending_count: 1
                 }
               }
             })

    config = %Config{
      storage: %Storage{
        mode: "multi_volume",
        require_mountpoints: true,
        volumes: [volume_a, volume_b, volume_c, volume_d],
        write_policy: %WritePolicy{type: "weighted_round_robin", scope: "camera"}
      }
    }

    mountinfo = """
    1 0 8:1 / / rw,relatime - ext4 /dev/root rw
    2 1 8:2 / #{volume_a.root} rw,relatime - ext4 /dev/sdb1 rw
    3 1 8:3 / #{volume_b.root} ro,relatime - ext4 /dev/sdc1 ro
    4 1 8:4 / #{volume_c.root} rw,relatime - ext4 /dev/sdd1 rw
    5 1 8:5 / #{volume_d.root} rw,relatime - ext4 /dev/sde1 rw
    """

    snapshot =
      VolumeStatus.snapshot(config,
        mountinfo: mountinfo,
        df: fn
          ^root_a -> {:ok, disk(200, 300, 40)}
          ^root_b -> {:ok, disk(200, 300, 40)}
          ^root_c -> {:ok, disk(20, 480, 96)}
          ^root_d -> {:ok, disk(200, 300, 40)}
        end
      )

    assert snapshot.mode == "multi_volume"

    assert snapshot.summary == %{
             enabled: 3,
             full: 1,
             offline: 0,
             online: 3,
             readOnly: 1,
             retentionPending: 1,
             activeWrites: 0,
             total: 4,
             writable: 1
           }

    assert %{
             state: "writable",
             online: true,
             writable: true,
             catalogShardCount: 2,
             retentionPendingCount: 1,
             lastError: nil
           } = volume(snapshot, "dvr-a")

    assert %{
             state: "read_only",
             online: true,
             writable: false,
             readOnly: true,
             lastError: "read_only"
           } = volume(snapshot, "dvr-b")

    assert %{state: "full", full: true, writable: false, lastError: "full"} =
             volume(snapshot, "dvr-c")

    assert %{state: "disabled", online: false, lastError: nil} = volume(snapshot, "dvr-d")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "groups active writes by volume from writer paths" do
    root = tmp_dir()
    root_a = Path.join(root, "a")
    root_b = Path.join(root, "b")
    volume_a = %Volume{id: "dvr-a", root: root_a}
    volume_b = %Volume{id: "dvr-b", root: root_b}

    Enum.each([volume_a, volume_b], &File.mkdir_p!(&1.root))

    config = %Config{
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume_a, volume_b]
      }
    }

    path = Path.join(root_b, "segments/cam1/%Y/%m/%d/%H/%s.fmp4")

    snapshot =
      VolumeStatus.snapshot(config,
        mountinfo: "",
        df: fn
          ^root_a -> {:ok, disk(200, 300, 40)}
          ^root_b -> {:ok, disk(200, 300, 40)}
        end,
        active_writes: [
          %{
            cameraName: "cam1",
            running: true,
            path: path,
            startedAtUnix: 1_778_342_400,
            ingestProducer: "ffmpeg_nif"
          },
          %{cameraName: "cam2", running: false, path: Path.join(root_a, "segments/cam2/out.fmp4")}
        ]
      )

    assert snapshot.summary.activeWrites == 1
    assert %{activeWriteCount: 0, activeWrites: []} = volume(snapshot, "dvr-a")

    assert %{
             activeWriteCount: 1,
             activeWrites: [
               %{
                 cameraName: "cam1",
                 volumeId: "dvr-b",
                 path: ^path,
                 startedAtUnix: 1_778_342_400,
                 ingestProducer: "ffmpeg_nif"
               }
             ]
           } = volume(snapshot, "dvr-b")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "counts active writes by volume" do
    root = tmp_dir()
    root_a = Path.join(root, "a")
    root_b = Path.join(root, "b")
    volume_a = %Volume{id: "dvr-a", root: root_a}
    volume_b = %Volume{id: "dvr-b", root: root_b}

    config = %Config{
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume_a, volume_b]
      }
    }

    writes = [
      %{cameraName: "cam1", running: true, path: Path.join(root_b, "segments/cam1/out.fmp4")},
      %{cameraName: "cam2", running: true, volumeId: "dvr-b"},
      %{cameraName: "cam3", running: false, volumeId: "dvr-a"}
    ]

    assert ActiveWrites.counts_by_volume(config, active_writes: writes) == %{"dvr-b" => 2}
    assert ActiveWrites.count_by_volume(config, "dvr-b", active_writes: writes) == 2
    assert ActiveWrites.count_by_volume(config, "dvr-a", active_writes: writes) == 0
  end

  test "marks required non-mountpoint roots offline" do
    root = tmp_dir()
    File.mkdir_p!(root)

    config = %Config{
      storage: %Storage{
        require_mountpoints: true,
        volumes: [%Volume{id: "nested", root: root}]
      }
    }

    mountinfo = "1 0 8:1 / / rw,relatime - ext4 /dev/root rw\n"

    snapshot =
      VolumeStatus.snapshot(config,
        mountinfo: mountinfo,
        df: fn ^root -> {:ok, disk(200, 300, 40)} end
      )

    assert %{
             mounted: true,
             exactMountpoint: false,
             online: false,
             writable: false,
             state: "offline",
             lastError: "mountpoint_required"
           } = volume(snapshot, "nested")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "skips root existence checks for exact mountpoints" do
    root = tmp_dir()
    volume = %Volume{id: "mounted", root: root}

    config = %Config{
      storage: %Storage{
        require_mountpoints: true,
        volumes: [volume]
      }
    }

    mountinfo = "1 0 8:1 / #{root} rw,relatime - ext4 /dev/sdb1 rw\n"

    snapshot =
      VolumeStatus.snapshot(config,
        mountinfo: mountinfo,
        exists?: fn ^root -> flunk("exact mountpoint should not call File.exists?") end,
        df: fn ^root -> {:ok, disk(200, 300, 40)} end
      )

    assert %{online: true, exactMountpoint: true, mounted: true} = volume(snapshot, "mounted")
  end

  test "still checks ordinary directories when mountpoints are not required" do
    root = tmp_dir()
    volume = %Volume{id: "ordinary", root: root}

    config = %Config{
      storage: %Storage{
        require_mountpoints: false,
        volumes: [volume]
      }
    }

    mountinfo = "1 0 8:1 / / rw,relatime - ext4 /dev/root rw\n"

    snapshot =
      VolumeStatus.snapshot(config,
        mountinfo: mountinfo,
        exists?: fn ^root -> true end,
        df: fn ^root -> {:ok, disk(200, 300, 40)} end
      )

    assert %{online: true, exactMountpoint: false, mounted: true} = volume(snapshot, "ordinary")
  end

  test "includes non-blocking production readiness diagnostics" do
    root = tmp_dir()
    root_a = Path.join(root, "a")
    root_b = Path.join(root, "b")
    volume_a = %Volume{id: "dvr-a", root: root_a}
    volume_b = %Volume{id: "dvr-b", root: root_b}

    Enum.each([volume_a, volume_b], &File.mkdir_p!(&1.root))

    config = %Config{
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume_a, volume_b]
      }
    }

    mountinfo = """
    1 0 8:1 / / rw,relatime - ext4 /dev/root rw
    2 1 8:2 / #{volume_a.root} rw,relatime - ext4 /dev/sdb1 rw
    3 1 8:3 / #{volume_b.root} rw,relatime - ext4 /dev/sdc1 rw
    """

    same_filesystem =
      VolumeStatus.snapshot(config,
        mountinfo: mountinfo,
        df: fn
          ^root_a -> {:ok, disk("/dev/shared", 200, 300, 40)}
          ^root_b -> {:ok, disk("/dev/shared", 200, 300, 40)}
        end
      )

    assert same_filesystem.summary.writable == 2
    assert same_filesystem.productionReadiness.ready == false
    assert "volumes_share_filesystem" in same_filesystem.productionReadiness.reasons
    assert same_filesystem.productionReadiness.distinctFilesystems == 1

    distinct_filesystems =
      VolumeStatus.snapshot(config,
        mountinfo: mountinfo,
        df: fn
          ^root_a -> {:ok, disk("/dev/sdb1", 200, 300, 40)}
          ^root_b -> {:ok, disk("/dev/sdc1", 200, 300, 40)}
        end
      )

    assert distinct_filesystems.productionReadiness.ready == true
    assert distinct_filesystems.productionReadiness.reasons == []
    assert distinct_filesystems.productionReadiness.distinctFilesystems == 2

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp volume(snapshot, id), do: Enum.find(snapshot.volumes, &(&1.id == id))

  defp disk(available, used, percent) do
    disk("/dev/test", available, used, percent)
  end

  defp disk(filesystem, available, used, percent) do
    %{
      filesystem: filesystem,
      availableBytes: available,
      usedBytes: used,
      totalBytes: available + used,
      usedPercent: percent
    }
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_volume_status_#{System.unique_integer([:positive])}")
  end
end
