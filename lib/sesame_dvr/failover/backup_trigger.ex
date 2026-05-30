defmodule SesameDvr.Failover.BackupTrigger do
  @moduledoc false

  use GenServer

  alias SesameDvr.Camera.Manager
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Failover.EventStore
  alias SesameDvr.Failover.PeerUrl

  @initial_delay_ms 5_000
  @default_poll_ms 10_000
  @request_timeout_ms 5_000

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

  @impl true
  def init(_opts) do
    schedule(@initial_delay_ms)
    {:ok, %{streams: %{}, timer: nil}}
  end

  @impl true
  def handle_call({:status, camera_name}, _from, state) do
    {:reply, Map.get(state.streams, camera_name), state}
  end

  @impl true
  def handle_info(:tick, state) do
    config = Store.get()

    {streams, next_delay_ms} =
      config.cameras
      |> Enum.filter(&backup_failover_stream?/1)
      |> Enum.reduce({state.streams, nil}, fn camera, {streams, delay} ->
        {entry, delay_ms} = probe_backup_stream(camera, Map.get(streams, camera.name))
        {Map.put(streams, camera.name, entry), min_delay(delay, delay_ms)}
      end)

    streams = prune_removed_streams(streams, config.cameras)
    schedule(next_delay_ms || @default_poll_ms)
    {:noreply, %{state | streams: streams}, :hibernate}
  end

  defp schedule(delay_ms) do
    Process.send_after(self(), :tick, max(delay_ms, 1_000))
  end

  defp backup_failover_stream?(%Camera{failover: %Failover{mode: "backup"}}), do: true
  defp backup_failover_stream?(_camera), do: false

  defp probe_backup_stream(%Camera{failover: %Failover{} = failover} = camera, previous) do
    now_ms = System.monotonic_time(:millisecond)
    entry = previous || standby_entry(now_ms)

    result = probe_peer_health(failover.peer_url, failover)

    entry =
      entry
      |> Map.put(:lastProbeAtMs, now_ms)
      |> Map.put(:lastHealth, health_for_status(result))
      |> Map.put(:lastError, error_for_status(result))
      |> update_counters(result)
      |> transition(camera, failover, now_ms, result)

    {entry, failover.poll_interval_sec * 1_000}
  end

  defp standby_entry(now_ms) do
    %{
      state: "standby",
      failureCount: 0,
      recoveryCount: 0,
      activeSinceMs: nil,
      recoveryObservedAtMs: nil,
      lastProbeAtMs: nil,
      lastTransitionAtMs: now_ms,
      lastHealth: nil,
      lastError: nil
    }
  end

  defp probe_peer_health(peer_url, failover) do
    with {:ok, %PeerUrl{} = peer} <- PeerUrl.parse(peer_url),
         :ok <- ensure_http_started(),
         {:ok, {{_http, status, _reason}, _headers, body}} <-
           :httpc.request(
             :get,
             {PeerUrl.health_url(peer) |> String.to_charlist(), []},
             [timeout: @request_timeout_ms, connect_timeout: @request_timeout_ms],
             body_format: :binary
           ),
         true <- status in 200..299,
         {:ok, decoded} <- Jason.decode(body),
         true <- healthy_peer?(decoded, failover) do
      {:ok, decoded}
    else
      {:ok, {{_http, status, _reason}, _headers, body}} ->
        {:error, {:http_status, status, response_error(body)}}

      false ->
        {:error, :peer_unhealthy}

      {:error, reason} ->
        {:error, reason}

      other ->
        {:error, other}
    end
  end

  defp healthy_peer?(health, %Failover{} = failover) do
    recording_state = health_value(health, "recordingState", :recordingState)
    live_state = health_value(health, "liveState", :liveState)
    archive_writable = health_value(health, "archiveWritable", :archiveWritable)
    storage_writable = health_value(health, "storageWritable", :storageWritable)
    last_segment_age_sec = health_value(health, "lastSegmentAgeSec", :lastSegmentAgeSec)

    updated_at =
      health_value(health, "updatedAt", :updatedAt) ||
        health_value(health, "updatedAtUnix", :updatedAtUnix)

    recording_state in ["recording", "running"] and
      live_state in ["online", "healthy"] and
      archive_writable == true and
      storage_writable == true and
      fresh_segment?(last_segment_age_sec, failover) and
      recent_health_update?(updated_at, failover)
  end

  defp health_value(%{} = health, string_key, atom_key) do
    Map.get(health, string_key) || Map.get(health, atom_key)
  end

  defp fresh_segment?(age_sec, %Failover{} = failover) when is_number(age_sec) do
    age_sec <= failover.master_fresh_segment_max_age_sec
  end

  defp fresh_segment?(_age_sec, _failover), do: false

  defp recent_health_update?(updated_at, %Failover{} = failover) when is_integer(updated_at) do
    System.system_time(:second) - updated_at <= max(failover.poll_interval_sec * 3, 30)
  end

  defp recent_health_update?(_updated_at, _failover), do: false

  defp update_counters(entry, {:ok, _health}) do
    entry
    |> Map.update!(:recoveryCount, &(&1 + 1))
    |> Map.put(:failureCount, 0)
  end

  defp update_counters(entry, {:error, _reason}) do
    entry
    |> Map.update!(:failureCount, &(&1 + 1))
    |> Map.put(:recoveryCount, 0)
  end

  defp transition(entry, camera, failover, now_ms, {:error, _reason}) do
    cond do
      entry.state == "master_recovery_observed" ->
        entry
        |> Map.put(:recoveryObservedAtMs, nil)
        |> transition_state("recording_due_to_failover", camera, now_ms)

      active_state?(entry.state) ->
        %{entry | recoveryObservedAtMs: nil}

      entry.failureCount >= failover.failure_threshold and
          start_cooldown_elapsed?(entry, failover, now_ms) ->
        start_backup_recording(camera, failover, entry, now_ms)

      entry.failureCount > 0 ->
        transition_state(entry, "probing_master", camera, now_ms)

      true ->
        entry
    end
  end

  defp transition(entry, camera, failover, now_ms, {:ok, _health}) do
    cond do
      entry.state == "recording_due_to_failover" and
          entry.recoveryCount >= failover.recovery_threshold ->
        entry
        |> Map.put(:recoveryObservedAtMs, now_ms)
        |> transition_state("master_recovery_observed", camera, now_ms)

      entry.state == "master_recovery_observed" and stop_delay_elapsed?(entry, failover, now_ms) ->
        entry
        |> transition_state("stopping_after_recovery", camera, now_ms)
        |> then(&stop_backup_recording(camera, &1, now_ms))

      entry.state in ["probing_master", "standby"] ->
        transition_state(%{entry | failureCount: 0}, "standby", camera, now_ms)

      true ->
        entry
    end
  end

  defp active_state?(state),
    do:
      state in [
        "recording_due_to_failover",
        "master_recovery_observed",
        "stopping_after_recovery"
      ]

  defp start_cooldown_elapsed?(entry, failover, now_ms) do
    case entry.lastTransitionAtMs do
      nil -> true
      last_ms -> now_ms - last_ms >= failover.failover_start_cooldown_sec * 1_000
    end
  end

  defp stop_delay_elapsed?(entry, failover, now_ms) do
    case entry.recoveryObservedAtMs do
      observed_ms when is_integer(observed_ms) ->
        required_stable_ms =
          max(failover.failover_stop_delay_sec, failover.stable_recovery_duration_sec) * 1_000

        now_ms - observed_ms >= required_stable_ms

      _other ->
        false
    end
  end

  defp start_backup_recording(%Camera{} = camera, failover, entry, now_ms) do
    RuntimeState.set(camera.name, :started)

    case Manager.start_runtime(camera) do
      :ok ->
        EventLogStore.append(:warning, "Failover backup recording started: #{camera.name}", %{
          source: "failover",
          event: "backup_recording_started",
          camera: camera.name,
          peerUrl: PeerUrl.mask(failover.peer_url),
          failureCount: entry.failureCount
        })

        entry
        |> Map.put(:activeSinceMs, now_ms)
        |> Map.put(:recoveryObservedAtMs, nil)
        |> transition_state("recording_due_to_failover", camera, now_ms)

      {:error, reason} ->
        RuntimeState.clear(camera.name)

        EventLogStore.append(:error, "Failover backup recording start failed: #{camera.name}", %{
          source: "failover",
          event: "backup_recording_start_failed",
          camera: camera.name,
          reason: inspect(reason)
        })

        %{entry | lastError: "start_failed: #{inspect(reason)}"}
    end
  end

  defp stop_backup_recording(%Camera{} = camera, entry, now_ms) do
    result = Manager.stop_runtime(camera.name)
    RuntimeState.clear(camera.name)

    EventLogStore.append(:info, "Failover backup recording stopped: #{camera.name}", %{
      source: "failover",
      event: "backup_recording_stopped",
      camera: camera.name,
      result: inspect(result)
    })

    entry
    |> Map.put(:activeSinceMs, nil)
    |> Map.put(:recoveryObservedAtMs, nil)
    |> transition_state("standby", camera, now_ms)
  end

  defp transition_state(entry, same_state, _camera, _now_ms) when entry.state == same_state do
    entry
  end

  defp transition_state(entry, next_state, camera, now_ms) do
    EventLogStore.append(:info, "Failover state transition: #{camera.name} -> #{next_state}", %{
      source: "failover",
      event: "failover_state_transition",
      camera: camera.name,
      previousState: entry.state,
      state: next_state
    })

    EventStore.record_transition(camera.name, next_state, %{
      previousState: entry.state,
      lastHealth: Map.get(entry, :lastHealth),
      lastError: Map.get(entry, :lastError),
      failureCount: Map.get(entry, :failureCount),
      recoveryCount: Map.get(entry, :recoveryCount)
    })

    %{entry | state: next_state, lastTransitionAtMs: now_ms}
  end

  defp health_for_status({:ok, health}), do: health
  defp health_for_status({:error, _reason}), do: nil

  defp error_for_status({:ok, _health}), do: nil
  defp error_for_status({:error, reason}), do: error_summary(reason)

  defp error_summary(reason) when is_binary(reason), do: reason
  defp error_summary(reason), do: inspect(reason)

  defp response_error(body) when is_binary(body) and byte_size(body) > 0 do
    body |> binary_part(0, min(byte_size(body), 256))
  end

  defp response_error(_body), do: nil

  defp ensure_http_started do
    with {:ok, _apps} <- Application.ensure_all_started(:inets),
         {:ok, _apps} <- Application.ensure_all_started(:ssl) do
      :ok
    else
      {:error, reason} -> {:error, reason}
    end
  end

  defp prune_removed_streams(streams, cameras) do
    names = cameras |> Enum.map(& &1.name) |> MapSet.new()
    Map.filter(streams, fn {name, _entry} -> MapSet.member?(names, name) end)
  end

  defp min_delay(nil, delay), do: delay
  defp min_delay(left, right), do: min(left, right)
end
