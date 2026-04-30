defmodule SimpleMediaServer.SRS.StreamMonitor do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Camera.FFmpegRunner
  alias SimpleMediaServer.Camera.RuntimeState
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.SRS.Client

  @hibernate_after_ms 5_000
  @min_archive_fresh_seconds 300
  @min_restart_grace_ms 5 * 60_000
  @max_missing_restarts 1
  @missing_restart_suppression_ms 30 * 60_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__, hibernate_after: @hibernate_after_ms)
  end

  def lookup(max_age_ms \\ 30_000) when is_integer(max_age_ms) do
    GenServer.call(__MODULE__, {:lookup, max(max_age_ms, 0)}, 500)
  catch
    :exit, _reason -> :unavailable
  end

  @impl true
  def init(_opts) do
    Process.flag(:fullsweep_after, 10)

    config = Store.get()

    Logger.info("SRS stream monitor poller started via #{config.srs_api_url}")

    EventLogStore.append(:info, "SRS stream monitor poller started", %{
      source: "srs_monitor",
      event: "srs_monitor_started"
    })

    {:ok,
     %{
       targets: %{},
       last_lookup: nil,
       timer: schedule_check(config.srs_stream_monitor_initial_delay_ms)
     }, :hibernate}
  end

  @impl true
  def handle_call({:lookup, max_age_ms}, _from, state) do
    {:reply, cached_lookup(state.last_lookup, max_age_ms), state, :hibernate}
  end

  @impl true
  def handle_info(:check, state) do
    config = Store.get()
    targets = monitored_targets(config)
    now_ms = System.monotonic_time(:millisecond)

    next_state =
      state
      |> Map.put(:timer, nil)
      |> sync_targets(targets, now_ms)

    next_state =
      if config.srs_stream_monitor_enabled and targets != [] do
        check_streams(next_state, config, targets)
      else
        next_state
      end

    {:noreply, schedule_next(next_state, config), :hibernate}
  end

  defp check_streams(state, config, targets) do
    now_ms = System.monotonic_time(:millisecond)
    active_targets = Enum.reject(targets, &in_grace?(state, &1, now_ms))

    if active_targets == [] do
      state
    else
      case Client.list_streams(
             config.srs_api_url,
             config.srs_stream_monitor_request_timeout_ms
           ) do
        {:ok, streams} ->
          streams_by_name = Map.new(streams, &{&1.name, &1})
          stream_names = streams_by_name |> Map.keys() |> MapSet.new()

          state
          |> put_lookup({:ok, streams_by_name}, now_ms)
          |> then(fn state ->
            Enum.reduce(active_targets, state, fn target, acc ->
              check_target(acc, config, target, stream_names)
            end)
          end)

        {:error, reason} ->
          Logger.warning("SRS stream monitor poll failed: #{inspect(reason)}")

          EventLogStore.append(:warning, "SRS stream monitor poll failed: #{inspect(reason)}", %{
            source: "srs_monitor",
            event: "srs_monitor_check_failed",
            reason: inspect(reason)
          })

          put_lookup(state, {:error, reason}, now_ms)
      end
    end
  end

  defp cached_lookup(nil, _max_age_ms), do: :miss

  defp cached_lookup(%{updated_at_ms: updated_at_ms, result: result}, max_age_ms) do
    if System.monotonic_time(:millisecond) - updated_at_ms <= max_age_ms do
      result
    else
      :stale
    end
  end

  defp put_lookup(state, result, now_ms) do
    %{state | last_lookup: %{updated_at_ms: now_ms, result: result}}
  end

  defp check_target(state, config, target, stream_names) do
    if MapSet.member?(stream_names, target.stream_name) do
      mark_present(state, target)
    else
      mark_missing(state, config, target)
    end
  end

  defp mark_present(state, target) do
    previous = Map.get(state.targets, target.camera_name, target_state(target))

    if previous.consecutive_missing > 0 do
      Logger.info("SRS stream #{target.stream_name} recovered for #{target.camera_name}")

      EventLogStore.append(
        :info,
        "SRS stream recovered: #{target.camera_name} / #{target.stream_name}",
        %{
          source: "srs_monitor",
          event: "srs_stream_recovered",
          camera: target.camera_name,
          stream: target.stream_name
        }
      )
    end

    put_target_state(state, target, %{
      previous
      | consecutive_missing: 0,
        grace_until_ms: nil,
        suppressed_until_ms: nil,
        restart_attempts: 0
    })
  end

  defp mark_missing(state, config, target) do
    previous = Map.get(state.targets, target.camera_name, target_state(target))
    missing = previous.consecutive_missing + 1
    threshold = max(target.missing_threshold, 1)

    next_target_state = %{
      previous
      | consecutive_missing: missing,
        stream_name: target.stream_name
    }

    if missing >= threshold do
      restart_missing_stream(state, config, target, next_target_state)
    else
      Logger.warning(
        "SRS stream #{target.stream_name} missing for #{target.camera_name} " <>
          "(#{missing}/#{threshold})"
      )

      put_target_state(state, target, next_target_state)
    end
  end

  defp restart_missing_stream(state, config, target, target_state) do
    cond do
      not archive_fresh?(target.camera_name, config) ->
        return_missing_stream_waiting_for_archive(state, target, target_state)

      target_state.restart_attempts >= @max_missing_restarts ->
        suppress_missing_stream_restart(state, target, target_state)

      true ->
        do_restart_missing_stream(state, target, target_state)
    end
  end

  defp suppress_missing_stream_restart(state, target, target_state) do
    Logger.warning(
      "SRS stream #{target.stream_name} missing for #{target.camera_name}, " <>
        "suppressing repeated ingest restarts"
    )

    EventLogStore.append(
      :warning,
      "#{target.camera_name}: SRS stream missing, suppressing repeated ingest restarts",
      %{
        source: "srs_monitor",
        event: "srs_stream_missing_restart_suppressed",
        camera: target.camera_name,
        stream: target.stream_name,
        restartAttempts: target_state.restart_attempts,
        missingChecks: target_state.consecutive_missing
      }
    )

    put_target_state(state, target, %{
      target_state
      | consecutive_missing: 0,
        grace_until_ms: nil,
        suppressed_until_ms: System.monotonic_time(:millisecond) + @missing_restart_suppression_ms
    })
  end

  defp return_missing_stream_waiting_for_archive(state, target, target_state) do
    Logger.warning(
      "SRS stream #{target.stream_name} missing for #{target.camera_name}, " <>
        "waiting for fresh archive before restart"
    )

    EventLogStore.append(
      :warning,
      "#{target.camera_name}: SRS stream missing, waiting for fresh archive before restart",
      %{
        source: "srs_monitor",
        event: "srs_stream_missing_waiting_for_archive",
        camera: target.camera_name,
        stream: target.stream_name,
        missingChecks: target_state.consecutive_missing
      }
    )

    put_target_state(state, target, %{
      target_state
      | consecutive_missing: 0,
        grace_until_ms: System.monotonic_time(:millisecond) + target.restart_grace_ms,
        restart_attempts: target_state.restart_attempts + 1
    })
  end

  defp do_restart_missing_stream(state, target, target_state) do
    reason =
      "SRS stream #{target.stream_name} missing for #{target_state.consecutive_missing} checks, restarting ingest producer"

    case FFmpegRunner.restart(target.camera_name, reason) do
      :ok ->
        Logger.warning("#{target.camera_name}: #{reason}")

        EventLogStore.append(:warning, "#{target.camera_name}: #{reason}", %{
          source: "srs_monitor",
          event: "srs_stream_missing_restart",
          camera: target.camera_name,
          stream: target.stream_name,
          missingChecks: target_state.consecutive_missing
        })

      {:error, restart_reason} ->
        Logger.warning(
          "#{target.camera_name}: failed to request ingest producer restart: #{inspect(restart_reason)}"
        )

        EventLogStore.append(
          :warning,
          "#{target.camera_name}: failed to request ingest producer restart: #{inspect(restart_reason)}",
          %{
            source: "srs_monitor",
            event: "srs_stream_missing_restart_failed",
            camera: target.camera_name,
            stream: target.stream_name,
            reason: inspect(restart_reason)
          }
        )
    end

    put_target_state(state, target, %{
      target_state
      | consecutive_missing: 0,
        grace_until_ms: System.monotonic_time(:millisecond) + target.restart_grace_ms
    })
  end

  defp archive_fresh?(camera_name, config) do
    case latest_archive_unix(camera_name) do
      unix when is_integer(unix) ->
        System.system_time(:second) - unix <= archive_fresh_after_seconds(config)

      _other ->
        false
    end
  end

  defp latest_archive_unix(camera_name) do
    case SegmentIndex.latest_entry(camera_name) do
      %{unix: unix} when is_integer(unix) -> unix
      _entry -> nil
    end
  catch
    :exit, _reason -> nil
  end

  defp archive_fresh_after_seconds(config) do
    case config.archive_stale_restart_after_seconds do
      value when is_integer(value) and value > 0 -> max(value, @min_archive_fresh_seconds)
      _other -> @min_archive_fresh_seconds
    end
  end

  defp monitored_targets(%Config{cameras: cameras} = config) do
    if config.srs_stream_monitor_enabled and config.rtmp_push_enabled do
      cameras
      |> Enum.flat_map(&target_from_camera(config, &1))
      |> Enum.sort_by(& &1.camera_name)
    else
      []
    end
  end

  defp target_from_camera(config, %Camera{name: name, enabled: enabled, rtmp_push_url: url})
       when is_binary(url) do
    if RuntimeState.runtime_enabled?(name, enabled) and String.trim(url) != "" do
      stream_name = Client.stream_name_from_rtmp_url(url) || name

      [
        %{
          camera_name: name,
          stream_name: stream_name,
          missing_threshold: config.srs_stream_monitor_missing_threshold,
          restart_grace_ms: max(config.srs_stream_monitor_restart_grace_ms, @min_restart_grace_ms)
        }
      ]
    else
      []
    end
  end

  defp target_from_camera(_config, _camera), do: []

  defp in_grace?(state, target, now_ms) do
    target_state = Map.get(state.targets, target.camera_name, %{})

    within_deadline?(target_state[:grace_until_ms], now_ms) or
      within_deadline?(target_state[:suppressed_until_ms], now_ms)
  end

  defp within_deadline?(deadline_ms, now_ms) when is_integer(deadline_ms),
    do: now_ms < deadline_ms

  defp within_deadline?(_deadline_ms, _now_ms), do: false

  defp sync_targets(state, targets, now_ms) do
    active_names = targets |> Enum.map(& &1.camera_name) |> MapSet.new()

    synced_targets =
      state.targets
      |> Map.take(MapSet.to_list(active_names))
      |> then(fn existing ->
        Enum.reduce(targets, existing, fn target, acc ->
          case Map.get(acc, target.camera_name) do
            %{stream_name: stream_name} when stream_name == target.stream_name ->
              acc

            _missing_or_changed ->
              Map.put(acc, target.camera_name, target_state(target, now_ms))
          end
        end)
      end)

    %{state | targets: synced_targets}
  end

  defp put_target_state(state, target, target_state) do
    %{state | targets: Map.put(state.targets, target.camera_name, target_state)}
  end

  defp target_state(target, now_ms \\ nil) do
    grace_until_ms =
      if is_integer(now_ms) do
        now_ms + target.restart_grace_ms
      end

    %{
      stream_name: target.stream_name,
      consecutive_missing: 0,
      grace_until_ms: grace_until_ms,
      suppressed_until_ms: nil,
      restart_attempts: 0
    }
  end

  defp schedule_next(state, config) do
    %{state | timer: schedule_check(config.srs_stream_monitor_interval_ms)}
  end

  defp schedule_check(delay_ms) do
    Process.send_after(self(), :check, max(delay_ms, 1_000))
  end
end
