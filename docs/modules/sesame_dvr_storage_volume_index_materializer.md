# `SesameDvr.Storage.VolumeIndexMaterializer`

Асинхронный materializer, применяющий CameraIndex deltas к VolumeIndex.

- Исходник: `lib/sesame_dvr/storage/volume_index_materializer.ex`
- Функций/клауза: 118

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Асинхронный materializer, применяющий CameraIndex deltas к VolumeIndex. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в каскаде индексов.

## Функции

### line 26: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 30: `def enqueue`

```elixir
def enqueue(_changes), do: :ok
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `changes` - pending/applied delta или изменение для materializer cascade.

### line 32: `def flush`

```elixir
def flush(timeout_or_opts \\ 60_000)
```

**Роль.** дожидается materializer drain.

**Параметры.**

- `timeout_or_opts` - keyword/options map с writer/cache/runtime flags.

### line 34: `def flush`

```elixir
def flush(opts) when is_list(opts) do
```

**Роль.** дожидается materializer drain.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 39: `def flush`

```elixir
def flush(timeout) do
```

**Роль.** дожидается materializer drain.

**Параметры.**

- `timeout` - временной параметр/возраст/задержка в миллисекундах.

### line 46: `def drain_once`

```elixir
def drain_once(timeout_or_opts \\ 60_000)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `timeout_or_opts` - keyword/options map с writer/cache/runtime flags.

### line 48: `def drain_once`

```elixir
def drain_once(opts) when is_list(opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 53: `def drain_once`

```elixir
def drain_once(timeout) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `timeout` - временной параметр/возраст/задержка в миллисекундах.

### line 60: `def update_runtime`

```elixir
def update_runtime(updates, timeout \\ 2_000) when is_map(updates) do
```

**Роль.** меняет runtime параметры materializer.

**Параметры.**

- `updates` - пачка upsert/delete изменений.
- `timeout` - временной параметр/возраст/задержка в миллисекундах.

### line 69: `def update_runtime_async`

```elixir
def update_runtime_async(updates) when is_map(updates) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `updates` - пачка upsert/delete изменений.

### line 83: `def stats`

```elixir
def stats(_timeout \\ 5_000) do
```

**Роль.** возвращает cached stats materializer.

**Параметры.**

- `timeout` - временной параметр/возраст/задержка в миллисекундах.

### line 92: `def pid`

```elixir
def pid, do: Process.whereis(__MODULE__)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.** Нет явных параметров.

### line 95: `def init`

```elixir
def init(opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 181: `def terminate`

```elixir
def terminate(_reason, _state), do: :ok
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `reason` - причина ошибки/fallback/retry.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 184: `def handle_call`

```elixir
def handle_call({:enqueue, _changes}, _from, state), do: {:reply, :ok, state}
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:enqueue, _changes}` - pending/applied delta или изменение для materializer cascade.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 186: `def handle_call`

```elixir
def handle_call(:flush, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:flush` - аргумент функции; конкретный смысл задаётся pattern match/guard `:flush`.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 206: `def handle_call`

```elixir
def handle_call(:drain_once, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:drain_once` - аргумент функции; конкретный смысл задаётся pattern match/guard `:drain_once`.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 226: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:stats` - карта timing/counter статистики.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 231: `def handle_call`

```elixir
def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:update_runtime, updates}` - пачка upsert/delete изменений.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 237: `def handle_cast`

```elixir
def handle_cast({:enqueue, _changes}, state), do: {:noreply, state}
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:enqueue, _changes}` - pending/applied delta или изменение для materializer cascade.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 239: `def handle_cast`

```elixir
def handle_cast({:update_runtime, updates}, state) when is_map(updates) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:update_runtime, updates}` - пачка upsert/delete изменений.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 244: `def handle_info`

```elixir
def handle_info(:materialize, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:materialize` - аргумент функции; конкретный смысл задаётся pattern match/guard `:materialize`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 266: `defp public_stats`

```elixir
defp public_stats(state) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 315: `defp cached_stats`

```elixir
defp cached_stats do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 328: `defp write_cached_stats`

```elixir
defp write_cached_stats(state) do
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 333: `defp apply_runtime_updates`

```elixir
defp apply_runtime_updates(state, updates) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `updates` - пачка upsert/delete изменений.

### line 347: `defp patch_cached_runtime`

```elixir
defp patch_cached_runtime(updates) do
```

**Роль.** готовит или применяет patch existing durable index.

**Параметры.**

- `updates` - пачка upsert/delete изменений.

### line 388: `defp ensure_stats_table`

```elixir
defp ensure_stats_table do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 402: `defp flush_candidates`

```elixir
defp flush_candidates(state) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 430: `defp materialize_slice`

```elixir
defp materialize_slice(state) do
```

**Роль.** выбирает slice pending volume deltas.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 467: `defp apply_candidate_targets`

```elixir
defp apply_candidate_targets(targets) when is_list(targets) do
```

**Роль.** применяет выбранные targets.

**Параметры.**

- `targets` - target key/tuple для materializer обработки.

### line 506: `defp apply_volume_candidates`

```elixir
defp apply_volume_candidates(%Config{} = config, volume_id, root, cameras, changes) when is_binary(volume_id) and is_list(cameras) do
```

**Роль.** готовит и пишет VolumeIndex для одного volume.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `root` - filesystem path/root для index или media files.
- `cameras` - имя камеры, camera summary или camera-level delta.
- `changes` - pending/applied delta или изменение для materializer cascade.

### line 533: `defp volume_from_target`

```elixir
defp volume_from_target(volume_id, root) when is_binary(volume_id) and is_binary(root), do: %Volume{id: volume_id, root: root}
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `root` - filesystem path/root для index или media files.

### line 536: `defp volume_from_target`

```elixir
defp volume_from_target(_volume_id, _root), do: nil
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `root` - filesystem path/root для index или media files.

### line 538: `defp prepare_volume_candidates`

```elixir
defp prepare_volume_candidates(%Volume{} = volume, cameras, changes) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `cameras` - имя камеры, camera summary или camera-level delta.
- `changes` - pending/applied delta или изменение для materializer cascade.

### line 554: `defp volume_write_needed?`

```elixir
defp volume_write_needed?(%{ camera_summaries: camera_summaries, deleted_cameras: deleted_cameras }) when is_map(camera_summaries) and is_list(deleted_cameras) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `%{ camera_summaries: camera_summaries, deleted_cameras: deleted_cameras }` - имя камеры, camera summary или camera-level delta.

### line 562: `defp write_prepared_volume_candidates`

```elixir
defp write_prepared_volume_candidates(%Volume{} = volume, prepared) do
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `prepared` - аргумент функции; конкретный смысл задаётся pattern match/guard `prepared`.

### line 576: `defp prepared_volume_apply_stats`

```elixir
defp prepared_volume_apply_stats(prepared, write_count, write_ms) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `prepared` - аргумент функции; конкретный смысл задаётся pattern match/guard `prepared`.
- `write_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `write_count`.
- `write_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `write_ms`.

### line 588: `defp volume_camera_changes`

```elixir
defp volume_camera_changes(targets) when is_list(targets) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `targets` - target key/tuple для materializer обработки.

### line 607: `defp current_volume_index`

```elixir
defp current_volume_index(%Volume{} = volume) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.

### line 614: `defp volume_camera_updates`

```elixir
defp volume_camera_updates(current_index, %{upserts: pending_summaries, deletes: deletes}) when is_map(pending_summaries) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `current_index` - index map/path или durable index representation.
- `%{upserts: pending_summaries, deletes: deletes}` - пачка upsert/delete изменений.

### line 630: `defp apply_volume_camera_updates`

```elixir
defp apply_volume_camera_updates(_volume, _current_index, camera_summaries, []) when map_size(camera_summaries) == 0, do: {:ok, 0}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `current_index` - index map/path или durable index representation.
- `camera_summaries` - имя камеры, camera summary или camera-level delta.
- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 634: `defp apply_volume_camera_updates`

```elixir
defp apply_volume_camera_updates(volume, current_index, camera_summaries, deleted_cameras) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `current_index` - index map/path или durable index representation.
- `camera_summaries` - имя камеры, camera summary или camera-level delta.
- `deleted_cameras` - имя камеры, camera summary или camera-level delta.

### line 647: `defp volume_index_opts`

```elixir
defp volume_index_opts(%Volume{} = volume) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.

### line 658: `defp disk_metrics`

```elixir
defp disk_metrics({:ok, stats}) when is_map(stats) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `{:ok, stats}` - карта timing/counter статистики.

### line 667: `defp disk_metrics`

```elixir
defp disk_metrics(_result), do: %{}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `result` - аргумент функции; конкретный смысл задаётся pattern match/guard `_result`.

### line 669: `defp record_flush_stats`

```elixir
defp record_flush_stats(state, stats, elapsed_ms, lag_ms) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `stats` - карта timing/counter статистики.
- `elapsed_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `elapsed_ms`.
- `lag_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 687: `defp record_timing_stats`

```elixir
defp record_timing_stats(state, stats, prefix) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `stats` - карта timing/counter статистики.
- `prefix` - аргумент функции; конкретный смысл задаётся pattern match/guard `prefix`.

### line 699: `defp record_slice_stats`

```elixir
defp record_slice_stats( state, volume_size, camera_size, pending_stats, cursor, cursor_window, now_ms, age_stats ) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `volume_size` - storage volume, volume id/root или volume-level key.
- `camera_size` - имя камеры, camera summary или camera-level delta.
- `pending_stats` - карта timing/counter статистики.
- `cursor` - аргумент функции; конкретный смысл задаётся pattern match/guard `cursor`.
- `cursor_window` - аргумент функции; конкретный смысл задаётся pattern match/guard `cursor_window`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `age_stats` - карта timing/counter статистики.

### line 731: `defp normalize_pending_stats`

```elixir
defp normalize_pending_stats(%{} = stats, _now_ms) do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `%{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{} = stats`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_now_ms`.

### line 739: `defp normalize_pending_stats`

```elixir
defp normalize_pending_stats(targets, now_ms) when is_list(targets), do: target_pending_stats(targets, now_ms)
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `targets` - target key/tuple для materializer обработки.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.

### line 742: `defp empty_apply_stats`

```elixir
defp empty_apply_stats do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 754: `defp merge_apply_stats`

```elixir
defp merge_apply_stats(left, right) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.

### line 766: `defp sum_stat`

```elixir
defp sum_stat(left, right, key), do: Map.get(left, key, 0) + Map.get(right, key, 0)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.
- `key` - key или список keys для cache/index lookup.

### line 768: `defp candidate_targets`

```elixir
defp candidate_targets, do: CameraIndexDurableStateCache.volume_delta_keys(order: :oldest)
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.** Нет явных параметров.

### line 770: `defp candidate_targets`

```elixir
defp candidate_targets(volume_keys), do: CameraIndexDurableStateCache.volume_delta_keys(order: :oldest, volumes: volume_keys)
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `volume_keys` - storage volume, volume id/root или volume-level key.

### line 773: `defp candidate_volume_keys`

```elixir
defp candidate_volume_keys, do: CameraIndexDurableStateCache.volume_delta_volume_keys()
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.** Нет явных параметров.

### line 775: `defp materializer_slice`

```elixir
defp materializer_slice(keys, limit) when is_list(keys), do: Enum.split(keys, max(limit, 1))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `keys` - key или список keys для cache/index lookup.
- `limit` - аргумент функции; конкретный смысл задаётся pattern match/guard `limit`.

### line 777: `defp sorted_volume_keys`

```elixir
defp sorted_volume_keys(targets) when is_list(targets) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `targets` - target key/tuple для materializer обработки.

### line 785: `defp volume_cursor_slice`

```elixir
defp volume_cursor_slice([], _cursor_key, _limit), do: {[], nil, {0, 0, 0}}
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `cursor_key` - key или список keys для cache/index lookup.
- `limit` - аргумент функции; конкретный смысл задаётся pattern match/guard `_limit`.

### line 787: `defp volume_cursor_slice`

```elixir
defp volume_cursor_slice(volume_keys, cursor_key, limit) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `volume_keys` - storage volume, volume id/root или volume-level key.
- `cursor_key` - key или список keys для cache/index lookup.
- `limit` - аргумент функции; конкретный смысл задаётся pattern match/guard `limit`.

### line 796: `defp rotate_volume_keys`

```elixir
defp rotate_volume_keys(volume_keys, nil), do: volume_keys
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume_keys` - storage volume, volume id/root или volume-level key.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 798: `defp rotate_volume_keys`

```elixir
defp rotate_volume_keys(volume_keys, cursor_key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume_keys` - storage volume, volume id/root или volume-level key.
- `cursor_key` - key или список keys для cache/index lookup.

### line 803: `defp cursor_index`

```elixir
defp cursor_index(_volume_keys, nil), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume_keys` - storage volume, volume id/root или volume-level key.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 805: `defp cursor_index`

```elixir
defp cursor_index(volume_keys, cursor_key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume_keys` - storage volume, volume id/root или volume-level key.
- `cursor_key` - key или список keys для cache/index lookup.

### line 812: `defp cursor_window`

```elixir
defp cursor_window(volume_keys, cursor_from, selected) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume_keys` - storage volume, volume id/root или volume-level key.
- `cursor_from` - аргумент функции; конкретный смысл задаётся pattern match/guard `cursor_from`.
- `selected` - аргумент функции; конкретный смысл задаётся pattern match/guard `selected`.

### line 823: `defp last_key_cursor`

```elixir
defp last_key_cursor([]), do: nil
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 824: `defp last_key_cursor`

```elixir
defp last_key_cursor(keys), do: List.last(keys)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `keys` - key или список keys для cache/index lookup.

### line 826: `defp public_cursor`

```elixir
defp public_cursor({volume_id, volume_root}) do
```

**Роль.** преобразует internal state в публичный status shape.

**Параметры.**

- `{volume_id, volume_root}` - storage volume, volume id/root или volume-level key.

### line 830: `defp public_cursor`

```elixir
defp public_cursor(_cursor), do: nil
```

**Роль.** преобразует internal state в публичный status shape.

**Параметры.**

- `cursor` - аргумент функции; конкретный смысл задаётся pattern match/guard `_cursor`.

### line 832: `defp target_volume_key`

```elixir
defp target_volume_key({volume_id, root, _camera, _generation, _queued_ms}), do: {volume_id, root}
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{volume_id, root, _camera, _generation, _queued_ms}` - storage volume, volume id/root или volume-level key.

### line 835: `defp target_volume_key`

```elixir
defp target_volume_key({volume_id, root, _camera, _generation, _queued_ms, _camera_summary}), do: {volume_id, root}
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{volume_id, root, _camera, _generation, _queued_ms, _camera_summary}` - storage volume, volume id/root или volume-level key.

### line 838: `defp target_volume_key`

```elixir
defp target_volume_key( {volume_id, root, _camera, _generation, _queued_ms, _action, _camera_summary} ), do: {volume_id, root}
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{volume_id, root, _camera, _generation, _queued_ms, _action, _camera_summary}` - storage volume, volume id/root или volume-level key.

### line 843: `defp target_volume_key`

```elixir
defp target_volume_key(_target), do: {nil, nil}
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `target` - target key/tuple для materializer обработки.

### line 845: `defp target_camera`

```elixir
defp target_camera({_volume_id, _root, camera, _generation, _queued_ms}), do: camera
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{_volume_id, _root, camera, _generation, _queued_ms}` - storage volume, volume id/root или volume-level key.

### line 847: `defp target_camera`

```elixir
defp target_camera({_volume_id, _root, camera, _generation, _queued_ms, _camera_summary}), do: camera
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{_volume_id, _root, camera, _generation, _queued_ms, _camera_summary}` - storage volume, volume id/root или volume-level key.

### line 850: `defp target_camera`

```elixir
defp target_camera({_volume_id, _root, camera, _generation, _queued_ms, _action, _summary}), do: camera
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{_volume_id, _root, camera, _generation, _queued_ms, _action, _summary}` - storage volume, volume id/root или volume-level key.

### line 853: `defp target_camera`

```elixir
defp target_camera(_target), do: nil
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `target` - target key/tuple для materializer обработки.

### line 855: `defp target_camera_change`

```elixir
defp target_camera_change( {_volume_id, _root, camera, _generation, _queued_ms, :delete, _summary} ) when is_binary(camera), do: {:delete, camera}
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{_volume_id, _root, camera, _generation, _queued_ms, :delete, _summary}` - storage volume, volume id/root или volume-level key.

### line 861: `defp target_camera_change`

```elixir
defp target_camera_change( {_volume_id, _root, camera, _generation, _queued_ms, :upsert, summary} ) when is_binary(camera) and is_map(summary), do: {:upsert, camera, summary}
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{_volume_id, _root, camera, _generation, _queued_ms, :upsert, summary}` - storage volume, volume id/root или volume-level key.

### line 867: `defp target_camera_change`

```elixir
defp target_camera_change({_volume_id, _root, camera, _generation, _queued_ms, summary}) when is_binary(camera) and is_map(summary), do: {:upsert, camera, summary}
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{_volume_id, _root, camera, _generation, _queued_ms, summary}` - storage volume, volume id/root или volume-level key.

### line 871: `defp target_camera_change`

```elixir
defp target_camera_change(_target), do: :unknown
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `target` - target key/tuple для materializer обработки.

### line 873: `defp trace_volume_targets`

```elixir
defp trace_volume_targets(targets, stage, attrs) when is_list(targets) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `targets` - target key/tuple для materializer обработки.
- `stage` - аргумент функции; конкретный смысл задаётся pattern match/guard `stage`.
- `attrs` - аргумент функции; конкретный смысл задаётся pattern match/guard `attrs`.

### line 888: `defp trace_volume_targets`

```elixir
defp trace_volume_targets(_targets, _stage, _attrs), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `targets` - target key/tuple для materializer обработки.
- `stage` - аргумент функции; конкретный смысл задаётся pattern match/guard `_stage`.
- `attrs` - аргумент функции; конкретный смысл задаётся pattern match/guard `_attrs`.

### line 890: `defp target_volume_id`

```elixir
defp target_volume_id({volume_id, _root, _camera, _generation, _queued_ms}), do: volume_id
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{volume_id, _root, _camera, _generation, _queued_ms}` - storage volume, volume id/root или volume-level key.

### line 892: `defp target_volume_id`

```elixir
defp target_volume_id({volume_id, _root, _camera, _generation, _queued_ms, _camera_summary}), do: volume_id
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{volume_id, _root, _camera, _generation, _queued_ms, _camera_summary}` - storage volume, volume id/root или volume-level key.

### line 895: `defp target_volume_id`

```elixir
defp target_volume_id({volume_id, _root, _camera, _generation, _queued_ms, _action, _summary}), do: volume_id
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{volume_id, _root, _camera, _generation, _queued_ms, _action, _summary}` - storage volume, volume id/root или volume-level key.

### line 898: `defp target_volume_id`

```elixir
defp target_volume_id(_target), do: nil
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `target` - target key/tuple для materializer обработки.

### line 900: `defp target_generation`

```elixir
defp target_generation({_volume_id, _root, _camera, generation, _queued_ms}), do: generation
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{_volume_id, _root, _camera, generation, _queued_ms}` - storage volume, volume id/root или volume-level key.

### line 902: `defp target_generation`

```elixir
defp target_generation({_volume_id, _root, _camera, generation, _queued_ms, _camera_summary}), do: generation
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{_volume_id, _root, _camera, generation, _queued_ms, _camera_summary}` - storage volume, volume id/root или volume-level key.

### line 905: `defp target_generation`

```elixir
defp target_generation({_volume_id, _root, _camera, generation, _queued_ms, _action, _summary}), do: generation
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{_volume_id, _root, _camera, generation, _queued_ms, _action, _summary}` - storage volume, volume id/root или volume-level key.

### line 908: `defp target_generation`

```elixir
defp target_generation(_target), do: nil
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `target` - target key/tuple для materializer обработки.

### line 910: `defp target_action`

```elixir
defp target_action({_volume_id, _root, _camera, _generation, _queued_ms, action, _summary}), do: action
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `{_volume_id, _root, _camera, _generation, _queued_ms, action, _summary}` - storage volume, volume id/root или volume-level key.

### line 913: `defp target_action`

```elixir
defp target_action(_target), do: :unknown
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `target` - target key/tuple для materializer обработки.

### line 915: `defp ack_candidate_targets`

```elixir
defp ack_candidate_targets(targets) when is_list(targets) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `targets` - target key/tuple для materializer обработки.

### line 931: `defp pending_lag_ms`

```elixir
defp pending_lag_ms(targets, now_ms), do: target_pending_stats(targets, now_ms).oldest_pending_age_ms
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `targets` - target key/tuple для materializer обработки.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.

### line 934: `defp target_age_stats`

```elixir
defp target_age_stats(targets, now_ms) when is_list(targets) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `targets` - target key/tuple для materializer обработки.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.

### line 952: `defp target_age_stats_put`

```elixir
defp target_age_stats_put(acc, queued_ms, now_ms) do
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.
- `queued_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `queued_ms`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.

### line 969: `defp finalize_target_age_stats`

```elixir
defp finalize_target_age_stats(%{count: 0}) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `%{count: 0}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{count: 0}`.

### line 973: `defp finalize_target_age_stats`

```elixir
defp finalize_target_age_stats(stats) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `stats` - карта timing/counter статистики.

### line 982: `defp target_pending_stats`

```elixir
defp target_pending_stats(targets, now_ms) when is_list(targets) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `targets` - target key/tuple для materializer обработки.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.

### line 1003: `defp target_pending_stats_put`

```elixir
defp target_pending_stats_put(acc, volume_id, queued_ms, now_ms) do
```

**Роль.** разбирает/выбирает materializer target.

**Параметры.**

- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `queued_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `queued_ms`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.

### line 1025: `defp schedule_next`

```elixir
defp schedule_next(state) do
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 1036: `defp schedule_retry`

```elixir
defp schedule_retry(state), do: schedule_materialize(state, state.retry_delay_ms)
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 1038: `defp apply_runtime_schedule`

```elixir
defp apply_runtime_schedule(%{enabled: false} = state), do: cancel_timer(state)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{enabled: false}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{enabled: false} = state`.

### line 1040: `defp apply_runtime_schedule`

```elixir
defp apply_runtime_schedule(%{enabled: true} = state) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{enabled: true}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{enabled: true} = state`.

### line 1046: `defp schedule_materialize`

```elixir
defp schedule_materialize(%{enabled: false} = state, _delay_ms), do: cancel_timer(state)
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `%{enabled: false}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{enabled: false} = state`.
- `delay_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 1048: `defp schedule_materialize`

```elixir
defp schedule_materialize(%{timer_ref: timer_ref} = state, _delay_ms) when not is_nil(timer_ref), do: state
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `%{timer_ref: timer_ref}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{timer_ref: timer_ref} = state`.
- `delay_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 1052: `defp schedule_materialize`

```elixir
defp schedule_materialize(state, delay_ms) do
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `delay_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 1056: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: nil} = state), do: state
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `%{timer_ref: nil}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{timer_ref: nil} = state`.

### line 1058: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: timer_ref} = state) do
```

**Роль.** управляет timer/ref scheduling materializer процесса.

**Параметры.**

- `%{timer_ref: timer_ref}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{timer_ref: timer_ref} = state`.

### line 1063: `defp maybe_hibernate`

```elixir
defp maybe_hibernate(state), do: state
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 1065: `defp option_int`

```elixir
defp option_int(opts, key, default, min) when is_list(opts), do: opts |> Keyword.get(key, default) |> option_int(default, min)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.
- `key` - key или список keys для cache/index lookup.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.
- `min` - аргумент функции; конкретный смысл задаётся pattern match/guard `min`.

### line 1068: `defp option_int`

```elixir
defp option_int(value, default, min) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.
- `min` - аргумент функции; конкретный смысл задаётся pattern match/guard `min`.

### line 1078: `defp option_bool`

```elixir
defp option_bool(opts, key, default) when is_list(opts), do: opts |> Keyword.get(key, default) |> option_bool(default)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.
- `key` - key или список keys для cache/index lookup.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.

### line 1081: `defp option_bool`

```elixir
defp option_bool(value, default) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.

### line 1089: `defp monotonic_ms`

```elixir
defp monotonic_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.** Нет явных параметров.

### line 1090: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `started_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `started_ms`.
