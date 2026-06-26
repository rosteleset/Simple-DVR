defmodule SesameDvr.Storage.CatalogAudit do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.EventLogStore
  alias SesameDvr.Storage.LegacyGlobalCatalogMigration
  alias SesameDvr.Storage.ActualIndexState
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
    |> Keyword.put_new(:catalog_rebuild_mode, "files")
    |> Keyword.put_new(:force_camera_index_rebuild, true)
    |> maybe_put_hour_index_rebuild_mode_opts()
    |> Keyword.put_new(:prefer_existing_hour_indexes, false)
  end

  defp native_actual_index_repair(%Volume{} = volume, opts) do
    case ActualIndexState.repair_volume(volume, opts) do
      {:ok, report} ->
        {:ok, report}

      :unavailable ->
        {:error, :native_actual_index_repair_unavailable}

      {:error, _reason} = error ->
        error
    end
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
        mode when mode in ["indexes", "files", "hour-indexes"] ->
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
