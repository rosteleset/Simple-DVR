defmodule SimpleMediaServer.Previews.Scheduler do
  @moduledoc false

  use GenServer

  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.Previews.Generator

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(state) do
    config = Store.get()
    schedule_tick(config.preview_check_interval)
    {:ok, state}
  end

  @impl true
  def handle_info(:tick, state) do
    config = Store.get()

    Task.Supervisor.start_child(SimpleMediaServer.PreviewTaskSupervisor, fn ->
      Process.flag(:priority, :low)

      config.cameras
      |> Enum.filter(& &1.enabled)
      |> Task.async_stream(
        fn camera ->
          Process.flag(:priority, :low)
          Generator.generate(camera.name)
        end,
        max_concurrency: max(config.preview_max_concurrency, 1),
        timeout: :infinity
      )
      |> Stream.run()
    end)

    schedule_tick(config.preview_check_interval)
    {:noreply, state}
  end

  defp schedule_tick(interval_ms) do
    Process.send_after(self(), :tick, interval_ms)
  end
end
