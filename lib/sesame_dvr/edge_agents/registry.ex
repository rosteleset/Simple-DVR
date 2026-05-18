defmodule SesameDvr.EdgeAgents.Registry do
  @moduledoc false

  use GenServer

  alias SesameDvr.EdgeAgents.Redaction

  @default_command_timeout_ms 60_000
  @max_command_timeout_ms 15 * 60_000
  @max_log_entries 500
  @terminal_command_statuses MapSet.new(["completed", "failed", "timed_out", "offline"])

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def snapshot do
    call(:snapshot, %{})
  end

  def status(agent_id) when is_binary(agent_id) do
    snapshot()
    |> Map.get(agent_id)
  end

  def commands(agent_id) when is_binary(agent_id) do
    call({:commands, agent_id}, [])
  end

  def logs(agent_id) when is_binary(agent_id) do
    call({:logs, agent_id}, [])
  end

  def connect(agent_id, attrs \\ %{}) when is_binary(agent_id) and is_map(attrs) do
    cast({:connect, agent_id, self(), attrs})
  end

  def disconnect(agent_id, pid) when is_binary(agent_id) and is_pid(pid) do
    cast({:disconnect, agent_id, pid})
  end

  def touch(agent_id, attrs \\ %{}) when is_binary(agent_id) and is_map(attrs) do
    cast({:touch, agent_id, attrs})
  end

  def append_logs(agent_id, entries) when is_binary(agent_id) and is_list(entries) do
    cast({:append_logs, agent_id, entries})
  end

  def offline(agent_id) when is_binary(agent_id) do
    cast({:offline, agent_id})
  end

  def dispatch_command(agent_id, command, opts \\ [])
      when is_binary(agent_id) and is_map(command) and is_list(opts) do
    call({:dispatch_command, agent_id, command, opts}, {:error, :offline})
  end

  def ack_command(agent_id, command_id, attrs \\ %{})
      when is_binary(agent_id) and is_binary(command_id) and is_map(attrs) do
    call({:ack_command, agent_id, command_id, attrs}, {:error, :not_found})
  end

  def complete_command(agent_id, command_id, attrs \\ %{})
      when is_binary(agent_id) and is_binary(command_id) and is_map(attrs) do
    call({:complete_command, agent_id, command_id, attrs}, {:error, :not_found})
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call(:snapshot, _from, state), do: {:reply, public_snapshot(state), state}

  @impl true
  def handle_call({:commands, agent_id}, _from, state) do
    commands =
      state
      |> Map.get(agent_id, %{})
      |> public_commands()

    {:reply, commands, state}
  end

  @impl true
  def handle_call({:logs, agent_id}, _from, state) do
    logs =
      state
      |> Map.get(agent_id, %{})
      |> public_logs()

    {:reply, logs, state}
  end

  @impl true
  def handle_call({:dispatch_command, agent_id, command, opts}, _from, state) do
    idempotency_key = normalize_optional_string(opts[:idempotency_key])
    timeout_ms = command_timeout_ms(opts[:timeout_ms])

    case duplicate_command(state, agent_id, idempotency_key) do
      {:ok, command_state} ->
        {:reply, {:ok, public_command(command_state), :duplicate}, state}

      :none ->
        dispatch_new_command(state, agent_id, command, idempotency_key, timeout_ms)
    end
  end

  @impl true
  def handle_call({:ack_command, agent_id, command_id, attrs}, _from, state) do
    update_command(state, agent_id, command_id, fn command ->
      now = now_iso8601()

      command
      |> Map.put(:status, "acked")
      |> Map.put(:queued, false)
      |> Map.put(:ackedAt, now)
      |> Map.put(:ack, sanitize_command_attrs(attrs))
    end)
  end

  @impl true
  def handle_call({:complete_command, agent_id, command_id, attrs}, _from, state) do
    update_command(state, agent_id, command_id, fn command ->
      now = now_iso8601()
      command_status = result_status(attrs)

      command
      |> Map.put(:status, command_status)
      |> Map.put(:queued, false)
      |> Map.put(:completedAt, now)
      |> Map.put(:result, sanitize_command_attrs(attrs))
    end)
  end

  @impl true
  def handle_cast({:connect, agent_id, pid, attrs}, state) do
    now = now_iso8601()

    entry =
      state
      |> Map.get(agent_id, %{})
      |> Map.merge(attrs)
      |> Map.put(:pid, pid)
      |> Map.put(:status, "online")
      |> Map.put(:connectedAt, now)
      |> Map.put(:lastSeenAt, now)
      |> ensure_command_state()

    {:noreply, Map.put(state, agent_id, entry)}
  end

  @impl true
  def handle_cast({:disconnect, agent_id, pid}, state) do
    case Map.get(state, agent_id) do
      %{pid: ^pid} ->
        {entry, state} = mark_offline(state, agent_id)
        {:noreply, Map.put(state, agent_id, entry)}

      _other ->
        {:noreply, state}
    end
  end

  @impl true
  def handle_cast({:touch, agent_id, attrs}, state) do
    now = now_iso8601()

    entry =
      state
      |> Map.get(agent_id, %{})
      |> Map.merge(attrs)
      |> Map.put(:status, "online")
      |> Map.put(:lastSeenAt, now)
      |> ensure_command_state()

    {:noreply, Map.put(state, agent_id, entry)}
  end

  @impl true
  def handle_cast({:append_logs, agent_id, entries}, state) do
    now = now_iso8601()

    normalized =
      entries
      |> Enum.map(&normalize_log_entry(&1, now))
      |> Enum.reject(&is_nil/1)

    entry =
      state
      |> Map.get(agent_id, %{})
      |> ensure_command_state()
      |> ensure_log_state()
      |> Map.put(:status, "online")
      |> Map.put(:lastSeenAt, now)

    logs =
      (normalized ++ entry.logs)
      |> Enum.take(@max_log_entries)

    entry =
      entry
      |> Map.put(:logs, logs)
      |> maybe_put(:lastLogAt, normalized |> List.first() |> log_timestamp())
      |> maybe_put(:lastLogLevel, normalized |> List.first() |> log_level())

    {:noreply, Map.put(state, agent_id, entry)}
  end

  @impl true
  def handle_cast({:offline, agent_id}, state) do
    {entry, state} = mark_offline(state, agent_id)
    {:noreply, Map.put(state, agent_id, entry)}
  end

  @impl true
  def handle_info({:command_timeout, agent_id, command_id, expires_at_ms}, state) do
    state =
      case Map.get(state, agent_id) do
        %{commands: commands} = entry ->
          case Map.get(commands, command_id) do
            %{expiresAtMs: ^expires_at_ms, status: status} = command ->
              if MapSet.member?(@terminal_command_statuses, status) do
                state
              else
                command =
                  command
                  |> Map.put(:status, "timed_out")
                  |> Map.put(:queued, false)
                  |> Map.put(:reason, "agent_command_timeout")
                  |> Map.put(:timedOutAt, now_iso8601())

                put_command(state, agent_id, entry, command)
              end

            _other ->
              state
          end

        _other ->
          state
      end

    {:noreply, state}
  end

  defp dispatch_new_command(state, agent_id, command, idempotency_key, timeout_ms) do
    now = now_iso8601()
    now_ms = System.monotonic_time(:millisecond)
    expires_at_ms = now_ms + timeout_ms

    expires_at =
      DateTime.utc_now() |> DateTime.add(timeout_ms, :millisecond) |> DateTime.to_iso8601()

    command_id = Map.fetch!(command, :commandId)

    command_state =
      %{
        commandId: command_id,
        command: Map.get(command, :command),
        payload: public_payload(Map.get(command, :payload, %{})),
        status: "queued",
        queued: true,
        issuedAt: now,
        issuedAtMs: now_ms,
        timeoutMs: timeout_ms,
        expiresAt: expires_at,
        expiresAtMs: expires_at_ms
      }
      |> maybe_put(:idempotencyKey, idempotency_key)

    case Map.get(state, agent_id) do
      %{pid: pid, status: "online"} = entry when is_pid(pid) ->
        if Process.alive?(pid) do
          Process.send_after(
            self(),
            {:command_timeout, agent_id, command_id, expires_at_ms},
            timeout_ms
          )

          command =
            command
            |> maybe_put(:idempotencyKey, idempotency_key)
            |> Map.put(:timeoutMs, timeout_ms)
            |> Map.put(:expiresAt, expires_at)

          send(pid, {:agent_command, command})

          state = put_command(state, agent_id, entry, command_state)

          {:reply, {:ok, public_command(command_state), :queued}, state}
        else
          command_state = mark_command_offline(command_state)
          {entry, state} = mark_offline(state, agent_id)
          state = put_command(state, agent_id, entry, command_state)
          {:reply, {:ok, public_command(command_state), :offline}, state}
        end

      entry when is_map(entry) ->
        command_state = mark_command_offline(command_state)
        state = put_command(state, agent_id, ensure_command_state(entry), command_state)
        {:reply, {:ok, public_command(command_state), :offline}, state}

      _other ->
        command_state = mark_command_offline(command_state)
        entry = ensure_command_state(%{status: "offline", disconnectedAt: now})
        state = put_command(state, agent_id, entry, command_state)
        {:reply, {:ok, public_command(command_state), :offline}, state}
    end
  end

  defp duplicate_command(_state, _agent_id, nil), do: :none

  defp duplicate_command(state, agent_id, idempotency_key) do
    with %{commandIndex: command_index, commands: commands} <- Map.get(state, agent_id),
         command_id when is_binary(command_id) <- Map.get(command_index, idempotency_key),
         command when is_map(command) <- Map.get(commands, command_id) do
      {:ok, command}
    else
      _other -> :none
    end
  end

  defp update_command(state, agent_id, command_id, fun) do
    case Map.get(state, agent_id) do
      %{commands: commands} = entry ->
        case Map.get(commands, command_id) do
          command when is_map(command) ->
            command = fun.(command)
            state = put_command(state, agent_id, entry, command)
            {:reply, {:ok, public_command(command)}, state}

          _other ->
            {:reply, {:error, :not_found}, state}
        end

      _other ->
        {:reply, {:error, :not_found}, state}
    end
  end

  defp put_command(state, agent_id, entry, command) do
    entry = ensure_command_state(entry)
    command_id = Map.fetch!(command, :commandId)

    command_index =
      case Map.get(command, :idempotencyKey) do
        key when is_binary(key) and key != "" ->
          Map.put(entry.commandIndex, key, command_id)

        _other ->
          entry.commandIndex
      end

    entry =
      entry
      |> Map.put(:commands, Map.put(entry.commands, command_id, command))
      |> Map.put(:commandIndex, command_index)
      |> Map.put(:lastCommand, public_command(command))

    Map.put(state, agent_id, entry)
  end

  defp mark_command_offline(command) do
    command
    |> Map.put(:status, "offline")
    |> Map.put(:queued, false)
    |> Map.put(:reason, "agent_offline")
    |> Map.put(:completedAt, now_iso8601())
  end

  defp mark_offline(state, agent_id) do
    entry =
      state
      |> Map.get(agent_id, %{})
      |> ensure_command_state()
      |> ensure_log_state()
      |> Map.delete(:pid)
      |> Map.put(:status, "offline")
      |> Map.put(:disconnectedAt, now_iso8601())

    {entry, state}
  end

  defp ensure_command_state(entry) when is_map(entry) do
    entry
    |> Map.put_new(:commands, %{})
    |> Map.put_new(:commandIndex, %{})
  end

  defp ensure_log_state(entry) when is_map(entry) do
    Map.put_new(entry, :logs, [])
  end

  defp public_snapshot(state) do
    Map.new(state, fn {agent_id, entry} -> {agent_id, public_entry(entry)} end)
  end

  defp public_entry(entry) do
    commands = public_commands(entry)

    entry
    |> Map.drop([:pid, :commands, :commandIndex, :logs])
    |> maybe_put(:commands, commands)
  end

  defp public_commands(%{commands: commands}) when is_map(commands) do
    commands
    |> Map.values()
    |> Enum.sort_by(fn command -> Map.get(command, :issuedAtMs, 0) end, :desc)
    |> Enum.map(&public_command/1)
  end

  defp public_commands(_entry), do: []

  defp public_logs(%{logs: logs}) when is_list(logs), do: logs
  defp public_logs(_entry), do: []

  defp public_command(command) when is_map(command) do
    command
    |> Map.drop([:issuedAtMs, :expiresAtMs])
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp public_payload(payload) when is_map(payload) do
    Map.new(payload, fn {key, value} ->
      cond do
        sensitive_key?(key) ->
          {key, Redaction.redacted()}

        map_size_value?(value) ->
          {key, public_payload(value)}

        is_list(value) ->
          {key, Enum.map(value, &public_payload_value/1)}

        true ->
          {key, public_payload_value(value)}
      end
    end)
  end

  defp public_payload(payload), do: public_payload_value(payload)

  defp public_payload_value(value) when is_map(value), do: public_payload(value)

  defp public_payload_value(value) when is_list(value),
    do: Enum.map(value, &public_payload_value/1)

  defp public_payload_value(value) when is_binary(value), do: Redaction.redact_string(value)

  defp public_payload_value(value), do: value

  defp map_size_value?(value), do: is_map(value)

  defp sensitive_key?(key) do
    key
    |> to_string()
    |> Macro.underscore()
    |> String.downcase()
    |> then(fn key ->
      Enum.any?(
        ["authorization", "credential", "password", "secret", "token"],
        &String.contains?(key, &1)
      )
    end)
  end

  defp sanitize_command_attrs(attrs) do
    attrs
    |> Map.drop(["type", :type])
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
    |> Redaction.redact()
  end

  defp normalize_log_entry(entry, fallback_time) when is_map(entry) do
    message =
      normalize_optional_string(
        entry["message"] || entry[:message] || entry["msg"] || entry[:msg]
      )

    if message do
      %{
        timestamp:
          normalize_optional_string(entry["timestamp"] || entry[:timestamp]) || fallback_time,
        level: normalize_log_level(entry["level"] || entry[:level]),
        message: Redaction.redact_string(message)
      }
      |> maybe_put(:source, normalize_optional_string(entry["source"] || entry[:source]))
      |> maybe_put(:cameraId, normalize_optional_string(entry["cameraId"] || entry[:cameraId]))
      |> maybe_put(:commandId, normalize_optional_string(entry["commandId"] || entry[:commandId]))
      |> maybe_put(:data, entry |> data_value() |> Redaction.redact())
    end
  end

  defp normalize_log_entry(message, fallback_time) when is_binary(message) do
    case normalize_optional_string(message) do
      nil ->
        nil

      message ->
        %{timestamp: fallback_time, level: "info", message: Redaction.redact_string(message)}
    end
  end

  defp normalize_log_entry(_entry, _fallback_time), do: nil

  defp normalize_log_level(value) do
    case normalize_optional_string(value) do
      level when level in ["debug", "info", "warning", "error"] -> level
      "warn" -> "warning"
      _other -> "info"
    end
  end

  defp log_timestamp(%{timestamp: timestamp}), do: timestamp
  defp log_timestamp(_entry), do: nil

  defp log_level(%{level: level}), do: level
  defp log_level(_entry), do: nil

  defp data_value(entry) do
    case entry["data"] || entry[:data] do
      value when is_map(value) -> value
      _value -> nil
    end
  end

  defp result_status(%{"status" => "failed"}), do: "failed"
  defp result_status(%{status: "failed"}), do: "failed"
  defp result_status(%{"ok" => false}), do: "failed"
  defp result_status(%{ok: false}), do: "failed"
  defp result_status(_attrs), do: "completed"

  defp command_timeout_ms(nil), do: @default_command_timeout_ms

  defp command_timeout_ms(value) when is_integer(value) do
    value
    |> max(100)
    |> min(@max_command_timeout_ms)
  end

  defp command_timeout_ms(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> command_timeout_ms(int)
      _other -> @default_command_timeout_ms
    end
  end

  defp command_timeout_ms(_value), do: @default_command_timeout_ms

  defp normalize_optional_string(nil), do: nil

  defp normalize_optional_string(value) when is_binary(value) do
    value
    |> String.trim()
    |> case do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_optional_string(value) when is_atom(value) do
    value
    |> Atom.to_string()
    |> normalize_optional_string()
  end

  defp normalize_optional_string(value), do: value |> to_string() |> normalize_optional_string()

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, _key, ""), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp now_iso8601 do
    DateTime.utc_now()
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end

  defp call(message, fallback) do
    case Process.whereis(__MODULE__) do
      pid when is_pid(pid) -> GenServer.call(pid, message)
      _other -> fallback
    end
  catch
    :exit, _reason -> fallback
  end

  defp cast(message) do
    case Process.whereis(__MODULE__) do
      pid when is_pid(pid) -> GenServer.cast(pid, message)
      _other -> :ok
    end
  end
end
