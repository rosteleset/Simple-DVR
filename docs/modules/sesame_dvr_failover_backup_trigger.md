# `SesameDvr.Failover.BackupTrigger`

Автоматически включает/выключает backup stream при failover conditions.

- Исходник: `lib/sesame_dvr/failover/backup_trigger.ex`
- Функций/клауза: 70

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Автоматически включает/выключает backup stream при failover conditions. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 22: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/worker/store процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 26: `def status`

```elixir
def status(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 35: `def force_start`

```elixir
def force_start(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 39: `def force_stop`

```elixir
def force_stop(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 44: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 50: `def handle_call`

```elixir
def handle_call({:status, camera_name}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:status, camera_name}` - camera/stream config или failover runtime state.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 54: `def handle_call`

```elixir
def handle_call({:force_start, camera_name}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:force_start, camera_name}` - camera/stream config или failover runtime state.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 77: `def handle_call`

```elixir
def handle_call({:force_stop, camera_name}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:force_stop, camera_name}` - camera/stream config или failover runtime state.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 101: `def handle_info`

```elixir
def handle_info(:tick, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `:tick` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 120: `defp poll_backup_streams`

```elixir
defp poll_backup_streams(config, state, now_ms) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `state` - состояние GenServer/worker/event store.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 143: `defp schedule`

```elixir
defp schedule(delay_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 147: `defp backup_failover_stream`

```elixir
defp backup_failover_stream?(%Camera{failover: %Failover{mode: "backup"}}), do: true
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `?(%Camera{failover: %Failover{mode: "backup"}})` - camera/stream config или failover runtime state.

### line 148: `defp backup_failover_stream`

```elixir
defp backup_failover_stream?(_camera), do: false
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `?(_camera)` - camera/stream config или failover runtime state.

### line 150: `defp probe_backup_stream`

```elixir
defp probe_backup_stream(%Camera{failover: %Failover{} = failover} = camera, entry, now_ms) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 165: `defp probe_due`

```elixir
defp probe_due?(%{nextProbeAtMs: next_probe_at_ms}, now_ms)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(%{nextProbeAtMs: next_probe_at_ms}, now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 170: `defp probe_due`

```elixir
defp probe_due?(_entry, _now_ms), do: true
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(_entry, _now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 172: `defp schedule_next_probe`

```elixir
defp schedule_next_probe(entry, camera, failover, now_ms, probe_sequence) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - camera/stream config или failover runtime state.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `probe_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 181: `defp standby_entry`

```elixir
defp standby_entry(now_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 198: `defp probe_peer_health`

```elixir
defp probe_peer_health(peer_url, failover) do
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer_url` - peer DVR URL/config или нормализованный endpoint.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 208: `defp probe_peer_health_http`

```elixir
defp probe_peer_health_http(peer_url, failover) do
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer_url` - peer DVR URL/config или нормализованный endpoint.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 237: `defp normalize_probe_result`

```elixir
defp normalize_probe_result({:ok, health}) when is_map(health), do: {:ok, health}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:ok, health}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 238: `defp normalize_probe_result`

```elixir
defp normalize_probe_result({:error, reason}), do: {:error, reason}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 239: `defp normalize_probe_result`

```elixir
defp normalize_probe_result(other), do: {:error, other}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 241: `defp healthy_peer`

```elixir
defp healthy_peer?(health, %Failover{} = failover) do
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `?(health, %Failover{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 260: `defp health_value`

```elixir
defp health_value(%{} = health, string_key, atom_key) do
```

**Роль.** сравнивает health/archive/runtime состояние peer/local.

**Параметры.**

- `health` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `string_key` - ключ или идентификатор failover сущности.
- `atom_key` - ключ или идентификатор failover сущности.

### line 264: `defp fresh_segment`

```elixir
defp fresh_segment?(age_sec, %Failover{} = failover) when is_number(age_sec) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(age_sec, %Failover{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 268: `defp fresh_segment`

```elixir
defp fresh_segment?(_age_sec, _failover), do: false
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(_age_sec, _failover)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 270: `defp recent_health_update`

```elixir
defp recent_health_update?(updated_at, %Failover{} = failover) when is_integer(updated_at) do
```

**Роль.** сравнивает health/archive/runtime состояние peer/local.

**Параметры.**

- `?(updated_at, %Failover{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 274: `defp recent_health_update`

```elixir
defp recent_health_update?(_updated_at, _failover), do: false
```

**Роль.** сравнивает health/archive/runtime состояние peer/local.

**Параметры.**

- `?(_updated_at, _failover)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 276: `defp update_counters`

```elixir
defp update_counters(entry, {:ok, _health}) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:ok, _health}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 282: `defp update_counters`

```elixir
defp update_counters(entry, {:error, _reason}) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:error, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 288: `defp transition`

```elixir
defp transition(entry, camera, failover, now_ms, {:error, _reason}) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - camera/stream config или failover runtime state.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:error, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 310: `defp transition`

```elixir
defp transition(entry, camera, failover, now_ms, {:ok, _health}) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - camera/stream config или failover runtime state.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:ok, _health}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 331: `defp active_state`

```elixir
defp active_state?(state), do:
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(state)` - состояние GenServer/worker/event store.

### line 339: `defp start_cooldown_elapsed`

```elixir
defp start_cooldown_elapsed?(entry, failover, now_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(entry, failover, now_ms) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 346: `defp stop_delay_elapsed`

```elixir
defp stop_delay_elapsed?(entry, failover, now_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(entry, failover, now_ms) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 359: `defp start_backup_recording`

```elixir
defp start_backup_recording(%Camera{} = camera, failover, entry, now_ms) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 397: `defp maybe_runtime_start`

```elixir
defp maybe_runtime_start(_camera, true), do: :ok
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_camera` - camera/stream config или failover runtime state.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 398: `defp maybe_runtime_start`

```elixir
defp maybe_runtime_start(camera, false), do: runtime_start(camera)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 400: `defp stop_backup_recording`

```elixir
defp stop_backup_recording( %Camera{} = camera, %Failover{hot_buffer_enabled: true} = failover, entry, now_ms ) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 424: `defp stop_backup_recording`

```elixir
defp stop_backup_recording(%Camera{} = camera, _failover, entry, now_ms) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `_failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 441: `defp ensure_hot_buffer_standby`

```elixir
defp ensure_hot_buffer_standby( entry, %Camera{} = camera, %Failover{hot_buffer_enabled: true} = failover, now_ms )
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - camera/stream config или failover runtime state.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 451: `defp ensure_hot_buffer_standby`

```elixir
defp ensure_hot_buffer_standby(entry, _camera, _failover, _now_ms), do: entry
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera` - camera/stream config или failover runtime state.
- `_failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 453: `defp ensure_hot_buffer_recording`

```elixir
defp ensure_hot_buffer_recording(entry, %Camera{} = camera, %Failover{} = failover, _now_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - camera/stream config или failover runtime state.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 502: `defp transition_state`

```elixir
defp transition_state(entry, same_state, _camera, _now_ms) when entry.state == same_state do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `same_state` - состояние GenServer/worker/event store.
- `_camera` - camera/stream config или failover runtime state.
- `_now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 506: `defp transition_state`

```elixir
defp transition_state(entry, next_state, camera, now_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `next_state` - состояние GenServer/worker/event store.
- `camera` - camera/stream config или failover runtime state.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 526: `defp stop_license_blocked_backups`

```elixir
defp stop_license_blocked_backups(streams, cameras, now_ms, reason) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `streams` - camera/stream config или failover runtime state.
- `cameras` - camera/stream config или failover runtime state.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 537: `defp license_blocked_entry`

```elixir
defp license_blocked_entry(%Camera{} = camera, entry, now_ms, reason) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 564: `defp health_for_status`

```elixir
defp health_for_status({:ok, health}), do: health
```

**Роль.** сравнивает health/archive/runtime состояние peer/local.

**Параметры.**

- `{:ok, health}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 565: `defp health_for_status`

```elixir
defp health_for_status({:error, _reason}), do: nil
```

**Роль.** сравнивает health/archive/runtime состояние peer/local.

**Параметры.**

- `{:error, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 567: `defp error_for_status`

```elixir
defp error_for_status({:ok, _health}), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:ok, _health}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 568: `defp error_for_status`

```elixir
defp error_for_status({:error, reason}), do: error_summary(reason)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 570: `defp error_summary`

```elixir
defp error_summary(reason) when is_binary(reason), do: reason
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 571: `defp error_summary`

```elixir
defp error_summary(reason), do: inspect(reason)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 573: `defp response_error`

```elixir
defp response_error(body) when is_binary(body) and byte_size(body) > 0 do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 577: `defp response_error`

```elixir
defp response_error(_body), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 579: `defp ensure_http_started`

```elixir
defp ensure_http_started do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.

### line 588: `defp prune_removed_streams`

```elixir
defp prune_removed_streams(streams, cameras) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `streams` - camera/stream config или failover runtime state.
- `cameras` - camera/stream config или failover runtime state.

### line 593: `defp earliest_probe_at`

```elixir
defp earliest_probe_at(nil, next_probe_at_ms), do: next_probe_at_ms
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `next_probe_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 594: `defp earliest_probe_at`

```elixir
defp earliest_probe_at(next_probe_at_ms, nil), do: next_probe_at_ms
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `next_probe_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 595: `defp earliest_probe_at`

```elixir
defp earliest_probe_at(left, right), do: min(left, right)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 597: `defp next_delay_ms`

```elixir
defp next_delay_ms(nil, _now_ms), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 599: `defp next_delay_ms`

```elixir
defp next_delay_ms(next_probe_at_ms, now_ms) when is_integer(next_probe_at_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `next_probe_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 603: `defp poll_interval_ms`

```elixir
defp poll_interval_ms(%Failover{poll_interval_sec: seconds}) when is_integer(seconds) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%Failover{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 607: `defp poll_interval_ms`

```elixir
defp poll_interval_ms(_failover), do: @default_poll_ms
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 609: `defp poll_jitter_ms`

```elixir
defp poll_jitter_ms(%Camera{} = camera, %Failover{} = failover, probe_sequence) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `probe_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 620: `defp max_poll_jitter_ms`

```elixir
defp max_poll_jitter_ms(interval_ms) when is_integer(interval_ms) and interval_ms > 0 do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 624: `defp max_poll_jitter_ms`

```elixir
defp max_poll_jitter_ms(_interval_ms), do: 0
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 626: `defp runtime_start`

```elixir
defp runtime_start(%Camera{} = camera) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.

### line 633: `defp runtime_stop`

```elixir
defp runtime_stop(camera_name) when is_binary(camera_name) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
