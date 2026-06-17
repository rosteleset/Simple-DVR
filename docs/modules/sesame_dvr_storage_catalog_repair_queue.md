# `SesameDvr.Storage.CatalogRepairQueue`

Очередь пересборки каталогов и индексов с шедулерами repair jobs.

- Исходник: `lib/sesame_dvr/storage/catalog_repair_queue.ex`
- Функций/клауза: 42

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Очередь пересборки каталогов и индексов с шедулерами repair jobs. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 15: `def start_link`

```elixir
def start_link(opts) do
```

**Роль.** запускает GenServer/queue/cache процесс модуля.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 19: `def enqueue`

```elixir
def enqueue(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** управляет очередью фоновых задач и её сливом.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 32: `def stats`

```elixir
def stats(opts \\ []) do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 41: `def repair_one`

```elixir
def repair_one(opts \\ []) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 50: `def repair`

```elixir
def repair(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 74: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 93: `def handle_call`

```elixir
def handle_call({:enqueue, %Volume{} = volume, camera_name, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:enqueue, %Volume{}` - storage volume, volume id/root или volume-level key.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 117: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `:stats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 121: `def handle_call`

```elixir
def handle_call(:repair_one, _from, %{active: nil} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `:repair_one` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 126: `def handle_call`

```elixir
def handle_call(:repair_one, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `:repair_one` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 131: `def handle_info`

```elixir
def handle_info(:repair_next, %{active: nil} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `:repair_next` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 140: `def handle_info`

```elixir
def handle_info(:repair_next, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `:repair_next` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 144: `def handle_info`

```elixir
def handle_info({ref, result}, %{active: %{ref: ref} = active} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{ref, result}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 156: `def handle_info`

```elixir
def handle_info({:DOWN, ref, :process, _pid, reason}, %{active: %{ref: ref} = active} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:DOWN, ref, :process, _pid, reason}` - ключ или идентификатор записи/задачи/индекса.
- `active` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 166: `def handle_info`

```elixir
def handle_info(_message, state), do: {:noreply, state}
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `_message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 168: `defp enabled`

```elixir
defp enabled? do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 172: `defp repair_index_opts`

```elixir
defp repair_index_opts(opts) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 179: `defp repair_task_opts`

```elixir
defp repair_task_opts(opts) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 185: `defp rebuild_missing_camera_index`

```elixir
defp rebuild_missing_camera_index?(opts) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `?(opts) do` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 200: `defp duplicate`

```elixir
defp duplicate?(state, key, now_ms) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(state, key, now_ms) do` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 205: `defp repair_next_sync`

```elixir
defp repair_next_sync(state) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 216: `defp start_next_repair`

```elixir
defp start_next_repair(state) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 241: `defp pop_next_repair`

```elixir
defp pop_next_repair(state) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 256: `defp finish_repair`

```elixir
defp finish_repair(state, task, {:ok, result}) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.
- `task` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:ok, result}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 261: `defp finish_repair`

```elixir
defp finish_repair(state, task, {:error, reason}) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.
- `task` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 266: `defp finish_repair`

```elixir
defp finish_repair(state, task, other) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.
- `task` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 271: `defp maybe_schedule_repair`

```elixir
defp maybe_schedule_repair(%{active: nil, timer: nil} = state, delay_ms) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 279: `defp maybe_schedule_repair`

```elixir
defp maybe_schedule_repair(state, _delay_ms), do: state
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.
- `_delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 281: `defp prune_recent`

```elixir
defp prune_recent(state, now_ms) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 290: `defp repair_key`

```elixir
defp repair_key(%Volume{id: id, root: root}, camera_name) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 294: `defp active_key`

```elixir
defp active_key(%{active: %{task: %{key: key}}}), do: key
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 295: `defp active_key`

```elixir
defp active_key(_state), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 297: `defp dedupe_ttl_ms`

```elixir
defp dedupe_ttl_ms(state) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 309: `defp repair_interval_ms`

```elixir
defp repair_interval_ms(state) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 321: `defp normalize_non_negative`

```elixir
defp normalize_non_negative(value, _default) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 322: `defp normalize_non_negative`

```elixir
defp normalize_non_negative(_value, default), do: default
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 324: `defp public_stats`

```elixir
defp public_stats(state) do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 336: `defp log_enqueued`

```elixir
defp log_enqueued(task) do
```

**Роль.** управляет очередью фоновых задач и её сливом.

**Параметры.**

- `task` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 345: `defp log_started`

```elixir
defp log_started(task) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `task` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 354: `defp log_completed`

```elixir
defp log_completed(task, result) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `task` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 366: `defp log_failed`

```elixir
defp log_failed(task, reason) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `task` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 376: `defp append_event`

```elixir
defp append_event(level, message, metadata) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `metadata` - payload/index data, сериализуемые или записываемые на диск.
