defmodule SesameDvr.Storage.CatalogJobStore do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config
  alias SesameDvr.EventLogStore
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.VolumeIndex

  @max_jobs 100
  @progress_log_interval_ms 5_000
  @stale_progress_ms 30_000
  @private_job_keys [
    :lastProgressLogMs,
    :lastProgressMonotonicMs,
    :startedMonotonicMs,
    :taskMonitor,
    :taskPid
  ]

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

  def start_camera_job(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:start_camera_job, config, camera_name, opts})
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  def get(job_id) when is_binary(job_id) do
    GenServer.call(__MODULE__, {:get, job_id})
  catch
    :exit, _reason -> {:error, :not_found}
  end

  def list(filters \\ %{}) do
    GenServer.call(__MODULE__, {:list, filters})
  catch
    :exit, _reason -> []
  end

  def cancel(job_id) when is_binary(job_id) do
    GenServer.call(__MODULE__, {:cancel, job_id})
  catch
    :exit, _reason -> {:error, :not_found}
  end

  def set_concurrency(job_id, value) when is_binary(job_id) do
    GenServer.call(__MODULE__, {:set_concurrency, job_id, value})
  catch
    :exit, _reason -> {:error, :not_found}
  end

  def current_concurrency(job_id) when is_binary(job_id) do
    GenServer.call(__MODULE__, {:current_concurrency, job_id}, 1_000)
  catch
    :exit, _reason -> nil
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
    start_job(state, fn job_id ->
      action = action_name(opts)
      now = now_iso()
      now_ms = now_ms()

      job = %{
        id: job_id,
        type: "storage_catalog",
        status: "running",
        action: action,
        dryRun: action == "audit",
        volumeId: volume_id,
        startedAt: now,
        updatedAt: now,
        lastProgressAt: now,
        startedMonotonicMs: now_ms,
        lastProgressMonotonicMs: now_ms,
        progress: initial_progress(action, volume_id, now, opts),
        lastProgressLogMs: now_ms - @progress_log_interval_ms
      }

      {job, fn -> run_volume_job(job_id, config, volume_id, opts) end}
    end)
  end

  def handle_call({:start_camera_job, config, camera_name, opts}, _from, state) do
    start_job(state, fn job_id ->
      action = action_name(opts)
      now = now_iso()
      now_ms = now_ms()

      job = %{
        id: job_id,
        type: "stream_catalog",
        status: "running",
        action: action,
        dryRun: action == "audit",
        volumeId: "all",
        cameraName: camera_name,
        startedAt: now,
        updatedAt: now,
        lastProgressAt: now,
        startedMonotonicMs: now_ms,
        lastProgressMonotonicMs: now_ms,
        progress:
          initial_progress(action, "all", now, opts)
          |> Map.put(:cameraName, camera_name),
        lastProgressLogMs: now_ms - @progress_log_interval_ms
      }

      opts = Keyword.put(opts, :camera_name, camera_name)
      {job, fn -> run_camera_job(job_id, config, camera_name, opts) end}
    end)
  end

  @impl true
  def handle_call({:get, job_id}, _from, state) do
    case Map.fetch(state.jobs, job_id) do
      {:ok, job} -> {:reply, {:ok, public_job(job)}, state}
      :error -> {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_call({:list, filters}, _from, state) do
    jobs =
      state.order
      |> Enum.map(&Map.get(state.jobs, &1))
      |> Enum.reject(&is_nil/1)
      |> Enum.filter(&job_matches_filters?(&1, filters))
      |> Enum.map(&public_job/1)

    {:reply, jobs, state}
  end

  @impl true
  def handle_call({:cancel, job_id}, _from, state) do
    case Map.fetch(state.jobs, job_id) do
      {:ok, %{status: "running"} = job} ->
        now = now_iso()
        job = cancel_job(job, now)
        log_cancelled(job)
        {:reply, {:ok, public_job(job)}, put_job(state, job)}

      {:ok, _job} ->
        {:reply, {:error, :not_running}, state}

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_call({:set_concurrency, job_id, value}, _from, state) do
    case Map.fetch(state.jobs, job_id) do
      {:ok, %{status: "running"} = job} ->
        case normalize_catalog_concurrency(value, Map.get(job, :progress, %{})) do
          {:ok, concurrency} ->
            now = now_iso()

            job =
              job
              |> Map.put(:updatedAt, now)
              |> Map.update(:progress, %{}, fn progress ->
                (progress || %{})
                |> Map.put(:catalogConcurrency, concurrency)
                |> Map.put(:catalogConcurrencyTarget, concurrency)
              end)

            log_concurrency_changed(job)
            {:reply, {:ok, public_job(job)}, put_job(state, job)}

          {:error, reason} ->
            {:reply, {:error, reason}, state}
        end

      {:ok, _job} ->
        {:reply, {:error, :not_running}, state}

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_call({:current_concurrency, job_id}, _from, state) do
    value =
      case Map.fetch(state.jobs, job_id) do
        {:ok, job} -> effective_catalog_concurrency(Map.get(job, :progress, %{}))
        :error -> nil
      end

    {:reply, value, state}
  end

  @impl true
  def handle_cast({:update_progress, job_id, progress}, state) do
    case Map.fetch(state.jobs, job_id) do
      {:ok, %{status: "running"} = job} ->
        now = now_iso()
        now_ms = now_ms()

        job =
          job
          |> Map.put(:updatedAt, now)
          |> Map.put(:lastProgressAt, now)
          |> Map.put(:lastProgressMonotonicMs, now_ms)
          |> Map.update(:progress, normalize_progress(progress, now), fn existing ->
            Map.merge(existing || %{}, normalize_progress(progress, now))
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
      {:ok, %{status: "running"} = job} ->
        now = now_iso()
        job = complete_job(job, result, now)
        log_completed(job)
        {:noreply, put_job(state, job)}

      {:ok, _job} ->
        {:noreply, state}

      :error ->
        {:noreply, state}
    end
  end

  @impl true
  def handle_info({:DOWN, monitor, :process, _pid, reason}, state) do
    case find_job_by_monitor(state, monitor) do
      %{status: "running"} = job when reason not in [:normal, :shutdown] ->
        now = now_iso()
        job = complete_job(job, {:error, reason}, now)
        log_completed(job)
        {:noreply, put_job(state, job)}

      _other ->
        {:noreply, state}
    end
  end

  def handle_info({:actual_index_repair_progress, job_id, progress}, state)
      when is_binary(job_id) and is_map(progress) do
    case Map.fetch(state.jobs, job_id) do
      {:ok, %{status: "running"} = job} ->
        now = now_iso()
        now_ms = now_ms()

        job =
          job
          |> Map.put(:updatedAt, now)
          |> Map.put(:lastProgressAt, now)
          |> Map.put(:lastProgressMonotonicMs, now_ms)
          |> Map.update(:progress, normalize_progress(progress, now), fn existing ->
            Map.merge(existing || %{}, normalize_progress(progress, now))
          end)

        job = maybe_log_progress(job)
        {:noreply, put_job(state, job)}

      _other ->
        {:noreply, state}
    end
  end

  defp start_job(state, job_fun) do
    case Process.whereis(SesameDvr.ArchiveTaskSupervisor) do
      nil ->
        {:reply, {:error, :task_supervisor_unavailable}, state}

      _pid ->
        job_id = new_job_id()
        {job, task_fun} = job_fun.(job_id)

        case Task.Supervisor.start_child(SesameDvr.ArchiveTaskSupervisor, task_fun) do
          {:ok, pid} ->
            monitor = Process.monitor(pid)
            job = job |> Map.put(:taskPid, pid) |> Map.put(:taskMonitor, monitor)
            log_started(job)
            state = put_job(state, job)
            {:reply, {:ok, public_job(job)}, state}

          {:error, reason} ->
            {:reply, {:error, reason}, state}
        end
    end
  end

  defp run_volume_job(job_id, config, volume_id, opts) do
    _old_priority = Process.flag(:priority, :low)

    progress = fn update ->
      update_progress(job_id, update)
    end

    opts =
      opts
      |> Keyword.put(:progress, progress)
      |> Keyword.put(:actual_index_repair_progress_pid, Process.whereis(__MODULE__) || self())
      |> Keyword.put(:actual_index_repair_progress_ref, job_id)
      |> Keyword.put(:catalog_camera_concurrency_provider, fn ->
        current_concurrency(job_id)
      end)

    complete(job_id, CatalogAudit.audit_volume(config, volume_id, opts))
  rescue
    error ->
      complete(job_id, {:error, Exception.format(:error, error, __STACKTRACE__)})
  catch
    kind, reason ->
      complete(job_id, {:error, Exception.format(kind, reason, __STACKTRACE__)})
  end

  defp run_camera_job(job_id, config, camera_name, opts) do
    _old_priority = Process.flag(:priority, :low)

    progress = fn update ->
      update_progress(job_id, Map.put(update, :cameraName, camera_name))
    end

    opts =
      opts
      |> Keyword.put(:progress, progress)
      |> Keyword.put(:actual_index_repair_progress_pid, Process.whereis(__MODULE__) || self())
      |> Keyword.put(:actual_index_repair_progress_ref, job_id)
      |> Keyword.put(:catalog_camera_concurrency_provider, fn ->
        current_concurrency(job_id)
      end)

    complete(job_id, {:ok, CatalogAudit.audit(config, opts)})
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
    |> clear_task()
    |> Map.put(:status, status)
    |> Map.put(:result, report)
    |> Map.put(:completedAt, now)
    |> Map.put(:updatedAt, now)
    |> Map.put(:lastProgressAt, now)
    |> Map.put(:lastProgressMonotonicMs, now_ms())
    |> Map.put(:progress, completed_progress(job, report))
  end

  defp complete_job(job, {:error, reason}, now) do
    job
    |> clear_task()
    |> Map.put(:status, "failed")
    |> Map.put(:error, inspect(reason))
    |> Map.put(:completedAt, now)
    |> Map.put(:updatedAt, now)
    |> Map.put(:lastProgressAt, now)
    |> Map.put(:lastProgressMonotonicMs, now_ms())
    |> Map.update(
      :progress,
      %{phase: "failed"},
      &terminal_progress(&1, %{phase: "failed", percent: 0})
    )
  end

  defp cancel_job(job, now) do
    if pid = Map.get(job, :taskPid) do
      Process.exit(pid, :shutdown)
    end

    job
    |> clear_task()
    |> Map.put(:status, "cancelled")
    |> Map.put(:cancelledAt, now)
    |> Map.put(:completedAt, now)
    |> Map.put(:updatedAt, now)
    |> Map.put(:lastProgressAt, now)
    |> Map.put(:lastProgressMonotonicMs, now_ms())
    |> Map.update(:progress, %{phase: "cancelled"}, fn progress ->
      terminal_progress(progress, %{phase: "cancelled", percent: 0})
    end)
  end

  defp completed_progress(job, report) do
    volume = Map.get(report, :volume, %{})
    summary = Map.get(report, :summary, %{})

    job
    |> Map.get(:progress, %{})
    |> terminal_progress(%{
      phase: Map.get(report, :status, "completed"),
      percent: if(Map.get(report, :status) == "ok", do: 100, else: 0),
      cameras: Map.get(volume, :cameras, Map.get(summary, :cameras, 0)),
      hours: Map.get(volume, :hours, Map.get(summary, :hours, 0)),
      segments: Map.get(volume, :segments, Map.get(summary, :segments, 0)),
      retentionPending: Map.get(volume, :retentionPending, Map.get(summary, :retentionPending, 0))
    })
  end

  defp terminal_progress(progress, attrs) do
    progress =
      case progress do
        progress when is_map(progress) -> progress
        _other -> %{}
      end

    progress
    |> Map.merge(attrs)
    |> Map.put(:catalogConcurrencyActive, 0)
    |> Map.put(:catalogSchedulerProgress, [])
    |> Map.drop([
      :currentCamera,
      :currentHour,
      :cameraHourSegmentsDone,
      :cameraHourSegmentsTotal
    ])
  end

  defp maybe_log_progress(job) do
    now_ms = now_ms()
    last_ms = Map.get(job, :lastProgressLogMs, 0)

    if now_ms - last_ms >= @progress_log_interval_ms do
      log_progress(job)
      Map.put(job, :lastProgressLogMs, now_ms)
    else
      job
    end
  end

  defp log_started(job) do
    EventLogStore.append(:info, catalog_job_started_message(job), %{
      source: "storage",
      event: "storage_volume_catalog_job_started",
      jobId: job.id,
      action: job.action,
      dryRun: job.dryRun,
      volumeId: job.volumeId,
      catalogRebuildMode: get_in(job, [:progress, :catalogRebuildMode]),
      cameraName: Map.get(job, :cameraName),
      status: job.status
    })

    log_progress(job)
  end

  defp log_progress(job) do
    progress = Map.get(job, :progress, %{})

    EventLogStore.append(:info, catalog_job_progress_message(job), %{
      source: "storage",
      event: "storage_volume_catalog_job_progress",
      jobId: job.id,
      action: job.action,
      dryRun: job.dryRun,
      volumeId: job.volumeId,
      status: job.status,
      phase: Map.get(progress, :phase),
      catalogRebuildMode: Map.get(progress, :catalogRebuildMode),
      cameraName: Map.get(job, :cameraName) || Map.get(progress, :cameraName),
      percent: Map.get(progress, :percent),
      currentCamera: Map.get(progress, :currentCamera),
      camerasDone: Map.get(progress, :camerasDone),
      camerasTotal: Map.get(progress, :camerasTotal),
      cameraHoursDone: Map.get(progress, :cameraHoursDone),
      cameraHoursTotal: Map.get(progress, :cameraHoursTotal),
      currentHour: Map.get(progress, :currentHour),
      cameraHourSegmentsDone: Map.get(progress, :cameraHourSegmentsDone),
      cameraHourSegmentsTotal: Map.get(progress, :cameraHourSegmentsTotal),
      catalogConcurrency: Map.get(progress, :catalogConcurrency),
      catalogConcurrencyTarget: Map.get(progress, :catalogConcurrencyTarget),
      catalogConcurrencyActive: Map.get(progress, :catalogConcurrencyActive),
      catalogConcurrencyMin: Map.get(progress, :catalogConcurrencyMin),
      catalogConcurrencyMax: Map.get(progress, :catalogConcurrencyMax),
      hours: Map.get(progress, :hours),
      segments: Map.get(progress, :segments)
    })
  end

  defp log_concurrency_changed(job) do
    progress = Map.get(job, :progress, %{})

    EventLogStore.append(
      :info,
      "Storage volume catalog job concurrency changed: #{job.volumeId}",
      %{
        source: "storage",
        event: "storage_volume_catalog_job_concurrency_changed",
        jobId: job.id,
        action: job.action,
        dryRun: job.dryRun,
        volumeId: job.volumeId,
        status: job.status,
        catalogConcurrency: Map.get(progress, :catalogConcurrency),
        catalogConcurrencyTarget: Map.get(progress, :catalogConcurrencyTarget),
        catalogConcurrencyMin: Map.get(progress, :catalogConcurrencyMin),
        catalogConcurrencyMax: Map.get(progress, :catalogConcurrencyMax)
      }
    )
  end

  defp log_cancelled(job) do
    EventLogStore.append(:warning, catalog_job_cancelled_message(job), %{
      source: "storage",
      event: "storage_volume_catalog_job_cancelled",
      jobId: job.id,
      action: job.action,
      dryRun: job.dryRun,
      volumeId: job.volumeId,
      cameraName: Map.get(job, :cameraName),
      status: job.status,
      cancelledAt: Map.get(job, :cancelledAt)
    })
  end

  defp log_completed(%{result: report} = job) do
    volume = Map.get(report, :volume, %{})
    summary = Map.get(report, :summary, %{})
    report_status = Map.get(report, :status)

    EventLogStore.append(
      storage_volume_catalog_event_level(report_status),
      storage_volume_catalog_event_message(job, report_status, volume),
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
        cameraName: Map.get(job, :cameraName),
        root: Map.get(volume, :root),
        volumeStatus: Map.get(volume, :status),
        online: Map.get(volume, :online),
        writable: Map.get(volume, :writable),
        catalogPath: Map.get(volume, :catalogPath),
        reason: Map.get(volume, :reason),
        cameras: Map.get(volume, :cameras, Map.get(summary, :cameras, 0)),
        hours: Map.get(volume, :hours, Map.get(summary, :hours, 0)),
        segments: Map.get(volume, :segments, Map.get(summary, :segments, 0)),
        retentionPending:
          Map.get(volume, :retentionPending, Map.get(summary, :retentionPending, 0))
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
      cameraName: Map.get(job, :cameraName),
      status: job.status,
      error: Map.get(job, :error)
    })
  end

  defp storage_volume_catalog_event_level("ok"), do: :info
  defp storage_volume_catalog_event_level(_status), do: :warning

  defp catalog_job_started_message(%{type: "stream_catalog", cameraName: camera_name}) do
    "Stream catalog job started: #{camera_name}"
  end

  defp catalog_job_started_message(job) do
    "Storage volume catalog job started: #{job.volumeId}"
  end

  defp catalog_job_progress_message(%{type: "stream_catalog", cameraName: camera_name}) do
    "Stream catalog job progress: #{camera_name}"
  end

  defp catalog_job_progress_message(job) do
    "Storage volume catalog job progress: #{job.volumeId}"
  end

  defp catalog_job_cancelled_message(%{type: "stream_catalog", cameraName: camera_name}) do
    "Stream catalog job cancelled: #{camera_name}"
  end

  defp catalog_job_cancelled_message(job) do
    "Storage volume catalog job cancelled: #{job.volumeId}"
  end

  defp storage_volume_catalog_event_message(
         %{type: "stream_catalog", action: "audit", cameraName: camera_name},
         "ok",
         _volume
       ) do
    "Stream catalog audit completed: #{camera_name}"
  end

  defp storage_volume_catalog_event_message(
         %{type: "stream_catalog", action: "audit", cameraName: camera_name},
         _status,
         _volume
       ) do
    "Stream catalog audit finished with warnings: #{camera_name}"
  end

  defp storage_volume_catalog_event_message(
         %{type: "stream_catalog", action: "rebuild_catalog", cameraName: camera_name},
         "ok",
         _volume
       ) do
    "Stream catalog rebuild completed: #{camera_name}"
  end

  defp storage_volume_catalog_event_message(
         %{type: "stream_catalog", action: "rebuild_catalog", cameraName: camera_name},
         _status,
         _volume
       ) do
    "Stream catalog rebuild finished with warnings: #{camera_name}"
  end

  defp storage_volume_catalog_event_message(%{action: "audit"}, "ok", volume) do
    "Storage volume audit completed: #{Map.get(volume, :id, "-")}"
  end

  defp storage_volume_catalog_event_message(%{action: "audit"}, _status, volume) do
    "Storage volume audit finished with warnings: #{Map.get(volume, :id, "-")}"
  end

  defp storage_volume_catalog_event_message(%{action: "rebuild_catalog"}, "ok", volume) do
    "Storage volume catalog rebuild completed: #{Map.get(volume, :id, "-")}"
  end

  defp storage_volume_catalog_event_message(%{action: "rebuild_catalog"}, _status, volume) do
    "Storage volume catalog rebuild finished with warnings: #{Map.get(volume, :id, "-")}"
  end

  defp storage_volume_catalog_event_message(_job, _status, volume) do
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

  defp public_job(job) do
    job
    |> put_public_timing()
    |> Map.drop(@private_job_keys)
  end

  defp put_public_timing(job) do
    current_ms = now_ms()
    started_ms = Map.get(job, :startedMonotonicMs)
    last_ms = Map.get(job, :lastProgressMonotonicMs) || started_ms || current_ms
    end_ms = if Map.get(job, :status) == "running", do: current_ms, else: last_ms
    elapsed_ms = elapsed_ms(started_ms, end_ms)

    last_progress_age_ms =
      if Map.get(job, :status) == "running", do: elapsed_ms(last_ms, current_ms), else: 0

    job
    |> Map.put(:elapsedMs, elapsed_ms)
    |> Map.put(:lastProgressAgeMs, last_progress_age_ms)
    |> Map.put(
      :progressStale,
      Map.get(job, :status) == "running" and last_progress_age_ms >= @stale_progress_ms
    )
    |> Map.put(:etaMs, estimate_eta_ms(job, elapsed_ms))
  end

  defp elapsed_ms(nil, _end_ms), do: nil
  defp elapsed_ms(start_ms, end_ms), do: max(end_ms - start_ms, 0)

  defp estimate_eta_ms(%{status: "running"} = job, elapsed_ms) when is_integer(elapsed_ms) do
    percent = progress_percent(job)

    if percent > 0 and percent < 100 do
      round(elapsed_ms * (100 - percent) / percent)
    else
      nil
    end
  end

  defp estimate_eta_ms(_job, _elapsed_ms), do: nil

  defp progress_percent(job) do
    case job |> Map.get(:progress, %{}) |> Map.get(:percent) do
      value when is_number(value) ->
        value * 1.0

      value when is_binary(value) ->
        case Float.parse(value) do
          {number, ""} -> number
          _other -> 0.0
        end

      _other ->
        0.0
    end
  end

  defp job_matches_filters?(job, filters) do
    filter_match?(job, filters, :status, ["status"]) and
      filter_match?(job, filters, :type, ["type"]) and
      filter_match?(job, filters, :action, ["action"]) and
      filter_match?(job, filters, :volumeId, ["volumeId", "volume_id"]) and
      filter_match?(job, filters, :cameraName, ["cameraName", "camera_name"])
  end

  defp filter_match?(job, filters, field, aliases) do
    values = filter_values(filters, aliases)

    values == [] or to_string(Map.get(job, field, "")) in values
  end

  defp filter_values(filters, aliases) when is_map(filters) do
    aliases
    |> Enum.find_value(fn key -> Map.get(filters, key) end)
    |> split_filter_values()
  end

  defp filter_values(filters, aliases) when is_list(filters) do
    aliases
    |> Enum.find_value(fn key ->
      Keyword.get(filters, String.to_atom(key)) || Keyword.get(filters, key)
    end)
    |> split_filter_values()
  end

  defp filter_values(_filters, _aliases), do: []

  defp split_filter_values(nil), do: []

  defp split_filter_values(value) when is_list(value) do
    value
    |> Enum.flat_map(&split_filter_values/1)
    |> Enum.uniq()
  end

  defp split_filter_values(value) do
    value
    |> to_string()
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 in ["", "all", "any"]))
  end

  defp initial_progress(action, volume_id, now, opts) do
    limits = VolumeIndex.concurrency_limits()
    concurrency = initial_catalog_concurrency(opts, limits)

    %{
      phase: "queued",
      action: action,
      volumeId: volume_id,
      updatedAt: now,
      percent: 0,
      camerasDone: 0,
      camerasTotal: 0,
      cameraHoursDone: 0,
      cameraHoursTotal: 0,
      catalogConcurrency: concurrency,
      catalogConcurrencyTarget: concurrency,
      catalogConcurrencyMin: limits.min,
      catalogConcurrencyMax: limits.max,
      catalogConcurrencyActive: 0,
      hours: 0,
      segments: 0
    }
    |> maybe_put_catalog_rebuild_mode(action, opts)
  end

  defp maybe_put_catalog_rebuild_mode(progress, "rebuild_catalog", opts) do
    case Keyword.get(opts, :catalog_rebuild_mode) do
      "indexes" ->
        Map.put(progress, :catalogRebuildMode, "hour-indexes")

      mode when mode in ["files", "hour-indexes", "preview-daily-index", "cidx-summary"] ->
        Map.put(progress, :catalogRebuildMode, mode)

      _other ->
        progress
    end
  end

  defp maybe_put_catalog_rebuild_mode(progress, _action, _opts), do: progress

  defp initial_catalog_concurrency(opts, limits) do
    case normalize_catalog_concurrency(Keyword.get(opts, :catalog_camera_concurrency), %{
           catalogConcurrencyMin: limits.min,
           catalogConcurrencyMax: limits.max
         }) do
      {:ok, concurrency} -> concurrency
      {:error, _reason} -> limits.default
    end
  end

  defp normalize_catalog_concurrency(value, progress) do
    limits = catalog_concurrency_limits(progress)

    case parse_concurrency(value) do
      nil ->
        {:error, :invalid_concurrency}

      parsed ->
        {:ok, parsed |> min(limits.max) |> max(limits.min)}
    end
  end

  defp effective_catalog_concurrency(progress) when is_map(progress) do
    limits = catalog_concurrency_limits(progress)

    (Map.get(progress, :catalogConcurrencyTarget) ||
       Map.get(progress, :catalogConcurrency) ||
       limits.default)
    |> parse_concurrency()
    |> case do
      nil -> limits.default
      parsed -> parsed |> min(limits.max) |> max(limits.min)
    end
  end

  defp effective_catalog_concurrency(_progress) do
    VolumeIndex.concurrency_limits().default
  end

  defp catalog_concurrency_limits(progress) when is_map(progress) do
    defaults = VolumeIndex.concurrency_limits()
    min_value = parse_concurrency(Map.get(progress, :catalogConcurrencyMin)) || defaults.min
    max_value = parse_concurrency(Map.get(progress, :catalogConcurrencyMax)) || defaults.max

    %{
      min: max(min_value, 1),
      max: max(max_value, max(min_value, 1)),
      default: defaults.default
    }
  end

  defp catalog_concurrency_limits(_progress), do: VolumeIndex.concurrency_limits()

  defp parse_concurrency(value) when is_integer(value), do: value

  defp parse_concurrency(value) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> parsed
      _other -> nil
    end
  end

  defp parse_concurrency(_value), do: nil

  defp normalize_progress(progress, now) do
    progress
    |> Enum.flat_map(fn {key, value} ->
      if is_nil(value), do: [], else: [{normalize_progress_key(key), value}]
    end)
    |> Map.new()
    |> Map.put(:updatedAt, now)
  end

  defp normalize_progress_key("action"), do: :action
  defp normalize_progress_key("bytes"), do: :bytes
  defp normalize_progress_key("cameraHoursDone"), do: :cameraHoursDone
  defp normalize_progress_key("cameraHoursTotal"), do: :cameraHoursTotal
  defp normalize_progress_key("cameraName"), do: :cameraName
  defp normalize_progress_key("camerasDone"), do: :camerasDone
  defp normalize_progress_key("camerasTotal"), do: :camerasTotal
  defp normalize_progress_key("catalogConcurrency"), do: :catalogConcurrency
  defp normalize_progress_key("catalogConcurrencyActive"), do: :catalogConcurrencyActive
  defp normalize_progress_key("catalogConcurrencyMax"), do: :catalogConcurrencyMax
  defp normalize_progress_key("catalogConcurrencyMin"), do: :catalogConcurrencyMin
  defp normalize_progress_key("catalogConcurrencyTarget"), do: :catalogConcurrencyTarget
  defp normalize_progress_key("catalogRebuildMode"), do: :catalogRebuildMode
  defp normalize_progress_key("catalogSchedulerProgress"), do: :catalogSchedulerProgress
  defp normalize_progress_key("cidxFiles"), do: :cidxFiles
  defp normalize_progress_key("currentCamera"), do: :currentCamera
  defp normalize_progress_key("currentHour"), do: :currentHour
  defp normalize_progress_key("errors"), do: :errors
  defp normalize_progress_key("fileSegments"), do: :fileSegments
  defp normalize_progress_key("hidxFiles"), do: :hidxFiles
  defp normalize_progress_key("hours"), do: :hours
  defp normalize_progress_key("percent"), do: :percent
  defp normalize_progress_key("phase"), do: :phase
  defp normalize_progress_key("retentionPending"), do: :retentionPending
  defp normalize_progress_key("segments"), do: :segments
  defp normalize_progress_key("volumeId"), do: :volumeId
  defp normalize_progress_key(key), do: key

  defp clear_task(job) do
    if monitor = Map.get(job, :taskMonitor) do
      Process.demonitor(monitor, [:flush])
    end

    Map.drop(job, [:taskPid, :taskMonitor])
  end

  defp find_job_by_monitor(state, monitor) do
    state.jobs
    |> Map.values()
    |> Enum.find(&(Map.get(&1, :taskMonitor) == monitor))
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

  defp now_ms do
    System.monotonic_time(:millisecond)
  end
end
