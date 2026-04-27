defmodule SimpleMediaServer.Config.Store do
  @moduledoc false

  use GenServer

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Loader
  alias SimpleMediaServer.Config.Writer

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

  def add_camera(%Config.Camera{} = camera) do
    GenServer.call(__MODULE__, {:add_camera, camera})
  end

  def update_camera(%Config.Camera{} = camera) do
    GenServer.call(__MODULE__, {:update_camera, camera})
  end

  def delete_camera(name) when is_binary(name) do
    GenServer.call(__MODULE__, {:delete_camera, name})
  end

  def set_camera_enabled(name, enabled) when is_binary(name) and is_boolean(enabled) do
    GenServer.call(__MODULE__, {:set_camera_enabled, name, enabled})
  end

  def set_auth_backend_url(url) when is_binary(url) or is_nil(url) do
    GenServer.call(__MODULE__, {:set_auth_backend_url, normalize_optional_string(url)})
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

  @impl true
  def handle_call({:add_camera, camera}, _from, config) do
    case Config.fetch_camera(config, camera.name) do
      {:ok, _camera} ->
        {:reply, {:error, :already_exists}, config}

      :error ->
        config
        |> Map.update!(:cameras, &(&1 ++ [camera]))
        |> persist_and_reply({:ok, camera}, config)
    end
  end

  @impl true
  def handle_call({:update_camera, camera}, _from, config) do
    case Config.fetch_camera(config, camera.name) do
      {:ok, _camera} ->
        updated_cameras =
          Enum.map(config.cameras, fn
            %{name: name} when name == camera.name -> camera
            other -> other
          end)

        config
        |> Map.put(:cameras, updated_cameras)
        |> persist_and_reply({:ok, camera}, config)

      :error ->
        {:reply, {:error, :not_found}, config}
    end
  end

  @impl true
  def handle_call({:delete_camera, name}, _from, config) do
    case Config.fetch_camera(config, name) do
      {:ok, camera} ->
        updated_cameras = Enum.reject(config.cameras, &(&1.name == name))

        config
        |> Map.put(:cameras, updated_cameras)
        |> persist_and_reply({:ok, camera}, config)

      :error ->
        {:reply, {:error, :not_found}, config}
    end
  end

  @impl true
  def handle_call({:set_camera_enabled, name, enabled}, _from, config) do
    case Config.fetch_camera(config, name) do
      {:ok, camera} ->
        updated_camera = %{camera | enabled: enabled}

        updated_cameras =
          Enum.map(config.cameras, fn
            %{name: camera_name} when camera_name == name -> updated_camera
            other -> other
          end)

        config
        |> Map.put(:cameras, updated_cameras)
        |> persist_and_reply({:ok, updated_camera}, config)

      :error ->
        {:reply, {:error, :not_found}, config}
    end
  end

  @impl true
  def handle_call({:set_auth_backend_url, url}, _from, config) do
    next_config = %{config | auth_backend_url: url}
    persist_and_reply(next_config, {:ok, next_config}, config)
  end

  defp normalize_optional_string(nil), do: nil

  defp normalize_optional_string(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: nil, else: value
  end

  defp persist_and_reply(%Config{} = next_config, reply, previous_config) do
    case Writer.write(next_config) do
      :ok -> {:reply, reply, next_config}
      {:error, reason} -> {:reply, {:error, {:persist_failed, reason}}, previous_config}
    end
  end
end
