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
  alias SimpleMediaServer.Names
  alias SimpleMediaServer.SRS.Client

  def start_link(%Camera{} = camera) do
    config = Store.get()

    if enabled?(config, camera) do
      GenServer.start_link(__MODULE__, {camera, config},
        name: Names.srs_stream_monitor(camera.name)
      )
    else
      :ignore
    end
  end

  @impl true
  def init({%Camera{} = camera, %Config{} = config}) do
    stream_name = Client.stream_name_from_rtmp_url(camera.rtmp_push_url) || camera.name

    Logger.info(
      "SRS stream monitor started for #{camera.name} as #{stream_name} via #{config.srs_api_url}"
    )

    EventLogStore.append(:info, "SRS stream monitor started: #{camera.name} as #{stream_name}", %{
      source: "srs_monitor",
      event: "srs_monitor_started",
      camera: camera.name,
      stream: stream_name
    })

    timer = schedule_check(config.srs_stream_monitor_initial_delay_ms)

    {:ok,
     %{
       camera: camera,
       config: config,
       stream_name: stream_name,
       consecutive_missing: 0,
       timer: timer
     }}
  end

  @impl true
  def handle_info(:check, state) do
    config = Store.get()
    state = refresh_runtime_state(%{state | config: config, timer: nil})

    if enabled?(config, state.camera) do
      check_stream(state)
    else
      Logger.info("SRS stream monitor stopped for #{state.camera.name}: disabled by config")

      EventLogStore.append(:info, "SRS stream monitor stopped: #{state.camera.name}", %{
        source: "srs_monitor",
        event: "srs_monitor_stopped",
        camera: state.camera.name,
        reason: "disabled_by_config"
      })

      {:stop, :normal, state}
    end
  end

  defp check_stream(state) do
    case Client.stream_present?(
           state.config.srs_api_url,
           state.stream_name,
           state.config.srs_stream_monitor_request_timeout_ms
         ) do
      {:ok, true} ->
        if state.consecutive_missing > 0 do
          Logger.info("SRS stream #{state.stream_name} recovered for #{state.camera.name}")

          EventLogStore.append(
            :info,
            "SRS stream recovered: #{state.camera.name} / #{state.stream_name}",
            %{
              source: "srs_monitor",
              event: "srs_stream_recovered",
              camera: state.camera.name,
              stream: state.stream_name
            }
          )
        end

        {:noreply, state |> Map.put(:consecutive_missing, 0) |> schedule_next()}

      {:ok, false} ->
        handle_missing_stream(state)

      {:error, reason} ->
        Logger.warning(
          "SRS stream monitor check failed for #{state.camera.name}: #{inspect(reason)}"
        )

        EventLogStore.append(
          :warning,
          "SRS stream monitor check failed for #{state.camera.name}: #{inspect(reason)}",
          %{
            source: "srs_monitor",
            event: "srs_monitor_check_failed",
            camera: state.camera.name,
            reason: inspect(reason)
          }
        )

        {:noreply, schedule_next(state)}
    end
  end

  defp handle_missing_stream(state) do
    missing = state.consecutive_missing + 1
    threshold = max(state.config.srs_stream_monitor_missing_threshold, 1)
    state = %{state | consecutive_missing: missing}

    if missing >= threshold do
      reason =
        "SRS stream #{state.stream_name} missing for #{missing} checks, restarting ingest producer"

      case FFmpegRunner.restart(state.camera.name, reason) do
        :ok ->
          Logger.warning("#{state.camera.name}: #{reason}")

          EventLogStore.append(:warning, "#{state.camera.name}: #{reason}", %{
            source: "srs_monitor",
            event: "srs_stream_missing_restart",
            camera: state.camera.name,
            stream: state.stream_name,
            missingChecks: missing
          })

        {:error, restart_reason} ->
          Logger.warning(
            "#{state.camera.name}: failed to request ingest producer restart: #{inspect(restart_reason)}"
          )

          EventLogStore.append(
            :warning,
            "#{state.camera.name}: failed to request ingest producer restart: #{inspect(restart_reason)}",
            %{
              source: "srs_monitor",
              event: "srs_stream_missing_restart_failed",
              camera: state.camera.name,
              stream: state.stream_name,
              reason: inspect(restart_reason)
            }
          )
      end

      {:noreply, state |> Map.put(:consecutive_missing, 0) |> schedule_restart_grace()}
    else
      Logger.warning(
        "SRS stream #{state.stream_name} missing for #{state.camera.name} " <>
          "(#{missing}/#{threshold})"
      )

      {:noreply, schedule_next(state)}
    end
  end

  defp enabled?(%Config{srs_stream_monitor_enabled: true}, %Camera{
         name: name,
         enabled: enabled,
         rtmp_push_url: url
       })
       when is_binary(url) do
    RuntimeState.runtime_enabled?(name, enabled) and String.trim(url) != ""
  end

  defp enabled?(_config, _camera), do: false

  defp refresh_runtime_state(state) do
    case Store.fetch_camera(state.camera.name) do
      {:ok, camera} -> %{state | camera: camera}
      :error -> %{state | camera: %{state.camera | enabled: false}}
    end
  end

  defp schedule_next(state) do
    %{state | timer: schedule_check(state.config.srs_stream_monitor_interval_ms)}
  end

  defp schedule_restart_grace(state) do
    %{state | timer: schedule_check(state.config.srs_stream_monitor_restart_grace_ms)}
  end

  defp schedule_check(delay_ms) do
    Process.send_after(self(), :check, max(delay_ms, 1_000))
  end
end
