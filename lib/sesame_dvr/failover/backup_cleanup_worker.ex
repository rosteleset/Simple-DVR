defmodule SesameDvr.Failover.BackupCleanupWorker do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.Store
  alias SesameDvr.Failover.BackupCleanup
  alias SesameDvr.Failover.Feature

  @initial_delay_ms 30_000
  @default_poll_ms 300_000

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
    {:ok, %{streams: %{}}}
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
          {entry, state} = run_cleanup(config, camera, state)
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
      poll_backup_cleanup_streams(state)
    end
  end

  defp poll_backup_cleanup_streams(state) do
    config = Store.get()

    state =
      config.cameras
      |> Enum.filter(&backup_stream?/1)
      |> Enum.reduce(state, fn camera, state ->
        {_entry, state} = run_cleanup(config, camera, state)
        state
      end)
      |> prune_removed_streams(config.cameras)

    schedule(@default_poll_ms)
    {:noreply, state, :hibernate}
  end

  defp schedule(delay_ms) do
    Process.send_after(self(), :tick, max(delay_ms, 1_000))
  end

  defp backup_stream?(%Camera{failover: %Failover{mode: "backup"}}), do: true
  defp backup_stream?(_camera), do: false

  defp run_cleanup(config, %Camera{} = camera, state) do
    now_ms = System.system_time(:millisecond)

    result =
      BackupCleanup.run_once(camera,
        config: config,
        now_unix: div(now_ms, 1_000)
      )

    entry = cleanup_entry(result, now_ms)
    state = put_in(state, [:streams, camera.name], entry)
    {entry, state}
  end

  defp cleanup_entry({:ok, summary}, now_ms) do
    %{
      status: "ok",
      lastRunAtMs: now_ms,
      nextPollIntervalSec: div(@default_poll_ms, 1_000),
      summary: summary
    }
  end

  defp cleanup_entry({:error, reason}, now_ms) do
    %{
      status: "error",
      lastRunAtMs: now_ms,
      nextPollIntervalSec: div(@default_poll_ms, 1_000),
      error: inspect(reason)
    }
  end

  defp prune_removed_streams(state, cameras) do
    names = cameras |> Enum.map(& &1.name) |> MapSet.new()
    streams = Map.filter(state.streams, fn {name, _entry} -> MapSet.member?(names, name) end)
    %{state | streams: streams}
  end
end
