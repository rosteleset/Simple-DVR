# `SesameDvr.Failover.Health`

Сравнивает состояние локального и peer архива/runtime.

- Исходник: `lib/sesame_dvr/failover/health.ex`
- Функций/клауза: 35

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Сравнивает состояние локального и peer архива/runtime. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 14: `def snapshot`

```elixir
def snapshot(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 24: `def snapshot`

```elixir
def snapshot(%Config{} = config, %Camera{} = camera) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.

### line 58: `defp storage_snapshot`

```elixir
defp storage_snapshot do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.

### line 66: `defp latest_archive_entry`

```elixir
defp latest_archive_entry(%Config{} = config, camera_name, status_snapshot) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera_name` - camera/stream config или failover runtime state.
- `status_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 84: `defp newer_latest_entry`

```elixir
defp newer_latest_entry(nil, entry), do: entry
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 85: `defp newer_latest_entry`

```elixir
defp newer_latest_entry(entry, nil), do: entry
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 87: `defp newer_latest_entry`

```elixir
defp newer_latest_entry(left, right) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 91: `defp latest_entry_sort_key`

```elixir
defp latest_entry_sort_key(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 92: `defp latest_entry_sort_key`

```elixir
defp latest_entry_sort_key(%{unix: unix}) when is_integer(unix), do: unix * 1_000
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 93: `defp latest_entry_sort_key`

```elixir
defp latest_entry_sort_key(_entry), do: -1
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 95: `defp latest_entry_unix_ms`

```elixir
defp latest_entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 96: `defp latest_entry_unix_ms`

```elixir
defp latest_entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 97: `defp latest_entry_unix_ms`

```elixir
defp latest_entry_unix_ms(_entry), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 99: `defp last_segment_age_sec`

```elixir
defp last_segment_age_sec(nil, _now_unix), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 101: `defp last_segment_age_sec`

```elixir
defp last_segment_age_sec(unix_ms, now_unix) when is_integer(unix_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 105: `defp storage_writable`

```elixir
defp storage_writable?(%Config{} = config, %{volumes: statuses}) when is_list(statuses) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(%Config{}` - failover/license/config policy snapshot.

### line 115: `defp storage_writable`

```elixir
defp storage_writable?(_config, _snapshot) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(_config, _snapshot) do` - failover/license/config policy snapshot.

### line 123: `defp live_state`

```elixir
defp live_state(%Camera{enabled: false}, runtime, _last_age_sec, _writable?, _config) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%Camera{}` - camera/stream config или failover runtime state.
- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_last_age_sec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_writable?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_config` - failover/license/config policy snapshot.

### line 127: `defp live_state`

```elixir
defp live_state(%Camera{} = camera, runtime, last_age_sec, writable?, config) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last_age_sec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `writable?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - failover/license/config policy snapshot.

### line 149: `defp stale_after_seconds`

```elixir
defp stale_after_seconds(%Config{} = config) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.

### line 159: `defp segment_stale_after_seconds`

```elixir
defp segment_stale_after_seconds(segment_duration) when is_number(segment_duration) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `segment_duration` - archive range/segment, проверяемый или копируемый repair.

### line 163: `defp segment_stale_after_seconds`

```elixir
defp segment_stale_after_seconds(_segment_duration), do: 60
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_segment_duration` - archive range/segment, проверяемый или копируемый repair.

### line 165: `defp recording_state`

```elixir
defp recording_state(runtime) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 173: `defp current_error`

```elixir
defp current_error("degraded", _runtime, false), do: "storage_unwritable"
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"degraded"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 174: `defp current_error`

```elixir
defp current_error("offline", _runtime, _writable?), do: "ingest_not_running"
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"offline"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_writable?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 176: `defp current_error`

```elixir
defp current_error("degraded", runtime, _writable?) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"degraded"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_writable?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 180: `defp current_error`

```elixir
defp current_error(_live_state, _runtime, _writable?), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_live_state` - состояние GenServer/worker/event store.
- `_runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_writable?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 182: `defp failover_mode`

```elixir
defp failover_mode(%Camera{failover: %{mode: mode}}), do: mode
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%Camera{}` - camera/stream config или failover runtime state.

### line 183: `defp failover_mode`

```elixir
defp failover_mode(_camera), do: "none"
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_camera` - camera/stream config или failover runtime state.

### line 185: `defp peer_url_masked`

```elixir
defp peer_url_masked(%Camera{failover: %{peer_url: peer_url}}) when is_binary(peer_url) do
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `%Camera{}` - camera/stream config или failover runtime state.

### line 189: `defp peer_url_masked`

```elixir
defp peer_url_masked(_camera), do: nil
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `_camera` - camera/stream config или failover runtime state.

### line 191: `defp node_id`

```elixir
defp node_id do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.

### line 198: `defp hostname`

```elixir
defp hostname do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.

### line 205: `defp boot_id`

```elixir
defp boot_id do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.

### line 217: `defp drop_nil_values`

```elixir
defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
