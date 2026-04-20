defmodule SimpleMediaServer.Retention.Scheduler do
  @moduledoc false

  use GenServer

  alias SimpleMediaServer.Config.Loader
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.Retention.Cleaner

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(state) do
    config = Store.get()
    schedule_tick(config.cleanup_interval_minutes)
    {:ok, state}
  end

  @impl true
  def handle_info(:tick, state) do
    latest_config =
      case Loader.load() do
        {:ok, config} -> config
        {:error, _reason} -> Store.get()
      end

    Cleaner.cleanup(latest_config.dvr_root, latest_config.cameras)
    schedule_tick(Store.get().cleanup_interval_minutes)
    {:noreply, state}
  end

  defp schedule_tick(interval_minutes) do
    Process.send_after(self(), :tick, interval_minutes * 60 * 1_000)
  end
end
