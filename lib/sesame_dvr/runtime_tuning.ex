defmodule SesameDvr.RuntimeTuning do
  @moduledoc false

  alias SesameDvr.EventLogStore
  alias SesameDvr.Ingest.ArchiveCatalogQueue
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Retention.Scheduler
  alias SesameDvr.Storage.IndexWal
  alias SesameDvr.Storage.IndexWal.CompactorWorker

  @originals_key {__MODULE__, :originals}
  @app :sesame_dvr

  @retention_scheduler_fields [
    %{
      key: "retention_max_cameras_per_tick",
      label: "Retention cameras per tick",
      type: :integer,
      min: 1,
      default: 25,
      apply: :env
    },
    %{
      key: "retention_max_expired_dirs_per_camera",
      label: "Expired dirs per camera",
      type: :integer,
      min: 1,
      default: 24,
      apply: :env
    },
    %{
      key: "retention_max_expired_files_per_camera",
      label: "Expired files per camera",
      type: :integer,
      min: 1,
      default: 2_000,
      apply: :env
    },
    %{
      key: "retention_summary_candidate_hours",
      label: "Summary candidate hours",
      type: :integer,
      min: 1,
      default: 25,
      apply: :env
    },
    %{
      key: "retention_timelapse_cleanup_interval_ms",
      label: "Timelapse cleanup interval, ms",
      type: :integer,
      min: 0,
      default: 300_000,
      apply: :env
    },
    %{
      key: "retention_timelapse_max_hours_per_volume",
      label: "Timelapse hours per volume",
      type: :integer,
      min: 1,
      default: 16,
      apply: :env
    },
    %{
      key: "retention_catchup_delay_ms",
      label: "Catch-up delay, ms",
      type: :integer,
      min: 1,
      default: 30_000,
      apply: :env
    },
    %{
      key: "retention_cursor_catchup_delay_ms",
      label: "Cursor catch-up delay, ms",
      type: :integer,
      min: 1,
      default: 60_000,
      apply: :env
    },
    %{
      key: "retention_volume_pressure_cursor_catchup_delay_ms",
      label: "Volume pressure cursor delay, ms",
      type: :integer,
      min: 1,
      default: 30_000,
      apply: :env
    },
    %{
      key: "retention_delete_backlog_cursor_catchup_delay_ms",
      label: "Delete backlog cursor delay, ms",
      type: :integer,
      min: 1,
      default: 30_000,
      apply: :env
    },
    %{
      key: "retention_delete_backlog_pause_pending",
      label: "Backlog pause pending",
      type: :integer,
      min: 1,
      default: 50_000,
      apply: :env
    },
    %{
      key: "retention_delete_backlog_resume_pending",
      label: "Backlog resume pending",
      type: :integer,
      min: 1,
      default: 10_000,
      apply: :env
    },
    %{
      key: "retention_delete_backlog_hard_pause_pending",
      label: "Backlog hard pause pending",
      type: :integer,
      min: 1,
      default: 250_000,
      apply: :env
    },
    %{
      key: "retention_catalog_cache_max_bytes",
      label: "Catalog cache max bytes",
      type: :integer,
      min: 0,
      default: 2 * 1024 * 1024 * 1024,
      apply: :env
    },
    %{
      key: "retention_catalog_cache_prune_batch",
      label: "Catalog cache prune batch",
      type: :integer,
      min: 1,
      default: 512,
      apply: :env
    },
    %{
      key: "retention_volume_cleanup_concurrency",
      label: "Volume cleanup concurrency",
      type: :integer,
      min: 1,
      default: 4,
      apply: :app_env
    },
    %{
      key: "retention_catalog_lookup_enabled",
      label: "Catalog lookup enabled",
      type: :boolean,
      default: true,
      apply: :app_env
    },
    %{
      key: "retention_filesystem_fallback_enabled",
      label: "Filesystem fallback enabled",
      type: :boolean,
      default: false,
      apply: :app_env
    },
    %{
      key: "retention_catalog_cache_ttl_ms",
      label: "Catalog cache TTL, ms",
      type: :integer,
      min: 0,
      default: 300_000,
      apply: :app_env
    },
    %{
      key: "retention_catalog_camera_cache_ttl_ms",
      label: "Camera catalog cache TTL, ms",
      type: :integer,
      min: 0,
      default: 60 * 60 * 1_000,
      apply: :app_env
    },
    %{
      key: "retention_volume_pressure_headroom_percent",
      label: "Volume pressure headroom, %",
      type: :number,
      min: 0,
      default: 12.0,
      apply: :app_env
    },
    %{
      key: "retention_volume_pressure_min_percent",
      label: "Volume pressure min, %",
      type: :number,
      min: 0,
      default: 85.0,
      apply: :app_env
    }
  ]

  @delete_queue_fields [
    %{
      key: "max_workers",
      label: "Delete workers",
      type: :integer,
      min: 1,
      state_key: :max_workers,
      stat_key: :maxWorkers,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_active_tasks",
      label: "Max active delete tasks",
      type: :integer,
      min: 0,
      state_key: :max_active_tasks,
      stat_key: :maxActiveDeleteTasks,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_active_dirs",
      label: "Max active dir deletes",
      type: :integer,
      min: 0,
      state_key: :max_active_dirs,
      stat_key: :maxActiveDirDeletes,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_active_dirs_per_volume",
      label: "Dir deletes per volume",
      type: :integer,
      min: 0,
      state_key: :max_active_dirs_per_volume,
      stat_key: :maxActiveDirDeletesPerVolume,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_tasks_per_worker",
      label: "Tasks per worker",
      type: :integer,
      min: 1,
      state_key: :max_tasks_per_worker,
      stat_key: :maxTasksPerWorker,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_ops_per_drain",
      label: "Max ops per drain",
      type: :integer,
      min: 1,
      state_key: :max_ops_per_drain,
      stat_key: :maxOpsPerDrain,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_dirs_per_drain",
      label: "Max dirs per drain",
      type: :integer,
      min: 1,
      state_key: :max_dirs_per_drain,
      stat_key: :maxDirsPerDrain,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_drain_ms",
      label: "Max drain wall time, ms",
      type: :integer,
      min: 0,
      state_key: :max_drain_ms,
      stat_key: :maxDrainMs,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "drain_interval_ms",
      label: "Drain interval, ms",
      type: :integer,
      min: 1,
      state_key: :drain_interval_ms,
      stat_key: :drainIntervalMs,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "fast_drain_pending",
      label: "Fast drain pending threshold",
      type: :integer,
      min: 1,
      state_key: :fast_drain_pending,
      stat_key: :fastDrainPending,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "fast_drain_interval_ms",
      label: "Fast drain interval, ms",
      type: :integer,
      min: 1,
      state_key: :fast_drain_interval_ms,
      stat_key: :fastDrainIntervalMs,
      apply: {:state, DeleteQueue}
    }
  ]

  @index_wal_fields [
    %{
      key: "best_effort_append_timeout_ms",
      label: "Best-effort append timeout, ms",
      type: :integer,
      min: 0,
      default: 250,
      env_name: "SESAME_DVR_INDEX_WAL_BEST_EFFORT_APPEND_TIMEOUT_MS",
      app_key: :index_wal_best_effort_append_timeout_ms,
      apply: :env
    },
    %{
      key: "read_overlay",
      label: "Read overlay",
      type: :boolean,
      default: false,
      env_name: "SESAME_DVR_INDEX_WAL_READ_OVERLAY",
      app_key: :index_wal_read_overlay,
      apply: :env
    },
    %{
      key: "ingest_append",
      label: "Ingest WAL append",
      type: :enum,
      values: ["default", "required", "best_effort", "disabled"],
      default: "default",
      env_name: "SESAME_DVR_INDEX_WAL_INGEST_APPEND",
      app_key: :index_wal_ingest_append,
      apply: :env
    },
    %{
      key: "ingest_index",
      label: "Ingest index mode",
      type: :enum,
      values: ["default", "wal_only", "snapshot"],
      default: "default",
      env_name: "SESAME_DVR_INDEX_WAL_INGEST_INDEX",
      app_key: :index_wal_ingest_index,
      apply: :env
    },
    %{
      key: "catalog_bypass",
      label: "Catalog bypass",
      type: :enum,
      values: ["default", "auto", "true", "false"],
      default: "default",
      env_name: "SESAME_DVR_INDEX_WAL_CATALOG_BYPASS",
      app_key: :index_wal_catalog_bypass,
      apply: :env
    },
    %{
      key: "max_append_bytes",
      label: "Max append bytes",
      type: :integer,
      min: 0,
      state_key: :max_append_bytes,
      stat_key: :maxAppendBytes,
      apply: {:state, IndexWal}
    },
    %{
      key: "max_record_bytes",
      label: "Max record bytes",
      type: :integer,
      min: 0,
      state_key: :max_record_bytes,
      stat_key: :maxRecordBytes,
      apply: {:state, IndexWal}
    },
    %{
      key: "max_overlay_heap_bytes",
      label: "Max overlay heap bytes",
      type: :integer,
      min: 0,
      state_key: :max_overlay_heap_bytes,
      stat_key: :maxOverlayHeapBytes,
      apply: {:state, IndexWal}
    },
    %{
      key: "append_group_concurrency",
      label: "Append group concurrency",
      type: :integer,
      min: 1,
      state_key: :append_group_concurrency,
      stat_key: :appendGroupConcurrency,
      apply: {:state, IndexWal}
    }
  ]

  @archive_catalog_queue_fields [
    %{
      key: "catalog_flush_max_updates",
      label: "Catalog flush max updates",
      type: :integer,
      min: 0,
      state_key: :catalog_flush_max_updates,
      stat_key: :catalogFlushMaxUpdates,
      apply: {:state, ArchiveCatalogQueue}
    },
    %{
      key: "catalog_flush_delay_ms",
      label: "Catalog flush delay, ms",
      type: :integer,
      min: 0,
      state_key: :catalog_flush_delay_ms,
      stat_key: :catalogFlushDelayMs,
      apply: {:state, ArchiveCatalogQueue}
    },
    %{
      key: "catalog_force_flush_ms",
      label: "Catalog force flush, ms",
      type: :integer,
      min: 0,
      state_key: :catalog_force_flush_ms,
      stat_key: :catalogForceFlushMs,
      apply: {:state, ArchiveCatalogQueue}
    },
    %{
      key: "volume_index_flush_ms",
      label: "Volume index flush, ms",
      type: :integer,
      min: 0,
      state_key: :volume_index_flush_ms,
      stat_key: :volumeIndexFlushMs,
      apply: {:state, ArchiveCatalogQueue}
    }
  ]

  @wal_compactor_fields [
    %{
      key: "interval_ms",
      label: "Compaction interval, ms",
      type: :integer,
      min: 0,
      state_key: :interval_ms,
      stat_key: :intervalMs,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "max_mutations",
      label: "Max mutations",
      type: :integer,
      min: 0,
      state_key: :max_mutations,
      stat_key: :maxMutations,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "max_hours",
      label: "Max hours",
      type: :integer,
      min: 0,
      state_key: :max_hours,
      stat_key: :maxHours,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "max_cameras",
      label: "Max cameras",
      type: :integer,
      min: 0,
      state_key: :max_cameras,
      stat_key: :maxCameras,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "max_shards",
      label: "Max shards",
      type: :integer,
      min: 0,
      state_key: :max_shards,
      stat_key: :maxShards,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "max_wall_ms",
      label: "Max wall time, ms",
      type: :integer,
      min: 0,
      state_key: :max_wall_ms,
      stat_key: :maxWallMs,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "max_written_bytes",
      label: "Max written bytes",
      type: :integer,
      min: 0,
      state_key: :max_written_bytes,
      stat_key: :maxWrittenBytes,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "max_pressure_wal_backlog_bytes",
      label: "Pressure WAL backlog bytes",
      type: :integer,
      min: 0,
      state_key: :max_pressure_wal_backlog_bytes,
      stat_key: :maxPressureWalBacklogBytes,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "max_overlay_heap_bytes",
      label: "Max overlay heap bytes",
      type: :integer,
      min: 0,
      state_key: :max_overlay_heap_bytes,
      stat_key: :maxOverlayHeapBytes,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "max_replay_record_bytes",
      label: "Max replay record bytes",
      type: :integer,
      min: 0,
      state_key: :max_replay_record_bytes,
      stat_key: :maxReplayRecordBytes,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "refresh_overlay",
      label: "Refresh overlay",
      type: :boolean,
      state_key: :refresh_overlay?,
      stat_key: :refreshOverlay,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "refresh_overlay_timeout_ms",
      label: "Refresh overlay timeout, ms",
      type: :integer,
      min: 0,
      state_key: :refresh_overlay_timeout_ms,
      stat_key: :refreshOverlayTimeoutMs,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "skip_empty",
      label: "Skip empty WAL",
      type: :boolean,
      state_key: :skip_empty?,
      stat_key: :skipEmpty,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "wal_stats_timeout_ms",
      label: "WAL stats timeout, ms",
      type: :integer,
      min: 0,
      state_key: :wal_stats_timeout_ms,
      stat_key: :walStatsTimeoutMs,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "trim_wal",
      label: "Trim WAL",
      type: :boolean,
      state_key: :trim_wal?,
      stat_key: :trimWal,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "trim_min_bytes",
      label: "Trim min bytes",
      type: :integer,
      min: 0,
      state_key: :trim_min_bytes,
      stat_key: :trimMinBytes,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "trim_timeout_ms",
      label: "Trim timeout, ms",
      type: :integer,
      min: 0,
      state_key: :trim_timeout_ms,
      stat_key: :trimTimeoutMs,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "pressure_interval_ms",
      label: "Pressure interval, ms",
      type: :integer,
      min: 0,
      state_key: :pressure_interval_ms,
      stat_key: :pressureIntervalMs,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "max_delete_queue_pending",
      label: "Pause above delete queue pending",
      type: :integer,
      min: 0,
      state_key: :max_delete_queue_pending,
      stat_key: :maxDeleteQueuePending,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "resume_delete_queue_pending",
      label: "Resume below delete queue pending",
      type: :integer,
      min: 0,
      state_key: :resume_delete_queue_pending,
      stat_key: :resumeDeleteQueuePending,
      apply: {:state, CompactorWorker}
    },
    %{
      key: "delete_queue_stats_timeout_ms",
      label: "Delete queue stats timeout, ms",
      type: :integer,
      min: 0,
      state_key: :delete_queue_stats_timeout_ms,
      stat_key: :deleteQueueStatsTimeoutMs,
      apply: {:state, CompactorWorker}
    }
  ]

  @sections [
    %{
      id: "retentionScheduler",
      title: "Retention scheduler / cleaner",
      description: "Applied on following retention ticks and cleanup runs.",
      fields: @retention_scheduler_fields
    },
    %{
      id: "deleteQueue",
      title: "Delete queue",
      description: "Patches the live DeleteQueue GenServer state.",
      fields: @delete_queue_fields
    },
    %{
      id: "indexWal",
      title: "WAL / Index",
      description: "Runtime WAL append/read behavior and selected live WAL state limits.",
      fields: @index_wal_fields
    },
    %{
      id: "archiveCatalogQueue",
      title: "Archive catalog queue",
      description: "Patches flush batching and timing across all live catalog queue shards.",
      fields: @archive_catalog_queue_fields
    },
    %{
      id: "walCompactor",
      title: "WAL compactor",
      description: "Patches the live compactor worker state for following compaction runs.",
      fields: @wal_compactor_fields
    }
  ]

  @section_aliases %{
    "retentionScheduler" => "retentionScheduler",
    "retention_scheduler" => "retentionScheduler",
    "retention" => "retentionScheduler",
    "deleteQueue" => "deleteQueue",
    "delete_queue" => "deleteQueue",
    "indexWal" => "indexWal",
    "index_wal" => "indexWal",
    "wal" => "indexWal",
    "archiveCatalogQueue" => "archiveCatalogQueue",
    "archive_catalog_queue" => "archiveCatalogQueue",
    "catalogQueue" => "archiveCatalogQueue",
    "catalog_queue" => "archiveCatalogQueue",
    "walCompactor" => "walCompactor",
    "wal_compactor" => "walCompactor",
    "compactor" => "walCompactor"
  }

  def snapshot do
    stats = stats_snapshot()

    %{
      persisted: false,
      resetAvailable: map_size(originals()) > 0,
      sections: Enum.map(@sections, &section_snapshot(&1, stats)),
      stats: stats
    }
  end

  def update(params) when is_map(params) do
    with {:ok, changes} <- normalize_changes(params),
         :ok <- apply_changes(changes) do
      log_changes("runtime_tuning_changed", changes)
      {:ok, snapshot()}
    end
  end

  def update(_params), do: {:error, :invalid_runtime_tuning_payload}

  def reset do
    originals = originals()

    Enum.each(originals, fn
      {{:env, env_name}, value} ->
        restore_env(env_name, value)

      {{:app_env, key}, value} ->
        restore_app_env(key, value)

      {{:state, server, state_key}, value} ->
        restore_state(server, state_key, value)
    end)

    :persistent_term.erase(@originals_key)

    EventLogStore.append(:warning, "Runtime tuning reset", %{
      source: "system",
      event: "runtime_tuning_reset",
      fields: map_size(originals)
    })

    {:ok, snapshot()}
  end

  def run_wal_compactor_once(timeout \\ 60_000) do
    case Process.whereis(CompactorWorker) do
      nil ->
        {:error, :wal_compactor_not_running}

      _pid ->
        case CompactorWorker.run_once(CompactorWorker, timeout) do
          {:ok, result} -> {:ok, %{result: json_safe(result), runtimeTuning: snapshot()}}
          {:error, reason} -> {:error, reason}
          result -> {:ok, %{result: json_safe(result), runtimeTuning: snapshot()}}
        end
    end
  catch
    :exit, {:timeout, _call} -> {:error, :wal_compactor_timeout}
    :exit, reason -> {:error, {:wal_compactor_exit, reason}}
  end

  defp section_snapshot(%{id: id, fields: fields} = section, stats) do
    fields = Enum.map(fields, &field_snapshot(id, &1, stats))

    section
    |> Map.take([:id, :title, :description])
    |> Map.put(:fields, fields)
    |> maybe_put_section_unavailable(fields)
  end

  defp field_snapshot(section_id, spec, stats) do
    spec
    |> Map.take([:key, :label, :min, :max, :values])
    |> Map.put(:type, Atom.to_string(spec.type))
    |> Map.merge(field_value(section_id, spec, stats))
  end

  defp field_value(_section_id, %{apply: :env} = spec, _stats) do
    env_name = Map.get(spec, :env_name) || env_name_for(spec.key)
    app_key = Map.get(spec, :app_key) || String.to_atom(spec.key)
    env_value = System.get_env(env_name)
    app_value = Application.get_env(@app, app_key)

    {value, source} =
      cond do
        not is_nil(env_value) ->
          {parse_for_snapshot(spec, env_value), env_source(env_name, env_value)}

        not is_nil(app_value) ->
          {app_value, app_env_source(app_key, app_value)}

        true ->
          {Map.get(spec, :default), "default"}
      end

    %{value: normalize_snapshot_value(spec, value), source: source}
  end

  defp field_value(_section_id, %{apply: :app_env} = spec, _stats) do
    app_key = String.to_atom(spec.key)
    app_value = Application.get_env(@app, app_key)

    {value, source} =
      if is_nil(app_value) do
        {Map.get(spec, :default), "default"}
      else
        {app_value, app_env_source(app_key, app_value)}
      end

    %{value: normalize_snapshot_value(spec, value), source: source}
  end

  defp field_value(
         _section_id,
         %{apply: {:state, server}, state_key: state_key, stat_key: stat_key},
         stats
       ) do
    case state_stats(stats, server) do
      server_stats when is_map(server_stats) and is_map_key(server_stats, stat_key) ->
        %{value: server_stats[stat_key], source: state_source(server, state_key)}

      %{status: "unavailable", reason: reason} ->
        %{value: nil, source: "unavailable", error: reason}

      _other ->
        %{value: nil, source: "unavailable"}
    end
  end

  defp state_stats(stats, DeleteQueue), do: Map.get(stats, :deleteQueue)
  defp state_stats(stats, IndexWal), do: Map.get(stats, :indexWal)
  defp state_stats(stats, ArchiveCatalogQueue), do: Map.get(stats, :archiveCatalogQueue)
  defp state_stats(stats, CompactorWorker), do: Map.get(stats, :walCompactor)
  defp state_stats(_stats, _server), do: nil

  defp maybe_put_section_unavailable(section, fields) do
    if fields != [] and Enum.all?(fields, &(&1[:source] == "unavailable")) do
      reason =
        fields
        |> Enum.map(& &1[:error])
        |> Enum.find(&is_binary/1)

      section
      |> Map.put(:status, "unavailable")
      |> maybe_put_unavailable_reason(reason)
    else
      section
    end
  end

  defp maybe_put_unavailable_reason(section, reason) when is_binary(reason),
    do: Map.put(section, :unavailableReason, reason)

  defp maybe_put_unavailable_reason(section, _reason), do: section

  defp normalize_changes(params) do
    values =
      cond do
        is_map(params["values"]) -> params["values"]
        is_map(params[:values]) -> params[:values]
        true -> params
      end

    changes =
      values
      |> Enum.flat_map(fn {section_id, section_values} ->
        case normalize_section_id(section_id) do
          {:ok, normalized_id} when is_map(section_values) ->
            Enum.map(section_values, fn {key, value} -> {normalized_id, to_string(key), value} end)

          _other ->
            []
        end
      end)

    if changes == [] do
      {:error, :empty_runtime_tuning_changes}
    else
      validate_changes(changes)
    end
  end

  defp normalize_section_id(section_id) do
    case Map.fetch(@section_aliases, to_string(section_id)) do
      {:ok, normalized} -> {:ok, normalized}
      :error -> {:error, :unknown_runtime_tuning_section}
    end
  end

  defp validate_changes(changes) do
    changes
    |> Enum.reduce_while({:ok, []}, fn {section_id, key, raw_value}, {:ok, acc} ->
      case field_spec(section_id, key) do
        nil ->
          {:halt, {:error, {:unknown_runtime_tuning_field, section_id, key}}}

        spec ->
          case normalize_value(spec, raw_value) do
            {:ok, value} ->
              {:cont, {:ok, [%{section: section_id, key: key, value: value, spec: spec} | acc]}}

            {:error, reason} ->
              {:halt, {:error, {reason, section_id, key}}}
          end
      end
    end)
    |> case do
      {:ok, validated} -> {:ok, Enum.reverse(validated)}
      {:error, _reason} = error -> error
    end
  end

  defp field_spec(section_id, key) do
    @sections
    |> Enum.find(%{}, &(&1.id == section_id))
    |> Map.get(:fields, [])
    |> Enum.find(&(&1.key == key))
  end

  defp normalize_value(%{type: :integer} = spec, value) do
    with {:ok, int} <- parse_integer(value),
         true <- int >= Map.get(spec, :min, 0),
         true <- is_nil(Map.get(spec, :max)) or int <= spec.max do
      {:ok, int}
    else
      _other -> {:error, :invalid_runtime_tuning_value}
    end
  end

  defp normalize_value(%{type: :number} = spec, value) do
    with {:ok, number} <- parse_number(value),
         true <- number >= Map.get(spec, :min, 0),
         true <- is_nil(Map.get(spec, :max)) or number <= spec.max do
      {:ok, number}
    else
      _other -> {:error, :invalid_runtime_tuning_value}
    end
  end

  defp normalize_value(%{type: :boolean}, value) do
    case normalize_bool(value) do
      value when is_boolean(value) -> {:ok, value}
      _other -> {:error, :invalid_runtime_tuning_value}
    end
  end

  defp normalize_value(%{type: :enum, values: values}, value) do
    normalized = value |> to_string() |> String.trim()

    if normalized in values do
      {:ok, normalized}
    else
      {:error, :invalid_runtime_tuning_value}
    end
  end

  defp apply_changes(changes) do
    changes
    |> Enum.group_by(& &1.spec.apply)
    |> Enum.reduce_while(:ok, fn
      {:env, env_changes}, :ok ->
        Enum.each(env_changes, &apply_env_change/1)
        {:cont, :ok}

      {:app_env, app_env_changes}, :ok ->
        Enum.each(app_env_changes, &apply_app_env_change/1)
        {:cont, :ok}

      {{:state, server}, state_changes}, :ok ->
        case apply_state_changes(server, state_changes) do
          :ok -> {:cont, :ok}
          {:error, _reason} = error -> {:halt, error}
        end
    end)
  end

  defp apply_env_change(%{spec: spec, value: value}) do
    env_name = Map.get(spec, :env_name) || env_name_for(spec.key)
    remember_original({:env, env_name}, System.get_env(env_name))
    System.put_env(env_name, env_value(value))
  end

  defp apply_app_env_change(%{spec: spec, value: value}) do
    key = String.to_atom(spec.key)
    remember_original({:app_env, key}, Application.fetch_env(@app, key))
    Application.put_env(@app, key, value)
  end

  defp apply_state_changes(ArchiveCatalogQueue, changes) do
    case Process.whereis(ArchiveCatalogQueue) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, ArchiveCatalogQueue}}

      pid ->
        state = :sys.get_state(pid, 2_000)
        keys = Enum.map(changes, & &1.spec.state_key)

        Enum.each(keys, fn key ->
          remember_original({:state, ArchiveCatalogQueue, key}, Map.get(state, key))
        end)

        updates = Map.new(changes, fn %{spec: spec, value: value} -> {spec.state_key, value} end)

        case ArchiveCatalogQueue.update_runtime(updates, 2_000) do
          :ok -> :ok
          {:error, _reason} = error -> error
        end
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, ArchiveCatalogQueue, reason}}
  end

  defp apply_state_changes(server, changes) do
    case Process.whereis(server) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, server}}

      pid ->
        state = :sys.get_state(pid, 2_000)
        keys = Enum.map(changes, & &1.spec.state_key)

        Enum.each(keys, fn key ->
          remember_original({:state, server, key}, Map.get(state, key))
        end)

        if server == DeleteQueue and :max_workers in keys do
          remember_original(
            {:state, server, :max_workers_source},
            Map.get(state, :max_workers_source)
          )
        end

        :sys.replace_state(pid, fn current ->
          current
          |> apply_state_values(server, changes)
          |> normalize_state_after_patch(server)
        end)

        :ok
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, server, reason}}
  end

  defp apply_state_values(state, server, changes) do
    Enum.reduce(changes, state, fn %{spec: spec, value: value}, acc ->
      acc
      |> Map.put(spec.state_key, value)
      |> maybe_mark_runtime_source(server, spec.state_key)
    end)
  end

  defp maybe_mark_runtime_source(state, DeleteQueue, :max_workers) do
    Map.put(state, :max_workers_source, :runtime)
  end

  defp maybe_mark_runtime_source(state, _server, _state_key), do: state

  defp normalize_state_after_patch(state, CompactorWorker) do
    max_pending = max(Map.get(state, :max_delete_queue_pending, 0), 0)
    resume_pending = max(Map.get(state, :resume_delete_queue_pending, 0), 0)

    %{state | resume_delete_queue_pending: min(resume_pending, max_pending)}
  end

  defp normalize_state_after_patch(state, _server), do: state

  defp restore_env(env_name, nil), do: System.delete_env(env_name)
  defp restore_env(env_name, value) when is_binary(value), do: System.put_env(env_name, value)

  defp restore_app_env(key, :error), do: Application.delete_env(@app, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(@app, key, value)

  defp restore_state(ArchiveCatalogQueue, state_key, value) do
    _ = ArchiveCatalogQueue.update_runtime(%{state_key => value}, 2_000)
    :ok
  end

  defp restore_state(server, state_key, value) do
    case Process.whereis(server) do
      nil ->
        :ok

      pid ->
        :sys.replace_state(pid, fn state -> Map.put(state, state_key, value) end)
        :ok
    end
  catch
    :exit, _reason -> :ok
  end

  defp stats_snapshot do
    %{
      retentionScheduler: safe_call(fn -> Scheduler.metrics(500) end),
      deleteQueue: safe_call(fn -> DeleteQueue.stats(500) end),
      indexWal: safe_call(fn -> IndexWal.stats(IndexWal, timeout: 500) end),
      archiveCatalogQueue: safe_call(fn -> ArchiveCatalogQueue.stats(500) end),
      walCompactor: safe_call(fn -> CompactorWorker.stats(CompactorWorker, 500) end)
    }
  end

  defp safe_call(fun) do
    fun.()
  catch
    :exit, reason -> %{status: "unavailable", reason: unavailable_reason(reason)}
    kind, reason -> %{status: "unavailable", reason: inspect({kind, reason})}
  end

  defp unavailable_reason({:noproc, {GenServer, :call, _call}}), do: "process_not_running"
  defp unavailable_reason(reason), do: inspect(reason)

  defp json_safe(value) when is_map(value) do
    Map.new(value, fn {key, value} -> {key, json_safe(value)} end)
  end

  defp json_safe(value) when is_list(value), do: Enum.map(value, &json_safe/1)
  defp json_safe(value) when is_tuple(value), do: inspect(value)
  defp json_safe(value), do: value

  defp env_name_for(key) do
    "SESAME_DVR_" <> (key |> to_string() |> String.upcase())
  end

  defp env_source(env_name, value) do
    case Map.fetch(originals(), {:env, env_name}) do
      {:ok, original} when original != value -> "runtime_env"
      _other -> "env"
    end
  end

  defp app_env_source(key, value) do
    case Map.fetch(originals(), {:app_env, key}) do
      {:ok, {:ok, original}} when original != value -> "runtime_app_env"
      {:ok, :error} -> "runtime_app_env"
      _other -> "app_env"
    end
  end

  defp state_source(server, state_key) do
    if Map.has_key?(originals(), {:state, server, state_key}) do
      "runtime_state"
    else
      "state"
    end
  end

  defp parse_for_snapshot(%{type: :integer}, value) do
    case parse_integer(value) do
      {:ok, int} -> int
      :error -> value
    end
  end

  defp parse_for_snapshot(%{type: :number}, value) do
    case parse_number(value) do
      {:ok, number} -> number
      :error -> value
    end
  end

  defp parse_for_snapshot(%{type: :boolean}, value), do: normalize_bool(value)
  defp parse_for_snapshot(%{type: :enum}, nil), do: "default"
  defp parse_for_snapshot(%{type: :enum}, value), do: to_string(value)

  defp normalize_snapshot_value(%{type: :enum}, nil), do: "default"
  defp normalize_snapshot_value(_spec, value), do: value

  defp parse_integer(value) when is_integer(value), do: {:ok, value}

  defp parse_integer(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} -> {:ok, int}
      _other -> :error
    end
  end

  defp parse_integer(_value), do: :error

  defp parse_number(value) when is_integer(value), do: {:ok, value / 1}
  defp parse_number(value) when is_float(value), do: {:ok, value}

  defp parse_number(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {number, ""} -> {:ok, number}
      _other -> :error
    end
  end

  defp parse_number(_value), do: :error

  defp normalize_bool(value)
       when value in [true, 1, "1", "true", "TRUE", "yes", "YES", "on", "ON"],
       do: true

  defp normalize_bool(value)
       when value in [false, 0, "0", "false", "FALSE", "no", "NO", "off", "OFF"],
       do: false

  defp normalize_bool(value), do: value

  defp env_value(value) when is_boolean(value), do: if(value, do: "1", else: "0")
  defp env_value(value), do: to_string(value)

  defp remember_original(key, value) do
    originals = originals()

    unless Map.has_key?(originals, key) do
      :persistent_term.put(@originals_key, Map.put(originals, key, value))
    end
  end

  defp originals do
    :persistent_term.get(@originals_key, %{})
  end

  defp log_changes(event, changes) do
    EventLogStore.append(:warning, "Runtime tuning changed", %{
      source: "system",
      event: event,
      changes:
        Enum.map(changes, fn %{section: section, key: key, value: value} ->
          %{section: section, key: key, value: value}
        end)
    })
  end
end
