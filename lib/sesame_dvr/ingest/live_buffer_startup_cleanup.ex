defmodule SesameDvr.Ingest.LiveBufferStartupCleanup do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Store
  alias SesameDvr.Ingest.LiveBuffer

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    config = Store.get()

    case LiveBuffer.cleanup_disk_dirs(config) do
      :ok ->
        Logger.info("live-buffer disk cleanup completed")

      {:error, reason} ->
        Logger.warning("live-buffer disk cleanup failed reason=#{inspect(reason)}")
    end

    {:ok, %{}}
  end
end
