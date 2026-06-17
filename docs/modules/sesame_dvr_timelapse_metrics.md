# `SesameDvr.Timelapse.Metrics`

ETS counters workflow timelapse: attempts, chunks, errors, timings.

- Исходник: `lib/sesame_dvr/timelapse/metrics.ex`
- Функций/клауза: 34

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

ETS counters workflow timelapse: attempts, chunks, errors, timings. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в preview/timelapse pipeline.

## Функции

### line 29: `def record_generate_task_queued`

```elixir
def record_generate_task_queued, do: increment(@generate_tasks_queued_key)
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- Нет явных параметров.

### line 30: `def record_generate_task_start_error`

```elixir
def record_generate_task_start_error, do: increment(@generate_task_start_errors_key)
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- Нет явных параметров.

### line 31: `def record_generate_attempt`

```elixir
def record_generate_attempt, do: increment(@generate_attempted_key)
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- Нет явных параметров.

### line 32: `def record_generate_skipped`

```elixir
def record_generate_skipped, do: increment(@generate_skipped_key)
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- Нет явных параметров.

### line 33: `def record_generate_error`

```elixir
def record_generate_error, do: increment(@generate_errors_key)
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- Нет явных параметров.

### line 35: `def record_generate_result`

```elixir
def record_generate_result({:ok, path}) when is_binary(path) do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `{:ok, path}` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 39: `def record_generate_result`

```elixir
def record_generate_result({:ok, _reason}), do: record_generate_skipped()
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `{:ok, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 40: `def record_generate_result`

```elixir
def record_generate_result(:ok), do: record_generate_skipped()
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `:ok` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 41: `def record_generate_result`

```elixir
def record_generate_result({:error, _reason}), do: record_generate_error()
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `{:error, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 42: `def record_generate_result`

```elixir
def record_generate_result(_other), do: record_generate_skipped()
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 44: `def record_raw_export_start`

```elixir
def record_raw_export_start do
```

**Роль.** выполняет repair/rebuild/export workflow.

**Параметры.**

- Нет явных параметров.

### line 49: `def record_raw_export_success`

```elixir
def record_raw_export_success(started_ms) do
```

**Роль.** выполняет repair/rebuild/export workflow.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 60: `def record_raw_export_error`

```elixir
def record_raw_export_error(started_ms) do
```

**Роль.** выполняет repair/rebuild/export workflow.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 71: `def record_chunk_pack_queued`

```elixir
def record_chunk_pack_queued, do: increment(@chunk_pack_queued_key)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- Нет явных параметров.

### line 73: `def record_chunk_pack_start`

```elixir
def record_chunk_pack_start do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- Нет явных параметров.

### line 79: `def record_chunk_pack_result`

```elixir
def record_chunk_pack_result(started_ms, {:ok, _chunk}) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:ok, _chunk}` - timelapse chunk/segment metadata или файл.

### line 83: `def record_chunk_pack_result`

```elixir
def record_chunk_pack_result(started_ms, {:error, _reason}) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:error, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 87: `def record_chunk_pack_result`

```elixir
def record_chunk_pack_result(started_ms, _other) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 91: `def record_chunk_pack_success`

```elixir
def record_chunk_pack_success(started_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 103: `def record_chunk_pack_error`

```elixir
def record_chunk_pack_error(started_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 115: `def snapshot`

```elixir
def snapshot do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- Нет явных параметров.

### line 158: `def reset`

```elixir
def reset! do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `! do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 167: `defp record_duration`

```elixir
defp record_duration(started_ms, last_key, max_key, total_key) when is_integer(started_ms) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last_key` - ключ или идентификатор cache/job/chunk записи.
- `max_key` - ключ или идентификатор cache/job/chunk записи.
- `total_key` - ключ или идентификатор cache/job/chunk записи.

### line 177: `defp record_duration`

```elixir
defp record_duration(_started_ms, _last_key, _max_key, _total_key), do: :ok
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_last_key` - ключ или идентификатор cache/job/chunk записи.
- `_max_key` - ключ или идентификатор cache/job/chunk записи.
- `_total_key` - ключ или идентификатор cache/job/chunk записи.

### line 179: `defp update_max`

```elixir
defp update_max(table, key, value) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cache/job/chunk записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 185: `defp increment`

```elixir
defp increment(key), do: increment(key, 1)
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `key` - ключ или идентификатор cache/job/chunk записи.

### line 187: `defp increment`

```elixir
defp increment(key, amount) when is_integer(amount) and amount > 0 do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `key` - ключ или идентификатор cache/job/chunk записи.
- `amount` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 192: `defp increment`

```elixir
defp increment(_key, _amount), do: :ok
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_key` - ключ или идентификатор cache/job/chunk записи.
- `_amount` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 194: `defp decrement_active`

```elixir
defp decrement_active(key) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `key` - ключ или идентификатор cache/job/chunk записи.

### line 199: `defp lookup_counter`

```elixir
defp lookup_counter(table, key) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cache/job/chunk записи.

### line 206: `defp average_ms`

```elixir
defp average_ms(_total_ms, 0), do: 0
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_total_ms` - временной диапазон preview/timelapse.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 207: `defp average_ms`

```elixir
defp average_ms(total_ms, count), do: div(total_ms, count)
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `total_ms` - временной диапазон preview/timelapse.
- `count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 209: `defp now_ms`

```elixir
defp now_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- Нет явных параметров.

### line 211: `defp ensure_table`

```elixir
defp ensure_table do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- Нет явных параметров.
