# `SesameDvr.Retention.Scheduler`

Периодический planner retention cycle, pause/resume/drain для updates и runtime timing.

- Исходник: `lib/sesame_dvr/retention/scheduler.ex`
- Функций/клауза: 169

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Периодический planner retention cycle, pause/resume/drain для updates и runtime timing. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в retention/delete pipeline.

## Функции

### line 49: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/queue/worker процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 53: `def metrics`

```elixir
def metrics(timeout \\ 50) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 59: `def update_runtime`

```elixir
def update_runtime(updates, timeout \\ 2_000) when is_map(updates) do
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 65: `def request_orphan_cleanup`

```elixir
def request_orphan_cleanup(timeout \\ 2_000) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 72: `def init`

```elixir
def init(_state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 104: `def handle_call`

```elixir
def handle_call(:metrics, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:metrics` - структура runtime counters/timings для Dashboard/API.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 108: `def handle_call`

```elixir
def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:update_runtime, updates}` - timestamp/deadline/cutoff для retention или TTL логики.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 120: `def handle_call`

```elixir
def handle_call(:request_orphan_cleanup, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:request_orphan_cleanup` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 130: `def handle_info`

```elixir
def handle_info(:tick, %{running_ref: ref} = state) when is_reference(ref) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:tick` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 134: `def handle_info`

```elixir
def handle_info(:tick, %{enabled: false} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:tick` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 138: `def handle_info`

```elixir
def handle_info(:tick, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:tick` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 179: `def handle_info`

```elixir
def handle_info({ref, {:ok, next_delay_ms, next_state, metrics}}, %{running_ref: ref} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{ref, {:ok, next_delay_ms, next_state, metrics}}` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 200: `def handle_info`

```elixir
def handle_info({ref, {:ok, _next_delay_ms, _next_state, _metrics}}, state)
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{ref, {:ok, _next_delay_ms, _next_state, _metrics}}` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 205: `def handle_info`

```elixir
def handle_info({:DOWN, ref, :process, _pid, reason}, %{running_ref: ref} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:DOWN, ref, :process, _pid, reason}` - причина pause/failure/retry или ошибка операции.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 225: `def handle_info`

```elixir
def handle_info({:DOWN, ref, :process, _pid, _reason}, state) when is_reference(ref) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:DOWN, ref, :process, _pid, _reason}` - причина pause/failure/retry или ошибка операции.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 230: `def handle_info`

```elixir
def handle_info({[:alias | _ref], :dropped}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{[:alias | _ref], :dropped}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 234: `def handle_info`

```elixir
def handle_info(_message, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `_message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 238: `defp current_metrics`

```elixir
defp current_metrics(%{running_ref: ref} = state) when is_reference(ref) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 254: `defp current_metrics`

```elixir
defp current_metrics(state) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 260: `defp apply_enabled_change`

```elixir
defp apply_enabled_change(state, false) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 264: `defp apply_enabled_change`

```elixir
defp apply_enabled_change(%{enabled: true, running_ref: ref} = state, true)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 268: `defp apply_enabled_change`

```elixir
defp apply_enabled_change(%{enabled: true} = state, true) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 276: `defp schedule_requested_orphan_cleanup`

```elixir
defp schedule_requested_orphan_cleanup(%{enabled: false} = state), do: state
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 278: `defp schedule_requested_orphan_cleanup`

```elixir
defp schedule_requested_orphan_cleanup(%{running_ref: ref} = state) when is_reference(ref), do: state
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 281: `defp schedule_requested_orphan_cleanup`

```elixir
defp schedule_requested_orphan_cleanup(state), do: schedule_tick_ms(state, 0)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 283: `defp runtime_enabled_metrics`

```elixir
defp runtime_enabled_metrics(state, true) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 293: `defp runtime_enabled_metrics`

```elixir
defp runtime_enabled_metrics(state, false) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 299: `defp put_disabled_metrics`

```elixir
defp put_disabled_metrics(state) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 303: `defp start_tick_task`

```elixir
defp start_tick_task(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 314: `defp run_tick`

```elixir
defp run_tick(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 348: `defp run_cleanup_tick`

```elixir
defp run_cleanup_tick( latest_config, config_source, config_ms, now_ms, state, started_at, start_gap_ms, finish_gap_ms ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `latest_config` - runtime/configuration snapshot, влияющий на retention cycle.
- `config_source` - runtime/configuration snapshot, влияющий на retention cycle.
- `config_ms` - runtime/configuration snapshot, влияющий на retention cycle.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `started_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_gap_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `finish_gap_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 475: `defp backlog_pause_tick`

```elixir
defp backlog_pause_tick( latest_config, config_source, config_ms, state, started_at, start_gap_ms, finish_gap_ms, delete_queue_stats ) do
```

**Роль.** управляет временной остановкой planner/delete/index pipeline.

**Параметры.**

- `latest_config` - runtime/configuration snapshot, влияющий на retention cycle.
- `config_source` - runtime/configuration snapshot, влияющий на retention cycle.
- `config_ms` - runtime/configuration snapshot, влияющий на retention cycle.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `started_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_gap_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `finish_gap_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `delete_queue_stats` - очередь или batch элементов, обрабатываемых вместе.

### line 545: `defp mark_backlog_pause_log`

```elixir
defp mark_backlog_pause_log(state, now_mono) do
```

**Роль.** управляет временной остановкой planner/delete/index pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `now_mono` - timestamp/deadline/cutoff для retention или TTL логики.

### line 567: `defp load_latest_config`

```elixir
defp load_latest_config do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 587: `defp tick_config`

```elixir
defp tick_config(%{orphan_cleanup_requested: true}) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 591: `defp tick_config`

```elixir
defp tick_config(%{retention_cursor: cursor}) when is_integer(cursor) and cursor > 0 do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 595: `defp tick_config`

```elixir
defp tick_config(%{retention_cursor_wrap_to: cursor}) when is_integer(cursor) and cursor > 0 do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 599: `defp tick_config`

```elixir
defp tick_config(_state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 603: `defp timed`

```elixir
defp timed(fun) when is_function(fun, 0) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 609: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_at) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `started_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 613: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_at, finished_at) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `started_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `finished_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 619: `defp monotonic_gap_ms`

```elixir
defp monotonic_gap_ms(nil, _now), do: nil
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now` - timestamp/deadline/cutoff для retention или TTL логики.

### line 621: `defp monotonic_gap_ms`

```elixir
defp monotonic_gap_ms(previous, now) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - timestamp/deadline/cutoff для retention или TTL логики.

### line 627: `defp log_retention_tick`

```elixir
defp log_retention_tick( config, orphan_report, archive_report, preview_report, timelapse_report, timings ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `orphan_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `archive_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timelapse_report` - timestamp/deadline/cutoff для retention или TTL логики.
- `timings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 669: `defp common_tick_fields`

```elixir
defp common_tick_fields(config, timings) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `timings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 688: `defp compact_tick_fields`

```elixir
defp compact_tick_fields(config, timings, reports) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `timings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 711: `defp detailed_report_fields`

```elixir
defp detailed_report_fields(reports) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 715: `defp retention_tick_anomaly`

```elixir
defp retention_tick_anomaly?(reports, timings) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(reports, timings) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 719: `defp retention_tick_anomaly_reasons`

```elixir
defp retention_tick_anomaly_reasons(reports, timings) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `reports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 733: `defp maybe_log_reason`

```elixir
defp maybe_log_reason(reasons, reason, true), do: [reason | reasons]
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.
- `reason` - причина pause/failure/retry или ошибка операции.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 734: `defp maybe_log_reason`

```elixir
defp maybe_log_reason(reasons, _reason, _false), do: reasons
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.
- `_reason` - причина pause/failure/retry или ошибка операции.
- `_false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 736: `defp report_sum`

```elixir
defp report_sum(reports, key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 742: `defp report_any`

```elixir
defp report_any?(reports, key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(reports, key) do` - ключ или идентификатор cleanup/index/delete сущности.

### line 746: `defp report_skip_anomaly_count`

```elixir
defp report_skip_anomaly_count(reports) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 750: `defp report_skip_anomaly`

```elixir
defp report_skip_anomaly?(report) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(report) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 755: `defp benign_cleanup_skip_reason`

```elixir
defp benign_cleanup_skip_reason?(reason) when reason in ["not_requested", "interval"], do: true
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(reason)` - причина pause/failure/retry или ошибка операции.

### line 756: `defp benign_cleanup_skip_reason`

```elixir
defp benign_cleanup_skip_reason?(:not_requested), do: true
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(:not_requested)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 757: `defp benign_cleanup_skip_reason`

```elixir
defp benign_cleanup_skip_reason?(:interval), do: true
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(:interval)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 758: `defp benign_cleanup_skip_reason`

```elixir
defp benign_cleanup_skip_reason?(_reason), do: false
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_reason)` - причина pause/failure/retry или ошибка операции.

### line 760: `defp report_error_count`

```elixir
defp report_error_count(reports) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 775: `defp report_error_sum`

```elixir
defp report_error_sum(report, keys) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `keys` - ключ или идентификатор cleanup/index/delete сущности.

### line 781: `defp positive_integer`

```elixir
defp positive_integer(value) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 782: `defp positive_integer`

```elixir
defp positive_integer(_value), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 784: `defp truthy`

```elixir
defp truthy?(true), do: true
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(true)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 785: `defp truthy`

```elixir
defp truthy?(value) when is_integer(value), do: value > 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 786: `defp truthy`

```elixir
defp truthy?(value) when is_binary(value), do: value != ""
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 787: `defp truthy`

```elixir
defp truthy?(_value), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 789: `defp integer_over`

```elixir
defp integer_over?(value, threshold) when is_integer(value), do: value >= threshold
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(value, threshold)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 790: `defp integer_over`

```elixir
defp integer_over?(_value, _threshold), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_value, _threshold)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 792: `defp retention_metrics`

```elixir
defp retention_metrics( config, orphan_report, archive_report, preview_report, timelapse_report, timings ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `orphan_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `archive_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timelapse_report` - timestamp/deadline/cutoff для retention или TTL логики.
- `timings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 823: `defp report_metrics`

```elixir
defp report_metrics(report) when is_map(report) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 885: `defp report_metrics`

```elixir
defp report_metrics(_report), do: %{}
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 887: `defp report_fields`

```elixir
defp report_fields(prefix, report) when is_map(report) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 976: `defp report_fields`

```elixir
defp report_fields(_prefix, _report), do: []
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 978: `defp field`

```elixir
defp field(key, value), do: [" ", Atom.to_string(key), "=", format_value(value)]
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 980: `defp format_value`

```elixir
defp format_value(value) when is_atom(value), do: Atom.to_string(value)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 981: `defp format_value`

```elixir
defp format_value(value) when is_integer(value), do: Integer.to_string(value)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 982: `defp format_value`

```elixir
defp format_value(value) when is_float(value), do: :erlang.float_to_binary(value, decimals: 3)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 983: `defp format_value`

```elixir
defp format_value(value), do: inspect(value)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 985: `defp next_schedule`

```elixir
defp next_schedule(config, archive_report, state, total_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `archive_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `total_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1026: `defp maybe_schedule_orphan_catchup`

```elixir
defp maybe_schedule_orphan_catchup(orphan_report, next_delay_ms, next_state, reason, total_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `orphan_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `next_delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `next_state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `reason` - причина pause/failure/retry или ошибка операции.
- `total_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1043: `defp append_reason`

```elixir
defp append_reason("normal", reason), do: reason
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `"normal"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 1045: `defp append_reason`

```elixir
defp append_reason(value, reason) when is_binary(value) and is_binary(reason) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 1053: `defp append_reason`

```elixir
defp append_reason(_value, reason), do: reason
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 1055: `defp maybe_apply_startup_cursor_wrap`

```elixir
defp maybe_apply_startup_cursor_wrap( %{camera_cursor: cursor, next_camera_cursor: next_cursor, total_cameras: total} = report, %{retention_cursor_wrap_to: wrap_to} )
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1077: `defp maybe_apply_startup_cursor_wrap`

```elixir
defp maybe_apply_startup_cursor_wrap(report, _state), do: report
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1079: `defp reset_retention_cursor`

```elixir
defp reset_retention_cursor(state) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1085: `defp catchup_schedule_delay_ms`

```elixir
defp catchup_schedule_delay_ms(delay_ms, total_ms, reasons) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reasons` - причина pause/failure/retry или ошибка операции.

### line 1097: `defp catchup_reasons`

```elixir
defp catchup_reasons(report, total_ms, interval_ms) when is_map(report) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1112: `defp catchup_reasons`

```elixir
defp catchup_reasons(_report, total_ms, interval_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1118: `defp maybe_reason`

```elixir
defp maybe_reason(reasons, reason, true), do: [reason | reasons]
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.
- `reason` - причина pause/failure/retry или ошибка операции.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1119: `defp maybe_reason`

```elixir
defp maybe_reason(reasons, _reason, _condition), do: reasons
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.
- `_reason` - причина pause/failure/retry или ошибка операции.
- `_condition` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1121: `defp cursor_incomplete`

```elixir
defp cursor_incomplete?(report) when is_map(report), do: Map.get(report, :cursor_complete, 1) != 1
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(report)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1124: `defp cursor_incomplete`

```elixir
defp cursor_incomplete?(_report), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_report)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1126: `defp format_reasons`

```elixir
defp format_reasons([]), do: "normal"
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1127: `defp format_reasons`

```elixir
defp format_reasons(reasons), do: reasons |> Enum.map(&Atom.to_string/1) |> Enum.join(",")
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.

### line 1129: `defp cleanup_opts`

```elixir
defp cleanup_opts(config, state) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1142: `defp cleanup_cursor`

```elixir
defp cleanup_cursor(config, %{retention_cursor: @startup_random_cursor} = state, max_cameras) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `max_cameras` - имя камеры, camera config или camera-level cleanup key.

### line 1147: `defp cleanup_cursor`

```elixir
defp cleanup_cursor( config, %{retention_cursor: {@startup_random_cursor, cursor}} = state, max_cameras ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `max_cameras` - имя камеры, camera config или camera-level cleanup key.

### line 1160: `defp cleanup_cursor`

```elixir
defp cleanup_cursor(_config, state, _max_cameras) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_config` - runtime/configuration snapshot, влияющий на retention cycle.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_max_cameras` - имя камеры, camera config или camera-level cleanup key.

### line 1168: `defp put_startup_cursor`

```elixir
defp put_startup_cursor(state, cursor) when is_integer(cursor) and cursor > 0 do
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1174: `defp put_startup_cursor`

```elixir
defp put_startup_cursor(state, _cursor), do: reset_retention_cursor(state)
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1176: `defp normalize_start_cursor`

```elixir
defp normalize_start_cursor(cursor, total)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1183: `defp normalize_start_cursor`

```elixir
defp normalize_start_cursor(_cursor, _total), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1185: `defp maybe_disable_random_start`

```elixir
defp maybe_disable_random_start(cursor, total, max_cameras)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_cameras` - имя камеры, camera config или camera-level cleanup key.

### line 1190: `defp maybe_disable_random_start`

```elixir
defp maybe_disable_random_start(_cursor, _total, _max_cameras), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_max_cameras` - имя камеры, camera config или camera-level cleanup key.

### line 1192: `defp max_cameras_for_cursor`

```elixir
defp max_cameras_for_cursor(cursor, max_cameras, %{retention_cursor_wrap_to: wrap_to})
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_cameras` - имя камеры, camera config или camera-level cleanup key.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1198: `defp max_cameras_for_cursor`

```elixir
defp max_cameras_for_cursor(_cursor, max_cameras, _state), do: max_cameras
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_cameras` - имя камеры, camera config или camera-level cleanup key.
- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1200: `defp retention_camera_count`

```elixir
defp retention_camera_count(%Config{cameras: cameras}) when is_list(cameras) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%Config{}` - runtime/configuration snapshot, влияющий на retention cycle.

### line 1204: `defp retention_camera_count`

```elixir
defp retention_camera_count(_config), do: 0
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_config` - runtime/configuration snapshot, влияющий на retention cycle.

### line 1206: `defp prioritize_archive_catalog_flush`

```elixir
defp prioritize_archive_catalog_flush(config, cleanup_opts, archive_report) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `cleanup_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `archive_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1216: `defp archive_catalog_priority_cameras`

```elixir
defp archive_catalog_priority_cameras(%Config{cameras: cameras}, cleanup_opts)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%Config{}` - runtime/configuration snapshot, влияющий на retention cycle.
- `cleanup_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1228: `defp archive_catalog_priority_cameras`

```elixir
defp archive_catalog_priority_cameras(_config, _cleanup_opts), do: []
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_config` - runtime/configuration snapshot, влияющий на retention cycle.
- `_cleanup_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1230: `defp normalize_priority_cursor`

```elixir
defp normalize_priority_cursor(cursor, total) when is_integer(cursor) and cursor >= 0 do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1234: `defp normalize_priority_cursor`

```elixir
defp normalize_priority_cursor(_cursor, _total), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1236: `defp normalize_priority_max_cameras`

```elixir
defp normalize_priority_max_cameras(nil, total), do: max(total, 1)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1238: `defp normalize_priority_max_cameras`

```elixir
defp normalize_priority_max_cameras(max_cameras, _total)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `max_cameras` - имя камеры, camera config или camera-level cleanup key.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1243: `defp normalize_priority_max_cameras`

```elixir
defp normalize_priority_max_cameras(_max_cameras, total), do: max(total, 1)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_max_cameras` - имя камеры, camera config или camera-level cleanup key.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1245: `defp timelapse_cleanup_opts`

```elixir
defp timelapse_cleanup_opts(opts) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1252: `defp skipped_orphan_report`

```elixir
defp skipped_orphan_report(%Config{} = config, reason) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 1278: `defp skipped_archive_report`

```elixir
defp skipped_archive_report(%Config{} = config, cleanup_opts, reason) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `cleanup_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 1313: `defp timelapse_max_hours_per_volume`

```elixir
defp timelapse_max_hours_per_volume do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 1323: `defp timelapse_cleanup_due`

```elixir
defp timelapse_cleanup_due?(state, now_mono) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(state, now_mono) do` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1338: `defp timelapse_cleanup_interval_ms`

```elixir
defp timelapse_cleanup_interval_ms do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- Нет явных параметров.

### line 1348: `defp skipped_timelapse_report`

```elixir
defp skipped_timelapse_report(%Config{} = config, reason) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 1376: `defp maybe_put_last_timelapse_cleanup_mono`

```elixir
defp maybe_put_last_timelapse_cleanup_mono(state, value) when is_integer(value) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1380: `defp maybe_put_last_timelapse_cleanup_mono`

```elixir
defp maybe_put_last_timelapse_cleanup_mono(state, _value), do: state
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1382: `defp catchup_delay_ms`

```elixir
defp catchup_delay_ms(reasons) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.

### line 1396: `defp cursor_catchup_delay_ms`

```elixir
defp cursor_catchup_delay_ms(reasons) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.

### line 1423: `def cursor_catchup_delay_ms_for_test`

```elixir
def cursor_catchup_delay_ms_for_test(reasons), do: cursor_catchup_delay_ms(reasons)
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.

### line 1425: `def catchup_schedule_delay_ms_for_test`

```elixir
def catchup_schedule_delay_ms_for_test(delay_ms, total_ms, reasons), do: catchup_schedule_delay_ms(delay_ms, total_ms, reasons)
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reasons` - причина pause/failure/retry или ошибка операции.

### line 1428: `def delete_backlog_pressure_from_stats_for_test`

```elixir
def delete_backlog_pressure_from_stats_for_test(stats), do: delete_backlog_pressure_from_stats?(stats, %{})
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `stats` - структура runtime counters/timings для Dashboard/API.

### line 1431: `def delete_backlog_pressure_from_stats_for_test`

```elixir
def delete_backlog_pressure_from_stats_for_test(stats, last_metrics), do: delete_backlog_pressure_from_stats?(stats, %{last_metrics: last_metrics})
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `stats` - структура runtime counters/timings для Dashboard/API.
- `last_metrics` - структура runtime counters/timings для Dashboard/API.

### line 1434: `def startup_delay_ms_for_test`

```elixir
def startup_delay_ms_for_test, do: startup_delay_ms()
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- Нет явных параметров.

### line 1436: `def timelapse_cleanup_due_for_test`

```elixir
def timelapse_cleanup_due_for_test(state, now_mono), do: timelapse_cleanup_due?(state, now_mono)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `now_mono` - timestamp/deadline/cutoff для retention или TTL логики.

### line 1439: `def timelapse_cleanup_interval_ms_for_test`

```elixir
def timelapse_cleanup_interval_ms_for_test, do: timelapse_cleanup_interval_ms()
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- Нет явных параметров.

### line 1441: `def archive_catalog_priority_camera_names_for_test`

```elixir
def archive_catalog_priority_camera_names_for_test(config, cleanup_opts) do
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `cleanup_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1448: `defp delete_backlog_pressure`

```elixir
defp delete_backlog_pressure? do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1455: `defp delete_backlog_status`

```elixir
defp delete_backlog_status(timeout, state) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1465: `defp delete_backlog_pressure_from_stats`

```elixir
defp delete_backlog_pressure_from_stats?(%{pending: value}, state)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(%{pending: value}, state)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1488: `defp delete_backlog_pressure_from_stats`

```elixir
defp delete_backlog_pressure_from_stats?(%{error: _reason}, state), do: delete_backlog_hysteresis_active?(state)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(%{error: _reason}, state)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1491: `defp delete_backlog_pressure_from_stats`

```elixir
defp delete_backlog_pressure_from_stats?(_stats, _state), do: false
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_stats, _state)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1493: `defp delete_backlog_hysteresis_active`

```elixir
defp delete_backlog_hysteresis_active?(%{last_metrics: metrics}) when is_map(metrics) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(%{last_metrics: metrics})` - структура runtime counters/timings для Dashboard/API.

### line 1498: `defp delete_backlog_hysteresis_active`

```elixir
defp delete_backlog_hysteresis_active?(metrics) when is_map(metrics) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(metrics)` - структура runtime counters/timings для Dashboard/API.

### line 1503: `defp delete_backlog_hysteresis_active`

```elixir
defp delete_backlog_hysteresis_active?(_state), do: false
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_state)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1505: `defp delete_backlog_metric`

```elixir
defp delete_backlog_metric?("delete_backlog"), do: true
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?("delete_backlog")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1507: `defp delete_backlog_metric`

```elixir
defp delete_backlog_metric?(value) when is_binary(value) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1513: `defp delete_backlog_metric`

```elixir
defp delete_backlog_metric?(_value), do: false
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1515: `defp delete_backlog_pause_pending`

```elixir
defp delete_backlog_pause_pending do
```

**Роль.** управляет временной остановкой planner/delete/index pipeline.

**Параметры.**

- Нет явных параметров.

### line 1525: `defp delete_backlog_resume_pending`

```elixir
defp delete_backlog_resume_pending do
```

**Роль.** управляет временной остановкой planner/delete/index pipeline.

**Параметры.**

- Нет явных параметров.

### line 1540: `defp delete_backlog_hard_pause_pending`

```elixir
defp delete_backlog_hard_pause_pending do
```

**Роль.** управляет временной остановкой planner/delete/index pipeline.

**Параметры.**

- Нет явных параметров.

### line 1552: `defp delete_backlog_cursor_catchup_delay_ms`

```elixir
defp delete_backlog_cursor_catchup_delay_ms do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- Нет явных параметров.

### line 1562: `defp volume_pressure_cursor_catchup_delay_ms`

```elixir
defp volume_pressure_cursor_catchup_delay_ms do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 1572: `defp urgent_catchup`

```elixir
defp urgent_catchup?(reasons) when is_list(reasons) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(reasons)` - причина pause/failure/retry или ошибка операции.

### line 1576: `defp urgent_catchup`

```elixir
defp urgent_catchup?(_reasons), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_reasons)` - причина pause/failure/retry или ошибка операции.

### line 1578: `defp max_cameras_per_tick`

```elixir
defp max_cameras_per_tick do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 1585: `defp initial_enabled`

```elixir
defp initial_enabled? do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1590: `defp env_enabled`

```elixir
defp env_enabled?(name) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(name) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1597: `defp startup_delay_ms`

```elixir
defp startup_delay_ms do
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- Нет явных параметров.

### line 1604: `defp initial_startup_delay_ms`

```elixir
defp initial_startup_delay_ms do
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- Нет явных параметров.

### line 1614: `defp configured_int`

```elixir
defp configured_int(env_key, default) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `env_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1621: `defp env_name`

```elixir
defp env_name(env_key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `env_key` - ключ или идентификатор cleanup/index/delete сущности.

### line 1625: `defp env_int`

```elixir
defp env_int(name) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1641: `defp cleanup_interval_ms`

```elixir
defp cleanup_interval_ms(interval_minutes)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `interval_minutes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1646: `defp cleanup_interval_ms`

```elixir
defp cleanup_interval_ms(_interval_minutes), do: 5 * 60 * 1_000
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_interval_minutes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1648: `defp schedule_tick_ms`

```elixir
defp schedule_tick_ms(%{enabled: false} = state, _delay_ms), do: cancel_timer(state)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1650: `defp schedule_tick_ms`

```elixir
defp schedule_tick_ms(state, delay_ms) when is_integer(delay_ms) and delay_ms >= 0 do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1655: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: nil} = state), do: state
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1657: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: timer_ref} = state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
