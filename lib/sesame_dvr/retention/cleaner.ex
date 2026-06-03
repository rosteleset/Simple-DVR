defmodule SesameDvr.Retention.Cleaner do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.RetentionDuration
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.EventLogStore
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Retention.IndexMutationQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.ArchiveIndexWriter
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.PreviewCameraIndex
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Storage.VolumeStatus

  @day_ms 24 * 60 * 60 * 1_000
  @hour_ms 60 * 60 * 1_000
  @preview_file_regex ~r/^(\d{8})_(\d{4})_preview\.(?:mp4|jpg)$/
  @default_max_expired_dirs_per_camera 24
  @default_max_unknown_expired_dirs_per_camera 2
  @default_max_expired_files_per_camera 2_000
  @retention_catalog_cache_table :sesame_dvr_retention_catalog_cache
  @default_retention_catalog_cache_ttl_ms 300_000
  @default_retention_catalog_camera_cache_ttl_ms 60 * 60 * 1_000
  @default_retention_volume_cleanup_concurrency 4
  @default_volume_pressure_headroom_percent 12.0
  @default_volume_pressure_min_percent 85.0
  @default_retention_catalog_lookup_enabled true
  @default_retention_filesystem_fallback_enabled false
  @default_retention_pressure_filesystem_fallback_enabled true
  @retention_planned_delete_cache_table :sesame_dvr_retention_planned_delete_cache
  @default_retention_planned_delete_cache_ttl_ms 5 * 60 * 1_000
  @default_retention_planned_delete_cache_prune_interval_ms 60_000
  @default_max_deleted_bytes_per_tick 16 * 1024 * 1024 * 1024
  @default_max_deleted_files_per_tick 20_000
  @default_max_deleted_dirs_per_tick 384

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
      %Camera{} = camera -> cleanup_camera(dvr_root, camera, now_ms, retention_days_limit)
      _other -> :ok
    end)

    :ok
  end

  def ensure_retention_catalog_cache! do
    _table = ensure_retention_catalog_cache_table()
    :ok
  end

  def cleanup_with_report(%Config{} = config, now_ms) when is_integer(now_ms) do
    cleanup_with_report(config, now_ms, [])
  end

  def cleanup_with_report(%Config{} = config, now_ms, opts)
      when is_integer(now_ms) and is_list(opts) do
    cleanup_storage_with_report(config, now_ms, opts)
  end

  defp cleanup_storage_with_report(%Config{} = config, now_ms, opts) do
    _ = ensure_retention_planned_delete_cache_table()

    retention_days_limit = LicenseGuard.retention_days_limit()
    status_snapshot = VolumeStatus.snapshot(config, retention_volume_status_opts(opts))
    status_by_id = Map.new(status_snapshot.volumes, &{&1.id, &1})
    storage_volumes = Config.storage_volumes(config)
    {cameras, camera_window} = camera_window(config.cameras, opts)
    active_paths_by_volume_camera = active_write_paths_by_volume_camera(status_snapshot)
    retention_catalogs = retention_catalogs_by_volume(storage_volumes, opts)

    explicit_filesystem_fallback? = retention_filesystem_fallback_enabled?(opts)
    pressure_filesystem_fallback? = pressure_filesystem_fallback_enabled?(status_snapshot, opts)
    filesystem_fallback? = explicit_filesystem_fallback? or pressure_filesystem_fallback?

    catalog_cleanup_mode =
      cond do
        explicit_filesystem_fallback? -> :filesystem
        pressure_filesystem_fallback? -> :pressure
        true -> false
      end

    base_report =
      new_retention_report(:storage)
      |> put_camera_window_progress(camera_window, 0)
      |> put_volume_pressure_report(status_snapshot)

    {report, catalog_changes, processed_cameras} =
      Enum.reduce_while(
        cameras,
        {base_report, new_retention_catalog_changes(), 0},
        fn
          %Camera{} = camera, {report, catalog_changes, processed_cameras} ->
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
                catalog_cleanup_mode,
                opts
              )

            report = merge_retention_reports(report, camera_report)

            catalog_changes =
              merge_retention_catalog_changes(catalog_changes, camera_catalog_changes)

            processed_cameras = processed_cameras + 1

            if retention_tick_budget_exhausted?(report, opts) do
              {:halt,
               {mark_retention_tick_budget_exhausted(report), catalog_changes, processed_cameras}}
            else
              {:cont, {report, catalog_changes, processed_cameras}}
            end

          _other, acc ->
            {:cont, acc}
        end
      )

    report
    |> put_camera_window_progress(camera_window, processed_cameras)
    |> merge_retention_reports(flush_retention_catalog_changes(catalog_changes, opts))
  end

  defp cleanup_storage_camera_with_report(
         storage_volumes,
         %Camera{} = camera,
         now_ms,
         retention_days_limit,
         status_by_id,
         active_paths_by_volume_camera,
         retention_catalogs,
         filesystem_fallback?,
         catalog_cleanup_mode,
         opts
       )
       when is_list(storage_volumes) do
    case effective_retention_days(camera.retention_days, retention_days_limit) do
      retention_days when is_number(retention_days) ->
        retention_ms = trunc(retention_days * @day_ms)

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
          catalog_cleanup_mode,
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
         catalog_cleanup_mode,
         opts
       ) do
    concurrency = retention_volume_cleanup_concurrency(length(storage_volumes))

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
          catalog_cleanup_mode,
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
            catalog_cleanup_mode,
            opts
          )
        end,
        max_concurrency: concurrency,
        timeout: :infinity,
        ordered: false
      )
      |> Enum.map(fn
        {:ok, result} -> result
        {:exit, _reason} -> {new_retention_report(:storage), new_retention_catalog_changes()}
      end)
    end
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
         catalog_cleanup_mode,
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
            Map.get(retention_catalogs, retention_catalog_change_key(volume), :error),
            filesystem_fallback?,
            catalog_cleanup_mode,
            opts
          )

        {
          report
          |> increment_report(:online_placements, 1)
          |> merge_cleanup_result(result),
          retention_catalog_changes_for_result(volume, camera.name, result)
        }

      _status ->
        mark_retention_pending(volume, camera.name, now_ms, retention_ms, opts)
        {increment_report(report, :pending_placements, 1), new_retention_catalog_changes()}
    end
  end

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
      if File.dir?(base_dir) do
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
      notify_archive_retention_deleted(camera_name, retention_days, result)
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
      if File.dir?(base_dir) do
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
         %Camera{name: camera_name},
         now_ms,
         retention_days,
         retention_ms,
         active_paths,
         retention_catalog,
         filesystem_fallback?,
         catalog_cleanup_mode,
         opts
       ) do
    base_dir = ArchiveStorage.camera_path(volume, camera_name)
    cutoff_ms = max(now_ms - retention_ms, 0)

    result =
      if retention_catalog_cleanup_needed?(
           retention_catalog,
           camera_name,
           cutoff_ms,
           catalog_cleanup_mode
         ) do
        initial_result = new_cleanup_result(opts)

        # The retention catalog already tells us whether this camera can have
        # expired archive data. Avoid a preflight File.dir?/stat for every
        # camera/volume pair; at 1000 streams x 12 volumes that metadata check
        # competes directly with ingest and delete I/O. Missing directories are
        # handled by the lower index/load/list paths as empty work.
        {hour_dirs, initial_result} =
          timed_cleanup_result(initial_result, :hour_dir_lookup_ms, :hour_dir_lookup_count, fn ->
            retention_storage_hour_dirs(
              volume,
              camera_name,
              base_dir,
              now_ms,
              retention_ms,
              retention_catalog,
              filesystem_fallback?
            )
          end)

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
              active_paths
            )

          if cleanup_budget_exhausted?(result) do
            {:halt, result}
          else
            {:cont, result}
          end
        end)
      else
        new_cleanup_result(opts)
      end

    result = refresh_storage_preview_indexes(volume, camera_name, result)

    if result.deleted? do
      notify_archive_retention_deleted(camera_name, retention_days, result)
    end

    result
  end

  defp refresh_storage_preview_indexes(_volume, _camera_name, %{deleted?: false} = result) do
    result
  end

  defp refresh_storage_preview_indexes(
         _volume,
         _camera_name,
         %{index_flush_mode: :async} = result
       ) do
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

    result =
      Enum.reduce(changed_hour_keys, result, fn hour_key, result ->
        volume
        |> PreviewCameraIndex.refresh_hour(camera_name, hour_key, compression_level: 0)
        |> put_preview_index_update_result(result)
      end)

    volume
    |> PreviewCameraIndex.delete_hours(camera_name, deleted_hour_keys, compression_level: 0)
    |> put_preview_index_update_result(result)
  end

  defp put_preview_index_update_result(:ok, result), do: result

  defp put_preview_index_update_result({:error, reason}, result) do
    result
    |> increment_result(:index_write_errors, 1)
    |> increment_result(:edquot_errors, if(edquot_reason?(reason), do: 1, else: 0))
  end

  defp put_preview_index_update_result(_other, result), do: result

  defp retention_catalogs_by_volume(volumes, opts) when is_list(volumes) do
    if retention_catalog_lookup_enabled?(opts) do
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = retention_catalog_cache_ttl_ms()
      camera_ttl_ms = retention_catalog_camera_cache_ttl_ms()

      Map.new(volumes, fn volume ->
        {retention_catalog_change_key(volume),
         cached_retention_catalog(volume, now_ms, ttl_ms, camera_ttl_ms)}
      end)
    else
      %{}
    end
  end

  defp retention_catalog_lookup_enabled?(opts) do
    case Keyword.get(opts, :retention_catalog_lookup_enabled) do
      value when is_boolean(value) ->
        value

      _other ->
        Application.get_env(
          :sesame_dvr,
          :retention_catalog_lookup_enabled,
          @default_retention_catalog_lookup_enabled
        ) == true
    end
  end

  defp retention_filesystem_fallback_enabled?(opts) do
    case Keyword.get(opts, :retention_filesystem_fallback_enabled) do
      value when is_boolean(value) ->
        value

      _other ->
        Application.get_env(
          :sesame_dvr,
          :retention_filesystem_fallback_enabled,
          @default_retention_filesystem_fallback_enabled
        ) == true
    end
  end

  defp pressure_filesystem_fallback_enabled?(status_snapshot, opts) do
    retention_pressure_filesystem_fallback_enabled?(opts) and
      volume_pressure_present?(status_snapshot)
  end

  defp retention_pressure_filesystem_fallback_enabled?(opts) do
    case Keyword.get(opts, :retention_pressure_filesystem_fallback_enabled) do
      value when is_boolean(value) ->
        value

      _other ->
        Application.get_env(
          :sesame_dvr,
          :retention_pressure_filesystem_fallback_enabled,
          @default_retention_pressure_filesystem_fallback_enabled
        ) == true
    end
  end

  defp volume_pressure_present?(%{volumes: volumes}) when is_list(volumes) do
    Enum.any?(volumes, fn volume ->
      used_percent = numeric_percent(Map.get(volume, :usedPercent))
      Map.get(volume, :full) == true or volume_high_usage?(volume, used_percent)
    end)
  end

  defp volume_pressure_present?(_status_snapshot), do: false

  defp retention_delete_mode(opts) do
    case Keyword.get(opts, :retention_delete_mode) do
      :async -> :async
      :sync -> :sync
      _other -> :sync
    end
  end

  defp retention_index_flush_mode(opts) do
    case Keyword.get(opts, :retention_index_flush_mode) do
      :async -> :async
      :sync -> :sync
      _other -> :sync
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
        prune_retention_catalog_camera_cache(table, key, now_ms, camera_ttl_ms)
        {:ok, retention_catalog_handle(key, volume, camera_ttl_ms)}

      _other ->
        retention_catalog(volume, camera_ttl_ms)
    end
  end

  defp retention_catalog_handle(key, volume, camera_ttl_ms) do
    %{cache_key: key, volume: volume, camera_cache_ttl_ms: camera_ttl_ms}
  end

  defp retention_catalog_meta_key(key), do: {:meta, key}
  defp retention_catalog_camera_key(key, camera_name), do: {:camera, key, camera_name}
  defp retention_catalog_known_camera_key(key, camera_name), do: {:known_camera, key, camera_name}

  defp retention_catalog_deleted_hours_key(key, camera_name),
    do: {:deleted_hours, key, camera_name}

  defp retention_catalog_updated_hours_key(key, camera_name),
    do: {:updated_hours, key, camera_name}

  defp update_retention_catalog_cache(%{volume: volume} = change, hour_updates)
       when is_list(hour_updates) do
    case :ets.whereis(@retention_catalog_cache_table) do
      :undefined ->
        :ok

      table ->
        key = retention_catalog_change_key(volume)
        now_ms = System.monotonic_time(:millisecond)
        camera_ttl_ms = retention_catalog_camera_cache_ttl_ms()

        case :ets.lookup(table, retention_catalog_meta_key(key)) do
          [{_meta_key, _cached_at_ms}] ->
            prune_retention_catalog_camera_cache(table, key, now_ms, camera_ttl_ms)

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
              camera_ttl_ms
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

      camera_key = retention_catalog_camera_key(key, camera_name)
      deleted_hours_key = retention_catalog_deleted_hours_key(key, camera_name)

      put_retention_catalog_deleted_hours(
        table,
        deleted_hours_key,
        hour_key_list,
        now_ms,
        camera_ttl_ms
      )

      case cached_retention_catalog_camera_hours(table, camera_key, now_ms, camera_ttl_ms) do
        {:ok, hours} ->
          case Map.drop(hours, hour_key_list) do
            remaining when map_size(remaining) == 0 -> :ets.delete(table, camera_key)
            remaining -> put_retention_catalog_camera_hours(table, camera_key, remaining, now_ms)
          end

        :expired ->
          :ets.delete(table, camera_key)

        :missing ->
          :ok
      end
    end)
  end

  defp apply_retention_catalog_cache_upserts(
         table,
         key,
         volume,
         hour_updates,
         now_ms,
         camera_ttl_ms
       )
       when is_list(hour_updates) do
    Enum.each(hour_updates, fn
      %{camera: camera_name, hour_key: hour_key} = update
      when is_binary(camera_name) and is_binary(hour_key) ->
        placement = retention_catalog_cache_placement(volume, update)
        camera_key = retention_catalog_camera_key(key, camera_name)
        known_camera_key = retention_catalog_known_camera_key(key, camera_name)

        put_retention_catalog_known_summary(table, known_camera_key, true)
        put_retention_catalog_updated_hour(table, key, camera_name, hour_key, placement, now_ms)

        case cached_retention_catalog_camera_hours(table, camera_key, now_ms, camera_ttl_ms) do
          {:ok, hours} ->
            put_retention_catalog_camera_hours(
              table,
              camera_key,
              Map.put(hours, hour_key, [placement]),
              now_ms
            )

          :expired ->
            :ets.delete(table, camera_key)

          :missing ->
            :ok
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

    %{
      hour_key: hour_key,
      hour_path: retention_catalog_cache_hour_path(volume, hour_path),
      index_file:
        HourIndex.filename(hour_index_writer_id: HourIndex.writer_id_for_volume(volume)),
      from_unix_ms: Map.get(summary, :from_unix_ms),
      to_unix_ms: Map.get(summary, :to_unix_ms),
      segment_count: Map.get(summary, :count, 0),
      bytes: Map.get(summary, :bytes),
      ranges: Map.get(summary, :ranges, []),
      latest_segment_unix_ms: Map.get(summary, :to_unix_ms),
      generation: Map.get(hour_index, :generation),
      status: :online,
      retention_pending: false,
      fingerprint: Map.get(hour_index, :folder_fingerprint),
      summary: summary
    }
    |> drop_nil_map_values()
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
    case Application.get_env(
           :sesame_dvr,
           :retention_catalog_cache_ttl_ms,
           @default_retention_catalog_cache_ttl_ms
         ) do
      value when is_integer(value) and value >= 0 -> value
      _other -> @default_retention_catalog_cache_ttl_ms
    end
  end

  defp retention_catalog_camera_cache_ttl_ms do
    case Application.get_env(
           :sesame_dvr,
           :retention_catalog_camera_cache_ttl_ms,
           @default_retention_catalog_camera_cache_ttl_ms
         ) do
      value when is_integer(value) and value >= 0 -> value
      _other -> @default_retention_catalog_camera_cache_ttl_ms
    end
  end

  defp put_retention_catalog_known_summary(table, key, true) do
    case :ets.lookup(table, key) do
      [{^key, existing}] when is_map(existing) -> :ok
      _missing_or_unknown -> :ets.insert(table, {key, true})
    end
  end

  defp put_retention_catalog_known_summary(table, key, summary) do
    :ets.insert(table, {key, retention_catalog_known_summary(summary)})
  end

  defp retention_catalog_known_summary(summary) when is_map(summary) do
    summary
    |> Map.take([
      :from_unix_ms,
      :to_unix_ms,
      :hour_count,
      :segment_count,
      :bytes,
      :retention_pending_count
    ])
    |> drop_nil_map_values()
  end

  defp retention_catalog_known_summary(_summary), do: true

  defp put_retention_catalog_camera_hours(table, camera_key, hours, now_ms)
       when is_map(hours) do
    :ets.insert(table, {camera_key, {:hours, now_ms, hours}})
  end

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
    end
  end

  defp put_retention_catalog_updated_hour(
         table,
         key,
         camera_name,
         hour_key,
         placement,
         now_ms
       )
       when is_binary(camera_name) and is_binary(hour_key) and is_map(placement) do
    updated_hours_key = retention_catalog_updated_hours_key(key, camera_name)

    updated_hours =
      case :ets.lookup(table, updated_hours_key) do
        [{^updated_hours_key, {:updated_hours, _loaded_at_ms, hours}}] when is_map(hours) ->
          hours

        _missing_or_invalid ->
          %{}
      end

    :ets.insert(
      table,
      {updated_hours_key, {:updated_hours, now_ms, Map.put(updated_hours, hour_key, [placement])}}
    )
  end

  defp cached_retention_catalog_camera_hours(table, camera_key, now_ms, ttl_ms) do
    case :ets.lookup(table, camera_key) do
      [{^camera_key, entry}] -> retention_catalog_camera_hours_entry(entry, now_ms, ttl_ms)
      _missing -> :missing
    end
  end

  defp retention_catalog_camera_hours_entry({:hours, loaded_at_ms, hours}, now_ms, ttl_ms)
       when is_integer(loaded_at_ms) and is_map(hours) do
    if ttl_ms > 0 and now_ms - loaded_at_ms <= ttl_ms do
      {:ok, hours}
    else
      :expired
    end
  end

  defp retention_catalog_camera_hours_entry(hours, _now_ms, ttl_ms) when is_map(hours) do
    if ttl_ms > 0, do: {:ok, hours}, else: :expired
  end

  defp retention_catalog_camera_hours_entry(_entry, _now_ms, _ttl_ms), do: :expired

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

  defp cached_retention_catalog_updated_hours(table, updated_hours_key, now_ms, ttl_ms) do
    case :ets.lookup(table, updated_hours_key) do
      [{^updated_hours_key, {:updated_hours, loaded_at_ms, hours}}]
      when is_integer(loaded_at_ms) and is_map(hours) ->
        if ttl_ms > 0 and now_ms - loaded_at_ms <= ttl_ms do
          {:ok, hours}
        else
          :expired
        end

      _missing ->
        :missing
    end
  end

  defp prune_retention_catalog_camera_cache(table, key, now_ms, ttl_ms) do
    # The volume-level cache is refreshed by every retention mutation so it can
    # legitimately live for a long cursor pass. Camera hour maps are much larger:
    # prune them on their own TTL so a 1000-camera pass does not slowly rebuild a
    # full in-memory hour catalog that competes with ingest RSS.
    table
    |> :ets.match_object({{:camera, key, :_}, :_})
    |> Enum.each(fn {camera_key, entry} ->
      case retention_catalog_camera_hours_entry(entry, now_ms, ttl_ms) do
        {:ok, _hours} -> :ok
        :expired -> :ets.delete(table, camera_key)
      end
    end)

    table
    |> :ets.match_object({{:deleted_hours, key, :_}, :_})
    |> Enum.each(fn {deleted_hours_key, _entry} ->
      case cached_retention_catalog_deleted_hours(table, deleted_hours_key, now_ms, ttl_ms) do
        {:ok, _deleted_hours} -> :ok
        _expired_or_missing -> :ets.delete(table, deleted_hours_key)
      end
    end)

    table
    |> :ets.match_object({{:updated_hours, key, :_}, :_})
    |> Enum.each(fn {updated_hours_key, _entry} ->
      case cached_retention_catalog_updated_hours(table, updated_hours_key, now_ms, ttl_ms) do
        {:ok, _updated_hours} -> :ok
        _expired_or_missing -> :ets.delete(table, updated_hours_key)
      end
    end)
  end

  defp retention_storage_hour_dirs(
         volume,
         camera_name,
         base_dir,
         now_ms,
         retention_ms,
         {:ok, catalog},
         filesystem_fallback?
       ) do
    cutoff_ms = max(now_ms - retention_ms, 0)

    case retention_catalog_summary_hour_dirs(catalog, volume, camera_name, base_dir, cutoff_ms) do
      {:ok, []} when filesystem_fallback? ->
        retention_catalog_camera_hour_dirs(
          catalog,
          volume,
          camera_name,
          base_dir,
          cutoff_ms,
          filesystem_fallback?
        )

      {:ok, hour_dirs} ->
        hour_dirs

      :unknown ->
        retention_catalog_camera_hour_dirs(
          catalog,
          volume,
          camera_name,
          base_dir,
          cutoff_ms,
          filesystem_fallback?
        )
    end
  end

  defp retention_storage_hour_dirs(
         _volume,
         _camera_name,
         base_dir,
         now_ms,
         retention_ms,
         _catalog,
         filesystem_fallback?
       ) do
    cutoff_ms = max(now_ms - retention_ms, 0)
    retention_fallback_hour_dirs(base_dir, cutoff_ms, filesystem_fallback?)
  end

  defp retention_catalog_camera_hour_dirs(
         catalog,
         volume,
         camera_name,
         base_dir,
         cutoff_ms,
         filesystem_fallback?
       ) do
    deleted_hour_keys = retention_catalog_deleted_hour_keys(catalog, camera_name)
    updated_hours = retention_catalog_updated_hours(catalog, camera_name)

    case retention_catalog_camera_hours(catalog, camera_name) do
      hours when is_map(hours) and map_size(hours) > 0 ->
        hour_dirs =
          hours
          |> Map.drop(MapSet.to_list(deleted_hour_keys))
          |> retention_catalog_candidate_hour_dirs(volume, base_dir, cutoff_ms)
          |> Kernel.++(retention_unknown_cutoff_hour_dirs(hours, volume, base_dir, cutoff_ms))
          |> reject_deleted_retention_hour_dirs(deleted_hour_keys)
          |> reject_updated_retention_hour_dirs(updated_hours, cutoff_ms)
          |> uniq_retention_hour_dirs()

        if hour_dirs == [] and filesystem_fallback? do
          retention_filtered_fallback_hour_dirs(
            base_dir,
            cutoff_ms,
            filesystem_fallback?,
            deleted_hour_keys,
            updated_hours
          )
        else
          hour_dirs
        end

      _missing_camera ->
        retention_filtered_fallback_hour_dirs(
          base_dir,
          cutoff_ms,
          filesystem_fallback?,
          deleted_hour_keys,
          updated_hours
        )
    end
  end

  defp retention_fallback_hour_dirs(base_dir, cutoff_ms, true) do
    retention_filesystem_candidate_hour_dirs(base_dir, cutoff_ms)
  end

  defp retention_fallback_hour_dirs(_base_dir, _cutoff_ms, _filesystem_fallback?), do: []

  defp retention_filtered_fallback_hour_dirs(
         base_dir,
         cutoff_ms,
         filesystem_fallback?,
         deleted_hour_keys,
         updated_hours
       ) do
    base_dir
    |> retention_fallback_hour_dirs(cutoff_ms, filesystem_fallback?)
    |> reject_deleted_retention_hour_dirs(deleted_hour_keys)
    |> reject_updated_retention_hour_dirs(updated_hours, cutoff_ms)
  end

  # Keep the full retention catalog out of the Scheduler heap. ETS stores only
  # known-camera markers up front; hour maps are loaded lazily for the current
  # cursor window so retention cleanup does not wildcard every camera at once.
  defp retention_catalog_camera_hours(
         %{cache_key: key, volume: volume, camera_cache_ttl_ms: camera_ttl_ms},
         camera_name
       )
       when is_binary(camera_name) do
    table = ensure_retention_catalog_cache_table()
    camera_key = retention_catalog_camera_key(key, camera_name)
    now_ms = System.monotonic_time(:millisecond)

    case cached_retention_catalog_camera_hours(table, camera_key, now_ms, camera_ttl_ms) do
      {:ok, hours} ->
        Map.drop(
          hours,
          MapSet.to_list(
            retention_catalog_deleted_hour_keys(table, key, camera_name, now_ms, camera_ttl_ms)
          )
        )

      :expired ->
        :ets.delete(table, camera_key)

        load_retention_catalog_camera_hours(
          table,
          key,
          volume,
          camera_name,
          now_ms,
          camera_ttl_ms
        )

      :missing ->
        load_retention_catalog_camera_hours(
          table,
          key,
          volume,
          camera_name,
          now_ms,
          camera_ttl_ms
        )
    end
  end

  defp retention_catalog_camera_hours(%{cameras: cameras}, camera_name) when is_map(cameras) do
    Map.get(cameras, camera_name)
  end

  defp retention_catalog_camera_hours(_catalog, _camera_name), do: nil

  defp load_retention_catalog_camera_hours(
         table,
         key,
         volume,
         camera_name,
         now_ms,
         camera_ttl_ms
       ) do
    known_camera_key = retention_catalog_known_camera_key(key, camera_name)

    case :ets.lookup(table, known_camera_key) do
      [{^known_camera_key, marker}] when marker == true or is_map(marker) ->
        case CameraIndex.load(volume, camera_name, validate_loaded_placements: false) do
          {:ok, %{hours: hours}} when is_map(hours) ->
            deleted_hour_keys =
              retention_catalog_deleted_hour_keys(table, key, camera_name, now_ms, camera_ttl_ms)

            hours = Map.drop(hours, MapSet.to_list(deleted_hour_keys))

            put_retention_catalog_camera_hours(
              table,
              retention_catalog_camera_key(key, camera_name),
              hours,
              now_ms
            )

            hours

          _other ->
            nil
        end

      _missing ->
        nil
    end
  end

  defp retention_catalog_cleanup_needed?(_catalog, _camera_name, _cutoff_ms, :filesystem),
    do: true

  defp retention_catalog_cleanup_needed?({:ok, catalog}, camera_name, cutoff_ms, :pressure) do
    case retention_catalog_camera_summary(catalog, camera_name) do
      {:hours, hours} -> retention_catalog_hours_need_cleanup?(hours, cutoff_ms)
      {:summary, summary} -> retention_catalog_summary_needs_cleanup?(summary, cutoff_ms)
      :missing -> true
      :unknown -> true
    end
  end

  defp retention_catalog_cleanup_needed?(_catalog, _camera_name, _cutoff_ms, :pressure),
    do: true

  defp retention_catalog_cleanup_needed?({:ok, catalog}, camera_name, cutoff_ms, false) do
    case retention_catalog_camera_summary(catalog, camera_name) do
      {:hours, hours} -> retention_catalog_hours_need_cleanup?(hours, cutoff_ms)
      {:summary, summary} -> retention_catalog_summary_needs_cleanup?(summary, cutoff_ms)
      :missing -> false
      :unknown -> true
    end
  end

  defp retention_catalog_cleanup_needed?(_catalog, _camera_name, _cutoff_ms, _fallback?),
    do: false

  defp retention_catalog_camera_summary(
         %{cache_key: key, camera_cache_ttl_ms: camera_ttl_ms},
         camera_name
       ) do
    table = ensure_retention_catalog_cache_table()
    camera_key = retention_catalog_camera_key(key, camera_name)
    known_camera_key = retention_catalog_known_camera_key(key, camera_name)
    now_ms = System.monotonic_time(:millisecond)

    case cached_retention_catalog_camera_hours(table, camera_key, now_ms, camera_ttl_ms) do
      {:ok, hours} ->
        {:hours, hours}

      :expired ->
        :ets.delete(table, camera_key)
        retention_catalog_known_camera_summary(table, known_camera_key)

      :missing ->
        retention_catalog_known_camera_summary(table, known_camera_key)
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

  defp retention_catalog_updated_hours(
         %{cache_key: key, camera_cache_ttl_ms: camera_ttl_ms},
         camera_name
       ) do
    table = ensure_retention_catalog_cache_table()
    now_ms = System.monotonic_time(:millisecond)
    updated_hours_key = retention_catalog_updated_hours_key(key, camera_name)

    case cached_retention_catalog_updated_hours(table, updated_hours_key, now_ms, camera_ttl_ms) do
      {:ok, hours} ->
        hours

      :expired ->
        :ets.delete(table, updated_hours_key)
        %{}

      :missing ->
        %{}
    end
  end

  defp retention_catalog_updated_hours(_catalog, _camera_name), do: %{}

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

  defp retention_catalog_summary_hour_dirs(catalog, volume, camera_name, base_dir, cutoff_ms) do
    deleted_hour_keys = retention_catalog_deleted_hour_keys(catalog, camera_name)

    case retention_catalog_camera_summary(catalog, camera_name) do
      {:hours, hours} when is_map(hours) ->
        {:ok,
         hours
         |> Map.drop(MapSet.to_list(deleted_hour_keys))
         |> retention_catalog_candidate_hour_dirs(volume, base_dir, cutoff_ms)
         |> Kernel.++(retention_unknown_cutoff_hour_dirs(hours, volume, base_dir, cutoff_ms))
         |> reject_deleted_retention_hour_dirs(deleted_hour_keys)
         |> uniq_retention_hour_dirs()}

      {:summary, summary} when is_map(summary) ->
        # VolumeIndex summaries are intentionally coarse, but for dense archive
        # timelines they are good enough to synthesize expired hour-dir delete
        # candidates without reading CameraIndex for every camera-volume pair.
        # Missing physical dirs feed back through DeleteQueue/IndexMutationQueue
        # as tombstones, which is cheaper than making retention planning reread
        # hundreds of CameraIndex files every tick on 1000-stream nodes. Sparse
        # summaries still fall back to exact CameraIndex hours to avoid spraying
        # deletes across large gaps.
        updated_hours = retention_catalog_updated_hours(catalog, camera_name)

        case retention_summary_hour_dirs(
               summary,
               base_dir,
               cutoff_ms,
               deleted_hour_keys,
               updated_hours
             ) do
          {:ok, hour_dirs} ->
            {:ok, hour_dirs}

          :unknown ->
            hours = retention_catalog_camera_hours(catalog, camera_name)

            if is_map(hours) do
              {:ok,
               hours
               |> Map.drop(MapSet.to_list(deleted_hour_keys))
               |> retention_catalog_candidate_hour_dirs(volume, base_dir, cutoff_ms)
               |> Kernel.++(
                 retention_unknown_cutoff_hour_dirs(hours, volume, base_dir, cutoff_ms)
               )
               |> reject_deleted_retention_hour_dirs(deleted_hour_keys)
               |> uniq_retention_hour_dirs()}
            else
              :unknown
            end
        end

      :missing ->
        {:ok, []}

      :unknown ->
        :unknown
    end
  end

  defp retention_summary_hour_dirs(
         summary,
         base_dir,
         cutoff_ms,
         deleted_hour_keys,
         updated_hours
       ) do
    case retention_summary_candidate_hour_dirs(summary, base_dir, cutoff_ms) do
      {:ok, hour_dirs} ->
        {:ok,
         hour_dirs
         |> reject_deleted_retention_hour_dirs(deleted_hour_keys)
         |> reject_updated_retention_hour_dirs(updated_hours, cutoff_ms)
         |> uniq_retention_hour_dirs()}

      :unknown ->
        :unknown
    end
  end

  defp retention_catalog_candidate_hour_dirs(hours, volume, base_dir, cutoff_ms)
       when is_map(hours) do
    Enum.flat_map(hours, fn {hour_key, placements} ->
      placements = List.wrap(placements)

      if catalog_hour_needs_retention?(hour_key, placements, cutoff_ms) do
        Enum.flat_map(
          placements,
          &retention_catalog_placement_hour_dir(volume, base_dir, hour_key, &1)
        )
      else
        []
      end
    end)
  end

  defp retention_catalog_placement_hour_dir(
         volume,
         _base_dir,
         hour_key,
         %{hour_path: hour_path} = placement
       )
       when is_binary(hour_path) do
    hour_path =
      case Path.type(hour_path) do
        :absolute -> hour_path
        _relative -> Path.join(volume.root, hour_path)
      end

    # CameraIndex already gave us the durable placement path. Do not add a
    # second StorageLayout fallback here: resolving that fallback stats the
    # filesystem for every indexed hour, and a no-stat fallback would create a
    # duplicate synthetic delete for a path that was not actually indexed.
    # Missing indexed paths are handled by DeleteQueue feedback/tombstones.
    retention_indexed_hour_dir(
      hour_key,
      hour_path,
      retention_hour_metadata_from_placement(placement)
    )
  end

  defp retention_catalog_placement_hour_dir(_volume, base_dir, hour_key, _placement) do
    # Legacy placements may lack hour_path. In that case synthesize the archive
    # layout path without statting it; physical delete/missing-dir feedback is
    # the layer that reconciles stale index entries.
    retention_storage_layout_hour_dir(base_dir, hour_key, stat: false)
  end

  defp retention_unknown_cutoff_hour_dirs(hours, volume, base_dir, cutoff_ms)
       when is_map(hours) do
    with cutoff_hour_key when is_binary(cutoff_hour_key) <- cutoff_hour_key(cutoff_ms),
         placements when placements != [] <- List.wrap(Map.get(hours, cutoff_hour_key)),
         true <- Enum.any?(placements, &(not placement_retention_decidable?(&1))) do
      # Exact camera-hour summaries already tell us whether the boundary hour
      # still contains expired segments. Do not synthesize that hour again
      # while async index mutations are catching up, or stale HourIndex files
      # will re-plan the same segment deletes every retention tick. Legacy
      # placements without enough summary data still need the boundary scan.
      Enum.flat_map(
        placements,
        &retention_catalog_placement_hour_dir(volume, base_dir, cutoff_hour_key, &1)
      )
    else
      _other -> []
    end
  end

  defp retention_unknown_cutoff_hour_dirs(_hours, _volume, _base_dir, _cutoff_ms), do: []

  defp retention_summary_candidate_hour_dirs(summary, base_dir, cutoff_ms) when is_map(summary) do
    cond do
      not positive_count?(Map.get(summary, :segment_count)) ->
        {:ok, []}

      not is_integer(Map.get(summary, :from_unix_ms)) ->
        {:ok, []}

      Map.get(summary, :from_unix_ms) >= cutoff_hour_end_ms(cutoff_ms) ->
        {:ok, []}

      true ->
        from_unix_ms = Map.get(summary, :from_unix_ms)

        if sparse_retention_summary?(summary, from_unix_ms, cutoff_ms) do
          :unknown
        else
          hour_dirs =
            from_unix_ms
            |> retention_summary_candidate_hour_keys(cutoff_ms)
            |> Enum.flat_map(&retention_storage_layout_hour_dir(base_dir, &1, stat: false))

          {:ok, hour_dirs}
        end
    end
  end

  defp retention_summary_candidate_hour_dirs(_summary, _base_dir, _cutoff_ms), do: {:ok, []}

  defp sparse_retention_summary?(summary, from_unix_ms, cutoff_ms) do
    case Map.get(summary, :hour_count) do
      hour_count when is_integer(hour_count) and hour_count > 0 ->
        retention_summary_hour_range_count(from_unix_ms, cutoff_ms) > hour_count + 1

      _other ->
        false
    end
  end

  defp retention_summary_hour_range_count(from_unix_ms, cutoff_ms)
       when is_integer(from_unix_ms) and is_integer(cutoff_ms) do
    first_hour_ms = unix_hour_start_ms(max(from_unix_ms, 0))
    cutoff_hour_ms = unix_hour_start_ms(max(cutoff_ms, 0))

    if first_hour_ms <= cutoff_hour_ms do
      div(cutoff_hour_ms - first_hour_ms, @hour_ms) + 1
    else
      0
    end
  end

  defp retention_summary_hour_range_count(_from_unix_ms, _cutoff_ms), do: 0

  defp retention_summary_candidate_hour_keys(from_unix_ms, cutoff_ms)
       when is_integer(from_unix_ms) and is_integer(cutoff_ms) do
    first_hour_ms = unix_hour_start_ms(max(from_unix_ms, 0))
    cutoff_hour_ms = unix_hour_start_ms(max(cutoff_ms, 0))

    max_hours =
      Application.get_env(
        :sesame_dvr,
        :retention_summary_candidate_hours,
        @default_max_expired_dirs_per_camera + 1
      )
      |> normalize_positive_int(@default_max_expired_dirs_per_camera + 1)

    first_hour_ms
    |> Stream.iterate(&(&1 + @hour_ms))
    |> Stream.take_while(&(&1 <= cutoff_hour_ms))
    |> Enum.take(max_hours)
    |> then(fn hour_starts ->
      if cutoff_hour_ms in hour_starts do
        hour_starts
      else
        hour_starts ++ [cutoff_hour_ms]
      end
    end)
    |> Enum.uniq()
    |> Enum.flat_map(&hour_key_for_unix_ms/1)
  end

  defp retention_summary_candidate_hour_keys(_from_unix_ms, _cutoff_ms), do: []

  defp unix_hour_start_ms(unix_ms) when is_integer(unix_ms) and unix_ms >= 0 do
    div(unix_ms, @hour_ms) * @hour_ms
  end

  defp hour_key_for_unix_ms(unix_ms) when is_integer(unix_ms) and unix_ms >= 0 do
    with {:ok, relative} <- StorageLayout.archive_fmp4_relative_for_unix_ms(unix_ms),
         hour_key <- Path.dirname(relative),
         true <- StorageLayout.valid_hour_key?(hour_key) do
      [hour_key]
    else
      _other -> []
    end
  end

  defp normalize_positive_int(value, _default) when is_integer(value) and value > 0, do: value
  defp normalize_positive_int(_value, default), do: default

  defp retention_volume_cleanup_concurrency(volume_count) when is_integer(volume_count) do
    configured =
      Application.get_env(
        :sesame_dvr,
        :retention_volume_cleanup_concurrency,
        @default_retention_volume_cleanup_concurrency
      )
      |> normalize_positive_int(@default_retention_volume_cleanup_concurrency)

    configured
    |> min(max(volume_count, 1))
    |> max(1)
  end

  defp retention_storage_layout_hour_dir(base_dir, hour_key, opts) do
    if Keyword.get(opts, :stat, true) do
      case StorageLayout.hour_dir_for_key(base_dir, hour_key) do
        {:ok, hour_dir} -> [hour_dir]
        :error -> []
      end
    else
      retention_storage_layout_hour_dir_no_stat(base_dir, hour_key)
    end
  end

  defp retention_storage_layout_hour_dir_no_stat(base_dir, hour_key)
       when is_binary(base_dir) and is_binary(hour_key) do
    if StorageLayout.valid_hour_key?(hour_key) do
      [
        %{
          hour_key: hour_key,
          path: Path.join([base_dir | String.split(hour_key, "/", trim: true)]),
          metadata: %{}
        }
      ]
    else
      []
    end
  end

  defp retention_storage_layout_hour_dir_no_stat(_base_dir, _hour_key), do: []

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
         {:ok, %{type: :directory}} <- File.stat(year_path) do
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
         {:ok, %{type: :directory}} <- File.stat(month_path) do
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
         {:ok, %{type: :directory}} <- File.stat(day_path) do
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
         {:ok, hour_dir} <- StorageLayout.hour_dir_for_key(base_dir, hour_key) do
      [hour_dir]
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

  defp retention_indexed_hour_dir(hour_key, hour_path, metadata)
       when is_binary(hour_key) and is_binary(hour_path) do
    if StorageLayout.valid_hour_key?(hour_key) do
      [%{hour_key: hour_key, path: hour_path, metadata: metadata}]
    else
      []
    end
  end

  defp retention_hour_metadata_from_placement(placement) when is_map(placement) do
    placement
    |> Map.take([:index_file, :generation])
    |> Map.put(:bytes, placement_bytes_estimate(placement))
    |> drop_nil_map_values()
  end

  defp retention_hour_metadata_from_placement(_placement), do: %{}

  defp placement_bytes_estimate(%{bytes: bytes}) when is_integer(bytes) and bytes > 0,
    do: bytes

  defp placement_bytes_estimate(%{summary: %{bytes: bytes}})
       when is_integer(bytes) and bytes > 0,
       do: bytes

  defp placement_bytes_estimate(_placement), do: nil

  defp uniq_retention_hour_dirs(hour_dirs) when is_list(hour_dirs) do
    hour_dirs
    |> Enum.uniq_by(&{&1.hour_key, Path.expand(&1.path)})
    |> Enum.sort_by(& &1.hour_key)
  end

  defp reject_deleted_retention_hour_dirs(hour_dirs, deleted_hour_keys)
       when is_list(hour_dirs) do
    if MapSet.size(deleted_hour_keys) == 0 do
      hour_dirs
    else
      Enum.reject(hour_dirs, fn
        %{hour_key: hour_key} when is_binary(hour_key) ->
          MapSet.member?(deleted_hour_keys, hour_key)

        _other ->
          false
      end)
    end
  end

  defp reject_updated_retention_hour_dirs(hour_dirs, updated_hours, cutoff_ms)
       when is_list(hour_dirs) and is_map(updated_hours) do
    if map_size(updated_hours) == 0 do
      hour_dirs
    else
      Enum.reject(hour_dirs, fn
        %{hour_key: hour_key} when is_binary(hour_key) ->
          case Map.get(updated_hours, hour_key) do
            nil ->
              false

            placements ->
              not catalog_hour_needs_retention?(hour_key, List.wrap(placements), cutoff_ms)
          end

        _other ->
          false
      end)
    end
  end

  defp reject_updated_retention_hour_dirs(hour_dirs, _updated_hours, _cutoff_ms), do: hour_dirs

  defp catalog_hour_needs_retention?(hour_key, placements, cutoff_ms) do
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
         active_paths
       ) do
    hour_metadata = Map.get(hour_dir, :metadata, %{})

    case StorageLayout.hour_end_ms(hour_key) do
      {:ok, hour_end_ms} when now_ms - hour_end_ms > retention_ms ->
        if active_path_under?(active_paths, hour_path) do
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
            hour_metadata
          )
        else
          before_dirs_left = result.expired_dirs_left

          result =
            delete_expired_hour_dir(
              hour_key,
              hour_path,
              result,
              hour_bytes_estimate(hour_metadata)
            )

          if result.delete_mode == :sync and result.expired_dirs_left < before_dirs_left do
            prune_empty_parent_dirs(hour_path, base_dir)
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
          hour_metadata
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
         hour_metadata
       ) do
    before_hour_changed? = MapSet.member?(result.changed_hour_keys, hour_key)
    before_deleted_segment_paths = result.deleted_segment_paths
    preview_dir_exists? = File.dir?(Path.join(hour_path, ".previews"))

    {hour_segments_result, result} =
      timed_cleanup_result(result, :hour_index_load_ms, :hour_index_load_count, fn ->
        retention_hour_segments(
          volume,
          camera_name,
          hour_path,
          hour_metadata,
          retention_ms,
          active_paths
        )
      end)

    {result, index_update_mode} =
      case hour_segments_result do
        {:ok, %{segments: segments} = hour_index} ->
          result =
            Enum.reduce_while(segments, result, fn segment, result ->
              case cleanup_storage_index_segment(
                     hour_key,
                     hour_path,
                     segment,
                     retention_ms,
                     now_ms,
                     result,
                     preview_dir_exists?,
                     active_paths
                   ) do
                {:cont, result} -> {:cont, result}
                {:halt, result} -> {:halt, result}
              end
            end)

          {result, {:indexed, hour_index}}

        _error ->
          result =
            hour_path
            |> safe_ls()
            |> Enum.reduce_while(result, fn file_name, result ->
              case cleanup_storage_segment(
                     hour_key,
                     hour_path,
                     file_name,
                     nil,
                     nil,
                     retention_ms,
                     now_ms,
                     result,
                     preview_dir_exists?,
                     active_paths
                   ) do
                {:cont, result} -> {:cont, result}
                {:halt, result} -> {:halt, result}
              end
            end)

          {result, :rebuild}
      end

    if MapSet.member?(result.changed_hour_keys, hour_key) and not before_hour_changed? do
      deleted_filenames =
        result.deleted_segment_paths
        |> MapSet.difference(before_deleted_segment_paths)
        |> Enum.map(&Path.basename/1)

      {index_result, result} =
        timed_cleanup_result(result, :hour_index_update_ms, :hour_index_update_count, fn ->
          retention_hour_index_after_delete(
            volume,
            camera_name,
            hour_key,
            hour_path,
            index_update_mode,
            deleted_filenames,
            result.index_flush_mode
          )
        end)

      result =
        put_changed_hour_index(
          result,
          volume,
          camera_name,
          hour_key,
          hour_path,
          index_result,
          deleted_filenames
        )

      if result.delete_mode == :sync do
        remove_empty_dir(Path.join(hour_path, ".previews"))
        remove_empty_dir(hour_path)
        prune_empty_parent_dirs(hour_path, base_dir)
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

  defp retention_hour_index_segments(volume, camera_name, hour_path, metadata) do
    # Retention cleanup is already walking known hour directories. Loading an
    # existing hour index is enough here; HourIndex.ensure/3 would rescan the
    # whole folder, and default HourIndex.load/2 validates every indexed segment
    # with filesystem metadata calls. Loading exact index files also avoids
    # wildcard directory scans in hour folders that contain hundreds of segment
    # files. Retention deliberately trusts the index and lets best-effort
    # delete/orphan cleanup handle stale physical files after crashes.
    HourIndex.load(hour_path,
      hour_index_paths: retention_hour_index_paths(volume, camera_name, hour_path, metadata),
      validate_loaded_segments: false,
      fingerprint_dir_stat: false,
      fingerprint_samples: false
    )
  end

  defp retention_hour_segments(
         volume,
         camera_name,
         hour_path,
         metadata,
         _retention_ms,
         _active_paths
       ) do
    retention_hour_index_segments(volume, camera_name, hour_path, metadata)
  end

  defp retention_hour_index_paths(volume, camera_name, hour_path, metadata) do
    placement_paths =
      metadata
      |> Map.get(:index_file)
      |> safe_hour_index_filename()
      |> case do
        nil -> []
        filename -> [Path.join(hour_path, filename)]
      end

    writer_paths = [
      HourIndex.path(hour_path, hour_index_writer_id: HourIndex.writer_id_for_volume(volume)),
      HourIndex.path(hour_path),
      HourIndex.path(hour_path,
        hour_index_writer_id: IndexMutationQueue.retention_writer_id_for(volume, camera_name)
      )
    ]

    Enum.uniq(placement_paths ++ writer_paths)
  end

  defp safe_hour_index_filename(filename) when is_binary(filename) do
    if Path.basename(filename) == filename, do: filename, else: nil
  end

  defp safe_hour_index_filename(_filename), do: nil

  defp retention_hour_index_after_delete(
         volume,
         camera_name,
         hour_key,
         hour_path,
         {:indexed, hour_index},
         deleted_filenames,
         :async
       ) do
    HourIndex.delete_segments_from_index(
      camera_name,
      hour_key,
      hour_path,
      hour_index,
      deleted_filenames,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
      write: false
    )
  end

  defp retention_hour_index_after_delete(
         volume,
         camera_name,
         hour_key,
         hour_path,
         :rebuild,
         deleted_filenames,
         :async
       ) do
    hour_index =
      HourIndex.build(camera_name, hour_key, hour_path,
        fingerprint_dir_stat: false,
        fingerprint_samples: false,
        hour_index_writer_id: HourIndex.writer_id_for_volume(volume)
      )

    HourIndex.delete_segments_from_index(
      camera_name,
      hour_key,
      hour_path,
      hour_index,
      deleted_filenames,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
      write: false
    )
  end

  defp retention_hour_index_after_delete(
         volume,
         camera_name,
         hour_key,
         hour_path,
         {:indexed, hour_index},
         deleted_filenames,
         _mode
       ) do
    HourIndex.delete_segments_from_index(
      camera_name,
      hour_key,
      hour_path,
      hour_index,
      deleted_filenames,
      fingerprint_samples: false,
      hour_index_writer_id: HourIndex.writer_id_for_volume(volume)
    )
  end

  defp retention_hour_index_after_delete(
         volume,
         camera_name,
         hour_key,
         hour_path,
         :rebuild,
         _deleted_filenames,
         _mode
       ) do
    HourIndex.rebuild(camera_name, hour_key, hour_path,
      fingerprint_samples: false,
      hour_index_writer_id: HourIndex.writer_id_for_volume(volume)
    )
  end

  defp cleanup_storage_index_segment(
         hour_key,
         hour_path,
         segment,
         retention_ms,
         now_ms,
         result,
         preview_dir_exists?,
         active_paths
       )
       when is_map(segment) do
    segment_unix_ms =
      case Map.get(segment, :unix_ms) do
        unix_ms when is_integer(unix_ms) ->
          unix_ms

        _other ->
          case Map.get(segment, :unix) do
            unix when is_integer(unix) -> unix * 1_000
            _other -> nil
          end
      end

    cleanup_storage_segment(
      hour_key,
      hour_path,
      Map.get(segment, :filename),
      segment_unix_ms,
      Map.get(segment, :size),
      retention_ms,
      now_ms,
      result,
      preview_dir_exists?,
      active_paths
    )
  end

  defp cleanup_storage_index_segment(
         hour_key,
         hour_path,
         file_name,
         retention_ms,
         now_ms,
         result,
         preview_dir_exists?,
         active_paths
       ) do
    cleanup_storage_segment(
      hour_key,
      hour_path,
      file_name,
      nil,
      nil,
      retention_ms,
      now_ms,
      result,
      preview_dir_exists?,
      active_paths
    )
  end

  defp cleanup_storage_segment(
         _hour_key,
         _hour_path,
         file_name,
         _segment_unix_ms,
         _segment_size,
         _retention_ms,
         _now_ms,
         result,
         _preview_dir_exists?,
         _active_paths
       )
       when not is_binary(file_name) do
    {:cont, result}
  end

  defp cleanup_storage_segment(
         hour_key,
         hour_path,
         file_name,
         segment_unix_ms,
         segment_size,
         retention_ms,
         now_ms,
         result,
         preview_dir_exists?,
         active_paths
       ) do
    case retention_segment_unix_ms(file_name, segment_unix_ms) do
      {:ok, segment_unix_ms} when now_ms - segment_unix_ms > retention_ms ->
        segment_path = Path.join(hour_path, file_name)

        result =
          if active_path?(active_paths, segment_path) do
            result
          else
            deleted_count_before = MapSet.size(result.deleted_segment_paths)
            result = delete_expired_file(segment_path, result, segment_size)

            if result.delete_mode != :async or
                 MapSet.size(result.deleted_segment_paths) > deleted_count_before do
              result = delete_adjacent_previews(hour_path, file_name, preview_dir_exists?, result)
              maybe_mark_changed_hour(result, hour_key, deleted_count_before)
            else
              result
            end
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

  defp delete_adjacent_previews(_hour_path, _file_name, false, result), do: result

  defp delete_adjacent_previews(hour_path, file_name, true, result) do
    basename = Path.basename(file_name, Path.extname(file_name))
    preview_dir = Path.join(hour_path, ".previews")

    Enum.reduce(["mp4", "jpg"], result, fn extension, result ->
      delete_file_for_disk_metrics(
        Path.join(preview_dir, "#{basename}_preview.#{extension}"),
        result
      )
    end)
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
    with {:ok, %{path: hour_path}} <- StorageLayout.hour_dir_for_key(camera_path, hour_key),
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
         volume,
         camera_name,
         hour_key,
         hour_path,
         {:ok, hour_index},
         deleted_filenames
       )
       when is_map(hour_index) do
    update = %{
      camera: camera_name,
      hour_key: hour_key,
      hour_path: hour_path,
      hour_index: retention_catalog_hour_index(hour_index),
      deleted_filenames: deleted_filenames |> List.wrap() |> Enum.filter(&is_binary/1)
    }

    key = {volume.id, camera_name, hour_key, hour_path}
    Map.update!(result, :changed_hour_indexes, &Map.put(&1, key, update))
  end

  defp put_changed_hour_index(
         result,
         _volume,
         _camera_name,
         _hour_key,
         _hour_path,
         {:error, reason},
         _deleted_filenames
       ) do
    result
    |> increment_result(:index_write_errors, 1)
    |> increment_result(:edquot_errors, if(edquot_reason?(reason), do: 1, else: 0))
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

  defp flush_retention_catalog_changes(changes, opts) when is_map(changes) do
    if retention_index_flush_mode(opts) == :async do
      enqueue_retention_catalog_changes(changes)
    else
      flush_retention_catalog_changes_sync(changes)
    end
  end

  defp enqueue_retention_catalog_changes(changes) when is_map(changes) do
    report = new_retention_report(:storage)

    if map_size(changes) == 0 do
      report
    else
      enqueue_retention_catalog_changes(changes, report)
    end
  end

  defp enqueue_retention_catalog_changes(changes, report) when is_map(changes) do
    changes =
      Map.new(changes, fn {key, change} ->
        sorted_upserts =
          change.upserts
          |> Map.values()
          |> Enum.sort_by(&{&1.camera, &1.hour_key, &1.hour_path})

        update_retention_catalog_cache(change, sorted_upserts)
        {key, %{change | upserts: sorted_upserts}}
      end)

    {enqueue_result, report} =
      timed_retention_report(report, :catalog_flush_ms, :catalog_flush_count, fn ->
        IndexMutationQueue.enqueue(changes)
      end)

    case enqueue_result do
      :ok ->
        report

      {:error, reason} ->
        report
        |> increment_report(:catalog_write_errors, 1)
        |> increment_report(:edquot_errors, if(edquot_reason?(reason), do: 1, else: 0))

      _other ->
        increment_report(report, :catalog_write_errors, 1)
    end
  end

  defp flush_retention_catalog_changes_sync(changes) when is_map(changes) do
    Enum.reduce(changes, new_retention_report(:storage), fn {_key, change}, report ->
      sorted_upserts =
        change.upserts
        |> Map.values()
        |> Enum.sort_by(&{&1.camera, &1.hour_key, &1.hour_path})

      {catalog_result, report} =
        timed_retention_report(report, :catalog_flush_ms, :catalog_flush_count, fn ->
          ArchiveIndexWriter.apply_retention_changes(
            change.volume,
            change.deletes_by_camera,
            sorted_upserts
          )
        end)

      case catalog_result do
        :ok ->
          update_retention_catalog_cache(change, sorted_upserts)
          report

        {:error, reason} ->
          report
          |> increment_report(:catalog_write_errors, 1)
          |> increment_report(:edquot_errors, if(edquot_reason?(reason), do: 1, else: 0))

        _other ->
          increment_report(report, :catalog_write_errors, 1)
      end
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
    opts = [hour_index_writer_id: HourIndex.writer_id_for_volume(volume)]

    case HourIndex.load(hour_path, opts) do
      {:ok, index} -> {:ok, index}
      :error -> HourIndex.rebuild(camera_name, hour_key, hour_path, opts)
    end
  end

  defp mark_retention_pending(volume, camera_name, now_ms, retention_ms, opts) do
    if retention_index_flush_mode(opts) == :async do
      :ok
    else
      mark_retention_pending_sync(volume, camera_name, now_ms, retention_ms)
    end
  end

  defp mark_retention_pending_sync(volume, camera_name, now_ms, retention_ms) do
    cutoff_ms = now_ms - retention_ms

    with {:ok, camera_index} <- CameraIndex.load(volume, camera_name),
         hours when is_map(hours) <- Map.get(camera_index, :hours) do
      updated_hours =
        Map.new(hours, fn {hour_key, placements} ->
          placements =
            Enum.map(placements, fn placement ->
              if catalog_hour_needs_retention?(hour_key, [placement], cutoff_ms) do
                Map.put(placement, :retention_pending, true)
              else
                placement
              end
            end)

          {hour_key, placements}
        end)

      updated_index = Map.put(camera_index, :hours, updated_hours)

      with {:ok, saved_index} <-
             CameraIndex.save(volume, camera_name, updated_index,
               clear_reader_cache: false,
               compression_level: 0
             ) do
        _ =
          VolumeIndex.upsert_cameras(volume, %{camera_name => saved_index}, compression_level: 0)
      end
    else
      _other -> :ok
    end
  end

  defp retention_catalog(volume, camera_ttl_ms) do
    table = ensure_retention_catalog_cache_table()
    key = retention_catalog_change_key(volume)

    case VolumeIndex.load(volume) do
      {:ok, %{cameras: cameras}} when is_map(cameras) ->
        clear_retention_catalog_cache(table, key)

        Enum.each(cameras, fn {camera_name, summary} ->
          put_retention_catalog_known_summary(
            table,
            retention_catalog_known_camera_key(key, camera_name),
            summary
          )
        end)

        :ets.insert(table, {retention_catalog_meta_key(key), System.monotonic_time(:millisecond)})

        {:ok, retention_catalog_handle(key, volume, camera_ttl_ms)}

      :error ->
        :error
    end
  end

  defp clear_retention_catalog_cache(table, key) do
    :ets.delete(table, retention_catalog_meta_key(key))
    :ets.match_delete(table, {{:known_camera, key, :_}, :_})

    # Camera hour maps are the expensive part of retention planning: at high
    # stream counts each cursor pass would otherwise reload hundreds of
    # CameraIndex files. Keep them across the cheaper VolumeIndex summary
    # refresh and let the per-camera TTL plus retention cache updates expire or
    # patch stale entries.
    prune_retention_catalog_camera_cache(
      table,
      key,
      System.monotonic_time(:millisecond),
      retention_catalog_camera_cache_ttl_ms()
    )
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

  defp placement_retention_decidable?(%{summary: %{from_unix_ms: from_ms}})
       when is_integer(from_ms),
       do: true

  defp placement_retention_decidable?(%{summary: %{ranges: ranges}}) when is_list(ranges),
    do: true

  defp placement_retention_decidable?(_placement), do: false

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

    if File.dir?(day_path) and String.match?(day_name, ~r/^\d{4}-\d{2}-\d{2}$/) do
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

          if result.delete_mode == :sync, do: remove_empty_dir(day_path)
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

    if File.dir?(hour_path) and String.match?(hour_name, ~r/^\d{2}$/) do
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

          if result.delete_mode == :sync, do: remove_empty_dir(hour_path)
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
      index_flush_mode: retention_index_flush_mode(opts),
      delete_queue_tasks: [],
      deleted_hour_keys: MapSet.new(),
      deleted_segment_paths: MapSet.new(),
      changed_hour_keys: MapSet.new(),
      changed_hour_indexes: %{},
      deleted_dir_count: 0,
      deleted_file_count: 0,
      deleted_bytes: 0,
      deleted_bytes_unknown_dirs: 0,
      planned_delete_skips: 0,
      index_write_errors: 0,
      edquot_errors: 0,
      expired_dirs_left:
        Application.get_env(
          :sesame_dvr,
          :retention_max_expired_dirs_per_camera,
          @default_max_expired_dirs_per_camera
        ),
      unknown_expired_dirs_left:
        Application.get_env(
          :sesame_dvr,
          :retention_max_unknown_expired_dirs_per_camera,
          @default_max_unknown_expired_dirs_per_camera
        ),
      expired_files_left:
        Application.get_env(
          :sesame_dvr,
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
      hour_dir_lookup_ms: 0,
      hour_dir_lookup_count: 0,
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
      budget_exhausted: 0,
      deleted_bytes_unknown_dirs: 0,
      planned_delete_skips: 0,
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
      hour_dir_lookup_ms: 0,
      hour_dir_lookup_count: 0,
      hour_index_load_ms: 0,
      hour_index_load_count: 0,
      hour_index_update_ms: 0,
      hour_index_update_count: 0,
      catalog_flush_ms: 0,
      catalog_flush_count: 0
    }
  end

  defp camera_window(cameras, opts) when is_list(cameras) and is_list(opts) do
    cameras = Enum.filter(cameras, &match?(%Camera{}, &1))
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

  defp put_camera_window(report, camera_window) when is_map(camera_window) do
    Map.merge(report, camera_window)
  end

  defp put_camera_window_progress(report, camera_window, processed)
       when is_map(camera_window) and is_integer(processed) do
    total = Map.get(camera_window, :total_cameras, 0)
    cursor = Map.get(camera_window, :camera_cursor, 0)
    processed = max(processed, 0)
    next_cursor = cursor + processed
    complete? = next_cursor >= total

    Map.merge(report, %{
      total_cameras: total,
      camera_cursor: cursor,
      processed_cameras: processed,
      next_camera_cursor: if(complete?, do: 0, else: next_cursor),
      cursor_complete: if(complete?, do: 1, else: 0)
    })
  end

  defp retention_tick_budget_exhausted?(report, opts) when is_map(report) do
    exceeds_int_limit?(
      Map.get(report, :deleted_bytes, 0),
      retention_budget_limit(
        opts,
        :max_deleted_bytes_per_tick,
        @default_max_deleted_bytes_per_tick
      )
    ) or
      exceeds_int_limit?(
        Map.get(report, :deleted_files, 0),
        retention_budget_limit(
          opts,
          :max_deleted_files_per_tick,
          @default_max_deleted_files_per_tick
        )
      ) or
      exceeds_int_limit?(
        Map.get(report, :deleted_dirs, 0),
        retention_budget_limit(
          opts,
          :max_deleted_dirs_per_tick,
          @default_max_deleted_dirs_per_tick
        )
      )
  end

  defp retention_tick_budget_exhausted?(_report, _opts), do: false

  defp retention_budget_limit(opts, key, default) do
    env_key =
      key
      |> Atom.to_string()
      |> String.replace_prefix("max_", "retention_max_")
      |> String.to_atom()

    opts
    |> Keyword.get(key, configured_int(env_key, default))
    |> normalize_non_negative_int(default)
  end

  defp exceeds_int_limit?(_value, limit) when not is_integer(limit) or limit <= 0, do: false
  defp exceeds_int_limit?(value, limit) when is_integer(value), do: value >= limit
  defp exceeds_int_limit?(value, limit) when is_float(value), do: value >= limit
  defp exceeds_int_limit?(_value, _limit), do: false

  defp mark_retention_tick_budget_exhausted(report) do
    Map.update!(report, :budget_exhausted, &max(&1, 1))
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
    case Application.get_env(
           :sesame_dvr,
           :retention_volume_pressure_headroom_percent,
           @default_volume_pressure_headroom_percent
         ) do
      value when is_integer(value) and value >= 0 -> value / 1
      value when is_float(value) and value >= 0 -> value
      _other -> @default_volume_pressure_headroom_percent
    end
  end

  defp retention_volume_pressure_min_percent do
    case Application.get_env(
           :sesame_dvr,
           :retention_volume_pressure_min_percent,
           @default_volume_pressure_min_percent
         ) do
      value when is_integer(value) and value >= 0 -> value / 1
      value when is_float(value) and value >= 0 -> value
      _other -> @default_volume_pressure_min_percent
    end
  end

  defp retention_volume_status_opts(opts) do
    Keyword.put(opts, :include_catalog_counts, false)
  end

  defp increment_report(report, key, value) when is_integer(value) do
    Map.update!(report, key, &(&1 + value))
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
    |> increment_report(:planned_delete_skips, Map.get(result, :planned_delete_skips, 0))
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
    |> increment_report(:hour_dir_lookup_ms, Map.get(result, :hour_dir_lookup_ms, 0))
    |> increment_report(:hour_dir_lookup_count, Map.get(result, :hour_dir_lookup_count, 0))
    |> increment_report(:hour_index_load_ms, Map.get(result, :hour_index_load_ms, 0))
    |> increment_report(:hour_index_load_count, Map.get(result, :hour_index_load_count, 0))
    |> increment_report(:hour_index_update_ms, Map.get(result, :hour_index_update_ms, 0))
    |> increment_report(:hour_index_update_count, Map.get(result, :hour_index_update_count, 0))
  end

  defp merge_cleanup_result(report, _result), do: report

  defp cleanup_budget_exhausted?(%{expired_dirs_left: dirs, expired_files_left: files}) do
    dirs <= 0 or files <= 0
  end

  defp increment_result(result, key, value) when is_integer(value) do
    Map.update!(result, key, &(&1 + value))
  end

  defp delete_expired_dir(path, result), do: delete_expired_dir(path, result, :unknown)

  defp delete_expired_dir(
         _path,
         %{delete_mode: :async, unknown_expired_dirs_left: dirs_left} = result,
         :unknown
       )
       when dirs_left <= 0 do
    result
  end

  defp delete_expired_dir(path, %{delete_mode: :async} = result, :unknown) do
    enqueue_delete_dir(path, result, :unknown)
  end

  defp delete_expired_dir(_path, %{expired_dirs_left: dirs_left} = result, _bytes_estimate)
       when dirs_left <= 0 do
    result
  end

  defp delete_expired_dir(path, result, bytes_estimate) do
    if result.delete_mode == :async do
      enqueue_delete_dir(path, result, bytes_estimate)
    else
      delete_expired_dir_sync(path, result, bytes_estimate)
    end
  end

  defp delete_expired_dir_sync(path, result, bytes_estimate) do
    {rm_result, result} =
      timed_cleanup_result(result, :dir_rm_ms, :dir_rm_count, fn -> File.rm_rf(path) end)

    case rm_result do
      {:ok, [_deleted | _rest]} ->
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

  defp delete_expired_hour_dir(hour_key, hour_path, result, bytes_estimate \\ :unknown) do
    before_deleted_dir_count = result.deleted_dir_count

    bytes_estimate =
      cond do
        known_bytes_estimate?(bytes_estimate) ->
          bytes_estimate

        result.delete_mode == :async ->
          :unknown

        true ->
          estimated_archive_hour_bytes(hour_path)
      end

    result = delete_expired_dir(hour_path, result, bytes_estimate)

    if result.deleted_dir_count > before_deleted_dir_count do
      Map.update!(result, :deleted_hour_keys, &MapSet.put(&1, hour_key))
    else
      result
    end
  end

  defp hour_bytes_estimate(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
  defp hour_bytes_estimate(%{byte_size: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
  defp hour_bytes_estimate(_metadata), do: :unknown

  defp known_bytes_estimate?(bytes) when is_integer(bytes) and bytes > 0, do: true
  defp known_bytes_estimate?(_bytes), do: false

  defp delete_expired_file(path, result), do: delete_expired_file(path, result, nil)

  defp delete_expired_file(_path, %{expired_files_left: files_left} = result, _bytes_estimate)
       when files_left <= 0 do
    result
  end

  defp delete_expired_file(path, result, bytes_estimate) do
    if result.delete_mode == :async do
      enqueue_delete_file(path, result, bytes_estimate)
    else
      delete_expired_file_sync(path, result, bytes_estimate)
    end
  end

  defp delete_expired_file_sync(path, result, bytes_estimate) do
    {bytes, result} = file_bytes_for_delete(path, result, bytes_estimate)

    {rm_result, result} =
      timed_cleanup_result(result, :file_rm_ms, :file_rm_count, fn -> File.rm(path) end)

    case rm_result do
      :ok ->
        DiskFlowMetrics.record_deleted_bytes(bytes)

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
        File.rm(path)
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

  defp enqueue_delete_dir(path, result, bytes_estimate) do
    case remember_planned_delete_task(:dir, path) do
      :new ->
        bytes = if is_integer(bytes_estimate) and bytes_estimate > 0, do: bytes_estimate, else: 0

        {enqueue_result, result} =
          timed_cleanup_result(result, :dir_rm_ms, :dir_rm_count, fn ->
            {:queue, %{type: :dir, path: path, bytes: bytes_estimate, metric: :dir}}
          end)

        case enqueue_result do
          {:queue, task} ->
            result =
              %{
                result
                | deleted?: true,
                  deleted_dir_count: result.deleted_dir_count + 1,
                  deleted_bytes: result.deleted_bytes + bytes
              }
              |> decrement_async_dir_budget(bytes_estimate)

            if bytes_estimate == :unknown do
              increment_result(result, :deleted_bytes_unknown_dirs, 1)
            else
              result
            end
            |> buffer_delete_queue_task(task)

          {:error, _reason} ->
            result
        end

      :recent ->
        increment_result(result, :planned_delete_skips, 1)
    end
  end

  defp decrement_async_dir_budget(%{unknown_expired_dirs_left: dirs_left} = result, :unknown) do
    %{result | unknown_expired_dirs_left: max(dirs_left - 1, 0)}
  end

  defp decrement_async_dir_budget(%{expired_dirs_left: dirs_left} = result, _bytes_estimate) do
    %{result | expired_dirs_left: max(dirs_left - 1, 0)}
  end

  defp enqueue_delete_file(path, result, bytes_estimate) do
    case remember_planned_delete_task(:file, path) do
      :new ->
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
             }}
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

      :recent ->
        increment_result(result, :planned_delete_skips, 1)
    end
  end

  defp enqueue_adjacent_delete_file(path, result) do
    case remember_planned_delete_task(:file, path) do
      :new ->
        {enqueue_result, result} =
          timed_cleanup_result(result, :adjacent_preview_rm_ms, :adjacent_preview_rm_count, fn ->
            {:queue, %{type: :file, path: path, bytes: :unknown, metric: :adjacent_preview}}
          end)

        case enqueue_result do
          {:queue, task} -> buffer_delete_queue_task(result, task)
          {:error, _reason} -> increment_result(result, :adjacent_preview_rm_errors, 1)
        end

      :recent ->
        increment_result(result, :planned_delete_skips, 1)
    end
  end

  defp buffer_delete_queue_task(result, task) when is_map(task) do
    Map.update!(result, :delete_queue_tasks, &[task | &1])
  end

  defp flush_delete_queue_tasks(%{delete_queue_tasks: []} = result), do: result

  defp flush_delete_queue_tasks(%{delete_queue_tasks: tasks} = result) when is_list(tasks) do
    tasks = Enum.reverse(tasks)

    case DeleteQueue.enqueue_many(tasks) do
      :ok ->
        %{result | delete_queue_tasks: []}

      {:error, _reason} ->
        forget_planned_delete_tasks(tasks)

        tasks
        |> Enum.reduce(
          %{result | delete_queue_tasks: []},
          &mark_delete_queue_enqueue_error(&2, &1)
        )
    end
  end

  defp flush_delete_queue_tasks(result), do: result

  defp remember_planned_delete_task(type, path) when type in [:file, :dir] and is_binary(path) do
    ttl_ms = retention_planned_delete_cache_ttl_ms()

    if ttl_ms <= 0 do
      :new
    else
      table = ensure_retention_planned_delete_cache_table()
      now_ms = System.monotonic_time(:millisecond)
      maybe_prune_retention_planned_delete_cache(table, now_ms)

      key = retention_planned_delete_key(type, path)

      cond do
        planned_delete_key_active?(table, key, now_ms) ->
          :recent

        type == :file and planned_parent_dir_delete_active?(table, path, now_ms) ->
          :recent

        true ->
          :ets.insert(table, {key, now_ms + ttl_ms})
          :new
      end
    end
  end

  defp forget_planned_delete_tasks(tasks) when is_list(tasks) do
    case :ets.whereis(@retention_planned_delete_cache_table) do
      :undefined ->
        :ok

      table ->
        Enum.each(tasks, fn
          %{type: type, path: path} when type in [:file, :dir] and is_binary(path) ->
            :ets.delete(table, retention_planned_delete_key(type, path))

          _other ->
            :ok
        end)
    end
  end

  defp planned_delete_key_active?(table, key, now_ms) do
    case :ets.lookup(table, key) do
      [{^key, expires_ms}] when is_integer(expires_ms) and expires_ms > now_ms -> true
      _missing_or_expired -> false
    end
  end

  defp planned_parent_dir_delete_active?(table, path, now_ms) when is_binary(path) do
    path
    |> planned_delete_covering_dirs()
    |> Enum.any?(
      &planned_delete_key_active?(table, retention_planned_delete_key(:dir, &1), now_ms)
    )
  end

  defp planned_delete_covering_dirs(path) when is_binary(path) do
    path = Path.expand(path)
    parent = Path.dirname(path)

    [parent | planned_delete_preview_parent_dirs(parent)]
    |> Enum.reject(&(&1 in ["", ".", path]))
    |> Enum.uniq()
  end

  defp planned_delete_preview_parent_dirs(parent) do
    if Path.basename(parent) == ".previews" do
      [Path.dirname(parent)]
    else
      []
    end
  end

  defp retention_planned_delete_key(type, path), do: {type, Path.expand(path)}

  defp ensure_retention_planned_delete_cache_table do
    case :ets.whereis(@retention_planned_delete_cache_table) do
      :undefined ->
        try do
          :ets.new(@retention_planned_delete_cache_table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> @retention_planned_delete_cache_table
        else
          _table -> @retention_planned_delete_cache_table
        end

      _table ->
        @retention_planned_delete_cache_table
    end
  end

  defp maybe_prune_retention_planned_delete_cache(table, now_ms) do
    interval_ms = retention_planned_delete_cache_prune_interval_ms()
    meta_key = {:meta, :last_prune}

    case :ets.lookup(table, meta_key) do
      [{^meta_key, last_prune_ms}]
      when is_integer(last_prune_ms) and now_ms - last_prune_ms < interval_ms ->
        :ok

      _missing_or_due ->
        :ets.insert(table, {meta_key, now_ms})

        :ets.select_delete(table, [
          {
            {:"$1", :"$2"},
            [{:andalso, {:is_integer, :"$2"}, {:<, :"$2", now_ms}}],
            [true]
          }
        ])

        :ok
    end
  end

  defp retention_planned_delete_cache_ttl_ms do
    case Application.get_env(
           :sesame_dvr,
           :retention_planned_delete_cache_ttl_ms,
           @default_retention_planned_delete_cache_ttl_ms
         ) do
      value when is_integer(value) and value >= 0 -> value
      _other -> @default_retention_planned_delete_cache_ttl_ms
    end
  end

  defp retention_planned_delete_cache_prune_interval_ms do
    case Application.get_env(
           :sesame_dvr,
           :retention_planned_delete_cache_prune_interval_ms,
           @default_retention_planned_delete_cache_prune_interval_ms
         ) do
      value when is_integer(value) and value >= 0 -> value
      _other -> @default_retention_planned_delete_cache_prune_interval_ms
    end
  end

  defp mark_delete_queue_enqueue_error(result, %{metric: :adjacent_preview}) do
    increment_result(result, :adjacent_preview_rm_errors, 1)
  end

  defp mark_delete_queue_enqueue_error(result, %{type: :file}) do
    increment_result(result, :file_rm_errors, 1)
  end

  defp mark_delete_queue_enqueue_error(result, _task), do: result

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
    case File.stat(path) do
      {:ok, %{type: :regular, size: size}} when is_integer(size) and size > 0 -> size
      {:ok, %{size: size}} when is_integer(size) and size > 0 -> size
      _other -> 0
    end
  end

  defp estimated_archive_hour_bytes(hour_path) do
    case HourIndex.load(hour_path) do
      {:ok, %{segments: segments}} when is_list(segments) ->
        Enum.reduce(segments, 0, fn segment, acc ->
          case Map.get(segment, :size) do
            size when is_integer(size) and size > 0 -> acc + size
            _other -> acc
          end
        end)

      _other ->
        :unknown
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

  defp notify_archive_retention_deleted(camera_name, retention_days, result) do
    deleted_hour_keys = result.deleted_hour_keys |> MapSet.to_list() |> Enum.sort()
    deleted_segment_paths = result.deleted_segment_paths |> MapSet.to_list() |> Enum.sort()

    EventLogStore.append(
      :info,
      "Retention cleanup deleted expired archive data: #{camera_name}",
      %{
        source: "retention",
        event: "retention_deleted",
        camera: camera_name,
        retentionDays: retention_days,
        deletedHourCount: length(deleted_hour_keys),
        deletedSegmentCount: length(deleted_segment_paths)
      }
    )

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
    case File.ls(path) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp remove_empty_dir(path) do
    case File.rmdir(path) do
      :ok -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp prune_empty_child_dirs(base_dir) do
    if File.dir?(base_dir) do
      base_dir
      |> safe_ls()
      |> Enum.each(fn entry -> prune_empty_dir(Path.join(base_dir, entry)) end)
    end
  end

  defp prune_empty_dir(path) do
    if File.dir?(path) do
      path
      |> safe_ls()
      |> Enum.each(fn entry -> prune_empty_dir(Path.join(path, entry)) end)

      remove_empty_dir(path)
    end
  end

  defp prune_empty_parent_dirs(path, stop_dir) do
    prune_empty_parent_dir(Path.dirname(path), Path.expand(stop_dir))
  end

  defp prune_empty_parent_dir(path, stop_dir) do
    expanded_path = Path.expand(path)

    cond do
      expanded_path == stop_dir ->
        :ok

      not String.starts_with?(expanded_path, stop_dir <> "/") ->
        :ok

      true ->
        remove_empty_dir(expanded_path)
        prune_empty_parent_dir(Path.dirname(expanded_path), stop_dir)
    end
  end

  defp configured_int(env_key, default) when is_atom(env_key) do
    case env_int(env_name(env_key)) do
      value when is_integer(value) -> value
      nil -> Application.get_env(:sesame_dvr, env_key, default)
    end
  end

  defp env_name(env_key) do
    "SESAME_DVR_" <> (env_key |> Atom.to_string() |> String.upcase())
  end

  defp env_int(name) do
    case System.get_env(name) do
      nil ->
        nil

      "" ->
        nil

      value ->
        case Integer.parse(String.trim(value)) do
          {int, ""} -> int
          _other -> nil
        end
    end
  catch
    :exit, _reason -> nil
  end

  defp normalize_non_negative_int(value, _default) when is_integer(value) and value >= 0,
    do: value

  defp normalize_non_negative_int(_value, default), do: default
end
