defmodule SesameDvr.Previews.Scheduler do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.EventLogStore
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Previews.Generator
  alias SesameDvr.Storage.ActualIndexState

  @default_max_candidates_per_scan 50
  @default_max_camera_lookups_per_scan 64
  @preview_task_timeout_ms 30_000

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

    Logger.debug("preview scan skipped because previous scan is still running (#{skipped_ticks})")
    schedule_tick(config.preview_check_interval)
    {:noreply, %{state | skipped_ticks: skipped_ticks}}
  end

  @impl true
  def handle_info(:tick, state) do
    config = Store.get()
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

    {candidates, next_camera_cursor, scan_stats} =
      preview_candidates(
        config,
        latest_seen,
        last_attempted_at_ms,
        started_at_ms,
        config.preview_min_interval_ms,
        camera_cursor
      )

    :erlang.garbage_collect(self())

    {latest_done, generated, failures, timeouts} =
      candidates
      |> Task.async_stream(
        fn {camera, latest_key, entry} ->
          Process.flag(:priority, :low)
          _ = Generator.generate_async(camera.name, entry)
          {camera.name, latest_key}
        end,
        max_concurrency: max(config.preview_max_concurrency, 1),
        ordered: false,
        timeout: @preview_task_timeout_ms,
        on_timeout: :kill_task
      )
      |> Enum.reduce({%{}, 0, 0, 0}, fn
        {:ok, {camera_name, latest_key}}, {acc, generated, failures, timeouts} ->
          {Map.put(acc, camera_name, latest_key), generated + 1, failures, timeouts}

        {:exit, :timeout}, {acc, generated, failures, timeouts} ->
          {acc, generated, failures + 1, timeouts + 1}

        _other, {acc, generated, failures, timeouts} ->
          {acc, generated, failures + 1, timeouts}
      end)

    %{
      durationMs: System.monotonic_time(:millisecond) - started_at_ms,
      candidates: length(candidates),
      generated: generated,
      failures: failures,
      timeouts: timeouts,
      latest_seen: latest_done,
      next_camera_cursor: next_camera_cursor,
      cameraInspected: Map.get(scan_stats, :camera_inspected, 0),
      cameraTotal: Map.get(scan_stats, :camera_total, 0),
      cameraScanLimited: Map.get(scan_stats, :camera_scan_limited, false),
      cameraCandidateLimited: Map.get(scan_stats, :camera_candidate_limited, false),
      last_attempted_at_ms:
        Map.new(candidates, fn {camera, _latest_key, _entry} ->
          {camera.name, started_at_ms}
        end)
    }
  end

  defp preview_candidates(
         %{storage: %SesameDvr.Config.Storage{}, cameras: cameras} = config,
         latest_seen,
         last_attempted_at_ms,
         now_ms,
         min_interval_ms,
         camera_cursor
       ) do
    volumes = actual_preview_volumes(config)

    config
    |> runtime_preview_cameras(cameras)
    |> preview_candidates_from_latest(
      latest_seen,
      last_attempted_at_ms,
      now_ms,
      min_interval_ms,
      camera_cursor,
      &actual_index_latest_preview_entry(volumes, &1),
      max_candidates_per_scan(config),
      max_camera_lookups_per_scan(config)
    )
  end

  defp preview_candidates(
         %{cameras: cameras} = config,
         latest_seen,
         last_attempted_at_ms,
         now_ms,
         min_interval_ms,
         camera_cursor
       ) do
    preview_candidates_from_segment_index(
      cameras,
      latest_seen,
      last_attempted_at_ms,
      now_ms,
      min_interval_ms,
      camera_cursor,
      max_candidates_per_scan(config),
      max_camera_lookups_per_scan(config)
    )
  end

  defp preview_candidates_from_segment_index(
         cameras,
         latest_seen,
         last_attempted_at_ms,
         now_ms,
         min_interval_ms,
         camera_cursor,
         max_candidates,
         max_camera_lookups
       ) do
    preview_candidates_from_latest(
      cameras,
      latest_seen,
      last_attempted_at_ms,
      now_ms,
      min_interval_ms,
      camera_cursor,
      &segment_index_latest_preview_entry/1,
      max_candidates,
      max_camera_lookups
    )
  end

  defp preview_candidates_from_latest(
         cameras,
         latest_seen,
         last_attempted_at_ms,
         now_ms,
         min_interval_ms,
         camera_cursor,
         latest_preview_entry,
         max_candidates,
         max_camera_lookups
       ) do
    min_interval_ms = max(min_interval_ms, 0)
    max_candidates = normalize_max_candidates_per_scan(max_candidates)
    max_camera_lookups = normalize_max_camera_lookups_per_scan(max_camera_lookups)
    cameras = Enum.filter(cameras, & &1.enabled)
    total = length(cameras)
    cursor = normalize_camera_cursor(camera_cursor, total)
    scan_limit = min(total, max_camera_lookups)

    {candidates, inspected, _count, capped?} =
      cameras
      |> camera_scan_stream(cursor)
      |> Enum.take(scan_limit)
      |> Enum.reduce_while({[], 0, 0, false}, fn camera, {acc, inspected, count, _capped?} ->
        inspected = inspected + 1

        if throttled?(Map.get(last_attempted_at_ms, camera.name), now_ms, min_interval_ms) do
          {:cont, {acc, inspected, count, false}}
        else
          case latest_preview_entry.(camera) do
            nil ->
              {:cont, {acc, inspected, count, false}}

            {latest_key, entry} ->
              cond do
                Map.get(latest_seen, camera.name) == latest_key ->
                  {:cont, {acc, inspected, count, false}}

                count + 1 >= max_candidates ->
                  {:halt, {[{camera, latest_key, entry} | acc], inspected, count + 1, true}}

                true ->
                  {:cont, {[{camera, latest_key, entry} | acc], inspected, count + 1, false}}
              end
          end
        end
      end)

    scan_limited? = total > 0 and inspected >= scan_limit and inspected < total

    next_cursor =
      cond do
        total == 0 -> 0
        capped? or scan_limited? -> rem(cursor + inspected, total)
        true -> 0
      end

    {Enum.reverse(candidates), next_cursor,
     %{
       camera_inspected: inspected,
       camera_total: total,
       camera_scan_limited: scan_limited?,
       camera_candidate_limited: capped?
     }}
  end

  defp camera_scan_stream([], _cursor), do: []

  defp camera_scan_stream(cameras, cursor) do
    cursor = normalize_camera_cursor(cursor, length(cameras))
    Stream.concat(Enum.drop(cameras, cursor), Enum.take(cameras, cursor))
  end

  defp normalize_camera_cursor(_cursor, total) when total <= 0, do: 0

  defp normalize_camera_cursor(cursor, total) when is_integer(cursor) do
    cursor
    |> max(0)
    |> rem(total)
  end

  defp normalize_camera_cursor(_cursor, _total), do: 0

  defp segment_index_latest_preview_entry(%{name: camera_name} = camera) do
    case SegmentIndex.latest_entry(camera_name) do
      %{relative: _relative, unix: _unix, full_path: _full_path} = entry ->
        case Generator.preview_key(camera, entry) do
          nil -> nil
          latest_key -> {latest_key, entry}
        end

      _other ->
        nil
    end
  catch
    :exit, _reason -> nil
  end

  defp actual_index_latest_preview_entry(volumes, %{name: _camera_name} = camera) do
    case ActualIndexState.latest_archive_entry(volumes, camera.name) do
      %{relative: _relative, unix: _unix, full_path: _full_path} = entry ->
        case Generator.preview_key(camera, entry) do
          nil -> nil
          latest_key -> {latest_key, entry}
        end

      _other ->
        segment_index_latest_preview_entry(camera)
    end
  catch
    :exit, _reason -> segment_index_latest_preview_entry(camera)
  end

  defp actual_preview_volumes(%Config{} = config) do
    volumes = Config.storage_volumes(config)

    if LiveBuffer.memory_mode?() do
      [LiveBuffer.memory_volume(config) | volumes]
    else
      volumes
    end
  end

  defp runtime_preview_cameras(_config, cameras) do
    statuses = RuntimeState.runtime_statuses(cameras)

    Enum.filter(cameras, fn camera ->
      case Map.get(statuses, camera.name) do
        %{runtime_desired: true} -> true
        _other -> false
      end
    end)
  catch
    :exit, _reason -> cameras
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

  defp monotonic_age_ms(nil, _now_ms), do: nil

  defp monotonic_age_ms(started_at_ms, now_ms) when is_integer(started_at_ms),
    do: now_ms - started_at_ms

  defp monotonic_age_ms(_started_at_ms, _now_ms), do: nil

  defp throttled?(nil, _now_ms, _min_interval_ms), do: false
  defp throttled?(_last_attempted_at_ms, _now_ms, 0), do: false

  defp throttled?(last_attempted_at_ms, now_ms, min_interval_ms) do
    now_ms - last_attempted_at_ms < min_interval_ms
  end

  defp prune_latest_seen(latest_seen, cameras) do
    names = cameras |> Enum.map(& &1.name) |> MapSet.new()

    Map.filter(latest_seen, fn {camera_name, _latest_key} ->
      MapSet.member?(names, camera_name)
    end)
  end

  defp schedule_tick(interval_ms) do
    Process.send_after(self(), :tick, max(interval_ms, 1_000))
  end

  if Code.ensure_loaded?(Mix) and function_exported?(Mix, :env, 0) and Mix.env() == :test do
    def preview_candidates_from_latest_for_test(
          cameras,
          latest_seen,
          last_attempted_at_ms,
          now_ms,
          min_interval_ms,
          camera_cursor,
          latest_preview_entry,
          max_candidates,
          max_camera_lookups
        ) do
      preview_candidates_from_latest(
        cameras,
        latest_seen,
        last_attempted_at_ms,
        now_ms,
        min_interval_ms,
        camera_cursor,
        latest_preview_entry,
        max_candidates,
        max_camera_lookups
      )
    end
  end
end
