defmodule SimpleMediaServer.Config.Store do
  @moduledoc false

  use GenServer

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Loader

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def get do
    GenServer.call(__MODULE__, :get)
  end

  def cameras do
    GenServer.call(__MODULE__, :cameras)
  end

  def fetch_camera(name) when is_binary(name) do
    GenServer.call(__MODULE__, {:fetch_camera, name})
  end

  @impl true
  def init(_state) do
    {:ok, Loader.load!()}
  end

  @impl true
  def handle_call(:get, _from, config) do
    {:reply, config, config}
  end

  @impl true
  def handle_call(:cameras, _from, config) do
    {:reply, config.cameras, config}
  end

  @impl true
  def handle_call({:fetch_camera, name}, _from, config) do
    {:reply, Config.fetch_camera(config, name), config}
  end
end
