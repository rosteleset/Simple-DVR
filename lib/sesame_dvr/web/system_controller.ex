defmodule SesameDvr.Web.SystemController do
  @moduledoc false

  alias SesameDvr.Archive.Orphans
  alias SesameDvr.Archive.StorageMap
  alias SesameDvr.BeamProfiler
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndexDiagnostics
  alias SesameDvr.EventLogStore
  alias SesameDvr.HotPatch
  alias SesameDvr.Ingest.ArchiveTargetPlan
  alias SesameDvr.IngestProfiler
  alias SesameDvr.LicenseGuard
  alias SesameDvr.ReconciliationProfiler
  alias SesameDvr.RuntimeTuning
  alias SesameDvr.Storage.ActiveWrites
  alias SesameDvr.Storage.CatalogJobStore
  alias SesameDvr.Storage.VolumeManager
  alias SesameDvr.StreamBitrateHistory
  alias SesameDvr.SystemMetricsHistory
  alias SesameDvr.SystemMetrics
  alias SesameDvr.UpdateLauncher
  alias SesameDvr.Version
  alias SesameDvr.Web.ControllerHelpers

  import Plug.Conn

  @max_body_bytes 64 * 1024
  @native_io_gateway_phase_capture_default_ms 8_000
  @native_io_gateway_phase_capture_min_ms 1_000
  @native_io_gateway_phase_capture_max_ms 30_000
  @safe_volume_catalog_rebuild_concurrency 8

  def show(conn) do
    conn = fetch_query_params(conn)
    {json, metrics} = SystemMetrics.snapshot_json_with_metadata(snapshot_opts(conn.query_params))

    conn
    |> put_private(:sesame_dvr_system_status_metrics, metrics)
    |> put_resp_content_type("application/json")
    |> send_resp(200, json)
  end

  def native_io_gateway_phase_capture(conn) do
    conn = fetch_query_params(conn)

    if SesameDvr.debug_enabled?() do
      params =
        conn.query_params
        |> Map.put("debugDiagnostics", "true")
        |> Map.put("cacheTtlMs", "0")

      opts = snapshot_opts(params)
      started_at_ms = System.monotonic_time(:millisecond)
      first = SystemMetrics.snapshot(opts)
      window_ms = native_io_gateway_phase_capture_window_ms(first, params)

      Process.sleep(window_ms)

      second = SystemMetrics.snapshot(opts)
      elapsed_ms = System.monotonic_time(:millisecond) - started_at_ms

      ControllerHelpers.send_json(conn, 200, %{
        phaseCapture: %{
          windowMs: window_ms,
          elapsedMs: elapsed_ms,
          first: first,
          second: second
        }
      })
    else
      send_debug_disabled(conn)
    end
  end

  def features(conn) do
    debug_diagnostics? = SesameDvr.debug_enabled?()

    ControllerHelpers.send_json(conn, 200, %{
      features: %{
        debugDiagnostics: debug_diagnostics?,
        retentionWalDebug: debug_diagnostics?
      }
    })
  end

  def version(conn) do
    ControllerHelpers.send_json(conn, 200, %{version: Version.info()})
  end

  def license(conn) do
    ControllerHelpers.send_json(conn, 200, %{license: LicenseGuard.status()})
  end

  def renew_license(conn) do
    ControllerHelpers.send_json(conn, 200, %{license: LicenseGuard.renew_lease()})
  catch
    :exit, {:timeout, _call} ->
      ControllerHelpers.send_json(conn, 504, %{
        error: "license_renew_timeout",
        message: "license renewal is still running or took too long"
      })

    :exit, reason ->
      ControllerHelpers.send_json(conn, 503, %{
        error: "license_renew_failed",
        reason: inspect(reason)
      })
  end

  def update_status(conn) do
    conn = fetch_query_params(conn)

    ControllerHelpers.send_json(conn, 200, %{
      update: UpdateLauncher.status(update_status_opts(conn.query_params))
    })
  end

  def start_update(conn) do
    case read_optional_json_body(conn) do
      {:ok, %{} = params, conn} ->
        if hot_patch_mode?(params) do
          do_start_hot_patch(conn, params)
        else
          do_start_update(conn, params)
        end

      {:error, _reason, conn} ->
        ControllerHelpers.send_json(conn, 400, %{error: "invalid_update_start_payload"})
    end
  end

  def hot_patch_status(conn) do
    ControllerHelpers.send_json(conn, 200, %{hotPatch: HotPatch.status()})
  end

  def start_hot_patch(conn) do
    case read_optional_json_body(conn) do
      {:ok, %{} = params, conn} ->
        do_start_hot_patch(conn, params)

      {:error, _reason, conn} ->
        ControllerHelpers.send_json(conn, 400, %{error: "invalid_hot_patch_payload"})
    end
  end

  defp do_start_update(conn, params) do
    case UpdateLauncher.start(update_start_opts(params)) do
      {:ok, status} ->
        ControllerHelpers.send_json(conn, 202, %{update: status})

      {:error, :already_running, status} ->
        ControllerHelpers.send_json(conn, 409, %{error: "update_already_running", update: status})

      {:error, :not_configured, status} ->
        ControllerHelpers.send_json(conn, 503, %{
          error: "update_launcher_not_configured",
          update: status
        })

      {:error, reason, status} ->
        ControllerHelpers.send_json(conn, 503, %{
          error: "update_start_failed",
          reason: inspect(reason),
          update: status
        })
    end
  end

  defp do_start_hot_patch(conn, params) do
    params = normalize_hot_patch_params(params)

    case HotPatch.start(params) do
      {:ok, status} ->
        ControllerHelpers.send_json(conn, 202, %{hotPatch: status})

      {:error, :already_running, status} ->
        ControllerHelpers.send_json(conn, 409, %{
          error: "hot_patch_already_running",
          hotPatch: status
        })

      {:error, reason, status} ->
        ControllerHelpers.send_json(conn, 422, %{
          error: "hot_patch_start_failed",
          reason: inspect(reason),
          hotPatch: status
        })
    end
  end

  defp normalize_hot_patch_params(params) do
    if params["source"] || params["manifest"] || params["manifestPath"] || params["artifactType"] do
      params
    else
      Map.put(params, "source", "available")
    end
  end

  defp update_start_opts(params) do
    if truthy_json_param?(params["skipPreStopDrain"]) do
      [skip_pre_stop_drain: true]
    else
      []
    end
  end

  defp truthy_json_param?(value)
       when value in [true, 1, "1", "true", "TRUE", "yes", "YES", "on", "ON"],
       do: true

  defp truthy_json_param?(_value), do: false

  def rollback_update(conn) do
    case UpdateLauncher.rollback() do
      {:ok, status} ->
        ControllerHelpers.send_json(conn, 202, %{update: status})

      {:error, :already_running, status} ->
        ControllerHelpers.send_json(conn, 409, %{error: "update_already_running", update: status})

      {:error, :not_configured, status} ->
        ControllerHelpers.send_json(conn, 503, %{
          error: "update_rollback_not_configured",
          update: status
        })

      {:error, :not_available, status} ->
        ControllerHelpers.send_json(conn, 409, %{
          error: "update_rollback_not_available",
          update: status
        })

      {:error, reason, status} ->
        ControllerHelpers.send_json(conn, 503, %{
          error: "update_rollback_start_failed",
          reason: inspect(reason),
          update: status
        })
    end
  end

  def history(conn) do
    conn = fetch_query_params(conn)

    opts = [
      max_points:
        parse_int(conn.query_params["max_points"]) || parse_int(conn.query_params["maxPoints"]),
      groups: parse_csv(conn.query_params["groups"] || conn.query_params["group"]),
      fields: parse_csv(conn.query_params["fields"] || conn.query_params["field"])
    ]

    {:ok, json} = SystemMetricsHistory.history_json_result(conn.query_params["range"], opts)

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(200, json)
  end

  def stream_bitrate_history(conn) do
    conn = fetch_query_params(conn)

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(
      200,
      StreamBitrateHistory.history_json(conn.query_params["range"],
        max_points:
          parse_int(conn.query_params["max_points"]) || parse_int(conn.query_params["maxPoints"])
      )
    )
  end

  def archive_storage_map(conn) do
    ControllerHelpers.send_json(conn, 200, %{archiveStorageMap: StorageMap.snapshot()})
  end

  def refresh_archive_storage_map(conn) do
    ControllerHelpers.send_json(conn, 202, %{archiveStorageMap: StorageMap.refresh()})
  end

  def runtime_tuning(conn) do
    ControllerHelpers.send_json(conn, 200, %{runtimeTuning: RuntimeTuning.snapshot()})
  end

  def update_runtime_tuning(conn) do
    with {:ok, params, conn} <- read_json_body(conn),
         {:ok, runtime_tuning} <- RuntimeTuning.update(params) do
      ControllerHelpers.send_json(conn, 200, %{runtimeTuning: runtime_tuning})
    else
      {:error, :invalid_json, conn} ->
        ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})

      {:error, reason} ->
        send_runtime_tuning_error(conn, reason)
    end
  end

  def reset_runtime_tuning(conn) do
    {:ok, runtime_tuning} = RuntimeTuning.reset()
    ControllerHelpers.send_json(conn, 200, %{runtimeTuning: runtime_tuning})
  end

  def persist_runtime_tuning_startup(conn) do
    case RuntimeTuning.persist_startup() do
      {:ok, result} ->
        ControllerHelpers.send_json(conn, 200, result)

      {:error, reason} ->
        send_runtime_tuning_error(conn, reason)
    end
  end

  def orphan_archives(conn) do
    result = Store.get() |> Orphans.stats()
    ControllerHelpers.send_json(conn, 200, %{archiveOrphans: result})
  end

  def scan_orphan_archives(conn) do
    result = Store.get() |> Orphans.start_refresh()
    ControllerHelpers.send_json(conn, 200, %{archiveOrphans: result})
  end

  def delete_orphan_archives(conn) do
    result = Store.get() |> Orphans.delete()

    if Map.get(result, :deletedEntryCount, Map.get(result, :deletedDirectoryCount, 0)) > 0 do
      EventLogStore.append(:warning, "Orphan archive data deleted", %{
        source: "system",
        event: "orphan_archives_deleted",
        deletedBytes: Map.get(result, :deletedBytes, 0),
        deletedArchiveBytes: Map.get(result, :deletedArchiveBytes, 0),
        deletedEntryCount: Map.get(result, :deletedEntryCount),
        deletedDirectoryCount: Map.get(result, :deletedDirectoryCount),
        deletedFileCount: Map.get(result, :deletedFileCount),
        failedCount: length(Map.get(result, :failed, []))
      })
    end

    ControllerHelpers.send_json(conn, 200, %{archiveOrphans: result})
  end

  def beam_profile(conn) do
    with_debug_diagnostics(conn, fn conn ->
      conn = fetch_query_params(conn)

      ControllerHelpers.send_json(conn, 200, %{
        beamProfile:
          BeamProfiler.profile(
            duration_ms: parse_int(conn.query_params["duration_ms"]),
            limit: parse_int(conn.query_params["limit"]),
            include_metadata: not truthy?(conn.query_params["light"])
          )
      })
    end)
  end

  def ingest_profile(conn) do
    with_debug_diagnostics(conn, fn conn ->
      conn = fetch_query_params(conn)

      ControllerHelpers.send_json(conn, 200, %{
        ingestProfile: IngestProfiler.profile(ingest_profile_opts(conn.query_params))
      })
    end)
  end

  def reconciliation_profile(conn) do
    with_debug_diagnostics(conn, fn conn ->
      conn = fetch_query_params(conn)

      ControllerHelpers.send_json(conn, 200, %{
        reconciliationProfile:
          ReconciliationProfiler.profile(
            duration_ms: parse_int(conn.query_params["duration_ms"]),
            limit: parse_int(conn.query_params["limit"])
          )
      })
    end)
  end

  def segment_index_profile(conn) do
    with_debug_diagnostics(conn, fn conn ->
      conn = fetch_query_params(conn)

      ControllerHelpers.send_json(conn, 200, %{
        segmentIndexProfile:
          SegmentIndexDiagnostics.profile(
            iterations: parse_int(conn.query_params["iterations"]),
            range_seconds:
              parse_int(conn.query_params["range_seconds"]) ||
                parse_int(conn.query_params["rangeSeconds"]),
            camera_limit:
              parse_int(conn.query_params["camera_limit"]) ||
                parse_int(conn.query_params["cameraLimit"]),
            include_playlists:
              not (truthy?(conn.query_params["no_playlists"]) or
                     truthy?(conn.query_params["noPlaylists"]))
          )
      })
    end)
  end

  def storage_volumes(conn) do
    conn = fetch_query_params(conn)
    opts = storage_opts(conn)
    config = Store.get()
    snapshot_opts = storage_snapshot_opts(opts)

    storage =
      if Keyword.get(opts, :include_catalog_counts, false) or Keyword.get(opts, :force, false) do
        VolumeManager.snapshot(snapshot_opts)
      else
        cached_storage_volumes_snapshot(config, snapshot_opts)
      end
      |> put_active_write_stats(config, opts)

    ControllerHelpers.send_json(conn, 200, %{storage: storage})
  end

  def storage_catalog_jobs(conn) do
    conn = fetch_query_params(conn)

    ControllerHelpers.send_json(conn, 200, %{
      storageCatalogJobs: CatalogJobStore.list(conn.query_params)
    })
  end

  def storage_catalog_job(conn, job_id) do
    case CatalogJobStore.get(job_id) do
      {:ok, job} ->
        ControllerHelpers.send_json(conn, 200, %{storageCatalogJob: job})

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{
          error: "storage_catalog_job_not_found",
          jobId: job_id
        })
    end
  end

  def storage_catalog_job_cancel(conn, job_id) do
    case CatalogJobStore.cancel(job_id) do
      {:ok, job} ->
        ControllerHelpers.send_json(conn, 200, %{storageCatalogJob: job})

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{
          error: "storage_catalog_job_not_found",
          jobId: job_id
        })

      {:error, :not_running} ->
        ControllerHelpers.send_json(conn, 409, %{
          error: "storage_catalog_job_not_running",
          jobId: job_id
        })
    end
  end

  def storage_catalog_job_concurrency(conn, job_id) do
    with {:ok, params, conn} <- read_json_body(conn),
         concurrency when is_integer(concurrency) <-
           parse_int(params["concurrency"]) ||
             parse_int(params["catalogConcurrency"]) ||
             parse_int(params["schedulers"]) do
      case CatalogJobStore.set_concurrency(job_id, concurrency) do
        {:ok, job} ->
          ControllerHelpers.send_json(conn, 200, %{storageCatalogJob: job})

        {:error, :not_found} ->
          ControllerHelpers.send_json(conn, 404, %{
            error: "storage_catalog_job_not_found",
            jobId: job_id
          })

        {:error, :not_running} ->
          ControllerHelpers.send_json(conn, 409, %{
            error: "storage_catalog_job_not_running",
            jobId: job_id
          })

        {:error, :invalid_concurrency} ->
          ControllerHelpers.send_json(conn, 422, %{error: "invalid_catalog_concurrency"})
      end
    else
      {:error, _reason, conn} ->
        ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})

      _other ->
        ControllerHelpers.send_json(conn, 422, %{error: "invalid_catalog_concurrency"})
    end
  end

  def audit_storage_volume(conn, volume_id) do
    storage_volume_catalog_action(conn, volume_id, write: false)
  end

  def rebuild_storage_volume_catalog(conn, volume_id) do
    case read_optional_json_body(conn) do
      {:ok, params, conn} ->
        storage_volume_catalog_action(
          conn,
          volume_id,
          rebuild_storage_volume_catalog_opts(params)
        )

      {:error, _reason, conn} ->
        ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})
    end
  end

  def enable_storage_volume(conn, volume_id) do
    storage_volume_config_action(conn, volume_id, :enabled, true)
  end

  def disable_storage_volume(conn, volume_id) do
    storage_volume_disable_action(conn, volume_id)
  end

  def storage_volume_writable_on(conn, volume_id) do
    storage_volume_config_action(conn, volume_id, :writable, true)
  end

  def storage_volume_writable_off(conn, volume_id) do
    storage_volume_config_action(conn, volume_id, :writable, false)
  end

  def drain_storage_volume(conn, volume_id) do
    storage_volume_drain_action(conn, volume_id)
  end

  defp send_runtime_tuning_error(conn, :invalid_runtime_tuning_payload) do
    ControllerHelpers.send_json(conn, 400, %{error: "invalid_runtime_tuning_payload"})
  end

  defp send_runtime_tuning_error(conn, :empty_runtime_tuning_changes) do
    ControllerHelpers.send_json(conn, 422, %{error: "empty_runtime_tuning_changes"})
  end

  defp send_runtime_tuning_error(conn, {:unknown_runtime_tuning_field, section, key}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "unknown_runtime_tuning_field",
      section: section,
      key: key
    })
  end

  defp send_runtime_tuning_error(conn, {:invalid_runtime_tuning_value, section, key}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "invalid_runtime_tuning_value",
      section: section,
      key: key
    })
  end

  defp send_runtime_tuning_error(conn, {:runtime_tuning_process_not_running, server}) do
    ControllerHelpers.send_json(conn, 503, %{
      error: "runtime_tuning_process_not_running",
      process: inspect(server)
    })
  end

  defp send_runtime_tuning_error(conn, {:read_startup_env_failed, path, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "runtime_tuning_startup_config_read_failed",
      path: path,
      reason: inspect(reason)
    })
  end

  defp send_runtime_tuning_error(conn, {:write_startup_env_failed, path, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "runtime_tuning_startup_config_write_failed",
      path: path,
      reason: inspect(reason)
    })
  end

  defp send_runtime_tuning_error(conn, reason) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "runtime_tuning_failed",
      reason: inspect(reason)
    })
  end

  defp with_debug_diagnostics(conn, fun) when is_function(fun, 1) do
    if SesameDvr.debug_enabled?() do
      fun.(conn)
    else
      send_debug_disabled(conn)
    end
  end

  defp send_debug_disabled(conn) do
    ControllerHelpers.send_json(conn, 404, %{
      error: "debug_disabled",
      message: "Enable debug diagnostics in Runtime tuning or set SESAME_DVR_DEBUG_ENABLED=1"
    })
  end

  defp parse_int(value) when is_integer(value), do: value

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> int
      _other -> nil
    end
  end

  defp parse_int(_value), do: nil

  defp parse_bool(value) when is_boolean(value), do: value

  defp parse_bool(value) when is_binary(value) do
    case String.downcase(String.trim(value)) do
      value when value in ["1", "true", "yes", "on"] -> true
      value when value in ["0", "false", "no", "off"] -> false
      _other -> nil
    end
  end

  defp parse_bool(_value), do: nil

  defp parse_csv(nil), do: nil
  defp parse_csv(""), do: nil

  defp parse_csv(value) when is_binary(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp parse_csv(_value), do: nil

  defp read_optional_json_body(conn) do
    with {:ok, body, conn} <- read_body_chunks(conn, "") do
      case String.trim(body) do
        "" ->
          {:ok, %{}, conn}

        body ->
          case Jason.decode(body) do
            {:ok, decoded} when is_map(decoded) -> {:ok, decoded, conn}
            _other -> {:error, :invalid_json, conn}
          end
      end
    end
  end

  defp read_json_body(conn) do
    with {:ok, body, conn} <- read_body_chunks(conn, ""),
         {:ok, decoded} <- Jason.decode(body),
         true <- is_map(decoded) do
      {:ok, decoded, conn}
    else
      _other -> {:error, :invalid_json, conn}
    end
  end

  defp read_body_chunks(conn, acc) do
    case Plug.Conn.read_body(conn, length: @max_body_bytes) do
      {:ok, chunk, conn} ->
        {:ok, acc <> chunk, conn}

      {:more, chunk, conn} ->
        next_acc = acc <> chunk

        if byte_size(next_acc) > @max_body_bytes do
          {:error, :too_large, conn}
        else
          read_body_chunks(conn, next_acc)
        end

      {:error, reason} ->
        {:error, reason, conn}
    end
  end

  defp rebuild_storage_volume_catalog_opts(params) do
    mode = storage_volume_catalog_rebuild_mode(params)

    mode
    |> storage_volume_catalog_rebuild_opts()
    |> maybe_put_storage_volume_catalog_rebuild_concurrency(params, mode)
  end

  defp storage_volume_catalog_rebuild_mode(params) do
    explicit_mode =
      params["catalogRebuildMode"] ||
        params["catalog_rebuild_mode"] ||
        params["rebuildMode"] ||
        params["mode"]

    cond do
      explicit_mode in ["files", "hour-indexes", "preview-daily-index", "cidx-summary"] ->
        explicit_mode

      explicit_mode in ["cidx", "from-cidx"] ->
        "cidx-summary"

      explicit_mode == "indexes" ->
        "hour-indexes"

      parse_bool(params["rebuildFromFiles"]) ||
        parse_bool(params["rebuild_from_files"]) ||
          parse_bool(params["fromFiles"]) ->
        "files"

      true ->
        "hour-indexes"
    end
  end

  defp storage_volume_catalog_rebuild_opts("files") do
    [
      write: true,
      catalog_rebuild_mode: "files",
      force_camera_index_rebuild: true,
      prefer_existing_hour_indexes: false,
      rebuild_hour_indexes: true,
      include_mp4_info: true
    ]
  end

  defp storage_volume_catalog_rebuild_opts("hour-indexes") do
    [
      write: true,
      catalog_rebuild_mode: "hour-indexes",
      force_camera_index_rebuild: true,
      prefer_existing_hour_indexes: true,
      strict_existing_hour_indexes: true,
      repair_existing_hour_index_summaries: true,
      rebuild_hour_indexes: false,
      include_mp4_info: false
    ]
  end

  defp storage_volume_catalog_rebuild_opts("preview-daily-index") do
    [
      write: true,
      catalog_rebuild_mode: "preview-daily-index"
    ]
  end

  defp storage_volume_catalog_rebuild_opts("cidx-summary") do
    [
      write: true,
      catalog_rebuild_mode: "cidx-summary",
      force_camera_index_rebuild: true,
      prefer_existing_hour_indexes: true
    ]
  end

  defp storage_volume_catalog_rebuild_opts(_mode) do
    storage_volume_catalog_rebuild_opts("hour-indexes")
  end

  defp maybe_put_storage_volume_catalog_rebuild_concurrency(opts, params, mode) do
    case storage_volume_catalog_rebuild_concurrency(params) do
      concurrency when is_integer(concurrency) and concurrency > 0 ->
        Keyword.put(opts, :catalog_camera_concurrency, concurrency)

      _other ->
        maybe_put_safe_volume_catalog_rebuild_concurrency(opts, mode)
    end
  end

  defp storage_volume_catalog_rebuild_concurrency(params) when is_map(params) do
    parse_int(params["catalogConcurrency"]) ||
      parse_int(params["catalog_concurrency"]) ||
      parse_int(params["concurrency"]) ||
      parse_int(params["schedulers"])
  end

  defp storage_volume_catalog_rebuild_concurrency(_params), do: nil

  defp maybe_put_safe_volume_catalog_rebuild_concurrency(opts, mode)
       when mode in ["files", "hour-indexes", "preview-daily-index", "cidx-summary"] do
    Keyword.put_new(opts, :catalog_camera_concurrency, @safe_volume_catalog_rebuild_concurrency)
  end

  defp maybe_put_safe_volume_catalog_rebuild_concurrency(opts, _mode), do: opts

  defp storage_volume_catalog_action(conn, volume_id, opts) do
    case Store.get() |> CatalogJobStore.start_volume_job(volume_id, opts) do
      {:ok, job} ->
        ControllerHelpers.send_json(conn, 202, %{storageCatalogJob: job})

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{
          error: "storage_volume_not_found",
          volumeId: volume_id
        })

      {:error, reason} ->
        ControllerHelpers.send_json(conn, 503, %{
          error: "storage_catalog_job_unavailable",
          reason: inspect(reason)
        })
    end
  end

  defp storage_volume_config_action(conn, volume_id, field, value) do
    result =
      case field do
        :enabled -> Store.set_storage_volume_enabled(volume_id, value)
        :writable -> Store.set_storage_volume_writable(volume_id, value)
      end

    case result do
      {:ok, _volume, config} ->
        storage =
          VolumeManager.refresh(include_catalog_counts: false, active_writes: false)
          |> put_cached_active_write_counts(config)

        volume = Enum.find(storage.volumes, &(&1.id == volume_id))
        refresh_report = refresh_archive_target_plans(config)

        EventLogStore.append(:info, "Storage volume config changed", %{
          source: "storage",
          event: "storage_volume_config_changed",
          volumeId: volume_id,
          field: Atom.to_string(field),
          value: value,
          archiveTargetPlanRefresh: refresh_report
        })

        ControllerHelpers.send_json(conn, 200, %{
          storage: storage,
          volume: volume,
          action: storage_volume_config_action_name(field, value)
        })

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{
          error: "storage_volume_not_found",
          volumeId: volume_id
        })

      {:error, {:persist_failed, reason}} ->
        ControllerHelpers.send_json(conn, 500, %{
          error: "storage_volume_config_persist_failed",
          reason: inspect(reason)
        })

      {:error, reason} ->
        ControllerHelpers.send_json(conn, 422, %{
          error: "storage_volume_config_failed",
          reason: inspect(reason)
        })
    end
  end

  defp storage_volume_config_action_name(:enabled, true), do: "enable"
  defp storage_volume_config_action_name(:enabled, false), do: "disable"
  defp storage_volume_config_action_name(:writable, true), do: "writable_on"
  defp storage_volume_config_action_name(:writable, false), do: "writable_off"

  defp refresh_archive_target_plans(config) do
    ArchiveTargetPlan.refresh_running(config)
  rescue
    error -> %{attempted: 0, updated: 0, skipped: 0, errors: [inspect(error)]}
  catch
    :exit, reason -> %{attempted: 0, updated: 0, skipped: 0, errors: [inspect(reason)]}
  end

  defp active_write_count(config, volume_id) do
    ActiveWrites.count_by_volume(config, volume_id, count_cache_ttl_ms: 0)
  rescue
    _error -> 0
  catch
    :exit, _reason -> 0
  end

  defp storage_volume_disable_action(conn, volume_id) do
    case Store.disable_storage_volume(volume_id) do
      {:ok, _volume, config} ->
        storage =
          VolumeManager.refresh(include_catalog_counts: false, active_writes: false)
          |> put_cached_active_write_counts(config)

        volume = Enum.find(storage.volumes, &(&1.id == volume_id))
        refresh_report = refresh_archive_target_plans(config)

        EventLogStore.append(:info, "Storage volume config changed", %{
          source: "storage",
          event: "storage_volume_config_changed",
          volumeId: volume_id,
          fields: ["enabled", "writable"],
          values: %{"enabled" => false, "writable" => false},
          archiveTargetPlanRefresh: refresh_report
        })

        ControllerHelpers.send_json(conn, 200, %{
          storage: storage,
          volume: volume,
          action: "disable"
        })

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{
          error: "storage_volume_not_found",
          volumeId: volume_id
        })

      {:error, {:persist_failed, reason}} ->
        ControllerHelpers.send_json(conn, 500, %{
          error: "storage_volume_config_persist_failed",
          reason: inspect(reason)
        })

      {:error, reason} ->
        ControllerHelpers.send_json(conn, 422, %{
          error: "storage_volume_config_failed",
          reason: inspect(reason)
        })
    end
  end

  defp storage_volume_drain_action(conn, volume_id) do
    case Store.set_storage_volume_writable(volume_id, false) do
      {:ok, _volume, config} ->
        storage =
          VolumeManager.refresh(include_catalog_counts: false, active_writes: false)
          |> put_cached_active_write_counts(config)

        volume = Enum.find(storage.volumes, &(&1.id == volume_id))
        refresh_report = refresh_archive_target_plans(config)
        active_write_count = active_write_count(config, volume_id)
        drain_status = if active_write_count > 0, do: "draining", else: "drained"

        EventLogStore.append(:info, "Storage volume drain requested", %{
          source: "storage",
          event: "storage_volume_drain_requested",
          volumeId: volume_id,
          activeWriteCount: active_write_count,
          status: drain_status,
          archiveTargetPlanRefresh: refresh_report
        })

        ControllerHelpers.send_json(conn, 200, %{
          action: "drain",
          status: drain_status,
          storage: storage,
          volume: volume
        })

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{
          error: "storage_volume_not_found",
          volumeId: volume_id
        })

      {:error, {:persist_failed, reason}} ->
        ControllerHelpers.send_json(conn, 500, %{
          error: "storage_volume_config_persist_failed",
          reason: inspect(reason)
        })

      {:error, reason} ->
        ControllerHelpers.send_json(conn, 422, %{
          error: "storage_volume_config_failed",
          reason: inspect(reason)
        })
    end
  end

  defp snapshot_opts(params) do
    debug? = truthy?(params["debug"])

    include_debug_diagnostics? =
      debug? or truthy?(params["debugDiagnostics"]) or
        truthy?(params["includeDebugDiagnostics"]) or
        truthy?(params["include_debug_diagnostics"])

    include_retention_wal_debug? =
      debug? or truthy?(params["retentionWalDebug"]) or
        truthy?(params["includeRetentionWalDebug"]) or
        truthy?(params["include_retention_wal_debug"])

    force_fresh_debug? =
      debug? or truthy?(params["forceFreshDebug"]) or truthy?(params["force_fresh_debug"])

    [
      cache_ttl_ms: parse_int(params["cache_ttl_ms"]) || parse_int(params["cacheTtlMs"]) || 5_000,
      include_debug_diagnostics: include_debug_diagnostics?,
      async_initial_debug_snapshot: include_debug_diagnostics? and not force_fresh_debug?,
      include_process_samples:
        debug? or truthy?(params["samples"]) or truthy?(params["includeSamples"]),
      include_os_processes: include_os_processes?(params, debug?),
      include_beam_processes:
        debug? or truthy?(params["beam"]) or truthy?(params["includeBeam"]) or
          truthy?(params["include_beam_processes"]) or truthy?(params["includeBeamProcesses"]),
      include_beam_state_size:
        debug? or truthy?(params["state_size"]) or truthy?(params["stateSize"]) or
          truthy?(params["topStateSize"]),
      include_archive_orphans:
        debug? or truthy?(params["orphans"]) or truthy?(params["archiveOrphans"]) or
          truthy?(params["include_archive_orphans"]) or truthy?(params["includeArchiveOrphans"]),
      include_disks:
        debug? or truthy?(params["disks"]) or truthy?(params["includeDisks"]) or
          truthy?(params["include_disks"]),
      include_network_tuning:
        debug? or truthy?(params["networkTuning"]) or truthy?(params["includeNetworkTuning"]) or
          truthy?(params["include_network_tuning"]),
      include_timing:
        debug? or truthy?(params["timings"]) or truthy?(params["includeTimings"]) or
          truthy?(params["include_timing"]),
      include_retention_details:
        debug? or truthy?(params["retentionDetails"]) or
          truthy?(params["includeRetentionDetails"]) or
          truthy?(params["include_retention_details"]),
      include_retention_wal_debug: include_retention_wal_debug?,
      include_write_queue_details:
        debug? or truthy?(params["detail"]) or truthy?(params["details"]) or
          truthy?(params["writeQueueDetails"]) or
          truthy?(params["includeWriteQueueDetails"]) or
          truthy?(params["include_write_queue_details"])
    ]
  end

  defp native_io_gateway_phase_capture_window_ms(%{} = first, params) do
    requested_ms =
      parse_int(params["window_ms"]) ||
        parse_int(params["windowMs"]) ||
        parse_int(params["nativeIoGatewayPhaseWindowMs"])

    actual_ms =
      first
      |> Map.get(:nativeIoGateway)
      |> native_gateway_map_get(:phaseWindowMs)

    (requested_ms || actual_ms || @native_io_gateway_phase_capture_default_ms)
    |> clamp_int(@native_io_gateway_phase_capture_min_ms, @native_io_gateway_phase_capture_max_ms)
  end

  defp native_gateway_map_get(%{} = map, key) when is_atom(key) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp native_gateway_map_get(_map, _key), do: nil

  defp clamp_int(value, min, max) when is_integer(value),
    do: value |> Kernel.max(min) |> Kernel.min(max)

  defp clamp_int(_value, min, _max), do: min

  defp update_status_opts(params) do
    case parse_int(params["cache_ttl_ms"]) || parse_int(params["cacheTtlMs"]) do
      ttl_ms when is_integer(ttl_ms) -> [cache_ttl_ms: ttl_ms]
      _other -> []
    end
  end

  defp hot_patch_mode?(params) when is_map(params) do
    mode = params["mode"] || params["updateMode"] || params["update_mode"]

    mode
    |> normalized_param()
    |> Kernel.in(["hot_patch", "beam_hot_patch", "hotpatch"])
  end

  defp include_os_processes?(params, debug?) do
    cond do
      truthy?(params["no_os_processes"]) or truthy?(params["noOsProcesses"]) ->
        false

      # The dashboard polls status frequently; on 800-1000 ingest threads a full
      # /proc process walk is diagnostic work, so keep it behind an explicit flag.
      debug? or truthy?(params["os_processes"]) or truthy?(params["osProcesses"]) or
        truthy?(params["include_os_processes"]) or truthy?(params["includeOsProcesses"]) ->
        true

      true ->
        false
    end
  end

  defp ingest_profile_opts(params) do
    [
      limit: parse_int(params["limit"]),
      include_cpu: ingest_profile_cpu_mode(params),
      include_streams: ingest_profile_include_streams(params),
      cpu_sample_interval_ms:
        parse_int(params["cpu_sample_interval_ms"]) || parse_int(params["cpuSampleIntervalMs"])
    ]
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
  end

  defp ingest_profile_cpu_mode(params) do
    value = params["cpu"] || params["include_cpu"] || params["includeCpu"]

    cond do
      is_nil(value) ->
        # The bare HTTP endpoint is polled and benchmarked as an operational API.
        # Full per-stream /proc CPU reads are still available with cpu=true, but
        # doing them by default costs seconds on 1000-stream nodes.
        :cached

      falsey?(value) ->
        false

      normalized_param(value) in ["cached", "cache"] ->
        :cached

      normalized_param(value) in ["aggregate", "summary"] ->
        :aggregate

      truthy?(value) ->
        true

      true ->
        nil
    end
  end

  defp ingest_profile_include_streams(params) do
    value = params["streams"] || params["include_streams"] || params["includeStreams"]

    cond do
      is_nil(value) -> nil
      falsey?(value) -> false
      truthy?(value) -> true
      true -> nil
    end
  end

  defp storage_opts(conn) do
    params = conn.query_params || %{}

    [
      include_catalog_counts:
        truthy?(params["catalog_counts"]) or truthy?(params["catalogCounts"]) or
          truthy?(params["include_catalog_counts"]) or truthy?(params["includeCatalogCounts"]),
      force:
        truthy?(params["refresh"]) or truthy?(params["force"]) or
          truthy?(params["refreshStorage"]),
      active_writes_detail:
        truthy?(params["active_writes"]) or truthy?(params["activeWrites"]) or
          truthy?(params["active_writes_detail"]) or truthy?(params["activeWritesDetail"]) or
          truthy?(params["include_active_writes"]) or truthy?(params["includeActiveWrites"])
    ]
  end

  defp storage_snapshot_opts(opts) do
    opts
    |> Keyword.delete(:force)
    |> Keyword.delete(:active_writes_detail)
    |> Keyword.put(:active_writes, false)
  end

  defp cached_storage_volumes_snapshot(config, snapshot_opts) do
    case VolumeManager.cached_snapshot(
           config,
           snapshot_opts,
           storage_volumes_snapshot_max_age_ms()
         ) do
      {:ok, snapshot} ->
        snapshot

      :error ->
        case VolumeManager.cached_snapshot(config, snapshot_opts, :infinity) do
          {:ok, snapshot} -> snapshot
          :error -> VolumeManager.snapshot(snapshot_opts)
        end
    end
  end

  defp put_active_write_stats(snapshot, config, opts) do
    if Keyword.get(opts, :active_writes_detail, false) do
      put_fresh_active_writes(snapshot, config)
    else
      put_cached_active_write_counts(snapshot, config)
    end
  end

  defp put_cached_active_write_counts(%{volumes: volumes} = snapshot, config)
       when is_list(volumes) do
    counts_by_volume = ActiveWrites.counts_by_volume(config)

    volumes =
      Enum.map(volumes, fn volume ->
        count = Map.get(counts_by_volume, Map.get(volume, :id), 0)

        volume
        |> Map.put(:activeWrites, [])
        |> Map.put(:activeWriteCount, count)
      end)

    put_storage_active_writes_summary(snapshot, volumes)
  end

  defp put_cached_active_write_counts(snapshot, _config), do: snapshot

  defp put_fresh_active_writes(%{volumes: volumes} = snapshot, config) when is_list(volumes) do
    active_writes_by_volume =
      config
      |> ActiveWrites.list([])
      |> Enum.group_by(& &1.volumeId)

    volumes =
      Enum.map(volumes, fn volume ->
        writes = Map.get(active_writes_by_volume, Map.get(volume, :id), [])

        volume
        |> Map.put(:activeWrites, writes)
        |> Map.put(:activeWriteCount, length(writes))
      end)

    put_storage_active_writes_summary(snapshot, volumes)
  end

  defp put_fresh_active_writes(snapshot, _config), do: snapshot

  defp put_storage_active_writes_summary(%{} = snapshot, volumes) when is_list(volumes) do
    summary =
      snapshot
      |> Map.get(:summary, %{})
      |> Map.put(
        :activeWrites,
        Enum.reduce(volumes, 0, &(&2 + Map.get(&1, :activeWriteCount, 0)))
      )

    snapshot
    |> Map.put(:volumes, volumes)
    |> Map.put(:summary, summary)
  end

  defp put_storage_active_writes_summary(snapshot, _volumes), do: snapshot

  defp storage_volumes_snapshot_max_age_ms do
    :sesame_dvr
    |> Application.get_env(:storage_volumes_api_snapshot_max_age_ms, 20_000)
    |> case do
      value when is_integer(value) and value >= 0 -> value
      _other -> 20_000
    end
  end

  defp truthy?(true), do: true

  defp truthy?(value) when is_binary(value) do
    value
    |> normalized_param()
    |> case do
      value when value in ["1", "true", "yes", "on"] -> true
      _other -> false
    end
  end

  defp truthy?(_value), do: false

  defp falsey?(false), do: true

  defp falsey?(value) when is_binary(value) do
    value
    |> normalized_param()
    |> case do
      value when value in ["0", "false", "no", "off"] -> true
      _other -> false
    end
  end

  defp falsey?(_value), do: false

  defp normalized_param(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.downcase()
  end

  defp normalized_param(value), do: value
end
