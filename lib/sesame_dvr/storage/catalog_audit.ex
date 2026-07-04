defmodule SesameDvr.Storage.CatalogAudit do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.EventLogStore
  alias SesameDvr.Storage.LegacyGlobalCatalogMigration
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Storage.VolumeStatus

  def start_async(%Config{} = config, opts \\ []) do
    case Process.whereis(SesameDvr.ArchiveTaskSupervisor) do
      nil ->
        {:error, :task_supervisor_unavailable}

      _pid ->
        Task.Supervisor.start_child(SesameDvr.ArchiveTaskSupervisor, fn ->
          report = audit(config, opts)
          log_report(report)
          report
        end)
    end
  end

  def audit(%Config{} = config, opts \\ []) do
    started_at = DateTime.utc_now()
    opts = Keyword.put_new(opts, :segment_duration, config.segment_duration)
    opts = Keyword.put_new(opts, :catalog_config_camera_names, config_camera_names(config))
    storage = Config.storage(config)

    status_snapshot =
      Keyword.get_lazy(opts, :status_snapshot, fn -> VolumeStatus.snapshot(config, opts) end)

    status_by_id = Map.new(status_snapshot.volumes, &{&1.id, &1})

    volumes =
      Enum.map(storage.volumes, fn volume ->
        audit_volume_report(volume, Map.get(status_by_id, volume.id), opts)
      end)

    %{
      status: report_status(volumes),
      startedAt: DateTime.to_iso8601(started_at),
      completedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      mode: storage.mode,
      summary: summary(volumes),
      volumes: volumes
    }
    |> maybe_put_catalog_rebuild_mode(opts)
  end

  def audit_volume(%Config{} = config, volume_id, opts \\ [])
      when is_binary(volume_id) do
    started_at = DateTime.utc_now()
    opts = Keyword.put_new(opts, :segment_duration, config.segment_duration)
    opts = Keyword.put_new(opts, :catalog_config_camera_names, config_camera_names(config))
    storage = Config.storage(config)

    case Enum.find(storage.volumes, &(&1.id == volume_id)) do
      %Volume{} = volume ->
        emit_progress(opts, %{
          phase: "started",
          volumeId: volume.id,
          percent: 0,
          hours: 0,
          segments: 0
        })

        status_snapshot =
          Keyword.get_lazy(opts, :status_snapshot, fn -> VolumeStatus.snapshot(config, opts) end)

        status_by_id = Map.new(status_snapshot.volumes, &{&1.id, &1})
        volume_report = audit_volume_report(volume, Map.get(status_by_id, volume.id), opts)
        status = volume_report_status(volume_report)

        emit_progress(opts, %{
          phase: status,
          volumeId: volume.id,
          percent: if(status == "ok", do: 100, else: 0),
          cameras: Map.get(volume_report, :cameras, 0),
          hours: Map.get(volume_report, :hours, 0),
          segments: Map.get(volume_report, :segments, 0),
          retentionPending: Map.get(volume_report, :retentionPending, 0)
        })

        report = %{
          status: status,
          action: if(Keyword.get(opts, :write, true), do: "rebuild_catalog", else: "audit"),
          dryRun: not Keyword.get(opts, :write, true),
          startedAt: DateTime.to_iso8601(started_at),
          completedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
          mode: storage.mode,
          volume: volume_report
        }

        {:ok, maybe_put_catalog_rebuild_mode(report, opts)}

      nil ->
        {:error, :not_found}
    end
  end

  defp audit_volume_report(%Volume{} = volume, %{online: true} = status, opts) do
    result =
      cond do
        Keyword.get(opts, :write, true) and
          Keyword.get(opts, :prefer_legacy_migration, false) and
            LegacyGlobalCatalogMigration.legacy_present?(volume) ->
          emit_progress(opts, %{phase: "legacy_migration_started", volumeId: volume.id})
          LegacyGlobalCatalogMigration.migrate_volume(volume, opts)

        Keyword.get(opts, :write, true) ->
          emit_progress(opts, %{phase: "native_repair_started", volumeId: volume.id})
          native_actual_index_repair(volume, audit_rebuild_opts(opts))

        true ->
          emit_progress(opts, %{phase: "audit_started", volumeId: volume.id})
          {:ok, VolumeIndex.build(volume, Keyword.put(opts, :write, false))}
      end

    case result do
      {:ok, index_or_report} ->
        {cameras, hours, segments, retention_pending} = catalog_counts(index_or_report)

        %{
          id: volume.id,
          root: volume.root,
          status: "audited",
          online: true,
          writable: status.writable,
          catalogPath: VolumeIndex.path(volume),
          legacyCatalogPath: LegacyGlobalCatalogMigration.legacy_path(volume),
          cameras: cameras,
          hours: hours,
          segments: segments,
          retentionPending: retention_pending
        }

      {:error, reason} ->
        %{
          id: volume.id,
          root: volume.root,
          status: "error",
          online: true,
          writable: status.writable,
          catalogPath: VolumeIndex.path(volume),
          legacyCatalogPath: LegacyGlobalCatalogMigration.legacy_path(volume),
          reason: inspect(reason),
          cameras: 0,
          hours: 0,
          segments: 0,
          retentionPending: 0
        }
    end
  end

  defp audit_volume_report(%Volume{} = volume, status, _opts) do
    %{
      id: volume.id,
      root: volume.root,
      status: "skipped",
      online: false,
      writable: false,
      catalogPath: VolumeIndex.path(volume),
      legacyCatalogPath: LegacyGlobalCatalogMigration.legacy_path(volume),
      reason: skip_reason(status),
      cameras: 0,
      hours: 0,
      segments: 0,
      retentionPending: 0
    }
  end

  defp audit_rebuild_opts(opts) do
    opts
    |> normalize_catalog_rebuild_mode()
    |> Keyword.put_new(:catalog_rebuild_mode, "hour-indexes")
    |> Keyword.put_new(:force_camera_index_rebuild, true)
    |> maybe_put_hour_index_rebuild_mode_opts()
    |> Keyword.put_new(:prefer_existing_hour_indexes, false)
  end

  defp normalize_catalog_rebuild_mode(opts) do
    case Keyword.get(opts, :catalog_rebuild_mode) do
      "indexes" ->
        Keyword.put(opts, :catalog_rebuild_mode, "hour-indexes")

      mode when mode in ["cidx", "from-cidx"] ->
        Keyword.put(opts, :catalog_rebuild_mode, "cidx-summary")

      _other ->
        opts
    end
  end

  defp native_actual_index_repair(%Volume{} = volume, opts) do
    case Keyword.get(opts, :catalog_rebuild_mode) do
      "preview-daily-index" ->
        preview_daily_index_repair(volume, opts)

      "hour-indexes" ->
        with {:ok, report} <- actual_index_repair(volume, opts),
             {:ok, preview_report} <-
               preview_daily_index_repair(volume, opts, repair_report_camera_names(report)) do
          {:ok, merge_preview_daily_index_report(report, preview_report)}
        end

      "cidx-summary" ->
        with {:ok, report} <- actual_index_repair(volume, opts),
             {:ok, volume_index} <- replace_volume_index_from_cidx_report(volume, report, opts) do
          {:ok, sync_cidx_summary_report_counts(report, volume_index)}
        end

      _other ->
        actual_index_repair(volume, opts)
    end
  end

  defp actual_index_repair(%Volume{} = volume, opts) do
    case ActualIndexState.repair_volume(volume, opts) do
      {:ok, report} ->
        {:ok, report}

      :unavailable ->
        {:error, :native_actual_index_repair_unavailable}

      {:error, _reason} = error ->
        error
    end
  end

  defp preview_daily_index_repair(%Volume{} = volume, opts, fallback_cameras \\ nil) do
    cameras =
      case catalog_camera_names(opts) do
        [] -> fallback_cameras || []
        names -> names
      end
      |> Enum.filter(&is_binary/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()
      |> Enum.sort()

    report =
      Enum.reduce(cameras, empty_preview_daily_index_report(volume, length(cameras)), fn camera,
                                                                                         report ->
        merge_preview_daily_index_camera_result(
          report,
          camera,
          PreviewActualIndex.rebuild_camera_from_daily_index(volume, camera, opts)
        )
      end)

    {:ok, maybe_mark_preview_daily_index_warning(report)}
  end

  defp merge_preview_daily_index_report(report, preview_report) do
    errors = Map.get(report, :errors, []) ++ Map.get(preview_report, :errors, [])

    report
    |> Map.put(:pidx_files, Map.get(preview_report, :pidx_files, 0))
    |> Map.put(:pidx_previews, Map.get(preview_report, :pidx_previews, 0))
    |> Map.put(:pidx_days, Map.get(preview_report, :hours, 0))
    |> Map.put(:errors, Enum.take(errors, 64))
    |> then(fn report ->
      if errors == [] do
        report
      else
        Map.put(report, :status, "warning")
      end
    end)
  end

  defp merge_preview_daily_index_camera_result(report, camera, {:ok, result})
       when is_map(result) do
    status = native_get(result, "status", "error")
    errors = native_get(result, "errors", [])
    days = native_get(result, "days", 0)
    previews = native_get(result, "previews", 0)

    report
    |> Map.update!(:cameras, &(&1 + 1))
    |> Map.update!(:cameras_done, &(&1 + 1))
    |> Map.update!(:hours, &(&1 + days))
    |> Map.update!(:segments, &(&1 + previews))
    |> Map.update!(:pidx_files, &(&1 + 1))
    |> Map.update!(:pidx_previews, &(&1 + previews))
    |> Map.update!(:camera_names, &MapSet.put(&1, camera))
    |> Map.update!(:errors, fn current ->
      result_errors =
        cond do
          status in ["ok", :ok] -> []
          status in ["warning", :warning] -> Enum.map(errors, &"#{camera}:#{&1}")
          true -> ["#{camera}:pidx_daily_index_rebuild_failed:#{inspect(result)}"]
        end

      Enum.take(current ++ result_errors, 64)
    end)
  end

  defp merge_preview_daily_index_camera_result(report, camera, {:error, reason}) do
    report
    |> Map.update!(:cameras_done, &(&1 + 1))
    |> Map.update!(:errors, &Enum.take(&1 ++ ["#{camera}:#{inspect(reason)}"], 64))
  end

  defp merge_preview_daily_index_camera_result(report, camera, other) do
    report
    |> Map.update!(:cameras_done, &(&1 + 1))
    |> Map.update!(
      :errors,
      &Enum.take(&1 ++ ["#{camera}:unexpected_result:#{inspect(other)}"], 64)
    )
  end

  defp maybe_mark_preview_daily_index_warning(%{errors: errors} = report) when errors != [] do
    %{report | status: "warning"}
  end

  defp maybe_mark_preview_daily_index_warning(report), do: report

  defp empty_preview_daily_index_report(%Volume{} = volume, total) do
    %{
      status: "ok",
      source: "pidx_daily_index_repair",
      catalog_rebuild_mode: "preview-daily-index",
      volume_id: volume.id,
      root: volume.root,
      cameras: 0,
      cameras_total: total,
      cameras_done: 0,
      skipped_cameras: 0,
      hours: 0,
      segments: 0,
      bytes: 0,
      retention_pending: 0,
      hidx_files: 0,
      cidx_files: 0,
      file_segments: 0,
      pidx_files: 0,
      pidx_previews: 0,
      errors: [],
      camera_names: MapSet.new()
    }
  end

  defp maybe_put_hour_index_rebuild_mode_opts(opts) do
    if Keyword.get(opts, :catalog_rebuild_mode) == "hour-indexes" do
      opts
      |> Keyword.put_new(:prefer_existing_hour_indexes, true)
      |> Keyword.put_new(:strict_existing_hour_indexes, true)
      |> Keyword.put_new(:repair_existing_hour_index_summaries, true)
      |> Keyword.put_new(:rebuild_hour_indexes, false)
      |> Keyword.put_new(:include_mp4_info, false)
    else
      opts
    end
  end

  defp maybe_put_catalog_rebuild_mode(report, opts) do
    if Keyword.get(opts, :write, true) do
      case Keyword.get(opts, :catalog_rebuild_mode) do
        "indexes" ->
          Map.put(report, :catalogRebuildMode, "hour-indexes")

        mode when mode in ["files", "hour-indexes", "preview-daily-index", "cidx-summary"] ->
          Map.put(report, :catalogRebuildMode, mode)

        _other ->
          report
      end
    else
      report
    end
  end

  defp volume_report_status(%{status: "audited"}), do: "ok"
  defp volume_report_status(%{status: status}) when is_binary(status), do: status
  defp volume_report_status(_report), do: "error"

  defp skip_reason(nil), do: "status_unavailable"
  defp skip_reason(%{lastError: error}) when is_binary(error), do: error
  defp skip_reason(%{state: state}) when is_binary(state), do: state
  defp skip_reason(_status), do: "offline"

  defp report_status(volumes) do
    cond do
      Enum.any?(volumes, &(&1.status == "error")) -> "error"
      Enum.any?(volumes, &(&1.status == "audited")) -> "ok"
      true -> "skipped"
    end
  end

  defp summary(volumes) do
    %{
      total: length(volumes),
      audited: Enum.count(volumes, &(&1.status == "audited")),
      skipped: Enum.count(volumes, &(&1.status == "skipped")),
      errors: Enum.count(volumes, &(&1.status == "error")),
      cameras: Enum.map(volumes, & &1.cameras) |> Enum.sum(),
      hours: Enum.map(volumes, & &1.hours) |> Enum.sum(),
      segments: Enum.map(volumes, & &1.segments) |> Enum.sum(),
      retentionPending: Enum.map(volumes, & &1.retentionPending) |> Enum.sum()
    }
  end

  defp catalog_counts(%{cameras: cameras}) when is_map(cameras) do
    camera_count = map_size(cameras)

    cameras
    |> Map.values()
    |> Enum.reduce({0, 0, 0}, fn summary_or_hours, {hours, segments, retention_pending} ->
      case summary_or_hours do
        %{hour_count: hour_count, segment_count: segment_count} = summary
        when is_integer(hour_count) and is_integer(segment_count) ->
          {hours + hour_count, segments + segment_count,
           retention_pending + Map.get(summary, :retention_pending_count, 0)}

        hours_map when is_map(hours_map) ->
          hours_map
          |> Map.values()
          |> List.flatten()
          |> Enum.reduce({hours, segments, retention_pending}, fn placement,
                                                                  {hours, segments,
                                                                   retention_pending} ->
            count = get_in(placement, [:summary, :count]) || Map.get(placement, :segment_count, 0)
            pending = if Map.get(placement, :retention_pending), do: 1, else: 0
            {hours + 1, segments + count, retention_pending + pending}
          end)

        _other ->
          {hours, segments, retention_pending}
      end
    end)
    |> then(fn {hours, segments, retention_pending} ->
      {camera_count, hours, segments, retention_pending}
    end)
  end

  defp catalog_counts(%{
         cameras: cameras,
         hours: hours,
         segments: segments,
         retention_pending: retention_pending
       }) do
    {cameras, hours, segments, retention_pending}
  end

  defp catalog_counts(_catalog), do: {0, 0, 0, 0}

  defp repair_report_camera_names(report) when is_map(report) do
    case Map.get(report, :camera_names) || Map.get(report, "cameraNames") do
      %MapSet{} = names -> MapSet.to_list(names)
      names when is_list(names) -> Enum.filter(names, &is_binary/1)
      name when is_binary(name) -> [name]
      _other -> []
    end
  end

  defp repair_report_camera_names(_report), do: []

  defp replace_volume_index_from_cidx_report(%Volume{} = volume, report, opts) do
    camera_names =
      report
      |> repair_report_camera_names()
      |> filter_catalog_config_camera_names(opts)

    VolumeIndex.replace_from_camera_indexes(volume, camera_names, opts)
  end

  defp filter_catalog_config_camera_names(camera_names, opts) do
    allowed =
      opts
      |> Keyword.get(:catalog_config_camera_names, [])
      |> MapSet.new()

    camera_names
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> Enum.filter(fn camera_name ->
      MapSet.size(allowed) == 0 or MapSet.member?(allowed, camera_name)
    end)
    |> Enum.sort()
  end

  defp sync_cidx_summary_report_counts(report, %{cameras: cameras}) when is_map(cameras) do
    Map.put(report, :cameras, map_size(cameras))
  end

  defp sync_cidx_summary_report_counts(report, _volume_index), do: report

  defp catalog_camera_names(opts) do
    opts
    |> Keyword.take([:camera, :camera_name, :cameras, :camera_names])
    |> Keyword.values()
    |> List.flatten()
    |> Enum.filter(&is_binary/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  defp config_camera_names(%Config{} = config) do
    config.cameras
    |> Enum.map(& &1.name)
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp native_get(map, key, default) when is_map(map) do
    Map.get(map, key) || Map.get(map, to_string(key)) || default
  end

  defp native_get(_map, _key, default), do: default

  defp emit_progress(opts, update) do
    case Keyword.get(opts, :progress) do
      progress when is_function(progress, 1) ->
        progress.(update)

      _other ->
        :ok
    end
  rescue
    _error -> :ok
  catch
    _kind, _reason -> :ok
  end

  defp log_report(%{status: "ok"} = report) do
    Logger.info(
      "Storage catalog audit completed: volumes=#{report.summary.audited} hours=#{report.summary.hours}"
    )

    EventLogStore.append(:info, "Storage catalog audit completed", %{
      source: "storage",
      event: "storage_catalog_audit_completed",
      status: report.status,
      audited: report.summary.audited,
      skipped: report.summary.skipped,
      errors: report.summary.errors,
      cameras: report.summary.cameras,
      hours: report.summary.hours,
      segments: report.summary.segments
    })
  end

  defp log_report(report) do
    Logger.warning(
      "Storage catalog audit finished with status=#{report.status} errors=#{report.summary.errors}"
    )

    EventLogStore.append(:warning, "Storage catalog audit finished with warnings", %{
      source: "storage",
      event: "storage_catalog_audit_warning",
      status: report.status,
      audited: report.summary.audited,
      skipped: report.summary.skipped,
      errors: report.summary.errors,
      cameras: report.summary.cameras,
      hours: report.summary.hours,
      segments: report.summary.segments
    })
  end
end
