defmodule SesameDvr.Config.Store do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config
  alias SesameDvr.Config.Loader
  alias SesameDvr.Config.Writer
  alias SesameDvr.Ingest.Producer
  alias SesameDvr.Web.AdminPassword
  alias SesameDvr.Web.ManagementToken

  @fast_reads Application.compile_env(:sesame_dvr, :config_store_fast_reads, true)
  @public_config_key {__MODULE__, :public_config}
  @indexed_config_key {__MODULE__, :indexed_config}
  @write_call_timeout_ms 60_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def get do
    case cached_public_config() do
      %Config{} = config -> config
      nil -> GenServer.call(__MODULE__, :get)
    end
  end

  def reload do
    GenServer.call(__MODULE__, :reload)
  end

  def cameras do
    case cached_indexed_config() do
      %Config{} = config -> config.cameras
      nil -> GenServer.call(__MODULE__, :cameras)
    end
  end

  def camera_names_set do
    case cached_indexed_config() do
      %Config{} = config -> Map.fetch!(config, :camera_names_set)
      nil -> GenServer.call(__MODULE__, :camera_names_set)
    end
  end

  def multi_bitrate_streams do
    case cached_indexed_config() do
      %Config{} = config -> config.multi_bitrate_streams
      nil -> GenServer.call(__MODULE__, :multi_bitrate_streams)
    end
  end

  def onvif_devices do
    case cached_indexed_config() do
      %Config{} = config -> config.onvif_devices
      nil -> GenServer.call(__MODULE__, :onvif_devices)
    end
  end

  def agents do
    case cached_indexed_config() do
      %Config{} = config -> config.agents
      nil -> GenServer.call(__MODULE__, :agents)
    end
  end

  def agent_cameras do
    case cached_indexed_config() do
      %Config{} = config -> config.agent_cameras
      nil -> GenServer.call(__MODULE__, :agent_cameras)
    end
  end

  def agent_cameras(agent_id) when is_binary(agent_id) do
    case cached_indexed_config() do
      %Config{} = config ->
        config.agent_cameras
        |> Enum.filter(&(&1.agent_id == agent_id))

      nil ->
        GenServer.call(__MODULE__, {:agent_cameras, agent_id})
    end
  end

  def fetch_onvif_device(id) when is_binary(id) do
    case cached_indexed_config() do
      %Config{} = config -> fetch_from_index(config, :onvif_by_id, id)
      nil -> GenServer.call(__MODULE__, {:fetch_onvif_device, id})
    end
  end

  def fetch_agent(id) when is_binary(id) do
    case cached_indexed_config() do
      %Config{} = config -> fetch_from_index(config, :agent_by_id, id)
      nil -> GenServer.call(__MODULE__, {:fetch_agent, id})
    end
  end

  def fetch_camera(name) when is_binary(name) do
    case cached_indexed_config() do
      %Config{} = config -> fetch_from_index(config, :camera_by_name, name)
      nil -> GenServer.call(__MODULE__, {:fetch_camera, name})
    end
  end

  def fetch_multi_bitrate_stream(name) when is_binary(name) do
    case cached_indexed_config() do
      %Config{} = config -> fetch_from_index(config, :multi_bitrate_stream_by_name, name)
      nil -> GenServer.call(__MODULE__, {:fetch_multi_bitrate_stream, name})
    end
  end

  def add_camera(%Config.Camera{} = camera) do
    write_call({:add_camera, camera})
  end

  def update_camera(%Config.Camera{} = camera) do
    write_call({:update_camera, camera})
  end

  def delete_camera(name) when is_binary(name) do
    write_call({:delete_camera, name})
  end

  def add_onvif_device(%Config.OnvifDevice{} = device) do
    write_call({:add_onvif_device, device})
  end

  def update_onvif_device(%Config.OnvifDevice{} = device) do
    write_call({:update_onvif_device, device})
  end

  def update_onvif_devices(devices) when is_list(devices) do
    write_call({:update_onvif_devices, devices})
  end

  def delete_onvif_device(id) when is_binary(id) do
    write_call({:delete_onvif_device, id})
  end

  def delete_onvif_devices(ids) when is_list(ids) do
    write_call({:delete_onvif_devices, ids})
  end

  def add_agent(%Config.Agent{} = agent) do
    write_call({:add_agent, agent})
  end

  def update_agent(%Config.Agent{} = agent) do
    write_call({:update_agent, agent})
  end

  def delete_agent(id) when is_binary(id) do
    write_call({:delete_agent, id})
  end

  def update_agent_cameras(agent_id, cameras) when is_binary(agent_id) and is_list(cameras) do
    write_call({:update_agent_cameras, agent_id, cameras})
  end

  def merge_onvif_devices(devices) when is_list(devices) do
    write_call({:merge_onvif_devices, devices})
  end

  def set_camera_enabled(name, enabled) when is_binary(name) and is_boolean(enabled) do
    write_call({:set_camera_enabled, name, enabled})
  end

  def set_cameras_enabled(names, enabled) when is_list(names) and is_boolean(enabled) do
    write_call({:set_cameras_enabled, names, enabled})
  end

  def set_auth_backend_url(url) when is_binary(url) or is_nil(url) do
    write_call({:set_auth_backend_url, normalize_optional_string(url)})
  end

  def set_storage_volume_enabled(volume_id, enabled)
      when is_binary(volume_id) and is_boolean(enabled) do
    write_call({:set_storage_volume_enabled, volume_id, enabled})
  end

  def disable_storage_volume(volume_id) when is_binary(volume_id) do
    write_call({:disable_storage_volume, volume_id})
  end

  def set_storage_volume_writable(volume_id, writable)
      when is_binary(volume_id) and is_boolean(writable) do
    write_call({:set_storage_volume_writable, volume_id, writable})
  end

  def update_global_config(updates) when is_map(updates) do
    write_call({:update_global_config, updates})
  end

  defp write_call(message) do
    GenServer.call(__MODULE__, message, @write_call_timeout_ms)
  end

  @impl true
  def init(_state) do
    config = Loader.load!()
    Producer.validate_config!(config)
    {:ok, config |> indexed_config() |> publish_cache()}
  end

  @impl true
  def handle_call(:get, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)
    {:reply, public_config(state), state}
  end

  @impl true
  def handle_call(:reload, _from, state) do
    config = Loader.load!()
    Producer.validate_config!(config)
    state = config |> indexed_config() |> publish_cache()
    {:reply, {:ok, public_config(state)}, state}
  rescue
    error -> {:reply, {:error, error}, state}
  end

  @impl true
  def handle_call(:cameras, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)
    {:reply, state.cameras, state}
  end

  @impl true
  def handle_call(:camera_names_set, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)
    {:reply, Map.fetch!(state, :camera_names_set), state}
  end

  @impl true
  def handle_call(:multi_bitrate_streams, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)
    {:reply, state.multi_bitrate_streams, state}
  end

  @impl true
  def handle_call(:onvif_devices, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)
    {:reply, state.onvif_devices, state}
  end

  @impl true
  def handle_call(:agents, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)
    {:reply, state.agents, state}
  end

  @impl true
  def handle_call(:agent_cameras, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)
    {:reply, state.agent_cameras, state}
  end

  @impl true
  def handle_call({:agent_cameras, agent_id}, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)

    {:reply, Enum.filter(state.agent_cameras, &(&1.agent_id == agent_id)), state}
  end

  @impl true
  def handle_call({:fetch_camera, name}, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)

    reply =
      case Map.fetch!(state, :camera_by_name) |> Map.fetch(name) do
        {:ok, camera} -> {:ok, camera}
        :error -> :error
      end

    {:reply, reply, state}
  end

  @impl true
  def handle_call({:fetch_multi_bitrate_stream, name}, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)

    reply =
      case Map.fetch!(state, :multi_bitrate_stream_by_name) |> Map.fetch(name) do
        {:ok, stream} -> {:ok, stream}
        :error -> :error
      end

    {:reply, reply, state}
  end

  @impl true
  def handle_call({:fetch_onvif_device, id}, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)

    reply =
      case Map.fetch!(state, :onvif_by_id) |> Map.fetch(id) do
        {:ok, device} -> {:ok, device}
        :error -> :error
      end

    {:reply, reply, state}
  end

  @impl true
  def handle_call({:fetch_agent, id}, _from, state) do
    state = ensure_index(state)
    state = publish_cache(state)

    reply =
      case Map.fetch!(state, :agent_by_id) |> Map.fetch(id) do
        {:ok, agent} -> {:ok, agent}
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
  def handle_call({:add_onvif_device, device}, _from, state) do
    state = ensure_index(state)
    key = Config.onvif_device_key(device)

    cond do
      Map.has_key?(Map.fetch!(state, :onvif_by_id), device.id) ->
        {:reply, {:error, :already_exists}, state}

      MapSet.member?(Map.fetch!(state, :onvif_dedupe_keys), key) ->
        {:reply, {:error, :already_exists}, state}

      true ->
        state
        |> Map.update!(:onvif_devices, &(&1 ++ [device]))
        |> persist_and_reply({:ok, device}, state)
    end
  end

  @impl true
  def handle_call({:update_onvif_device, device}, _from, state) do
    state = ensure_index(state)

    case Map.fetch!(state, :onvif_by_id) |> Map.fetch(device.id) do
      {:ok, _existing} ->
        duplicate? =
          Enum.any?(state.onvif_devices, fn existing ->
            existing.id != device.id and
              Config.onvif_device_key(existing) == Config.onvif_device_key(device)
          end)

        if duplicate? do
          {:reply, {:error, :already_exists}, state}
        else
          updated_devices =
            Enum.map(state.onvif_devices, fn
              %{id: id} when id == device.id -> device
              other -> other
            end)

          state
          |> Map.put(:onvif_devices, updated_devices)
          |> persist_and_reply({:ok, device}, state)
        end

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_call({:delete_onvif_device, id}, _from, state) do
    state = ensure_index(state)

    case Map.fetch!(state, :onvif_by_id) |> Map.fetch(id) do
      {:ok, device} ->
        updated_devices = Enum.reject(state.onvif_devices, &(&1.id == id))

        state
        |> Map.put(:onvif_devices, updated_devices)
        |> persist_and_reply({:ok, device}, state)

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_call({:delete_onvif_devices, ids}, _from, state) do
    state = ensure_index(state)
    ids = ids |> Enum.filter(&is_binary/1) |> Enum.uniq()
    id_set = MapSet.new(ids)

    deleted_devices =
      state.onvif_devices
      |> Enum.filter(&MapSet.member?(id_set, &1.id))

    if deleted_devices == [] do
      {:reply, {:ok, []}, state}
    else
      updated_devices = Enum.reject(state.onvif_devices, &MapSet.member?(id_set, &1.id))

      state
      |> Map.put(:onvif_devices, updated_devices)
      |> persist_and_reply({:ok, deleted_devices}, state)
    end
  end

  @impl true
  def handle_call({:add_agent, agent}, _from, state) do
    state = ensure_index(state)

    case Map.fetch!(state, :agent_by_id) |> Map.fetch(agent.id) do
      {:ok, _agent} ->
        {:reply, {:error, :already_exists}, state}

      :error ->
        state
        |> Map.update!(:agents, &(&1 ++ [agent]))
        |> persist_and_reply({:ok, agent}, state)
    end
  end

  @impl true
  def handle_call({:update_agent, agent}, _from, state) do
    state = ensure_index(state)

    case Map.fetch!(state, :agent_by_id) |> Map.fetch(agent.id) do
      {:ok, _existing} ->
        updated_agents =
          Enum.map(state.agents, fn
            %{id: id} when id == agent.id -> agent
            other -> other
          end)

        state
        |> Map.put(:agents, updated_agents)
        |> persist_and_reply({:ok, agent}, state)

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_call({:delete_agent, id}, _from, state) do
    state = ensure_index(state)

    case Map.fetch!(state, :agent_by_id) |> Map.fetch(id) do
      {:ok, agent} ->
        updated_agents = Enum.reject(state.agents, &(&1.id == id))
        updated_agent_cameras = Enum.reject(state.agent_cameras, &(&1.agent_id == id))

        state
        |> Map.put(:agents, updated_agents)
        |> Map.put(:agent_cameras, updated_agent_cameras)
        |> persist_and_reply({:ok, agent}, state)

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_call({:update_agent_cameras, agent_id, cameras}, _from, state) do
    state = ensure_index(state)

    cond do
      not Map.has_key?(Map.fetch!(state, :agent_by_id), agent_id) ->
        {:reply, {:error, :not_found}, state}

      not Enum.all?(cameras, &match?(%Config.AgentCamera{agent_id: ^agent_id}, &1)) ->
        {:reply, {:error, :invalid_agent_cameras}, state}

      duplicate_values?(Enum.map(cameras, &Config.agent_camera_key/1)) ->
        {:reply, {:error, :duplicate_agent_camera_id}, state}

      true ->
        updated_agent_cameras =
          state.agent_cameras
          |> Enum.reject(&(&1.agent_id == agent_id))
          |> Kernel.++(cameras)

        state
        |> Map.put(:agent_cameras, updated_agent_cameras)
        |> persist_and_reply({:ok, cameras}, state)
    end
  end

  @impl true
  def handle_call({:update_onvif_devices, []}, _from, state) do
    {:reply, {:ok, []}, ensure_index(state)}
  end

  @impl true
  def handle_call({:update_onvif_devices, devices}, _from, state) do
    state = ensure_index(state)

    with true <- Enum.all?(devices, &match?(%Config.OnvifDevice{}, &1)),
         ids <- Enum.map(devices, & &1.id),
         true <- ids == Enum.uniq(ids),
         true <- Enum.all?(ids, &Map.has_key?(Map.fetch!(state, :onvif_by_id), &1)) do
      replacement_by_id = Map.new(devices, &{&1.id, &1})

      updated_devices =
        Enum.map(state.onvif_devices, fn existing ->
          Map.get(replacement_by_id, existing.id, existing)
        end)

      duplicate? =
        updated_devices
        |> Enum.map(&Config.onvif_device_key/1)
        |> duplicate_values?()

      if duplicate? do
        {:reply, {:error, :already_exists}, state}
      else
        state
        |> Map.put(:onvif_devices, updated_devices)
        |> persist_and_reply({:ok, devices}, state)
      end
    else
      false -> {:reply, {:error, :invalid_onvif_devices}, state}
    end
  end

  @impl true
  def handle_call({:merge_onvif_devices, devices}, _from, state) do
    state = ensure_index(state)

    {added, next_devices, _seen_keys, _seen_ids} =
      Enum.reduce(
        devices,
        {[], state.onvif_devices, Map.fetch!(state, :onvif_dedupe_keys),
         MapSet.new(Map.keys(Map.fetch!(state, :onvif_by_id)))},
        fn device, {added, acc, seen_keys, seen_ids} ->
          key = Config.onvif_device_key(device)

          if MapSet.member?(seen_keys, key) or MapSet.member?(seen_ids, device.id) do
            {added, acc, seen_keys, seen_ids}
          else
            {[device | added], acc ++ [device], MapSet.put(seen_keys, key),
             MapSet.put(seen_ids, device.id)}
          end
        end
      )

    if added == [] do
      {:reply, {:ok, []}, state}
    else
      state
      |> Map.put(:onvif_devices, next_devices)
      |> persist_and_reply({:ok, Enum.reverse(added)}, state)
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
  def handle_call({:set_cameras_enabled, names, enabled}, _from, state) do
    state = ensure_index(state)
    camera_by_name = Map.fetch!(state, :camera_by_name)

    {updated_cameras, missing_names} =
      names
      |> Enum.filter(&is_binary/1)
      |> Enum.uniq()
      |> Enum.reduce({[], []}, fn name, {found, missing} ->
        case Map.fetch(camera_by_name, name) do
          {:ok, camera} -> {[%{camera | enabled: enabled} | found], missing}
          :error -> {found, [name | missing]}
        end
      end)
      |> then(fn {found, missing} -> {Enum.reverse(found), Enum.reverse(missing)} end)

    if updated_cameras == [] do
      {:reply, {:ok, [], missing_names}, state}
    else
      updated_by_name = Map.new(updated_cameras, &{&1.name, &1})

      next_cameras =
        Enum.map(state.cameras, fn camera ->
          Map.get(updated_by_name, camera.name, camera)
        end)

      state
      |> Map.put(:cameras, next_cameras)
      |> persist_and_reply({:ok, updated_cameras, missing_names}, state)
    end
  end

  @impl true
  def handle_call({:set_auth_backend_url, url}, _from, state) do
    state = ensure_index(state)
    next_config = %{public_config(state) | auth_backend_url: url}
    persist_and_reply(next_config, {:ok, next_config}, state)
  end

  @impl true
  def handle_call({:set_storage_volume_enabled, volume_id, enabled}, _from, state) do
    update_storage_volume(state, volume_id, fn volume -> %{volume | enabled: enabled} end)
  end

  @impl true
  def handle_call({:disable_storage_volume, volume_id}, _from, state) do
    update_storage_volume(state, volume_id, fn volume ->
      %{volume | enabled: false, writable: false}
    end)
  end

  @impl true
  def handle_call({:set_storage_volume_writable, volume_id, writable}, _from, state) do
    update_storage_volume(state, volume_id, fn volume -> %{volume | writable: writable} end)
  end

  @impl true
  def handle_call({:update_global_config, updates}, _from, state) do
    state = ensure_index(state)
    config = public_config(state)

    case normalize_global_updates(updates, config) do
      {:ok, normalized_updates} ->
        {password, normalized_updates} = Map.pop(normalized_updates, "adminUiPassword")
        {management_token, normalized_updates} = Map.pop(normalized_updates, "managementToken")

        {metrics_bearer_token, normalized_updates} =
          Map.pop(normalized_updates, "metricsBearerToken")

        {metrics_basic_password, normalized_updates} =
          Map.pop(normalized_updates, "metricsBasicPassword")

        next_raw =
          config
          |> Writer.to_map()
          |> maybe_drop_default_storage_for_validation(config)
          |> Map.merge(normalized_updates)
          |> maybe_put_admin_password_hash(password)
          |> maybe_put_management_token_hash(management_token)
          |> maybe_put_metrics_bearer_token_hash(metrics_bearer_token)
          |> maybe_put_metrics_basic_password_hash(metrics_basic_password)

        case Loader.from_map(next_raw) do
          {:ok, next_config} -> persist_and_reply(next_config, {:ok, next_config}, state)
          {:error, reason} -> {:reply, {:error, {:invalid_global_config, reason}}, state}
        end

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @string_global_keys MapSet.new(["dvrRoot"])
  @optional_string_global_keys MapSet.new([
                                 "authBackendUrl",
                                 "metricsBasicUsername",
                                 "whepExternalBaseUrl"
                               ])
  @optional_range_string_global_keys MapSet.new(["webrtcUdpPortRange"])
  @password_global_keys MapSet.new([
                          "adminUiPassword",
                          "managementToken",
                          "metricsBearerToken",
                          "metricsBasicPassword"
                        ])

  @integer_global_keys MapSet.new([
                         "ffmpegRestartDelayMs",
                         "cameraStopTimeoutMs",
                         "previewCheckInterval",
                         "previewMaxConcurrency",
                         "previewMaxCandidatesPerScan",
                         "previewMinIntervalMs",
                         "ffprobeMaxConcurrency",
                         "onvifEventPullIntervalMs",
                         "eventArchivePaddingBeforeMs",
                         "eventArchivePaddingAfterMs",
                         "liveWindow",
                         "cleanupIntervalMinutes",
                         "archiveStaleRestartAfterSeconds"
                       ])

  @number_global_keys MapSet.new(["previewDuration", "segmentDuration"])

  @boolean_global_keys MapSet.new([
                         "previewEnabled",
                         "previewMp4CacheEnabled",
                         "previewJpegEnabled",
                         "archiveStaleRestartEnabled"
                       ])

  @enum_global_values %{
    "ingestProducer" => ["ffmpeg_nif"],
    "interfaceLanguage" => Config.supported_interface_languages(),
    "metricsAuthMode" => Config.metrics_auth_modes(),
    "previewJpegScale" => Config.preview_jpeg_scales()
  }

  @structured_global_keys MapSet.new(["storage", "multiBitrateStreams"])

  @global_config_keys Enum.reduce(
                        [
                          @string_global_keys,
                          @optional_string_global_keys,
                          @optional_range_string_global_keys,
                          @integer_global_keys,
                          @number_global_keys,
                          @boolean_global_keys,
                          @password_global_keys,
                          MapSet.new(Map.keys(@enum_global_values)),
                          @structured_global_keys
                        ],
                        MapSet.new(),
                        &MapSet.union/2
                      )

  defp normalize_global_updates(updates, %Config{} = config) do
    unknown_keys =
      updates
      |> Map.keys()
      |> Enum.reject(&MapSet.member?(@global_config_keys, &1))

    if unknown_keys == [] do
      updates
      |> Enum.reduce_while({:ok, %{}}, fn {key, value}, {:ok, acc} ->
        case normalize_global_update(key, value, config) do
          {:ok, normalized_value} -> {:cont, {:ok, Map.put(acc, key, normalized_value)}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    else
      {:error, {:unknown_global_config_fields, Enum.sort(unknown_keys)}}
    end
  end

  defp normalize_global_update("adminUiPassword", value, _config) do
    with {:ok, password} <- normalize_password(value),
         false <- AdminPassword.default_password?(password) do
      {:ok, password}
    else
      true -> {:error, :default_admin_password_forbidden}
      {:error, reason} -> {:error, reason}
    end
  end

  defp normalize_global_update(key, value, config) do
    cond do
      MapSet.member?(@string_global_keys, key) ->
        normalize_required_string(value)

      MapSet.member?(@optional_string_global_keys, key) ->
        {:ok, normalize_optional_string(value)}

      MapSet.member?(@optional_range_string_global_keys, key) ->
        normalize_optional_range_string(value)

      MapSet.member?(@password_global_keys, key) ->
        normalize_password(value)

      MapSet.member?(@integer_global_keys, key) ->
        normalize_integer(key, value)

      MapSet.member?(@number_global_keys, key) ->
        normalize_number(key, value)

      MapSet.member?(@boolean_global_keys, key) ->
        normalize_boolean(value)

      Map.has_key?(@enum_global_values, key) ->
        normalize_enum(value, Map.fetch!(@enum_global_values, key))

      MapSet.member?(@structured_global_keys, key) ->
        normalize_structured_config(key, value, config)
    end
  end

  defp normalize_required_string(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: {:error, :invalid_global_config_value}, else: {:ok, value}
  end

  defp normalize_required_string(_value), do: {:error, :invalid_global_config_value}

  defp normalize_password(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: {:error, :invalid_global_config_value}, else: {:ok, value}
  end

  defp normalize_password(_value), do: {:error, :invalid_global_config_value}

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

  defp normalize_structured_config("storage", value, _config) when is_map(value), do: {:ok, value}

  defp normalize_structured_config("multiBitrateStreams", value, %Config{} = config)
       when is_list(value) do
    with :ok <- validate_current_multi_bitrate_names(value, config) do
      {:ok, value}
    end
  end

  defp normalize_structured_config(_key, _value, _config),
    do: {:error, :invalid_global_config_value}

  defp validate_current_multi_bitrate_names(raw_streams, %Config{} = config) do
    # Loader.from_map/1 accepts legacy Unicode identifiers so old configs keep
    # booting. Config updates are writes, so this pre-check allows unchanged
    # legacy names only and requires ASCII-safe names for newly created ids.
    existing_stream_names = MapSet.new(Enum.map(config.multi_bitrate_streams, & &1.name))

    existing_variant_names_by_stream =
      Map.new(config.multi_bitrate_streams, fn stream ->
        {stream.name, MapSet.new(Enum.map(stream.variants, & &1.name))}
      end)

    raw_streams
    |> Enum.with_index()
    |> Enum.reduce_while(:ok, fn {raw_stream, stream_index}, :ok ->
      case validate_current_multi_bitrate_stream_name(
             raw_stream,
             stream_index,
             existing_stream_names,
             existing_variant_names_by_stream
           ) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, {:invalid_global_config, reason}}}
      end
    end)
  end

  defp validate_current_multi_bitrate_stream_name(
         %{} = raw_stream,
         stream_index,
         existing_stream_names,
         existing_variant_names_by_stream
       ) do
    name = trimmed_optional_string(Map.get(raw_stream, "name"))
    existing_stream? = MapSet.member?(existing_stream_names, name)

    cond do
      is_nil(name) ->
        :ok

      existing_stream? and Config.legacy_valid_stream_name?(name) ->
        existing_variant_names = Map.get(existing_variant_names_by_stream, name, MapSet.new())

        validate_current_multi_bitrate_variant_names(
          raw_stream,
          stream_index,
          existing_variant_names
        )

      Config.valid_stream_name?(name) ->
        validate_current_multi_bitrate_variant_names(raw_stream, stream_index, MapSet.new())

      true ->
        {:error, {:invalid_multi_bitrate_stream, stream_index, :invalid_name}}
    end
  end

  defp validate_current_multi_bitrate_stream_name(
         _raw_stream,
         _stream_index,
         _existing_stream_names,
         _existing_variant_names_by_stream
       ),
       do: :ok

  defp validate_current_multi_bitrate_variant_names(
         %{} = raw_stream,
         stream_index,
         existing_variant_names
       ) do
    case Map.get(raw_stream, "variants") do
      variants when is_list(variants) ->
        variants
        |> Enum.with_index()
        |> Enum.reduce_while(:ok, fn {raw_variant, variant_index}, :ok ->
          case validate_current_multi_bitrate_variant_name(
                 raw_variant,
                 stream_index,
                 variant_index,
                 existing_variant_names
               ) do
            :ok -> {:cont, :ok}
            {:error, reason} -> {:halt, {:error, reason}}
          end
        end)

      _other ->
        :ok
    end
  end

  defp validate_current_multi_bitrate_variant_name(
         %{} = raw_variant,
         stream_index,
         variant_index,
         existing_variant_names
       ) do
    stream_name =
      trimmed_optional_string(Map.get(raw_variant, "streamName")) ||
        trimmed_optional_string(Map.get(raw_variant, "stream"))

    name =
      trimmed_optional_string(Map.get(raw_variant, "name")) ||
        trimmed_optional_string(Map.get(raw_variant, "label")) ||
        stream_name

    cond do
      is_nil(name) ->
        :ok

      MapSet.member?(existing_variant_names, name) and Config.legacy_valid_stream_name?(name) ->
        :ok

      Config.valid_stream_name?(name) ->
        :ok

      true ->
        {:error,
         {:invalid_multi_bitrate_stream, stream_index,
          {:invalid_variant, variant_index, :invalid_name}}}
    end
  end

  defp validate_current_multi_bitrate_variant_name(
         _raw_variant,
         _stream_index,
         _variant_index,
         _existing_variant_names
       ),
       do: :ok

  defp trimmed_optional_string(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp trimmed_optional_string(_value), do: nil

  defp valid_integer?("liveWindow", value), do: value > 0
  defp valid_integer?("previewMaxConcurrency", value), do: value >= 0
  defp valid_integer?("previewMaxCandidatesPerScan", value), do: value > 0
  defp valid_integer?("ffprobeMaxConcurrency", value), do: value > 0
  defp valid_integer?("onvifEventPullIntervalMs", value), do: value > 0
  defp valid_integer?("cleanupIntervalMinutes", value), do: value > 0
  defp valid_integer?(_key, value), do: value >= 0

  defp valid_number?("segmentDuration", value), do: value > 0
  defp valid_number?(_key, value), do: value >= 0

  defp update_storage_volume(state, volume_id, update_fun) when is_function(update_fun, 1) do
    state = ensure_index(state)
    config = public_config(state)
    storage = Config.storage(config)

    case Enum.find(storage.volumes, &(&1.id == volume_id)) do
      %Config.Storage.Volume{} = volume ->
        updated_volume = update_fun.(volume)

        updated_volumes =
          Enum.map(storage.volumes, fn
            %{id: ^volume_id} -> updated_volume
            other -> other
          end)

        next_config = %{config | storage: %{storage | volumes: updated_volumes}}
        persist_and_reply(next_config, {:ok, updated_volume, next_config}, state)

      nil ->
        {:reply, {:error, :not_found}, state}
    end
  end

  defp duplicate_values?(values) do
    values
    |> Enum.reduce_while(MapSet.new(), fn value, seen ->
      if MapSet.member?(seen, value) do
        {:halt, true}
      else
        {:cont, MapSet.put(seen, value)}
      end
    end)
    |> case do
      true -> true
      %MapSet{} -> false
    end
  end

  defp normalize_optional_string(nil), do: nil

  defp normalize_optional_string(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: nil, else: value
  end

  defp normalize_optional_string(_value), do: nil

  defp normalize_optional_range_string(nil), do: {:ok, nil}

  defp normalize_optional_range_string(value) when is_binary(value) do
    {:ok, normalize_optional_string(value)}
  end

  defp normalize_optional_range_string(_value), do: {:error, :invalid_global_config_value}

  defp maybe_put_admin_password_hash(raw, nil), do: raw

  defp maybe_put_admin_password_hash(raw, password) when is_binary(password) do
    Map.put(raw, "adminUiPasswordHash", AdminPassword.hash_password(password))
  end

  defp maybe_put_management_token_hash(raw, nil), do: raw

  defp maybe_put_management_token_hash(raw, token) when is_binary(token) do
    Map.put(raw, "managementTokenHash", ManagementToken.hash_token(token))
  end

  defp maybe_put_metrics_bearer_token_hash(raw, nil), do: raw

  defp maybe_put_metrics_bearer_token_hash(raw, token) when is_binary(token) do
    Map.put(raw, "metricsBearerTokenHash", ManagementToken.hash_token(token))
  end

  defp maybe_put_metrics_basic_password_hash(raw, nil), do: raw

  defp maybe_put_metrics_basic_password_hash(raw, password) when is_binary(password) do
    Map.put(raw, "metricsBasicPasswordHash", AdminPassword.hash_password(password))
  end

  defp maybe_drop_default_storage_for_validation(raw, %Config{} = config) do
    if Config.default_storage?(config), do: Map.delete(raw, "storage"), else: raw
  end

  defp persist_and_reply(%Config{} = next_config, reply, previous_state) do
    next_config = public_config(next_config)

    with :ok <- Producer.validate_config(next_config),
         :ok <- Writer.write(next_config) do
      {:reply, reply, next_config |> indexed_config() |> publish_cache()}
    else
      {:error, :invalid_ingest_producer} ->
        {:reply, {:error, {:invalid_global_config, :invalid_ingest_producer}}, previous_state}

      {:error, reason} ->
        {:reply, {:error, {:persist_failed, reason}}, previous_state}
    end
  end

  defp ensure_index(%Config{} = config) do
    if Map.get(config, :camera_index_source) == config.cameras and
         is_map(Map.get(config, :camera_by_name)) and
         match?(%MapSet{}, Map.get(config, :camera_names_set)) and
         Map.get(config, :multi_bitrate_stream_index_source) == config.multi_bitrate_streams and
         is_map(Map.get(config, :multi_bitrate_stream_by_name)) and
         Map.get(config, :onvif_index_source) == config.onvif_devices and
         is_map(Map.get(config, :onvif_by_id)) and
         match?(%MapSet{}, Map.get(config, :onvif_dedupe_keys)) and
         Map.get(config, :agent_index_source) == config.agents and
         is_map(Map.get(config, :agent_by_id)) and
         Map.get(config, :agent_camera_index_source) == config.agent_cameras and
         is_map(Map.get(config, :agent_camera_by_key)) do
      config
    else
      indexed_config(config)
    end
  end

  defp indexed_config(%Config{} = config) do
    config = public_config(config)

    camera_by_name = Map.new(config.cameras, &{&1.name, &1})
    multi_bitrate_stream_by_name = Map.new(config.multi_bitrate_streams, &{&1.name, &1})
    onvif_by_id = Map.new(config.onvif_devices, &{&1.id, &1})
    agent_by_id = Map.new(config.agents, &{&1.id, &1})
    agent_camera_by_key = Map.new(config.agent_cameras, &{Config.agent_camera_key(&1), &1})

    onvif_dedupe_keys =
      config.onvif_devices |> Enum.map(&Config.onvif_device_key/1) |> MapSet.new()

    config
    |> Map.put(:camera_by_name, camera_by_name)
    |> Map.put(:camera_names_set, MapSet.new(Map.keys(camera_by_name)))
    |> Map.put(:camera_index_source, config.cameras)
    |> Map.put(:multi_bitrate_stream_by_name, multi_bitrate_stream_by_name)
    |> Map.put(:multi_bitrate_stream_index_source, config.multi_bitrate_streams)
    |> Map.put(:onvif_by_id, onvif_by_id)
    |> Map.put(:onvif_dedupe_keys, onvif_dedupe_keys)
    |> Map.put(:onvif_index_source, config.onvif_devices)
    |> Map.put(:agent_by_id, agent_by_id)
    |> Map.put(:agent_index_source, config.agents)
    |> Map.put(:agent_camera_by_key, agent_camera_by_key)
    |> Map.put(:agent_camera_index_source, config.agent_cameras)
  end

  defp public_config(%Config{} = config) do
    Map.drop(config, [
      :camera_by_name,
      :camera_names_set,
      :camera_index_source,
      :multi_bitrate_stream_by_name,
      :multi_bitrate_stream_index_source,
      :onvif_by_id,
      :onvif_dedupe_keys,
      :onvif_index_source,
      :agent_by_id,
      :agent_index_source,
      :agent_camera_by_key,
      :agent_camera_index_source
    ])
  end

  defp fast_reads?, do: @fast_reads

  defp cached_public_config do
    if fast_reads?() do
      case :persistent_term.get(@public_config_key, nil) do
        %Config{} = config -> config
        _other -> nil
      end
    end
  end

  defp cached_indexed_config do
    if fast_reads?() do
      case :persistent_term.get(@indexed_config_key, nil) do
        %Config{} = config -> config
        _other -> nil
      end
    end
  end

  defp fetch_from_index(%Config{} = config, index_key, value) do
    case config |> Map.fetch!(index_key) |> Map.fetch(value) do
      {:ok, entry} -> {:ok, entry}
      :error -> :error
    end
  end

  defp publish_cache(%Config{} = state) do
    if fast_reads?() do
      :persistent_term.put(@indexed_config_key, state)
      :persistent_term.put(@public_config_key, public_config(state))
    end

    state
  end
end
