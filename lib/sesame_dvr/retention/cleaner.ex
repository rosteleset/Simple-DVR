defmodule SesameDvr.Retention.Cleaner do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.OnvifDevice
  alias SesameDvr.Config.RetentionDuration
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.EventLogStore
  alias SesameDvr.FallbackJournal
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Onvif.MotionEventRangeStore
  alias SesameDvr.Retention.PathDeleteBlockState
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.CatalogRepairQueue
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Storage.VolumeStatus

  @day_ms 24 * 60 * 60 * 1_000
  @hour_ms 60 * 60 * 1_000
  @event_archive_padding_ms 5_000
  @event_archive_retention_feature "event_archive_retention"
  @preview_file_regex ~r/^(\d{8})_(\d{4})_preview\.(?:mp4|jpg)$/
  @default_max_expired_dirs_per_camera 5
  @default_max_expired_files_per_camera 200
  @retention_catalog_cache_table :sesame_dvr_retention_catalog_cache
  @retention_catalog_cache_counters [
    summary_hit: 1,
    summary_miss: 2,
    summary_expired: 3,
    hours_hit: 4,
    hours_miss: 5,
    hours_expired: 6,
    load_ok: 7,
    load_error: 8,
    load_ms_total: 9,
    load_ms_last: 10,
    load_ms_max: 11,
    pruned_expired: 12,
    pruned_over_limit: 13,
    hours_lookup_hit: 14,
    hours_empty: 15,
    placement_missing_generation_rejected: 16,
    changed_hour_missing_generation_rejected: 17,
    workset_missing_generation_rejected: 18,
    known_summary_write: 19,
    changed_hour_write: 20,
    camera_workset_write: 21,
    deleted_hours_write: 22,
    changed_hour_hit: 23,
    changed_hour_miss: 24,
    changed_hour_expired: 25,
    workset_hit: 26,
    workset_miss: 27,
    workset_expired: 28,
    workset_lookup_hit: 29,
    workset_loaded_full: 30,
    workset_loaded_requested_hours: 31,
    workset_negative_cached: 32
  ]
  @retention_catalog_cache_counter_count @retention_catalog_cache_counters
                                         |> Keyword.values()
                                         |> Enum.max()
  @retention_catalog_cache_stats_key {__MODULE__, :retention_catalog_cache_stats}
  @default_retention_catalog_cache_ttl_ms 300_000
  @default_retention_catalog_camera_cache_ttl_ms 60 * 60 * 1_000
  @default_retention_catalog_cache_max_bytes 2 * 1024 * 1024 * 1024
  @default_retention_catalog_cache_prune_batch 512
  @retention_catalog_materialization_grace_ms 5 * 60 * 1_000
  @retention_catalog_negative_workset_ttl_ms 5_000
  # Native actual-state treats ttl_ms=0 as infinity; retention-owned HIDX hours
  # should leave the cache through delete/materialization state transitions.
  @hidx_actual_retention_ttl_ms 0
  @cidx_actual_retention_ttl_ms 5 * 60 * 1_000
  @retention_delete_queue_pending_key :delete_queue_pending
  @default_retention_volume_cleanup_concurrency 4
  @default_volume_pressure_headroom_percent 12.0
  @default_volume_pressure_min_percent 85.0
  @default_retention_catalog_lookup_enabled true
  @default_retention_filesystem_fallback_enabled false
  @default_retention_directory_delete_queue_limit 2_048

  def warm_retention_catalog_cache(%Config{} = _config, opts \\ []) when is_list(opts) do
    started_at_ms = System.monotonic_time(:millisecond)

    _ = opts
    _ = @retention_catalog_cache_stats_key
    _ = @retention_catalog_cache_counter_count

    %{
      enabled: false,
      reason: :actual_index_only,
      volumes: 0,
      volumeErrors: 0,
      cameras: 0,
      loadedCameras: 0,
      skippedCameras: 0,
      failedCameras: 0,
      hours: 0,
      elapsedMs: elapsed_millisecond_clock_ms(started_at_ms)
    }
  end

  def __legacy_retention_catalog_disabled_refs__ do
    if :persistent_term.get({__MODULE__, :legacy_retention_catalog_compile_refs}, false) == true do
      legacy_retention_catalog_compile_refs()
    else
      :disabled
    end
  end

  defp legacy_retention_catalog_compile_refs do
    volume = %Volume{id: "__legacy_disabled__", root: "/dev/null"}

    catalog = %{
      cache_key: {"__legacy_disabled__", "/dev/null"},
      volume: volume,
      camera_cache_ttl_ms: 0
    }

    result = new_cleanup_result([])

    _ = do_warm_retention_catalog_cache(%Config{}, [], 0)
    _ = cached_retention_catalog(volume, 0, 0, 0)
    _ = retention_catalog_lookup_enabled?([])
    _ = retention_catalog_cache_active?(:undefined, {"__legacy_disabled__", "/dev/null"})
    _ = retention_catalog_hours_need_cleanup?(%{}, 0)
    _ = retention_catalog_changed_hours_cleanup_decision(catalog, "", 0)
    _ = retention_catalog_cleanup_needed?({:ok, catalog}, volume, "", 0, false, false)
    _ = retention_catalog_cache_ttl_ms()
    _ = retention_storage_hour_dirs(result, volume, "", "", 0, 0, :disabled, false, false, false)

    _ =
      retention_storage_hour_dirs(
        result,
        volume,
        "",
        "",
        1,
        0,
        {:ok, catalog},
        false,
        :exact,
        false
      )

    _ =
      mark_retention_catalog_pending_delete_hours(volume, "", %{
        delete_mode: :async,
        delete_queue_flushed?: true,
        pending_hour_keys: MapSet.new()
      })

    _ = retention_catalog_changes_for_result(volume, "", %{deleted?: false})
    :disabled
  end

  def cleanup(dvr_root, cameras) when is_binary(dvr_root) and is_list(cameras) do
    cleanup(dvr_root, cameras, System.system_time(:millisecond))
  end

  def cleanup(%Config{} = config, now_ms) when is_integer(now_ms) do
    cleanup(config, now_ms, [])
  end

  def cleanup(%Config{} = config, now_ms, opts) when is_integer(now_ms) and is_list(opts) do
    _report = cleanup_with_report(config, now_ms, opts)
    :ok
  end

  def cleanup(dvr_root, cameras, now_ms) when is_integer(now_ms) do
    retention_days_limit = LicenseGuard.retention_days_limit()

    Enum.each(cameras, fn
      %Camera{} = camera ->
        if archive_retention_camera?(camera) do
          cleanup_camera(dvr_root, camera, now_ms, retention_days_limit)
        else
          :ok
        end

      _other ->
        :ok
    end)

    :ok
  end

  def ensure_retention_catalog_cache!, do: :ok

  def retention_catalog_cache_stats do
    retention_catalog_cache_counter_values()
    |> Map.merge(%{
      enabled: false,
      reason: :actual_index_only,
      running: false,
      memoryBytes: 0,
      entries: 0,
      cameraEntries: 0,
      hourEntries: 0,
      knownCameraEntries: 0,
      deletedHoursEntries: 0,
      hits: 0,
      misses: 0,
      expired: 0,
      lookups: 0,
      hitRatePercent: nil,
      loadAttempts: 0,
      loadAvgMs: nil,
      slowWorksetLoads: [],
      estimatedSavedMsTotal: 0,
      ttlMinMs: 0,
      ttlMaxMs: 0,
      maxBytes: 0,
      runtime: %{actualIndexOnly: true},
      buckets: %{}
    })
  end

  defp retention_catalog_cache_counter_values do
    Map.new(@retention_catalog_cache_counters, fn {key, _index} ->
      {retention_catalog_cache_counter_stat_key(key), 0}
    end)
  end

  defp retention_catalog_cache_counter_stat_key(:summary_hit), do: :summaryHit
  defp retention_catalog_cache_counter_stat_key(:summary_miss), do: :summaryMiss
  defp retention_catalog_cache_counter_stat_key(:summary_expired), do: :summaryExpired
  defp retention_catalog_cache_counter_stat_key(:hours_hit), do: :hoursHit
  defp retention_catalog_cache_counter_stat_key(:hours_miss), do: :hoursMiss
  defp retention_catalog_cache_counter_stat_key(:hours_expired), do: :hoursExpired
  defp retention_catalog_cache_counter_stat_key(:load_ok), do: :loadOk
  defp retention_catalog_cache_counter_stat_key(:load_error), do: :loadError
  defp retention_catalog_cache_counter_stat_key(:load_ms_total), do: :loadMsTotal
  defp retention_catalog_cache_counter_stat_key(:load_ms_last), do: :loadMsLast
  defp retention_catalog_cache_counter_stat_key(:load_ms_max), do: :loadMsMax
  defp retention_catalog_cache_counter_stat_key(:pruned_expired), do: :prunedExpired
  defp retention_catalog_cache_counter_stat_key(:pruned_over_limit), do: :prunedOverLimit
  defp retention_catalog_cache_counter_stat_key(:hours_lookup_hit), do: :hoursLookupHit
  defp retention_catalog_cache_counter_stat_key(:hours_empty), do: :hoursEmpty

  defp retention_catalog_cache_counter_stat_key(:placement_missing_generation_rejected),
    do: :placementMissingGenerationRejected

  defp retention_catalog_cache_counter_stat_key(:changed_hour_missing_generation_rejected),
    do: :changedHourMissingGenerationRejected

  defp retention_catalog_cache_counter_stat_key(:workset_missing_generation_rejected),
    do: :worksetMissingGenerationRejected

  defp retention_catalog_cache_counter_stat_key(:known_summary_write), do: :knownSummaryWrites
  defp retention_catalog_cache_counter_stat_key(:changed_hour_write), do: :changedHourWrites
  defp retention_catalog_cache_counter_stat_key(:camera_workset_write), do: :cameraWorksetWrites
  defp retention_catalog_cache_counter_stat_key(:deleted_hours_write), do: :deletedHoursWrites
  defp retention_catalog_cache_counter_stat_key(:changed_hour_hit), do: :changedHourHit
  defp retention_catalog_cache_counter_stat_key(:changed_hour_miss), do: :changedHourMiss
  defp retention_catalog_cache_counter_stat_key(:changed_hour_expired), do: :changedHourExpired
  defp retention_catalog_cache_counter_stat_key(:workset_hit), do: :worksetHit
  defp retention_catalog_cache_counter_stat_key(:workset_miss), do: :worksetMiss
  defp retention_catalog_cache_counter_stat_key(:workset_expired), do: :worksetExpired
  defp retention_catalog_cache_counter_stat_key(:workset_lookup_hit), do: :worksetLookupHit
  defp retention_catalog_cache_counter_stat_key(:workset_loaded_full), do: :worksetLoadedFull

  defp retention_catalog_cache_counter_stat_key(:workset_loaded_requested_hours),
    do: :worksetLoadedRequestedHours

  defp retention_catalog_cache_counter_stat_key(:workset_negative_cached),
    do: :worksetNegativeCached

  defp increment_retention_catalog_cache_counter(_key, _amount \\ 1), do: :ok
  defp note_retention_catalog_cache_load(_result, _started_at_ms), do: :ok
  defp note_retention_catalog_workset_load(_load), do: :ok
  defp retention_catalog_workset_ttl_left_ms(_table, _camera_key, _now_ms, _ttl_ms), do: nil
  defp retention_catalog_has_camera_worksets?(_table, _key), do: false

  if false do
    defp retention_catalog_cache_buckets(table_stats, values, camera, runtime) do
      %{
        changedHours: %{
          entries: Map.get(table_stats, :changedHourEntries, 0),
          memoryBytes: Map.get(table_stats, :changedHourMemoryBytes, 0),
          hits: values.changedHourHit,
          misses: values.changedHourMiss,
          expired: values.changedHourExpired,
          lookups: values.changedHourHit + values.changedHourMiss,
          writes: values.changedHourWrites,
          updates: values.changedHourWrites,
          ttlMinMs: runtime.ttlMs,
          ttlMaxMs: runtime.ttlMs,
          runtime: %{retentionCatalogCacheTtlMs: runtime.ttlMs}
        },
        cameraWorksets: %{
          entries: Map.get(table_stats, :cameraEntries, 0),
          memoryBytes: Map.get(table_stats, :cameraMemoryBytes, 0),
          hits: values.worksetHit,
          misses: values.worksetMiss,
          expired: values.worksetExpired,
          lookupHits: values.worksetLookupHit,
          lookups: values.worksetLookupHit + values.worksetMiss,
          hitRatePercent:
            percent_or_nil(values.worksetLookupHit, values.worksetLookupHit + values.worksetMiss),
          writes: values.cameraWorksetWrites,
          updates: values.cameraWorksetWrites,
          ttlMinMs: runtime.edgeWorksetTtlMs,
          ttlMaxMs: runtime.cameraTtlMs,
          runtime: %{
            retentionCatalogCameraCacheTtlMs: runtime.cameraTtlMs,
            retentionCatalogEdgeWorksetTtlMs: runtime.edgeWorksetTtlMs
          }
        },
        knownCameraSummaries: %{
          entries: Map.get(table_stats, :knownCameraEntries, 0),
          memoryBytes: Map.get(table_stats, :knownCameraMemoryBytes, 0),
          hits: Map.get(camera, :hits, 0),
          misses: Map.get(camera, :misses, 0),
          expired: Map.get(camera, :expired, 0),
          lookups: Map.get(camera, :lookups, 0),
          writes: values.knownSummaryWrites,
          updates: values.knownSummaryWrites,
          ttlMinMs: runtime.cameraTtlMs,
          ttlMaxMs: runtime.cameraTtlMs,
          runtime: %{retentionCatalogCameraCacheTtlMs: runtime.cameraTtlMs}
        },
        deletedHours: %{
          entries: Map.get(table_stats, :deletedHoursEntries, 0),
          memoryBytes: Map.get(table_stats, :deletedHoursMemoryBytes, 0),
          hits: 0,
          misses: 0,
          expired: 0,
          writes: values.deletedHoursWrites,
          updates: values.deletedHoursWrites,
          ttlMinMs: runtime.ttlMs,
          ttlMaxMs: runtime.ttlMs,
          runtime: %{retentionCatalogCacheTtlMs: runtime.ttlMs}
        }
      }
    end

    defp retention_catalog_cache_lookup_stats(hits, misses, expired, empty \\ 0) do
      lookups = hits + misses + empty

      %{
        hits: hits,
        misses: misses,
        empty: empty,
        expired: expired,
        lookups: lookups,
        hitRatePercent: percent_or_nil(hits, lookups)
      }
    end

    defp retention_catalog_cache_counter_values do
      %{
        summaryHit: retention_catalog_cache_counter_value(:summary_hit),
        summaryMiss: retention_catalog_cache_counter_value(:summary_miss),
        summaryExpired: retention_catalog_cache_counter_value(:summary_expired),
        hoursHit: retention_catalog_cache_counter_value(:hours_hit),
        hoursMiss: retention_catalog_cache_counter_value(:hours_miss),
        hoursExpired: retention_catalog_cache_counter_value(:hours_expired),
        hoursLookupHit: retention_catalog_cache_counter_value(:hours_lookup_hit),
        hoursEmpty: retention_catalog_cache_counter_value(:hours_empty),
        loadOk: retention_catalog_cache_counter_value(:load_ok),
        loadError: retention_catalog_cache_counter_value(:load_error),
        loadMsTotal: retention_catalog_cache_counter_value(:load_ms_total),
        loadLastMs: retention_catalog_cache_counter_value(:load_ms_last),
        loadMaxMs: retention_catalog_cache_counter_value(:load_ms_max),
        placementMissingGenerationRejected:
          retention_catalog_cache_counter_value(:placement_missing_generation_rejected),
        changedHourMissingGenerationRejected:
          retention_catalog_cache_counter_value(:changed_hour_missing_generation_rejected),
        worksetMissingGenerationRejected:
          retention_catalog_cache_counter_value(:workset_missing_generation_rejected),
        prunedExpired: retention_catalog_cache_counter_value(:pruned_expired),
        prunedOverLimit: retention_catalog_cache_counter_value(:pruned_over_limit),
        knownSummaryWrites: retention_catalog_cache_counter_value(:known_summary_write),
        changedHourWrites: retention_catalog_cache_counter_value(:changed_hour_write),
        cameraWorksetWrites: retention_catalog_cache_counter_value(:camera_workset_write),
        deletedHoursWrites: retention_catalog_cache_counter_value(:deleted_hours_write),
        changedHourHit: retention_catalog_cache_counter_value(:changed_hour_hit),
        changedHourMiss: retention_catalog_cache_counter_value(:changed_hour_miss),
        changedHourExpired: retention_catalog_cache_counter_value(:changed_hour_expired),
        worksetHit: retention_catalog_cache_counter_value(:workset_hit),
        worksetMiss: retention_catalog_cache_counter_value(:workset_miss),
        worksetExpired: retention_catalog_cache_counter_value(:workset_expired),
        worksetLookupHit: retention_catalog_cache_counter_value(:workset_lookup_hit),
        worksetLoadedFull: retention_catalog_cache_counter_value(:workset_loaded_full),
        worksetLoadedRequestedHours:
          retention_catalog_cache_counter_value(:workset_loaded_requested_hours),
        worksetNegativeCached: retention_catalog_cache_counter_value(:workset_negative_cached)
      }
    end

    defp retention_catalog_cache_table_stats do
      case :ets.whereis(@retention_catalog_cache_table) do
        :undefined ->
          retention_catalog_cache_empty_table_stats(false)

        table ->
          memory_bytes = retention_catalog_cache_memory_bytes(table)
          entries = retention_catalog_cache_info(table, :size)

          camera_match_spec = [{{{:camera, :_, :_}, :_}, [], [true]}]
          camera_memory_match_spec = [{{{:camera, :_, :_}, :_}, [], [:"$_"]}]

          changed_hour_match_spec = [{{{:changed_hours, :_, :_}, :_}, [], [true]}]

          changed_hour_memory_match_spec = [
            {{{:changed_hours, :_, :_}, :_}, [], [:"$_"]}
          ]

          legacy_hour_match_spec = [{{{:hour, :_, :_, :_}, :_}, [], [true]}]
          legacy_hour_memory_match_spec = [{{{:hour, :_, :_, :_}, :_}, [], [:"$_"]}]

          known_camera_match_spec = [{{{:known_camera, :_, :_}, :_}, [], [true]}]

          known_camera_memory_match_spec = [
            {{{:known_camera, :_, :_}, :_}, [], [:"$_"]}
          ]

          deleted_hours_match_spec = [{{{:deleted_hours, :_, :_}, :_}, [], [true]}]

          deleted_hours_memory_match_spec = [
            {{{:deleted_hours, :_, :_}, :_}, [], [:"$_"]}
          ]

          camera_entries = retention_catalog_cache_select_count(table, camera_match_spec)

          changed_hour_entries =
            retention_catalog_cache_select_count(table, changed_hour_match_spec)

          legacy_hour_entries =
            retention_catalog_cache_select_count(table, legacy_hour_match_spec)

          known_camera_entries =
            retention_catalog_cache_select_count(table, known_camera_match_spec)

          deleted_hours_entries =
            retention_catalog_cache_select_count(table, deleted_hours_match_spec)

          %{
            running: true,
            memoryBytes: memory_bytes,
            entries: entries,
            cameraEntries: camera_entries,
            cameraMemoryBytes:
              retention_catalog_cache_sampled_memory_bytes(
                table,
                camera_memory_match_spec,
                camera_entries
              ),
            hourEntries: changed_hour_entries + legacy_hour_entries,
            changedHourEntries: changed_hour_entries,
            changedHourMemoryBytes:
              retention_catalog_cache_sampled_memory_bytes(
                table,
                changed_hour_memory_match_spec,
                changed_hour_entries
              ),
            legacyHourEntries: legacy_hour_entries,
            legacyHourMemoryBytes:
              retention_catalog_cache_sampled_memory_bytes(
                table,
                legacy_hour_memory_match_spec,
                legacy_hour_entries
              ),
            knownCameraEntries: known_camera_entries,
            knownCameraMemoryBytes:
              retention_catalog_cache_sampled_memory_bytes(
                table,
                known_camera_memory_match_spec,
                known_camera_entries
              ),
            deletedHoursEntries: deleted_hours_entries,
            deletedHoursMemoryBytes:
              retention_catalog_cache_sampled_memory_bytes(
                table,
                deleted_hours_memory_match_spec,
                deleted_hours_entries
              ),
            bucketMemoryEstimated: true,
            bucketMemorySampleLimit: @retention_catalog_cache_memory_sample_limit,
            metaEntries:
              retention_catalog_cache_select_count(table, [
                {{{:meta, :_}, :_}, [], [true]}
              ])
          }
      end
    rescue
      _error -> retention_catalog_cache_empty_table_stats(false)
    catch
      :exit, _reason -> retention_catalog_cache_empty_table_stats(false)
    end

    defp retention_catalog_cache_slow_workset_loads do
      case :ets.whereis(@retention_catalog_cache_table) do
        :undefined ->
          []

        table ->
          key = retention_catalog_slow_workset_loads_key()

          case :ets.lookup(table, key) do
            [{^key, {:slow_workset_loads, loads}}] when is_list(loads) -> loads
            _missing -> []
          end
      end
    rescue
      _error -> []
    catch
      :exit, _reason -> []
    end

    defp note_retention_catalog_workset_load(%{loadMs: load_ms} = load)
         when is_integer(load_ms) and load_ms >= @retention_catalog_slow_workset_load_threshold_ms do
      table = ensure_retention_catalog_cache_table()
      key = retention_catalog_slow_workset_loads_key()
      load = Map.put(load, :atUnixMs, System.system_time(:millisecond))

      loads =
        case :ets.lookup(table, key) do
          [{^key, {:slow_workset_loads, loads}}] when is_list(loads) -> loads
          _missing -> []
        end

      loads =
        [load | loads]
        |> Enum.sort_by(&Map.get(&1, :atUnixMs, 0), :desc)
        |> Enum.take(@retention_catalog_slow_workset_load_limit)

      :ets.insert(table, {key, {:slow_workset_loads, loads}})
      :ok
    rescue
      _error -> :ok
    catch
      :exit, _reason -> :ok
    end

    defp note_retention_catalog_workset_load(_load), do: :ok

    defp retention_catalog_slow_workset_loads_key, do: {:meta, :slow_workset_loads}

    defp retention_catalog_workset_ttl_left_ms(table, camera_key, now_ms, ttl_ms) do
      case :ets.lookup(table, camera_key) do
        [{^camera_key, {:hours, _loaded_at_ms, expires_at_ms, _hours}}]
        when is_integer(expires_at_ms) ->
          max(expires_at_ms - now_ms, 0)

        [{^camera_key, {:hours, loaded_at_ms, _hours}}]
        when is_integer(loaded_at_ms) and is_integer(ttl_ms) and ttl_ms > 0 ->
          max(loaded_at_ms + ttl_ms - now_ms, 0)

        _missing ->
          nil
      end
    end

    defp retention_catalog_cache_empty_table_stats(running?) do
      %{
        running: running?,
        memoryBytes: 0,
        entries: 0,
        cameraEntries: 0,
        cameraMemoryBytes: 0,
        hourEntries: 0,
        changedHourEntries: 0,
        changedHourMemoryBytes: 0,
        legacyHourEntries: 0,
        legacyHourMemoryBytes: 0,
        knownCameraEntries: 0,
        knownCameraMemoryBytes: 0,
        deletedHoursEntries: 0,
        deletedHoursMemoryBytes: 0,
        bucketMemoryEstimated: true,
        bucketMemorySampleLimit: @retention_catalog_cache_memory_sample_limit,
        metaEntries: 0
      }
    end

    defp retention_catalog_cache_sampled_memory_bytes(_table, _match_spec, entries)
         when not is_integer(entries) or entries <= 0,
         do: 0

    defp retention_catalog_cache_sampled_memory_bytes(table, match_spec, entries) do
      case :ets.select(table, match_spec, @retention_catalog_cache_memory_sample_limit) do
        {sample, _continuation} when is_list(sample) ->
          estimate_retention_catalog_cache_memory_from_sample(sample, entries)

        :"$end_of_table" ->
          0

        sample when is_list(sample) ->
          estimate_retention_catalog_cache_memory_from_sample(sample, entries)

        _other ->
          0
      end
    rescue
      _error -> 0
    catch
      :exit, _reason -> 0
    end

    defp estimate_retention_catalog_cache_memory_from_sample([], _entries), do: 0

    defp estimate_retention_catalog_cache_memory_from_sample(sample, entries)
         when is_list(sample) and is_integer(entries) and entries > 0 do
      word_size = :erlang.system_info(:wordsize)
      sample_words = Enum.reduce(sample, 0, &(&2 + :erts_debug.size(&1)))
      round(sample_words * word_size * entries / length(sample))
    end

    defp estimate_retention_catalog_cache_memory_from_sample(_sample, _entries),
      do: 0

    defp retention_catalog_cache_info(table, key) do
      case :ets.info(table, key) do
        value when is_integer(value) -> value
        _other -> 0
      end
    end

    defp retention_catalog_cache_select_count(table, match_spec) do
      :ets.select_count(table, match_spec)
    rescue
      _error -> 0
    catch
      :exit, _reason -> 0
    end

    defp retention_catalog_has_camera_worksets?(table, key) do
      case :ets.select(table, [{{{:camera, key, :_}, :_}, [], [true]}], 1) do
        {[true], _continuation} -> true
        [true] -> true
        _other -> false
      end
    rescue
      _error -> false
    catch
      :exit, _reason -> false
    end

    defp retention_catalog_cache_counters do
      case :persistent_term.get(@retention_catalog_cache_stats_key, nil) do
        nil ->
          counters = :counters.new(@retention_catalog_cache_counter_count, [:write_concurrency])
          :persistent_term.put(@retention_catalog_cache_stats_key, counters)
          counters

        counters ->
          counters
      end
    end

    defp retention_catalog_cache_counter_value(key) do
      :counters.get(
        retention_catalog_cache_counters(),
        retention_catalog_cache_counter_index(key)
      )
    end

    defp increment_retention_catalog_cache_counter(key, amount \\ 1)

    defp increment_retention_catalog_cache_counter(_key, amount)
         when not is_integer(amount) or amount <= 0,
         do: :ok

    defp increment_retention_catalog_cache_counter(key, amount) do
      :counters.add(
        retention_catalog_cache_counters(),
        retention_catalog_cache_counter_index(key),
        amount
      )

      :ok
    end

    defp note_retention_catalog_cache_load(result, started_at_ms) do
      elapsed_ms = max(System.monotonic_time(:millisecond) - started_at_ms, 0)

      increment_retention_catalog_cache_counter(
        if(result == :ok, do: :load_ok, else: :load_error)
      )

      increment_retention_catalog_cache_counter(:load_ms_total, elapsed_ms)
      put_retention_catalog_cache_counter(:load_ms_last, elapsed_ms)
      update_retention_catalog_cache_max_counter(:load_ms_max, elapsed_ms)
    end

    defp put_retention_catalog_cache_counter(key, value) when is_integer(value) and value >= 0 do
      :counters.put(
        retention_catalog_cache_counters(),
        retention_catalog_cache_counter_index(key),
        value
      )

      :ok
    end

    defp update_retention_catalog_cache_max_counter(key, value)
         when is_integer(value) and value >= 0 do
      index = retention_catalog_cache_counter_index(key)
      counters = retention_catalog_cache_counters()

      if value > :counters.get(counters, index) do
        :counters.put(counters, index, value)
      end

      :ok
    end

    defp percent_or_nil(_part, total) when not is_number(total) or total <= 0, do: nil
    defp percent_or_nil(part, total), do: part / total * 100.0

    defp estimated_saved_ms_total(_hits, nil), do: 0
    defp estimated_saved_ms_total(hits, load_avg_ms), do: round(hits * load_avg_ms)

    for {key, index} <- @retention_catalog_cache_counters do
      defp retention_catalog_cache_counter_index(unquote(key)), do: unquote(index)
    end
  end

  def cleanup_with_report(%Config{} = config, now_ms) when is_integer(now_ms) do
    cleanup_with_report(config, now_ms, [])
  end

  def cleanup_with_report(%Config{} = config, now_ms, opts)
      when is_integer(now_ms) and is_list(opts) do
    cleanup_storage_with_report(config, now_ms, opts)
  end

  defp cleanup_storage_with_report(%Config{} = config, now_ms, opts) do
    cache_counters_before = retention_catalog_cache_counter_values()
    retention_days_limit = LicenseGuard.retention_days_limit()
    status_snapshot = VolumeStatus.snapshot(config, retention_volume_status_opts(opts))
    status_by_id = Map.new(status_snapshot.volumes, &{&1.id, &1})
    storage_volumes = Config.storage_volumes(config)
    {cameras, camera_window} = camera_window(config.cameras, opts)
    active_paths_by_volume_camera = active_write_paths_by_volume_camera(status_snapshot)
    retention_catalogs = retention_catalogs_by_volume(storage_volumes, opts)
    filesystem_fallback? = retention_filesystem_fallback_enabled?(opts)

    opts = Keyword.put_new(opts, :segment_duration, config.segment_duration)
    opts = put_retention_directory_delete_queue_budget(opts, storage_volumes)

    {actual_plan_by_camera, actual_plan_report} =
      retention_actual_plan_for_camera_window(
        storage_volumes,
        cameras,
        now_ms,
        retention_days_limit,
        status_by_id,
        active_paths_by_volume_camera,
        opts
      )

    opts = Keyword.put(opts, :retention_actual_plan_by_camera, actual_plan_by_camera)

    {report, catalog_changes} =
      Enum.reduce(
        cameras,
        {
          new_retention_report(:storage)
          |> put_camera_window(camera_window)
          |> put_volume_pressure_report(status_snapshot)
          |> merge_retention_reports(actual_plan_report),
          new_retention_catalog_changes()
        },
        fn
          %Camera{} = camera, {report, catalog_changes} ->
            {camera_report, camera_catalog_changes} =
              cleanup_storage_camera_with_report(
                storage_volumes,
                camera,
                now_ms,
                retention_days_limit,
                status_by_id,
                active_paths_by_volume_camera,
                retention_catalogs,
                filesystem_fallback?,
                opts
              )

            {
              merge_retention_reports(report, camera_report),
              merge_retention_catalog_changes(catalog_changes, camera_catalog_changes)
            }

          _other, acc ->
            acc
        end
      )

    onvif_motion_report = cleanup_onvif_motion_ranges_with_report(config, cameras, now_ms, opts)

    report
    |> merge_retention_reports(flush_retention_catalog_changes(catalog_changes, opts))
    |> merge_retention_reports(onvif_motion_report)
    |> put_retention_catalog_cache_counter_deltas(cache_counters_before)
  end

  defp cleanup_onvif_motion_ranges_with_report(%Config{} = config, cameras, now_ms, opts)
       when is_list(cameras) do
    camera_names =
      cameras
      |> Enum.flat_map(fn
        %Camera{name: name} when is_binary(name) -> [name]
        _other -> []
      end)
      |> MapSet.new()

    config
    |> onvif_motion_range_retention_targets()
    |> Enum.filter(fn {camera_name, _retention_days} ->
      MapSet.member?(camera_names, camera_name)
    end)
    |> Enum.reduce(new_retention_report(:onvif_motion_ranges), fn {camera_name, retention_days},
                                                                  report ->
      merge_retention_reports(
        report,
        cleanup_onvif_motion_range_camera(camera_name, retention_days, now_ms, opts)
      )
    end)
  end

  defp cleanup_onvif_motion_ranges_with_report(_config, _cameras, _now_ms, _opts),
    do: new_retention_report(:onvif_motion_ranges)

  defp onvif_motion_range_retention_targets(%Config{onvif_devices: devices})
       when is_list(devices) do
    default_days = SesameDvr.onvif_event_retention_days()

    devices
    |> Enum.flat_map(fn
      %OnvifDevice{source_streams: streams} = device when is_list(streams) ->
        retention_days = onvif_motion_range_retention_days(device, default_days)

        streams
        |> Enum.filter(&is_binary/1)
        |> Enum.map(&{&1, retention_days})

      _other ->
        []
    end)
    |> Enum.reduce(%{}, fn {camera_name, retention_days}, acc ->
      Map.update(acc, camera_name, retention_days, &max(&1, retention_days))
    end)
  end

  defp onvif_motion_range_retention_targets(_config), do: %{}

  defp onvif_motion_range_retention_days(
         %OnvifDevice{events_retention_days: configured_days},
         default_days
       ) do
    days = RetentionDuration.to_days(configured_days)

    cond do
      valid_retention_days?(days) -> days
      valid_retention_days?(default_days) -> default_days
      true -> 7
    end
  end

  defp cleanup_onvif_motion_range_camera(camera_name, retention_days, now_ms, _opts)
       when is_binary(camera_name) and is_number(retention_days) do
    cutoff_ms = now_ms - trunc(retention_days * @day_ms)

    case MotionEventRangeStore.expired_index_entries(camera_name, cutoff_ms) do
      {:ok, [], rebuilt?} ->
        report =
          new_retention_report(:onvif_motion_ranges)
          |> increment_report(:onvif_motion_range_cameras, 1)

        if rebuilt?,
          do: increment_report(report, :onvif_motion_range_index_rebuilt, 1),
          else: report

      {:ok, entries, rebuilt?} ->
        tasks =
          Enum.map(entries, fn entry ->
            %{
              type: :file,
              path: entry.path,
              bytes: :unknown,
              metric: :onvif_motion_range,
              source: :onvif_motion_range_retention,
              camera: camera_name,
              day: entry.day
            }
          end)

        accepted_entries =
          case DeleteQueue.enqueue_many(tasks) do
            :ok ->
              entries

            {:limited, %{rejected: rejected}} ->
              rejected_paths = rejected |> Enum.map(& &1.path) |> MapSet.new()
              Enum.reject(entries, &MapSet.member?(rejected_paths, Path.expand(&1.path)))

            {:error, _reason} ->
              []
          end

        if accepted_entries != [] do
          :ok = MotionEventRangeStore.delete_index_days(camera_name, accepted_entries)
        end

        report =
          new_retention_report(:onvif_motion_ranges)
          |> increment_report(:onvif_motion_range_cameras, 1)
          |> increment_report(:onvif_motion_range_files, length(accepted_entries))
          |> increment_report(:deleted_files, length(accepted_entries))
          |> increment_report(:deleted_bytes_unknown_dirs, length(accepted_entries))

        report =
          if rebuilt?,
            do: increment_report(report, :onvif_motion_range_index_rebuilt, 1),
            else: report

        if accepted_entries == [] and entries != [],
          do: increment_report(report, :onvif_motion_range_enqueue_errors, 1),
          else: report

      {:error, _reason, _error} ->
        new_retention_report(:onvif_motion_ranges)
        |> increment_report(:onvif_motion_range_cameras, 1)
        |> increment_report(:onvif_motion_range_index_errors, 1)
    end
  end

  defp cleanup_onvif_motion_range_camera(_camera_name, _retention_days, _now_ms, _opts),
    do: new_retention_report(:onvif_motion_ranges)

  defp cleanup_storage_camera_with_report(
         storage_volumes,
         %Camera{} = camera,
         now_ms,
         retention_days_limit,
         status_by_id,
         active_paths_by_volume_camera,
         retention_catalogs,
         filesystem_fallback?,
         opts
       )
       when is_list(storage_volumes) do
    case effective_retention_days(camera.retention_days, retention_days_limit) do
      retention_days when is_number(retention_days) ->
        retention_ms = trunc(retention_days * @day_ms)

        storage_volumes = fair_retention_storage_volumes(storage_volumes, camera.name)

        storage_volumes
        |> cleanup_storage_camera_volumes(
          camera,
          now_ms,
          retention_days,
          retention_ms,
          status_by_id,
          active_paths_by_volume_camera,
          retention_catalogs,
          filesystem_fallback?,
          opts
        )
        |> Enum.reduce(
          {increment_report(new_retention_report(:storage), :cameras, 1),
           new_retention_catalog_changes()},
          fn {volume_report, volume_catalog_changes}, {report, catalog_changes} ->
            {
              merge_retention_reports(report, volume_report),
              merge_retention_catalog_changes(catalog_changes, volume_catalog_changes)
            }
          end
        )

      nil ->
        {
          new_retention_report(:storage)
          |> increment_report(:cameras, 1)
          |> increment_report(:retention_skipped_cameras, 1),
          new_retention_catalog_changes()
        }
    end
  end

  defp cleanup_storage_camera_volumes(
         storage_volumes,
         %Camera{} = camera,
         now_ms,
         retention_days,
         retention_ms,
         status_by_id,
         active_paths_by_volume_camera,
         retention_catalogs,
         filesystem_fallback?,
         opts
       ) do
    concurrency = retention_volume_cleanup_concurrency(length(storage_volumes))

    {actual_tasks_by_volume, actual_plan_report} =
      retention_actual_plan_by_volume(
        storage_volumes,
        camera,
        now_ms,
        retention_ms,
        status_by_id,
        active_paths_by_volume_camera,
        concurrency,
        opts
      )

    opts =
      opts
      |> Keyword.put(:retention_actual_tasks_by_volume, actual_tasks_by_volume)
      |> Keyword.put(:defer_delete_queue_flush?, true)

    placement_results =
      if concurrency <= 1 do
        Enum.map(storage_volumes, fn volume ->
          cleanup_storage_volume_placement(
            volume,
            camera,
            now_ms,
            retention_days,
            retention_ms,
            status_by_id,
            active_paths_by_volume_camera,
            retention_catalogs,
            filesystem_fallback?,
            opts
          )
        end)
      else
        storage_volumes
        |> Task.async_stream(
          fn volume ->
            cleanup_storage_volume_placement(
              volume,
              camera,
              now_ms,
              retention_days,
              retention_ms,
              status_by_id,
              active_paths_by_volume_camera,
              retention_catalogs,
              filesystem_fallback?,
              opts
            )
          end,
          max_concurrency: concurrency,
          timeout: :infinity,
          ordered: false
        )
        |> Enum.map(fn
          {:ok, result} ->
            result

          {:exit, _reason} ->
            {:report, new_retention_report(:storage), new_retention_catalog_changes()}
        end)
      end

    results =
      placement_results
      |> flush_storage_volume_placement_delete_queue_tasks()
      |> Enum.map(&finalize_storage_volume_placement_result/1)

    attach_retention_actual_plan_report(results, actual_plan_report)
  end

  defp retention_actual_plan_for_camera_window(
         storage_volumes,
         cameras,
         now_ms,
         retention_days_limit,
         status_by_id,
         active_paths_by_volume_camera,
         opts
       )
       when is_list(storage_volumes) and is_list(cameras) do
    concurrency = retention_volume_cleanup_concurrency(length(storage_volumes))
    limit = retention_actual_plan_candidate_limit()

    requests =
      Enum.flat_map(cameras, fn
        %Camera{} = camera ->
          retention_actual_plan_requests_for_camera(
            storage_volumes,
            camera,
            now_ms,
            retention_days_limit,
            status_by_id,
            active_paths_by_volume_camera,
            limit,
            opts
          )

        _other ->
          []
      end)

    if requests == [] do
      {%{}, new_retention_report(:storage)}
    else
      started_ms = System.monotonic_time(:millisecond)
      lookup_concurrency = min(max(concurrency, 1), length(requests))

      results =
        if lookup_concurrency <= 1 do
          Enum.map(requests, &retention_actual_plan_request/1)
        else
          requests
          |> Task.async_stream(&retention_actual_plan_request/1,
            max_concurrency: lookup_concurrency,
            timeout: :infinity,
            ordered: false
          )
          |> Enum.flat_map(fn
            {:ok, result} -> [result]
            {:exit, _reason} -> []
          end)
        end

      elapsed_ms = max(System.monotonic_time(:millisecond) - started_ms, 0)

      empty_plan_by_camera =
        Enum.reduce(requests, %{}, fn {camera_name, volume, _cutoff_ms, _limit, _plan_opts},
                                      acc ->
          volume_id = volume_id(volume)

          if is_binary(camera_name) and not is_nil(volume_id) do
            Map.update(acc, camera_name, %{volume_id => []}, &Map.put_new(&1, volume_id, []))
          else
            acc
          end
        end)

      plan_by_camera =
        Enum.reduce(results, empty_plan_by_camera, fn
          {camera_name, volume_id, tasks}, acc
          when is_binary(camera_name) and not is_nil(volume_id) and is_list(tasks) ->
            Map.update(acc, camera_name, %{volume_id => tasks}, &Map.put(&1, volume_id, tasks))

          _other, acc ->
            acc
        end)

      report =
        new_retention_report(:storage)
        |> Map.put(:actual_candidate_lookup_ms, elapsed_ms)
        |> Map.put(:actual_candidate_lookup_count, length(requests))
        |> Map.put(:actual_candidate_lookup_concurrency, lookup_concurrency)

      {plan_by_camera, report}
    end
  end

  defp retention_actual_plan_for_camera_window(
         _storage_volumes,
         _cameras,
         _now_ms,
         _retention_days_limit,
         _status_by_id,
         _active_paths_by_volume_camera,
         _opts
       ),
       do: {%{}, new_retention_report(:storage)}

  defp retention_actual_plan_requests_for_camera(
         storage_volumes,
         %Camera{name: camera_name} = camera,
         now_ms,
         retention_days_limit,
         status_by_id,
         active_paths_by_volume_camera,
         limit,
         opts
       )
       when is_binary(camera_name) do
    case effective_retention_days(camera.retention_days, retention_days_limit) do
      retention_days when is_number(retention_days) ->
        retention_ms = trunc(retention_days * @day_ms)
        cutoff_ms = max(now_ms - retention_ms, 0)

        volumes =
          storage_volumes
          |> fair_retention_storage_volumes(camera_name)
          |> Enum.filter(fn volume ->
            match?(%{online: true, readOnly: false}, Map.get(status_by_id, volume.id))
          end)

        if volumes == [] do
          []
        else
          plan_opts =
            retention_actual_plan_opts(
              opts,
              volumes,
              camera,
              now_ms,
              retention_ms,
              active_paths_by_volume_camera
            )

          Enum.map(volumes, fn volume ->
            {camera_name, volume, cutoff_ms, limit, plan_opts}
          end)
        end

      nil ->
        []
    end
  end

  defp retention_actual_plan_requests_for_camera(
         _storage_volumes,
         _camera,
         _now_ms,
         _retention_days_limit,
         _status_by_id,
         _active_paths_by_volume_camera,
         _limit,
         _opts
       ),
       do: []

  defp retention_actual_plan_request({camera_name, volume, cutoff_ms, limit, plan_opts}) do
    volume_id = volume_id(volume)

    tasks =
      try do
        case ActualIndexState.retention_plan([volume], camera_name, cutoff_ms, limit, plan_opts) do
          tasks when is_list(tasks) -> tasks
          _other -> []
        end
      rescue
        _error -> []
      catch
        :exit, _reason -> []
        _kind, _reason -> []
      end

    {camera_name, volume_id, tasks}
  end

  defp retention_actual_plan_by_volume(
         storage_volumes,
         %Camera{name: camera_name} = camera,
         now_ms,
         retention_ms,
         status_by_id,
         active_paths_by_volume_camera,
         concurrency,
         opts
       ) do
    precomputed =
      opts
      |> Keyword.get(:retention_actual_plan_by_camera, %{})
      |> Map.get(camera_name)

    if is_map(precomputed) do
      {precomputed, new_retention_report(:storage)}
    else
      volumes =
        Enum.filter(storage_volumes, fn volume ->
          match?(%{online: true, readOnly: false}, Map.get(status_by_id, volume.id))
        end)

      if volumes == [] do
        {%{}, new_retention_report(:storage)}
      else
        cutoff_ms = max(now_ms - retention_ms, 0)
        limit = retention_actual_plan_candidate_limit()

        plan_opts =
          retention_actual_plan_opts(
            opts,
            volumes,
            camera,
            now_ms,
            retention_ms,
            active_paths_by_volume_camera
          )

        started_ms = System.monotonic_time(:millisecond)

        plan =
          retention_actual_plan(
            volumes,
            camera_name,
            cutoff_ms,
            limit,
            plan_opts,
            concurrency
          )

        elapsed_ms = max(System.monotonic_time(:millisecond) - started_ms, 0)
        lookup_concurrency = min(max(concurrency, 1), length(volumes))

        tasks_by_volume =
          plan
          |> Enum.group_by(&Map.get(&1, :volume_id))

        report =
          new_retention_report(:storage)
          |> Map.put(:actual_candidate_lookup_ms, elapsed_ms)
          |> Map.put(:actual_candidate_lookup_count, length(volumes))
          |> Map.put(:actual_candidate_lookup_concurrency, lookup_concurrency)

        {tasks_by_volume, report}
      end
    end
  end

  defp retention_actual_plan_by_volume(
         _storage_volumes,
         _camera,
         _now_ms,
         _retention_ms,
         _status_by_id,
         _active_paths_by_volume_camera,
         _concurrency,
         _opts
       ),
       do: {%{}, new_retention_report(:storage)}

  defp retention_actual_plan(volumes, camera_name, cutoff_ms, limit, plan_opts, concurrency)
       when is_list(volumes) and is_binary(camera_name) do
    concurrency = min(max(concurrency, 1), max(length(volumes), 1))

    if concurrency <= 1 do
      ActualIndexState.retention_plan(volumes, camera_name, cutoff_ms, limit, plan_opts)
    else
      volumes
      |> Task.async_stream(
        fn volume ->
          ActualIndexState.retention_plan([volume], camera_name, cutoff_ms, limit, plan_opts)
        end,
        max_concurrency: concurrency,
        timeout: :infinity,
        ordered: false
      )
      |> Enum.flat_map(fn
        {:ok, tasks} when is_list(tasks) -> tasks
        {:exit, _reason} -> []
      end)
    end
  end

  defp retention_actual_plan_opts(
         opts,
         volumes,
         %Camera{name: camera_name} = camera,
         now_ms,
         retention_ms,
         active_paths_by_volume_camera
       ) do
    cutoff_ms = max(now_ms - retention_ms, 0)
    policy = event_archive_retention_policy(camera, now_ms, retention_ms)

    policy =
      case Keyword.get(opts, :retention_actual_event_archive_policy) do
        %{enabled?: _} = policy -> policy
        _other -> policy
      end

    opts
    |> Keyword.put(:event_archive_enabled, Map.get(policy, :enabled?, false))
    |> Keyword.put(:event_archive_from_ms, Map.get(policy, :from_ms, 0))
    |> Keyword.put(:event_archive_max_duration_ms, Map.get(policy, :max_duration_ms))
    |> Keyword.put(:event_archive_max_bytes, Map.get(policy, :max_bytes))
    |> Keyword.put(:event_archive_padding_ms, @event_archive_padding_ms)
    |> Keyword.put(:event_ranges, retention_actual_event_ranges(camera_name, policy, cutoff_ms))
    |> Keyword.put(
      :active_paths_by_volume,
      active_paths_by_volume(volumes, camera_name, active_paths_by_volume_camera)
    )
  end

  defp retention_actual_event_ranges(camera_name, %{enabled?: true} = policy, cutoff_ms)
       when is_binary(camera_name) and is_integer(cutoff_ms) do
    from_ms = max(Map.get(policy, :from_ms, 0) - @event_archive_padding_ms, 0)
    to_ms = cutoff_ms + @event_archive_padding_ms

    camera_name
    |> MotionEventRangeStore.ranges_by_hour(from_ms, to_ms)
    |> Enum.flat_map(fn {hour_key, ranges} ->
      ranges
      |> normalize_event_archive_ranges()
      |> Enum.map(fn range ->
        %{
          hour_key: to_string(hour_key),
          from_ms: range.from_ms,
          to_ms: range.to_ms
        }
      end)
    end)
  end

  defp retention_actual_event_ranges(_camera_name, _policy, _cutoff_ms), do: []

  defp active_paths_by_volume(volumes, camera_name, active_paths_by_volume_camera) do
    Map.new(volumes, fn volume ->
      paths =
        active_paths_by_volume_camera
        |> Map.get({volume.id, camera_name}, MapSet.new())
        |> MapSet.to_list()
        |> Enum.sort()

      {volume.id, paths}
    end)
  end

  defp retention_actual_plan_candidate_limit do
    configured_positive_int(
      :retention_max_expired_files_per_camera,
      @default_max_expired_files_per_camera
    )
  end

  defp attach_retention_actual_plan_report([], _report), do: []

  defp attach_retention_actual_plan_report([{report, changes} | rest], actual_plan_report) do
    [{merge_retention_reports(report, actual_plan_report), changes} | rest]
  end

  defp cleanup_storage_volume_placement(
         volume,
         %Camera{} = camera,
         now_ms,
         retention_days,
         retention_ms,
         status_by_id,
         active_paths_by_volume_camera,
         retention_catalogs,
         filesystem_fallback?,
         opts
       ) do
    report =
      new_retention_report(:storage)
      |> increment_report(:volume_placements, 1)

    case Map.get(status_by_id, volume.id) do
      %{online: true, readOnly: false} ->
        active_paths =
          Map.get(
            active_paths_by_volume_camera,
            {volume.id, camera.name},
            MapSet.new()
          )

        result =
          cleanup_storage_volume_camera(
            volume,
            camera,
            now_ms,
            retention_days,
            retention_ms,
            active_paths,
            Map.get(retention_catalogs, retention_catalog_change_key(volume), :disabled),
            filesystem_fallback?,
            opts
          )

        {:cleanup_result, volume, camera.name, increment_report(report, :online_placements, 1),
         result}

      _status ->
        mark_retention_pending(volume, camera.name, now_ms, retention_ms, opts)

        {:report, increment_report(report, :pending_placements, 1),
         new_retention_catalog_changes()}
    end
  end

  defp finalize_storage_volume_placement_result({:report, report, changes}) do
    {report, changes}
  end

  defp finalize_storage_volume_placement_result(
         {:cleanup_result, volume, camera_name, report, result}
       ) do
    result = finalize_storage_volume_cleanup_result(volume, camera_name, result)

    {
      merge_cleanup_result(report, result),
      new_retention_catalog_changes()
    }
  end

  defp flush_storage_volume_placement_delete_queue_tasks(placement_results) do
    task_entries = placement_results_delete_queue_task_entries(placement_results)
    tasks = Enum.map(task_entries, & &1.task)

    if tasks == [] do
      placement_results
    else
      started_at = System.monotonic_time()
      reply = DeleteQueue.enqueue_many(tasks, report?: true)
      enqueue_ms = elapsed_ms(started_at)
      enqueue_report = delete_queue_enqueue_report(reply, enqueue_ms, length(tasks))

      log_retention_planner_delete_queued(task_entries, reply, enqueue_report)

      placement_results
      |> apply_storage_volume_delete_queue_reply(reply)
      |> attach_delete_queue_enqueue_report(enqueue_report)
    end
  end

  defp placement_results_delete_queue_task_entries(placement_results) do
    Enum.flat_map(placement_results, fn
      {:cleanup_result, volume, camera_name, _report, %{delete_queue_tasks: tasks}}
      when is_list(tasks) ->
        Enum.map(Enum.reverse(tasks), fn task ->
          %{task: task, volume_id: volume_id(volume), camera: camera_name}
        end)

      _other ->
        []
    end)
  end

  defp apply_storage_volume_delete_queue_reply(placement_results, :ok) do
    Enum.map(placement_results, &mark_storage_volume_delete_queue_flushed/1)
  end

  defp apply_storage_volume_delete_queue_reply(placement_results, {:ok, _report}) do
    Enum.map(placement_results, &mark_storage_volume_delete_queue_flushed/1)
  end

  defp apply_storage_volume_delete_queue_reply(placement_results, {:limited, report}) do
    rejected_by_key =
      report
      |> Map.get(:rejected, [])
      |> Enum.group_by(&delete_queue_task_reject_key/1)

    {placement_results, _remaining_rejected_by_key} =
      Enum.map_reduce(placement_results, rejected_by_key, fn
        {:cleanup_result, volume, camera_name, report, result} ->
          {result, rejected_by_key} =
            result
            |> result_delete_queue_tasks()
            |> Enum.reduce(
              {%{result | delete_queue_tasks: [], delete_queue_flushed?: true}, rejected_by_key},
              fn task, {result, rejected_by_key} ->
                key = delete_queue_task_reject_key(task)

                case Map.get(rejected_by_key, key, []) do
                  [rejected | rest] ->
                    rejected_by_key =
                      if rest == [],
                        do: Map.delete(rejected_by_key, key),
                        else: Map.put(rejected_by_key, key, rest)

                    {undo_rejected_delete_queue_task(result, rejected), rejected_by_key}

                  [] ->
                    {result, rejected_by_key}
                end
              end
            )

          {{:cleanup_result, volume, camera_name, report, result}, rejected_by_key}

        other ->
          {other, rejected_by_key}
      end)

    placement_results
  end

  defp apply_storage_volume_delete_queue_reply(placement_results, {:error, _reason}) do
    Enum.map(placement_results, fn
      {:cleanup_result, volume, camera_name, report, result} ->
        result =
          result
          |> result_delete_queue_tasks()
          |> Enum.reduce(%{result | delete_queue_tasks: []}, fn task, result ->
            mark_delete_queue_enqueue_error(result, task)
          end)

        {:cleanup_result, volume, camera_name, report, result}

      other ->
        other
    end)
  end

  defp apply_storage_volume_delete_queue_reply(placement_results, _reply), do: placement_results

  defp log_retention_planner_delete_queued(task_entries, reply, enqueue_report) do
    task_entries
    |> accepted_delete_queue_task_entries(reply)
    |> Enum.group_by(&retention_delete_log_group/1)
    |> Enum.each(fn {camera, entries} ->
      summary = retention_delete_log_summary(entries)

      Logger.info(
        fn ->
          [
            "retention planner queued delete work",
            log_field(:camera, camera),
            log_field(:volumes, summary.volumes),
            log_field(:volume_ids, summary.volume_ids_log),
            log_field(:tasks, summary.tasks),
            log_field(:files, summary.files),
            log_field(:dirs, summary.dirs),
            log_field(:hours, summary.hours),
            log_field(:volume_hours, summary.volume_hours),
            log_field(:bytes, summary.bytes),
            log_field(:bytes_human, format_log_bytes(summary.bytes)),
            log_field(:unknown_bytes, summary.unknown_bytes),
            log_field(:period_from, summary.period_from),
            log_field(:period_to, summary.period_to),
            log_field(:enqueue_ms, Map.get(enqueue_report, :delete_queue_enqueue_ms, 0)),
            log_field(
              :enqueue_server_ms,
              Map.get(enqueue_report, :delete_queue_enqueue_server_ms, 0)
            ),
            log_field(
              :actual_mark_ms,
              Map.get(enqueue_report, :delete_queue_actual_mark_queued_ms, 0)
            ),
            log_field(:journal_ms, Map.get(enqueue_report, :delete_queue_pending_journal_ms, 0))
          ]
        end,
        event: "retention_planner_delete_queued",
        camera: camera,
        volumes: summary.volumes,
        volume_ids: summary.volume_ids,
        tasks: summary.tasks,
        files: summary.files,
        dirs: summary.dirs,
        hours: summary.hours,
        volume_hours: summary.volume_hours,
        bytes: summary.bytes,
        unknown_bytes: summary.unknown_bytes,
        period_from: summary.period_from,
        period_to: summary.period_to,
        enqueue_ms: Map.get(enqueue_report, :delete_queue_enqueue_ms, 0),
        enqueue_server_ms: Map.get(enqueue_report, :delete_queue_enqueue_server_ms, 0),
        actual_mark_ms: Map.get(enqueue_report, :delete_queue_actual_mark_queued_ms, 0),
        journal_ms: Map.get(enqueue_report, :delete_queue_pending_journal_ms, 0)
      )
    end)
  end

  defp accepted_delete_queue_task_entries(task_entries, :ok), do: task_entries
  defp accepted_delete_queue_task_entries(task_entries, {:ok, _report}), do: task_entries

  defp accepted_delete_queue_task_entries(task_entries, {:limited, report}) when is_map(report) do
    rejected_by_key =
      report
      |> Map.get(:rejected, [])
      |> Enum.group_by(&delete_queue_task_reject_key/1)

    {accepted, _rejected_by_key} =
      Enum.map_reduce(task_entries, rejected_by_key, fn %{task: task} = entry, rejected_by_key ->
        key = delete_queue_task_reject_key(task)

        case Map.get(rejected_by_key, key, []) do
          [_rejected | rest] ->
            rejected_by_key =
              if rest == [],
                do: Map.delete(rejected_by_key, key),
                else: Map.put(rejected_by_key, key, rest)

            {nil, rejected_by_key}

          [] ->
            {entry, rejected_by_key}
        end
      end)

    Enum.reject(accepted, &is_nil/1)
  end

  defp accepted_delete_queue_task_entries(_task_entries, _reply), do: []

  defp retention_delete_log_group(%{task: task, camera: camera}) do
    task_string(task, :camera) || camera || "unknown"
  end

  defp retention_delete_log_summary(entries) do
    initial = %{
      tasks: 0,
      files: 0,
      dirs: 0,
      hours: MapSet.new(),
      volume_hours: MapSet.new(),
      volumes: MapSet.new(),
      bytes: 0,
      unknown_bytes: 0,
      period_from_ms: nil,
      period_to_ms: nil
    }

    entries
    |> Enum.reduce(initial, &put_retention_delete_log_entry/2)
    |> then(fn summary ->
      volume_ids =
        summary.volumes
        |> MapSet.to_list()
        |> Enum.sort()

      %{
        tasks: summary.tasks,
        files: summary.files,
        dirs: summary.dirs,
        hours: MapSet.size(summary.hours),
        volume_hours: MapSet.size(summary.volume_hours),
        volumes: length(volume_ids),
        volume_ids: volume_ids,
        volume_ids_log: Enum.join(volume_ids, ","),
        bytes: summary.bytes,
        unknown_bytes: summary.unknown_bytes,
        period_from: log_iso8601_ms(summary.period_from_ms),
        period_to: log_iso8601_ms(summary.period_to_ms)
      }
    end)
  end

  defp put_retention_delete_log_entry(%{task: task} = entry, summary) do
    volume_id = retention_delete_log_entry_volume_id(entry)
    {period_from_ms, period_to_ms} = task_hour_period_bounds(task)

    summary
    |> Map.update!(:tasks, &(&1 + 1))
    |> put_retention_delete_log_entry_volume(volume_id)
    |> put_retention_delete_log_entry_type(task)
    |> put_retention_delete_log_entry_bytes(task)
    |> put_retention_delete_log_entry_hour(task, volume_id)
    |> put_retention_delete_log_period(period_from_ms, period_to_ms)
  end

  defp retention_delete_log_entry_volume_id(%{task: task, volume_id: volume_id}) do
    task_string(task, :volume_id) || task_string(task, :volumeId) || volume_id || "unknown"
  end

  defp put_retention_delete_log_entry_volume(summary, volume_id)
       when is_binary(volume_id) and volume_id != "" do
    Map.update!(summary, :volumes, &MapSet.put(&1, volume_id))
  end

  defp put_retention_delete_log_entry_volume(summary, _volume_id), do: summary

  defp put_retention_delete_log_entry_type(summary, task) do
    case task_atom(task, :type) do
      :file ->
        Map.update!(summary, :files, &(&1 + 1))

      type when type in [:dir, :empty_dir, :indexed_dir] ->
        summary
        |> Map.update!(:dirs, &(&1 + 1))
        |> Map.update!(:files, &(&1 + task_positive_int(task, :files_estimate, 0)))

      _other ->
        summary
    end
  end

  defp put_retention_delete_log_entry_bytes(summary, task) do
    case task_bytes(task) do
      bytes when is_integer(bytes) and bytes > 0 ->
        Map.update!(summary, :bytes, &(&1 + bytes))

      _unknown ->
        Map.update!(summary, :unknown_bytes, &(&1 + 1))
    end
  end

  defp put_retention_delete_log_entry_hour(summary, task, volume_id) do
    case task_string(task, :hour_key) || task_string(task, :hourKey) do
      hour_key when is_binary(hour_key) and hour_key != "" ->
        summary
        |> Map.update!(:hours, &MapSet.put(&1, hour_key))
        |> put_retention_delete_log_entry_volume_hour(volume_id, hour_key)

      _other ->
        summary
    end
  end

  defp put_retention_delete_log_entry_volume_hour(summary, volume_id, hour_key)
       when is_binary(volume_id) and volume_id != "" do
    Map.update!(summary, :volume_hours, &MapSet.put(&1, {volume_id, hour_key}))
  end

  defp put_retention_delete_log_entry_volume_hour(summary, _volume_id, _hour_key), do: summary

  defp put_retention_delete_log_period(summary, from_ms, to_ms)
       when is_integer(from_ms) and is_integer(to_ms) do
    summary
    |> Map.update!(:period_from_ms, fn
      nil -> from_ms
      current -> min(current, from_ms)
    end)
    |> Map.update!(:period_to_ms, fn
      nil -> to_ms
      current -> max(current, to_ms)
    end)
  end

  defp put_retention_delete_log_period(summary, _from_ms, _to_ms), do: summary

  defp task_hour_period_bounds(task) do
    with hour_key when is_binary(hour_key) and hour_key != "" <-
           task_string(task, :hour_key) || task_string(task, :hourKey),
         {:ok, from_ms} <- hour_key_start_ms(hour_key) do
      {from_ms, from_ms + @hour_ms - 1}
    else
      _other -> {nil, nil}
    end
  end

  defp hour_key_start_ms(hour_key) when is_binary(hour_key) do
    with [year, month, day, hour] <- String.split(hour_key, "/", trim: true),
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour),
         {:ok, date} <- Date.new(year, month, day),
         {:ok, time} <- Time.new(hour, 0, 0),
         {:ok, datetime} <- DateTime.new(date, time, "Etc/UTC") do
      {:ok, DateTime.to_unix(datetime, :millisecond)}
    else
      _other -> :error
    end
  end

  defp hour_key_start_ms(_hour_key), do: :error

  defp task_string(task, key) when is_map(task) do
    value = Map.get(task, key) || Map.get(task, Atom.to_string(key))

    if is_binary(value) and value != "", do: value, else: nil
  end

  defp task_string(_task, _key), do: nil

  defp task_atom(task, key) when is_map(task) do
    case Map.get(task, key) || Map.get(task, Atom.to_string(key)) do
      value when is_atom(value) -> value
      value when is_binary(value) -> String.to_existing_atom(value)
      _other -> nil
    end
  rescue
    ArgumentError -> nil
  end

  defp task_atom(_task, _key), do: nil

  defp task_positive_int(task, key, default) when is_map(task) do
    case Map.get(task, key) || Map.get(task, Atom.to_string(key)) do
      value when is_integer(value) and value > 0 -> value
      _other -> default
    end
  end

  defp task_positive_int(_task, _key, default), do: default

  defp task_bytes(task), do: Map.get(task, :bytes, Map.get(task, "bytes", :unknown))

  defp log_iso8601_ms(ms) when is_integer(ms) do
    case DateTime.from_unix(ms, :millisecond) do
      {:ok, datetime} -> DateTime.to_iso8601(datetime)
      _other -> nil
    end
  end

  defp log_iso8601_ms(_ms), do: nil

  defp log_field(_key, nil), do: []
  defp log_field(key, value), do: [" ", Atom.to_string(key), "=", log_format_value(value)]

  defp log_format_value(value) when is_binary(value), do: value
  defp log_format_value(value) when is_atom(value), do: Atom.to_string(value)
  defp log_format_value(value), do: to_string(value)

  defp format_log_bytes(bytes) when is_integer(bytes) and bytes >= 1024 * 1024 * 1024 do
    "#{Float.round(bytes / 1024 / 1024 / 1024, 1)}GiB"
  end

  defp format_log_bytes(bytes) when is_integer(bytes) and bytes >= 1024 * 1024 do
    "#{Float.round(bytes / 1024 / 1024, 1)}MiB"
  end

  defp format_log_bytes(bytes) when is_integer(bytes) and bytes >= 1024 do
    "#{Float.round(bytes / 1024, 1)}KiB"
  end

  defp format_log_bytes(bytes) when is_integer(bytes), do: "#{bytes}B"

  defp delete_queue_enqueue_report(reply, enqueue_ms, task_count) do
    reply_report =
      case reply do
        {:ok, report} when is_map(report) -> report
        {:limited, report} when is_map(report) -> report
        _other -> %{}
      end

    %{
      delete_queue_enqueue_ms: enqueue_ms,
      delete_queue_enqueue_count: task_count,
      delete_queue_enqueue_server_ms: Map.get(reply_report, :enqueueServerMs, 0),
      delete_queue_enqueue_reduce_ms: Map.get(reply_report, :enqueueTaskReduceMs, 0),
      delete_queue_actual_mark_queued_ms: Map.get(reply_report, :actualMarkDeleteQueuedMs, 0),
      delete_queue_actual_mark_queued_count:
        Map.get(reply_report, :actualMarkDeleteQueuedCount, 0),
      delete_queue_pending_journal_ms: Map.get(reply_report, :pendingJournalFlushMs, 0),
      delete_queue_pending_journal_count: Map.get(reply_report, :pendingJournalFlushCount, 0),
      delete_queue_enqueue_accepted: Map.get(reply_report, :accepted, 0),
      delete_queue_enqueue_rejected:
        Map.get(reply_report, :rejectedFiles, 0) + Map.get(reply_report, :rejectedDirs, 0)
    }
  end

  defp attach_delete_queue_enqueue_report(placement_results, enqueue_report)

  defp attach_delete_queue_enqueue_report([], _enqueue_report), do: []

  defp attach_delete_queue_enqueue_report(
         [{:cleanup_result, volume, camera_name, report, result} | rest],
         enqueue_report
       ) do
    [
      {:cleanup_result, volume, camera_name, report,
       merge_delete_queue_enqueue_report(result, enqueue_report)}
      | rest
    ]
  end

  defp attach_delete_queue_enqueue_report([other | rest], enqueue_report) do
    [other | attach_delete_queue_enqueue_report(rest, enqueue_report)]
  end

  defp merge_delete_queue_enqueue_report(result, enqueue_report) do
    Enum.reduce(delete_queue_enqueue_metric_keys(), result, fn key, acc ->
      Map.update(
        acc,
        key,
        Map.get(enqueue_report, key, 0),
        &(&1 + Map.get(enqueue_report, key, 0))
      )
    end)
  end

  defp delete_queue_enqueue_metric_keys do
    [
      :delete_queue_enqueue_ms,
      :delete_queue_enqueue_count,
      :delete_queue_enqueue_server_ms,
      :delete_queue_enqueue_reduce_ms,
      :delete_queue_actual_mark_queued_ms,
      :delete_queue_actual_mark_queued_count,
      :delete_queue_pending_journal_ms,
      :delete_queue_pending_journal_count,
      :delete_queue_enqueue_accepted,
      :delete_queue_enqueue_rejected
    ]
  end

  defp mark_storage_volume_delete_queue_flushed(
         {:cleanup_result, volume, camera_name, report, result}
       ) do
    {:cleanup_result, volume, camera_name, report,
     %{result | delete_queue_tasks: [], delete_queue_flushed?: true}}
  end

  defp mark_storage_volume_delete_queue_flushed(other), do: other

  defp result_delete_queue_tasks(%{delete_queue_tasks: tasks}) when is_list(tasks) do
    Enum.reverse(tasks)
  end

  defp result_delete_queue_tasks(_result), do: []

  defp delete_queue_task_reject_key(%{type: type, path: path}) when is_binary(path) do
    {type, path}
  end

  defp delete_queue_task_reject_key(task), do: task

  def cleanup_previews(previews_root, cameras) do
    cleanup_previews(previews_root, cameras, System.system_time(:millisecond))
  end

  def cleanup_previews(previews_root, cameras, now_ms) when is_integer(now_ms) do
    _report = cleanup_previews_with_report(previews_root, cameras, now_ms)
    :ok
  end

  def cleanup_previews_with_report(previews_root, cameras, now_ms, opts \\ [])
      when is_integer(now_ms) and is_list(opts) do
    retention_days_limit = LicenseGuard.retention_days_limit()
    {cameras, camera_window} = camera_window(cameras, opts)

    Enum.reduce(cameras, new_retention_report(:previews) |> put_camera_window(camera_window), fn
      %Camera{} = camera, report ->
        result = cleanup_preview_camera(previews_root, camera, now_ms, retention_days_limit, opts)

        camera_report =
          new_retention_report(:previews)
          |> increment_report(:cameras, 1)
          |> merge_cleanup_result(result)

        merge_retention_reports(report, camera_report)

      _other, report ->
        report
    end)
  end

  defp cleanup_camera(dvr_root, %Camera{} = camera, now_ms, retention_days_limit) do
    case effective_retention_days(camera.retention_days, retention_days_limit) do
      retention_days when is_number(retention_days) ->
        cleanup_camera_with_retention(dvr_root, camera, now_ms, retention_days)

      nil ->
        new_cleanup_result()
    end
  end

  defp cleanup_camera_with_retention(
         dvr_root,
         %Camera{name: camera_name},
         now_ms,
         retention_days
       ) do
    base_dir = Path.join(dvr_root, camera_name)
    retention_ms = trunc(retention_days * @day_ms)

    result =
      if RawFileIO.dir?(base_dir, source: :retention_archive_camera_dir) do
        base_dir
        |> StorageLayout.list_hour_dirs()
        |> Enum.reduce_while(new_cleanup_result(), fn hour_dir, result ->
          result = cleanup_archive_hour(hour_dir, retention_ms, now_ms, result)

          if cleanup_budget_exhausted?(result) do
            {:halt, result}
          else
            {:cont, result}
          end
        end)
      else
        new_cleanup_result()
      end

    if result.deleted? do
      prune_empty_child_dirs(base_dir)
      notify_archive_retention_deleted(camera_name, result)
    end

    result
  end

  defp cleanup_preview_camera(
         previews_root,
         %Camera{} = camera,
         now_ms,
         retention_days_limit,
         opts
       ) do
    case effective_retention_days(camera.retention_days, retention_days_limit) do
      retention_days when is_number(retention_days) ->
        cleanup_preview_camera_with_retention(previews_root, camera, now_ms, retention_days, opts)

      nil ->
        new_cleanup_result(opts)
    end
  end

  defp cleanup_preview_camera_with_retention(
         previews_root,
         %Camera{name: camera_name},
         now_ms,
         retention_days,
         opts
       ) do
    base_dir = Path.join(previews_root, camera_name)
    retention_ms = trunc(retention_days * @day_ms)

    result =
      if RawFileIO.dir?(base_dir, source: :retention_preview_camera_dir) do
        base_dir
        |> safe_ls()
        |> Enum.reduce_while(new_cleanup_result(opts), fn day_name, result ->
          result = cleanup_preview_day(base_dir, day_name, retention_ms, now_ms, result)

          if cleanup_budget_exhausted?(result) do
            {:halt, result}
          else
            {:cont, result}
          end
        end)
      else
        new_cleanup_result(opts)
      end

    if result.deleted? do
      EventLogStore.append(
        :info,
        "Retention cleanup deleted expired preview data: #{camera_name}",
        %{
          source: "retention",
          event: "retention_previews_deleted",
          camera: camera_name,
          retentionDays: retention_days
        }
      )
    end

    result
  end

  defp effective_retention_days(configured_days, license_limit_days) do
    configured_days = RetentionDuration.to_days(configured_days)
    license_limit_days = RetentionDuration.to_days(license_limit_days)

    cond do
      valid_retention_days?(configured_days) and valid_retention_days?(license_limit_days) ->
        min(configured_days, license_limit_days)

      valid_retention_days?(license_limit_days) ->
        license_limit_days

      valid_retention_days?(configured_days) ->
        configured_days

      true ->
        nil
    end
  end

  defp valid_retention_days?(days), do: is_number(days) and days >= 0

  defp cleanup_archive_hour(%{hour_key: hour_key, path: hour_path}, retention_ms, now_ms, result) do
    case StorageLayout.hour_end_ms(hour_key) do
      {:ok, hour_end_ms} when now_ms - hour_end_ms > retention_ms ->
        delete_expired_hour_dir(hour_key, hour_path, result)

      {:ok, _hour_end_ms} ->
        hour_path
        |> safe_ls()
        |> Enum.reduce_while(result, fn file_name, result ->
          case cleanup_segment(hour_path, file_name, retention_ms, now_ms, result) do
            {:cont, result} -> {:cont, result}
            {:halt, result} -> {:halt, result}
          end
        end)

      {:error, _reason} ->
        result
    end
  end

  defp cleanup_storage_volume_camera(
         volume,
         %Camera{name: camera_name} = camera,
         now_ms,
         _retention_days,
         retention_ms,
         active_paths,
         _retention_catalog,
         _filesystem_fallback?,
         opts
       ) do
    base_dir = ArchiveStorage.camera_path(volume, camera_name)
    cutoff_ms = max(now_ms - retention_ms, 0)
    event_archive_policy = event_archive_retention_policy(camera, now_ms, retention_ms)

    initial_result = new_cleanup_result(opts) |> put_cleanup_io_volume(volume)

    result =
      case retention_actual_tasks_for_volume(opts, volume) do
        tasks when is_list(tasks) ->
          cleanup_storage_native_retention_tasks(volume, camera_name, tasks, initial_result)

        :fallback ->
          {hour_dirs, initial_result} =
            retention_planner_hour_dirs(
              initial_result,
              volume,
              camera_name,
              base_dir,
              cutoff_ms,
              opts
            )

          cleanup_storage_hour_dirs(
            volume,
            camera_name,
            base_dir,
            hour_dirs,
            retention_ms,
            now_ms,
            initial_result,
            active_paths,
            event_archive_policy
          )
      end

    if Keyword.get(opts, :defer_delete_queue_flush?, false) do
      result
    else
      finalize_storage_volume_cleanup_result(volume, camera_name, result)
    end
  end

  defp finalize_storage_volume_cleanup_result(volume, camera_name, result) do
    result = flush_delete_queue_tasks(result)

    refresh_storage_preview_indexes(volume, camera_name, result)
  end

  defp cleanup_storage_hour_dirs(
         volume,
         camera_name,
         base_dir,
         hour_dirs,
         retention_ms,
         now_ms,
         initial_result,
         active_paths,
         event_archive_policy
       ) do
    if hour_dirs != [] do
      event_archive_policy =
        event_archive_policy_with_ranges(event_archive_policy, hour_dirs, volume, camera_name)

      Enum.reduce_while(hour_dirs, initial_result, fn hour_dir, result ->
        result =
          cleanup_storage_hour(
            volume,
            camera_name,
            base_dir,
            hour_dir,
            retention_ms,
            now_ms,
            result,
            active_paths,
            event_archive_policy
          )

        if cleanup_budget_exhausted?(result) do
          {:halt, result}
        else
          {:cont, result}
        end
      end)
    else
      initial_result
    end
  end

  defp retention_actual_tasks_for_volume(opts, volume) do
    if Keyword.has_key?(opts, :retention_actual_tasks_by_volume) do
      opts
      |> Keyword.get(:retention_actual_tasks_by_volume, %{})
      |> Map.get(volume_id(volume), [])
    else
      :fallback
    end
  end

  defp cleanup_storage_native_retention_tasks(volume, _camera_name, tasks, result)
       when is_list(tasks) do
    result =
      Enum.reduce_while(tasks, result, fn task, result ->
        result = enqueue_native_retention_task(volume, task, result)

        if cleanup_budget_exhausted?(result) do
          {:halt, result}
        else
          {:cont, result}
        end
      end)

    clear_preview_delete_context(result)
  end

  defp enqueue_native_retention_task(volume, %{type: :dir} = task, result) do
    cond do
      result.expired_dirs_left <= 0 ->
        result

      path_delete_blocked?(task) ->
        increment_result(result, :path_delete_block_skips, 1)

      take_retention_directory_delete_queue_budget(result) == :exhausted ->
        increment_result(result, :directory_enqueue_limited, 1)

      true ->
        bytes = delete_queue_task_bytes(task)

        result =
          %{
            result
            | deleted?: true,
              deleted_dir_count: result.deleted_dir_count + 1,
              deleted_bytes: result.deleted_bytes + bytes,
              expired_dirs_left: result.expired_dirs_left - 1
          }
          |> increment_result(:dir_rm_count, 1)
          |> maybe_increment_unknown_native_dir(task)
          |> maybe_put_pending_native_hour_key(task)

        buffer_delete_queue_task(result, ensure_native_task_volume(task, volume))
    end
  end

  defp enqueue_native_retention_task(volume, %{type: :file, path: path} = task, result)
       when is_binary(path) do
    cond do
      result.expired_files_left <= 0 ->
        result

      path_delete_blocked?(task) ->
        increment_result(result, :path_delete_block_skips, 1)

      true ->
        bytes = delete_queue_task_bytes(task)
        hour_key = Map.get(task, :hour_key)
        hour_path = Map.get(task, :hour_path)
        segment_id = Map.get(task, :segment_id) || Path.basename(path)

        result =
          result
          |> maybe_count_native_known_file_bytes(bytes)
          |> Map.put(:deleted?, true)
          |> Map.update!(:expired_files_left, &(&1 - 1))
          |> Map.update!(:deleted_file_count, &(&1 + 1))
          |> Map.update!(:deleted_bytes, &(&1 + bytes))
          |> Map.update!(:deleted_segment_paths, &MapSet.put(&1, path))
          |> increment_result(:file_rm_count, 1)
          |> maybe_mark_native_changed_hour(hour_key)
          |> buffer_delete_queue_task(ensure_native_task_volume(task, volume))

        result =
          if is_binary(hour_path) do
            result = ensure_native_preview_delete_context(result, volume, task)
            delete_adjacent_previews(hour_path, segment_id, result)
          else
            result
          end

        result
    end
  end

  defp enqueue_native_retention_task(_volume, _task, result), do: result

  defp ensure_native_task_volume(task, %Volume{} = volume) do
    Map.put_new(task, :volume_id, volume.id)
  end

  defp maybe_increment_unknown_native_dir(result, %{bytes: :unknown}) do
    increment_result(result, :deleted_bytes_unknown_dirs, 1)
  end

  defp maybe_increment_unknown_native_dir(result, _task), do: result

  defp maybe_put_pending_native_hour_key(result, %{hour_key: hour_key})
       when is_binary(hour_key) do
    Map.update!(result, :pending_hour_keys, &MapSet.put(&1, hour_key))
  end

  defp maybe_put_pending_native_hour_key(result, _task), do: result

  defp maybe_count_native_known_file_bytes(result, bytes) when is_integer(bytes) and bytes > 0 do
    increment_result(result, :file_stat_skipped_count, 1)
  end

  defp maybe_count_native_known_file_bytes(result, _bytes), do: result

  defp maybe_mark_native_changed_hour(result, hour_key) when is_binary(hour_key) do
    Map.update!(result, :changed_hour_keys, &MapSet.put(&1, hour_key))
  end

  defp maybe_mark_native_changed_hour(result, _hour_key), do: result

  defp ensure_native_preview_delete_context(
         %{preview_delete_context: %{hour_path: hour_path}} = result,
         _volume,
         %{hour_path: hour_path}
       ) do
    result
  end

  defp ensure_native_preview_delete_context(result, volume, %{hour_path: hour_path} = task)
       when is_binary(hour_path) do
    result
    |> clear_preview_delete_context()
    |> put_preview_delete_context(
      volume,
      Map.get(task, :camera),
      Map.get(task, :hour_key),
      hour_path
    )
  end

  defp ensure_native_preview_delete_context(result, volume, hour_path)
       when is_binary(hour_path) do
    result
    |> clear_preview_delete_context()
    |> put_preview_delete_context(volume, hour_path)
  end

  defp refresh_storage_preview_indexes(_volume, _camera_name, %{deleted?: false} = result) do
    result
  end

  defp refresh_storage_preview_indexes(volume, camera_name, result) do
    changed_hour_keys =
      result.changed_hour_keys
      |> MapSet.difference(result.deleted_hour_keys)
      |> MapSet.to_list()
      |> Enum.sort()

    deleted_hour_keys =
      result.deleted_hour_keys
      |> MapSet.to_list()
      |> Enum.sort()

    case PreviewActualIndex.enqueue_retention_cleanup(
           volume,
           camera_name,
           changed_hour_keys,
           deleted_hour_keys,
           compression_level: 0
         ) do
      :ok ->
        result

      {:error, reason} ->
        put_preview_index_error_result(reason, result)
    end
  end

  defp put_preview_index_error_result(reason, result) do
    result
    |> increment_result(:index_write_errors, 1)
    |> increment_result(:edquot_errors, if(edquot_reason?(reason), do: 1, else: 0))
  end

  defp event_archive_retention_policy(
         %Camera{event_archive_retention_enabled: true} = camera,
         now_ms,
         retention_ms
       )
       when is_integer(retention_ms) and retention_ms > 0 do
    case LicenseGuard.require_feature(@event_archive_retention_feature) do
      :ok ->
        cutoff_ms = max(now_ms - retention_ms, 0)
        max_age_ms = retention_duration_ms(camera.event_archive_max_age)
        max_duration_ms = retention_duration_ms(camera.event_archive_max_duration)

        from_ms =
          case max_age_ms do
            value when is_integer(value) and value >= 0 -> max(cutoff_ms - value, 0)
            _other -> 0
          end

        %{
          enabled?: true,
          from_ms: from_ms,
          cutoff_ms: cutoff_ms,
          max_duration_ms: max_duration_ms,
          max_bytes: camera.event_archive_max_bytes
        }

      {:error, _reason} ->
        %{enabled?: false}
    end
  end

  defp event_archive_retention_policy(_camera, _now_ms, _retention_ms) do
    %{enabled?: false}
  end

  defp retention_duration_ms(value) do
    case RetentionDuration.to_days(value) do
      days when is_number(days) and days >= 0 -> trunc(days * @day_ms)
      _other -> nil
    end
  end

  defp event_archive_policy_with_ranges(
         %{enabled?: true} = policy,
         hour_dirs,
         _volume,
         camera_name
       )
       when is_list(hour_dirs) do
    ranges =
      hour_dirs
      |> event_archive_ranges_from_motion_store(policy, camera_name)
      |> event_archive_apply_budgets(policy)

    Map.put(policy, :ranges_by_hour_path, Enum.group_by(ranges, & &1.hour_path))
  end

  defp event_archive_policy_with_ranges(policy, _hour_dirs, _volume, _camera_name), do: policy

  defp event_archive_ranges_from_motion_store(hour_dirs, %{enabled?: true} = policy, camera_name)
       when is_list(hour_dirs) and is_binary(camera_name) do
    ranges_by_hour =
      MotionEventRangeStore.ranges_by_hour(camera_name, policy.from_ms, policy.cutoff_ms)

    if map_size(ranges_by_hour) == 0 do
      []
    else
      Enum.flat_map(hour_dirs, fn
        %{hour_key: hour_key, path: hour_path} = hour_dir
        when is_binary(hour_key) and is_binary(hour_path) ->
          ranges_by_hour
          |> Map.get(hour_key, [])
          |> event_archive_ranges_for_policy_window(policy)
          |> Enum.map(fn range ->
            range
            |> Map.put(:hour_path, hour_path)
            |> Map.put(:bytes, event_archive_hour_dir_bytes(hour_dir))
          end)

        _hour_dir ->
          []
      end)
    end
  end

  defp event_archive_ranges_from_motion_store(_hour_dirs, _policy, _camera_name), do: []

  defp event_archive_hour_dir_bytes(%{metadata: %{bytes: bytes}}) when is_integer(bytes),
    do: bytes

  defp event_archive_hour_dir_bytes(_hour_dir), do: nil

  defp event_archive_apply_budgets(ranges, %{
         max_duration_ms: max_duration_ms,
         max_bytes: max_bytes
       }) do
    ranges
    |> Enum.sort_by(& &1.to_ms, :desc)
    |> Enum.reduce({[], 0, 0}, fn range, {kept, used_ms, used_bytes} ->
      duration_ms = max(range.to_ms - range.from_ms, 0)
      bytes = Map.get(range, :bytes)

      cond do
        duration_ms <= 0 ->
          {kept, used_ms, used_bytes}

        is_integer(max_duration_ms) and max_duration_ms <= used_ms ->
          {kept, used_ms, used_bytes}

        is_integer(max_duration_ms) and used_ms + duration_ms > max_duration_ms ->
          {kept, used_ms, used_bytes}

        is_integer(max_bytes) and max_bytes <= used_bytes ->
          {kept, used_ms, used_bytes}

        is_integer(max_bytes) and is_integer(bytes) and used_bytes + bytes > max_bytes ->
          {kept, used_ms, used_bytes}

        true ->
          used_bytes = if is_integer(bytes), do: used_bytes + bytes, else: used_bytes
          {[range | kept], used_ms + duration_ms, used_bytes}
      end
    end)
    |> elem(0)
    |> Enum.sort_by(&{&1.hour_path, &1.from_ms})
  end

  defp event_archive_hour_protected?(%{enabled?: true} = policy, from_ms, to_ms)
       when is_integer(from_ms) and is_integer(to_ms) do
    policy
    |> Map.get(:ranges_by_hour_path, %{})
    |> Map.values()
    |> List.flatten()
    |> Enum.any?(&event_archive_intersects?(&1, from_ms, to_ms))
  end

  defp event_archive_hour_protected?(_policy, _from_ms, _to_ms), do: false

  defp event_archive_segment_protected?(
         %{enabled?: true},
         event_ranges,
         segment_unix_ms,
         segment_duration_ms
       )
       when is_integer(segment_unix_ms) do
    segment_to_ms = segment_unix_ms + max(segment_duration_ms || 1, 1)
    Enum.any?(event_ranges, &event_archive_intersects?(&1, segment_unix_ms, segment_to_ms))
  end

  defp event_archive_segment_protected?(
         _policy,
         _event_ranges,
         _segment_unix_ms,
         _segment_duration_ms
       ),
       do: false

  defp event_archive_ranges_for_hour(%{enabled?: true} = policy, hour_path) do
    policy
    |> Map.get(:ranges_by_hour_path, %{})
    |> Map.get(hour_path, [])
  end

  defp event_archive_ranges_for_hour(_policy, _hour_path), do: []

  defp event_archive_ranges_for_policy_window(ranges, %{enabled?: true} = policy) do
    ranges
    |> normalize_event_archive_ranges()
    |> Enum.map(fn range ->
      %{
        from_ms: max(range.from_ms - @event_archive_padding_ms, policy.from_ms),
        to_ms: min(range.to_ms + @event_archive_padding_ms, policy.cutoff_ms)
      }
    end)
    |> Enum.filter(&(&1.to_ms > &1.from_ms))
  end

  defp event_archive_ranges_for_policy_window(_ranges, _policy), do: []

  defp normalize_event_archive_ranges(ranges) when is_list(ranges) do
    Enum.flat_map(ranges, fn
      %{from_unix_ms: from_ms, to_unix_ms: to_ms}
      when is_integer(from_ms) and is_integer(to_ms) and to_ms > from_ms ->
        [%{from_ms: from_ms, to_ms: to_ms}]

      %{"fromUnixMs" => from_ms, "toUnixMs" => to_ms}
      when is_integer(from_ms) and is_integer(to_ms) and to_ms > from_ms ->
        [%{from_ms: from_ms, to_ms: to_ms}]

      %{from_ms: from_ms, to_ms: to_ms}
      when is_integer(from_ms) and is_integer(to_ms) and to_ms > from_ms ->
        [%{from_ms: from_ms, to_ms: to_ms}]

      _other ->
        []
    end)
  end

  defp normalize_event_archive_ranges(_ranges), do: []

  defp event_archive_intersects?(%{from_ms: from_ms, to_ms: to_ms}, left_ms, right_ms) do
    from_ms < right_ms and to_ms > left_ms
  end

  defp retention_catalogs_by_volume(_volumes, _opts), do: %{}

  defp do_warm_retention_catalog_cache(%Config{} = config, opts, started_at_ms) do
    camera_ttl_ms = retention_catalog_camera_cache_ttl_ms()

    volumes =
      config
      |> Config.storage_volumes()
      |> Enum.filter(&Map.get(&1, :enabled, true))

    loaded_volumes =
      Enum.map(volumes, &warm_retention_catalog_volume(&1, camera_ttl_ms))

    {volume_ok, volume_errors, camera_targets} =
      Enum.reduce(loaded_volumes, {0, 0, []}, fn
        {:ok, volume, catalog, cameras}, {ok, errors, targets} ->
          camera_targets =
            Enum.reduce(cameras, targets, fn {camera_name, summary}, acc ->
              [{volume, catalog, camera_name, summary} | acc]
            end)

          {ok + 1, errors, camera_targets}

        {:error, _volume, _reason}, {ok, errors, targets} ->
          {ok, errors + 1, targets}
      end)

    camera_targets =
      camera_targets
      |> Enum.reverse()
      |> filter_warm_retention_catalog_targets(config)
      |> maybe_order_warm_retention_catalog_targets(config, opts)

    camera_report =
      if camera_ttl_ms <= 0 do
        %{
          cameras: length(camera_targets),
          loadedCameras: 0,
          skippedCameras: length(camera_targets),
          failedCameras: 0,
          hours: 0
        }
      else
        warm_retention_catalog_cameras(
          camera_targets,
          max_concurrency: Keyword.get(opts, :max_concurrency, 4),
          timeout_ms: Keyword.get(opts, :timeout_ms, 0)
        )
      end

    %{
      enabled: true,
      volumes: volume_ok,
      volumeErrors: volume_errors,
      cameras: camera_report.cameras,
      loadedCameras: camera_report.loadedCameras,
      skippedCameras: camera_report.skippedCameras,
      failedCameras: camera_report.failedCameras,
      hours: camera_report.hours,
      elapsedMs: elapsed_millisecond_clock_ms(started_at_ms)
    }
  end

  defp maybe_order_warm_retention_catalog_targets(targets, %Config{} = config, opts) do
    if Keyword.has_key?(opts, :camera_cursor) or Keyword.has_key?(opts, :max_unique_cameras) or
         Keyword.has_key?(opts, :skip_unique_cameras) do
      order_warm_retention_catalog_targets(targets, config, opts)
    else
      targets
    end
  end

  defp order_warm_retention_catalog_targets(targets, %Config{cameras: cameras}, opts)
       when is_list(targets) and is_list(cameras) do
    camera_names =
      cameras
      |> archive_retention_cameras()
      |> Enum.map(& &1.name)
      |> Enum.filter(&is_binary/1)

    total = length(camera_names)

    if total == 0 do
      targets
    else
      cursor =
        opts
        |> Keyword.get(:camera_cursor, 0)
        |> normalize_warmup_cursor(total)

      skip =
        opts
        |> Keyword.get(:skip_unique_cameras, 0)
        |> normalize_non_negative_int(0)

      rotated_names = Enum.drop(camera_names, cursor) ++ Enum.take(camera_names, cursor)

      selected_names =
        rotated_names
        |> Enum.drop(skip)
        |> maybe_take_unique_cameras(Keyword.get(opts, :max_unique_cameras))

      ranks =
        selected_names
        |> Enum.with_index()
        |> Map.new()

      targets
      |> Enum.filter(fn {_volume, _catalog, camera_name, _summary} ->
        Map.has_key?(ranks, camera_name)
      end)
      |> Enum.sort_by(fn {volume, _catalog, camera_name, _summary} ->
        {Map.get(ranks, camera_name, total), warmup_volume_id(volume)}
      end)
    end
  end

  defp order_warm_retention_catalog_targets(targets, _config, _opts), do: targets

  defp filter_warm_retention_catalog_targets(targets, %Config{cameras: cameras})
       when is_list(targets) and is_list(cameras) do
    names =
      cameras
      |> archive_retention_cameras()
      |> Enum.map(& &1.name)
      |> MapSet.new()

    Enum.filter(targets, fn {_volume, _catalog, camera_name, _summary} ->
      MapSet.member?(names, camera_name)
    end)
  end

  defp filter_warm_retention_catalog_targets(targets, _config), do: targets

  defp maybe_take_unique_cameras(camera_names, max_unique)
       when is_integer(max_unique) and max_unique >= 0 do
    Enum.take(camera_names, max_unique)
  end

  defp maybe_take_unique_cameras(camera_names, _max_unique), do: camera_names

  defp normalize_warmup_cursor(cursor, total)
       when is_integer(cursor) and is_integer(total) and total > 0 do
    cursor
    |> max(0)
    |> min(total - 1)
  end

  defp normalize_warmup_cursor(_cursor, _total), do: 0

  defp normalize_non_negative_int(value, _default) when is_integer(value) and value >= 0,
    do: value

  defp normalize_non_negative_int(_value, default), do: default

  defp warmup_volume_id(%{id: id}) when is_binary(id), do: id
  defp warmup_volume_id(%{name: name}) when is_binary(name), do: name
  defp warmup_volume_id(%{root: root}) when is_binary(root), do: root
  defp warmup_volume_id(_volume), do: ""

  defp warm_retention_catalog_volume(volume, camera_ttl_ms) do
    case load_retention_catalog(volume, camera_ttl_ms) do
      {:ok, catalog, cameras} when is_map(cameras) ->
        {:ok, volume, catalog, cameras}

      :error ->
        {:error, volume, :volume_index_unavailable}
    end
  rescue
    error -> {:error, volume, Exception.message(error)}
  catch
    kind, reason -> {:error, volume, {kind, reason}}
  end

  defp warm_retention_catalog_cameras([], _opts) do
    %{cameras: 0, loadedCameras: 0, skippedCameras: 0, failedCameras: 0, hours: 0}
  end

  defp warm_retention_catalog_cameras(targets, opts) when is_list(targets) do
    concurrency =
      opts
      |> Keyword.get(:max_concurrency, 4)
      |> normalize_positive_int(4)

    timeout =
      case Keyword.get(opts, :timeout_ms, 0) do
        value when is_integer(value) and value > 0 -> value
        _other -> :infinity
      end

    targets
    |> Task.async_stream(&warm_retention_catalog_camera/1,
      max_concurrency: concurrency,
      timeout: timeout,
      on_timeout: :kill_task,
      ordered: false
    )
    |> Enum.reduce(
      %{
        cameras: length(targets),
        loadedCameras: 0,
        skippedCameras: 0,
        failedCameras: 0,
        hours: 0
      },
      fn
        {:ok, {:ok, hour_count}}, report ->
          %{
            report
            | loadedCameras: report.loadedCameras + 1,
              hours: report.hours + hour_count
          }

        {:ok, :missing}, report ->
          %{report | failedCameras: report.failedCameras + 1}

        {:exit, _reason}, report ->
          %{report | failedCameras: report.failedCameras + 1}
      end
    )
  end

  defp warm_retention_catalog_camera({volume, catalog, camera_name, summary}) do
    hour_keys = retention_catalog_summary_edge_hour_keys(summary)

    if hour_keys == [] do
      {:ok, 0}
    else
      case load_retention_catalog_camera_workset_hours(
             catalog,
             volume,
             camera_name,
             MapSet.new(),
             hour_keys: hour_keys,
             cache_ttl_ms: retention_catalog_edge_cache_ttl_ms()
           ) do
        hours when is_map(hours) -> {:ok, map_size(hours)}
        _other -> :missing
      end
    end
  rescue
    _error -> :missing
  catch
    _kind, _reason -> :missing
  end

  defp retention_catalog_summary_edge_hour_keys(summary) when is_map(summary) do
    range_edges =
      summary
      |> Map.get(:ranges, [])
      |> List.wrap()
      |> Enum.flat_map(fn
        %{from_unix_ms: from_unix_ms, to_unix_ms: to_unix_ms} ->
          [from_unix_ms, to_unix_ms]

        %{from_unix: from_unix, to_unix: to_unix} ->
          [legacy_second_unix_to_ms(from_unix), legacy_second_unix_to_ms(to_unix)]

        _other ->
          []
      end)

    [
      Map.get(summary, :from_unix_ms),
      Map.get(summary, :to_unix_ms),
      Map.get(summary, :latest_segment_unix_ms),
      legacy_second_unix_to_ms(Map.get(summary, :from_unix)),
      legacy_second_unix_to_ms(Map.get(summary, :to_unix))
      | range_edges
    ]
    |> Enum.map(&retention_catalog_hour_key_from_unix_ms/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp retention_catalog_summary_edge_hour_keys(_summary), do: []

  defp legacy_second_unix_to_ms(value) when is_integer(value) and value >= 0, do: value * 1_000
  defp legacy_second_unix_to_ms(_value), do: nil

  defp retention_catalog_hour_key_from_unix_ms(unix_ms)
       when is_integer(unix_ms) and unix_ms >= 0 do
    with {:ok, relative} <- StorageLayout.archive_fmp4_relative_for_unix_ms(unix_ms),
         hour_key <- Path.dirname(relative),
         true <- StorageLayout.valid_hour_key?(hour_key) do
      hour_key
    else
      _other -> nil
    end
  end

  defp retention_catalog_hour_key_from_unix_ms(_unix_ms), do: nil

  defp retention_catalog_lookup_enabled?(opts) do
    case Keyword.get(opts, :retention_catalog_lookup_enabled) do
      value when is_boolean(value) ->
        value

      _other ->
        RuntimeEnv.app_env_bool(
          :retention_catalog_lookup_enabled,
          @default_retention_catalog_lookup_enabled
        )
    end
  end

  defp retention_filesystem_fallback_enabled?(opts) do
    case Keyword.get(opts, :retention_filesystem_fallback_enabled) do
      value when is_boolean(value) ->
        value

      _other ->
        @default_retention_filesystem_fallback_enabled
    end
  end

  defp put_retention_directory_delete_queue_budget(opts, storage_volumes) do
    if Keyword.has_key?(opts, :retention_directory_delete_queue_budget) do
      opts
    else
      Keyword.put(
        opts,
        :retention_directory_delete_queue_budget,
        new_retention_directory_delete_queue_budget(storage_volumes)
      )
    end
  end

  defp new_retention_directory_delete_queue_budget(storage_volumes) do
    limit =
      RuntimeEnv.app_env_int(
        :retention_directory_delete_queue_limit,
        @default_retention_directory_delete_queue_limit,
        0
      )

    if limit > 0 do
      volume_ids =
        storage_volumes
        |> List.wrap()
        |> Enum.map(&volume_id/1)
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()

      per_volume_limit = div(limit + max(length(volume_ids), 1) - 1, max(length(volume_ids), 1))

      %{
        global: new_atomic_budget(limit),
        per_volume:
          Map.new(volume_ids, fn volume_id -> {volume_id, new_atomic_budget(per_volume_limit)} end)
      }
    else
      :unlimited
    end
  end

  defp new_atomic_budget(limit) do
    budget = :atomics.new(1, [])
    :atomics.put(budget, 1, limit)
    budget
  end

  defp fair_retention_storage_volumes(storage_volumes, camera_name)
       when is_list(storage_volumes) and is_binary(camera_name) do
    rotate_list(storage_volumes, :erlang.phash2(camera_name, length(storage_volumes)))
  end

  defp fair_retention_storage_volumes(storage_volumes, _camera_name), do: storage_volumes

  defp rotate_list([], _offset), do: []

  defp rotate_list(list, offset) when is_list(list) and is_integer(offset) do
    count = length(list)
    offset = rem(max(offset, 0), count)
    {left, right} = Enum.split(list, offset)
    right ++ left
  end

  defp retention_delete_mode(opts) do
    case Keyword.get(opts, :retention_delete_mode) do
      :async -> :async
      :sync -> :sync
      _other -> :async
    end
  end

  defp cached_retention_catalog(volume, _now_ms, ttl_ms, camera_ttl_ms) when ttl_ms <= 0 do
    retention_catalog(volume, camera_ttl_ms)
  end

  defp cached_retention_catalog(volume, now_ms, ttl_ms, camera_ttl_ms) do
    key = retention_catalog_change_key(volume)
    table = ensure_retention_catalog_cache_table()

    case :ets.lookup(table, retention_catalog_meta_key(key)) do
      [{_meta_key, cached_at_ms}] when now_ms - cached_at_ms <= ttl_ms ->
        enforce_retention_catalog_cache_limit(table, now_ms, camera_ttl_ms)
        {:ok, retention_catalog_handle(key, volume, camera_ttl_ms)}

      _other ->
        if retention_catalog_has_camera_worksets?(table, key) do
          enforce_retention_catalog_cache_limit(table, now_ms, camera_ttl_ms)
          :ets.insert(table, {retention_catalog_meta_key(key), now_ms})
          {:ok, retention_catalog_handle(key, volume, camera_ttl_ms)}
        else
          retention_catalog(volume, camera_ttl_ms)
        end
    end
  end

  defp retention_catalog_handle(key, volume, camera_ttl_ms) do
    %{cache_key: key, volume: volume, camera_cache_ttl_ms: camera_ttl_ms}
  end

  defp retention_catalog_cache_active?(table, key) do
    case :ets.lookup(table, retention_catalog_meta_key(key)) do
      [{_meta_key, _cached_at_ms}] -> true
      _other -> retention_catalog_has_camera_worksets?(table, key)
    end
  end

  defp retention_catalog_meta_key(key), do: {:meta, key}
  defp retention_catalog_camera_key(key, camera_name), do: {:camera, key, camera_name}

  defp retention_catalog_changed_hours_key(key, camera_name),
    do: {:changed_hours, key, camera_name}

  defp retention_catalog_hour_key(key, camera_name, hour_key),
    do: {:hour, key, camera_name, hour_key}

  defp retention_catalog_known_camera_key(key, camera_name), do: {:known_camera, key, camera_name}

  defp retention_catalog_deleted_hours_key(key, camera_name),
    do: {:deleted_hours, key, camera_name}

  defp update_retention_catalog_cache(%{volume: volume} = change, hour_updates)
       when is_list(hour_updates) do
    case :ets.whereis(@retention_catalog_cache_table) do
      :undefined ->
        :ok

      table ->
        key = retention_catalog_change_key(volume)
        now_ms = System.monotonic_time(:millisecond)
        camera_ttl_ms = retention_catalog_camera_cache_ttl_ms()
        edge_workset_ttl_ms = retention_catalog_edge_workset_ttl_ms(camera_ttl_ms)

        case :ets.lookup(table, retention_catalog_meta_key(key)) do
          [{_meta_key, _cached_at_ms}] ->
            enforce_retention_catalog_cache_limit(table, now_ms, camera_ttl_ms)

            apply_retention_catalog_cache_deletes(
              table,
              key,
              change.deletes_by_camera,
              now_ms,
              camera_ttl_ms
            )

            apply_retention_catalog_cache_upserts(
              table,
              key,
              volume,
              hour_updates,
              now_ms,
              camera_ttl_ms,
              edge_workset_ttl_ms
            )

            :ets.insert(
              table,
              {retention_catalog_meta_key(key), now_ms}
            )

          _other ->
            :ok
        end
    end
  end

  defp apply_retention_catalog_cache_deletes(table, key, deletes_by_camera, now_ms, camera_ttl_ms)
       when is_map(deletes_by_camera) do
    Enum.each(deletes_by_camera, fn {camera_name, hour_keys} ->
      hour_key_list =
        hour_keys
        |> normalize_retention_catalog_hour_keys()
        |> Enum.filter(&is_binary/1)

      deleted_hours_key = retention_catalog_deleted_hours_key(key, camera_name)

      put_retention_catalog_deleted_hours(
        table,
        deleted_hours_key,
        hour_key_list,
        now_ms,
        camera_ttl_ms
      )

      update_retention_catalog_camera_workset_deletes(
        table,
        retention_catalog_camera_key(key, camera_name),
        hour_key_list,
        now_ms,
        camera_ttl_ms
      )

      drop_retention_catalog_changed_hours(
        table,
        retention_catalog_changed_hours_key(key, camera_name),
        hour_key_list,
        now_ms
      )

      Enum.each(hour_key_list, fn hour_key ->
        :ets.delete(table, retention_catalog_hour_key(key, camera_name, hour_key))
      end)
    end)
  end

  defp apply_retention_catalog_cache_upserts(
         table,
         key,
         volume,
         hour_updates,
         now_ms,
         camera_ttl_ms,
         edge_workset_ttl_ms
       )
       when is_list(hour_updates) do
    Enum.each(hour_updates, fn
      %{camera: camera_name, hour_key: hour_key} = update
      when is_binary(camera_name) and is_binary(hour_key) ->
        case retention_catalog_cache_placement(volume, update) do
          {:ok, placement} ->
            known_camera_key = retention_catalog_known_camera_key(key, camera_name)

            put_retention_catalog_known_summary(table, known_camera_key, true)

            update_retention_catalog_camera_workset_upsert(
              table,
              retention_catalog_camera_key(key, camera_name),
              hour_key,
              placement,
              now_ms,
              edge_workset_ttl_ms
            )

            put_retention_catalog_changed_hour(
              table,
              retention_catalog_changed_hours_key(key, camera_name),
              hour_key,
              placement,
              now_ms,
              camera_ttl_ms
            )

          :missing_generation ->
            increment_retention_catalog_cache_counter(:placement_missing_generation_rejected)
        end

      _other ->
        :ok
    end)
  end

  defp normalize_retention_catalog_hour_keys(%MapSet{} = hour_keys), do: MapSet.to_list(hour_keys)
  defp normalize_retention_catalog_hour_keys(hour_keys) when is_list(hour_keys), do: hour_keys
  defp normalize_retention_catalog_hour_keys(hour_key) when is_binary(hour_key), do: [hour_key]
  defp normalize_retention_catalog_hour_keys(_other), do: []

  defp retention_catalog_cache_placement(volume, %{
         hour_key: hour_key,
         hour_path: hour_path,
         hour_index: hour_index
       }) do
    summary = Map.get(hour_index, :summary, %{})
    generation = Map.get(hour_index, :generation)

    if is_integer(generation) do
      {:ok,
       %{
         hour_key: hour_key,
         hour_path: retention_catalog_cache_hour_path(volume, hour_path),
         index_file:
           HourIndex.filename(hour_index_writer_id: HourIndex.writer_id_for_volume(volume)),
         from_unix_ms: Map.get(summary, :from_unix_ms),
         to_unix_ms: Map.get(summary, :to_unix_ms),
         segment_count: Map.get(summary, :count, 0),
         bytes: Map.get(summary, :bytes),
         latest_segment_unix_ms: Map.get(summary, :to_unix_ms),
         generation: generation,
         status: :online,
         retention_pending: false,
         fingerprint: Map.get(hour_index, :folder_fingerprint),
         summary: summary
       }
       |> drop_nil_map_values()}
    else
      :missing_generation
    end
  end

  defp drop_nil_map_values(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp retention_catalog_cache_hour_path(%{root: root}, hour_path)
       when is_binary(root) and is_binary(hour_path) do
    Path.relative_to(hour_path, root)
  end

  defp retention_catalog_cache_hour_path(_volume, hour_path), do: hour_path

  def clear_retention_catalog_cache(volume) do
    case :ets.whereis(@retention_catalog_cache_table) do
      :undefined -> :ok
      table -> clear_retention_catalog_cache(table, retention_catalog_change_key(volume), true)
    end
  end

  defp enqueue_catalog_repair(volume, camera_name, reason) do
    case Application.get_env(:sesame_dvr, :storage_catalog_repair_enqueue_fun) do
      fun when is_function(fun, 3) ->
        fun.(volume, camera_name, reason: reason)

      _other ->
        CatalogRepairQueue.enqueue(volume, camera_name, reason: reason)
    end
  end

  defp ensure_retention_catalog_cache_table do
    case :ets.whereis(@retention_catalog_cache_table) do
      :undefined ->
        try do
          :ets.new(@retention_catalog_cache_table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> @retention_catalog_cache_table
        end

      table ->
        table
    end
  end

  defp retention_catalog_cache_ttl_ms do
    RuntimeEnv.app_env_int(
      :retention_catalog_cache_ttl_ms,
      @default_retention_catalog_cache_ttl_ms,
      0
    )
  end

  defp retention_catalog_camera_cache_ttl_ms do
    RuntimeEnv.app_env_int(
      :retention_catalog_camera_cache_ttl_ms,
      @default_retention_catalog_camera_cache_ttl_ms,
      0
    )
  end

  defp retention_catalog_edge_workset_ttl_ms(camera_ttl_ms)
       when is_integer(camera_ttl_ms) and camera_ttl_ms > 0 do
    retention_catalog_edge_cache_ttl_ms()
  end

  defp retention_catalog_edge_workset_ttl_ms(_camera_ttl_ms), do: 0

  defp retention_catalog_edge_cache_ttl_ms do
    now_ms = System.system_time(:millisecond)

    ttl_ms =
      cutoff_hour_end_ms(now_ms) - now_ms + @retention_catalog_materialization_grace_ms

    max(ttl_ms, @retention_catalog_materialization_grace_ms)
  end

  defp retention_catalog_cache_max_bytes do
    configured_non_negative_int(
      :retention_catalog_cache_max_bytes,
      @default_retention_catalog_cache_max_bytes
    )
  end

  defp retention_catalog_cache_prune_batch do
    configured_positive_int(
      :retention_catalog_cache_prune_batch,
      @default_retention_catalog_cache_prune_batch
    )
  end

  defp put_retention_catalog_known_summary(table, key, true) do
    case :ets.lookup(table, key) do
      [{^key, existing}] when is_map(existing) ->
        :ok

      _missing_or_unknown ->
        :ets.insert(table, {key, true})
        increment_retention_catalog_cache_counter(:known_summary_write)
    end
  end

  defp put_retention_catalog_known_summary(table, key, summary) do
    :ets.insert(table, {key, retention_catalog_known_summary(summary)})
    increment_retention_catalog_cache_counter(:known_summary_write)
  end

  defp retention_catalog_known_summary(summary) when is_map(summary) do
    summary
    |> Map.take([
      :from_unix_ms,
      :to_unix_ms,
      :latest_segment_unix_ms,
      :hour_count,
      :segment_count,
      :bytes,
      :retention_pending_count
    ])
    |> drop_nil_map_values()
  end

  defp retention_catalog_known_summary(_summary), do: true

  defp put_retention_catalog_changed_hour(
         _table,
         _changed_hours_key,
         _hour_key,
         _placement,
         _now_ms,
         ttl_ms
       )
       when ttl_ms <= 0,
       do: :ok

  defp put_retention_catalog_changed_hour(
         table,
         changed_hours_key,
         hour_key,
         placement,
         now_ms,
         ttl_ms
       )
       when is_binary(hour_key) and is_map(placement) do
    if retention_catalog_valid_placement_generation?(placement) do
      hours =
        table
        |> load_retention_catalog_changed_hour_entries(changed_hours_key)
        |> Map.put(hour_key, {now_ms, placement})

      put_retention_catalog_changed_hours(table, changed_hours_key, hours, now_ms)
      enforce_retention_catalog_cache_limit(table, now_ms, ttl_ms)
    else
      increment_retention_catalog_cache_counter(:changed_hour_missing_generation_rejected)
      :ok
    end
  end

  defp put_retention_catalog_changed_hour(
         _table,
         _changed_hours_key,
         _hour_key,
         _placement,
         _now_ms,
         _ttl_ms
       ),
       do: :ok

  defp put_retention_catalog_changed_hours(table, changed_hours_key, hours, now_ms)
       when is_map(hours) do
    if map_size(hours) == 0 do
      :ets.delete(table, changed_hours_key)
    else
      :ets.insert(table, {changed_hours_key, {:changed_hours, now_ms, hours}})
      increment_retention_catalog_cache_counter(:changed_hour_write)
    end
  end

  defp load_retention_catalog_changed_hour_entries(table, changed_hours_key) do
    case :ets.lookup(table, changed_hours_key) do
      [{^changed_hours_key, {:changed_hours, _updated_at_ms, hours}}] when is_map(hours) ->
        hours

      [{^changed_hours_key, {:changed_hours, hours}}] when is_map(hours) ->
        hours

      [{^changed_hours_key, _legacy_or_invalid}] ->
        :ets.delete(table, changed_hours_key)
        %{}

      _missing ->
        %{}
    end
  end

  defp put_retention_catalog_camera_workset(_table, _camera_key, _hours, _now_ms, ttl_ms)
       when ttl_ms <= 0 do
    :ok
  end

  defp put_retention_catalog_camera_workset(table, camera_key, hours, now_ms, ttl_ms)
       when is_map(hours) do
    if retention_catalog_valid_hours_generation?(hours) do
      :ets.insert(table, {camera_key, {:hours, now_ms, now_ms + ttl_ms, hours}})
      increment_retention_catalog_cache_counter(:camera_workset_write)
      enforce_retention_catalog_cache_limit(table, now_ms, ttl_ms)
    else
      increment_retention_catalog_cache_counter(:workset_missing_generation_rejected)
      :ok
    end
  end

  defp put_retention_catalog_negative_hours(_table, _camera_key, [], _now_ms), do: :ok

  defp put_retention_catalog_negative_hours(table, camera_key, hour_keys, now_ms)
       when is_list(hour_keys) do
    key = retention_catalog_negative_hours_key(camera_key)
    expires_at_ms = now_ms + @retention_catalog_negative_workset_ttl_ms

    negative_hours =
      table
      |> cached_retention_catalog_negative_hours(camera_key, now_ms)
      |> Map.merge(Map.new(hour_keys, &{&1, expires_at_ms}))

    if map_size(negative_hours) == 0 do
      :ets.delete(table, key)
    else
      :ets.insert(table, {key, {:negative_hours, now_ms, negative_hours}})
    end
  end

  defp clear_retention_catalog_negative_hours(_table, _camera_key, []), do: :ok

  defp clear_retention_catalog_negative_hours(table, camera_key, hour_keys)
       when is_list(hour_keys) do
    key = retention_catalog_negative_hours_key(camera_key)
    hour_keys = MapSet.new(hour_keys)

    case :ets.lookup(table, key) do
      [{^key, {:negative_hours, loaded_at_ms, hours}}] when is_map(hours) ->
        hours = Map.drop(hours, MapSet.to_list(hour_keys))

        if map_size(hours) == 0 do
          :ets.delete(table, key)
        else
          :ets.insert(table, {key, {:negative_hours, loaded_at_ms, hours}})
        end

      _missing ->
        :ok
    end
  end

  defp cached_retention_catalog_negative_hours(table, camera_key, now_ms) do
    key = retention_catalog_negative_hours_key(camera_key)

    case :ets.lookup(table, key) do
      [{^key, {:negative_hours, loaded_at_ms, hours}}]
      when is_integer(loaded_at_ms) and is_map(hours) ->
        {valid, expired?} =
          Enum.reduce(hours, {%{}, false}, fn
            {hour_key, expires_at_ms}, {acc, expired?}
            when is_binary(hour_key) and is_integer(expires_at_ms) ->
              if now_ms <= expires_at_ms do
                {Map.put(acc, hour_key, expires_at_ms), expired?}
              else
                {acc, true}
              end

            _invalid, {acc, _expired?} ->
              {acc, true}
          end)

        cond do
          map_size(valid) == 0 ->
            :ets.delete(table, key)
            %{}

          expired? ->
            :ets.insert(table, {key, {:negative_hours, loaded_at_ms, valid}})
            valid

          true ->
            valid
        end

      [{^key, _legacy_or_invalid}] ->
        :ets.delete(table, key)
        %{}

      _missing ->
        %{}
    end
  end

  defp retention_catalog_negative_hours_key({:camera, volume_id, camera_name}),
    do: {:negative_hours, volume_id, camera_name}

  defp mark_retention_catalog_pending_delete_hours(
         volume,
         camera_name,
         %{
           delete_mode: :async,
           delete_queue_flushed?: true,
           pending_hour_keys: pending_hour_keys
         }
       )
       when is_binary(camera_name) do
    if MapSet.size(pending_hour_keys) > 0 do
      table = ensure_retention_catalog_cache_table()
      key = retention_catalog_change_key(volume)
      camera_key = retention_catalog_camera_key(key, camera_name)
      now_ms = System.monotonic_time(:millisecond)
      camera_ttl_ms = retention_catalog_camera_cache_ttl_ms()

      case cached_retention_catalog_camera_workset(
             table,
             camera_key,
             now_ms,
             camera_ttl_ms,
             MapSet.new(),
             false
           ) do
        {:ok, hours} when is_map(hours) ->
          hours =
            Map.new(hours, fn {hour_key, placements} ->
              placements =
                if MapSet.member?(pending_hour_keys, hour_key) do
                  mark_retention_catalog_placements_delete_pending(placements)
                else
                  placements
                end

              {hour_key, placements}
            end)

          put_retention_catalog_camera_workset(table, camera_key, hours, now_ms, camera_ttl_ms)

        :expired ->
          :ets.delete(table, camera_key)

        :missing ->
          :ok
      end
    end
  end

  defp mark_retention_catalog_pending_delete_hours(_volume, _camera_name, _result), do: :ok

  defp mark_retention_catalog_placements_delete_pending(placements) do
    placements
    |> List.wrap()
    |> Enum.map(fn
      placement when is_map(placement) ->
        Map.put(placement, @retention_delete_queue_pending_key, true)

      other ->
        other
    end)
  end

  defp update_retention_catalog_camera_workset_deletes(
         _table,
         _camera_key,
         [],
         _now_ms,
         _ttl_ms
       ),
       do: :ok

  defp update_retention_catalog_camera_workset_deletes(
         table,
         camera_key,
         hour_keys,
         now_ms,
         ttl_ms
       )
       when is_list(hour_keys) do
    case cached_retention_catalog_camera_workset(
           table,
           camera_key,
           now_ms,
           ttl_ms,
           MapSet.new(),
           false
         ) do
      {:ok, hours} when is_map(hours) ->
        hours = Map.drop(hours, hour_keys)
        put_retention_catalog_camera_workset(table, camera_key, hours, now_ms, ttl_ms)

      :expired ->
        :ets.delete(table, camera_key)

      :missing ->
        :ok
    end
  end

  defp update_retention_catalog_camera_workset_upsert(
         table,
         camera_key,
         hour_key,
         placement,
         now_ms,
         ttl_ms
       )
       when is_binary(hour_key) and is_map(placement) do
    case cached_retention_catalog_camera_workset(
           table,
           camera_key,
           now_ms,
           ttl_ms,
           MapSet.new(),
           false
         ) do
      {:ok, hours} when is_map(hours) ->
        if retention_catalog_valid_placement_generation?(placement) do
          hours = Map.put(hours, hour_key, [placement])
          put_retention_catalog_camera_workset(table, camera_key, hours, now_ms, ttl_ms)
        else
          increment_retention_catalog_cache_counter(:workset_missing_generation_rejected)
          :ok
        end

      :expired ->
        :ets.delete(table, camera_key)

      :missing ->
        :ok
    end
  end

  defp update_retention_catalog_camera_workset_upsert(
         _table,
         _camera_key,
         _hour_key,
         _placement,
         _now_ms,
         _ttl_ms
       ),
       do: :ok

  defp put_retention_catalog_deleted_hours(_table, _deleted_hours_key, [], _now_ms, _ttl_ms),
    do: :ok

  defp put_retention_catalog_deleted_hours(table, deleted_hours_key, hour_keys, now_ms, ttl_ms)
       when is_list(hour_keys) do
    existing =
      case cached_retention_catalog_deleted_hours(table, deleted_hours_key, now_ms, ttl_ms) do
        {:ok, deleted} ->
          deleted

        :expired ->
          :ets.delete(table, deleted_hours_key)
          MapSet.new()

        :missing ->
          MapSet.new()
      end

    deleted =
      hour_keys
      |> Enum.filter(&is_binary/1)
      |> MapSet.new()
      |> MapSet.union(existing)

    if MapSet.size(deleted) == 0 do
      :ok
    else
      :ets.insert(
        table,
        {deleted_hours_key, {:deleted_hours, now_ms, MapSet.to_list(deleted)}}
      )

      increment_retention_catalog_cache_counter(:deleted_hours_write)
      enforce_retention_catalog_cache_limit(table, now_ms, ttl_ms)
    end
  end

  defp drop_retention_catalog_changed_hours(_table, _changed_hours_key, [], _now_ms),
    do: :ok

  defp drop_retention_catalog_changed_hours(table, changed_hours_key, hour_keys, now_ms)
       when is_list(hour_keys) do
    hours =
      table
      |> load_retention_catalog_changed_hour_entries(changed_hours_key)
      |> Map.drop(hour_keys)

    put_retention_catalog_changed_hours(table, changed_hours_key, hours, now_ms)
  end

  defp cached_retention_catalog_deleted_hours(table, deleted_hours_key, now_ms, ttl_ms) do
    case :ets.lookup(table, deleted_hours_key) do
      [{^deleted_hours_key, {:deleted_hours, loaded_at_ms, hour_keys}}]
      when is_integer(loaded_at_ms) and is_list(hour_keys) ->
        if ttl_ms > 0 and now_ms - loaded_at_ms <= ttl_ms do
          {:ok, hour_keys |> Enum.filter(&is_binary/1) |> MapSet.new()}
        else
          :expired
        end

      _missing ->
        :missing
    end
  end

  defp cached_retention_catalog_camera_workset(
         table,
         camera_key,
         now_ms,
         ttl_ms,
         deleted_hour_keys,
         count? \\ true
       )

  defp cached_retention_catalog_camera_workset(
         _table,
         _camera_key,
         _now_ms,
         ttl_ms,
         _deleted,
         _count?
       )
       when ttl_ms <= 0 do
    :missing
  end

  defp cached_retention_catalog_camera_workset(
         table,
         camera_key,
         now_ms,
         ttl_ms,
         deleted_hour_keys,
         count?
       ) do
    case :ets.lookup(table, camera_key) do
      [{^camera_key, {:hours, loaded_at_ms, expires_at_ms, hours}}]
      when is_integer(loaded_at_ms) and is_integer(expires_at_ms) and is_map(hours) ->
        if now_ms <= expires_at_ms do
          hours = Map.drop(hours, MapSet.to_list(deleted_hour_keys))

          if retention_catalog_valid_hours_generation?(hours) do
            count_retention_catalog_workset_hit(hours, count?)
            {:ok, hours}
          else
            :ets.delete(table, camera_key)
            increment_retention_catalog_cache_counter(:workset_missing_generation_rejected)
            count_retention_catalog_workset_miss(count?)
            :missing
          end
        else
          count_retention_catalog_workset_expired(count?)
          :expired
        end

      [{^camera_key, {:hours, loaded_at_ms, hours}}]
      when is_integer(loaded_at_ms) and is_map(hours) ->
        if now_ms - loaded_at_ms <= ttl_ms do
          hours = Map.drop(hours, MapSet.to_list(deleted_hour_keys))

          if retention_catalog_valid_hours_generation?(hours) do
            count_retention_catalog_workset_hit(hours, count?)
            {:ok, hours}
          else
            :ets.delete(table, camera_key)
            increment_retention_catalog_cache_counter(:workset_missing_generation_rejected)
            count_retention_catalog_workset_miss(count?)
            :missing
          end
        else
          count_retention_catalog_workset_expired(count?)
          :expired
        end

      [{^camera_key, _legacy_or_invalid}] ->
        count_retention_catalog_workset_expired(count?)
        :expired

      _missing ->
        count_retention_catalog_workset_miss(count?)
        :missing
    end
  end

  defp stale_retention_catalog_camera_workset(table, camera_key, deleted_hour_keys) do
    case :ets.lookup(table, camera_key) do
      [{^camera_key, {:hours, _loaded_at_ms, _expires_at_ms, hours}}] when is_map(hours) ->
        stale_retention_catalog_camera_workset_hours(table, camera_key, hours, deleted_hour_keys)

      [{^camera_key, {:hours, _loaded_at_ms, hours}}] when is_map(hours) ->
        stale_retention_catalog_camera_workset_hours(table, camera_key, hours, deleted_hour_keys)

      _missing ->
        :missing
    end
  end

  defp stale_retention_catalog_camera_workset_hours(
         table,
         camera_key,
         hours,
         deleted_hour_keys
       ) do
    hours = Map.drop(hours, MapSet.to_list(deleted_hour_keys))

    if retention_catalog_valid_hours_generation?(hours) do
      {:ok, hours}
    else
      :ets.delete(table, camera_key)
      increment_retention_catalog_cache_counter(:workset_missing_generation_rejected)
      :missing
    end
  end

  defp count_retention_catalog_workset_hit(hours, true) do
    increment_retention_catalog_cache_counter(:workset_lookup_hit)
    increment_retention_catalog_cache_counter(:hours_lookup_hit)
    increment_retention_catalog_cache_counter(:hours_hit, map_size(hours))
    increment_retention_catalog_cache_counter(:workset_hit, map_size(hours))

    if map_size(hours) == 0 do
      increment_retention_catalog_cache_counter(:workset_negative_cached)
    end
  end

  defp count_retention_catalog_workset_hit(_hours, _count?), do: :ok

  defp count_retention_catalog_workset_miss(true),
    do: increment_retention_catalog_cache_counter(:workset_miss)

  defp count_retention_catalog_workset_miss(_count?), do: :ok

  defp count_retention_catalog_workset_expired(true),
    do: increment_retention_catalog_cache_counter(:workset_expired)

  defp count_retention_catalog_workset_expired(_count?), do: :ok

  defp prune_retention_catalog_camera_cache(table, key, now_ms, ttl_ms) do
    # Keep edge camera worksets across normal VolumeIndex summary refreshes.
    # They are the retention pipeline's live working copy and are trimmed by
    # explicit expiration, retention deletes, or memory pressure.
    deleted =
      if ttl_ms <= 0 do
        :ets.select_delete(table, [{{{:camera, key, :_}, :_}, [], [true]}]) +
          :ets.select_delete(table, [{{{:negative_hours, key, :_}, :_}, [], [true]}]) +
          :ets.select_delete(table, [{{{:changed_hours, key, :_}, :_}, [], [true]}]) +
          :ets.select_delete(table, [{{{:hour, key, :_, :_}, :_}, [], [true]}]) +
          :ets.select_delete(table, [{{{:deleted_hours, key, :_}, :_}, [], [true]}])
      else
        cutoff_ms = now_ms - ttl_ms

        :ets.select_delete(table, [
          {{{:camera, key, :_}, {:hours, :_, :"$1", :_}},
           [{:is_integer, :"$1"}, {:<, :"$1", now_ms}], [true]}
        ]) +
          :ets.select_delete(table, [
            {{{:camera, key, :_}, {:hours, :"$1", :_}},
             [{:is_integer, :"$1"}, {:<, :"$1", cutoff_ms}], [true]}
          ]) +
          :ets.select_delete(table, [
            {{{:negative_hours, key, :_}, {:negative_hours, :"$1", :_}},
             [{:is_integer, :"$1"}, {:<, :"$1", cutoff_ms}], [true]}
          ]) +
          :ets.select_delete(table, [
            {{{:changed_hours, key, :_}, {:changed_hours, :"$1", :_}},
             [{:is_integer, :"$1"}, {:<, :"$1", cutoff_ms}], [true]}
          ]) +
          :ets.select_delete(table, [
            {{{:hour, key, :_, :_}, {:hour, :"$1", :_}},
             [{:is_integer, :"$1"}, {:<, :"$1", cutoff_ms}], [true]}
          ]) +
          :ets.select_delete(table, [
            {{{:deleted_hours, key, :_}, {:deleted_hours, :"$1", :_}},
             [{:is_integer, :"$1"}, {:<, :"$1", cutoff_ms}], [true]}
          ])
      end

    increment_retention_catalog_cache_counter(:pruned_expired, deleted)

    enforce_retention_catalog_cache_limit(table, now_ms, ttl_ms)
  end

  defp enforce_retention_catalog_cache_limit(table, now_ms, ttl_ms) do
    max_bytes = retention_catalog_cache_max_bytes()

    cond do
      max_bytes <= 0 ->
        :ok

      retention_catalog_cache_memory_bytes(table) <= max_bytes ->
        :ok

      true ->
        batch = retention_catalog_cache_prune_batch()

        cutoff_ms =
          if ttl_ms > 0 do
            now_ms - ttl_ms
          else
            now_ms
          end

        expired_deleted =
          prune_retention_catalog_cache_keys(
            table,
            expired_retention_catalog_cache_key_specs(cutoff_ms, now_ms),
            batch
          )

        increment_retention_catalog_cache_counter(:pruned_expired, expired_deleted)

        over_limit_deleted = prune_retention_catalog_cache_over_limit(table, max_bytes, batch)
        increment_retention_catalog_cache_counter(:pruned_over_limit, over_limit_deleted)
    end
  end

  defp prune_retention_catalog_cache_over_limit(table, max_bytes, batch) do
    cond do
      retention_catalog_cache_memory_bytes(table) <= max_bytes ->
        0

      batch <= 0 ->
        0

      true ->
        deleted =
          prune_retention_catalog_cache_keys(
            table,
            heavy_retention_catalog_cache_key_specs(),
            batch
          )

        if deleted > 0 do
          deleted + prune_retention_catalog_cache_over_limit(table, max_bytes, batch)
        else
          0
        end
    end
  end

  defp prune_retention_catalog_cache_keys(table, specs, limit) when is_list(specs) do
    Enum.reduce_while(specs, 0, fn spec, deleted ->
      remaining = limit - deleted

      if remaining <= 0 do
        {:halt, deleted}
      else
        keys = select_retention_catalog_cache_keys(table, spec, remaining)
        Enum.each(keys, &:ets.delete(table, &1))

        next_deleted = deleted + length(keys)

        if next_deleted >= limit do
          {:halt, next_deleted}
        else
          {:cont, next_deleted}
        end
      end
    end)
  end

  defp select_retention_catalog_cache_keys(_table, _spec, limit) when limit <= 0, do: []

  defp select_retention_catalog_cache_keys(table, spec, limit) do
    case :ets.select(table, spec, limit) do
      {keys, _continuation} when is_list(keys) -> keys
      :"$end_of_table" -> []
      keys when is_list(keys) -> keys
    end
  end

  defp expired_retention_catalog_cache_key_specs(cutoff_ms, now_ms) do
    [
      [
        {{{:camera, :"$1", :"$2"}, {:hours, :_, :"$3", :_}},
         [{:is_integer, :"$3"}, {:<, :"$3", now_ms}], [{{:camera, :"$1", :"$2"}}]}
      ],
      [
        {{{:camera, :"$1", :"$2"}, {:hours, :"$3", :_}},
         [{:is_integer, :"$3"}, {:<, :"$3", cutoff_ms}], [{{:camera, :"$1", :"$2"}}]}
      ],
      [
        {{{:negative_hours, :"$1", :"$2"}, {:negative_hours, :"$3", :_}},
         [{:is_integer, :"$3"}, {:<, :"$3", cutoff_ms}], [{{:negative_hours, :"$1", :"$2"}}]}
      ],
      [
        {{{:changed_hours, :"$1", :"$2"}, {:changed_hours, :"$3", :_}},
         [{:is_integer, :"$3"}, {:<, :"$3", cutoff_ms}], [{{:changed_hours, :"$1", :"$2"}}]}
      ],
      [
        {{{:hour, :"$1", :"$2", :"$3"}, {:hour, :"$4", :_}},
         [{:is_integer, :"$4"}, {:<, :"$4", cutoff_ms}], [{{:hour, :"$1", :"$2", :"$3"}}]}
      ],
      [
        {{{:deleted_hours, :"$1", :"$2"}, {:deleted_hours, :"$3", :_}},
         [{:is_integer, :"$3"}, {:<, :"$3", cutoff_ms}], [{{:deleted_hours, :"$1", :"$2"}}]}
      ]
    ]
  end

  defp heavy_retention_catalog_cache_key_specs do
    [
      [
        {{{:camera, :"$1", :"$2"}, :_}, [], [{{:camera, :"$1", :"$2"}}]}
      ],
      [
        {{{:negative_hours, :"$1", :"$2"}, :_}, [], [{{:negative_hours, :"$1", :"$2"}}]}
      ],
      [
        {{{:changed_hours, :"$1", :"$2"}, :_}, [], [{{:changed_hours, :"$1", :"$2"}}]}
      ],
      [
        {{{:hour, :"$1", :"$2", :"$3"}, :_}, [], [{{:hour, :"$1", :"$2", :"$3"}}]}
      ],
      [
        {{{:deleted_hours, :"$1", :"$2"}, :_}, [], [{{:deleted_hours, :"$1", :"$2"}}]}
      ]
    ]
  end

  defp retention_catalog_cache_memory_bytes(table) do
    case :ets.info(table, :memory) do
      words when is_integer(words) -> words * :erlang.system_info(:wordsize)
      _other -> 0
    end
  end

  defp retention_planner_hour_dirs(
         result,
         volume,
         camera_name,
         base_dir,
         cutoff_ms,
         opts
       ) do
    if Keyword.has_key?(opts, :retention_actual_plan_by_volume) do
      {
        opts
        |> Keyword.get(:retention_actual_plan_by_volume, %{})
        |> Map.get(volume_id(volume), []),
        result
      }
    else
      timed_cleanup_result_with_result(
        result,
        :actual_candidate_lookup_ms,
        :actual_candidate_lookup_count,
        fn result ->
          {
            retention_actual_hour_dirs(
              volume,
              camera_name,
              base_dir,
              cutoff_ms,
              result.expired_files_left
            ),
            result
          }
        end
      )
    end
  end

  defp retention_actual_hour_dirs(
         %Volume{} = volume,
         camera_name,
         base_dir,
         cutoff_ms,
         candidate_limit
       )
       when is_binary(camera_name) and is_binary(base_dir) do
    cidx_hour_dirs =
      retention_cidx_actual_hour_dirs(volume, camera_name, base_dir, cutoff_ms)

    hidx_hour_dirs =
      retention_hidx_actual_candidate_hour_dirs(
        volume,
        camera_name,
        base_dir,
        cutoff_ms,
        candidate_limit
      )

    (cidx_hour_dirs ++ hidx_hour_dirs)
    |> uniq_retention_hour_dirs()
  end

  defp retention_actual_hour_dirs(_volume, _camera_name, _base_dir, _cutoff_ms, _limit), do: []

  defp retention_cidx_actual_hour_dirs(volume, camera_name, base_dir, cutoff_ms) do
    case ActualIndexState.cidx_camera_snapshot(volume, camera_name, actual_index_retention_opts()) do
      {:ok, %{hours: snapshot_hours}} when is_map(snapshot_hours) ->
        snapshot_hours
        |> Enum.flat_map(fn {hour_key, entry} ->
          retention_cidx_actual_hour_dir(
            volume,
            camera_name,
            base_dir,
            cutoff_ms,
            hour_key,
            entry
          )
        end)

      _missing ->
        []
    end
  end

  defp retention_cidx_actual_hour_dir(
         volume,
         camera_name,
         _base_dir,
         cutoff_ms,
         hour_key,
         entry
       )
       when is_binary(hour_key) and is_map(entry) do
    if actual_cidx_hour_needs_retention?(hour_key, entry, cutoff_ms) do
      hour_path =
        actual_hour_path(
          volume,
          camera_name,
          hour_key,
          Map.get(entry, :hour_path)
        )

      retention_indexed_hour_dir(
        hour_key,
        hour_path,
        actual_cidx_hour_metadata(entry),
        :cidx_actual
      )
    else
      []
    end
  end

  defp retention_cidx_actual_hour_dir(
         _volume,
         _camera_name,
         _base_dir,
         _cutoff_ms,
         _hour_key,
         _entry
       ),
       do: []

  defp retention_hidx_actual_candidate_hour_dirs(
         volume,
         camera_name,
         _base_dir,
         cutoff_ms,
         candidate_limit
       ) do
    limit = actual_candidate_limit(candidate_limit)

    volume
    |> volume_id()
    |> ActualIndexState.retention_candidates(camera_name, cutoff_ms, limit)
    |> Enum.group_by(&actual_index_candidate_value(&1, :hour_key))
    |> Enum.flat_map(fn
      {hour_key, candidates} when is_binary(hour_key) and hour_key != "" ->
        hour_path =
          candidates
          |> Enum.find_value(&actual_index_candidate_value(&1, :hour_path))
          |> then(&actual_hour_path(volume, camera_name, hour_key, &1))

        retention_indexed_hour_dir(
          hour_key,
          hour_path,
          actual_hidx_candidate_hour_metadata(candidates),
          :hidx_actual_candidates
        )

      _invalid ->
        []
    end)
  end

  defp actual_candidate_limit(limit) when is_integer(limit) and limit > 0, do: limit
  defp actual_candidate_limit(_limit), do: 512

  defp actual_cidx_hour_needs_retention?(hour_key, entry, cutoff_ms) do
    summary = actual_cidx_hour_summary(entry)

    cond do
      not positive_count?(Map.get(summary, :count)) ->
        false

      hour_key == cutoff_hour_key(cutoff_ms) ->
        true

      actual_hour_fully_before_cutoff?(hour_key, cutoff_ms) ->
        true

      is_integer(Map.get(summary, :from_unix_ms)) ->
        Map.get(summary, :from_unix_ms) < cutoff_ms

      is_list(Map.get(summary, :ranges)) ->
        Enum.any?(Map.get(summary, :ranges), &actual_range_needs_retention?(&1, cutoff_ms))

      true ->
        false
    end
  end

  defp actual_hour_fully_before_cutoff?(hour_key, cutoff_ms) do
    case StorageLayout.hour_end_ms(hour_key) do
      {:ok, hour_end_ms} -> hour_end_ms < cutoff_ms
      _other -> false
    end
  end

  defp actual_range_needs_retention?(%{from: from}, cutoff_ms) when is_number(from) do
    round(from * 1_000) < cutoff_ms
  end

  defp actual_range_needs_retention?(%{from_unix_ms: from_ms}, cutoff_ms)
       when is_integer(from_ms) do
    from_ms < cutoff_ms
  end

  defp actual_range_needs_retention?(_range, _cutoff_ms), do: false

  defp actual_cidx_hour_metadata(entry) when is_map(entry) do
    summary = actual_cidx_hour_summary(entry)
    hour_index = Map.get(entry, :hour_index, %{})

    %{
      generation: Map.get(hour_index, :generation) || Map.get(entry, :generation),
      bytes: Map.get(summary, :bytes),
      files: Map.get(summary, :count),
      summary: summary
    }
    |> drop_nil_map_values()
  end

  defp actual_cidx_hour_summary(%{hour_index: %{summary: summary}}) when is_map(summary),
    do: summary

  defp actual_cidx_hour_summary(_entry), do: %{}

  defp actual_hidx_candidate_hour_metadata(candidates) when is_list(candidates) do
    bytes =
      Enum.reduce(candidates, 0, fn candidate, acc ->
        case actual_index_candidate_int(candidate, :bytes) do
          value when is_integer(value) and value > 0 -> acc + value
          _other -> acc
        end
      end)

    %{
      bytes: if(bytes > 0, do: bytes),
      files: length(candidates)
    }
    |> drop_nil_map_values()
  end

  defp actual_hour_path(volume, camera_name, hour_key, hour_path)
       when is_binary(hour_path) and hour_path != "" do
    case Path.type(hour_path) do
      :absolute -> hour_path
      _relative -> ArchiveStorage.hour_path(volume, camera_name, hour_key)
    end
  end

  defp actual_hour_path(volume, camera_name, hour_key, _hour_path) do
    ArchiveStorage.hour_path(volume, camera_name, hour_key)
  end

  defp retention_storage_hour_dirs(
         result,
         volume,
         camera_name,
         base_dir,
         now_ms,
         retention_ms,
         {:ok, catalog},
         filesystem_fallback?,
         cleanup_decision,
         event_archive_policy
       ) do
    cutoff_ms = max(now_ms - retention_ms, 0)

    case cleanup_decision do
      {:exact, hour_keys} when is_list(hour_keys) ->
        retention_catalog_camera_hour_dirs(
          result,
          catalog,
          volume,
          camera_name,
          base_dir,
          cutoff_ms,
          filesystem_fallback?,
          nil,
          hour_keys
        )

      :exact ->
        timed_retention_fallback_hour_dirs(result, base_dir, cutoff_ms, filesystem_fallback?)

      {:changed_hours, changed_hours} when is_map(changed_hours) ->
        retention_catalog_changed_hour_dirs(
          result,
          catalog,
          volume,
          camera_name,
          base_dir,
          cutoff_ms,
          changed_hours
        )

      {:catalog_hours, hours} when is_map(hours) ->
        retention_catalog_exact_hour_dirs(
          result,
          catalog,
          volume,
          camera_name,
          base_dir,
          cutoff_ms,
          hours,
          nil
        )

      _other ->
        {summary_result, result} =
          timed_cleanup_result(
            result,
            :candidate_hour_build_ms,
            :candidate_hour_build_count,
            fn ->
              retention_catalog_summary_hour_dirs(
                catalog,
                volume,
                camera_name,
                base_dir,
                cutoff_ms,
                filesystem_fallback?,
                nil,
                event_archive_policy
              )
            end
          )

        case summary_result do
          {:ok, hour_dirs} ->
            {hour_dirs, result}

          {:ok_with_hour_keys, hour_dirs, hour_keys}
          when is_list(hour_dirs) and is_list(hour_keys) ->
            {exact_hour_dirs, result} =
              retention_catalog_camera_hour_dirs(
                result,
                catalog,
                volume,
                camera_name,
                base_dir,
                cutoff_ms,
                filesystem_fallback?,
                nil,
                hour_keys
              )

            {hour_dirs
             |> Kernel.++(List.wrap(exact_hour_dirs))
             |> uniq_retention_hour_dirs(), result}

          {:hour_keys, hour_keys} when is_list(hour_keys) ->
            retention_catalog_camera_hour_dirs(
              result,
              catalog,
              volume,
              camera_name,
              base_dir,
              cutoff_ms,
              filesystem_fallback?,
              nil,
              hour_keys
            )

          :unknown ->
            timed_retention_fallback_hour_dirs(result, base_dir, cutoff_ms, filesystem_fallback?)
        end
    end
  end

  defp retention_storage_hour_dirs(
         result,
         volume,
         camera_name,
         base_dir,
         now_ms,
         retention_ms,
         _catalog,
         filesystem_fallback?,
         _changed_hours,
         _event_archive_policy
       ) do
    cutoff_ms = max(now_ms - retention_ms, 0)

    if filesystem_fallback? do
      log_retention_filesystem_fallback(
        :missing_retention_catalog,
        volume,
        camera_name,
        base_dir,
        cutoff_ms
      )
    end

    timed_retention_fallback_hour_dirs(result, base_dir, cutoff_ms, filesystem_fallback?)
  end

  defp retention_catalog_camera_hour_dirs(
         result,
         catalog,
         volume,
         camera_name,
         base_dir,
         cutoff_ms,
         filesystem_fallback?,
         changed_hours,
         target_hour_keys
       ) do
    deleted_hour_keys = retention_catalog_deleted_hour_keys(catalog, camera_name)

    changed_hours =
      if is_map(changed_hours) do
        changed_hours
      else
        retention_catalog_camera_hours(catalog, camera_name)
      end

    {exact_hours_result, result} =
      timed_cleanup_result(result, :camera_workset_load_ms, :camera_workset_load_count, fn ->
        load_opts =
          case normalize_retention_catalog_hour_keys(target_hour_keys) do
            [] ->
              []

            hour_keys ->
              [hour_keys: hour_keys, cache_ttl_ms: retention_catalog_edge_cache_ttl_ms()]
          end

        load_retention_catalog_camera_workset_hours(
          catalog,
          volume,
          camera_name,
          deleted_hour_keys,
          load_opts
        )
      end)

    maybe_cache_retention_catalog_candidate_workset(
      catalog,
      camera_name,
      exact_hours_result,
      cutoff_ms,
      deleted_hour_keys,
      normalize_retention_catalog_hour_keys(target_hour_keys) == []
    )

    {hour_dirs, result} =
      retention_catalog_exact_hour_dirs(
        result,
        catalog,
        volume,
        camera_name,
        base_dir,
        cutoff_ms,
        exact_hours_result,
        changed_hours
      )

    case hour_dirs do
      :missing_camera ->
        retention_catalog_missing_camera_hour_dirs(
          result,
          volume,
          camera_name,
          base_dir,
          cutoff_ms,
          filesystem_fallback?
        )

      hour_dirs ->
        {hour_dirs, result}
    end
  end

  defp maybe_cache_retention_catalog_candidate_workset(
         %{cache_key: key},
         camera_name,
         hours,
         cutoff_ms,
         deleted_hour_keys,
         true
       )
       when is_binary(camera_name) and is_map(hours) do
    table = ensure_retention_catalog_cache_table()
    candidate_hours = retention_catalog_candidate_hour_subset(hours, cutoff_ms, deleted_hour_keys)

    put_retention_catalog_camera_workset(
      table,
      retention_catalog_camera_key(key, camera_name),
      candidate_hours,
      System.monotonic_time(:millisecond),
      retention_catalog_edge_cache_ttl_ms()
    )
  end

  defp maybe_cache_retention_catalog_candidate_workset(
         _catalog,
         _camera_name,
         _hours,
         _cutoff_ms,
         _deleted_hour_keys,
         _full_load?
       ),
       do: :ok

  defp retention_catalog_changed_hour_dirs(
         result,
         catalog,
         volume,
         camera_name,
         base_dir,
         cutoff_ms,
         changed_hours
       ) do
    deleted_hour_keys = retention_catalog_deleted_hour_keys(catalog, camera_name)

    timed_cleanup_result(result, :candidate_hour_build_ms, :candidate_hour_build_count, fn ->
      changed_hours
      |> retention_catalog_candidate_hour_dirs(volume, base_dir, cutoff_ms, deleted_hour_keys)
      |> uniq_retention_hour_dirs()
    end)
  end

  defp retention_catalog_exact_hour_dirs(
         result,
         catalog,
         volume,
         camera_name,
         base_dir,
         cutoff_ms,
         exact_hours_result,
         changed_hours
       ) do
    deleted_hour_keys = retention_catalog_deleted_hour_keys(catalog, camera_name)
    exact_hours = if is_map(exact_hours_result), do: exact_hours_result, else: %{}
    changed_hours = if is_map(changed_hours), do: changed_hours, else: %{}

    timed_cleanup_result(result, :candidate_hour_build_ms, :candidate_hour_build_count, fn ->
      cond do
        map_size(exact_hours) > 0 or map_size(changed_hours) > 0 ->
          exact_hours
          |> retention_catalog_candidate_hour_dirs(
            volume,
            base_dir,
            cutoff_ms,
            deleted_hour_keys,
            changed_hours
          )
          |> Kernel.++(
            retention_catalog_candidate_hour_dirs(
              changed_hours,
              volume,
              base_dir,
              cutoff_ms,
              deleted_hour_keys
            )
          )
          |> Kernel.++(retention_cutoff_hour_dirs(base_dir, cutoff_ms, deleted_hour_keys))
          |> uniq_retention_hour_dirs()

        is_map(exact_hours_result) ->
          []

        true ->
          :missing_camera
      end
    end)
  end

  defp retention_catalog_missing_camera_hour_dirs(
         result,
         volume,
         camera_name,
         base_dir,
         cutoff_ms,
         filesystem_fallback?
       ) do
    if filesystem_fallback? do
      log_retention_filesystem_fallback(
        :missing_retention_catalog_camera,
        volume,
        camera_name,
        base_dir,
        cutoff_ms
      )

      timed_retention_fallback_hour_dirs(result, base_dir, cutoff_ms, filesystem_fallback?)
    else
      enqueue_catalog_repair(volume, camera_name, :missing_retention_catalog_camera)
      {[], result}
    end
  end

  defp timed_retention_fallback_hour_dirs(result, base_dir, cutoff_ms, true) do
    timed_cleanup_result(result, :filesystem_fallback_ms, :filesystem_fallback_count, fn ->
      retention_fallback_hour_dirs(base_dir, cutoff_ms, true)
    end)
  end

  defp timed_retention_fallback_hour_dirs(result, base_dir, cutoff_ms, filesystem_fallback?) do
    {retention_fallback_hour_dirs(base_dir, cutoff_ms, filesystem_fallback?), result}
  end

  defp retention_fallback_hour_dirs(base_dir, cutoff_ms, true) do
    retention_filesystem_candidate_hour_dirs(base_dir, cutoff_ms)
  end

  defp retention_fallback_hour_dirs(_base_dir, _cutoff_ms, _filesystem_fallback?), do: []

  defp log_retention_filesystem_fallback(reason, volume, camera_name, base_dir, cutoff_ms) do
    FallbackJournal.record(
      :retention_filesystem_fallback,
      "Retention filesystem fallback",
      %{
        reason: Atom.to_string(reason),
        camera: camera_name,
        volumeId: volume_id(volume),
        baseDir: base_dir,
        cutoffMs: cutoff_ms,
        component: "retention"
      },
      key: {__MODULE__, :retention_filesystem_fallback, reason}
    )
  end

  defp volume_id(%{id: id}), do: id
  defp volume_id(_volume), do: nil

  # This helper reads only the changed-hour overlay. Full camera worksets live in
  # ETS under {:camera, volume, camera}; the retention planning path loads them
  # separately and reuses them across cycles.
  defp retention_catalog_camera_hours(
         %{cache_key: key, volume: volume, camera_cache_ttl_ms: camera_ttl_ms},
         camera_name
       )
       when is_binary(camera_name) do
    table = ensure_retention_catalog_cache_table()
    now_ms = System.monotonic_time(:millisecond)

    hours =
      retention_catalog_changed_camera_hours(
        table,
        key,
        volume,
        camera_name,
        now_ms,
        camera_ttl_ms,
        :load_deleted_hour_keys
      )

    if map_size(hours) == 0 do
      increment_retention_catalog_cache_counter(:hours_empty)
      increment_retention_catalog_cache_counter(:changed_hour_miss)
      nil
    else
      increment_retention_catalog_cache_counter(:hours_lookup_hit)
      increment_retention_catalog_cache_counter(:hours_hit, map_size(hours))
      increment_retention_catalog_cache_counter(:changed_hour_hit, map_size(hours))
      hours
    end
  end

  defp retention_catalog_camera_hours(%{cameras: cameras}, camera_name) when is_map(cameras) do
    Map.get(cameras, camera_name)
  end

  defp retention_catalog_camera_hours(_catalog, _camera_name), do: nil

  defp retention_catalog_changed_camera_hours(
         table,
         key,
         _volume,
         camera_name,
         now_ms,
         ttl_ms,
         deleted_hour_keys
       ) do
    deleted_hour_keys =
      case deleted_hour_keys do
        %MapSet{} = keys -> keys
        _other -> retention_catalog_deleted_hour_keys(table, key, camera_name, now_ms, ttl_ms)
      end

    changed_hours_key = retention_catalog_changed_hours_key(key, camera_name)

    cond do
      ttl_ms <= 0 ->
        :ets.delete(table, changed_hours_key)
        %{}

      true ->
        case :ets.lookup(table, changed_hours_key) do
          [{^changed_hours_key, {:changed_hours, _updated_at_ms, entries}}]
          when is_map(entries) ->
            retention_catalog_changed_hours_from_group(
              table,
              changed_hours_key,
              entries,
              now_ms,
              ttl_ms,
              deleted_hour_keys
            )

          [{^changed_hours_key, {:changed_hours, entries}}] when is_map(entries) ->
            retention_catalog_changed_hours_from_group(
              table,
              changed_hours_key,
              entries,
              now_ms,
              ttl_ms,
              deleted_hour_keys
            )

          [{^changed_hours_key, _legacy_or_invalid}] ->
            :ets.delete(table, changed_hours_key)
            %{}

          _missing ->
            %{}
        end
    end
  end

  defp retention_catalog_changed_hours_from_group(
         table,
         changed_hours_key,
         entries,
         now_ms,
         ttl_ms,
         deleted_hour_keys
       ) do
    {active_entries, hours, expired_count, changed?} =
      Enum.reduce(entries, {%{}, %{}, 0, false}, fn
        {hour_key, entry}, {active_entries, hours, expired_count, changed?}
        when is_binary(hour_key) ->
          case retention_catalog_changed_hour_entry(entry) do
            {:ok, loaded_at_ms, placement} ->
              cond do
                ttl_ms <= 0 or now_ms - loaded_at_ms > ttl_ms ->
                  {active_entries, hours, expired_count + 1, true}

                MapSet.member?(deleted_hour_keys, hour_key) ->
                  {active_entries, hours, expired_count, true}

                true ->
                  if retention_catalog_valid_placement_generation?(placement) do
                    active_entries = Map.put(active_entries, hour_key, {loaded_at_ms, placement})
                    hours = Map.put(hours, hour_key, [placement])
                    {active_entries, hours, expired_count, changed?}
                  else
                    increment_retention_catalog_cache_counter(
                      :changed_hour_missing_generation_rejected
                    )

                    {active_entries, hours, expired_count + 1, true}
                  end
              end

            :error ->
              {active_entries, hours, expired_count + 1, true}
          end

        _invalid, {active_entries, hours, expired_count, _changed?} ->
          {active_entries, hours, expired_count + 1, true}
      end)

    increment_retention_catalog_cache_counter(:hours_expired, expired_count)
    increment_retention_catalog_cache_counter(:changed_hour_expired, expired_count)

    if changed? do
      put_retention_catalog_changed_hours(table, changed_hours_key, active_entries, now_ms)
    end

    hours
  end

  defp retention_catalog_changed_hour_entry({loaded_at_ms, placement})
       when is_integer(loaded_at_ms) and is_map(placement),
       do: {:ok, loaded_at_ms, placement}

  defp retention_catalog_changed_hour_entry({:hour, loaded_at_ms, placement})
       when is_integer(loaded_at_ms) and is_map(placement),
       do: {:ok, loaded_at_ms, placement}

  defp retention_catalog_changed_hour_entry(_other), do: :error

  defp load_retention_catalog_camera_workset_hours(
         catalog,
         volume,
         camera_name,
         deleted_hour_keys,
         opts
       )

  defp load_retention_catalog_camera_workset_hours(
         %{cache_key: key, camera_cache_ttl_ms: camera_ttl_ms},
         volume,
         camera_name,
         deleted_hour_keys,
         opts
       )
       when is_binary(camera_name) do
    table = ensure_retention_catalog_cache_table()
    known_camera_key = retention_catalog_known_camera_key(key, camera_name)
    camera_key = retention_catalog_camera_key(key, camera_name)
    now_ms = System.monotonic_time(:millisecond)
    requested_hour_keys = retention_catalog_requested_hour_keys(opts, deleted_hour_keys)
    cache_ttl_ms = Keyword.get(opts, :cache_ttl_ms, camera_ttl_ms)

    case :ets.lookup(table, known_camera_key) do
      [{^known_camera_key, marker}] when marker == true or is_map(marker) ->
        if requested_hour_keys == [] do
          load_retention_catalog_full_camera_workset_hours(
            table,
            camera_key,
            volume,
            camera_name,
            deleted_hour_keys,
            now_ms,
            camera_ttl_ms
          )
        else
          load_retention_catalog_requested_camera_workset_hours(
            table,
            camera_key,
            volume,
            camera_name,
            deleted_hour_keys,
            requested_hour_keys,
            now_ms,
            cache_ttl_ms,
            camera_ttl_ms
          )
        end

      _missing ->
        nil
    end
  end

  defp load_retention_catalog_camera_workset_hours(
         %{cameras: cameras},
         _volume,
         camera_name,
         deleted_hour_keys,
         opts
       )
       when is_map(cameras) do
    case Map.get(cameras, camera_name) do
      hours when is_map(hours) ->
        hours =
          hours
          |> Map.drop(MapSet.to_list(deleted_hour_keys))

        case retention_catalog_requested_hour_keys(opts, deleted_hour_keys) do
          [] -> hours
          requested_hour_keys -> Map.take(hours, requested_hour_keys)
        end

      _other ->
        nil
    end
  end

  defp load_retention_catalog_camera_workset_hours(
         _catalog,
         _volume,
         _camera_name,
         _deleted_hour_keys,
         _opts
       ),
       do: nil

  defp load_retention_catalog_full_camera_workset_hours(
         table,
         camera_key,
         volume,
         camera_name,
         deleted_hour_keys,
         now_ms,
         camera_ttl_ms
       ) do
    case cached_retention_catalog_camera_workset(
           table,
           camera_key,
           now_ms,
           camera_ttl_ms,
           deleted_hour_keys
         ) do
      {:ok, hours} ->
        hours

      :expired ->
        :ets.delete(table, camera_key)

        load_retention_catalog_full_camera_workset_from_index(
          table,
          camera_key,
          volume,
          camera_name,
          deleted_hour_keys,
          now_ms,
          camera_ttl_ms,
          :expired_full_cidx
        )

      :missing ->
        load_retention_catalog_full_camera_workset_from_index(
          table,
          camera_key,
          volume,
          camera_name,
          deleted_hour_keys,
          now_ms,
          camera_ttl_ms,
          :missing_full_cidx
        )
    end
  end

  defp load_retention_catalog_full_camera_workset_from_index(
         table,
         camera_key,
         volume,
         camera_name,
         deleted_hour_keys,
         now_ms,
         camera_ttl_ms,
         reason
       ) do
    started_at = System.monotonic_time(:millisecond)

    hours =
      load_retention_catalog_camera_workset(
        table,
        camera_key,
        volume,
        camera_name,
        deleted_hour_keys,
        now_ms,
        camera_ttl_ms
      )

    load_ms = max(System.monotonic_time(:millisecond) - started_at, 0)

    if is_map(hours) do
      increment_retention_catalog_cache_counter(:workset_loaded_full)

      note_retention_catalog_workset_load(%{
        volume: volume_id(volume),
        camera: camera_name,
        requestedHourKeys: 0,
        cachedHours: 0,
        missingHours: 0,
        reason: Atom.to_string(reason),
        loadMs: load_ms,
        loadedHours: map_size(hours),
        ttlLeftMs: retention_catalog_workset_ttl_left_ms(table, camera_key, now_ms, camera_ttl_ms)
      })
    end

    hours
  end

  defp load_retention_catalog_requested_camera_workset_hours(
         table,
         camera_key,
         volume,
         camera_name,
         deleted_hour_keys,
         requested_hour_keys,
         now_ms,
         cache_ttl_ms,
         legacy_ttl_ms
       ) do
    {cached_hours, cache_reason} =
      case cached_retention_catalog_camera_workset(
             table,
             camera_key,
             now_ms,
             legacy_ttl_ms,
             deleted_hour_keys
           ) do
        {:ok, hours} when is_map(hours) ->
          {hours, :hit}

        :expired ->
          # Requested-hour lookup is allowed to reuse stale cached hours.
          # Edge workset TTLs intentionally expire near the same cutoff boundary;
          # deleting the whole workset here caused planner stampedes where each
          # 20-camera slice reloaded hundreds of .hidx hours before finding work.
          # Full workset lookup still treats expiration strictly.
          case stale_retention_catalog_camera_workset(table, camera_key, deleted_hour_keys) do
            {:ok, hours} when is_map(hours) ->
              {hours, :expired_stale}

            :missing ->
              :ets.delete(table, camera_key)
              {%{}, :expired}
          end

        :missing ->
          {%{}, :missing}
      end

    {loaded_from_actual_state, actual_state_hour_keys} =
      load_retention_catalog_camera_workset_actual_hour_states(
        volume,
        camera_name,
        deleted_hour_keys,
        requested_hour_keys
      )

    cached_hours =
      cached_hours
      |> Map.drop(MapSet.to_list(actual_state_hour_keys))
      |> Map.merge(loaded_from_actual_state)

    if MapSet.size(actual_state_hour_keys) > 0 do
      clear_retention_catalog_negative_hours(
        table,
        camera_key,
        MapSet.to_list(actual_state_hour_keys)
      )
    end

    negative_cached_entries =
      table
      |> cached_retention_catalog_negative_hours(camera_key, now_ms)
      |> Map.take(requested_hour_keys)
      |> Map.drop(MapSet.to_list(actual_state_hour_keys))

    {loaded_from_negative_actual_state, _actual_state_negative_hour_keys} =
      load_retention_catalog_camera_workset_actual_hour_states(
        volume,
        camera_name,
        deleted_hour_keys,
        Map.keys(negative_cached_entries)
      )

    if map_size(loaded_from_negative_actual_state) > 0 do
      clear_retention_catalog_negative_hours(
        table,
        camera_key,
        Map.keys(loaded_from_negative_actual_state)
      )
    end

    negative_cached_hours =
      negative_cached_entries
      |> Map.drop(Map.keys(loaded_from_negative_actual_state))
      |> Map.new(fn {hour_key, _expires_at_ms} -> {hour_key, []} end)

    missing_hour_keys =
      Enum.reject(requested_hour_keys, fn hour_key ->
        Map.has_key?(cached_hours, hour_key) or Map.has_key?(negative_cached_hours, hour_key) or
          MapSet.member?(deleted_hour_keys, hour_key)
      end)

    {loaded_missing_hours, load_ms} =
      if missing_hour_keys == [] do
        {%{}, 0}
      else
        started_at = System.monotonic_time(:millisecond)

        loaded_hours =
          load_retention_catalog_camera_workset_hour_keys(
            volume,
            camera_name,
            deleted_hour_keys,
            missing_hour_keys
          )

        {loaded_hours, max(System.monotonic_time(:millisecond) - started_at, 0)}
      end

    loaded_hours =
      loaded_missing_hours
      |> Map.merge(loaded_from_negative_actual_state)
      |> Map.merge(loaded_from_actual_state)

    cond do
      is_map(loaded_hours) ->
        increment_retention_catalog_cache_counter(
          :workset_loaded_requested_hours,
          map_size(loaded_hours)
        )

        note_retention_catalog_workset_load(%{
          volume: volume_id(volume),
          camera: camera_name,
          requestedHourKeys: length(requested_hour_keys),
          cachedHours: map_size(cached_hours),
          missingHours: length(missing_hour_keys),
          reason: "requested_hours_#{cache_reason}",
          loadMs: load_ms,
          loadedHours: map_size(loaded_hours),
          ttlLeftMs:
            retention_catalog_workset_ttl_left_ms(table, camera_key, now_ms, legacy_ttl_ms)
        })

        negative_hour_keys =
          missing_hour_keys
          |> Enum.reject(&Map.has_key?(loaded_hours, &1))

        if negative_hour_keys != [] do
          increment_retention_catalog_cache_counter(
            :workset_negative_cached,
            length(negative_hour_keys)
          )

          put_retention_catalog_negative_hours(table, camera_key, negative_hour_keys, now_ms)
        end

        clear_retention_catalog_negative_hours(table, camera_key, Map.keys(loaded_hours))

        hours =
          cached_hours
          |> Map.merge(loaded_hours)

        if map_size(hours) > 0 do
          put_retention_catalog_camera_workset(table, camera_key, hours, now_ms, cache_ttl_ms)
        end

        hours
        |> Map.merge(negative_cached_hours)
        |> Map.merge(Map.new(negative_hour_keys, &{&1, []}))
        |> Map.take(requested_hour_keys)

      map_size(cached_hours) > 0 ->
        Map.take(cached_hours, requested_hour_keys)

      true ->
        nil
    end
  end

  defp load_retention_catalog_camera_workset_hour_keys(
         volume,
         camera_name,
         deleted_hour_keys,
         hour_keys
       ) do
    started_at = System.monotonic_time(:millisecond)

    {loaded_from_actual_state, actual_state_hour_keys} =
      load_retention_catalog_camera_workset_actual_hour_states(
        volume,
        camera_name,
        deleted_hour_keys,
        hour_keys
      )

    loaded_hours = loaded_from_actual_state

    cond do
      map_size(loaded_hours) > 0 ->
        note_retention_catalog_cache_load(:ok, started_at)
        loaded_hours

      MapSet.size(actual_state_hour_keys) > 0 ->
        note_retention_catalog_cache_load(:ok, started_at)
        %{}

      true ->
        note_retention_catalog_cache_load(:ok, started_at)
        %{}
    end
  end

  defp load_retention_catalog_camera_workset_actual_hour_states(
         volume,
         camera_name,
         deleted_hour_keys,
         hour_keys
       ) do
    Enum.reduce(hour_keys, {%{}, MapSet.new()}, fn hour_key, {loaded, handled} ->
      cond do
        MapSet.member?(deleted_hour_keys, hour_key) ->
          {loaded, MapSet.put(handled, hour_key)}

        true ->
          case ActualIndexState.hidx_hour_snapshot(
                 volume,
                 camera_name,
                 hour_key,
                 ArchiveStorage.hour_path(volume, camera_name, hour_key),
                 actual_index_retention_opts(hour_key)
               ) do
            {:ok, %{status: :present} = entry} ->
              case retention_catalog_cache_placement_from_hour_state(
                     volume,
                     camera_name,
                     hour_key,
                     entry
                   ) do
                {:ok, placement} ->
                  {Map.put(loaded, hour_key, [placement]), MapSet.put(handled, hour_key)}

                _missing ->
                  {loaded, handled}
              end

            {:deleted, _entry} ->
              {loaded, MapSet.put(handled, hour_key)}

            :not_found ->
              {loaded, MapSet.put(handled, hour_key)}

            _missing ->
              {loaded, MapSet.put(handled, hour_key)}
          end
      end
    end)
  end

  defp retention_catalog_cache_placement_from_hour_state(
         volume,
         camera_name,
         hour_key,
         entry
       )
       when is_map(entry) do
    hour_path =
      case Map.get(entry, :hour_path) do
        path when is_binary(path) -> path
        _missing -> ArchiveStorage.hour_path(volume, camera_name, hour_key)
      end

    case Map.get(entry, :hour_index) do
      hour_index when is_map(hour_index) ->
        retention_catalog_cache_placement(volume, %{
          camera: camera_name,
          hour_key: hour_key,
          hour_path: hour_path,
          hour_index: retention_catalog_hour_index(hour_index)
        })

      _missing ->
        :missing_generation
    end
  end

  defp retention_catalog_cache_placement_from_hour_state(
         _volume,
         _camera_name,
         _hour_key,
         _entry
       ),
       do: :missing_generation

  defp retention_catalog_requested_hour_keys(opts, deleted_hour_keys) do
    opts
    |> Keyword.get(:hour_keys, [])
    |> normalize_retention_catalog_hour_keys()
    |> Enum.filter(&is_binary/1)
    |> Enum.reject(&MapSet.member?(deleted_hour_keys, &1))
    |> Enum.uniq()
  end

  defp load_retention_catalog_camera_workset(
         _table,
         _camera_key,
         volume,
         camera_name,
         deleted_hour_keys,
         _now_ms,
         _camera_ttl_ms
       ) do
    started_at = System.monotonic_time(:millisecond)

    case ActualIndexState.cidx_camera_snapshot(volume, camera_name, actual_index_retention_opts()) do
      {:ok, %{hours: snapshot_hours}} when is_map(snapshot_hours) ->
        note_retention_catalog_cache_load(:ok, started_at)

        {hours, missing_generation_count} =
          retention_catalog_cidx_actual_snapshot_hours(
            volume,
            camera_name,
            snapshot_hours,
            deleted_hour_keys
          )

        if missing_generation_count > 0 or not retention_catalog_valid_hours_generation?(hours) do
          increment_retention_catalog_cache_counter(:workset_missing_generation_rejected)
        end

        hours

      _other ->
        note_retention_catalog_cache_load(:error, started_at)
        nil
    end
  end

  defp retention_catalog_cidx_actual_snapshot_hours(
         volume,
         camera_name,
         snapshot_hours,
         deleted_hour_keys
       )
       when is_map(snapshot_hours) do
    snapshot_hours
    |> Map.drop(MapSet.to_list(deleted_hour_keys))
    |> Enum.reduce({%{}, 0}, fn {hour_key, entry}, {hours, missing_count} ->
      case retention_catalog_cache_placement_from_hour_state(
             volume,
             camera_name,
             hour_key,
             entry
           ) do
        {:ok, placement} ->
          {Map.put(hours, hour_key, [placement]), missing_count}

        _missing ->
          {hours, missing_count + 1}
      end
    end)
  end

  defp retention_catalog_cidx_actual_snapshot_hours(
         _volume,
         _camera_name,
         _snapshot_hours,
         _deleted_hour_keys
       ),
       do: {%{}, 0}

  defp retention_catalog_cleanup_needed?(
         _catalog,
         _volume,
         _camera_name,
         _cutoff_ms,
         _filesystem_fallback?,
         _event_archive_policy
       ),
       do: false

  defp retention_catalog_changed_hours_cleanup_decision(catalog, camera_name, cutoff_ms) do
    case retention_catalog_camera_hours(catalog, camera_name) do
      hours when is_map(hours) ->
        if retention_catalog_hours_need_cleanup?(hours, cutoff_ms) do
          {:changed_hours, hours}
        else
          false
        end

      _missing_or_unavailable ->
        false
    end
  end

  defp retention_catalog_camera_summary(
         %{cache_key: key},
         camera_name
       ) do
    table = ensure_retention_catalog_cache_table()
    known_camera_key = retention_catalog_known_camera_key(key, camera_name)

    case retention_catalog_known_camera_summary(table, known_camera_key) do
      {:summary, _summary} = summary ->
        increment_retention_catalog_cache_counter(:summary_hit)
        summary

      :unknown ->
        increment_retention_catalog_cache_counter(:summary_hit)
        :unknown

      :missing ->
        increment_retention_catalog_cache_counter(:summary_miss)
        :missing
    end
  end

  defp retention_catalog_camera_summary(%{cameras: cameras}, camera_name) when is_map(cameras) do
    case Map.fetch(cameras, camera_name) do
      {:ok, hours} when is_map(hours) -> {:hours, hours}
      {:ok, _other} -> :unknown
      :error -> :missing
    end
  end

  defp retention_catalog_camera_summary(_catalog, _camera_name), do: :missing

  defp retention_catalog_known_camera_summary(table, known_camera_key) do
    case :ets.lookup(table, known_camera_key) do
      [{^known_camera_key, summary}] when is_map(summary) -> {:summary, summary}
      [{^known_camera_key, true}] -> :unknown
      _missing -> :missing
    end
  end

  defp retention_catalog_deleted_hour_keys(
         %{cache_key: key, camera_cache_ttl_ms: camera_ttl_ms},
         camera_name
       ) do
    table = ensure_retention_catalog_cache_table()

    retention_catalog_deleted_hour_keys(
      table,
      key,
      camera_name,
      System.monotonic_time(:millisecond),
      camera_ttl_ms
    )
  end

  defp retention_catalog_deleted_hour_keys(_catalog, _camera_name), do: MapSet.new()

  defp retention_catalog_deleted_hour_keys(table, key, camera_name, now_ms, ttl_ms) do
    deleted_hours_key = retention_catalog_deleted_hours_key(key, camera_name)

    case cached_retention_catalog_deleted_hours(table, deleted_hours_key, now_ms, ttl_ms) do
      {:ok, deleted_hour_keys} ->
        deleted_hour_keys

      :expired ->
        :ets.delete(table, deleted_hours_key)
        MapSet.new()

      :missing ->
        MapSet.new()
    end
  end

  defp retention_catalog_hours_need_cleanup?(hours, cutoff_ms) when is_map(hours) do
    cutoff_hour_key = cutoff_hour_key(cutoff_ms)

    Enum.any?(hours, fn {hour_key, placements} ->
      hour_key == cutoff_hour_key or
        catalog_hour_needs_retention?(hour_key, List.wrap(placements), cutoff_ms)
    end)
  end

  defp retention_catalog_summary_needs_cleanup?(summary, cutoff_ms) when is_map(summary) do
    cond do
      positive_count?(Map.get(summary, :retention_pending_count)) ->
        true

      not positive_count?(Map.get(summary, :segment_count)) ->
        false

      is_integer(Map.get(summary, :from_unix_ms)) ->
        Map.get(summary, :from_unix_ms) < cutoff_hour_end_ms(cutoff_ms)

      true ->
        true
    end
  end

  defp retention_catalog_summary_cleanup_hour_keys(summary, cutoff_ms, %{enabled?: true})
       when is_map(summary) do
    summary
    |> retention_catalog_summary_edge_hour_keys()
    |> Kernel.++(retention_catalog_cutoff_edge_hour_keys(cutoff_ms))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp retention_catalog_summary_cleanup_hour_keys(_summary, cutoff_ms, _event_archive_policy) do
    cutoff_ms
    |> retention_catalog_cutoff_edge_hour_keys()
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp retention_catalog_cutoff_edge_hour_keys(cutoff_ms) when is_integer(cutoff_ms) do
    # The retention boundary can split the current cutoff hour while the hour
    # immediately before it is fully expired. Load both by key instead of
    # falling back to a full CameraIndex load in the planner hot path.
    [cutoff_hour_key(cutoff_ms - @hour_ms), cutoff_hour_key(cutoff_ms)]
  end

  defp retention_catalog_cutoff_edge_hour_keys(_cutoff_ms), do: []

  defp cutoff_hour_end_ms(cutoff_ms) do
    with hour_key when is_binary(hour_key) <- cutoff_hour_key(cutoff_ms),
         {:ok, hour_end_ms} <- StorageLayout.hour_end_ms(hour_key) do
      hour_end_ms
    else
      _other -> cutoff_ms
    end
  end

  defp cutoff_hour_key(cutoff_ms) do
    with {:ok, relative} <- StorageLayout.archive_fmp4_relative_for_unix_ms(cutoff_ms),
         hour_key <- Path.dirname(relative),
         true <- StorageLayout.valid_hour_key?(hour_key) do
      hour_key
    else
      _other -> nil
    end
  end

  defp positive_count?(value) when is_integer(value), do: value > 0
  defp positive_count?(_value), do: false

  defp retention_catalog_summary_hour_dirs(
         catalog,
         volume,
         camera_name,
         base_dir,
         cutoff_ms,
         filesystem_fallback?,
         changed_hours,
         event_archive_policy
       ) do
    deleted_hour_keys = retention_catalog_deleted_hour_keys(catalog, camera_name)

    changed_hours =
      if is_map(changed_hours) do
        changed_hours
      else
        retention_catalog_camera_hours(catalog, camera_name) || %{}
      end

    case retention_catalog_camera_summary(catalog, camera_name) do
      {:hours, hours} when is_map(hours) ->
        {:ok,
         hours
         |> retention_catalog_candidate_hour_dirs(volume, base_dir, cutoff_ms, deleted_hour_keys)
         |> Kernel.++(retention_cutoff_hour_dirs(base_dir, cutoff_ms, deleted_hour_keys))
         |> uniq_retention_hour_dirs()}

      {:summary, summary} when is_map(summary) ->
        # VolumeIndex is only a coarse upper-level summary. It can decide that a
        # lower level must be checked, but it must not synthesize delete work on
        # its own. Exact candidates come from native CIDX/HIDX actual state plus
        # changed HourIndex summaries cached from recent retention mutations.
        if retention_catalog_summary_needs_cleanup?(summary, cutoff_ms) do
          cond do
            event_archive_policy_enabled?(event_archive_policy) ->
              edge_hour_keys =
                retention_catalog_summary_cleanup_hour_keys(
                  summary,
                  cutoff_ms,
                  event_archive_policy
                )

              # Event retention still needs the full expired candidate workset:
              # coarse summary edge hours are only the boundary overlay that must
              # be reloaded from HIDX actual, not the whole delete plan.
              case retention_catalog_summary_existing_hour_dirs(
                     volume,
                     camera_name,
                     base_dir,
                     cutoff_ms,
                     deleted_hour_keys,
                     edge_hour_keys
                   ) do
                {:ok, existing_dirs} when is_list(existing_dirs) ->
                  case missing_retention_hour_keys(edge_hour_keys, existing_dirs, changed_hours) do
                    [] -> {:ok, existing_dirs}
                    hour_keys -> {:ok_with_hour_keys, existing_dirs, hour_keys}
                  end

                _other ->
                  {:ok, []}
              end

            filesystem_fallback? ->
              case retention_catalog_summary_recovery_hour_keys(summary, cutoff_ms) do
                [] -> :unknown
                hour_keys -> {:hour_keys, hour_keys}
              end

            true ->
              edge_hour_keys =
                retention_catalog_summary_cleanup_hour_keys(
                  summary,
                  cutoff_ms,
                  event_archive_policy
                )

              # Do not fall back to a full CameraIndex candidate load when the
              # per-camera workset exists but its edge TTL just expired. That
              # path reloaded the same .cidx data for every cursor slice and
              # made planner runtime explode after cache warmup. Stale workset
              # data is only used for already-known candidates; exact edge
              # hours are still loaded below via edge_hour_keys.
              existing_hour_dirs =
                case retention_catalog_cached_existing_hour_dirs(
                       catalog,
                       volume,
                       camera_name,
                       base_dir,
                       cutoff_ms,
                       deleted_hour_keys,
                       edge_hour_keys
                     ) do
                  {:ok, existing_dirs} ->
                    {:ok, existing_dirs}

                  :missing ->
                    retention_catalog_summary_existing_hour_dirs(
                      volume,
                      camera_name,
                      base_dir,
                      cutoff_ms,
                      deleted_hour_keys,
                      edge_hour_keys
                    )
                end

              case existing_hour_dirs do
                {:ok, existing_dirs} when is_list(existing_dirs) ->
                  case missing_retention_hour_keys(edge_hour_keys, existing_dirs, changed_hours) do
                    [] -> {:ok, existing_dirs}
                    hour_keys -> {:ok_with_hour_keys, existing_dirs, hour_keys}
                  end

                _other ->
                  {:ok, []}
              end
          end
        else
          changed_dirs =
            case changed_hours do
              hours when is_map(hours) ->
                hours
                |> retention_catalog_candidate_hour_dirs(
                  volume,
                  base_dir,
                  cutoff_ms,
                  deleted_hour_keys
                )

              _missing_or_unavailable ->
                []
            end

          if changed_dirs == [] do
            {:ok, []}
          else
            {:ok,
             changed_dirs
             |> uniq_retention_hour_dirs()}
          end
        end

      :missing ->
        if filesystem_fallback?, do: :unknown, else: {:ok, []}

      :unknown ->
        :unknown
    end
  end

  defp event_archive_policy_enabled?(%{enabled?: true}), do: true
  defp event_archive_policy_enabled?(_event_archive_policy), do: false

  defp retention_catalog_cached_existing_hour_dirs(
         %{cache_key: cache_key, camera_cache_ttl_ms: ttl_ms},
         volume,
         camera_name,
         base_dir,
         cutoff_ms,
         deleted_hour_keys,
         overlay_hour_keys
       ) do
    table = ensure_retention_catalog_cache_table()
    camera_key = retention_catalog_camera_key(cache_key, camera_name)
    now_ms = System.monotonic_time(:millisecond)

    case cached_retention_catalog_camera_workset(
           table,
           camera_key,
           now_ms,
           ttl_ms,
           deleted_hour_keys,
           false
         ) do
      {:ok, hours} when is_map(hours) and map_size(hours) > 0 ->
        {:ok,
         cached_retention_catalog_existing_hour_dirs(
           hours,
           volume,
           base_dir,
           cutoff_ms,
           deleted_hour_keys,
           overlay_hour_keys
         )}

      {:ok, _empty_hours} ->
        :missing

      :expired ->
        case stale_retention_catalog_camera_workset(table, camera_key, deleted_hour_keys) do
          {:ok, hours} when is_map(hours) and map_size(hours) > 0 ->
            {:ok,
             cached_retention_catalog_existing_hour_dirs(
               hours,
               volume,
               base_dir,
               cutoff_ms,
               deleted_hour_keys,
               overlay_hour_keys
             )}

          {:ok, _empty_hours} ->
            :missing

          :missing ->
            :missing
        end

      _missing ->
        :missing
    end
  end

  defp retention_catalog_cached_existing_hour_dirs(
         _catalog,
         _volume,
         _camera_name,
         _base_dir,
         _cutoff_ms,
         _deleted_hour_keys,
         _overlay_hour_keys
       ),
       do: :missing

  defp cached_retention_catalog_existing_hour_dirs(
         hours,
         volume,
         base_dir,
         cutoff_ms,
         deleted_hour_keys,
         _overlay_hour_keys
       )
       when is_map(hours) do
    hours
    |> retention_catalog_candidate_hour_dirs(
      volume,
      base_dir,
      cutoff_ms,
      deleted_hour_keys,
      %{}
    )
    |> uniq_retention_hour_dirs()
  end

  defp retention_catalog_summary_existing_hour_dirs(
         volume,
         camera_name,
         base_dir,
         cutoff_ms,
         deleted_hour_keys,
         overlay_hour_keys
       ) do
    overlay_hours = Map.new(overlay_hour_keys, &{&1, true})

    case ActualIndexState.cidx_camera_snapshot(volume, camera_name, actual_index_retention_opts()) do
      {:ok, %{hours: snapshot_hours}} when is_map(snapshot_hours) ->
        {hours, missing_generation_count} =
          retention_catalog_cidx_actual_snapshot_hours(
            volume,
            camera_name,
            snapshot_hours,
            deleted_hour_keys
          )

        if missing_generation_count > 0 do
          increment_retention_catalog_cache_counter(:workset_missing_generation_rejected)
        end

        base_dirs =
          hours
          |> retention_catalog_candidate_hour_dirs(
            volume,
            base_dir,
            cutoff_ms,
            deleted_hour_keys,
            overlay_hours
          )

        overlay_dirs =
          retention_catalog_hidx_overlay_hour_dirs(
            volume,
            camera_name,
            base_dir,
            cutoff_ms,
            deleted_hour_keys,
            overlay_hour_keys
          )

        {:ok,
         (base_dirs ++ overlay_dirs)
         |> uniq_retention_hour_dirs()}

      _missing ->
        overlay_dirs =
          retention_catalog_hidx_overlay_hour_dirs(
            volume,
            camera_name,
            base_dir,
            cutoff_ms,
            deleted_hour_keys,
            overlay_hour_keys
          )

        if overlay_dirs == [] do
          enqueue_catalog_repair(volume, camera_name, :missing_retention_catalog_camera)
        end

        {:ok, overlay_dirs}
    end
  end

  defp retention_catalog_hidx_overlay_hour_dirs(
         volume,
         camera_name,
         base_dir,
         cutoff_ms,
         deleted_hour_keys,
         overlay_hour_keys
       ) do
    volume
    |> load_retention_catalog_camera_workset_hour_keys(
      camera_name,
      deleted_hour_keys,
      overlay_hour_keys
    )
    |> retention_catalog_candidate_hour_dirs(
      volume,
      base_dir,
      cutoff_ms,
      deleted_hour_keys
    )
    |> uniq_retention_hour_dirs()
  end

  defp retention_catalog_summary_recovery_hour_keys(summary, cutoff_ms) when is_map(summary) do
    summary
    |> retention_catalog_summary_edge_hour_keys()
    |> Kernel.++(retention_catalog_cutoff_edge_hour_keys(cutoff_ms))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp missing_retention_hour_keys(hour_keys, hour_dirs, changed_hours)
       when is_list(hour_keys) do
    existing =
      hour_dirs
      |> List.wrap()
      |> Enum.reduce(MapSet.new(), fn
        %{hour_key: hour_key}, acc when is_binary(hour_key) -> MapSet.put(acc, hour_key)
        %{"hour_key" => hour_key}, acc when is_binary(hour_key) -> MapSet.put(acc, hour_key)
        _hour_dir, acc -> acc
      end)
      |> MapSet.union(changed_hour_key_set(changed_hours))

    Enum.reject(hour_keys, &MapSet.member?(existing, &1))
  end

  defp missing_retention_hour_keys(_hour_keys, _hour_dirs, _changed_hours), do: []

  defp changed_hour_key_set(changed_hours) when is_map(changed_hours) do
    changed_hours
    |> Map.keys()
    |> Enum.reduce(MapSet.new(), fn
      hour_key, acc when is_binary(hour_key) -> MapSet.put(acc, hour_key)
      _hour_key, acc -> acc
    end)
  end

  defp changed_hour_key_set(_changed_hours), do: MapSet.new()

  defp retention_catalog_candidate_hour_dirs(
         hours,
         volume,
         base_dir,
         cutoff_ms,
         deleted_hour_keys
       )
       when is_map(hours) do
    retention_catalog_candidate_hour_dirs(
      hours,
      volume,
      base_dir,
      cutoff_ms,
      deleted_hour_keys,
      %{}
    )
  end

  defp retention_catalog_candidate_hour_dirs(
         hours,
         volume,
         base_dir,
         cutoff_ms,
         deleted_hour_keys,
         overlay_hours
       )
       when is_map(hours) do
    Enum.flat_map(hours, fn {hour_key, placements} ->
      if retention_catalog_candidate_hour_skipped?(hour_key, deleted_hour_keys, overlay_hours) do
        []
      else
        placements = retention_catalog_active_placements(placements)
        retention_catalog_candidate_hour_dir(hour_key, placements, volume, base_dir, cutoff_ms)
      end
    end)
  end

  defp retention_catalog_candidate_hour_subset(hours, cutoff_ms, deleted_hour_keys)
       when is_map(hours) do
    cutoff_hour_key = cutoff_hour_key(cutoff_ms)

    Enum.reduce(hours, %{}, fn {hour_key, placements}, acc ->
      placements = retention_catalog_active_placements(placements)

      if retention_catalog_deleted_hour_key?(deleted_hour_keys, hour_key) or
           placements == [] or
           (hour_key != cutoff_hour_key and
              not catalog_hour_needs_retention?(hour_key, placements, cutoff_ms)) do
        acc
      else
        Map.put(acc, hour_key, placements)
      end
    end)
  end

  defp retention_catalog_candidate_hour_subset(_hours, _cutoff_ms, _deleted_hour_keys), do: %{}

  defp retention_catalog_candidate_hour_skipped?(hour_key, deleted_hour_keys, overlay_hours) do
    retention_catalog_deleted_hour_key?(deleted_hour_keys, hour_key) or
      retention_catalog_overlay_hour_key?(overlay_hours, hour_key)
  end

  defp retention_catalog_deleted_hour_key?(%MapSet{} = hour_keys, hour_key)
       when is_binary(hour_key),
       do: MapSet.member?(hour_keys, hour_key)

  defp retention_catalog_deleted_hour_key?(_hour_keys, _hour_key), do: false

  defp retention_catalog_overlay_hour_key?(overlay_hours, hour_key)
       when is_map(overlay_hours) and is_binary(hour_key),
       do: map_size(overlay_hours) > 0 and Map.has_key?(overlay_hours, hour_key)

  defp retention_catalog_overlay_hour_key?(_overlay_hours, _hour_key), do: false

  defp retention_catalog_candidate_hour_dir(hour_key, placements, volume, base_dir, cutoff_ms) do
    if catalog_hour_needs_retention?(hour_key, placements, cutoff_ms) do
      Enum.flat_map(
        placements,
        &retention_catalog_placement_hour_dir(volume, base_dir, hour_key, &1)
      )
    else
      []
    end
  end

  defp retention_catalog_active_placements(placements) do
    placements
    |> List.wrap()
    |> Enum.reject(&retention_catalog_delete_queue_pending?/1)
  end

  defp retention_catalog_valid_hours_generation?(hours) when is_map(hours) do
    Enum.all?(hours, fn {_hour_key, placements} ->
      placements
      |> List.wrap()
      |> Enum.all?(&retention_catalog_valid_placement_generation?/1)
    end)
  end

  defp retention_catalog_valid_hours_generation?(_hours), do: false

  defp retention_catalog_valid_placement_generation?(%{generation: generation})
       when is_integer(generation),
       do: true

  defp retention_catalog_valid_placement_generation?(_placement), do: false

  defp retention_catalog_delete_queue_pending?(placement) when is_map(placement) do
    Map.get(placement, @retention_delete_queue_pending_key) == true
  end

  defp retention_catalog_delete_queue_pending?(_placement), do: false

  defp retention_catalog_placement_hour_dir(
         volume,
         base_dir,
         hour_key,
         %{hour_path: hour_path} = placement
       )
       when is_binary(hour_path) do
    hour_path =
      case Path.type(hour_path) do
        :absolute -> hour_path
        _relative -> Path.join(volume.root, hour_path)
      end

    retention_indexed_hour_dir(
      hour_key,
      hour_path,
      retention_hour_metadata_from_placement(placement),
      :catalog_hours
    ) ++
      retention_storage_layout_hour_dir(base_dir, hour_key,
        stat: false,
        source: :catalog_layout_path
      )
  end

  defp retention_catalog_placement_hour_dir(_volume, base_dir, hour_key, _placement) do
    retention_storage_layout_hour_dir(base_dir, hour_key,
      stat: false,
      source: :catalog_storage_layout
    )
  end

  defp retention_cutoff_hour_dirs(base_dir, cutoff_ms, deleted_hour_keys) do
    with {:ok, relative} <- StorageLayout.archive_fmp4_relative_for_unix_ms(cutoff_ms),
         hour_key <- Path.dirname(relative),
         true <- StorageLayout.valid_hour_key?(hour_key),
         false <- MapSet.member?(deleted_hour_keys, hour_key) do
      retention_storage_layout_hour_dir(base_dir, hour_key,
        stat: false,
        source: :cutoff_synthetic
      )
    else
      _other -> []
    end
  end

  defp normalize_positive_int(value, _default) when is_integer(value) and value > 0, do: value
  defp normalize_positive_int(_value, default), do: default

  defp retention_volume_cleanup_concurrency(volume_count) when is_integer(volume_count) do
    configured =
      RuntimeEnv.app_env_int(
        :retention_volume_cleanup_concurrency,
        @default_retention_volume_cleanup_concurrency,
        1
      )

    configured
    |> min(max(volume_count, 1))
    |> max(1)
  end

  defp retention_storage_layout_hour_dir(base_dir, hour_key, opts) do
    if Keyword.get(opts, :stat, true) do
      source = Keyword.get(opts, :source, :retention_storage_layout_hour_dir)

      case StorageLayout.hour_dir_for_key(base_dir, hour_key, source: source) do
        {:ok, hour_dir} -> [maybe_put_retention_hour_source(hour_dir, Keyword.get(opts, :source))]
        :error -> []
      end
    else
      retention_storage_layout_hour_dir_no_stat(base_dir, hour_key, Keyword.get(opts, :source))
    end
  end

  defp retention_storage_layout_hour_dir_no_stat(base_dir, hour_key, source)
       when is_binary(base_dir) and is_binary(hour_key) do
    if StorageLayout.valid_hour_key?(hour_key) do
      [
        %{
          hour_key: hour_key,
          path: Path.join([base_dir | String.split(hour_key, "/", trim: true)]),
          metadata: %{}
        }
        |> maybe_put_retention_hour_source(source)
      ]
    else
      []
    end
  end

  defp retention_storage_layout_hour_dir_no_stat(_base_dir, _hour_key, _source), do: []

  defp retention_filesystem_candidate_hour_dirs(base_dir, cutoff_ms) do
    with {:ok, relative} <- StorageLayout.archive_fmp4_relative_for_unix_ms(cutoff_ms),
         cutoff_hour_key <- Path.dirname(relative),
         true <- StorageLayout.valid_hour_key?(cutoff_hour_key),
         {:ok, cutoff} <- parse_hour_key(cutoff_hour_key) do
      base_dir
      |> safe_ls()
      |> Enum.flat_map(&retention_filesystem_year_dirs(base_dir, &1, cutoff))
      |> Enum.sort_by(& &1.hour_key)
    else
      _other -> []
    end
  end

  defp retention_filesystem_year_dirs(base_dir, year_name, cutoff) do
    with {:ok, year} <- parse_fixed_int(year_name, 4),
         true <- year <= cutoff.year,
         year_path = Path.join(base_dir, year_name),
         {:ok, %{type: :directory}} <-
           RawFileIO.stat_optional(year_path, source: :retention_filesystem_year_dir) do
      year_path
      |> safe_ls()
      |> Enum.flat_map(&retention_filesystem_month_dirs(base_dir, year_name, year, &1, cutoff))
    else
      _other -> []
    end
  end

  defp retention_filesystem_month_dirs(base_dir, year_name, year, month_name, cutoff) do
    month_limit = if year == cutoff.year, do: cutoff.month, else: 12

    with {:ok, month} <- parse_fixed_int(month_name, 2),
         true <- month >= 1 and month <= month_limit,
         month_path = Path.join([base_dir, year_name, month_name]),
         {:ok, %{type: :directory}} <-
           RawFileIO.stat_optional(month_path, source: :retention_filesystem_month_dir) do
      month_path
      |> safe_ls()
      |> Enum.flat_map(
        &retention_filesystem_day_dirs(base_dir, year_name, month_name, year, month, &1, cutoff)
      )
    else
      _other -> []
    end
  end

  defp retention_filesystem_day_dirs(
         base_dir,
         year_name,
         month_name,
         year,
         month,
         day_name,
         cutoff
       ) do
    day_limit =
      if year == cutoff.year and month == cutoff.month do
        cutoff.day
      else
        Date.days_in_month(Date.new!(year, month, 1))
      end

    with {:ok, day} <- parse_fixed_int(day_name, 2),
         true <- day >= 1 and day <= day_limit,
         {:ok, _date} <- Date.new(year, month, day),
         day_path = Path.join([base_dir, year_name, month_name, day_name]),
         {:ok, %{type: :directory}} <-
           RawFileIO.stat_optional(day_path, source: :retention_filesystem_day_dir) do
      day_path
      |> safe_ls()
      |> Enum.flat_map(
        &retention_filesystem_hour_dir(
          base_dir,
          year_name,
          month_name,
          day_name,
          year,
          month,
          day,
          &1,
          cutoff
        )
      )
    else
      _other -> []
    end
  end

  defp retention_filesystem_hour_dir(
         base_dir,
         year_name,
         month_name,
         day_name,
         year,
         month,
         day,
         hour_name,
         cutoff
       ) do
    hour_limit =
      if year == cutoff.year and month == cutoff.month and day == cutoff.day do
        cutoff.hour
      else
        23
      end

    with {:ok, hour} <- parse_fixed_int(hour_name, 2),
         true <- hour >= 0 and hour <= hour_limit,
         hour_key = Path.join([year_name, month_name, day_name, hour_name]),
         {:ok, hour_dir} <-
           StorageLayout.hour_dir_for_key(base_dir, hour_key,
             source: :retention_filesystem_hour_dir
           ) do
      [maybe_put_retention_hour_source(hour_dir, :filesystem_fallback)]
    else
      _other -> []
    end
  end

  defp parse_hour_key(hour_key) do
    with [year_name, month_name, day_name, hour_name] <- String.split(hour_key, "/", trim: true),
         {:ok, year} <- parse_fixed_int(year_name, 4),
         {:ok, month} <- parse_fixed_int(month_name, 2),
         {:ok, day} <- parse_fixed_int(day_name, 2),
         {:ok, hour} <- parse_fixed_int(hour_name, 2),
         {:ok, _date} <- Date.new(year, month, day) do
      {:ok, %{year: year, month: month, day: day, hour: hour}}
    else
      _other -> :error
    end
  end

  defp parse_fixed_int(value, size) when is_binary(value) and byte_size(value) == size do
    case Integer.parse(value) do
      {parsed, ""} -> {:ok, parsed}
      _other -> :error
    end
  end

  defp parse_fixed_int(_value, _size), do: :error

  defp retention_indexed_hour_dir(hour_key, hour_path, metadata, source)
       when is_binary(hour_key) and is_binary(hour_path) do
    if StorageLayout.valid_hour_key?(hour_key) do
      [
        %{hour_key: hour_key, path: hour_path, metadata: metadata}
        |> maybe_put_retention_hour_source(source)
      ]
    else
      []
    end
  end

  defp maybe_put_retention_hour_source(hour_dir, source)
       when is_map(hour_dir) and is_atom(source),
       do: Map.put(hour_dir, :source, source)

  defp maybe_put_retention_hour_source(hour_dir, _source), do: hour_dir

  defp retention_hour_metadata_from_placement(placement) when is_map(placement) do
    placement
    |> Map.take([:index_file, :generation])
    |> Map.put(:bytes, placement_bytes_estimate(placement))
    |> Map.put(:files, placement_files_estimate(placement))
    |> drop_nil_map_values()
  end

  defp retention_hour_metadata_from_placement(_placement), do: %{}

  defp placement_bytes_estimate(%{bytes: bytes}) when is_integer(bytes) and bytes > 0,
    do: bytes

  defp placement_bytes_estimate(%{summary: %{bytes: bytes}})
       when is_integer(bytes) and bytes > 0,
       do: bytes

  defp placement_bytes_estimate(_placement), do: nil

  defp placement_files_estimate(%{segment_count: count}) when is_integer(count) and count > 0,
    do: count

  defp placement_files_estimate(%{summary: %{count: count}})
       when is_integer(count) and count > 0,
       do: count

  defp placement_files_estimate(_placement), do: nil

  defp uniq_retention_hour_dirs(hour_dirs) when is_list(hour_dirs) do
    hour_dirs
    |> Enum.uniq_by(&{&1.hour_key, &1.path})
    |> Enum.sort_by(& &1.hour_key)
  end

  defp catalog_hour_needs_retention?(hour_key, placements, cutoff_ms) do
    placements = retention_catalog_active_placements(placements)

    if placements == [] do
      false
    else
      catalog_hour_needs_retention_for_active_placements?(hour_key, placements, cutoff_ms)
    end
  end

  defp catalog_hour_needs_retention_for_active_placements?(hour_key, placements, cutoff_ms) do
    case StorageLayout.hour_end_ms(hour_key) do
      {:ok, hour_end_ms} when hour_end_ms < cutoff_ms ->
        true

      _other ->
        Enum.any?(placements, &placement_needs_retention?(&1, cutoff_ms))
    end
  end

  defp cleanup_storage_hour(
         volume,
         camera_name,
         base_dir,
         %{hour_key: hour_key, path: hour_path} = hour_dir,
         retention_ms,
         now_ms,
         result,
         active_paths,
         event_archive_policy
       ) do
    hour_metadata = Map.get(hour_dir, :metadata, %{})
    hour_source = Map.get(hour_dir, :source)

    case StorageLayout.hour_end_ms(hour_key) do
      {:ok, hour_end_ms} when now_ms - hour_end_ms > retention_ms ->
        if active_path_under?(active_paths, hour_path) or
             event_archive_hour_protected?(
               event_archive_policy,
               hour_end_ms - @hour_ms,
               hour_end_ms
             ) do
          cleanup_storage_hour_segments(
            volume,
            camera_name,
            base_dir,
            hour_key,
            hour_path,
            retention_ms,
            now_ms,
            result,
            active_paths,
            hour_metadata,
            hour_source,
            event_archive_policy
          )
        else
          before_dirs_left = result.expired_dirs_left

          result =
            delete_expired_hour_dir(
              volume,
              camera_name,
              base_dir,
              hour_key,
              hour_path,
              result,
              hour_bytes_estimate(hour_metadata),
              metadata: hour_metadata,
              source: Map.get(hour_dir, :source)
            )

          if result.delete_mode == :sync and result.expired_dirs_left < before_dirs_left do
            prune_empty_parent_dirs(hour_path, base_dir, result)
          end

          result
        end

      {:ok, _hour_end_ms} ->
        cleanup_storage_hour_segments(
          volume,
          camera_name,
          base_dir,
          hour_key,
          hour_path,
          retention_ms,
          now_ms,
          result,
          active_paths,
          hour_metadata,
          hour_source,
          event_archive_policy
        )

      {:error, _reason} ->
        result
    end
  end

  defp cleanup_storage_hour_segments(
         volume,
         camera_name,
         base_dir,
         hour_key,
         hour_path,
         retention_ms,
         now_ms,
         result,
         active_paths,
         hour_metadata,
         _hour_source,
         event_archive_policy
       ) do
    before_hour_changed? = MapSet.member?(result.changed_hour_keys, hour_key)
    before_deleted_segment_paths = result.deleted_segment_paths

    {:ok, result} =
      cleanup_storage_actual_hour_segments(
        volume,
        camera_name,
        base_dir,
        hour_key,
        hour_path,
        retention_ms,
        now_ms,
        result,
        active_paths,
        hour_metadata,
        event_archive_policy,
        before_hour_changed?,
        before_deleted_segment_paths
      )

    result
  end

  defp cleanup_storage_actual_hour_segments(
         volume,
         camera_name,
         base_dir,
         hour_key,
         hour_path,
         retention_ms,
         now_ms,
         result,
         active_paths,
         hour_metadata,
         event_archive_policy,
         before_hour_changed?,
         before_deleted_segment_paths
       ) do
    cond do
      result.expired_files_left <= 0 ->
        {:ok, result}

      true ->
        case actual_plan_segment_candidates(hour_metadata) do
          [_candidate | _] = candidates ->
            result =
              delete_actual_hour_candidates(
                volume,
                camera_name,
                base_dir,
                hour_key,
                hour_path,
                retention_ms,
                now_ms,
                result,
                active_paths,
                event_archive_policy,
                before_hour_changed?,
                before_deleted_segment_paths,
                candidates
              )

            {:ok, result}

          [] ->
            actual_index_cleanup_storage_hour_segments(
              volume,
              camera_name,
              base_dir,
              hour_key,
              hour_path,
              retention_ms,
              now_ms,
              result,
              active_paths,
              event_archive_policy,
              before_hour_changed?,
              before_deleted_segment_paths
            )
        end
    end
  end

  defp actual_index_cleanup_storage_hour_segments(
         volume,
         camera_name,
         base_dir,
         hour_key,
         hour_path,
         retention_ms,
         now_ms,
         result,
         active_paths,
         event_archive_policy,
         before_hour_changed?,
         before_deleted_segment_paths
       ) do
    case ActualIndexState.hidx_hour_snapshot(
           volume,
           camera_name,
           hour_key,
           hour_path,
           actual_index_retention_opts(hour_key)
         ) do
      {:ok, %{status: :present}} ->
        cutoff_ms = max(now_ms - retention_ms, 0)

        candidates =
          ActualIndexState.retention_hour_candidates(
            volume.id,
            camera_name,
            hour_key,
            cutoff_ms,
            result.expired_files_left
          )

        result =
          delete_actual_hour_candidates(
            volume,
            camera_name,
            base_dir,
            hour_key,
            hour_path,
            retention_ms,
            now_ms,
            result,
            active_paths,
            event_archive_policy,
            before_hour_changed?,
            before_deleted_segment_paths,
            candidates
          )

        {:ok, result}

      {:deleted, _snapshot} ->
        {:ok, result}

      :not_found ->
        {:ok, result}

      _unavailable ->
        {:ok, result}
    end
  end

  defp actual_plan_segment_candidates(%{actual_candidates: candidates}) when is_list(candidates),
    do: candidates

  defp actual_plan_segment_candidates(_metadata), do: []

  defp delete_actual_hour_candidates(
         volume,
         camera_name,
         base_dir,
         hour_key,
         hour_path,
         retention_ms,
         now_ms,
         result,
         active_paths,
         event_archive_policy,
         before_hour_changed?,
         before_deleted_segment_paths,
         candidates
       ) do
    event_ranges = event_archive_ranges_for_hour(event_archive_policy, hour_path)

    result =
      result
      |> put_preview_delete_context(volume, camera_name, hour_key, hour_path)
      |> then(fn result ->
        Enum.reduce_while(candidates, result, fn candidate, result ->
          case cleanup_storage_actual_index_segment(
                 volume.id,
                 camera_name,
                 hour_key,
                 hour_path,
                 candidate,
                 retention_ms,
                 now_ms,
                 result,
                 active_paths,
                 event_archive_policy,
                 event_ranges
               ) do
            {:cont, result} -> {:cont, result}
            {:halt, result} -> {:halt, result}
          end
        end)
      end)
      |> clear_preview_delete_context()

    if MapSet.member?(result.changed_hour_keys, hour_key) and not before_hour_changed? do
      deleted_filenames =
        result.deleted_segment_paths
        |> MapSet.difference(before_deleted_segment_paths)
        |> Enum.map(&Path.basename/1)

      result =
        put_changed_hour_index(
          result,
          volume,
          camera_name,
          hour_key,
          hour_path,
          :native_actual_state_dirty,
          deleted_filenames
        )

      if result.delete_mode == :sync do
        remove_empty_dir(Path.join(hour_path, ".previews"), result)
        remove_empty_dir(hour_path, result)
        prune_empty_parent_dirs(hour_path, base_dir, result)
      end

      result
    else
      result
    end
  end

  defp active_write_paths_by_volume_camera(status_snapshot) do
    status_snapshot.volumes
    |> Enum.flat_map(fn volume ->
      volume
      |> Map.get(:activeWrites, [])
      |> Enum.flat_map(fn write ->
        case {Map.get(write, :cameraName), Map.get(write, :path)} do
          {camera_name, path} when is_binary(camera_name) and is_binary(path) ->
            [{{volume.id, camera_name}, Path.expand(path)}]

          _other ->
            []
        end
      end)
    end)
    |> Enum.group_by(fn {key, _path} -> key end, fn {_key, path} -> path end)
    |> Map.new(fn {key, paths} ->
      {key, MapSet.new(paths)}
    end)
  end

  defp active_path_under?(active_paths, path) do
    root = Path.expand(path)

    Enum.any?(active_paths, fn active_path ->
      active_path == root or String.starts_with?(active_path, root <> "/")
    end)
  end

  defp cleanup_storage_actual_index_segment(
         volume_id,
         camera_name,
         hour_key,
         hour_path,
         candidate,
         retention_ms,
         now_ms,
         result,
         active_paths,
         event_archive_policy,
         event_ranges
       )
       when is_map(candidate) do
    cleanup_storage_segment(
      volume_id,
      camera_name,
      hour_key,
      hour_path,
      actual_index_candidate_file_name(candidate),
      actual_index_candidate_int(candidate, :unix_ms),
      actual_index_candidate_int(candidate, :bytes),
      actual_index_candidate_int(candidate, :duration_ms),
      retention_ms,
      now_ms,
      result,
      active_paths,
      event_archive_policy,
      event_ranges
    )
  end

  defp cleanup_storage_actual_index_segment(
         _volume_id,
         _camera_name,
         _hour_key,
         _hour_path,
         _candidate,
         _retention_ms,
         _now_ms,
         result,
         _active_paths,
         _event_archive_policy,
         _event_ranges
       ),
       do: {:cont, result}

  defp actual_index_candidate_file_name(candidate) do
    cond do
      is_binary(actual_index_candidate_value(candidate, :segment_id)) ->
        actual_index_candidate_value(candidate, :segment_id)

      is_binary(actual_index_candidate_value(candidate, :path)) ->
        candidate
        |> actual_index_candidate_value(:path)
        |> Path.basename()

      true ->
        nil
    end
  end

  defp actual_index_candidate_int(candidate, key) do
    case actual_index_candidate_value(candidate, key) do
      value when is_integer(value) ->
        value

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {parsed, ""} -> parsed
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp actual_index_candidate_value(candidate, :segment_id) do
    Map.get(candidate, :segment_id) ||
      Map.get(candidate, :segmentId) ||
      Map.get(candidate, "segment_id") ||
      Map.get(candidate, "segmentId")
  end

  defp actual_index_candidate_value(candidate, :unix_ms) do
    Map.get(candidate, :unix_ms) ||
      Map.get(candidate, :unixMs) ||
      Map.get(candidate, "unix_ms") ||
      Map.get(candidate, "unixMs")
  end

  defp actual_index_candidate_value(candidate, :duration_ms) do
    Map.get(candidate, :duration_ms) ||
      Map.get(candidate, :durationMs) ||
      Map.get(candidate, "duration_ms") ||
      Map.get(candidate, "durationMs")
  end

  defp actual_index_candidate_value(candidate, key) do
    Map.get(candidate, key) || Map.get(candidate, to_string(key))
  end

  defp cleanup_storage_segment(
         _volume_id,
         _camera_name,
         _hour_key,
         _hour_path,
         file_name,
         _segment_unix_ms,
         _segment_size,
         _segment_duration_ms,
         _retention_ms,
         _now_ms,
         result,
         _active_paths,
         _event_archive_policy,
         _event_ranges
       )
       when not is_binary(file_name) do
    {:cont, result}
  end

  defp cleanup_storage_segment(
         volume_id,
         camera_name,
         hour_key,
         hour_path,
         file_name,
         segment_unix_ms,
         segment_size,
         segment_duration_ms,
         retention_ms,
         now_ms,
         result,
         active_paths,
         event_archive_policy,
         event_ranges
       ) do
    case retention_segment_unix_ms(file_name, segment_unix_ms) do
      {:ok, segment_unix_ms} when now_ms - segment_unix_ms > retention_ms ->
        segment_path = Path.join(hour_path, file_name)

        result =
          if active_path?(active_paths, segment_path) or
               event_archive_segment_protected?(
                 event_archive_policy,
                 event_ranges,
                 segment_unix_ms,
                 segment_duration_ms || Map.get(result, :segment_duration_ms)
               ) do
            result
          else
            deleted_count_before = MapSet.size(result.deleted_segment_paths)

            result =
              delete_expired_file(
                segment_path,
                result,
                segment_size,
                volume_id: volume_id,
                camera: camera_name,
                hour_key: hour_key,
                hour_path: hour_path,
                segment_id: file_name
              )

            result = delete_adjacent_previews(hour_path, file_name, result)
            maybe_mark_changed_hour(result, hour_key, deleted_count_before)
          end

        if cleanup_budget_exhausted?(result) do
          {:halt, result}
        else
          {:cont, result}
        end

      {:ok, _segment_unix_ms} ->
        {:halt, result}

      {:error, _reason} ->
        {:cont, result}
    end
  end

  defp active_path?(active_paths, path) do
    MapSet.member?(active_paths, Path.expand(path))
  end

  defp retention_segment_unix_ms(_file_name, unix_ms) when is_integer(unix_ms) and unix_ms >= 0 do
    {:ok, unix_ms}
  end

  defp retention_segment_unix_ms(file_name, _unix_ms) do
    case Timestamps.parse_segment_filename_unix_ms(file_name) do
      {:ok, unix_ms} -> {:ok, unix_ms}
      {:error, _reason} -> Timestamps.parse_segment_filename(file_name)
    end
    |> case do
      {:ok, unix_ms} when is_integer(unix_ms) and unix_ms >= 1_000_000_000_000 ->
        {:ok, unix_ms}

      {:ok, unix} when is_integer(unix) and unix >= 0 ->
        {:ok, unix * 1_000}

      {:error, _reason} = error ->
        error
    end
  end

  defp retention_configured_segment_duration_ms(duration)
       when is_number(duration) and duration > 0 do
    duration
    |> Kernel.*(1_000)
    |> round()
  end

  defp retention_configured_segment_duration_ms(_duration), do: 1

  defp put_preview_delete_context(result, %Volume{} = volume, hour_path) do
    put_preview_delete_context(result, volume, nil, nil, hour_path)
  end

  defp put_preview_delete_context(result, %Volume{} = volume, camera_name, hour_key, hour_path) do
    Map.put(result, :preview_delete_context, %{
      volume: volume,
      volume_id: volume.id,
      volume_root: volume.root,
      writer_id: HourIndex.writer_id_for_volume(volume),
      camera: camera_name,
      hour_key: hour_key,
      hour_path: hour_path,
      preview_dir: Path.join(hour_path, ".previews"),
      status: :not_loaded,
      previews: []
    })
  end

  defp clear_preview_delete_context(result), do: Map.delete(result, :preview_delete_context)

  defp delete_adjacent_previews(hour_path, file_name, result) do
    {preview_paths, result} = adjacent_preview_paths(hour_path, file_name, result)

    Enum.reduce(preview_paths, result, fn preview_path, result ->
      delete_file_for_disk_metrics(preview_path, result)
    end)
  end

  defp adjacent_preview_paths(
         hour_path,
         file_name,
         %{preview_delete_context: %{hour_path: hour_path}} = result
       ) do
    {context, result} = ensure_preview_delete_context_loaded(result)

    paths =
      context.previews
      |> Enum.filter(&preview_matches_segment?(&1, file_name, context.volume))
      |> Enum.flat_map(&absolute_preview_path(context.volume, &1))
      |> Enum.uniq()

    {paths, result}
  end

  defp adjacent_preview_paths(_hour_path, _file_name, result), do: {[], result}

  defp ensure_preview_delete_context_loaded(
         %{preview_delete_context: %{status: :not_loaded} = context} = result
       ) do
    context =
      with camera when is_binary(camera) <- context.camera,
           hour_key when is_binary(hour_key) <- context.hour_key,
           {:ok, previews} <-
             PreviewActualIndex.hour_previews(
               context.volume,
               camera,
               hour_key,
               context.preview_dir,
               writer_id: context.writer_id
             ) do
        %{context | status: :loaded, previews: previews}
      else
        {:error, reason} ->
          %{context | status: {:error, reason}, previews: []}

        _missing_context ->
          %{context | status: :missing, previews: []}
      end

    {context, Map.put(result, :preview_delete_context, context)}
  end

  defp ensure_preview_delete_context_loaded(%{preview_delete_context: context} = result) do
    {context, result}
  end

  defp preview_matches_segment?(preview, file_name, %Volume{} = volume) when is_map(preview) do
    segment_basename = Path.basename(file_name, Path.extname(file_name))
    preview_path = Map.get(preview, :path) || Map.get(preview, "path")

    source_segment_path = preview_source_segment_path(volume, preview)

    source_segment_unix_ms =
      Map.get(preview, :source_segment_unix_ms) || Map.get(preview, "source_segment_unix_ms")

    preview_unix_ms = Map.get(preview, :unix_ms) || Map.get(preview, "unix_ms")
    segment_unix_ms = preview_segment_unix_ms(file_name)

    Path.basename(to_string(source_segment_path || "")) == file_name or
      preview_source_unix_match?(source_segment_unix_ms, segment_unix_ms) or
      preview_source_unix_match?(preview_unix_ms, segment_unix_ms) or
      Path.basename(to_string(preview_path || "")) in [
        "#{segment_basename}_preview.mp4",
        "#{segment_basename}_preview.jpg"
      ]
  end

  defp preview_matches_segment?(_preview, _file_name, _volume), do: false

  defp preview_source_segment_path(%Volume{} = volume, preview) when is_map(preview) do
    path = Map.get(preview, :source_segment_path) || Map.get(preview, "source_segment_path")

    relative =
      Map.get(preview, :source_segment_relative) ||
        Map.get(preview, "source_segment_relative")

    cond do
      is_binary(path) and path != "" ->
        volume_relative_or_absolute_path(volume, path)

      is_binary(relative) and relative != "" ->
        volume_relative_or_absolute_path(volume, relative)

      true ->
        nil
    end
  end

  defp preview_source_segment_path(_volume, _preview), do: nil

  defp volume_relative_or_absolute_path(%Volume{root: root}, path) when is_binary(path) do
    if Path.type(path) == :absolute, do: path, else: Path.join(root, path)
  end

  defp preview_segment_unix_ms(file_name) do
    file_name
    |> Path.basename(Path.extname(file_name))
    |> Integer.parse()
    |> case do
      {unix_ms, ""} -> unix_ms
      _other -> nil
    end
  end

  defp preview_source_unix_match?(left, right)
       when is_integer(left) and is_integer(right) and left == right,
       do: true

  defp preview_source_unix_match?(_left, _right), do: false

  defp absolute_preview_path(%Volume{} = volume, preview) when is_map(preview) do
    case Map.get(preview, :path) || Map.get(preview, "path") do
      path when is_binary(path) ->
        [if(Path.type(path) == :absolute, do: path, else: Path.join(volume.root, path))]

      _other ->
        []
    end
  end

  defp maybe_mark_changed_hour(result, hour_key, deleted_count_before) do
    if MapSet.size(result.deleted_segment_paths) > deleted_count_before do
      Map.update!(result, :changed_hour_keys, &MapSet.put(&1, hour_key))
    else
      result
    end
  end

  defp retention_catalog_changes_for_result(_volume, _camera_name, %{deleted?: false}) do
    new_retention_catalog_changes()
  end

  defp retention_catalog_changes_for_result(volume, camera_name, result) do
    camera_path = ArchiveStorage.camera_path(volume, camera_name)
    deleted_hour_keys = result.deleted_hour_keys |> MapSet.to_list() |> Enum.sort()

    changed_hour_key_set =
      result.changed_hour_keys
      |> MapSet.difference(result.deleted_hour_keys)

    stored_updates =
      result
      |> Map.get(:changed_hour_indexes, %{})
      |> Map.values()
      |> Enum.reduce(%{}, fn
        %{camera: ^camera_name, hour_key: hour_key} = update, acc ->
          if MapSet.member?(changed_hour_key_set, hour_key) do
            Map.put(acc, hour_key, update)
          else
            acc
          end

        _other, acc ->
          acc
      end)

    hour_updates =
      changed_hour_key_set
      |> MapSet.to_list()
      |> Enum.sort()
      |> Enum.flat_map(fn hour_key ->
        case Map.fetch(stored_updates, hour_key) do
          {:ok, update} -> [update]
          :error -> retention_catalog_hour_update(volume, camera_name, camera_path, hour_key)
        end
      end)

    new_retention_catalog_changes()
    |> put_retention_catalog_deletes(volume, camera_name, deleted_hour_keys)
    |> put_retention_catalog_upserts(volume, hour_updates)
  end

  defp retention_catalog_hour_update(volume, camera_name, camera_path, hour_key) do
    with {:ok, %{path: hour_path}} <-
           StorageLayout.hour_dir_for_key(camera_path, hour_key,
             source: :retention_catalog_hour_update_dir
           ),
         {:ok, index} <- load_or_rebuild_hour_index(volume, camera_name, hour_key, hour_path) do
      [
        %{
          camera: camera_name,
          hour_key: hour_key,
          hour_path: hour_path,
          hour_index: index
        }
      ]
    else
      _other -> []
    end
  end

  defp put_changed_hour_index(
         result,
         _volume,
         _camera_name,
         _hour_key,
         _hour_path,
         _other,
         _deleted_filenames
       ) do
    result
  end

  defp retention_catalog_hour_index(hour_index) when is_map(hour_index) do
    Map.take(hour_index, [:generation, :folder_fingerprint, :summary])
  end

  defp new_retention_catalog_changes, do: %{}

  defp put_retention_catalog_deletes(changes, _volume, _camera_name, []), do: changes

  defp put_retention_catalog_deletes(changes, volume, camera_name, hour_keys)
       when is_list(hour_keys) do
    update_retention_catalog_change(changes, volume, fn change ->
      hour_key_set =
        hour_keys
        |> Enum.filter(&is_binary/1)
        |> MapSet.new()

      if MapSet.size(hour_key_set) == 0 do
        change
      else
        deletes_by_camera =
          Map.update(change.deletes_by_camera, camera_name, hour_key_set, fn existing ->
            MapSet.union(existing, hour_key_set)
          end)

        %{change | deletes_by_camera: deletes_by_camera}
      end
    end)
  end

  defp put_retention_catalog_upserts(changes, _volume, []), do: changes

  defp put_retention_catalog_upserts(changes, volume, hour_updates) when is_list(hour_updates) do
    update_retention_catalog_change(changes, volume, fn change ->
      upserts =
        Enum.reduce(hour_updates, change.upserts, fn
          %{camera: camera, hour_key: hour_key, hour_path: hour_path} = update, acc ->
            Map.put(acc, {camera, hour_key, hour_path}, update)

          _other, acc ->
            acc
        end)

      %{change | upserts: upserts}
    end)
  end

  defp update_retention_catalog_change(changes, volume, fun) when is_function(fun, 1) do
    key = retention_catalog_change_key(volume)
    Map.update(changes, key, fun.(empty_retention_catalog_change(volume)), fun)
  end

  defp merge_retention_catalog_changes(left, right) when is_map(left) and is_map(right) do
    Map.merge(left, right, fn _key, a, b ->
      deletes_by_camera =
        Map.merge(a.deletes_by_camera, b.deletes_by_camera, fn _camera, left_keys, right_keys ->
          MapSet.union(left_keys, right_keys)
        end)

      %{
        a
        | deletes_by_camera: deletes_by_camera,
          upserts: Map.merge(a.upserts, b.upserts)
      }
    end)
  end

  defp flush_retention_catalog_changes(changes, _opts) when is_map(changes) do
    Enum.reduce(changes, new_retention_report(:storage), fn {_key, change}, report ->
      {_result, report} =
        timed_retention_report(report, :catalog_flush_ms, :catalog_flush_count, fn ->
          sorted_upserts =
            change.upserts
            |> Map.values()
            |> Enum.sort_by(&{&1.camera, &1.hour_key, &1.hour_path})

          update_retention_catalog_cache(change, sorted_upserts)
          :ok
        end)

      report
    end)
  end

  defp empty_retention_catalog_change(volume) do
    %{
      volume: volume,
      deletes_by_camera: %{},
      upserts: %{}
    }
  end

  defp retention_catalog_change_key(%{id: id, root: root}), do: {id, root}

  defp load_or_rebuild_hour_index(volume, camera_name, hour_key, hour_path) do
    case ActualIndexState.hidx_hour_snapshot(
           volume,
           camera_name,
           hour_key,
           hour_path,
           actual_index_retention_opts(hour_key)
         ) do
      {:ok, %{hour_index: index}} when is_map(index) -> {:ok, index}
      _other -> :error
    end
  end

  defp mark_retention_pending(volume, camera_name, now_ms, retention_ms, opts) do
    _ = {volume, camera_name, now_ms, retention_ms, opts}
    :ok
  end

  defp retention_catalog(volume, camera_ttl_ms) do
    case load_retention_catalog(volume, camera_ttl_ms) do
      {:ok, catalog, _cameras} -> {:ok, catalog}
      :error -> :error
    end
  end

  defp load_retention_catalog(volume, camera_ttl_ms) do
    table = ensure_retention_catalog_cache_table()
    key = retention_catalog_change_key(volume)

    case VolumeIndex.load_logical(volume) do
      {:ok, %{cameras: cameras}} when is_map(cameras) ->
        clear_retention_catalog_cache(table, key, false)

        Enum.each(cameras, fn {camera_name, summary} ->
          put_retention_catalog_known_summary(
            table,
            retention_catalog_known_camera_key(key, camera_name),
            summary
          )
        end)

        :ets.insert(table, {retention_catalog_meta_key(key), System.monotonic_time(:millisecond)})

        {:ok, retention_catalog_handle(key, volume, camera_ttl_ms), cameras}

      :error ->
        :error
    end
  end

  defp elapsed_millisecond_clock_ms(started_at_ms) when is_integer(started_at_ms) do
    max(System.monotonic_time(:millisecond) - started_at_ms, 0)
  end

  defp clear_retention_catalog_cache(table, key, drop_worksets?) do
    :ets.delete(table, retention_catalog_meta_key(key))
    :ets.match_delete(table, {{:known_camera, key, :_}, :_})

    if drop_worksets? do
      :ets.match_delete(table, {{:camera, key, :_}, :_})
      :ets.match_delete(table, {{:negative_hours, key, :_}, :_})
      :ets.match_delete(table, {{:changed_hours, key, :_}, :_})
      :ets.match_delete(table, {{:hour, key, :_, :_}, :_})
      :ets.match_delete(table, {{:deleted_hours, key, :_}, :_})
    end

    now_ms = System.monotonic_time(:millisecond)
    camera_ttl_ms = retention_catalog_camera_cache_ttl_ms()

    if drop_worksets? do
      prune_retention_catalog_camera_cache(table, key, now_ms, camera_ttl_ms)
    else
      # VolumeIndex summary refresh happens in the retention hot path. Do not run
      # broad ETS select_delete TTL scans here; stale worksets are rejected on
      # lookup and bounded by memory-pressure pruning on cache writes.
      enforce_retention_catalog_cache_limit(table, now_ms, camera_ttl_ms)
    end
  end

  defp placement_needs_retention?(%{summary: %{from_unix_ms: from_ms}}, cutoff_ms)
       when is_integer(from_ms) do
    from_ms < cutoff_ms
  end

  defp placement_needs_retention?(%{summary: %{ranges: ranges}}, cutoff_ms)
       when is_list(ranges) do
    Enum.any?(ranges, fn
      %{from: from} when is_number(from) -> round(from * 1_000) < cutoff_ms
      _range -> false
    end)
  end

  defp placement_needs_retention?(_placement, _cutoff_ms), do: false

  defp cleanup_segment(hour_path, file_name, retention_ms, now_ms, result) do
    case Timestamps.parse_segment_filename(file_name) do
      {:ok, segment_unix} when now_ms - segment_unix * 1_000 > retention_ms ->
        result = delete_expired_file(Path.join(hour_path, file_name), result)

        if cleanup_budget_exhausted?(result) do
          {:halt, result}
        else
          {:cont, result}
        end

      {:ok, _segment_unix} ->
        {:halt, result}

      {:error, _reason} ->
        {:cont, result}
    end
  end

  defp cleanup_preview_day(base_dir, day_name, retention_ms, now_ms, result) do
    day_path = Path.join(base_dir, day_name)

    if RawFileIO.dir?(day_path, source: :retention_preview_day_dir) and
         String.match?(day_name, ~r/^\d{4}-\d{2}-\d{2}$/) do
      case day_end_ms(day_name) do
        {:ok, day_end_ms} when now_ms - day_end_ms > retention_ms ->
          delete_expired_dir(day_path, result)

        {:ok, _day_end_ms} ->
          result =
            day_path
            |> safe_ls()
            |> Enum.reduce_while(result, fn hour_name, result ->
              result =
                cleanup_preview_hour(day_path, day_name, hour_name, retention_ms, now_ms, result)

              if cleanup_budget_exhausted?(result) do
                {:halt, result}
              else
                {:cont, result}
              end
            end)

          if result.delete_mode == :sync, do: remove_empty_dir(day_path, result)
          result

        {:error, _reason} ->
          result
      end
    else
      result
    end
  end

  defp cleanup_preview_hour(day_path, day_name, hour_name, retention_ms, now_ms, result) do
    hour_path = Path.join(day_path, hour_name)

    if RawFileIO.dir?(hour_path, source: :retention_preview_hour_dir) and
         String.match?(hour_name, ~r/^\d{2}$/) do
      case hour_end_ms(day_name, hour_name) do
        {:ok, hour_end_ms} when now_ms - hour_end_ms > retention_ms ->
          delete_expired_dir(hour_path, result)

        {:ok, _hour_end_ms} ->
          result =
            hour_path
            |> safe_ls()
            |> Enum.reduce_while(result, fn file_name, result ->
              case cleanup_preview_file(hour_path, file_name, retention_ms, now_ms, result) do
                {:cont, result} -> {:cont, result}
                {:halt, result} -> {:halt, result}
              end
            end)

          if result.delete_mode == :sync, do: remove_empty_dir(hour_path, result)
          result

        {:error, _reason} ->
          result
      end
    else
      result
    end
  end

  defp cleanup_preview_file(hour_path, file_name, retention_ms, now_ms, result) do
    case preview_unix(file_name) do
      {:ok, preview_unix} when now_ms - preview_unix * 1_000 > retention_ms ->
        result = delete_expired_file(Path.join(hour_path, file_name), result)

        if cleanup_budget_exhausted?(result) do
          {:halt, result}
        else
          {:cont, result}
        end

      {:ok, _preview_unix} ->
        {:halt, result}

      {:error, _reason} ->
        {:cont, result}
    end
  end

  defp new_cleanup_result(opts \\ []) do
    %{
      deleted?: false,
      delete_mode: retention_delete_mode(opts),
      segment_duration_ms:
        opts
        |> Keyword.get(:segment_duration, 4)
        |> retention_configured_segment_duration_ms(),
      disk_io_scheduler: Keyword.get(opts, :disk_io_scheduler, SesameDvr.DiskIoScheduler),
      directory_delete_queue_budget: Keyword.get(opts, :retention_directory_delete_queue_budget),
      io_volume_key: nil,
      delete_queue_tasks: [],
      delete_queue_flushed?: false,
      deleted_hour_keys: MapSet.new(),
      pending_hour_keys: MapSet.new(),
      deleted_segment_paths: MapSet.new(),
      changed_hour_keys: MapSet.new(),
      changed_hour_indexes: %{},
      deleted_dir_count: 0,
      deleted_file_count: 0,
      deleted_bytes: 0,
      deleted_bytes_unknown_dirs: 0,
      path_delete_block_skips: 0,
      index_write_errors: 0,
      edquot_errors: 0,
      expired_dirs_left:
        configured_positive_int(
          :retention_max_expired_dirs_per_camera,
          @default_max_expired_dirs_per_camera
        ),
      expired_files_left:
        configured_positive_int(
          :retention_max_expired_files_per_camera,
          @default_max_expired_files_per_camera
        ),
      file_stat_ms: 0,
      file_stat_count: 0,
      file_stat_skipped_count: 0,
      file_rm_ms: 0,
      file_rm_count: 0,
      file_rm_errors: 0,
      adjacent_preview_stat_ms: 0,
      adjacent_preview_stat_count: 0,
      adjacent_preview_rm_ms: 0,
      adjacent_preview_rm_count: 0,
      adjacent_preview_rm_errors: 0,
      dir_rm_ms: 0,
      dir_rm_count: 0,
      actual_candidate_lookup_ms: 0,
      actual_candidate_lookup_count: 0,
      actual_candidate_lookup_concurrency: 0,
      delete_queue_enqueue_ms: 0,
      delete_queue_enqueue_count: 0,
      delete_queue_enqueue_server_ms: 0,
      delete_queue_enqueue_reduce_ms: 0,
      delete_queue_actual_mark_queued_ms: 0,
      delete_queue_actual_mark_queued_count: 0,
      delete_queue_pending_journal_ms: 0,
      delete_queue_pending_journal_count: 0,
      delete_queue_enqueue_accepted: 0,
      delete_queue_enqueue_rejected: 0,
      catalog_summary_check_ms: 0,
      catalog_summary_check_count: 0,
      hour_dir_lookup_ms: 0,
      hour_dir_lookup_count: 0,
      camera_workset_load_ms: 0,
      camera_workset_load_count: 0,
      workset_cache_hit: 0,
      workset_cache_miss: 0,
      workset_cache_expired: 0,
      workset_generation_rejected: 0,
      workset_loaded_full: 0,
      workset_loaded_requested_hours: 0,
      workset_negative_cached: 0,
      candidate_hour_build_ms: 0,
      candidate_hour_build_count: 0,
      filesystem_fallback_ms: 0,
      filesystem_fallback_count: 0,
      directory_enqueue_limited: 0,
      hour_index_load_ms: 0,
      hour_index_load_count: 0,
      hour_index_update_ms: 0,
      hour_index_update_count: 0
    }
  end

  defp new_retention_report(mode) do
    %{
      mode: mode,
      cameras: 0,
      retention_skipped_cameras: 0,
      volume_placements: 0,
      online_placements: 0,
      pending_placements: 0,
      deleted_dirs: 0,
      deleted_files: 0,
      deleted_bytes: 0,
      deleted_hours: 0,
      deleted_segments: 0,
      changed_hours: 0,
      onvif_motion_range_cameras: 0,
      onvif_motion_range_files: 0,
      onvif_motion_range_index_rebuilt: 0,
      onvif_motion_range_index_errors: 0,
      onvif_motion_range_enqueue_errors: 0,
      budget_exhausted: 0,
      deleted_bytes_unknown_dirs: 0,
      path_delete_block_skips: 0,
      index_write_errors: 0,
      catalog_write_errors: 0,
      edquot_errors: 0,
      volume_high_usage: 0,
      volume_full: 0,
      volume_max_used_percent: 0.0,
      total_cameras: 0,
      camera_cursor: 0,
      processed_cameras: 0,
      next_camera_cursor: 0,
      cursor_complete: 1,
      file_stat_ms: 0,
      file_stat_count: 0,
      file_stat_skipped_count: 0,
      file_rm_ms: 0,
      file_rm_count: 0,
      file_rm_errors: 0,
      adjacent_preview_stat_ms: 0,
      adjacent_preview_stat_count: 0,
      adjacent_preview_rm_ms: 0,
      adjacent_preview_rm_count: 0,
      adjacent_preview_rm_errors: 0,
      dir_rm_ms: 0,
      dir_rm_count: 0,
      actual_candidate_lookup_ms: 0,
      actual_candidate_lookup_count: 0,
      actual_candidate_lookup_concurrency: 0,
      delete_queue_enqueue_ms: 0,
      delete_queue_enqueue_count: 0,
      delete_queue_enqueue_server_ms: 0,
      delete_queue_enqueue_reduce_ms: 0,
      delete_queue_actual_mark_queued_ms: 0,
      delete_queue_actual_mark_queued_count: 0,
      delete_queue_pending_journal_ms: 0,
      delete_queue_pending_journal_count: 0,
      delete_queue_enqueue_accepted: 0,
      delete_queue_enqueue_rejected: 0,
      catalog_summary_check_ms: 0,
      catalog_summary_check_count: 0,
      hour_dir_lookup_ms: 0,
      hour_dir_lookup_count: 0,
      camera_workset_load_ms: 0,
      camera_workset_load_count: 0,
      workset_cache_hit: 0,
      workset_cache_miss: 0,
      workset_cache_expired: 0,
      workset_generation_rejected: 0,
      workset_loaded_full: 0,
      workset_loaded_requested_hours: 0,
      workset_negative_cached: 0,
      candidate_hour_build_ms: 0,
      candidate_hour_build_count: 0,
      filesystem_fallback_ms: 0,
      filesystem_fallback_count: 0,
      directory_enqueue_limited: 0,
      hour_index_load_ms: 0,
      hour_index_load_count: 0,
      hour_index_update_ms: 0,
      hour_index_update_count: 0,
      catalog_flush_ms: 0,
      catalog_flush_count: 0
    }
  end

  defp camera_window(cameras, opts) when is_list(cameras) and is_list(opts) do
    cameras = archive_retention_cameras(cameras)
    total = length(cameras)
    cursor = opts |> Keyword.get(:camera_cursor, 0) |> normalize_cursor(total)
    max_cameras = opts |> Keyword.get(:max_cameras) |> normalize_max_cameras(total)
    selected = Enum.slice(cameras, cursor, max_cameras)
    processed = length(selected)
    next_cursor = cursor + processed
    complete? = next_cursor >= total

    {selected,
     %{
       total_cameras: total,
       camera_cursor: cursor,
       processed_cameras: processed,
       next_camera_cursor: if(complete?, do: 0, else: next_cursor),
       cursor_complete: if(complete?, do: 1, else: 0)
     }}
  end

  defp normalize_cursor(cursor, total) when is_integer(cursor) and cursor >= 0 do
    min(cursor, max(total, 0))
  end

  defp normalize_cursor(_cursor, _total), do: 0

  defp normalize_max_cameras(nil, total), do: max(total, 1)

  defp normalize_max_cameras(max_cameras, _total)
       when is_integer(max_cameras) and max_cameras > 0 do
    max_cameras
  end

  defp normalize_max_cameras(_max_cameras, total), do: max(total, 1)

  defp archive_retention_cameras(cameras) when is_list(cameras) do
    Enum.filter(cameras, &archive_retention_camera?/1)
  end

  defp archive_retention_cameras(_cameras), do: []

  defp archive_retention_camera?(%Camera{archive_enabled: false}), do: false
  defp archive_retention_camera?(%Camera{}), do: true
  defp archive_retention_camera?(_camera), do: false

  defp put_camera_window(report, camera_window) when is_map(camera_window) do
    Map.merge(report, camera_window)
  end

  defp put_volume_pressure_report(report, %{volumes: volumes}) when is_list(volumes) do
    {high_usage, full, max_used_percent} =
      Enum.reduce(volumes, {0, 0, 0.0}, fn volume, {high_usage, full, max_used_percent} ->
        used_percent = numeric_percent(Map.get(volume, :usedPercent))
        max_used_percent = max(max_used_percent, used_percent)

        high_usage =
          if volume_high_usage?(volume, used_percent), do: high_usage + 1, else: high_usage

        full = if Map.get(volume, :full) == true, do: full + 1, else: full
        {high_usage, full, max_used_percent}
      end)

    %{report | volume_high_usage: high_usage, volume_full: full}
    |> Map.put(:volume_max_used_percent, max_used_percent)
  end

  defp put_volume_pressure_report(report, _snapshot), do: report

  defp numeric_percent(value) when is_integer(value), do: value / 1
  defp numeric_percent(value) when is_float(value), do: value
  defp numeric_percent(_value), do: 0.0

  defp volume_high_usage?(volume, used_percent) when is_number(used_percent) do
    threshold = volume_high_usage_threshold(volume)

    used_percent >= threshold
  end

  defp volume_high_usage_threshold(volume) do
    max_usage = volume_max_usage_percent(volume)

    cond do
      is_number(max_usage) ->
        # `maxUsagePercent` is a write-stop boundary, not the point where
        # retention should first speed up. Keep configurable headroom so a
        # 1000-stream node can finish a cursor pass before disks become full.
        floor =
          min(
            max_usage,
            retention_volume_pressure_min_percent()
          )

        max(max_usage - retention_volume_pressure_headroom_percent(), floor)

      true ->
        90.0
    end
  end

  if Code.ensure_loaded?(Mix) and function_exported?(Mix, :env, 0) and Mix.env() == :test do
    def reset_retention_catalog_cache_metrics_for_test do
      counters = :counters.new(@retention_catalog_cache_counter_count, [:write_concurrency])
      :persistent_term.put(@retention_catalog_cache_stats_key, counters)
      :ok
    end

    def volume_high_usage_threshold_for_test(volume), do: volume_high_usage_threshold(volume)

    def volume_high_usage_for_test?(volume, used_percent),
      do: volume_high_usage?(volume, used_percent)
  end

  defp volume_max_usage_percent(volume) do
    case Map.get(volume, :maxUsagePercent) do
      value when is_integer(value) -> value / 1
      value when is_float(value) -> value
      _other -> nil
    end
  end

  defp retention_volume_pressure_headroom_percent do
    RuntimeEnv.app_env_number(
      :retention_volume_pressure_headroom_percent,
      @default_volume_pressure_headroom_percent,
      0
    )
  end

  defp retention_volume_pressure_min_percent do
    RuntimeEnv.app_env_number(
      :retention_volume_pressure_min_percent,
      @default_volume_pressure_min_percent,
      0
    )
  end

  defp retention_volume_status_opts(opts) do
    Keyword.put(opts, :include_catalog_counts, false)
  end

  defp actual_index_retention_opts(_hour_key \\ nil) do
    [
      hidx_actual_ttl_ms: @hidx_actual_retention_ttl_ms,
      cidx_actual_ttl_ms: @cidx_actual_retention_ttl_ms
    ]
  end

  defp configured_positive_int(env_key, default) do
    case env_positive_int(env_name(env_key)) do
      value when is_integer(value) ->
        value

      nil ->
        Application.get_env(:sesame_dvr, env_key, default)
        |> normalize_positive_int(default)
    end
  end

  defp configured_non_negative_int(env_key, default) do
    case env_non_negative_int(env_name(env_key)) do
      value when is_integer(value) ->
        value

      nil ->
        Application.get_env(:sesame_dvr, env_key, default)
        |> normalize_non_negative_int(default)
    end
  end

  defp env_name(env_key) do
    "SESAME_DVR_" <> (env_key |> Atom.to_string() |> String.upcase())
  end

  defp env_positive_int(name) do
    case System.get_env(name) do
      nil ->
        nil

      "" ->
        nil

      value ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} when integer > 0 -> integer
          _other -> nil
        end
    end
  end

  defp env_non_negative_int(name) do
    case System.get_env(name) do
      nil ->
        nil

      "" ->
        nil

      value ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} when integer >= 0 -> integer
          _other -> nil
        end
    end
  end

  defp increment_report(report, key, value) when is_integer(value) do
    Map.update!(report, key, &(&1 + value))
  end

  defp put_retention_catalog_cache_counter_deltas(report, before) when is_map(before) do
    after_values = retention_catalog_cache_counter_values()

    report
    |> Map.put(:workset_cache_hit, counter_delta(after_values, before, :worksetLookupHit))
    |> Map.put(:workset_cache_miss, counter_delta(after_values, before, :worksetMiss))
    |> Map.put(:workset_cache_expired, counter_delta(after_values, before, :worksetExpired))
    |> Map.put(
      :workset_generation_rejected,
      counter_delta(after_values, before, :worksetMissingGenerationRejected)
    )
    |> Map.put(:workset_loaded_full, counter_delta(after_values, before, :worksetLoadedFull))
    |> Map.put(
      :workset_loaded_requested_hours,
      counter_delta(after_values, before, :worksetLoadedRequestedHours)
    )
    |> Map.put(
      :workset_negative_cached,
      counter_delta(after_values, before, :worksetNegativeCached)
    )
  end

  defp put_retention_catalog_cache_counter_deltas(report, _before), do: report

  defp counter_delta(after_values, before_values, key) do
    max((Map.get(after_values, key, 0) || 0) - (Map.get(before_values, key, 0) || 0), 0)
  end

  defp merge_retention_reports(report, addition) when is_map(addition) do
    Enum.reduce(addition, report, fn
      {:mode, _mode}, acc ->
        acc

      {key, _value}, acc
      when key in [
             :total_cameras,
             :camera_cursor,
             :processed_cameras,
             :next_camera_cursor,
             :cursor_complete
           ] ->
        acc

      {:actual_candidate_lookup_concurrency, value}, acc when is_integer(value) ->
        if Map.has_key?(acc, :actual_candidate_lookup_concurrency),
          do: Map.update!(acc, :actual_candidate_lookup_concurrency, &max(&1, value)),
          else: acc

      {key, value}, acc when is_integer(value) ->
        if Map.has_key?(acc, key), do: Map.update!(acc, key, &(&1 + value)), else: acc

      _other, acc ->
        acc
    end)
  end

  defp merge_cleanup_result(report, result) when is_map(result) do
    result = flush_delete_queue_tasks(result)

    deleted_segments =
      if report.mode == :previews do
        0
      else
        MapSet.size(result.deleted_segment_paths)
      end

    changed_hour_count =
      result.changed_hour_keys
      |> MapSet.difference(result.deleted_hour_keys)
      |> MapSet.size()

    report
    |> increment_report(:deleted_dirs, Map.get(result, :deleted_dir_count, 0))
    |> increment_report(:deleted_files, Map.get(result, :deleted_file_count, 0))
    |> increment_report(:deleted_bytes, Map.get(result, :deleted_bytes, 0))
    |> increment_report(
      :deleted_bytes_unknown_dirs,
      Map.get(result, :deleted_bytes_unknown_dirs, 0)
    )
    |> increment_report(:path_delete_block_skips, Map.get(result, :path_delete_block_skips, 0))
    |> increment_report(:index_write_errors, Map.get(result, :index_write_errors, 0))
    |> increment_report(:edquot_errors, Map.get(result, :edquot_errors, 0))
    |> increment_report(:deleted_hours, MapSet.size(result.deleted_hour_keys))
    |> increment_report(:deleted_segments, deleted_segments)
    |> increment_report(:changed_hours, changed_hour_count)
    |> increment_report(:budget_exhausted, if(cleanup_budget_exhausted?(result), do: 1, else: 0))
    |> increment_report(:file_stat_ms, Map.get(result, :file_stat_ms, 0))
    |> increment_report(:file_stat_count, Map.get(result, :file_stat_count, 0))
    |> increment_report(:file_stat_skipped_count, Map.get(result, :file_stat_skipped_count, 0))
    |> increment_report(:file_rm_ms, Map.get(result, :file_rm_ms, 0))
    |> increment_report(:file_rm_count, Map.get(result, :file_rm_count, 0))
    |> increment_report(:file_rm_errors, Map.get(result, :file_rm_errors, 0))
    |> increment_report(:adjacent_preview_stat_ms, Map.get(result, :adjacent_preview_stat_ms, 0))
    |> increment_report(
      :adjacent_preview_stat_count,
      Map.get(result, :adjacent_preview_stat_count, 0)
    )
    |> increment_report(:adjacent_preview_rm_ms, Map.get(result, :adjacent_preview_rm_ms, 0))
    |> increment_report(
      :adjacent_preview_rm_count,
      Map.get(result, :adjacent_preview_rm_count, 0)
    )
    |> increment_report(
      :adjacent_preview_rm_errors,
      Map.get(result, :adjacent_preview_rm_errors, 0)
    )
    |> increment_report(:dir_rm_ms, Map.get(result, :dir_rm_ms, 0))
    |> increment_report(:dir_rm_count, Map.get(result, :dir_rm_count, 0))
    |> increment_report(
      :actual_candidate_lookup_ms,
      Map.get(result, :actual_candidate_lookup_ms, 0)
    )
    |> increment_report(
      :actual_candidate_lookup_count,
      Map.get(result, :actual_candidate_lookup_count, 0)
    )
    |> increment_report(:delete_queue_enqueue_ms, Map.get(result, :delete_queue_enqueue_ms, 0))
    |> increment_report(
      :delete_queue_enqueue_count,
      Map.get(result, :delete_queue_enqueue_count, 0)
    )
    |> increment_report(
      :delete_queue_enqueue_server_ms,
      Map.get(result, :delete_queue_enqueue_server_ms, 0)
    )
    |> increment_report(
      :delete_queue_enqueue_reduce_ms,
      Map.get(result, :delete_queue_enqueue_reduce_ms, 0)
    )
    |> increment_report(
      :delete_queue_actual_mark_queued_ms,
      Map.get(result, :delete_queue_actual_mark_queued_ms, 0)
    )
    |> increment_report(
      :delete_queue_actual_mark_queued_count,
      Map.get(result, :delete_queue_actual_mark_queued_count, 0)
    )
    |> increment_report(
      :delete_queue_pending_journal_ms,
      Map.get(result, :delete_queue_pending_journal_ms, 0)
    )
    |> increment_report(
      :delete_queue_pending_journal_count,
      Map.get(result, :delete_queue_pending_journal_count, 0)
    )
    |> increment_report(
      :delete_queue_enqueue_accepted,
      Map.get(result, :delete_queue_enqueue_accepted, 0)
    )
    |> increment_report(
      :delete_queue_enqueue_rejected,
      Map.get(result, :delete_queue_enqueue_rejected, 0)
    )
    |> increment_report(
      :catalog_summary_check_ms,
      Map.get(result, :catalog_summary_check_ms, 0)
    )
    |> increment_report(
      :catalog_summary_check_count,
      Map.get(result, :catalog_summary_check_count, 0)
    )
    |> increment_report(:hour_dir_lookup_ms, Map.get(result, :hour_dir_lookup_ms, 0))
    |> increment_report(:hour_dir_lookup_count, Map.get(result, :hour_dir_lookup_count, 0))
    |> increment_report(:camera_workset_load_ms, Map.get(result, :camera_workset_load_ms, 0))
    |> increment_report(
      :camera_workset_load_count,
      Map.get(result, :camera_workset_load_count, 0)
    )
    |> increment_report(:candidate_hour_build_ms, Map.get(result, :candidate_hour_build_ms, 0))
    |> increment_report(
      :candidate_hour_build_count,
      Map.get(result, :candidate_hour_build_count, 0)
    )
    |> increment_report(:filesystem_fallback_ms, Map.get(result, :filesystem_fallback_ms, 0))
    |> increment_report(
      :filesystem_fallback_count,
      Map.get(result, :filesystem_fallback_count, 0)
    )
    |> increment_report(
      :directory_enqueue_limited,
      Map.get(result, :directory_enqueue_limited, 0)
    )
    |> increment_report(:hour_index_load_ms, Map.get(result, :hour_index_load_ms, 0))
    |> increment_report(:hour_index_load_count, Map.get(result, :hour_index_load_count, 0))
    |> increment_report(:hour_index_update_ms, Map.get(result, :hour_index_update_ms, 0))
    |> increment_report(:hour_index_update_count, Map.get(result, :hour_index_update_count, 0))
  end

  defp merge_cleanup_result(report, _result), do: report

  defp cleanup_budget_exhausted?(%{directory_enqueue_limited: limited})
       when is_integer(limited) and limited > 0 do
    true
  end

  defp cleanup_budget_exhausted?(%{expired_dirs_left: dirs, expired_files_left: files}) do
    dirs <= 0 or files <= 0
  end

  defp increment_result(result, key, value) when is_integer(value) do
    Map.update!(result, key, &(&1 + value))
  end

  defp delete_expired_dir(path, result), do: delete_expired_dir(path, result, :unknown, :dir, [])

  defp delete_expired_dir(
         _path,
         %{expired_dirs_left: dirs_left} = result,
         _bytes_estimate,
         _metric,
         _meta
       )
       when dirs_left <= 0 do
    result
  end

  defp delete_expired_dir(path, result, bytes_estimate, metric, meta) do
    task = %{type: :dir, path: path, metric: metric}

    cond do
      result.delete_mode == :async and path_delete_blocked?(task, meta) ->
        increment_result(result, :path_delete_block_skips, 1)

      result.delete_mode == :async ->
        case take_retention_directory_delete_queue_budget(result) do
          :ok ->
            enqueue_delete_dir(path, result, bytes_estimate, metric, meta)

          :exhausted ->
            increment_result(result, :directory_enqueue_limited, 1)
        end

      true ->
        delete_expired_dir_sync(path, result, bytes_estimate)
    end
  end

  defp take_retention_directory_delete_queue_budget(
         %{directory_delete_queue_budget: budget} = result
       ) do
    case budget do
      nil ->
        :ok

      :unlimited ->
        :ok

      %{global: global, per_volume: per_volume} ->
        volume_budget = Map.get(per_volume, Map.get(result, :io_volume_key))

        case take_atomic_budget(global) do
          :exhausted ->
            :exhausted

          :ok ->
            case take_atomic_budget(volume_budget) do
              :ok ->
                :ok

              :exhausted ->
                :atomics.add(global, 1, 1)
                :exhausted
            end
        end

      budget ->
        take_atomic_budget(budget)
    end
  end

  defp take_retention_directory_delete_queue_budget(_result), do: :ok

  defp take_atomic_budget(nil), do: :ok

  defp take_atomic_budget(budget) do
    case :atomics.add_get(budget, 1, -1) do
      remaining when remaining >= 0 ->
        :ok

      _over ->
        :atomics.add(budget, 1, 1)
        :exhausted
    end
  end

  defp delete_expired_dir_sync(path, result, bytes_estimate) do
    {rm_result, result} =
      timed_cleanup_result(result, :dir_rm_ms, :dir_rm_count, fn ->
        RawFileIO.rm_rf(path, cleanup_io_opts(:delete_dir, path, result))
      end)

    case rm_result do
      :ok ->
        bytes = if is_integer(bytes_estimate) and bytes_estimate > 0, do: bytes_estimate, else: 0
        DiskFlowMetrics.record_deleted_bytes(bytes)

        result =
          %{
            result
            | deleted?: true,
              deleted_dir_count: result.deleted_dir_count + 1,
              deleted_bytes: result.deleted_bytes + bytes,
              expired_dirs_left: result.expired_dirs_left - 1
          }

        if bytes_estimate == :unknown do
          increment_result(result, :deleted_bytes_unknown_dirs, 1)
        else
          result
        end

      _other ->
        result
    end
  end

  defp delete_expired_hour_dir(
         %Volume{} = volume,
         camera_name,
         base_dir,
         hour_key,
         hour_path,
         result,
         bytes_estimate,
         opts
       )
       when is_binary(camera_name) and is_binary(base_dir) do
    metadata = Keyword.get(opts, :metadata, %{})

    opts =
      opts
      |> Keyword.put(:volume_id, volume.id)
      |> Keyword.put(:camera, camera_name)
      |> Keyword.put(:hour_path, hour_path)
      |> Keyword.put(:files_estimate, hour_files_estimate(metadata))
      |> Keyword.put(:physical_bytes_estimate?, true)

    # When the whole hour is outside the retention window, the cheapest and
    # safest physical operation is one rm_rf(hour_dir). Expanding the hour
    # index into thousands of individual file deletes preserves no extra
    # safety here: the hour summary already gives us accounting bytes/files,
    # and the DeleteQueue hour-dir task emits the same catalog tombstone.
    delete_expired_hour_dir(hour_key, hour_path, result, bytes_estimate, opts)
  end

  defp delete_expired_hour_dir(
         hour_key,
         hour_path,
         result,
         bytes_estimate \\ :unknown,
         opts \\ []
       ) do
    before_dirs_left = result.expired_dirs_left

    bytes_estimate =
      cond do
        known_bytes_estimate?(bytes_estimate) ->
          bytes_estimate

        true ->
          :unknown
      end

    result =
      delete_expired_dir(
        hour_path,
        result,
        bytes_estimate,
        :hour_dir,
        volume_id: Keyword.get(opts, :volume_id),
        camera: Keyword.get(opts, :camera),
        hour_key: hour_key,
        hour_path: Keyword.get(opts, :hour_path, hour_path),
        source: Keyword.get(opts, :source),
        files_estimate: Keyword.get(opts, :files_estimate),
        physical_bytes_estimate?: Keyword.get(opts, :physical_bytes_estimate?, false)
      )

    if result.expired_dirs_left < before_dirs_left do
      if result.delete_mode == :async do
        Map.update!(result, :pending_hour_keys, &MapSet.put(&1, hour_key))
      else
        Map.update!(result, :deleted_hour_keys, &MapSet.put(&1, hour_key))
      end
    else
      result
    end
  end

  defp hour_bytes_estimate(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
  defp hour_bytes_estimate(%{byte_size: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
  defp hour_bytes_estimate(_metadata), do: :unknown

  defp hour_files_estimate(%{files: files}) when is_integer(files) and files > 0, do: files
  defp hour_files_estimate(%{file_count: count}) when is_integer(count) and count > 0, do: count

  defp hour_files_estimate(%{segment_count: count}) when is_integer(count) and count > 0,
    do: count

  defp hour_files_estimate(%{summary: %{count: count}}) when is_integer(count) and count > 0,
    do: count

  defp hour_files_estimate(_metadata), do: nil

  defp known_bytes_estimate?(bytes) when is_integer(bytes) and bytes > 0, do: true
  defp known_bytes_estimate?(_bytes), do: false

  defp delete_expired_file(path, result), do: delete_expired_file(path, result, nil)

  defp delete_expired_file(_path, %{expired_files_left: files_left} = result, _bytes_estimate)
       when files_left <= 0 do
    result
  end

  defp delete_expired_file(path, result, bytes_estimate) do
    delete_expired_file(path, result, bytes_estimate, [])
  end

  defp delete_expired_file(
         _path,
         %{expired_files_left: files_left} = result,
         _bytes_estimate,
         _opts
       )
       when files_left <= 0 do
    result
  end

  defp delete_expired_file(path, result, bytes_estimate, opts) do
    if result.delete_mode == :async do
      enqueue_delete_file(path, result, bytes_estimate, opts)
    else
      delete_expired_file_sync(path, result, bytes_estimate, opts)
    end
  end

  defp delete_expired_file_sync(path, result, bytes_estimate, opts) do
    {bytes, result} = file_bytes_for_delete(path, result, bytes_estimate)

    {rm_result, result} =
      timed_cleanup_result(result, :file_rm_ms, :file_rm_count, fn ->
        RawFileIO.rm(path, cleanup_io_opts(:delete_file, path, result))
      end)

    case rm_result do
      :ok ->
        DiskFlowMetrics.record_deleted_bytes(bytes)
        mark_actual_index_sync_delete_done(path, opts)

        result
        |> Map.put(:deleted?, true)
        |> Map.update!(:expired_files_left, &(&1 - 1))
        |> Map.update!(:deleted_file_count, &(&1 + 1))
        |> Map.update!(:deleted_bytes, &(&1 + bytes))
        |> Map.update!(:deleted_segment_paths, &MapSet.put(&1, path))

      {:error, _reason} ->
        increment_result(result, :file_rm_errors, 1)
    end
  end

  defp mark_actual_index_sync_delete_done(path, opts) do
    with volume_id when is_binary(volume_id) <- Keyword.get(opts, :volume_id),
         camera when is_binary(camera) <- Keyword.get(opts, :camera),
         hour_key when is_binary(hour_key) <- Keyword.get(opts, :hour_key),
         segment_id when is_binary(segment_id) <-
           Keyword.get(opts, :segment_id, Path.basename(path)),
         delete_task_id when is_binary(delete_task_id) <- path do
      _queued =
        ActualIndexState.mark_delete_queued(
          volume_id,
          camera,
          hour_key,
          [segment_id],
          delete_task_id
        )

      _done = ActualIndexState.mark_delete_done(delete_task_id)
      :ok
    else
      _missing -> :ok
    end
  end

  defp delete_file_for_disk_metrics(path, result) do
    if result.delete_mode == :async do
      enqueue_adjacent_delete_file(path, result)
    else
      delete_file_for_disk_metrics_sync(path, result)
    end
  end

  defp delete_file_for_disk_metrics_sync(path, result) do
    {bytes, result} =
      timed_cleanup_result(result, :adjacent_preview_stat_ms, :adjacent_preview_stat_count, fn ->
        regular_file_bytes(path)
      end)

    {rm_result, result} =
      timed_cleanup_result(result, :adjacent_preview_rm_ms, :adjacent_preview_rm_count, fn ->
        RawFileIO.rm(path, cleanup_io_opts(:delete_file, path, result))
      end)

    case rm_result do
      :ok ->
        DiskFlowMetrics.record_deleted_bytes(bytes)
        result

      {:error, :enoent} ->
        result

      {:error, _reason} ->
        increment_result(result, :adjacent_preview_rm_errors, 1)
    end
  end

  defp enqueue_delete_dir(path, result, bytes_estimate, metric, meta) do
    bytes = if is_integer(bytes_estimate) and bytes_estimate > 0, do: bytes_estimate, else: 0

    {enqueue_result, result} =
      timed_cleanup_result(result, :dir_rm_ms, :dir_rm_count, fn ->
        task =
          %{type: :dir, path: path, bytes: bytes_estimate, metric: metric}
          |> put_delete_queue_task_actual_metadata(meta)
          |> maybe_put_delete_queue_task_hour_key(Keyword.get(meta, :hour_key))
          |> maybe_put_delete_queue_task_source(Keyword.get(meta, :source))
          |> maybe_put_delete_queue_task_files_estimate(Keyword.get(meta, :files_estimate))
          |> maybe_put_delete_queue_task_physical_bytes_estimate(
            Keyword.get(meta, :physical_bytes_estimate?)
          )

        {:queue, task}
      end)

    case enqueue_result do
      {:queue, task} ->
        result =
          %{
            result
            | deleted?: true,
              deleted_dir_count: result.deleted_dir_count + 1,
              deleted_bytes: result.deleted_bytes + bytes,
              expired_dirs_left: result.expired_dirs_left - 1
          }

        if bytes_estimate == :unknown do
          increment_result(result, :deleted_bytes_unknown_dirs, 1)
        else
          result
        end
        |> buffer_delete_queue_task(task)

      {:error, _reason} ->
        result
    end
  end

  defp enqueue_delete_file(path, result, bytes_estimate, opts) do
    if path_delete_blocked?(%{type: :file, path: path}, opts) do
      increment_result(result, :path_delete_block_skips, 1)
    else
      do_enqueue_delete_file(path, result, bytes_estimate, opts)
    end
  end

  defp do_enqueue_delete_file(path, result, bytes_estimate, opts) do
    bytes = if is_integer(bytes_estimate) and bytes_estimate > 0, do: bytes_estimate, else: 0

    result =
      if bytes > 0 do
        increment_result(result, :file_stat_skipped_count, 1)
      else
        result
      end

    {enqueue_result, result} =
      timed_cleanup_result(result, :file_rm_ms, :file_rm_count, fn ->
        {:queue,
         %{
           type: :file,
           path: path,
           bytes: if(bytes > 0, do: bytes, else: :unknown),
           metric: :file
         }
         |> put_delete_queue_task_actual_metadata(opts)}
      end)

    case enqueue_result do
      {:queue, task} ->
        result
        |> Map.put(:deleted?, true)
        |> Map.update!(:expired_files_left, &(&1 - 1))
        |> Map.update!(:deleted_file_count, &(&1 + 1))
        |> Map.update!(:deleted_bytes, &(&1 + bytes))
        |> Map.update!(:deleted_segment_paths, &MapSet.put(&1, path))
        |> buffer_delete_queue_task(task)

      {:error, _reason} ->
        increment_result(result, :file_rm_errors, 1)
    end
  end

  defp enqueue_adjacent_delete_file(path, result) do
    if path_delete_blocked?(%{type: :file, path: path}) do
      increment_result(result, :path_delete_block_skips, 1)
    else
      do_enqueue_adjacent_delete_file(path, result)
    end
  end

  defp do_enqueue_adjacent_delete_file(path, result) do
    {enqueue_result, result} =
      timed_cleanup_result(result, :adjacent_preview_rm_ms, :adjacent_preview_rm_count, fn ->
        task =
          %{type: :file, path: path, bytes: :unknown, metric: :adjacent_preview}
          |> put_adjacent_preview_pidx_metadata(Map.get(result, :preview_delete_context))

        {:queue, task}
      end)

    case enqueue_result do
      {:queue, task} -> buffer_delete_queue_task(result, task)
      {:error, _reason} -> increment_result(result, :adjacent_preview_rm_errors, 1)
    end
  end

  defp put_adjacent_preview_pidx_metadata(task, %{
         volume_id: volume_id,
         volume_root: volume_root,
         writer_id: writer_id,
         camera: camera,
         hour_key: hour_key
       })
       when is_binary(volume_id) and is_binary(volume_root) and is_binary(writer_id) and
              is_binary(camera) and is_binary(hour_key) do
    task
    |> Map.put(:pidx_actual, true)
    |> Map.put(:volume_id, volume_id)
    |> Map.put(:volume_root, volume_root)
    |> Map.put(:writer_id, writer_id)
    |> Map.put(:camera, camera)
    |> Map.put(:hour_key, hour_key)
  end

  defp put_adjacent_preview_pidx_metadata(task, _context), do: task

  defp buffer_delete_queue_task(result, task) when is_map(task) do
    Map.update!(result, :delete_queue_tasks, &[task | &1])
  end

  defp flush_delete_queue_tasks(%{delete_queue_tasks: []} = result), do: result

  defp flush_delete_queue_tasks(%{delete_queue_tasks: tasks} = result) when is_list(tasks) do
    tasks = Enum.reverse(tasks)

    case DeleteQueue.enqueue_many(tasks) do
      :ok ->
        %{result | delete_queue_tasks: [], delete_queue_flushed?: true}

      {:limited, report} ->
        report
        |> Map.get(:rejected, [])
        |> Enum.reduce(%{result | delete_queue_tasks: [], delete_queue_flushed?: true}, fn task,
                                                                                           result ->
          undo_rejected_delete_queue_task(result, task)
        end)

      {:error, _reason} ->
        tasks
        |> Enum.reduce(
          %{result | delete_queue_tasks: []},
          &mark_delete_queue_enqueue_error(&2, &1)
        )
    end
  end

  defp flush_delete_queue_tasks(result), do: result

  defp mark_delete_queue_enqueue_error(result, %{metric: :adjacent_preview}) do
    increment_result(result, :adjacent_preview_rm_errors, 1)
  end

  defp mark_delete_queue_enqueue_error(result, %{type: :file}) do
    increment_result(result, :file_rm_errors, 1)
  end

  defp mark_delete_queue_enqueue_error(result, _task), do: result

  defp undo_rejected_delete_queue_task(result, %{metric: :adjacent_preview}) do
    increment_result(result, :adjacent_preview_rm_errors, 1)
  end

  defp undo_rejected_delete_queue_task(result, %{type: :dir} = task) do
    bytes = delete_queue_task_bytes(task)

    result
    |> Map.update!(:deleted_dir_count, &max(&1 - 1, 0))
    |> Map.update!(:deleted_bytes, &max(&1 - bytes, 0))
    |> Map.update!(:expired_dirs_left, &(&1 + 1))
    |> maybe_decrement_unknown_rejected_dir(task)
    |> maybe_delete_pending_hour_key(task)
    |> increment_result(:directory_enqueue_limited, 1)
  end

  defp undo_rejected_delete_queue_task(result, %{type: :file} = task) do
    bytes = delete_queue_task_bytes(task)
    path = Map.get(task, :path)

    result
    |> Map.update!(:deleted_file_count, &max(&1 - 1, 0))
    |> Map.update!(:deleted_bytes, &max(&1 - bytes, 0))
    |> Map.update!(:expired_files_left, &(&1 + 1))
    |> Map.update!(:deleted_segment_paths, &MapSet.delete(&1, path))
  end

  defp undo_rejected_delete_queue_task(result, _task), do: result

  defp path_delete_blocked?(task, opts \\ []) do
    actual_task =
      task
      |> put_delete_queue_task_actual_metadata(opts)

    if actual_index_delete_task?(actual_task) do
      false
    else
      PathDeleteBlockState.delete_blocked?(task)
    end
  end

  defp actual_index_delete_task?(%{type: :file} = task) do
    binary_present?(Map.get(task, :volume_id)) and
      binary_present?(Map.get(task, :camera)) and
      binary_present?(Map.get(task, :hour_key)) and
      binary_present?(Map.get(task, :segment_id) || task[:path])
  end

  defp actual_index_delete_task?(%{type: type} = task) when type in [:dir, :indexed_dir] do
    binary_present?(Map.get(task, :volume_id)) and
      binary_present?(Map.get(task, :camera)) and
      binary_present?(Map.get(task, :hour_key))
  end

  defp actual_index_delete_task?(_task), do: false

  defp binary_present?(value), do: is_binary(value) and value != ""

  defp put_delete_queue_task_actual_metadata(task, opts) when is_list(opts) do
    task
    |> maybe_put_delete_queue_task_volume_id(Keyword.get(opts, :volume_id))
    |> maybe_put_delete_queue_task_camera(Keyword.get(opts, :camera))
    |> maybe_put_delete_queue_task_hour_key(Keyword.get(opts, :hour_key))
    |> maybe_put_delete_queue_task_hour_path(Keyword.get(opts, :hour_path))
    |> maybe_put_delete_queue_task_segment_id(Keyword.get(opts, :segment_id))
  end

  defp put_delete_queue_task_actual_metadata(task, _opts), do: task

  defp maybe_put_delete_queue_task_volume_id(task, volume_id) when is_binary(volume_id),
    do: Map.put(task, :volume_id, volume_id)

  defp maybe_put_delete_queue_task_volume_id(task, _volume_id), do: task

  defp maybe_put_delete_queue_task_camera(task, camera) when is_binary(camera),
    do: Map.put(task, :camera, camera)

  defp maybe_put_delete_queue_task_camera(task, _camera), do: task

  defp maybe_put_delete_queue_task_hour_key(task, hour_key) when is_binary(hour_key),
    do: Map.put(task, :hour_key, hour_key)

  defp maybe_put_delete_queue_task_hour_key(task, _hour_key), do: task

  defp maybe_put_delete_queue_task_hour_path(task, hour_path) when is_binary(hour_path),
    do: Map.put(task, :hour_path, hour_path)

  defp maybe_put_delete_queue_task_hour_path(task, _hour_path), do: task

  defp maybe_put_delete_queue_task_segment_id(task, segment_id) when is_binary(segment_id),
    do: Map.put(task, :segment_id, segment_id)

  defp maybe_put_delete_queue_task_segment_id(task, _segment_id), do: task

  defp maybe_put_delete_queue_task_source(task, source) when is_atom(source),
    do: Map.put(task, :source, source)

  defp maybe_put_delete_queue_task_source(task, _source), do: task

  defp maybe_put_delete_queue_task_files_estimate(task, files)
       when is_integer(files) and files > 0,
       do: Map.put(task, :files_estimate, files)

  defp maybe_put_delete_queue_task_files_estimate(task, _files), do: task

  defp maybe_put_delete_queue_task_physical_bytes_estimate(task, true),
    do: Map.put(task, :physical_bytes_estimate?, true)

  defp maybe_put_delete_queue_task_physical_bytes_estimate(task, _value), do: task

  defp maybe_delete_pending_hour_key(result, %{hour_key: hour_key}) when is_binary(hour_key) do
    Map.update!(result, :pending_hour_keys, &MapSet.delete(&1, hour_key))
  end

  defp maybe_delete_pending_hour_key(result, _task), do: result

  defp maybe_decrement_unknown_rejected_dir(result, %{bytes: :unknown}) do
    Map.update!(result, :deleted_bytes_unknown_dirs, &max(&1 - 1, 0))
  end

  defp maybe_decrement_unknown_rejected_dir(result, _task), do: result

  defp delete_queue_task_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
  defp delete_queue_task_bytes(_task), do: 0

  defp file_bytes_for_delete(_path, result, bytes_estimate)
       when is_integer(bytes_estimate) and bytes_estimate > 0 do
    {bytes_estimate, increment_result(result, :file_stat_skipped_count, 1)}
  end

  defp file_bytes_for_delete(path, result, _bytes_estimate) do
    timed_cleanup_result(result, :file_stat_ms, :file_stat_count, fn ->
      regular_file_bytes(path)
    end)
  end

  defp regular_file_bytes(path) do
    case RawFileIO.stat_optional(path, source: :retention_delete_file_size) do
      {:ok, %{type: :regular, size: size}} when is_integer(size) and size > 0 -> size
      {:ok, %{size: size}} when is_integer(size) and size > 0 -> size
      _other -> 0
    end
  end

  defp timed_cleanup_result(result, ms_key, count_key, fun) when is_function(fun, 0) do
    started_at = System.monotonic_time()
    value = fun.()

    result =
      result
      |> increment_result(ms_key, elapsed_ms(started_at))
      |> increment_result(count_key, 1)

    {value, result}
  end

  defp timed_cleanup_result_with_result(result, ms_key, count_key, fun)
       when is_function(fun, 1) do
    started_at = System.monotonic_time()
    {value, result} = fun.(result)

    result =
      result
      |> increment_result(ms_key, elapsed_ms(started_at))
      |> increment_result(count_key, 1)

    {value, result}
  end

  defp timed_retention_report(report, ms_key, count_key, fun) when is_function(fun, 0) do
    started_at = System.monotonic_time()
    value = fun.()

    report =
      report
      |> increment_report(ms_key, elapsed_ms(started_at))
      |> increment_report(count_key, 1)

    {value, report}
  end

  defp elapsed_ms(started_at) do
    System.monotonic_time()
    |> Kernel.-(started_at)
    |> System.convert_time_unit(:native, :millisecond)
  end

  defp edquot_reason?(:edquot), do: true
  defp edquot_reason?({:error, reason}), do: edquot_reason?(reason)
  defp edquot_reason?({reason, _detail}), do: edquot_reason?(reason)
  defp edquot_reason?(_reason), do: false

  defp notify_archive_retention_deleted(camera_name, result) do
    deleted_hour_keys = result.deleted_hour_keys |> MapSet.to_list() |> Enum.sort()
    deleted_segment_paths = result.deleted_segment_paths |> MapSet.to_list() |> Enum.sort()

    SegmentIndex.retention_deleted(camera_name, %{
      hour_keys: deleted_hour_keys,
      segment_paths: deleted_segment_paths
    })
  end

  defp day_end_ms(day_name) do
    with [year, month, day] <- String.split(day_name, "-", trim: true),
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {:ok, naive} <- NaiveDateTime.new(year, month, day, 23, 59, 59),
         {:ok, unix} <- Timestamps.local_naive_to_unix(naive) do
      {:ok, unix * 1_000 + 999}
    else
      _other -> {:error, :bad_day}
    end
  end

  defp hour_end_ms(day_name, hour_name) do
    with [year, month, day] <- String.split(day_name, "-", trim: true),
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour_name),
         {:ok, naive} <- NaiveDateTime.new(year, month, day, hour, 59, 59),
         {:ok, unix} <- Timestamps.local_naive_to_unix(naive) do
      {:ok, unix * 1_000 + 999}
    else
      _other -> {:error, :bad_hour}
    end
  end

  defp preview_unix(file_name) do
    with [date, hm] <- Regex.run(@preview_file_regex, file_name, capture: :all_but_first),
         <<year::binary-size(4), month::binary-size(2), day::binary-size(2)>> <- date,
         <<hour::binary-size(2), minute::binary-size(2)>> <- hm,
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour),
         {minute, ""} <- Integer.parse(minute),
         {:ok, naive} <- NaiveDateTime.new(year, month, day, hour, minute, 0),
         {:ok, unix} <- Timestamps.local_naive_to_unix(naive) do
      {:ok, unix}
    else
      _other -> {:error, :bad_preview}
    end
  end

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, source: :retention_safe_ls) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp cleanup_io_opts(lane, path, result) do
    volume_key = Map.get(result, :io_volume_key) || {:path, Path.expand(path)}

    # Sync retention cleanup is still a supported fallback and is exercised by
    # tests. Keep its final unlink/rmdir work on the same DiskIoScheduler lanes
    # as DeleteQueue so switching between sync and async delete modes does not
    # bypass archive-write pressure limits.
    [
      io_lane: lane,
      io_volume: volume_key,
      scheduler: Map.get(result, :disk_io_scheduler, SesameDvr.DiskIoScheduler)
    ]
  end

  defp put_cleanup_io_volume(result, %{id: id}) when is_binary(id) and id != "" do
    %{result | io_volume_key: {:volume, id}}
  end

  defp put_cleanup_io_volume(result, _volume), do: result

  defp remove_empty_dir(path), do: remove_empty_dir(path, nil)

  defp remove_empty_dir(path, result) do
    opts =
      if is_map(result) do
        cleanup_io_opts(:delete_dir, path, result)
      else
        [io_lane: :delete_dir, io_volume: {:path, Path.expand(path)}]
      end

    case RawFileIO.rmdir(path, opts) do
      :ok -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp prune_empty_child_dirs(base_dir) do
    if RawFileIO.dir?(base_dir, source: :retention_prune_child_base_dir) do
      base_dir
      |> safe_ls()
      |> Enum.each(fn entry -> prune_empty_dir(Path.join(base_dir, entry)) end)
    end
  end

  defp prune_empty_dir(path) do
    if RawFileIO.dir?(path, source: :retention_prune_empty_dir) do
      path
      |> safe_ls()
      |> Enum.each(fn entry -> prune_empty_dir(Path.join(path, entry)) end)

      remove_empty_dir(path)
    end
  end

  defp prune_empty_parent_dirs(path, stop_dir, result) do
    prune_empty_parent_dir(Path.dirname(path), Path.expand(stop_dir), result)
  end

  defp prune_empty_parent_dir(path, stop_dir, result) do
    expanded_path = Path.expand(path)

    cond do
      expanded_path == stop_dir ->
        :ok

      not String.starts_with?(expanded_path, stop_dir <> "/") ->
        :ok

      true ->
        remove_empty_dir(expanded_path, result)
        prune_empty_parent_dir(Path.dirname(expanded_path), stop_dir, result)
    end
  end
end
