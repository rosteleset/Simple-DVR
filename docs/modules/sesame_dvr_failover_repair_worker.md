# `SesameDvr.Failover.RepairWorker`

Periodic worker для Repair.

- Исходник: `lib/sesame_dvr/failover/repair_worker.ex`
- Функций/клауза: 44

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Periodic worker для Repair. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 18: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/worker/store процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 22: `def status`

```elixir
def status(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 31: `def run_now`

```elixir
def run_now(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 36: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 42: `def handle_call`

```elixir
def handle_call({:status, camera_name}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:status, camera_name}` - camera/stream config или failover runtime state.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 46: `def handle_call`

```elixir
def handle_call({:run_now, camera_name}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:run_now, camera_name}` - camera/stream config или failover runtime state.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 64: `def handle_info`

```elixir
def handle_info(:tick, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `:tick` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 73: `defp poll_repair_streams`

```elixir
defp poll_repair_streams(state) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `state` - состояние GenServer/worker/event store.

### line 89: `defp schedule`

```elixir
defp schedule(delay_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 93: `defp repair_stream_configured`

```elixir
defp repair_stream_configured?(%Camera{ failover: %Failover{mode: "master", repair_enabled: true} }), do: true
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `?(%Camera{ failover: %Failover{mode: "master", repair_enabled: true} })` - camera/stream config или failover runtime state.

### line 98: `defp repair_stream_configured`

```elixir
defp repair_stream_configured?(_camera), do: false
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `?(_camera)` - camera/stream config или failover runtime state.

### line 100: `defp maybe_run_repair`

```elixir
defp maybe_run_repair(config, %Camera{} = camera, state) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `state` - состояние GenServer/worker/event store.

### line 112: `defp maybe_run_active_repair`

```elixir
defp maybe_run_active_repair(config, %Camera{} = camera, runtime, state) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 137: `defp run_repair`

```elixir
defp run_repair(config, %Camera{} = camera, state, opts) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `state` - состояние GenServer/worker/event store.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 153: `defp run_repair_operation`

```elixir
defp run_repair_operation(%Camera{} = camera, opts) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 160: `defp paused_entry`

```elixir
defp paused_entry(%Camera{} = camera, now_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 169: `defp caught_up_entry`

```elixir
defp caught_up_entry(%Camera{} = camera, previous, runtime, latest_segment_unix_ms, now_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `latest_segment_unix_ms` - archive range/segment, проверяемый или копируемый repair.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 185: `defp waiting_master_recovery_entry`

```elixir
defp waiting_master_recovery_entry( %Camera{} = camera, previous, runtime, latest_segment_unix_ms, now_ms ) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `latest_segment_unix_ms` - archive range/segment, проверяемый или копируемый repair.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 207: `defp repair_entry`

```elixir
defp repair_entry(%Camera{} = camera, {:ok, summary}, now_ms, runtime_marker, latest_segment_unix_ms) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `{:ok, summary}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `runtime_marker` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `latest_segment_unix_ms` - archive range/segment, проверяемый или копируемый repair.

### line 220: `defp repair_entry`

```elixir
defp repair_entry(%Camera{} = camera, {:error, reason}, now_ms, runtime_marker, latest_segment_unix_ms) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `runtime_marker` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `latest_segment_unix_ms` - archive range/segment, проверяемый или копируемый repair.

### line 233: `defp poll_delay`

```elixir
defp poll_delay(_entry, %Camera{failover: %Failover{} = failover}) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 237: `defp caught_up_idle`

```elixir
defp caught_up_idle?(previous, %Camera{} = camera, runtime, latest_segment_unix_ms, now_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(previous, %Camera{}` - camera/stream config или failover runtime state.

### line 243: `defp waiting_for_master_recovery`

```elixir
defp waiting_for_master_recovery?(previous, %Camera{} = camera, _runtime, latest_segment_unix_ms, now_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(previous, %Camera{}` - camera/stream config или failover runtime state.

### line 248: `defp previous_waiting_or_caught_up`

```elixir
defp previous_waiting_or_caught_up?(%{status: status})
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(%{status: status})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 252: `defp previous_waiting_or_caught_up`

```elixir
defp previous_waiting_or_caught_up?(_previous), do: false
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(_previous)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 254: `defp caught_up_entry`

```elixir
defp caught_up_entry?(%{status: "caught_up"}), do: true
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(%{status: "caught_up"})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 255: `defp caught_up_entry`

```elixir
defp caught_up_entry?(_previous), do: false
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(_previous)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 257: `defp repair_status`

```elixir
defp repair_status(summary) when is_map(summary) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 261: `defp repair_status`

```elixir
defp repair_status(_summary), do: "ok"
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 263: `defp repair_caught_up`

```elixir
defp repair_caught_up?(summary) when is_map(summary) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `?(summary)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 272: `defp int_summary_value`

```elixir
defp int_summary_value(summary, key) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор failover сущности.

### line 279: `defp runtime_marker`

```elixir
defp runtime_marker(runtime) when is_map(runtime) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 288: `defp master_fresh`

```elixir
defp master_fresh?(%Camera{} = camera, latest_segment_unix_ms, now_ms)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(%Camera{}` - camera/stream config или failover runtime state.

### line 294: `defp master_fresh`

```elixir
defp master_fresh?(_camera, _latest_segment_unix_ms, _now_ms), do: false
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(_camera, _latest_segment_unix_ms, _now_ms)` - camera/stream config или failover runtime state.

### line 296: `defp latest_segment_unix_ms`

```elixir
defp latest_segment_unix_ms(camera_name) when is_binary(camera_name) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 303: `defp segment_index_latest_unix_ms`

```elixir
defp segment_index_latest_unix_ms(camera_name) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 315: `defp newer_unix_ms`

```elixir
defp newer_unix_ms(left, right) when is_integer(left) and is_integer(right), do: max(left, right)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 316: `defp newer_unix_ms`

```elixir
defp newer_unix_ms(left, _right) when is_integer(left), do: left
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 317: `defp newer_unix_ms`

```elixir
defp newer_unix_ms(_left, right) when is_integer(right), do: right
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 318: `defp newer_unix_ms`

```elixir
defp newer_unix_ms(_left, _right), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 320: `defp prune_removed_streams`

```elixir
defp prune_removed_streams(streams, cameras) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `streams` - camera/stream config или failover runtime state.
- `cameras` - camera/stream config или failover runtime state.

### line 325: `defp min_delay`

```elixir
defp min_delay(nil, delay), do: delay
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `delay` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 326: `defp min_delay`

```elixir
defp min_delay(left, right), do: min(left, right)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 328: `defp drop_nil_values`

```elixir
defp drop_nil_values(map) when is_map(map) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
