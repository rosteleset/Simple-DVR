# `SesameDvr.Failover.BackupCleanup`

Удаляет устаревший backup archive по policy.

- Исходник: `lib/sesame_dvr/failover/backup_cleanup.ex`
- Функций/клауза: 92

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Удаляет устаревший backup archive по policy. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 28: `def run_once`

```elixir
def run_once(camera, opts \\ [])
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 30: `def run_once`

```elixir
def run_once(%Camera{failover: %Failover{mode: "backup"}} = camera, opts) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 44: `def run_once`

```elixir
def run_once(%Camera{} = camera, _opts), do: {:error, {:cleanup_disabled, camera.name}}
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 45: `def run_once`

```elixir
def run_once(_camera, _opts), do: {:error, :invalid_camera}
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `_camera` - camera/stream config или failover runtime state.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 47: `defp candidate_entries`

```elixir
defp candidate_entries(%Config{} = config, %Camera{} = camera, now_unix) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 67: `defp normalize_entry`

```elixir
defp normalize_entry(%Config{} = config, %Camera{} = camera, entry) when is_map(entry) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 96: `defp normalize_entry`

```elixir
defp normalize_entry(_config, _camera, _entry), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_config` - failover/license/config policy snapshot.
- `_camera` - camera/stream config или failover runtime state.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 98: `defp filesystem_entries`

```elixir
defp filesystem_entries(%Config{} = config, %Camera{} = camera) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.

### line 105: `defp filesystem_volume_entries`

```elixir
defp filesystem_volume_entries(%Volume{} = volume, camera_name) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `volume` - volume/node placement candidate или summary.
- `camera_name` - camera/stream config или failover runtime state.

### line 118: `defp filesystem_file_entry`

```elixir
defp filesystem_file_entry(%Volume{} = volume, camera_name, root, path) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `volume` - volume/node placement candidate или summary.
- `camera_name` - camera/stream config или failover runtime state.
- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 142: `defp entry_volume`

```elixir
defp entry_volume(%Config{} = config, %{volume_id: volume_id}) when is_binary(volume_id) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 146: `defp entry_volume`

```elixir
defp entry_volume(%Config{} = config, _entry), do: ArchiveStorage.default_write_volume(config)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 148: `defp entry_full_path`

```elixir
defp entry_full_path(%Volume{} = volume, camera_name, %{full_path: full_path}, relative)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `volume` - volume/node placement candidate или summary.
- `camera_name` - camera/stream config или failover runtime state.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 157: `defp entry_full_path`

```elixir
defp entry_full_path(%Volume{} = volume, camera_name, _entry, relative) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `volume` - volume/node placement candidate или summary.
- `camera_name` - camera/stream config или failover runtime state.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 161: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix_ms: unix_ms}, _fallback) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 162: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix: unix}, _fallback) when is_integer(unix), do: unix * 1_000
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 163: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(_entry, fallback), do: fallback
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 165: `defp entry_duration`

```elixir
defp entry_duration(%{duration: duration}) when is_number(duration) and duration > 0, do: duration
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 168: `defp entry_duration`

```elixir
defp entry_duration(_entry), do: 1
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 170: `defp cleanup_entries`

```elixir
defp cleanup_entries(entries, %Config{} = config, %Camera{} = camera, event_state, now_unix) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `event_state` - состояние GenServer/worker/event store.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 212: `defp acked_delete_candidates`

```elixir
defp acked_delete_candidates(entries, event_state, now_unix, %Failover{} = failover) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event_state` - состояние GenServer/worker/event store.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 224: `defp age_delete_candidates`

```elixir
defp age_delete_candidates(entries, %Camera{} = camera, now_unix) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - camera/stream config или failover runtime state.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 235: `defp hot_buffer_age_candidates`

```elixir
defp hot_buffer_age_candidates( entries, %Camera{failover: %Failover{hot_buffer_enabled: true} = failover}, event_state, now_unix ) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event_state` - состояние GenServer/worker/event store.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 249: `defp hot_buffer_age_candidates`

```elixir
defp hot_buffer_age_candidates(_entries, _camera, _event_state, _now_unix), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera` - camera/stream config или failover runtime state.
- `_event_state` - состояние GenServer/worker/event store.
- `_now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 251: `defp hot_buffer_quota_candidates`

```elixir
defp hot_buffer_quota_candidates( entries, %Camera{ failover: %Failover{hot_buffer_enabled: true, hot_buffer_max_bytes: max_bytes} = failover }, event_state, now_unix )
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event_state` - состояние GenServer/worker/event store.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 277: `defp hot_buffer_quota_candidates`

```elixir
defp hot_buffer_quota_candidates(_entries, _camera, _event_state, _now_unix), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera` - camera/stream config или failover runtime state.
- `_event_state` - состояние GenServer/worker/event store.
- `_now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 279: `defp quota_delete_candidates`

```elixir
defp quota_delete_candidates( entries, %Camera{failover: %Failover{} = failover}, acked, aged, now_unix ) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `acked` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `aged` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 310: `defp ack_delete_windows`

```elixir
defp ack_delete_windows(event_state, %Failover{} = failover) when is_map(event_state) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `event_state` - состояние GenServer/worker/event store.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 330: `defp ack_delete_windows`

```elixir
defp ack_delete_windows(_event_state, _failover), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_event_state` - состояние GenServer/worker/event store.
- `_failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 332: `defp ack_grace_sec`

```elixir
defp ack_grace_sec(event, default) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `event` - failover event/log record.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 343: `defp numeric_range`

```elixir
defp numeric_range(%{"from" => from_unix, "to" => to_unix}) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 353: `defp numeric_range`

```elixir
defp numeric_range(_range), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_range` - archive range/segment, проверяемый или копируемый repair.

### line 355: `defp numeric_to_int`

```elixir
defp numeric_to_int(value) when is_integer(value), do: value
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 356: `defp numeric_to_int`

```elixir
defp numeric_to_int(value) when is_float(value), do: trunc(value)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 357: `defp numeric_to_int`

```elixir
defp numeric_to_int(value) when is_binary(value), do: parse_non_negative_int(value)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 358: `defp numeric_to_int`

```elixir
defp numeric_to_int(_value), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 360: `defp parse_non_negative_int`

```elixir
defp parse_non_negative_int(value) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 367: `defp parse_iso_unix`

```elixir
defp parse_iso_unix(value) when is_binary(value) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 374: `defp parse_iso_unix`

```elixir
defp parse_iso_unix(_value), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 376: `defp entry_inside`

```elixir
defp entry_inside?(entry, from_unix, to_unix) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(entry, from_unix, to_unix) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 380: `defp entry_end_unix`

```elixir
defp entry_end_unix(entry), do: entry.unix + max(trunc(entry.duration), 1)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 382: `defp quota_priority`

```elixir
defp quota_priority(entry, acked, aged) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `acked` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `aged` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 390: `defp member_entry`

```elixir
defp member_entry?(entries, entry), do: Enum.any?(entries, &(&1.full_path == entry.full_path))
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(entries, entry)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 392: `defp hot_buffer_protected`

```elixir
defp hot_buffer_protected(entries, %Failover{hot_buffer_enabled: true} = failover, now_unix) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 400: `defp hot_buffer_protected`

```elixir
defp hot_buffer_protected(_entries, _failover, _now_unix), do: MapSet.new()
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 402: `defp reject_hot_buffer_tail`

```elixir
defp reject_hot_buffer_tail(entries, %Camera{failover: %Failover{} = failover}, now_unix) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 412: `defp reason`

```elixir
defp reason?(entry, reason) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(entry, reason) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 419: `defp reject_failover_repair_ranges`

```elixir
defp reject_failover_repair_ranges(entries, ranges) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ranges` - archive range/segment, проверяемый или копируемый repair.

### line 425: `defp take_until_bytes`

```elixir
defp take_until_bytes(_entries, target_bytes) when target_bytes <= 0, do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `target_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 427: `defp take_until_bytes`

```elixir
defp take_until_bytes(entries, target_bytes) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `target_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 443: `defp tag_reason`

```elixir
defp tag_reason(entries, reason), do: Enum.map(entries, &Map.put(&1, :delete_reason, reason))
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 445: `defp dedupe_candidates`

```elixir
defp dedupe_candidates(entries) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 454: `defp merge_reason`

```elixir
defp merge_reason(entry, reason) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 465: `defp delete_entries`

```elixir
defp delete_entries(%Config{} = _config, %Camera{} = camera, entries) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 482: `defp new_result`

```elixir
defp new_result do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.

### line 492: `defp delete_entry`

```elixir
defp delete_entry(camera_name, entry, result) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 512: `defp update_hour_index`

```elixir
defp update_hour_index(result, camera_name, entry) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - camera/stream config или failover runtime state.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 536: `defp apply_index_changes`

```elixir
defp apply_index_changes(camera_name, result) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 571: `defp notify_deleted`

```elixir
defp notify_deleted(camera_name, result) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 585: `defp delete_adjacent_previews`

```elixir
defp delete_adjacent_previews(path) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 594: `defp record_cleanup`

```elixir
defp record_cleanup(camera_name, result) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 603: `defp record_cleanup_deletes`

```elixir
defp record_cleanup_deletes(camera_name, %{deletedSegments: deleted} = result)
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 627: `defp record_cleanup_deletes`

```elixir
defp record_cleanup_deletes(_camera_name, _result), do: :ok
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `_camera_name` - camera/stream config или failover runtime state.
- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 629: `defp cleanup_status`

```elixir
defp cleanup_status(%{errors: errors}) when is_list(errors) and errors != [], do: "partial_error"
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 632: `defp cleanup_status`

```elixir
defp cleanup_status(_result), do: "ok"
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 634: `defp cleanup_event_meta`

```elixir
defp cleanup_event_meta(result) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 652: `defp backup_archive_usage`

```elixir
defp backup_archive_usage(entries, event_state, now_unix, %Failover{} = failover) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event_state` - состояние GenServer/worker/event store.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 685: `defp failover_repair_ranges`

```elixir
defp failover_repair_ranges( event_state, %Failover{hot_buffer_enabled: true} = failover, now_unix ) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `event_state` - состояние GenServer/worker/event store.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 695: `defp failover_repair_ranges`

```elixir
defp failover_repair_ranges(event_state, _failover, now_unix), do: failover_intervals(event_state, now_unix)
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `event_state` - состояние GenServer/worker/event store.
- `_failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 698: `defp failover_intervals`

```elixir
defp failover_intervals(event_state, now_unix) when is_map(event_state) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `event_state` - состояние GenServer/worker/event store.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 732: `defp failover_intervals`

```elixir
defp failover_intervals(_event_state, _now_unix), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_event_state` - состояние GenServer/worker/event store.
- `_now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 734: `defp expand_ranges_start`

```elixir
defp expand_ranges_start(ranges, seconds) when is_integer(seconds) and seconds > 0 do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `ranges` - archive range/segment, проверяемый или копируемый repair.
- `seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 738: `defp expand_ranges_start`

```elixir
defp expand_ranges_start(ranges, _seconds), do: ranges
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `ranges` - archive range/segment, проверяемый или копируемый repair.
- `_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 740: `defp transition_point`

```elixir
defp transition_point(%{"kind" => "state_transition"} = event) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `event` - failover event/log record.

### line 750: `defp transition_point`

```elixir
defp transition_point(_event), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_event` - failover event/log record.

### line 752: `defp acknowledged_ranges`

```elixir
defp acknowledged_ranges(event_state) when is_map(event_state) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `event_state` - состояние GenServer/worker/event store.

### line 759: `defp acknowledged_ranges`

```elixir
defp acknowledged_ranges(_event_state), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_event_state` - состояние GenServer/worker/event store.

### line 761: `defp merge_numeric_ranges`

```elixir
defp merge_numeric_ranges(ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `ranges` - archive range/segment, проверяемый или копируемый repair.

### line 776: `defp interval_usage`

```elixir
defp interval_usage(intervals, entries) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `intervals` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 791: `defp entries_overlapping_ranges`

```elixir
defp entries_overlapping_ranges(entries, ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ranges` - archive range/segment, проверяемый или копируемый repair.

### line 797: `defp entries_overlapping_range`

```elixir
defp entries_overlapping_range(entries, range), do: Enum.filter(entries, &entry_overlaps_range?(&1, range))
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `range` - archive range/segment, проверяемый или копируемый repair.

### line 800: `defp entries_inside_ranges`

```elixir
defp entries_inside_ranges(entries, ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ranges` - archive range/segment, проверяемый или копируемый repair.

### line 806: `defp entry_overlaps_range`

```elixir
defp entry_overlaps_range?(entry, range), do: entry.unix < range.to and entry_end_unix(entry) > range.from
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(entry, range)` - archive range/segment, проверяемый или копируемый repair.

### line 809: `defp covered_duration_sec`

```elixir
defp covered_duration_sec(entries) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 817: `defp min_entry_unix`

```elixir
defp min_entry_unix([]), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 818: `defp min_entry_unix`

```elixir
defp min_entry_unix(entries), do: entries |> Enum.map(& &1.unix) |> Enum.min()
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 820: `defp max_entry_end_unix`

```elixir
defp max_entry_end_unix([]), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 821: `defp max_entry_end_unix`

```elixir
defp max_entry_end_unix(entries), do: entries |> Enum.map(&entry_end_unix/1) |> Enum.max()
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 823: `defp total_size`

```elixir
defp total_size(entries), do: Enum.reduce(entries, 0, &(&1.size_bytes + &2))
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 825: `defp reason_counts`

```elixir
defp reason_counts(entries) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 831: `defp safe_under_root`

```elixir
defp safe_under_root?(path, root) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(path, root) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 837: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
