defmodule SesameDvr.Storage.CatalogJobStore do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config
  alias SesameDvr.EventLogStore
  alias SesameDvr.Storage.CatalogAudit

  @max_jobs 100
  @progress_log_interval_ms 5_000

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def start_volume_job(%Config{} = config, volume_id, opts \\ []) when is_binary(volume_id) do
    case Config.storage_volume(config, volume_id) do
      nil -> {:error, :not_found}
      _volume -> GenServer.call(__MODULE__, {:start_volume_job, config, volume_id, opts})
    end
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  def get(job_id) when is_binary(job_id) do
    GenServer.call(__MODULE__, {:get, job_id})
  catch
    :exit, _reason -> {:error, :not_found}
  end

  def update_progress(job_id, progress) when is_binary(job_id) and is_map(progress) do
    GenServer.cast(__MODULE__, {:update_progress, job_id, progress})
  catch
    :exit, _reason -> :ok
  end

  def complete(job_id, result) when is_binary(job_id) do
    GenServer.cast(__MODULE__, {:complete, job_id, result})
  catch
    :exit, _reason -> :ok
  end

  @impl true
  def init(_opts) do
    {:ok, %{jobs: %{}, order: []}}
  end

  @impl true
  def handle_call({:start_volume_job, config, volume_id, opts}, _from, state) do
    case Process.whereis(SesameDvr.ArchiveTaskSupervisor) do
      nil ->
        {:reply, {:error, :task_supervisor_unavailable}, state}

      _pid ->
        job_id = new_job_id()
        now = now_iso()
        action = action_name(opts)
        dry_run = action == "audit"

        job = %{
          id: job_id,
          type: "storage_catalog",
          status: "running",
          action: action,
          dryRun: dry_run,
          volumeId: volume_id,
          startedAt: now,
          updatedAt: now,
          progress: initial_progress(action, volume_id),
          lastProgressLogMs: System.monotonic_time(:millisecond) - @progress_log_interval_ms
        }

        case Task.Supervisor.start_child(SesameDvr.ArchiveTaskSupervisor, fn ->
               run_volume_job(job_id, config, volume_id, opts)
             end) do
          {:ok, _pid} ->
            log_started(job)
            state = put_job(state, job)
            {:reply, {:ok, public_job(job)}, state}

          {:error, reason} ->
            {:reply, {:error, reason}, state}
        end
    end
  end

  @impl true
  def handle_call({:get, job_id}, _from, state) do
    case Map.fetch(state.jobs, job_id) do
      {:ok, job} -> {:reply, {:ok, public_job(job)}, state}
      :error -> {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_cast({:update_progress, job_id, progress}, state) do
    case Map.fetch(state.jobs, job_id) do
      {:ok, %{status: "running"} = job} ->
        now = now_iso()

        job =
          job
          |> Map.put(:updatedAt, now)
          |> Map.update(:progress, normalize_progress(progress), fn existing ->
            Map.merge(existing || %{}, normalize_progress(progress))
          end)

        job = maybe_log_progress(job)
        {:noreply, put_job(state, job)}

      _other ->
        {:noreply, state}
    end
  end

  @impl true
  def handle_cast({:complete, job_id, result}, state) do
    case Map.fetch(state.jobs, job_id) do
      {:ok, job} ->
        now = now_iso()
        job = complete_job(job, result, now)
        log_completed(job)
        {:noreply, put_job(state, job)}

      :error ->
        {:noreply, state}
    end
  end

  defp run_volume_job(job_id, config, volume_id, opts) do
    _old_priority = Process.flag(:priority, :low)

    progress = fn update ->
      update_progress(job_id, update)
    end

    opts = Keyword.put(opts, :progress, progress)
    complete(job_id, CatalogAudit.audit_volume(config, volume_id, opts))
  rescue
    error ->
      complete(job_id, {:error, Exception.format(:error, error, __STACKTRACE__)})
  catch
    kind, reason ->
      complete(job_id, {:error, Exception.format(kind, reason, __STACKTRACE__)})
  end

  defp complete_job(job, {:ok, report}, now) do
    status = if Map.get(report, :status) == "ok", do: "completed", else: "failed"

    job
    |> Map.put(:status, status)
    |> Map.put(:result, report)
    |> Map.put(:completedAt, now)
    |> Map.put(:updatedAt, now)
    |> Map.put(:progress, completed_progress(job, report))
  end

  defp complete_job(job, {:error, reason}, now) do
    job
    |> Map.put(:status, "failed")
    |> Map.put(:error, inspect(reason))
    |> Map.put(:completedAt, now)
    |> Map.put(:updatedAt, now)
    |> Map.update(:progress, %{phase: "failed"}, &Map.merge(&1 || %{}, %{phase: "failed"}))
  end

  defp completed_progress(job, report) do
    volume = Map.get(report, :volume, %{})

    job
    |> Map.get(:progress, %{})
    |> Map.merge(%{
      phase: Map.get(report, :status, "completed"),
      percent: if(Map.get(report, :status) == "ok", do: 100, else: 0),
      cameras: Map.get(volume, :cameras, 0),
      hours: Map.get(volume, :hours, 0),
      segments: Map.get(volume, :segments, 0),
      retentionPending: Map.get(volume, :retentionPending, 0)
    })
  end

  defp maybe_log_progress(job) do
    now_ms = System.monotonic_time(:millisecond)
    last_ms = Map.get(job, :lastProgressLogMs, 0)

    if now_ms - last_ms >= @progress_log_interval_ms do
      log_progress(job)
      Map.put(job, :lastProgressLogMs, now_ms)
    else
      job
    end
  end

  defp log_started(job) do
    EventLogStore.append(:info, "Storage volume catalog job started: #{job.volumeId}", %{
      source: "storage",
      event: "storage_volume_catalog_job_started",
      jobId: job.id,
      action: job.action,
      dryRun: job.dryRun,
      volumeId: job.volumeId,
      status: job.status
    })

    log_progress(job)
  end

  defp log_progress(job) do
    progress = Map.get(job, :progress, %{})

    EventLogStore.append(:info, "Storage volume catalog job progress: #{job.volumeId}", %{
      source: "storage",
      event: "storage_volume_catalog_job_progress",
      jobId: job.id,
      action: job.action,
      dryRun: job.dryRun,
      volumeId: job.volumeId,
      status: job.status,
      phase: Map.get(progress, :phase),
      percent: Map.get(progress, :percent),
      currentCamera: Map.get(progress, :currentCamera),
      camerasDone: Map.get(progress, :camerasDone),
      camerasTotal: Map.get(progress, :camerasTotal),
      cameraHoursDone: Map.get(progress, :cameraHoursDone),
      cameraHoursTotal: Map.get(progress, :cameraHoursTotal),
      catalogConcurrency: Map.get(progress, :catalogConcurrency),
      hours: Map.get(progress, :hours),
      segments: Map.get(progress, :segments)
    })
  end

  defp log_completed(%{result: report} = job) do
    volume = Map.get(report, :volume, %{})
    report_status = Map.get(report, :status)

    EventLogStore.append(
      storage_volume_catalog_event_level(report_status),
      storage_volume_catalog_event_message(job.action, report_status, volume),
      %{
        source: "storage",
        event: storage_volume_catalog_event_name(job.action, report_status),
        jobId: job.id,
        action: job.action,
        status: report_status,
        jobStatus: job.status,
        dryRun: job.dryRun,
        startedAt: Map.get(report, :startedAt),
        completedAt: Map.get(report, :completedAt),
        volumeId: Map.get(volume, :id),
        root: Map.get(volume, :root),
        volumeStatus: Map.get(volume, :status),
        online: Map.get(volume, :online),
        writable: Map.get(volume, :writable),
        catalogPath: Map.get(volume, :catalogPath),
        reason: Map.get(volume, :reason),
        cameras: Map.get(volume, :cameras, 0),
        hours: Map.get(volume, :hours, 0),
        segments: Map.get(volume, :segments, 0),
        retentionPending: Map.get(volume, :retentionPending, 0)
      }
      |> compact_event_meta()
    )
  end

  defp log_completed(job) do
    EventLogStore.append(:error, "Storage volume catalog job failed: #{job.volumeId}", %{
      source: "storage",
      event: "storage_volume_catalog_job_failed",
      jobId: job.id,
      action: job.action,
      dryRun: job.dryRun,
      volumeId: job.volumeId,
      status: job.status,
      error: Map.get(job, :error)
    })
  end

  defp storage_volume_catalog_event_level("ok"), do: :info
  defp storage_volume_catalog_event_level(_status), do: :warning

  defp storage_volume_catalog_event_message("audit", "ok", volume) do
    "Storage volume audit completed: #{Map.get(volume, :id, "-")}"
  end

  defp storage_volume_catalog_event_message("audit", _status, volume) do
    "Storage volume audit finished with warnings: #{Map.get(volume, :id, "-")}"
  end

  defp storage_volume_catalog_event_message("rebuild_catalog", "ok", volume) do
    "Storage volume catalog rebuild completed: #{Map.get(volume, :id, "-")}"
  end

  defp storage_volume_catalog_event_message("rebuild_catalog", _status, volume) do
    "Storage volume catalog rebuild finished with warnings: #{Map.get(volume, :id, "-")}"
  end

  defp storage_volume_catalog_event_message(_action, _status, volume) do
    "Storage volume catalog action completed: #{Map.get(volume, :id, "-")}"
  end

  defp storage_volume_catalog_event_name("audit", "ok"), do: "storage_volume_audit_completed"
  defp storage_volume_catalog_event_name("audit", _status), do: "storage_volume_audit_warning"

  defp storage_volume_catalog_event_name("rebuild_catalog", "ok"),
    do: "storage_volume_catalog_rebuild_completed"

  defp storage_volume_catalog_event_name("rebuild_catalog", _status),
    do: "storage_volume_catalog_rebuild_warning"

  defp storage_volume_catalog_event_name(_action, _status),
    do: "storage_volume_catalog_action_completed"

  defp put_job(state, job) do
    jobs = Map.put(state.jobs, job.id, job)
    order = [job.id | Enum.reject(state.order, &(&1 == job.id))]

    order = Enum.take(order, @max_jobs)
    jobs = Map.take(jobs, order)

    %{state | jobs: jobs, order: order}
  end

  defp public_job(job), do: Map.drop(job, [:lastProgressLogMs])

  defp initial_progress(action, volume_id) do
    %{
      phase: "queued",
      action: action,
      volumeId: volume_id,
      percent: 0,
      camerasDone: 0,
      camerasTotal: 0,
      cameraHoursDone: 0,
      cameraHoursTotal: 0,
      hours: 0,
      segments: 0
    }
  end

  defp normalize_progress(progress) do
    progress
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp compact_event_meta(meta) do
    meta
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp action_name(opts) do
    if Keyword.get(opts, :write, true), do: "rebuild_catalog", else: "audit"
  end

  defp new_job_id do
    "cat-" <> Base.url_encode64(:crypto.strong_rand_bytes(9), padding: false)
  end

  defp now_iso do
    DateTime.utc_now() |> DateTime.to_iso8601()
  end
end
