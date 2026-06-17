# `SesameDvr.Profiling`

Lightweight profiling helpers around expensive paths.

- Исходник: `lib/sesame_dvr/profiling.ex`
- Функций/клауза: 13

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Lightweight profiling helpers around expensive paths. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в metrics/profiling/debug pipeline.

## Функции

### line 6: `def enabled`

```elixir
def enabled? do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 10: `def span`

```elixir
def span(name, fun) when is_function(fun, 0) do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 14: `def span`

```elixir
def span(name, metadata, fun) when is_map(metadata) and is_function(fun, 0) do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 22: `def span`

```elixir
def span(name, metadata_fun, fun)
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `metadata_fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 31: `defp do_span`

```elixir
defp do_span(name, metadata, fun) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 53: `defp emit`

```elixir
defp emit(name, metadata, started_at, reductions_before, outcome) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reductions_before` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `outcome` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 79: `defp format_metadata`

```elixir
defp format_metadata(metadata) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 85: `defp format_field`

```elixir
defp format_field(key, value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `key` - ключ или идентификатор trace/history/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 89: `defp format_value`

```elixir
defp format_value(value) when is_float(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 93: `defp format_value`

```elixir
defp format_value(value) when is_atom(value), do: Atom.to_string(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 94: `defp format_value`

```elixir
defp format_value(value) when is_integer(value), do: Integer.to_string(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 95: `defp format_value`

```elixir
defp format_value(value), do: inspect(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 97: `defp reductions`

```elixir
defp reductions do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- Нет явных параметров.
