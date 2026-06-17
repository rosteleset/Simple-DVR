# `SesameDvr.Retention.DeleteQueue`

Durable/worker очередь физического удаления файлов и директорий через controlled IO.

- Исходник: `lib/sesame_dvr/retention/delete_queue.ex`
- Функций/клауза: 374

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Durable/worker очередь физического удаления файлов и директорий через controlled IO. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в retention/delete pipeline.

## Функции

### line 43: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/queue/worker процесс модуля.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 47: `def pid`

```elixir
def pid, do: Process.whereis(__MODULE__)
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- Нет явных параметров.

### line 49: `def enqueue_file`

```elixir
def enqueue_file(path, bytes \\ :unknown) when is_binary(path) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `bytes` - размер данных/лимит в байтах или счётчик объёма.

### line 53: `def enqueue_dir`

```elixir
def enqueue_dir(path, bytes \\ :unknown) when is_binary(path) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `bytes` - размер данных/лимит в байтах или счётчик объёма.

### line 57: `def enqueue_empty_dir`

```elixir
def enqueue_empty_dir(path, stop_path \\ nil) when is_binary(path) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `stop_path` - путь к archive/preview/timelapse файлу или директории.

### line 65: `def enqueue`

```elixir
def enqueue(%{path: path} = task) when is_binary(path) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 76: `def enqueue_many`

```elixir
def enqueue_many(tasks, timeout \\ 60_000) when is_list(tasks) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.
- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 93: `def flush`

```elixir
def flush(timeout \\ 60_000) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 100: `def stats`

```elixir
def stats(timeout \\ 5_000), do: stats_for(__MODULE__, timeout)
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 102: `def stats_for`

```elixir
def stats_for(name, timeout \\ 5_000) when is_atom(name) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 111: `def update_runtime`

```elixir
def update_runtime(updates, timeout \\ 2_000) when is_map(updates) do
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 121: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 324: `def handle_cast`

```elixir
def handle_cast({:enqueue, task}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:enqueue, task}` - задача cleanup/delete/rebuild или её идентификатор.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 329: `def handle_cast`

```elixir
def handle_cast({:enqueue_many, tasks}, state) when is_list(tasks) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:enqueue_many, tasks}` - задача cleanup/delete/rebuild или её идентификатор.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 335: `def handle_call`

```elixir
def handle_call({:enqueue_many, tasks}, _from, state) when is_list(tasks) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:enqueue_many, tasks}` - задача cleanup/delete/rebuild или её идентификатор.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 340: `def handle_call`

```elixir
def handle_call(:flush, from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:flush` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 361: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:stats` - структура runtime counters/timings для Dashboard/API.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 368: `def handle_call`

```elixir
def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:update_runtime, updates}` - timestamp/deadline/cutoff для retention или TTL логики.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 393: `defp enqueue_many_tasks`

```elixir
defp enqueue_many_tasks(state, tasks) when is_list(tasks) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 408: `defp empty_enqueue_report`

```elixir
defp empty_enqueue_report do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- Нет явных параметров.

### line 419: `defp put_enqueue_report_result`

```elixir
defp put_enqueue_report_result(report, :rejected, %{type: :file} = task) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `:rejected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 425: `defp put_enqueue_report_result`

```elixir
defp put_enqueue_report_result(report, :rejected, %{type: type} = task)
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `:rejected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 432: `defp put_enqueue_report_result`

```elixir
defp put_enqueue_report_result(report, _result, %{type: :file}) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 438: `defp put_enqueue_report_result`

```elixir
defp put_enqueue_report_result(report, _result, %{type: type})
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 445: `defp put_enqueue_report_result`

```elixir
defp put_enqueue_report_result(report, _result, _task), do: report
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 447: `defp enqueue_many_reply`

```elixir
defp enqueue_many_reply(%{rejectedFiles: 0, rejectedDirs: 0}), do: :ok
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 449: `defp enqueue_many_reply`

```elixir
defp enqueue_many_reply(report) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 453: `defp stats_snapshot`

```elixir
defp stats_snapshot(state) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 529: `defp volume_queue_stats`

```elixir
defp volume_queue_stats(state) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 570: `defp queued_task_counts_by_volume`

```elixir
defp queued_task_counts_by_volume(state) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 574: `defp inflight_task_counts_by_volume`

```elixir
defp inflight_task_counts_by_volume(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 594: `defp update_volume_task_counts`

```elixir
defp update_volume_task_counts(acc, _volume_key, _field, 0), do: acc
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `_field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 596: `defp update_volume_task_counts`

```elixir
defp update_volume_task_counts(acc, volume_key, field, value) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 602: `defp increment_queued_task_counts`

```elixir
defp increment_queued_task_counts(state, {:file, _path}, volume_key) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `{:file, _path}` - путь к archive/preview/timelapse файлу или директории.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.

### line 610: `defp increment_queued_task_counts`

```elixir
defp increment_queued_task_counts(state, {type, _path}, volume_key)
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `{type, _path}` - путь к archive/preview/timelapse файлу или директории.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.

### line 619: `defp decrement_queued_task_counts`

```elixir
defp decrement_queued_task_counts(state, key) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 635: `defp decrement_queued_type_count`

```elixir
defp decrement_queued_type_count(state, {:file, _path}) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `{:file, _path}` - путь к archive/preview/timelapse файлу или директории.

### line 639: `defp decrement_queued_type_count`

```elixir
defp decrement_queued_type_count(state, {type, _path})
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `{type, _path}` - путь к archive/preview/timelapse файлу или директории.

### line 644: `defp decrement_volume_task_count`

```elixir
defp decrement_volume_task_count(counts, _volume_key, _key) when not is_map(counts), do: %{}
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `counts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `_key` - ключ или идентификатор cleanup/index/delete сущности.

### line 646: `defp decrement_volume_task_count`

```elixir
defp decrement_volume_task_count(counts, volume_key, {:file, _path}) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `counts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `{:file, _path}` - путь к archive/preview/timelapse файлу или директории.

### line 650: `defp decrement_volume_task_count`

```elixir
defp decrement_volume_task_count(counts, volume_key, {type, _path})
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `counts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `{type, _path}` - путь к archive/preview/timelapse файлу или директории.

### line 655: `defp drop_empty_volume_task_counts`

```elixir
defp drop_empty_volume_task_counts(counts, volume_key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `counts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.

### line 662: `defp queued_file_count`

```elixir
defp queued_file_count(state), do: Map.get(state, :queued_file_count, 0)
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 663: `defp queued_dir_count`

```elixir
defp queued_dir_count(state), do: Map.get(state, :queued_dir_count, 0)
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 665: `defp empty_volume_task_counts`

```elixir
defp empty_volume_task_counts do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 669: `defp volume_head_type`

```elixir
defp volume_head_type(%{dirs: dirs}) when dirs > 0, do: :dir
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 670: `defp volume_head_type`

```elixir
defp volume_head_type(%{files: files}) when files > 0, do: :file
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 671: `defp volume_head_type`

```elixir
defp volume_head_type(_counts), do: nil
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_counts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 673: `defp head_type_to_string`

```elixir
defp head_type_to_string(nil), do: nil
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 674: `defp head_type_to_string`

```elixir
defp head_type_to_string(value) when is_atom(value), do: Atom.to_string(value)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 676: `defp volume_head_source`

```elixir
defp volume_head_source(state, volume_key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.

### line 686: `defp queue_head_key`

```elixir
defp queue_head_key(queue) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `queue` - очередь или batch элементов, обрабатываемых вместе.

### line 693: `defp source_to_string`

```elixir
defp source_to_string(nil), do: nil
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 694: `defp source_to_string`

```elixir
defp source_to_string(value) when is_atom(value), do: Atom.to_string(value)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 695: `defp source_to_string`

```elixir
defp source_to_string(value), do: to_string(value)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 697: `defp dispatch_block_snapshot`

```elixir
defp dispatch_block_snapshot(state) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 710: `defp volume_blocked_reasons`

```elixir
defp volume_blocked_reasons(%{enabled: false}, _volume_key, _head_type, _snapshot), do: ["disabled"]
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `_head_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 713: `defp volume_blocked_reasons`

```elixir
defp volume_blocked_reasons(_state, _volume_key, nil, _snapshot), do: []
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 715: `defp volume_blocked_reasons`

```elixir
defp volume_blocked_reasons(_state, volume_key, head_type, snapshot) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `head_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 732: `defp dir_head_dispatchable`

```elixir
defp dir_head_dispatchable?(volume_key, :dir, snapshot) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(volume_key, :dir, snapshot) do` - storage volume, volume id/root или volume-level cleanup key.

### line 738: `defp dir_head_dispatchable`

```elixir
defp dir_head_dispatchable?(_volume_key, _head_type, _snapshot), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_volume_key, _head_type, _snapshot)` - storage volume, volume id/root или volume-level cleanup key.

### line 740: `defp maybe_add_dir_block_reasons`

```elixir
defp maybe_add_dir_block_reasons(reasons, volume_key, :dir, snapshot) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `:dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 756: `defp maybe_add_dir_block_reasons`

```elixir
defp maybe_add_dir_block_reasons(reasons, _volume_key, _head_type, _snapshot), do: reasons
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.
- `_volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `_head_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 758: `defp active_task_slots_exhausted`

```elixir
defp active_task_slots_exhausted?(0), do: true
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(0)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 759: `defp active_task_slots_exhausted`

```elixir
defp active_task_slots_exhausted?(_slots), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_slots)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 761: `defp maybe_add_block_reason`

```elixir
defp maybe_add_block_reason(reasons, true, reason), do: [reason | reasons]
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 762: `defp maybe_add_block_reason`

```elixir
defp maybe_add_block_reason(reasons, false, _reason), do: reasons
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_reason` - причина pause/failure/retry или ошибка операции.

### line 764: `defp dispatchable_if_unblocked`

```elixir
defp dispatchable_if_unblocked([]), do: ["dispatchable"]
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 765: `defp dispatchable_if_unblocked`

```elixir
defp dispatchable_if_unblocked(reasons), do: Enum.reverse(reasons)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reasons` - причина pause/failure/retry или ошибка операции.

### line 767: `defp volume_key_to_string`

```elixir
defp volume_key_to_string({:volume, id}), do: "volume:#{id}"
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `{:volume, id}` - storage volume, volume id/root или volume-level cleanup key.

### line 768: `defp volume_key_to_string`

```elixir
defp volume_key_to_string({:path, path}), do: "path:#{path}"
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `{:path, path}` - путь к archive/preview/timelapse файлу или директории.

### line 769: `defp volume_key_to_string`

```elixir
defp volume_key_to_string(value) when is_binary(value), do: value
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 770: `defp volume_key_to_string`

```elixir
defp volume_key_to_string(value), do: inspect(value)
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 772: `defp put_cached_stats`

```elixir
defp put_cached_stats(%{stats_cache_key: _cache_key} = state) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 776: `defp put_cached_stats`

```elixir
defp put_cached_stats(%{stats_cache_key: cache_key}, stats) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stats` - структура runtime counters/timings для Dashboard/API.

### line 782: `defp cached_or_unavailable_stats`

```elixir
defp cached_or_unavailable_stats(name, reason, running?) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - причина pause/failure/retry или ошибка операции.
- `running?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 812: `defp stats_cache_key`

```elixir
defp stats_cache_key(name) when is_atom(name), do: name
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 814: `defp put_stats_cache`

```elixir
defp put_stats_cache(cache_key, stats) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `cache_key` - ключ или идентификатор cleanup/index/delete сущности.
- `stats` - структура runtime counters/timings для Dashboard/API.

### line 824: `defp get_cached_stats`

```elixir
defp get_cached_stats(cache_key) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `cache_key` - ключ или идентификатор cleanup/index/delete сущности.

### line 837: `defp ensure_stats_cache_table`

```elixir
defp ensure_stats_cache_table do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- Нет явных параметров.

### line 855: `def handle_info`

```elixir
def handle_info(:drain, %{enabled: false} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:drain` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 859: `def handle_info`

```elixir
def handle_info(:drain, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:drain` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 869: `def handle_info`

```elixir
def handle_info({:delete_done, ref, result}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:delete_done, ref, result}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 888: `def handle_info`

```elixir
def handle_info({:DOWN, _monitor_ref, :process, _pid, :normal}, state), do: {:noreply, state}
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:DOWN, _monitor_ref, :process, _pid, :normal}` - ключ или идентификатор cleanup/index/delete сущности.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 890: `def handle_info`

```elixir
def handle_info({:DOWN, monitor_ref, :process, _pid, reason}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:DOWN, monitor_ref, :process, _pid, reason}` - причина pause/failure/retry или ошибка операции.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 914: `defp enqueue_task`

```elixir
defp enqueue_task(state, task, opts \\ [])
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 916: `defp enqueue_task`

```elixir
defp enqueue_task(state, task, opts) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 921: `defp enqueue_task_result`

```elixir
defp enqueue_task_result(state, task, opts \\ [])
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 923: `defp enqueue_task_result`

```elixir
defp enqueue_task_result(state, %{type: type, path: path} = task, opts)
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 988: `defp queued_type_limit_exhausted`

```elixir
defp queued_type_limit_exhausted?(state, :file), do: positive_limit_reached?(state.max_queued_files, queued_file_count(state))
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `?(state, :file)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 991: `defp queued_type_limit_exhausted`

```elixir
defp queued_type_limit_exhausted?(state, :dir), do: positive_limit_reached?(state.max_queued_dirs, queued_dir_count(state))
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `?(state, :dir)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 994: `defp queued_type_limit_exhausted`

```elixir
defp queued_type_limit_exhausted?(state, :empty_dir), do: positive_limit_reached?(state.max_queued_dirs, queued_dir_count(state))
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `?(state, :empty_dir)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 997: `defp queued_type_limit_exhausted`

```elixir
defp queued_type_limit_exhausted?(state, :indexed_dir), do: positive_limit_reached?(state.max_queued_dirs, queued_dir_count(state))
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `?(state, :indexed_dir)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1000: `defp positive_limit_reached`

```elixir
defp positive_limit_reached?(limit, count)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(limit, count)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1004: `defp positive_limit_reached`

```elixir
defp positive_limit_reached?(_limit, _count), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_limit, _count)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1006: `defp increment_rejected_task`

```elixir
defp increment_rejected_task(state, :file), do: Map.update!(state, :rejected_files, &(&1 + 1))
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `:file` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1007: `defp increment_rejected_task`

```elixir
defp increment_rejected_task(state, :dir), do: Map.update!(state, :rejected_dirs, &(&1 + 1))
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `:dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1009: `defp increment_rejected_task`

```elixir
defp increment_rejected_task(state, :empty_dir), do: Map.update!(state, :rejected_dirs, &(&1 + 1))
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `:empty_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1012: `defp increment_rejected_task`

```elixir
defp increment_rejected_task(state, :indexed_dir), do: Map.update!(state, :rejected_dirs, &(&1 + 1))
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `:indexed_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1015: `defp merge_task`

```elixir
defp merge_task(existing, task) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 1022: `defp new_task_metrics_delta`

```elixir
defp new_task_metrics_delta(task), do: task_bytes(task)
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 1024: `defp merged_task_metrics_delta`

```elixir
defp merged_task_metrics_delta(existing, merged) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `merged` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1028: `defp task_bytes`

```elixir
defp task_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1029: `defp task_bytes`

```elixir
defp task_bytes(_task), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 1031: `defp apply_enqueue_metrics`

```elixir
defp apply_enqueue_metrics(state, _type, {:bytes_only, bytes}) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:bytes_only, bytes}` - размер данных/лимит в байтах или счётчик объёма.

### line 1036: `defp apply_enqueue_metrics`

```elixir
defp apply_enqueue_metrics(state, type, bytes) when is_integer(bytes) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes` - размер данных/лимит в байтах или счётчик объёма.

### line 1044: `defp enqueue_count_key`

```elixir
defp enqueue_count_key(:file), do: :enqueued_files
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `:file` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1045: `defp enqueue_count_key`

```elixir
defp enqueue_count_key(:dir), do: :enqueued_dirs
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `:dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1046: `defp enqueue_count_key`

```elixir
defp enqueue_count_key(:empty_dir), do: :enqueued_dirs
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `:empty_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1047: `defp enqueue_count_key`

```elixir
defp enqueue_count_key(:indexed_dir), do: :enqueued_dirs
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `:indexed_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1049: `defp file_covered_by_dir_delete`

```elixir
defp file_covered_by_dir_delete?(state, path, opts) when is_binary(path) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(state, path, opts)` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1058: `defp put_task_indexes`

```elixir
defp put_task_indexes(state, {:file, path} = key) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `{:file, path}` - путь к archive/preview/timelapse файлу или директории.

### line 1077: `defp put_task_indexes`

```elixir
defp put_task_indexes(state, _key), do: state
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_key` - ключ или идентификатор cleanup/index/delete сущности.

### line 1079: `defp remove_task_indexes`

```elixir
defp remove_task_indexes(state, {:file, _path} = key) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `{:file, _path}` - путь к archive/preview/timelapse файлу или директории.

### line 1104: `defp remove_task_indexes`

```elixir
defp remove_task_indexes(state, _key), do: state
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_key` - ключ или идентификатор cleanup/index/delete сущности.

### line 1106: `defp drop_child_file_tasks`

```elixir
defp drop_child_file_tasks(state, dir_path, opts) when is_binary(dir_path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `dir_path` - путь к archive/preview/timelapse файлу или директории.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1121: `defp remove_queued_task_key`

```elixir
defp remove_queued_task_key(state, key) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 1135: `defp pop_queued_task`

```elixir
defp pop_queued_task(state, key) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 1139: `defp file_covering_dirs`

```elixir
defp file_covering_dirs(path, opts) when is_binary(path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1148: `defp preview_parent_dirs`

```elixir
defp preview_parent_dirs(parent) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `parent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1156: `defp merge_bytes`

```elixir
defp merge_bytes(left, right) when is_integer(left) and left > 0 do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1160: `defp merge_bytes`

```elixir
defp merge_bytes(_left, right), do: right
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1162: `defp flush_drain_budget`

```elixir
defp flush_drain_budget(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1173: `defp dispatch_workers`

```elixir
defp dispatch_workers(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1189: `defp dispatch_next`

```elixir
defp dispatch_next(state, available, _active_slots, _dir_slots, _dir_volume_counts)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_active_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_volume_counts` - storage volume, volume id/root или volume-level cleanup key.

### line 1193: `defp dispatch_next`

```elixir
defp dispatch_next(state, _available, 0, _dir_slots, _dir_volume_counts), do: state
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_volume_counts` - storage volume, volume id/root или volume-level cleanup key.

### line 1195: `defp dispatch_next`

```elixir
defp dispatch_next( %{drain_budget: nil} = state, _available, _active_slots, _dir_slots, _dir_volume_counts ), do: state
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_active_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_volume_counts` - storage volume, volume id/root или volume-level cleanup key.

### line 1204: `defp dispatch_next`

```elixir
defp dispatch_next( %{drain_budget: %{ops: remaining}} = state, _available, _active_slots, _dir_slots, _dir_volume_counts )
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_active_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_volume_counts` - storage volume, volume id/root или volume-level cleanup key.

### line 1214: `defp dispatch_next`

```elixir
defp dispatch_next( %{drain_budget: budget} = state, available, active_slots, dir_slots, dir_volume_counts ) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_volume_counts` - storage volume, volume id/root или volume-level cleanup key.

### line 1290: `defp new_drain_budget`

```elixir
defp new_drain_budget(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1294: `defp exhaust_drain_budget`

```elixir
defp exhaust_drain_budget(%{drain_budget: nil} = state), do: state
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1296: `defp exhaust_drain_budget`

```elixir
defp exhaust_drain_budget(%{drain_budget: budget} = state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1300: `defp finish_drain_batch`

```elixir
defp finish_drain_batch(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1316: `defp drain_budget_exhausted`

```elixir
defp drain_budget_exhausted?(%{drain_budget: nil}), do: true
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `?(%{drain_budget: nil})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1317: `defp drain_budget_exhausted`

```elixir
defp drain_budget_exhausted?(%{drain_budget: %{ops: ops}}) when ops <= 0, do: true
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `?(%{drain_budget: %{ops: ops}})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1318: `defp drain_budget_exhausted`

```elixir
defp drain_budget_exhausted?(_state), do: false
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `?(_state)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1320: `defp drain_batch_blocked`

```elixir
defp drain_batch_blocked?(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `?(state) do` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1325: `defp blocked_drain_should_reschedule`

```elixir
defp blocked_drain_should_reschedule?(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `?(state) do` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1329: `defp dir_only_backlog_can_use_freed_dir_slot`

```elixir
defp dir_only_backlog_can_use_freed_dir_slot?(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(state) do` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1333: `defp active_dir_slot_available`

```elixir
defp active_dir_slot_available?(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(state) do` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1341: `defp dir_only_queue_with_exhausted_dir_budget`

```elixir
defp dir_only_queue_with_exhausted_dir_budget?(%{drain_budget: %{dirs: dirs}} = state)
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `?(%{drain_budget: %{dirs: dirs}}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1346: `defp dir_only_queue_with_exhausted_dir_budget`

```elixir
defp dir_only_queue_with_exhausted_dir_budget?(_state), do: false
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `?(_state)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1348: `defp pending_file_tasks`

```elixir
defp pending_file_tasks?(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(state) do` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1352: `defp start_delete_worker`

```elixir
defp start_delete_worker(tasks, delete_fun) when is_list(tasks) and tasks != [] do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.
- `delete_fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1366: `defp delete_tasks`

```elixir
defp delete_tasks(tasks, delete_fun) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.
- `delete_fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1379: `defp delete_tasks_individually`

```elixir
defp delete_tasks_individually(tasks, delete_fun) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.
- `delete_fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1393: `defp default_delete_fun`

```elixir
defp default_delete_fun?(fun) when is_function(fun, 1) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(fun)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1400: `defp default_delete_fun`

```elixir
defp default_delete_fun?(_fun), do: false
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_fun)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1402: `defp batch_file_tasks`

```elixir
defp batch_file_tasks?(tasks) when is_list(tasks) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(tasks)` - задача cleanup/delete/rebuild или её идентификатор.

### line 1406: `defp batch_dir_tasks`

```elixir
defp batch_dir_tasks?(tasks) when is_list(tasks) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(tasks)` - задача cleanup/delete/rebuild или её идентификатор.

### line 1410: `defp delete_file_tasks_batch`

```elixir
defp delete_file_tasks_batch(tasks) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 1421: `defp do_delete_file_tasks_batch`

```elixir
defp do_delete_file_tasks_batch(tasks) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 1431: `defp delete_file_tasks_individually`

```elixir
defp delete_file_tasks_individually(tasks) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 1445: `defp delete_dir_tasks_batch`

```elixir
defp delete_dir_tasks_batch(tasks) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 1456: `defp do_delete_dir_tasks_batch`

```elixir
defp do_delete_dir_tasks_batch(tasks) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 1466: `defp delete_dir_tasks_individually`

```elixir
defp delete_dir_tasks_individually(tasks) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 1480: `defp pop_inflight`

```elixir
defp pop_inflight(state, ref, opts \\ []) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `ref` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1497: `defp apply_worker_result`

```elixir
defp apply_worker_result(state, task, {:ok, counters}) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `{:ok, counters}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1501: `defp apply_worker_result`

```elixir
defp apply_worker_result(state, _tasks, {:batch, results}) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_tasks` - задача cleanup/delete/rebuild или её идентификатор.
- `{:batch, results}` - очередь или batch элементов, обрабатываемых вместе.

### line 1552: `defp apply_worker_result`

```elixir
defp apply_worker_result(state, task, {:error, reason}) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `{:error, reason}` - причина pause/failure/retry или ошибка операции.

### line 1566: `defp enqueue_failed_task`

```elixir
defp enqueue_failed_task(state, task) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 1572: `defp enqueue_failed_tasks`

```elixir
defp enqueue_failed_tasks(state, tasks) when is_list(tasks) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 1576: `defp apply_runtime_enabled`

```elixir
defp apply_runtime_enabled(%{enabled: false} = state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1582: `defp apply_runtime_enabled`

```elixir
defp apply_runtime_enabled(%{enabled: true} = state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1590: `defp task_key`

```elixir
defp task_key(type, path), do: {type, Path.expand(path)}
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - путь к archive/preview/timelapse файлу или директории.

### line 1592: `defp after_worker_action`

```elixir
defp after_worker_action(state, :dispatch), do: dispatch_workers(state)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `:dispatch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1594: `defp after_worker_action`

```elixir
defp after_worker_action(state, :retry_later) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `:retry_later` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1604: `defp maybe_reply_flush_waiters`

```elixir
defp maybe_reply_flush_waiters(%{flush_waiters: []} = state), do: state
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1606: `defp maybe_reply_flush_waiters`

```elixir
defp maybe_reply_flush_waiters(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1616: `defp flush_pending_index_feedback`

```elixir
defp flush_pending_index_feedback(%{index_feedback_pending: false} = state), do: {:ok, state}
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1619: `defp flush_pending_index_feedback`

```elixir
defp flush_pending_index_feedback(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1631: `defp dir_budget_exhausted`

```elixir
defp dir_budget_exhausted?(%{type: type}, %{dirs: remaining})
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(%{type: type}, %{dirs: remaining})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1635: `defp dir_budget_exhausted`

```elixir
defp dir_budget_exhausted?(_task, _budget), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_task, _budget)` - задача cleanup/delete/rebuild или её идентификатор.

### line 1637: `defp active_dir_slots_exhausted`

```elixir
defp active_dir_slots_exhausted?(%{type: type}, 0)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(%{type: type}, 0)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1641: `defp active_dir_slots_exhausted`

```elixir
defp active_dir_slots_exhausted?(_task, _dir_slots), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_task, _dir_slots)` - задача cleanup/delete/rebuild или её идентификатор.

### line 1643: `defp consume_budget`

```elixir
defp consume_budget(%{type: type}, budget) when type in [:dir, :empty_dir, :indexed_dir] do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1647: `defp consume_budget`

```elixir
defp consume_budget(_task, budget), do: %{budget | ops: budget.ops - 1}
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_task` - задача cleanup/delete/rebuild или её идентификатор.
- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1649: `defp pop_worker_batch`

```elixir
defp pop_worker_batch(state, [%{type: type} | _rest] = tasks, budget, volume_key, batch_limit)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `[%{type: type} | _rest]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `batch_limit` - очередь или batch элементов, обрабатываемых вместе.

### line 1678: `defp pop_worker_batch`

```elixir
defp pop_worker_batch(state, tasks, budget, volume_key, batch_limit) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `tasks` - задача cleanup/delete/rebuild или её идентификатор.
- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `batch_limit` - очередь или batch элементов, обрабатываемых вместе.

### line 1709: `defp pop_same_volume_task`

```elixir
defp pop_same_volume_task(state, volume_key, budget) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1723: `defp pop_same_volume_dir_task`

```elixir
defp pop_same_volume_dir_task(state, volume_key, budget) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1758: `defp pop_dispatchable_task`

```elixir
defp pop_dispatchable_task( state, busy_file_volume_keys, budget, dir_slots, dir_busy_volume_keys ) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `busy_file_volume_keys` - storage volume, volume id/root или volume-level cleanup key.
- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_busy_volume_keys` - storage volume, volume id/root или volume-level cleanup key.

### line 1775: `defp pop_dispatchable_task`

```elixir
defp pop_dispatchable_task( state, _busy_file_volume_keys, _budget, _dir_slots, _dir_busy_volume_keys, remaining )
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_busy_file_volume_keys` - storage volume, volume id/root или volume-level cleanup key.
- `_budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_busy_volume_keys` - storage volume, volume id/root или volume-level cleanup key.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1786: `defp pop_dispatchable_task`

```elixir
defp pop_dispatchable_task( state, busy_file_volume_keys, budget, dir_slots, dir_busy_volume_keys, remaining ) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `busy_file_volume_keys` - storage volume, volume id/root или volume-level cleanup key.
- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_busy_volume_keys` - storage volume, volume id/root или volume-level cleanup key.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1829: `defp pop_dispatchable_task_from_volume`

```elixir
defp pop_dispatchable_task_from_volume( state, volume_key, budget, dir_slots, dir_busy_volume_keys, busy_file_volume_keys ) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_busy_volume_keys` - storage volume, volume id/root или volume-level cleanup key.
- `busy_file_volume_keys` - storage volume, volume id/root или volume-level cleanup key.

### line 1857: `defp dir_dispatch_available`

```elixir
defp dir_dispatch_available?(budget, dir_slots, volume_key, dir_busy_volume_keys) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(budget, dir_slots, volume_key, dir_busy_volume_keys) do` - storage volume, volume id/root или volume-level cleanup key.

### line 1863: `defp pop_file_task_from_volume`

```elixir
defp pop_file_task_from_volume(state, volume_key, busy_file_volume_keys) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `busy_file_volume_keys` - storage volume, volume id/root или volume-level cleanup key.

### line 1871: `defp pop_volume_key`

```elixir
defp pop_volume_key(state) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 1875: `defp pop_volume_key`

```elixir
defp pop_volume_key(state, remaining) when remaining <= 0, do: {:blocked, state}
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1878: `defp pop_volume_key`

```elixir
defp pop_volume_key(%{volume_order: volume_order} = state, remaining) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1900: `defp pop_task_from_volume`

```elixir
defp pop_task_from_volume(state, volume_key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.

### line 1918: `defp pop_file_task_from_volume`

```elixir
defp pop_file_task_from_volume(state, volume_key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.

### line 1939: `defp put_front_task`

```elixir
defp put_front_task(state, %{type: type, path: path} = task)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 1962: `defp enqueue_volume_task`

```elixir
defp enqueue_volume_task(state, volume_key, key, direction) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `direction` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1984: `defp new_volume_queue`

```elixir
defp new_volume_queue do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- Нет явных параметров.

### line 1988: `defp volume_queue_bucket`

```elixir
defp volume_queue_bucket({type, _path}) when type in [:dir, :empty_dir, :indexed_dir], do: :dirs
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `{type, _path}` - путь к archive/preview/timelapse файлу или директории.

### line 1991: `defp volume_queue_bucket`

```elixir
defp volume_queue_bucket({:file, _path}), do: :files
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `{:file, _path}` - путь к archive/preview/timelapse файлу или директории.

### line 1993: `defp pop_volume_queue_key`

```elixir
defp pop_volume_queue_key(volume_queue) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `volume_queue` - storage volume, volume id/root или volume-level cleanup key.

### line 2006: `defp enqueue_volume_if_pending`

```elixir
defp enqueue_volume_if_pending(state, volume_key, direction \\ :back) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `direction` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2030: `defp put_volume_queue`

```elixir
defp put_volume_queue(state, volume_key, queue) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.
- `queue` - очередь или batch элементов, обрабатываемых вместе.

### line 2038: `defp volume_queue_empty`

```elixir
defp volume_queue_empty?(state, volume_key) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `?(state, volume_key) do` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2044: `defp volume_queue_empty`

```elixir
defp volume_queue_empty?(volume_queue) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `?(volume_queue) do` - storage volume, volume id/root или volume-level cleanup key.

### line 2048: `defp pending_dir_count`

```elixir
defp pending_dir_count(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2052: `defp inflight_volume_keys`

```elixir
defp inflight_volume_keys(state) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2061: `defp inflight_file_volume_keys`

```elixir
defp inflight_file_volume_keys(state) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2074: `defp inflight_task_count`

```elixir
defp inflight_task_count(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2080: `defp inflight_dir_task_count`

```elixir
defp inflight_dir_task_count(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2086: `defp inflight_dir_worker_count`

```elixir
defp inflight_dir_worker_count(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2092: `defp inflight_dir_volume_counts`

```elixir
defp inflight_dir_volume_counts(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2104: `defp active_task_slots`

```elixir
defp active_task_slots(%{max_active_tasks: max_active_tasks} = state)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2109: `defp active_task_slots`

```elixir
defp active_task_slots(_state), do: :unbounded
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2111: `defp worker_batch_limit`

```elixir
defp worker_batch_limit(state, %{type: type}, active_slots, dir_slots, available, budget)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2129: `defp worker_batch_limit`

```elixir
defp worker_batch_limit(state, _task, :unbounded, _dir_slots, _available, _budget), do: state.max_tasks_per_worker
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.
- `:unbounded` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2132: `defp worker_batch_limit`

```elixir
defp worker_batch_limit(state, _task, active_slots, _dir_slots, _available, _budget)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.
- `active_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2137: `defp current_worker_dir_budget`

```elixir
defp current_worker_dir_budget(%{dirs: dirs}) when is_integer(dirs) and dirs >= 0, do: dirs + 1
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2138: `defp current_worker_dir_budget`

```elixir
defp current_worker_dir_budget(_budget), do: 1
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2140: `defp max_dirs_per_worker_for_dispatch`

```elixir
defp max_dirs_per_worker_for_dispatch(%{max_active_dirs_per_volume: max_active_dirs_per_volume})
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2144: `defp max_dirs_per_worker_for_dispatch`

```elixir
defp max_dirs_per_worker_for_dispatch(state), do: state.max_dirs_per_worker
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2146: `defp available_dir_workers`

```elixir
defp available_dir_workers(available, dir_slots) when is_integer(available) and available > 0 do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2153: `defp available_dir_workers`

```elixir
defp available_dir_workers(_available, dir_slots) when is_integer(dir_slots) and dir_slots > 0, do: dir_slots
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2156: `defp available_dir_workers`

```elixir
defp available_dir_workers(_available, _dir_slots), do: 1
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2158: `defp ceil_div`

```elixir
defp ceil_div(value, divisor) when is_integer(value) and is_integer(divisor) and divisor > 0 do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `divisor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2162: `defp consume_active_task_slots`

```elixir
defp consume_active_task_slots(:unbounded, _tasks), do: :unbounded
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `:unbounded` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 2164: `defp consume_active_task_slots`

```elixir
defp consume_active_task_slots(active_slots, tasks) when is_integer(active_slots) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `active_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 2168: `defp active_dir_slots`

```elixir
defp active_dir_slots(%{max_active_dirs: max_active_dirs} = state)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2173: `defp active_dir_slots`

```elixir
defp active_dir_slots(_state), do: :unbounded
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2175: `defp consume_active_dir_slots`

```elixir
defp consume_active_dir_slots(:unbounded, _tasks), do: :unbounded
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `:unbounded` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 2177: `defp consume_active_dir_slots`

```elixir
defp consume_active_dir_slots(dir_slots, tasks) when is_integer(dir_slots) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `dir_slots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 2182: `defp consume_dir_volume_counts`

```elixir
defp consume_dir_volume_counts(dir_volume_counts, tasks, volume_key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `dir_volume_counts` - storage volume, volume id/root или volume-level cleanup key.
- `tasks` - задача cleanup/delete/rebuild или её идентификатор.
- `volume_key` - storage volume, volume id/root или volume-level cleanup key.

### line 2190: `defp dir_volume_keys_at_limit`

```elixir
defp dir_volume_keys_at_limit( %{max_active_dirs_per_volume: max_active_dirs_per_volume}, dir_volume_counts )
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir_volume_counts` - storage volume, volume id/root или volume-level cleanup key.

### line 2206: `defp dir_volume_keys_at_limit`

```elixir
defp dir_volume_keys_at_limit(_state, _dir_volume_counts), do: MapSet.new()
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_dir_volume_counts` - storage volume, volume id/root или volume-level cleanup key.

### line 2208: `defp effective_max_ops_per_drain`

```elixir
defp effective_max_ops_per_drain(%{max_active_tasks: max_active_tasks} = state)
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2213: `defp effective_max_ops_per_drain`

```elixir
defp effective_max_ops_per_drain(state), do: state.max_ops_per_drain
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2215: `defp effective_max_dirs_per_drain`

```elixir
defp effective_max_dirs_per_drain(%{max_active_dirs: max_active_dirs} = state)
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2223: `defp effective_max_dirs_per_drain`

```elixir
defp effective_max_dirs_per_drain(state), do: state.max_dirs_per_drain
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2225: `defp pending_volume_count`

```elixir
defp pending_volume_count(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2233: `defp volume_key`

```elixir
defp volume_key(%{path: path}, %{volume_roots: volume_roots}) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2241: `defp path_under_root`

```elixir
defp path_under_root?(path, root) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?(path, root) do` - путь к archive/preview/timelapse файлу или директории.

### line 2245: `defp refresh_storage_volume_limits`

```elixir
defp refresh_storage_volume_limits(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2255: `defp volume_refresh_due`

```elixir
defp volume_refresh_due?(state, now_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(state, now_ms) do` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2262: `defp refresh_storage_volume_limits_now`

```elixir
defp refresh_storage_volume_limits_now(%{max_workers_source: :storage_volumes} = state, now_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 2278: `defp refresh_storage_volume_limits_now`

```elixir
defp refresh_storage_volume_limits_now(state, now_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 2286: `defp rm_files_without_listing`

```elixir
defp rm_files_without_listing(tasks) when is_list(tasks) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 2310: `defp rm_dirs_without_listing`

```elixir
defp rm_dirs_without_listing(tasks) when is_list(tasks) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 2334: `defp rm_files_system`

```elixir
defp rm_files_system(paths, tasks) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `paths` - путь к archive/preview/timelapse файлу или директории.
- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 2347: `defp rm_dirs_system`

```elixir
defp rm_dirs_system(paths, tasks) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `paths` - путь к archive/preview/timelapse файлу или директории.
- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 2360: `defp delete_file_batch_counters`

```elixir
defp delete_file_batch_counters(tasks) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 2370: `defp delete_dir_batch_counters`

```elixir
defp delete_dir_batch_counters(tasks) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 2385: `defp delete_task`

```elixir
defp delete_task(%{type: :file} = task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2396: `defp delete_task`

```elixir
defp delete_task(%{type: :dir} = task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2405: `defp delete_task`

```elixir
defp delete_task(%{type: :empty_dir} = task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2414: `defp delete_task`

```elixir
defp delete_task(%{type: :indexed_dir} = task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2423: `defp do_delete_file_task`

```elixir
defp do_delete_file_task(%{type: :file, path: path, bytes: bytes} = task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2438: `defp do_delete_dir_task`

```elixir
defp do_delete_dir_task(%{type: :dir, path: path, bytes: bytes} = task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2458: `defp do_delete_empty_dir_task`

```elixir
defp do_delete_empty_dir_task(%{type: :empty_dir, path: path} = task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2487: `defp do_delete_indexed_dir_task`

```elixir
defp do_delete_indexed_dir_task(%{type: :indexed_dir, path: path} = task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2512: `defp delete_indexed_dir_files`

```elixir
defp delete_indexed_dir_files(%{files: files} = task) when is_list(files) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2536: `defp delete_indexed_dir_files`

```elixir
defp delete_indexed_dir_files(task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2540: `defp delete_indexed_dir_cleanup_dirs`

```elixir
defp delete_indexed_dir_cleanup_dirs(%{cleanup_dirs: dirs} = task, counters)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2551: `defp delete_indexed_dir_cleanup_dirs`

```elixir
defp delete_indexed_dir_cleanup_dirs(_task, counters), do: counters
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_task` - задача cleanup/delete/rebuild или её идентификатор.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2553: `defp delete_nonempty_indexed_dir_remainder`

```elixir
defp delete_nonempty_indexed_dir_remainder(path, task, counters, reason) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 2574: `defp empty_indexed_dir_counters`

```elixir
defp empty_indexed_dir_counters do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- Нет явных параметров.

### line 2585: `defp indexed_dir_file_path`

```elixir
defp indexed_dir_file_path(%{path: path}) when is_binary(path), do: path
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2586: `defp indexed_dir_file_path`

```elixir
defp indexed_dir_file_path(path) when is_binary(path), do: path
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 2588: `defp indexed_dir_file_bytes`

```elixir
defp indexed_dir_file_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2589: `defp indexed_dir_file_bytes`

```elixir
defp indexed_dir_file_bytes(_file), do: 0
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_file` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2591: `defp log_nonempty_indexed_dir_delete`

```elixir
defp log_nonempty_indexed_dir_delete( %{path: path, volume: %Config.Storage.Volume{} = volume, camera_name: camera_name} = task, reason )
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 2603: `defp log_nonempty_indexed_dir_delete`

```elixir
defp log_nonempty_indexed_dir_delete(%{path: path} = task, reason) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 2609: `defp task_io_volume_key`

```elixir
defp task_io_volume_key([task | _tasks]), do: task_io_volume_key(task)
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `[task | _tasks]` - задача cleanup/delete/rebuild или её идентификатор.

### line 2610: `defp task_io_volume_key`

```elixir
defp task_io_volume_key(%{io_volume_key: volume_key}), do: volume_key
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2611: `defp task_io_volume_key`

```elixir
defp task_io_volume_key(%{path: path}) when is_binary(path), do: {:path, Path.expand(path)}
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2612: `defp task_io_volume_key`

```elixir
defp task_io_volume_key(_task), do: :unknown
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2614: `defp delete_io_opts`

```elixir
defp delete_io_opts(lane, task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `lane` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2623: `defp successful_dir_delete_counters`

```elixir
defp successful_dir_delete_counters(bytes, opts) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `bytes` - размер данных/лимит в байтах или счётчик объёма.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 2637: `defp maybe_prune_empty_hour_parent_dirs`

```elixir
defp maybe_prune_empty_hour_parent_dirs(counters, %{type: :dir} = task) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2647: `defp maybe_prune_empty_hour_parent_dirs`

```elixir
defp maybe_prune_empty_hour_parent_dirs(counters, _task), do: counters
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2649: `defp prune_empty_dir_parents`

```elixir
defp prune_empty_dir_parents(%{path: path, stop_path: stop_path} = task)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2655: `defp prune_empty_dir_parents`

```elixir
defp prune_empty_dir_parents(_task), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2657: `defp prune_empty_parent_paths`

```elixir
defp prune_empty_parent_paths(paths, task) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `paths` - путь к archive/preview/timelapse файлу или директории.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2669: `defp prune_empty_hour_parent_dirs`

```elixir
defp prune_empty_hour_parent_dirs(%{path: path, hour_key: hour_key} = task)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2679: `defp prune_empty_hour_parent_dirs`

```elixir
defp prune_empty_hour_parent_dirs(_task), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 2681: `defp hour_dir_delete_task`

```elixir
defp hour_dir_delete_task?(%{metric: metric}) when metric in [:hour_dir, "hour_dir"], do: true
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(%{metric: metric})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2682: `defp hour_dir_delete_task`

```elixir
defp hour_dir_delete_task?(_task), do: false
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_task)` - задача cleanup/delete/rebuild или её идентификатор.

### line 2684: `defp hour_parent_cleanup_paths`

```elixir
defp hour_parent_cleanup_paths(path, hour_key) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `hour_key` - hour key/path или hour-level retention/index record.

### line 2709: `defp parent_cleanup_paths`

```elixir
defp parent_cleanup_paths(path, stop_dir) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `stop_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2720: `defp delete_batch_metrics`

```elixir
defp delete_batch_metrics({:batch, results}) when is_list(results) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `{:batch, results}` - очередь или batch элементов, обрабатываемых вместе.

### line 2727: `defp delete_batch_metrics`

```elixir
defp delete_batch_metrics(_result), do: %{}
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2729: `defp delete_task_metrics`

```elixir
defp delete_task_metrics({:ok, counters}) when is_map(counters) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `{:ok, counters}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2733: `defp delete_task_metrics`

```elixir
defp delete_task_metrics(_result), do: %{}
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2735: `defp merge_delete_counters`

```elixir
defp merge_delete_counters(acc, counters) when is_map(counters) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2747: `defp int_counter`

```elixir
defp int_counter(counters, key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 2754: `defp unsafe_rm_rf_path`

```elixir
defp unsafe_rm_rf_path?("/"), do: true
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?("/")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2755: `defp unsafe_rm_rf_path`

```elixir
defp unsafe_rm_rf_path?(path) when path in ["", ".", ".."], do: true
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?(path)` - путь к archive/preview/timelapse файлу или директории.

### line 2756: `defp unsafe_rm_rf_path`

```elixir
defp unsafe_rm_rf_path?(_path), do: false
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?(_path)` - путь к archive/preview/timelapse файлу или директории.

### line 2758: `defp apply_successful_delete`

```elixir
defp apply_successful_delete(state, task, counters, opts \\ []) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 2768: `defp maybe_drop_child_file_tasks_after_dir_delete`

```elixir
defp maybe_drop_child_file_tasks_after_dir_delete( state, %{type: type, path: path}, counters )
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2781: `defp maybe_drop_child_file_tasks_after_dir_delete`

```elixir
defp maybe_drop_child_file_tasks_after_dir_delete(state, _task, _counters), do: state
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.
- `_counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2783: `defp maybe_enqueue_dir_index_tombstone`

```elixir
defp maybe_enqueue_dir_index_tombstone(state, %{type: type} = task, counters, opts)
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 2803: `defp maybe_enqueue_dir_index_tombstone`

```elixir
defp maybe_enqueue_dir_index_tombstone(state, _task, _counters, _opts), do: state
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.
- `_counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 2805: `defp collect_dir_index_change`

```elixir
defp collect_dir_index_change(%{type: type} = task, counters, state, changes, skipped)
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `skipped` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2817: `defp collect_dir_index_change`

```elixir
defp collect_dir_index_change(_task, _counters, _state, changes, skipped), do: {changes, skipped}
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_task` - задача cleanup/delete/rebuild или её идентификатор.
- `_counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `skipped` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2820: `defp dir_index_tombstone_required`

```elixir
defp dir_index_tombstone_required?(counters) when is_map(counters) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `?(counters)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2825: `defp dir_index_tombstone_required`

```elixir
defp dir_index_tombstone_required?(_counters), do: false
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `?(_counters)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2827: `defp enqueue_dir_index_tombstones`

```elixir
defp enqueue_dir_index_tombstones(state, []), do: state
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2829: `defp enqueue_dir_index_tombstones`

```elixir
defp enqueue_dir_index_tombstones(state, changes) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2855: `defp merge_dir_index_changes`

```elixir
defp merge_dir_index_changes(changes) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2897: `defp normalize_deletes_by_camera`

```elixir
defp normalize_deletes_by_camera(deletes_by_camera) when is_map(deletes_by_camera) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `deletes_by_camera` - имя камеры, camera config или camera-level cleanup key.

### line 2903: `defp normalize_deletes_by_camera`

```elixir
defp normalize_deletes_by_camera(_deletes_by_camera), do: %{}
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_deletes_by_camera` - имя камеры, camera config или camera-level cleanup key.

### line 2905: `defp dir_index_change_hour_count`

```elixir
defp dir_index_change_hour_count(changes) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2915: `defp missing_hour_dir_index_change`

```elixir
defp missing_hour_dir_index_change(%{path: path}, %{volume_roots: volume_roots})
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2934: `defp missing_hour_dir_index_change`

```elixir
defp missing_hour_dir_index_change(_task, _state), do: :ignore
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_task` - задача cleanup/delete/rebuild или её идентификатор.
- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 2936: `defp missing_hour_dir_index_change_for_parts`

```elixir
defp missing_hour_dir_index_change_for_parts(parts, volume_id, root) when length(parts) >= 5 do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_id` - storage volume, volume id/root или volume-level cleanup key.
- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2959: `defp missing_hour_dir_index_change_for_parts`

```elixir
defp missing_hour_dir_index_change_for_parts(_parts, _volume_id, _root), do: :ignore
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume_id` - storage volume, volume id/root или volume-level cleanup key.
- `_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2961: `defp valid_hour_key_parts`

```elixir
defp valid_hour_key_parts?([year, month, day, hour]) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?([year, month, day, hour]) do` - hour key/path или hour-level retention/index record.

### line 2966: `defp valid_hour_key_parts`

```elixir
defp valid_hour_key_parts?(_parts), do: false
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?(_parts)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2968: `defp fixed_digits`

```elixir
defp fixed_digits?(value, count) when is_binary(value) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(value, count)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2972: `defp fixed_digits`

```elixir
defp fixed_digits?(_value, _count), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_value, _count)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2974: `defp apply_delete_counters`

```elixir
defp apply_delete_counters(state, task, counters) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3003: `defp unknown_size_dir_delete`

```elixir
defp unknown_size_dir_delete?(%{type: type, bytes: bytes}, dirs)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(%{type: type, bytes: bytes}, dirs)` - размер данных/лимит в байтах или счётчик объёма.

### line 3008: `defp unknown_size_dir_delete`

```elixir
defp unknown_size_dir_delete?(_task, _dirs), do: false
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_task, _dirs)` - задача cleanup/delete/rebuild или её идентификатор.

### line 3010: `defp hour_dir_delete`

```elixir
defp hour_dir_delete?(%{type: type, metric: metric}, dirs, _state)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(%{type: type, metric: metric}, dirs, _state)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 3014: `defp hour_dir_delete`

```elixir
defp hour_dir_delete?(%{type: :dir} = task, dirs, state) when dirs > 0 do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(%{type: :dir}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3018: `defp hour_dir_delete`

```elixir
defp hour_dir_delete?(_task, _dirs, _state), do: false
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_task, _dirs, _state)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 3020: `defp put_completed_key`

```elixir
defp put_completed_key(state, %{type: :file}) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3029: `defp put_completed_key`

```elixir
defp put_completed_key(state, %{type: type, path: path}) when type in [:dir, :indexed_dir] do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3057: `defp put_completed_key`

```elixir
defp put_completed_key(state, _task), do: state
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 3059: `defp completed_key`

```elixir
defp completed_key?(state, key), do: Map.has_key?(state.completed_keys, key)
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?(state, key)` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 3061: `defp prune_completed_cache`

```elixir
defp prune_completed_cache(state, now_ms \\ System.monotonic_time(:millisecond)) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3081: `defp trim_completed_cache`

```elixir
defp trim_completed_cache(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 3102: `defp file_bytes`

```elixir
defp file_bytes(_path, bytes) when is_integer(bytes) and bytes > 0, do: bytes
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_path` - путь к archive/preview/timelapse файлу или директории.
- `bytes` - размер данных/лимит в байтах или счётчик объёма.

### line 3104: `defp file_bytes`

```elixir
defp file_bytes(_path, _bytes) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_path` - путь к archive/preview/timelapse файлу или директории.
- `_bytes` - размер данных/лимит в байтах или счётчик объёма.

### line 3113: `defp normalize_task`

```elixir
defp normalize_task(%{type: type, path: path} = task)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 3121: `defp valid_task`

```elixir
defp valid_task?(%{type: type, path: path})
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(%{type: type, path: path})` - путь к archive/preview/timelapse файлу или директории.

### line 3125: `defp valid_task`

```elixir
defp valid_task?(_task), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_task)` - задача cleanup/delete/rebuild или её идентификатор.

### line 3127: `defp trace_delete_queue_enqueued`

```elixir
defp trace_delete_queue_enqueued(type, task, key) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 3143: `defp trace_delete_queue_deleted`

```elixir
defp trace_delete_queue_deleted(task, counters) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3152: `defp trace_delete_queue_failed`

```elixir
defp trace_delete_queue_failed(task, reason) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 3160: `defp delete_trace_kind`

```elixir
defp delete_trace_kind(:file), do: :delete_file
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `:file` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3161: `defp delete_trace_kind`

```elixir
defp delete_trace_kind(:dir), do: :delete_dir
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `:dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3162: `defp delete_trace_kind`

```elixir
defp delete_trace_kind(:empty_dir), do: :delete_dir
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `:empty_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3163: `defp delete_trace_kind`

```elixir
defp delete_trace_kind(:indexed_dir), do: :delete_dir
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `:indexed_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3164: `defp delete_trace_kind`

```elixir
defp delete_trace_kind(_type), do: :delete_file
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3166: `defp delete_trace_object`

```elixir
defp delete_trace_object(task) when is_map(task) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 3177: `defp dir_task`

```elixir
defp dir_task?(%{type: type}) when type in [:dir, :empty_dir, :indexed_dir], do: true
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(%{type: type})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3178: `defp dir_task`

```elixir
defp dir_task?(_task), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_task)` - задача cleanup/delete/rebuild или её идентификатор.

### line 3180: `defp maybe_put_stop_path`

```elixir
defp maybe_put_stop_path(task, stop_path) when is_binary(stop_path), do: Map.put(task, :stop_path, stop_path)
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `stop_path` - путь к archive/preview/timelapse файлу или директории.

### line 3183: `defp maybe_put_stop_path`

```elixir
defp maybe_put_stop_path(task, _stop_path), do: task
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `_stop_path` - путь к archive/preview/timelapse файлу или директории.

### line 3185: `defp normalize_stop_path`

```elixir
defp normalize_stop_path(%{stop_path: stop_path} = task) when is_binary(stop_path), do: Map.put(task, :stop_path, Path.expand(stop_path))
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 3188: `defp normalize_stop_path`

```elixir
defp normalize_stop_path(task), do: task
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 3190: `defp schedule_drain`

```elixir
defp schedule_drain(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 3211: `defp drain_schedule`

```elixir
defp drain_schedule(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 3228: `defp fast_drain_interval_ms`

```elixir
defp fast_drain_interval_ms(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 3232: `defp dir_only_pending_tasks`

```elixir
defp dir_only_pending_tasks?(state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(state) do` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 3236: `defp put_drain_timer`

```elixir
defp put_drain_timer(state, delay_ms, mode) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3240: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: nil} = state), do: state
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 3242: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: timer_ref} = state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 3247: `defp max_workers_option`

```elixir
defp max_workers_option(opts) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 3273: `defp storage_volume_worker_defaults`

```elixir
defp storage_volume_worker_defaults do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 3279: `defp storage_volume_roots`

```elixir
defp storage_volume_roots do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 3292: `defp valid_volume_root`

```elixir
defp valid_volume_root?(%{id: id, root: root, enabled: enabled})
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(%{id: id, root: root, enabled: enabled})` - ключ или идентификатор cleanup/index/delete сущности.

### line 3297: `defp valid_volume_root`

```elixir
defp valid_volume_root?(_volume), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_volume)` - storage volume, volume id/root или volume-level cleanup key.

### line 3299: `defp option_ms`

```elixir
defp option_ms(opts, key, env_key, default, min) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `env_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3305: `defp option_int`

```elixir
defp option_int(opts, key, env_key, default, min) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `env_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3311: `defp option_bool`

```elixir
defp option_bool(opts, key, env_key, default) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `env_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3317: `defp configured_int`

```elixir
defp configured_int(env_key, default) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `env_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3324: `defp configured_bool`

```elixir
defp configured_bool(env_key, default) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `env_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3331: `defp env_name`

```elixir
defp env_name(env_key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `env_key` - ключ или идентификатор cleanup/index/delete сущности.

### line 3335: `defp env_int`

```elixir
defp env_int(name) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3351: `defp normalize_int`

```elixir
defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3353: `defp normalize_int`

```elixir
defp normalize_int(value, default, min) when is_binary(value) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3360: `defp normalize_int`

```elixir
defp normalize_int(_value, default, min), do: max(default, min)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3362: `defp normalize_bool`

```elixir
defp normalize_bool(value, _default) when is_boolean(value), do: value
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3364: `defp normalize_bool`

```elixir
defp normalize_bool(value, _default) when is_binary(value), do: value in ["1", "true", "TRUE", "yes", "YES"]
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3367: `defp normalize_bool`

```elixir
defp normalize_bool(_value, default), do: default
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
