# `SesameDvr.Storage.PreviewIndexCache`

Cache preview indexes/listings для preview controllers и generators.

- Исходник: `lib/sesame_dvr/storage/preview_index_cache.ex`
- Функций/клауза: 36

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Cache preview indexes/listings для preview controllers и generators. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 11: `def start_link`

```elixir
def start_link(opts) do
```

**Роль.** запускает GenServer/queue/cache процесс модуля.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 19: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 25: `def handle_call`

```elixir
def handle_call(:ensure_tables, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `:ensure_tables` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 30: `def get_or_load`

```elixir
def get_or_load(index_path, loader, opts \\ [])
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `index_path` - путь к index/artifact файлу или каталогу.
- `loader` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 39: `def get_or_list_paths`

```elixir
def get_or_list_paths(cache_key, dir_path, loader, opts \\ [])
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `cache_key` - ключ или идентификатор записи/задачи/индекса.
- `dir_path` - путь к index/artifact файлу или каталогу.
- `loader` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 48: `def clear`

```elixir
def clear do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 53: `def invalidate`

```elixir
def invalidate(index_path) when is_binary(index_path) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `index_path` - путь к index/artifact файлу или каталогу.

### line 60: `def invalidate_dir`

```elixir
def invalidate_dir(dir_path) when is_binary(dir_path) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `dir_path` - путь к index/artifact файлу или каталогу.

### line 67: `def size`

```elixir
def size do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 71: `defp get_or_load_cached`

```elixir
defp get_or_load_cached(index_path, loader, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `index_path` - путь к index/artifact файлу или каталогу.
- `loader` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 96: `defp get_or_list_paths_cached`

```elixir
defp get_or_list_paths_cached(cache_key, dir_path, loader, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `cache_key` - ключ или идентификатор записи/задачи/индекса.
- `dir_path` - путь к index/artifact файлу или каталогу.
- `loader` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 116: `defp cache_enabled`

```elixir
defp cache_enabled?(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `?(opts) do` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 120: `defp max_size`

```elixir
defp max_size(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 128: `defp normalize_max_size`

```elixir
defp normalize_max_size(value) when is_integer(value), do: value
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 129: `defp normalize_max_size`

```elixir
defp normalize_max_size(_value), do: @default_max_size
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 131: `defp ttl_ms`

```elixir
defp ttl_ms(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 139: `defp normalize_ttl_ms`

```elixir
defp normalize_ttl_ms(value) when is_integer(value), do: max(value, 0)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 140: `defp normalize_ttl_ms`

```elixir
defp normalize_ttl_ms(_value), do: @default_ttl_ms
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 142: `defp clear_table`

```elixir
defp clear_table(table_name) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 148: `defp table_size`

```elixir
defp table_size(table_name) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 155: `defp ensure_table`

```elixir
defp ensure_table(table_name) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 163: `defp ensure_owner_tables`

```elixir
defp ensure_owner_tables do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 179: `defp ensure_tables_created`

```elixir
defp ensure_tables_created do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 184: `defp create_table`

```elixir
defp create_table(table_name) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 206: `defp prune_expired`

```elixir
defp prune_expired(table, now_ms, ttl_ms) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 218: `defp prune_to_max_size`

```elixir
defp prune_to_max_size(table, max_size) when is_integer(max_size) and max_size > 0 do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 232: `defp prune_to_max_size`

```elixir
defp prune_to_max_size(_table, _max_size), do: :ok
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_max_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 234: `defp cached_keys_with_inserted_at`

```elixir
defp cached_keys_with_inserted_at(table) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 240: `defp ets_lookup`

```elixir
defp ets_lookup(table, key), do: retry_missing_table(table, &:ets.lookup(&1, key))
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 242: `defp ets_delete`

```elixir
defp ets_delete(table, key), do: retry_missing_table(table, &:ets.delete(&1, key))
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 244: `defp ets_insert`

```elixir
defp ets_insert(table, entry), do: retry_missing_table(table, &:ets.insert(&1, entry))
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - запись index/cache/job store, обрабатываемая функцией.

### line 246: `defp ets_delete_all_objects`

```elixir
defp ets_delete_all_objects(table), do: retry_missing_table(table, &:ets.delete_all_objects/1)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 248: `defp ets_match_delete`

```elixir
defp ets_match_delete(table, pattern), do: retry_missing_table(table, &:ets.match_delete(&1, pattern))
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `pattern` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 251: `defp ets_info`

```elixir
defp ets_info(table, key), do: retry_missing_table(table, &:ets.info(&1, key))
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 253: `defp ets_select`

```elixir
defp ets_select(table, spec), do: retry_missing_table(table, &:ets.select(&1, spec))
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `spec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 255: `defp retry_missing_table`

```elixir
defp retry_missing_table(table, fun) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
