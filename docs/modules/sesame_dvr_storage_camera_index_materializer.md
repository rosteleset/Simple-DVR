# `SesameDvr.Storage.CameraIndexMaterializer`

Асинхронный materializer, применяющий HourIndex deltas к CameraIndex `.cidx` и передающий camera summaries в VolumeIndex stage.

- Исходник: `lib/sesame_dvr/storage/camera_index_materializer.ex`
- Функций/клауза: 137

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Асинхронный materializer, применяющий HourIndex deltas к CameraIndex `.cidx` и передающий camera summaries в VolumeIndex stage. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в каскаде индексов.

## Функции

### line 31: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 35: `def enqueue`

```elixir
def enqueue(changes) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `changes` - pending/applied delta или изменение для materializer cascade.

### line 41: `def enqueue_deferred`

```elixir
def enqueue_deferred(changes), do: enqueue(changes)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `changes` - pending/applied delta или изменение для materializer cascade.

### line 43: `def flush`

```elixir
def flush(timeout_or_opts \\ 60_000)
```

**Роль.** дожидается materializer drain.

**Параметры.**

- `timeout_or_opts` - keyword/options map с writer/cache/runtime flags.

### line 45: `def flush`

```elixir
def flush(opts) when is_list(opts) do
```

**Роль.** дожидается materializer drain.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 50: `def flush`

```elixir
def flush(timeout) do
```

**Роль.** дожидается materializer drain.

**Параметры.**

- `timeout` - временной параметр/возраст/задержка в миллисекундах.

### line 57: `def drain_once`

```elixir
def drain_once(timeout_or_opts \\ 60_000)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `timeout_or_opts` - keyword/options map с writer/cache/runtime flags.

### line 59: `def drain_once`

```elixir
def drain_once(opts) when is_list(opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 64: `def drain_once`

```elixir
def drain_once(timeout) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `timeout` - временной параметр/возраст/задержка в миллисекундах.

### line 71: `def update_runtime`

```elixir
def update_runtime(updates, timeout \\ 2_000) when is_map(updates) do
```

**Роль.** меняет runtime параметры materializer.

**Параметры.**

- `updates` - пачка upsert/delete изменений.
- `timeout` - временной параметр/возраст/задержка в миллисекундах.

### line 80: `def update_runtime_async`

```elixir
def update_runtime_async(updates) when is_map(updates) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `updates` - пачка upsert/delete изменений.

### line 94: `def stats`

```elixir
def stats(_timeout \\ 5_000) do
```

**Роль.** возвращает cached stats materializer.

**Параметры.**

- `timeout` - временной параметр/возраст/задержка в миллисекундах.

### line 103: `def pid`

```elixir
def pid, do: Process.whereis(__MODULE__)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.** Нет явных параметров.

### line 106: `def init`

```elixir
def init(opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 214: `def terminate`

```elixir
def terminate(_reason, state) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `reason` - причина ошибки/fallback/retry.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 220: `def handle_call`

```elixir
def handle_call({:enqueue, changes}, _from, state) when is_list(changes) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:enqueue, changes}` - pending/applied delta или изменение для materializer cascade.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 224: `def handle_call`

```elixir
def handle_call(:flush, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:flush` - аргумент функции; конкретный смысл задаётся pattern match/guard `:flush`.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 246: `def handle_call`

```elixir
def handle_call(:drain_once, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:drain_once` - аргумент функции; конкретный смысл задаётся pattern match/guard `:drain_once`.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 268: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:stats` - карта timing/counter статистики.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 273: `def handle_call`

```elixir
def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:update_runtime, updates}` - пачка upsert/delete изменений.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 279: `def handle_cast`

```elixir
def handle_cast({:enqueue, changes}, state) when is_list(changes) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:enqueue, changes}` - pending/applied delta или изменение для materializer cascade.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 284: `def handle_cast`

```elixir
def handle_cast({:update_runtime, updates}, state) when is_map(updates) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:update_runtime, updates}` - пачка upsert/delete изменений.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 289: `def handle_info`

```elixir
def handle_info(:materialize, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:materialize` - аргумент функции; конкретный смысл задаётся pattern match/guard `:materialize`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 313: `def handle_info`

```elixir
def handle_info({:DOWN, monitor_ref, :process, _pid, reason}, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:DOWN, monitor_ref, :process, _pid, reason}` - причина ошибки/fallback/retry.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 327: `defp replay_dirty_journal`

```elixir
defp replay_dirty_journal do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 350: `defp public_stats`

```elixir
defp public_stats(state) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 426: `defp cached_stats`

```elixir
defp cached_stats do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 439: `defp write_cached_stats`

```elixir
defp write_cached_stats(state) do
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 444: `defp apply_runtime_updates`

```elixir
defp apply_runtime_updates(state, updates) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `updates` - пачка upsert/delete изменений.

### line 458: `defp patch_cached_runtime`

```elixir
defp patch_cached_runtime(updates) do
```

**Роль.** готовит или применяет patch existing durable index.

**Параметры.**

- `updates` - пачка upsert/delete изменений.

### line 488: `defp patch_cached_worker_activity`

```elixir
defp patch_cached_worker_activity(active_workers, max_workers) do
```

**Роль.** готовит или применяет patch existing durable index.

**Параметры.**

- `active_workers` - аргумент функции; конкретный смысл задаётся pattern match/guard `active_workers`.
- `max_workers` - аргумент функции; конкретный смысл задаётся pattern match/guard `max_workers`.

### line 508: `defp ensure_stats_table`

```elixir
defp ensure_stats_table do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 522: `defp refresh_pending_stats`

```elixir
defp refresh_pending_stats(stats) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `stats` - карта timing/counter статистики.

### line 533: `defp flush_pending`

```elixir
defp flush_pending(state) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 569: `defp materialize_slice`

```elixir
defp materialize_slice(state) do
```

**Роль.** выбирает slice dirty camera deltas.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 612: `defp apply_delta_keys`

```elixir
defp apply_delta_keys(keys, state, opts \\ []) when is_list(keys) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `keys` - key или список keys для cache/index lookup.
- `state` - внутреннее состояние GenServer/materializer/cache.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 656: `defp dispatch_worker_chunks`

```elixir
defp dispatch_worker_chunks(assignments, %Config{} = config) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `assignments` - аргумент функции; конкретный смысл задаётся pattern match/guard `assignments`.
- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.

### line 672: `defp await_worker_results`

```elixir
defp await_worker_results(pending, state, stats) when map_size(pending) == 0, do: {nil, stats, state}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `pending`.
- `state` - внутреннее состояние GenServer/materializer/cache.
- `stats` - карта timing/counter статистики.

### line 675: `defp await_worker_results`

```elixir
defp await_worker_results(pending, state, stats) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `pending`.
- `state` - внутреннее состояние GenServer/materializer/cache.
- `stats` - карта timing/counter статистики.

### line 705: `defp await_worker_results_with_error`

```elixir
defp await_worker_results_with_error(pending, state, error, stats) when map_size(pending) == 0, do: {error, stats, state}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `pending`.
- `state` - внутреннее состояние GenServer/materializer/cache.
- `error` - причина ошибки/fallback/retry.
- `stats` - карта timing/counter статистики.

### line 708: `defp await_worker_results_with_error`

```elixir
defp await_worker_results_with_error(pending, state, error, stats) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `pending`.
- `state` - внутреннее состояние GenServer/materializer/cache.
- `error` - причина ошибки/fallback/retry.
- `stats` - карта timing/counter статистики.

### line 730: `defp merge_worker_result`

```elixir
defp merge_worker_result({:ok, worker_stats}, error, acc) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `{:ok, worker_stats}` - карта timing/counter статистики.
- `error` - причина ошибки/fallback/retry.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 734: `defp merge_worker_result`

```elixir
defp merge_worker_result({{:error, reason}, worker_stats}, nil, acc) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `{{:error, reason}, worker_stats}` - карта timing/counter статистики.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 738: `defp merge_worker_result`

```elixir
defp merge_worker_result({{:error, _reason}, worker_stats}, error, acc) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `{{:error, _reason}, worker_stats}` - карта timing/counter статистики.
- `error` - причина ошибки/fallback/retry.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 742: `defp merge_worker_result`

```elixir
defp merge_worker_result({:error, reason}, nil, acc), do: {{:error, reason}, acc}
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `{:error, reason}` - причина ошибки/fallback/retry.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 743: `defp merge_worker_result`

```elixir
defp merge_worker_result({:error, _reason}, error, acc), do: {error, acc}
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `{:error, _reason}` - причина ошибки/fallback/retry.
- `error` - причина ошибки/fallback/retry.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 745: `defp pending_request_for_worker`

```elixir
defp pending_request_for_worker(pending, nil), do: {nil, pending}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `pending`.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 747: `defp pending_request_for_worker`

```elixir
defp pending_request_for_worker(pending, %{pid: pid}) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `pending`.
- `%{pid: pid}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{pid: pid}`.

### line 754: `defp ensure_worker_pool`

```elixir
defp ensure_worker_pool(state, worker_limit) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `worker_limit` - аргумент функции; конкретный смысл задаётся pattern match/guard `worker_limit`.

### line 778: `defp start_worker`

```elixir
defp start_worker(worker_id) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `worker_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `worker_id`.

### line 790: `defp camera_index_materializer_worker_loop`

```elixir
defp camera_index_materializer_worker_loop(parent, parent_ref) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `parent` - аргумент функции; конкретный смысл задаётся pattern match/guard `parent`.
- `parent_ref` - аргумент функции; конкретный смысл задаётся pattern match/guard `parent_ref`.

### line 806: `defp safe_apply_delta_key_chunk`

```elixir
defp safe_apply_delta_key_chunk(%Config{} = config, chunk) when is_list(chunk) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `chunk` - аргумент функции; конкретный смысл задаётся pattern match/guard `chunk`.

### line 815: `defp stop_worker_pool`

```elixir
defp stop_worker_pool(workers) when is_list(workers) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `workers` - аргумент функции; конкретный смысл задаётся pattern match/guard `workers`.

### line 826: `defp drop_worker_by_monitor`

```elixir
defp drop_worker_by_monitor(state, monitor_ref) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `monitor_ref` - аргумент функции; конкретный смысл задаётся pattern match/guard `monitor_ref`.

### line 833: `defp pop_worker_by_monitor`

```elixir
defp pop_worker_by_monitor(state, monitor_ref) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `monitor_ref` - аргумент функции; конкретный смысл задаётся pattern match/guard `monitor_ref`.

### line 842: `defp apply_delta_key_chunk`

```elixir
defp apply_delta_key_chunk(%Config{} = config, keys) when is_list(keys) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `keys` - key или список keys для cache/index lookup.

### line 859: `defp worker_key_chunks`

```elixir
defp worker_key_chunks([], _worker_limit), do: []
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `worker_limit` - аргумент функции; конкретный смысл задаётся pattern match/guard `_worker_limit`.

### line 861: `defp worker_key_chunks`

```elixir
defp worker_key_chunks(keys, worker_limit) when is_list(keys) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `keys` - key или список keys для cache/index lookup.
- `worker_limit` - аргумент функции; конкретный смысл задаётся pattern match/guard `worker_limit`.

### line 873: `defp apply_delta_key`

```elixir
defp apply_delta_key(%Config{} = config, {volume_id, camera}) when is_binary(volume_id) and is_binary(camera) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `{volume_id, camera}` - storage volume, volume id/root или volume-level key.

### line 941: `defp apply_delta_key`

```elixir
defp apply_delta_key(_config, _key), do: {:ok, empty_apply_stats()}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `config` - аргумент функции; конкретный смысл задаётся pattern match/guard `_config`.
- `key` - key или список keys для cache/index lookup.

### line 943: `defp delta_volume`

```elixir
defp delta_volume(%{volume_id: volume_id, entries: entries}) when is_binary(volume_id) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{volume_id: volume_id, entries: entries}` - storage volume, volume id/root или volume-level key.

### line 951: `defp delta_volume`

```elixir
defp delta_volume(_delta), do: nil
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `delta` - pending/applied delta или изменение для materializer cascade.

### line 953: `defp trace_camera_delta`

```elixir
defp trace_camera_delta(%{entries: entries} = delta, stage, attrs) when is_list(entries) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{entries: entries}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{entries: entries} = delta`.
- `stage` - аргумент функции; конкретный смысл задаётся pattern match/guard `stage`.
- `attrs` - аргумент функции; конкретный смысл задаётся pattern match/guard `attrs`.

### line 972: `defp trace_camera_delta`

```elixir
defp trace_camera_delta(_delta, _stage, _attrs), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `delta` - pending/applied delta или изменение для materializer cascade.
- `stage` - аргумент функции; конкретный смысл задаётся pattern match/guard `_stage`.
- `attrs` - аргумент функции; конкретный смысл задаётся pattern match/guard `_attrs`.

### line 974: `defp maybe_enqueue_volume_delta`

```elixir
defp maybe_enqueue_volume_delta(%Volume{} = volume, camera, delta, stats) when is_binary(camera) and is_map(stats) do
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `delta` - pending/applied delta или изменение для materializer cascade.
- `stats` - карта timing/counter статистики.

### line 1003: `defp maybe_enqueue_volume_delta`

```elixir
defp maybe_enqueue_volume_delta(_volume, _camera, _delta, stats), do: stats
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `delta` - pending/applied delta или изменение для materializer cascade.
- `stats` - карта timing/counter статистики.

### line 1005: `defp volume_index_delta_action`

```elixir
defp volume_index_delta_action(stats) when is_map(stats) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `stats` - карта timing/counter статистики.

### line 1015: `defp camera_summary_empty?`

```elixir
defp camera_summary_empty?(summary) when is_map(summary) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `summary` - агрегированный summary камеры/часа без полного списка сегментов.

### line 1020: `defp volume_index_delta_opts`

```elixir
defp volume_index_delta_opts(:upsert, summary) when is_map(summary), do: [action: :upsert, camera_summary: summary]
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `:upsert` - аргумент функции; конкретный смысл задаётся pattern match/guard `:upsert`.
- `summary` - агрегированный summary камеры/часа без полного списка сегментов.

### line 1023: `defp volume_index_delta_opts`

```elixir
defp volume_index_delta_opts(:delete, _summary), do: [action: :delete]
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `:delete` - аргумент функции; конкретный смысл задаётся pattern match/guard `:delete`.
- `summary` - агрегированный summary камеры/часа без полного списка сегментов.

### line 1025: `defp volume_index_delta_opts`

```elixir
defp volume_index_delta_opts(_action, summary) when is_map(summary), do: [camera_summary: summary]
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `action` - аргумент функции; конкретный смысл задаётся pattern match/guard `_action`.
- `summary` - агрегированный summary камеры/часа без полного списка сегментов.

### line 1028: `defp volume_index_delta_opts`

```elixir
defp volume_index_delta_opts(_action, _summary), do: []
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `action` - аргумент функции; конкретный смысл задаётся pattern match/guard `_action`.
- `summary` - агрегированный summary камеры/часа без полного списка сегментов.

### line 1030: `defp volume_index_materialization_needed?`

```elixir
defp volume_index_materialization_needed?(delta, stats) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `delta` - pending/applied delta или изменение для materializer cascade.
- `stats` - карта timing/counter статистики.

### line 1038: `defp delta_skip_volume_index?`

```elixir
defp delta_skip_volume_index?(%{entries: entries}) when is_list(entries) and entries != [] do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{entries: entries}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{entries: entries}`.

### line 1042: `defp delta_skip_volume_index?`

```elixir
defp delta_skip_volume_index?(_delta), do: false
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `delta` - pending/applied delta или изменение для materializer cascade.

### line 1044: `defp do_apply_delta`

```elixir
defp do_apply_delta(%Volume{} = volume, camera, delta) do
```

**Роль.** исполняет запись CameraIndex и handoff VolumeIndex.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `delta` - pending/applied delta или изменение для materializer cascade.

### line 1081: `defp current_hour_changes`

```elixir
defp current_hour_changes(%Volume{} = volume, camera, entries) when is_list(entries) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.

### line 1106: `defp current_hour_change`

```elixir
defp current_hour_change( %Volume{id: volume_id}, camera, %{state: :deleted, hour_key: hour_key} ) when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{id: volume_id}` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `%{state: :deleted, hour_key: hour_key}` - hour key/path/update/placement для CameraIndex.

### line 1115: `defp current_hour_change`

```elixir
defp current_hour_change( %Volume{id: volume_id}, camera, %{state: :present, hour_key: hour_key, hour_path: hour_path, hour_index: hour_index} ) when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and is_map(hour_index) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{id: volume_id}` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `%{state: :present, hour_key: hour_key, hour_path: hour_path, hour_index: hour_index}` - hour key/path/update/placement для CameraIndex.

### line 1126: `defp current_hour_change`

```elixir
defp current_hour_change( %Volume{id: volume_id}, camera, %{state: :present, hour_key: hour_key, hour_path: hour_path} ) when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{id: volume_id}` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `%{state: :present, hour_key: hour_key, hour_path: hour_path}` - hour key/path/update/placement для CameraIndex.

### line 1136: `defp current_hour_change`

```elixir
defp current_hour_change(_volume, _camera, _entry), do: {:skip, empty_apply_stats()}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.

### line 1139: `defp hour_upsert`

```elixir
defp hour_upsert(camera, hour_key, hour_path, hour_index) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `camera` - имя камеры, camera summary или camera-level delta.
- `hour_key` - hour key/path/update/placement для CameraIndex.
- `hour_path` - hour key/path/update/placement для CameraIndex.
- `hour_index` - hour key/path/update/placement для CameraIndex.

### line 1152: `defp camera_index_opts`

```elixir
defp camera_index_opts(%Volume{} = volume) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.

### line 1165: `defp hour_index_summary_opts`

```elixir
defp hour_index_summary_opts(%Volume{} = volume) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.

### line 1177: `defp record_flush_stats`

```elixir
defp record_flush_stats(state, stats, elapsed_ms, lag_ms) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `stats` - карта timing/counter статистики.
- `elapsed_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `elapsed_ms`.
- `lag_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 1207: `defp record_camera_index_apply_stats`

```elixir
defp record_camera_index_apply_stats(state, stats) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `stats` - карта timing/counter статистики.

### line 1232: `defp record_timing_stats`

```elixir
defp record_timing_stats(state, stats, prefix) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `stats` - карта timing/counter статистики.
- `prefix` - аргумент функции; конкретный смысл задаётся pattern match/guard `prefix`.

### line 1246: `defp record_slice_stats`

```elixir
defp record_slice_stats(state, size, remaining, cursor, cursor_window, age_stats) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `size` - аргумент функции; конкретный смысл задаётся pattern match/guard `size`.
- `remaining` - аргумент функции; конкретный смысл задаётся pattern match/guard `remaining`.
- `cursor` - аргумент функции; конкретный смысл задаётся pattern match/guard `cursor`.
- `cursor_window` - аргумент функции; конкретный смысл задаётся pattern match/guard `cursor_window`.
- `age_stats` - карта timing/counter статистики.

### line 1263: `defp empty_apply_stats`

```elixir
defp empty_apply_stats do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1288: `defp merge_apply_stats`

```elixir
defp merge_apply_stats(left, right) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.

### line 1319: `defp sum_stat`

```elixir
defp sum_stat(left, right, key), do: Map.get(left, key, 0) + Map.get(right, key, 0)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.
- `key` - key или список keys для cache/index lookup.

### line 1320: `defp max_stat`

```elixir
defp max_stat(left, right, key), do: max(Map.get(left, key, 0), Map.get(right, key, 0))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.
- `key` - key или список keys для cache/index lookup.

### line 1322: `defp merge_timing_stat`

```elixir
defp merge_timing_stat(acc, left, right, prefix) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.
- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.
- `prefix` - аргумент функции; конкретный смысл задаётся pattern match/guard `prefix`.

### line 1340: `defp timing_max`

```elixir
defp timing_max(stats, max_key, last_key) when is_map(stats), do: Map.get(stats, max_key, Map.get(stats, last_key, 0))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `stats` - карта timing/counter статистики.
- `max_key` - key или список keys для cache/index lookup.
- `last_key` - key или список keys для cache/index lookup.

### line 1343: `defp timing_total`

```elixir
defp timing_total(stats, total_key, last_key) when is_map(stats), do: Map.get(stats, total_key, Map.get(stats, last_key, 0))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `stats` - карта timing/counter статистики.
- `total_key` - key или список keys для cache/index lookup.
- `last_key` - key или список keys для cache/index lookup.

### line 1346: `defp percentile_ms`

```elixir
defp percentile_ms([], _percent), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `percent` - аргумент функции; конкретный смысл задаётся pattern match/guard `_percent`.

### line 1348: `defp percentile_ms`

```elixir
defp percentile_ms(samples, percent) when is_integer(percent) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `samples` - аргумент функции; конкретный смысл задаётся pattern match/guard `samples`.
- `percent` - аргумент функции; конкретный смысл задаётся pattern match/guard `percent`.

### line 1355: `defp normalize_changes`

```elixir
defp normalize_changes(changes) when is_list(changes), do: Enum.flat_map(changes, &normalize_change/1)
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `changes` - pending/applied delta или изменение для materializer cascade.

### line 1358: `defp normalize_changes`

```elixir
defp normalize_changes(change), do: normalize_change(change)
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `change` - pending/applied delta или изменение для materializer cascade.

### line 1360: `defp normalize_change`

```elixir
defp normalize_change(%{volume: %Volume{} = volume, camera: camera} = change) when is_binary(camera) do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `%{volume: %Volume{}` - storage volume, volume id/root или volume-level key.

### line 1372: `defp normalize_change`

```elixir
defp normalize_change(_change), do: []
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `change` - pending/applied delta или изменение для materializer cascade.

### line 1374: `defp normalize_upserts`

```elixir
defp normalize_upserts(upserts, camera) do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `upserts` - пачка upsert/delete изменений.
- `camera` - имя камеры, camera summary или camera-level delta.

### line 1394: `defp cache_compat_changes`

```elixir
defp cache_compat_changes(changes) when is_list(changes) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `changes` - pending/applied delta или изменение для materializer cascade.

### line 1399: `defp cache_compat_change`

```elixir
defp cache_compat_change(%{volume: %Volume{} = volume, camera: camera} = change) when is_binary(camera) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{volume: %Volume{}` - storage volume, volume id/root или volume-level key.

### line 1432: `defp cache_compat_change`

```elixir
defp cache_compat_change(_change), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `change` - pending/applied delta или изменение для materializer cascade.

### line 1434: `defp materializer_slice`

```elixir
defp materializer_slice([], _limit), do: {[], 0, {0, 0, 0}}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `limit` - аргумент функции; конкретный смысл задаётся pattern match/guard `_limit`.

### line 1436: `defp materializer_slice`

```elixir
defp materializer_slice(keys, limit) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `keys` - key или список keys для cache/index lookup.
- `limit` - аргумент функции; конкретный смысл задаётся pattern match/guard `limit`.

### line 1442: `defp interleave_keys_by_volume`

```elixir
defp interleave_keys_by_volume(keys) when is_list(keys) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `keys` - key или список keys для cache/index lookup.

### line 1471: `defp drain_interleaved_volumes`

```elixir
defp drain_interleaved_volumes([], _groups, acc), do: Enum.reverse(acc)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `groups` - аргумент функции; конкретный смысл задаётся pattern match/guard `_groups`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 1473: `defp drain_interleaved_volumes`

```elixir
defp drain_interleaved_volumes(volume_order, groups, acc) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume_order` - storage volume, volume id/root или volume-level key.
- `groups` - аргумент функции; конкретный смысл задаётся pattern match/guard `groups`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 1489: `defp cursor_window`

```elixir
defp cursor_window(keys, nil, batch), do: cursor_window(keys, 0, batch)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `keys` - key или список keys для cache/index lookup.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `batch` - аргумент функции; конкретный смысл задаётся pattern match/guard `batch`.

### line 1491: `defp cursor_window`

```elixir
defp cursor_window(keys, cursor_from, batch) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `keys` - key или список keys для cache/index lookup.
- `cursor_from` - аргумент функции; конкретный смысл задаётся pattern match/guard `cursor_from`.
- `batch` - аргумент функции; конкретный смысл задаётся pattern match/guard `batch`.

### line 1502: `defp last_key_cursor`

```elixir
defp last_key_cursor([]), do: nil
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 1503: `defp last_key_cursor`

```elixir
defp last_key_cursor(keys), do: List.last(keys)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `keys` - key или список keys для cache/index lookup.

### line 1505: `defp public_cursor`

```elixir
defp public_cursor({volume_id, camera}) do
```

**Роль.** преобразует internal state в публичный status shape.

**Параметры.**

- `{volume_id, camera}` - storage volume, volume id/root или volume-level key.

### line 1509: `defp public_cursor`

```elixir
defp public_cursor(_cursor), do: nil
```

**Роль.** преобразует internal state в публичный status shape.

**Параметры.**

- `cursor` - аргумент функции; конкретный смысл задаётся pattern match/guard `_cursor`.

### line 1511: `defp rotate_dirty_journal_cycle`

```elixir
defp rotate_dirty_journal_cycle do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1523: `defp finish_dirty_journal_cycle`

```elixir
defp finish_dirty_journal_cycle(%{files: files} = cycle) when is_list(files) and files != [] do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{files: files}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{files: files} = cycle`.

### line 1527: `defp finish_dirty_journal_cycle`

```elixir
defp finish_dirty_journal_cycle(_cycle), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `cycle` - аргумент функции; конкретный смысл задаётся pattern match/guard `_cycle`.

### line 1529: `defp empty_dirty_journal_cycle`

```elixir
defp empty_dirty_journal_cycle, do: %{files: [], keys: []}
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.** Нет явных параметров.

### line 1531: `defp pending_lag_ms`

```elixir
defp pending_lag_ms do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1535: `defp schedule_next`

```elixir
defp schedule_next(state) do
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 1541: `defp schedule_retry`

```elixir
defp schedule_retry(state), do: schedule_materialize(state, state.retry_delay_ms)
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 1543: `defp apply_runtime_schedule`

```elixir
defp apply_runtime_schedule(%{enabled: false} = state), do: cancel_timer(state)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{enabled: false}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{enabled: false} = state`.

### line 1545: `defp apply_runtime_schedule`

```elixir
defp apply_runtime_schedule(%{enabled: true} = state) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{enabled: true}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{enabled: true} = state`.

### line 1551: `defp schedule_materialize`

```elixir
defp schedule_materialize(%{enabled: false} = state, _delay_ms), do: cancel_timer(state)
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `%{enabled: false}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{enabled: false} = state`.
- `delay_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 1553: `defp schedule_materialize`

```elixir
defp schedule_materialize(%{timer_ref: timer_ref} = state, _delay_ms) when not is_nil(timer_ref), do: state
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `%{timer_ref: timer_ref}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{timer_ref: timer_ref} = state`.
- `delay_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 1557: `defp schedule_materialize`

```elixir
defp schedule_materialize(state, delay_ms) do
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `delay_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 1561: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: nil} = state), do: state
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `%{timer_ref: nil}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{timer_ref: nil} = state`.

### line 1563: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: timer_ref} = state) do
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `%{timer_ref: timer_ref}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{timer_ref: timer_ref} = state`.

### line 1568: `defp maybe_hibernate`

```elixir
defp maybe_hibernate(state), do: state
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 1570: `defp option_int`

```elixir
defp option_int(opts, key, default, min) when is_list(opts), do: opts |> Keyword.get(key, default) |> option_int(default, min)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.
- `key` - key или список keys для cache/index lookup.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.
- `min` - аргумент функции; конкретный смысл задаётся pattern match/guard `min`.

### line 1573: `defp option_int`

```elixir
defp option_int(value, default, min) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.
- `min` - аргумент функции; конкретный смысл задаётся pattern match/guard `min`.

### line 1583: `defp option_bool`

```elixir
defp option_bool(opts, key, default) when is_list(opts), do: opts |> Keyword.get(key, default) |> option_bool(default)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.
- `key` - key или список keys для cache/index lookup.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.

### line 1586: `defp option_bool`

```elixir
defp option_bool(value, default) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.

### line 1594: `defp monotonic_ms`

```elixir
defp monotonic_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.** Нет явных параметров.

### line 1595: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `started_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `started_ms`.
