defmodule SesameDvr.Timelapse.TranscodeLimiter do
  @moduledoc false

  use GenServer

  @default_max_concurrency 1

  def stats(timeout \\ 500) do
    case Process.whereis(__MODULE__) do
      nil ->
        %{running: false, active: 0, queued: 0, limit: max_concurrency()}

      _pid ->
        GenServer.call(__MODULE__, :stats, timeout)
    end
  catch
    :exit, reason ->
      %{running: false, active: 0, queued: 0, limit: max_concurrency(), error: inspect(reason)}
  end

  def run(fun) when is_function(fun, 0) do
    with :ok <- ensure_started(),
         :ok <- GenServer.call(__MODULE__, :acquire, :infinity) do
      try do
        fun.()
      after
        GenServer.cast(__MODULE__, :release)
      end
    end
  end

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    {:ok, %{active: 0, limit: max_concurrency(), queue: :queue.new()}}
  end

  @impl true
  def handle_call(:acquire, from, state) do
    state = refresh_limit(state)

    if state.active < state.limit do
      {:reply, :ok, %{state | active: state.active + 1}}
    else
      {:noreply, %{state | queue: :queue.in(from, state.queue)}}
    end
  end

  @impl true
  def handle_call(:stats, _from, state) do
    state = refresh_limit(state)

    {:reply,
     %{running: true, active: state.active, queued: :queue.len(state.queue), limit: state.limit},
     state}
  end

  @impl true
  def handle_cast(:release, state) do
    state = refresh_limit(%{state | active: max(state.active - 1, 0)})
    {:noreply, grant_waiting(state)}
  end

  defp grant_waiting(state) do
    if state.active < state.limit do
      case :queue.out(state.queue) do
        {{:value, from}, queue} ->
          GenServer.reply(from, :ok)
          grant_waiting(%{state | active: state.active + 1, queue: queue})

        {:empty, _queue} ->
          state
      end
    else
      state
    end
  end

  defp refresh_limit(state), do: %{state | limit: max_concurrency()}

  defp max_concurrency do
    :sesame_dvr
    |> Application.get_env(:timelapse_transcode_max_concurrency, @default_max_concurrency)
    |> normalize_limit()
  end

  defp normalize_limit(value) when is_integer(value) and value > 0, do: value
  defp normalize_limit(_value), do: @default_max_concurrency

  defp ensure_started do
    case Process.whereis(__MODULE__) do
      nil ->
        case start_link() do
          {:ok, _pid} -> :ok
          {:error, {:already_started, _pid}} -> :ok
          {:error, reason} -> {:error, reason}
        end

      _pid ->
        :ok
    end
  end
end
