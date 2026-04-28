defmodule SimpleMediaServer.Retention.Scheduler do
  @moduledoc false

  use GenServer

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Loader
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.EventLogStore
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
        {:ok, config} ->
          config

        {:error, reason} ->
          EventLogStore.append(
            :warning,
            "Retention cleanup config reload failed: #{inspect(reason)}",
            %{
              source: "retention",
              event: "retention_config_reload_failed",
              reason: inspect(reason)
            }
          )

          Store.get()
      end

    now_ms = System.system_time(:millisecond)

    Cleaner.cleanup(Config.segments_root(latest_config), latest_config.cameras, now_ms)
    Cleaner.cleanup_previews(Config.previews_root(latest_config), latest_config.cameras, now_ms)
    Cleaner.cleanup_mirrored_legacy(latest_config, now_ms)
    schedule_tick(Store.get().cleanup_interval_minutes)
    {:noreply, state}
  end

  defp schedule_tick(interval_minutes) do
    Process.send_after(self(), :tick, interval_minutes * 60 * 1_000)
  end
end
