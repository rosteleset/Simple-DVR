defmodule SesameDvr.Failover.RepairWorker do
  @moduledoc false

  use GenServer

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.Store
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
    if repair_runtime_desired?(camera) do
      run_repair(config, camera, state, auto: true)
    else
      entry = paused_entry(camera, System.system_time(:millisecond))
      state = put_in(state, [:streams, camera.name], entry)
      {entry, state}
    end
  end

  defp repair_runtime_desired?(%Camera{} = camera) do
    RuntimeState.runtime_status(camera)
    |> Map.get(:runtime_desired)
    |> Kernel.==(true)
  end

  defp run_repair(config, %Camera{} = camera, state, opts) do
    now_ms = System.system_time(:millisecond)

    result =
      run_repair_operation(
        camera,
        Keyword.merge([config: config, now_unix: div(now_ms, 1_000)], opts)
      )

    entry = repair_entry(camera, result, now_ms)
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

  defp repair_entry(%Camera{} = camera, {:ok, summary}, now_ms) do
    %{
      status: "ok",
      lastRunAtMs: now_ms,
      nextPollIntervalSec: camera.failover.repair_poll_interval_sec,
      summary: Map.drop(summary, [:results])
    }
  end

  defp repair_entry(%Camera{} = camera, {:error, reason}, now_ms) do
    %{
      status: "error",
      lastRunAtMs: now_ms,
      nextPollIntervalSec: camera.failover.repair_poll_interval_sec,
      error: inspect(reason)
    }
  end

  defp poll_delay(_entry, %Camera{failover: %Failover{} = failover}) do
    max(failover.repair_poll_interval_sec, 1) * 1_000
  end

  defp prune_removed_streams(streams, cameras) do
    names = cameras |> Enum.map(& &1.name) |> MapSet.new()
    Map.filter(streams, fn {name, _entry} -> MapSet.member?(names, name) end)
  end

  defp min_delay(nil, delay), do: delay
  defp min_delay(left, right), do: min(left, right)
end
