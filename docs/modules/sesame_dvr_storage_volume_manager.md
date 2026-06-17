# `SesameDvr.Storage.VolumeManager`

GenServer runtime-состояния storage volumes, выбора volume для записи и cursor persistence.

- Исходник: `lib/sesame_dvr/storage/volume_manager.ex`
- Функций/клауза: 135

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

GenServer runtime-состояния storage volumes, выбора volume для записи и cursor persistence. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и её роль в storage pipeline.

## Функции

### line 29: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer VolumeManager.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 33: `def snapshot`

```elixir
def snapshot(opts \\ []) do
```

**Роль.** возвращает status snapshot volumes.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 39: `def refresh`

```elixir
def refresh(opts \\ []) do
```

**Роль.** принудительно обновляет snapshot.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 45: `def cached_snapshot`

```elixir
def cached_snapshot( %Config{} = config, opts \\ [], max_age_ms \\ target_snapshot_max_stale_ms() ) do
```

**Роль.** возвращает snapshot с TTL-кэшем.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `max_age_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `max_age_ms \\ target_snapshot_max_stale_ms()`.

### line 62: `def target_snapshot`

```elixir
def target_snapshot( %Config{} = config, opts \\ @target_snapshot_opts, max_age_ms \\ target_snapshot_max_stale_ms() ) do
```

**Роль.** возвращает snapshot, пригодный для выбора target volume.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `max_age_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `max_age_ms \\ target_snapshot_max_stale_ms()`.

### line 82: `def writable_volumes`

```elixir
def writable_volumes(opts \\ []) do
```

**Роль.** возвращает список writable volumes.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 92: `def select_volume`

```elixir
def select_volume(camera_name \\ nil, opts \\ []) do
```

**Роль.** выбирает volume для записи камеры.

**Параметры.**

- `camera_name` - имя камеры или camera-level ключ.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 105: `def select_volume`

```elixir
def select_volume(%Config{} = config, camera_name, opts) do
```

**Роль.** выбирает volume для записи камеры.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `camera_name` - имя камеры или camera-level ключ.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 117: `def merge_cursors`

```elixir
def merge_cursors(cursors) when is_map(cursors) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `cursors` - cursor write policy/materialization state.

### line 128: `def merge_cursors`

```elixir
def merge_cursors(_cursors), do: :ok
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `cursors` - cursor write policy/materialization state.

### line 130: `def writable_candidates`

```elixir
def writable_candidates(%Config{} = config, %{volumes: statuses}) when is_list(statuses) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `%{volumes: statuses}` - storage volume, volume id или volume-related status/cursor.

### line 143: `def writable_candidates`

```elixir
def writable_candidates(_config, _snapshot), do: []
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.

### line 145: `def configured_target_snapshot`

```elixir
def configured_target_snapshot(%Config{} = config) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.

### line 159: `def pick_volume`

```elixir
def pick_volume(%Config{} = config, snapshot, camera_name \\ nil, cursors \\ %{}) do
```

**Роль.** применяет storage write policy к candidates.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.
- `camera_name` - имя камеры или camera-level ключ.
- `cursors` - cursor write policy/materialization state.

### line 174: `def recover_cursors`

```elixir
def recover_cursors(%Config{} = config, snapshot, camera_name, cursors \\ %{}) when is_map(cursors) do
```

**Роль.** восстанавливает cursors после старта/смены policy.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.
- `camera_name` - имя камеры или camera-level ключ.
- `cursors` - cursor write policy/materialization state.

### line 192: `def volume_transitions`

```elixir
def volume_transitions(nil, _current), do: []
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `current` - аргумент функции; конкретный смысл задаётся pattern match/guard `_current`.

### line 193: `def volume_transitions`

```elixir
def volume_transitions(_previous, nil), do: []
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `previous` - аргумент функции; конкретный смысл задаётся pattern match/guard `_previous`.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 195: `def volume_transitions`

```elixir
def volume_transitions(%{volumes: previous}, %{volumes: current}) when is_list(previous) and is_list(current) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `%{volumes: previous}` - storage volume, volume id или volume-related status/cursor.
- `%{volumes: current}` - storage volume, volume id или volume-related status/cursor.

### line 211: `def volume_transitions`

```elixir
def volume_transitions(_previous, _current), do: []
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `previous` - аргумент функции; конкретный смысл задаётся pattern match/guard `_previous`.
- `current` - аргумент функции; конкретный смысл задаётся pattern match/guard `_current`.

### line 213: `defp configured_volume_status`

```elixir
defp configured_volume_status(%Volume{} = volume) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.

### line 246: `defp configured_volume_state`

```elixir
defp configured_volume_state(%Volume{enabled: false}, _writable?), do: "disabled"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Volume{enabled: false}` - storage volume, volume id или volume-related status/cursor.
- `writable?` - ETS table или имя таблицы cache/metrics.

### line 247: `defp configured_volume_state`

```elixir
defp configured_volume_state(%Volume{writable: false}, _writable?), do: "online"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Volume{writable: false}` - storage volume, volume id или volume-related status/cursor.
- `writable?` - ETS table или имя таблицы cache/metrics.

### line 248: `defp configured_volume_state`

```elixir
defp configured_volume_state(_volume, true), do: "configured_writable"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.

### line 249: `defp configured_volume_state`

```elixir
defp configured_volume_state(_volume, false), do: "online"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.

### line 251: `defp configured_volume_error`

```elixir
defp configured_volume_error(%Volume{enabled: false}), do: "disabled"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Volume{enabled: false}` - storage volume, volume id или volume-related status/cursor.

### line 252: `defp configured_volume_error`

```elixir
defp configured_volume_error(%Volume{writable: false}), do: "not_configured_writable"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Volume{writable: false}` - storage volume, volume id или volume-related status/cursor.

### line 253: `defp configured_volume_error`

```elixir
defp configured_volume_error(_volume), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.

### line 255: `defp configured_summary`

```elixir
defp configured_summary(volumes) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volumes` - storage volume, volume id или volume-related status/cursor.

### line 269: `defp write_policy_status`

```elixir
defp write_policy_status(%WritePolicy{} = policy) do
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `%WritePolicy{}` - storage write policy, определяющая выбор volume.

### line 278: `defp write_policy_status`

```elixir
defp write_policy_status(_policy), do: nil
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `policy` - storage write policy, определяющая выбор volume.

### line 281: `def init`

```elixir
def init(_opts) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 307: `def handle_call`

```elixir
def handle_call({:snapshot, opts}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:snapshot, opts}` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 312: `def handle_call`

```elixir
def handle_call({:refresh, opts}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:refresh, opts}` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 318: `def handle_call`

```elixir
def handle_call({:writable_volumes, opts}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:writable_volumes, opts}` - storage volume, volume id или volume-related status/cursor.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 325: `def handle_call`

```elixir
def handle_call({:select_volume, camera_name, opts}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:select_volume, camera_name, opts}` - storage volume, volume id или volume-related status/cursor.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 331: `def handle_call`

```elixir
def handle_call({:select_volume, %Config{} = config, camera_name, opts}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:select_volume, %Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 338: `def handle_cast`

```elixir
def handle_cast({:merge_cursors, cursors}, state) when is_map(cursors) do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:merge_cursors, cursors}` - cursor write policy/materialization state.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 347: `def handle_info`

```elixir
def handle_info(:persist_cursors, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `:persist_cursors` - cursor write policy/materialization state.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 351: `def handle_info`

```elixir
def handle_info({:cursor_persist_done, pid, result}, %{cursor_persist_task_pid: pid} = state) do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:cursor_persist_done, pid, result}` - cursor write policy/materialization state.
- `%{cursor_persist_task_pid: pid}` - cursor write policy/materialization state.

### line 361: `def handle_info`

```elixir
def handle_info({:cursor_persist_done, _pid, _result}, state), do: {:noreply, state}
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:cursor_persist_done, _pid, _result}` - cursor write policy/materialization state.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 363: `def handle_info`

```elixir
def handle_info({:DOWN, ref, :process, _pid, reason}, %{cursor_persist_task_ref: ref} = state) do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:DOWN, ref, :process, _pid, reason}` - причина ошибки/fallback/rewrite.
- `%{cursor_persist_task_ref: ref}` - cursor write policy/materialization state.

### line 374: `def handle_info`

```elixir
def handle_info(:refresh_target_snapshot, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `:refresh_target_snapshot` - снимок состояния volumes/status/cache.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 384: `def handle_info`

```elixir
def handle_info({:EXIT, _pid_or_port, :normal}, state), do: {:noreply, state}
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:EXIT, _pid_or_port, :normal}` - аргумент функции; конкретный смысл задаётся pattern match/guard `{:EXIT, _pid_or_port, :normal}`.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 386: `def handle_info`

```elixir
def handle_info({:EXIT, _pid_or_port, :shutdown}, state), do: {:noreply, state}
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:EXIT, _pid_or_port, :shutdown}` - аргумент функции; конкретный смысл задаётся pattern match/guard `{:EXIT, _pid_or_port, :shutdown}`.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 389: `def terminate`

```elixir
def terminate(_reason, state) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `reason` - причина ошибки/fallback/rewrite.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 394: `defp config_snapshot`

```elixir
defp config_snapshot(opts, state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 400: `defp config_snapshot`

```elixir
defp config_snapshot(%Config{} = config, opts, state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 413: `defp select_volume_reply`

```elixir
defp select_volume_reply(config, snapshot, camera_name, state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.
- `camera_name` - имя камеры или camera-level ключ.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 422: `defp put_snapshot`

```elixir
defp put_snapshot(state, config, opts, snapshot) do
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `snapshot` - снимок состояния volumes/status/cache.

### line 426: `defp put_snapshot`

```elixir
defp put_snapshot(state, config, opts, snapshot, now_ms) do
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `snapshot` - снимок состояния volumes/status/cache.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.

### line 437: `defp cached_snapshot`

```elixir
defp cached_snapshot(state, config, opts, now_ms) do
```

**Роль.** возвращает snapshot с TTL-кэшем.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.

### line 456: `defp fresh_snapshot?`

```elixir
defp fresh_snapshot?(cached_at_ms, _now_ms, :infinity) when is_integer(cached_at_ms), do: true
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `cached_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `cached_at_ms`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_now_ms`.
- `:infinity` - аргумент функции; конкретный смысл задаётся pattern match/guard `:infinity`.

### line 458: `defp fresh_snapshot?`

```elixir
defp fresh_snapshot?(cached_at_ms, now_ms, ttl_ms) when is_integer(cached_at_ms) and is_integer(ttl_ms) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `cached_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `cached_at_ms`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр в миллисекундах.

### line 463: `defp fresh_snapshot?`

```elixir
defp fresh_snapshot?(_cached_at_ms, _now_ms, _ttl_ms), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `cached_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_cached_at_ms`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_now_ms`.
- `ttl_ms` - временной параметр в миллисекундах.

### line 465: `defp put_cached_snapshot`

```elixir
defp put_cached_snapshot(key, snapshot, cached_at_ms) do
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `key` - ключ cache/index/queue lookup.
- `snapshot` - снимок состояния volumes/status/cache.
- `cached_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `cached_at_ms`.

### line 473: `defp ensure_snapshot_cache_table`

```elixir
defp ensure_snapshot_cache_table do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 489: `defp snapshot_ttl_ms`

```elixir
defp snapshot_ttl_ms(opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 497: `defp normalize_snapshot_ttl_ms`

```elixir
defp normalize_snapshot_ttl_ms(:infinity), do: :infinity
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `:infinity` - аргумент функции; конкретный смысл задаётся pattern match/guard `:infinity`.

### line 499: `defp normalize_snapshot_ttl_ms`

```elixir
defp normalize_snapshot_ttl_ms(value) when is_integer(value) do
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 503: `defp normalize_snapshot_ttl_ms`

```elixir
defp normalize_snapshot_ttl_ms(_value), do: @default_snapshot_ttl_ms
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 505: `defp schedule_target_snapshot_refresh`

```elixir
defp schedule_target_snapshot_refresh(state, delay_ms \\ target_snapshot_refresh_interval_ms()) do
```

**Роль.** управляет таймером/async task/ref.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `delay_ms` - временной параметр в миллисекундах.

### line 517: `defp refresh_target_snapshot`

```elixir
defp refresh_target_snapshot(state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.

### line 535: `defp target_snapshot_refresh_interval_ms`

```elixir
defp target_snapshot_refresh_interval_ms do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 544: `defp target_snapshot_max_stale_ms`

```elixir
defp target_snapshot_max_stale_ms do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 553: `defp normalize_positive_ms`

```elixir
defp normalize_positive_ms(value, _default) when is_integer(value) and value > 0, do: value
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `_default`.

### line 554: `defp normalize_positive_ms`

```elixir
defp normalize_positive_ms(_value, default), do: default
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.

### line 556: `defp snapshot_cache_key`

```elixir
defp snapshot_cache_key(%Config{} = config, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 560: `defp transition`

```elixir
defp transition(previous, current) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `previous` - аргумент функции; конкретный смысл задаётся pattern match/guard `previous`.
- `current` - аргумент функции; конкретный смысл задаётся pattern match/guard `current`.

### line 583: `defp comparable_state`

```elixir
defp comparable_state(status) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `status` - статус volume/runtime operation.

### line 587: `defp log_volume_transitions`

```elixir
defp log_volume_transitions(transitions) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `transitions` - аргумент функции; конкретный смысл задаётся pattern match/guard `transitions`.

### line 605: `defp transition_level`

```elixir
defp transition_level(%{online: true, writable: true}), do: :info
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{online: true, writable: true}` - ETS table или имя таблицы cache/metrics.

### line 606: `defp transition_level`

```elixir
defp transition_level(_transition), do: :warning
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `transition` - аргумент функции; конкретный смысл задаётся pattern match/guard `_transition`.

### line 608: `defp maybe_log_writer_fallback`

```elixir
defp maybe_log_writer_fallback( %Config{} = config, snapshot, camera_name, {:ok, %Volume{id: selected_id} = selected, selected_status}, state ) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.
- `camera_name` - имя камеры или camera-level ключ.
- `{:ok, %Volume{id: selected_id}` - storage volume, volume id или volume-related status/cursor.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 642: `defp maybe_log_writer_fallback`

```elixir
defp maybe_log_writer_fallback(%Config{} = config, _snapshot, camera_name, _result, state) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.
- `camera_name` - имя камеры или camera-level ключ.
- `result` - аргумент функции; конкретный смысл задаётся pattern match/guard `_result`.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 646: `defp clear_writer_fallback`

```elixir
defp clear_writer_fallback(%Config{} = config, camera_name, state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `camera_name` - имя камеры или camera-level ключ.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 656: `defp log_writer_fallback`

```elixir
defp log_writer_fallback(camera_name, requested_id, selected, selected_status, requested_status) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `camera_name` - имя камеры или camera-level ключ.
- `requested_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `requested_id`.
- `selected` - аргумент функции; конкретный смысл задаётся pattern match/guard `selected`.
- `selected_status` - статус volume/runtime operation.
- `requested_status` - статус volume/runtime operation.

### line 674: `defp requested_status`

```elixir
defp requested_status(%{volumes: statuses}, requested_id) when is_list(statuses) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{volumes: statuses}` - storage volume, volume id или volume-related status/cursor.
- `requested_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `requested_id`.

### line 678: `defp requested_status`

```elixir
defp requested_status(_snapshot, _requested_id), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `snapshot` - снимок состояния volumes/status/cache.
- `requested_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `_requested_id`.

### line 680: `defp status_state`

```elixir
defp status_state(status) when is_map(status), do: Map.get(status, :state)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `status` - статус volume/runtime operation.

### line 681: `defp status_state`

```elixir
defp status_state(_status), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `status` - статус volume/runtime operation.

### line 683: `defp status_value`

```elixir
defp status_value(status, key) when is_map(status), do: Map.get(status, key)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `status` - статус volume/runtime operation.
- `key` - ключ cache/index/queue lookup.

### line 684: `defp status_value`

```elixir
defp status_value(_status, _key), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `status` - статус volume/runtime operation.
- `key` - ключ cache/index/queue lookup.

### line 686: `defp maybe_load_cursors`

```elixir
defp maybe_load_cursors(_config, %{cursors_loaded?: true} = state), do: state
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `%{cursors_loaded?: true}` - cursor write policy/materialization state.

### line 688: `defp maybe_load_cursors`

```elixir
defp maybe_load_cursors(%Config{} = config, state) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 698: `defp maybe_persist_cursors`

```elixir
defp maybe_persist_cursors(_config, _snapshot, {:error, _reason}, cursors, state) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.
- `{:error, _reason}` - причина ошибки/fallback/rewrite.
- `cursors` - cursor write policy/materialization state.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 702: `defp maybe_persist_cursors`

```elixir
defp maybe_persist_cursors(_config, _snapshot, {:ok, _volume, _status}, cursors, state) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.
- `{:ok, _volume, _status}` - storage volume, volume id или volume-related status/cursor.
- `cursors` - cursor write policy/materialization state.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 706: `defp maybe_persist_cursors`

```elixir
defp maybe_persist_cursors(cursors, state) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `cursors` - cursor write policy/materialization state.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 716: `defp schedule_cursor_persist`

```elixir
defp schedule_cursor_persist(state) do
```

**Роль.** управляет таймером/async task/ref.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.

### line 736: `defp flush_cursor_persist`

```elixir
defp flush_cursor_persist(state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.

### line 751: `defp cursor_persist_context`

```elixir
defp cursor_persist_context(state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.

### line 762: `defp start_cursor_persist_task`

```elixir
defp start_cursor_persist_task(state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.

### line 787: `defp finish_cursor_persist_task`

```elixir
defp finish_cursor_persist_task(state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.

### line 793: `defp clear_cursor_persist_task`

```elixir
defp clear_cursor_persist_task(state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.

### line 797: `defp cancel_cursor_persist_down`

```elixir
defp cancel_cursor_persist_down(%{cursor_persist_task_ref: nil} = state), do: state
```

**Роль.** управляет таймером/async task/ref.

**Параметры.**

- `%{cursor_persist_task_ref: nil}` - cursor write policy/materialization state.

### line 799: `defp cancel_cursor_persist_down`

```elixir
defp cancel_cursor_persist_down(state) do
```

**Роль.** управляет таймером/async task/ref.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.

### line 804: `defp maybe_schedule_dirty_cursor_persist`

```elixir
defp maybe_schedule_dirty_cursor_persist(%{cursors_dirty?: true} = state), do: schedule_cursor_persist(state)
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `%{cursors_dirty?: true}` - cursor write policy/materialization state.

### line 807: `defp maybe_schedule_dirty_cursor_persist`

```elixir
defp maybe_schedule_dirty_cursor_persist(state), do: state
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.

### line 809: `defp maybe_log_cursor_persist_result`

```elixir
defp maybe_log_cursor_persist_result(state, :ok), do: state
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `:ok` - аргумент функции; конкретный смысл задаётся pattern match/guard `:ok`.

### line 811: `defp maybe_log_cursor_persist_result`

```elixir
defp maybe_log_cursor_persist_result(state, {:error, errors}) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `{:error, errors}` - причина ошибки/fallback/rewrite.

### line 816: `defp maybe_log_cursor_persist_result`

```elixir
defp maybe_log_cursor_persist_result(state, other) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `other` - аргумент функции; конкретный смысл задаётся pattern match/guard `other`.

### line 821: `defp maybe_log_cursor_persist_down`

```elixir
defp maybe_log_cursor_persist_down(state, :normal), do: state
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `:normal` - аргумент функции; конкретный смысл задаётся pattern match/guard `:normal`.

### line 823: `defp maybe_log_cursor_persist_down`

```elixir
defp maybe_log_cursor_persist_down(state, reason) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `reason` - причина ошибки/fallback/rewrite.

### line 828: `defp cancel_cursor_persist_timer`

```elixir
defp cancel_cursor_persist_timer(state) do
```

**Роль.** управляет таймером/async task/ref.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.

### line 839: `defp cursor_persist_interval_ms`

```elixir
defp cursor_persist_interval_ms do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 848: `defp normalize_cursor_persist_interval_ms`

```elixir
defp normalize_cursor_persist_interval_ms(value) when is_integer(value), do: max(value, 0)
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 849: `defp normalize_cursor_persist_interval_ms`

```elixir
defp normalize_cursor_persist_interval_ms(_value), do: @default_cursor_persist_interval_ms
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 851: `defp persist_cursors`

```elixir
defp persist_cursors(volumes, cursors) when is_list(volumes) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volumes` - storage volume, volume id или volume-related status/cursor.
- `cursors` - cursor write policy/materialization state.

### line 864: `defp write_state_volumes`

```elixir
defp write_state_volumes(%Config{} = config, %{volumes: statuses}) when is_list(statuses) do
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `%{volumes: statuses}` - storage volume, volume id или volume-related status/cursor.

### line 874: `defp write_state_volumes`

```elixir
defp write_state_volumes(%Config{} = config, _snapshot) do
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.

### line 880: `defp recover_cursor_from_latest_entry`

```elixir
defp recover_cursor_from_latest_entry(config, snapshot, policy, key, camera_name, cursors) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.
- `policy` - storage write policy, определяющая выбор volume.
- `key` - ключ cache/index/queue lookup.
- `camera_name` - имя камеры или camera-level ключ.
- `cursors` - cursor write policy/materialization state.

### line 891: `defp cursor_value_for_volume`

```elixir
defp cursor_value_for_volume( config, snapshot, %WritePolicy{type: "weighted_round_robin"}, volume_id ) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.
- `%WritePolicy{type: "weighted_round_robin"}` - storage write policy, определяющая выбор volume.
- `volume_id` - storage volume, volume id или volume-related status/cursor.

### line 909: `defp cursor_value_for_volume`

```elixir
defp cursor_value_for_volume(_config, _snapshot, _policy, volume_id), do: volume_id
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `snapshot` - снимок состояния volumes/status/cache.
- `policy` - storage write policy, определяющая выбор volume.
- `volume_id` - storage volume, volume id или volume-related status/cursor.

### line 911: `defp choose_candidate`

```elixir
defp choose_candidate([], _policy, _key, _cursors), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `policy` - storage write policy, определяющая выбор volume.
- `key` - ключ cache/index/queue lookup.
- `cursors` - cursor write policy/materialization state.

### line 913: `defp choose_candidate`

```elixir
defp choose_candidate(candidates, %WritePolicy{type: "single"} = policy, _key, _cursors) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.
- `%WritePolicy{type: "single"}` - storage write policy, определяющая выбор volume.
- `key` - ключ cache/index/queue lookup.
- `cursors` - cursor write policy/materialization state.

### line 919: `defp choose_candidate`

```elixir
defp choose_candidate(candidates, %WritePolicy{type: "least_used"} = policy, _key, _cursors) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.
- `%WritePolicy{type: "least_used"}` - storage write policy, определяющая выбор volume.
- `key` - ключ cache/index/queue lookup.
- `cursors` - cursor write policy/materialization state.

### line 925: `defp choose_candidate`

```elixir
defp choose_candidate(candidates, %WritePolicy{type: "round_robin"} = policy, key, cursors) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.
- `%WritePolicy{type: "round_robin"}` - storage write policy, определяющая выбор volume.
- `key` - ключ cache/index/queue lookup.
- `cursors` - cursor write policy/materialization state.

### line 931: `defp choose_candidate`

```elixir
defp choose_candidate( candidates, %WritePolicy{type: "weighted_round_robin"} = policy, key, cursors ) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.
- `%WritePolicy{type: "weighted_round_robin"}` - storage write policy, определяющая выбор volume.
- `key` - ключ cache/index/queue lookup.
- `cursors` - cursor write policy/materialization state.

### line 941: `defp choose_candidate`

```elixir
defp choose_candidate(candidates, policy, _key, _cursors) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.
- `policy` - storage write policy, определяющая выбор volume.
- `key` - ключ cache/index/queue lookup.
- `cursors` - cursor write policy/materialization state.

### line 945: `defp fallback_candidate`

```elixir
defp fallback_candidate(candidates, %WritePolicy{fallback: "least_used"}), do: least_used_candidate(candidates)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.
- `%WritePolicy{fallback: "least_used"}` - storage write policy, определяющая выбор volume.

### line 948: `defp fallback_candidate`

```elixir
defp fallback_candidate([{_volume, _status} = candidate | _rest], _policy), do: candidate
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[{_volume, _status}` - storage volume, volume id или volume-related status/cursor.
- `policy` - storage write policy, определяющая выбор volume.

### line 950: `defp by_id`

```elixir
defp by_id(candidates, volume_id) when is_binary(volume_id) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.
- `volume_id` - storage volume, volume id или volume-related status/cursor.

### line 954: `defp by_id`

```elixir
defp by_id(_candidates, _volume_id), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `_candidates`.
- `volume_id` - storage volume, volume id или volume-related status/cursor.

### line 956: `defp least_used_candidate`

```elixir
defp least_used_candidate(candidates) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.

### line 969: `defp round_robin_candidate`

```elixir
defp round_robin_candidate(candidates, key, cursors) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.
- `key` - ключ cache/index/queue lookup.
- `cursors` - cursor write policy/materialization state.

### line 976: `defp weighted_round_robin_candidate`

```elixir
defp weighted_round_robin_candidate(candidates, key, cursors) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.
- `key` - ключ cache/index/queue lookup.
- `cursors` - cursor write policy/materialization state.

### line 1002: `defp candidate_with_cursor`

```elixir
defp candidate_with_cursor({%Volume{} = volume, status}), do: {volume, status, volume.id}
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `{%Volume{}` - storage volume, volume id или volume-related status/cursor.

### line 1003: `defp candidate_with_cursor`

```elixir
defp candidate_with_cursor(nil), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 1005: `defp weighted_ids`

```elixir
defp weighted_ids(candidates) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `candidates` - аргумент функции; конкретный смысл задаётся pattern match/guard `candidates`.

### line 1011: `defp next_id`

```elixir
defp next_id([], _previous_id), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `previous_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `_previous_id`.

### line 1013: `defp next_id`

```elixir
defp next_id(ids, previous_id) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `ids` - аргумент функции; конкретный смысл задаётся pattern match/guard `ids`.
- `previous_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `previous_id`.

### line 1020: `defp normalized_weight`

```elixir
defp normalized_weight(weight) when is_integer(weight) and weight > 0, do: weight
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `weight` - аргумент функции; конкретный смысл задаётся pattern match/guard `weight`.

### line 1021: `defp normalized_weight`

```elixir
defp normalized_weight(_weight), do: 1
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `weight` - аргумент функции; конкретный смысл задаётся pattern match/guard `_weight`.

### line 1023: `defp cursor_key`

```elixir
defp cursor_key(%WritePolicy{scope: scope}, camera_name) when scope in ["camera", "camera_segment"] and is_binary(camera_name) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%WritePolicy{scope: scope}` - storage write policy, определяющая выбор volume.
- `camera_name` - имя камеры или camera-level ключ.

### line 1028: `defp cursor_key`

```elixir
defp cursor_key(_policy, _camera_name), do: :global
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `policy` - storage write policy, определяющая выбор volume.
- `camera_name` - имя камеры или camera-level ключ.

### line 1030: `defp call_or_direct`

```elixir
defp call_or_direct(message, fallback) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `message` - аргумент функции; конкретный смысл задаётся pattern match/guard `message`.
- `fallback` - аргумент функции; конкретный смысл задаётся pattern match/guard `fallback`.
