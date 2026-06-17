# `SesameDvr.Storage.TimelapseSegmentsCache`

Cache timelapse segment lists/ranges для player timeline/status.

- Исходник: `lib/sesame_dvr/storage/timelapse_segments_cache.ex`
- Функций/клауза: 52

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Cache timelapse segment lists/ranges для player timeline/status. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 16: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/queue/cache процесс модуля.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 20: `def get`

```elixir
def get(camera_name, from_unix, to_unix, builder, opts \\ [])
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `builder` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 22: `def get`

```elixir
def get(camera_name, from_unix, to_unix, builder, opts)
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `builder` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 32: `def get`

```elixir
def get(_camera_name, _from_unix, _to_unix, builder, _opts) when is_function(builder, 0) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `_camera_name` - имя камеры, camera summary или camera-level ключ.
- `_from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `builder` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 36: `def invalidate`

```elixir
def invalidate(camera_name) when is_binary(camera_name) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 48: `def invalidate`

```elixir
def invalidate(_camera_name), do: :ok
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `_camera_name` - имя камеры, camera summary или camera-level ключ.

### line 50: `def clear`

```elixir
def clear do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 56: `def flush`

```elixir
def flush(timeout_or_opts \\ 60_000)
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `timeout_or_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 57: `def flush`

```elixir
def flush(_timeout_or_opts), do: :ok
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `_timeout_or_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 59: `def stats`

```elixir
def stats(_timeout \\ 5_000) do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- `_timeout` - таймаут ожидания ответа, flush/drain или фоновой операции в миллисекундах.

### line 83: `def pid`

```elixir
def pid, do: Process.whereis(__MODULE__)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 86: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 92: `defp cached_get`

```elixir
defp cached_get(camera_name, from_unix, to_unix, builder, opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `builder` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 121: `defp cache_lookup`

```elixir
defp cache_lookup(key, opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `key` - ключ или идентификатор записи/задачи/индекса.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 141: `defp put_cache`

```elixir
defp put_cache(key, camera_name, response, opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `key` - ключ или идентификатор записи/задачи/индекса.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 160: `defp response_count`

```elixir
defp response_count(response, key) when is_map(response) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 167: `defp response_count`

```elixir
defp response_count(_response, _key), do: 0
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `_response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор записи/задачи/индекса.

### line 169: `defp counter_key`

```elixir
defp counter_key(:hit), do: :hits
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `:hit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 171: `defp cache_enabled`

```elixir
defp cache_enabled?(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `?(opts) do` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 175: `defp cache_ttl_ms`

```elixir
defp cache_ttl_ms(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 183: `defp max_entries`

```elixir
defp max_entries(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 191: `defp option_int`

```elixir
defp option_int(value, _default, min) when is_integer(value), do: max(value, min)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 192: `defp option_int`

```elixir
defp option_int(_value, default, min), do: max(default, min)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 194: `defp write_cached_stats`

```elixir
defp write_cached_stats(state) do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 207: `defp cached_stats`

```elixir
defp cached_stats do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- Нет явных параметров.

### line 214: `defp counter_stats`

```elixir
defp counter_stats do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- Нет явных параметров.

### line 236: `defp merge_counter_stats`

```elixir
defp merge_counter_stats(base, counters) do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- `base` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `defp counter_value`

```elixir
defp counter_value(table, key) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 250: `defp counter_value_or_nil`

```elixir
defp counter_value_or_nil(table, key) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 257: `defp average_ms`

```elixir
defp average_ms(_total, 0), do: nil
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 258: `defp average_ms`

```elixir
defp average_ms(total, count), do: total / count
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 260: `defp bump_counter`

```elixir
defp bump_counter(key, increment \\ 1) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `key` - ключ или идентификатор записи/задачи/индекса.
- `increment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 265: `defp record_sync_build_ms`

```elixir
defp record_sync_build_ms(elapsed_ms) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `elapsed_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 275: `defp update_min`

```elixir
defp update_min(table, key, value) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 282: `defp update_max`

```elixir
defp update_max(table, key, value) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 289: `defp prune_cache`

```elixir
defp prune_cache(table, max_entries) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 299: `defp touch_watched`

```elixir
defp touch_watched(camera_name, now_ms \\ monotonic_ms()) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 304: `defp prune_unwatched`

```elixir
defp prune_unwatched(ttl_ms) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 319: `defp forget_camera`

```elixir
defp forget_camera(camera_name) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 324: `defp delete_camera_cache`

```elixir
defp delete_camera_cache(camera_name) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 342: `defp cache_size`

```elixir
defp cache_size, do: table_size(@cache_table)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 343: `defp watched_size`

```elixir
defp watched_size, do: table_size(@watched_table)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 345: `defp table_size`

```elixir
defp table_size(table) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 352: `defp clear_table`

```elixir
defp clear_table(table) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 359: `defp ensure_tables`

```elixir
defp ensure_tables do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 366: `defp ensure_cache_table`

```elixir
defp ensure_cache_table, do: ensure_table(@cache_table, [:named_table, :public, :set, read_concurrency: true])
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 369: `defp ensure_watched_table`

```elixir
defp ensure_watched_table, do: ensure_table(@watched_table, [:named_table, :public, :set, read_concurrency: true])
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 372: `defp ensure_stats_table`

```elixir
defp ensure_stats_table, do:
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- Нет явных параметров.

### line 382: `defp ensure_table`

```elixir
defp ensure_table(name, opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 396: `defp monotonic_ms`

```elixir
defp monotonic_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 397: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 399: `defp table_memory_bytes`

```elixir
defp table_memory_bytes(table_name) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
