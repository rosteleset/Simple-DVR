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

  def camera_names_set do
    GenServer.call(__MODULE__, :camera_names_set)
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

  def update_global_config(updates) when is_map(updates) do
    GenServer.call(__MODULE__, {:update_global_config, updates})
  end

  @impl true
  def init(_state) do
    {:ok, indexed_config(Loader.load!())}
  end

  @impl true
  def handle_call(:get, _from, state) do
    state = ensure_index(state)
    {:reply, public_config(state), state}
  end

  @impl true
  def handle_call(:cameras, _from, state) do
    state = ensure_index(state)
    {:reply, state.cameras, state}
  end

  @impl true
  def handle_call(:camera_names_set, _from, state) do
    state = ensure_index(state)
    {:reply, Map.fetch!(state, :camera_names_set), state}
  end

  @impl true
  def handle_call({:fetch_camera, name}, _from, state) do
    state = ensure_index(state)

    reply =
      case Map.fetch!(state, :camera_by_name) |> Map.fetch(name) do
        {:ok, camera} -> {:ok, camera}
        :error -> :error
      end

    {:reply, reply, state}
  end

  @impl true
  def handle_call({:add_camera, camera}, _from, state) do
    state = ensure_index(state)

    case Map.fetch!(state, :camera_by_name) |> Map.fetch(camera.name) do
      {:ok, _camera} ->
        {:reply, {:error, :already_exists}, state}

      :error ->
        state
        |> Map.update!(:cameras, &(&1 ++ [camera]))
        |> persist_and_reply({:ok, camera}, state)
    end
  end

  @impl true
  def handle_call({:update_camera, camera}, _from, state) do
    state = ensure_index(state)

    case Map.fetch!(state, :camera_by_name) |> Map.fetch(camera.name) do
      {:ok, _camera} ->
        updated_cameras =
          Enum.map(state.cameras, fn
            %{name: name} when name == camera.name -> camera
            other -> other
          end)

        state
        |> Map.put(:cameras, updated_cameras)
        |> persist_and_reply({:ok, camera}, state)

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_call({:delete_camera, name}, _from, state) do
    state = ensure_index(state)

    case Map.fetch!(state, :camera_by_name) |> Map.fetch(name) do
      {:ok, camera} ->
        updated_cameras = Enum.reject(state.cameras, &(&1.name == name))

        state
        |> Map.put(:cameras, updated_cameras)
        |> persist_and_reply({:ok, camera}, state)

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_call({:set_camera_enabled, name, enabled}, _from, state) do
    state = ensure_index(state)

    case Map.fetch!(state, :camera_by_name) |> Map.fetch(name) do
      {:ok, camera} ->
        updated_camera = %{camera | enabled: enabled}

        updated_cameras =
          Enum.map(state.cameras, fn
            %{name: camera_name} when camera_name == name -> updated_camera
            other -> other
          end)

        state
        |> Map.put(:cameras, updated_cameras)
        |> persist_and_reply({:ok, updated_camera}, state)

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_call({:set_auth_backend_url, url}, _from, state) do
    state = ensure_index(state)
    next_config = %{public_config(state) | auth_backend_url: url}
    persist_and_reply(next_config, {:ok, next_config}, state)
  end

  @impl true
  def handle_call({:update_global_config, updates}, _from, state) do
    state = ensure_index(state)
    config = public_config(state)

    case normalize_global_updates(updates) do
      {:ok, normalized_updates} ->
        next_raw =
          config
          |> Writer.to_map()
          |> Map.merge(normalized_updates)

        case Loader.from_map(next_raw) do
          {:ok, next_config} -> persist_and_reply(next_config, {:ok, next_config}, state)
          {:error, reason} -> {:reply, {:error, {:invalid_global_config, reason}}, state}
        end

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @string_global_keys MapSet.new(["dvrRoot"])
  @optional_string_global_keys MapSet.new(["authBackendUrl"])

  @integer_global_keys MapSet.new([
                         "ffmpegRestartDelayMs",
                         "cameraStopTimeoutMs",
                         "previewCheckInterval",
                         "previewMaxConcurrency",
                         "previewMinIntervalMs",
                         "ffprobeMaxConcurrency",
                         "liveWindow",
                         "cleanupIntervalMinutes",
                         "archiveStaleRestartAfterSeconds"
                       ])

  @number_global_keys MapSet.new(["previewDuration", "segmentDuration"])

  @boolean_global_keys MapSet.new([
                         "previewEnabled",
                         "previewJpegEnabled",
                         "archiveStaleRestartEnabled"
                       ])

  @ignored_global_keys MapSet.new([
                         "rtmpPushEnabled",
                         "srsApiUrl",
                         "srsStreamMonitorEnabled",
                         "srsStreamMonitorInitialDelayMs",
                         "srsStreamMonitorIntervalMs",
                         "srsStreamMonitorMissingThreshold",
                         "srsStreamMonitorRequestTimeoutMs",
                         "srsStreamMonitorRestartGraceMs"
                       ])

  @enum_global_values %{
    "ingestProducer" => ["ffmpeg_nif", "ffmpeg"]
  }

  @global_config_keys MapSet.union(
                        MapSet.union(
                          MapSet.union(@string_global_keys, @optional_string_global_keys),
                          MapSet.union(@integer_global_keys, @number_global_keys)
                        ),
                        MapSet.union(
                          @boolean_global_keys,
                          MapSet.new(Map.keys(@enum_global_values))
                        )
                      )

  defp normalize_global_updates(updates) do
    updates = Map.drop(updates, MapSet.to_list(@ignored_global_keys))

    unknown_keys =
      updates
      |> Map.keys()
      |> Enum.reject(&MapSet.member?(@global_config_keys, &1))

    if unknown_keys == [] do
      updates
      |> Enum.reduce_while({:ok, %{}}, fn {key, value}, {:ok, acc} ->
        case normalize_global_update(key, value) do
          {:ok, normalized_value} -> {:cont, {:ok, Map.put(acc, key, normalized_value)}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    else
      {:error, {:unknown_global_config_fields, Enum.sort(unknown_keys)}}
    end
  end

  defp normalize_global_update(key, value) do
    cond do
      MapSet.member?(@string_global_keys, key) ->
        normalize_required_string(value)

      MapSet.member?(@optional_string_global_keys, key) ->
        {:ok, normalize_optional_string(value)}

      MapSet.member?(@integer_global_keys, key) ->
        normalize_integer(key, value)

      MapSet.member?(@number_global_keys, key) ->
        normalize_number(key, value)

      MapSet.member?(@boolean_global_keys, key) ->
        normalize_boolean(value)

      Map.has_key?(@enum_global_values, key) ->
        normalize_enum(value, Map.fetch!(@enum_global_values, key))
    end
  end

  defp normalize_required_string(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: {:error, :invalid_global_config_value}, else: {:ok, value}
  end

  defp normalize_required_string(_value), do: {:error, :invalid_global_config_value}

  defp normalize_integer(key, value) when is_integer(value) do
    if valid_integer?(key, value), do: {:ok, value}, else: {:error, :invalid_global_config_value}
  end

  defp normalize_integer(_key, _value), do: {:error, :invalid_global_config_value}

  defp normalize_number(key, value) when is_integer(value) do
    if valid_number?(key, value), do: {:ok, value}, else: {:error, :invalid_global_config_value}
  end

  defp normalize_number(key, value) when is_float(value) do
    if valid_number?(key, value), do: {:ok, value}, else: {:error, :invalid_global_config_value}
  end

  defp normalize_number(_key, _value), do: {:error, :invalid_global_config_value}

  defp normalize_boolean(value) when is_boolean(value), do: {:ok, value}
  defp normalize_boolean(_value), do: {:error, :invalid_global_config_value}

  defp normalize_enum(value, allowed) when is_binary(value) do
    value = String.trim(value)
    if value in allowed, do: {:ok, value}, else: {:error, :invalid_global_config_value}
  end

  defp normalize_enum(_value, _allowed), do: {:error, :invalid_global_config_value}

  defp valid_integer?("liveWindow", value), do: value > 0
  defp valid_integer?("previewMaxConcurrency", value), do: value >= 0
  defp valid_integer?("ffprobeMaxConcurrency", value), do: value > 0
  defp valid_integer?("cleanupIntervalMinutes", value), do: value > 0
  defp valid_integer?(_key, value), do: value >= 0

  defp valid_number?("segmentDuration", value), do: value > 0
  defp valid_number?(_key, value), do: value >= 0

  defp normalize_optional_string(nil), do: nil

  defp normalize_optional_string(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: nil, else: value
  end

  defp persist_and_reply(%Config{} = next_config, reply, previous_state) do
    next_config = public_config(next_config)

    case Writer.write(next_config) do
      :ok -> {:reply, reply, indexed_config(next_config)}
      {:error, reason} -> {:reply, {:error, {:persist_failed, reason}}, previous_state}
    end
  end

  defp ensure_index(%Config{} = config) do
    if Map.get(config, :camera_index_source) == config.cameras and
         is_map(Map.get(config, :camera_by_name)) and
         match?(%MapSet{}, Map.get(config, :camera_names_set)) do
      config
    else
      indexed_config(config)
    end
  end

  defp indexed_config(%Config{} = config) do
    config = public_config(config)

    camera_by_name = Map.new(config.cameras, &{&1.name, &1})

    config
    |> Map.put(:camera_by_name, camera_by_name)
    |> Map.put(:camera_names_set, MapSet.new(Map.keys(camera_by_name)))
    |> Map.put(:camera_index_source, config.cameras)
  end

  defp public_config(%Config{} = config) do
    Map.drop(config, [:camera_by_name, :camera_names_set, :camera_index_source])
  end
end
