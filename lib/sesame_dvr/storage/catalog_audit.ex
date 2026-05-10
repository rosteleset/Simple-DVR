defmodule SesameDvr.Storage.CatalogAudit do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.EventLogStore
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.VolumeStatus

  def start_async(%Config{} = config, opts \\ []) do
    if storage_configured?(config) do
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
    else
      :ok
    end
  end

  def audit(%Config{} = config, opts \\ []) do
    started_at = DateTime.utc_now()
    opts = Keyword.put_new(opts, :segment_duration, config.segment_duration)

    if storage_configured?(config) or Keyword.get(opts, :include_implicit_legacy?, false) do
      storage = Config.storage(config)

      status_snapshot =
        Keyword.get_lazy(opts, :status_snapshot, fn -> VolumeStatus.snapshot(config, opts) end)

      status_by_id = Map.new(status_snapshot.volumes, &{&1.id, &1})

      volumes =
        Enum.map(storage.volumes, fn volume ->
          audit_volume_report(volume, Map.get(status_by_id, volume.id), opts)
        end)

      report = %{
        status: report_status(volumes),
        startedAt: DateTime.to_iso8601(started_at),
        completedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
        mode: storage.mode,
        summary: summary(volumes),
        volumes: volumes
      }

      report
    else
      %{
        status: "skipped",
        reason: "implicit_legacy_storage",
        startedAt: DateTime.to_iso8601(started_at),
        completedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
        mode: "single_volume",
        summary: %{total: 0, audited: 0, skipped: 0, errors: 0, hours: 0, segments: 0},
        volumes: []
      }
    end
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

        {:ok,
         %{
           status: status,
           action: if(Keyword.get(opts, :write, true), do: "rebuild_catalog", else: "audit"),
           dryRun: not Keyword.get(opts, :write, true),
           startedAt: DateTime.to_iso8601(started_at),
           completedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
           mode: storage.mode,
           volume: volume_report
         }}

      nil ->
        {:error, :not_found}
    end
  end

  defp audit_volume_report(%Volume{} = volume, %{online: true} = status, opts) do
    result =
      if Keyword.get(opts, :write, true) do
        emit_progress(opts, %{phase: "rebuild_started", volumeId: volume.id})
        GlobalCatalog.rebuild(volume, opts)
      else
        emit_progress(opts, %{phase: "audit_started", volumeId: volume.id})
        {:ok, GlobalCatalog.build(volume, opts)}
      end

    case result do
      {:ok, catalog} ->
        {cameras, hours, segments, retention_pending} = catalog_counts(catalog)

        %{
          id: volume.id,
          root: volume.root,
          status: "audited",
          online: true,
          writable: status.writable,
          catalogPath: GlobalCatalog.path(volume),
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
          catalogPath: GlobalCatalog.path(volume),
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
      catalogPath: GlobalCatalog.path(volume),
      reason: skip_reason(status),
      cameras: 0,
      hours: 0,
      segments: 0,
      retentionPending: 0
    }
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
    |> Enum.flat_map(&Map.values/1)
    |> List.flatten()
    |> Enum.reduce({0, 0, 0}, fn placement, {hours, segments, retention_pending} ->
      count = get_in(placement, [:summary, :count]) || 0
      pending = if Map.get(placement, :retention_pending), do: 1, else: 0
      {hours + 1, segments + count, retention_pending + pending}
    end)
    |> then(fn {hours, segments, retention_pending} ->
      {camera_count, hours, segments, retention_pending}
    end)
  end

  defp catalog_counts(_catalog), do: {0, 0, 0, 0}

  defp storage_configured?(%Config{storage: nil}), do: false
  defp storage_configured?(%Config{}), do: true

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
