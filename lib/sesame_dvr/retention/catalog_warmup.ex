defmodule SesameDvr.Retention.CatalogWarmup do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Retention.Cleaner
  alias SesameDvr.RuntimeEnv

  @stats_key {__MODULE__, :stats}
  @default_enabled false
  @default_max_concurrency 4
  @default_timeout_ms 0
  @default_planner_max_cameras_per_tick 25
  @startup_cursor_key {__MODULE__, :startup_cursor}

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def enabled? do
    RuntimeEnv.app_env_bool(:retention_catalog_startup_warmup_enabled, @default_enabled)
  end

  def stats do
    :persistent_term.get(@stats_key, default_stats())
  end

  def running? do
    stats()
    |> Map.get(:running, false)
    |> Kernel.==(true)
  end

  def waiting_for_planner? do
    stats = stats()

    Map.get(stats, :enabled, false) == true and
      Map.get(stats, :running, false) == true and
      Map.get(stats, :ready, false) != true
  end

  def startup_cursor(total, max_cameras) do
    total = normalize_positive(total, 0)
    max_cameras = normalize_positive(max_cameras, @default_planner_max_cameras_per_tick)

    if total > max_cameras do
      case :persistent_term.get(@startup_cursor_key, :undefined) do
        {^total, ^max_cameras, cursor} when is_integer(cursor) and cursor >= 0 ->
          cursor

        _other ->
          cursor =
            :erlang.phash2(
              {System.system_time(:nanosecond), System.unique_integer([:positive]), self()},
              total
            )

          :persistent_term.put(@startup_cursor_key, {total, max_cameras, cursor})
          cursor
      end
    else
      0
    end
  end

  @impl true
  def init(_opts) do
    state =
      if enabled?() do
        warm_ready_slice()
      else
        put_stats(Map.put(default_stats(), :enabled, false))
        %{}
      end

    if Map.get(state, :rest_pending, false), do: send(self(), :run_rest_warmup)

    {:ok, state}
  end

  @impl true
  def handle_info(:run_rest_warmup, %{rest_pending: true} = state) do
    rest_report =
      Cleaner.warm_retention_catalog_cache(state.config,
        max_concurrency: state.max_concurrency,
        timeout_ms: state.timeout_ms,
        camera_cursor: state.start_cursor,
        skip_unique_cameras: state.ready_target_cameras
      )

    report =
      state.ready_report
      |> merge_rest_report(rest_report)
      |> finalize_report(state)

    put_stats(report)
    log_finished(report)

    {:noreply, %{state | rest_pending: false, ready_report: report}}
  end

  def handle_info(:run_rest_warmup, state), do: {:noreply, state}

  defp warm_ready_slice do
    started_wall_ms = System.system_time(:millisecond)
    started_mono_ms = System.monotonic_time(:millisecond)
    max_concurrency = max_concurrency()
    timeout_ms = timeout_ms()
    config = Store.get()
    total_cameras = retention_camera_count(config)
    planner_max_cameras = planner_max_cameras_per_tick()
    start_cursor = startup_cursor(total_cameras, planner_max_cameras)
    ready_target_cameras = ready_target_cameras(total_cameras, planner_max_cameras)

    put_stats(%{
      enabled: true,
      running: true,
      ready: false,
      startedAtUnixMs: started_wall_ms,
      maxConcurrency: max_concurrency,
      timeoutMs: timeout_ms,
      startCursor: start_cursor,
      readyTargetCameras: ready_target_cameras
    })

    Logger.info("Retention catalog startup warmup started")

    ready_report =
      Cleaner.warm_retention_catalog_cache(config,
        max_concurrency: max_concurrency,
        timeout_ms: timeout_ms,
        camera_cursor: start_cursor,
        max_unique_cameras: ready_target_cameras
      )
      |> Map.merge(%{
        enabled: true,
        running: ready_target_cameras < total_cameras,
        ready: true,
        startedAtUnixMs: started_wall_ms,
        readyAtUnixMs: System.system_time(:millisecond),
        readyElapsedMs: elapsed_millisecond_clock_ms(started_mono_ms),
        maxConcurrency: max_concurrency,
        timeoutMs: timeout_ms,
        startCursor: start_cursor,
        readyTargetCameras: ready_target_cameras
      })

    put_stats(ready_report)

    state = %{
      config: config,
      started_wall_ms: started_wall_ms,
      started_mono_ms: started_mono_ms,
      max_concurrency: max_concurrency,
      timeout_ms: timeout_ms,
      start_cursor: start_cursor,
      ready_target_cameras: ready_target_cameras,
      ready_report: ready_report,
      rest_pending: ready_target_cameras < total_cameras
    }

    unless state.rest_pending do
      report = finalize_report(ready_report, state)
      put_stats(report)
      log_finished(report)
      %{state | ready_report: report}
    else
      Logger.info(
        "Retention catalog startup warmup ready " <>
          "cameras=#{ready_report.loadedCameras}/#{ready_report.cameras} " <>
          "hours=#{ready_report.hours} elapsed_ms=#{ready_report.readyElapsedMs} " <>
          "start_cursor=#{start_cursor} ready_target_cameras=#{ready_target_cameras}"
      )

      state
    end
  end

  defp finalize_report(report, state) do
    Map.merge(report, %{
      enabled: true,
      running: false,
      ready: true,
      startedAtUnixMs: state.started_wall_ms,
      finishedAtUnixMs: System.system_time(:millisecond),
      elapsedMs: elapsed_millisecond_clock_ms(state.started_mono_ms),
      maxConcurrency: state.max_concurrency,
      timeoutMs: state.timeout_ms,
      startCursor: state.start_cursor,
      readyTargetCameras: state.ready_target_cameras
    })
  end

  defp log_finished(report) do
    Logger.info(
      "Retention catalog startup warmup finished " <>
        "volumes=#{report.volumes} cameras=#{report.loadedCameras}/#{report.cameras} " <>
        "hours=#{report.hours} failed=#{report.failedCameras} elapsed_ms=#{report.elapsedMs}"
    )

    EventLogStore.append(:info, "Retention catalog startup warmup finished", %{
      source: "retention",
      event: "retention_catalog_startup_warmup_finished",
      volumes: report.volumes,
      cameras: report.cameras,
      loadedCameras: report.loadedCameras,
      failedCameras: report.failedCameras,
      hours: report.hours,
      elapsedMs: report.elapsedMs
    })
  end

  defp max_concurrency do
    RuntimeEnv.app_env_int(
      :retention_catalog_startup_warmup_max_concurrency,
      @default_max_concurrency,
      1
    )
  end

  defp timeout_ms do
    RuntimeEnv.app_env_int(
      :retention_catalog_startup_warmup_timeout_ms,
      @default_timeout_ms,
      0
    )
  end

  defp planner_max_cameras_per_tick do
    RuntimeEnv.app_env_int(
      :retention_max_cameras_per_tick,
      @default_planner_max_cameras_per_tick,
      1
    )
  end

  defp retention_camera_count(%{cameras: cameras}) when is_list(cameras) do
    Enum.count(cameras, &match?(%SesameDvr.Config.Camera{}, &1))
  end

  defp retention_camera_count(_config), do: 0

  defp ready_target_cameras(total, max_cameras)
       when is_integer(total) and is_integer(max_cameras) and total > 0 and max_cameras > 0 do
    min(total, max_cameras * 2)
  end

  defp ready_target_cameras(_total, _max_cameras), do: 0

  defp normalize_positive(value, _default) when is_integer(value) and value > 0, do: value
  defp normalize_positive(_value, default), do: default

  defp merge_rest_report(report, rest_report) when is_map(rest_report) do
    report
    |> Map.put(:volumes, max(Map.get(report, :volumes, 0), Map.get(rest_report, :volumes, 0)))
    |> Map.put(
      :volumeErrors,
      max(Map.get(report, :volumeErrors, 0), Map.get(rest_report, :volumeErrors, 0))
    )
    |> sum_report_field(rest_report, :cameras)
    |> sum_report_field(rest_report, :loadedCameras)
    |> sum_report_field(rest_report, :skippedCameras)
    |> sum_report_field(rest_report, :failedCameras)
    |> sum_report_field(rest_report, :hours)
  end

  defp sum_report_field(report, rest_report, field) do
    Map.put(report, field, Map.get(report, field, 0) + Map.get(rest_report, field, 0))
  end

  defp elapsed_millisecond_clock_ms(started_at_ms) do
    max(System.monotonic_time(:millisecond) - started_at_ms, 0)
  end

  defp put_stats(stats) when is_map(stats) do
    :persistent_term.put(@stats_key, stats)
  end

  defp default_stats do
    %{
      enabled: false,
      running: false,
      ready: false,
      volumes: 0,
      volumeErrors: 0,
      cameras: 0,
      loadedCameras: 0,
      skippedCameras: 0,
      failedCameras: 0,
      hours: 0,
      elapsedMs: 0,
      readyElapsedMs: 0,
      startCursor: 0,
      readyTargetCameras: 0
    }
  end
end
