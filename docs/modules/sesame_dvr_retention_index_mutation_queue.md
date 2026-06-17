# `SesameDvr.Retention.IndexMutationQueue`

Очередь index feedback/tombstones от retention/delete paths.

- Исходник: `lib/sesame_dvr/retention/index_mutation_queue.ex`
- Функций/клауза: 113

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Очередь index feedback/tombstones от retention/delete paths. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в retention/delete pipeline.

## Функции

### line 28: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/queue/worker процесс модуля.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 32: `def pid`

```elixir
def pid, do: Process.whereis(__MODULE__)
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- Нет явных параметров.

### line 34: `def enqueue`

```elixir
def enqueue(changes) when is_map(changes), do: enqueue(Map.values(changes))
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 36: `def enqueue`

```elixir
def enqueue(changes) when is_list(changes) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 54: `def flush`

```elixir
def flush(timeout_or_opts \\ 60_000)
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `timeout_or_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 56: `def flush`

```elixir
def flush(opts) when is_list(opts) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 61: `def flush`

```elixir
def flush(timeout) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 65: `def flush`

```elixir
def flush(timeout, opts) when is_list(opts) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 88: `def stats`

```elixir
def stats(timeout_or_opts \\ 5_000)
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `timeout_or_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 90: `def stats`

```elixir
def stats(opts) when is_list(opts) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 106: `def stats`

```elixir
def stats(timeout), do: stats(timeout: timeout)
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 108: `def update_runtime`

```elixir
def update_runtime(updates, timeout \\ 5_000) when is_map(updates) do
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.

### line 136: `defp flush_materializers`

```elixir
defp flush_materializers(timeout, opts) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 142: `def retention_writer_id_for`

```elixir
def retention_writer_id_for(%Volume{} = volume, camera) when is_binary(camera) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera` - имя камеры, camera config или camera-level cleanup key.

### line 148: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 191: `def terminate`

```elixir
def terminate(_reason, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `_reason` - причина pause/failure/retry или ошибка операции.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 197: `def handle_cast`

```elixir
def handle_cast({:enqueue, []}, state), do: {:noreply, state}
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:enqueue, []}` - очередь или batch элементов, обрабатываемых вместе.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 199: `def handle_cast`

```elixir
def handle_cast({:enqueue, mutations}, state) when is_list(mutations) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:enqueue, mutations}` - очередь или batch элементов, обрабатываемых вместе.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 209: `def handle_call`

```elixir
def handle_call(:flush, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:flush` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 222: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:stats` - структура runtime counters/timings для Dashboard/API.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 246: `def handle_call`

```elixir
def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:update_runtime, updates}` - timestamp/deadline/cutoff для retention или TTL логики.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 251: `def handle_info`

```elixir
def handle_info(:flush_mutations, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:flush_mutations` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 270: `def handle_info`

```elixir
def handle_info({:EXIT, pid, reason}, state) when is_pid(pid) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:EXIT, pid, reason}` - причина pause/failure/retry или ошибка операции.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 274: `def handle_info`

```elixir
def handle_info({:EXIT, _port, :normal}, state), do: {:noreply, state}
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:EXIT, _port, :normal}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 276: `defp reply_after_flush`

```elixir
defp reply_after_flush(reply, state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `reply` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 286: `defp noreply_after_flush`

```elixir
defp noreply_after_flush(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 296: `defp after_flush`

```elixir
defp after_flush(state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 301: `defp split_change`

```elixir
defp split_change(%{volume: %Volume{} = volume, deletes_by_camera: deletes, upserts: upserts}) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 330: `defp split_change`

```elixir
defp split_change(_other), do: []
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 332: `defp normalize_deletes_by_camera`

```elixir
defp normalize_deletes_by_camera(deletes) when is_map(deletes) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `deletes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 349: `defp normalize_deletes_by_camera`

```elixir
defp normalize_deletes_by_camera(_deletes), do: []
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_deletes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 351: `defp normalize_upserts`

```elixir
defp normalize_upserts(upserts) when is_map(upserts), do: upserts |> Map.values() |> normalize_upserts()
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `upserts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 354: `defp normalize_upserts`

```elixir
defp normalize_upserts(upserts) when is_list(upserts) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `upserts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 366: `defp normalize_upserts`

```elixir
defp normalize_upserts(_upserts), do: []
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_upserts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 368: `defp normalize_hour_keys`

```elixir
defp normalize_hour_keys(%MapSet{} = hour_keys), do: MapSet.to_list(hour_keys)
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `hour_keys` - hour key/path или hour-level retention/index record.

### line 369: `defp normalize_hour_keys`

```elixir
defp normalize_hour_keys(hour_keys) when is_list(hour_keys), do: hour_keys
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `hour_keys` - hour key/path или hour-level retention/index record.

### line 370: `defp normalize_hour_keys`

```elixir
defp normalize_hour_keys(hour_key) when is_binary(hour_key), do: [hour_key]
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `hour_key` - hour key/path или hour-level retention/index record.

### line 371: `defp normalize_hour_keys`

```elixir
defp normalize_hour_keys(_hour_keys), do: []
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `_hour_keys` - hour key/path или hour-level retention/index record.

### line 373: `defp merge_mutations`

```elixir
defp merge_mutations(state, mutations) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `mutations` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 381: `defp merge_camera_mutation`

```elixir
defp merge_camera_mutation(left, right) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 389: `defp coalesce_upserts`

```elixir
defp coalesce_upserts(upserts) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `upserts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 402: `defp newer_upsert`

```elixir
defp newer_upsert(existing, incoming) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `incoming` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 419: `defp upsert_generation`

```elixir
defp upsert_generation(%{hour_index: %{generation: generation}}) when is_integer(generation), do: generation
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 422: `defp upsert_generation`

```elixir
defp upsert_generation(_upsert), do: nil
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_upsert` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 424: `defp mutation_key`

```elixir
defp mutation_key(%{volume: %Volume{} = volume, camera: camera}) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 428: `defp flush_mutations`

```elixir
defp flush_mutations(%{mutations: mutations} = state) when map_size(mutations) == 0 do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 432: `defp flush_mutations`

```elixir
defp flush_mutations(%{mutations: mutations} = state) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 449: `defp record_flush_duration`

```elixir
defp record_flush_duration(state, started_ms) when is_integer(started_ms) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 458: `defp apply_mutations`

```elixir
defp apply_mutations(mutations, state) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `mutations` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 470: `defp apply_mutation`

```elixir
defp apply_mutation(%{volume: %Volume{}} = mutation, state), do: do_apply_mutation(mutation, state)
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `mutation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 473: `defp do_apply_mutation`

```elixir
defp do_apply_mutation(%{volume: %Volume{} = volume} = mutation, _state) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 509: `defp empty_diagnostics`

```elixir
defp empty_diagnostics do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- Нет явных параметров.

### line 520: `defp merge_diagnostics`

```elixir
defp merge_diagnostics(left, right) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 534: `defp apply_diagnostics`

```elixir
defp apply_diagnostics(state, diagnostics) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `diagnostics` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 547: `defp cache_latest_hour_states`

```elixir
defp cache_latest_hour_states(%Volume{id: volume_id}, upserts, opts) when is_list(upserts) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level cleanup key.
- `upserts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 571: `defp cache_deleted_hour_states`

```elixir
defp cache_deleted_hour_states(%Volume{} = volume, camera, hour_keys, opts)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera` - имя камеры, camera config или camera-level cleanup key.
- `hour_keys` - hour key/path или hour-level retention/index record.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 594: `defp cache_deleted_hour_states`

```elixir
defp cache_deleted_hour_states(_volume, _camera, _hour_keys, _opts), do: :ok
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera` - имя камеры, camera config или camera-level cleanup key.
- `_hour_keys` - hour key/path или hour-level retention/index record.
- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 596: `defp cache_retention_catalog_deleted_hours`

```elixir
defp cache_retention_catalog_deleted_hours(%Volume{} = volume, camera, hour_keys) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera` - имя камеры, camera config или camera-level cleanup key.
- `hour_keys` - hour key/path или hour-level retention/index record.

### line 600: `defp cache_retention_catalog_deleted_hours`

```elixir
defp cache_retention_catalog_deleted_hours(_volume, _camera, _hour_keys), do: :ok
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera` - имя камеры, camera config или camera-level cleanup key.
- `_hour_keys` - hour key/path или hour-level retention/index record.

### line 602: `defp cache_update_opts`

```elixir
defp cache_update_opts(opts, %{skip_volume_index?: true}), do: Keyword.put(opts, :skip_volume_index, true)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 605: `defp cache_update_opts`

```elixir
defp cache_update_opts(opts, _update), do: opts
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `_update` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 607: `defp apply_runtime_updates`

```elixir
defp apply_runtime_updates(state, updates) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 630: `defp hour_path_for_deleted_key`

```elixir
defp hour_path_for_deleted_key(camera_path, hour_key)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `camera_path` - имя камеры, camera config или camera-level cleanup key.
- `hour_key` - hour key/path или hour-level retention/index record.

### line 645: `defp hour_path_for_deleted_key`

```elixir
defp hour_path_for_deleted_key(_camera_path, _hour_key), do: :error
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_camera_path` - имя камеры, camera config или camera-level cleanup key.
- `_hour_key` - hour key/path или hour-level retention/index record.

### line 647: `defp retention_writer_id`

```elixir
defp retention_writer_id(volume, shard_index) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `shard_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 651: `defp schedule_retry`

```elixir
defp schedule_retry(state, delay_ms), do: schedule_flush(state, delay_ms, force_window?: false)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 653: `defp schedule_flush`

```elixir
defp schedule_flush(state, delay_ms, opts \\ [])
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 655: `defp schedule_flush`

```elixir
defp schedule_flush(%{timer_ref: nil} = state, delay_ms, opts) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 677: `defp schedule_flush`

```elixir
defp schedule_flush(state, _delay_ms, _opts), do: state
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 679: `defp stagger_flush_delay_ms`

```elixir
defp stagger_flush_delay_ms(delay_ms, state, now_ms, dirty_since_ms, opts)
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 697: `defp stagger_flush_delay_ms`

```elixir
defp stagger_flush_delay_ms(delay_ms, _state, _now_ms, _dirty_since_ms, _opts), do: delay_ms
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 700: `defp flush_delay_with_force_window`

```elixir
defp flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, force_ms, true)
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 704: `defp flush_delay_with_force_window`

```elixir
defp flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, _force_ms, false), do: delay_ms
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 707: `defp flush_delay_with_force_window`

```elixir
defp flush_delay_with_force_window(delay_ms, now_ms, dirty_since_ms, force_ms, true) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 712: `defp force_window_remaining_ms`

```elixir
defp force_window_remaining_ms(force_ms, now_ms, dirty_since_ms)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 717: `defp force_window_remaining_ms`

```elixir
defp force_window_remaining_ms(_force_ms, _now_ms, _dirty_since_ms), do: :infinity
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 719: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: nil} = state), do: state
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 721: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: timer_ref} = state) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 726: `defp running_shards`

```elixir
defp running_shards do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 732: `defp call_shards`

```elixir
defp call_shards(shards, message, timeout, fallback_fun, source) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `shards` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.
- `fallback_fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 751: `defp aggregate_stats`

```elixir
defp aggregate_stats(shard_stats, include_shards?) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `shard_stats` - структура runtime counters/timings для Dashboard/API.
- `include_shards?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 782: `defp maybe_put_shard_stats`

```elixir
defp maybe_put_shard_stats(aggregate, stats, true), do: Map.put(aggregate, :shards, stats)
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `aggregate` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stats` - структура runtime counters/timings для Dashboard/API.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 783: `defp maybe_put_shard_stats`

```elixir
defp maybe_put_shard_stats(aggregate, _stats, false), do: aggregate
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `aggregate` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_stats` - структура runtime counters/timings для Dashboard/API.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 785: `defp normalize_shard_stats`

```elixir
defp normalize_shard_stats(%{} = stats), do: stats
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `stats` - структура runtime counters/timings для Dashboard/API.

### line 786: `defp normalize_shard_stats`

```elixir
defp normalize_shard_stats(:ok), do: %{pending: 0, running: true}
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `:ok` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 787: `defp normalize_shard_stats`

```elixir
defp normalize_shard_stats(_other), do: %{pending: 0, running: false, error: :bad_stats}
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 789: `defp sum_stats`

```elixir
defp sum_stats(stats, key) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `stats` - структура runtime counters/timings для Dashboard/API.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 793: `defp max_stats`

```elixir
defp max_stats(stats, key) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `stats` - структура runtime counters/timings для Dashboard/API.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 799: `defp int_stat`

```elixir
defp int_stat(stat, key) when is_map(stat) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `stat` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 806: `defp int_stat`

```elixir
defp int_stat(_stat, _key), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_stat` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор cleanup/index/delete сущности.

### line 808: `defp shard_stats_fallback`

```elixir
defp shard_stats_fallback(index, pid) do
```

**Роль.** формирует runtime статистику для Dashboard/API.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `pid` - ключ или идентификатор cleanup/index/delete сущности.

### line 819: `defp shard_flush_fallback`

```elixir
defp shard_flush_fallback(_index, _pid), do: {:error, :timeout}
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_pid` - ключ или идентификатор cleanup/index/delete сущности.

### line 821: `defp process_info_value`

```elixir
defp process_info_value(pid, key, default) when is_pid(pid) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `pid` - ключ или идентификатор cleanup/index/delete сущности.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 828: `defp process_info_value`

```elixir
defp process_info_value(_pid, _key, default), do: default
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_pid` - ключ или идентификатор cleanup/index/delete сущности.
- `_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 830: `defp maybe_start_auxiliary_shards`

```elixir
defp maybe_start_auxiliary_shards(opts, 0, shard_count) when shard_count > 1 do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 851: `defp maybe_start_auxiliary_shards`

```elixir
defp maybe_start_auxiliary_shards(_opts, _shard_index, _shard_count), do: %{}
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `_shard_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 853: `defp start_auxiliary_shard`

```elixir
defp start_auxiliary_shard(index, shard_count, opts) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 868: `defp maybe_restart_auxiliary_shard`

```elixir
defp maybe_restart_auxiliary_shard(%{auxiliary_shards: shards} = state, pid, reason) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.
- `pid` - ключ или идентификатор cleanup/index/delete сущности.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 894: `defp mutation_shard_index`

```elixir
defp mutation_shard_index(_mutation, shard_count) when shard_count <= 1, do: 0
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_mutation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 896: `defp mutation_shard_index`

```elixir
defp mutation_shard_index(mutation, shard_count) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `mutation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 902: `defp shard_count`

```elixir
defp shard_count do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.

### line 908: `defp shard_name`

```elixir
defp shard_name(0), do: __MODULE__
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 910: `defp shard_name`

```elixir
defp shard_name(index) when is_integer(index) and index > 0 do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 914: `defp cast_shard`

```elixir
defp cast_shard(shard_index, message) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `shard_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 921: `defp safe_call`

```elixir
defp safe_call(index, pid, message, timeout, fallback, source) when is_pid(pid) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `pid` - ключ или идентификатор cleanup/index/delete сущности.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 932: `defp safe_call`

```elixir
defp safe_call(index, pid, message, timeout, fallback, source) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `pid` - ключ или идентификатор cleanup/index/delete сущности.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 937: `defp log_shard_call_fallback`

```elixir
defp log_shard_call_fallback(index, pid, message, timeout, reason, source) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `pid` - ключ или идентификатор cleanup/index/delete сущности.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.
- `reason` - причина pause/failure/retry или ошибка операции.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 946: `defp shard_fallback_meta`

```elixir
defp shard_fallback_meta(index, pid, message, timeout, reason, source) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `pid` - ключ или идентификатор cleanup/index/delete сущности.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа, flush/drain или worker операции в миллисекундах.
- `reason` - причина pause/failure/retry или ошибка операции.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 968: `defp option_int`

```elixir
defp option_int(opts, key, default, min) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 974: `defp normalize_int`

```elixir
defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 976: `defp normalize_int`

```elixir
defp normalize_int(value, default, min) when is_binary(value) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 983: `defp normalize_int`

```elixir
defp normalize_int(_value, default, min), do: max(default, min)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 985: `defp maybe_shrink_heap`

```elixir
defp maybe_shrink_heap do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- Нет явных параметров.
