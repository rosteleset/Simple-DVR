defmodule SesameDvr.Camera.RuntimeReconciler do
  @moduledoc false

  use GenServer

  alias SesameDvr.Camera.FFmpegRunner
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Camera.Manager
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.EventLogStore
  alias SesameDvr.LicenseGuard
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.ActualIndexState

  @initial_delay_ms 10_000
  @interval_ms 10_000
  @min_archive_stale_restart_seconds 300
  @hevc_archive_stale_restart_seconds 900
  @default_bulk_runtime_concurrency 20
  @archive_stale_restart_jitter_seconds 120
  @archive_stale_restart_cooldown_ms 5 * 60_000
  @archive_stale_live_input_grace_seconds 60
  @archive_stale_check_interval_ms 60_000
  @heap_shrink_threshold_bytes 32 * 1024 * 1024

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(state) do
    seed_rand()
    schedule_reconcile(@initial_delay_ms)

    {:ok,
     state
     |> Map.put_new(:archive_stale_restart_jitter, %{})
     |> Map.put_new(:archive_stale_restart_cooldown, %{})
     |> Map.put_new(:archive_stale_checked_at_ms, nil)
     |> Map.put_new(:latest_archive_unix_lookup, %{})}
  end

  @impl true
  def handle_info(:reconcile, state) do
    config = Store.get()
    license = LicenseGuard.require_valid()

    {latest_archive_unix_lookup, archive_stale_check_due?, state} =
      archive_stale_check_context(config, state)

    cycle =
      state
      |> new_cycle()
      |> Map.put(:archive_stale_check_due?, archive_stale_check_due?)
      |> then(fn cycle ->
        Enum.reduce(config.cameras, cycle, fn camera, acc ->
          reconcile_camera(camera, config, acc, license, latest_archive_unix_lookup)
        end)
      end)
      |> run_stale_restart_candidates()

    schedule_reconcile(@interval_ms)

    next_state =
      state
      |> Map.put(:last_stale_restarts, cycle.stale_restarts)
      |> Map.put(:archive_stale_restart_jitter, prune_restart_jitter(cycle.jitter, config))
      |> Map.put(
        :archive_stale_restart_cooldown,
        prune_restart_cooldowns(cycle.cooldowns, config)
      )
      |> Map.put(
        :runtime_stop_cleanups,
        prune_runtime_stop_cleanups(cycle.runtime_stop_cleanups, config)
      )

    noreply_after_reconcile(next_state)
  end

  defp noreply_after_reconcile(state) do
    maybe_shrink_heap()
    {:noreply, state, :hibernate}
  end

  defp reconcile_camera(%Camera{} = camera, config, cycle, license, latest_archive_unix_lookup) do
    desired? = RuntimeState.runtime_enabled?(camera.name, camera.enabled)
    supervisor_running? = Manager.supervisor_running?(camera.name)

    with :ok <- maybe_ensure_index(camera, desired?) do
      cycle = maybe_cleanup_stopped_runtime_state(camera.name, supervisor_running?, cycle)

      cond do
        match?({:error, _reason}, license) and supervisor_running? ->
          {:error, reason} = license

          EventLogStore.append(
            :warning,
            "Runtime supervisor running while license is invalid; stopping: #{camera.name}",
            %{
              source: "runtime_reconciler",
              event: "runtime_supervisor_stopped_license_blocked",
              camera: camera.name,
              reason: inspect(reason)
            }
          )

          log_result(camera.name, Manager.stop_runtime(camera.name))
          cycle

        match?({:error, _reason}, license) ->
          cycle

        desired? and not supervisor_running? ->
          EventLogStore.append(
            :warning,
            "Runtime supervisor missing for desired stream; starting: #{camera.name}",
            %{
              source: "runtime_reconciler",
              event: "runtime_supervisor_recovered",
              camera: camera.name
            }
          )

          log_result(camera.name, Manager.start_runtime(camera))
          cycle

        not desired? and supervisor_running? ->
          EventLogStore.append(
            :info,
            "Runtime supervisor running for stopped stream; stopping: #{camera.name}",
            %{
              source: "runtime_reconciler",
              event: "runtime_supervisor_stopped",
              camera: camera.name
            }
          )

          log_result(camera.name, Manager.stop_runtime(camera.name))
          cycle

        desired? ->
          maybe_restart_stale_archive(camera, config, cycle, latest_archive_unix_lookup)

        true ->
          cycle
      end
    else
      {:error, _reason} ->
        cycle
    end
  end

  defp maybe_cleanup_stopped_runtime_state(camera_name, true, cycle) do
    Map.update!(cycle, :runtime_stop_cleanups, &Map.delete(&1, camera_name))
  end

  defp maybe_cleanup_stopped_runtime_state(camera_name, false, cycle) do
    cleanups = Map.get(cycle, :runtime_stop_cleanups, %{})

    if Map.has_key?(cleanups, camera_name) do
      cycle
    else
      SegmentIndex.runtime_stopped(camera_name)

      Map.put(
        cycle,
        :runtime_stop_cleanups,
        Map.put(cleanups, camera_name, System.monotonic_time(:millisecond))
      )
    end
  end

  defp maybe_ensure_index(camera, true), do: ensure_index(camera)
  defp maybe_ensure_index(_camera, false), do: :ok

  defp maybe_restart_stale_archive(%Camera{} = camera, config, cycle, latest_archive_unix_lookup) do
    now_ms = System.monotonic_time(:millisecond)

    cond do
      not archive_stale_restart_applicable?(camera) ->
        cycle

      not config.archive_stale_restart_enabled ->
        cycle

      archive_stale_restart_in_cooldown?(camera.name, cycle, now_ms) ->
        cycle

      not Map.get(cycle, :archive_stale_check_due?, true) ->
        cycle

      true ->
        maybe_restart_running_stale_archive(camera, config, cycle, latest_archive_unix_lookup)
    end
  end

  defp maybe_restart_running_stale_archive(
         %Camera{} = camera,
         config,
         cycle,
         latest_archive_unix_lookup
       ) do
    runtime = Manager.runtime_status(camera)

    cond do
      runtime.running != true ->
        cycle

      runtime.restarting == true ->
        cycle

      true ->
        maybe_restart_after_latest_archive_lookup(
          camera,
          config,
          cycle,
          runtime,
          latest_archive_unix_lookup
        )
    end
  end

  defp maybe_restart_after_latest_archive_lookup(
         %Camera{} = camera,
         config,
         cycle,
         runtime,
         latest_archive_unix_lookup
       ) do
    latest_unix = latest_archive_unix(camera.name, latest_archive_unix_lookup)

    {threshold, jitter_seconds, cycle} =
      archive_stale_restart_threshold(config, camera.name, latest_unix, cycle)

    cond do
      not archive_stale_for_restart?(runtime, latest_unix, threshold) ->
        cycle

      true ->
        cycle
        |> Map.update!(:stale_restarts, &(&1 + 1))
        |> Map.update!(:stale_restart_candidates, fn candidates ->
          [{camera.name, runtime, threshold, jitter_seconds, latest_unix} | candidates]
        end)
        |> put_archive_stale_restart_cooldown(camera.name, System.monotonic_time(:millisecond))
    end
  end

  @doc false
  def archive_stale_restart_applicable?(%Camera{} = camera), do: camera.archive_enabled == true

  @doc false
  def archive_stale_for_restart?(
        runtime,
        latest_unix,
        threshold,
        now_unix_ms \\ System.system_time(:millisecond)
      ) do
    uptime = runtime.ffmpeg_uptime_seconds || 0

    cond do
      not archive_stale_watchdog_active?(runtime) ->
        false

      uptime < threshold ->
        false

      recent_ingest_activity?(runtime, now_unix_ms, threshold) ->
        stale_with_live_input?(uptime, latest_unix, now_unix_ms, threshold)

      is_integer(latest_unix) ->
        archive_lag_seconds(latest_unix, now_unix_ms) > threshold

      true ->
        true
    end
  end

  defp stale_with_live_input?(uptime, latest_unix, now_unix_ms, _threshold) do
    grace_seconds = @archive_stale_live_input_grace_seconds

    if is_integer(latest_unix) do
      archive_lag_seconds(latest_unix, now_unix_ms) > grace_seconds
    else
      uptime > grace_seconds
    end
  end

  defp archive_lag_seconds(latest_unix, now_unix_ms) do
    max(div(now_unix_ms, 1_000) - latest_unix, 0)
  end

  defp recent_ingest_activity?(runtime, now_unix_ms, threshold) do
    stats = Map.get(runtime, :ingest_stats, %{})
    last_packet_unix_ms = stat_int(stats, :lastPacketUnixMs)

    is_integer(last_packet_unix_ms) and last_packet_unix_ms > 0 and
      now_unix_ms - last_packet_unix_ms <= max(threshold, 60) * 1_000 and
      ingest_processed_packets?(stats)
  end

  defp ingest_processed_packets?(stats) do
    Enum.any?([:packetsTotal, :bytesIn, :writePacketNs], &(stat_int(stats, &1) > 0))
  end

  defp stat_int(stats, key) when is_map(stats) and is_atom(key) do
    case Map.get(stats, key) || Map.get(stats, Atom.to_string(key)) do
      value when is_integer(value) -> value
      value when is_float(value) -> trunc(value)
      _other -> 0
    end
  end

  defp stat_int(_stats, _key), do: 0

  defp archive_stale_watchdog_active?(runtime) when is_map(runtime) do
    case Map.get(runtime, :producer_status) || Map.get(runtime, "producer_status") ||
           Map.get(runtime, "producerStatus") do
      nil -> true
      :running -> true
      "running" -> true
      _other -> false
    end
  end

  defp archive_stale_watchdog_active?(_runtime), do: true

  defp restart_stale_archive(camera_name, runtime, threshold, jitter_seconds, latest_unix) do
    lag_seconds = latest_unix && max(System.system_time(:second) - latest_unix, 0)
    reason = "archive stale for #{lag_seconds || "no segments"} seconds"

    EventLogStore.append(
      :warning,
      "Archive stale for desired stream; restarting ffmpeg: #{camera_name}",
      %{
        source: "runtime_reconciler",
        event: "archive_stale_restart",
        camera: camera_name,
        reason: reason,
        latestUnix: latest_unix,
        lagSeconds: lag_seconds,
        thresholdSeconds: threshold,
        jitterSeconds: jitter_seconds,
        cooldownMs: @archive_stale_restart_cooldown_ms,
        ffmpegUptimeSeconds: runtime.ffmpeg_uptime_seconds
      }
    )

    log_result(camera_name, FFmpegRunner.restart(camera_name, reason))
  end

  defp archive_stale_restart_after_seconds(config) do
    case config.archive_stale_restart_after_seconds do
      value when is_integer(value) and value > 0 ->
        Enum.max([
          value,
          @min_archive_stale_restart_seconds,
          archive_stale_after_seconds(config.segment_duration)
        ])

      _other ->
        max(
          @min_archive_stale_restart_seconds,
          archive_stale_after_seconds(config.segment_duration)
        )
    end
  end

  defp archive_stale_restart_threshold(config, camera_name, latest_unix, cycle) do
    base_threshold =
      config
      |> archive_stale_restart_after_seconds()
      |> maybe_extend_hevc_stale_threshold(camera_name, latest_unix)

    {jitter_seconds, cycle} = archive_stale_restart_jitter(camera_name, cycle)
    {base_threshold + jitter_seconds, jitter_seconds, cycle}
  end

  defp maybe_extend_hevc_stale_threshold(base_threshold, camera_name, latest_unix) do
    if is_integer(latest_unix) and hevc?(FFprobeStore.summary(camera_name)) do
      max(base_threshold, @hevc_archive_stale_restart_seconds)
    else
      base_threshold
    end
  catch
    :exit, _reason -> base_threshold
  end

  defp hevc?(%{videoCodec: codec}) when is_binary(codec) do
    codec
    |> String.trim()
    |> String.downcase()
    |> case do
      "hevc" -> true
      "h265" -> true
      _other -> false
    end
  end

  defp hevc?(_summary), do: false

  defp archive_stale_check_context(%{archive_stale_restart_enabled: false}, state) do
    {%{}, false,
     state
     |> Map.put(:archive_stale_checked_at_ms, nil)
     |> Map.put(:latest_archive_unix_lookup, %{})}
  end

  defp archive_stale_check_context(config, state) do
    now_ms = System.monotonic_time(:millisecond)
    last_checked_at_ms = Map.get(state, :archive_stale_checked_at_ms)

    if stale_check_due?(last_checked_at_ms, now_ms) do
      lookup = latest_archive_unix_lookup(config)

      {lookup, true,
       state
       |> Map.put(:archive_stale_checked_at_ms, now_ms)
       |> Map.put(:latest_archive_unix_lookup, lookup)}
    else
      {Map.get(state, :latest_archive_unix_lookup, %{}), false, state}
    end
  end

  defp stale_check_due?(last_checked_at_ms, now_ms) when is_integer(last_checked_at_ms) do
    now_ms - last_checked_at_ms >= @archive_stale_check_interval_ms
  end

  defp stale_check_due?(_last_checked_at_ms, _now_ms), do: true

  defp latest_archive_unix_lookup(%{archive_stale_restart_enabled: false}), do: %{}

  defp latest_archive_unix_lookup(%{cameras: cameras}) when is_list(cameras) do
    cameras
    |> Enum.filter(&archive_stale_restart_applicable?/1)
    |> Enum.filter(&RuntimeState.runtime_enabled?(&1.name, &1.enabled))
    |> Enum.map(& &1.name)
    |> ActualIndexState.latest_archive_unix_by_camera()
  end

  defp latest_archive_unix_lookup(_config), do: %{}

  defp archive_stale_restart_jitter(camera_name, %{jitter: jitter} = cycle) do
    case Map.fetch(jitter, camera_name) do
      {:ok, jitter_seconds} ->
        {jitter_seconds, cycle}

      :error ->
        jitter_seconds = :rand.uniform(@archive_stale_restart_jitter_seconds + 1) - 1
        {jitter_seconds, %{cycle | jitter: Map.put(jitter, camera_name, jitter_seconds)}}
    end
  end

  defp archive_stale_after_seconds(segment_duration) when is_number(segment_duration) do
    max(60, ceil(segment_duration * 4))
  end

  defp archive_stale_after_seconds(_segment_duration), do: 60

  defp latest_archive_unix(camera_name, latest_archive_unix_lookup)
       when is_binary(camera_name) and is_map(latest_archive_unix_lookup) do
    case Map.get(latest_archive_unix_lookup, camera_name) do
      unix when is_integer(unix) and unix > 0 -> unix
      _other -> nil
    end
  end

  defp latest_archive_unix(_camera_name, _latest_archive_unix_lookup), do: nil

  defp new_cycle(state) do
    %{
      stale_restarts: 0,
      stale_restart_candidates: [],
      jitter: Map.get(state, :archive_stale_restart_jitter, %{}),
      cooldowns: Map.get(state, :archive_stale_restart_cooldown, %{}),
      runtime_stop_cleanups: Map.get(state, :runtime_stop_cleanups, %{})
    }
  end

  defp run_stale_restart_candidates(%{stale_restart_candidates: []} = cycle), do: cycle

  defp run_stale_restart_candidates(%{stale_restart_candidates: candidates} = cycle) do
    candidates
    |> Enum.reverse()
    |> Task.async_stream(
      fn {camera_name, runtime, threshold, jitter_seconds, latest_unix} ->
        restart_stale_archive(camera_name, runtime, threshold, jitter_seconds, latest_unix)
      end,
      max_concurrency: stale_restart_concurrency(),
      timeout: :infinity,
      ordered: false
    )
    |> Stream.run()

    %{cycle | stale_restart_candidates: []}
  end

  defp stale_restart_concurrency do
    RuntimeEnv.app_env_int(:stream_bulk_concurrency, @default_bulk_runtime_concurrency, 1)
  end

  defp prune_restart_jitter(jitter, config) do
    active_names = config.cameras |> Enum.map(& &1.name) |> MapSet.new()
    Map.take(jitter, MapSet.to_list(active_names))
  end

  defp prune_restart_cooldowns(cooldowns, config) do
    active_names = config.cameras |> Enum.map(& &1.name) |> MapSet.new()
    now_ms = System.monotonic_time(:millisecond)

    cooldowns
    |> Map.take(MapSet.to_list(active_names))
    |> Enum.reject(fn {_camera_name, cooldown_until_ms} ->
      is_integer(cooldown_until_ms) and cooldown_until_ms <= now_ms
    end)
    |> Map.new()
  end

  defp prune_runtime_stop_cleanups(cleanups, config) when is_map(cleanups) do
    active_names = config.cameras |> Enum.map(& &1.name) |> MapSet.new()
    Map.take(cleanups, MapSet.to_list(active_names))
  end

  defp prune_runtime_stop_cleanups(_cleanups, _config), do: %{}

  defp archive_stale_restart_in_cooldown?(camera_name, cycle, now_ms) do
    case Map.get(cycle.cooldowns, camera_name) do
      cooldown_until_ms when is_integer(cooldown_until_ms) -> cooldown_until_ms > now_ms
      _other -> false
    end
  end

  defp put_archive_stale_restart_cooldown(cycle, camera_name, now_ms) do
    cooldown_until_ms = now_ms + @archive_stale_restart_cooldown_ms
    %{cycle | cooldowns: Map.put(cycle.cooldowns, camera_name, cooldown_until_ms)}
  end

  defp seed_rand do
    :rand.seed(:exsss, {
      System.unique_integer([:positive]),
      System.monotonic_time(),
      :erlang.phash2({node(), self()})
    })
  end

  defp ensure_index(camera) do
    case Manager.ensure_segment_index_started(camera) do
      :ok ->
        :ok

      {:error, reason} ->
        EventLogStore.append(
          :warning,
          "Failed to ensure segment index for #{camera.name}: #{inspect(reason)}",
          %{
            source: "runtime_reconciler",
            event: "segment_index_reconcile_failed",
            camera: camera.name,
            reason: inspect(reason)
          }
        )

        {:error, reason}
    end
  end

  defp log_result(_camera_name, :ok), do: :ok

  defp log_result(camera_name, {:error, reason}) do
    EventLogStore.append(
      :warning,
      "Runtime reconciliation failed for #{camera_name}: #{inspect(reason)}",
      %{
        source: "runtime_reconciler",
        event: "runtime_reconcile_failed",
        camera: camera_name,
        reason: inspect(reason)
      }
    )
  end

  defp schedule_reconcile(delay_ms) do
    Process.send_after(self(), :reconcile, delay_ms)
  end

  defp maybe_shrink_heap do
    case Process.info(self(), :memory) do
      {:memory, bytes} when is_integer(bytes) and bytes >= @heap_shrink_threshold_bytes ->
        :erlang.garbage_collect(self())

      _other ->
        :ok
    end
  end
end
