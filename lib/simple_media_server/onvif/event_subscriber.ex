defmodule SimpleMediaServer.Onvif.EventSubscriber do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Config.OnvifDevice
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Names
  alias SimpleMediaServer.Onvif.EventStore
  alias SimpleMediaServer.Onvif.Events

  @pull_interval_ms 10_000
  @min_pull_interval_ms 500
  @max_pull_interval_ms 600_000
  @pull_message_limit 50
  @retry_delay_ms 10_000
  @camera_time_refresh_ms 60 * 60_000
  @status_table :simple_media_server_onvif_event_subscriber_status
  @compact_memory_threshold_bytes 1_000_000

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
      {:ok, pid} -> {:ok, cached_status(device.id, pid)}
      {:error, {:already_started, pid}} -> {:ok, cached_status(device.id, pid)}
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
      {:ok, pid} -> cached_status(device_id, pid)
      :error -> %{state: "stopped", running: false}
    end
  catch
    :exit, _reason -> %{state: "unknown", running: false}
  end

  def registered_ids do
    Registry.select(SimpleMediaServer.Registry, [
      {{{:onvif_event_subscriber, :"$1"}, :_, :_}, [], [:"$1"]}
    ])
    |> MapSet.new()
  catch
    :exit, _reason -> MapSet.new()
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
    ensure_status_table()
    send(self(), :connect)

    state = %{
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
      connectivity: :unknown,
      pull_interval_ms: pull_interval_ms(device),
      filtered: nil,
      camera_time_offset_ms: nil,
      camera_time_checked_at_ms: nil
    }

    put_status(state)
    {:ok, state}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, status_map(state), state}
  end

  @impl true
  def handle_info(:connect, state) do
    state = put_status(%{state | state: "connecting"})

    case Events.create_subscription(state.device) do
      {:ok, subscription} ->
        EventLogStore.append(
          :info,
          "ONVIF motion events subscription started for #{event_log_device_reference(state.device)}",
          event_log_meta(state.device, "onvif_events_subscription_started", %{
            filtered: subscription.filtered
          })
        )

        connected_at = received_at()
        state = maybe_record_connection_restored(state, connected_at, "subscribe")
        state = maybe_refresh_camera_time_offset(state, true)

        next_state = %{
          state
          | state: "running",
            subscription: subscription,
            connected_at: connected_at,
            last_error: nil,
            filtered: subscription.filtered
        }

        Process.send_after(self(), :pull, 0)
        put_status_and_noreply(next_state)

      {:error, reason} ->
        EventLogStore.append(
          :warning,
          "ONVIF motion events subscription failed for #{event_log_device_reference(state.device)}: #{inspect(reason)}",
          event_log_meta(state.device, "onvif_events_subscription_failed", %{
            reason: inspect(reason)
          })
        )

        Process.send_after(self(), :connect, @retry_delay_ms)
        state = maybe_record_connection_lost(state, reason, "subscribe")

        put_status_and_noreply(%{
          state
          | state: "error",
            last_error: inspect(reason),
            subscription: nil
        })
    end
  end

  @impl true
  def handle_info(:pull, %{subscription: nil} = state) do
    Process.send_after(self(), :connect, @retry_delay_ms)
    put_status_and_noreply(%{state | state: "connecting"})
  end

  @impl true
  def handle_info(:pull, state) do
    case Events.pull_messages_with_metadata(state.device, state.subscription,
           limit: @pull_message_limit
         ) do
      {:ok, %{events: events, notification_count: notification_count}} ->
        received_at = received_at()
        state = maybe_record_connection_restored(state, received_at, "pull")
        state = maybe_refresh_camera_time_offset(state)

        {stored_events, motion_state, dropped} =
          filter_motion_transitions(events, state.motion_state)

        Enum.each(stored_events, fn event ->
          EventStore.append(
            state.device.id,
            event
            |> Map.put_new(:receivedAt, received_at)
            |> maybe_put_camera_time_offset(state.camera_time_offset_ms),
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
        Process.send_after(self(), :pull, next_pull_delay_ms(notification_count, state))
        put_status_and_noreply(next_state)

      {:error, reason} ->
        if pull_timeout?(reason) do
          pulled_at = received_at()

          # Some ONVIF PullPoint implementations long-poll and return no body
          # before the HTTP client timeout. Treat that as an empty pull instead
          # of dropping the collector and losing the desired subscription state.
          Process.send_after(self(), :pull, state.pull_interval_ms)

          put_status_and_noreply(%{
            state
            | state: "running",
              last_error: nil,
              last_pull_at: pulled_at
          })
        else
          _ = Events.unsubscribe(state.device, state.subscription)
          state = maybe_record_connection_lost(state, reason, "pull")

          EventLogStore.append(
            :warning,
            "ONVIF motion events pull failed for #{event_log_device_reference(state.device)}: #{inspect(reason)}",
            event_log_meta(state.device, "onvif_events_pull_failed", %{
              reason: inspect(reason)
            })
          )

          Process.send_after(self(), :connect, @retry_delay_ms)

          put_status_and_noreply(%{
            state
            | state: "error",
              subscription: nil,
              last_error: inspect(reason),
              last_pull_at: received_at()
          })
        end
    end
  end

  @impl true
  def terminate(_reason, %{subscription: subscription, device: device})
      when is_map(subscription) do
    _ = Events.unsubscribe(device, subscription)
    delete_status(device.id)
    :ok
  end

  def terminate(_reason, %{device: device}) do
    delete_status(device.id)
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
      connectionState: Atom.to_string(state.connectivity),
      pullIntervalMs: state.pull_interval_ms,
      filtered: state.filtered,
      eventsXaddr: Events.event_xaddr(state.device),
      cameraTimeOffsetMs: state.camera_time_offset_ms
    }
  end

  defp cached_status(device_id, pid) do
    ensure_status_table()

    case :ets.lookup(@status_table, device_id) do
      [{^device_id, ^pid, status}] ->
        status

      _other ->
        %{state: "starting", running: false}
    end
  end

  defp put_status(state) do
    ensure_status_table()
    :ets.insert(@status_table, {state.device.id, self(), status_map(state)})
    state
  end

  defp put_status_and_noreply(state) do
    state = put_status(state)

    if large_process_heap?() do
      {:noreply, state, :hibernate}
    else
      {:noreply, state}
    end
  end

  defp large_process_heap? do
    case Process.info(self(), :memory) do
      {:memory, bytes} when bytes >= @compact_memory_threshold_bytes -> true
      _other -> false
    end
  end

  defp delete_status(device_id) do
    ensure_status_table()

    case :ets.lookup(@status_table, device_id) do
      [{^device_id, pid, _status}] when pid == self() -> :ets.delete(@status_table, device_id)
      _other -> :ok
    end
  end

  defp ensure_status_table do
    case :ets.whereis(@status_table) do
      :undefined ->
        :ets.new(@status_table, [:named_table, :public, read_concurrency: true])
        :ok

      _table ->
        :ok
    end
  rescue
    ArgumentError -> :ok
  end

  defp event_retention_days(%OnvifDevice{events_retention_days: days}) when is_number(days),
    do: days

  defp event_retention_days(_device), do: SimpleMediaServer.onvif_event_retention_days()

  defp maybe_record_connection_lost(%{connectivity: :offline} = state, _reason, _request),
    do: state

  defp maybe_record_connection_lost(state, reason, request) do
    timestamp = received_at()

    EventStore.append(
      state.device.id,
      connection_event(state.device, "collector_connection_lost", timestamp, %{
        status: "offline",
        request: request,
        reason: inspect(reason)
      }),
      event_retention_days(state.device)
    )

    %{state | connectivity: :offline}
  end

  defp maybe_record_connection_restored(%{connectivity: :offline} = state, timestamp, request) do
    EventStore.append(
      state.device.id,
      connection_event(state.device, "collector_connection_restored", timestamp, %{
        status: "online",
        request: request
      }),
      event_retention_days(state.device)
    )

    %{state | connectivity: :online}
  end

  defp maybe_record_connection_restored(state, _timestamp, _request),
    do: %{state | connectivity: :online}

  defp connection_event(device, operation, timestamp, data) do
    %{
      topic: "sesame-dvr:onvif/collector/connection",
      operation: operation,
      eventTime: timestamp,
      receivedAt: timestamp,
      source: %{
        deviceId: device.id,
        host: device.host,
        port: device.port
      },
      data: data
    }
  end

  defp event_log_meta(%OnvifDevice{} = device, event, extra) when is_map(extra) do
    %{
      source: "onvif",
      event: event,
      id: device.id,
      onvifDeviceId: device.id,
      deviceName: event_log_device_name(device),
      host: device.host,
      port: device.port,
      path: device.path,
      endpoint: event_log_device_endpoint(device),
      eventsXaddr: Events.event_xaddr(device),
      sourceStreams: device.source_streams || []
    }
    |> Map.merge(extra)
  end

  defp event_log_device_reference(%OnvifDevice{} = device) do
    name = event_log_device_name(device)
    endpoint = event_log_device_endpoint(device)

    cond do
      is_binary(name) and is_binary(endpoint) -> "#{name} (#{endpoint})"
      is_binary(name) -> name
      is_binary(endpoint) -> endpoint
      true -> "unknown ONVIF device"
    end
  end

  defp event_log_device_name(%OnvifDevice{} = device) do
    device.name || List.first(device.source_streams || []) || device.host || device.id
  end

  defp event_log_device_endpoint(%OnvifDevice{} = device) do
    cond do
      is_binary(Events.event_xaddr(device)) ->
        Events.event_xaddr(device)

      is_binary(device.host) ->
        "#{device.host}:#{device.port || 80}#{device.path || ""}"

      true ->
        nil
    end
  end

  defp received_at, do: DateTime.utc_now() |> DateTime.to_iso8601()

  defp pull_interval_ms(%OnvifDevice{events_pull_interval_ms: ms}) when is_integer(ms) and ms > 0,
    do: clamp(ms, @min_pull_interval_ms, @max_pull_interval_ms)

  defp pull_interval_ms(_device) do
    SimpleMediaServer.onvif_event_pull_interval_ms()
    |> normalize_pull_interval_ms()
  end

  defp normalize_pull_interval_ms(ms) when is_integer(ms) and ms > 0,
    do: clamp(ms, @min_pull_interval_ms, @max_pull_interval_ms)

  defp normalize_pull_interval_ms(_ms), do: @pull_interval_ms

  defp next_pull_delay_ms(notification_count, _state)
       when notification_count >= @pull_message_limit,
       do: 0

  defp next_pull_delay_ms(_notification_count, state), do: state.pull_interval_ms

  defp pull_timeout?(:timeout), do: true
  defp pull_timeout?({:timeout, _reason}), do: true
  defp pull_timeout?({:exit, :timeout}), do: true
  defp pull_timeout?({:exit, {:timeout, _reason}}), do: true
  defp pull_timeout?(_reason), do: false

  defp maybe_refresh_camera_time_offset(state, force \\ false) do
    now_ms = System.monotonic_time(:millisecond)

    due? =
      force or is_nil(state.camera_time_checked_at_ms) or
        now_ms - state.camera_time_checked_at_ms >= @camera_time_refresh_ms

    if due? do
      checked_at_ms = now_ms

      case Events.device_time_offset_ms(state.device) do
        {:ok, %{event_time_offset_ms: offset_ms}} when is_integer(offset_ms) ->
          %{
            state
            | camera_time_offset_ms: offset_ms,
              camera_time_checked_at_ms: checked_at_ms
          }

        _other ->
          %{state | camera_time_checked_at_ms: checked_at_ms}
      end
    else
      state
    end
  end

  defp maybe_put_camera_time_offset(event, offset_ms) when is_integer(offset_ms),
    do: Map.put_new(event, :cameraTimeOffsetMs, offset_ms)

  defp maybe_put_camera_time_offset(event, _offset_ms), do: event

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
