defmodule SesameDvr.Web.PlaybackWarningThrottle do
  @moduledoc false

  use GenServer

  @cleanup_interval_ms :timer.minutes(10)
  @max_age_ms :timer.minutes(30)
  @throttle_ms :timer.minutes(1)

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def allow?(camera_name, params) when is_map(params) do
    GenServer.call(__MODULE__, {:allow, warning_key(camera_name, params), now_ms()}, 1_000)
  catch
    :exit, _reason -> {:log, 0}
  end

  @impl true
  def init(state) do
    schedule_cleanup()
    {:ok, state}
  end

  @impl true
  def handle_call({:allow, key, now}, _from, state) do
    case Map.get(state, key) do
      %{last_ms: last_ms, suppressed: suppressed} when now - last_ms < @throttle_ms ->
        state = Map.put(state, key, %{last_ms: last_ms, suppressed: suppressed + 1})
        {:reply, :skip, state}

      %{suppressed: suppressed} ->
        state = Map.put(state, key, %{last_ms: now, suppressed: 0})
        {:reply, {:log, suppressed}, state}

      nil ->
        state = Map.put(state, key, %{last_ms: now, suppressed: 0})
        {:reply, {:log, 0}, state}
    end
  end

  @impl true
  def handle_info(:cleanup, state) do
    cutoff = now_ms() - @max_age_ms

    state =
      state
      |> Enum.reject(fn {_key, %{last_ms: last_ms}} ->
        last_ms < cutoff
      end)
      |> Map.new()

    schedule_cleanup()
    {:noreply, state}
  end

  defp schedule_cleanup do
    Process.send_after(self(), :cleanup, @cleanup_interval_ms)
  end

  defp warning_key(camera_name, params) do
    {
      normalized(camera_name),
      normalized(params["reason"]),
      normalized(params["mode"])
    }
  end

  defp normalized(nil), do: ""

  defp normalized(value) do
    value
    |> to_string()
    |> String.trim()
    |> String.downcase()
    |> String.slice(0, 80)
  end

  defp now_ms, do: System.monotonic_time(:millisecond)
end
