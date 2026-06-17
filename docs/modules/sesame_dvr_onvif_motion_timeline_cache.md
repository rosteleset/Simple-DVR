# `SesameDvr.Onvif.MotionTimelineCache`

Cache motion timeline/ranges для UI/status.

- Исходник: `lib/sesame_dvr/onvif/motion_timeline_cache.ex`
- Функций/клауза: 48

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Cache motion timeline/ranges для UI/status. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в ONVIF/event pipeline.

## Функции

### line 15: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/subscriber/cache процесс модуля.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 19: `def get`

```elixir
def get( camera_name, from_unix, to_unix, bucket_seconds, devices_fingerprint, builder, opts \\ [] )
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `camera_name` - имя камеры/stream или связь ONVIF device с камерой.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bucket_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `devices_fingerprint` - ONVIF device config/client/event payload.
- `builder` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 29: `def get`

```elixir
def get(camera_name, from_unix, to_unix, bucket_seconds, devices_fingerprint, builder, opts)
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `camera_name` - имя камеры/stream или связь ONVIF device с камерой.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bucket_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `devices_fingerprint` - ONVIF device config/client/event payload.
- `builder` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 47: `def get`

```elixir
def get( _camera_name, _from_unix, _to_unix, _bucket_seconds, _devices_fingerprint, builder, _opts )
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `_camera_name` - имя камеры/stream или связь ONVIF device с камерой.
- `_from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_bucket_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_devices_fingerprint` - ONVIF device config/client/event payload.
- `builder` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 60: `def invalidate`

```elixir
def invalidate(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `camera_name` - имя камеры/stream или связь ONVIF device с камерой.

### line 66: `def invalidate`

```elixir
def invalidate(_camera_name), do: :ok
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `_camera_name` - имя камеры/stream или связь ONVIF device с камерой.

### line 68: `def clear`

```elixir
def clear do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- Нет явных параметров.

### line 73: `def flush`

```elixir
def flush(timeout_or_opts \\ 60_000)
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `timeout_or_opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 74: `def flush`

```elixir
def flush(_timeout_or_opts), do: :ok
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `_timeout_or_opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 76: `def stats`

```elixir
def stats(_timeout \\ 5_000) do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `_timeout` - таймаут ожидания ONVIF/API ответа в миллисекундах.

### line 99: `def pid`

```elixir
def pid, do: Process.whereis(__MODULE__)
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- Нет явных параметров.

### line 102: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `_opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 108: `defp cached_get`

```elixir
defp cached_get( camera_name, from_unix, to_unix, bucket_seconds, devices_fingerprint, builder, opts ) do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `camera_name` - имя камеры/stream или связь ONVIF device с камерой.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bucket_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `devices_fingerprint` - ONVIF device config/client/event payload.
- `builder` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 144: `defp cache_lookup`

```elixir
defp cache_lookup(key, opts) do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `key` - ключ или идентификатор device/event/cache записи.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 164: `defp put_cache`

```elixir
defp put_cache(key, camera_name, response, opts) do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `key` - ключ или идентификатор device/event/cache записи.
- `camera_name` - имя камеры/stream или связь ONVIF device с камерой.
- `response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 182: `defp response_count`

```elixir
defp response_count(response, key) when is_map(response) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.

### line 189: `defp response_count`

```elixir
defp response_count(_response, _key), do: 0
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор device/event/cache записи.

### line 191: `defp counter_key`

```elixir
defp counter_key(:hit), do: :hits
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `:hit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 193: `defp cache_enabled`

```elixir
defp cache_enabled?(opts) do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `?(opts) do` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 197: `defp cache_ttl_ms`

```elixir
defp cache_ttl_ms(opts) do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 205: `defp max_entries`

```elixir
defp max_entries(opts) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 213: `defp option_int`

```elixir
defp option_int(value, _default, min) when is_integer(value), do: max(value, min)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 214: `defp option_int`

```elixir
defp option_int(_value, default, min), do: max(default, min)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 216: `defp write_cached_stats`

```elixir
defp write_cached_stats(state) do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.

### line 228: `defp cached_stats`

```elixir
defp cached_stats do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- Нет явных параметров.

### line 235: `defp counter_stats`

```elixir
defp counter_stats do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- Нет явных параметров.

### line 257: `defp merge_counter_stats`

```elixir
defp merge_counter_stats(base, counters) do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `base` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 264: `defp counter_value`

```elixir
defp counter_value(table, key) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.

### line 271: `defp counter_value_or_nil`

```elixir
defp counter_value_or_nil(table, key) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.

### line 278: `defp average_ms`

```elixir
defp average_ms(_total, 0), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 279: `defp average_ms`

```elixir
defp average_ms(total, count), do: total / count
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 281: `defp bump_counter`

```elixir
defp bump_counter(key, increment \\ 1) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `key` - ключ или идентификатор device/event/cache записи.
- `increment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 286: `defp record_sync_build_ms`

```elixir
defp record_sync_build_ms(elapsed_ms) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `elapsed_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 296: `defp update_min`

```elixir
defp update_min(table, key, value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 303: `defp update_max`

```elixir
defp update_max(table, key, value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 310: `defp prune_cache`

```elixir
defp prune_cache(table, max_entries) do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 320: `defp prune_expired`

```elixir
defp prune_expired(ttl_ms) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 336: `defp delete_camera_cache`

```elixir
defp delete_camera_cache(camera_name) do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `camera_name` - имя камеры/stream или связь ONVIF device с камерой.

### line 355: `defp cache_size`

```elixir
defp cache_size, do: table_size(@cache_table)
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- Нет явных параметров.

### line 357: `defp table_size`

```elixir
defp table_size(table) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 364: `defp clear_table`

```elixir
defp clear_table(table) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 371: `defp ensure_tables`

```elixir
defp ensure_tables do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- Нет явных параметров.

### line 377: `defp ensure_cache_table`

```elixir
defp ensure_cache_table, do: ensure_table(@cache_table, [:named_table, :public, :set, read_concurrency: true])
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- Нет явных параметров.

### line 380: `defp ensure_stats_table`

```elixir
defp ensure_stats_table, do:
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- Нет явных параметров.

### line 390: `defp ensure_table`

```elixir
defp ensure_table(name, opts) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 404: `defp monotonic_ms`

```elixir
defp monotonic_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- Нет явных параметров.

### line 405: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 407: `defp table_memory_bytes`

```elixir
defp table_memory_bytes(table_name) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
