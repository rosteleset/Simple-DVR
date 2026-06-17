# `SesameDvr.Ingest.ArchiveCacheDropQueue`

Отложенный сброс page cache для записанных archive-файлов.

- Исходник: `lib/sesame_dvr/ingest/archive_cache_drop_queue.ex`
- Функций/клауза: 21

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Отложенный сброс page cache для записанных archive-файлов. Документ фиксирует каждую `def`/`defp`/`defmacro` клаузу, её параметры и роль в текущем пайплайне.

## Функции

### line 11: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает очередь отложенного сброса cache.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 15: `def enqueue`

```elixir
def enqueue(path) when is_binary(path) do
```

**Роль.** ставит path в очередь delayed page-cache drop.

**Параметры.**

- `path` - путь к файлу или директории archive/staging.

### line 30: `def enqueue`

```elixir
def enqueue(_path), do: :ok
```

**Роль.** ставит path в очередь delayed page-cache drop.

**Параметры.**

- `path` - путь к файлу или директории archive/staging.

### line 33: `def init`

```elixir
def init(opts) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 43: `def handle_info`

```elixir
def handle_info({:archive_cache_drop, due_ms, path}, state) when is_integer(due_ms) and is_binary(path) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:archive_cache_drop, due_ms, path}` - путь к файлу или директории archive/staging.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 52: `def handle_info`

```elixir
def handle_info(:drain, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:drain` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:drain`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 59: `def handle_info`

```elixir
def handle_info(_message, state), do: {:noreply, state}
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `message` - сообщение GenServer/shard call/cast.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 61: `defp pop_due`

```elixir
defp pop_due(%{batch_size: batch_size} = state, _now_ms, acc) when length(acc) >= batch_size do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{batch_size: batch_size}` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `acc`.

### line 67: `defp pop_due`

```elixir
defp pop_due(%{queue: queue} = state, now_ms, acc) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{queue: queue}` - структура очереди с pending keys/items.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `acc`.

### line 77: `defp schedule_pending_drain`

```elixir
defp schedule_pending_drain({state, due_paths}) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `{state, due_paths}` - путь к файлу или директории archive/staging.

### line 81: `defp schedule_next`

```elixir
defp schedule_next(%{timer: timer} = state) when is_reference(timer), do: state
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `%{timer: timer}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{timer: timer} = state`.

### line 83: `defp schedule_next`

```elixir
defp schedule_next(%{timer: :drain_pending} = state) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `%{timer: :drain_pending}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{timer: :drain_pending} = state`.

### line 87: `defp schedule_next`

```elixir
defp schedule_next(%{queue: queue} = state) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `%{queue: queue}` - структура очереди с pending keys/items.

### line 98: `defp drop_file_cache`

```elixir
defp drop_file_cache(path) do
```

**Роль.** вызывает native cache advice для файла.

**Параметры.**

- `path` - путь к файлу или директории archive/staging.

### line 108: `defp enabled`

```elixir
defp enabled? do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?`.

### line 115: `defp cached_env_enabled`

```elixir
defp cached_env_enabled? do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?`.

### line 131: `defp env_enabled`

```elixir
defp env_enabled?(nil), do: true
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(nil)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(nil)`.

### line 132: `defp env_enabled`

```elixir
defp env_enabled?(value), do: truthy?(value)
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(value)` - входное значение, которое нормализуется или проверяется.

### line 134: `defp truthy`

```elixir
defp truthy?(value) when value in [true, 1, "1", "true", "TRUE", "yes", "YES", "on", "ON"], do: true
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(value)` - входное значение, которое нормализуется или проверяется.

### line 137: `defp truthy`

```elixir
defp truthy?(_value), do: false
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(_value)` - входное значение, которое нормализуется или проверяется.

### line 139: `defp monotonic_ms`

```elixir
defp monotonic_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.** Нет явных параметров.
