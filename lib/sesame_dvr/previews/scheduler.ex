defmodule SesameDvr.Previews.Scheduler do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Native.FFmpegIngest

  @default_max_candidates_per_scan 50
  @default_max_camera_lookups_per_scan 64
  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def stats(timeout \\ 100) do
    GenServer.call(__MODULE__, :stats, timeout)
  catch
    :exit, _reason -> %{status: :unavailable}
  end

  @impl true
  def init(state) do
    config = Store.get()
    configure_native_preview_queue(config)
    schedule_tick(config.preview_check_interval)

    {:ok,
     Map.merge(
       %{
         running?: false,
         current_ref: nil,
         monitor_ref: nil,
         skipped_ticks: 0,
         camera_cursor: 0,
         latest_seen: %{},
         last_attempted_at_ms: %{},
         running_started_at_ms: nil,
         last_scan: %{},
         total_scans: 0,
         total_candidates: 0,
         total_generated: 0,
         total_failures: 0,
         total_timeouts: 0
       },
       state
     )}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    now_ms = System.monotonic_time(:millisecond)
    config = Store.get()
    configure_native_preview_queue(config)

    stats = %{
      status: :ok,
      enabled: config.preview_enabled != false,
      running: state.running?,
      runningMs: monotonic_age_ms(state.running_started_at_ms, now_ms),
      skippedTicks: state.skipped_ticks,
      cameraCursor: state.camera_cursor,
      latestSeenEntries: map_size(state.latest_seen),
      lastAttemptedEntries: map_size(state.last_attempted_at_ms),
      lastScan: state.last_scan,
      totals: %{
        scans: state.total_scans,
        candidates: state.total_candidates,
        generated: state.total_generated,
        failures: state.total_failures,
        timeouts: state.total_timeouts
      },
      config: %{
        checkIntervalMs: config.preview_check_interval,
        maxConcurrency: config.preview_max_concurrency,
        minIntervalMs: config.preview_min_interval_ms,
        maxCandidatesPerScan: max_candidates_per_scan(config),
        maxCameraLookupsPerScan: max_camera_lookups_per_scan(config),
        mp4CacheEnabled: config.preview_mp4_cache_enabled,
        jpegEnabled: config.preview_jpeg_enabled
      }
    }

    {:reply, stats, state}
  end

  @impl true
  def handle_info(:tick, %{running?: true} = state) do
    skipped_ticks = state.skipped_ticks + 1
    config = Store.get()
    configure_native_preview_queue(config)

    Logger.debug("preview scan skipped because previous scan is still running (#{skipped_ticks})")
    schedule_tick(config.preview_check_interval)
    {:noreply, %{state | skipped_ticks: skipped_ticks}}
  end

  @impl true
  def handle_info(:tick, state) do
    config = Store.get()
    configure_native_preview_queue(config)
    parent = self()
    ref = make_ref()
    latest_seen = prune_latest_seen(state.latest_seen, config.cameras)
    last_attempted_at_ms = prune_latest_seen(state.last_attempted_at_ms, config.cameras)

    if config.preview_enabled == false do
      schedule_tick(config.preview_check_interval)

      {:noreply,
       %{
         state
         | latest_seen: latest_seen,
           last_attempted_at_ms: last_attempted_at_ms
       }}
    else
      case Task.Supervisor.start_child(SesameDvr.PreviewTaskSupervisor, fn ->
             Process.flag(:priority, :low)

             result =
               run_scan(
                 config,
                 latest_seen,
                 last_attempted_at_ms,
                 Map.get(state, :camera_cursor, 0)
               )

             send(parent, {:preview_scan_done, ref, result})
           end) do
        {:ok, pid} ->
          monitor_ref = Process.monitor(pid)
          schedule_tick(config.preview_check_interval)

          {:noreply,
           %{
             state
             | running?: true,
               current_ref: ref,
               monitor_ref: monitor_ref,
               running_started_at_ms: System.monotonic_time(:millisecond),
               latest_seen: latest_seen,
               last_attempted_at_ms: last_attempted_at_ms
           }}

        {:error, reason} ->
          Logger.warning("failed to start preview scan: #{inspect(reason)}")

          EventLogStore.append(:warning, "Failed to start preview scan: #{inspect(reason)}", %{
            source: "preview_scheduler",
            event: "preview_scan_start_failed",
            reason: inspect(reason)
          })

          schedule_tick(config.preview_check_interval)

          {:noreply,
           %{state | latest_seen: latest_seen, last_attempted_at_ms: last_attempted_at_ms}}
      end
    end
  end

  @impl true
  def handle_info({:preview_scan_done, ref, result}, %{current_ref: ref} = state) do
    if state.monitor_ref, do: Process.demonitor(state.monitor_ref, [:flush])

    if state.skipped_ticks > 0 do
      Logger.debug("preview scan completed after #{state.skipped_ticks} skipped tick(s)")
    end

    latest_done = Map.get(result, :latest_seen, %{})
    attempted_done = Map.get(result, :last_attempted_at_ms, %{})

    {:noreply,
     %{
       state
       | running?: false,
         current_ref: nil,
         monitor_ref: nil,
         running_started_at_ms: nil,
         skipped_ticks: 0,
         camera_cursor: Map.get(result, :next_camera_cursor, Map.get(state, :camera_cursor, 0)),
         latest_seen: Map.merge(state.latest_seen, latest_done),
         last_attempted_at_ms: Map.merge(state.last_attempted_at_ms, attempted_done),
         last_scan: Map.drop(result, [:latest_seen, :last_attempted_at_ms]),
         total_scans: state.total_scans + 1,
         total_candidates: state.total_candidates + Map.get(result, :candidates, 0),
         total_generated: state.total_generated + Map.get(result, :generated, 0),
         total_failures: state.total_failures + Map.get(result, :failures, 0),
         total_timeouts: state.total_timeouts + Map.get(result, :timeouts, 0)
     }}
  end

  @impl true
  def handle_info({:preview_scan_done, _ref, _latest_done}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(
        {:DOWN, monitor_ref, :process, _pid, reason},
        %{monitor_ref: monitor_ref} = state
      ) do
    if reason != :normal do
      Logger.warning("preview scan stopped unexpectedly: #{inspect(reason)}")

      EventLogStore.append(:warning, "Preview scan stopped unexpectedly: #{inspect(reason)}", %{
        source: "preview_scheduler",
        event: "preview_scan_stopped",
        reason: inspect(reason)
      })
    end

    {:noreply, %{state | running?: false, current_ref: nil, monitor_ref: nil}}
  end

  @impl true
  def handle_info({:DOWN, _monitor_ref, :process, _pid, _reason}, state) do
    {:noreply, state}
  end

  defp run_scan(config, latest_seen, last_attempted_at_ms, camera_cursor) do
    started_at_ms = System.monotonic_time(:millisecond)

    %{
      durationMs: System.monotonic_time(:millisecond) - started_at_ms,
      mode: :commit_driven,
      candidates: 0,
      generated: 0,
      failures: 0,
      timeouts: 0,
      latest_seen: latest_seen,
      next_camera_cursor: camera_cursor,
      cameraInspected: 0,
      cameraTotal: length(config.cameras || []),
      cameraScanLimited: false,
      cameraCandidateLimited: false,
      last_attempted_at_ms: last_attempted_at_ms
    }
  end

  defp max_candidates_per_scan(%{preview_max_candidates_per_scan: value}),
    do: normalize_max_candidates_per_scan(value)

  defp max_candidates_per_scan(_config) do
    :sesame_dvr
    |> Application.get_env(:preview_max_candidates_per_scan, @default_max_candidates_per_scan)
    |> normalize_max_candidates_per_scan()
  end

  defp normalize_max_candidates_per_scan(value) when is_integer(value), do: max(value, 1)
  defp normalize_max_candidates_per_scan(_value), do: @default_max_candidates_per_scan

  defp max_camera_lookups_per_scan(%{preview_max_camera_lookups_per_scan: value}),
    do: normalize_max_camera_lookups_per_scan(value)

  defp max_camera_lookups_per_scan(_config) do
    :sesame_dvr
    |> Application.get_env(
      :preview_max_camera_lookups_per_scan,
      @default_max_camera_lookups_per_scan
    )
    |> normalize_max_camera_lookups_per_scan()
  end

  defp normalize_max_camera_lookups_per_scan(value) when is_integer(value), do: max(value, 1)
  defp normalize_max_camera_lookups_per_scan(_value), do: @default_max_camera_lookups_per_scan

  defp configure_native_preview_queue(config) do
    config
    |> Map.get(:preview_max_concurrency, 1)
    |> FFmpegIngest.preview_intent_configure(
      native_preview_max_workers_per_volume(),
      native_preview_max_retries()
    )

    :ok
  end

  defp native_preview_max_workers_per_volume do
    :sesame_dvr
    |> Application.get_env(:native_preview_intent_workers_per_volume)
    |> env_int_fallback("SESAME_DVR_NATIVE_PREVIEW_INTENT_WORKERS_PER_VOLUME", 1)
    |> normalize_positive_int(1)
  end

  defp native_preview_max_retries do
    :sesame_dvr
    |> Application.get_env(:native_preview_intent_max_retries)
    |> env_int_fallback("SESAME_DVR_NATIVE_PREVIEW_INTENT_MAX_RETRIES", 1)
    |> normalize_non_negative_int(1)
  end

  defp env_int_fallback(value, _env_name, _default) when is_integer(value), do: value

  defp env_int_fallback(_value, env_name, default) do
    case System.get_env(env_name) do
      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {parsed, ""} -> parsed
          _other -> default
        end

      _other ->
        default
    end
  end

  defp normalize_positive_int(value, _default) when is_integer(value) and value > 0, do: value
  defp normalize_positive_int(_value, default), do: default

  defp normalize_non_negative_int(value, _default) when is_integer(value) and value >= 0,
    do: value

  defp normalize_non_negative_int(_value, default), do: default

  defp monotonic_age_ms(nil, _now_ms), do: nil

  defp monotonic_age_ms(started_at_ms, now_ms) when is_integer(started_at_ms),
    do: now_ms - started_at_ms

  defp monotonic_age_ms(_started_at_ms, _now_ms), do: nil

  defp prune_latest_seen(latest_seen, cameras) do
    names = cameras |> Enum.map(& &1.name) |> MapSet.new()

    Map.filter(latest_seen, fn {camera_name, _latest_key} ->
      MapSet.member?(names, camera_name)
    end)
  end

  defp schedule_tick(interval_ms) do
    Process.send_after(self(), :tick, max(interval_ms, 1_000))
  end
end
