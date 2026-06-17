# `SesameDvr.Storage.CameraIndexCache`

Объединённый ETS cache для CameraIndex layout/index/path reads и volume delta handoff.

- Исходник: `lib/sesame_dvr/storage/camera_index_cache.ex`
- Функций/клауза: 114

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Объединённый ETS cache для CameraIndex layout/index/path reads и volume delta handoff. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в каскаде индексов.

## Функции

### line 34: `def start_link`

```elixir
def start_link(opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 42: `def init`

```elixir
def init(_opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 48: `def handle_call`

```elixir
def handle_call(:ensure_tables, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:ensure_tables` - часть `.cidx` layout: header/table/slot/block.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 53: `def get_or_load`

```elixir
def get_or_load(index_path, loader, opts \\ []) when is_binary(index_path) and is_function(loader, 0) do
```

**Роль.** читает CameraIndex из cache или loader.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 62: `def get_or_list_paths`

```elixir
def get_or_list_paths(cache_key, dir_path, loader, opts \\ []) when is_atom(cache_key) and is_binary(dir_path) and is_function(loader, 0) do
```

**Роль.** читает listing paths из cache или loader.

**Параметры.**

- `cache_key` - key или список keys для cache/index lookup.
- `dir_path` - filesystem path/root для index или media files.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 71: `def put`

```elixir
def put(index_path, result, opts \\ []) when is_binary(index_path) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `result` - аргумент функции; конкретный смысл задаётся pattern match/guard `result`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 92: `def clear`

```elixir
def clear do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 100: `def invalidate`

```elixir
def invalidate(index_path) when is_binary(index_path) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `index_path` - index map/path или durable index representation.

### line 107: `def invalidate_dir`

```elixir
def invalidate_dir(dir_path) when is_binary(dir_path) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `dir_path` - filesystem path/root для index или media files.

### line 114: `def clear_layout_cache`

```elixir
def clear_layout_cache do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 118: `def get_layout`

```elixir
def get_layout(path, opts \\ []) when is_binary(path) do
```

**Роль.** читает `.cidx` layout cache entry.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 140: `def put_layout`

```elixir
def put_layout(path, layout, opts \\ [])
```

**Роль.** кладёт `.cidx` layout cache entry.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `layout` - часть `.cidx` layout: header/table/slot/block.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 142: `def put_layout`

```elixir
def put_layout(path, %{header: header, table_entries: table_entries} = layout, opts) when is_binary(path) and is_map(header) and is_list(table_entries) do
```

**Роль.** кладёт `.cidx` layout cache entry.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `%{header: header, table_entries: table_entries}` - часть `.cidx` layout: header/table/slot/block.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 147: `def put_layout`

```elixir
def put_layout(path, layout, opts) when is_binary(path) and is_tuple(layout) do
```

**Роль.** кладёт `.cidx` layout cache entry.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `layout` - часть `.cidx` layout: header/table/slot/block.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 151: `def put_layout`

```elixir
def put_layout(_path, _layout, _opts), do: {:ok, %{expired: 0, overLimit: 0}}
```

**Роль.** кладёт `.cidx` layout cache entry.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `layout` - часть `.cidx` layout: header/table/slot/block.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 153: `defp do_put_layout`

```elixir
defp do_put_layout(path, layout, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `layout` - часть `.cidx` layout: header/table/slot/block.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 161: `def invalidate_layout`

```elixir
def invalidate_layout(path) when is_binary(path) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 168: `def size`

```elixir
def size do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 172: `def memory_bytes`

```elixir
def memory_bytes do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 176: `def stats`

```elixir
def stats(opts \\ []) do
```

**Роль.** возвращает статистику всех частей CameraIndex cache.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 244: `def layout_cache_stats`

```elixir
def layout_cache_stats do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 251: `defp layout_expired?`

```elixir
defp layout_expired?(_now_ms, _inserted_at_ms, ttl_ms) when not is_integer(ttl_ms) or ttl_ms <= 0, do: false
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_now_ms`.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_inserted_at_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 255: `defp layout_expired?`

```elixir
defp layout_expired?(now_ms, inserted_at_ms, ttl_ms), do: now_ms - inserted_at_ms > ttl_ms
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `inserted_at_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 258: `defp layout_prune`

```elixir
defp layout_prune(table, now_ms, opts, keep_path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `keep_path` - filesystem path/root для index или media files.

### line 264: `defp prune_expired_layout`

```elixir
defp prune_expired_layout(table, now_ms, ttl_ms) when is_integer(ttl_ms) and ttl_ms > 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 272: `defp prune_expired_layout`

```elixir
defp prune_expired_layout(_table, _now_ms, _ttl_ms), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_now_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 274: `defp prune_layout_to_max`

```elixir
defp prune_layout_to_max(table, max_size, keep_path) when is_integer(max_size) and max_size > 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `max_size`.
- `keep_path` - filesystem path/root для index или media files.

### line 293: `defp prune_layout_to_max`

```elixir
defp prune_layout_to_max(_table, _max_size, _keep_path), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `_max_size`.
- `keep_path` - filesystem path/root для index или media files.

### line 295: `def mark_volume_index_pending`

```elixir
def mark_volume_index_pending(volume_id, camera, volume_root, opts \\ [])
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `volume_root` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 297: `def mark_volume_index_pending`

```elixir
def mark_volume_index_pending(volume_id, camera, volume_root, opts) when is_binary(volume_id) and is_binary(camera) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `volume_root` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 353: `def mark_volume_index_pending`

```elixir
def mark_volume_index_pending(_volume_id, _camera, _volume_root, _opts), do: :ok
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `volume_root` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 355: `def volume_delta_keys`

```elixir
def volume_delta_keys(opts \\ []) do
```

**Роль.** возвращает pending volume delta keys.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 385: `def volume_delta_volume_keys`

```elixir
def volume_delta_volume_keys(opts \\ []) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 416: `def ack_volume_index_delta`

```elixir
def ack_volume_index_delta(volume_id, camera, generation, opts \\ [])
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 418: `def ack_volume_index_delta`

```elixir
def ack_volume_index_delta(volume_id, camera, generation, opts) when is_binary(volume_id) and is_binary(camera) and is_integer(generation) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 439: `def ack_volume_index_delta`

```elixir
def ack_volume_index_delta(_volume_id, _camera, _generation, _opts), do: :ok
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `_generation`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 441: `def volume_delta_stats`

```elixir
def volume_delta_stats(opts \\ []) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 488: `defp get_or_load_cached`

```elixir
defp get_or_load_cached(index_path, loader, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 510: `defp load_camera_index`

```elixir
defp load_camera_index(index_path, loader, now_ms, ttl_ms, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 535: `defp get_or_list_paths_cached`

```elixir
defp get_or_list_paths_cached(cache_key, dir_path, loader, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `cache_key` - key или список keys для cache/index lookup.
- `dir_path` - filesystem path/root для index или media files.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 558: `defp load_path_list`

```elixir
defp load_path_list(key, loader, now_ms, ttl_ms, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `key` - key или список keys для cache/index lookup.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 567: `defp cache_enabled?`

```elixir
defp cache_enabled?(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 571: `defp cacheable_camera_index_result?`

```elixir
defp cacheable_camera_index_result?({:ok, %{hours: hours}}) when is_map(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `{:ok, %{hours: hours}}` - hour key/path/update/placement для CameraIndex.

### line 582: `defp cacheable_camera_index_result?`

```elixir
defp cacheable_camera_index_result?({:ok, _index}), do: false
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `{:ok, _index}` - index map/path или durable index representation.

### line 583: `defp cacheable_camera_index_result?`

```elixir
defp cacheable_camera_index_result?(_result), do: true
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `result` - аргумент функции; конкретный смысл задаётся pattern match/guard `_result`.

### line 585: `defp volume_delta_enabled?`

```elixir
defp volume_delta_enabled?(opts) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 590: `defp max_size`

```elixir
defp max_size(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 598: `defp normalize_max_size`

```elixir
defp normalize_max_size(value) when is_integer(value), do: value
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 599: `defp normalize_max_size`

```elixir
defp normalize_max_size(_value), do: @default_max_size
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 601: `defp max_bytes`

```elixir
defp max_bytes(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 609: `defp normalize_max_bytes`

```elixir
defp normalize_max_bytes(value) when is_integer(value), do: value
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 610: `defp normalize_max_bytes`

```elixir
defp normalize_max_bytes(_value), do: @default_max_bytes
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 612: `defp volume_delta_max_size`

```elixir
defp volume_delta_max_size(opts) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 628: `defp ttl_ms`

```elixir
defp ttl_ms(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 636: `defp normalize_ttl_ms`

```elixir
defp normalize_ttl_ms(value) when is_integer(value), do: max(value, 0)
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 637: `defp normalize_ttl_ms`

```elixir
defp normalize_ttl_ms(_value), do: @default_ttl_ms
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 639: `defp clear_table`

```elixir
defp clear_table(table_name) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_name` - часть `.cidx` layout: header/table/slot/block.

### line 645: `defp table_size`

```elixir
defp table_size(table_name) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_name` - часть `.cidx` layout: header/table/slot/block.

### line 652: `defp table_memory_bytes`

```elixir
defp table_memory_bytes(table_name) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_name` - часть `.cidx` layout: header/table/slot/block.

### line 659: `defp ensure_table`

```elixir
defp ensure_table(table_name) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_name` - часть `.cidx` layout: header/table/slot/block.

### line 667: `defp ensure_owner_tables`

```elixir
defp ensure_owner_tables do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 683: `defp ensure_tables_created`

```elixir
defp ensure_tables_created do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 687: `defp create_table`

```elixir
defp create_table(table_name) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_name` - часть `.cidx` layout: header/table/slot/block.

### line 709: `defp prune_if_over_limits`

```elixir
defp prune_if_over_limits(table, now_ms, ttl_ms, max_size, max_bytes, protected_key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `max_size`.
- `max_bytes` - binary payload/bytes/CRC для durable формата или IO.
- `protected_key` - key или список keys для cache/index lookup.

### line 722: `defp over_size_limit?`

```elixir
defp over_size_limit?(table, max_size) when is_integer(max_size) and max_size > 0, do: ets_info(table, :size) > max_size
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `max_size`.

### line 725: `defp over_size_limit?`

```elixir
defp over_size_limit?(_table, _max_size), do: false
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `_max_size`.

### line 727: `defp over_byte_limit?`

```elixir
defp over_byte_limit?(table, max_bytes) when is_integer(max_bytes) and max_bytes > 0, do: ets_memory_bytes(table) > max_bytes
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_bytes` - binary payload/bytes/CRC для durable формата или IO.

### line 730: `defp over_byte_limit?`

```elixir
defp over_byte_limit?(_table, _max_bytes), do: false
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_bytes` - binary payload/bytes/CRC для durable формата или IO.

### line 732: `defp prune_expired`

```elixir
defp prune_expired(table, now_ms, ttl_ms) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 744: `defp prune_to_max_size`

```elixir
defp prune_to_max_size(table, max_size, protected_key) when is_integer(max_size) and max_size > 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `max_size`.
- `protected_key` - key или список keys для cache/index lookup.

### line 760: `defp prune_to_max_size`

```elixir
defp prune_to_max_size(_table, _max_size, _protected_key), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `_max_size`.
- `protected_key` - key или список keys для cache/index lookup.

### line 762: `defp prune_to_max_bytes`

```elixir
defp prune_to_max_bytes(table, max_bytes, protected_key) when is_integer(max_bytes) and max_bytes > 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_bytes` - binary payload/bytes/CRC для durable формата или IO.
- `protected_key` - key или список keys для cache/index lookup.

### line 790: `defp prune_to_max_bytes`

```elixir
defp prune_to_max_bytes(_table, _max_bytes, _protected_key), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_bytes` - binary payload/bytes/CRC для durable формата или IO.
- `protected_key` - key или список keys для cache/index lookup.

### line 792: `defp ets_memory_bytes`

```elixir
defp ets_memory_bytes(table) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.

### line 796: `defp cached_keys_with_inserted_at`

```elixir
defp cached_keys_with_inserted_at(table) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.

### line 802: `defp volume_delta_filter`

```elixir
defp volume_delta_filter(:all), do: :all
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `:all` - аргумент функции; конкретный смысл задаётся pattern match/guard `:all`.

### line 803: `defp volume_delta_filter`

```elixir
defp volume_delta_filter(nil), do: :all
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 805: `defp volume_delta_filter`

```elixir
defp volume_delta_filter(volume_keys) when is_list(volume_keys) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `volume_keys` - storage volume, volume id/root или volume-level key.

### line 814: `defp volume_delta_filter`

```elixir
defp volume_delta_filter(_other), do: :all
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `other` - аргумент функции; конкретный смысл задаётся pattern match/guard `_other`.

### line 816: `defp volume_delta_entries`

```elixir
defp volume_delta_entries(table, :all), do: ets_tab2list(table)
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `:all` - аргумент функции; конкретный смысл задаётся pattern match/guard `:all`.

### line 817: `defp volume_delta_entries`

```elixir
defp volume_delta_entries(_table, []), do: []
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 819: `defp volume_delta_entries`

```elixir
defp volume_delta_entries(table, volume_keys) when is_list(volume_keys) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `volume_keys` - storage volume, volume id/root или volume-level key.

### line 831: `defp volume_delta_key`

```elixir
defp volume_delta_key(volume_id, camera), do: {:volume_delta, volume_id, camera}
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.

### line 833: `defp volume_delta_sort_key`

```elixir
defp volume_delta_sort_key( :oldest, {_volume_id, _root, _camera, _generation, queued_ms, _action, _camera_summary}, inserted_at_ms ), do: volume_delta_queued_ms(queued_ms, inserted_at_ms)
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `:oldest` - аргумент функции; конкретный смысл задаётся pattern match/guard `:oldest`.
- `{_volume_id, _root, _camera, _generation, queued_ms, _action, _camera_summary}` - storage volume, volume id/root или volume-level key.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `inserted_at_ms`.

### line 840: `defp volume_delta_sort_key`

```elixir
defp volume_delta_sort_key(_order, public, _inserted_at_ms), do: public
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `order` - аргумент функции; конкретный смысл задаётся pattern match/guard `_order`.
- `public` - аргумент функции; конкретный смысл задаётся pattern match/guard `public`.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_inserted_at_ms`.

### line 842: `defp volume_delta_queued_ms`

```elixir
defp volume_delta_queued_ms(queued_ms, _inserted_at_ms) when is_integer(queued_ms), do: queued_ms
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `queued_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `queued_ms`.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_inserted_at_ms`.

### line 845: `defp volume_delta_queued_ms`

```elixir
defp volume_delta_queued_ms(_queued_ms, inserted_at_ms), do: inserted_at_ms
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `queued_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_queued_ms`.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `inserted_at_ms`.

### line 847: `defp new_volume_delta`

```elixir
defp new_volume_delta( volume_id, camera, volume_root, generation, queued_ms, action, camera_summary ) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `volume_root` - storage volume, volume id/root или volume-level key.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `queued_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `queued_ms`.
- `action` - аргумент функции; конкретный смысл задаётся pattern match/guard `action`.
- `camera_summary` - имя камеры, camera summary или camera-level delta.

### line 871: `defp public_volume_delta`

```elixir
defp public_volume_delta( %{ volume_id: volume_id, volume_root: volume_root, camera: camera, generation: generation, queued_ms: queued_ms } = delta ) when is_binary(volume_id) and is_binary(camera) and is_integer(generation) do
```

**Роль.** преобразует internal state в публичный status shape.

**Параметры.**

- `%{ volume_id: volume_id, volume_root: volume_root, camera: camera, generation: generation, queued_ms: queued_ms }` - storage volume, volume id/root или volume-level key.

### line 885: `defp public_volume_delta`

```elixir
defp public_volume_delta(_delta), do: nil
```

**Роль.** преобразует internal state в публичный status shape.

**Параметры.**

- `delta` - pending/applied delta или изменение для materializer cascade.

### line 887: `defp volume_delta_action`

```elixir
defp volume_delta_action(opts, existing \\ nil) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.
- `existing` - аргумент функции; конкретный смысл задаётся pattern match/guard `existing \\ nil`.

### line 906: `defp normalize_volume_delta_action`

```elixir
defp normalize_volume_delta_action(action) when action in [:upsert, :delete, :unknown], do: action
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `action` - аргумент функции; конкретный смысл задаётся pattern match/guard `action`.

### line 909: `defp normalize_volume_delta_action`

```elixir
defp normalize_volume_delta_action("upsert"), do: :upsert
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `"upsert"` - аргумент функции; конкретный смысл задаётся pattern match/guard `"upsert"`.

### line 910: `defp normalize_volume_delta_action`

```elixir
defp normalize_volume_delta_action("delete"), do: :delete
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `"delete"` - аргумент функции; конкретный смысл задаётся pattern match/guard `"delete"`.

### line 911: `defp normalize_volume_delta_action`

```elixir
defp normalize_volume_delta_action("unknown"), do: :unknown
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `"unknown"` - аргумент функции; конкретный смысл задаётся pattern match/guard `"unknown"`.

### line 912: `defp normalize_volume_delta_action`

```elixir
defp normalize_volume_delta_action(_action), do: :unknown
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `action` - аргумент функции; конкретный смысл задаётся pattern match/guard `_action`.

### line 914: `defp volume_delta_summary`

```elixir
defp volume_delta_summary(opts, existing \\ nil) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.
- `existing` - аргумент функции; конкретный смысл задаётся pattern match/guard `existing \\ nil`.

### line 921: `defp volume_delta_expired?`

```elixir
defp volume_delta_expired?(now_ms, inserted_at_ms, ttl_ms), do: is_integer(ttl_ms) and ttl_ms >= 0 and now_ms - inserted_at_ms > ttl_ms
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `inserted_at_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `inserted_at_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 924: `defp ets_lookup`

```elixir
defp ets_lookup(table, key), do: retry_missing_table(table, &:ets.lookup(&1, key))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `key` - key или список keys для cache/index lookup.

### line 925: `defp ets_delete`

```elixir
defp ets_delete(table, key), do: retry_missing_table(table, &:ets.delete(&1, key))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `key` - key или список keys для cache/index lookup.

### line 926: `defp ets_insert`

```elixir
defp ets_insert(table, entry), do: retry_missing_table(table, &:ets.insert(&1, entry))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 927: `defp ets_delete_all_objects`

```elixir
defp ets_delete_all_objects(table), do: retry_missing_table(table, &:ets.delete_all_objects/1)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.

### line 928: `defp ets_tab2list`

```elixir
defp ets_tab2list(table), do: retry_missing_table(table, &:ets.tab2list/1)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.

### line 930: `defp ets_match_object`

```elixir
defp ets_match_object(table, pattern), do: retry_missing_table(table, &:ets.match_object(&1, pattern))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `pattern` - аргумент функции; конкретный смысл задаётся pattern match/guard `pattern`.

### line 933: `defp ets_match_delete`

```elixir
defp ets_match_delete(table, pattern), do: retry_missing_table(table, &:ets.match_delete(&1, pattern))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `pattern` - аргумент функции; конкретный смысл задаётся pattern match/guard `pattern`.

### line 936: `defp ets_info`

```elixir
defp ets_info(table, key), do: retry_missing_table(table, &:ets.info(&1, key))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `key` - key или список keys для cache/index lookup.

### line 938: `defp retry_missing_table`

```elixir
defp retry_missing_table(table, fun) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `fun` - аргумент функции; конкретный смысл задаётся pattern match/guard `fun`.

### line 946: `defp stats_counters`

```elixir
defp stats_counters do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 958: `defp new_counters`

```elixir
defp new_counters do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 962: `defp increment_counter`

```elixir
defp increment_counter(key, amount \\ 1) defp increment_counter(_key, amount) when not is_integer(amount) or amount <= 0, do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `key` - key или список keys для cache/index lookup.
- `amount` - аргумент функции; конкретный смысл задаётся pattern match/guard `amount \\ 1`.

### line 963: `defp increment_counter`

```elixir
defp increment_counter(_key, amount) when not is_integer(amount) or amount <= 0, do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `key` - key или список keys для cache/index lookup.
- `amount` - аргумент функции; конкретный смысл задаётся pattern match/guard `amount`.

### line 965: `defp increment_counter`

```elixir
defp increment_counter(key, amount) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `key` - key или список keys для cache/index lookup.
- `amount` - аргумент функции; конкретный смысл задаётся pattern match/guard `amount`.

### line 969: `defp counter_value`

```elixir
defp counter_value(key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `key` - key или список keys для cache/index lookup.

### line 974: `defp counter_index`

```elixir
defp counter_index(unquote(key)), do: unquote(index)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `unquote` - аргумент функции; конкретный смысл задаётся pattern match/guard `unquote(key)`.
