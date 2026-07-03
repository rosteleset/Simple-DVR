defmodule SesameDvr.Storage.PreviewActualIndexTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.PreviewActualIndexStartupMigration

  @current_camera_pidx_magic "SESAME_PIDX_CM02"

  defmodule StartupMigrationStatusStub do
    use GenServer

    def start_link(status) do
      GenServer.start_link(__MODULE__, status, name: PreviewActualIndexStartupMigration)
    end

    def set_status(status) do
      GenServer.cast(PreviewActualIndexStartupMigration, {:set_status, status})
    end

    @impl true
    def init(status), do: {:ok, status}

    @impl true
    def handle_call(:status, _from, status), do: {:reply, %{status: status}, status}

    @impl true
    def handle_cast({:set_status, status}, _state), do: {:noreply, status}
  end

  setup do
    PreviewActualIndex.reset_for_test()
    root = tmp_dir()

    on_exit(fn ->
      PreviewActualIndex.reset_for_test()
      File.rm_rf(root)
    end)

    {:ok, root: root}
  end

  test "preview generated writes PIDX Actual files and lookup reads from Actual", %{
    root: root
  } do
    volume = %Volume{id: "pidx-rebuild", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_400_000

    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    config = storage_config(volume)

    assert :ok =
             index_preview(volume, camera, hour_key, unix_ms, :jpg, preview_path, segment_path)

    assert File.exists?(day_pidx_path(volume, camera, hour_key))
    assert_current_camera_pidx(volume, camera)

    assert PreviewActualIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:ok, preview_path}

    assert {:ok, camera_index} = PreviewActualIndex.camera_snapshot(volume, camera)
    hours = map_get(camera_index, :hours, %{})
    assert [summary] = Map.fetch!(hours, hour_key)
    assert map_get(map_get(summary, :counts, %{}), :jpg) == 1
  end

  test "direct preview upsert updates Actual and materializes PIDX files", %{root: root} do
    volume = %Volume{id: "pidx-upsert", root: Path.join(root, "a")}
    camera = "cam-upsert"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_410_000

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    config = storage_config(volume)

    entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: unix_ms,
      full_path: segment_path
    }

    assert :ok = PreviewActualIndex.upsert_preview(config, camera, entry, :jpg, preview_path)
    assert :ok = PreviewActualIndex.flush()

    assert File.exists?(day_pidx_path(volume, camera, hour_key))
    assert_current_camera_pidx(volume, camera)

    assert PreviewActualIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:ok, preview_path}
  end

  test "startup migration can be disabled without scanning legacy candidates", %{root: root} do
    volume = %Volume{id: "pidx-migration-disabled", root: Path.join(root, "a")}
    camera = "cam-disabled-migration"
    File.mkdir_p!(Path.join([volume.root, "segments", camera]))

    legacy_camera_path =
      Path.join([volume.root, "segments", camera, ".preview_camera_index.term"])

    write_legacy_camera_term(legacy_camera_path, %{hours: %{}})

    assert {:ok, %{status: "disabled", candidates: 0, migrated: 0, errors: []}} =
             PreviewActualIndexStartupMigration.run_once(storage_config(volume), enabled: false)

    assert File.exists?(legacy_camera_path)
  end

  test "failed PIDX materialization drops the failed pending day", %{root: root} do
    File.mkdir_p!(root)
    volume_root = Path.join(root, "not-a-volume-dir")
    File.write!(volume_root, "not a directory")
    volume = %Volume{id: "pidx-materialize-failure", root: volume_root}
    camera = "cam-pidx-failure"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_410_000
    preview_path = Path.join(root, "preview.jpg")
    File.write!(preview_path, "preview")
    config = storage_config(volume)

    entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: unix_ms,
      full_path: Path.join(root, "segment.fmp4")
    }

    assert :ok = PreviewActualIndex.upsert_preview(config, camera, entry, :jpg, preview_path)

    result = FFmpegIngest.actual_index_pidx_materialize_pending(10, 120_000, 120_000)
    assert map_get(result, :attempted, 0) == 1
    assert map_get(result, :failed, 0) == 1

    stats = PreviewActualIndex.stats()
    materializer = stats |> map_get(:native, %{}) |> map_get(:materializer, %{})
    actual = stats |> map_get(:native, %{}) |> map_get(:actual, %{})

    assert map_get(materializer, :pendingJobs, 0) == 0
    assert map_get(actual, :dirtyDays, 0) == 0
  end

  test "latest lookup reads directly from PIDX Actual without configured volume scan", %{
    root: root
  } do
    volume = %Volume{id: "pidx-direct-latest", root: Path.join(root, "a")}
    camera = "cam-direct-latest"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_415_000

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    config = storage_config(volume)

    entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: unix_ms,
      full_path: segment_path
    }

    assert :ok = PreviewActualIndex.upsert_preview(config, camera, entry, :jpg, preview_path)

    config_without_volumes = storage_config(%Volume{id: "unrelated", root: Path.join(root, "x")})

    assert PreviewActualIndex.latest_preview_path(config_without_volumes, camera, :jpg) ==
             {:ok, preview_path}
  end

  test "PIDX materialization continues while startup migration is running", %{root: root} do
    volume = %Volume{id: "pidx-startup-pause", root: Path.join(root, "a")}
    camera = "cam-startup-pause"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_415_000

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    config = storage_config(volume)

    entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: unix_ms,
      full_path: segment_path
    }

    stop_startup_migration_child()
    start_supervised!({StartupMigrationStatusStub, :running})

    assert :ok = PreviewActualIndex.upsert_preview(config, camera, entry, :jpg, preview_path)
    assert :ok = PreviewActualIndex.flush()
    assert File.exists?(day_pidx_path(volume, camera, hour_key))
  end

  test "latest lookup trusts PIDX Actual instead of probing filesystem candidates", %{
    root: root
  } do
    volume = %Volume{id: "pidx-direct-trust", root: Path.join(root, "a")}
    camera = "cam-direct-trust"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_416_000

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    config = storage_config(volume)

    entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: unix_ms,
      full_path: segment_path
    }

    assert :ok = PreviewActualIndex.upsert_preview(config, camera, entry, :jpg, preview_path)
    File.rm!(preview_path)

    assert PreviewActualIndex.latest_preview_path(config, camera, :jpg) == {:ok, preview_path}
  end

  test "cold synced PIDX reads do not retain disk mirror baselines", %{root: root} do
    volume = %Volume{id: "pidx-synced-read", root: Path.join(root, "a")}
    camera = "cam-synced-read"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_415_000

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    config = storage_config(volume)

    entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: unix_ms,
      full_path: segment_path
    }

    assert :ok = PreviewActualIndex.upsert_preview(config, camera, entry, :jpg, preview_path)
    assert :ok = PreviewActualIndex.flush()
    assert File.exists?(day_pidx_path(volume, camera, hour_key))
    assert_current_camera_pidx(volume, camera)

    before_counts = pidx_disk_mirror_counts()
    writer_id = HourIndex.writer_id_for_volume(volume)
    cold_volume = %{volume | id: "pidx-synced-read-cold"}

    assert {:ok, _camera_index} =
             PreviewActualIndex.camera_snapshot(cold_volume, camera, writer_id: writer_id)

    assert {:ok, [_preview]} =
             PreviewActualIndex.hour_previews(
               cold_volume,
               camera,
               hour_key,
               Path.dirname(preview_path),
               writer_id: writer_id
             )

    assert pidx_disk_mirror_counts() == before_counts
  end

  test "missing camera PIDX catalog is rebuilt from CIDX hour keys without filesystem scan", %{
    root: root
  } do
    volume = %Volume{id: "pidx-camera-catalog-recovery", root: Path.join(root, "a")}
    camera = "cam-camera-catalog-recovery"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_415_000
    config = storage_config(volume)

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)

    assert :ok =
             PreviewActualIndex.upsert_preview(
               config,
               camera,
               %{
                 volume_id: volume.id,
                 hour_key: hour_key,
                 unix_ms: unix_ms,
                 full_path: segment_path
               },
               :jpg,
               preview_path
             )

    assert :ok = PreviewActualIndex.flush()
    assert File.exists?(day_pidx_path(volume, camera, hour_key))
    camera_catalog_path = assert_current_camera_pidx(volume, camera)

    File.rm!(camera_catalog_path)
    PreviewActualIndex.reset_for_test()
    write_cidx_hour(volume, camera, hour_key, unix_ms)

    refute File.exists?(camera_catalog_path)

    assert {:ok, camera_index} = PreviewActualIndex.camera_snapshot(volume, camera)
    hours = map_get(camera_index, :hours, %{})
    assert [summary] = Map.fetch!(hours, hour_key)
    assert map_get(map_get(summary, :counts, %{}), :jpg) == 1
    assert_current_camera_pidx(volume, camera)
  end

  test "legacy migration uses CIDX hour keys without scanning camera filesystem", %{root: root} do
    volume = %Volume{id: "pidx-legacy-term", root: Path.join(root, "a")}
    camera = "cam-legacy-term"
    hour_key = "2026/05/09/12"
    cidx_only_hour_key = "2026/05/09/13"
    unindexed_hour_key = "2026/05/10/14"
    unix_ms = 1_778_342_417_000
    cidx_only_unix_ms = unix_ms + 3_600_000
    unindexed_unix_ms = unix_ms + 93_600_000
    writer_id = HourIndex.writer_id_for_volume(volume)

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    relative_preview_path = Path.relative_to(preview_path, volume.root)
    preview_dir = Path.dirname(relative_preview_path)
    legacy_camera_path = legacy_camera_term_path(volume, camera)
    legacy_hour_path = legacy_hour_term_path(volume, camera, hour_key)

    cidx_only_preview_path =
      write_adjacent_preview(volume.root, camera, cidx_only_hour_key, cidx_only_unix_ms, "jpg")

    cidx_only_relative_preview_path = Path.relative_to(cidx_only_preview_path, volume.root)
    cidx_only_legacy_hour_path = legacy_hour_pidx_path(volume, camera, cidx_only_hour_key)

    legacy_hour_term_name =
      pidx_filename(volume, ".preview_index.term", ".preview_index.", ".term")

    write_legacy_hour_term(legacy_hour_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hour_key: hour_key,
      preview_dir: preview_dir,
      counts: %{jpg: 1, mp4: 0},
      previews: [
        %{
          unix_ms: unix_ms,
          format: :jpg,
          path: relative_preview_path,
          status: :ready,
          size: 7,
          settings_hash: "legacy"
        }
      ]
    })

    write_legacy_hour_pidx(cidx_only_legacy_hour_path, %{
      type: :snapshot,
      index: %{
        previews: [
          %{
            unix_ms: cidx_only_unix_ms,
            format: :jpg,
            path: cidx_only_relative_preview_path,
            status: :ready,
            size: 9,
            settings_hash: "legacy"
          }
        ]
      }
    })

    write_cidx_hour(volume, camera, cidx_only_hour_key, cidx_only_unix_ms)

    unindexed_preview_path =
      write_adjacent_preview(volume.root, camera, unindexed_hour_key, unindexed_unix_ms, "jpg")

    unindexed_relative_preview_path = Path.relative_to(unindexed_preview_path, volume.root)
    unindexed_legacy_hour_path = legacy_hour_pidx_path(volume, camera, unindexed_hour_key)

    write_legacy_hour_pidx(unindexed_legacy_hour_path, %{
      type: :snapshot,
      index: %{
        previews: [
          %{
            unix_ms: unindexed_unix_ms,
            format: :jpg,
            path: unindexed_relative_preview_path,
            status: :ready,
            size: 11,
            settings_hash: "legacy"
          }
        ]
      }
    })

    write_legacy_camera_term(legacy_camera_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hours: %{
        hour_key => [
          %{
            hour_key: hour_key,
            preview_dir: preview_dir,
            index_file: legacy_hour_term_name,
            counts: %{jpg: 1, mp4: 0},
            from_unix_ms: unix_ms,
            to_unix_ms: unix_ms
          }
        ]
      }
    })

    refute File.exists?(day_pidx_path(volume, camera, hour_key))

    assert {:ok, %{candidates: 1, migrated: 1, errors: []}} =
             PreviewActualIndexStartupMigration.run_once(storage_config(volume),
               flush_timeout: 5_000
             )

    assert {:ok, camera_index} = PreviewActualIndex.camera_snapshot(volume, camera)
    hours = map_get(camera_index, :hours, %{})
    assert [summary] = Map.fetch!(hours, hour_key)
    assert map_get(map_get(summary, :counts, %{}), :jpg) == 1
    assert [cidx_only_summary] = Map.fetch!(hours, cidx_only_hour_key)
    assert map_get(map_get(cidx_only_summary, :counts, %{}), :jpg) == 1
    refute Map.has_key?(hours, unindexed_hour_key)

    assert File.exists?(day_pidx_path(volume, camera, hour_key))
    assert File.exists?(day_pidx_path(volume, camera, cidx_only_hour_key))
    assert_current_camera_pidx(volume, camera)
    refute File.exists?(legacy_camera_path)
    refute File.exists?(legacy_hour_path)
    refute File.exists?(cidx_only_legacy_hour_path)
    assert File.exists?(unindexed_legacy_hour_path)

    assert PreviewActualIndex.nearest_preview_path(
             storage_config(volume),
             camera,
             div(unix_ms, 1_000),
             :jpg
           ) == {:ok, preview_path}

    assert PreviewActualIndex.nearest_preview_path(
             storage_config(volume),
             camera,
             div(cidx_only_unix_ms, 1_000),
             :jpg
           ) == {:ok, cidx_only_preview_path}

    assert PreviewActualIndex.nearest_preview_path(
             storage_config(volume),
             camera,
             div(unindexed_unix_ms, 1_000),
             :jpg
           ) == {:error, :preview_not_found}

    stats = PreviewActualIndex.stats()
    actual = map_get(map_get(stats, :native, %{}), :actual, %{})
    assert map_get(actual, :migratedLegacyCameras, 0) >= 1
    assert map_get(actual, :migratedLegacyDays, 0) >= 1
  end

  test "legacy migration retries checked camera when legacy camera index remains", %{root: root} do
    volume = %Volume{id: "pidx-legacy-retry", root: Path.join(root, "a")}
    camera = "cam-legacy-retry"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_417_000
    writer_id = HourIndex.writer_id_for_volume(volume)

    assert {:ok, empty_index} = PreviewActualIndex.camera_snapshot(volume, camera)
    assert map_get(empty_index, :hours, %{}) == %{}

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    relative_preview_path = Path.relative_to(preview_path, volume.root)
    preview_dir = Path.dirname(relative_preview_path)
    legacy_camera_path = legacy_camera_term_path(volume, camera)
    legacy_hour_path = legacy_hour_term_path(volume, camera, hour_key)

    legacy_hour_term_name =
      pidx_filename(volume, ".preview_index.term", ".preview_index.", ".term")

    write_legacy_hour_term(legacy_hour_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hour_key: hour_key,
      preview_dir: preview_dir,
      counts: %{jpg: 1, mp4: 0},
      previews: [
        %{
          unix_ms: unix_ms,
          format: :jpg,
          path: relative_preview_path,
          status: :ready,
          size: 7,
          settings_hash: "legacy"
        }
      ]
    })

    write_legacy_camera_term(legacy_camera_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hours: %{
        hour_key => [
          %{
            hour_key: hour_key,
            preview_dir: preview_dir,
            index_file: legacy_hour_term_name,
            counts: %{jpg: 1, mp4: 0},
            from_unix_ms: unix_ms,
            to_unix_ms: unix_ms
          }
        ]
      }
    })

    assert {:ok, %{"status" => "ok"}} = PreviewActualIndex.migrate_legacy_camera(volume, camera)

    assert {:ok, camera_index} = PreviewActualIndex.camera_snapshot(volume, camera)
    hours = map_get(camera_index, :hours, %{})
    assert [summary] = Map.fetch!(hours, hour_key)
    assert map_get(map_get(summary, :counts, %{}), :jpg) == 1
    assert File.exists?(day_pidx_path(volume, camera, hour_key))
    assert File.exists?(legacy_camera_path)
    assert File.exists?(legacy_hour_path)
  end

  test "startup migration loads legacy PIDX before native preview upserts", %{root: root} do
    volume = %Volume{id: "pidx-startup-migration", root: Path.join(root, "a")}
    camera = "cam-startup-migration"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_417_000
    writer_id = HourIndex.writer_id_for_volume(volume)
    config = storage_config(volume)

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    relative_preview_path = Path.relative_to(preview_path, volume.root)
    preview_dir = Path.dirname(relative_preview_path)
    legacy_camera_path = legacy_camera_term_path(volume, camera)
    legacy_hour_path = legacy_hour_term_path(volume, camera, hour_key)

    legacy_hour_term_name =
      pidx_filename(volume, ".preview_index.term", ".preview_index.", ".term")

    write_legacy_hour_term(legacy_hour_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hour_key: hour_key,
      preview_dir: preview_dir,
      counts: %{jpg: 1, mp4: 0},
      previews: [
        %{
          unix_ms: unix_ms,
          format: :jpg,
          path: relative_preview_path,
          status: :ready,
          size: 7,
          settings_hash: "legacy"
        }
      ]
    })

    write_legacy_camera_term(legacy_camera_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hours: %{
        hour_key => [
          %{
            hour_key: hour_key,
            preview_dir: preview_dir,
            index_file: legacy_hour_term_name,
            counts: %{jpg: 1, mp4: 0},
            from_unix_ms: unix_ms,
            to_unix_ms: unix_ms
          }
        ]
      }
    })

    assert {:ok, %{candidates: 1, migrated: 1, errors: []}} =
             PreviewActualIndexStartupMigration.run_once(config, flush_timeout: 5_000)

    assert File.exists?(day_pidx_path(volume, camera, hour_key))
    refute File.exists?(legacy_camera_path)
    refute File.exists?(legacy_hour_path)

    later_unix_ms = unix_ms + 60_000

    later_preview_path =
      write_adjacent_preview(volume.root, camera, hour_key, later_unix_ms, "jpg")

    later_segment_path = write_segment(volume.root, camera, hour_key, later_unix_ms)

    assert :ok =
             PreviewActualIndex.upsert_preview(
               config,
               camera,
               %{
                 volume_id: volume.id,
                 hour_key: hour_key,
                 unix_ms: later_unix_ms,
                 full_path: later_segment_path
               },
               :jpg,
               later_preview_path
             )

    assert :ok = PreviewActualIndex.flush()
    assert {:ok, camera_index} = PreviewActualIndex.camera_snapshot(volume, camera)
    hours = map_get(camera_index, :hours, %{})
    assert [summary] = Map.fetch!(hours, hour_key)
    assert map_get(map_get(summary, :counts, %{}), :jpg) == 2
  end

  test "startup migration quarantines residual legacy indexes after verified migration", %{
    root: root
  } do
    volume = %Volume{id: "pidx-startup-quarantine", root: Path.join(root, "a")}
    camera = "cam-startup-quarantine"
    hour_key = "2026/05/09/12"
    stale_hour_key = "2026/05/09/13"
    orphan_hour_key = "2026/05/09/14"
    unix_ms = 1_778_342_417_000
    writer_id = HourIndex.writer_id_for_volume(volume)
    config = storage_config(volume)
    timestamp = "20260630T000000Z"

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    relative_preview_path = Path.relative_to(preview_path, volume.root)
    preview_dir = Path.dirname(relative_preview_path)
    legacy_camera_path = legacy_camera_term_path(volume, camera)
    legacy_hour_path = legacy_hour_term_path(volume, camera, hour_key)
    orphan_legacy_hour_path = legacy_hour_pidx_path(volume, camera, orphan_hour_key)
    stale_legacy_hour_path = legacy_hour_term_path(volume, camera, stale_hour_key)

    stale_preview_dir =
      Path.join(["segments", camera | String.split(stale_hour_key, "/") ++ [".previews"]])

    legacy_hour_term_name =
      pidx_filename(volume, ".preview_index.term", ".preview_index.", ".term")

    write_legacy_hour_term(legacy_hour_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hour_key: hour_key,
      preview_dir: preview_dir,
      counts: %{jpg: 1, mp4: 0},
      previews: [
        %{
          unix_ms: unix_ms,
          format: :jpg,
          path: relative_preview_path,
          status: :ready,
          size: 7,
          settings_hash: "legacy"
        }
      ]
    })

    write_legacy_hour_term(stale_legacy_hour_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hour_key: stale_hour_key,
      preview_dir: stale_preview_dir,
      counts: %{jpg: 1, mp4: 0},
      previews: [
        %{
          unix_ms: unix_ms + 3_600_000,
          format: :jpg,
          path: Path.join(stale_preview_dir, "#{unix_ms + 3_600_000}_preview.jpg"),
          status: :ready,
          size: 8,
          settings_hash: "legacy"
        }
      ]
    })

    write_legacy_hour_pidx(orphan_legacy_hour_path, %{
      type: :snapshot,
      index: %{
        previews: [
          %{
            unix_ms: unix_ms + 7_200_000,
            format: :jpg,
            path: "segments/#{camera}/#{orphan_hour_key}/.previews/orphan_preview.jpg",
            status: :ready,
            size: 13,
            settings_hash: "legacy"
          }
        ]
      }
    })

    write_legacy_camera_term(legacy_camera_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hours: %{
        hour_key => [
          %{
            hour_key: hour_key,
            preview_dir: preview_dir,
            index_file: legacy_hour_term_name,
            counts: %{jpg: 1, mp4: 0},
            from_unix_ms: unix_ms,
            to_unix_ms: unix_ms
          }
        ],
        stale_hour_key => [
          %{
            hour_key: stale_hour_key,
            preview_dir: stale_preview_dir,
            index_file: legacy_hour_term_name,
            counts: %{jpg: 1, mp4: 0},
            from_unix_ms: unix_ms + 3_600_000,
            to_unix_ms: unix_ms + 3_600_000
          }
        ]
      }
    })

    assert {:ok,
            %{
              candidates: 1,
              migrated: 1,
              quarantine: %{files: 3, errors: [], roots: [backup_root]}
            }} =
             PreviewActualIndexStartupMigration.run_once(config,
               flush_timeout: 5_000,
               backup_timestamp: timestamp
             )

    assert File.exists?(day_pidx_path(volume, camera, hour_key))
    assert File.exists?(day_pidx_path(volume, camera, stale_hour_key))
    refute File.exists?(legacy_camera_path)
    refute File.exists?(legacy_hour_path)
    refute File.exists?(stale_legacy_hour_path)
    assert File.exists?(orphan_legacy_hour_path)

    assert backup_root ==
             Path.join([volume.root, ".sesame-dvr", "pidx-legacy-migration-backups", timestamp])

    backup_camera_path = backup_legacy_path(volume, legacy_camera_path, timestamp)
    backup_hour_path = backup_legacy_path(volume, legacy_hour_path, timestamp)
    backup_stale_hour_path = backup_legacy_path(volume, stale_legacy_hour_path, timestamp)

    assert File.exists?(backup_camera_path)
    assert File.exists?(backup_hour_path)
    assert File.exists?(backup_stale_hour_path)

    manifest_path = Path.join(backup_root, "manifest.jsonl")

    records =
      manifest_path
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.map(&Jason.decode!/1)

    assert Enum.map(records, & &1["originalPath"]) |> Enum.sort() ==
             Enum.sort([legacy_camera_path, legacy_hour_path, stale_legacy_hour_path])

    assert {:ok, %{candidates: 0, quarantine: %{files: 0}}} =
             PreviewActualIndexStartupMigration.run_once(config,
               flush_timeout: 5_000,
               backup_timestamp: timestamp
             )
  end

  test "startup migration skips camera-listed hours when their legacy hour PIDX is missing", %{
    root: root
  } do
    volume = %Volume{id: "pidx-startup-missing-hour", root: Path.join(root, "a")}
    camera = "cam-startup-missing-hour"
    hour_key = "2026/05/09/12"
    missing_hour_key = "2026/05/09/13"
    unix_ms = 1_778_342_417_000
    writer_id = HourIndex.writer_id_for_volume(volume)
    config = storage_config(volume)
    timestamp = "20260630T000003Z"

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    relative_preview_path = Path.relative_to(preview_path, volume.root)
    preview_dir = Path.dirname(relative_preview_path)
    missing_preview_dir = Path.join(["segments", camera, missing_hour_key, ".previews"])
    legacy_camera_path = legacy_camera_term_path(volume, camera)
    legacy_hour_path = legacy_hour_term_path(volume, camera, hour_key)
    missing_legacy_hour_path = legacy_hour_term_path(volume, camera, missing_hour_key)

    legacy_hour_term_name =
      pidx_filename(volume, ".preview_index.term", ".preview_index.", ".term")

    write_legacy_hour_term(legacy_hour_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hour_key: hour_key,
      preview_dir: preview_dir,
      counts: %{jpg: 1, mp4: 0},
      previews: [
        %{
          unix_ms: unix_ms,
          format: :jpg,
          path: relative_preview_path,
          status: :ready,
          size: 7,
          settings_hash: "legacy"
        }
      ]
    })

    write_legacy_camera_term(legacy_camera_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hours: %{
        hour_key => [
          %{
            hour_key: hour_key,
            preview_dir: preview_dir,
            index_file: legacy_hour_term_name,
            counts: %{jpg: 1, mp4: 0},
            from_unix_ms: unix_ms,
            to_unix_ms: unix_ms
          }
        ],
        missing_hour_key => [
          %{
            hour_key: missing_hour_key,
            preview_dir: missing_preview_dir,
            index_file: legacy_hour_term_name,
            counts: %{jpg: 1, mp4: 0},
            from_unix_ms: unix_ms + 3_600_000,
            to_unix_ms: unix_ms + 3_600_000
          }
        ]
      }
    })

    refute File.exists?(missing_legacy_hour_path)

    assert {:ok,
            %{
              candidates: 1,
              migrated: 1,
              quarantine: %{files: 2, errors: [], roots: [backup_root]}
            }} =
             PreviewActualIndexStartupMigration.run_once(config,
               flush_timeout: 5_000,
               backup_timestamp: timestamp
             )

    assert File.exists?(day_pidx_path(volume, camera, hour_key))
    refute File.exists?(legacy_camera_path)
    refute File.exists?(legacy_hour_path)
    refute File.exists?(missing_legacy_hour_path)
    assert File.exists?(backup_legacy_path(volume, legacy_camera_path, timestamp))
    assert File.exists?(backup_legacy_path(volume, legacy_hour_path, timestamp))

    assert backup_root ==
             Path.join([volume.root, ".sesame-dvr", "pidx-legacy-migration-backups", timestamp])
  end

  test "startup migration keeps partial legacy candidates when one hour PIDX is corrupt", %{
    root: root
  } do
    volume = %Volume{id: "pidx-startup-corrupt-hour", root: Path.join(root, "a")}
    camera = "cam-startup-corrupt-hour"
    good_hour_key = "2026/05/09/12"
    corrupt_hour_key = "2026/05/09/13"
    unix_ms = 1_778_342_417_000
    writer_id = HourIndex.writer_id_for_volume(volume)
    config = storage_config(volume)
    timestamp = "20260630T000004Z"

    preview_path = write_adjacent_preview(volume.root, camera, good_hour_key, unix_ms, "jpg")
    relative_preview_path = Path.relative_to(preview_path, volume.root)
    preview_dir = Path.dirname(relative_preview_path)
    corrupt_preview_dir = Path.join(["segments", camera, corrupt_hour_key, ".previews"])
    legacy_camera_path = legacy_camera_term_path(volume, camera)
    good_legacy_hour_path = legacy_hour_term_path(volume, camera, good_hour_key)
    corrupt_legacy_hour_path = legacy_hour_term_path(volume, camera, corrupt_hour_key)

    legacy_hour_term_name =
      pidx_filename(volume, ".preview_index.term", ".preview_index.", ".term")

    write_legacy_hour_term(good_legacy_hour_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hour_key: good_hour_key,
      preview_dir: preview_dir,
      counts: %{jpg: 1, mp4: 0},
      previews: [
        %{
          unix_ms: unix_ms,
          format: :jpg,
          path: relative_preview_path,
          status: :ready,
          size: 7,
          settings_hash: "legacy"
        }
      ]
    })

    File.mkdir_p!(Path.dirname(corrupt_legacy_hour_path))
    File.write!(corrupt_legacy_hour_path, "not-a-valid-legacy-hour-pidx")

    write_legacy_camera_term(legacy_camera_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hours: %{
        good_hour_key => [
          %{
            hour_key: good_hour_key,
            preview_dir: preview_dir,
            index_file: legacy_hour_term_name,
            counts: %{jpg: 1, mp4: 0},
            from_unix_ms: unix_ms,
            to_unix_ms: unix_ms
          }
        ],
        corrupt_hour_key => [
          %{
            hour_key: corrupt_hour_key,
            preview_dir: corrupt_preview_dir,
            index_file: legacy_hour_term_name,
            counts: %{jpg: 1, mp4: 0},
            from_unix_ms: unix_ms + 3_600_000,
            to_unix_ms: unix_ms + 3_600_000
          }
        ]
      }
    })

    assert {:ok,
            %{
              candidates: 1,
              migrated: 1,
              partial: 1,
              read_failures: 1,
              read_failure_paths: [%{"path" => ^corrupt_legacy_hour_path}],
              quarantine: %{files: 1, errors: [], roots: [backup_root]},
              errors: []
            }} =
             PreviewActualIndexStartupMigration.run_once(config,
               flush_timeout: 5_000,
               backup_timestamp: timestamp
             )

    assert File.exists?(day_pidx_path(volume, camera, good_hour_key))
    assert File.exists?(legacy_camera_path)
    refute File.exists?(good_legacy_hour_path)
    assert File.exists?(corrupt_legacy_hour_path)
    assert File.exists?(backup_legacy_path(volume, good_legacy_hour_path, timestamp))

    refute File.exists?(backup_legacy_path(volume, legacy_camera_path, timestamp))
    refute File.exists?(backup_legacy_path(volume, corrupt_legacy_hour_path, timestamp))

    assert backup_root ==
             Path.join([volume.root, ".sesame-dvr", "pidx-legacy-migration-backups", timestamp])
  end

  test "startup migration quarantines residual paths listed by legacy camera PIDX", %{root: root} do
    volume = %Volume{id: "pidx-startup-quarantine-pidx", root: Path.join(root, "a")}
    camera = "cam-startup-quarantine-pidx"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_417_000
    config = storage_config(volume)
    timestamp = "20260630T000001Z"

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    relative_preview_path = Path.relative_to(preview_path, volume.root)
    preview_dir = Path.dirname(relative_preview_path)
    legacy_camera_path = camera_pidx_path(volume, camera)
    legacy_hour_path = legacy_hour_pidx_path(volume, camera, hour_key)

    write_legacy_hour_pidx(legacy_hour_path, %{
      type: :snapshot,
      index: %{
        previews: [
          %{
            unix_ms: unix_ms,
            format: :jpg,
            path: relative_preview_path,
            status: :ready,
            size: 7,
            settings_hash: "legacy"
          }
        ]
      }
    })

    write_legacy_camera_pidx(legacy_camera_path, %{
      type: :snapshot,
      index: %{
        hours: %{
          hour_key => [
            %{
              hour_key: hour_key,
              preview_dir: preview_dir,
              counts: %{jpg: 1, mp4: 0},
              from_unix_ms: unix_ms,
              to_unix_ms: unix_ms
            }
          ]
        }
      }
    })

    assert {:ok,
            %{
              candidates: 1,
              migrated: 1,
              hours: 1,
              quarantine: %{files: 2, errors: [], roots: [backup_root]}
            }} =
             PreviewActualIndexStartupMigration.run_once(config,
               flush_timeout: 5_000,
               backup_timestamp: timestamp
             )

    assert File.exists?(day_pidx_path(volume, camera, hour_key))
    assert_current_camera_pidx(volume, camera)
    refute File.exists?(legacy_hour_path)
    refute File.exists?(backup_legacy_path(volume, legacy_camera_path, timestamp))
    assert File.exists?(backup_legacy_path(volume, legacy_hour_path, timestamp))

    assert backup_root ==
             Path.join([volume.root, ".sesame-dvr", "pidx-legacy-migration-backups", timestamp])
  end

  test "startup migration migrates all legacy camera-level candidates for one camera", %{
    root: root
  } do
    volume = %Volume{id: "pidx-startup-camera-group", root: Path.join(root, "a")}
    camera = "cam-startup-camera-group"
    pidx_hour_key = "2026/05/09/12"
    term_hour_key = "2026/05/09/13"
    pidx_unix_ms = 1_778_342_417_000
    term_unix_ms = pidx_unix_ms + 3_600_000
    writer_id = HourIndex.writer_id_for_volume(volume)
    config = storage_config(volume)
    timestamp = "20260630T000002Z"

    pidx_preview_path =
      write_adjacent_preview(volume.root, camera, pidx_hour_key, pidx_unix_ms, "jpg")

    pidx_relative_preview_path = Path.relative_to(pidx_preview_path, volume.root)
    pidx_preview_dir = Path.dirname(pidx_relative_preview_path)
    pidx_camera_path = camera_pidx_path(volume, camera)
    pidx_hour_path = legacy_hour_pidx_path(volume, camera, pidx_hour_key)

    term_preview_path =
      write_adjacent_preview(volume.root, camera, term_hour_key, term_unix_ms, "jpg")

    term_relative_preview_path = Path.relative_to(term_preview_path, volume.root)
    term_preview_dir = Path.dirname(term_relative_preview_path)
    term_camera_path = legacy_camera_term_path(volume, camera)
    term_hour_path = legacy_hour_term_path(volume, camera, term_hour_key)

    write_legacy_hour_pidx(pidx_hour_path, %{
      type: :snapshot,
      index: %{
        previews: [
          %{
            unix_ms: pidx_unix_ms,
            format: :jpg,
            path: pidx_relative_preview_path,
            status: :ready,
            size: 7,
            settings_hash: "legacy-pidx"
          }
        ]
      }
    })

    write_legacy_camera_pidx(pidx_camera_path, %{
      type: :snapshot,
      index: %{
        hours: %{
          pidx_hour_key => [
            %{
              hour_key: pidx_hour_key,
              preview_dir: pidx_preview_dir,
              counts: %{jpg: 1, mp4: 0},
              from_unix_ms: pidx_unix_ms,
              to_unix_ms: pidx_unix_ms
            }
          ]
        }
      }
    })

    legacy_hour_term_name =
      pidx_filename(volume, ".preview_index.term", ".preview_index.", ".term")

    write_legacy_hour_term(term_hour_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hour_key: term_hour_key,
      preview_dir: term_preview_dir,
      counts: %{jpg: 1, mp4: 0},
      previews: [
        %{
          unix_ms: term_unix_ms,
          format: :jpg,
          path: term_relative_preview_path,
          status: :ready,
          size: 9,
          settings_hash: "legacy-term"
        }
      ]
    })

    write_legacy_camera_term(term_camera_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hours: %{
        term_hour_key => [
          %{
            hour_key: term_hour_key,
            preview_dir: term_preview_dir,
            index_file: legacy_hour_term_name,
            counts: %{jpg: 1, mp4: 0},
            from_unix_ms: term_unix_ms,
            to_unix_ms: term_unix_ms
          }
        ]
      }
    })

    assert {:ok,
            %{
              candidates: 1,
              migrated: 1,
              hours: 2,
              quarantine: %{files: 4, errors: [], roots: [backup_root]}
            }} =
             PreviewActualIndexStartupMigration.run_once(config,
               flush_timeout: 5_000,
               backup_timestamp: timestamp
             )

    assert File.exists?(day_pidx_path(volume, camera, pidx_hour_key))
    assert File.exists?(day_pidx_path(volume, camera, term_hour_key))
    assert_current_camera_pidx(volume, camera)
    refute File.exists?(term_camera_path)
    refute File.exists?(pidx_hour_path)
    refute File.exists?(term_hour_path)

    refute File.exists?(backup_legacy_path(volume, pidx_camera_path, timestamp))
    assert File.exists?(backup_legacy_path(volume, term_camera_path, timestamp))
    assert File.exists?(backup_legacy_path(volume, pidx_hour_path, timestamp))
    assert File.exists?(backup_legacy_path(volume, term_hour_path, timestamp))

    assert backup_root ==
             Path.join([volume.root, ".sesame-dvr", "pidx-legacy-migration-backups", timestamp])

    assert PreviewActualIndex.nearest_preview_path(
             config,
             camera,
             div(pidx_unix_ms, 1_000),
             :jpg
           ) == {:ok, pidx_preview_path}

    assert PreviewActualIndex.nearest_preview_path(
             config,
             camera,
             div(term_unix_ms, 1_000),
             :jpg
           ) == {:ok, term_preview_path}
  end

  test "legacy migration keeps hourly PIDX when migrated entries do not satisfy summary counts",
       %{
         root: root
       } do
    volume = %Volume{id: "pidx-legacy-partial", root: Path.join(root, "a")}
    camera = "cam-legacy-partial"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_417_000
    writer_id = HourIndex.writer_id_for_volume(volume)

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    relative_preview_path = Path.relative_to(preview_path, volume.root)
    preview_dir = Path.dirname(relative_preview_path)
    legacy_camera_path = legacy_camera_term_path(volume, camera)
    legacy_hour_path = legacy_hour_pidx_path(volume, camera, hour_key)

    write_legacy_hour_pidx(legacy_hour_path, %{
      type: :snapshot,
      index: %{
        previews: [
          %{
            unix_ms: unix_ms,
            format: :jpg,
            path: relative_preview_path,
            status: :ready,
            size: 7,
            settings_hash: "legacy"
          }
        ]
      }
    })

    write_legacy_camera_term(legacy_camera_path, %{
      version: 1,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera,
      hours: %{
        hour_key => [
          %{
            hour_key: hour_key,
            preview_dir: preview_dir,
            counts: %{jpg: 2, mp4: 0},
            from_unix_ms: unix_ms,
            to_unix_ms: unix_ms
          }
        ]
      }
    })

    assert {:ok, camera_index} = PreviewActualIndex.camera_snapshot(volume, camera)
    assert map_get(camera_index, :hours, %{}) == %{}

    refute File.exists?(day_pidx_path(volume, camera, hour_key))
    assert File.exists?(legacy_camera_path)
    assert File.exists?(legacy_hour_path)

    assert PreviewActualIndex.nearest_preview_path(
             storage_config(volume),
             camera,
             div(unix_ms, 1_000),
             :jpg
           ) == {:error, :preview_not_found}
  end

  test "preview lookup does not scan filesystem before explicit preview registration", %{
    root: root
  } do
    volume = %Volume{id: "pidx-miss", root: Path.join(root, "a")}
    camera = "cam-miss"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_420_000

    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    config = storage_config(volume)

    assert PreviewActualIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:error, :preview_not_found}

    refute File.exists?(day_pidx_path(volume, camera, hour_key))
    refute File.exists?(camera_pidx_path(volume, camera))

    assert :ok =
             index_preview(volume, camera, hour_key, unix_ms, :jpg, preview_path, segment_path)

    assert_current_camera_pidx(volume, camera)

    assert PreviewActualIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:ok, preview_path}
  end

  test "delete status transitions hide and then remove preview entries", %{root: root} do
    volume = %Volume{id: "pidx-delete", root: Path.join(root, "a")}
    camera = "cam-delete"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_430_000

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    config = storage_config(volume)

    entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: unix_ms,
      full_path: segment_path
    }

    assert :ok = PreviewActualIndex.upsert_preview(config, camera, entry, :jpg, preview_path)

    assert PreviewActualIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:ok, preview_path}

    assert :ok =
             PreviewActualIndex.preview_delete_pending(
               volume.id,
               volume.root,
               HourIndex.writer_id_for_volume(volume),
               camera,
               hour_key,
               preview_path
             )

    assert PreviewActualIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:error, :preview_not_found}

    assert :ok =
             PreviewActualIndex.preview_delete_done(
               volume,
               camera,
               hour_key,
               preview_path
             )

    assert {:ok, []} =
             PreviewActualIndex.hour_previews(
               volume,
               camera,
               hour_key,
               Path.dirname(preview_path)
             )
  end

  test "retention plan returns PIDX preview candidates and skips delete pending entries", %{
    root: root
  } do
    volume = %Volume{id: "pidx-retention-plan", root: Path.join(root, "a")}
    camera = "cam-retention-plan"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_440_000

    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")
    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    config = storage_config(volume)

    entry = %{
      volume_id: volume.id,
      hour_key: hour_key,
      unix_ms: unix_ms,
      full_path: segment_path
    }

    assert :ok = PreviewActualIndex.upsert_preview(config, camera, entry, :jpg, preview_path)

    assert [
             %{
               type: :file,
               path: ^preview_path,
               metric: :preview_file,
               source: :pidx_actual_retention_plan,
               pidx_actual: true,
               volume_id: "pidx-retention-plan",
               camera: ^camera,
               hour_key: ^hour_key,
               preview_format: "jpg"
             }
           ] = PreviewActualIndex.retention_plan(volume, camera, unix_ms + 1, 10)

    assert :ok =
             PreviewActualIndex.preview_delete_pending(
               volume.id,
               volume.root,
               HourIndex.writer_id_for_volume(volume),
               camera,
               hour_key,
               preview_path
             )

    assert [] = PreviewActualIndex.retention_plan(volume, camera, unix_ms + 1, 10)
  end

  defp storage_config(volume) do
    %Config{storage: %Storage{mode: "multi_volume", volumes: [volume]}}
  end

  defp write_adjacent_preview(root, camera, hour_key, unix_ms, extension) do
    preview_dir =
      Path.join([root, "segments", camera | String.split(hour_key, "/") ++ [".previews"]])

    File.mkdir_p!(preview_dir)
    path = Path.join(preview_dir, "#{unix_ms}_preview.#{extension}")
    File.write!(path, "preview")
    path
  end

  defp write_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    path = Path.join(hour_path, "#{unix_ms}.fmp4")
    File.write!(path, "segment")
    path
  end

  defp index_preview(volume, camera, hour_key, unix_ms, format, preview_path, segment_path) do
    with :ok <-
           PreviewActualIndex.preview_generated(
             volume.id,
             volume.root,
             HourIndex.writer_id_for_volume(volume),
             camera,
             hour_key,
             preview_path,
             unix_ms,
             format,
             segment_path,
             ""
           ) do
      PreviewActualIndex.flush()
    end
  end

  defp write_cidx_hour(volume, camera, hour_key, unix_ms) do
    segment_path = write_segment(volume.root, camera, hour_key, unix_ms)
    hour_path = Path.dirname(segment_path)
    bytes = File.stat!(segment_path).size

    hour_index =
      HourIndex.build(camera, hour_key, hour_path,
        segment_duration: 4,
        validate_files?: false
      )

    ActualIndexState.segment_committed(
      volume,
      camera,
      hour_key,
      hour_path,
      segment_path,
      %{
        unix_ms: unix_ms,
        duration_ms: 4_000,
        bytes: bytes,
        native_hour_index: hour_index
      }
    )

    assert :ok = ActualIndexState.drain_materializers(5_000)
  end

  defp day_pidx_path(volume, camera, hour_key) do
    [year, month, day | _] = String.split(hour_key, "/")

    Path.join([
      volume.root,
      "segments",
      camera,
      year,
      month,
      day,
      pidx_filename(volume, ".preview_index.pidx", ".preview_index.")
    ])
  end

  defp camera_pidx_path(volume, camera) do
    Path.join([
      volume.root,
      "segments",
      camera,
      pidx_filename(volume, ".preview_camera_index.pidx", ".preview_camera_index.")
    ])
  end

  defp assert_current_camera_pidx(volume, camera) do
    path = camera_pidx_path(volume, camera)
    assert {:ok, <<@current_camera_pidx_magic, _rest::binary>>} = File.read(path)
    path
  end

  defp pidx_filename(volume, default, prefix) do
    writer_id = HourIndex.writer_id_for_volume(volume)

    if writer_id == "" do
      default
    else
      prefix <> writer_id <> ".pidx"
    end
  end

  defp pidx_filename(volume, default, prefix, suffix) do
    writer_id = HourIndex.writer_id_for_volume(volume)

    if writer_id == "" do
      default
    else
      prefix <> writer_id <> suffix
    end
  end

  defp legacy_camera_term_path(volume, camera) do
    Path.join([
      volume.root,
      "segments",
      camera,
      pidx_filename(volume, ".preview_camera_index.term", ".preview_camera_index.", ".term")
    ])
  end

  defp legacy_hour_pidx_path(volume, camera, hour_key) do
    Path.join([
      volume.root,
      "segments",
      camera
      | String.split(hour_key, "/") ++
          [".previews", pidx_filename(volume, ".preview_index.pidx", ".preview_index.", ".pidx")]
    ])
  end

  defp legacy_hour_term_path(volume, camera, hour_key) do
    Path.join([
      volume.root,
      "segments",
      camera
      | String.split(hour_key, "/") ++
          [".previews", pidx_filename(volume, ".preview_index.term", ".preview_index.", ".term")]
    ])
  end

  defp backup_legacy_path(volume, path, timestamp) do
    Path.join([
      volume.root,
      ".sesame-dvr",
      "pidx-legacy-migration-backups",
      timestamp,
      Path.relative_to(path, volume.root)
    ])
  end

  defp write_legacy_camera_term(path, term) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, :erlang.term_to_binary(term))
  end

  defp write_legacy_hour_term(path, term) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, :erlang.term_to_binary(term))
  end

  defp write_legacy_hour_pidx(path, record) do
    payload = :erlang.term_to_binary(record)
    record_body = legacy_pidx_record(1, payload)
    committed_offset = 8_192 + byte_size(record_body)
    body = legacy_pidx_header(1, committed_offset) <> :binary.copy(<<0>>, 4_096) <> record_body
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, body)
  end

  defp write_legacy_camera_pidx(path, record) do
    payload = :erlang.term_to_binary(record)
    record_body = legacy_pidx_record(2, payload)
    committed_offset = 8_192 + byte_size(record_body)
    body = legacy_pidx_header(2, committed_offset) <> :binary.copy(<<0>>, 4_096) <> record_body
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, body)
  end

  defp legacy_pidx_header(kind, committed_offset) do
    prefix =
      "SESAME_PIDX_HDR1" <>
        <<1::16, kind::8, 0::8, 1::64, 0::128, committed_offset::64>>

    crc = :erlang.crc32(prefix)

    (prefix <> <<crc::32>>)
    |> pad_binary(4_096)
  end

  defp legacy_pidx_record(kind, payload) do
    "PIDXREC1" <>
      <<1::16, kind::8, 0::72, byte_size(payload)::32, :erlang.crc32(payload)::32>> <> payload
  end

  defp pad_binary(binary, size) do
    binary <> :binary.copy(<<0>>, size - byte_size(binary))
  end

  defp map_get(map, key, default \\ nil)

  defp map_get(%{} = map, key, default),
    do: Map.get(map, key, Map.get(map, Atom.to_string(key), default))

  defp map_get(_map, _key, default), do: default

  defp stop_startup_migration_child do
    case Supervisor.terminate_child(SesameDvr.Supervisor, PreviewActualIndexStartupMigration) do
      :ok -> :ok
      {:error, :not_found} -> :ok
      {:error, :not_running} -> :ok
    end
  end

  defp pidx_disk_mirror_counts do
    stats = PreviewActualIndex.stats()
    native = map_get(stats, :native, %{})
    mirror = map_get(native, :diskMirror, %{})
    {map_get(mirror, :hours, 0), map_get(mirror, :cameras, 0)}
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_preview_actual_index_#{System.unique_integer([:positive])}")
  end
end
