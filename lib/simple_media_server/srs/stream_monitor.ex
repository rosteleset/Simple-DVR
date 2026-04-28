defmodule SimpleMediaServer.SRS.StreamMonitor do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Camera.FFmpegRunner
  alias SimpleMediaServer.Camera.RuntimeState
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.SRS.Client

  @hibernate_after_ms 5_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__, hibernate_after: @hibernate_after_ms)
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

    {:ok, %{targets: %{}, timer: schedule_check(config.srs_stream_monitor_initial_delay_ms)},
     :hibernate}
  end

  @impl true
  def handle_info(:check, state) do
    config = Store.get()
    targets = monitored_targets(config)

    next_state =
      state
      |> Map.put(:timer, nil)
      |> prune_targets(targets)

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
      case Client.list_stream_names(
             config.srs_api_url,
             config.srs_stream_monitor_request_timeout_ms
           ) do
        {:ok, stream_names} ->
          Enum.reduce(active_targets, state, fn target, acc ->
            check_target(acc, config, target, stream_names)
          end)

        {:error, reason} ->
          Logger.warning("SRS stream monitor poll failed: #{inspect(reason)}")

          EventLogStore.append(:warning, "SRS stream monitor poll failed: #{inspect(reason)}", %{
            source: "srs_monitor",
            event: "srs_monitor_check_failed",
            reason: inspect(reason)
          })

          state
      end
    end
  end

  defp check_target(state, _config, target, stream_names) do
    if MapSet.member?(stream_names, target.stream_name) do
      mark_present(state, target)
    else
      mark_missing(state, target)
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

    put_target_state(state, target, %{previous | consecutive_missing: 0, grace_until_ms: nil})
  end

  defp mark_missing(state, target) do
    previous = Map.get(state.targets, target.camera_name, target_state(target))
    missing = previous.consecutive_missing + 1
    threshold = max(target.missing_threshold, 1)

    next_target_state = %{
      previous
      | consecutive_missing: missing,
        stream_name: target.stream_name
    }

    if missing >= threshold do
      restart_missing_stream(state, target, next_target_state)
    else
      Logger.warning(
        "SRS stream #{target.stream_name} missing for #{target.camera_name} " <>
          "(#{missing}/#{threshold})"
      )

      put_target_state(state, target, next_target_state)
    end
  end

  defp restart_missing_stream(state, target, target_state) do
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

  defp monitored_targets(%Config{cameras: cameras} = config) do
    if config.srs_stream_monitor_enabled do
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
          restart_grace_ms: max(config.srs_stream_monitor_restart_grace_ms, 1_000)
        }
      ]
    else
      []
    end
  end

  defp target_from_camera(_config, _camera), do: []

  defp in_grace?(state, target, now_ms) do
    case get_in(state.targets, [target.camera_name, :grace_until_ms]) do
      grace_until_ms when is_integer(grace_until_ms) -> now_ms < grace_until_ms
      _other -> false
    end
  end

  defp prune_targets(state, targets) do
    active_names = targets |> Enum.map(& &1.camera_name) |> MapSet.new()
    %{state | targets: Map.take(state.targets, MapSet.to_list(active_names))}
  end

  defp put_target_state(state, target, target_state) do
    %{state | targets: Map.put(state.targets, target.camera_name, target_state)}
  end

  defp target_state(target) do
    %{
      stream_name: target.stream_name,
      consecutive_missing: 0,
      grace_until_ms: nil
    }
  end

  defp schedule_next(state, config) do
    %{state | timer: schedule_check(config.srs_stream_monitor_interval_ms)}
  end

  defp schedule_check(delay_ms) do
    Process.send_after(self(), :check, max(delay_ms, 1_000))
  end
end
