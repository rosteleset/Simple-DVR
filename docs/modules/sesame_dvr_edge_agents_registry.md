# `SesameDvr.EdgeAgents.Registry`

Runtime registry connected agents, statuses, logs.

- Исходник: `lib/sesame_dvr/edge_agents/registry.ex`
- Функций/клауза: 79

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Runtime registry connected agents, statuses, logs. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в edge-agent pipeline.

## Функции

### line 13: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/registry/rate limiter процесс.

**Параметры.**

- `_opts` - keyword/options map с edge-agent/runtime flags.

### line 17: `def snapshot`

```elixir
def snapshot do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- Нет явных параметров.

### line 21: `def status`

```elixir
def status(agent_id) when is_binary(agent_id) do
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.

### line 26: `def commands`

```elixir
def commands(agent_id) when is_binary(agent_id) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.

### line 30: `def logs`

```elixir
def logs(agent_id) when is_binary(agent_id) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.

### line 34: `def connect`

```elixir
def connect(agent_id, attrs \\ %{}) when is_binary(agent_id) and is_map(attrs) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `attrs` - API payload/attributes от агента или UI.

### line 38: `def disconnect`

```elixir
def disconnect(agent_id, pid) when is_binary(agent_id) and is_pid(pid) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `pid` - ключ или идентификатор agent/session/cache записи.

### line 42: `def touch`

```elixir
def touch(agent_id, attrs \\ %{}) when is_binary(agent_id) and is_map(attrs) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `attrs` - API payload/attributes от агента или UI.

### line 46: `def append_logs`

```elixir
def append_logs(agent_id, entries) when is_binary(agent_id) and is_list(entries) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 50: `def offline`

```elixir
def offline(agent_id) when is_binary(agent_id) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.

### line 54: `def dispatch_command`

```elixir
def dispatch_command(agent_id, command, opts \\ [])
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 59: `def ack_command`

```elixir
def ack_command(agent_id, command_id, attrs \\ %{})
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command_id` - ключ или идентификатор agent/session/cache записи.
- `attrs` - API payload/attributes от агента или UI.

### line 64: `def complete_command`

```elixir
def complete_command(agent_id, command_id, attrs \\ %{})
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command_id` - ключ или идентификатор agent/session/cache записи.
- `attrs` - API payload/attributes от агента или UI.

### line 70: `def init`

```elixir
def init(state), do: {:ok, state}
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.

### line 73: `def handle_call`

```elixir
def handle_call(:snapshot, _from, state), do: {:reply, public_snapshot(state), state}
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `:snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 76: `def handle_call`

```elixir
def handle_call({:commands, agent_id}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:commands, agent_id}` - agent id/config/status/session или payload от edge agent.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 86: `def handle_call`

```elixir
def handle_call({:logs, agent_id}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:logs, agent_id}` - agent id/config/status/session или payload от edge agent.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 96: `def handle_call`

```elixir
def handle_call({:dispatch_command, agent_id, command, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:dispatch_command, agent_id, command, opts}` - keyword/options map с edge-agent/runtime flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 110: `def handle_call`

```elixir
def handle_call({:ack_command, agent_id, command_id, attrs}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:ack_command, agent_id, command_id, attrs}` - agent id/config/status/session или payload от edge agent.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 123: `def handle_call`

```elixir
def handle_call({:complete_command, agent_id, command_id, attrs}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:complete_command, agent_id, command_id, attrs}` - agent id/config/status/session или payload от edge agent.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 137: `def handle_cast`

```elixir
def handle_cast({:connect, agent_id, pid, attrs}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:connect, agent_id, pid, attrs}` - agent id/config/status/session или payload от edge agent.
- `state` - состояние GenServer/registry/rate limiter.

### line 154: `def handle_cast`

```elixir
def handle_cast({:disconnect, agent_id, pid}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:disconnect, agent_id, pid}` - agent id/config/status/session или payload от edge agent.
- `state` - состояние GenServer/registry/rate limiter.

### line 166: `def handle_cast`

```elixir
def handle_cast({:touch, agent_id, attrs}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:touch, agent_id, attrs}` - agent id/config/status/session или payload от edge agent.
- `state` - состояние GenServer/registry/rate limiter.

### line 181: `def handle_cast`

```elixir
def handle_cast({:append_logs, agent_id, entries}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:append_logs, agent_id, entries}` - agent id/config/status/session или payload от edge agent.
- `state` - состояние GenServer/registry/rate limiter.

### line 211: `def handle_cast`

```elixir
def handle_cast({:offline, agent_id}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:offline, agent_id}` - agent id/config/status/session или payload от edge agent.
- `state` - состояние GenServer/registry/rate limiter.

### line 217: `def handle_info`

```elixir
def handle_info({:command_timeout, agent_id, command_id, expires_at_ms}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:command_timeout, agent_id, command_id, expires_at_ms}` - agent id/config/status/session или payload от edge agent.
- `state` - состояние GenServer/registry/rate limiter.

### line 247: `defp dispatch_new_command`

```elixir
defp dispatch_new_command(state, agent_id, command, idempotency_key, timeout_ms) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.
- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `idempotency_key` - ключ или идентификатор agent/session/cache записи.
- `timeout_ms` - таймаут ожидания ответа в миллисекундах.

### line 312: `defp duplicate_command`

```elixir
defp duplicate_command(_state, _agent_id, nil), do: :none
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_state` - состояние GenServer/registry/rate limiter.
- `_agent_id` - agent id/config/status/session или payload от edge agent.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 314: `defp duplicate_command`

```elixir
defp duplicate_command(state, agent_id, idempotency_key) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.
- `agent_id` - agent id/config/status/session или payload от edge agent.
- `idempotency_key` - ключ или идентификатор agent/session/cache записи.

### line 324: `defp update_command`

```elixir
defp update_command(state, agent_id, command_id, fun) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.
- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command_id` - ключ или идентификатор agent/session/cache записи.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 342: `defp put_command`

```elixir
defp put_command(state, agent_id, entry, command) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.
- `agent_id` - agent id/config/status/session или payload от edge agent.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 364: `defp mark_command_offline`

```elixir
defp mark_command_offline(command) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 372: `defp mark_offline`

```elixir
defp mark_offline(state, agent_id) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.
- `agent_id` - agent id/config/status/session или payload от edge agent.

### line 385: `defp ensure_command_state`

```elixir
defp ensure_command_state(entry) when is_map(entry) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 391: `defp ensure_log_state`

```elixir
defp ensure_log_state(entry) when is_map(entry) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 395: `defp public_snapshot`

```elixir
defp public_snapshot(state) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.

### line 399: `defp public_entry`

```elixir
defp public_entry(entry) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 407: `defp public_commands`

```elixir
defp public_commands(%{commands: commands}) when is_map(commands) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 414: `defp public_commands`

```elixir
defp public_commands(_entry), do: []
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 416: `defp public_logs`

```elixir
defp public_logs(%{logs: logs}) when is_list(logs), do: logs
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 417: `defp public_logs`

```elixir
defp public_logs(_entry), do: []
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 419: `defp public_command`

```elixir
defp public_command(command) when is_map(command) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 426: `defp public_payload`

```elixir
defp public_payload(payload) when is_map(payload) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `payload` - API payload/attributes от агента или UI.

### line 444: `defp public_payload`

```elixir
defp public_payload(payload), do: public_payload_value(payload)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `payload` - API payload/attributes от агента или UI.

### line 446: `defp public_payload_value`

```elixir
defp public_payload_value(value) when is_map(value), do: public_payload(value)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 448: `defp public_payload_value`

```elixir
defp public_payload_value(value) when is_list(value), do: Enum.map(value, &public_payload_value/1)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 451: `defp public_payload_value`

```elixir
defp public_payload_value(value) when is_binary(value), do: Redaction.redact_string(value)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 453: `defp public_payload_value`

```elixir
defp public_payload_value(value), do: value
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 455: `defp map_size_value`

```elixir
defp map_size_value?(value), do: is_map(value)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 457: `defp sensitive_key`

```elixir
defp sensitive_key?(key) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(key) do` - ключ или идентификатор agent/session/cache записи.

### line 470: `defp sanitize_command_attrs`

```elixir
defp sanitize_command_attrs(attrs) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `attrs` - API payload/attributes от агента или UI.

### line 478: `defp normalize_log_entry`

```elixir
defp normalize_log_entry(entry, fallback_time) when is_map(entry) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 498: `defp normalize_log_entry`

```elixir
defp normalize_log_entry(message, fallback_time) when is_binary(message) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 508: `defp normalize_log_entry`

```elixir
defp normalize_log_entry(_entry, _fallback_time), do: nil
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_fallback_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 510: `defp normalize_log_level`

```elixir
defp normalize_log_level(value) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 518: `defp log_timestamp`

```elixir
defp log_timestamp(%{timestamp: timestamp}), do: timestamp
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 519: `defp log_timestamp`

```elixir
defp log_timestamp(_entry), do: nil
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 521: `defp log_level`

```elixir
defp log_level(%{level: level}), do: level
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 522: `defp log_level`

```elixir
defp log_level(_entry), do: nil
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 524: `defp data_value`

```elixir
defp data_value(entry) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 531: `defp result_status`

```elixir
defp result_status(%{"status" => "failed"}), do: "failed"
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 532: `defp result_status`

```elixir
defp result_status(%{status: "failed"}), do: "failed"
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 533: `defp result_status`

```elixir
defp result_status(%{"ok" => false}), do: "failed"
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 534: `defp result_status`

```elixir
defp result_status(%{ok: false}), do: "failed"
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 535: `defp result_status`

```elixir
defp result_status(_attrs), do: "completed"
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `_attrs` - API payload/attributes от агента или UI.

### line 537: `defp command_timeout_ms`

```elixir
defp command_timeout_ms(nil), do: @default_command_timeout_ms
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 539: `defp command_timeout_ms`

```elixir
defp command_timeout_ms(value) when is_integer(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 545: `defp command_timeout_ms`

```elixir
defp command_timeout_ms(value) when is_binary(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 552: `defp command_timeout_ms`

```elixir
defp command_timeout_ms(_value), do: @default_command_timeout_ms
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 554: `defp normalize_optional_string`

```elixir
defp normalize_optional_string(nil), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 556: `defp normalize_optional_string`

```elixir
defp normalize_optional_string(value) when is_binary(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 565: `defp normalize_optional_string`

```elixir
defp normalize_optional_string(value) when is_atom(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 571: `defp normalize_optional_string`

```elixir
defp normalize_optional_string(value), do: value |> to_string() |> normalize_optional_string()
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 573: `defp maybe_put`

```elixir
defp maybe_put(map, _key, nil), do: map
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор agent/session/cache записи.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 574: `defp maybe_put`

```elixir
defp maybe_put(map, _key, ""), do: map
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор agent/session/cache записи.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 575: `defp maybe_put`

```elixir
defp maybe_put(map, key, value), do: Map.put(map, key, value)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор agent/session/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 577: `defp now_iso8601`

```elixir
defp now_iso8601 do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- Нет явных параметров.

### line 583: `defp call`

```elixir
defp call(message, fallback) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 592: `defp cast`

```elixir
defp cast(message) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
