# `SesameDvr.Previews.Scheduler`

Планирует генерацию preview JPEG/MP4 по камерам.

- Исходник: `lib/sesame_dvr/previews/scheduler.ex`
- Функций/клауза: 30

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Планирует генерацию preview JPEG/MP4 по камерам. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в preview/timelapse pipeline.

## Функции

### line 17: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/worker/limiter процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с preview/timelapse/runtime flags.

### line 22: `def init`

```elixir
def init(state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `state` - состояние GenServer/cache/limiter процесса.

### line 42: `def handle_info`

```elixir
def handle_info(:tick, %{running?: true} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `:tick` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/limiter процесса.

### line 52: `def handle_info`

```elixir
def handle_info(:tick, state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `:tick` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/limiter процесса.

### line 114: `def handle_info`

```elixir
def handle_info({:preview_scan_done, ref, result}, %{current_ref: ref} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `{:preview_scan_done, ref, result}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/limiter процесса.

### line 138: `def handle_info`

```elixir
def handle_info({:preview_scan_done, _ref, _latest_done}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `{:preview_scan_done, _ref, _latest_done}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/limiter процесса.

### line 143: `def handle_info`

```elixir
def handle_info( {:DOWN, monitor_ref, :process, _pid, reason}, %{monitor_ref: monitor_ref} = state ) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `{:DOWN, monitor_ref, :process, _pid, reason}` - ключ или идентификатор cache/job/chunk записи.
- `state` - состояние GenServer/cache/limiter процесса.

### line 161: `def handle_info`

```elixir
def handle_info({:DOWN, _monitor_ref, :process, _pid, _reason}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `{:DOWN, _monitor_ref, :process, _pid, _reason}` - ключ или идентификатор cache/job/chunk записи.
- `state` - состояние GenServer/cache/limiter процесса.

### line 165: `defp run_scan`

```elixir
defp run_scan(config, latest_seen, last_attempted_at_ms, camera_cursor) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `latest_seen` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last_attempted_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_cursor` - имя камеры или camera-level preview/timelapse config.

### line 208: `defp preview_candidates`

```elixir
defp preview_candidates( %{storage: %SesameDvr.Config.Storage{}, cameras: cameras} = config, latest_seen, last_attempted_at_ms, now_ms, min_interval_ms, camera_cursor ) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `latest_seen` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last_attempted_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_cursor` - имя камеры или camera-level preview/timelapse config.

### line 227: `defp preview_candidates`

```elixir
defp preview_candidates( %{cameras: cameras}, latest_seen, last_attempted_at_ms, now_ms, min_interval_ms, camera_cursor ) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `latest_seen` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last_attempted_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_cursor` - имя камеры или camera-level preview/timelapse config.

### line 245: `defp preview_candidates_from_segment_index`

```elixir
defp preview_candidates_from_segment_index( cameras, latest_seen, last_attempted_at_ms, now_ms, min_interval_ms, camera_cursor ) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `cameras` - имя камеры или camera-level preview/timelapse config.
- `latest_seen` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last_attempted_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_cursor` - имя камеры или camera-level preview/timelapse config.

### line 264: `defp preview_candidates_from_hot_segment_index`

```elixir
defp preview_candidates_from_hot_segment_index( cameras, latest_seen, last_attempted_at_ms, now_ms, min_interval_ms, camera_cursor ) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `cameras` - имя камеры или camera-level preview/timelapse config.
- `latest_seen` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last_attempted_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_cursor` - имя камеры или camera-level preview/timelapse config.

### line 283: `defp preview_candidates_from_latest`

```elixir
defp preview_candidates_from_latest( cameras, latest_seen, last_attempted_at_ms, now_ms, min_interval_ms, camera_cursor, latest_preview_entry ) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `cameras` - имя камеры или camera-level preview/timelapse config.
- `latest_seen` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last_attempted_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_cursor` - имя камеры или camera-level preview/timelapse config.
- `latest_preview_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 335: `defp rotate_cameras`

```elixir
defp rotate_cameras([], _cursor), do: []
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 337: `defp rotate_cameras`

```elixir
defp rotate_cameras(cameras, cursor) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `cameras` - имя камеры или camera-level preview/timelapse config.
- `cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 343: `defp normalize_camera_cursor`

```elixir
defp normalize_camera_cursor(_cursor, total) when total <= 0, do: 0
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - временной диапазон preview/timelapse.

### line 345: `defp normalize_camera_cursor`

```elixir
defp normalize_camera_cursor(cursor, total) when is_integer(cursor) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - временной диапазон preview/timelapse.

### line 351: `defp normalize_camera_cursor`

```elixir
defp normalize_camera_cursor(_cursor, _total), do: 0
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - временной диапазон preview/timelapse.

### line 353: `defp segment_index_latest_preview_entry`

```elixir
defp segment_index_latest_preview_entry(camera_name) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.

### line 368: `defp segment_index_hot_preview_entry`

```elixir
defp segment_index_hot_preview_entry(camera_name) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.

### line 383: `defp runtime_preview_cameras`

```elixir
defp runtime_preview_cameras(_config, cameras) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `_config` - конфигурация камеры или timelapse/preview workflow.
- `cameras` - имя камеры или camera-level preview/timelapse config.

### line 396: `defp max_candidates_per_scan`

```elixir
defp max_candidates_per_scan do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- Нет явных параметров.

### line 402: `defp normalize_max_candidates_per_scan`

```elixir
defp normalize_max_candidates_per_scan(value) when is_integer(value), do: max(value, 1)
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 403: `defp normalize_max_candidates_per_scan`

```elixir
defp normalize_max_candidates_per_scan(_value), do: @default_max_candidates_per_scan
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 405: `defp throttled`

```elixir
defp throttled?(nil, _now_ms, _min_interval_ms), do: false
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `?(nil, _now_ms, _min_interval_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 406: `defp throttled`

```elixir
defp throttled?(_last_attempted_at_ms, _now_ms, 0), do: false
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `?(_last_attempted_at_ms, _now_ms, 0)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 408: `defp throttled`

```elixir
defp throttled?(last_attempted_at_ms, now_ms, min_interval_ms) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `?(last_attempted_at_ms, now_ms, min_interval_ms) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 412: `defp prune_latest_seen`

```elixir
defp prune_latest_seen(latest_seen, cameras) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `latest_seen` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cameras` - имя камеры или camera-level preview/timelapse config.

### line 420: `defp schedule_tick`

```elixir
defp schedule_tick(interval_ms) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
