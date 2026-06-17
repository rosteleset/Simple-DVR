# `SesameDvr.Failover.EventStore`

Durable/in-memory log failover events.

- Исходник: `lib/sesame_dvr/failover/event_store.ex`
- Функций/клауза: 34

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Durable/in-memory log failover events. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 10: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/worker/store процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 14: `def record_transition`

```elixir
def record_transition(camera_name, state, meta \\ %{})
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `state` - состояние GenServer/worker/event store.
- `meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 22: `def repair_ack`

```elixir
def repair_ack(camera_name, payload) when is_binary(camera_name) and is_map(payload) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 28: `def record_repair`

```elixir
def record_repair(camera_name, status, meta \\ %{})
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 36: `def record_cleanup`

```elixir
def record_cleanup(camera_name, status, meta \\ %{})
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 44: `def stream_state`

```elixir
def stream_state(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 51: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 56: `def handle_cast`

```elixir
def handle_cast({:record_transition, camera_name, state_name, meta}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:record_transition, camera_name, state_name, meta}` - camera/stream config или failover runtime state.
- `state` - состояние GenServer/worker/event store.

### line 69: `def handle_cast`

```elixir
def handle_cast({:record_repair, camera_name, status, meta}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:record_repair, camera_name, status, meta}` - camera/stream config или failover runtime state.
- `state` - состояние GenServer/worker/event store.

### line 82: `def handle_cast`

```elixir
def handle_cast({:record_cleanup, camera_name, status, meta}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:record_cleanup, camera_name, status, meta}` - camera/stream config или failover runtime state.
- `state` - состояние GenServer/worker/event store.

### line 99: `def handle_call`

```elixir
def handle_call({:repair_ack, camera_name, payload}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:repair_ack, camera_name, payload}` - camera/stream config или failover runtime state.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 118: `def handle_call`

```elixir
def handle_call({:stream_state, camera_name}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:stream_state, camera_name}` - camera/stream config или failover runtime state.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 122: `defp append_event`

```elixir
defp append_event(state, camera_name, event) do
```

**Роль.** пишет или читает failover events/logs.

**Параметры.**

- `state` - состояние GenServer/worker/event store.
- `camera_name` - camera/stream config или failover runtime state.
- `event` - failover event/log record.

### line 128: `defp put_acknowledged_ranges`

```elixir
defp put_acknowledged_ranges(state, camera_name, ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `state` - состояние GenServer/worker/event store.
- `camera_name` - camera/stream config или failover runtime state.
- `ranges` - archive range/segment, проверяемый или копируемый repair.

### line 134: `defp put_cleanup_status`

```elixir
defp put_cleanup_status(state, camera_name, event) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `state` - состояние GenServer/worker/event store.
- `camera_name` - camera/stream config или failover runtime state.
- `event` - failover event/log record.

### line 143: `defp stream_payload`

```elixir
defp stream_payload(state, camera_name) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `state` - состояние GenServer/worker/event store.
- `camera_name` - camera/stream config или failover runtime state.

### line 149: `defp event`

```elixir
defp event(kind, camera_name, payload) do
```

**Роль.** пишет или читает failover events/logs.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - camera/stream config или failover runtime state.
- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 156: `defp normalize_ranges`

```elixir
defp normalize_ranges(ranges) when is_list(ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `ranges` - archive range/segment, проверяемый или копируемый repair.

### line 162: `defp normalize_ranges`

```elixir
defp normalize_ranges(_ranges), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_ranges` - archive range/segment, проверяемый или копируемый repair.

### line 164: `defp normalize_range`

```elixir
defp normalize_range(%{} = range) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `range` - archive range/segment, проверяемый или копируемый repair.

### line 180: `defp normalize_range`

```elixir
defp normalize_range(_range), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_range` - archive range/segment, проверяемый или копируемый repair.

### line 182: `defp range_value`

```elixir
defp range_value(range, string_key, atom_key), do: Map.get(range, string_key) || Map.get(range, atom_key)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `range` - archive range/segment, проверяемый или копируемый repair.
- `string_key` - ключ или идентификатор failover сущности.
- `atom_key` - ключ или идентификатор failover сущности.

### line 185: `defp merge_ranges`

```elixir
defp merge_ranges(ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `ranges` - archive range/segment, проверяемый или копируемый repair.

### line 208: `defp sanitize_payload`

```elixir
defp sanitize_payload(payload) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 214: `defp sanitize_value`

```elixir
defp sanitize_value(value) when is_binary(value), do: value
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 216: `defp sanitize_value`

```elixir
defp sanitize_value(value) when is_number(value) or is_boolean(value) or is_nil(value), do: value
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 219: `defp sanitize_value`

```elixir
defp sanitize_value(value) when is_list(value), do: Enum.map(value, &sanitize_value/1)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 220: `defp sanitize_value`

```elixir
defp sanitize_value(value) when is_map(value), do: sanitize_payload(value)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 221: `defp sanitize_value`

```elixir
defp sanitize_value(value), do: inspect(value)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 223: `defp normalize_meta`

```elixir
defp normalize_meta(meta) when is_map(meta), do: sanitize_payload(meta)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 224: `defp normalize_meta`

```elixir
defp normalize_meta(_meta), do: %{}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 226: `defp load_state`

```elixir
defp load_state do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.

### line 239: `defp persist`

```elixir
defp persist(state) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `state` - состояние GenServer/worker/event store.

### line 249: `defp path`

```elixir
defp path do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.
