# `SesameDvr.Streams.BulkJobStore`

In-memory state bulk operations по потокам.

- Исходник: `lib/sesame_dvr/streams/bulk_job_store.ex`
- Функций/клауза: 21

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

In-memory state bulk operations по потокам. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в streams/bulk pipeline.

## Функции

### line 8: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/store процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с stream/bulk/runtime flags.

### line 12: `def create`

```elixir
def create(action, names) when is_binary(action) and is_list(names) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 16: `def get`

```elixir
def get(id) when is_binary(id) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `id` - ключ или идентификатор stream/job/history записи.

### line 20: `def mark_running`

```elixir
def mark_running(id) when is_binary(id) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `id` - ключ или идентификатор stream/job/history записи.

### line 25: `def append_result`

```elixir
def append_result(id, result) when is_binary(id) and is_map(result) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `id` - ключ или идентификатор stream/job/history записи.
- `result` - результат bulk/stream операции или ошибка validation.

### line 30: `def finish`

```elixir
def finish(id) when is_binary(id) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `id` - ключ или идентификатор stream/job/history записи.

### line 35: `def fail`

```elixir
def fail(id, reason) when is_binary(id) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `id` - ключ или идентификатор stream/job/history записи.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 41: `def init`

```elixir
def init(state), do: {:ok, state}
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `state` - состояние GenServer/bulk/history store.

### line 44: `def handle_call`

```elixir
def handle_call({:create, action, names}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `{:create, action, names}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/bulk/history store.

### line 73: `def handle_call`

```elixir
def handle_call({:get, id}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `{:get, id}` - ключ или идентификатор stream/job/history записи.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/bulk/history store.

### line 81: `def handle_cast`

```elixir
def handle_cast({:mark_running, id}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `{:mark_running, id}` - ключ или идентификатор stream/job/history записи.
- `state` - состояние GenServer/bulk/history store.

### line 89: `def handle_cast`

```elixir
def handle_cast({:append_result, id, result}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `{:append_result, id, result}` - ключ или идентификатор stream/job/history записи.
- `state` - состояние GenServer/bulk/history store.

### line 107: `def handle_cast`

```elixir
def handle_cast({:finish, id}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `{:finish, id}` - ключ или идентификатор stream/job/history записи.
- `state` - состояние GenServer/bulk/history store.

### line 115: `def handle_cast`

```elixir
def handle_cast({:fail, id, reason}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `{:fail, id, reason}` - ключ или идентификатор stream/job/history записи.
- `state` - состояние GenServer/bulk/history store.

### line 122: `defp update_job`

```elixir
defp update_job(state, id, fun) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `state` - состояние GenServer/bulk/history store.
- `id` - ключ или идентификатор stream/job/history записи.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 129: `defp running_status`

```elixir
defp running_status("queued"), do: "running"
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `"queued"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 130: `defp running_status`

```elixir
defp running_status(status), do: status
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 132: `defp result_status`

```elixir
defp result_status(result), do: Map.get(result, :status) || Map.get(result, "status")
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `result` - результат bulk/stream операции или ошибка validation.

### line 134: `defp snapshot`

```elixir
defp snapshot(job) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `job` - bulk job/task или его идентификатор.

### line 138: `defp trim_jobs`

```elixir
defp trim_jobs(%{order: order, jobs: jobs} = state) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `state` - состояние GenServer/bulk/history store.

### line 149: `defp timestamp`

```elixir
defp timestamp do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- Нет явных параметров.
