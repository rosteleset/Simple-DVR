defmodule SesameDvr.Camera.FFmpegStartGate do
  @moduledoc false

  use GenServer

  @default_max_concurrent 32
  @env_max_concurrent "SESAME_DVR_FFMPEG_START_CONCURRENCY"

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def request(camera_name, caller \\ self(), server \\ __MODULE__) do
    ref = make_ref()

    case server_pid(server) do
      pid when is_pid(pid) ->
        GenServer.cast(pid, {:request, caller, ref, camera_name})

      _other ->
        send(caller, {:ffmpeg_start_gate_granted, ref})
    end

    ref
  end

  def release(ref, server \\ __MODULE__)

  def release(ref, server) when is_reference(ref) do
    case server_pid(server) do
      pid when is_pid(pid) -> GenServer.cast(pid, {:release, ref})
      _other -> :ok
    end
  end

  def release(_ref, _server), do: :ok

  def cancel(ref) when is_reference(ref), do: release(ref)
  def cancel(_ref), do: :ok

  @impl true
  def init(opts) do
    {:ok,
     %{
       max_concurrent:
         option_int(
           opts,
           :max_concurrent,
           env_int(@env_max_concurrent) ||
             Application.get_env(:sesame_dvr, :ffmpeg_start_concurrency, @default_max_concurrent),
           1
         ),
       queue: :queue.new(),
       in_flight: MapSet.new(),
       monitors: %{}
     }}
  end

  @impl true
  def handle_cast({:request, caller, ref, _camera_name}, state)
      when is_pid(caller) and is_reference(ref) do
    monitor = Process.monitor(caller)

    state
    |> put_in([:monitors, ref], monitor)
    |> enqueue_request(caller, ref)
    |> grant_available_slots()
    |> then(&{:noreply, &1})
  end

  def handle_cast({:release, ref}, state) when is_reference(ref) do
    state
    |> release_ref(ref)
    |> grant_available_slots()
    |> then(&{:noreply, &1})
  end

  def handle_cast(_message, state), do: {:noreply, state}

  @impl true
  def handle_info({:DOWN, monitor, :process, _pid, _reason}, state) do
    state =
      state.monitors
      |> Enum.filter(fn {_ref, ref_monitor} -> ref_monitor == monitor end)
      |> Enum.reduce(state, fn {ref, _monitor}, acc -> release_ref(acc, ref) end)

    {:noreply, grant_available_slots(state)}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp enqueue_request(state, caller, ref) do
    %{state | queue: :queue.in({caller, ref}, state.queue)}
  end

  defp grant_available_slots(state) do
    cond do
      MapSet.size(state.in_flight) >= state.max_concurrent ->
        state

      :queue.is_empty(state.queue) ->
        state

      true ->
        case :queue.out(state.queue) do
          {{:value, {caller, ref}}, queue} ->
            state = %{state | queue: queue}

            if Process.alive?(caller) do
              send(caller, {:ffmpeg_start_gate_granted, ref})

              state
              |> Map.update!(:in_flight, &MapSet.put(&1, ref))
              |> grant_available_slots()
            else
              state
              |> release_ref(ref)
              |> grant_available_slots()
            end

          {:empty, _queue} ->
            state
        end
    end
  end

  defp release_ref(state, ref) do
    state
    |> release_monitor(ref)
    |> Map.update!(:in_flight, &MapSet.delete(&1, ref))
    |> Map.update!(:queue, &drop_queued_ref(&1, ref))
  end

  defp release_monitor(state, ref) do
    case Map.pop(state.monitors, ref) do
      {nil, monitors} ->
        %{state | monitors: monitors}

      {monitor, monitors} ->
        Process.demonitor(monitor, [:flush])
        %{state | monitors: monitors}
    end
  end

  defp drop_queued_ref(queue, ref) do
    queue
    |> :queue.to_list()
    |> Enum.reject(fn {_caller, queued_ref} -> queued_ref == ref end)
    |> :queue.from_list()
  end

  defp option_int(opts, key, default, min) do
    case Keyword.get(opts, key, default) do
      value when is_integer(value) -> max(value, min)
      value when is_float(value) -> value |> trunc() |> max(min)
      _other -> max(default, min)
    end
  end

  defp env_int(name) do
    case System.get_env(name) do
      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {int, ""} -> int
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp server_pid(pid) when is_pid(pid), do: pid
  defp server_pid(name) when is_atom(name), do: Process.whereis(name)
  defp server_pid(_server), do: nil
end
