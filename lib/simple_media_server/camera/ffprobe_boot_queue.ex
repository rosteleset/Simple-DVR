defmodule SimpleMediaServer.Camera.FFprobeBootQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Camera.FFprobe
  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.EventLogStore

  @retry_ms 1_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def enqueue_missing(cameras) when is_list(cameras) do
    GenServer.call(__MODULE__, {:enqueue_missing, cameras})
  end

  def status do
    GenServer.call(__MODULE__, :status)
  end

  @impl true
  def init(_opts) do
    {:ok,
     %{
       pending: [],
       running: %{},
       retry_timer: nil,
       started: 0,
       completed: 0,
       finished_logged: false
     }}
  end

  @impl true
  def handle_call({:enqueue_missing, cameras}, _from, state) do
    queued_names = queued_names(state)

    missing =
      cameras
      |> Enum.filter(&probeable?/1)
      |> Enum.reject(&(FFprobeStore.get_current(&1) != nil))
      |> Enum.reject(&MapSet.member?(queued_names, &1.name))

    next_state =
      if missing == [] do
        state
      else
        %{state | pending: state.pending ++ missing, finished_logged: false}
      end

    if missing != [] do
      Logger.info("Queued boot ffprobe for #{length(missing)} cameras without current cache")

      EventLogStore.append(:info, "Queued boot ffprobe for #{length(missing)} cameras", %{
        source: "ffprobe",
        event: "ffprobe_boot_queue_queued",
        cameras: Enum.map(missing, & &1.name)
      })
    end

    next_state = drain(next_state)
    {:reply, status_payload(next_state), next_state}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, status_payload(state), state}
  end

  @impl true
  def handle_info(:retry, state) do
    {:noreply, drain(%{state | retry_timer: nil})}
  end

  @impl true
  def handle_info({:DOWN, ref, :process, _pid, _reason}, state) do
    {camera, running} = Map.pop(state.running, ref)

    next_state =
      state
      |> Map.put(:running, running)
      |> Map.update!(:completed, &(&1 + completion_increment(camera)))
      |> drain()

    {:noreply, next_state}
  end

  defp drain(state) do
    max_concurrency = max_concurrency()
    slots = max(max_concurrency - map_size(state.running), 0)

    state
    |> start_pending(slots, max_concurrency)
    |> maybe_log_finished()
  end

  defp start_pending(state, 0, _max_concurrency), do: state
  defp start_pending(%{pending: []} = state, _slots, _max_concurrency), do: state

  defp start_pending(%{pending: [camera | rest]} = state, slots, max_concurrency) do
    cond do
      FFprobeStore.get_current(camera) != nil ->
        start_pending(%{state | pending: rest}, slots, max_concurrency)

      true ->
        case FFprobe.start_task(camera, min_interval_ms: 0, max_concurrency: max_concurrency) do
          {:ok, pid} ->
            ref = Process.monitor(pid)

            state
            |> Map.put(:pending, rest)
            |> Map.update!(:running, &Map.put(&1, ref, camera))
            |> Map.update!(:started, &(&1 + 1))
            |> start_pending(slots - 1, max_concurrency)

          {:skip, _reason} ->
            schedule_retry(%{state | pending: [camera | rest]})
        end
    end
  end

  defp schedule_retry(%{retry_timer: nil} = state) do
    %{state | retry_timer: Process.send_after(self(), :retry, @retry_ms)}
  end

  defp schedule_retry(state), do: state

  defp queued_names(state) do
    pending_names = Enum.map(state.pending, & &1.name)
    running_names = state.running |> Map.values() |> Enum.map(& &1.name)
    MapSet.new(pending_names ++ running_names)
  end

  defp status_payload(state) do
    %{
      pending: Enum.map(state.pending, & &1.name),
      running: state.running |> Map.values() |> Enum.map(& &1.name),
      started: state.started,
      completed: state.completed
    }
  end

  defp maybe_log_finished(%{pending: [], running: running} = state) when map_size(running) == 0 do
    if state.started > 0 and state.completed >= state.started and not state.finished_logged do
      Logger.info("Boot ffprobe queue completed: #{state.completed} cameras probed")

      EventLogStore.append(:info, "Boot ffprobe queue completed", %{
        source: "ffprobe",
        event: "ffprobe_boot_queue_completed",
        completed: state.completed
      })

      %{state | finished_logged: true}
    else
      state
    end
  end

  defp maybe_log_finished(state), do: state

  defp completion_increment(nil), do: 0
  defp completion_increment(%Camera{}), do: 1

  defp probeable?(%Camera{source: source}) when is_binary(source) do
    String.trim(source) != ""
  end

  defp probeable?(_camera), do: false

  defp max_concurrency do
    Store.get()
    |> Map.get(:ffprobe_max_concurrency)
    |> normalize_max_concurrency()
  end

  defp normalize_max_concurrency(value) when is_integer(value) and value > 0, do: value
  defp normalize_max_concurrency(_value), do: 3
end
