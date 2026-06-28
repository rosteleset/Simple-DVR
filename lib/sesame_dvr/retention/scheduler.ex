defmodule SesameDvr.Retention.Scheduler do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Loader
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Archive.Orphans, as: ArchiveOrphans
  alias SesameDvr.Retention.CatalogWarmup
  alias SesameDvr.Retention.Cleaner
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Timelapse.Generator, as: TimelapseGenerator

  @default_catchup_delay_ms 5_000
  @default_cursor_catchup_delay_ms 5_000
  @default_startup_delay_ms 10_000
  @urgent_catchup_delay_ms 1_000
  @urgent_cursor_catchup_delay_ms 5_000
  @default_volume_pressure_cursor_catchup_delay_ms 30_000
  @startup_warmup_wait_ms 1_000
  @max_consecutive_catchups 3
  @catchup_deleted_bytes_threshold 10 * 1024 * 1024 * 1024
  # The cleaner still processes cameras sequentially, but a larger slice keeps
  # one full cursor pass from stretching across minutes on 900-stream nodes with
  # sub-hour retention. Physical deletes remain paced by DeleteQueue.
  @default_max_cameras_per_tick 25
  # Timelapse cleanup can otherwise scan every raw/chunk hour for every
  # timelapse camera on each retention tick. Bound production cleanup per
  # volume and let DeleteQueue perform physical deletes off the planner path.
  @default_timelapse_max_hours_per_volume 16
  # Archive retention can enter 1s catch-up loops under pressure. Timelapse
  # retention is much smaller and must not be re-planned on every archive tick.
  @default_timelapse_cleanup_interval_ms 300_000
  @default_legacy_preview_root_cleanup_enabled false
  @default_delete_backlog_pause_pending 200
  @default_delete_backlog_resume_pending 50
  @default_delete_backlog_hard_pause_pending 250_000
  @default_delete_backlog_cursor_catchup_delay_ms 30_000
  @backlog_pause_log_interval_ms 30_000
  @slow_tick_log_threshold_ms 10_000
  @slow_gap_log_threshold_ms 10_000
  @startup_random_cursor :startup_random

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def metrics(timeout \\ 50) do
    GenServer.call(__MODULE__, :metrics, timeout)
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def update_runtime(updates, timeout \\ 2_000) when is_map(updates) do
    GenServer.call(__MODULE__, {:update_runtime, updates}, timeout)
  catch
    :exit, reason -> {:error, reason}
  end

  def request_orphan_cleanup(timeout \\ 2_000) do
    GenServer.call(__MODULE__, :request_orphan_cleanup, timeout)
  catch
    :exit, reason -> {:error, reason}
  end

  @impl true
  def init(_state) do
    # Cleanup runs in short-lived Task processes so dashboard metrics stay
    # responsive during metadata I/O. The retention catalog ETS cache must be
    # owned by this long-lived scheduler; otherwise every task destroys the
    # cache on exit and the next tick rereads VolumeIndex/CameraIndex files.
    Cleaner.ensure_retention_catalog_cache!()

    enabled = initial_enabled?()

    state = %{
      enabled: enabled,
      timer_ref: nil,
      catchup_count: 0,
      retention_cursor: @startup_random_cursor,
      orphan_cleanup_requested: false,
      last_timelapse_cleanup_mono: nil,
      last_started_mono: nil,
      last_finished_mono: nil,
      last_metrics: %{status: "pending"}
    }

    state =
      if enabled do
        schedule_tick_ms(state, initial_startup_delay_ms())
      else
        put_disabled_metrics(state)
      end

    {:ok, state}
  end

  @impl true
  def handle_call(:metrics, _from, state) do
    {:reply, current_metrics(state), state}
  end

  def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
    enabled = Map.get(updates, :enabled, state.enabled) == true

    state =
      state
      |> Map.put(:enabled, enabled)
      |> apply_enabled_change(enabled)
      |> Map.put(:last_metrics, runtime_enabled_metrics(state, enabled))

    {:reply, :ok, state}
  end

  def handle_call(:request_orphan_cleanup, _from, state) do
    state =
      state
      |> Map.put(:orphan_cleanup_requested, true)
      |> schedule_requested_orphan_cleanup()

    {:reply, :ok, state}
  end

  @impl true
  def handle_info(:tick, %{running_ref: ref} = state) when is_reference(ref) do
    {:noreply, %{state | timer_ref: nil}}
  end

  def handle_info(:tick, %{enabled: false} = state) do
    {:noreply, state |> Map.put(:timer_ref, nil) |> put_disabled_metrics()}
  end

  def handle_info(:tick, state) do
    state = %{state | timer_ref: nil}

    if CatalogWarmup.waiting_for_planner?() do
      {:noreply,
       state
       |> Map.put(:last_metrics, %{
         status: "waiting_catalog_warmup",
         enabled: true,
         nextCleanupDelayMs: @startup_warmup_wait_ms
       })
       |> schedule_tick_ms(@startup_warmup_wait_ms)}
    else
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

          state =
            state
            |> Map.put(:last_metrics, %{status: "error", error: inspect(reason), enabled: true})
            |> Map.delete(:running_ref)
            |> Map.delete(:running_pid)
            |> Map.delete(:running_started_mono)
            |> schedule_tick_ms(@default_catchup_delay_ms)

          {:noreply, state}
      end
    end
  end

  @impl true
  def handle_info({ref, {:ok, next_delay_ms, next_state, metrics}}, %{running_ref: ref} = state) do
    Process.demonitor(ref, [:flush])

    state =
      next_state
      |> Map.put(:enabled, Map.get(state, :enabled, true))
      |> Map.put(:last_metrics, Map.put(metrics, :enabled, Map.get(state, :enabled, true)))
      |> Map.delete(:running_ref)
      |> Map.delete(:running_pid)
      |> Map.delete(:running_started_mono)

    state =
      if state.enabled do
        schedule_tick_ms(state, next_delay_ms)
      else
        put_disabled_metrics(state)
      end

    {:noreply, state}
  end

  def handle_info({ref, {:ok, _next_delay_ms, _next_state, _metrics}}, state)
      when is_reference(ref) do
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{running_ref: ref} = state) do
    Logger.warning("retention cleanup task failed reason=#{inspect(reason)}")

    state =
      state
      |> Map.put(:last_metrics, %{status: "error", error: inspect(reason), enabled: state.enabled})
      |> Map.delete(:running_ref)
      |> Map.delete(:running_pid)
      |> Map.delete(:running_started_mono)

    state =
      if state.enabled do
        schedule_tick_ms(state, @default_catchup_delay_ms)
      else
        put_disabled_metrics(state)
      end

    {:noreply, state}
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
      |> maybe_mark_metrics_running()
      |> Map.put(:enabled, Map.get(state, :enabled, true))

    case Map.get(state, :running_started_mono) do
      started_at when is_integer(started_at) ->
        Map.put(metrics, :runningMs, elapsed_ms(started_at))

      _other ->
        metrics
    end
  end

  defp current_metrics(state) do
    state
    |> Map.get(:last_metrics, %{status: "pending"})
    |> Map.put_new(:enabled, Map.get(state, :enabled, true))
  end

  defp apply_enabled_change(state, false) do
    cancel_timer(state)
  end

  defp apply_enabled_change(%{enabled: true, running_ref: ref} = state, true)
       when is_reference(ref),
       do: state

  defp apply_enabled_change(%{enabled: true} = state, true) do
    if is_nil(Map.get(state, :timer_ref)) do
      schedule_tick_ms(state, 0)
    else
      state
    end
  end

  defp schedule_requested_orphan_cleanup(%{enabled: false} = state), do: state

  defp schedule_requested_orphan_cleanup(%{running_ref: ref} = state) when is_reference(ref),
    do: state

  defp schedule_requested_orphan_cleanup(state), do: schedule_tick_ms(state, 0)

  defp runtime_enabled_metrics(state, true) do
    metrics = Map.get(state, :last_metrics, %{status: "pending"})

    if Map.get(metrics, :status) == "disabled" do
      %{status: "pending", enabled: true}
    else
      Map.put(metrics, :enabled, true)
    end
  end

  defp runtime_enabled_metrics(state, false) do
    state
    |> Map.get(:last_metrics, %{status: "pending"})
    |> Map.merge(%{status: "disabled", enabled: false, nextCleanupDelayMs: nil})
  end

  defp put_disabled_metrics(state) do
    Map.put(state, :last_metrics, runtime_enabled_metrics(state, false))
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
         now_ms,
         state,
         started_at,
         start_gap_ms,
         finish_gap_ms
       ) do
    {cleanup_opts, state} = cleanup_opts(latest_config, state)
    max_cameras = Keyword.get(cleanup_opts, :max_cameras, 0)

    {orphan_report, orphans_ms} =
      if Map.get(state, :orphan_cleanup_requested, false) do
        timed(fn -> ArchiveOrphans.plan_delete_slice(latest_config, max_cameras: max_cameras) end)
      else
        {skipped_orphan_report(latest_config, "not_requested"), 0}
      end

    orphan_processed_cameras = Map.get(orphan_report, :processed_cameras, 0)
    archive_max_cameras = max(max_cameras - orphan_processed_cameras, 0)
    archive_cleanup_opts = Keyword.put(cleanup_opts, :max_cameras, archive_max_cameras)

    {archive_report, archive_ms} =
      if archive_max_cameras > 0 do
        timed(fn -> Cleaner.cleanup_with_report(latest_config, now_ms, archive_cleanup_opts) end)
      else
        {skipped_archive_report(latest_config, cleanup_opts, "orphan_cleanup"), 0}
      end

    {preview_report, previews_ms} =
      if legacy_preview_root_cleanup_enabled?() do
        timed(fn ->
          Cleaner.cleanup_previews_with_report(
            Config.previews_root(latest_config),
            archive_retention_cameras(latest_config.cameras),
            now_ms,
            cleanup_opts
          )
        end)
      else
        {skipped_preview_report(latest_config, cleanup_opts, "legacy_preview_root_disabled"), 0}
      end

    {timelapse_report, timelapse_ms, timelapse_cleanup_mono} =
      if timelapse_cleanup_due?(state, started_at) do
        {report, elapsed_ms} =
          timed(fn ->
            TimelapseGenerator.cleanup_with_report(
              latest_config,
              now_ms,
              timelapse_cleanup_opts(cleanup_opts)
            )
          end)

        {report, elapsed_ms, System.monotonic_time()}
      else
        {skipped_timelapse_report(latest_config, "interval"), 0,
         Map.get(state, :last_timelapse_cleanup_mono)}
      end

    finished_at = System.monotonic_time()
    total_ms = elapsed_ms(started_at, finished_at)
    archive_report = maybe_apply_startup_cursor_wrap(archive_report, state)
    preview_report = maybe_apply_startup_cursor_wrap(preview_report, state)

    {next_delay_ms, next_state, catchup_reason} =
      next_schedule(latest_config, archive_report, state, total_ms)

    {next_delay_ms, next_state, catchup_reason} =
      maybe_schedule_orphan_catchup(
        orphan_report,
        next_delay_ms,
        next_state,
        catchup_reason,
        total_ms
      )

    next_state =
      next_state
      |> maybe_put_last_timelapse_cleanup_mono(timelapse_cleanup_mono)
      |> Map.delete(:last_backlog_pause_log_mono)
      |> Map.delete(:backlog_pause_log_suppressed)
      |> Map.put(:last_started_mono, started_at)
      |> Map.put(:last_finished_mono, finished_at)

    timings = %{
      total_ms: total_ms,
      config_ms: config_ms,
      config_source: config_source,
      orphans_ms: orphans_ms,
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

    log_retention_tick(
      latest_config,
      orphan_report,
      archive_report,
      preview_report,
      timelapse_report,
      timings
    )

    next_state =
      Map.put(
        next_state,
        :last_metrics,
        retention_metrics(
          latest_config,
          orphan_report,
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

    {log_pause?, suppressed_logs, state} = mark_backlog_pause_log(state, finished_at)

    if log_pause? do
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
          field(:delete_queue_error, Map.get(delete_queue_stats, :error)),
          field(:suppressed_pause_logs, suppressed_logs)
        ]
      end)
    end

    metrics =
      %{
        status: "paused",
        reason: "delete_backlog",
        cleanupIntervalMinutes: latest_config.cleanup_interval_minutes,
        totalMs: total_ms,
        configMs: config_ms,
        configSource: Atom.to_string(config_source),
        archiveMs: 0,
        orphansMs: 0,
        previewsMs: 0,
        timelapseMs: 0,
        startGapMs: start_gap_ms,
        finishGapMs: finish_gap_ms,
        maxCamerasPerTick: 0,
        nextCleanupDelayMs: next_delay_ms,
        catchupCount: 0,
        catchupReason: "delete_backlog",
        deleteBacklog: delete_queue_stats,
        orphans: %{},
        archive: %{},
        previews: %{},
        timelapse: %{}
      }
      |> carry_deferred_work_metrics(state)

    next_state =
      state
      |> Map.put(:catchup_count, 0)
      |> Map.put(:last_started_mono, started_at)
      |> Map.put(:last_finished_mono, finished_at)
      |> Map.put(:last_metrics, metrics)

    {:ok, next_delay_ms, next_state, metrics}
  end

  defp maybe_mark_metrics_running(metrics) when is_map(metrics) do
    if delete_backlog_metric?(Map.get(metrics, :reason)) do
      # A delete-backlog tick only rechecks whether the deferred cursor slice may
      # resume. Keep the externally visible state paused so Dashboard does not
      # present this lightweight retry as a new planner work cycle.
      Map.put(metrics, :running, true)
    else
      Map.put(metrics, :status, "running")
    end
  end

  defp maybe_mark_metrics_running(metrics), do: metrics

  defp carry_deferred_work_metrics(metrics, state) do
    previous = Map.get(state, :last_metrics, %{})

    Enum.reduce([:orphans, :archive, :previews, :timelapse], metrics, fn key, acc ->
      case Map.get(previous, key) do
        value when is_map(value) and map_size(value) > 0 ->
          Map.put(acc, key, value)

        _other ->
          acc
      end
    end)
  end

  defp mark_backlog_pause_log(state, now_mono) do
    suppressed = Map.get(state, :backlog_pause_log_suppressed, 0)

    case Map.get(state, :last_backlog_pause_log_mono) do
      last_mono when is_integer(last_mono) ->
        if elapsed_ms(last_mono, now_mono) >= @backlog_pause_log_interval_ms do
          {true, suppressed,
           state
           |> Map.put(:last_backlog_pause_log_mono, now_mono)
           |> Map.put(:backlog_pause_log_suppressed, 0)}
        else
          {false, suppressed, Map.put(state, :backlog_pause_log_suppressed, suppressed + 1)}
        end

      _other ->
        {true, 0,
         state
         |> Map.put(:last_backlog_pause_log_mono, now_mono)
         |> Map.put(:backlog_pause_log_suppressed, 0)}
    end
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

  defp tick_config(%{orphan_cleanup_requested: true}) do
    {Store.get(), :store}
  end

  defp tick_config(%{retention_cursor: cursor}) when is_integer(cursor) and cursor > 0 do
    {Store.get(), :store}
  end

  defp tick_config(%{retention_cursor_wrap_to: cursor}) when is_integer(cursor) and cursor > 0 do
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

  defp log_retention_tick(
         config,
         orphan_report,
         archive_report,
         preview_report,
         timelapse_report,
         timings
       ) do
    reports = [
      orphans: orphan_report,
      archive: archive_report,
      previews: preview_report,
      timelapse: timelapse_report
    ]

    Logger.info(fn ->
      [
        "retention cleanup completed",
        compact_tick_fields(config, timings, reports)
      ]
    end)

    Logger.debug(fn ->
      [
        "retention cleanup details",
        common_tick_fields(config, timings),
        detailed_report_fields(reports)
      ]
    end)

    if retention_tick_anomaly?(reports, timings) do
      Logger.warning(fn ->
        [
          "retention cleanup anomaly",
          field(:reasons, retention_tick_anomaly_reasons(reports, timings)),
          common_tick_fields(config, timings),
          detailed_report_fields(reports)
        ]
      end)
    end
  end

  defp common_tick_fields(config, timings) do
    [
      field(:total_ms, timings.total_ms),
      field(:config_ms, timings.config_ms),
      field(:config_source, timings.config_source),
      field(:orphans_ms, timings.orphans_ms),
      field(:archive_ms, timings.archive_ms),
      field(:previews_ms, timings.previews_ms),
      field(:timelapse_ms, timings.timelapse_ms),
      field(:start_gap_ms, timings.start_gap_ms),
      field(:finish_gap_ms, timings.finish_gap_ms),
      field(:cleanup_interval_minutes, config.cleanup_interval_minutes),
      field(:max_cameras_per_tick, timings.max_cameras_per_tick),
      field(:next_cleanup_delay_ms, timings.next_delay_ms),
      field(:catchup_count, timings.catchup_count),
      field(:catchup_reason, timings.catchup_reason)
    ]
  end

  defp compact_tick_fields(config, timings, reports) do
    [
      field(:total_ms, timings.total_ms),
      field(:archive_ms, timings.archive_ms),
      field(:previews_ms, timings.previews_ms),
      field(:timelapse_ms, timings.timelapse_ms),
      field(:finish_gap_ms, timings.finish_gap_ms),
      field(:next_cleanup_delay_ms, timings.next_delay_ms),
      field(:catchup_count, timings.catchup_count),
      field(:catchup_reason, timings.catchup_reason),
      field(:cleanup_interval_minutes, config.cleanup_interval_minutes),
      field(:max_cameras_per_tick, timings.max_cameras_per_tick),
      field(:deleted_bytes, report_sum(reports, :deleted_bytes)),
      field(:deleted_dirs, report_sum(reports, :deleted_dirs)),
      field(:deleted_files, report_sum(reports, :deleted_files)),
      field(:changed_hours, report_sum(reports, :changed_hours)),
      field(:budget_exhausted, report_any?(reports, :budget_exhausted)),
      field(:errors, report_error_count(reports)),
      field(:volume_full, report_sum(reports, :volume_full)),
      field(:cleanup_skip_anomalies, report_skip_anomaly_count(reports))
    ]
  end

  defp detailed_report_fields(reports) do
    Enum.flat_map(reports, fn {prefix, report} -> report_fields(prefix, report) end)
  end

  defp retention_tick_anomaly?(reports, timings) do
    retention_tick_anomaly_reasons(reports, timings) != []
  end

  defp retention_tick_anomaly_reasons(reports, timings) do
    []
    |> maybe_log_reason(:report_errors, report_error_count(reports) > 0)
    |> maybe_log_reason(:edquot_errors, report_sum(reports, :edquot_errors) > 0)
    |> maybe_log_reason(:volume_full, report_sum(reports, :volume_full) > 0)
    |> maybe_log_reason(:cleanup_skipped, report_skip_anomaly_count(reports) > 0)
    |> maybe_log_reason(:slow_tick, integer_over?(timings.total_ms, @slow_tick_log_threshold_ms))
    |> maybe_log_reason(
      :slow_finish_gap,
      integer_over?(timings.finish_gap_ms, @slow_gap_log_threshold_ms)
    )
    |> Enum.reverse()
  end

  defp maybe_log_reason(reasons, reason, true), do: [reason | reasons]
  defp maybe_log_reason(reasons, _reason, _false), do: reasons

  defp report_sum(reports, key) do
    Enum.reduce(reports, 0, fn {_prefix, report}, total ->
      total + positive_integer(Map.get(report || %{}, key))
    end)
  end

  defp report_any?(reports, key) do
    Enum.any?(reports, fn {_prefix, report} -> truthy?(Map.get(report || %{}, key)) end)
  end

  defp report_skip_anomaly_count(reports) do
    Enum.count(reports, fn {_prefix, report} -> report_skip_anomaly?(report || %{}) end)
  end

  defp report_skip_anomaly?(report) do
    truthy?(Map.get(report, :cleanup_skipped)) and
      not benign_cleanup_skip_reason?(Map.get(report, :skip_reason))
  end

  defp benign_cleanup_skip_reason?(reason)
       when reason in ["not_requested", "interval", "legacy_preview_root_disabled"],
       do: true

  defp benign_cleanup_skip_reason?(:not_requested), do: true
  defp benign_cleanup_skip_reason?(:interval), do: true
  defp benign_cleanup_skip_reason?(:legacy_preview_root_disabled), do: true
  defp benign_cleanup_skip_reason?(_reason), do: false

  defp report_error_count(reports) do
    Enum.reduce(reports, 0, fn {_prefix, report}, total ->
      total +
        report_error_sum(report || %{}, [
          :index_write_errors,
          :catalog_write_errors,
          :edquot_errors,
          :file_rm_errors,
          :adjacent_preview_rm_errors,
          :hour_index_update_errors,
          :catalog_flush_errors
        ])
    end)
  end

  defp report_error_sum(report, keys) do
    Enum.reduce(keys, 0, fn key, total ->
      total + positive_integer(Map.get(report, key))
    end)
  end

  defp positive_integer(value) when is_integer(value) and value > 0, do: value
  defp positive_integer(_value), do: 0

  defp truthy?(true), do: true
  defp truthy?(value) when is_integer(value), do: value > 0
  defp truthy?(value) when is_binary(value), do: value != ""
  defp truthy?(_value), do: false

  defp integer_over?(value, threshold) when is_integer(value), do: value >= threshold
  defp integer_over?(_value, _threshold), do: false

  defp retention_metrics(
         config,
         orphan_report,
         archive_report,
         preview_report,
         timelapse_report,
         timings
       ) do
    %{
      status: "ok",
      cleanupIntervalMinutes: config.cleanup_interval_minutes,
      totalMs: timings.total_ms,
      configMs: timings.config_ms,
      configSource: Atom.to_string(timings.config_source),
      orphansMs: timings.orphans_ms,
      archiveMs: timings.archive_ms,
      previewsMs: timings.previews_ms,
      timelapseMs: timings.timelapse_ms,
      startGapMs: timings.start_gap_ms,
      finishGapMs: timings.finish_gap_ms,
      maxCamerasPerTick: timings.max_cameras_per_tick,
      nextCleanupDelayMs: timings.next_delay_ms,
      catchupCount: timings.catchup_count,
      catchupReason: timings.catchup_reason,
      orphans: report_metrics(orphan_report),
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
      actualCandidateLookupMs: Map.get(report, :actual_candidate_lookup_ms, 0),
      actualCandidateLookupCount: Map.get(report, :actual_candidate_lookup_count, 0),
      actualCandidateLookupConcurrency: Map.get(report, :actual_candidate_lookup_concurrency, 0),
      deleteQueueEnqueueMs: Map.get(report, :delete_queue_enqueue_ms, 0),
      deleteQueueEnqueueCount: Map.get(report, :delete_queue_enqueue_count, 0),
      deleteQueueEnqueueServerMs: Map.get(report, :delete_queue_enqueue_server_ms, 0),
      deleteQueueEnqueueReduceMs: Map.get(report, :delete_queue_enqueue_reduce_ms, 0),
      deleteQueueActualMarkQueuedMs: Map.get(report, :delete_queue_actual_mark_queued_ms, 0),
      deleteQueueActualMarkQueuedCount:
        Map.get(report, :delete_queue_actual_mark_queued_count, 0),
      deleteQueuePendingJournalMs: Map.get(report, :delete_queue_pending_journal_ms, 0),
      deleteQueuePendingJournalCount: Map.get(report, :delete_queue_pending_journal_count, 0),
      deleteQueueEnqueueAccepted: Map.get(report, :delete_queue_enqueue_accepted, 0),
      deleteQueueEnqueueRejected: Map.get(report, :delete_queue_enqueue_rejected, 0),
      catalogSummaryCheckMs: Map.get(report, :catalog_summary_check_ms, 0),
      catalogSummaryCheckCount: Map.get(report, :catalog_summary_check_count, 0),
      hourDirLookupMs: Map.get(report, :hour_dir_lookup_ms, 0),
      hourDirLookupCount: Map.get(report, :hour_dir_lookup_count, 0),
      cameraWorksetLoadMs: Map.get(report, :camera_workset_load_ms, 0),
      cameraWorksetLoadCount: Map.get(report, :camera_workset_load_count, 0),
      worksetCacheHit: Map.get(report, :workset_cache_hit, 0),
      worksetCacheMiss: Map.get(report, :workset_cache_miss, 0),
      worksetCacheExpired: Map.get(report, :workset_cache_expired, 0),
      worksetGenerationRejected: Map.get(report, :workset_generation_rejected, 0),
      worksetLoadedFull: Map.get(report, :workset_loaded_full, 0),
      worksetLoadedRequestedHours: Map.get(report, :workset_loaded_requested_hours, 0),
      worksetNegativeCached: Map.get(report, :workset_negative_cached, 0),
      candidateHourBuildMs: Map.get(report, :candidate_hour_build_ms, 0),
      candidateHourBuildCount: Map.get(report, :candidate_hour_build_count, 0),
      filesystemFallbackMs: Map.get(report, :filesystem_fallback_ms, 0),
      filesystemFallbackCount: Map.get(report, :filesystem_fallback_count, 0),
      directoryEnqueueLimited: Map.get(report, :directory_enqueue_limited, 0),
      hourIndexLoadMs: Map.get(report, :hour_index_load_ms),
      hourIndexLoadCount: Map.get(report, :hour_index_load_count),
      hourIndexUpdateMs: Map.get(report, :hour_index_update_ms),
      hourIndexUpdateCount: Map.get(report, :hour_index_update_count),
      catalogFlushMs: Map.get(report, :catalog_flush_ms),
      catalogFlushCount: Map.get(report, :catalog_flush_count),
      cleanupSkipped: Map.get(report, :cleanup_skipped),
      skipReason: Map.get(report, :skip_reason)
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
      field(
        :"#{prefix}_catalog_summary_check_ms",
        Map.get(report, :catalog_summary_check_ms, 0)
      ),
      field(
        :"#{prefix}_catalog_summary_check_count",
        Map.get(report, :catalog_summary_check_count, 0)
      ),
      field(
        :"#{prefix}_actual_candidate_lookup_ms",
        Map.get(report, :actual_candidate_lookup_ms, 0)
      ),
      field(
        :"#{prefix}_actual_candidate_lookup_count",
        Map.get(report, :actual_candidate_lookup_count, 0)
      ),
      field(
        :"#{prefix}_actual_candidate_lookup_concurrency",
        Map.get(report, :actual_candidate_lookup_concurrency, 0)
      ),
      field(:"#{prefix}_delete_queue_enqueue_ms", Map.get(report, :delete_queue_enqueue_ms, 0)),
      field(
        :"#{prefix}_delete_queue_enqueue_count",
        Map.get(report, :delete_queue_enqueue_count, 0)
      ),
      field(
        :"#{prefix}_delete_queue_enqueue_server_ms",
        Map.get(report, :delete_queue_enqueue_server_ms, 0)
      ),
      field(
        :"#{prefix}_delete_queue_enqueue_reduce_ms",
        Map.get(report, :delete_queue_enqueue_reduce_ms, 0)
      ),
      field(
        :"#{prefix}_delete_queue_actual_mark_queued_ms",
        Map.get(report, :delete_queue_actual_mark_queued_ms, 0)
      ),
      field(
        :"#{prefix}_delete_queue_actual_mark_queued_count",
        Map.get(report, :delete_queue_actual_mark_queued_count, 0)
      ),
      field(
        :"#{prefix}_delete_queue_pending_journal_ms",
        Map.get(report, :delete_queue_pending_journal_ms, 0)
      ),
      field(
        :"#{prefix}_delete_queue_pending_journal_count",
        Map.get(report, :delete_queue_pending_journal_count, 0)
      ),
      field(
        :"#{prefix}_delete_queue_enqueue_accepted",
        Map.get(report, :delete_queue_enqueue_accepted, 0)
      ),
      field(
        :"#{prefix}_delete_queue_enqueue_rejected",
        Map.get(report, :delete_queue_enqueue_rejected, 0)
      ),
      field(:"#{prefix}_hour_dir_lookup_ms", Map.get(report, :hour_dir_lookup_ms, 0)),
      field(:"#{prefix}_hour_dir_lookup_count", Map.get(report, :hour_dir_lookup_count, 0)),
      field(:"#{prefix}_camera_workset_load_ms", Map.get(report, :camera_workset_load_ms, 0)),
      field(
        :"#{prefix}_camera_workset_load_count",
        Map.get(report, :camera_workset_load_count, 0)
      ),
      field(:"#{prefix}_workset_cache_hit", Map.get(report, :workset_cache_hit, 0)),
      field(:"#{prefix}_workset_cache_miss", Map.get(report, :workset_cache_miss, 0)),
      field(:"#{prefix}_workset_cache_expired", Map.get(report, :workset_cache_expired, 0)),
      field(
        :"#{prefix}_workset_generation_rejected",
        Map.get(report, :workset_generation_rejected, 0)
      ),
      field(:"#{prefix}_workset_loaded_full", Map.get(report, :workset_loaded_full, 0)),
      field(
        :"#{prefix}_workset_loaded_requested_hours",
        Map.get(report, :workset_loaded_requested_hours, 0)
      ),
      field(:"#{prefix}_workset_negative_cached", Map.get(report, :workset_negative_cached, 0)),
      field(:"#{prefix}_candidate_hour_build_ms", Map.get(report, :candidate_hour_build_ms, 0)),
      field(
        :"#{prefix}_candidate_hour_build_count",
        Map.get(report, :candidate_hour_build_count, 0)
      ),
      field(:"#{prefix}_filesystem_fallback_ms", Map.get(report, :filesystem_fallback_ms, 0)),
      field(
        :"#{prefix}_filesystem_fallback_count",
        Map.get(report, :filesystem_fallback_count, 0)
      ),
      field(
        :"#{prefix}_directory_enqueue_limited",
        Map.get(report, :directory_enqueue_limited, 0)
      ),
      field(:"#{prefix}_hour_index_load_ms", Map.get(report, :hour_index_load_ms)),
      field(:"#{prefix}_hour_index_load_count", Map.get(report, :hour_index_load_count)),
      field(:"#{prefix}_hour_index_update_ms", Map.get(report, :hour_index_update_ms)),
      field(:"#{prefix}_hour_index_update_count", Map.get(report, :hour_index_update_count)),
      field(:"#{prefix}_catalog_flush_ms", Map.get(report, :catalog_flush_ms)),
      field(:"#{prefix}_catalog_flush_count", Map.get(report, :catalog_flush_count)),
      field(:"#{prefix}_cleanup_skipped", Map.get(report, :cleanup_skipped)),
      field(:"#{prefix}_skip_reason", Map.get(report, :skip_reason))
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

      reasons != [] and catchup_count < @max_consecutive_catchups ->
        {catchup_schedule_delay_ms(catchup_delay_ms, total_ms, reasons),
         state
         |> Map.put(:catchup_count, catchup_count + 1)
         |> reset_retention_cursor(), format_reasons(reasons)}

      true ->
        {normal_delay_ms,
         state
         |> Map.put(:catchup_count, 0)
         |> reset_retention_cursor(), format_reasons(reasons)}
    end
  end

  defp maybe_schedule_orphan_catchup(orphan_report, next_delay_ms, next_state, reason, total_ms) do
    if cursor_incomplete?(orphan_report) do
      delay_ms =
        [:cursor]
        |> cursor_catchup_delay_ms()
        |> catchup_schedule_delay_ms(total_ms, [:orphan_cleanup])

      {
        min(next_delay_ms, delay_ms),
        Map.put(next_state, :orphan_cleanup_requested, true),
        append_reason(reason, "orphan_cleanup")
      }
    else
      {next_delay_ms, Map.put(next_state, :orphan_cleanup_requested, false), reason}
    end
  end

  defp append_reason("normal", reason), do: reason

  defp append_reason(value, reason) when is_binary(value) and is_binary(reason) do
    value
    |> String.split(",", trim: true)
    |> Kernel.++([reason])
    |> Enum.uniq()
    |> Enum.join(",")
  end

  defp append_reason(_value, reason), do: reason

  defp maybe_apply_startup_cursor_wrap(
         %{camera_cursor: cursor, next_camera_cursor: next_cursor, total_cameras: total} = report,
         %{retention_cursor_wrap_to: wrap_to}
       )
       when is_integer(cursor) and is_integer(next_cursor) and is_integer(total) and
              is_integer(wrap_to) and wrap_to > 0 and total > 0 do
    cond do
      cursor < wrap_to and next_cursor >= wrap_to ->
        report
        |> Map.put(:next_camera_cursor, 0)
        |> Map.put(:cursor_complete, 1)

      cursor >= wrap_to and Map.get(report, :cursor_complete, 1) == 1 ->
        report
        |> Map.put(:next_camera_cursor, 0)
        |> Map.put(:cursor_complete, 0)

      true ->
        report
    end
  end

  defp maybe_apply_startup_cursor_wrap(report, _state), do: report

  defp reset_retention_cursor(state) do
    state
    |> Map.put(:retention_cursor, 0)
    |> Map.delete(:retention_cursor_wrap_to)
  end

  defp catchup_schedule_delay_ms(delay_ms, total_ms, reasons) do
    cond do
      :delete_backlog in reasons ->
        delay_ms

      volume_high_usage_catchup?(reasons) and not urgent_catchup?(reasons) ->
        # High disk usage is a pressure signal, not an emergency by itself.
        # On large nodes a cursor slice can spend many seconds loading catalog
        # worksets; subtracting that runtime collapses the next tick to 1s and
        # creates a feedback loop against metadata IO. Keep volume-full/EDQUOT
        # on the emergency start-to-start cadence, but pace high-usage passes
        # from the finish time.
        delay_ms

      true ->
        max(delay_ms - max(total_ms, 0), 1_000)
    end
  end

  defp volume_high_usage_catchup?(reasons) when is_list(reasons),
    do: :volume_high_usage in reasons

  defp volume_high_usage_catchup?(_reasons), do: false

  defp catchup_reasons(report, total_ms, interval_ms) when is_map(report) do
    []
    |> maybe_reason(:cursor, cursor_incomplete?(report))
    |> maybe_reason(:budget, Map.get(report, :budget_exhausted, 0) > 0)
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

  defp cursor_incomplete?(report) when is_map(report),
    do: Map.get(report, :cursor_complete, 1) != 1

  defp cursor_incomplete?(_report), do: false

  defp format_reasons([]), do: "normal"
  defp format_reasons(reasons), do: reasons |> Enum.map(&Atom.to_string/1) |> Enum.join(",")

  defp cleanup_opts(config, state) do
    max_cameras = max_cameras_per_tick()
    {cursor, state} = cleanup_cursor(config, state, max_cameras)

    [
      camera_cursor: cursor,
      max_cameras: max_cameras_for_cursor(cursor, max_cameras, state),
      retention_delete_mode: :async
    ]
    |> then(&{&1, state})
  end

  defp cleanup_cursor(config, %{retention_cursor: @startup_random_cursor} = state, max_cameras) do
    cursor = CatalogWarmup.startup_cursor(retention_camera_count(config), max_cameras)
    {cursor, put_startup_cursor(state, cursor)}
  end

  defp cleanup_cursor(
         config,
         %{retention_cursor: {@startup_random_cursor, cursor}} = state,
         max_cameras
       ) do
    cursor =
      cursor
      |> normalize_start_cursor(retention_camera_count(config))
      |> maybe_disable_random_start(retention_camera_count(config), max_cameras)

    {cursor, put_startup_cursor(state, cursor)}
  end

  defp cleanup_cursor(_config, state, _max_cameras) do
    cursor = Map.get(state, :retention_cursor, 0)

    if is_integer(cursor) and cursor >= 0,
      do: {cursor, state},
      else: {0, reset_retention_cursor(state)}
  end

  defp put_startup_cursor(state, cursor) when is_integer(cursor) and cursor > 0 do
    state
    |> Map.put(:retention_cursor, cursor)
    |> Map.put(:retention_cursor_wrap_to, cursor)
  end

  defp put_startup_cursor(state, _cursor), do: reset_retention_cursor(state)

  defp normalize_start_cursor(cursor, total)
       when is_integer(cursor) and is_integer(total) and total > 0 do
    cursor
    |> max(0)
    |> min(total - 1)
  end

  defp normalize_start_cursor(_cursor, _total), do: 0

  defp maybe_disable_random_start(cursor, total, max_cameras)
       when is_integer(total) and is_integer(max_cameras) and total > max_cameras do
    cursor
  end

  defp maybe_disable_random_start(_cursor, _total, _max_cameras), do: 0

  defp max_cameras_for_cursor(cursor, max_cameras, %{retention_cursor_wrap_to: wrap_to})
       when is_integer(cursor) and is_integer(max_cameras) and is_integer(wrap_to) and
              cursor >= 0 and cursor < wrap_to do
    max(min(max_cameras, wrap_to - cursor), 1)
  end

  defp max_cameras_for_cursor(_cursor, max_cameras, _state), do: max_cameras

  defp retention_camera_count(%Config{cameras: cameras}) when is_list(cameras) do
    cameras
    |> archive_retention_cameras()
    |> length()
  end

  defp retention_camera_count(_config), do: 0

  defp archive_retention_cameras(cameras) when is_list(cameras) do
    Enum.filter(cameras, &archive_retention_camera?/1)
  end

  defp archive_retention_cameras(_cameras), do: []

  defp archive_retention_camera?(%Camera{archive_enabled: false}), do: false
  defp archive_retention_camera?(%Camera{}), do: true
  defp archive_retention_camera?(_camera), do: false

  defp timelapse_cleanup_opts(opts) do
    opts
    |> Keyword.drop([:camera_cursor, :max_cameras])
    |> Keyword.put(:delete_mode, :async)
    |> Keyword.put(:max_hours_per_volume, timelapse_max_hours_per_volume())
  end

  defp skipped_orphan_report(%Config{} = config, reason) do
    %{
      mode: :archive_orphans,
      cameras: 0,
      retention_skipped_cameras: 0,
      deleted_dirs: 0,
      deleted_files: 0,
      deleted_bytes: 0,
      deleted_bytes_unknown_dirs: 0,
      budget_exhausted: 0,
      volume_high_usage: 0,
      volume_full: 0,
      volume_max_used_percent: 0.0,
      total_cameras: length(config.cameras || []),
      camera_cursor: 0,
      processed_cameras: 0,
      next_camera_cursor: 0,
      cursor_complete: 1,
      file_rm_count: 0,
      file_rm_errors: 0,
      dir_rm_count: 0,
      cleanup_skipped: 1,
      skip_reason: reason
    }
  end

  defp skipped_archive_report(%Config{} = config, cleanup_opts, reason) do
    total_cameras = retention_camera_count(config)
    cursor = Keyword.get(cleanup_opts, :camera_cursor, 0)

    %{
      mode: :archive,
      cameras: 0,
      retention_skipped_cameras: total_cameras,
      volume_placements: 0,
      online_placements: 0,
      pending_placements: 0,
      deleted_dirs: 0,
      deleted_files: 0,
      deleted_bytes: 0,
      deleted_hours: 0,
      deleted_segments: 0,
      changed_hours: 0,
      deleted_bytes_unknown_dirs: 0,
      budget_exhausted: 0,
      volume_high_usage: 0,
      volume_full: 0,
      volume_max_used_percent: 0.0,
      total_cameras: total_cameras,
      camera_cursor: cursor,
      processed_cameras: 0,
      next_camera_cursor: cursor,
      cursor_complete: 1,
      file_rm_count: 0,
      file_rm_errors: 0,
      dir_rm_count: 0,
      cleanup_skipped: 1,
      skip_reason: reason
    }
  end

  defp skipped_preview_report(%Config{} = config, cleanup_opts, reason) do
    total_cameras = retention_camera_count(config)
    cursor = Keyword.get(cleanup_opts, :camera_cursor, 0)

    %{
      mode: :previews,
      cameras: 0,
      retention_skipped_cameras: total_cameras,
      deleted_dirs: 0,
      deleted_files: 0,
      deleted_bytes: 0,
      deleted_bytes_unknown_dirs: 0,
      budget_exhausted: 0,
      volume_high_usage: 0,
      volume_full: 0,
      volume_max_used_percent: 0.0,
      total_cameras: total_cameras,
      camera_cursor: cursor,
      processed_cameras: 0,
      next_camera_cursor: cursor,
      cursor_complete: 1,
      file_rm_count: 0,
      file_rm_errors: 0,
      dir_rm_count: 0,
      cleanup_skipped: 1,
      skip_reason: reason
    }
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

  defp timelapse_cleanup_due?(state, now_mono) do
    interval_ms = timelapse_cleanup_interval_ms()

    cond do
      interval_ms <= 0 ->
        true

      not is_integer(Map.get(state, :last_timelapse_cleanup_mono)) ->
        true

      true ->
        elapsed_ms(Map.get(state, :last_timelapse_cleanup_mono), now_mono) >= interval_ms
    end
  end

  defp timelapse_cleanup_interval_ms do
    case configured_int(
           :retention_timelapse_cleanup_interval_ms,
           @default_timelapse_cleanup_interval_ms
         ) do
      value when is_integer(value) and value >= 0 -> value
      _other -> @default_timelapse_cleanup_interval_ms
    end
  end

  defp legacy_preview_root_cleanup_enabled? do
    RuntimeEnv.app_env_bool(
      :legacy_preview_root_cleanup_enabled,
      @default_legacy_preview_root_cleanup_enabled
    )
  end

  defp skipped_timelapse_report(%Config{} = config, reason) do
    total_cameras = Enum.count(config.cameras, &TimelapseGenerator.enabled?/1)

    %{
      mode: :timelapse,
      cameras: 0,
      retention_skipped_cameras: total_cameras,
      deleted_dirs: 0,
      deleted_files: 0,
      deleted_bytes: 0,
      deleted_bytes_unknown_dirs: 0,
      budget_exhausted: 0,
      volume_high_usage: 0,
      volume_full: 0,
      volume_max_used_percent: 0.0,
      total_cameras: total_cameras,
      camera_cursor: 0,
      processed_cameras: 0,
      next_camera_cursor: 0,
      cursor_complete: 1,
      file_rm_count: 0,
      file_rm_errors: 0,
      dir_rm_count: 0,
      cleanup_skipped: 1,
      skip_reason: reason
    }
  end

  defp maybe_put_last_timelapse_cleanup_mono(state, value) when is_integer(value) do
    Map.put(state, :last_timelapse_cleanup_mono, value)
  end

  defp maybe_put_last_timelapse_cleanup_mono(state, _value), do: state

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

      :volume_high_usage in reasons ->
        # High usage means "speed up before write-stop", not "scan continuously".
        # Keep EDQUOT/full disks on the emergency cadence, but pace high-usage
        # cursor passes so the async delete queue can drain instead of growing
        # a large in-memory task backlog.
        min(delay_ms, volume_pressure_cursor_catchup_delay_ms())

      true ->
        delay_ms
    end
  end

  if Code.ensure_loaded?(Mix) and function_exported?(Mix, :env, 0) and Mix.env() == :test do
    def cursor_catchup_delay_ms_for_test(reasons), do: cursor_catchup_delay_ms(reasons)

    def catchup_schedule_delay_ms_for_test(delay_ms, total_ms, reasons),
      do: catchup_schedule_delay_ms(delay_ms, total_ms, reasons)

    def delete_backlog_pressure_from_stats_for_test(stats),
      do: delete_backlog_pressure_from_stats?(stats, %{})

    def delete_backlog_pressure_from_stats_for_test(stats, last_metrics),
      do: delete_backlog_pressure_from_stats?(stats, %{last_metrics: last_metrics})

    def carry_deferred_work_metrics_for_test(metrics, last_metrics),
      do: carry_deferred_work_metrics(metrics, %{last_metrics: last_metrics})

    def startup_delay_ms_for_test, do: startup_delay_ms()

    def timelapse_cleanup_due_for_test(state, now_mono),
      do: timelapse_cleanup_due?(state, now_mono)

    def timelapse_cleanup_interval_ms_for_test, do: timelapse_cleanup_interval_ms()

    def legacy_preview_root_cleanup_enabled_for_test,
      do: legacy_preview_root_cleanup_enabled?()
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

  defp delete_backlog_pressure_from_stats?(%{} = stats, state) do
    case delete_backlog_pressure_pending(stats) do
      value when is_integer(value) -> delete_backlog_pressure_value?(value, state)
      _other -> delete_backlog_pressure_error?(stats, state)
    end
  end

  defp delete_backlog_pressure_from_stats?(_stats, _state), do: false

  defp delete_backlog_pressure_value?(value, state) when is_integer(value) do
    cond do
      value >= delete_backlog_hard_pause_pending() ->
        true

      delete_backlog_hysteresis_active?(state) ->
        # Once retention entered backlog protection, keep the planner paused
        # until the queue has drained to the resume threshold. After directory
        # deletes are prioritized the remaining backlog can become concentrated
        # on fewer volumes; resuming only because parallelism is no longer
        # saturated makes the planner add another expensive cursor slice before
        # the physical queue has actually caught up.
        value > delete_backlog_resume_pending()

      value >= delete_backlog_pause_pending() ->
        true

      true ->
        false
    end
  end

  defp delete_backlog_pressure_pending(%{plannerDeleteBacklogPending: value})
       when is_integer(value),
       do: value

  defp delete_backlog_pressure_pending(%{pendingBySource: by_source}) when is_map(by_source) do
    by_source
    |> Enum.reject(fn {source, _count} -> live_buffer_delete_source?(source) end)
    |> Enum.reduce(0, fn {_source, count}, acc ->
      if is_integer(count), do: acc + count, else: acc
    end)
  end

  defp delete_backlog_pressure_pending(%{pending: value}) when is_integer(value), do: value
  defp delete_backlog_pressure_pending(_stats), do: nil

  defp delete_backlog_pressure_error?(%{error: _reason}, state),
    do: delete_backlog_hysteresis_active?(state)

  defp delete_backlog_pressure_error?(_stats, _state), do: false

  defp live_buffer_delete_source?(:live_buffer), do: true
  defp live_buffer_delete_source?("live_buffer"), do: true
  defp live_buffer_delete_source?(_source), do: false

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

  defp delete_backlog_cursor_catchup_delay_ms do
    case configured_int(
           :retention_delete_backlog_cursor_catchup_delay_ms,
           @default_delete_backlog_cursor_catchup_delay_ms
         ) do
      value when is_integer(value) and value > 0 -> value
      _other -> @default_delete_backlog_cursor_catchup_delay_ms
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

  defp initial_enabled? do
    Application.get_env(:sesame_dvr, :retention_scheduler_enabled, true) != false and
      env_enabled?("SESAME_DVR_RETENTION_SCHEDULER_ENABLED")
  end

  defp env_enabled?(name) do
    case System.get_env(name) do
      nil -> true
      value -> String.trim(value) not in ["0", "false", "FALSE", "no", "NO"]
    end
  end

  defp startup_delay_ms do
    case configured_int(:retention_startup_delay_ms, @default_startup_delay_ms) do
      value when is_integer(value) and value >= 0 -> value
      _other -> @default_startup_delay_ms
    end
  end

  defp initial_startup_delay_ms do
    delay_ms = startup_delay_ms()

    if CatalogWarmup.enabled?() do
      max(delay_ms, @startup_warmup_wait_ms)
    else
      delay_ms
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

  defp schedule_tick_ms(%{enabled: false} = state, _delay_ms), do: cancel_timer(state)

  defp schedule_tick_ms(state, delay_ms) when is_integer(delay_ms) and delay_ms >= 0 do
    state = cancel_timer(state)
    %{state | timer_ref: Process.send_after(self(), :tick, delay_ms)}
  end

  defp cancel_timer(%{timer_ref: nil} = state), do: state

  defp cancel_timer(%{timer_ref: timer_ref} = state) do
    _ = Process.cancel_timer(timer_ref)
    %{state | timer_ref: nil}
  end
end
