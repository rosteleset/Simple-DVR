defmodule SesameDvr.Web.SystemControllerTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Plug.Conn
  import Plug.Test

  alias SesameDvr.Archive.Orphans
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Writer
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.EventLogStore
  alias SesameDvr.LicenseGuard
  alias SesameDvr.ReconciliationProfiler
  alias SesameDvr.Retention.Cleaner
  alias SesameDvr.Storage.VolumeManager
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.SystemMetrics
  alias SesameDvr.Web.Router

  setup do
    old_management_token = Application.get_env(:sesame_dvr, :management_token)

    old_management_allow_remote =
      Application.get_env(:sesame_dvr, :management_allow_remote)

    old_management_token_env = System.get_env("SESAME_DVR_MANAGEMENT_TOKEN")
    old_env_file = System.get_env("SESAME_DVR_ENV_FILE")

    old_management_allow_remote_env =
      System.get_env("SESAME_DVR_MANAGEMENT_ALLOW_REMOTE")

    old_artifact_index = Application.get_env(:sesame_dvr, :artifact_index)
    old_artifact_index_json = Application.get_env(:sesame_dvr, :artifact_index_json)
    old_artifact_index_url = Application.get_env(:sesame_dvr, :artifact_index_url)
    old_artifact_host_os_release = Application.get_env(:sesame_dvr, :artifact_host_os_release)
    old_artifact_host_arch = Application.get_env(:sesame_dvr, :artifact_host_arch)
    old_update_systemd_status = Application.get_env(:sesame_dvr, :update_systemd_status)
    old_update_start_command = Application.get_env(:sesame_dvr, :update_start_command)
    old_update_status_path = Application.get_env(:sesame_dvr, :update_status_path)
    old_update_log_path = Application.get_env(:sesame_dvr, :update_log_path)
    old_update_request_path = Application.get_env(:sesame_dvr, :update_request_path)
    old_update_unit = Application.get_env(:sesame_dvr, :update_unit)
    old_rollback_systemd_status = Application.get_env(:sesame_dvr, :rollback_systemd_status)
    old_rollback_state_path = Application.get_env(:sesame_dvr, :rollback_state_path)
    old_rollback_unit = Application.get_env(:sesame_dvr, :rollback_unit)
    old_debug_enabled = Application.get_env(:sesame_dvr, :debug_enabled)
    old_web_slow_request_log_ms = Application.get_env(:sesame_dvr, :web_slow_request_log_ms)
    old_artifact_index_url_env = System.get_env("SESAME_DVR_ARTIFACT_INDEX_URL")
    old_update_request_path_env = System.get_env("SESAME_DVR_UPDATE_REQUEST_PATH")
    old_rollback_state_path_env = System.get_env("SESAME_DVR_ROLLBACK_STATE_PATH")
    old_rollback_unit_env = System.get_env("SESAME_DVR_ROLLBACK_UNIT")
    old_debug_enabled_env = System.get_env("SESAME_DVR_DEBUG_ENABLED")

    System.delete_env("SESAME_DVR_MANAGEMENT_TOKEN")
    System.delete_env("SESAME_DVR_ENV_FILE")
    System.delete_env("SESAME_DVR_MANAGEMENT_ALLOW_REMOTE")
    System.delete_env("SESAME_DVR_ARTIFACT_INDEX_URL")
    System.delete_env("SESAME_DVR_UPDATE_REQUEST_PATH")
    System.delete_env("SESAME_DVR_ROLLBACK_STATE_PATH")
    System.delete_env("SESAME_DVR_ROLLBACK_UNIT")
    System.delete_env("SESAME_DVR_DEBUG_ENABLED")
    Cleaner.reset_retention_catalog_cache_metrics_for_test()
    Application.delete_env(:sesame_dvr, :management_token)
    Application.delete_env(:sesame_dvr, :management_allow_remote)
    Application.delete_env(:sesame_dvr, :artifact_index)
    Application.delete_env(:sesame_dvr, :artifact_index_json)
    Application.delete_env(:sesame_dvr, :artifact_index_url)
    Application.delete_env(:sesame_dvr, :artifact_host_os_release)
    Application.delete_env(:sesame_dvr, :artifact_host_arch)
    Application.delete_env(:sesame_dvr, :update_systemd_status)
    Application.delete_env(:sesame_dvr, :update_start_command)
    Application.delete_env(:sesame_dvr, :update_status_path)
    Application.delete_env(:sesame_dvr, :update_log_path)
    Application.delete_env(:sesame_dvr, :update_request_path)
    Application.delete_env(:sesame_dvr, :update_unit)
    Application.delete_env(:sesame_dvr, :rollback_systemd_status)
    Application.delete_env(:sesame_dvr, :rollback_state_path)
    Application.delete_env(:sesame_dvr, :rollback_unit)
    Application.delete_env(:sesame_dvr, :debug_enabled)
    Application.delete_env(:sesame_dvr, :web_slow_request_log_ms)

    on_exit(fn ->
      restore_env("SESAME_DVR_MANAGEMENT_TOKEN", old_management_token_env)
      restore_env("SESAME_DVR_ENV_FILE", old_env_file)
      restore_env("SESAME_DVR_MANAGEMENT_ALLOW_REMOTE", old_management_allow_remote_env)
      restore_env("SESAME_DVR_ARTIFACT_INDEX_URL", old_artifact_index_url_env)
      restore_env("SESAME_DVR_UPDATE_REQUEST_PATH", old_update_request_path_env)
      restore_env("SESAME_DVR_ROLLBACK_STATE_PATH", old_rollback_state_path_env)
      restore_env("SESAME_DVR_ROLLBACK_UNIT", old_rollback_unit_env)
      restore_env("SESAME_DVR_DEBUG_ENABLED", old_debug_enabled_env)
      restore_app_env(:management_token, old_management_token)
      restore_app_env(:management_allow_remote, old_management_allow_remote)
      restore_app_env(:artifact_index, old_artifact_index)
      restore_app_env(:artifact_index_json, old_artifact_index_json)
      restore_app_env(:artifact_index_url, old_artifact_index_url)
      restore_app_env(:artifact_host_os_release, old_artifact_host_os_release)
      restore_app_env(:artifact_host_arch, old_artifact_host_arch)
      restore_app_env(:update_systemd_status, old_update_systemd_status)
      restore_app_env(:update_start_command, old_update_start_command)
      restore_app_env(:update_status_path, old_update_status_path)
      restore_app_env(:update_log_path, old_update_log_path)
      restore_app_env(:update_request_path, old_update_request_path)
      restore_app_env(:update_unit, old_update_unit)
      restore_app_env(:rollback_systemd_status, old_rollback_systemd_status)
      restore_app_env(:rollback_state_path, old_rollback_state_path)
      restore_app_env(:rollback_unit, old_rollback_unit)
      restore_app_env(:debug_enabled, old_debug_enabled)
      restore_app_env(:web_slow_request_log_ms, old_web_slow_request_log_ms)
    end)
  end

  test "serves system status snapshot" do
    conn =
      conn(:get, "/api/system/status?includeDisks=true&archiveOrphans=true") |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["application/json; charset=utf-8"]

    body = Jason.decode!(conn.resp_body)
    assert is_binary(body["collectedAt"])
    assert is_map(body["host"])
    assert is_map(body["hardware"])
    assert is_map(body["hardware"]["system"])
    assert is_map(body["hardware"]["cpu"])
    assert is_list(body["hardware"]["gpus"])
    assert is_list(body["hardware"]["blockDevices"])
    assert is_integer(body["cpu"]["logicalCores"])
    assert is_list(body["cpu"]["cores"])
    assert is_map(body["memory"])
    assert is_map(body["memory"]["erlangMemory"])
    assert Map.has_key?(body["memory"], "serviceBeamRssBytes")
    assert Map.has_key?(body["memory"], "serviceTotalRssBytes")
    assert Map.has_key?(body["memory"], "serviceMemoryBytes")
    assert Map.has_key?(body["memory"], "dvrMemoryBytes")
    assert Map.has_key?(body["memory"], "ingestMemoryBytes")
    assert Map.has_key?(body["memory"], "ingestNativeMemoryBytes")
    assert Map.has_key?(body["memory"], "ingestProcessMemoryBytes")
    assert Map.has_key?(body["memory"], "onvifMemoryBytes")
    assert Map.has_key?(body["memory"], "nginxMemoryBytes")
    assert Map.has_key?(body["memory"], "dvrRssBytes")
    assert Map.has_key?(body["memory"], "ingestRssBytes")
    assert Map.has_key?(body["memory"], "ingestNativeRssBytes")
    assert Map.has_key?(body["memory"], "ingestProcessRssBytes")
    assert Map.has_key?(body["memory"], "onvifRssBytes")
    assert Map.has_key?(body["memory"], "nginxRssBytes")
    assert is_map(body["processes"]["summary"])
    assert is_map(body["processes"]["sesameDvr"])
    assert is_list(body["processes"]["topCpu"])
    assert is_map(body["processes"]["beam"]["summary"])
    assert is_list(body["processes"]["beam"]["topMemory"])
    assert is_list(body["processes"]["beam"]["byInitialCall"])
    assert is_list(body["processes"]["beam"]["countsByModule"])
    refute Map.has_key?(body["processes"]["beam"], "topStateSize")
    refute Map.has_key?(body["processes"], "samples")

    assert is_list(body["network"]["interfaces"])
    assert is_list(body["disks"])
    assert body["ui"]["features"]["debugDiagnostics"] == false
    assert body["ui"]["features"]["retentionWalDebug"] == false
    assert body["writeQueue"]["status"] == "disabled"
    refute Map.has_key?(body, "indexWal")
    assert body["timelapse"]["status"] == "disabled"
    assert body["retention"]["status"] == "disabled"
    assert is_map(body["retention"]["deleteQueue"])
    assert is_integer(body["retention"]["deleteQueue"]["pending"])
    assert is_map(body["edgeAgents"])
    assert is_integer(body["edgeAgents"]["total"])
    assert is_map(body["edgeAgents"]["pushSessions"])
    assert is_map(body["archiveOrphans"])
    assert body["archiveOrphans"]["status"] in ["pending", "ready", "unavailable"]
  end

  test "slow system status log includes snapshot cache and phase timings" do
    Application.put_env(:sesame_dvr, :web_slow_request_log_ms, 0)

    log =
      capture_log(fn ->
        conn = conn(:get, "/api/system/status?cache_ttl_ms=0") |> Router.call([])
        assert conn.status == 200
      end)

    assert log =~ "slow web request method=GET path=/api/system/status"
    assert log =~ "system_status_cache=built"
    assert log =~ "build_duration_ms="
    assert log =~ "metric_total_ms="
    assert log =~ "top_phases="
  end

  test "system status exposes debug UI feature and gates retention WAL snapshots" do
    conn = conn(:get, "/api/system/features") |> Router.call([])

    assert conn.status == 200
    features = Jason.decode!(conn.resp_body)["features"]
    assert features["debugDiagnostics"] == false
    assert features["retentionWalDebug"] == false

    System.put_env("SESAME_DVR_DEBUG_ENABLED", "1")

    conn = conn(:get, "/api/system/status?cache_ttl_ms=0") |> Router.call([])

    assert conn.status == 200

    body = Jason.decode!(conn.resp_body)
    assert body["ui"]["features"]["debugDiagnostics"] == true
    assert body["ui"]["features"]["debugDiagnosticsIncluded"] == false
    assert body["ui"]["features"]["retentionWalDebug"] == false
    assert body["writeQueue"]["status"] == "disabled"
    refute Map.has_key?(body, "indexWal")
    assert body["timelapse"]["status"] == "disabled"
    assert body["retention"]["status"] == "disabled"
    assert is_map(body["retention"]["deleteQueue"])
    assert is_integer(body["retention"]["deleteQueue"]["pending"])

    conn = conn(:get, "/api/system/status?debug=1&cache_ttl_ms=0") |> Router.call([])
    assert conn.status == 200

    body = Jason.decode!(conn.resp_body)
    assert body["ui"]["features"]["debugDiagnostics"] == true
    assert body["ui"]["features"]["debugDiagnosticsIncluded"] == true
    assert body["ui"]["features"]["retentionWalDebug"] == true
    assert is_map(body["writeQueue"])
    assert is_map(body["timelapse"])
    assert is_map(body["retention"])
  end

  test "debug diagnostics cached request returns pending response during first build" do
    enable_debug_diagnostics()
    clear_system_metrics_cache()

    conn =
      conn(:get, "/api/system/status?debugDiagnostics=true&cache_ttl_ms=5000")
      |> Router.call([])

    assert conn.status == 200

    body = Jason.decode!(conn.resp_body)
    features = body["ui"]["features"]

    assert body["status"] == "debug_snapshot_building"
    assert features["debugDiagnostics"] == true
    assert features["debugDiagnosticsIncluded"] == false
    assert features["debugDiagnosticsBuilding"] == true
  end

  test "runtime tuning API remains available when debug diagnostics are disabled" do
    conn = conn(:get, "/api/system/runtime-tuning") |> Router.call([])

    assert conn.status == 200
    assert is_list(Jason.decode!(conn.resp_body)["runtimeTuning"]["sections"])

    Application.put_env(:sesame_dvr, :debug_enabled, true)

    conn = conn(:get, "/api/system/runtime-tuning") |> Router.call([])

    assert conn.status == 200
    assert is_list(Jason.decode!(conn.resp_body)["runtimeTuning"]["sections"])
  end

  test "persists runtime tuning startup config through system endpoint" do
    env_file =
      Path.join(
        System.tmp_dir!(),
        "sesame-dvr-runtime-tuning-web-#{System.unique_integer([:positive])}.env"
      )

    File.write!(env_file, "OTHER_SETTING='1'\nSESAME_DVR_DEBUG_ENABLED='1'\n")
    System.put_env("SESAME_DVR_ENV_FILE", env_file)

    on_exit(fn -> File.rm(env_file) end)

    conn = conn(:post, "/api/system/runtime-tuning/persist-startup", "{}") |> Router.call([])

    assert conn.status == 200
    body = Jason.decode!(conn.resp_body)
    assert body["startupConfig"]["path"] == env_file
    assert is_list(body["startupConfig"]["writtenKeys"])
    assert is_list(body["startupConfig"]["removedKeys"])
    assert is_map(body["runtimeTuning"])

    data = File.read!(env_file)
    assert data =~ "OTHER_SETTING='1'"
  end

  test "serves orphan archive status without full system snapshot" do
    conn = conn(:get, "/api/system/orphan-archives") |> Router.call([])

    assert conn.status == 200

    body = Jason.decode!(conn.resp_body)
    assert is_map(body["archiveOrphans"])
    assert body["archiveOrphans"]["status"] in ["pending", "ready", "unavailable"]
    refute Map.has_key?(body, "processes")
  end

  test "system snapshot can skip orphan archive stats for metric samplers" do
    snapshot =
      SystemMetrics.snapshot(
        cache_ttl_ms: 0,
        include_os_processes: false,
        include_beam_processes: false,
        include_archive_orphans: false
      )

    assert Map.has_key?(snapshot, :archiveOrphans)
    assert snapshot.archiveOrphans == nil
  end

  test "system status reports every configured storage volume as a disk row" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_system_status_storage_disks_#{System.unique_integer([:positive])}"
      )

    volume_a = Path.join(root, "volume-a")
    volume_b = Path.join(root, "volume-b-missing")
    File.mkdir_p!(volume_a)

    old_store_state = :sys.get_state(Store)

    config = %Config{
      dvr_root: root,
      storage: %Storage{
        mode: "multi_volume",
        volumes: [
          %Volume{id: "volume-a", root: volume_a},
          %Volume{id: "volume-b", root: volume_b}
        ],
        write_policy: %WritePolicy{type: "single", volume_id: "volume-a"}
      }
    }

    :sys.replace_state(Store, fn _state -> config end)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      File.rm_rf!(root)
    end)

    conn =
      conn(:get, "/api/system/status?cache_ttl_ms=0&includeDisks=true")
      |> Router.call([])

    assert conn.status == 200

    disks = Jason.decode!(conn.resp_body)["disks"]

    assert %{
             "volumeId" => "volume-a",
             "volumeRoot" => ^volume_a,
             "diskRole" => "storage_volume",
             "online" => true,
             "totalBytes" => total_bytes
           } = Enum.find(disks, &(&1["volumeId"] == "volume-a"))

    assert is_integer(total_bytes)

    assert %{
             "volumeId" => "volume-b",
             "volumeRoot" => ^volume_b,
             "diskRole" => "storage_volume",
             "online" => false,
             "totalBytes" => nil
           } = Enum.find(disks, &(&1["volumeId"] == "volume-b"))
  end

  test "serves storage volume diagnostics" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_system_storage_volumes_#{System.unique_integer([:positive])}"
      )

    volume_root = Path.join(root, "volume-a")
    File.mkdir_p!(volume_root)

    old_store_state = :sys.get_state(Store)

    config = %Config{
      dvr_root: root,
      storage: %Storage{
        mode: "multi_volume",
        volumes: [%Volume{id: "volume-a", root: volume_root}],
        write_policy: %WritePolicy{type: "single", volume_id: "volume-a"}
      }
    }

    :sys.replace_state(Store, fn _state -> config end)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      File.rm_rf!(root)
    end)

    conn = conn(:get, "/api/storage/volumes") |> Router.call([])

    assert conn.status == 200

    assert %{
             "storage" => %{
               "mode" => "multi_volume",
               "summary" => %{"total" => 1},
               "productionReadiness" => %{
                 "ready" => production_ready,
                 "reasons" => production_reasons
               },
               "volumes" => [
                 %{
                   "id" => "volume-a",
                   "root" => ^volume_root,
                   "enabled" => true,
                   "online" => online,
                   "configuredWritable" => true,
                   "totalBytes" => total_bytes
                 }
               ]
             }
           } = Jason.decode!(conn.resp_body)

    assert is_integer(total_bytes)
    assert is_boolean(online)
    assert is_boolean(production_ready)
    assert is_list(production_reasons)
  end

  test "storage volume diagnostics refresh stale disk usage cache" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_system_storage_volumes_stale_#{System.unique_integer([:positive])}"
      )

    volume_root = Path.join(root, "volume-a")
    File.mkdir_p!(volume_root)

    old_store_state = :sys.get_state(Store)
    old_volume_manager_state = :sys.get_state(VolumeManager)

    config = %Config{
      dvr_root: root,
      storage: %Storage{
        mode: "multi_volume",
        volumes: [%Volume{id: "volume-a", root: volume_root}],
        write_policy: %WritePolicy{type: "single", volume_id: "volume-a"}
      }
    }

    :sys.replace_state(Store, fn _state -> config end)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      :sys.replace_state(VolumeManager, fn _state -> old_volume_manager_state end)
      File.rm_rf!(root)
    end)

    snapshot_opts = [include_catalog_counts: false, active_writes: false]
    fresh_snapshot = VolumeManager.refresh(snapshot_opts)

    stale_snapshot =
      update_in(fresh_snapshot, [:volumes, Access.at(0)], fn volume ->
        volume
        |> Map.put(:usedPercent, 74.0)
        |> Map.put(:usedBytes, 5_525_019_815_936)
        |> Map.put(:freeBytes, 2_011_655_995_392)
      end)

    stale_cached_at_ms = System.monotonic_time(:millisecond) - 60_000
    cache_key = {:erlang.phash2(Config.storage(config)), :erlang.phash2(snapshot_opts)}

    :sys.replace_state(VolumeManager, fn state ->
      :ets.insert(
        :sesame_dvr_volume_snapshot_cache,
        {cache_key, stale_snapshot, stale_cached_at_ms}
      )

      Map.merge(state, %{
        snapshot: stale_snapshot,
        snapshot_cached_at_ms: stale_cached_at_ms,
        snapshot_cache_key: cache_key
      })
    end)

    conn = conn(:get, "/api/storage/volumes") |> Router.call([])

    assert conn.status == 200

    %{"storage" => %{"volumes" => [%{"usedPercent" => used_percent, "usedBytes" => used_bytes}]}} =
      Jason.decode!(conn.resp_body)

    refute used_percent == 74.0
    refute used_bytes == 5_525_019_815_936
  end

  test "audits and rebuilds one storage volume catalog" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_system_storage_volume_action_#{System.unique_integer([:positive])}"
      )

    volume_id = "volume-a-#{System.unique_integer([:positive])}"
    volume = %Volume{id: volume_id, root: Path.join(root, "volume-a")}
    unix_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)

    write_file(
      [volume.root, "segments", "cam1", "2026", "05", "09", "12", "#{unix_ms}.fmp4"],
      "segment"
    )

    old_store_state = :sys.get_state(Store)

    config = %Config{
      dvr_root: root,
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _state -> config end)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      File.rm_rf!(root)
    end)

    audit_conn = conn(:post, "/api/storage/volumes/#{volume.id}/audit") |> Router.call([])
    assert audit_conn.status == 202

    audit_body = Jason.decode!(audit_conn.resp_body)

    assert %{
             "storageCatalogJob" => %{
               "id" => audit_job_id,
               "action" => "audit",
               "dryRun" => true,
               "status" => "running",
               "volumeId" => ^volume_id,
               "elapsedMs" => elapsed_ms,
               "lastProgressAgeMs" => last_progress_age_ms,
               "progress" => %{"phase" => "queued", "updatedAt" => updated_at}
             }
           } = audit_body

    assert is_integer(elapsed_ms)
    assert is_integer(last_progress_age_ms)
    assert is_binary(updated_at)

    jobs_conn = conn(:get, "/api/storage/catalog-jobs?volume_id=#{volume.id}") |> Router.call([])
    assert jobs_conn.status == 200

    assert %{"storageCatalogJobs" => jobs} = Jason.decode!(jobs_conn.resp_body)
    assert Enum.any?(jobs, &(&1["id"] == audit_job_id))

    audit_job = wait_storage_catalog_job(audit_job_id)

    assert %{
             "status" => "completed",
             "result" => %{
               "action" => "audit",
               "dryRun" => true,
               "status" => "ok",
               "volume" => %{
                 "id" => ^volume_id,
                 "status" => "audited",
                 "cameras" => 1,
                 "hours" => 1,
                 "segments" => 1
               }
             }
           } = audit_job

    cancel_completed_conn =
      conn(:post, "/api/storage/catalog-jobs/#{audit_job_id}/cancel") |> Router.call([])

    assert cancel_completed_conn.status == 409

    assert %{"error" => "storage_catalog_job_not_running", "jobId" => ^audit_job_id} =
             Jason.decode!(cancel_completed_conn.resp_body)

    refute File.exists?(VolumeIndex.path(volume))

    audit_event =
      assert_event(fn event ->
        event.event == "storage_volume_audit_completed" and event.volumeId == volume.id
      end)

    progress_event =
      assert_event(fn event ->
        event.event == "storage_volume_catalog_job_progress" and event.jobId == audit_job_id
      end)

    assert audit_event.level == "info"
    assert audit_event.dryRun == true
    assert audit_event.cameras == 1
    assert audit_event.hours == 1
    assert audit_event.segments == 1
    assert progress_event.level == "info"
    assert progress_event.volumeId == volume.id

    rebuild_conn =
      conn(:post, "/api/storage/volumes/#{volume.id}/rebuild-catalog") |> Router.call([])

    assert rebuild_conn.status == 202

    assert %{
             "storageCatalogJob" => %{
               "id" => rebuild_job_id,
               "action" => "rebuild_catalog",
               "dryRun" => false,
               "status" => "running",
               "volumeId" => ^volume_id,
               "progress" => %{"catalogRebuildMode" => "hour-indexes"}
             }
           } = Jason.decode!(rebuild_conn.resp_body)

    rebuild_job = wait_storage_catalog_job(rebuild_job_id)

    assert %{
             "status" => "completed",
             "result" => %{
               "action" => "rebuild_catalog",
               "catalogRebuildMode" => "hour-indexes",
               "dryRun" => false,
               "status" => "ok",
               "volume" => %{
                 "id" => ^volume_id,
                 "status" => "audited",
                 "cameras" => 1,
                 "hours" => 1,
                 "segments" => 1,
                 "catalogPath" => catalog_path
               }
             }
           } = rebuild_job

    assert catalog_path == VolumeIndex.path(volume)
    assert File.regular?(VolumeIndex.path(volume))

    rebuild_files_conn =
      conn(
        :post,
        "/api/storage/volumes/#{volume.id}/rebuild-catalog",
        Jason.encode!(%{rebuildFromFiles: true})
      )
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert rebuild_files_conn.status == 202

    assert %{
             "storageCatalogJob" => %{
               "id" => rebuild_files_job_id,
               "action" => "rebuild_catalog",
               "progress" => %{
                 "catalogRebuildMode" => "files",
                 "catalogConcurrencyTarget" => 8
               }
             }
           } = Jason.decode!(rebuild_files_conn.resp_body)

    assert %{
             "status" => "completed",
             "result" => %{
               "action" => "rebuild_catalog",
               "catalogRebuildMode" => "files",
               "status" => "ok"
             }
           } = wait_storage_catalog_job(rebuild_files_job_id)

    rebuild_hour_indexes_conn =
      conn(
        :post,
        "/api/storage/volumes/#{volume.id}/rebuild-catalog",
        Jason.encode!(%{catalogRebuildMode: "hour-indexes"})
      )
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert rebuild_hour_indexes_conn.status == 202

    assert %{
             "storageCatalogJob" => %{
               "id" => rebuild_hour_indexes_job_id,
               "action" => "rebuild_catalog",
               "progress" => %{
                 "catalogRebuildMode" => "hour-indexes",
                 "catalogConcurrencyTarget" => 8
               }
             }
           } = Jason.decode!(rebuild_hour_indexes_conn.resp_body)

    assert %{
             "status" => "completed",
             "result" => %{
               "action" => "rebuild_catalog",
               "catalogRebuildMode" => "hour-indexes",
               "status" => "ok"
             }
           } = wait_storage_catalog_job(rebuild_hour_indexes_job_id)

    rebuild_cidx_summary_conn =
      conn(
        :post,
        "/api/storage/volumes/#{volume.id}/rebuild-catalog",
        Jason.encode!(%{catalogRebuildMode: "cidx-summary"})
      )
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert rebuild_cidx_summary_conn.status == 202

    assert %{
             "storageCatalogJob" => %{
               "id" => rebuild_cidx_summary_job_id,
               "action" => "rebuild_catalog",
               "progress" => %{
                 "catalogRebuildMode" => "cidx-summary",
                 "catalogConcurrencyTarget" => 8
               }
             }
           } = Jason.decode!(rebuild_cidx_summary_conn.resp_body)

    assert %{
             "status" => "completed",
             "result" => %{
               "action" => "rebuild_catalog",
               "catalogRebuildMode" => "cidx-summary",
               "status" => "ok"
             }
           } = wait_storage_catalog_job(rebuild_cidx_summary_job_id)

    rebuild_hour_indexes_concurrency_conn =
      conn(
        :post,
        "/api/storage/volumes/#{volume.id}/rebuild-catalog",
        Jason.encode!(%{catalogRebuildMode: "hour-indexes", catalogConcurrency: 4})
      )
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert rebuild_hour_indexes_concurrency_conn.status == 202

    assert %{
             "storageCatalogJob" => %{
               "id" => rebuild_hour_indexes_concurrency_job_id,
               "action" => "rebuild_catalog",
               "progress" => %{
                 "catalogRebuildMode" => "hour-indexes",
                 "catalogConcurrencyTarget" => 4
               }
             }
           } = Jason.decode!(rebuild_hour_indexes_concurrency_conn.resp_body)

    assert %{
             "status" => "completed",
             "result" => %{
               "action" => "rebuild_catalog",
               "catalogRebuildMode" => "hour-indexes",
               "status" => "ok"
             }
           } = wait_storage_catalog_job(rebuild_hour_indexes_concurrency_job_id)

    rebuild_event =
      assert_event(fn event ->
        event.event == "storage_volume_catalog_rebuild_completed" and
          event.volumeId == volume.id
      end)

    assert rebuild_event.level == "info"
    assert rebuild_event.dryRun == false
    assert rebuild_event.cameras == 1
    assert rebuild_event.segments == 1

    missing_conn = conn(:post, "/api/storage/volumes/missing/audit") |> Router.call([])
    assert missing_conn.status == 404

    assert %{"error" => "storage_volume_not_found", "volumeId" => "missing"} =
             Jason.decode!(missing_conn.resp_body)
  end

  test "runs failed job when storage volume action target is unavailable" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_system_storage_volume_unavailable_#{System.unique_integer([:positive])}"
      )

    volume = %Volume{id: "volume-off", root: Path.join(root, "volume-off"), enabled: false}
    File.mkdir_p!(volume.root)

    old_store_state = :sys.get_state(Store)

    config = %Config{
      dvr_root: root,
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _state -> config end)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      File.rm_rf!(root)
    end)

    conn = conn(:post, "/api/storage/volumes/#{volume.id}/audit") |> Router.call([])

    assert conn.status == 202

    assert %{
             "storageCatalogJob" => %{
               "id" => job_id,
               "status" => "running",
               "volumeId" => "volume-off"
             }
           } = Jason.decode!(conn.resp_body)

    assert %{
             "status" => "failed",
             "result" => %{
               "status" => "skipped",
               "volume" => %{
                 "id" => "volume-off",
                 "status" => "skipped",
                 "reason" => "disabled"
               }
             }
           } = wait_storage_catalog_job(job_id)

    warning_event =
      assert_event(fn event ->
        event.event == "storage_volume_audit_warning" and event.volumeId == volume.id
      end)

    assert warning_event.level == "warning"
    assert warning_event.status == "skipped"
    assert warning_event.reason == "disabled"
  end

  test "updates storage volume enabled and writable config" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_system_storage_volume_config_#{System.unique_integer([:positive])}"
      )

    config_path = Path.join(root, "config.json")
    volume = %Volume{id: "volume-a", root: Path.join(root, "volume-a")}
    File.mkdir_p!(volume.root)

    old_store_state = :sys.get_state(Store)
    old_config_path = System.get_env("SESAME_DVR_CONFIG_PATH")

    config = %Config{
      dvr_root: root,
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    File.mkdir_p!(Path.dirname(config_path))
    File.write!(config_path, Jason.encode!(Writer.to_map(config)))
    System.put_env("SESAME_DVR_CONFIG_PATH", config_path)
    :sys.replace_state(Store, fn _state -> config end)

    on_exit(fn ->
      restore_env("SESAME_DVR_CONFIG_PATH", old_config_path)
      :sys.replace_state(Store, fn _state -> old_store_state end)
      File.rm_rf!(root)
    end)

    writable_off_conn =
      conn(:post, "/api/storage/volumes/#{volume.id}/writable-off") |> Router.call([])

    assert writable_off_conn.status == 200

    assert %{
             "action" => "writable_off",
             "volume" => %{
               "id" => "volume-a",
               "enabled" => true,
               "configuredWritable" => false,
               "writable" => false
             }
           } = Jason.decode!(writable_off_conn.resp_body)

    assert persisted_volume_field(config_path, "writable") == false

    writable_on_before_disable_conn =
      conn(:post, "/api/storage/volumes/#{volume.id}/writable-on") |> Router.call([])

    assert writable_on_before_disable_conn.status == 200
    assert persisted_volume_field(config_path, "writable") == true

    disable_conn = conn(:post, "/api/storage/volumes/#{volume.id}/disable") |> Router.call([])
    assert disable_conn.status == 200

    assert %{
             "action" => "disable",
             "volume" => %{
               "id" => "volume-a",
               "enabled" => false,
               "configuredWritable" => false,
               "writable" => false,
               "state" => "disabled"
             }
           } = Jason.decode!(disable_conn.resp_body)

    assert persisted_volume_field(config_path, "enabled") == false
    assert persisted_volume_field(config_path, "writable") == false

    enable_conn = conn(:post, "/api/storage/volumes/#{volume.id}/enable") |> Router.call([])
    assert enable_conn.status == 200

    assert %{
             "action" => "enable",
             "volume" => %{"enabled" => true, "configuredWritable" => false}
           } =
             Jason.decode!(enable_conn.resp_body)

    writable_on_conn =
      conn(:post, "/api/storage/volumes/#{volume.id}/writable-on") |> Router.call([])

    assert writable_on_conn.status == 200

    assert %{
             "action" => "writable_on",
             "volume" => %{
               "enabled" => true,
               "configuredWritable" => true
             }
           } = Jason.decode!(writable_on_conn.resp_body)

    assert persisted_volume_field(config_path, "enabled") == true
    assert persisted_volume_field(config_path, "writable") == true

    drain_conn = conn(:post, "/api/storage/volumes/#{volume.id}/drain") |> Router.call([])
    assert drain_conn.status == 200

    assert %{
             "action" => "drain",
             "status" => "drained",
             "volume" => %{
               "id" => "volume-a",
               "configuredWritable" => false,
               "writable" => false,
               "activeWriteCount" => 0
             }
           } = Jason.decode!(drain_conn.resp_body)

    assert persisted_volume_field(config_path, "writable") == false

    missing_conn = conn(:post, "/api/storage/volumes/missing/disable") |> Router.call([])
    assert missing_conn.status == 404
  end

  test "deletes orphan archive directories" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_system_orphan_archives_#{System.unique_integer([:positive])}"
      )

    config = %Config{
      dvr_root: root,
      cameras: [%Camera{name: "cam1", source: "rtsp://example.invalid/stream"}]
    }

    old_store_state = :sys.get_state(Store)
    :sys.replace_state(Store, fn _state -> config end)
    Orphans.clear_cache()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      Orphans.clear_cache()
      File.rm_rf!(root)
    end)

    active = Path.join([root, "segments", "cam1"])
    old_archive = Path.join([root, "segments", "cam-old"])
    ingest = Path.join([root, "segments", "_ingest"])

    write_file([active, "2026", "05", "05", "10", "active.fmp4"], "active")
    write_file([old_archive, "2026", "05", "05", "10", "old.fmp4"], "old")
    write_file([ingest, "cam-old", "staged.fmp4"], "staged")

    conn = conn(:delete, "/api/system/orphan-archives") |> Router.call([])

    assert conn.status == 200

    assert %{
             "archiveOrphans" => %{
               "status" => status,
               "deleting" => true
             }
           } = Jason.decode!(conn.resp_body)

    assert status in ["pending", "ready", "deleting"]

    assert wait_until(fn ->
             Orphans.stats(config).status in ["deleted", "partial"]
           end)

    status_conn = conn(:get, "/api/system/orphan-archives") |> Router.call([])

    assert %{
             "archiveOrphans" => %{
               "status" => "deleted",
               "deleting" => false,
               "deletedDirectoryCount" => 1,
               "failed" => []
             }
           } = Jason.decode!(status_conn.resp_body)

    assert File.dir?(active)
    assert File.dir?(ingest)
    refute File.exists?(old_archive)
  end

  test "starts orphan archive stats scan explicitly" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_system_orphan_scan_#{System.unique_integer([:positive])}"
      )

    config = %Config{
      dvr_root: root,
      cameras: [%Camera{name: "cam1", source: "rtsp://example.invalid/stream"}]
    }

    old_store_state = :sys.get_state(Store)
    :sys.replace_state(Store, fn _state -> config end)
    Orphans.clear_cache()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      Orphans.clear_cache()
      File.rm_rf!(root)
    end)

    write_file([root, "segments", "cam-old", "2026", "05", "05", "10", "old.fmp4"], "old")

    before_scan = conn(:get, "/api/system/status?archiveOrphans=true") |> Router.call([])
    before_body = Jason.decode!(before_scan.resp_body)
    assert before_body["archiveOrphans"]["status"] == "pending"
    assert before_body["archiveOrphans"]["refreshing"] == false

    scan_conn = conn(:post, "/api/system/orphan-archives/scan") |> Router.call([])
    assert scan_conn.status == 200

    scan_body =
      scan_conn.resp_body
      |> Jason.decode!()

    scan_orphans = scan_body["archiveOrphans"]
    assert scan_orphans["status"] in ["pending", "ready"]

    if scan_orphans["refreshing"] do
      assert is_binary(scan_orphans["refreshStartedAt"])
      assert is_integer(scan_orphans["refreshElapsedMs"])
    end

    assert wait_until(fn -> Orphans.stats(config).status == "ready" end)

    stats = Orphans.stats(config)
    assert stats.archiveDirectoryCount == 1
    assert stats.archiveNames == ["cam-old"]

    status_conn = conn(:get, "/api/system/orphan-archives") |> Router.call([])
    assert status_conn.status == 200

    assert %{
             "archiveOrphans" => %{
               "status" => "ready",
               "archiveDirectoryCount" => 1,
               "archiveNames" => ["cam-old"]
             }
           } = Jason.decode!(status_conn.resp_body)
  end

  test "serves server version info" do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_system_version_#{System.unique_integer([:positive])}.json"
      )

    old_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")

    File.write!(
      path,
      Jason.encode!(%{
        "commit" => "abc123def456",
        "commitSha" => "abc123def4567890",
        "commitDate" => "2026-04-30T10:11:12Z",
        "branch" => "elexir-membrane",
        "dirty" => true,
        "buildId" => "abc123def456-20260430101200Z",
        "channel" => "bootstrap-customer-specific",
        "protected" => true,
        "target" => %{
          "os" => "linux",
          "arch" => "amd64",
          "distribution" => "Ubuntu 24.04.4 LTS",
          "otp" => "25.3.2.8+dfsg-1ubuntu4.6",
          "erts" => "13.2.2.5",
          "includeErts" => false
        },
        "runtime" => %{
          "nifName" => "sesame_dvr_native.so",
          "nifSha256" => "def456sha",
          "nifTarget" => "linux-amd64",
          "nifAbi" => "sesame_dvr_native:v1"
        },
        "anchor" => %{
          "required" => false,
          "requiredAbi" => "license_anchor:v1"
        },
        "licensePublicKeyId" => "sha256:abcdef1234567890",
        "licensePublicKeyVersion" => "production",
        "licensePublicKeySha256" => "abcdef1234567890abcdef1234567890",
        "generatedAt" => "2026-04-30T10:12:00Z"
      })
    )

    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)

    on_exit(fn ->
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_path)
      File.rm(path)
    end)

    conn = conn(:get, "/api/system/version") |> Router.call([])

    assert conn.status == 200

    assert %{
             "version" => %{
               "commit" => "abc123def456",
               "commitSha" => "abc123def4567890",
               "commitDate" => "2026-04-30T10:11:12Z",
               "branch" => "elexir-membrane",
               "dirty" => true,
               "buildId" => "abc123def456-20260430101200Z",
               "channel" => "bootstrap-customer-specific",
               "protected" => true,
               "target" => %{
                 "os" => "linux",
                 "arch" => "amd64",
                 "distribution" => "Ubuntu 24.04.4 LTS",
                 "otp" => "25.3.2.8+dfsg-1ubuntu4.6",
                 "erts" => "13.2.2.5",
                 "includeErts" => false
               },
               "runtime" => %{
                 "nifName" => "sesame_dvr_native.so",
                 "nifSha256" => "def456sha",
                 "nifTarget" => "linux-amd64",
                 "nifAbi" => "sesame_dvr_native:v1"
               },
               "anchor" => %{
                 "required" => false,
                 "requiredAbi" => "license_anchor:v1"
               },
               "licensePublicKeyId" => "sha256:abcdef1234567890",
               "licensePublicKeyVersion" => "production",
               "licensePublicKeySha256" => "abcdef1234567890abcdef1234567890",
               "generatedAt" => "2026-04-30T10:12:00Z",
               "source" => "file"
             }
           } = Jason.decode!(conn.resp_body)
  end

  test "serves license status" do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_missing_system_license_#{System.unique_integer([:positive])}.json"
      )

    old_required = System.get_env("SESAME_DVR_LICENSE_REQUIRED")
    old_path = System.get_env("SESAME_DVR_LICENSE_PATH")

    System.put_env("SESAME_DVR_LICENSE_REQUIRED", "true")
    System.put_env("SESAME_DVR_LICENSE_PATH", path)

    on_exit(fn ->
      restore_env("SESAME_DVR_LICENSE_REQUIRED", old_required)
      restore_env("SESAME_DVR_LICENSE_PATH", old_path)
      LicenseGuard.refresh()
    end)

    LicenseGuard.refresh()

    conn = conn(:get, "/api/system/license") |> Router.call([])

    assert conn.status == 200

    assert %{
             "license" => %{
               "status" => "missing",
               "valid" => false,
               "required" => true,
               "configured" => false,
               "path" => ^path,
               "fingerprint" => fingerprint,
               "checkedAt" => checked_at,
               "license" => nil,
               "error" => %{
                 "reason" => "missing_license",
                 "message" => "license file is missing"
               },
               "offline" => %{"status" => "missing"},
               "effective" => %{
                 "valid" => false,
                 "reason" => "missing_license",
                 "message" => "license file is missing"
               },
               "lease" => %{"status" => "not_configured"}
             }
           } = Jason.decode!(conn.resp_body)

    assert is_map(Jason.decode!(conn.resp_body)["license"]["native"])
    assert is_binary(fingerprint)
    assert is_binary(checked_at)
  end

  test "serves update status from configured artifact index" do
    path =
      write_file(
        [
          System.tmp_dir!(),
          "sms_system_update_version_#{System.unique_integer([:positive])}.json"
        ],
        Jason.encode!(%{
          "buildId" => "build-current",
          "commit" => "abc123",
          "commitSha" => "abc123456",
          "channel" => "protected",
          "protected" => true,
          "target" => %{"os" => "linux", "arch" => "amd64", "distribution" => "Ubuntu 24.04 LTS"}
        })
      )

    old_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")

    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)

    Application.put_env(
      :sesame_dvr,
      :artifact_host_os_release,
      %{"ID" => "ubuntu", "VERSION_ID" => "24.04", "PRETTY_NAME" => "Ubuntu 24.04 LTS"}
    )

    Application.put_env(:sesame_dvr, :artifact_host_arch, "amd64")

    Application.put_env(
      :sesame_dvr,
      :artifact_index_json,
      Jason.encode!(%{
        "schema" => "sesame-dvr-protected-artifact-index-v1",
        "artifacts" => [
          %{
            "os" => "ubuntu",
            "version" => "24.04",
            "arch" => "amd64",
            "profile" => "ubuntu24-amd64",
            "channel" => "protected",
            "buildId" => "build-new",
            "artifactJsonUrl" => "https://example.test/artifact.json"
          }
        ],
        "hotPatches" => [
          %{
            "artifactType" => "beam_hot_patch",
            "patchId" => "hot-patch-1",
            "fromBuildId" => "build-current",
            "toBuildId" => "build-new",
            "os" => "ubuntu",
            "version" => "24.04",
            "arch" => "amd64",
            "updateChannel" => "release",
            "manifestJsonUrl" => "https://example.test/hot-patch.json",
            "modules" => ["SesameDvr.Storage.VolumeIndexMaterializer"],
            "requiresQuiesce" => ["volume_index_materializer"]
          }
        ]
      })
    )

    on_exit(fn ->
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_path)
      File.rm(path)
    end)

    conn = conn(:get, "/api/system/update/status") |> Router.call([])

    assert conn.status == 200

    assert %{
             "update" => %{
               "status" => "available",
               "available" => true,
               "current" => %{"buildId" => "build-current"},
               "latest" => %{
                 "buildId" => "build-new",
                 "artifactJsonUrl" => "https://example.test/artifact.json"
               },
               "hotPatch" => %{
                 "artifactType" => "beam_hot_patch",
                 "patchId" => "hot-patch-1",
                 "fromBuildId" => "build-current",
                 "manifestJsonUrl" => "https://example.test/hot-patch.json"
               },
               "host" => %{"os" => "ubuntu", "version" => "24.04", "arch" => "amd64"}
             }
           } = Jason.decode!(conn.resp_body)

    check_conn = conn(:post, "/api/system/update/check", Jason.encode!(%{})) |> Router.call([])
    assert check_conn.status == 200
  end

  test "starts update through configured launcher" do
    test_pid = self()

    Application.put_env(
      :sesame_dvr,
      :artifact_host_os_release,
      %{"ID" => "ubuntu", "VERSION_ID" => "24.04", "PRETTY_NAME" => "Ubuntu 24.04 LTS"}
    )

    Application.put_env(:sesame_dvr, :artifact_host_arch, "amd64")

    Application.put_env(
      :sesame_dvr,
      :artifact_index,
      %{
        "artifacts" => [
          %{
            "os" => "ubuntu",
            "version" => "24.04",
            "arch" => "amd64",
            "profile" => "ubuntu24-amd64",
            "channel" => "protected",
            "buildId" => "build-new",
            "artifactJsonUrl" => "https://example.test/artifact.json"
          }
        ]
      }
    )

    Application.put_env(
      :sesame_dvr,
      :update_systemd_status,
      %{loadState: "loaded", activeState: "inactive", result: "success"}
    )

    Application.put_env(:sesame_dvr, :update_start_command, fn unit ->
      send(test_pid, {:update_started, unit})
      {:ok, %{exitStatus: 0, output: ""}}
    end)

    conn = conn(:post, "/api/system/update/start", Jason.encode!(%{})) |> Router.call([])

    assert conn.status == 202
    assert_receive {:update_started, "sesame-dvr-update.service"}
    assert %{"update" => %{"launcher" => %{"running" => true}}} = Jason.decode!(conn.resp_body)
  end

  test "starts update with one-shot skip drain request" do
    test_pid = self()

    request_path =
      Path.join(
        System.tmp_dir!(),
        "sms_system_update_request_#{System.unique_integer([:positive])}.json"
      )

    on_exit(fn -> File.rm(request_path) end)

    Application.put_env(
      :sesame_dvr,
      :update_systemd_status,
      %{loadState: "loaded", activeState: "inactive", result: "success"}
    )

    Application.put_env(:sesame_dvr, :update_request_path, request_path)

    Application.put_env(:sesame_dvr, :update_start_command, fn unit ->
      send(test_pid, {:update_started, unit, File.read!(request_path)})
      {:ok, %{exitStatus: 0, output: ""}}
    end)

    conn =
      conn(:post, "/api/system/update/start", Jason.encode!(%{skipPreStopDrain: true}))
      |> Router.call([])

    assert conn.status == 202
    assert_receive {:update_started, "sesame-dvr-update.service", raw}
    assert %{"skipPreStopDrain" => true} = Jason.decode!(raw)
  end

  test "starts rollback through configured launcher" do
    test_pid = self()

    release_dir =
      Path.join([
        System.tmp_dir!(),
        "sms_system_update_rollback_release_#{System.unique_integer([:positive])}"
      ])

    File.mkdir_p!(release_dir)

    rollback_state =
      write_file(
        [
          System.tmp_dir!(),
          "sms_system_update_rollback_#{System.unique_integer([:positive])}.json"
        ],
        Jason.encode!(%{
          "available" => true,
          "previous" => %{
            "releaseId" => Path.basename(release_dir),
            "releasePath" => release_dir
          }
        })
      )

    on_exit(fn ->
      File.rm_rf(release_dir)
      File.rm(rollback_state)
    end)

    Application.put_env(
      :sesame_dvr,
      :artifact_host_os_release,
      %{"ID" => "ubuntu", "VERSION_ID" => "24.04", "PRETTY_NAME" => "Ubuntu 24.04 LTS"}
    )

    Application.put_env(:sesame_dvr, :artifact_host_arch, "amd64")
    Application.put_env(:sesame_dvr, :artifact_index, %{"artifacts" => []})

    Application.put_env(
      :sesame_dvr,
      :update_systemd_status,
      %{loadState: "loaded", activeState: "inactive", result: "success"}
    )

    Application.put_env(
      :sesame_dvr,
      :rollback_systemd_status,
      %{loadState: "loaded", activeState: "inactive", result: "success"}
    )

    Application.put_env(:sesame_dvr, :rollback_state_path, rollback_state)

    Application.put_env(:sesame_dvr, :update_start_command, fn unit ->
      send(test_pid, {:update_started, unit})
      {:ok, %{exitStatus: 0, output: ""}}
    end)

    conn = conn(:post, "/api/system/update/rollback", Jason.encode!(%{})) |> Router.call([])

    assert conn.status == 202
    assert_receive {:update_started, "sesame-dvr-rollback.service"}

    assert %{
             "update" => %{
               "launcher" => %{"running" => true, "status" => "rollback"},
               "rollback" => %{"available" => true}
             }
           } = Jason.decode!(conn.resp_body)
  end

  test "serves system metrics history for dashboard charts" do
    conn = conn(:get, "/api/system/history?range=6h") |> Router.call([])

    assert conn.status == 200

    body = Jason.decode!(conn.resp_body)
    assert body["range"]["id"] == "6h"
    assert body["range"]["seconds"] == 21_600
    assert body["ranges"] == ["1h", "6h", "24h", "7d"]
    assert is_integer(body["intervalMs"])
    assert is_integer(body["retentionSeconds"])
    assert is_list(body["samples"])

    case body["latest"] do
      nil ->
        :ok

      latest ->
        assert is_binary(latest["collectedAt"])
        assert Map.has_key?(latest, "cpuPercent")
        assert Map.has_key?(latest, "beamCpuPercent")
        assert Map.has_key?(latest, "onvifCpuPercent")
        assert Map.has_key?(latest, "beamRuntimeBytes")
        assert Map.has_key?(latest, "serviceBeamRssBytes")
        assert Map.has_key?(latest, "serviceTotalRssBytes")
        assert Map.has_key?(latest, "dvrMemoryBytes")
        assert Map.has_key?(latest, "ingestMemoryBytes")
        assert Map.has_key?(latest, "ingestNativeMemoryBytes")
        assert Map.has_key?(latest, "ingestProcessMemoryBytes")
        assert Map.has_key?(latest, "onvifMemoryBytes")
        assert Map.has_key?(latest, "nginxMemoryBytes")
        assert Map.has_key?(latest, "hostOtherMemoryBytes")
        assert Map.has_key?(latest, "ingestCpuPercent")
        assert Map.has_key?(latest, "ingestNativeThreadCpuPercent")
        assert Map.has_key?(latest, "ingestProcessCpuPercent")
        assert Map.has_key?(latest, "beamOtherCpuPercent")
        assert Map.has_key?(latest, "nginxCpuPercent")
        assert Map.has_key?(latest, "serviceCpuPercent")
        assert Map.has_key?(latest, "serviceOtherCpuPercent")
        assert Map.has_key?(latest, "hostOtherCpuPercent")
        assert Map.has_key?(latest, "memoryPercent")
        assert Map.has_key?(latest, "rxBitsPerSecond")
        assert Map.has_key?(latest, "txBitsPerSecond")
        assert Map.has_key?(latest, "disks")
    end
  end

  test "serves per-stream bitrate history" do
    conn = conn(:get, "/api/system/stream-bitrate-history?range=6h") |> Router.call([])

    assert conn.status == 200

    body = Jason.decode!(conn.resp_body)
    assert body["range"]["id"] == "6h"
    assert body["range"]["seconds"] == 21_600
    assert body["ranges"] == ["1h", "6h", "24h", "7d"]
    assert is_integer(body["intervalMs"])
    assert is_integer(body["retentionSeconds"])
    assert is_list(body["samples"])
  end

  test "system status includes backend CPU deltas for stable dashboard rendering" do
    conn(:get, "/api/system/status?cache_ttl_ms=0") |> Router.call([])
    Process.sleep(50)

    conn = conn(:get, "/api/system/status?cache_ttl_ms=0") |> Router.call([])

    assert conn.status == 200

    body = Jason.decode!(conn.resp_body)

    if is_map(body["cpu"]["aggregate"]) do
      assert Map.has_key?(body["cpu"]["aggregate"], "usagePercent")
    end

    assert is_list(body["processes"]["topCpu"])

    case body["processes"]["topCpu"] do
      [process | _rest] -> assert Map.has_key?(process, "cpuPercent")
      [] -> :ok
    end
  end

  test "system status keeps full OS process scan opt-in" do
    light_conn = conn(:get, "/api/system/status?cache_ttl_ms=0") |> Router.call([])

    full_conn =
      conn(:get, "/api/system/status?cache_ttl_ms=0&includeOsProcesses=true") |> Router.call([])

    assert light_conn.status == 200
    assert full_conn.status == 200

    light = Jason.decode!(light_conn.resp_body)
    full = Jason.decode!(full_conn.resp_body)

    assert is_list(light["processes"]["topCpu"])
    assert is_list(full["processes"]["topCpu"])
    assert full["processes"]["summary"]["total"] >= light["processes"]["summary"]["total"]
  end

  test "system status exposes retention catalog cache effectiveness metrics in debug mode" do
    Application.put_env(:sesame_dvr, :debug_enabled, true)

    conn = conn(:get, "/api/system/status?debug=1&cache_ttl_ms=0") |> Router.call([])

    assert conn.status == 200

    catalog_cache = Jason.decode!(conn.resp_body)["retention"]["catalogCache"]

    assert is_map(catalog_cache)
    assert Map.has_key?(catalog_cache, "hitRatePercent")
    assert Map.has_key?(catalog_cache, "hits")
    assert Map.has_key?(catalog_cache, "misses")
    assert Map.has_key?(catalog_cache, "summaryHit")
    assert Map.has_key?(catalog_cache, "hoursHit")
    assert Map.has_key?(catalog_cache, "hoursLookupHit")
    assert Map.has_key?(catalog_cache, "hoursEmpty")
    assert is_map(catalog_cache["camera"])
    assert is_map(catalog_cache["hours"])
    assert Map.has_key?(catalog_cache["camera"], "hitRatePercent")
    assert Map.has_key?(catalog_cache["camera"], "hits")
    assert Map.has_key?(catalog_cache["camera"], "misses")
    assert Map.has_key?(catalog_cache["hours"], "hitRatePercent")
    assert Map.has_key?(catalog_cache["hours"], "hits")
    assert Map.has_key?(catalog_cache["hours"], "misses")
    assert Map.has_key?(catalog_cache["hours"], "empty")
    assert Map.has_key?(catalog_cache["hours"], "entriesHit")
    assert Map.has_key?(catalog_cache["hours"], "estimatedSavedMsTotal")
    assert Map.has_key?(catalog_cache, "loadAvgMs")
    assert Map.has_key?(catalog_cache, "estimatedSavedMsTotal")
    assert Map.has_key?(catalog_cache, "memoryBytes")
    assert Map.has_key?(catalog_cache, "cameraEntries")
    assert Map.has_key?(catalog_cache, "hourEntries")
    assert Map.has_key?(catalog_cache, "prunedOverLimit")
  end

  test "serves debug system status fields on demand" do
    conn = conn(:get, "/api/system/status?debug=1&cache_ttl_ms=0") |> Router.call([])

    assert conn.status == 200

    body = Jason.decode!(conn.resp_body)
    assert is_list(body["processes"]["beam"]["topStateSize"])
    assert is_list(body["processes"]["samples"])
  end

  test "system status uses management auth" do
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

    without_token = conn(:get, "/api/system/status") |> Router.call([])

    assert without_token.status == 401

    with_token =
      conn(:get, "/api/system/status")
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Router.call([])

    assert with_token.status == 200
  end

  test "profiler APIs are available only when debug diagnostics are enabled" do
    for path <- [
          "/api/system/beam_profile?duration_ms=100&limit=5",
          "/api/system/ingest_profile?limit=5",
          "/api/system/reconciliation_profile?limit=5",
          "/api/system/segment_index_profile?iterations=1&no_playlists=1"
        ] do
      conn = conn(:get, path) |> Router.call([])

      assert conn.status == 404
      assert Jason.decode!(conn.resp_body)["error"] == "debug_disabled"
    end
  end

  test "serves BEAM reductions profile" do
    enable_debug_diagnostics()

    conn = conn(:get, "/api/system/beam_profile?duration_ms=100&limit=5") |> Router.call([])

    assert conn.status == 200

    profile = conn.resp_body |> Jason.decode!() |> Map.fetch!("beamProfile")

    assert is_binary(profile["collectedAt"])
    assert is_integer(profile["intervalMs"])
    assert is_integer(profile["totalReductionsDelta"])
    assert is_list(profile["topProcesses"])
    assert is_list(profile["byInitialCall"])
    assert is_list(profile["byCamera"])
    assert is_list(profile["byComponentModule"])
    assert is_list(profile["byStage"])
    assert is_list(profile["byVideoCodec"])
    assert is_list(profile["byResolution"])
    assert is_list(profile["byVideoFps"])
    assert is_list(profile["byAudioMode"])
    assert is_list(profile["byMediaProfile"])
  end

  test "serves lightweight BEAM reductions profile" do
    enable_debug_diagnostics()

    conn = conn(:get, "/api/system/beam_profile?duration_ms=100&light=true") |> Router.call([])

    assert conn.status == 200

    profile = conn.resp_body |> Jason.decode!() |> Map.fetch!("beamProfile")

    assert is_integer(profile["totalReductionsDelta"])
    assert is_list(profile["byInitialCall"])
  end

  test "serves ingest CPU profile" do
    enable_debug_diagnostics()

    conn = conn(:get, "/api/system/ingest_profile?limit=5") |> Router.call([])

    assert conn.status == 200

    profile = conn.resp_body |> Jason.decode!() |> Map.fetch!("ingestProfile")

    assert is_binary(profile["collectedAt"])
    assert is_map(profile["summary"])
    assert is_integer(profile["summary"]["runningStreams"])
    assert is_list(profile["streams"])
  end

  test "defaults ingest profile endpoint to cached CPU mode" do
    enable_debug_diagnostics()

    camera = %Camera{
      name: "ingest_profile_default_cached_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/default-cached"
    }

    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(camera.name)
    end)

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      ingest_producer: "ffmpeg_nif",
      os_pid: String.to_integer(System.pid()),
      ingest_stats: %{packetsTotal: 10}
    })

    conn = conn(:get, "/api/system/ingest_profile?limit=5") |> Router.call([])

    assert conn.status == 200

    profile = conn.resp_body |> Jason.decode!() |> Map.fetch!("ingestProfile")

    assert [%{"name" => name, "cpuTimeJiffies" => nil}] = profile["streams"]
    assert name == camera.name
  end

  test "system stream counts keep archive writers separate from live-buffer-only ingest" do
    archive_camera = %Camera{
      name: "system_metrics_archive_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/recent-ingest",
      enabled: true
    }

    live_buffer_camera = %Camera{
      name: "system_metrics_live_buffer_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/live-buffer",
      enabled: true,
      archive_enabled: false
    }

    old_config = Store.get()
    DiskFlowMetrics.reset!()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      RuntimeState.clear_status(archive_camera.name)
      RuntimeState.clear_status(live_buffer_camera.name)
      DiskFlowMetrics.reset!()
    end)

    :sys.replace_state(Store, fn _state ->
      %Config{cameras: [archive_camera, live_buffer_camera]}
    end)

    now_ms = System.system_time(:millisecond)

    RuntimeState.put_status(archive_camera.name, %{
      running: true,
      ingest_producer: "ffmpeg_nif",
      ingest_stats: %{
        lastPacketUnixMs: now_ms,
        packetsTotal: 10,
        bytesIn: 1024,
        writePacketNs: 1,
        outputMode: "archive_fmp4_direct",
        directOutputWriteBytes: 1024,
        directFileWriteBytes: 1024,
        archiveCommitEvents: 1
      }
    })

    RuntimeState.put_status(live_buffer_camera.name, %{
      running: true,
      ingest_producer: "ffmpeg_nif",
      ingest_stats: %{
        lastPacketUnixMs: now_ms,
        packetsTotal: 10,
        bytesIn: 1024,
        writePacketNs: 1
      }
    })

    DiskFlowMetrics.record_archive_bytes(live_buffer_camera.name, 1024, now_ms)

    snapshot =
      SystemMetrics.snapshot(
        cache_ttl_ms: 0,
        include_process_samples: false,
        include_os_processes: false,
        include_beam_processes: false,
        include_beam_state_size: false,
        include_archive_orphans: false,
        include_disks: false
      )

    assert snapshot.streams.runtimeOn == 2
    assert snapshot.streams.archiveWriting == 1
    assert snapshot.streams.archiveNotWriting == 0
    assert snapshot.streams.liveBufferActive == 1
  end

  test "serves cached ingest CPU profile for dashboard polling" do
    enable_debug_diagnostics()

    conn =
      conn(:get, "/api/system/ingest_profile?limit=5&cpu=cached&cpuSampleIntervalMs=60000")
      |> Router.call([])

    assert conn.status == 200

    profile = conn.resp_body |> Jason.decode!() |> Map.fetch!("ingestProfile")

    assert is_binary(profile["collectedAt"])
    assert is_map(profile["summary"])
    assert is_list(profile["streams"])
  end

  test "serves reconciliation profile" do
    enable_debug_diagnostics()
    ReconciliationProfiler.reset()

    ReconciliationProfiler.span(:work_scan, %{camera: "reconcile-test"}, fn ->
      Enum.reduce(1..100, 0, &+/2)
    end)

    conn = conn(:get, "/api/system/reconciliation_profile?limit=5") |> Router.call([])

    assert conn.status == 200

    profile = conn.resp_body |> Jason.decode!() |> Map.fetch!("reconciliationProfile")

    assert is_binary(profile["collectedAt"])
    assert profile["measurement"]["cpuProxy"] == "beam_reductions"
    assert profile["summary"]["events"] >= 1
    assert is_integer(profile["summary"]["reductions"])
    assert is_list(profile["byStage"])
    assert is_list(profile["byCamera"])
    assert is_list(profile["byCameraStage"])
  end

  test "serves SegmentIndex live profile" do
    enable_debug_diagnostics()

    conn =
      conn(:get, "/api/system/segment_index_profile?iterations=1&no_playlists=1")
      |> Router.call([])

    assert conn.status == 200

    profile = conn.resp_body |> Jason.decode!() |> Map.fetch!("segmentIndexProfile")

    assert profile["schema"] == "sesame-dvr-segment-index-live-profile-v1"
    assert is_binary(profile["collectedAt"])
    assert is_map(profile["summary"])
    assert is_list(profile["cameras"])
    assert profile["options"]["iterations"] == 1
    assert profile["options"]["include_playlists"] == false
  end

  test "BEAM reductions profile uses management auth" do
    Application.put_env(:sesame_dvr, :management_token, "secret-token")
    enable_debug_diagnostics()

    without_token = conn(:get, "/api/system/beam_profile?duration_ms=100") |> Router.call([])

    assert without_token.status == 401

    with_token =
      conn(:get, "/api/system/beam_profile?duration_ms=100")
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Router.call([])

    assert with_token.status == 200
  end

  test "system history uses management auth" do
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

    without_token = conn(:get, "/api/system/history") |> Router.call([])

    assert without_token.status == 401

    with_token =
      conn(:get, "/api/system/history")
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Router.call([])

    assert with_token.status == 200
  end

  test "license status uses management auth" do
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

    without_token = conn(:get, "/api/system/license") |> Router.call([])

    assert without_token.status == 401

    renew_without_token =
      conn(:post, "/api/system/license/renew", Jason.encode!(%{})) |> Router.call([])

    assert renew_without_token.status == 401

    with_token =
      conn(:get, "/api/system/license")
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Router.call([])

    assert with_token.status == 200

    renew_with_token =
      conn(:post, "/api/system/license/renew", Jason.encode!(%{}))
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert renew_with_token.status == 200
  end

  test "ingest profile uses management auth" do
    Application.put_env(:sesame_dvr, :management_token, "secret-token")
    enable_debug_diagnostics()

    without_token = conn(:get, "/api/system/ingest_profile") |> Router.call([])

    assert without_token.status == 401

    with_token =
      conn(:get, "/api/system/ingest_profile")
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Router.call([])

    assert with_token.status == 200
  end

  test "reconciliation profile uses management auth" do
    Application.put_env(:sesame_dvr, :management_token, "secret-token")
    enable_debug_diagnostics()

    without_token = conn(:get, "/api/system/reconciliation_profile") |> Router.call([])

    assert without_token.status == 401

    with_token =
      conn(:get, "/api/system/reconciliation_profile")
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Router.call([])

    assert with_token.status == 200
  end

  test "SegmentIndex live profile uses management auth" do
    Application.put_env(:sesame_dvr, :management_token, "secret-token")
    enable_debug_diagnostics()

    without_token =
      conn(:get, "/api/system/segment_index_profile?iterations=1") |> Router.call([])

    assert without_token.status == 401

    with_token =
      conn(:get, "/api/system/segment_index_profile?iterations=1")
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Router.call([])

    assert with_token.status == 200
  end

  test "rejects forwarded non-local system status requests" do
    conn =
      conn(:get, "/api/system/status")
      |> Plug.Conn.put_req_header("x-forwarded-for", "203.0.113.10")
      |> Router.call([])

    assert conn.status == 403
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)

  defp enable_debug_diagnostics do
    Application.put_env(:sesame_dvr, :debug_enabled, true)
  end

  defp clear_system_metrics_cache do
    case :ets.whereis(SesameDvr.SystemMetrics.Cache) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end
  end

  defp write_file(parts, content) when is_list(parts) do
    path = Path.join(parts)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
    path
  end

  defp persisted_volume_field(config_path, field) do
    config_path
    |> File.read!()
    |> Jason.decode!()
    |> get_in(["storage", "volumes", Access.at(0), field])
  end

  defp assert_event(match_fun) do
    if wait_until(fn -> Enum.any?(EventLogStore.list(200), &event_matches?(&1, match_fun)) end) do
      Enum.find(EventLogStore.list(200), &event_matches?(&1, match_fun))
    else
      flunk("expected event was not written; recent events: #{inspect(EventLogStore.list(20))}")
    end
  end

  defp event_matches?(event, match_fun) do
    match_fun.(event)
  rescue
    KeyError -> false
  end

  defp wait_storage_catalog_job(job_id, attempts \\ 40)

  defp wait_storage_catalog_job(job_id, attempts) when attempts > 0 do
    conn = conn(:get, "/api/storage/catalog-jobs/#{job_id}") |> Router.call([])
    assert conn.status == 200

    job = Jason.decode!(conn.resp_body)["storageCatalogJob"]

    if job["status"] == "running" do
      Process.sleep(25)
      wait_storage_catalog_job(job_id, attempts - 1)
    else
      job
    end
  end

  defp wait_storage_catalog_job(job_id, 0) do
    flunk("storage catalog job did not finish: #{job_id}")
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
