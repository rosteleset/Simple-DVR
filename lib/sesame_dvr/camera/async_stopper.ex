defmodule SesameDvr.Camera.AsyncStopper do
  @moduledoc false

  use GenServer

  alias SesameDvr.Camera.Manager
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.RuntimeEnv

  @default_max_concurrency 20

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def request(camera_name) when is_binary(camera_name) do
    case Process.whereis(__MODULE__) do
      nil ->
        {:error, :not_started}

      _pid ->
        GenServer.cast(__MODULE__, {:request, camera_name})
        :ok
    end
  end

  def stats do
    case Process.whereis(__MODULE__) do
      nil -> %{running: false, pending: 0, active: 0}
      _pid -> GenServer.call(__MODULE__, :stats, 500)
    end
  catch
    :exit, _reason -> %{running: false, pending: 0, active: 0}
  end

  @impl true
  def init(_opts) do
    {:ok,
     %{
       pending: :queue.new(),
       pending_set: MapSet.new(),
       active: %{},
       active_set: MapSet.new(),
       completed: 0,
       failures: 0
     }}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       running: true,
       pending: :queue.len(state.pending),
       active: map_size(state.active),
       completed: state.completed,
       failures: state.failures,
       maxConcurrency: max_concurrency()
     }, state}
  end

  @impl true
  def handle_cast({:request, camera_name}, state) do
    state =
      if MapSet.member?(state.pending_set, camera_name) or
           MapSet.member?(state.active_set, camera_name) do
        state
      else
        %{
          state
          | pending: :queue.in(camera_name, state.pending),
            pending_set: MapSet.put(state.pending_set, camera_name)
        }
      end

    {:noreply, drain(state)}
  end

  @impl true
  def handle_info({ref, result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, finish_worker(ref, result, state) |> drain()}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, state) when is_reference(ref) do
    {:noreply, finish_worker(ref, {:error, reason}, state) |> drain()}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp drain(state) do
    if map_size(state.active) >= max_concurrency() do
      state
    else
      case :queue.out(state.pending) do
        {{:value, camera_name}, pending} ->
          case start_worker(camera_name) do
            {:ok, task} ->
              state
              |> Map.put(:pending, pending)
              |> Map.update!(:pending_set, &MapSet.delete(&1, camera_name))
              |> Map.update!(:active, &Map.put(&1, task.ref, camera_name))
              |> Map.update!(:active_set, &MapSet.put(&1, camera_name))
              |> drain()

            {:error, _reason} ->
              state
              |> Map.put(:pending, pending)
              |> Map.update!(:pending_set, &MapSet.delete(&1, camera_name))
              |> Map.update!(:failures, &(&1 + 1))
              |> drain()
          end

        {:empty, _pending} ->
          state
      end
    end
  end

  defp start_worker(camera_name) do
    case Process.whereis(SesameDvr.BulkTaskSupervisor) do
      nil ->
        {:error, :task_supervisor_not_started}

      _pid ->
        Task.Supervisor.async_nolink(SesameDvr.BulkTaskSupervisor, fn ->
          case RuntimeState.get(camera_name) do
            :stopped -> Manager.stop_runtime(camera_name)
            _other -> :skipped
          end
        end)
        |> then(&{:ok, &1})
    end
  end

  defp finish_worker(ref, result, state) do
    case Map.pop(state.active, ref) do
      {nil, _active} ->
        state

      {camera_name, active} ->
        state
        |> Map.put(:active, active)
        |> Map.update!(:active_set, &MapSet.delete(&1, camera_name))
        |> update_finished_counter(result)
    end
  end

  defp update_finished_counter(state, :ok), do: Map.update!(state, :completed, &(&1 + 1))

  defp update_finished_counter(state, {:error, _reason}),
    do: Map.update!(state, :failures, &(&1 + 1))

  defp update_finished_counter(state, _result), do: Map.update!(state, :completed, &(&1 + 1))

  defp max_concurrency do
    RuntimeEnv.app_env_int(:stream_async_stop_concurrency, @default_max_concurrency, 1)
  end
end
