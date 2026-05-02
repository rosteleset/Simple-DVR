defmodule SimpleMediaServer.Onvif.EventSubscriber do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Config.OnvifDevice
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Names
  alias SimpleMediaServer.Onvif.EventStore
  alias SimpleMediaServer.Onvif.Events

  @pull_interval_ms 5_000
  @min_pull_interval_ms 500
  @max_pull_interval_ms 600_000
  @retry_delay_ms 10_000

  def start_link(%OnvifDevice{} = device) do
    GenServer.start_link(__MODULE__, device, name: Names.onvif_event_subscriber(device.id))
  end

  def child_spec(%OnvifDevice{} = device) do
    %{
      id: {:onvif_event_subscriber, device.id},
      start: {__MODULE__, :start_link, [device]},
      restart: :transient,
      shutdown: 5_000,
      type: :worker
    }
  end

  def start(%OnvifDevice{} = device) do
    case DynamicSupervisor.start_child(
           SimpleMediaServer.OnvifEventDynamicSupervisor,
           child_spec(device)
         ) do
      {:ok, pid} -> {:ok, GenServer.call(pid, :status)}
      {:error, {:already_started, pid}} -> {:ok, GenServer.call(pid, :status)}
      {:error, reason} -> {:error, reason}
    end
  end

  def stop(device_id) when is_binary(device_id) do
    case lookup(device_id) do
      {:ok, pid} ->
        DynamicSupervisor.terminate_child(SimpleMediaServer.OnvifEventDynamicSupervisor, pid)

      :error ->
        :ok
    end
  end

  def status(device_id) when is_binary(device_id) do
    case lookup(device_id) do
      {:ok, pid} -> GenServer.call(pid, :status, 1_000)
      :error -> %{state: "stopped", running: false}
    end
  catch
    :exit, _reason -> %{state: "unknown", running: false}
  end

  def filter_motion_transitions(events, last_motion_state \\ %{})
      when is_list(events) and is_map(last_motion_state) do
    {stored, motion_state, dropped} =
      Enum.reduce(events, {[], last_motion_state, 0}, fn event, {stored, motion_state, dropped} ->
        case motion_state_value(event) do
          motion when is_boolean(motion) ->
            key = motion_state_key(event)
            previous = Map.get(motion_state, key, :unknown)
            motion_state = Map.put(motion_state, key, motion)

            cond do
              previous == motion ->
                {stored, motion_state, dropped + 1}

              previous == :unknown ->
                {[put_motion_transition(event, nil, motion) | stored], motion_state, dropped}

              true ->
                {[put_motion_transition(event, previous, motion) | stored], motion_state, dropped}
            end

          _other ->
            {stored, motion_state, dropped + 1}
        end
      end)

    {Enum.reverse(stored), motion_state, dropped}
  end

  @impl true
  def init(%OnvifDevice{} = device) do
    Process.flag(:fullsweep_after, 10)
    send(self(), :connect)

    {:ok,
     %{
       device: device,
       state: "connecting",
       subscription: nil,
       started_at: DateTime.utc_now() |> DateTime.to_iso8601(),
       connected_at: nil,
       last_pull_at: nil,
       last_event_at: nil,
       last_error: nil,
       received: 0,
       stored: 0,
       dropped_repeats: 0,
       motion_state: %{},
       pull_interval_ms: pull_interval_ms(device),
       filtered: nil
     }}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, status_map(state), state}
  end

  @impl true
  def handle_info(:connect, state) do
    case Events.create_subscription(state.device) do
      {:ok, subscription} ->
        EventLogStore.append(
          :info,
          "ONVIF motion events subscription started: #{state.device.host}",
          %{
            source: "onvif",
            event: "onvif_events_subscription_started",
            id: state.device.id,
            host: state.device.host,
            filtered: subscription.filtered
          }
        )

        next_state = %{
          state
          | state: "running",
            subscription: subscription,
            connected_at: DateTime.utc_now() |> DateTime.to_iso8601(),
            last_error: nil,
            filtered: subscription.filtered
        }

        Process.send_after(self(), :pull, 0)
        {:noreply, next_state}

      {:error, reason} ->
        EventLogStore.append(
          :warning,
          "ONVIF motion events subscription failed: #{inspect(reason)}",
          %{
            source: "onvif",
            event: "onvif_events_subscription_failed",
            id: state.device.id,
            host: state.device.host,
            reason: inspect(reason)
          }
        )

        Process.send_after(self(), :connect, @retry_delay_ms)
        {:noreply, %{state | state: "error", last_error: inspect(reason), subscription: nil}}
    end
  end

  @impl true
  def handle_info(:pull, %{subscription: nil} = state) do
    Process.send_after(self(), :connect, @retry_delay_ms)
    {:noreply, %{state | state: "connecting"}}
  end

  @impl true
  def handle_info(:pull, state) do
    case Events.pull_messages(state.device, state.subscription) do
      {:ok, events} ->
        received_at = DateTime.utc_now() |> DateTime.to_iso8601()

        {stored_events, motion_state, dropped} =
          filter_motion_transitions(events, state.motion_state)

        Enum.each(stored_events, fn event ->
          EventStore.append(
            state.device.id,
            Map.put_new(event, :receivedAt, received_at),
            event_retention_days(state.device)
          )
        end)

        next_state = %{
          state
          | state: "running",
            last_pull_at: received_at,
            last_event_at: if(stored_events == [], do: state.last_event_at, else: received_at),
            last_error: nil,
            received: state.received + length(events),
            stored: state.stored + length(stored_events),
            dropped_repeats: state.dropped_repeats + dropped,
            motion_state: motion_state
        }

        # The next poll is scheduled only after the current PullMessages request
        # has returned, so one device never has overlapping ONVIF event pulls.
        Process.send_after(self(), :pull, state.pull_interval_ms)
        {:noreply, next_state}

      {:error, reason} ->
        if pull_timeout?(reason) do
          pulled_at = DateTime.utc_now() |> DateTime.to_iso8601()

          # Some ONVIF PullPoint implementations long-poll and return no body
          # before the HTTP client timeout. Treat that as an empty pull instead
          # of dropping the collector and losing the desired subscription state.
          Process.send_after(self(), :pull, state.pull_interval_ms)

          {:noreply,
           %{
             state
             | state: "running",
               last_error: nil,
               last_pull_at: pulled_at
           }}
        else
          _ = Events.unsubscribe(state.device, state.subscription)

          EventLogStore.append(:warning, "ONVIF motion events pull failed: #{inspect(reason)}", %{
            source: "onvif",
            event: "onvif_events_pull_failed",
            id: state.device.id,
            host: state.device.host,
            reason: inspect(reason)
          })

          Process.send_after(self(), :connect, @retry_delay_ms)

          {:noreply,
           %{
             state
             | state: "error",
               subscription: nil,
               last_error: inspect(reason),
               last_pull_at: DateTime.utc_now() |> DateTime.to_iso8601()
           }}
        end
    end
  end

  @impl true
  def terminate(_reason, %{subscription: subscription, device: device})
      when is_map(subscription) do
    _ = Events.unsubscribe(device, subscription)
    :ok
  end

  def terminate(_reason, _state), do: :ok

  defp lookup(device_id) do
    case Registry.lookup(SimpleMediaServer.Registry, {:onvif_event_subscriber, device_id}) do
      [{pid, _value}] -> {:ok, pid}
      _other -> :error
    end
  end

  defp status_map(state) do
    %{
      state: state.state,
      running: state.state == "running",
      startedAt: state.started_at,
      connectedAt: state.connected_at,
      lastPullAt: state.last_pull_at,
      lastEventAt: state.last_event_at,
      lastError: state.last_error,
      received: state.received,
      stored: state.stored,
      droppedRepeats: state.dropped_repeats,
      motionState: state.motion_state,
      pullIntervalMs: state.pull_interval_ms,
      filtered: state.filtered,
      eventsXaddr: Events.event_xaddr(state.device)
    }
  end

  defp event_retention_days(%OnvifDevice{events_retention_days: days}) when is_number(days),
    do: days

  defp event_retention_days(_device), do: SimpleMediaServer.onvif_event_retention_days()

  defp pull_interval_ms(%OnvifDevice{events_pull_interval_ms: ms}) when is_integer(ms) and ms > 0,
    do: clamp(ms, @min_pull_interval_ms, @max_pull_interval_ms)

  defp pull_interval_ms(_device) do
    SimpleMediaServer.onvif_event_pull_interval_ms()
    |> normalize_pull_interval_ms()
  end

  defp normalize_pull_interval_ms(ms) when is_integer(ms) and ms > 0,
    do: clamp(ms, @min_pull_interval_ms, @max_pull_interval_ms)

  defp normalize_pull_interval_ms(_ms), do: @pull_interval_ms

  defp pull_timeout?(:timeout), do: true
  defp pull_timeout?({:timeout, _reason}), do: true
  defp pull_timeout?({:exit, :timeout}), do: true
  defp pull_timeout?({:exit, {:timeout, _reason}}), do: true
  defp pull_timeout?(_reason), do: false

  defp motion_state_value(event) do
    case event_value(event, :motion) do
      motion when is_boolean(motion) -> motion
      _other -> nil
    end
  end

  defp motion_state_key(event) do
    topic = event_value(event, :topic) || "motion"
    source = event_value(event, :source)
    "#{topic}|#{source_key(source)}"
  end

  defp source_key(source) when is_map(source) do
    source
    |> Enum.map(fn {key, value} -> {to_string(key), to_string(value)} end)
    |> Enum.sort()
    |> Enum.map_join(",", fn {key, value} -> "#{key}=#{value}" end)
  end

  defp source_key(_source), do: ""

  defp put_motion_transition(event, from, to) do
    Map.put(event, :motionTransition, %{from: from, to: to})
  end

  defp event_value(event, key) do
    cond do
      Map.has_key?(event, key) -> Map.get(event, key)
      Map.has_key?(event, to_string(key)) -> Map.get(event, to_string(key))
      true -> nil
    end
  end

  defp clamp(value, min, max), do: value |> max(min) |> min(max)
end
