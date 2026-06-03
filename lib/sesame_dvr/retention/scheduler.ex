defmodule SesameDvr.Retention.Scheduler do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Loader
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Retention.Cleaner
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Timelapse.Generator, as: TimelapseGenerator

  @default_catchup_delay_ms 30_000
  # Normal cursor catch-up is start-to-start paced. At 1000 streams one slice
  # can spend 20+ seconds loading camera/hour indexes; a 60s cadence keeps BEAM
  # busy too much of the time. Volume pressure still tightens this to 30s, and
  # full/EDQUOT disks use the urgent 5s path.
  @default_cursor_catchup_delay_ms 90_000
  @default_startup_delay_ms 10_000
  @urgent_catchup_delay_ms 1_000
  @urgent_cursor_catchup_delay_ms 5_000
  @default_volume_pressure_cursor_catchup_delay_ms 30_000
  @max_consecutive_catchups 3
  @catchup_deleted_bytes_threshold 10 * 1024 * 1024 * 1024
  # The cleaner still processes cameras sequentially, but a larger slice keeps
  # one full cursor pass from stretching across minutes on 900-stream nodes with
  # sub-hour retention. Physical deletes remain paced by DeleteQueue.
  @default_max_cameras_per_tick 25
  # Timelapse cleanup used to scan every raw/chunk hour for every timelapse
  # camera on each retention tick. Keep production cleanup bounded per volume;
  # physical deletes are still handled by DeleteQueue.
  @default_timelapse_max_hours_per_volume 16
  # Retention planning is metadata-heavy: it may read CameraIndex/HourIndex for
  # many camera-volume pairs before enqueueing physical deletes. Pause planning
  # as soon as DeleteQueue has several thousand items; otherwise the planner
  # keeps spending CPU creating work while the physical queue is already busy.
  @default_delete_backlog_pause_pending 5_000
  @default_delete_backlog_resume_pending 500
  @default_delete_backlog_hard_pause_pending 50_000
  @default_delete_unknown_dir_backlog_pause_pending 20_000
  @default_delete_unknown_dir_backlog_resume_pending 5_000
  @default_delete_backlog_cursor_catchup_delay_ms 30_000
  @default_budget_cursor_catchup_delay_ms 30_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def metrics(timeout \\ 50) do
    GenServer.call(__MODULE__, :metrics, timeout)
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  @impl true
  def init(_state) do
    # Cleanup runs in short-lived Task processes so dashboard metrics stay
    # responsive during metadata I/O. The retention catalog ETS cache must be
    # owned by this long-lived scheduler; otherwise every task destroys the
    # cache on exit and the next tick rereads VolumeIndex/CameraIndex files.
    Cleaner.ensure_retention_catalog_cache!()
    schedule_tick_ms(startup_delay_ms())

    {:ok,
     %{
       catchup_count: 0,
       retention_cursor: 0,
       last_started_mono: nil,
       last_finished_mono: nil,
       last_metrics: %{status: "pending"}
     }}
  end

  @impl true
  def handle_call(:metrics, _from, state) do
    {:reply, current_metrics(state), state}
  end

  @impl true
  def handle_info(:tick, %{running_ref: ref} = state) when is_reference(ref) do
    {:noreply, state}
  end

  def handle_info(:tick, state) do
    case start_tick_task(state) do
      {:ok, %Task{} = task} ->
        # Retention cleanup can spend seconds in index/catalog/delete planning on
        # large nodes. Keep this GenServer as a coordinator only, so dashboard
        # metrics do not time out while cleanup is doing metadata I/O.
        {:noreply,
         state
         |> Map.put(:running_ref, task.ref)
         |> Map.put(:running_pid, task.pid)
         |> Map.put(:running_started_mono, System.monotonic_time())}

      {:error, reason} ->
        Logger.warning("retention cleanup task start failed reason=#{inspect(reason)}")
        schedule_tick_ms(@default_catchup_delay_ms)

        {:noreply,
         state
         |> Map.put(:last_metrics, %{status: "error", error: inspect(reason)})
         |> Map.delete(:running_ref)
         |> Map.delete(:running_pid)
         |> Map.delete(:running_started_mono)}
    end
  end

  @impl true
  def handle_info({ref, {:ok, next_delay_ms, next_state, metrics}}, %{running_ref: ref}) do
    Process.demonitor(ref, [:flush])
    schedule_tick_ms(next_delay_ms)

    {:noreply,
     next_state
     |> Map.put(:last_metrics, metrics)
     |> Map.delete(:running_ref)
     |> Map.delete(:running_pid)
     |> Map.delete(:running_started_mono)}
  end

  def handle_info({ref, {:ok, _next_delay_ms, _next_state, _metrics}}, state)
      when is_reference(ref) do
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{running_ref: ref} = state) do
    Logger.warning("retention cleanup task failed reason=#{inspect(reason)}")
    schedule_tick_ms(@default_catchup_delay_ms)

    {:noreply,
     state
     |> Map.put(:last_metrics, %{status: "error", error: inspect(reason)})
     |> Map.delete(:running_ref)
     |> Map.delete(:running_pid)
     |> Map.delete(:running_started_mono)}
  end

  def handle_info({:DOWN, ref, :process, _pid, _reason}, state) when is_reference(ref) do
    {:noreply, state}
  end

  @impl true
  def handle_info({[:alias | _ref], :dropped}, state) do
    {:noreply, state}
  end

  def handle_info(_message, state) do
    {:noreply, state}
  end

  defp current_metrics(%{running_ref: ref} = state) when is_reference(ref) do
    metrics =
      state
      |> Map.get(:last_metrics, %{status: "pending"})
      |> Map.put(:status, "running")

    case Map.get(state, :running_started_mono) do
      started_at when is_integer(started_at) ->
        Map.put(metrics, :runningMs, elapsed_ms(started_at))

      _other ->
        metrics
    end
  end

  defp current_metrics(state) do
    Map.get(state, :last_metrics, %{status: "pending"})
  end

  defp start_tick_task(state) do
    case Process.whereis(SesameDvr.RetentionTaskSupervisor) do
      pid when is_pid(pid) ->
        {:ok,
         Task.Supervisor.async_nolink(SesameDvr.RetentionTaskSupervisor, fn -> run_tick(state) end)}

      nil ->
        {:error, :retention_task_supervisor_unavailable}
    end
  end

  defp run_tick(state) do
    started_at = System.monotonic_time()
    start_gap_ms = monotonic_gap_ms(Map.get(state, :last_started_mono), started_at)
    finish_gap_ms = monotonic_gap_ms(Map.get(state, :last_finished_mono), started_at)
    {{latest_config, config_source}, config_ms} = timed(fn -> tick_config(state) end)
    now_ms = System.system_time(:millisecond)
    cleanup_opts = cleanup_opts(state)

    case delete_backlog_status(2_000, state) do
      {:pressure, delete_queue_stats} ->
        backlog_pause_tick(
          latest_config,
          config_source,
          config_ms,
          state,
          started_at,
          start_gap_ms,
          finish_gap_ms,
          delete_queue_stats
        )

      :ok ->
        run_cleanup_tick(
          latest_config,
          config_source,
          config_ms,
          cleanup_opts,
          now_ms,
          state,
          started_at,
          start_gap_ms,
          finish_gap_ms
        )
    end
  end

  defp run_cleanup_tick(
         latest_config,
         config_source,
         config_ms,
         cleanup_opts,
         now_ms,
         state,
         started_at,
         start_gap_ms,
         finish_gap_ms
       ) do
    {archive_report, archive_ms} =
      timed(fn -> Cleaner.cleanup_with_report(latest_config, now_ms, cleanup_opts) end)

    {preview_report, previews_ms} =
      timed(fn ->
        Cleaner.cleanup_previews_with_report(
          Config.previews_root(latest_config),
          latest_config.cameras,
          now_ms,
          cleanup_opts
        )
      end)

    {timelapse_report, timelapse_ms} =
      timed(fn ->
        TimelapseGenerator.cleanup_with_report(
          latest_config,
          now_ms,
          timelapse_cleanup_opts(cleanup_opts)
        )
      end)

    finished_at = System.monotonic_time()
    total_ms = elapsed_ms(started_at, finished_at)

    {next_delay_ms, next_state, catchup_reason} =
      next_schedule(latest_config, archive_report, state, total_ms)

    next_state =
      next_state
      |> Map.put(:last_started_mono, started_at)
      |> Map.put(:last_finished_mono, finished_at)

    timings = %{
      total_ms: total_ms,
      config_ms: config_ms,
      config_source: config_source,
      archive_ms: archive_ms,
      previews_ms: previews_ms,
      timelapse_ms: timelapse_ms,
      start_gap_ms: start_gap_ms,
      finish_gap_ms: finish_gap_ms,
      max_cameras_per_tick: Keyword.get(cleanup_opts, :max_cameras),
      next_delay_ms: next_delay_ms,
      catchup_count: next_state.catchup_count,
      catchup_reason: catchup_reason
    }

    log_retention_tick(latest_config, archive_report, preview_report, timelapse_report, timings)

    next_state =
      Map.put(
        next_state,
        :last_metrics,
        retention_metrics(
          latest_config,
          archive_report,
          preview_report,
          timelapse_report,
          timings
        )
      )

    {:ok, timings.next_delay_ms, next_state, Map.get(next_state, :last_metrics)}
  end

  defp backlog_pause_tick(
         latest_config,
         config_source,
         config_ms,
         state,
         started_at,
         start_gap_ms,
         finish_gap_ms,
         delete_queue_stats
       ) do
    finished_at = System.monotonic_time()
    total_ms = elapsed_ms(started_at, finished_at)
    next_delay_ms = delete_backlog_cursor_catchup_delay_ms()

    Logger.info(fn ->
      [
        "retention cleanup paused",
        field(:reason, :delete_backlog),
        field(:total_ms, total_ms),
        field(:config_ms, config_ms),
        field(:config_source, config_source),
        field(:cleanup_interval_minutes, latest_config.cleanup_interval_minutes),
        field(:next_cleanup_delay_ms, next_delay_ms),
        field(:delete_queue_pending, Map.get(delete_queue_stats, :pending)),
        field(:delete_queue_pending_volumes, Map.get(delete_queue_stats, :pendingVolumeCount)),
        field(:delete_queue_active_deletes, Map.get(delete_queue_stats, :activeDeletes)),
        field(:delete_queue_max_workers, Map.get(delete_queue_stats, :maxWorkers)),
        field(:delete_queue_error, Map.get(delete_queue_stats, :error))
      ]
    end)

    metrics = %{
      status: "paused",
      reason: "delete_backlog",
      cleanupIntervalMinutes: latest_config.cleanup_interval_minutes,
      totalMs: total_ms,
      configMs: config_ms,
      configSource: Atom.to_string(config_source),
      archiveMs: 0,
      previewsMs: 0,
      timelapseMs: 0,
      startGapMs: start_gap_ms,
      finishGapMs: finish_gap_ms,
      maxCamerasPerTick: 0,
      nextCleanupDelayMs: next_delay_ms,
      catchupCount: 0,
      catchupReason: "delete_backlog",
      deleteBacklog: delete_queue_stats,
      archive: %{},
      previews: %{},
      timelapse: %{}
    }

    next_state =
      state
      |> Map.put(:catchup_count, 0)
      |> Map.put(:last_started_mono, started_at)
      |> Map.put(:last_finished_mono, finished_at)
      |> Map.put(:last_metrics, metrics)

    {:ok, next_delay_ms, next_state, metrics}
  end

  defp load_latest_config do
    case Loader.load() do
      {:ok, config} ->
        config

      {:error, reason} ->
        EventLogStore.append(
          :warning,
          "Retention cleanup config reload failed: #{inspect(reason)}",
          %{
            source: "retention",
            event: "retention_config_reload_failed",
            reason: inspect(reason)
          }
        )

        Store.get()
    end
  end

  defp tick_config(%{retention_cursor: cursor}) when is_integer(cursor) and cursor > 0 do
    {Store.get(), :store}
  end

  defp tick_config(_state) do
    {load_latest_config(), :reload}
  end

  defp timed(fun) when is_function(fun, 0) do
    started_at = System.monotonic_time()
    result = fun.()
    {result, elapsed_ms(started_at)}
  end

  defp elapsed_ms(started_at) do
    elapsed_ms(started_at, System.monotonic_time())
  end

  defp elapsed_ms(started_at, finished_at) do
    finished_at
    |> Kernel.-(started_at)
    |> System.convert_time_unit(:native, :millisecond)
  end

  defp monotonic_gap_ms(nil, _now), do: nil

  defp monotonic_gap_ms(previous, now) do
    now
    |> Kernel.-(previous)
    |> System.convert_time_unit(:native, :millisecond)
  end

  defp log_retention_tick(config, archive_report, preview_report, timelapse_report, timings) do
    Logger.info(fn ->
      [
        "retention cleanup completed",
        field(:total_ms, timings.total_ms),
        field(:config_ms, timings.config_ms),
        field(:config_source, timings.config_source),
        field(:archive_ms, timings.archive_ms),
        field(:previews_ms, timings.previews_ms),
        field(:timelapse_ms, timings.timelapse_ms),
        field(:start_gap_ms, timings.start_gap_ms),
        field(:finish_gap_ms, timings.finish_gap_ms),
        field(:cleanup_interval_minutes, config.cleanup_interval_minutes),
        field(:max_cameras_per_tick, timings.max_cameras_per_tick),
        field(:next_cleanup_delay_ms, timings.next_delay_ms),
        field(:catchup_count, timings.catchup_count),
        field(:catchup_reason, timings.catchup_reason),
        report_fields(:archive, archive_report),
        report_fields(:previews, preview_report),
        report_fields(:timelapse, timelapse_report)
      ]
    end)
  end

  defp retention_metrics(config, archive_report, preview_report, timelapse_report, timings) do
    %{
      status: "ok",
      cleanupIntervalMinutes: config.cleanup_interval_minutes,
      totalMs: timings.total_ms,
      configMs: timings.config_ms,
      configSource: Atom.to_string(timings.config_source),
      archiveMs: timings.archive_ms,
      previewsMs: timings.previews_ms,
      timelapseMs: timings.timelapse_ms,
      startGapMs: timings.start_gap_ms,
      finishGapMs: timings.finish_gap_ms,
      maxCamerasPerTick: timings.max_cameras_per_tick,
      nextCleanupDelayMs: timings.next_delay_ms,
      catchupCount: timings.catchup_count,
      catchupReason: timings.catchup_reason,
      archive: report_metrics(archive_report),
      previews: report_metrics(preview_report),
      timelapse: report_metrics(timelapse_report)
    }
  end

  defp report_metrics(report) when is_map(report) do
    %{
      mode: Map.get(report, :mode),
      cameras: Map.get(report, :cameras),
      skippedCameras: Map.get(report, :retention_skipped_cameras),
      volumePlacements: Map.get(report, :volume_placements),
      onlinePlacements: Map.get(report, :online_placements),
      pendingPlacements: Map.get(report, :pending_placements),
      deletedDirs: Map.get(report, :deleted_dirs),
      deletedFiles: Map.get(report, :deleted_files),
      deletedBytes: Map.get(report, :deleted_bytes),
      deletedHours: Map.get(report, :deleted_hours),
      deletedSegments: Map.get(report, :deleted_segments),
      changedHours: Map.get(report, :changed_hours),
      budgetExhausted: Map.get(report, :budget_exhausted),
      deletedBytesUnknownDirs: Map.get(report, :deleted_bytes_unknown_dirs),
      plannedDeleteSkips: Map.get(report, :planned_delete_skips, 0),
      indexWriteErrors: Map.get(report, :index_write_errors),
      catalogWriteErrors: Map.get(report, :catalog_write_errors),
      edquotErrors: Map.get(report, :edquot_errors),
      volumeHighUsage: Map.get(report, :volume_high_usage),
      volumeFull: Map.get(report, :volume_full),
      volumeMaxUsedPercent: Map.get(report, :volume_max_used_percent),
      totalCameras: Map.get(report, :total_cameras),
      cameraCursor: Map.get(report, :camera_cursor),
      processedCameras: Map.get(report, :processed_cameras),
      nextCameraCursor: Map.get(report, :next_camera_cursor),
      cursorComplete: Map.get(report, :cursor_complete),
      fileStatMs: Map.get(report, :file_stat_ms),
      fileStatCount: Map.get(report, :file_stat_count),
      fileStatSkippedCount: Map.get(report, :file_stat_skipped_count),
      fileRmMs: Map.get(report, :file_rm_ms),
      fileRmCount: Map.get(report, :file_rm_count),
      fileRmErrors: Map.get(report, :file_rm_errors),
      adjacentPreviewStatMs: Map.get(report, :adjacent_preview_stat_ms),
      adjacentPreviewStatCount: Map.get(report, :adjacent_preview_stat_count),
      adjacentPreviewRmMs: Map.get(report, :adjacent_preview_rm_ms),
      adjacentPreviewRmCount: Map.get(report, :adjacent_preview_rm_count),
      adjacentPreviewRmErrors: Map.get(report, :adjacent_preview_rm_errors),
      dirRmMs: Map.get(report, :dir_rm_ms),
      dirRmCount: Map.get(report, :dir_rm_count),
      hourDirLookupMs: Map.get(report, :hour_dir_lookup_ms, 0),
      hourDirLookupCount: Map.get(report, :hour_dir_lookup_count, 0),
      hourIndexLoadMs: Map.get(report, :hour_index_load_ms),
      hourIndexLoadCount: Map.get(report, :hour_index_load_count),
      hourIndexUpdateMs: Map.get(report, :hour_index_update_ms),
      hourIndexUpdateCount: Map.get(report, :hour_index_update_count),
      catalogFlushMs: Map.get(report, :catalog_flush_ms),
      catalogFlushCount: Map.get(report, :catalog_flush_count)
    }
  end

  defp report_metrics(_report), do: %{}

  defp report_fields(prefix, report) when is_map(report) do
    [
      field(:"#{prefix}_mode", Map.get(report, :mode)),
      field(:"#{prefix}_cameras", Map.get(report, :cameras)),
      field(:"#{prefix}_skipped_cameras", Map.get(report, :retention_skipped_cameras)),
      field(:"#{prefix}_volume_placements", Map.get(report, :volume_placements)),
      field(:"#{prefix}_online_placements", Map.get(report, :online_placements)),
      field(:"#{prefix}_pending_placements", Map.get(report, :pending_placements)),
      field(:"#{prefix}_deleted_dirs", Map.get(report, :deleted_dirs)),
      field(:"#{prefix}_deleted_files", Map.get(report, :deleted_files)),
      field(:"#{prefix}_deleted_bytes", Map.get(report, :deleted_bytes)),
      field(:"#{prefix}_deleted_hours", Map.get(report, :deleted_hours)),
      field(:"#{prefix}_deleted_segments", Map.get(report, :deleted_segments)),
      field(:"#{prefix}_changed_hours", Map.get(report, :changed_hours)),
      field(:"#{prefix}_budget_exhausted", Map.get(report, :budget_exhausted)),
      field(
        :"#{prefix}_deleted_bytes_unknown_dirs",
        Map.get(report, :deleted_bytes_unknown_dirs)
      ),
      field(:"#{prefix}_planned_delete_skips", Map.get(report, :planned_delete_skips, 0)),
      field(:"#{prefix}_index_write_errors", Map.get(report, :index_write_errors)),
      field(:"#{prefix}_catalog_write_errors", Map.get(report, :catalog_write_errors)),
      field(:"#{prefix}_edquot_errors", Map.get(report, :edquot_errors)),
      field(:"#{prefix}_volume_high_usage", Map.get(report, :volume_high_usage)),
      field(:"#{prefix}_volume_full", Map.get(report, :volume_full)),
      field(:"#{prefix}_volume_max_used_percent", Map.get(report, :volume_max_used_percent)),
      field(:"#{prefix}_total_cameras", Map.get(report, :total_cameras)),
      field(:"#{prefix}_camera_cursor", Map.get(report, :camera_cursor)),
      field(:"#{prefix}_processed_cameras", Map.get(report, :processed_cameras)),
      field(:"#{prefix}_next_camera_cursor", Map.get(report, :next_camera_cursor)),
      field(:"#{prefix}_cursor_complete", Map.get(report, :cursor_complete)),
      field(:"#{prefix}_file_stat_ms", Map.get(report, :file_stat_ms)),
      field(:"#{prefix}_file_stat_count", Map.get(report, :file_stat_count)),
      field(:"#{prefix}_file_stat_skipped_count", Map.get(report, :file_stat_skipped_count)),
      field(:"#{prefix}_file_rm_ms", Map.get(report, :file_rm_ms)),
      field(:"#{prefix}_file_rm_count", Map.get(report, :file_rm_count)),
      field(:"#{prefix}_file_rm_errors", Map.get(report, :file_rm_errors)),
      field(:"#{prefix}_adjacent_preview_stat_ms", Map.get(report, :adjacent_preview_stat_ms)),
      field(
        :"#{prefix}_adjacent_preview_stat_count",
        Map.get(report, :adjacent_preview_stat_count)
      ),
      field(:"#{prefix}_adjacent_preview_rm_ms", Map.get(report, :adjacent_preview_rm_ms)),
      field(:"#{prefix}_adjacent_preview_rm_count", Map.get(report, :adjacent_preview_rm_count)),
      field(
        :"#{prefix}_adjacent_preview_rm_errors",
        Map.get(report, :adjacent_preview_rm_errors)
      ),
      field(:"#{prefix}_dir_rm_ms", Map.get(report, :dir_rm_ms)),
      field(:"#{prefix}_dir_rm_count", Map.get(report, :dir_rm_count)),
      field(:"#{prefix}_hour_dir_lookup_ms", Map.get(report, :hour_dir_lookup_ms, 0)),
      field(:"#{prefix}_hour_dir_lookup_count", Map.get(report, :hour_dir_lookup_count, 0)),
      field(:"#{prefix}_hour_index_load_ms", Map.get(report, :hour_index_load_ms)),
      field(:"#{prefix}_hour_index_load_count", Map.get(report, :hour_index_load_count)),
      field(:"#{prefix}_hour_index_update_ms", Map.get(report, :hour_index_update_ms)),
      field(:"#{prefix}_hour_index_update_count", Map.get(report, :hour_index_update_count)),
      field(:"#{prefix}_catalog_flush_ms", Map.get(report, :catalog_flush_ms)),
      field(:"#{prefix}_catalog_flush_count", Map.get(report, :catalog_flush_count))
    ]
  end

  defp report_fields(_prefix, _report), do: []

  defp field(key, value), do: [" ", Atom.to_string(key), "=", format_value(value)]

  defp format_value(value) when is_atom(value), do: Atom.to_string(value)
  defp format_value(value) when is_integer(value), do: Integer.to_string(value)
  defp format_value(value) when is_float(value), do: :erlang.float_to_binary(value, decimals: 3)
  defp format_value(value), do: inspect(value)

  defp next_schedule(config, archive_report, state, total_ms) do
    interval_ms = cleanup_interval_ms(config.cleanup_interval_minutes)
    normal_delay_ms = max(interval_ms - total_ms, 1_000)
    catchup_count = Map.get(state, :catchup_count, 0)

    reasons =
      archive_report
      |> catchup_reasons(total_ms, interval_ms)
      |> maybe_reason(
        :delete_backlog,
        cursor_incomplete?(archive_report) and delete_backlog_pressure?()
      )

    catchup_delay_ms = catchup_delay_ms(reasons)

    cond do
      cursor_incomplete?(archive_report) ->
        cursor_delay_ms = cursor_catchup_delay_ms(reasons)

        {
          catchup_schedule_delay_ms(cursor_delay_ms, total_ms, reasons),
          state
          |> Map.put(:catchup_count, 0)
          |> Map.put(:retention_cursor, Map.get(archive_report, :next_camera_cursor, 0)),
          format_reasons(reasons)
        }

      delete_work_reason?(reasons) ->
        # A full cursor pass can legitimately delete only a few hundred MB on a
        # dense node. That is below the large "deleted_bytes" catch-up threshold,
        # but it still proves retention has expired work to keep draining. Do
        # not fall back to the multi-minute normal interval until a pass finds
        # no delete work at all.
        {catchup_schedule_delay_ms(catchup_delay_ms(reasons), total_ms, reasons),
         state
         |> Map.put(:catchup_count, 0)
         |> Map.put(:retention_cursor, 0), format_reasons(reasons)}

      reasons != [] and catchup_count < @max_consecutive_catchups ->
        {catchup_schedule_delay_ms(catchup_delay_ms, total_ms, reasons),
         state
         |> Map.put(:catchup_count, catchup_count + 1)
         |> Map.put(:retention_cursor, 0), format_reasons(reasons)}

      true ->
        {normal_delay_ms,
         state
         |> Map.put(:catchup_count, 0)
         |> Map.put(:retention_cursor, 0), format_reasons(reasons)}
    end
  end

  defp catchup_schedule_delay_ms(delay_ms, total_ms, reasons) do
    if :delete_backlog in reasons do
      delay_ms
    else
      # Pressure catch-up delays are intended as start-to-start pacing. Large
      # nodes can spend many seconds planning index mutations and delete work;
      # subtract that runtime so high-usage volumes are revisited on the
      # configured cadence instead of drifting by one cleanup duration per tick.
      max(delay_ms - max(total_ms, 0), 1_000)
    end
  end

  defp catchup_reasons(report, total_ms, interval_ms) when is_map(report) do
    []
    |> maybe_reason(:cursor, cursor_incomplete?(report))
    |> maybe_reason(:budget, Map.get(report, :budget_exhausted, 0) > 0)
    |> maybe_reason(:delete_work, delete_work_planned?(report))
    |> maybe_reason(
      :deleted_bytes,
      Map.get(report, :deleted_bytes, 0) >= @catchup_deleted_bytes_threshold
    )
    |> maybe_reason(:overrun, total_ms >= interval_ms)
    |> maybe_reason(:edquot, Map.get(report, :edquot_errors, 0) > 0)
    |> maybe_reason(:volume_full, Map.get(report, :volume_full, 0) > 0)
    |> maybe_reason(:volume_high_usage, Map.get(report, :volume_high_usage, 0) > 0)
    |> Enum.reverse()
  end

  defp catchup_reasons(_report, total_ms, interval_ms) do
    []
    |> maybe_reason(:overrun, total_ms >= interval_ms)
    |> Enum.reverse()
  end

  defp maybe_reason(reasons, reason, true), do: [reason | reasons]
  defp maybe_reason(reasons, _reason, _condition), do: reasons

  defp delete_work_planned?(report) when is_map(report) do
    Enum.any?(
      [
        :deleted_bytes,
        :deleted_bytes_unknown_dirs,
        :deleted_files,
        :deleted_dirs,
        :deleted_hours,
        :deleted_segments
      ],
      fn key ->
        case Map.get(report, key, 0) do
          value when is_integer(value) -> value > 0
          value when is_float(value) -> value > 0
          _other -> false
        end
      end
    )
  end

  defp delete_work_planned?(_report), do: false

  defp delete_work_reason?(reasons) when is_list(reasons), do: :delete_work in reasons
  defp delete_work_reason?(_reasons), do: false

  defp cursor_incomplete?(report) when is_map(report),
    do: Map.get(report, :cursor_complete, 1) != 1

  defp cursor_incomplete?(_report), do: false

  defp format_reasons([]), do: "normal"
  defp format_reasons(reasons), do: reasons |> Enum.map(&Atom.to_string/1) |> Enum.join(",")

  defp cleanup_opts(state) do
    [
      camera_cursor: Map.get(state, :retention_cursor, 0),
      max_cameras: max_cameras_per_tick(),
      retention_delete_mode: :async,
      retention_index_flush_mode: :async
    ]
  end

  defp timelapse_cleanup_opts(opts) do
    opts
    |> Keyword.drop([:camera_cursor, :max_cameras])
    |> Keyword.put(:delete_mode, :async)
    |> Keyword.put(:max_hours_per_volume, timelapse_max_hours_per_volume())
  end

  defp timelapse_max_hours_per_volume do
    case configured_int(
           :retention_timelapse_max_hours_per_volume,
           @default_timelapse_max_hours_per_volume
         ) do
      value when is_integer(value) and value > 0 -> value
      _other -> @default_timelapse_max_hours_per_volume
    end
  end

  defp catchup_delay_ms(reasons) do
    delay_ms =
      case configured_int(:retention_catchup_delay_ms, @default_catchup_delay_ms) do
        value when is_integer(value) and value > 0 -> value
        _other -> @default_catchup_delay_ms
      end

    if urgent_catchup?(reasons) do
      min(delay_ms, @urgent_catchup_delay_ms)
    else
      delay_ms
    end
  end

  defp cursor_catchup_delay_ms(reasons) do
    delay_ms =
      case configured_int(:retention_cursor_catchup_delay_ms, @default_cursor_catchup_delay_ms) do
        value when is_integer(value) and value > 0 -> value
        _other -> @default_cursor_catchup_delay_ms
      end

    cond do
      :delete_backlog in reasons ->
        delete_backlog_cursor_catchup_delay_ms()

      urgent_catchup?(reasons) ->
        min(delay_ms, @urgent_cursor_catchup_delay_ms)

      true ->
        cursor_pacing_delay_ms(reasons, delay_ms)
    end
  end

  defp cursor_pacing_delay_ms(reasons, delay_ms) do
    Enum.reduce(reasons, delay_ms, fn
      :budget, acc ->
        # Budget exhaustion is a positive signal that the planner stopped with
        # known work still available. If DeleteQueue is not under backlog
        # pressure, schedule the next planning slice promptly instead of waiting
        # for the ordinary cursor cadence.
        min(acc, budget_cursor_catchup_delay_ms())

      :delete_work, acc ->
        # The cleaner can also stop because max_cameras_per_tick ended the
        # current slice before budget_exhausted is set. Finding delete work in
        # such a partial cursor pass is enough signal to continue promptly.
        min(acc, budget_cursor_catchup_delay_ms())

      :volume_high_usage, acc ->
        # High usage means "speed up before write-stop", not "scan continuously".
        # Keep EDQUOT/full disks on the emergency cadence, but pace high-usage
        # cursor passes so the async delete queue can drain instead of growing
        # a large in-memory task backlog.
        min(acc, volume_pressure_cursor_catchup_delay_ms())

      _reason, acc ->
        acc
    end)
  end

  if Code.ensure_loaded?(Mix) and function_exported?(Mix, :env, 0) and Mix.env() == :test do
    def cursor_catchup_delay_ms_for_test(reasons), do: cursor_catchup_delay_ms(reasons)

    def catchup_schedule_delay_ms_for_test(delay_ms, total_ms, reasons),
      do: catchup_schedule_delay_ms(delay_ms, total_ms, reasons)

    def next_schedule_for_test(config, archive_report, state, total_ms),
      do: next_schedule(config, archive_report, state, total_ms)

    def delete_backlog_pressure_from_stats_for_test(stats),
      do: delete_backlog_pressure_from_stats?(stats, %{})

    def delete_backlog_pressure_from_stats_for_test(stats, last_metrics),
      do: delete_backlog_pressure_from_stats?(stats, %{last_metrics: last_metrics})

    def startup_delay_ms_for_test, do: startup_delay_ms()
  end

  defp delete_backlog_pressure? do
    case delete_backlog_status(500, %{}) do
      {:pressure, _stats} -> true
      :ok -> false
    end
  end

  defp delete_backlog_status(timeout, state) do
    stats = DeleteQueue.stats(timeout)

    if delete_backlog_pressure_from_stats?(stats, state) do
      {:pressure, stats}
    else
      :ok
    end
  end

  defp delete_backlog_pressure_from_stats?(%{pending: value} = stats, state)
       when is_integer(value) do
    effective_pending = effective_delete_backlog_pending(stats)
    unknown_dirs = delete_backlog_unknown_dir_pending(stats)

    cond do
      effective_pending >= delete_backlog_hard_pause_pending() ->
        true

      stale_delete_backlog_snapshot?(stats) and not active_delete_backlog_snapshot?(stats) ->
        # Stale stats are useful as a hard-pressure circuit breaker, and a
        # stale snapshot with active delete workers still means DeleteQueue is
        # busy. But an idle stale snapshot is not reliable enough to extend the
        # normal backlog hysteresis: on a busy node DeleteQueue can drain a
        # 10k-task burst in seconds while the cached snapshot still reports
        # that old burst and a stats timeout. Trusting that idle stale backlog
        # inserts a false planner pause even though the real queue is empty.
        false

      delete_backlog_hysteresis_active?(state) ->
        # Once retention entered backlog protection, keep the planner paused
        # until real physical work has drained to the resume threshold. Unknown
        # directory tasks are mostly stale-index reconciliation: they perform a
        # cheap existence check, feed a tombstone to IndexMutationQueue, and may
        # not free bytes. Counting them as full backlog made old archives spend
        # minutes paused while no useful delete pressure was being reduced. At
        # the same time, a very large unknown-dir tail is still planner work: if
        # we already entered backlog mode, hold it until that index-repair tail
        # has drained to its own resume threshold.
        cond do
          unknown_dirs > delete_unknown_dir_backlog_resume_pending() ->
            true

          idle_delete_backlog_snapshot?(stats) and
              effective_pending < delete_backlog_pause_pending() ->
            # Dense nodes with old/stale indexes can build a backlog of
            # already-missing hour directories. DeleteQueue drains those in
            # bounded batches, so between drain timers it reports pending work
            # but no active physical deletion. Holding the planner until the
            # much lower resume threshold starves retention even though ingest
            # is no longer being protected from rm -rf load.
            false

          true ->
            effective_pending > delete_backlog_resume_pending()
        end

      effective_pending >= delete_backlog_pause_pending() ->
        true

      unknown_dirs >= delete_unknown_dir_backlog_pause_pending() ->
        true

      true ->
        false
    end
  end

  defp delete_backlog_pressure_from_stats?(%{error: _reason}, _state), do: false

  defp delete_backlog_pressure_from_stats?(_stats, _state), do: false

  defp effective_delete_backlog_pending(%{pending: pending} = stats)
       when is_integer(pending) do
    unknown_dirs =
      case Map.get(stats, :queuedUnknownDirs) do
        value when is_integer(value) and value > 0 -> value
        _other -> 0
      end

    max(pending - unknown_dirs, 0)
  end

  defp effective_delete_backlog_pending(_stats), do: 0

  defp delete_backlog_unknown_dir_pending(stats) when is_map(stats) do
    case Map.get(stats, :queuedUnknownDirs) do
      value when is_integer(value) and value > 0 -> value
      _other -> 0
    end
  end

  defp delete_backlog_unknown_dir_pending(_stats), do: 0

  defp stale_delete_backlog_snapshot?(%{stale: true}), do: true
  defp stale_delete_backlog_snapshot?(_stats), do: false

  defp active_delete_backlog_snapshot?(stats) when is_map(stats) do
    active_deletes = Map.get(stats, :activeDeletes)
    active_tasks = Map.get(stats, :activeDeleteTasks)

    (is_integer(active_deletes) and active_deletes > 0) or
      (is_integer(active_tasks) and active_tasks > 0)
  end

  defp active_delete_backlog_snapshot?(_stats), do: false

  defp idle_delete_backlog_snapshot?(%{stale: true}), do: false

  defp idle_delete_backlog_snapshot?(stats) when is_map(stats) do
    case {Map.fetch(stats, :activeDeletes), Map.fetch(stats, :activeDeleteTasks)} do
      {{:ok, 0}, {:ok, 0}} -> true
      _other -> false
    end
  end

  defp idle_delete_backlog_snapshot?(_stats), do: false

  defp delete_backlog_hysteresis_active?(%{last_metrics: metrics}) when is_map(metrics) do
    delete_backlog_metric?(Map.get(metrics, :reason)) or
      delete_backlog_metric?(Map.get(metrics, :catchupReason))
  end

  defp delete_backlog_hysteresis_active?(metrics) when is_map(metrics) do
    delete_backlog_metric?(Map.get(metrics, :reason)) or
      delete_backlog_metric?(Map.get(metrics, :catchupReason))
  end

  defp delete_backlog_hysteresis_active?(_state), do: false

  defp delete_backlog_metric?("delete_backlog"), do: true

  defp delete_backlog_metric?(value) when is_binary(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.any?(&(&1 == "delete_backlog"))
  end

  defp delete_backlog_metric?(_value), do: false

  defp delete_backlog_pause_pending do
    case configured_int(
           :retention_delete_backlog_pause_pending,
           @default_delete_backlog_pause_pending
         ) do
      value when is_integer(value) and value > 0 -> value
      _other -> @default_delete_backlog_pause_pending
    end
  end

  defp delete_backlog_resume_pending do
    high = delete_backlog_pause_pending()

    value =
      case configured_int(
             :retention_delete_backlog_resume_pending,
             @default_delete_backlog_resume_pending
           ) do
        value when is_integer(value) and value > 0 -> value
        _other -> @default_delete_backlog_resume_pending
      end

    min(value, max(high - 1, 1))
  end

  defp delete_backlog_hard_pause_pending do
    pause = delete_backlog_pause_pending()

    case configured_int(
           :retention_delete_backlog_hard_pause_pending,
           @default_delete_backlog_hard_pause_pending
         ) do
      value when is_integer(value) and value > 0 -> max(value, pause)
      _other -> max(@default_delete_backlog_hard_pause_pending, pause)
    end
  end

  defp delete_unknown_dir_backlog_pause_pending do
    case configured_int(
           :retention_delete_unknown_dir_backlog_pause_pending,
           @default_delete_unknown_dir_backlog_pause_pending
         ) do
      value when is_integer(value) and value > 0 ->
        value

      _other ->
        @default_delete_unknown_dir_backlog_pause_pending
    end
  end

  defp delete_unknown_dir_backlog_resume_pending do
    high = delete_unknown_dir_backlog_pause_pending()

    value =
      case configured_int(
             :retention_delete_unknown_dir_backlog_resume_pending,
             @default_delete_unknown_dir_backlog_resume_pending
           ) do
        value when is_integer(value) and value > 0 ->
          value

        _other ->
          @default_delete_unknown_dir_backlog_resume_pending
      end

    min(value, max(high - 1, 1))
  end

  defp delete_backlog_cursor_catchup_delay_ms do
    case configured_int(
           :retention_delete_backlog_cursor_catchup_delay_ms,
           @default_delete_backlog_cursor_catchup_delay_ms
         ) do
      value when is_integer(value) and value > 0 -> value
      _other -> @default_delete_backlog_cursor_catchup_delay_ms
    end
  end

  defp budget_cursor_catchup_delay_ms do
    case configured_int(
           :retention_budget_cursor_catchup_delay_ms,
           @default_budget_cursor_catchup_delay_ms
         ) do
      value when is_integer(value) and value > 0 -> value
      _other -> @default_budget_cursor_catchup_delay_ms
    end
  end

  defp volume_pressure_cursor_catchup_delay_ms do
    case configured_int(
           :retention_volume_pressure_cursor_catchup_delay_ms,
           @default_volume_pressure_cursor_catchup_delay_ms
         ) do
      value when is_integer(value) and value > 0 -> value
      _other -> @default_volume_pressure_cursor_catchup_delay_ms
    end
  end

  defp urgent_catchup?(reasons) when is_list(reasons) do
    Enum.any?(reasons, &(&1 in [:edquot, :volume_full]))
  end

  defp urgent_catchup?(_reasons), do: false

  defp max_cameras_per_tick do
    case configured_int(:retention_max_cameras_per_tick, @default_max_cameras_per_tick) do
      value when is_integer(value) and value > 0 -> value
      _other -> @default_max_cameras_per_tick
    end
  end

  defp startup_delay_ms do
    case configured_int(:retention_startup_delay_ms, @default_startup_delay_ms) do
      value when is_integer(value) and value >= 0 -> value
      _other -> @default_startup_delay_ms
    end
  end

  defp configured_int(env_key, default) do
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
  end

  defp cleanup_interval_ms(interval_minutes)
       when is_integer(interval_minutes) and interval_minutes > 0 do
    interval_minutes * 60 * 1_000
  end

  defp cleanup_interval_ms(_interval_minutes), do: 5 * 60 * 1_000

  defp schedule_tick_ms(delay_ms) when is_integer(delay_ms) and delay_ms >= 0 do
    Process.send_after(self(), :tick, delay_ms)
  end
end
