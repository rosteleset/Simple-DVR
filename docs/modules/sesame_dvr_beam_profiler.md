# `SesameDvr.BeamProfiler`

Классификация BEAM reductions/process CPU по подсистемам.

- Исходник: `lib/sesame_dvr/beam_profiler.ex`
- Функций/клауза: 30

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Классификация BEAM reductions/process CPU по подсистемам. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в metrics/profiling/debug pipeline.

## Функции

### line 9: `def profile`

```elixir
def profile(opts \\ []) do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 21: `defp detailed_profile`

```elixir
defp detailed_profile(duration_ms, limit) do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- `duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 55: `defp lightweight_profile`

```elixir
defp lightweight_profile(duration_ms) do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- `duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 84: `defp clamp_duration`

```elixir
defp clamp_duration(duration_ms) when is_integer(duration_ms) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 90: `defp clamp_duration`

```elixir
defp clamp_duration(_duration_ms), do: @default_duration_ms
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 92: `defp clamp_limit`

```elixir
defp clamp_limit(limit) when is_integer(limit) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 98: `defp clamp_limit`

```elixir
defp clamp_limit(_limit), do: @default_limit
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 100: `defp reduction_samples`

```elixir
defp reduction_samples do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- Нет явных параметров.

### line 110: `defp process_sample`

```elixir
defp process_sample(pid) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `pid` - BEAM process/scheduler profiling input.

### line 139: `defp process_sample_keys`

```elixir
defp process_sample_keys do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- Нет явных параметров.

### line 151: `defp process_initial_call`

```elixir
defp process_initial_call(info) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 161: `defp reduction_deltas`

```elixir
defp reduction_deltas(before, after_samples, metadata) do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- `before` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `after_samples` - метрический sample/snapshot для history или Dashboard.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 187: `defp group_profile`

```elixir
defp group_profile(items, key, limit, total_reductions, interval_ms) do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- `items` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_reductions` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 208: `defp group_value`

```elixir
defp group_value(item, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `item` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 216: `defp group_metadata`

```elixir
defp group_metadata(_key, _group_items), do: %{}
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_key` - ключ или идентификатор trace/history/cache записи.
- `_group_items` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 218: `defp per_second`

```elixir
defp per_second(value, interval_ms) when is_integer(interval_ms) and interval_ms > 0 do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 222: `defp per_second`

```elixir
defp per_second(_value, _interval_ms), do: 0.0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 224: `defp percent`

```elixir
defp percent(_value, 0), do: 0.0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 225: `defp percent`

```elixir
defp percent(value, total), do: Float.round(value * 100 / total, 2)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 227: `defp top_by`

```elixir
defp top_by(items, key, limit) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `items` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 233: `defp sum_key`

```elixir
defp sum_key(items, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `items` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 239: `defp drop_pid`

```elixir
defp drop_pid(sample), do: Map.drop(sample, [:pid])
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.

### line 241: `defp registered_name`

```elixir
defp registered_name([]), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 242: `defp registered_name`

```elixir
defp registered_name(name) when is_atom(name), do: Atom.to_string(name)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `defp registered_name`

```elixir
defp registered_name(name), do: inspect(name)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 245: `defp component_module`

```elixir
defp component_module(initial_call, current_function, registered_name) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `initial_call` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `current_function` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `registered_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 314: `defp mfa_to_string`

```elixir
defp mfa_to_string({module, function, arity})
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `{module, function, arity}` - module/category label для классификации profiling.

### line 319: `defp mfa_to_string`

```elixir
defp mfa_to_string({module, function, args})
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `{module, function, args}` - module/category label для классификации profiling.

### line 324: `defp mfa_to_string`

```elixir
defp mfa_to_string(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 325: `defp mfa_to_string`

```elixir
defp mfa_to_string(value), do: inspect(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
