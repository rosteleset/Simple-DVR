# `SesameDvr.Ingest.SrtRouter`

Elixir-обвязка native SRT router и его runtime routes/events.

- Исходник: `lib/sesame_dvr/ingest/srt_router.ex`
- Функций/клауза: 41

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Elixir-обвязка native SRT router и его runtime routes/events. Документ фиксирует каждую `def`/`defp`/`defmacro` клаузу, её параметры и роль в текущем пайплайне.

## Функции

### line 18: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer SRT router.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 22: `def pull_url`

```elixir
def pull_url(stream_name) when is_binary(stream_name) do
```

**Роль.** выделяет или возвращает локальный pull URL для stream.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 26: `def status`

```elixir
def status do
```

**Роль.** возвращает состояние routes/native router.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 31: `def init`

```elixir
def init(_opts) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 45: `def handle_call`

```elixir
def handle_call({:pull_url, stream_name}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:pull_url, stream_name}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 64: `def handle_call`

```elixir
def handle_call(:status, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:status`.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 83: `def handle_info`

```elixir
def handle_info({:sesame_dvr_srt_router_event, event, stream_name, peer, bytes, reason}, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:sesame_dvr_srt_router_event, event, stream_name, peer, bytes, reason}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 102: `def handle_info`

```elixir
def handle_info(_message, state), do: {:noreply, state}
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `message` - сообщение GenServer/shard call/cast.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 104: `defp reserve_route`

```elixir
defp reserve_route(%{routes: routes} = state, stream_name) do
```

**Роль.** назначает stream свободный локальный port.

**Параметры.**

- `%{routes: routes}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{routes: routes} = state`.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 116: `defp next_available_port`

```elixir
defp next_available_port(%{ routes: routes, next_port: next_port, local_port_base: base, local_port_count: count }) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{ routes: routes, next_port: next_port, local_port_base: base, local_port_count: count }` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{ routes: routes, next_port: next_port, local_port_base: base, local_port_count: count }`.

### line 138: `defp ensure_router_started`

```elixir
defp ensure_router_started(%{ref: ref} = state) when not is_nil(ref), do: state
```

**Роль.** запускает native SRT router при необходимости.

**Параметры.**

- `%{ref: ref}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 140: `defp ensure_router_started`

```elixir
defp ensure_router_started(state) do
```

**Роль.** запускает native SRT router при необходимости.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 164: `defp sync_routes`

```elixir
defp sync_routes(%{ref: nil} = state), do: state
```

**Роль.** синхронизирует routes в native router.

**Параметры.**

- `%{ref: nil}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 166: `defp sync_routes`

```elixir
defp sync_routes(%{ref: ref, routes: routes} = state) do
```

**Роль.** синхронизирует routes в native router.

**Параметры.**

- `%{ref: ref, routes: routes}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 187: `defp local_pull_url`

```elixir
defp local_pull_url(%{host: host, port: port}) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{host: host, port: port}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{host: host, port: port}`.

### line 191: `defp handle_router_event`

```elixir
defp handle_router_event("listening", _stream_name, bind_addr, _bytes, _reason) do
```

**Роль.** обрабатывает event из native SRT router.

**Параметры.**

- `"listening"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `"listening"`.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `bind_addr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `bind_addr`.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_bytes`.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 197: `defp handle_router_event`

```elixir
defp handle_router_event("connected", stream_name, peer, _bytes, _reason) when is_binary(stream_name) do
```

**Роль.** обрабатывает event из native SRT router.

**Параметры.**

- `"connected"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `"connected"`.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `peer` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `peer`.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_bytes`.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 212: `defp handle_router_event`

```elixir
defp handle_router_event("heartbeat", stream_name, _peer, bytes, _reason) when is_binary(stream_name) do
```

**Роль.** обрабатывает event из native SRT router.

**Параметры.**

- `"heartbeat"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `"heartbeat"`.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `peer` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_peer`.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `bytes`.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 218: `defp handle_router_event`

```elixir
defp handle_router_event("disconnected", stream_name, peer, bytes, _reason) when is_binary(stream_name) do
```

**Роль.** обрабатывает event из native SRT router.

**Параметры.**

- `"disconnected"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `"disconnected"`.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `peer` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `peer`.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `bytes`.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 229: `defp handle_router_event`

```elixir
defp handle_router_event("rejected", stream_name, peer, _bytes, reason) do
```

**Роль.** обрабатывает event из native SRT router.

**Параметры.**

- `"rejected"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `"rejected"`.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `peer` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `peer`.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_bytes`.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 237: `defp handle_router_event`

```elixir
defp handle_router_event("error", stream_name, peer, _bytes, reason) do
```

**Роль.** обрабатывает event из native SRT router.

**Параметры.**

- `"error"` - причина ошибки, остановки или fallback-сценария.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `peer` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `peer`.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_bytes`.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 245: `defp handle_router_event`

```elixir
defp handle_router_event("stopped", _stream_name, _peer, _bytes, _reason) do
```

**Роль.** обрабатывает event из native SRT router.

**Параметры.**

- `"stopped"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `"stopped"`.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `peer` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_peer`.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_bytes`.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 249: `defp handle_router_event`

```elixir
defp handle_router_event("failed", _stream_name, _peer, _bytes, reason) do
```

**Роль.** обрабатывает event из native SRT router.

**Параметры.**

- `"failed"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `"failed"`.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `peer` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_peer`.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_bytes`.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 255: `defp handle_router_event`

```elixir
defp handle_router_event(_event, _stream_name, _peer, _bytes, _reason), do: :ok
```

**Роль.** обрабатывает event из native SRT router.

**Параметры.**

- `event` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_event`.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `peer` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_peer`.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_bytes`.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 257: `defp enabled`

```elixir
defp enabled? do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?`.

### line 261: `defp configured_bind_host`

```elixir
defp configured_bind_host do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 265: `defp configured_base_port`

```elixir
defp configured_base_port do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 269: `defp configured_latency_ms`

```elixir
defp configured_latency_ms do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 274: `defp configured_passphrase`

```elixir
defp configured_passphrase do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 279: `defp configured_pbkeylen`

```elixir
defp configured_pbkeylen do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 286: `defp configured_local_connect_timeout_ms`

```elixir
defp configured_local_connect_timeout_ms do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 293: `defp configured_local_host`

```elixir
defp configured_local_host do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 297: `defp configured_local_port_base`

```elixir
defp configured_local_port_base do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 301: `defp configured_local_port_count`

```elixir
defp configured_local_port_count do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 306: `defp configured_string`

```elixir
defp configured_string(name, default) do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `name`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 316: `defp configured_integer`

```elixir
defp configured_integer(name, default) do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `name`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 329: `defp configured_bool`

```elixir
defp configured_bool(name, default) do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `name`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 339: `defp normalize_string`

```elixir
defp normalize_string(value) when is_binary(value) do
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 348: `defp normalize_string`

```elixir
defp normalize_string(_value), do: nil
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 350: `defp log`

```elixir
defp log(level, message, event, metadata) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `level`.
- `message` - сообщение GenServer/shard call/cast.
- `event` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `event`.
- `metadata` - metadata сегмента или native writer, влияющая на индексацию/cleanup.

### line 363: `defp call`

```elixir
defp call(message, fallback) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `message` - сообщение GenServer/shard call/cast.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `fallback`.
