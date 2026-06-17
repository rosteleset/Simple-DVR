# `SesameDvr.Retention.CatalogWarmup`

Startup warmup catalog/hour cache перед массовым запуском потоков.

- Исходник: `lib/sesame_dvr/retention/catalog_warmup.ex`
- Функций/клауза: 26

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Startup warmup catalog/hour cache перед массовым запуском потоков. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в retention/delete pipeline.

## Функции

### line 20: `def start_link`

```elixir
def start_link(opts) do
```

**Роль.** запускает GenServer/queue/worker процесс модуля.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 24: `def enabled`

```elixir
def enabled? do
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 28: `def stats`

```elixir
def stats do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- Нет явных параметров.

### line 32: `def running`

```elixir
def running? do
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 38: `def waiting_for_planner`

```elixir
def waiting_for_planner? do
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 46: `def startup_cursor`

```elixir
def startup_cursor(total, max_cameras) do
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_cameras` - имя камеры, camera config или camera-level cleanup key.

### line 71: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 86: `def handle_info`

```elixir
def handle_info(:run_rest_warmup, %{rest_pending: true} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:run_rest_warmup` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 106: `def handle_info`

```elixir
def handle_info(:run_rest_warmup, state), do: {:noreply, state}
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:run_rest_warmup` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 108: `defp warm_ready_slice`

```elixir
defp warm_ready_slice do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 183: `defp finalize_report`

```elixir
defp finalize_report(report, state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 198: `defp log_finished`

```elixir
defp log_finished(report) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 217: `defp max_concurrency`

```elixir
defp max_concurrency do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 225: `defp timeout_ms`

```elixir
defp timeout_ms do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 233: `defp planner_max_cameras_per_tick`

```elixir
defp planner_max_cameras_per_tick do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 241: `defp retention_camera_count`

```elixir
defp retention_camera_count(%{cameras: cameras}) when is_list(cameras) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 245: `defp retention_camera_count`

```elixir
defp retention_camera_count(_config), do: 0
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_config` - runtime/configuration snapshot, влияющий на retention cycle.

### line 247: `defp ready_target_cameras`

```elixir
defp ready_target_cameras(total, max_cameras)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_cameras` - имя камеры, camera config или camera-level cleanup key.

### line 252: `defp ready_target_cameras`

```elixir
defp ready_target_cameras(_total, _max_cameras), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_max_cameras` - имя камеры, camera config или camera-level cleanup key.

### line 254: `defp normalize_positive`

```elixir
defp normalize_positive(value, _default) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 255: `defp normalize_positive`

```elixir
defp normalize_positive(_value, default), do: default
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 257: `defp merge_rest_report`

```elixir
defp merge_rest_report(report, rest_report) when is_map(rest_report) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `rest_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 271: `defp sum_report_field`

```elixir
defp sum_report_field(report, rest_report, field) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `rest_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 275: `defp elapsed_millisecond_clock_ms`

```elixir
defp elapsed_millisecond_clock_ms(started_at_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `started_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 279: `defp put_stats`

```elixir
defp put_stats(stats) when is_map(stats) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `stats` - структура runtime counters/timings для Dashboard/API.

### line 283: `defp default_stats`

```elixir
defp default_stats do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- Нет явных параметров.
