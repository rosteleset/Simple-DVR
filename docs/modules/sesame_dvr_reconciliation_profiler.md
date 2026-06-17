# `SesameDvr.ReconciliationProfiler`

Метрики reconciliation/segment index refresh paths.

- Исходник: `lib/sesame_dvr/reconciliation_profiler.ex`
- Функций/клауза: 41

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Метрики reconciliation/segment index refresh paths. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в metrics/profiling/debug pipeline.

## Функции

### line 12: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/history/debug процесс.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.

### line 17: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.

### line 22: `def span`

```elixir
def span(stage, metadata, fun)
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 38: `def profile`

```elixir
def profile(opts \\ []) do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 49: `def reset`

```elixir
def reset do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- Нет явных параметров.

### line 56: `defp interval_profile`

```elixir
defp interval_profile(duration_ms, limit) do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- `duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 78: `defp cumulative_profile`

```elixir
defp cumulative_profile(limit) do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 91: `defp build_profile`

```elixir
defp build_profile(counters, opts) do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 114: `defp summary_stats`

```elixir
defp summary_stats(stats, interval_ms, beam_reductions_delta) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `stats` - runtime metrics/statistics map.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `beam_reductions_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 123: `defp group_rows`

```elixir
defp group_rows(counters, group, limit, total_reductions, interval_ms) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `group` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_reductions` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 130: `defp group_row`

```elixir
defp group_row({{:stage, stage}, stats}, :stage, total_reductions, interval_ms) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `{{:stage, stage}, stats}` - runtime metrics/statistics map.
- `:stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_reductions` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 134: `defp group_row`

```elixir
defp group_row({{:camera, camera}, stats}, :camera, total_reductions, interval_ms) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `{{:camera, camera}, stats}` - runtime metrics/statistics map.
- `:camera` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_reductions` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 138: `defp group_row`

```elixir
defp group_row( {{:camera_stage, camera, stage}, stats}, :camera_stage, total_reductions, interval_ms ) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `{{:camera_stage, camera, stage}, stats}` - runtime metrics/statistics map.
- `:camera_stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_reductions` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 151: `defp group_row`

```elixir
defp group_row(_counter, _group, _total_reductions, _interval_ms), do: []
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_counter` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_group` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total_reductions` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 153: `defp stats_payload`

```elixir
defp stats_payload(stats, interval_ms, total_reductions) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `stats` - runtime metrics/statistics map.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_reductions` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 166: `defp raw_counters`

```elixir
defp raw_counters do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 185: `defp diff_counters`

```elixir
defp diff_counters(after_counters, before_counters) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `after_counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `before_counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 205: `defp zero_stats`

```elixir
defp zero_stats do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 209: `defp record`

```elixir
defp record(stage, metadata, started_at_us, reductions_before, outcome) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_at_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reductions_before` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `outcome` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 224: `defp increment`

```elixir
defp increment(key, wall_us, reductions, failures) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `key` - ключ или идентификатор trace/history/cache записи.
- `wall_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reductions` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `failures` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 233: `defp ensure_table`

```elixir
defp ensure_table do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 246: `defp create_table`

```elixir
defp create_table do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 263: `defp started_at_ms`

```elixir
defp started_at_ms do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 272: `defp clamp_duration`

```elixir
defp clamp_duration(duration_ms) when is_integer(duration_ms) and duration_ms > 0 do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 278: `defp clamp_duration`

```elixir
defp clamp_duration(_duration_ms), do: @default_duration_ms
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 280: `defp clamp_limit`

```elixir
defp clamp_limit(limit) when is_integer(limit) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 286: `defp clamp_limit`

```elixir
defp clamp_limit(_limit), do: @default_limit
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 288: `defp normalize_dimension`

```elixir
defp normalize_dimension(value) when is_binary(value), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 289: `defp normalize_dimension`

```elixir
defp normalize_dimension(value) when is_atom(value), do: Atom.to_string(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 290: `defp normalize_dimension`

```elixir
defp normalize_dimension(nil), do: "unknown"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 291: `defp normalize_dimension`

```elixir
defp normalize_dimension(value), do: inspect(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 293: `defp reductions`

```elixir
defp reductions do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- Нет явных параметров.

### line 298: `defp per_second`

```elixir
defp per_second(value, interval_ms) when is_integer(interval_ms) and interval_ms > 0 do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 302: `defp per_second`

```elixir
defp per_second(_value, _interval_ms), do: 0.0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 304: `defp avg`

```elixir
defp avg(_value, 0), do: 0.0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 305: `defp avg`

```elixir
defp avg(value, count), do: round_float(value / count)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 307: `defp percent`

```elixir
defp percent(_value, nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 308: `defp percent`

```elixir
defp percent(_value, 0), do: 0.0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 309: `defp percent`

```elixir
defp percent(value, total), do: round_float(value * 100 / total)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 311: `defp round_float`

```elixir
defp round_float(value) when is_float(value), do: Float.round(value, 3)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 312: `defp round_float`

```elixir
defp round_float(value) when is_integer(value), do: value * 1.0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
