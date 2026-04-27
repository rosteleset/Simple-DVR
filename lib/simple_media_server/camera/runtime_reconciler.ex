defmodule SimpleMediaServer.Camera.RuntimeReconciler do
  @moduledoc false

  use GenServer

  alias SimpleMediaServer.Camera.Manager
  alias SimpleMediaServer.Camera.RuntimeState
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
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
    Store.cameras()
    |> Enum.each(&reconcile_camera/1)

    schedule_reconcile(@interval_ms)
    {:noreply, state}
  end

  defp reconcile_camera(%Camera{} = camera) do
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

        true ->
          :ok
      end
    end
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
