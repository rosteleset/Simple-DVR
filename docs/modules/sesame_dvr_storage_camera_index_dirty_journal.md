# `SesameDvr.Storage.CameraIndexDirtyJournal`

Durable journal dirty HourIndex/CameraIndex deltas для восстановления materializer state после crash.

- Исходник: `lib/sesame_dvr/storage/camera_index_dirty_journal.ex`
- Функций/клауза: 114

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Durable journal dirty HourIndex/CameraIndex deltas для восстановления materializer state после crash. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в каскаде индексов.

## Функции

### line 20: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 24: `def put_entry`

```elixir
def put_entry(entry, opts \\ [])
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 26: `def put_entry`

```elixir
def put_entry(entry, opts) when is_map(entry) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 37: `def put_entry`

```elixir
def put_entry(_entry, _opts), do: :ok
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 41: `def ack_delta`

```elixir
def ack_delta(_delta, _opts \\ []), do: :ok
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `delta` - pending/applied delta или изменение для materializer cascade.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 43: `def rotate_cycle`

```elixir
def rotate_cycle(volumes, opts \\ [])
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 45: `def rotate_cycle`

```elixir
def rotate_cycle(volumes, opts) when is_list(volumes) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 56: `def rotate_cycle`

```elixir
def rotate_cycle(_volumes, _opts), do: empty_cycle()
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 58: `def begin_cycle`

```elixir
def begin_cycle(volumes, opts \\ [])
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 60: `def begin_cycle`

```elixir
def begin_cycle(volumes, opts) when is_list(volumes) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 71: `def begin_cycle`

```elixir
def begin_cycle(_volumes, _opts), do: empty_cycle()
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 73: `def finish_cycle`

```elixir
def finish_cycle(cycle, opts \\ [])
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `cycle` - аргумент функции; конкретный смысл задаётся pattern match/guard `cycle`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 75: `def finish_cycle`

```elixir
def finish_cycle(%{files: files}, opts) when is_list(files) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%{files: files}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{files: files}`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 86: `def finish_cycle`

```elixir
def finish_cycle(_cycle, _opts), do: :ok
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `cycle` - аргумент функции; конкретный смысл задаётся pattern match/guard `_cycle`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 88: `def replay_volumes`

```elixir
def replay_volumes(volumes, opts \\ []) when is_list(volumes) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 98: `def replay_volume`

```elixir
def replay_volume(volume, opts \\ [])
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 100: `def replay_volume`

```elixir
def replay_volume(%Volume{} = volume, opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 114: `def replay_volume`

```elixir
def replay_volume(_volume, _opts), do: replay_empty_stats()
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 116: `def compact_volume`

```elixir
def compact_volume(volume, opts \\ [])
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 118: `def compact_volume`

```elixir
def compact_volume(%Volume{} = volume, opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 132: `def compact_volume`

```elixir
def compact_volume(_volume, _opts), do: :ok
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 134: `def pid`

```elixir
def pid, do: Process.whereis(__MODULE__)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.** Нет явных параметров.

### line 136: `def stats`

```elixir
def stats(timeout \\ 500) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `timeout` - временной параметр/возраст/задержка в миллисекундах.

### line 163: `def init`

```elixir
def init(opts) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 176: `def handle_call`

```elixir
def handle_call({:put_entry, entry, opts}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:put_entry, entry, opts}` - keyword/options map с writer/cache/runtime flags.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 188: `def handle_call`

```elixir
def handle_call({:begin_cycle, volumes, opts}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:begin_cycle, volumes, opts}` - storage volume, volume id/root или volume-level key.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 193: `def handle_call`

```elixir
def handle_call({:rotate_cycle, volumes, opts}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:rotate_cycle, volumes, opts}` - storage volume, volume id/root или volume-level key.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 198: `def handle_call`

```elixir
def handle_call({:finish_cycle, files, opts}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:finish_cycle, files, opts}` - keyword/options map с writer/cache/runtime flags.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 204: `def handle_call`

```elixir
def handle_call({:replay_volume, %Volume{} = volume, opts}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:replay_volume, %Volume{}` - storage volume, volume id/root или volume-level key.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 209: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:stats` - карта timing/counter статистики.
- `from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 214: `def handle_info`

```elixir
def handle_info(:flush, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:flush` - аргумент функции; конкретный смысл задаётся pattern match/guard `:flush`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 222: `defp put_entry_direct`

```elixir
defp put_entry_direct(entry, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 233: `defp begin_cycle_direct`

```elixir
defp begin_cycle_direct(volumes, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 239: `defp begin_cycle_state`

```elixir
defp begin_cycle_state(volumes, opts, state) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 263: `defp rotate_cycle_state`

```elixir
defp rotate_cycle_state(volumes, opts, state) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 288: `defp cycle_from_files`

```elixir
defp cycle_from_files(files, opts) when is_list(files) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `files` - аргумент функции; конкретный смысл задаётся pattern match/guard `files`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 301: `defp active_path_for_entry`

```elixir
defp active_path_for_entry(%{volume_root: root}, state) when is_binary(root) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{volume_root: root}` - storage volume, volume id/root или volume-level key.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 312: `defp active_path_for_entry`

```elixir
defp active_path_for_entry(_entry, state), do: {nil, state}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 314: `defp enqueue_record`

```elixir
defp enqueue_record(nil, _record, _opts, state), do: state
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `record` - аргумент функции; конкретный смысл задаётся pattern match/guard `_record`.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 316: `defp enqueue_record`

```elixir
defp enqueue_record(path, record, opts, state) when is_binary(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `record` - аргумент функции; конкретный смысл задаётся pattern match/guard `record`.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 329: `defp ensure_flush_timer`

```elixir
defp ensure_flush_timer(%{flush_timer: nil, flush_interval_ms: interval_ms} = state) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{flush_timer: nil, flush_interval_ms: interval_ms}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{flush_timer: nil, flush_interval_ms: interval_ms} = state`.

### line 333: `defp ensure_flush_timer`

```elixir
defp ensure_flush_timer(state), do: state
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 335: `defp append_record`

```elixir
defp append_record(nil, _record, _opts), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `record` - аргумент функции; конкретный смысл задаётся pattern match/guard `_record`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 337: `defp append_record`

```elixir
defp append_record(path, record, opts) when is_binary(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `record` - аргумент функции; конкретный смысл задаётся pattern match/guard `record`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 350: `defp encode_frame`

```elixir
defp encode_frame(record) do
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `record` - аргумент функции; конкретный смысл задаётся pattern match/guard `record`.

### line 355: `defp encode_payload`

```elixir
defp encode_payload({:put, fields} = record) when is_map(fields) do
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `{:put, fields}` - аргумент функции; конкретный смысл задаётся pattern match/guard `{:put, fields} = record`.

### line 387: `defp encode_payload`

```elixir
defp encode_payload(record), do: :erlang.term_to_binary(record)
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `record` - аргумент функции; конкретный смысл задаётся pattern match/guard `record`.

### line 389: `defp compact_state_byte`

```elixir
defp compact_state_byte(:present), do: {:ok, 1}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `:present` - аргумент функции; конкретный смысл задаётся pattern match/guard `:present`.

### line 390: `defp compact_state_byte`

```elixir
defp compact_state_byte(:deleted), do: {:ok, 2}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `:deleted` - аргумент функции; конкретный смысл задаётся pattern match/guard `:deleted`.

### line 391: `defp compact_state_byte`

```elixir
defp compact_state_byte(_state), do: :error
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 393: `defp compact_state`

```elixir
defp compact_state(1), do: {:ok, :present}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `1` - аргумент функции; конкретный смысл задаётся pattern match/guard `1`.

### line 394: `defp compact_state`

```elixir
defp compact_state(2), do: {:ok, :deleted}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `2` - аргумент функции; конкретный смысл задаётся pattern match/guard `2`.

### line 395: `defp compact_state`

```elixir
defp compact_state(_state), do: :error
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.

### line 397: `defp compact_int`

```elixir
defp compact_int(value) when is_integer(value), do: {:ok, value}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 398: `defp compact_int`

```elixir
defp compact_int(_value), do: :error
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 400: `defp compact_optional_int`

```elixir
defp compact_optional_int(value) when is_integer(value), do: {:ok, value}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 401: `defp compact_optional_int`

```elixir
defp compact_optional_int(nil), do: {:ok, @nil_int}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 402: `defp compact_optional_int`

```elixir
defp compact_optional_int(_value), do: :error
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 404: `defp expand_optional_int`

```elixir
defp expand_optional_int(@nil_int), do: nil
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `@nil_int` - аргумент функции; конкретный смысл задаётся pattern match/guard `@nil_int`.

### line 405: `defp expand_optional_int`

```elixir
defp expand_optional_int(value), do: value
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 407: `defp compact_strings`

```elixir
defp compact_strings(fields) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `fields` - аргумент функции; конкретный смысл задаётся pattern match/guard `fields`.

### line 424: `defp finish_cycle_direct`

```elixir
defp finish_cycle_direct(files, opts) when is_list(files) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `files` - аргумент функции; конкретный смысл задаётся pattern match/guard `files`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 431: `defp replay_volume_direct`

```elixir
defp replay_volume_direct(%Volume{} = volume, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 438: `defp flush_and_close_roots`

```elixir
defp flush_and_close_roots(roots, state, opts) when is_list(roots) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `roots` - filesystem path/root для index или media files.
- `state` - внутреннее состояние GenServer/materializer/cache.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 452: `defp flush_and_close_paths`

```elixir
defp flush_and_close_paths(paths, state, opts) when is_list(paths) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `paths` - filesystem path/root для index или media files.
- `state` - внутреннее состояние GenServer/materializer/cache.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 457: `defp flush_buffers`

```elixir
defp flush_buffers(state, paths \\ nil, opts \\ [])
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `paths` - filesystem path/root для index или media files.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 459: `defp flush_buffers`

```elixir
defp flush_buffers(%{buffers: buffers} = state, nil, opts) when map_size(buffers) == 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{buffers: buffers}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{buffers: buffers} = state`.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 464: `defp flush_buffers`

```elixir
defp flush_buffers(%{buffers: buffers} = state, nil, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{buffers: buffers}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{buffers: buffers} = state`.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 468: `defp flush_buffers`

```elixir
defp flush_buffers(state, paths, opts) when is_list(paths) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `paths` - filesystem path/root для index или media files.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 497: `defp write_buffer`

```elixir
defp write_buffer(_path, "", _path_io_opts, state), do: {:ok, state}
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `""` - аргумент функции; конкретный смысл задаётся pattern match/guard `""`.
- `path_io_opts` - filesystem path/root для index или media files.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 499: `defp write_buffer`

```elixir
defp write_buffer(path, payload, path_io_opts, state) do
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `payload` - binary payload/bytes/CRC для durable формата или IO.
- `path_io_opts` - filesystem path/root для index или media files.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 510: `defp ensure_dir`

```elixir
defp ensure_dir(path, %{ensured_dirs: ensured_dirs} = state, path_io_opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `%{ensured_dirs: ensured_dirs}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{ensured_dirs: ensured_dirs} = state`.
- `path_io_opts` - filesystem path/root для index или media files.

### line 523: `defp journal_records`

```elixir
defp journal_records(%Volume{root: root} = volume, opts) when is_binary(root) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 529: `defp journal_records`

```elixir
defp journal_records(_volume, _opts), do: []
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 531: `defp cycle_files_for_volume`

```elixir
defp cycle_files_for_volume(%Volume{root: root}, _opts) when is_binary(root) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 537: `defp cycle_files_for_volume`

```elixir
defp cycle_files_for_volume(_volume, _opts), do: []
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 539: `defp journal_paths`

```elixir
defp journal_paths(root) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `root` - filesystem path/root для index или media files.

### line 553: `defp read_records`

```elixir
defp read_records(path, _opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 560: `defp decode_frames`

```elixir
defp decode_frames(<<size::32, rest::binary>>, acc) when byte_size(rest) >= size do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `<<size::32` - аргумент функции; конкретный смысл задаётся pattern match/guard `<<size::32`.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary>>`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 568: `defp decode_frames`

```elixir
defp decode_frames(_tail, acc), do: Enum.reverse(acc)
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `tail` - аргумент функции; конкретный смысл задаётся pattern match/guard `_tail`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 570: `defp decode_payload`

```elixir
defp decode_payload(<< @compact_put_version, state_byte, flags, generation::signed-64, hour_generation::signed-64, queued_ms::signed-64, volume_id_size::16, volume_root_size::16, camera_size::16, hour_key_size::16, hour_path_size::16, strings::binary >>) do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `<< @compact_put_version` - аргумент функции; конкретный смысл задаётся pattern match/guard `<< @compact_put_version`.
- `state_byte` - аргумент функции; конкретный смысл задаётся pattern match/guard `state_byte`.
- `flags` - временной параметр/возраст/задержка в миллисекундах.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation::signed-64`.
- `hour_generation` - hour key/path/update/placement для CameraIndex.
- `queued_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `queued_ms::signed-64`.
- `volume_id_size` - storage volume, volume id/root или volume-level key.
- `volume_root_size` - storage volume, volume id/root или volume-level key.
- `camera_size` - имя камеры, camera summary или camera-level delta.
- `hour_key_size` - hour key/path/update/placement для CameraIndex.
- `hour_path_size` - hour key/path/update/placement для CameraIndex.
- `strings` - аргумент функции; конкретный смысл задаётся pattern match/guard `strings::binary >>`.

### line 608: `defp decode_payload`

```elixir
defp decode_payload(payload) do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `payload` - binary payload/bytes/CRC для durable формата или IO.

### line 616: `defp take_string`

```elixir
defp take_string(binary, size) when is_integer(size) and size >= 0 and byte_size(binary) >= size do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `binary` - аргумент функции; конкретный смысл задаётся pattern match/guard `binary`.
- `size` - аргумент функции; конкретный смысл задаётся pattern match/guard `size`.

### line 622: `defp take_string`

```elixir
defp take_string(_binary, _size), do: :error
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `binary` - аргумент функции; конкретный смысл задаётся pattern match/guard `_binary`.
- `size` - аргумент функции; конкретный смысл задаётся pattern match/guard `_size`.

### line 624: `defp maybe_cons`

```elixir
defp maybe_cons(nil, acc), do: acc
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 625: `defp maybe_cons`

```elixir
defp maybe_cons(record, acc), do: [record | acc]
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `record` - аргумент функции; конкретный смысл задаётся pattern match/guard `record`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 627: `defp reduce_records`

```elixir
defp reduce_records(records) when is_list(records) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `records` - аргумент функции; конкретный смысл задаётся pattern match/guard `records`.

### line 688: `defp new_delta`

```elixir
defp new_delta(%{generation: generation, hour_key: hour_key} = entry) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{generation: generation, hour_key: hour_key}` - hour key/path/update/placement для CameraIndex.

### line 692: `defp pending_keys`

```elixir
defp pending_keys(pending) when is_map(pending) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `pending`.

### line 704: `defp restore_pending_entries`

```elixir
defp restore_pending_entries(pending, %Volume{} = volume, opts) when is_map(pending) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `pending`.
- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 735: `defp restore_entry`

```elixir
defp restore_entry(%{state: :deleted} = entry, _volume, _opts), do: [entry]
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{state: :deleted}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{state: :deleted} = entry`.
- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 737: `defp restore_entry`

```elixir
defp restore_entry(%{state: :present, hour_path: hour_path} = entry, _volume, opts) when is_binary(hour_path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{state: :present, hour_path: hour_path}` - hour key/path/update/placement для CameraIndex.
- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 752: `defp restore_entry`

```elixir
defp restore_entry(_entry, _volume, _opts), do: []
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.
- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 754: `defp dirty_put_record`

```elixir
defp dirty_put_record(%{} = entry) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{} = entry`.

### line 761: `defp dirty_put_record`

```elixir
defp dirty_put_record(_entry), do: nil
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.

### line 763: `defp dirty_put_record_fields`

```elixir
defp dirty_put_record_fields(entry) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 788: `defp enabled?`

```elixir
defp enabled?(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 794: `defp flush_interval_ms`

```elixir
defp flush_interval_ms(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 811: `defp normalize_flush_interval_ms`

```elixir
defp normalize_flush_interval_ms(value) when is_integer(value) and value >= 1, do: value
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 812: `defp normalize_flush_interval_ms`

```elixir
defp normalize_flush_interval_ms(_value), do: nil
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 814: `defp journal_stats`

```elixir
defp journal_stats(%{buffers: buffers, active_paths: active_paths} = state) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `%{buffers: buffers, active_paths: active_paths}` - filesystem path/root для index или media files.

### line 827: `defp buffered_bytes`

```elixir
defp buffered_bytes(buffers) when is_map(buffers) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `buffers` - аргумент функции; конкретный смысл задаётся pattern match/guard `buffers`.

### line 833: `defp restore_opts`

```elixir
defp restore_opts(%Volume{} = volume, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 842: `defp hour_summary_opts`

```elixir
defp hour_summary_opts(opts) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 849: `defp new_cycle_path`

```elixir
defp new_cycle_path(root) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `root` - filesystem path/root для index или media files.

### line 853: `defp fallback_active_path`

```elixir
defp fallback_active_path(root), do: Path.join([root, @dir, "cycle-fallback.log"])
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `root` - filesystem path/root для index или media files.

### line 855: `defp cycle_id`

```elixir
defp cycle_id do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 861: `defp io_opts`

```elixir
defp io_opts(path, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 870: `defp replay_empty_stats`

```elixir
defp replay_empty_stats do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 874: `defp empty_cycle`

```elixir
defp empty_cycle do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 878: `defp dirty_cycle_empty?`

```elixir
defp dirty_cycle_empty?(%{keys: keys, records: records}) when is_list(keys) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{keys: keys, records: records}` - key или список keys для cache/index lookup.

### line 882: `defp dirty_cycle_empty?`

```elixir
defp dirty_cycle_empty?(_cycle), do: true
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `cycle` - аргумент функции; конкретный смысл задаётся pattern match/guard `_cycle`.

### line 884: `defp merge_replay_stats`

```elixir
defp merge_replay_stats(left, right) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.

### line 891: `defp safe_call`

```elixir
defp safe_call(message, fallback, timeout \\ @call_timeout_ms) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `message` - аргумент функции; конкретный смысл задаётся pattern match/guard `message`.
- `fallback` - аргумент функции; конкретный смысл задаётся pattern match/guard `fallback`.
- `timeout` - временной параметр/возраст/задержка в миллисекундах.
