defmodule SesameDvr.Web.AgentSocket do
  @moduledoc false

  @behaviour WebSock

  alias SesameDvr.Config.Agent
  alias SesameDvr.EdgeAgents
  alias SesameDvr.EdgeAgents.Registry

  @heartbeat_interval_ms 30_000

  def init(opts) do
    %Agent{} = agent = Map.fetch!(opts, :agent)
    agent_id = agent.id

    Registry.connect(agent_id, %{
      version: agent.version,
      capabilities: agent.capabilities,
      remoteAddress: Map.get(opts, :remote_address),
      userAgent: Map.get(opts, :user_agent)
    })

    state = %{
      agent_id: agent_id,
      connected_at: now_iso8601(),
      base_url: Map.get(opts, :base_url)
    }

    send(self(), :restore_agent_runtime)

    {:push,
     json_frame(%{
       type: "welcome",
       agentId: agent_id,
       serverTime: now_iso8601(),
       heartbeatIntervalMs: @heartbeat_interval_ms
     }), state}
  end

  def handle_in({payload, [opcode: :text]}, state) when is_binary(payload) do
    case Jason.decode(payload) do
      {:ok, %{} = message} ->
        handle_message(message, state)

      {:ok, _other} ->
        {:push, error_frame("json_object_required"), state}

      {:error, _reason} ->
        {:push, error_frame("invalid_json"), state}
    end
  end

  def handle_in({_payload, [opcode: :binary]}, state) do
    {:push, error_frame("binary_messages_not_supported"), state}
  end

  def handle_control({_payload, [opcode: opcode]}, state) when opcode in [:ping, :pong] do
    EdgeAgents.touch(state.agent_id)
    {:ok, state}
  end

  def handle_info({:agent_command, command}, state) when is_map(command) do
    {:push, json_frame(command), state}
  end

  def handle_info(:restore_agent_runtime, state) do
    _ = EdgeAgents.restore_runtime_on_connect(state.agent_id, base_url: state.base_url)
    {:ok, state}
  end

  def handle_info(_message, state), do: {:ok, state}

  def terminate(_reason, state) do
    Registry.disconnect(state.agent_id, self())
    :ok
  end

  defp handle_message(%{"type" => type} = message, state) do
    case type do
      "heartbeat" ->
        EdgeAgents.touch(state.agent_id, status_attrs(message))
        {:push, json_frame(%{type: "heartbeat_ack", serverTime: now_iso8601()}), state}

      "ping" ->
        EdgeAgents.touch(state.agent_id, status_attrs(message))
        {:push, json_frame(%{type: "pong", serverTime: now_iso8601()}), state}

      "pong" ->
        EdgeAgents.touch(state.agent_id, status_attrs(message))
        {:ok, state}

      "status" ->
        EdgeAgents.touch(state.agent_id, status_attrs(message))
        maybe_replace_cameras_from_status(message, state)
        {:ok, state}

      "camera_snapshot" ->
        handle_camera_snapshot(message, state)

      "command_ack" ->
        handle_command_lifecycle(:lastCommandAck, message, state)

      "command_result" ->
        handle_command_lifecycle(:lastCommandResult, message, state)

      "log" ->
        EdgeAgents.append_logs(state.agent_id, [Map.drop(message, ["type"])])
        {:ok, state}

      "logs" ->
        handle_logs(message, state)

      "log_batch" ->
        handle_logs(message, state)

      "media_status" ->
        EdgeAgents.touch(state.agent_id, %{mediaStatus: Map.drop(message, ["type"])})
        {:ok, state}

      "onvif_status" ->
        EdgeAgents.touch(state.agent_id, %{onvifStatus: Map.drop(message, ["type"])})
        {:ok, state}

      "onvif_events_batch" ->
        handle_onvif_events_batch(message, state)

      _other ->
        {:push, error_frame("unknown_message_type", %{messageType: type}), state}
    end
  end

  defp handle_message(_message, state) do
    {:push, error_frame("missing_message_type"), state}
  end

  defp handle_camera_snapshot(message, state) do
    cameras = Map.get(message, "cameras")

    if is_list(cameras) do
      case EdgeAgents.replace_cameras(state.agent_id, cameras) do
        {:ok, cameras} ->
          EdgeAgents.touch(state.agent_id, status_attrs(message))

          {:push,
           json_frame(%{
             type: "camera_snapshot_ack",
             serverTime: now_iso8601(),
             count: length(cameras)
           }), state}

        {:error, reason} ->
          {:push, error_frame("camera_snapshot_failed", %{reason: inspect(reason)}), state}
      end
    else
      {:push, error_frame("invalid_camera_snapshot"), state}
    end
  end

  defp maybe_replace_cameras_from_status(message, state) do
    case status_cameras(message) do
      cameras when is_list(cameras) ->
        _ = EdgeAgents.replace_cameras_if_changed(state.agent_id, cameras)
        :ok

      _other ->
        :ok
    end
  end

  defp status_cameras(message) do
    Map.get(message, "cameras") ||
      get_in(message, ["payload", "config", "cameras"]) ||
      get_in(message, ["payload", "cameras"])
  end

  defp handle_command_lifecycle(key, message, state) do
    case command_id_from_message(message) do
      command_id when is_binary(command_id) ->
        attrs = Map.drop(message, ["type"])

        result =
          case key do
            :lastCommandAck -> EdgeAgents.command_ack(state.agent_id, command_id, attrs)
            :lastCommandResult -> EdgeAgents.command_result(state.agent_id, command_id, attrs)
          end

        case result do
          {:ok, _command} ->
            {:ok, state}

          {:error, reason} ->
            {:push, error_frame("unknown_command", %{reason: inspect(reason)}), state}
        end

      nil ->
        {:push, error_frame("missing_command_id"), state}
    end
  end

  defp handle_logs(message, state) do
    entries = Map.get(message, "entries") || Map.get(message, "logs")

    if is_list(entries) do
      EdgeAgents.append_logs(state.agent_id, entries)
      {:ok, state}
    else
      {:push, error_frame("invalid_log_batch"), state}
    end
  end

  defp handle_onvif_events_batch(message, state) do
    case EdgeAgents.ingest_onvif_events(state.agent_id, message) do
      {:ok, result} ->
        {:push,
	         json_frame(%{
	           type: "onvif_events_batch_ack",
	           serverTime: now_iso8601(),
	           stored: result.stored,
	           failed: result.failed,
	           duplicate: result.duplicate
	         }), state}

      {:error, reason} ->
        {:push, error_frame("onvif_events_batch_failed", %{reason: inspect(reason)}), state}
    end
  end

  defp status_attrs(message) do
    %{}
    |> maybe_put(:version, string_value(message, "version"))
    |> maybe_put(:capabilities, string_list_value(message, "capabilities"))
    |> maybe_put(:uptimeSeconds, integer_value(message, "uptimeSeconds"))
    |> maybe_put(:activeMediaSessions, integer_value(message, "activeMediaSessions"))
    |> maybe_put(:activeOnvifCollectors, integer_value(message, "activeOnvifCollectors"))
    |> maybe_put(:hardware, map_value(message, "hardware"))
    |> maybe_put(:metrics, map_value(message, "metrics"))
  end

  defp json_frame(payload), do: {:text, Jason.encode!(payload)}

  defp error_frame(error, extra \\ %{}) do
    %{type: "error", error: error, serverTime: now_iso8601()}
    |> Map.merge(extra)
    |> json_frame()
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, _key, []), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp string_value(map, key) do
    case Map.get(map, key) do
      value when is_binary(value) ->
        value = String.trim(value)
        if value == "", do: nil, else: value

      _other ->
        nil
    end
  end

  defp string_list_value(map, key) do
    case Map.get(map, key) do
      values when is_list(values) ->
        values
        |> Enum.filter(&is_binary/1)
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))

      _other ->
        []
    end
  end

  defp integer_value(map, key) do
    case Map.get(map, key) do
      value when is_integer(value) -> value
      _other -> nil
    end
  end

  defp map_value(map, key) do
    case Map.get(map, key) do
      value when is_map(value) -> value
      _other -> nil
    end
  end

  defp command_id_from_message(message) do
    case Map.get(message, "commandId") || Map.get(message, "id") do
      value when is_binary(value) ->
        value = String.trim(value)
        if value == "", do: nil, else: value

      _other ->
        nil
    end
  end

  defp now_iso8601 do
    DateTime.utc_now()
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end
end
