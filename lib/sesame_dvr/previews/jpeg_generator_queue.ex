defmodule SesameDvr.Previews.JPEGGeneratorQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Store
  alias SesameDvr.Previews.Generator
  alias SesameDvr.RuntimeEnv

  @default_max_pending 5_000
  @default_max_workers 2

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def enqueue(camera_name, %{relative: _relative, full_path: _full_path} = entry, opts \\ [])
      when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:enqueue, camera_name, entry, opts}, 100)
  catch
    :exit, _reason -> :unavailable
  end

  def stats(timeout \\ 100) do
    GenServer.call(__MODULE__, :stats, timeout)
  catch
    :exit, _reason -> %{status: :unavailable}
  end

  def refresh do
    GenServer.cast(__MODULE__, :dispatch)
  catch
    :exit, _reason -> :ok
  end

  @impl true
  def init(opts) do
    {:ok,
     %{
       queue: :queue.new(),
       active: %{},
       seq: 0,
       accepted: 0,
       rejected: 0,
       completed: 0,
       failed: 0,
       unavailable: 0,
       lastMs: 0,
       maxMs: 0,
       lastError: nil,
       max_pending: option_int(opts, :max_pending, @default_max_pending),
       max_workers: option_int(opts, :max_workers, @default_max_workers)
     }}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       pending: :queue.len(state.queue),
       active: map_size(state.active),
       accepted: state.accepted,
       rejected: state.rejected,
       completed: state.completed,
       failed: state.failed,
       unavailable: state.unavailable,
       lastMs: state.lastMs,
       maxMs: state.maxMs,
       lastError: state.lastError,
       maxPending: max_pending(state),
       maxWorkers: max_workers(state)
     }, state}
  end

  def handle_call({:enqueue, camera_name, entry, opts}, _from, state) do
    if :queue.len(state.queue) + map_size(state.active) >= max_pending(state) do
      {:reply, {:error, :queue_full}, %{state | rejected: state.rejected + 1}}
    else
      job = %{
        id: state.seq + 1,
        camera_name: camera_name,
        entry: entry,
        opts: opts,
        queued_at_ms: System.monotonic_time(:millisecond)
      }

      state =
        state
        |> Map.update!(:queue, &:queue.in(job, &1))
        |> Map.update!(:accepted, &(&1 + 1))
        |> Map.put(:seq, job.id)
        |> dispatch()

      {:reply, :ok, state}
    end
  end

  @impl true
  def handle_cast(:dispatch, state) do
    {:noreply, dispatch(state)}
  end

  @impl true
  def handle_info({:jpeg_job_done, pid, result, elapsed_ms}, state) when is_pid(pid) do
    case Map.pop(state.active, pid) do
      {nil, _active} ->
        {:noreply, state}

      {%{monitor: monitor}, active} ->
        Process.demonitor(monitor, [:flush])

        state =
          state
          |> Map.put(:active, active)
          |> complete_job(result, elapsed_ms)
          |> dispatch()

        {:noreply, state}
    end
  end

  def handle_info({:DOWN, monitor, :process, pid, reason}, state) do
    case Map.pop(state.active, pid) do
      {nil, _active} ->
        {:noreply, state}

      {%{monitor: ^monitor}, active} ->
        state =
          state
          |> Map.put(:active, active)
          |> Map.update!(:failed, &(&1 + 1))
          |> Map.put(:lastError, inspect(reason))
          |> dispatch()

        {:noreply, state}
    end
  end

  defp dispatch(state) do
    cond do
      map_size(state.active) >= max_workers(state) ->
        state

      :queue.is_empty(state.queue) ->
        state

      true ->
        {{:value, job}, queue} = :queue.out(state.queue)

        case start_worker(job) do
          {:ok, pid, monitor} ->
            state
            |> Map.put(:queue, queue)
            |> Map.update!(:active, &Map.put(&1, pid, Map.put(job, :monitor, monitor)))
            |> dispatch()

          {:error, reason} ->
            state
            |> Map.put(:queue, queue)
            |> Map.update!(:unavailable, &(&1 + 1))
            |> Map.put(:lastError, inspect(reason))
            |> dispatch()
        end
    end
  end

  defp start_worker(job) do
    server = self()

    case Task.Supervisor.start_child(SesameDvr.PreviewTaskSupervisor, fn ->
           started = System.monotonic_time(:millisecond)

           result =
             try do
               Generator.generate(job.camera_name, job.entry, :jpg)
             rescue
               error -> {:error, Exception.message(error)}
             catch
               kind, reason -> {:error, {kind, reason}}
             end

           elapsed = System.monotonic_time(:millisecond) - started
           send(server, {:jpeg_job_done, self(), result, elapsed})
         end) do
      {:ok, pid} ->
        {:ok, pid, Process.monitor(pid)}

      {:error, reason} ->
        Logger.debug("jpeg preview worker start failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp complete_job(state, :ok, elapsed_ms) do
    state
    |> Map.update!(:completed, &(&1 + 1))
    |> Map.put(:lastMs, elapsed_ms)
    |> Map.update!(:maxMs, &max(&1, elapsed_ms))
  end

  defp complete_job(state, {:error, reason}, elapsed_ms) do
    state
    |> Map.update!(:failed, &(&1 + 1))
    |> Map.put(:lastMs, elapsed_ms)
    |> Map.update!(:maxMs, &max(&1, elapsed_ms))
    |> Map.put(:lastError, inspect(reason))
  end

  defp complete_job(state, _other, elapsed_ms) do
    state
    |> Map.update!(:completed, &(&1 + 1))
    |> Map.put(:lastMs, elapsed_ms)
    |> Map.update!(:maxMs, &max(&1, elapsed_ms))
  end

  defp max_pending(state) do
    app_int(:jpeg_preview_queue_max_pending, state.max_pending)
  end

  defp max_workers(state) do
    case Process.whereis(Store) do
      pid when is_pid(pid) ->
        Store.get()
        |> Map.get(:preview_max_concurrency, state.max_workers)
        |> normalize_int(state.max_workers)

      _other ->
        state.max_workers
    end
  end

  defp option_int(opts, key, default) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default)
  end

  defp app_int(key, default) do
    key
    |> RuntimeEnv.app_or_system_env(default)
    |> normalize_int(default)
  end

  defp normalize_int(value, _default) when is_integer(value), do: max(value, 0)

  defp normalize_int(value, default) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} -> max(parsed, 0)
      _other -> default
    end
  end

  defp normalize_int(_value, default), do: default
end
