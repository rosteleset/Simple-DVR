# `SesameDvr.Storage.HourIndexCache`

ETS cache полных HourIndex и live delta очереди для CameraIndex materializer/retention planner.

- Исходник: `lib/sesame_dvr/storage/hour_index_cache.ex`
- Функций/клауза: 123

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

ETS cache полных HourIndex и live delta очереди для CameraIndex materializer/retention planner. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и её роль в storage pipeline.

## Функции

### line 33: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает owner процесса ETS таблиц cache.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 38: `def init`

```elixir
def init(_opts) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 44: `def handle_call`

```elixir
def handle_call({:ensure_table, table_name}, _from, state) when table_name in @tables do
```

**Роль.** обрабатывает callback GenServer и обновляет внутреннее состояние.

**Параметры.**

- `{:ensure_table, table_name}` - ETS table или имя таблицы cache/metrics.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 48: `def get_or_load`

```elixir
def get_or_load(volume_id, hour_path, generation, loader, opts \\ []) when is_binary(volume_id) and is_binary(hour_path) and is_function(loader, 0) do
```

**Роль.** читает HourIndex из cache или loader.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 57: `def put_loaded`

```elixir
def put_loaded(volume_id, hour_path, generation, hour_index, opts \\ [])
```

**Роль.** кладёт full loaded HourIndex в cache.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `hour_index` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 59: `def put_loaded`

```elixir
def put_loaded(volume_id, hour_path, generation, hour_index, opts) when is_binary(volume_id) and is_binary(hour_path) and is_map(hour_index) do
```

**Роль.** кладёт full loaded HourIndex в cache.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `hour_index` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 75: `def put_loaded`

```elixir
def put_loaded(_volume_id, _hour_path, _generation, _hour_index, _opts), do: :ok
```

**Роль.** кладёт full loaded HourIndex в cache.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `_generation`.
- `hour_index` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 77: `def drop`

```elixir
def drop(volume_id, hour_path) when is_binary(volume_id) and is_binary(hour_path) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.

### line 82: `def drop`

```elixir
def drop(_volume_id, _hour_path), do: :ok
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.

### line 84: `def put_latest`

```elixir
def put_latest(volume_id, hour_path, hour_index, opts \\ [])
```

**Роль.** пишет latest HourIndex delta для materializer/planner.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `hour_index` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 86: `def put_latest`

```elixir
def put_latest(volume_id, hour_path, hour_index, opts) when is_binary(volume_id) and is_binary(hour_path) and is_map(hour_index) do
```

**Роль.** пишет latest HourIndex delta для materializer/planner.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `hour_index` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 99: `def put_latest`

```elixir
def put_latest(_volume_id, _hour_path, _hour_index, _opts), do: :ok
```

**Роль.** пишет latest HourIndex delta для materializer/planner.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `hour_index` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 101: `def mark_latest_deleted`

```elixir
def mark_latest_deleted(volume_id, hour_path, opts \\ [])
```

**Роль.** пишет deletion delta для hour.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 103: `def mark_latest_deleted`

```elixir
def mark_latest_deleted(volume_id, hour_path, opts) when is_binary(volume_id) and is_binary(hour_path) do
```

**Роль.** пишет deletion delta для hour.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 118: `def mark_latest_deleted`

```elixir
def mark_latest_deleted(_volume_id, _hour_path, _opts), do: :ok
```

**Роль.** пишет deletion delta для hour.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 120: `def camera_delta_keys`

```elixir
def camera_delta_keys(opts \\ []) do
```

**Роль.** возвращает dirty `{volume,camera}` keys.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 157: `def camera_delta_key_age_stats`

```elixir
def camera_delta_key_age_stats(keys, opts \\ [])
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `keys` - ключ cache/index/queue lookup.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 159: `def camera_delta_key_age_stats`

```elixir
def camera_delta_key_age_stats(keys, opts) when is_list(keys) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `keys` - ключ cache/index/queue lookup.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 200: `def camera_delta_key_age_stats`

```elixir
def camera_delta_key_age_stats(_keys, _opts), do: finalize_age_stats(empty_age_stats())
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `keys` - ключ cache/index/queue lookup.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 202: `def camera_delta`

```elixir
def camera_delta(volume_id, camera, opts \\ [])
```

**Роль.** возвращает pending/applied delta одной камеры.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 204: `def camera_delta`

```elixir
def camera_delta(volume_id, camera, opts) when is_binary(volume_id) and is_binary(camera) do
```

**Роль.** возвращает pending/applied delta одной камеры.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 233: `def camera_delta`

```elixir
def camera_delta(_volume_id, _camera, _opts), do: empty_delta(nil, nil)
```

**Роль.** возвращает pending/applied delta одной камеры.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 235: `def ack_camera_delta`

```elixir
def ack_camera_delta(volume_id, camera, generation, opts \\ [])
```

**Роль.** подтверждает материализацию delta.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 237: `def ack_camera_delta`

```elixir
def ack_camera_delta(volume_id, camera, generation, opts) when is_binary(volume_id) and is_binary(camera) and is_integer(generation) do
```

**Роль.** подтверждает материализацию delta.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 269: `def ack_camera_delta`

```elixir
def ack_camera_delta(_volume_id, _camera, _generation, _opts), do: :ok
```

**Роль.** подтверждает материализацию delta.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `_generation`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 271: `def restore_camera_delta`

```elixir
def restore_camera_delta(volume_id, camera, entries, opts \\ [])
```

**Роль.** восстанавливает delta из durable journal.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 273: `def restore_camera_delta`

```elixir
def restore_camera_delta(volume_id, camera, entries, opts) when is_binary(volume_id) and is_binary(camera) and is_list(entries) do
```

**Роль.** восстанавливает delta из durable journal.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 338: `def restore_camera_delta`

```elixir
def restore_camera_delta(_volume_id, _camera, _entries, _opts), do: :ok
```

**Роль.** восстанавливает delta из durable journal.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entries`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 340: `def camera_delta_stats`

```elixir
def camera_delta_stats(opts \\ []) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 385: `def clear`

```elixir
def clear do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 399: `def size`

```elixir
def size do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 403: `def stats`

```elixir
def stats(opts \\ []) do
```

**Роль.** возвращает статистику cache/delta tables.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 450: `defp get_or_load_cached`

```elixir
defp get_or_load_cached(volume_id, hour_path, generation, loader, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 473: `defp load_and_cache`

```elixir
defp load_and_cache(volume_id, hour_path, key, loader, now_ms, ttl_ms, opts) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `key` - ключ cache/index/queue lookup.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр в миллисекундах.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 491: `defp cache_enabled?`

```elixir
defp cache_enabled?(nil, _opts), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 493: `defp cache_enabled?`

```elixir
defp cache_enabled?(_generation, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `_generation`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 497: `defp valid_generation?`

```elixir
defp valid_generation?(%{generation: generation}) when is_integer(generation), do: true
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{generation: generation}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{generation: generation}`.

### line 498: `defp valid_generation?`

```elixir
defp valid_generation?(_hour_index), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_index` - hour path/hour key или данные HourIndex.

### line 500: `defp delta_cache_enabled?`

```elixir
defp delta_cache_enabled?(opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 504: `defp max_size`

```elixir
defp max_size(opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 512: `defp normalize_max_size`

```elixir
defp normalize_max_size(value) when is_integer(value), do: value
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 513: `defp normalize_max_size`

```elixir
defp normalize_max_size(_value), do: @default_max_size
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 515: `defp ttl_ms`

```elixir
defp ttl_ms(opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 523: `defp normalize_ttl_ms`

```elixir
defp normalize_ttl_ms(value) when is_integer(value), do: max(value, 0)
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 524: `defp normalize_ttl_ms`

```elixir
defp normalize_ttl_ms(_value), do: @default_ttl_ms
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 526: `defp delta_max_size`

```elixir
defp delta_max_size(opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 537: `defp ensure_table`

```elixir
defp ensure_table do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 541: `defp ensure_delta_table`

```elixir
defp ensure_delta_table do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 545: `defp ensure_named_table`

```elixir
defp ensure_named_table(table_name) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `table_name` - ETS table или имя таблицы cache/metrics.

### line 564: `defp create_table`

```elixir
defp create_table(table_name) when table_name in @tables do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `table_name` - ETS table или имя таблицы cache/metrics.

### line 571: `defp create_table`

```elixir
defp create_table(table_name) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `table_name` - ETS table или имя таблицы cache/metrics.

### line 581: `defp new_table`

```elixir
defp new_table(table_name) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `table_name` - ETS table или имя таблицы cache/metrics.

### line 599: `defp drop_old_generations`

```elixir
defp drop_old_generations(table, volume_id, hour_path) do
```

**Роль.** удаляет данные из cache/index/state или готовит deletion.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.

### line 603: `defp drop_cached_hour_indexes`

```elixir
defp drop_cached_hour_indexes(volume_id, hour_path) do
```

**Роль.** удаляет данные из cache/index/state или готовит deletion.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.

### line 610: `defp prune_if_over_size`

```elixir
defp prune_if_over_size(table, now_ms, ttl_ms, max_size) when is_integer(max_size) and max_size > 0 do
```

**Роль.** очищает cache/table от expired/лишних entries.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр в миллисекундах.
- `max_size` - числовой размер/offset/лимит для бинарного формата или IO.

### line 622: `defp prune_if_over_size`

```elixir
defp prune_if_over_size(_table, _now_ms, _ttl_ms, _max_size), do: :ok
```

**Роль.** очищает cache/table от expired/лишних entries.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_now_ms`.
- `ttl_ms` - временной параметр в миллисекундах.
- `max_size` - числовой размер/offset/лимит для бинарного формата или IO.

### line 624: `defp prune_expired`

```elixir
defp prune_expired(table, now_ms, ttl_ms) do
```

**Роль.** очищает cache/table от expired/лишних entries.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр в миллисекундах.

### line 636: `defp prune_to_max_size`

```elixir
defp prune_to_max_size(table, max_size) when is_integer(max_size) and max_size > 0 do
```

**Роль.** очищает cache/table от expired/лишних entries.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `max_size` - числовой размер/offset/лимит для бинарного формата или IO.

### line 650: `defp prune_to_max_size`

```elixir
defp prune_to_max_size(_table, _max_size), do: :ok
```

**Роль.** очищает cache/table от expired/лишних entries.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `max_size` - числовой размер/offset/лимит для бинарного формата или IO.

### line 652: `defp put_present_delta`

```elixir
defp put_present_delta(volume_id, hour_path, hour_index, now_ms, ttl_ms, opts) do
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `hour_index` - hour path/hour key или данные HourIndex.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр в миллисекундах.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 678: `defp put_deleted_delta`

```elixir
defp put_deleted_delta(volume_id, hour_path, now_ms, ttl_ms, opts) do
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `hour_path` - hour path/hour key или данные HourIndex.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр в миллисекундах.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 700: `defp put_delta_entry`

```elixir
defp put_delta_entry(volume_id, camera, hour_key, entry, now_ms, ttl_ms, opts) do
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр в миллисекундах.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 720: `defp delta_for_entry`

```elixir
defp delta_for_entry(table, key, hour_key, entry, now_ms, ttl_ms) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `key` - ключ cache/index/queue lookup.
- `hour_key` - hour path/hour key или данные HourIndex.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр в миллисекундах.

### line 770: `defp pending_entry_skip_reason`

```elixir
defp pending_entry_skip_reason(delta, hour_key, entry) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `delta`.
- `hour_key` - hour path/hour key или данные HourIndex.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 791: `defp duplicate_delete_entry?`

```elixir
defp duplicate_delete_entry?(%{state: :deleted} = existing_entry, %{state: :deleted} = entry) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{state: :deleted}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{state: :deleted} = existing_entry`.
- `%{state: :deleted}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{state: :deleted} = entry`.

### line 795: `defp duplicate_delete_entry?`

```elixir
defp duplicate_delete_entry?(_existing_entry, _entry), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `existing_entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_existing_entry`.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.

### line 797: `defp covered_hour_generation?`

```elixir
defp covered_hour_generation?(existing_entry, entry) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `existing_entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `existing_entry`.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 803: `defp older_hour_generation?`

```elixir
defp older_hour_generation?(existing_entry, entry) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `existing_entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `existing_entry`.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 808: `defp compare_hour_generation`

```elixir
defp compare_hour_generation(existing_entry, entry, comparator) when is_map(existing_entry) and is_map(entry) and is_function(comparator, 2) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `existing_entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `existing_entry`.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `comparator` - аргумент функции; конкретный смысл задаётся pattern match/guard `comparator`.

### line 817: `defp compare_hour_generation`

```elixir
defp compare_hour_generation(_existing_entry, _entry, _comparator), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `existing_entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_existing_entry`.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.
- `comparator` - аргумент функции; конкретный смысл задаётся pattern match/guard `_comparator`.

### line 819: `defp same_delta_context?`

```elixir
defp same_delta_context?(existing_entry, entry) when is_map(existing_entry) and is_map(entry) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `existing_entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `existing_entry`.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 828: `defp same_delta_context?`

```elixir
defp same_delta_context?(_existing_entry, _entry), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `existing_entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_existing_entry`.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.

### line 830: `defp camera_delta_key`

```elixir
defp camera_delta_key(volume_id, camera), do: {:camera_delta, volume_id, camera}
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.

### line 832: `defp delta_key_tuple`

```elixir
defp delta_key_tuple({:camera_delta, volume_id, camera}), do: {volume_id, camera}
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `{:camera_delta, volume_id, camera}` - storage volume, volume id или volume-related status/cursor.

### line 833: `defp delta_key_tuple`

```elixir
defp delta_key_tuple(_key), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `key` - ключ cache/index/queue lookup.

### line 835: `defp merge_delta_entry`

```elixir
defp merge_delta_entry(delta, entries, hour_key, entry, generation) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `delta`.
- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `hour_key` - hour path/hour key или данные HourIndex.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.

### line 851: `defp maybe_put_delta_hour_index`

```elixir
defp maybe_put_delta_hour_index(entry, hour_index) when is_map(hour_index) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `hour_index` - hour path/hour key или данные HourIndex.

### line 858: `defp maybe_put_delta_hour_index`

```elixir
defp maybe_put_delta_hour_index(entry, _hour_index), do: entry
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `hour_index` - hour path/hour key или данные HourIndex.

### line 860: `defp trace_delta_event`

```elixir
defp trace_delta_event(entry, stage, attrs) when is_map(entry) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `stage` - аргумент функции; конкретный смысл задаётся pattern match/guard `stage`.
- `attrs` - аргумент функции; конкретный смысл задаётся pattern match/guard `attrs`.

### line 873: `defp trace_delta_event`

```elixir
defp trace_delta_event(_entry, _stage, _attrs), do: :ok
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.
- `stage` - аргумент функции; конкретный смысл задаётся pattern match/guard `_stage`.
- `attrs` - аргумент функции; конкретный смысл задаётся pattern match/guard `_attrs`.

### line 875: `defp delta_hour_index`

```elixir
defp delta_hour_index(hour_index) when is_map(hour_index) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_index` - hour path/hour key или данные HourIndex.

### line 884: `defp delta_hour_index`

```elixir
defp delta_hour_index(_hour_index), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_index` - hour path/hour key или данные HourIndex.

### line 886: `defp camera_delta_sort_key`

```elixir
defp camera_delta_sort_key(:oldest, key_tuple, entries, inserted_at_ms) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `:oldest` - аргумент функции; конкретный смысл задаётся pattern match/guard `:oldest`.
- `key_tuple` - ключ cache/index/queue lookup.
- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `inserted_at_ms`.

### line 890: `defp camera_delta_sort_key`

```elixir
defp camera_delta_sort_key(_order, key_tuple, _entries, _inserted_at_ms), do: key_tuple
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `order` - аргумент функции; конкретный смысл задаётся pattern match/guard `_order`.
- `key_tuple` - ключ cache/index/queue lookup.
- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entries`.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_inserted_at_ms`.

### line 892: `defp volume_root`

```elixir
defp volume_root(opts) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 899: `defp delta_rows`

```elixir
defp delta_rows(table) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.

### line 903: `defp public_delta`

```elixir
defp public_delta(volume_id, camera, delta, include_applied?) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.
- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `delta`.
- `include_applied?` - аргумент функции; конкретный смысл задаётся pattern match/guard `include_applied?`.

### line 913: `defp empty_delta`

```elixir
defp empty_delta(volume_id, camera) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume_id` - storage volume, volume id или volume-related status/cursor.
- `camera` - имя камеры или camera-level ключ.

### line 923: `defp delta_generation`

```elixir
defp delta_generation(delta) when is_map(delta), do: Map.get(delta, :generation, 0)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `delta`.

### line 924: `defp delta_generation`

```elixir
defp delta_generation(_delta), do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `_delta`.

### line 926: `defp delta_applied_generation`

```elixir
defp delta_applied_generation(delta) when is_map(delta), do: Map.get(delta, :applied_generation, 0)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `delta`.

### line 929: `defp delta_applied_generation`

```elixir
defp delta_applied_generation(_delta), do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `_delta`.

### line 931: `defp delta_entries`

```elixir
defp delta_entries(delta) when is_map(delta), do: Map.get(delta, :entries, %{})
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `delta`.

### line 932: `defp delta_entries`

```elixir
defp delta_entries(_delta), do: %{}
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `_delta`.

### line 934: `defp pending_entries_after_ack`

```elixir
defp pending_entries_after_ack(entries, applied_generation) when is_map(entries) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `applied_generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `applied_generation`.

### line 942: `defp pending_delta_entries`

```elixir
defp pending_delta_entries(delta, true) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `delta`.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.

### line 949: `defp pending_delta_entries`

```elixir
defp pending_delta_entries(delta, _include_applied?) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `delta`.
- `include_applied?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_include_applied?`.

### line 959: `defp normalize_restore_entry`

```elixir
defp normalize_restore_entry( %{ state: state, hour_key: hour_key, hour_path: hour_path, generation: generation } = entry ) when state in [:present, :deleted] and is_binary(hour_key) and is_binary(hour_path) and is_integer(generation) do
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `%{ state: state, hour_key: hour_key, hour_path: hour_path, generation: generation }` - hour path/hour key или данные HourIndex.

### line 972: `defp normalize_restore_entry`

```elixir
defp normalize_restore_entry(_entry), do: []
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.

### line 974: `defp maybe_put_dirty_journal`

```elixir
defp maybe_put_dirty_journal(entry, opts) when is_map(entry) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 982: `defp maybe_put_dirty_journal`

```elixir
defp maybe_put_dirty_journal(_entry, _opts), do: :ok
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 984: `defp maybe_ack_dirty_journal`

```elixir
defp maybe_ack_dirty_journal(delta, opts) when is_map(delta) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `delta`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 992: `defp maybe_ack_dirty_journal`

```elixir
defp maybe_ack_dirty_journal(_delta, _opts), do: :ok
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `delta` - аргумент функции; конкретный смысл задаётся pattern match/guard `_delta`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 994: `defp delta_expired?`

```elixir
defp delta_expired?(_now_ms, _inserted_at_ms, ttl_ms) when ttl_ms <= 0, do: true
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_now_ms`.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_inserted_at_ms`.
- `ttl_ms` - временной параметр в миллисекундах.

### line 995: `defp delta_expired?`

```elixir
defp delta_expired?(now_ms, inserted_at_ms, ttl_ms), do: now_ms - inserted_at_ms > ttl_ms
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `inserted_at_ms`.
- `ttl_ms` - временной параметр в миллисекундах.

### line 997: `defp count_delta_state`

```elixir
defp count_delta_state(entries, state) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `state` - внутреннее состояние GenServer/cache/manager.

### line 1001: `defp empty_age_stats`

```elixir
defp empty_age_stats do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1005: `defp record_age`

```elixir
defp record_age(stats, age_ms) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `stats` - аргумент функции; конкретный смысл задаётся pattern match/guard `stats`.
- `age_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `age_ms`.

### line 1015: `defp finalize_age_stats`

```elixir
defp finalize_age_stats(%{count: 0}) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `%{count: 0}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{count: 0}`.

### line 1019: `defp finalize_age_stats`

```elixir
defp finalize_age_stats(stats) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `stats` - аргумент функции; конкретный смысл задаётся pattern match/guard `stats`.

### line 1028: `defp oldest_entry_age_ms`

```elixir
defp oldest_entry_age_ms([], _now_ms), do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_now_ms`.

### line 1030: `defp oldest_entry_age_ms`

```elixir
defp oldest_entry_age_ms(entries, now_ms) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.

### line 1038: `defp oldest_entry_queued_ms`

```elixir
defp oldest_entry_queued_ms(entries, fallback_ms) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `fallback_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `fallback_ms`.

### line 1044: `defp table_size`

```elixir
defp table_size(table_name) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `table_name` - ETS table или имя таблицы cache/metrics.

### line 1051: `defp table_memory_bytes`

```elixir
defp table_memory_bytes(table_name) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `table_name` - ETS table или имя таблицы cache/metrics.

### line 1058: `defp stats_counters`

```elixir
defp stats_counters do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1070: `defp new_counters`

```elixir
defp new_counters do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1074: `defp increment_counter`

```elixir
defp increment_counter(key, amount \\ 1) defp increment_counter(_key, amount) when not is_integer(amount) or amount <= 0, do: :ok
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `key` - ключ cache/index/queue lookup.
- `amount` - аргумент функции; конкретный смысл задаётся pattern match/guard `amount \\ 1`.

### line 1075: `defp increment_counter`

```elixir
defp increment_counter(_key, amount) when not is_integer(amount) or amount <= 0, do: :ok
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `key` - ключ cache/index/queue lookup.
- `amount` - аргумент функции; конкретный смысл задаётся pattern match/guard `amount`.

### line 1077: `defp increment_counter`

```elixir
defp increment_counter(key, amount) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `key` - ключ cache/index/queue lookup.
- `amount` - аргумент функции; конкретный смысл задаётся pattern match/guard `amount`.

### line 1081: `defp counter_value`

```elixir
defp counter_value(key) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `key` - ключ cache/index/queue lookup.

### line 1086: `defp counter_index`

```elixir
defp counter_index(unquote(key)), do: unquote(index)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `unquote` - аргумент функции; конкретный смысл задаётся pattern match/guard `unquote(key)`.

### line 1089: `defp cached_keys_with_inserted_at`

```elixir
defp cached_keys_with_inserted_at(table) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
