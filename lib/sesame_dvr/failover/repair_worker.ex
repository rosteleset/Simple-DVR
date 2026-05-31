defmodule SesameDvr.Failover.RepairWorker do
  @moduledoc false

  use GenServer

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Failover.Feature
  alias SesameDvr.Failover.Repair

  @initial_delay_ms 15_000
  @default_poll_ms 60_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def status(camera_name) when is_binary(camera_name) do
    case Process.whereis(__MODULE__) do
      pid when is_pid(pid) -> GenServer.call(pid, {:status, camera_name}, 500)
      _other -> nil
    end
  catch
    :exit, _reason -> nil
  end

  def run_now(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:run_now, camera_name}, :infinity)
  end

  @impl true
  def init(_opts) do
    schedule(@initial_delay_ms)
    {:ok, %{streams: %{}, timer: nil}}
  end

  @impl true
  def handle_call({:status, camera_name}, _from, state) do
    {:reply, Map.get(state.streams, camera_name), state}
  end

  def handle_call({:run_now, camera_name}, _from, state) do
    config = Store.get()

    with :ok <- Feature.require_enabled() do
      case Enum.find(config.cameras, &(&1.name == camera_name)) do
        %Camera{} = camera ->
          {entry, state} = run_repair(config, camera, state, auto: false)
          {:reply, entry, state}

        _other ->
          {:reply, %{status: "not_found"}, state}
      end
    else
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  @impl true
  def handle_info(:tick, state) do
    if Feature.require_enabled() != :ok do
      schedule(@default_poll_ms)
      {:noreply, state, :hibernate}
    else
      poll_repair_streams(state)
    end
  end

  defp poll_repair_streams(state) do
    config = Store.get()

    {state, next_delay_ms} =
      config.cameras
      |> Enum.filter(&repair_stream_configured?/1)
      |> Enum.reduce({state, nil}, fn camera, {state, delay} ->
        {entry, state} = maybe_run_repair(config, camera, state)
        {state, min_delay(delay, poll_delay(entry, camera))}
      end)

    streams = prune_removed_streams(state.streams, config.cameras)
    schedule(next_delay_ms || @default_poll_ms)
    {:noreply, %{state | streams: streams}, :hibernate}
  end

  defp schedule(delay_ms) do
    Process.send_after(self(), :tick, max(delay_ms, 1_000))
  end

  defp repair_stream_configured?(%Camera{
         failover: %Failover{mode: "master", repair_enabled: true}
       }),
       do: true

  defp repair_stream_configured?(_camera), do: false

  defp maybe_run_repair(config, %Camera{} = camera, state) do
    runtime = RuntimeState.runtime_status(camera)

    if Map.get(runtime, :runtime_desired) == true do
      maybe_run_active_repair(config, camera, runtime, state)
    else
      entry = paused_entry(camera, System.system_time(:millisecond))
      state = put_in(state, [:streams, camera.name], entry)
      {entry, state}
    end
  end

  defp maybe_run_active_repair(config, %Camera{} = camera, runtime, state) do
    now_ms = System.system_time(:millisecond)
    latest_segment_unix_ms = latest_segment_unix_ms(camera.name)
    previous = Map.get(state.streams, camera.name)

    cond do
      caught_up_idle?(previous, camera, runtime, latest_segment_unix_ms, now_ms) ->
        entry = caught_up_entry(camera, previous, runtime, latest_segment_unix_ms, now_ms)
        state = put_in(state, [:streams, camera.name], entry)
        {entry, state}

      waiting_for_master_recovery?(previous, camera, runtime, latest_segment_unix_ms, now_ms) ->
        entry = waiting_master_recovery_entry(camera, previous, runtime, latest_segment_unix_ms, now_ms)
        state = put_in(state, [:streams, camera.name], entry)
        {entry, state}

      true ->
        run_repair(config, camera, state,
          auto: true,
          runtime_marker: runtime_marker(runtime),
          latest_segment_unix_ms: latest_segment_unix_ms
        )
    end
  end

  defp run_repair(config, %Camera{} = camera, state, opts) do
    now_ms = System.system_time(:millisecond)

    result =
      run_repair_operation(
        camera,
        Keyword.merge([config: config, now_unix: div(now_ms, 1_000)], opts)
      )

    runtime_marker = Keyword.get(opts, :runtime_marker) || runtime_marker(RuntimeState.runtime_status(camera))
    latest_segment_unix_ms = Keyword.get(opts, :latest_segment_unix_ms) || latest_segment_unix_ms(camera.name)
    entry = repair_entry(camera, result, now_ms, runtime_marker, latest_segment_unix_ms)
    state = put_in(state, [:streams, camera.name], entry)
    {entry, state}
  end

  defp run_repair_operation(%Camera{} = camera, opts) do
    case Application.get_env(:sesame_dvr, :failover_repair_run_fun) do
      fun when is_function(fun, 2) -> fun.(camera, opts)
      _other -> Repair.run_once(camera, opts)
    end
  end

  defp paused_entry(%Camera{} = camera, now_ms) do
    %{
      status: "paused",
      reason: "runtime_stopped",
      lastRunAtMs: now_ms,
      nextPollIntervalSec: camera.failover.repair_poll_interval_sec
    }
  end

  defp caught_up_entry(%Camera{} = camera, previous, runtime, latest_segment_unix_ms, now_ms) do
    previous = previous || %{}

    %{
      status: "caught_up",
      reason: "master_current",
      lastRunAtMs: Map.get(previous, :lastRunAtMs),
      lastCheckedAtMs: now_ms,
      nextPollIntervalSec: camera.failover.repair_poll_interval_sec,
      runtimeMarker: runtime_marker(runtime),
      latestSegmentUnixMs: latest_segment_unix_ms,
      summary: Map.get(previous, :summary)
    }
    |> drop_nil_values()
  end

  defp waiting_master_recovery_entry(
         %Camera{} = camera,
         previous,
         runtime,
         latest_segment_unix_ms,
         now_ms
       ) do
    previous = previous || %{}

    %{
      status: "waiting_master_recovery",
      reason: "master_not_fresh",
      lastRunAtMs: Map.get(previous, :lastRunAtMs),
      lastCheckedAtMs: now_ms,
      nextPollIntervalSec: camera.failover.repair_poll_interval_sec,
      runtimeMarker: runtime_marker(runtime),
      latestSegmentUnixMs: latest_segment_unix_ms,
      summary: Map.get(previous, :summary)
    }
    |> drop_nil_values()
  end

  defp repair_entry(%Camera{} = camera, {:ok, summary}, now_ms, runtime_marker, latest_segment_unix_ms) do
    %{
      status: repair_status(summary),
      lastRunAtMs: now_ms,
      lastCheckedAtMs: now_ms,
      nextPollIntervalSec: camera.failover.repair_poll_interval_sec,
      runtimeMarker: runtime_marker,
      latestSegmentUnixMs: latest_segment_unix_ms,
      summary: Map.drop(summary, [:results])
    }
    |> drop_nil_values()
  end

  defp repair_entry(%Camera{} = camera, {:error, reason}, now_ms, runtime_marker, latest_segment_unix_ms) do
    %{
      status: "error",
      lastRunAtMs: now_ms,
      lastCheckedAtMs: now_ms,
      nextPollIntervalSec: camera.failover.repair_poll_interval_sec,
      runtimeMarker: runtime_marker,
      latestSegmentUnixMs: latest_segment_unix_ms,
      error: inspect(reason)
    }
    |> drop_nil_values()
  end

  defp poll_delay(_entry, %Camera{failover: %Failover{} = failover}) do
    max(failover.repair_poll_interval_sec, 1) * 1_000
  end

  defp caught_up_idle?(previous, %Camera{} = camera, runtime, latest_segment_unix_ms, now_ms) do
    caught_up_entry?(previous) and
      Map.get(previous, :runtimeMarker) == runtime_marker(runtime) and
      master_fresh?(camera, latest_segment_unix_ms, now_ms)
  end

  defp waiting_for_master_recovery?(previous, %Camera{} = camera, _runtime, latest_segment_unix_ms, now_ms) do
    previous_waiting_or_caught_up?(previous) and
      not master_fresh?(camera, latest_segment_unix_ms, now_ms)
  end

  defp previous_waiting_or_caught_up?(%{status: status})
       when status in ["caught_up", "waiting_master_recovery"],
       do: true

  defp previous_waiting_or_caught_up?(_previous), do: false

  defp caught_up_entry?(%{status: "caught_up"}), do: true
  defp caught_up_entry?(_previous), do: false

  defp repair_status(summary) when is_map(summary) do
    if repair_caught_up?(summary), do: "caught_up", else: "ok"
  end

  defp repair_status(_summary), do: "ok"

  defp repair_caught_up?(summary) when is_map(summary) do
    missing = int_summary_value(summary, :missingSegments)
    imported = int_summary_value(summary, :importedSegments)
    skipped = int_summary_value(summary, :skippedSegments)
    failed = int_summary_value(summary, :failedSegments)
    overlap = int_summary_value(summary, :overlapSegments)
    repair_skipped = max(skipped - overlap, 0)

    failed == 0 and missing <= imported + repair_skipped
  end

  defp int_summary_value(summary, key) do
    case Map.get(summary, key) do
      value when is_integer(value) and value >= 0 -> value
      _other -> 0
    end
  end

  defp runtime_marker(runtime) when is_map(runtime) do
    %{
      running: Map.get(runtime, :running) == true,
      runtimeOverride: Map.get(runtime, :runtime_override),
      ffmpegStartedAtUnix: Map.get(runtime, :ffmpeg_started_at_unix)
    }
    |> drop_nil_values()
  end

  defp master_fresh?(%Camera{} = camera, latest_segment_unix_ms, now_ms)
       when is_integer(latest_segment_unix_ms) do
    stale_ms = max(camera.failover.master_fresh_segment_max_age_sec, 1) * 1_000
    now_ms - latest_segment_unix_ms <= stale_ms
  end

  defp master_fresh?(_camera, _latest_segment_unix_ms, _now_ms), do: false

  defp latest_segment_unix_ms(camera_name) when is_binary(camera_name) do
    newer_unix_ms(
      DiskFlowMetrics.archive_stream_last_segment_unix_ms(camera_name),
      segment_index_latest_unix_ms(camera_name)
    )
  end

  defp segment_index_latest_unix_ms(camera_name) do
    case SegmentIndex.latest_entry(camera_name) do
      %{unix_ms: unix_ms} when is_integer(unix_ms) -> unix_ms
      %{unix: unix} when is_integer(unix) -> unix * 1_000
      _other -> nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp newer_unix_ms(left, right) when is_integer(left) and is_integer(right), do: max(left, right)
  defp newer_unix_ms(left, _right) when is_integer(left), do: left
  defp newer_unix_ms(_left, right) when is_integer(right), do: right
  defp newer_unix_ms(_left, _right), do: nil

  defp prune_removed_streams(streams, cameras) do
    names = cameras |> Enum.map(& &1.name) |> MapSet.new()
    Map.filter(streams, fn {name, _entry} -> MapSet.member?(names, name) end)
  end

  defp min_delay(nil, delay), do: delay
  defp min_delay(left, right), do: min(left, right)

  defp drop_nil_values(map) when is_map(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end
end
