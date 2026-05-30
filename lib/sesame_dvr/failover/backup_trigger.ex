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
  alias SesameDvr.Failover.Feature
  alias SesameDvr.Failover.Log
  alias SesameDvr.Failover.PeerUrl

  @initial_delay_ms 5_000
  @default_poll_ms 10_000
  @max_poll_jitter_ms 5_000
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

  def force_start(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:force_start, camera_name}, :infinity)
  end

  def force_stop(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:force_stop, camera_name}, :infinity)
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

  def handle_call({:force_start, camera_name}, _from, state) do
    config = Store.get()

    with :ok <- Feature.require_enabled(),
         %Camera{failover: %Failover{mode: "backup"} = failover} = camera <-
           Enum.find(config.cameras, &(&1.name == camera_name)) do
      now_ms = System.monotonic_time(:millisecond)
      entry = Map.get(state.streams, camera.name) || standby_entry(now_ms)

      next_entry =
        camera
        |> start_backup_recording(failover, %{entry | lastError: nil}, now_ms)
        |> Map.put(:manualOperation, "force_start")

      state = put_in(state, [:streams, camera.name], next_entry)
      {:reply, {:ok, next_entry}, state}
    else
      {:error, reason} -> {:reply, {:error, reason}, state}
      nil -> {:reply, {:error, :not_found}, state}
      %Camera{} -> {:reply, {:error, :not_backup_stream}, state}
    end
  end

  def handle_call({:force_stop, camera_name}, _from, state) do
    config = Store.get()

    with :ok <- Feature.require_enabled(),
         %Camera{failover: %Failover{mode: "backup"}} = camera <-
           Enum.find(config.cameras, &(&1.name == camera_name)) do
      now_ms = System.monotonic_time(:millisecond)
      entry = Map.get(state.streams, camera.name) || standby_entry(now_ms)

      next_entry =
        camera
        |> stop_backup_recording(camera.failover, %{entry | lastError: nil}, now_ms)
        |> Map.put(:manualOperation, "force_stop")

      state = put_in(state, [:streams, camera.name], next_entry)
      {:reply, {:ok, next_entry}, state}
    else
      {:error, reason} -> {:reply, {:error, reason}, state}
      nil -> {:reply, {:error, :not_found}, state}
      %Camera{} -> {:reply, {:error, :not_backup_stream}, state}
    end
  end

  @impl true
  def handle_info(:tick, state) do
    config = Store.get()
    now_ms = System.monotonic_time(:millisecond)

    case Feature.require_enabled() do
      :ok ->
        poll_backup_streams(config, state, now_ms)

      {:error, reason} ->
        streams =
          state.streams
          |> stop_license_blocked_backups(config.cameras, now_ms, reason)
          |> prune_removed_streams(config.cameras)

        schedule(@default_poll_ms)
        {:noreply, %{state | streams: streams}, :hibernate}
    end
  end

  defp poll_backup_streams(config, state, now_ms) do
    {streams, next_probe_at_ms} =
      config.cameras
      |> Enum.filter(&backup_failover_stream?/1)
      |> Enum.reduce({state.streams, nil}, fn camera, {streams, next_probe_at_ms} ->
        entry = Map.get(streams, camera.name) || standby_entry(now_ms)

        entry =
          if probe_due?(entry, now_ms) do
            probe_backup_stream(camera, entry, now_ms)
          else
            entry
          end

        {Map.put(streams, camera.name, entry),
         earliest_probe_at(next_probe_at_ms, Map.get(entry, :nextProbeAtMs))}
      end)

    streams = prune_removed_streams(streams, config.cameras)
    schedule(next_delay_ms(next_probe_at_ms, now_ms) || @default_poll_ms)
    {:noreply, %{state | streams: streams}, :hibernate}
  end

  defp schedule(delay_ms) do
    Process.send_after(self(), :tick, max(delay_ms, 1_000))
  end

  defp backup_failover_stream?(%Camera{failover: %Failover{mode: "backup"}}), do: true
  defp backup_failover_stream?(_camera), do: false

  defp probe_backup_stream(%Camera{failover: %Failover{} = failover} = camera, entry, now_ms) do
    result = probe_peer_health(failover.peer_url, failover)
    probe_sequence = Map.get(entry, :probeSequence, 0) + 1

    entry
    |> Map.put(:probeSequence, probe_sequence)
    |> Map.put(:lastProbeAtMs, now_ms)
    |> Map.put(:lastHealth, health_for_status(result))
    |> Map.put(:lastError, error_for_status(result))
    |> update_counters(result)
    |> transition(camera, failover, now_ms, result)
    |> ensure_hot_buffer_standby(camera, failover, now_ms)
    |> schedule_next_probe(camera, failover, now_ms, probe_sequence)
  end

  defp probe_due?(%{nextProbeAtMs: next_probe_at_ms}, now_ms)
       when is_integer(next_probe_at_ms) do
    now_ms >= next_probe_at_ms
  end

  defp probe_due?(_entry, _now_ms), do: true

  defp schedule_next_probe(entry, camera, failover, now_ms, probe_sequence) do
    interval_ms = poll_interval_ms(failover)
    jitter_ms = poll_jitter_ms(camera, failover, probe_sequence)

    entry
    |> Map.put(:lastPollJitterMs, jitter_ms)
    |> Map.put(:nextProbeAtMs, now_ms + interval_ms + jitter_ms)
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
      lastError: nil,
      nextProbeAtMs: nil,
      probeSequence: 0,
      lastPollJitterMs: nil
    }
  end

  defp probe_peer_health(peer_url, failover) do
    case Application.get_env(:sesame_dvr, :failover_backup_peer_health_fun) do
      fun when is_function(fun, 2) ->
        normalize_probe_result(fun.(peer_url, failover))

      _other ->
        probe_peer_health_http(peer_url, failover)
    end
  end

  defp probe_peer_health_http(peer_url, failover) do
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

  defp normalize_probe_result({:ok, health}) when is_map(health), do: {:ok, health}
  defp normalize_probe_result({:error, reason}), do: {:error, reason}
  defp normalize_probe_result(other), do: {:error, other}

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
        |> then(&stop_backup_recording(camera, failover, &1, now_ms))

      entry.state in ["probing_master", "standby", "license_blocked"] ->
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
    runtime_already_started? = RuntimeState.get(camera.name) == :started
    RuntimeState.set(camera.name, :started)

    case maybe_runtime_start(camera, runtime_already_started?) do
      :ok ->
        Log.append(camera.name, :warning, "Failover backup recording started: #{camera.name}", %{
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

        Log.append(
          camera.name,
          :error,
          "Failover backup recording start failed: #{camera.name}",
          %{
            source: "failover",
            event: "backup_recording_start_failed",
            camera: camera.name,
            reason: inspect(reason)
          }
        )

        %{entry | lastError: "start_failed: #{inspect(reason)}"}
    end
  end

  defp maybe_runtime_start(_camera, true), do: :ok
  defp maybe_runtime_start(camera, false), do: runtime_start(camera)

  defp stop_backup_recording(
         %Camera{} = camera,
         %Failover{hot_buffer_enabled: true} = failover,
         entry,
         now_ms
       ) do
    Log.append(
      camera.name,
      :info,
      "Failover backup recording returned to hot-buffer: #{camera.name}",
      %{
        source: "failover",
        event: "backup_recording_returned_to_hot_buffer",
        camera: camera.name
      }
    )

    entry
    |> Map.put(:activeSinceMs, nil)
    |> Map.put(:recoveryObservedAtMs, nil)
    |> ensure_hot_buffer_recording(camera, failover, now_ms)
    |> transition_state("standby", camera, now_ms)
  end

  defp stop_backup_recording(%Camera{} = camera, _failover, entry, now_ms) do
    result = runtime_stop(camera.name)
    RuntimeState.clear(camera.name)

    Log.append(camera.name, :info, "Failover backup recording stopped: #{camera.name}", %{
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

  defp ensure_hot_buffer_standby(
         entry,
         %Camera{} = camera,
         %Failover{hot_buffer_enabled: true} = failover,
         now_ms
       )
       when entry.state in ["standby", "probing_master"] do
    ensure_hot_buffer_recording(entry, camera, failover, now_ms)
  end

  defp ensure_hot_buffer_standby(entry, _camera, _failover, _now_ms), do: entry

  defp ensure_hot_buffer_recording(entry, %Camera{} = camera, %Failover{} = failover, _now_ms) do
    case RuntimeState.get(camera.name) do
      :started ->
        Map.put(entry, :hotBufferActive, true)

      _other ->
        RuntimeState.set(camera.name, :started)

        case runtime_start(camera) do
          :ok ->
            Log.append(
              camera.name,
              :info,
              "Failover hot-buffer recording started: #{camera.name}",
              %{
                source: "failover",
                event: "hot_buffer_recording_started",
                camera: camera.name,
                peerUrl: PeerUrl.mask(failover.peer_url),
                durationSec: failover.hot_buffer_duration_sec
              }
            )

            entry
            |> Map.put(:hotBufferActive, true)
            |> Map.put(:lastError, nil)

          {:error, reason} ->
            RuntimeState.clear(camera.name)

            Log.append(
              camera.name,
              :error,
              "Failover hot-buffer recording start failed: #{camera.name}",
              %{
                source: "failover",
                event: "hot_buffer_recording_start_failed",
                camera: camera.name,
                reason: inspect(reason)
              }
            )

            entry
            |> Map.put(:hotBufferActive, false)
            |> Map.put(:lastError, "hot_buffer_start_failed: #{inspect(reason)}")
        end
    end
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

  defp stop_license_blocked_backups(streams, cameras, now_ms, reason) do
    Enum.reduce(cameras, streams, fn
      %Camera{failover: %Failover{mode: "backup"}} = camera, acc ->
        entry = Map.get(acc, camera.name) || standby_entry(now_ms)
        Map.put(acc, camera.name, license_blocked_entry(camera, entry, now_ms, reason))

      _camera, acc ->
        acc
    end)
  end

  defp license_blocked_entry(%Camera{} = camera, entry, now_ms, reason) do
    if RuntimeState.get(camera.name) == :started or Map.get(entry, :hotBufferActive) == true do
      stop_result = runtime_stop(camera.name)
      RuntimeState.clear(camera.name)

      Log.append(
        camera.name,
        :warning,
        "Failover backup runtime stopped by license: #{camera.name}",
        %{
          source: "failover",
          event: "failover_license_blocked_runtime_stopped",
          camera: camera.name,
          reason: error_summary(reason),
          result: inspect(stop_result)
        }
      )
    end

    entry
    |> Map.put(:activeSinceMs, nil)
    |> Map.put(:recoveryObservedAtMs, nil)
    |> Map.put(:hotBufferActive, false)
    |> Map.put(:lastError, error_summary(reason))
    |> transition_state("license_blocked", camera, now_ms)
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

  defp earliest_probe_at(nil, next_probe_at_ms), do: next_probe_at_ms
  defp earliest_probe_at(next_probe_at_ms, nil), do: next_probe_at_ms
  defp earliest_probe_at(left, right), do: min(left, right)

  defp next_delay_ms(nil, _now_ms), do: nil

  defp next_delay_ms(next_probe_at_ms, now_ms) when is_integer(next_probe_at_ms) do
    max(next_probe_at_ms - now_ms, 0)
  end

  defp poll_interval_ms(%Failover{poll_interval_sec: seconds}) when is_integer(seconds) do
    max(seconds, 0) * 1_000
  end

  defp poll_interval_ms(_failover), do: @default_poll_ms

  defp poll_jitter_ms(%Camera{} = camera, %Failover{} = failover, probe_sequence) do
    interval_ms = poll_interval_ms(failover)
    max_jitter_ms = max_poll_jitter_ms(interval_ms)

    if max_jitter_ms > 0 do
      :erlang.phash2({camera.name, probe_sequence}, max_jitter_ms + 1)
    else
      0
    end
  end

  defp max_poll_jitter_ms(interval_ms) when is_integer(interval_ms) and interval_ms > 0 do
    min(@max_poll_jitter_ms, div(interval_ms, 5))
  end

  defp max_poll_jitter_ms(_interval_ms), do: 0

  defp runtime_start(%Camera{} = camera) do
    case Application.get_env(:sesame_dvr, :failover_backup_runtime_start_fun) do
      fun when is_function(fun, 1) -> fun.(camera)
      _other -> Manager.start_runtime(camera)
    end
  end

  defp runtime_stop(camera_name) when is_binary(camera_name) do
    case Application.get_env(:sesame_dvr, :failover_backup_runtime_stop_fun) do
      fun when is_function(fun, 1) -> fun.(camera_name)
      _other -> Manager.stop_runtime(camera_name)
    end
  end
end
