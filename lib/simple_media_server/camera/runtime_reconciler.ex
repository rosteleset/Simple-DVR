defmodule SimpleMediaServer.Camera.RuntimeReconciler do
  @moduledoc false

  use GenServer

  alias SimpleMediaServer.Camera.FFmpegRunner
  alias SimpleMediaServer.Camera.Manager
  alias SimpleMediaServer.Camera.RuntimeState
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.EventLogStore

  @initial_delay_ms 10_000
  @interval_ms 10_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(state) do
    schedule_reconcile(@initial_delay_ms)
    {:ok, state}
  end

  @impl true
  def handle_info(:reconcile, state) do
    config = Store.get()

    config.cameras
    |> Enum.each(&reconcile_camera(&1, config))

    schedule_reconcile(@interval_ms)
    {:noreply, state}
  end

  defp reconcile_camera(%Camera{} = camera, config) do
    desired? = RuntimeState.runtime_enabled?(camera.name, camera.enabled)
    supervisor_running? = Manager.supervisor_running?(camera.name)

    with :ok <- ensure_index(camera) do
      cond do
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

        desired? ->
          maybe_restart_stale_archive(camera, config)

        true ->
          :ok
      end
    end
  end

  defp maybe_restart_stale_archive(%Camera{} = camera, config) do
    runtime = Manager.runtime_status(camera)

    cond do
      not config.archive_stale_restart_enabled ->
        :ok

      runtime.running != true ->
        :ok

      runtime.restarting == true ->
        :ok

      not stale_archive?(camera.name, runtime, config) ->
        :ok

      true ->
        restart_stale_archive(camera.name, runtime, config)
    end
  end

  defp stale_archive?(camera_name, runtime, config) do
    threshold = archive_stale_restart_after_seconds(config)
    uptime = runtime.ffmpeg_uptime_seconds || 0

    cond do
      uptime < threshold ->
        false

      latest_unix = latest_archive_unix(camera_name) ->
        System.system_time(:second) - latest_unix > threshold

      true ->
        true
    end
  end

  defp restart_stale_archive(camera_name, runtime, config) do
    threshold = archive_stale_restart_after_seconds(config)
    latest_unix = latest_archive_unix(camera_name)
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
        ffmpegUptimeSeconds: runtime.ffmpeg_uptime_seconds
      }
    )

    log_result(camera_name, FFmpegRunner.restart(camera_name, reason))
  end

  defp archive_stale_restart_after_seconds(config) do
    case config.archive_stale_restart_after_seconds do
      value when is_integer(value) and value > 0 ->
        max(value, archive_stale_after_seconds(config.segment_duration))

      _other ->
        max(120, archive_stale_after_seconds(config.segment_duration))
    end
  end

  defp archive_stale_after_seconds(segment_duration) when is_number(segment_duration) do
    max(60, ceil(segment_duration * 4))
  end

  defp archive_stale_after_seconds(_segment_duration), do: 60

  defp latest_archive_unix(camera_name) do
    case SegmentIndex.latest_entry(camera_name) do
      %{unix: unix} when is_integer(unix) -> unix
      _entry -> nil
    end
  catch
    :exit, _reason -> nil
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
end
