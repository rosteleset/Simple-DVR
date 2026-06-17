# `SesameDvr.Onvif.MotionEventRangeStore`

Хранит motion=true ranges для event-archive playback.

- Исходник: `lib/sesame_dvr/onvif/motion_event_range_store.ex`
- Функций/клауза: 49

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Хранит motion=true ranges для event-archive playback. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в ONVIF/event pipeline.

## Функции

### line 12: `def append`

```elixir
def append(camera, range, opts \\ [])
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `camera` - имя камеры/stream или связь ONVIF device с камерой.
- `range` - motion range/timeline временной интервал.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 14: `def append`

```elixir
def append(camera, %{from_unix_ms: from_ms, to_unix_ms: to_ms}, opts)
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `camera` - имя камеры/stream или связь ONVIF device с камерой.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 54: `def append`

```elixir
def append(_camera, _range, _opts), do: :ok
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `_camera` - имя камеры/stream или связь ONVIF device с камерой.
- `_range` - motion range/timeline временной интервал.
- `_opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 56: `def ranges`

```elixir
def ranges(camera, from_ms, to_ms, opts \\ [])
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `camera` - имя камеры/stream или связь ONVIF device с камерой.
- `from_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 58: `def ranges`

```elixir
def ranges(camera, from_ms, to_ms, opts)
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `camera` - имя камеры/stream или связь ONVIF device с камерой.
- `from_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 99: `def ranges`

```elixir
def ranges(_camera, _from_ms, _to_ms, _opts), do: []
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `_camera` - имя камеры/stream или связь ONVIF device с камерой.
- `_from_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_to_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 101: `def ranges_by_hour`

```elixir
def ranges_by_hour(camera, from_ms, to_ms, opts \\ []) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `camera` - имя камеры/stream или связь ONVIF device с камерой.
- `from_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 110: `def dir`

```elixir
def dir(opts \\ []), do: root_dir(opts)
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 112: `def camera_dir`

```elixir
def camera_dir(camera, opts \\ []) when is_binary(camera) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `camera` - имя камеры/stream или связь ONVIF device с камерой.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 117: `def stage_camera_clear`

```elixir
def stage_camera_clear(camera, opts \\ []) when is_binary(camera) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `camera` - имя камеры/stream или связь ONVIF device с камерой.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 136: `def stats`

```elixir
def stats(opts \\ []) do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 155: `def reset_metrics`

```elixir
def reset_metrics! do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `! do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 164: `defp append_record`

```elixir
defp append_record(path, dir, day_start_ms, from_in_day, to_in_day) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day_start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from_in_day` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_in_day` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 184: `defp ensure_file`

```elixir
defp ensure_file(path, dir, day_start_ms) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day_start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 204: `defp read_day`

```elixir
defp read_day(path, expected_day_start_ms) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected_day_start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 228: `defp decode_file`

```elixir
defp decode_file( << @magic::binary, 1::unsigned-big-integer-size(16), header_size::unsigned-big-integer-size(16), @record_size::unsigned-big-integer-size(16), _flags::unsigned-big-integer-size(16), day_start_ms::signed-big-integer-size(64), _rest::binary >> = body, expected_day_start_ms )
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `<< @magic::binary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `1::unsigned-big-integer-size(16)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `header_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `@record_size::unsigned-big-integer-size(16)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_flags` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day_start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_rest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected_day_start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 245: `defp decode_file`

```elixir
defp decode_file(_body, _expected_day_start_ms), do: :error
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_expected_day_start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 247: `defp decode_records`

```elixir
defp decode_records(<<record::binary-size(@record_size), rest::binary>>, day_start_ms, acc) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `<<record::binary-size(@record_size)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `rest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day_start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 258: `defp decode_records`

```elixir
defp decode_records(tail, _day_start_ms, acc) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `tail` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_day_start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 266: `defp decode_record`

```elixir
defp decode_record( << payload::binary-size(28), crc::unsigned-big-integer-size(32), _reserved::size(64) >>, day_start_ms ) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `<< payload::binary-size(28)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `crc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_reserved` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day_start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 291: `defp days_for_range`

```elixir
defp days_for_range(from_ms, to_ms) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `from_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 300: `defp split_range_by_hour`

```elixir
defp split_range_by_hour(%{from_ms: from_ms, to_ms: to_ms}) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 316: `defp merge_ranges`

```elixir
defp merge_ranges(ranges) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `ranges` - motion range/timeline временной интервал.

### line 331: `defp range_intersects`

```elixir
defp range_intersects?(%{from_ms: from_ms, to_ms: to_ms}, left_ms, right_ms), do: from_ms < right_ms and to_ms > left_ms
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `?(%{from_ms: from_ms, to_ms: to_ms}, left_ms, right_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 334: `defp path_for_day`

```elixir
defp path_for_day(dir, camera, day_start_ms) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - имя камеры/stream или связь ONVIF device с камерой.
- `day_start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 339: `defp root_dir`

```elixir
defp root_dir(opts) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 346: `defp safe_name`

```elixir
defp safe_name(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 354: `defp staged_camera_dir_name`

```elixir
defp staged_camera_dir_name(camera) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `camera` - имя камеры/stream или связь ONVIF device с камерой.

### line 360: `defp day_start_ms`

```elixir
defp day_start_ms(unix_ms), do: div(unix_ms, 86_400_000) * 86_400_000
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 361: `defp hour_start_ms`

```elixir
defp hour_start_ms(unix_ms), do: div(unix_ms, @hour_ms) * @hour_ms
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 363: `defp hour_key`

```elixir
defp hour_key(unix_ms) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 375: `defp pad`

```elixir
defp pad(value, width \\ 2) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `width` - ключ или идентификатор device/event/cache записи.

### line 381: `defp operation_stats`

```elixir
defp operation_stats(table, operation, items_key, errors_key) do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `operation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `items_key` - ключ или идентификатор device/event/cache записи.
- `errors_key` - ключ или идентификатор device/event/cache записи.

### line 397: `defp record_operation`

```elixir
defp record_operation(operation, started_us) when is_integer(started_us) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `operation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 409: `defp operation_key`

```elixir
defp operation_key(operation, suffix), do: {operation, suffix}
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `operation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `suffix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 411: `defp update_min`

```elixir
defp update_min(table, key, value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 420: `defp update_max`

```elixir
defp update_max(table, key, value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 429: `defp increment`

```elixir
defp increment(key), do: increment(key, 1)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `key` - ключ или идентификатор device/event/cache записи.

### line 431: `defp increment`

```elixir
defp increment(_key, amount) when not (is_integer(amount) and amount > 0), do: :ok
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_key` - ключ или идентификатор device/event/cache записи.
- `amount` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 433: `defp increment`

```elixir
defp increment(key, amount) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `key` - ключ или идентификатор device/event/cache записи.
- `amount` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 438: `defp update_counter`

```elixir
defp update_counter(table, key, amount) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.
- `amount` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 442: `defp lookup_counter`

```elixir
defp lookup_counter(table, key) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.

### line 449: `defp avg_ms`

```elixir
defp avg_ms(_total_us, 0), do: 0.0
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_total_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 450: `defp avg_ms`

```elixir
defp avg_ms(total_us, calls), do: ms(total_us / calls)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `total_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `calls` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 452: `defp ms`

```elixir
defp ms(value) when is_integer(value) or is_float(value), do: Float.round(value / 1_000, 3)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 453: `defp ms`

```elixir
defp ms(_value), do: 0.0
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 455: `defp io_opts`

```elixir
defp io_opts(path) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 459: `defp now_us`

```elixir
defp now_us, do: System.monotonic_time(:microsecond)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- Нет явных параметров.

### line 461: `defp ensure_table`

```elixir
defp ensure_table do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- Нет явных параметров.
