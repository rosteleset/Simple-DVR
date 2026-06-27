defmodule SesameDvr.Ingest.LiveBufferStartupCleanup do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Ingest.LiveBuffer

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    config_started_ms = monotonic_ms()
    Logger.info("live-buffer disk cleanup loading config")
    config = Store.get()
    config_elapsed_ms = elapsed_ms(config_started_ms)
    volumes = Config.storage_volumes(config)
    cleanup_started_ms = monotonic_ms()

    Logger.info(
      "live-buffer disk cleanup starting mode=#{LiveBuffer.mode()} volumes=#{length(volumes)} config_ms=#{config_elapsed_ms}"
    )

    case LiveBuffer.cleanup_disk_dirs(config) do
      :ok ->
        Logger.info(
          "live-buffer disk cleanup completed elapsed_ms=#{elapsed_ms(cleanup_started_ms)}"
        )

      {:error, reason} ->
        Logger.warning(
          "live-buffer disk cleanup failed elapsed_ms=#{elapsed_ms(cleanup_started_ms)} reason=#{inspect(reason)}"
        )
    end

    {:ok, %{}}
  end

  defp monotonic_ms, do: System.monotonic_time(:millisecond)
  defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
end
