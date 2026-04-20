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

    Enum.each(config.cameras, fn camera ->
      Task.Supervisor.start_child(SimpleMediaServer.PreviewTaskSupervisor, fn ->
        Generator.generate(camera.name)
      end)
    end)

    schedule_tick(config.preview_check_interval)
    {:noreply, state}
  end

  defp schedule_tick(interval_ms) do
    Process.send_after(self(), :tick, interval_ms)
  end
end
