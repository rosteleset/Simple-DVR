defmodule SesameDvr.Web.PlaybackWarningThrottle do
  @moduledoc false

  use GenServer

  @cleanup_interval_ms :timer.minutes(10)
  @active_window_ms :timer.minutes(5)
  @max_age_ms :timer.minutes(30)
  @throttle_ms :timer.minutes(1)

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def allow?(camera_name, params) when is_map(params) do
    GenServer.call(
      __MODULE__,
      {:allow, warning_key(camera_name, params), camera_name, params, now_ms(), now_unix()},
      1_000
    )
  catch
    :exit, _reason -> {:log, 0}
  end

  def stream_warning_summaries(camera_names) when is_list(camera_names) do
    GenServer.call(__MODULE__, {:stream_warning_summaries, camera_names, now_ms()}, 1_000)
  catch
    :exit, _reason -> %{}
  end

  @impl true
  def init(state) do
    schedule_cleanup()
    {:ok, state}
  end

  @impl true
  def handle_call({:allow, key, camera_name, params, now_ms, now_unix}, _from, state) do
    attrs = warning_attrs(camera_name, params, now_ms, now_unix)

    case Map.get(state, key) do
      %{last_ms: last_ms} = existing when now_ms - last_ms < @throttle_ms ->
        suppressed = Map.get(existing, :suppressed, 0)
        count = active_count(existing, now_ms)

        state =
          Map.put(
            state,
            key,
            existing
            |> Map.merge(attrs)
            |> Map.merge(%{last_ms: last_ms, suppressed: suppressed + 1, count: count + 1})
          )

        {:reply, :skip, state}

      existing when is_map(existing) ->
        suppressed = Map.get(existing, :suppressed, 0)
        count = active_count(existing, now_ms)

        state =
          Map.put(
            state,
            key,
            existing
            |> Map.merge(attrs)
            |> Map.merge(%{last_ms: now_ms, suppressed: 0, count: count + 1})
          )

        {:reply, {:log, suppressed}, state}

      nil ->
        state =
          Map.put(state, key, Map.merge(attrs, %{last_ms: now_ms, suppressed: 0, count: 1}))

        {:reply, {:log, 0}, state}
    end
  end

  @impl true
  def handle_call({:stream_warning_summaries, camera_names, now}, _from, state) do
    camera_names = MapSet.new(camera_names)
    cutoff = now - @active_window_ms

    summaries =
      state
      |> Map.values()
      |> Enum.filter(fn warning ->
        MapSet.member?(camera_names, Map.get(warning, :camera_name)) and
          Map.get(warning, :last_seen_ms, 0) >= cutoff
      end)
      |> Enum.group_by(&Map.get(&1, :camera_name))
      |> Map.new(fn {camera_name, warnings} ->
        latest = Enum.max_by(warnings, &Map.get(&1, :last_seen_ms, 0))

        {camera_name,
         %{
           active: true,
           count: Enum.reduce(warnings, 0, &(Map.get(&1, :count, 1) + &2)),
           source: "playback",
           sources: ["playback"],
           lastAtUnix: Map.get(latest, :last_seen_unix),
           lastReason: Map.get(latest, :reason),
           lastMode: Map.get(latest, :mode)
         }}
      end)

    {:reply, summaries, state}
  end

  @impl true
  def handle_info(:cleanup, state) do
    cutoff = now_ms() - @max_age_ms

    state =
      state
      |> Enum.reject(fn {_key, warning} ->
        Map.get(warning, :last_seen_ms, Map.get(warning, :last_ms, 0)) < cutoff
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
  defp now_unix, do: System.system_time(:second)

  defp active_count(existing, now_ms) do
    if now_ms - Map.get(existing, :last_seen_ms, 0) > @active_window_ms do
      0
    else
      Map.get(existing, :count, 1)
    end
  end

  defp warning_attrs(camera_name, params, now_ms, now_unix) do
    %{
      camera_name: camera_name,
      reason: normalized(params["reason"]),
      mode: normalized(params["mode"]),
      last_seen_ms: now_ms,
      last_seen_unix: now_unix
    }
  end
end
