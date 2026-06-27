defmodule SesameDvr.Streams do
  @moduledoc false

  require Logger

  alias SesameDvr.Camera.Manager
  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Camera.FFprobe
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.SourceFallback
  alias SesameDvr.Config.Loader
  alias SesameDvr.Config.RetentionDuration
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Writer
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.EdgeAgents
  alias SesameDvr.EventLogStore
  alias SesameDvr.Failover.Feature, as: FailoverFeature
  alias SesameDvr.Failover.PeerUrl
  alias SesameDvr.Ingest.Producer
  alias SesameDvr.Ingest.PushEndpoint
  alias SesameDvr.Ingest.PushSessionRegistry
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Onvif
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.ActiveWrites
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CatalogJobStore
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Storage.VolumeManager
  alias SesameDvr.Streams.BulkJobStore

  @event_archive_retention_feature "event_archive_retention"
  @source_fallback_feature "source_fallback_url"
  alias SesameDvr.Timelapse.Generator, as: TimelapseGenerator
  alias SesameDvr.Timelapse.ManifestStore, as: TimelapseManifestStore
  alias SesameDvr.Web.ManagementToken

  @min_archive_stale_seconds 300
  @hevc_archive_stale_seconds 900
  @live_ingest_activity_window_ms 30_000
  @stream_warning_window_seconds 300
  @default_bulk_runtime_concurrency 20
  @list_latest_entry_concurrency 100
  @list_latest_entry_timeout_ms 50
  @list_onvif_status_timeout_ms 750
  @list_cache_table __MODULE__.ListCache
  @default_list_cache_ttl_ms 2_000

  @camera_keys %{
    name: "name",
    display_name: "displayName",
    source: "source",
    fallback_source: "fallbackSource",
    fallback_sources: "fallbackSources",
    source_type: "sourceType",
    push: "push",
    enabled: "enabled",
    archive_enabled: "archiveEnabled",
    retention_days: "retentionDays",
    event_archive_retention_enabled: "eventArchiveRetentionEnabled",
    event_archive_max_bytes: "eventArchiveMaxBytes",
    event_archive_max_duration: "eventArchiveMaxDuration",
    event_archive_max_age: "eventArchiveMaxAge",
    timelapse_enabled: "timelapseEnabled",
    timelapse_frames_per_hour: "timelapseFramesPerHour",
    timelapse_retention_days: "timelapseRetentionDays",
    timelapse_playback_fps: "timelapsePlaybackFps",
    disable_audio: "disableAudio",
    webrtc_fast_start: "webrtcFastStart",
    audio_codec: "audioCodec",
    direct_archive_video_timeline_repair_mode: "directArchiveVideoTimelineRepairMode",
    ingest_producer: "ingestProducer",
    failover: "failover",
    auth_mode: "authMode",
    auth_token: "authToken"
  }

  @failover_keys %{
    :mode => "mode",
    :peer_url => "peerUrl",
    :peerUrl => "peerUrl",
    "peer_url" => "peerUrl",
    :repair => "repair",
    :repair_enabled => "repairEnabled",
    :repairEnabled => "repairEnabled",
    "repair_enabled" => "repairEnabled",
    :poll_interval_sec => "pollIntervalSec",
    :pollIntervalSec => "pollIntervalSec",
    "poll_interval_sec" => "pollIntervalSec",
    :failure_threshold => "failureThreshold",
    :failureThreshold => "failureThreshold",
    "failure_threshold" => "failureThreshold",
    :recovery_threshold => "recoveryThreshold",
    :recoveryThreshold => "recoveryThreshold",
    "recovery_threshold" => "recoveryThreshold",
    :recovery_min_stable_sec => "recoveryMinStableSec",
    :recoveryMinStableSec => "recoveryMinStableSec",
    :stable_recovery_duration_sec => "recoveryMinStableSec",
    :stableRecoveryDurationSec => "stableRecoveryDurationSec",
    "recovery_min_stable_sec" => "recoveryMinStableSec",
    "stable_recovery_duration_sec" => "recoveryMinStableSec",
    :master_fresh_segment_max_age_sec => "masterFreshSegmentMaxAgeSec",
    :masterFreshSegmentMaxAgeSec => "masterFreshSegmentMaxAgeSec",
    "master_fresh_segment_max_age_sec" => "masterFreshSegmentMaxAgeSec",
    :failover_start_cooldown_sec => "failoverStartCooldownSec",
    :failoverStartCooldownSec => "failoverStartCooldownSec",
    "failover_start_cooldown_sec" => "failoverStartCooldownSec",
    :failover_stop_delay_sec => "failoverStopDelaySec",
    :failoverStopDelaySec => "failoverStopDelaySec",
    "failover_stop_delay_sec" => "failoverStopDelaySec",
    :backup_retention_max_bytes => "backupRetentionMaxBytes",
    :backupRetentionMaxBytes => "backupRetentionMaxBytes",
    "backup_retention_max_bytes" => "backupRetentionMaxBytes",
    :hot_buffer => "hotBuffer",
    :hotBuffer => "hotBuffer",
    "hot_buffer" => "hotBuffer"
  }

  @failover_repair_keys %{
    :enabled => "enabled",
    :poll_interval_sec => "pollIntervalSec",
    :pollIntervalSec => "pollIntervalSec",
    "poll_interval_sec" => "pollIntervalSec",
    :lookback_hours => "lookbackHours",
    :lookbackHours => "lookbackHours",
    "lookback_hours" => "lookbackHours",
    :max_bandwidth_bytes_per_sec => "maxBandwidthBytesPerSec",
    :maxBandwidthBytesPerSec => "maxBandwidthBytesPerSec",
    "max_bandwidth_bytes_per_sec" => "maxBandwidthBytesPerSec",
    :max_concurrent_downloads => "maxConcurrentDownloads",
    :maxConcurrentDownloads => "maxConcurrentDownloads",
    :max_repair_concurrency => "maxConcurrentDownloads",
    :maxConcurrency => "maxConcurrency",
    "max_concurrent_downloads" => "maxConcurrentDownloads",
    "max_repair_concurrency" => "maxConcurrentDownloads",
    :delete_on_backup => "deleteOnBackup",
    :deleteOnBackup => "deleteOnBackup",
    "delete_on_backup" => "deleteOnBackup",
    :delete_grace_sec => "deleteGraceSec",
    :deleteGraceSec => "deleteGraceSec",
    "delete_grace_sec" => "deleteGraceSec"
  }

  @failover_hot_buffer_keys %{
    :enabled => "enabled",
    :duration_sec => "durationSec",
    :durationSec => "durationSec",
    "duration_sec" => "durationSec",
    :max_bytes => "maxBytes",
    :maxBytes => "maxBytes",
    "max_bytes" => "maxBytes"
  }

  @ingest_affecting_camera_fields [
    :source,
    :fallback_source,
    :fallback_sources,
    :source_type,
    :push,
    :enabled,
    :archive_enabled,
    :disable_audio,
    :audio_codec,
    :direct_archive_video_timeline_repair_mode,
    :ingest_producer
  ]

  def list(opts \\ []) do
    config = Store.get()

    case list_cache_ttl_ms(opts) do
      ttl_ms when ttl_ms > 0 -> cached_list(config, ttl_ms)
      _other -> build_list(config)
    end
  end

  def clear_list_cache do
    case :ets.whereis(@list_cache_table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end
  end

  defp build_list(config) do
    ffprobe_summaries = FFprobeStore.summaries_current(config.cameras)
    runtime_statuses = RuntimeState.runtime_statuses(config.cameras)
    active_writes = active_archive_writes_by_camera(config, runtime_statuses)
    onvif_statuses = onvif_statuses(config)
    latest_entries = latest_archive_entries(config, config.cameras, catalog: false, hot: true)
    warning_statuses = stream_warning_statuses(config.cameras)

    Enum.map(
      config.cameras,
      &stream_status(
        &1,
        config,
        ffprobe_summaries,
        runtime_statuses,
        onvif_statuses,
        latest_entries,
        warning_statuses,
        active_writes
      )
    )
  end

  defp cached_list(config, ttl_ms) do
    now_ms = System.monotonic_time(:millisecond)
    cache_key = {:streams_list, list_config_cache_key(config)}

    case list_cache_get(cache_key) do
      %{cached_at_ms: cached_at_ms, streams: streams} when now_ms - cached_at_ms <= ttl_ms ->
        streams

      _other ->
        streams = build_list(config)
        list_cache_put(cache_key, %{cached_at_ms: now_ms, streams: streams})
        streams
    end
  end

  defp list_cache_ttl_ms(opts) do
    opts
    |> Keyword.get(:cache_ttl_ms, @default_list_cache_ttl_ms)
    |> case do
      value when is_integer(value) -> max(value, 0)
      value when is_binary(value) -> max(parse_int(value) || 0, 0)
      _other -> @default_list_cache_ttl_ms
    end
  end

  defp list_config_cache_key(%Config{} = config) do
    :erlang.phash2({config.cameras, config.onvif_devices, config.agents, config.agent_cameras})
  end

  defp list_cache_get(key) do
    case :ets.whereis(@list_cache_table) do
      :undefined ->
        nil

      table ->
        case :ets.lookup(table, key) do
          [{^key, value}] -> value
          [] -> nil
        end
    end
  end

  defp list_cache_put(key, value) do
    case ensure_list_cache_table() do
      :undefined -> :ok
      table -> :ets.insert(table, {key, value})
    end

    value
  end

  defp ensure_list_cache_table do
    case :ets.whereis(@list_cache_table) do
      :undefined ->
        try do
          :ets.new(@list_cache_table, [
            :named_table,
            :public,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> :ets.whereis(@list_cache_table)
        end

      table ->
        table
    end
  end

  def fetch(name) when is_binary(name) do
    config = Store.get()

    case Store.fetch_camera(name) do
      {:ok, camera} ->
        runtime_statuses = RuntimeState.runtime_statuses([camera])

        {:ok,
         stream_status(
           camera,
           config,
           %{name => FFprobeStore.summary_current(camera)},
           runtime_statuses,
           onvif_statuses(config),
           latest_archive_entries(config, [camera]),
           stream_warning_statuses([camera]),
           active_archive_writes_by_camera(config, runtime_statuses)
         )}

      :error ->
        {:error, :not_found}
    end
  end

  def logs(name, limit \\ 300) when is_binary(name) do
    case Store.fetch_camera(name) do
      {:ok, _camera} -> {:ok, %{name: name, logs: FFmpegLogStore.list(name, limit)}}
      :error -> {:error, :not_found}
    end
  end

  def ffprobe(name) when is_binary(name) do
    case Store.fetch_camera(name) do
      {:ok, camera} -> {:ok, %{name: name, ffprobe: FFprobeStore.get_current(camera)}}
      :error -> {:error, :not_found}
    end
  end

  def refresh_ffprobe(name) when is_binary(name) do
    case Store.fetch_camera(name) do
      {:ok, camera} ->
        refresh =
          case FFprobe.start_async(camera, min_interval_ms: 0) do
            :ok -> "queued"
            {:skip, reason} -> Atom.to_string(reason)
          end

        {:ok, %{name: name, ffprobe: FFprobeStore.get_current(camera), refresh: refresh}}

      :error ->
        {:error, :not_found}
    end
  end

  def rebuild_catalog(name, opts \\ []) when is_binary(name) do
    with {:ok, camera} <- Store.fetch_camera(name),
         {:ok, job} <-
           Store.get()
           |> CatalogJobStore.start_camera_job(camera.name, stream_catalog_rebuild_opts(opts)) do
      {:ok, %{name: camera.name, storageCatalogJob: job}}
    else
      :error -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  def rebuild_timelapse_manifest(name, opts \\ []) when is_binary(name) do
    config = Store.get()

    with {:ok, camera} <- Store.fetch_camera(name),
         :ok <- TimelapseGenerator.rebuild_manifest(config, camera, opts) do
      {:ok,
       %{
         name: camera.name,
         timelapseManifest: %{
           status: "rebuilt",
           playlistPath: TimelapseManifestStore.playlist_path(config, camera.name),
           recordsPath: TimelapseManifestStore.records_path(config, camera.name)
         }
       }}
    else
      :error -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  defp stream_catalog_rebuild_opts(opts) do
    opts
    |> Keyword.get(:catalog_rebuild_mode)
    |> stream_catalog_rebuild_mode_opts()
    |> maybe_put_catalog_camera_concurrency(opts)
  end

  defp stream_catalog_rebuild_mode_opts("hour-indexes") do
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

  defp stream_catalog_rebuild_mode_opts("files") do
    [
      write: true,
      catalog_rebuild_mode: "files",
      prefer_existing_hour_indexes: false,
      rebuild_hour_indexes: true,
      include_mp4_info: true
    ]
  end

  defp stream_catalog_rebuild_mode_opts(_mode) do
    [
      write: true,
      rebuild_hour_indexes: true,
      include_mp4_info: true
    ]
  end

  defp maybe_put_catalog_camera_concurrency(base_opts, opts) do
    case Keyword.get(opts, :catalog_camera_concurrency) do
      value when is_integer(value) and value > 0 ->
        Keyword.put(base_opts, :catalog_camera_concurrency, value)

      _other ->
        base_opts
    end
  end

  def store_static_image(name, body) when is_binary(name) and is_binary(body) do
    with :ok <- validate_new_camera_name(name),
         :ok <- validate_static_image(body),
         {:ok, source} <- persist_static_image(Store.get(), name, body) do
      EventLogStore.append(:info, "Static JPEG source uploaded: #{name}", %{
        source: "streams",
        event: "static_image_uploaded",
        camera: name,
        bytes: byte_size(body)
      })

      {:ok, %{name: name, source: source, sourceType: "image", bytes: byte_size(body)}}
    end
  end

  def store_static_video(name, body) when is_binary(name) and is_binary(body) do
    with :ok <- validate_new_camera_name(name),
         {:ok, extension} <- static_video_extension(body),
         {:ok, source} <- persist_static_video(Store.get(), name, extension, body) do
      EventLogStore.append(:info, "Looped video source uploaded: #{name}", %{
        source: "streams",
        event: "static_video_uploaded",
        camera: name,
        bytes: byte_size(body)
      })

      {:ok, %{name: name, source: source, sourceType: "video_file", bytes: byte_size(body)}}
    end
  end

  def bulk(payload, opts \\ [])

  def bulk(%{"action" => action, "names" => names} = payload, opts)
      when is_binary(action) and is_list(names) and is_list(opts) do
    with {:ok, normalized_action} <- normalize_bulk_action(action),
         {:ok, normalized_names} <- normalize_bulk_names(names),
         {:ok, job} <- BulkJobStore.create(normalized_action, normalized_names) do
      run_action = bulk_run_action(normalized_action, payload)
      count = length(normalized_names)
      request_source = Keyword.get(opts, :request_source, %{})

      EventLogStore.append(:info, "Bulk stream action queued: #{normalized_action}", %{
        source: "streams",
        event: "bulk_action_queued",
        job: job.id,
        action: normalized_action,
        runAction: run_action,
        count: count
      })

      Logger.info(fn ->
        "bulk stream action queued job=#{job.id} action=#{normalized_action} run_action=#{run_action} count=#{count} source=#{bulk_request_source_log(request_source)}"
      end)

      case Task.Supervisor.start_child(SesameDvr.BulkTaskSupervisor, fn ->
             run_bulk_job(job.id, run_action, normalized_names, opts)
           end) do
        {:ok, _pid} ->
          {:ok, job}

        {:error, reason} ->
          BulkJobStore.fail(job.id, reason)
          {:error, {:bulk_job_start_failed, reason}}
      end
    end
  end

  def bulk(_payload, _opts), do: {:error, :invalid_bulk_payload}

  def bulk_job(id) when is_binary(id), do: BulkJobStore.get(id)

  defp bulk_request_source_log(source) when is_map(source) do
    source
    |> Enum.reject(fn {_key, value} -> is_nil(value) or value == "" end)
    |> Map.new()
    |> inspect(limit: :infinity, printable_limit: 512)
  end

  defp bulk_request_source_log(_source), do: "%{}"

  def add(raw_camera, opts \\ []) when is_map(raw_camera) and is_list(opts) do
    with {:ok, camera} <- build_camera(raw_camera),
         :ok <- validate_new_camera_name(camera.name),
         :ok <- validate_retention_days_limit(camera.retention_days),
         :ok <- validate_event_archive_retention(camera),
         :ok <- validate_retention_days_limit(camera.timelapse_retention_days),
         :ok <- validate_source_license(camera),
         {:ok, camera} <- Store.add_camera(camera),
         :ok <- ensure_added_runtime(camera, opts) do
      EventLogStore.append(:info, "Stream added: #{camera.name}", %{
        source: "streams",
        event: "stream_added",
        camera: camera.name,
        enabled: camera.enabled
      })

      clear_list_cache()
      {:ok, stream_status(camera)}
    end
  end

  def modify(name, raw_patch, opts \\ [])
      when is_binary(name) and is_map(raw_patch) and is_list(opts) do
    with {:ok, existing} <- fetch_camera_config(name),
         {:ok, merged} <- merge_camera(existing, raw_patch, name),
         {:ok, camera} <- build_camera(merged),
         identity_change = failover_identity_change(existing, camera),
         :ok <- validate_failover_identity_change(identity_change, raw_patch),
         :ok <- validate_updated_camera_name(existing.name, camera.name),
         :ok <- validate_retention_days_limit(camera.retention_days),
         :ok <- validate_event_archive_retention(camera),
         :ok <- validate_retention_days_limit(camera.timelapse_retention_days),
         :ok <- validate_source_license(camera),
         restart_ingest = ingest_restart_required?(existing, camera),
         {:ok, camera} <- Store.update_camera(camera),
         {:ok, purge_result} <-
           maybe_purge_old_failover_archive(Store.get(), existing, identity_change, raw_patch),
         :ok <- maybe_restart_ingest(camera, restart_ingest, opts) do
      EventLogStore.append(:info, "Stream modified: #{camera.name}", %{
        source: "streams",
        event: "stream_modified",
        camera: camera.name,
        enabled: camera.enabled,
        restartIngest: restart_ingest
      })

      clear_list_cache()

      {:ok,
       maybe_put_failover_identity_change(stream_status(camera), identity_change, purge_result)}
    end
  end

  def delete(name, opts \\ []) when is_binary(name) do
    purge_archive? = Keyword.get(opts, :purge_archive, false)

    with {:ok, camera} <- Store.fetch_camera(name),
         config <- Store.get(),
         :ok <- Manager.stop(name),
         {:ok, purge_result} <- maybe_purge_archive(config, camera.name, purge_archive?),
         {:ok, camera} <- Store.delete_camera(name) do
      RuntimeState.clear(name)
      :ok = FFprobeStore.clear(name)

      EventLogStore.append(:warning, "Stream deleted: #{camera.name}", %{
        source: "streams",
        event: "stream_deleted",
        camera: camera.name,
        purgeArchive: purge_archive?,
        purge: purge_result
      })

      clear_list_cache()

      {:ok,
       %{name: camera.name, deleted: true, archivePurged: purge_archive?, purge: purge_result}}
    else
      :error -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  defp maybe_purge_archive(_config, _camera_name, false) do
    {:ok, %{status: "skipped"}}
  end

  defp maybe_purge_archive(config, camera_name, true) do
    purge_results =
      config
      |> archive_purge_paths(camera_name)
      |> Enum.map(&queue_archive_path/1)

    failures = Enum.filter(purge_results, &(&1.status == "error"))
    tasks = Enum.flat_map(purge_results, &archive_purge_task/1)

    cond do
      failures != [] ->
        {:error,
         {:archive_purge_failed,
          %{
            status: "failed",
            queuedPaths: length(tasks),
            deletedPaths: 0,
            skippedPaths: Enum.count(purge_results, &(&1.status == "skipped")),
            failed: failures
          }}}

      true ->
        case DeleteQueue.enqueue_many(tasks) do
          :ok ->
            catalog_failures = purge_archive_catalogs(config, camera_name)
            CatalogReader.clear_cache()

            {:ok,
             %{
               status: purge_status(tasks),
               queuedPaths: length(tasks),
               deletedPaths: 0,
               skippedPaths: Enum.count(purge_results, &(&1.status == "skipped")),
               failed: [],
               catalogFailures: catalog_failures
             }}

          {:limited, report} ->
            {:error,
             {:archive_purge_failed,
              %{
                status: "limited",
                queuedPaths: Map.get(report, :accepted, 0),
                rejectedPaths:
                  Map.get(report, :rejectedFiles, 0) + Map.get(report, :rejectedDirs, 0),
                deletedPaths: 0,
                skippedPaths: Enum.count(purge_results, &(&1.status == "skipped")),
                failed: [
                  %{
                    status: "limited",
                    reason: "delete_queue_limit",
                    accepted: Map.get(report, :accepted, 0),
                    rejectedFiles: Map.get(report, :rejectedFiles, 0),
                    rejectedDirs: Map.get(report, :rejectedDirs, 0)
                  }
                ]
              }}}

          {:error, reason} ->
            {:error,
             {:archive_purge_failed,
              %{
                status: "failed",
                queuedPaths: 0,
                deletedPaths: 0,
                skippedPaths: Enum.count(purge_results, &(&1.status == "skipped")),
                failed: [%{status: "error", reason: inspect(reason)}]
              }}}
        end
    end
  end

  defp archive_purge_paths(config, camera_name) do
    volumes = Config.storage_volumes(config)

    segment_paths =
      [
        {Config.segments_root(config), Config.segment_camera_path(config, camera_name)},
        {ArchiveStorage.segments_root(config), ArchiveStorage.camera_path(config, camera_name)}
      ] ++
        Enum.map(volumes, fn volume ->
          {ArchiveStorage.segments_root(volume), ArchiveStorage.camera_path(volume, camera_name)}
        end)

    ingest_paths =
      [
        {Config.segments_root(config),
         Path.join([Config.segments_root(config), "_ingest", camera_name])},
        {ArchiveStorage.segments_root(config),
         Path.join([ArchiveStorage.segments_root(config), "_ingest", camera_name])}
      ] ++
        Enum.map(volumes, fn volume ->
          segments_root = ArchiveStorage.segments_root(volume)
          {segments_root, Path.join([segments_root, "_ingest", camera_name])}
        end)

    preview_paths = [
      {Config.previews_root(config), Config.preview_camera_path(config, camera_name)}
    ]

    timelapse_paths =
      Enum.map(volumes, fn volume ->
        {ArchiveStorage.timelapse_root(volume),
         ArchiveStorage.timelapse_camera_path(volume, camera_name)}
      end)

    (segment_paths ++ ingest_paths ++ preview_paths ++ timelapse_paths)
    |> Enum.map(fn {root, path} -> {Path.expand(root), Path.expand(path)} end)
    |> Enum.uniq_by(fn {_root, path} -> path end)
  end

  defp queue_archive_path({root, path}) do
    cond do
      not safe_child_path?(root, path) ->
        %{path: path, status: "error", reason: "unsafe_path"}

      not File.exists?(path) ->
        %{path: path, status: "skipped", reason: "missing"}

      true ->
        %{path: path, status: "queued"}
    end
  end

  defp archive_purge_task(%{status: "queued", path: path}) do
    [%{type: :dir, path: path, bytes: :unknown}]
  end

  defp archive_purge_task(_result), do: []

  defp purge_status([]), do: "skipped"
  defp purge_status(_tasks), do: "queued"

  defp safe_child_path?(root, path) when is_binary(root) and is_binary(path) do
    path != root and String.starts_with?(path, root <> "/")
  end

  defp purge_archive_catalogs(config, camera_name) do
    config
    |> Config.storage_volumes()
    |> Enum.map(fn volume ->
      with :ok <- VolumeIndex.delete_camera(volume, camera_name) do
        nil
      else
        {:error, reason} -> %{volumeId: volume.id, reason: inspect(reason)}
        :error -> %{volumeId: volume.id, reason: "archive_index_delete_failed"}
      end
    end)
    |> Enum.reject(&is_nil/1)
  end

  def start(name, opts \\ []) when is_binary(name) and is_list(opts) do
    with {:ok, camera} <- Store.fetch_camera(name),
         :ok <- temporarily_set_runtime(camera, :started),
         :ok <- start_stream_runtime(camera, opts) do
      EventLogStore.append(:info, "Stream runtime started: #{camera.name}", %{
        source: "streams",
        event: "stream_runtime_started",
        camera: camera.name
      })

      clear_list_cache()
      {:ok, stream_status(camera)}
    else
      :error ->
        RuntimeState.clear(name)
        {:error, :not_found}

      {:error, reason} ->
        RuntimeState.clear(name)
        {:error, reason}
    end
  end

  def stop(name, opts \\ []) when is_binary(name) and is_list(opts) do
    with {:ok, camera} <- Store.fetch_camera(name),
         :ok <- stop_stream_runtime(camera, opts) do
      RuntimeState.set(name, :stopped)

      EventLogStore.append(:info, "Stream runtime stopped: #{camera.name}", %{
        source: "streams",
        event: "stream_runtime_stopped",
        camera: camera.name
      })

      clear_list_cache()
      {:ok, stream_status(camera)}
    else
      :error -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  def restart(name, opts \\ []) when is_binary(name) and is_list(opts) do
    with {:ok, camera} <- Store.fetch_camera(name),
         :ok <- temporarily_set_runtime(camera, :started),
         :ok <- restart_stream_runtime(camera, opts) do
      EventLogStore.append(:info, "Stream runtime restarted: #{camera.name}", %{
        source: "streams",
        event: "stream_runtime_restarted",
        camera: camera.name
      })

      clear_list_cache()
      {:ok, stream_status(camera)}
    else
      :error ->
        RuntimeState.clear(name)
        {:error, :not_found}

      {:error, reason} ->
        RuntimeState.clear(name)
        {:error, reason}
    end
  end

  def rotate_push_token(name, opts \\ []) when is_binary(name) and is_list(opts) do
    with {:ok, camera} <- Store.fetch_camera(name),
         :ok <- validate_external_push_camera(camera),
         token = ManagementToken.generate(),
         token_hash = ManagementToken.hash_token(token),
         updated = %{camera | push: %{camera.push | token_hash: token_hash}},
         {:ok, updated} <- Store.update_camera(updated) do
      EventLogStore.append(:info, "Push publish token rotated: #{updated.name}", %{
        source: "streams",
        event: "push_publish_token_rotated",
        camera: updated.name,
        streamName: updated.push.stream_name,
        publisherKind: updated.push.publisher_kind
      })

      clear_list_cache()

      {:ok,
       %{
         stream: stream_status(updated),
         publish: %{
           transport: updated.push.transport,
           publisherKind: updated.push.publisher_kind,
           streamName: updated.push.stream_name,
           token: token,
           url:
             PushEndpoint.publish_url(updated.push.stream_name, token,
               base_url: opts[:base_url],
               transport: updated.push.transport
             )
         }
       }}
    end
  end

  def rotate_source_fallback_push_token(name, index, opts \\ [])
      when is_binary(name) and is_list(opts) do
    with {:ok, fallback_index} <- source_fallback_index(index),
         {:ok, camera} <- Store.fetch_camera(name),
         :ok <- LicenseGuard.require_feature(@source_fallback_feature),
         {:ok, fallback} <- source_fallback_at(camera.fallback_sources, fallback_index),
         :ok <- validate_external_push_fallback(fallback),
         token = ManagementToken.generate(),
         token_hash = ManagementToken.hash_token(token),
         updated_fallback = put_source_fallback_push_token(fallback, token_hash),
         fallback_sources =
           List.replace_at(camera.fallback_sources, fallback_index, updated_fallback),
         updated = %{camera | fallback_sources: fallback_sources},
         {:ok, updated} <- Store.update_camera(updated) do
      push = updated_fallback.push

      EventLogStore.append(:info, "Fallback push publish token rotated: #{updated.name}", %{
        source: "streams",
        event: "source_fallback_push_publish_token_rotated",
        camera: updated.name,
        fallbackIndex: fallback_index + 1,
        streamName: push.stream_name,
        publisherKind: push.publisher_kind
      })

      clear_list_cache()

      {:ok,
       %{
         stream: stream_status(updated),
         fallbackIndex: fallback_index + 1,
         publish: %{
           transport: push.transport,
           publisherKind: push.publisher_kind,
           streamName: push.stream_name,
           token: token,
           url:
             PushEndpoint.publish_url(push.stream_name, token,
               base_url: opts[:base_url],
               transport: push.transport
             )
         }
       }}
    end
  end

  def enable(name, opts \\ []) when is_binary(name) and is_list(opts),
    do: set_enabled(name, true, opts)

  def disable(name, opts \\ []) when is_binary(name) and is_list(opts),
    do: set_enabled(name, false, opts)

  def stream_status(%Camera{} = camera) do
    config = Store.get()
    runtime_statuses = RuntimeState.runtime_statuses([camera])

    stream_status(
      camera,
      config,
      %{camera.name => FFprobeStore.summary_current(camera)},
      runtime_statuses,
      onvif_statuses(config),
      nil,
      stream_warning_statuses([camera]),
      active_archive_writes_by_camera(config, runtime_statuses)
    )
  end

  defp stream_status(
         %Camera{} = camera,
         config,
         ffprobe_summaries,
         runtime_statuses,
         onvif_statuses,
         latest_entries,
         warning_statuses,
         active_writes
       ) do
    runtime = Map.get(runtime_statuses, camera.name) || RuntimeState.runtime_status(camera)
    ffprobe_summary = Map.get(ffprobe_summaries, camera.name)
    push = push_status(camera.push)
    onvif_status = Map.get(onvif_statuses, camera.name)

    %{
      name: camera.name,
      displayName: camera.display_name,
      source: camera.source,
      fallbackSource: camera.fallback_source,
      fallbackSources: fallback_sources_status(camera.fallback_sources),
      sourceType: camera.source_type,
      push: push,
      enabled: camera.enabled,
      running: runtime.running,
      sourceFailover: Map.get(runtime, :source_failover),
      stopping: Map.get(runtime, :stopping) == true,
      restarting: runtime.restarting,
      restartFailures: Map.get(runtime, :restart_failures, 0),
      runtimeDesired: runtime.runtime_desired,
      runtimeOverride: runtime.runtime_override,
      supervisorRunning: runtime.supervisor_running,
      osPid: runtime.os_pid,
      ffmpegStartedAtUnix: runtime.ffmpeg_started_at_unix,
      ffmpegUptimeSeconds: runtime.ffmpeg_uptime_seconds,
      lastProducerFailureReason: Map.get(runtime, :last_producer_failure_reason),
      lastProducerFailureAtUnix: Map.get(runtime, :last_producer_failure_at_unix),
      ingestStats: Map.get(runtime, :ingest_stats, %{}),
      archiveEnabled: archive_enabled?(camera),
      retentionDays: camera.retention_days,
      eventArchiveRetentionEnabled: camera.event_archive_retention_enabled,
      eventArchiveMaxBytes: camera.event_archive_max_bytes,
      eventArchiveMaxDuration: camera.event_archive_max_duration,
      eventArchiveMaxAge: camera.event_archive_max_age,
      disableAudio: camera.disable_audio,
      webrtcFastStart: camera.webrtc_fast_start,
      audioCodec: camera.audio_codec,
      directArchiveVideoTimelineRepairMode: camera.direct_archive_video_timeline_repair_mode,
      ingestProducer: camera.ingest_producer,
      effectiveIngestProducer: effective_ingest_producer(config, camera),
      failover: failover_status(camera),
      onvifStatus: onvif_status,
      onvifEventSource: onvif_event_source(camera, onvif_status, push),
      authMode: camera.auth_mode,
      authToken: camera.auth_token,
      warningStatus: warning_status(camera.name, warning_statuses),
      archiveStatus:
        archive_status(camera, runtime, config, ffprobe_summary, latest_entries, active_writes),
      timelapseEnabled: camera.timelapse_enabled,
      timelapseFramesPerHour: camera.timelapse_frames_per_hour,
      timelapseRetentionDays: camera.timelapse_retention_days,
      timelapsePlaybackFps: camera.timelapse_playback_fps,
      ffprobeSummary: ffprobe_summary
    }
  end

  defp stream_warning_statuses(cameras) when is_list(cameras) do
    names = Enum.map(cameras, & &1.name)

    FFmpegLogStore.recent_warnings(names, @stream_warning_window_seconds)
  end

  defp warning_status(camera_name, warning_statuses) when is_map(warning_statuses) do
    case Map.get(warning_statuses, camera_name) do
      nil -> inactive_warning_status()
      status -> Map.put_new(status, :windowSeconds, @stream_warning_window_seconds)
    end
  end

  defp warning_status(_camera_name, _warning_statuses), do: inactive_warning_status()

  defp inactive_warning_status do
    %{active: false, count: 0, windowSeconds: @stream_warning_window_seconds, sources: []}
  end

  defp effective_ingest_producer(_config, %Camera{source_type: "push"}), do: "push"

  defp effective_ingest_producer(_config, %Camera{source_type: "hls_passthrough"}),
    do: "hls_passthrough"

  defp effective_ingest_producer(_config, %Camera{source_type: "udp_multicast_passthrough"}),
    do: "udp_multicast_passthrough"

  defp effective_ingest_producer(config, camera), do: Producer.name(config, camera)

  defp failover_status(%Camera{name: name, failover: %Config.Camera.Failover{} = failover}) do
    %{
      mode: failover.mode,
      peerUrl: failover.peer_url,
      peerUrlMasked: SesameDvr.Failover.PeerUrl.mask(failover.peer_url),
      triggerState: SesameDvr.Failover.BackupTrigger.status(name),
      cleanupState: SesameDvr.Failover.BackupCleanupWorker.status(name),
      repairState: SesameDvr.Failover.RepairWorker.status(name),
      repair: %{
        enabled: failover.repair_enabled,
        pollIntervalSec: failover.repair_poll_interval_sec,
        lookbackHours: failover.repair_lookback_hours,
        maxBandwidthBytesPerSec: failover.repair_max_bandwidth_bytes_per_sec,
        maxConcurrentDownloads: failover.max_repair_concurrency,
        deleteOnBackup: failover.repair_delete_on_backup,
        deleteGraceSec: failover.repair_delete_grace_sec
      },
      pollIntervalSec: failover.poll_interval_sec,
      failureThreshold: failover.failure_threshold,
      recoveryThreshold: failover.recovery_threshold,
      recoveryMinStableSec: failover.stable_recovery_duration_sec,
      masterFreshSegmentMaxAgeSec: failover.master_fresh_segment_max_age_sec,
      failoverStartCooldownSec: failover.failover_start_cooldown_sec,
      failoverStopDelaySec: failover.failover_stop_delay_sec,
      backupRetentionMaxBytes: failover.backup_retention_max_bytes,
      hotBuffer: %{
        enabled: failover.hot_buffer_enabled,
        durationSec: failover.hot_buffer_duration_sec,
        maxBytes: failover.hot_buffer_max_bytes
      }
    }
  end

  defp failover_status(_camera), do: %{mode: "none"}

  defp archive_enabled?(%Camera{archive_enabled: false}), do: false
  defp archive_enabled?(_camera), do: true

  defp push_status(nil), do: nil

  defp push_status(push) do
    %{
      transport: push.transport,
      publisherKind: push.publisher_kind,
      streamName: push.stream_name,
      agentId: push.agent_id,
      agentCameraId: push.agent_camera_id,
      requested: push.requested,
      onvifEventsRequested: push.onvif_events_requested,
      agent: push_agent_status(push),
      agentCamera: push_agent_camera_status(push),
      session: PushSessionRegistry.stream_session(push.stream_name),
      lastAuthFailure: PushSessionRegistry.latest_auth_failure(push.stream_name)
    }
  end

  defp fallback_sources_status(fallbacks) when is_list(fallbacks) do
    Enum.map(fallbacks, &fallback_source_status/1)
  end

  defp fallback_sources_status(_fallbacks), do: []

  defp fallback_source_status(%SourceFallback{} = fallback) do
    %{
      id: fallback.id,
      label: fallback.label,
      source: fallback.source,
      sourceType: fallback.source_type,
      switchAfterInputAbsentSec: fallback.switch_after_input_absent_sec,
      switchAfterVideoAbsentSec: fallback.switch_after_video_absent_sec,
      push: push_status(fallback.push)
    }
  end

  defp fallback_source_status(%{} = fallback) do
    %{
      id: Map.get(fallback, :id) || Map.get(fallback, "id"),
      label: Map.get(fallback, :label) || Map.get(fallback, "label"),
      source: Map.get(fallback, :source) || Map.get(fallback, "source"),
      sourceType: Map.get(fallback, :source_type) || Map.get(fallback, "sourceType") || "direct",
      switchAfterInputAbsentSec:
        Map.get(fallback, :switch_after_input_absent_sec) ||
          Map.get(fallback, "switchAfterInputAbsentSec") || 10,
      switchAfterVideoAbsentSec:
        Map.get(fallback, :switch_after_video_absent_sec) ||
          Map.get(fallback, "switchAfterVideoAbsentSec") || 20,
      push: push_status(Map.get(fallback, :push) || Map.get(fallback, "push"))
    }
  end

  defp push_agent_status(%{publisher_kind: "agent", agent_id: agent_id})
       when is_binary(agent_id) do
    case EdgeAgents.fetch(agent_id) do
      {:ok, agent} ->
        agent
        |> Map.take([:id, :name, :enabled, :lastSeenAt, :version, :status, :enrolled])
        |> drop_nil_values()

      {:error, _reason} ->
        %{id: agent_id, status: "not_found"}
    end
  end

  defp push_agent_status(_push), do: nil

  defp push_agent_camera_status(%{
         publisher_kind: "agent",
         agent_id: agent_id,
         agent_camera_id: agent_camera_id
       })
       when is_binary(agent_id) and is_binary(agent_camera_id) do
    Store.agent_cameras(agent_id)
    |> Enum.find(&(&1.agent_camera_id == agent_camera_id))
    |> case do
      nil ->
        %{agentId: agent_id, agentCameraId: agent_camera_id, status: "not_found"}

      camera ->
        live_onvif_status = EdgeAgents.camera_onvif_status(agent_id, agent_camera_id)
        live_media_status = EdgeAgents.camera_media_status(agent_id, agent_camera_id)

        %{
          agentId: camera.agent_id,
          agentCameraId: camera.agent_camera_id,
          name: camera.name,
          sourceKind: camera.source_kind,
          rtspUrlRedacted: camera.rtsp_url_redacted,
          onvifStatus: live_onvif_status || camera.onvif_status,
          mediaStatus: live_media_status || camera.media_status,
          lastSeenAt: camera.last_seen_at
        }
        |> drop_nil_values()
    end
  end

  defp push_agent_camera_status(_push), do: nil

  defp drop_nil_values(map) when is_map(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end

  defp onvif_event_source(
         %Camera{source_type: "push", push: %{publisher_kind: "agent"}},
         _local_onvif_status,
         push
       )
       when is_map(push) do
    agent = Map.get(push, :agent) || %{}
    camera = Map.get(push, :agentCamera) || %{}
    agent_status = Map.get(agent, :status)
    camera_status = Map.get(camera, :onvifStatus) |> agent_onvif_event_state()

    cond do
      Map.get(push, :onvifEventsRequested) != true ->
        %{
          source: "agent",
          status: "disabled",
          agentId: Map.get(push, :agentId),
          agentCameraId: Map.get(push, :agentCameraId)
        }

      agent_status in ["offline", "disabled", "not_found"] ->
        %{source: "agent", status: "offline", agentId: Map.get(push, :agentId)}

      camera_status in ["online", "on", "running"] ->
        %{
          source: "agent",
          status: "on",
          agentId: Map.get(push, :agentId),
          agentCameraId: Map.get(push, :agentCameraId)
        }

      camera_status in ["off", "disabled", "not_configured"] ->
        %{
          source: "agent",
          status: "disabled",
          agentId: Map.get(push, :agentId),
          agentCameraId: Map.get(push, :agentCameraId)
        }

      true ->
        %{
          source: "agent",
          status: "offline",
          agentId: Map.get(push, :agentId),
          agentCameraId: Map.get(push, :agentCameraId)
        }
    end
    |> drop_nil_values()
  end

  defp onvif_event_source(%Camera{}, "on", _push), do: %{source: "local", status: "on"}

  defp onvif_event_source(%Camera{}, "off", _push),
    do: %{source: "local", status: "disabled"}

  defp onvif_event_source(%Camera{}, "err", _push),
    do: %{source: "local", status: "offline"}

  defp onvif_event_source(%Camera{}, _status, _push),
    do: %{source: "none", status: "disabled"}

  defp agent_onvif_event_state(%{} = status) do
    state = Map.get(status, "state") || Map.get(status, :state)
    running = Map.get(status, "running") || Map.get(status, :running)
    last_error = Map.get(status, "lastError") || Map.get(status, :lastError)

    cond do
      running == true and (is_nil(last_error) or last_error == "") -> "running"
      state in ["running", "queued"] -> "running"
      state in ["stopped", "disabled", "off"] -> "disabled"
      true -> "offline"
    end
  end

  defp agent_onvif_event_state(status), do: status

  defp onvif_statuses(config) do
    devices = Map.get(config, :onvif_devices, [])
    collectors_by_device_id = event_collectors_by_device_id_best_effort()

    Enum.reduce(devices, %{}, fn device, acc ->
      status = onvif_status(device, Map.get(collectors_by_device_id, device.id))

      Enum.reduce(device.source_streams || [], acc, fn stream_name, stream_acc ->
        Map.update(stream_acc, stream_name, status, &merge_onvif_status(&1, status))
      end)
    end)
  end

  defp event_collectors_by_device_id_best_effort do
    task = Task.async(&event_collectors_by_device_id/0)

    case Task.yield(task, @list_onvif_status_timeout_ms) || Task.shutdown(task, :brutal_kill) do
      {:ok, collectors_by_device_id} when is_map(collectors_by_device_id) ->
        collectors_by_device_id

      _other ->
        %{}
    end
  end

  defp event_collectors_by_device_id do
    case Onvif.list_event_collectors() do
      {:ok, %{collectors: collectors}} when is_list(collectors) ->
        Map.new(collectors, &{Map.get(&1, :deviceId) || Map.get(&1, "deviceId"), &1})

      {:ok, %{"collectors" => collectors}} when is_list(collectors) ->
        Map.new(collectors, &{Map.get(&1, :deviceId) || Map.get(&1, "deviceId"), &1})

      %{collectors: collectors} when is_list(collectors) ->
        Map.new(collectors, &{Map.get(&1, :deviceId) || Map.get(&1, "deviceId"), &1})

      %{"collectors" => collectors} when is_list(collectors) ->
        Map.new(collectors, &{Map.get(&1, :deviceId) || Map.get(&1, "deviceId"), &1})

      _other ->
        %{}
    end
  end

  defp onvif_status(device, _collector) when device.events_enabled != true, do: "off"

  defp onvif_status(_device, collector) when is_map(collector) do
    subscription = Map.get(collector, :subscription) || Map.get(collector, "subscription") || %{}
    running = Map.get(subscription, :running) || Map.get(subscription, "running")
    state = Map.get(subscription, :state) || Map.get(subscription, "state")

    cond do
      running == true -> "on"
      is_binary(state) and state == "running" -> "on"
      true -> "err"
    end
  end

  defp onvif_status(_device, _collector), do: "err"

  defp merge_onvif_status("on", _other), do: "on"
  defp merge_onvif_status(_existing, "on"), do: "on"
  defp merge_onvif_status("err", _other), do: "err"
  defp merge_onvif_status(_existing, "err"), do: "err"
  defp merge_onvif_status(existing, _other), do: existing

  defp archive_status(
         %Camera{} = camera,
         runtime,
         config,
         ffprobe_summary,
         latest_entries,
         active_writes
       ) do
    latest_entry =
      if is_map(latest_entries) do
        Map.get(latest_entries, camera.name)
      else
        latest_archive_entry(config, camera.name)
      end

    latest_unix = latest_entry_unix(latest_entry)
    current_write = current_archive_write(config, camera, runtime, active_writes)

    if not archive_enabled?(camera) do
      %{
        enabled: false,
        liveBuffer: true,
        writing: false,
        latestUnix: latest_unix,
        lagSeconds: nil,
        staleAfterSeconds: nil,
        reason: nil,
        message: nil,
        lastProducerFailureReason: Map.get(runtime, :last_producer_failure_reason),
        lastProducerFailureAtUnix: Map.get(runtime, :last_producer_failure_at_unix),
        currentWriteVolumeId: current_write && current_write.volumeId,
        currentWritePath: current_write && Map.get(current_write, :path),
        latestVolumeId: latest_entry && Map.get(latest_entry, :volume_id),
        latestRelative: latest_entry && Map.get(latest_entry, :relative)
      }
    else
      archive_status_for_enabled_archive(
        runtime,
        config,
        ffprobe_summary,
        latest_entry,
        latest_unix,
        current_write
      )
    end
  end

  defp archive_status_for_enabled_archive(
         runtime,
         config,
         ffprobe_summary,
         latest_entry,
         latest_unix,
         current_write
       ) do
    now_unix = System.system_time(:second)
    lag_seconds = if latest_unix, do: max(now_unix - latest_unix, 0)
    stale_after_seconds = archive_stale_after_seconds(config, ffprobe_summary, latest_unix)

    writing =
      runtime.running == true and
        (indexed_archive_fresh?(lag_seconds, stale_after_seconds) or
           recent_live_ingest_activity?(runtime, now_unix))

    problem =
      archive_problem(
        writing,
        runtime,
        latest_unix,
        lag_seconds,
        stale_after_seconds,
        ffprobe_summary
      )

    %{
      enabled: true,
      liveBuffer: false,
      writing: writing,
      latestUnix: latest_unix,
      lagSeconds: lag_seconds,
      staleAfterSeconds: stale_after_seconds,
      reason: problem_code(problem),
      message: problem_message(problem),
      lastProducerFailureReason: Map.get(runtime, :last_producer_failure_reason),
      lastProducerFailureAtUnix: Map.get(runtime, :last_producer_failure_at_unix),
      currentWriteVolumeId: current_write && current_write.volumeId,
      currentWritePath: current_write && Map.get(current_write, :path),
      latestVolumeId: latest_entry && Map.get(latest_entry, :volume_id),
      latestRelative: latest_entry && Map.get(latest_entry, :relative)
    }
  end

  defp indexed_archive_fresh?(lag_seconds, stale_after_seconds)
       when is_integer(lag_seconds) and is_integer(stale_after_seconds) do
    lag_seconds <= stale_after_seconds
  end

  defp indexed_archive_fresh?(_lag_seconds, _stale_after_seconds), do: false

  defp recent_live_ingest_activity?(runtime, now_unix) when is_map(runtime) do
    stats = Map.get(runtime, :ingest_stats) || Map.get(runtime, "ingest_stats") || %{}
    last_packet_unix_ms = stat_int(stats, :lastPacketUnixMs)

    is_integer(last_packet_unix_ms) and last_packet_unix_ms > 0 and
      now_unix * 1_000 - last_packet_unix_ms <= @live_ingest_activity_window_ms and
      ingest_processed_packets?(stats)
  end

  defp recent_live_ingest_activity?(_runtime, _now_unix), do: false

  defp ingest_processed_packets?(stats) do
    Enum.any?([:packetsTotal, :bytesIn, :writePacketNs], &(stat_int(stats, &1) > 0))
  end

  defp stat_int(stats, key) when is_map(stats) and is_atom(key) do
    case Map.get(stats, key) || Map.get(stats, Atom.to_string(key)) do
      value when is_integer(value) -> value
      value when is_float(value) -> trunc(value)
      _other -> 0
    end
  end

  defp stat_int(_stats, _key), do: 0

  defp current_archive_write(_config, camera, _runtime, active_writes)
       when is_map(active_writes) do
    Map.get(active_writes, camera.name)
  end

  defp current_archive_write(config, camera, runtime, _active_writes) do
    [Map.put(runtime, :cameraName, camera.name)]
    |> ActiveWrites.normalize(Config.storage_volumes(config))
    |> List.first()
  end

  defp active_archive_writes_by_camera(%Config{} = config, runtime_statuses)
       when is_map(runtime_statuses) do
    runtime_statuses
    |> Enum.map(fn {camera_name, status} ->
      (status || %{})
      |> Map.put(:cameraName, camera_name)
    end)
    |> ActiveWrites.normalize(Config.storage_volumes(config))
    |> Map.new(fn write -> {Map.get(write, :cameraName), write} end)
  rescue
    _error -> %{}
  catch
    :exit, _reason -> %{}
  end

  defp active_archive_writes_by_camera(_config, _runtime_statuses), do: %{}

  defp archive_problem(
         true,
         _runtime,
         _latest_unix,
         _lag,
         _stale,
         _summary
       ) do
    nil
  end

  defp archive_problem(_writing, %{running: true}, nil, _lag, _stale, summary) do
    source_archive_problem(summary) ||
      %{code: "no_valid_archive_segments", message: "no valid archive segments have been indexed"}
  end

  defp archive_problem(
         _writing,
         %{running: true},
         _latest_unix,
         lag_seconds,
         stale_after_seconds,
         ffprobe_summary
       )
       when is_integer(lag_seconds) and is_integer(stale_after_seconds) and
              lag_seconds > stale_after_seconds do
    source_archive_problem(ffprobe_summary) ||
      %{
        code: "archive_stale",
        message: "archive is stale; no valid media segments have been indexed recently"
      }
  end

  defp archive_problem(
         _writing,
         _runtime,
         _latest_unix,
         _lag,
         _stale,
         _summary
       ) do
    %{code: "ingest_not_running", message: "ingest producer is not running"}
  end

  defp source_archive_problem(%{status: "error"} = summary) do
    message = source_error_message(summary)

    %{
      code: "source_no_media_packets",
      message: "source has no media packets or codec parameters#{message_suffix(message)}"
    }
  end

  defp source_archive_problem(_summary), do: nil

  defp source_error_message(%{error: error}) when is_binary(error) and error != "", do: error
  defp source_error_message(_summary), do: nil

  defp message_suffix(nil), do: ""
  defp message_suffix(""), do: ""
  defp message_suffix(message), do: ": #{message}"

  defp problem_code(%{code: code}), do: code
  defp problem_code(_problem), do: nil

  defp problem_message(%{message: message}), do: message
  defp problem_message(_problem), do: nil

  defp latest_archive_entries(%Config{} = config, cameras, opts \\ []) do
    catalog_entries =
      if Keyword.get(opts, :catalog, true) do
        catalog_latest_archive_entries(config, cameras)
      else
        %{}
      end

    catalog_entries
    |> merge_latest_archive_entries(metrics_latest_archive_entries(cameras))
    |> maybe_merge_hot_latest_archive_entries(cameras, opts)
  end

  defp catalog_latest_archive_entries(%Config{storage: %Config.Storage{}} = config, cameras) do
    camera_names =
      cameras
      |> Enum.map(& &1.name)
      |> MapSet.new()

    snapshot = VolumeManager.snapshot(include_catalog_counts: false)
    online_ids = online_volume_ids(snapshot)

    config
    |> Config.storage_volumes()
    |> Enum.filter(&storage_volume_available?(&1, online_ids))
    |> Enum.flat_map(fn volume ->
      case VolumeIndex.load(volume) do
        {:ok, %{cameras: volume_cameras}} when is_map(volume_cameras) ->
          volume_cameras
          |> Enum.filter(fn {name, _summary} -> MapSet.member?(camera_names, name) end)
          |> Enum.flat_map(fn {name, summary} ->
            case volume_latest_summary_entry(volume, summary) do
              nil -> []
              entry -> [{name, entry}]
            end
          end)

        _other ->
          []
      end
    end)
    |> Enum.reduce(%{}, fn {name, entry}, acc ->
      Map.update(acc, name, entry, &newer_latest_entry(&1, entry))
    end)
  rescue
    _error -> %{}
  catch
    :exit, _reason -> %{}
  end

  defp catalog_latest_archive_entries(_config, _cameras), do: %{}

  defp storage_volume_available?(volume, online_ids) do
    volume.enabled != false and (is_nil(online_ids) or MapSet.member?(online_ids, volume.id))
  end

  defp online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
    volumes
    |> Enum.filter(&Map.get(&1, :online))
    |> MapSet.new(& &1.id)
  end

  defp online_volume_ids(_snapshot), do: nil

  defp volume_latest_summary_entry(volume, summary) when is_map(summary) do
    case Map.get(summary, :latest_segment_unix_ms) do
      unix_ms when is_integer(unix_ms) and unix_ms >= 0 ->
        %{unix_ms: unix_ms, unix: div(unix_ms, 1_000), volume_id: volume.id}

      _other ->
        nil
    end
  end

  defp volume_latest_summary_entry(_volume, _summary), do: nil

  defp metrics_latest_archive_entries(cameras) do
    cameras
    |> Enum.flat_map(fn %Camera{name: name} ->
      case metrics_latest_archive_entry(name) do
        nil -> []
        entry -> [{name, entry}]
      end
    end)
    |> Map.new()
  end

  defp metrics_latest_archive_entry(camera_name) do
    unix_ms =
      DiskFlowMetrics.archive_stream_last_segment_unix_ms(camera_name) ||
        DiskFlowMetrics.archive_commit_unix_ms(camera_name)

    case unix_ms do
      value when is_integer(value) and value >= 0 ->
        %{unix_ms: value, unix: div(value, 1_000)}

      _other ->
        nil
    end
  end

  defp maybe_merge_hot_latest_archive_entries(entries, cameras, opts) do
    if Keyword.get(opts, :hot, true) do
      merge_latest_archive_entries(entries, hot_latest_archive_entries(cameras))
    else
      entries
    end
  end

  defp merge_latest_archive_entries(left, right) when is_map(left) and is_map(right) do
    Map.merge(left, right, fn _name, left_entry, right_entry ->
      newer_latest_entry(left_entry, right_entry)
    end)
  end

  defp hot_latest_archive_entries(cameras) do
    cameras
    |> Task.async_stream(
      fn %Camera{name: name} ->
        {name, hot_latest_archive_entry(name, @list_latest_entry_timeout_ms)}
      end,
      max_concurrency: @list_latest_entry_concurrency,
      timeout: @list_latest_entry_timeout_ms + 100,
      on_timeout: :kill_task,
      ordered: false
    )
    |> Enum.reduce(%{}, fn
      {:ok, {name, entry}}, acc -> Map.put(acc, name, entry)
      {:exit, _reason}, acc -> acc
    end)
  end

  defp latest_archive_entry(%Config{storage: %Config.Storage{}} = config, camera_name) do
    catalog_entry =
      Map.get(catalog_latest_archive_entries(config, [%Camera{name: camera_name}]), camera_name)

    metrics_entry = metrics_latest_archive_entry(camera_name)
    hot_entry = hot_latest_archive_entry(camera_name)

    catalog_entry
    |> newer_latest_entry(metrics_entry)
    |> newer_latest_entry(hot_entry)
  end

  defp latest_archive_entry(_config, camera_name) do
    camera_name
    |> SegmentIndex.latest_entry()
    |> normalize_latest_entry()
  catch
    :exit, _reason -> nil
  end

  defp hot_latest_archive_entry(camera_name, timeout_ms \\ 500) do
    camera_name
    |> SegmentIndex.hot_latest_entry(timeout_ms)
    |> normalize_latest_entry()
  catch
    :exit, _reason -> nil
  end

  defp newer_latest_entry(left, right) do
    left = normalize_latest_entry(left)
    right = normalize_latest_entry(right)

    cond do
      is_nil(left) -> right
      is_nil(right) -> left
      latest_entry_sort_key(right) > latest_entry_sort_key(left) -> right
      true -> left
    end
  end

  defp normalize_latest_entry(%{} = entry), do: entry
  defp normalize_latest_entry(_entry), do: nil

  defp latest_entry_sort_key(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp latest_entry_sort_key(%{unix: unix}) when is_integer(unix), do: unix * 1_000
  defp latest_entry_sort_key(_entry), do: -1

  defp latest_entry_unix(%{unix: unix}) when is_integer(unix), do: unix
  defp latest_entry_unix(_entry), do: nil

  defp archive_stale_after_seconds(config, ffprobe_summary, latest_unix) do
    configured =
      case config.archive_stale_restart_after_seconds do
        value when is_integer(value) and value > 0 -> value
        _other -> @min_archive_stale_seconds
      end

    base =
      Enum.max([
        configured,
        @min_archive_stale_seconds,
        segment_stale_after_seconds(config.segment_duration)
      ])

    if is_integer(latest_unix) and hevc?(ffprobe_summary) do
      max(base, @hevc_archive_stale_seconds)
    else
      base
    end
  end

  defp hevc?(%{videoCodec: codec}) when is_binary(codec) do
    codec
    |> String.trim()
    |> String.downcase()
    |> case do
      "hevc" -> true
      "h265" -> true
      _other -> false
    end
  end

  defp hevc?(_summary), do: false

  defp segment_stale_after_seconds(segment_duration) when is_number(segment_duration) do
    max(60, ceil(segment_duration * 4))
  end

  defp segment_stale_after_seconds(_segment_duration), do: 60

  defp set_enabled(name, enabled, opts) do
    with {:ok, camera} <- Store.set_camera_enabled(name, enabled),
         :ok <- clear_runtime_override(name),
         :ok <- apply_enabled_runtime(camera, enabled, opts) do
      EventLogStore.append(
        :info,
        "Stream #{if(enabled, do: "enabled", else: "disabled")}: #{camera.name}",
        %{
          source: "streams",
          event: if(enabled, do: "stream_enabled", else: "stream_disabled"),
          camera: camera.name,
          enabled: enabled
        }
      )

      clear_list_cache()
      {:ok, stream_status(camera)}
    end
  end

  defp temporarily_set_runtime(%Camera{name: name}, override) do
    RuntimeState.set(name, override)
    :ok
  end

  defp start_stream_runtime(camera, opts)

  defp start_stream_runtime(
         %Camera{source_type: "push", push: %{publisher_kind: "agent"}} = camera,
         opts
       ) do
    start_agent_push_runtime(camera, "start_media", opts)
  end

  defp start_stream_runtime(%Camera{} = camera, _opts), do: Manager.start_runtime(camera)

  defp stop_stream_runtime(camera, opts)

  defp stop_stream_runtime(
         %Camera{source_type: "push", push: %{publisher_kind: "agent"}} = camera,
         opts
       ) do
    with :ok <- dispatch_agent_media_command(camera, "stop_media", opts) do
      Manager.stop_runtime(camera.name)
    end
  end

  defp stop_stream_runtime(%Camera{} = camera, opts) do
    if Keyword.get(opts, :async_runtime_stop, false) do
      Manager.request_stop_runtime(camera.name)
    else
      Manager.stop_runtime(camera.name)
    end
  end

  defp restart_stream_runtime(camera, opts)

  defp restart_stream_runtime(
         %Camera{source_type: "push", push: %{publisher_kind: "agent"}} = camera,
         opts
       ) do
    with :ok <- Manager.stop_runtime(camera.name),
         :ok <- start_agent_push_runtime(camera, "restart_media", opts) do
      :ok
    end
  end

  defp restart_stream_runtime(%Camera{} = camera, _opts) do
    with :ok <- Manager.stop_runtime(camera.name) do
      Manager.start_runtime(camera)
    end
  end

  defp start_agent_push_runtime(camera, command, opts) do
    with :ok <- Manager.start_runtime(camera) do
      case dispatch_agent_media_command(camera, command, opts) do
        :ok ->
          :ok

        {:error, _reason} = error ->
          _ = Manager.stop_runtime(camera.name)
          error
      end
    end
  end

  defp dispatch_agent_media_command(%Camera{push: push} = camera, command, opts) do
    payload = %{
      "cameraName" => camera.name,
      "streamName" => push.stream_name,
      "agentCameraId" => push.agent_camera_id
    }

    case EdgeAgents.command(push.agent_id, command, payload, base_url: opts[:base_url]) do
      {:ok, %{status: "offline"}} -> {:error, :edge_agent_offline}
      {:ok, _result} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp clear_runtime_override(name) do
    RuntimeState.clear(name)
    :ok
  end

  defp ingest_restart_required?(%Camera{} = existing, %Camera{} = updated) do
    Enum.any?(@ingest_affecting_camera_fields, fn field ->
      Map.get(existing, field) != Map.get(updated, field)
    end)
  end

  defp ensure_added_runtime(%Camera{enabled: true} = camera, opts),
    do: start_stream_runtime(camera, opts)

  defp ensure_added_runtime(%Camera{} = camera, _opts), do: Manager.ensure_started(camera)

  defp apply_enabled_runtime(%Camera{} = camera, true, opts),
    do: restart_stream_runtime(camera, opts)

  defp apply_enabled_runtime(%Camera{} = camera, false, opts),
    do: stop_stream_runtime(camera, opts)

  defp validate_external_push_camera(%Camera{
         source_type: "push",
         push: %{publisher_kind: "external"}
       }),
       do: LicenseGuard.require_any_feature(EdgeAgents.license_features())

  defp validate_external_push_camera(%Camera{source_type: "push"}),
    do: {:error, :push_token_rotation_not_supported}

  defp validate_external_push_camera(%Camera{}), do: {:error, :not_push_stream}

  defp source_fallback_index(index) when is_integer(index) and index > 0,
    do: {:ok, index - 1}

  defp source_fallback_index(index) when is_binary(index) do
    case Integer.parse(index) do
      {parsed, ""} when parsed > 0 -> {:ok, parsed - 1}
      _other -> {:error, :invalid_source_fallback_index}
    end
  end

  defp source_fallback_index(_index), do: {:error, :invalid_source_fallback_index}

  defp source_fallback_at(fallbacks, index) when is_list(fallbacks) and is_integer(index) do
    case Enum.at(fallbacks, index) do
      %SourceFallback{} = fallback -> {:ok, fallback}
      _other -> {:error, :source_fallback_not_found}
    end
  end

  defp source_fallback_at(_fallbacks, _index), do: {:error, :source_fallback_not_found}

  defp validate_external_push_fallback(%SourceFallback{
         source_type: "push",
         push: %{publisher_kind: "external", stream_name: stream_name}
       })
       when is_binary(stream_name) and stream_name != "" do
    LicenseGuard.require_any_feature(EdgeAgents.license_features())
  end

  defp validate_external_push_fallback(%SourceFallback{source_type: "push"}),
    do: {:error, :push_token_rotation_not_supported}

  defp validate_external_push_fallback(%SourceFallback{}), do: {:error, :not_push_stream}

  defp put_source_fallback_push_token(%SourceFallback{push: push} = fallback, token_hash) do
    push = %{push | token_hash: token_hash}
    %{fallback | push: push, source: "push://#{push.stream_name}"}
  end

  defp validate_source_license(%Camera{} = camera) do
    with :ok <- validate_failover_license(camera),
         :ok <- validate_source_fallback_license(camera) do
      validate_source_feature_license(camera)
    end
  end

  defp validate_failover_license(%Camera{failover: %Camera.Failover{mode: mode}})
       when mode in ["master", "backup"] do
    FailoverFeature.require_enabled()
  end

  defp validate_failover_license(%Camera{}), do: :ok

  defp validate_source_fallback_license(%Camera{fallback_sources: [_ | _]}) do
    LicenseGuard.require_feature(@source_fallback_feature)
  end

  defp validate_source_fallback_license(%Camera{fallback_source: source})
       when is_binary(source) do
    LicenseGuard.require_feature(@source_fallback_feature)
  end

  defp validate_source_fallback_license(%Camera{}), do: :ok

  defp validate_source_feature_license(%Camera{source_type: "push"}) do
    LicenseGuard.require_any_feature(EdgeAgents.license_features())
  end

  defp validate_source_feature_license(%Camera{}), do: :ok

  defp maybe_restart_ingest(%Camera{enabled: true} = camera, true, opts),
    do: restart_stream_runtime(camera, opts)

  defp maybe_restart_ingest(%Camera{} = camera, true, opts), do: stop_stream_runtime(camera, opts)
  defp maybe_restart_ingest(%Camera{}, false, _opts), do: :ok

  defp failover_identity_change(%Camera{} = existing, %Camera{} = updated) do
    previous = failover_identity(existing)
    next = failover_identity(updated)

    cond do
      is_nil(previous) ->
        nil

      previous == next ->
        nil

      true ->
        %{
          streamName: existing.name,
          previous: previous,
          next: next,
          warning:
            "Changing failover peer identity can make old backup intervals impossible to repair automatically."
        }
    end
  end

  defp failover_identity(%Camera{
         failover: %Config.Camera.Failover{mode: mode, peer_url: peer_url}
       })
       when mode in ["master", "backup"] do
    peer =
      case PeerUrl.parse(peer_url) do
        {:ok, %PeerUrl{} = parsed} ->
          %{
            baseUrl: parsed.base_url,
            streamName: parsed.stream_name
          }

        _other ->
          %{
            peerUrlMasked: PeerUrl.mask(peer_url)
          }
      end

    %{
      mode: mode,
      peer: peer
    }
  end

  defp failover_identity(_camera), do: nil

  defp validate_failover_identity_change(nil, _raw_patch), do: :ok

  defp validate_failover_identity_change(change, raw_patch) do
    if payload_flag?(raw_patch, ["confirmFailoverIdentityChange", :confirmFailoverIdentityChange]) do
      :ok
    else
      {:error, {:failover_identity_change_requires_confirmation, change}}
    end
  end

  defp maybe_purge_old_failover_archive(_config, _existing, nil, _raw_patch),
    do: {:ok, nil}

  defp maybe_purge_old_failover_archive(config, %Camera{} = existing, _change, raw_patch) do
    if payload_flag?(raw_patch, [
         "purgeOldFailoverArchive",
         :purgeOldFailoverArchive,
         "purgeOldMasterArchive",
         :purgeOldMasterArchive
       ]) do
      maybe_purge_archive(config, existing.name, true)
    else
      {:ok, %{status: "skipped"}}
    end
  end

  defp maybe_put_failover_identity_change(status, nil, _purge_result), do: status

  defp maybe_put_failover_identity_change(status, change, purge_result) do
    Map.put(status, :failoverIdentityChange, %{
      confirmed: true,
      previous: change.previous,
      next: change.next,
      archivePurge: purge_result || %{status: "skipped"}
    })
  end

  defp bulk_one(action, name, opts) do
    try do
      action
      |> run_bulk_action(name, opts)
      |> case do
        {:ok, result} -> %{name: name, status: "ok", result: result}
        {:error, reason} -> %{name: name, status: "error", error: error_code(reason)}
      end
    rescue
      exception ->
        %{name: name, status: "error", error: Exception.message(exception)}
    catch
      :exit, reason ->
        %{name: name, status: "error", error: error_code({:exit, reason})}
    end
  end

  defp run_bulk_job(job_id, action, names, opts) do
    BulkJobStore.mark_running(job_id)

    EventLogStore.append(:info, "Bulk stream action started: #{action}", %{
      source: "streams",
      event: "bulk_action_started",
      job: job_id,
      action: action,
      count: length(names)
    })

    try do
      run_bulk_names(job_id, action, names, opts)

      BulkJobStore.finish(job_id)

      EventLogStore.append(:info, "Bulk stream action completed: #{action}", %{
        source: "streams",
        event: "bulk_action_completed",
        job: job_id,
        action: action,
        count: length(names)
      })
    rescue
      exception ->
        BulkJobStore.fail(job_id, exception)

        EventLogStore.append(:error, "Bulk stream action failed: #{action}", %{
          source: "streams",
          event: "bulk_action_failed",
          job: job_id,
          action: action,
          reason: Exception.message(exception)
        })
    catch
      kind, reason ->
        BulkJobStore.fail(job_id, {kind, reason})

        EventLogStore.append(:error, "Bulk stream action failed: #{action}", %{
          source: "streams",
          event: "bulk_action_failed",
          job: job_id,
          action: action,
          reason: inspect({kind, reason})
        })
    end
  end

  defp run_bulk_action("start", name, opts), do: start(name, opts)
  defp run_bulk_action("enable", name, opts), do: enable(name, opts)
  defp run_bulk_action("stop", name, opts), do: stop(name, opts)
  defp run_bulk_action("disable", name, opts), do: disable(name, opts)
  defp run_bulk_action("delete", name, _opts), do: delete(name)
  defp run_bulk_action("delete_purge", name, _opts), do: delete(name, purge_archive: true)

  defp run_bulk_names(job_id, action, names, opts) when action in ["start", "stop"] do
    names
    |> Task.async_stream(
      fn name -> bulk_one_runtime(action, name, opts) end,
      max_concurrency: bulk_runtime_concurrency(),
      timeout: :infinity,
      ordered: false
    )
    |> Enum.each(fn
      {:ok, result} ->
        BulkJobStore.append_result(job_id, result)

      {:exit, reason} ->
        BulkJobStore.append_result(job_id, %{
          name: nil,
          status: "error",
          error: error_code({:exit, reason})
        })
    end)
  end

  defp run_bulk_names(job_id, action, names, opts) when action in ["enable", "disable"] do
    enabled = action == "enable"

    case Store.set_cameras_enabled(names, enabled) do
      {:ok, cameras, missing_names} ->
        clear_list_cache()

        Enum.each(missing_names, fn name ->
          BulkJobStore.append_result(job_id, %{
            name: name,
            status: "error",
            error: error_code(:not_found)
          })
        end)

        cameras
        |> Task.async_stream(
          fn camera -> bulk_one_config_runtime(action, camera, opts) end,
          max_concurrency: bulk_runtime_concurrency(),
          timeout: :infinity,
          ordered: false
        )
        |> Enum.each(fn
          {:ok, result} ->
            BulkJobStore.append_result(job_id, result)

          {:exit, reason} ->
            BulkJobStore.append_result(job_id, %{
              name: nil,
              status: "error",
              error: error_code({:exit, reason})
            })
        end)

      {:error, reason} ->
        Enum.each(names, fn name ->
          BulkJobStore.append_result(job_id, %{
            name: name,
            status: "error",
            error: error_code(reason)
          })
        end)
    end
  end

  defp run_bulk_names(job_id, action, names, opts) do
    Enum.each(names, fn name ->
      BulkJobStore.append_result(job_id, bulk_one(action, name, opts))
    end)
  end

  defp bulk_one_runtime(action, name, opts) do
    try do
      action
      |> run_bulk_runtime_action(name, opts)
      |> case do
        {:ok, result} -> %{name: name, status: "ok", result: result}
        {:error, reason} -> %{name: name, status: "error", error: error_code(reason)}
      end
    rescue
      exception ->
        %{name: name, status: "error", error: Exception.message(exception)}
    catch
      :exit, reason ->
        %{name: name, status: "error", error: error_code({:exit, reason})}
    end
  end

  defp bulk_one_config_runtime(action, %Camera{} = camera, opts) do
    try do
      action
      |> run_bulk_config_runtime_action(camera, opts)
      |> case do
        {:ok, result} -> %{name: camera.name, status: "ok", result: result}
        {:error, reason} -> %{name: camera.name, status: "error", error: error_code(reason)}
      end
    rescue
      exception ->
        %{name: camera.name, status: "error", error: Exception.message(exception)}
    catch
      :exit, reason ->
        %{name: camera.name, status: "error", error: error_code({:exit, reason})}
    end
  end

  defp run_bulk_runtime_action("start", name, opts) do
    with {:ok, camera} <- Store.fetch_camera(name),
         :ok <- temporarily_set_runtime(camera, :started),
         :ok <- start_stream_runtime(camera, opts) do
      EventLogStore.append(:info, "Stream runtime started: #{camera.name}", %{
        source: "streams",
        event: "stream_runtime_started",
        camera: camera.name
      })

      clear_list_cache()
      {:ok, bulk_runtime_result(camera)}
    else
      :error ->
        RuntimeState.clear(name)
        {:error, :not_found}

      {:error, reason} ->
        RuntimeState.clear(name)
        {:error, reason}
    end
  end

  defp run_bulk_runtime_action("stop", name, opts) do
    with {:ok, camera} <- Store.fetch_camera(name),
         :ok <- temporarily_set_runtime(camera, :stopped),
         :ok <- stop_stream_runtime(camera, Keyword.put(opts, :async_runtime_stop, true)) do
      EventLogStore.append(:info, "Stream runtime stopped: #{camera.name}", %{
        source: "streams",
        event: "stream_runtime_stopped",
        camera: camera.name
      })

      clear_list_cache()
      {:ok, bulk_runtime_result(camera)}
    else
      :error ->
        {:error, :not_found}

      {:error, reason} ->
        RuntimeState.clear(name)
        {:error, reason}
    end
  end

  defp run_bulk_config_runtime_action(action, %Camera{} = camera, opts)
       when action in ["enable", "disable"] do
    clear_runtime_override(camera.name)

    with :ok <- apply_enabled_runtime(camera, action == "enable", opts) do
      EventLogStore.append(
        :info,
        "Stream #{if(action == "enable", do: "enabled", else: "disabled")}: #{camera.name}",
        %{
          source: "streams",
          event: if(action == "enable", do: "stream_enabled", else: "stream_disabled"),
          camera: camera.name,
          enabled: camera.enabled
        }
      )

      clear_list_cache()
      {:ok, bulk_runtime_result(camera)}
    end
  end

  defp bulk_runtime_result(%Camera{} = camera) do
    runtime = RuntimeState.runtime_status(camera)

    %{
      name: camera.name,
      enabled: camera.enabled,
      running: runtime.running,
      stopping: Map.get(runtime, :stopping) == true,
      runtimeDesired: runtime.runtime_desired,
      runtimeOverride: runtime.runtime_override,
      supervisorRunning: Manager.supervisor_running?(camera.name)
    }
  end

  defp bulk_runtime_concurrency do
    RuntimeEnv.app_env_int(
      :stream_bulk_concurrency,
      @default_bulk_runtime_concurrency,
      1
    )
  end

  defp bulk_run_action("delete", payload) do
    if truthy_bulk_flag(
         Map.get(payload, "purgeArchive") || Map.get(payload, "purge_archive") ||
           Map.get(payload, "purge")
       ) do
      "delete_purge"
    else
      "delete"
    end
  end

  defp bulk_run_action(action, _payload), do: action

  defp truthy_bulk_flag(true), do: true
  defp truthy_bulk_flag(value) when is_integer(value), do: value != 0

  defp truthy_bulk_flag(value) when is_binary(value) do
    (value |> String.trim() |> String.downcase()) in ["1", "true", "yes", "on"]
  end

  defp truthy_bulk_flag(_value), do: false

  defp parse_int(value) when is_integer(value), do: value

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> int
      _other -> nil
    end
  end

  defp parse_int(_value), do: nil

  defp payload_flag?(payload, keys) when is_map(payload) and is_list(keys) do
    keys
    |> Enum.find_value(fn key -> Map.get(payload, key) end)
    |> truthy_bulk_flag()
  end

  defp payload_flag?(_payload, _keys), do: false

  defp normalize_bulk_action(action) do
    action = String.trim(action)

    if action in ["start", "stop", "enable", "disable", "delete"] do
      {:ok, action}
    else
      {:error, :invalid_bulk_action}
    end
  end

  defp normalize_bulk_names(names) do
    normalized =
      names
      |> Enum.filter(&is_binary/1)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()

    if normalized == [] do
      {:error, :empty_bulk_selection}
    else
      {:ok, normalized}
    end
  end

  defp error_code(:not_found), do: "stream_not_found"
  defp error_code(:edge_agent_offline), do: "edge_agent_offline"
  defp error_code(:invalid_camera_name), do: "invalid_stream_name"
  defp error_code({:persist_failed, reason}), do: "config_persist_failed:#{inspect(reason)}"
  defp error_code(reason), do: inspect(reason)

  defp fetch_camera_config(name) do
    case Store.fetch_camera(name) do
      {:ok, %Camera{} = camera} -> {:ok, camera}
      :error -> {:error, :not_found}
    end
  end

  defp build_camera(raw_camera) do
    case raw_camera |> normalize_camera_map() |> Loader.build_camera() do
      {:ok, camera} -> {:ok, camera}
      {:error, reason} -> {:error, {:invalid_camera, reason}}
    end
  end

  defp merge_camera(%Camera{} = existing, raw_patch, name) do
    patch = normalize_camera_map(raw_patch)
    patch_name = Map.get(patch, "name")

    cond do
      is_binary(patch_name) and String.trim(patch_name) != name ->
        {:error, :name_mismatch}

      true ->
        existing_map = Writer.camera_to_map(existing)

        existing_map
        |> Map.merge(preserve_existing_nested_fields(existing_map, Map.put(patch, "name", name)))
        |> then(&{:ok, &1})
    end
  end

  defp preserve_existing_nested_fields(existing_map, patch) do
    existing_map
    |> preserve_existing_push_fields(patch)
    |> preserve_existing_source_fallback_push_fields(existing_map)
    |> preserve_existing_failover_fields(existing_map)
  end

  defp preserve_existing_push_fields(existing_map, %{"push" => %{} = patch_push} = patch) do
    case Map.get(existing_map, "push") do
      %{} = existing_push -> Map.put(patch, "push", Map.merge(existing_push, patch_push))
      _other -> patch
    end
  end

  defp preserve_existing_push_fields(_existing_map, patch), do: patch

  defp preserve_existing_source_fallback_push_fields(
         %{"fallbackSources" => patch_fallbacks} = patch,
         existing_map
       )
       when is_list(patch_fallbacks) do
    existing_fallbacks =
      case Map.get(existing_map, "fallbackSources") do
        fallbacks when is_list(fallbacks) -> fallbacks
        _other -> []
      end

    fallbacks =
      patch_fallbacks
      |> Enum.with_index()
      |> Enum.map(fn {fallback, index} ->
        preserve_existing_source_fallback_push_token(fallback, index, existing_fallbacks)
      end)

    Map.put(patch, "fallbackSources", fallbacks)
  end

  defp preserve_existing_source_fallback_push_fields(patch, _existing_map), do: patch

  defp preserve_existing_source_fallback_push_token(
         %{"push" => %{} = patch_push} = patch_fallback,
         index,
         existing_fallbacks
       ) do
    with false <- push_token_hash_present?(patch_push),
         %{} = existing_fallback <-
           matching_existing_source_fallback(patch_fallback, index, existing_fallbacks),
         %{} = existing_push <- Map.get(existing_fallback, "push"),
         true <- same_push_identity?(patch_push, existing_push),
         token_hash when is_binary(token_hash) and token_hash != "" <-
           Map.get(existing_push, "tokenHash") do
      Map.put(patch_fallback, "push", Map.put(patch_push, "tokenHash", token_hash))
    else
      _other -> patch_fallback
    end
  end

  defp preserve_existing_source_fallback_push_token(fallback, _index, _existing_fallbacks),
    do: fallback

  defp matching_existing_source_fallback(patch_fallback, index, existing_fallbacks) do
    fallback_id = normalized_optional_string(Map.get(patch_fallback, "id"))

    cond do
      fallback_id ->
        Enum.find(existing_fallbacks, fn
          %{"id" => ^fallback_id} -> true
          _other -> false
        end)

      true ->
        Enum.find(existing_fallbacks, &same_source_fallback_identity?(patch_fallback, &1)) ||
          Enum.at(existing_fallbacks, index)
    end
  end

  defp same_source_fallback_identity?(%{"sourceType" => "push", "push" => %{} = push}, %{
         "sourceType" => "push",
         "push" => %{} = existing_push
       }) do
    same_push_identity?(push, existing_push)
  end

  defp same_source_fallback_identity?(_patch_fallback, _existing_fallback), do: false

  defp same_push_identity?(push, existing_push) do
    normalized_optional_string(Map.get(push, "streamName")) ==
      normalized_optional_string(Map.get(existing_push, "streamName")) and
      normalized_optional_string(Map.get(push, "transport")) ==
        normalized_optional_string(Map.get(existing_push, "transport")) and
      normalized_optional_string(Map.get(push, "publisherKind")) ==
        normalized_optional_string(Map.get(existing_push, "publisherKind"))
  end

  defp normalized_optional_string(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalized_optional_string(_value), do: nil

  defp push_token_hash_present?(push) do
    case normalized_optional_string(Map.get(push, "tokenHash")) do
      nil -> false
      _hash -> true
    end
  end

  defp preserve_existing_failover_fields(
         %{"failover" => %{} = patch_failover} = patch,
         existing_map
       ) do
    existing_failover =
      case Map.get(existing_map, "failover") do
        %{} = failover -> failover
        _other -> %{}
      end

    patch_failover = normalize_failover_patch_map(patch_failover)

    failover =
      existing_failover
      |> Map.merge(patch_failover)
      |> merge_nested_failover_map(existing_failover, patch_failover, "repair")
      |> merge_nested_failover_map(existing_failover, patch_failover, "hotBuffer")

    Map.put(patch, "failover", failover)
  end

  defp preserve_existing_failover_fields(patch, _existing_map), do: patch

  defp merge_nested_failover_map(merged, existing_failover, patch_failover, key) do
    case Map.get(patch_failover, key) do
      %{} = patch_nested ->
        existing_nested =
          case Map.get(existing_failover, key) do
            %{} = nested -> nested
            _other -> %{}
          end

        Map.put(merged, key, Map.merge(existing_nested, patch_nested))

      _other ->
        merged
    end
  end

  defp normalize_failover_patch_map(raw) do
    raw
    |> normalize_key_map(@failover_keys)
    |> normalize_legacy_failover_repair_enabled()
    |> normalize_nested_key_map("repair", @failover_repair_keys)
    |> normalize_nested_key_map("hotBuffer", @failover_hot_buffer_keys)
  end

  defp normalize_legacy_failover_repair_enabled(%{"repairEnabled" => value} = failover) do
    repair =
      case Map.get(failover, "repair") do
        %{} = map -> map
        _other -> %{}
      end

    failover
    |> Map.delete("repairEnabled")
    |> Map.put("repair", Map.put(repair, "enabled", value))
  end

  defp normalize_legacy_failover_repair_enabled(failover), do: failover

  defp normalize_nested_key_map(raw, key, key_map) do
    case Map.get(raw, key) do
      %{} = nested -> Map.put(raw, key, normalize_key_map(nested, key_map))
      _other -> raw
    end
  end

  defp normalize_key_map(raw, key_map) do
    Enum.reduce(raw, %{}, fn {key, value}, acc ->
      Map.put(acc, Map.get(key_map, key, key), value)
    end)
  end

  defp normalize_camera_map(raw) do
    Enum.reduce(raw, %{}, fn {key, value}, acc ->
      normalized_key =
        cond do
          is_binary(key) -> key
          is_atom(key) -> Map.get(@camera_keys, key, Atom.to_string(key))
          true -> key
        end

      Map.put(acc, normalized_key, value)
    end)
  end

  defp validate_new_camera_name(name) do
    if Config.valid_stream_name?(name), do: :ok, else: {:error, :invalid_camera_name}
  end

  defp validate_updated_camera_name(existing_name, updated_name)
       when existing_name == updated_name do
    # Legacy configs with Unicode identifiers must remain editable, but create
    # and rename paths must not introduce more nginx-unsafe stream names.
    if Config.legacy_valid_stream_name?(updated_name),
      do: :ok,
      else: {:error, :invalid_camera_name}
  end

  defp validate_updated_camera_name(_existing_name, updated_name) do
    validate_new_camera_name(updated_name)
  end

  defp validate_retention_days_limit(retention_days) do
    case RetentionDuration.parse(retention_days) do
      {:ok, days} when is_number(days) and days >= 0 ->
        validate_retention_days_limit_days(days)

      {:ok, _days} ->
        :ok

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp validate_retention_days_limit_days(retention_days) do
    case LicenseGuard.retention_days_limit() do
      limit when is_number(limit) and retention_days > limit ->
        {:error, {:retention_days_exceeds_license_limit, retention_days, limit}}

      _other ->
        :ok
    end
  end

  defp validate_event_archive_retention(%Camera{} = camera) do
    with :ok <- validate_retention_duration(camera.event_archive_max_duration),
         :ok <- validate_retention_duration(camera.event_archive_max_age),
         :ok <- validate_event_archive_retention_feature(camera) do
      :ok
    end
  end

  defp validate_event_archive_retention_feature(%Camera{event_archive_retention_enabled: true}) do
    LicenseGuard.require_feature(@event_archive_retention_feature)
  end

  defp validate_event_archive_retention_feature(%Camera{}), do: :ok

  defp validate_retention_duration(nil), do: :ok

  defp validate_retention_duration(value) do
    case RetentionDuration.parse(value) do
      {:ok, days} when is_number(days) and days >= 0 -> :ok
      {:ok, _days} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp validate_static_image(body) when byte_size(body) == 0, do: {:error, :empty_static_image}

  defp validate_static_image(<<0xFF, 0xD8, _rest::binary>>), do: :ok

  defp validate_static_image(_body), do: {:error, :invalid_static_image}

  defp static_video_extension(body) when byte_size(body) == 0, do: {:error, :empty_static_video}

  defp static_video_extension(<<_size::binary-size(4), "ftyp", _rest::binary>>), do: {:ok, ".mp4"}

  defp static_video_extension(<<0x1A, 0x45, 0xDF, 0xA3, _rest::binary>>), do: {:ok, ".webm"}

  defp static_video_extension(_body), do: {:error, :invalid_static_video}

  defp persist_static_image(%Config{} = config, name, body) do
    root = Config.static_sources_root(config)
    path = Path.join(root, "#{name}.jpg")
    tmp_path = Path.join(root, ".#{name}.#{System.unique_integer([:positive])}.tmp")

    with :ok <- File.mkdir_p(root),
         :ok <- File.write(tmp_path, body),
         :ok <- File.rename(tmp_path, path) do
      {:ok, "#{path}?v=#{System.system_time(:millisecond)}"}
    else
      {:error, reason} ->
        _ = File.rm(tmp_path)
        {:error, {:static_image_write_failed, reason}}
    end
  end

  defp persist_static_video(%Config{} = config, name, extension, body)
       when extension in [".mp4", ".webm"] do
    root = Config.static_sources_root(config)
    path = Path.join(root, "#{name}.loop#{extension}")
    tmp_path = Path.join(root, ".#{name}.loop.#{System.unique_integer([:positive])}.tmp")

    with :ok <- File.mkdir_p(root),
         :ok <- File.write(tmp_path, body),
         :ok <- File.rename(tmp_path, path) do
      {:ok, "#{path}?v=#{System.system_time(:millisecond)}"}
    else
      {:error, reason} ->
        _ = File.rm(tmp_path)
        {:error, {:static_video_write_failed, reason}}
    end
  end
end
