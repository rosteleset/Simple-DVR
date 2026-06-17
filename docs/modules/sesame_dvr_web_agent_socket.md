# `SesameDvr.Web.AgentSocket`

Long-lived agent socket/streaming communication.

- Исходник: `lib/sesame_dvr/web/agent_socket.ex`
- Функций/клауза: 28

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Long-lived agent socket/streaming communication. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 12: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.

### line 40: `def handle_in`

```elixir
def handle_in({payload, [opcode: :text]}, state) when is_binary(payload) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `{payload, [opcode: :text]}` - HTTP/API payload или request body.
- `state` - состояние GenServer/store/cache процесса.

### line 53: `def handle_in`

```elixir
def handle_in({_payload, [opcode: :binary]}, state) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `{_payload, [opcode: :binary]}` - HTTP/API payload или request body.
- `state` - состояние GenServer/store/cache процесса.

### line 57: `def handle_control`

```elixir
def handle_control({_payload, [opcode: opcode]}, state) when opcode in [:ping, :pong] do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `{_payload, [opcode: opcode]}` - HTTP/API payload или request body.
- `state` - состояние GenServer/store/cache процесса.

### line 62: `def handle_info`

```elixir
def handle_info({:agent_command, command}, state) when is_map(command) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `{:agent_command, command}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 66: `def handle_info`

```elixir
def handle_info(:restore_agent_runtime, state) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `:restore_agent_runtime` - временной диапазон playback/status запроса.
- `state` - состояние GenServer/store/cache процесса.

### line 71: `def handle_info`

```elixir
def handle_info(_message, state), do: {:ok, state}
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `_message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 73: `def terminate`

```elixir
def terminate(_reason, state) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `_reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 78: `defp handle_message`

```elixir
defp handle_message(%{"type" => type} = message, state) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 132: `defp handle_message`

```elixir
defp handle_message(_message, state) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 136: `defp handle_camera_snapshot`

```elixir
defp handle_camera_snapshot(message, state) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 159: `defp maybe_replace_cameras_from_status`

```elixir
defp maybe_replace_cameras_from_status(message, state) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 170: `defp status_cameras`

```elixir
defp status_cameras(message) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 176: `defp handle_command_lifecycle`

```elixir
defp handle_command_lifecycle(key, message, state) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `key` - ключ или идентификатор session/job/cache записи.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 200: `defp handle_logs`

```elixir
defp handle_logs(message, state) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 211: `defp handle_onvif_events_batch`

```elixir
defp handle_onvif_events_batch(message, state) do
```

**Роль.** обслуживает ONVIF management/runtime endpoint.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 228: `defp status_attrs`

```elixir
defp status_attrs(message) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 239: `defp json_frame`

```elixir
defp json_frame(payload), do: {:text, Jason.encode!(payload)}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `payload` - HTTP/API payload или request body.

### line 241: `defp error_frame`

```elixir
defp error_frame(error, extra \\ %{}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `error` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `extra` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 247: `defp maybe_put`

```elixir
defp maybe_put(map, _key, nil), do: map
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 248: `defp maybe_put`

```elixir
defp maybe_put(map, _key, []), do: map
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 249: `defp maybe_put`

```elixir
defp maybe_put(map, key, value), do: Map.put(map, key, value)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 251: `defp string_value`

```elixir
defp string_value(map, key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.

### line 262: `defp string_list_value`

```elixir
defp string_list_value(map, key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.

### line 275: `defp integer_value`

```elixir
defp integer_value(map, key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.

### line 282: `defp map_value`

```elixir
defp map_value(map, key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.

### line 289: `defp command_id_from_message`

```elixir
defp command_id_from_message(message) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 300: `defp now_iso8601`

```elixir
defp now_iso8601 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.
