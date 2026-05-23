defmodule SesameDvr.EdgeAgents do
  @moduledoc false

  alias SesameDvr.Config.Agent
  alias SesameDvr.Config.AgentCamera
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Loader
  alias SesameDvr.Config.Store
  alias SesameDvr.Camera.Manager
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.EdgeAgents.PublishTokens
  alias SesameDvr.EdgeAgents.Registry
  alias SesameDvr.EdgeAgents.Redaction
  alias SesameDvr.EventLogStore
  alias SesameDvr.Ingest.PushEndpoint
  alias SesameDvr.Onvif.EventStore
  alias SesameDvr.Web.AdminPassword
  alias SesameDvr.Web.ManagementToken

  @license_features ["edge_agent"]
  @secret_bytes 48

  def license_features, do: @license_features

  def list do
    statuses = Registry.snapshot()

    Store.agents()
    |> Enum.map(&agent_public(&1, Map.get(statuses, &1.id)))
  end

  def fetch(id) when is_binary(id) do
    case Store.fetch_agent(id) do
      {:ok, agent} -> {:ok, agent_public(agent, Registry.status(id))}
      :error -> {:error, :not_found}
    end
  end

  def cameras(agent_id) when is_binary(agent_id) do
    case Store.fetch_agent(agent_id) do
      {:ok, _agent} ->
        runtime = Registry.status(agent_id) || %{}

        {:ok,
         agent_id
         |> Store.agent_cameras()
         |> Enum.map(&agent_camera_public(&1, runtime))}

      :error ->
        {:error, :not_found}
    end
  end

  def metrics do
    statuses = Registry.snapshot()
    agents = Store.agents()
    cameras = Store.agent_cameras()

    base = %{
      total: length(agents),
      enabled: Enum.count(agents, & &1.enabled),
      disabled: Enum.count(agents, &(not &1.enabled)),
      cameras: length(cameras),
      online: 0,
      offline: 0,
      statusDisabled: 0,
      unknown: 0,
      activeMediaSessions: 0,
      activeOnvifCollectors: 0,
      queuedCommands: 0,
      activeCommands: 0,
      failedCommands: 0,
      onvifEventsSent: 0,
      onvifEventsQueued: 0
    }

    Enum.reduce(agents, base, fn agent, acc ->
      runtime = Map.get(statuses, agent.id) || %{}
      status = agent_status(agent, runtime)
      commands = map_get(runtime, :commands) || []

      acc
      |> Map.update!(status_bucket(status), &(&1 + 1))
      |> Map.update!(:activeMediaSessions, &(&1 + active_media_sessions(runtime)))
      |> Map.update!(:activeOnvifCollectors, &(&1 + active_onvif_collectors(runtime)))
      |> Map.update!(:queuedCommands, &(&1 + command_count(commands, ["queued"])))
      |> Map.update!(:activeCommands, &(&1 + command_count(commands, ["sent", "acked"])))
      |> Map.update!(
        :failedCommands,
        &(&1 + command_count(commands, ["failed", "timed_out", "offline"]))
      )
      |> Map.update!(:onvifEventsSent, &(&1 + onvif_events_sent(runtime)))
      |> Map.update!(:onvifEventsQueued, &(&1 + onvif_events_queued(runtime)))
    end)
  end

  def create(raw) when is_map(raw) do
    password = normalized_string(raw["password"] || raw["enrollmentPassword"])

    raw
    |> Map.take(["id", "name", "enabled", "capabilities", "status"])
    |> Map.put_new("createdAt", now_iso8601())
    |> maybe_put_password_hash(password)
    |> Loader.build_agent()
    |> case do
      {:ok, agent} ->
        case Store.add_agent(agent) do
          {:ok, agent} ->
            log(:info, "Edge agent created: #{agent.id}", "agent_created", agent.id)
            {:ok, agent_public(agent), enrollment_result(password)}

          {:error, reason} ->
            {:error, reason}
        end

      {:error, reason} ->
        {:error, {:invalid_agent, reason}}
    end
  end

  def update(id, patch) when is_binary(id) and is_map(patch) do
    with {:ok, agent} <- fetch_config_agent(id),
         {:ok, updates} <- normalize_agent_patch(patch),
         updated <- struct(agent, updates),
         {:ok, updated} <- Store.update_agent(updated) do
      if agent.enabled == true and updated.enabled == false do
        stop_agent_sessions(updated.id, :agent_disabled)
      end

      log(:info, "Edge agent updated: #{updated.id}", "agent_updated", updated.id)
      {:ok, agent_public(updated, Registry.status(updated.id))}
    end
  end

  def delete(id) when is_binary(id) do
    case Store.delete_agent(id) do
      {:ok, agent} ->
        Registry.offline(id)
        log(:warning, "Edge agent deleted: #{id}", "agent_deleted", id)
        {:ok, %{id: agent.id, deleted: true}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def set_enrollment_password(id, password) when is_binary(id) do
    with {:ok, password} <- normalize_password(password),
         {:ok, agent} <- fetch_config_agent(id),
         updated <- %{agent | password_hash: AdminPassword.hash_password(password)},
         {:ok, updated} <- Store.update_agent(updated) do
      log(:info, "Edge agent enrollment password changed: #{id}", "agent_password_changed", id)
      {:ok, agent_public(updated, Registry.status(id))}
    end
  end

  def revoke(id) when is_binary(id) do
    with {:ok, agent} <- fetch_config_agent(id),
         updated <- %{agent | secret_hash: nil, status: "offline"},
         {:ok, updated} <- Store.update_agent(updated) do
      Registry.offline(id)
      log(:warning, "Edge agent secret revoked: #{id}", "agent_secret_revoked", id)
      {:ok, agent_public(updated)}
    end
  end

  def rotate_secret(id) when is_binary(id) do
    with {:ok, agent} <- fetch_config_agent(id),
         true <- enrolled?(agent) || {:error, :agent_not_enrolled},
         secret <- generate_secret(),
         updated <- %{agent | secret_hash: ManagementToken.hash_token(secret), status: "offline"},
         {:ok, updated} <- Store.update_agent(updated) do
      Registry.offline(id)
      log(:warning, "Edge agent secret rotated: #{id}", "agent_secret_rotated", id)
      {:ok, %{agent: agent_public(updated), agentSecret: secret}}
    end
  end

  def enroll(raw, opts \\ []) when is_map(raw) do
    agent_ref = normalized_string(raw["agentId"]) || normalized_string(raw["agentName"])
    password = normalized_string(raw["password"])

    with {:ok, agent} <- find_agent_for_enrollment(agent_ref),
         true <- agent.enabled || {:error, :disabled},
         :ok <- verify_enrollment_password(agent, password),
         secret <- generate_secret(),
         updated <- enrollment_update(agent, secret, raw),
         {:ok, updated} <- Store.update_agent(updated) do
      log(:info, "Edge agent enrolled: #{updated.id}", "agent_enrolled", updated.id)

      {:ok,
       %{
         agentId: updated.id,
         agentSecret: secret,
         serverTime: now_iso8601(),
         controlUrl: control_url(opts)
       }}
    else
      false -> {:error, :disabled}
      {:error, reason} -> {:error, reason}
      :error -> {:error, :not_found}
    end
  end

  def authenticate(agent_id, secret) when is_binary(agent_id) and is_binary(secret) do
    with {:ok, agent} <- fetch_config_agent(agent_id),
         true <- agent.enabled || {:error, :disabled},
         hash when is_binary(hash) <- agent.secret_hash,
         true <- ManagementToken.verify_token(secret, hash) do
      Registry.touch(agent.id, %{version: agent.version, capabilities: agent.capabilities})
      {:ok, agent}
    else
      false -> {:error, :unauthorized}
      nil -> {:error, :unauthorized}
      {:error, reason} -> {:error, reason}
      :error -> {:error, :not_found}
    end
  end

  def authenticate(_agent_id, _secret), do: {:error, :unauthorized}

  def replace_cameras(agent_id, camera_maps) when is_binary(agent_id) and is_list(camera_maps) do
    with {:ok, _agent} <- fetch_config_agent(agent_id),
         {:ok, cameras} <- build_agent_cameras(agent_id, camera_maps),
         {:ok, cameras} <- Store.update_agent_cameras(agent_id, cameras) do
      {:ok, Enum.map(cameras, &agent_camera_public/1)}
    end
  end

  def replace_cameras_if_changed(agent_id, camera_maps)
      when is_binary(agent_id) and is_list(camera_maps) do
    with {:ok, _agent} <- fetch_config_agent(agent_id),
         {:ok, cameras} <- build_agent_cameras(agent_id, camera_maps) do
      current = Store.agent_cameras(agent_id)

      if current == cameras do
        {:ok, Enum.map(current, &agent_camera_public/1)}
      else
        with {:ok, cameras} <- Store.update_agent_cameras(agent_id, cameras) do
          {:ok, Enum.map(cameras, &agent_camera_public/1)}
        end
      end
    end
  end

  def commands(agent_id) when is_binary(agent_id) do
    case Store.fetch_agent(agent_id) do
      {:ok, _agent} -> {:ok, %{agentId: agent_id, commands: Registry.commands(agent_id)}}
      :error -> {:error, :not_found}
    end
  end

  def logs(agent_id) when is_binary(agent_id) do
    case Store.fetch_agent(agent_id) do
      {:ok, _agent} -> {:ok, %{agentId: agent_id, logs: Registry.logs(agent_id)}}
      :error -> {:error, :not_found}
    end
  end

  def command(agent_id, command, payload \\ %{}, opts \\ [])
      when is_binary(agent_id) and is_binary(command) and is_list(opts) do
    case Store.fetch_agent(agent_id) do
      {:ok, %Agent{enabled: false}} ->
        {:error, :disabled}

      {:ok, agent} ->
        with :ok <- authorize_command_capability(agent, command),
             {:ok, payload} <- prepare_command_payload(agent_id, command, payload, opts) do
          command_id = command_id()

          idempotency_key =
            normalized_string(opts[:idempotency_key]) || payload_idempotency_key(payload)

          timeout_ms = integer_value(opts[:timeout_ms]) || payload_timeout_ms(payload)
          payload = command_payload(payload)

          frame =
            %{
              type: "command",
              commandId: command_id,
              command: command,
              payload: payload,
              issuedAt: now_iso8601()
            }
            |> maybe_put(:idempotencyKey, idempotency_key)
            |> maybe_put(:timeoutMs, timeout_ms)

          case Registry.dispatch_command(agent_id, frame,
                 idempotency_key: idempotency_key,
                 timeout_ms: timeout_ms
               ) do
            {:ok, command_state, dispatch_status} ->
              maybe_persist_onvif_request(agent_id, command, payload)

              {:ok,
               command_state
               |> Map.put(:agentId, agent_id)
               |> Map.put(:dispatchStatus, Atom.to_string(dispatch_status))
               |> maybe_put(:duplicate, duplicate_dispatch?(dispatch_status))}

            {:error, reason} ->
              {:error, reason}
          end
        end

      :error ->
        {:error, :not_found}
    end
  end

  def command_await(agent_id, command, payload \\ %{}, opts \\ [])
      when is_binary(agent_id) and is_binary(command) and is_list(opts) do
    timeout_ms =
      opts[:await_timeout_ms] || opts[:timeout_ms] || payload_timeout_ms(payload) || 5_000

    with {:ok, command_state} <- command(agent_id, command, payload, opts) do
      await_command_result(agent_id, command_state.commandId, timeout_ms)
    end
  end

  def update_agent_config(agent_id, config, reason, opts \\ [])
      when is_binary(agent_id) and is_map(config) and is_binary(reason) and is_list(opts) do
    payload = %{"config" => config, "reason" => reason}

    with {:ok, command} <- command_await(agent_id, "update_agent_config", payload, opts) do
      log(
        :info,
        "Edge agent remote config updated: #{agent_id}",
        "agent_remote_config_updated",
        agent_id,
        %{
          reason: reason
        }
      )

      {:ok,
       %{agentId: agent_id, command: command, config: command_result_value(command, "config")}}
    end
  end

  def update_camera_config(agent_id, camera_id, camera, reason, opts \\ [])
      when is_binary(agent_id) and is_binary(camera_id) and is_map(camera) and is_binary(reason) and
             is_list(opts) do
    camera =
      camera
      |> Map.put("id", camera_id)
      |> Map.put("agentCameraId", camera_id)

    payload = %{"camera" => camera, "reason" => reason}

    with {:ok, command} <- command_await(agent_id, "update_camera_config", payload, opts) do
      log(
        :info,
        "Edge agent camera config updated: #{agent_id}/#{camera_id}",
        "agent_camera_config_updated",
        agent_id,
        %{agentCameraId: camera_id, reason: reason}
      )

      {:ok,
       %{
         agentId: agent_id,
         agentCameraId: camera_id,
         command: command,
         camera: command_result_value(command, "camera")
       }}
    end
  end

  def delete_camera_config(agent_id, camera_id, reason, opts \\ [])
      when is_binary(agent_id) and is_binary(camera_id) and is_binary(reason) and is_list(opts) do
    payload = %{"cameraId" => camera_id, "agentCameraId" => camera_id, "reason" => reason}

    with {:ok, command} <- command_await(agent_id, "delete_camera_config", payload, opts) do
      log(
        :warning,
        "Edge agent camera config deleted: #{agent_id}/#{camera_id}",
        "agent_camera_config_deleted",
        agent_id,
        %{agentCameraId: camera_id, reason: reason}
      )

      {:ok, %{agentId: agent_id, agentCameraId: camera_id, command: command, deleted: true}}
    end
  end

  def restore_runtime_on_connect(agent_id, opts \\ [])
      when is_binary(agent_id) and is_list(opts) do
    media =
      Store.get().cameras
      |> Enum.filter(&restore_media_camera?(agent_id, &1))
      |> Enum.map(&restore_media_camera(&1, opts))

    onvif =
      Store.get().cameras
      |> Enum.filter(&restore_onvif_camera?(agent_id, &1))
      |> Enum.map(&restore_onvif_camera(&1, opts))

    %{media: media, onvif: onvif}
  end

  def command_ack(agent_id, command_id, attrs \\ %{})
      when is_binary(agent_id) and is_binary(command_id) and is_map(attrs) do
    case Registry.ack_command(agent_id, command_id, attrs) do
      {:ok, command} ->
        Registry.touch(agent_id, %{lastCommandAck: command})
        {:ok, command}

      {:error, _reason} = error ->
        error
    end
  end

  def command_result(agent_id, command_id, attrs \\ %{})
      when is_binary(agent_id) and is_binary(command_id) and is_map(attrs) do
    case Registry.complete_command(agent_id, command_id, attrs) do
      {:ok, command} ->
        Registry.touch(agent_id, %{lastCommandResult: command})
        {:ok, command}

      {:error, _reason} = error ->
        error
    end
  end

  def touch(agent_id, attrs \\ %{}) when is_binary(agent_id) and is_map(attrs) do
    Registry.touch(agent_id, attrs)
  end

  def append_logs(agent_id, entries) when is_binary(agent_id) and is_list(entries) do
    Registry.append_logs(agent_id, entries)
    :ok
  end

  def verify_publish_token(stream_name, token, attrs \\ [])
      when is_binary(stream_name) and is_binary(token) and is_list(attrs) do
    case find_push_camera_by_stream(stream_name) do
      {:ok, %Camera{push: %{publisher_kind: "agent"}} = camera} ->
        PublishTokens.verify(stream_name, token,
          publisher_kind: "agent",
          agent_id: camera.push.agent_id,
          agent_camera_id: camera.push.agent_camera_id,
          camera_name: camera.name
        )

      {:ok, %Camera{push: %{publisher_kind: "external", token_hash: token_hash}} = camera}
      when is_binary(token_hash) ->
        if external_publish_attrs_match?(camera, attrs) and
             ManagementToken.verify_token(token, token_hash) do
          {:ok,
           %{
             cameraName: camera.name,
             streamName: camera.push.stream_name,
             publisherKind: "external"
           }}
        else
          {:error, :invalid_publish_token}
        end

      {:ok, %Camera{push: %{publisher_kind: "external"}}} ->
        {:error, :publish_token_not_configured}

      :error ->
        {:error, :push_stream_not_found}
    end
  end

  def ingest_onvif_events(agent_id, raw) when is_binary(agent_id) and is_map(raw) do
    with {:ok, agent} <- fetch_config_agent(agent_id),
         :ok <- authorize_agent_capability(agent, "onvif_events"),
         {:ok, events} <- normalize_onvif_event_batch(agent_id, raw) do
      retention_days = SesameDvr.onvif_event_retention_days()

      {stored, failed, duplicate} =
        Enum.reduce(events, {0, 0, 0}, fn {device_id, event}, {stored, failed, duplicate} ->
          case EventStore.append_unique(device_id, event, retention_days) do
            :ok -> {stored + 1, failed, duplicate}
            :duplicate -> {stored, failed, duplicate + 1}
            {:error, _reason} -> {stored, failed + 1, duplicate}
          end
        end)

      Registry.touch(agent_id, %{
        onvifStatus: %{
          lastBatchAt: now_iso8601(),
          lastBatchStored: stored,
          lastBatchFailed: failed,
          lastBatchDuplicate: duplicate
        }
      })

      {:ok, %{agentId: agent_id, stored: stored, failed: failed, duplicate: duplicate}}
    end
  end

  def onvif_device_id(agent_id, agent_camera_id)
      when is_binary(agent_id) and is_binary(agent_camera_id) do
    "agent.#{agent_id}.#{agent_camera_id}"
  end

  def onvif_events(agent_id, agent_camera_id, params \\ %{})
      when is_binary(agent_id) and is_binary(agent_camera_id) do
    with {:ok, _agent} <- fetch_config_agent(agent_id),
         {:ok, _camera} <- fetch_agent_camera(agent_id, agent_camera_id) do
      device_id = onvif_device_id(agent_id, agent_camera_id)

      {:ok,
       device_id
       |> EventStore.list(params)
       |> Map.put(:retentionDays, SesameDvr.onvif_event_retention_days())}
    end
  end

  def camera_onvif_status(agent_id, agent_camera_id)
      when is_binary(agent_id) and is_binary(agent_camera_id) do
    runtime = Registry.status(agent_id) || %{}

    direct =
      runtime
      |> map_get(:onvifStatus)
      |> onvif_status_for_camera(agent_camera_id)

    direct ||
      runtime
      |> map_get(:metrics)
      |> map_get("onvif")
      |> find_onvif_status(agent_camera_id)
  end

  def camera_media_status(agent_id, agent_camera_id)
      when is_binary(agent_id) and is_binary(agent_camera_id) do
    runtime = Registry.status(agent_id) || %{}

    runtime
    |> media_status_from_runtime(agent_camera_id)
  end

  defp enrollment_update(%Agent{} = agent, secret, raw) do
    %{
      agent
      | secret_hash: ManagementToken.hash_token(secret),
        last_seen_at: now_iso8601(),
        version: normalized_string(raw["version"]) || agent.version,
        capabilities: normalize_capabilities(raw["capabilities"], agent.capabilities),
        status: "offline"
    }
  end

  defp find_agent_for_enrollment(nil), do: {:error, :missing_agent}

  defp find_agent_for_enrollment(agent_ref) do
    case Store.fetch_agent(agent_ref) do
      {:ok, agent} ->
        {:ok, agent}

      :error ->
        Store.agents()
        |> Enum.find(&(&1.name == agent_ref))
        |> case do
          %Agent{} = agent -> {:ok, agent}
          nil -> {:error, :not_found}
        end
    end
  end

  defp verify_enrollment_password(%Agent{password_hash: hash}, password)
       when is_binary(hash) and is_binary(password) do
    if AdminPassword.verify_password(password, hash), do: :ok, else: {:error, :unauthorized}
  end

  defp verify_enrollment_password(_agent, _password), do: {:error, :enrollment_password_required}

  defp build_agent_cameras(agent_id, camera_maps) do
    camera_maps
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {camera_map, index}, {:ok, acc} ->
      camera_map = Map.put(camera_map, "agentId", agent_id)

      case Loader.build_agent_camera(camera_map) do
        {:ok, camera} -> {:cont, {:ok, [camera | acc]}}
        {:error, reason} -> {:halt, {:error, {:invalid_agent_camera, index, reason}}}
      end
    end)
    |> case do
      {:ok, cameras} -> {:ok, Enum.reverse(cameras)}
      {:error, _reason} = error -> error
    end
  end

  defp fetch_config_agent(id) do
    case Store.fetch_agent(id) do
      {:ok, agent} -> {:ok, agent}
      :error -> {:error, :not_found}
    end
  end

  defp fetch_agent_camera(agent_id, agent_camera_id) do
    Store.agent_cameras(agent_id)
    |> Enum.find(&(&1.agent_camera_id == agent_camera_id))
    |> case do
      %AgentCamera{} = camera -> {:ok, camera}
      nil -> {:error, :not_found}
    end
  end

  defp onvif_status_for_camera(nil, _agent_camera_id), do: nil

  defp onvif_status_for_camera(status, agent_camera_id) when is_map(status) do
    camera_id = map_get(status, "cameraId") || map_get(status, "agentCameraId")

    cond do
      camera_id == agent_camera_id ->
        map_get(status, "status") || status

      true ->
        nil
    end
  end

  defp onvif_status_for_camera(_status, _agent_camera_id), do: nil

  defp find_onvif_status(statuses, agent_camera_id) when is_list(statuses) do
    Enum.find(statuses, fn status ->
      is_map(status) and
        (map_get(status, "cameraId") == agent_camera_id or
           map_get(status, "agentCameraId") == agent_camera_id)
    end)
  end

  defp find_onvif_status(_statuses, _agent_camera_id), do: nil

  defp media_status_from_runtime(runtime, agent_camera_id) do
    direct =
      runtime
      |> map_get(:mediaStatus)
      |> media_status_for_camera(agent_camera_id)

    direct ||
      runtime
      |> map_get(:metrics)
      |> map_get("media")
      |> find_media_status(agent_camera_id)
  end

  defp media_status_for_camera(nil, _agent_camera_id), do: nil

  defp media_status_for_camera(status, agent_camera_id) when is_map(status) do
    camera_id = map_get(status, "cameraId") || map_get(status, "agentCameraId")
    if camera_id == agent_camera_id, do: status, else: nil
  end

  defp media_status_for_camera(_status, _agent_camera_id), do: nil

  defp find_media_status(statuses, agent_camera_id) when is_list(statuses) do
    Enum.find(statuses, fn status ->
      is_map(status) and
        (map_get(status, "cameraId") == agent_camera_id or
           map_get(status, "agentCameraId") == agent_camera_id)
    end)
  end

  defp find_media_status(_statuses, _agent_camera_id), do: nil

  defp status_bucket("online"), do: :online
  defp status_bucket("offline"), do: :offline
  defp status_bucket("disabled"), do: :statusDisabled
  defp status_bucket(_status), do: :unknown

  defp active_media_sessions(runtime) do
    case map_get(runtime, :activeMediaSessions) do
      value when is_integer(value) and value >= 0 ->
        value

      _other ->
        runtime
        |> map_get(:metrics)
        |> map_get("media")
        |> count_running_statuses()
    end
  end

  defp active_onvif_collectors(runtime) do
    case map_get(runtime, :activeOnvifCollectors) do
      value when is_integer(value) and value >= 0 ->
        value

      _other ->
        runtime
        |> map_get(:metrics)
        |> map_get("onvif")
        |> count_running_statuses()
    end
  end

  defp count_running_statuses(statuses) when is_list(statuses) do
    Enum.count(statuses, &(is_map(&1) and map_get(&1, :running) == true))
  end

  defp count_running_statuses(_statuses), do: 0

  defp command_count(commands, statuses) when is_list(commands) do
    Enum.count(commands, fn command ->
      is_map(command) and map_get(command, :status) in statuses
    end)
  end

  defp command_count(_commands, _statuses), do: 0

  defp onvif_events_sent(runtime) do
    runtime
    |> map_get(:metrics)
    |> map_get("onvif")
    |> sum_status_field(:eventsSent)
  end

  defp onvif_events_queued(runtime) do
    runtime
    |> map_get(:metrics)
    |> map_get("onvifEventSpool")
    |> map_get(:queuedEvents)
    |> non_negative_int()
  end

  defp sum_status_field(statuses, key) when is_list(statuses) do
    Enum.reduce(statuses, 0, fn status, acc ->
      acc + non_negative_int(map_get(status, key))
    end)
  end

  defp sum_status_field(_statuses, _key), do: 0

  defp non_negative_int(value) when is_integer(value) and value >= 0, do: value
  defp non_negative_int(_value), do: 0

  defp map_get(map, key) when is_map(map) and is_atom(key) do
    if Map.has_key?(map, key), do: Map.get(map, key), else: Map.get(map, Atom.to_string(key))
  end

  defp map_get(map, key) when is_map(map) do
    if Map.has_key?(map, key), do: Map.get(map, key), else: Map.get(map, to_string(key))
  end

  defp map_get(_map, _key), do: nil

  defp normalize_onvif_event_batch(agent_id, raw) do
    default_agent_camera_id = normalized_string(raw["agentCameraId"])

    case raw["events"] do
      events when is_list(events) and length(events) <= 1_000 ->
        events
        |> Enum.with_index()
        |> Enum.reduce_while({:ok, []}, fn {event, index}, {:ok, acc} ->
          case normalize_onvif_event(agent_id, default_agent_camera_id, event) do
            {:ok, normalized} -> {:cont, {:ok, [normalized | acc]}}
            {:error, reason} -> {:halt, {:error, {:invalid_agent_onvif_event, index, reason}}}
          end
        end)
        |> case do
          {:ok, normalized} -> {:ok, Enum.reverse(normalized)}
          {:error, _reason} = error -> error
        end

      events when is_list(events) ->
        {:error, :agent_onvif_batch_too_large}

      _other ->
        {:error, :invalid_agent_onvif_events}
    end
  end

  defp normalize_onvif_event(agent_id, default_agent_camera_id, event) when is_map(event) do
    agent_camera_id = normalized_string(event["agentCameraId"]) || default_agent_camera_id
    event_id = normalized_string(event["eventId"]) || normalized_string(event["id"])
    utc_ms = integer_value(event["utcMs"]) || integer_value(event["unixMs"])
    motion = first_present(boolean_value(event["motion"]), nested_motion(event))

    topic =
      normalized_string(event["topic"]) || normalized_string(event["eventType"]) || "agent:onvif"

    if agent_camera_id do
      device_id = onvif_device_id(agent_id, agent_camera_id)

      event_hash =
        event_id ||
          fallback_onvif_event_id(
            agent_id,
            agent_camera_id,
            topic,
            utc_ms,
            event_payload_hash(event)
          )

      normalized =
        %{
          agentId: agent_id,
          agentCameraId: agent_camera_id,
          source: %{agentId: agent_id, agentCameraId: agent_camera_id},
          topic: topic,
          operation:
            normalized_string(event["operation"]) || normalized_string(event["eventType"]),
          eventType: normalized_string(event["eventType"]),
          streamName: normalized_string(event["streamName"]),
          sourceStatus: normalized_string(event["sourceStatus"]),
          payload: map_or_value(event["payload"]),
          data: map_or_value(event["data"]),
          motion: motion,
          motionTransition: normalize_motion_transition(event["motionTransition"]),
          raw: map_or_value(event["raw"])
        }
        |> maybe_put(:id, onvif_event_id(agent_id, agent_camera_id, event_hash))
        |> maybe_put(:eventId, event_id)
        |> maybe_put(
          :eventTime,
          normalized_string(event["eventTime"]) || iso8601_from_unix_ms(utc_ms)
        )
        |> maybe_put(:unixMs, utc_ms)
        |> drop_nil_values()

      {:ok, {device_id, normalized}}
    else
      {:error, :missing_agent_camera_id}
    end
  end

  defp normalize_onvif_event(_agent_id, _default_agent_camera_id, _event),
    do: {:error, :invalid_event}

  defp normalize_agent_patch(patch) do
    allowed = MapSet.new(["name", "enabled", "capabilities", "status", "version"])
    unknown = patch |> Map.keys() |> Enum.reject(&MapSet.member?(allowed, &1))

    if unknown != [] do
      {:error, {:unknown_agent_fields, Enum.sort(unknown)}}
    else
      updates =
        patch
        |> Enum.reduce_while({:ok, %{}}, fn
          {"name", value}, {:ok, acc} ->
            case normalized_string(value) do
              nil -> {:halt, {:error, :invalid_agent_name}}
              name -> {:cont, {:ok, Map.put(acc, :name, name)}}
            end

          {"enabled", value}, {:ok, acc} when is_boolean(value) ->
            {:cont, {:ok, Map.put(acc, :enabled, value)}}

          {"enabled", _value}, _acc ->
            {:halt, {:error, :invalid_agent_enabled}}

          {"capabilities", value}, {:ok, acc} ->
            {:cont, {:ok, Map.put(acc, :capabilities, normalize_capabilities(value, []))}}

          {"status", value}, {:ok, acc} ->
            status = normalized_status(value)

            if status do
              {:cont, {:ok, Map.put(acc, :status, status)}}
            else
              {:halt, {:error, :invalid_agent_status}}
            end

          {"version", value}, {:ok, acc} ->
            {:cont, {:ok, Map.put(acc, :version, normalized_string(value))}}
        end)

      updates
    end
  end

  defp maybe_put_password_hash(raw, nil), do: raw

  defp maybe_put_password_hash(raw, password) do
    Map.put(raw, "passwordHash", AdminPassword.hash_password(password))
  end

  defp enrollment_result(nil), do: %{enrollmentPasswordStored: false}
  defp enrollment_result(_password), do: %{enrollmentPasswordStored: true}

  defp normalize_password(value) do
    case normalized_string(value) do
      nil -> {:error, :invalid_password}
      password -> {:ok, password}
    end
  end

  defp normalized_string(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: nil, else: value
  end

  defp normalized_string(_value), do: nil

  defp integer_value(value) when is_integer(value), do: value
  defp integer_value(value) when is_float(value), do: trunc(value)

  defp integer_value(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {integer, ""} -> integer
      _other -> nil
    end
  end

  defp integer_value(_value), do: nil

  defp boolean_value(value) when is_boolean(value), do: value

  defp boolean_value(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "true" -> true
      "1" -> true
      "yes" -> true
      "on" -> true
      "false" -> false
      "0" -> false
      "no" -> false
      "off" -> false
      _other -> nil
    end
  end

  defp boolean_value(_value), do: nil

  defp nested_motion(event) do
    event
    |> Enum.find_value(fn
      {_key, value} when is_map(value) -> boolean_value(value["motion"] || value[:motion])
      _other -> nil
    end)
  end

  defp normalize_motion_transition(%{} = transition) do
    to = boolean_value(map_get(transition, :to))

    cond do
      is_nil(to) ->
        nil

      Map.has_key?(transition, "from") or Map.has_key?(transition, :from) ->
        %{from: boolean_value(map_get(transition, :from)), to: to}

      true ->
        %{to: to}
    end
  end

  defp normalize_motion_transition(_transition), do: nil

  defp map_or_value(nil), do: nil
  defp map_or_value(value) when is_map(value), do: Redaction.redact(value)

  defp map_or_value(value) when is_binary(value),
    do: value |> normalized_string() |> redact_string_or_nil()

  defp map_or_value(value) when is_boolean(value), do: value
  defp map_or_value(value) when is_number(value), do: value
  defp map_or_value(_value), do: nil

  defp redact_string_or_nil(nil), do: nil
  defp redact_string_or_nil(value), do: Redaction.redact_string(value)

  defp prepare_command_payload(agent_id, command, payload, opts)
       when command in ["start_media", "restart_media"] do
    payload = command_payload(payload)

    with {:ok, camera} <- find_agent_push_camera(agent_id, payload),
         {:ok, publish} <- agent_publish_payload(camera, opts) do
      {:ok,
       payload
       |> Map.put_new("cameraId", camera.push.agent_camera_id)
       |> Map.put_new("cameraName", camera.name)
       |> Map.put_new("streamName", camera.push.stream_name)
       |> Map.put_new("agentCameraId", camera.push.agent_camera_id)
       |> Map.put("publish", publish)}
    end
  end

  defp prepare_command_payload(_agent_id, _command, payload, _opts),
    do: {:ok, command_payload(payload)}

  defp authorize_command_capability(%Agent{} = agent, command) do
    case command_capabilities(command) do
      [] -> :ok
      capabilities -> authorize_any_agent_capability(agent, capabilities)
    end
  end

  defp command_capabilities(command)
       when command in ["start_media", "stop_media", "restart_media"],
       do: ["rtmp_push", "srt_push", "media"]

  defp command_capabilities(command)
       when command in ["scan_onvif", "start_onvif_events", "stop_onvif_events"],
       do: ["onvif_events"]

  defp command_capabilities("test_camera"), do: ["rtmp_push", "srt_push", "media", "onvif_events"]
  defp command_capabilities("collect_diagnostics"), do: ["diagnostics"]
  defp command_capabilities("get_snapshot"), do: []

  defp command_capabilities(command)
       when command in ["update_camera_config", "delete_camera_config", "update_agent_config"],
       do: ["camera_config"]

  defp command_capabilities(_command), do: []

  defp authorize_agent_capability(%Agent{} = agent, capability) do
    if capability in agent.capabilities do
      :ok
    else
      {:error, {:capability_disabled, capability}}
    end
  end

  defp authorize_any_agent_capability(%Agent{} = agent, capabilities) do
    if Enum.any?(capabilities, &(&1 in agent.capabilities)) do
      :ok
    else
      {:error, {:capability_disabled, List.first(capabilities)}}
    end
  end

  defp maybe_persist_onvif_request(agent_id, command, payload)
       when command in ["start_onvif_events", "stop_onvif_events"] do
    requested = command == "start_onvif_events"

    case find_agent_push_camera(agent_id, payload) do
      {:ok, %Camera{push: push} = camera} ->
        if push.onvif_events_requested == requested do
          :ok
        else
          updated = %{camera | push: %{push | onvif_events_requested: requested}}
          _ = Store.update_camera(updated)
          :ok
        end

      {:error, _reason} ->
        :ok
    end
  end

  defp maybe_persist_onvif_request(_agent_id, _command, _payload), do: :ok

  defp await_command_result(agent_id, command_id, timeout_ms) do
    timeout_ms =
      timeout_ms
      |> integer_value()
      |> case do
        nil -> 5_000
        value -> value
      end
      |> max(100)
      |> min(30_000)

    deadline = System.monotonic_time(:millisecond) + timeout_ms
    do_await_command_result(agent_id, command_id, deadline)
  end

  defp do_await_command_result(agent_id, command_id, deadline_ms) do
    Registry.commands(agent_id)
    |> Enum.find(&(map_value(&1, :commandId) == command_id))
    |> case do
      nil ->
        wait_or_timeout(agent_id, command_id, deadline_ms)

      command ->
        case map_value(command, :status) do
          "completed" -> {:ok, command}
          "failed" -> {:error, {:agent_command_failed, command}}
          "timed_out" -> {:error, :agent_command_timeout}
          "offline" -> {:error, :offline}
          _other -> wait_or_timeout(agent_id, command_id, deadline_ms)
        end
    end
  end

  defp wait_or_timeout(agent_id, command_id, deadline_ms) do
    now = System.monotonic_time(:millisecond)

    if now >= deadline_ms do
      {:error, :agent_command_timeout}
    else
      Process.sleep(min(25, deadline_ms - now))
      do_await_command_result(agent_id, command_id, deadline_ms)
    end
  end

  defp map_value(map, key) when is_map(map) and is_atom(key) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp restore_media_camera?(
         agent_id,
         %Camera{
           name: camera_name,
           enabled: enabled,
           source_type: "push",
           push: %{publisher_kind: "agent", agent_id: agent_id, requested: requested}
         }
       ) do
    RuntimeState.runtime_enabled?(camera_name, enabled) and
      (requested == true or RuntimeState.get(camera_name) == :started)
  end

  defp restore_media_camera?(_agent_id, _camera), do: false

  defp restore_onvif_camera?(
         agent_id,
         %Camera{
           enabled: true,
           source_type: "push",
           push: %{
             publisher_kind: "agent",
             agent_id: agent_id,
             onvif_events_requested: true
           }
         }
       ),
       do: true

  defp restore_onvif_camera?(_agent_id, _camera), do: false

  defp restore_media_camera(%Camera{} = camera, opts) do
    with :ok <- Manager.start_runtime(camera),
         {:ok, command} <-
           command(
             camera.push.agent_id,
             "start_media",
             %{
               "cameraName" => camera.name,
               "streamName" => camera.push.stream_name,
               "agentCameraId" => camera.push.agent_camera_id
             },
             opts
           ) do
      %{cameraName: camera.name, status: "requested", commandId: command.commandId}
    else
      {:error, reason} ->
        _ = Manager.stop_runtime(camera.name)
        %{cameraName: camera.name, status: "error", reason: inspect(reason)}
    end
  end

  defp restore_onvif_camera(%Camera{} = camera, opts) do
    case command(
           camera.push.agent_id,
           "start_onvif_events",
           %{
             "cameraName" => camera.name,
             "cameraId" => camera.push.agent_camera_id,
             "agentCameraId" => camera.push.agent_camera_id,
             "streamName" => camera.push.stream_name
           },
           opts
         ) do
      {:ok, command} ->
        %{cameraName: camera.name, status: "requested", commandId: command.commandId}

      {:error, reason} ->
        %{cameraName: camera.name, status: "error", reason: inspect(reason)}
    end
  end

  defp stop_agent_sessions(agent_id, reason) do
    Store.get().cameras
    |> Enum.filter(&agent_push_camera?(agent_id, &1))
    |> Enum.each(fn camera ->
      payload = %{
        "cameraName" => camera.name,
        "cameraId" => camera.push.agent_camera_id,
        "agentCameraId" => camera.push.agent_camera_id,
        "streamName" => camera.push.stream_name,
        "reason" => Atom.to_string(reason)
      }

      _ = dispatch_control_command(agent_id, "stop_media", payload, [])

      _ = dispatch_control_command(agent_id, "stop_onvif_events", payload, [])
    end)

    :ok
  end

  defp dispatch_control_command(agent_id, command, payload, opts) do
    command_id = command_id()
    idempotency_key = normalized_string(opts[:idempotency_key])
    timeout_ms = integer_value(opts[:timeout_ms])

    frame =
      %{
        type: "command",
        commandId: command_id,
        command: command,
        payload: command_payload(payload),
        issuedAt: now_iso8601()
      }
      |> maybe_put(:idempotencyKey, idempotency_key)
      |> maybe_put(:timeoutMs, timeout_ms)

    Registry.dispatch_command(agent_id, frame,
      idempotency_key: idempotency_key,
      timeout_ms: timeout_ms
    )
  end

  defp agent_push_camera?(
         agent_id,
         %Camera{source_type: "push", push: %{publisher_kind: "agent", agent_id: agent_id}}
       ),
       do: true

  defp agent_push_camera?(_agent_id, _camera), do: false

  defp find_agent_push_camera(agent_id, payload) do
    agent_camera_id = normalized_string(payload["agentCameraId"] || payload[:agentCameraId])

    camera_name =
      normalized_string(payload["cameraName"] || payload[:cameraName] || payload["camera"])

    stream_name = normalized_string(payload["streamName"] || payload[:streamName])

    candidates =
      Store.get().cameras
      |> Enum.filter(fn
        %Camera{source_type: "push", push: %{publisher_kind: "agent", agent_id: ^agent_id}} ->
          true

        _other ->
          false
      end)

    selected =
      cond do
        agent_camera_id ->
          Enum.find(candidates, &(&1.push.agent_camera_id == agent_camera_id))

        camera_name ->
          Enum.find(candidates, &(&1.name == camera_name))

        stream_name ->
          Enum.find(candidates, &(&1.push.stream_name == stream_name))

        length(candidates) == 1 ->
          List.first(candidates)

        true ->
          nil
      end

    case selected do
      %Camera{} = camera -> {:ok, camera}
      nil -> {:error, :agent_push_stream_not_found}
    end
  end

  defp find_push_camera_by_stream(stream_name) do
    Store.get().cameras
    |> Enum.find(fn
      %Camera{source_type: "push", push: %{stream_name: ^stream_name}} -> true
      _other -> false
    end)
    |> case do
      %Camera{} = camera -> {:ok, camera}
      nil -> :error
    end
  end

  defp agent_publish_payload(%Camera{} = camera, opts) do
    with {:ok, issued} <- PublishTokens.issue_agent_token(camera, ttl_ms: opts[:publish_ttl_ms]) do
      transport = camera.push.transport || "rtmp"

      publish_url =
        PushEndpoint.publish_url(camera.push.stream_name, issued.token,
          base_url: opts[:base_url],
          transport: transport
        )

      {:ok,
       %{
         "transport" => transport,
         "url" => publish_url,
         "token" => issued.token,
         "expiresAt" => issued.expiresAt,
         "ttlMs" => issued.ttlMs
       }}
    end
  end

  defp external_publish_attrs_match?(%Camera{} = camera, attrs) do
    Enum.all?(attrs, fn
      {:publisher_kind, value} -> blank_or_match?(value, "external")
      {:camera_name, value} -> blank_or_match?(value, camera.name)
      _other -> true
    end)
  end

  defp blank_or_match?(nil, _expected), do: true
  defp blank_or_match?("", _expected), do: true
  defp blank_or_match?(value, expected), do: to_string(value) == to_string(expected)

  defp payload_idempotency_key(payload) when is_map(payload) do
    normalized_string(payload["idempotencyKey"]) || normalized_string(payload[:idempotencyKey])
  end

  defp payload_idempotency_key(_payload), do: nil

  defp payload_timeout_ms(payload) when is_map(payload) do
    integer_value(payload["timeoutMs"]) || integer_value(payload[:timeoutMs])
  end

  defp payload_timeout_ms(_payload), do: nil

  defp command_payload(payload) when is_map(payload) do
    Map.drop(payload, ["idempotencyKey", "timeoutMs", :idempotencyKey, :timeoutMs])
  end

  defp command_payload(_payload), do: %{}

  defp command_result_value(command, key) when is_map(command) and is_binary(key) do
    result = Map.get(command, :result) || Map.get(command, "result") || %{}
    inner = Map.get(result, :result) || Map.get(result, "result") || result

    Map.get(inner, key) ||
      case key do
        "camera" -> Map.get(inner, :camera)
        "config" -> Map.get(inner, :config)
        _other -> nil
      end
  end

  defp duplicate_dispatch?(:duplicate), do: true
  defp duplicate_dispatch?(_status), do: nil

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp drop_nil_values(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end

  defp first_present(nil, fallback), do: fallback
  defp first_present(value, _fallback), do: value

  defp fallback_onvif_event_id(agent_id, agent_camera_id, topic, utc_ms, payload_hash)
       when is_binary(topic) and is_integer(utc_ms) and is_binary(payload_hash) do
    fingerprint =
      :crypto.hash(:sha256, "#{agent_id}|#{agent_camera_id}|#{topic}|#{utc_ms}|#{payload_hash}")
      |> Base.encode16(case: :lower)
      |> binary_part(0, 24)

    "fp:#{fingerprint}"
  end

  defp fallback_onvif_event_id(_agent_id, _agent_camera_id, _topic, _utc_ms, _payload_hash),
    do: nil

  defp event_payload_hash(event) when is_map(event) do
    %{
      payload: map_or_value(event["payload"]),
      data: map_or_value(event["data"]),
      raw: map_or_value(event["raw"]),
      sourceStatus: normalized_string(event["sourceStatus"]),
      operation: normalized_string(event["operation"]) || normalized_string(event["eventType"]),
      motion: first_present(boolean_value(event["motion"]), nested_motion(event))
    }
    |> drop_nil_values()
    |> :erlang.term_to_binary()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp onvif_event_id(_agent_id, _agent_camera_id, nil), do: nil

  defp onvif_event_id(agent_id, agent_camera_id, event_id) do
    "agent:#{agent_id}:#{agent_camera_id}:#{event_id}"
  end

  defp iso8601_from_unix_ms(value) when is_integer(value) do
    case DateTime.from_unix(value, :millisecond) do
      {:ok, datetime} -> DateTime.to_iso8601(datetime)
      {:error, _reason} -> nil
    end
  end

  defp iso8601_from_unix_ms(_value), do: nil

  defp normalize_capabilities(value, _default) when is_list(value) do
    value
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp normalize_capabilities(_value, default), do: default

  defp normalized_status(value) do
    value
    |> normalized_string()
    |> case do
      status when status in ["offline", "online", "disabled", "unknown"] -> status
      _other -> nil
    end
  end

  defp agent_public(%Agent{} = agent, runtime_status \\ nil) do
    runtime_status = runtime_status || %{}

    %{
      id: agent.id,
      name: agent.name,
      enabled: agent.enabled,
      createdAt: agent.created_at,
      lastSeenAt: runtime_status[:lastSeenAt] || agent.last_seen_at,
      version: runtime_status[:version] || agent.version,
      capabilities: runtime_status[:capabilities] || agent.capabilities,
      cameraCount: length(Store.agent_cameras(agent.id)),
      uptimeSeconds: runtime_status[:uptimeSeconds],
      activeMediaSessions: runtime_status[:activeMediaSessions],
      activeOnvifCollectors: runtime_status[:activeOnvifCollectors],
      lastLogLevel: runtime_status[:lastLogLevel],
      lastCommand: runtime_status[:lastCommand],
      status: agent_status(agent, runtime_status),
      runtime: runtime_public(runtime_status),
      enrolled: enrolled?(agent),
      enrollmentPasswordConfigured: is_binary(agent.password_hash) and agent.password_hash != ""
    }
  end

  defp agent_status(%Agent{enabled: false}, _runtime_status), do: "disabled"

  defp agent_status(%Agent{} = agent, runtime_status),
    do: runtime_status[:status] || configured_status(agent)

  defp enrolled?(%Agent{secret_hash: hash}), do: is_binary(hash) and hash != ""

  defp runtime_public(runtime_status) do
    runtime_status
    |> Map.drop([:pid, :commandIndex])
    |> drop_nil_values()
  end

  defp configured_status(%Agent{enabled: false}), do: "disabled"
  defp configured_status(%Agent{status: status}) when is_binary(status), do: status
  defp configured_status(_agent), do: "offline"

  defp agent_camera_public(%AgentCamera{} = camera, runtime_status \\ nil) do
    runtime_status = runtime_status || %{}
    live_media_status = media_status_from_runtime(runtime_status, camera.agent_camera_id)

    live_onvif_status =
      runtime_status
      |> map_get(:onvifStatus)
      |> onvif_status_for_camera(camera.agent_camera_id)

    live_onvif_status =
      live_onvif_status ||
        runtime_status
        |> map_get(:metrics)
        |> map_get("onvif")
        |> find_onvif_status(camera.agent_camera_id)

    %{
      agentId: camera.agent_id,
      agentCameraId: camera.agent_camera_id,
      name: camera.name,
      sourceKind: camera.source_kind,
      rtspUrlRedacted: camera.rtsp_url_redacted,
      snapshotUrlRedacted: camera.snapshot_url_redacted,
      rtmpTimestampRewriteFps: camera.rtmp_timestamp_rewrite_fps,
      onvifStatus: live_onvif_status || camera.onvif_status,
      mediaStatus: live_media_status || camera.media_status,
      lastSeenAt: camera.last_seen_at
    }
  end

  defp generate_secret do
    @secret_bytes
    |> :crypto.strong_rand_bytes()
    |> Base.url_encode64(padding: false)
  end

  defp command_id do
    "cmd-" <>
      (:crypto.strong_rand_bytes(12)
       |> Base.url_encode64(padding: false))
  end

  defp control_url(opts) do
    base_url = opts |> Keyword.get(:base_url, "") |> to_string() |> String.trim_trailing("/")

    base_url =
      cond do
        String.starts_with?(base_url, "https://") ->
          "wss://" <> String.trim_leading(base_url, "https://")

        String.starts_with?(base_url, "http://") ->
          "ws://" <> String.trim_leading(base_url, "http://")

        true ->
          base_url
      end

    base_url <> "/agent/v1/connect"
  end

  defp now_iso8601 do
    DateTime.utc_now()
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end

  defp log(level, message, event, agent_id, metadata \\ %{}) do
    base = %{
      source: "edge_agents",
      event: event,
      agentId: agent_id
    }

    EventLogStore.append(level, message, Map.merge(base, metadata))
  rescue
    _error -> :ok
  end
end
