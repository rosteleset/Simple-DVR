# `SesameDvr.Storage.VolumeIndexCache`

ETS/cache слой для чтения VolumeIndex и listings index paths.

- Исходник: `lib/sesame_dvr/storage/volume_index_cache.ex`
- Функций/клауза: 39

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

ETS/cache слой для чтения VolumeIndex и listings index paths. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в каскаде индексов.

## Функции

### line 11: `def start_link`

```elixir
def start_link(opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 19: `def init`

```elixir
def init(_opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 25: `def handle_call`

```elixir
def handle_call(:ensure_tables, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:ensure_tables` - часть `.cidx` layout: header/table/slot/block.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 30: `def get_or_load`

```elixir
def get_or_load(index_path, loader, opts \\ []) when is_binary(index_path) and is_function(loader, 0) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 35: `def get_or_list_paths`

```elixir
def get_or_list_paths(cache_key, dir_path, loader, opts \\ []) when is_atom(cache_key) and is_binary(dir_path) and is_function(loader, 0) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `cache_key` - key или список keys для cache/index lookup.
- `dir_path` - filesystem path/root для index или media files.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 42: `def put`

```elixir
def put(index_path, result, opts \\ []) when is_binary(index_path) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `result` - аргумент функции; конкретный смысл задаётся pattern match/guard `result`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 54: `def clear`

```elixir
def clear do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 59: `def invalidate`

```elixir
def invalidate(index_path) when is_binary(index_path) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `index_path` - index map/path или durable index representation.

### line 66: `def invalidate_dir`

```elixir
def invalidate_dir(dir_path) when is_binary(dir_path) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `dir_path` - filesystem path/root для index или media files.

### line 73: `def size`

```elixir
def size, do: table_size(@table) + table_size(@path_table)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.** Нет явных параметров.

### line 75: `defp get_or_load_cached`

```elixir
defp get_or_load_cached(index_path, loader, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 99: `defp get_or_list_paths_cached`

```elixir
defp get_or_list_paths_cached(cache_key, dir_path, loader, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `cache_key` - key или список keys для cache/index lookup.
- `dir_path` - filesystem path/root для index или media files.
- `loader` - аргумент функции; конкретный смысл задаётся pattern match/guard `loader`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 118: `defp cache_enabled?`

```elixir
defp cache_enabled?(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 122: `defp max_size`

```elixir
defp max_size(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 130: `defp normalize_max_size`

```elixir
defp normalize_max_size(value) when is_integer(value), do: value
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 131: `defp normalize_max_size`

```elixir
defp normalize_max_size(_value), do: @default_max_size
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 133: `defp ttl_ms`

```elixir
defp ttl_ms(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 141: `defp normalize_ttl_ms`

```elixir
defp normalize_ttl_ms(value) when is_integer(value), do: max(value, 0)
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 142: `defp normalize_ttl_ms`

```elixir
defp normalize_ttl_ms(_value), do: @default_ttl_ms
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 144: `defp clear_table`

```elixir
defp clear_table(table_name), do: table_name |> ensure_table() |> ets_delete_all_objects()
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_name` - часть `.cidx` layout: header/table/slot/block.

### line 146: `defp table_size`

```elixir
defp table_size(table_name) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_name` - часть `.cidx` layout: header/table/slot/block.

### line 153: `defp ensure_table`

```elixir
defp ensure_table(table_name) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_name` - часть `.cidx` layout: header/table/slot/block.

### line 158: `defp ensure_owner_tables`

```elixir
defp ensure_owner_tables do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 174: `defp ensure_tables_created`

```elixir
defp ensure_tables_created do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 179: `defp create_table`

```elixir
defp create_table(table_name) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_name` - часть `.cidx` layout: header/table/slot/block.

### line 201: `defp prune_if_over_size`

```elixir
defp prune_if_over_size(table, now_ms, ttl_ms, max_size) when is_integer(max_size) and max_size > 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `max_size`.

### line 214: `defp prune_if_over_size`

```elixir
defp prune_if_over_size(_table, _now_ms, _ttl_ms, _max_size), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_now_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `_max_size`.

### line 216: `defp prune_expired`

```elixir
defp prune_expired(table, now_ms, ttl_ms) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `now_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `now_ms`.
- `ttl_ms` - временной параметр/возраст/задержка в миллисекундах.

### line 225: `defp prune_to_max_size`

```elixir
defp prune_to_max_size(table, max_size) when is_integer(max_size) and max_size > 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `max_size`.

### line 239: `defp prune_to_max_size`

```elixir
defp prune_to_max_size(_table, _max_size), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `max_size` - аргумент функции; конкретный смысл задаётся pattern match/guard `_max_size`.

### line 241: `defp cached_keys_with_inserted_at`

```elixir
defp cached_keys_with_inserted_at(table) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.

### line 247: `defp ets_lookup`

```elixir
defp ets_lookup(table, key), do: retry_missing_table(table, &:ets.lookup(&1, key))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `key` - key или список keys для cache/index lookup.

### line 248: `defp ets_insert`

```elixir
defp ets_insert(table, entry), do: retry_missing_table(table, &:ets.insert(&1, entry))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 249: `defp ets_delete`

```elixir
defp ets_delete(table, key), do: retry_missing_table(table, &:ets.delete(&1, key))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `key` - key или список keys для cache/index lookup.

### line 251: `defp ets_match_delete`

```elixir
defp ets_match_delete(table, pattern), do: retry_missing_table(table, &:ets.match_delete(&1, pattern))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `pattern` - аргумент функции; конкретный смысл задаётся pattern match/guard `pattern`.

### line 254: `defp ets_delete_all_objects`

```elixir
defp ets_delete_all_objects(table), do: retry_missing_table(table, &:ets.delete_all_objects(&1))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.

### line 255: `defp ets_select`

```elixir
defp ets_select(table, spec), do: retry_missing_table(table, &:ets.select(&1, spec))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `spec` - аргумент функции; конкретный смысл задаётся pattern match/guard `spec`.

### line 256: `defp ets_info`

```elixir
defp ets_info(table, item), do: retry_missing_table(table, &:ets.info(&1, item))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `item` - аргумент функции; конкретный смысл задаётся pattern match/guard `item`.

### line 258: `defp retry_missing_table`

```elixir
defp retry_missing_table(table, fun) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `fun` - аргумент функции; конкретный смысл задаётся pattern match/guard `fun`.
