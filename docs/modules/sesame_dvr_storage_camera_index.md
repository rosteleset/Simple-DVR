# `SesameDvr.Storage.CameraIndex`

Логическая модель CameraIndex: чтение ranges/summaries, rebuild, upsert/delete hours и compatibility с `.cidx`/legacy `.term`.

- Исходник: `lib/sesame_dvr/storage/camera_index.ex`
- Функций/клауза: 224

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Логическая модель CameraIndex: чтение ranges/summaries, rebuild, upsert/delete hours и compatibility с `.cidx`/legacy `.term`. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в каскаде индексов.

## Функции

### line 26: `def filename`

```elixir
def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 28: `def path`

```elixir
def path(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 34: `def paths`

```elixir
def paths(%Volume{} = volume, camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.

### line 40: `def load`

```elixir
def load(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** читает CameraIndex с volume для камеры.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 73: `def load_logical`

```elixir
def load_logical(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** читает логический CameraIndex с merge/fallback repair.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 77: `def load_hours`

```elixir
def load_hours(%Volume{} = volume, camera_name, hour_keys, opts \\ []) when is_binary(camera_name) do
```

**Роль.** читает выбранные часы CameraIndex.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_keys` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 97: `def save`

```elixir
def save(%Volume{} = volume, camera_name, index, opts \\ []) when is_binary(camera_name) and is_map(index) do
```

**Роль.** сохраняет CameraIndex.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `index` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 106: `defp save_with_stats`

```elixir
defp save_with_stats(%Volume{} = volume, camera_name, index, opts) when is_binary(camera_name) and is_map(index) do
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `index` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 126: `defp save_cidx_with_stats`

```elixir
defp save_cidx_with_stats(%Volume{} = volume, camera_name, index, opts) do
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `index` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 162: `defp maybe_enqueue_legacy_term_delete`

```elixir
defp maybe_enqueue_legacy_term_delete(_index_path, false), do: :ok
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.

### line 164: `defp maybe_enqueue_legacy_term_delete`

```elixir
defp maybe_enqueue_legacy_term_delete(index_path, true) when is_binary(index_path) do
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.

### line 174: `defp opts_with_camera_cidx_retention`

```elixir
defp opts_with_camera_cidx_retention(camera_name, opts) when is_binary(camera_name) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 188: `defp camera_cidx_retention_hours`

```elixir
defp camera_cidx_retention_hours(camera_name) when is_binary(camera_name) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level delta.

### line 202: `defp persist_camera_index_with_stats`

```elixir
defp persist_camera_index_with_stats(volume, camera_name, index, opts, changed_hour_keys) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `index` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `changed_hour_keys` - hour key/path/update/placement для CameraIndex.

### line 234: `defp persist_camera_index_noop_or_save`

```elixir
defp persist_camera_index_noop_or_save( volume, camera_name, index, opts, index_path, cidx_path, writer_id ) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `index` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `index_path` - index map/path или durable index representation.
- `cidx_path` - filesystem path/root для index или media files.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.

### line 260: `defp persist_camera_index_patch_result`

```elixir
defp persist_camera_index_patch_result(index_path, opts, %{ index: index, bytes: bytes, encode_ms: encode_ms, write_ms: write_ms }) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `%{ index: index, bytes: bytes, encode_ms: encode_ms, write_ms: write_ms }` - index map/path или durable index representation.

### line 285: `defp empty_hour_keys?`

```elixir
defp empty_hour_keys?(%MapSet{} = hour_keys), do: MapSet.size(hour_keys) == 0
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `%MapSet{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%MapSet{} = hour_keys`.

### line 286: `defp empty_hour_keys?`

```elixir
defp empty_hour_keys?(hour_keys) when is_list(hour_keys), do: hour_keys == []
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `hour_keys` - hour key/path/update/placement для CameraIndex.

### line 287: `defp empty_hour_keys?`

```elixir
defp empty_hour_keys?(_hour_keys), do: false
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `hour_keys` - hour key/path/update/placement для CameraIndex.

### line 289: `defp timed_ok`

```elixir
defp timed_ok(fun) when is_function(fun, 0) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `fun` - аргумент функции; конкретный смысл задаётся pattern match/guard `fun`.

### line 299: `defp monotonic_ms`

```elixir
defp monotonic_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.** Нет явных параметров.

### line 301: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `started_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `started_ms`.

### line 303: `def build`

```elixir
def build(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** строит CameraIndex по HourIndex на диске.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 394: `def rebuild`

```elixir
def rebuild(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** пересобирает CameraIndex в repair/rebuild сценарии.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 403: `def repair_writer_placement_bytes`

```elixir
def repair_writer_placement_bytes(%Volume{} = volume, camera_name, source_index, opts \\ []) when is_binary(camera_name) and is_map(source_index) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `source_index` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 432: `def upsert_hours`

```elixir
def upsert_hours(%Volume{} = volume, updates, opts \\ []) when is_list(updates) do
```

**Роль.** применяет hour updates к CameraIndex.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `updates` - пачка upsert/delete изменений.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 446: `def upsert_hours_with_stats`

```elixir
def upsert_hours_with_stats(%Volume{} = volume, updates, opts \\ []) when is_list(updates) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `updates` - пачка upsert/delete изменений.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 476: `def apply_hour_changes_with_stats`

```elixir
def apply_hour_changes_with_stats( %Volume{} = volume, camera_name, deleted_hour_keys, updates, opts \\ [] ) when is_binary(camera_name) and is_list(updates) do
```

**Роль.** применяет delete/upsert changes и возвращает timing stats.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `deleted_hour_keys` - hour key/path/update/placement для CameraIndex.
- `updates` - пачка upsert/delete изменений.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 505: `def apply_hour_changes_fast_with_stats`

```elixir
def apply_hour_changes_fast_with_stats( %Volume{} = volume, camera_name, deleted_hour_keys, updates, opts \\ [] ) when is_binary(camera_name) and is_list(updates) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `deleted_hour_keys` - hour key/path/update/placement для CameraIndex.
- `updates` - пачка upsert/delete изменений.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 545: `def delete_hours`

```elixir
def delete_hours(%Volume{} = volume, camera_name, hour_keys, opts \\ []) when is_binary(camera_name) and is_list(hour_keys) do
```

**Роль.** удаляет часы из CameraIndex.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_keys` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 570: `def tombstone_hours`

```elixir
def tombstone_hours(%Volume{} = volume, camera_name, hour_keys, opts \\ []) when is_binary(camera_name) and is_list(hour_keys) do
```

**Роль.** помечает часы удалёнными.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_keys` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 578: `def tombstone_hours_with_index`

```elixir
def tombstone_hours_with_index(%Volume{} = volume, camera_name, hour_keys, opts \\ []) when is_binary(camera_name) and is_list(hour_keys) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_keys` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 618: `defp delete_hours_from_index_path`

```elixir
defp delete_hours_from_index_path(volume, camera_name, index_path, hour_key_set, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `index_path` - index map/path или durable index representation.
- `hour_key_set` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 647: `defp delete_index_path`

```elixir
defp delete_index_path(index_path, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 666: `defp rm_optional`

```elixir
defp rm_optional(path, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 674: `def delete_camera`

```elixir
def delete_camera(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 689: `def ranges`

```elixir
def ranges(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** строит merged ranges камеры по volumes.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 695: `def entries_in_range`

```elixir
def entries_in_range(%Config{} = config, camera_name, from_unix, to_unix, opts \\ []) when is_binary(camera_name) and is_integer(from_unix) and is_integer(to_unix) do
```

**Роль.** возвращает segment entries в указанном интервале.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 726: `defp entries_in_range_from_camera_indexes`

```elixir
defp entries_in_range_from_camera_indexes( %Config{} = config, camera_name, from_unix, to_unix, segment_duration, opts ) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_duration`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 756: `defp entries_in_range_from_hour_indexes`

```elixir
defp entries_in_range_from_hour_indexes( %Config{} = config, camera_name, from_unix, to_unix, segment_duration, opts ) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_duration`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 788: `defp online_storage_volumes`

```elixir
defp online_storage_volumes(%Config{} = config, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 802: `defp direct_hour_entries_in_range`

```elixir
defp direct_hour_entries_in_range( %Volume{} = volume, camera_name, hour_key, from_unix, to_unix, segment_duration, opts ) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_key` - hour key/path/update/placement для CameraIndex.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_duration`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 825: `defp hour_keys_for_range`

```elixir
defp hour_keys_for_range(from_unix, to_unix, segment_duration) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_duration`.

### line 839: `defp segment_duration_ms`

```elixir
defp segment_duration_ms(segment_duration) when is_number(segment_duration) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_duration`.

### line 846: `defp segment_duration_ms`

```elixir
defp segment_duration_ms(_segment_duration), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `_segment_duration`.

### line 848: `defp hour_key_from_unix_ms`

```elixir
defp hour_key_from_unix_ms(unix_ms) when is_integer(unix_ms) and unix_ms >= 0 do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `unix_ms`.

### line 863: `defp hour_key_from_unix_ms`

```elixir
defp hour_key_from_unix_ms(_unix_ms), do: nil
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `_unix_ms`.

### line 865: `defp pad_datetime_part`

```elixir
defp pad_datetime_part(value, width) when is_integer(value) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `width` - аргумент функции; конкретный смысл задаётся pattern match/guard `width`.

### line 871: `def live_entries`

```elixir
def live_entries(%Config{} = config, camera_name, window, opts \\ []) when is_binary(camera_name) and is_integer(window) and window >= 0 do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `window` - аргумент функции; конкретный смысл задаётся pattern match/guard `window`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 910: `def latest_entry`

```elixir
def latest_entry(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 924: `def latest_summary_entry`

```elixir
def latest_summary_entry(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 946: `def camera_summary`

```elixir
def camera_summary(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** читает summary камеры из CameraIndex.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 959: `defp load_cidx_camera_summary`

```elixir
defp load_cidx_camera_summary(%Volume{} = volume, camera_name, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 978: `defp load_cidx_hours`

```elixir
defp load_cidx_hours(%Volume{} = volume, camera_name, hour_keys, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_keys` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 986: `defp load_hours_from_index`

```elixir
defp load_hours_from_index(%Volume{} = volume, camera_name, hour_keys, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_keys` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 996: `defp upsert_camera_hours_with_stats`

```elixir
defp upsert_camera_hours_with_stats(volume, camera_name, updates, opts) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `updates` - пачка upsert/delete изменений.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1087: `defp apply_camera_hour_changes_with_stats`

```elixir
defp apply_camera_hour_changes_with_stats(volume, camera_name, deleted_hour_keys, updates, opts) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `deleted_hour_keys` - hour key/path/update/placement для CameraIndex.
- `updates` - пачка upsert/delete изменений.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1173: `defp apply_camera_hour_changes_cidx_fast_with_stats`

```elixir
defp apply_camera_hour_changes_cidx_fast_with_stats( %Volume{} = volume, camera_name, deleted_hour_keys, updates, opts ) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `deleted_hour_keys` - hour key/path/update/placement для CameraIndex.
- `updates` - пачка upsert/delete изменений.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1229: `defp empty_upsert_stats`

```elixir
defp empty_upsert_stats do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1262: `defp put_upsert_timing`

```elixir
defp put_upsert_timing(stats, started_ms) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `stats` - карта timing/counter статистики.
- `started_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `started_ms`.

### line 1279: `defp put_single_timing_total`

```elixir
defp put_single_timing_total(stats, prefix) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `stats` - карта timing/counter статистики.
- `prefix` - аргумент функции; конкретный смысл задаётся pattern match/guard `prefix`.

### line 1290: `defp maybe_repair_rebuilt_writer_indexes`

```elixir
defp maybe_repair_rebuilt_writer_indexes(volume, camera_name, index, opts) do
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `index` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1298: `defp empty_repair_stats`

```elixir
defp empty_repair_stats do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1309: `defp merge_repair_stats`

```elixir
defp merge_repair_stats(left, right) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.

### line 1322: `defp maybe_clear_reader_cache_after_repair`

```elixir
defp maybe_clear_reader_cache_after_repair(%{saved_indexes: saved}, opts) when saved > 0, do: maybe_clear_reader_cache(opts)
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `%{saved_indexes: saved}` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1325: `defp maybe_clear_reader_cache_after_repair`

```elixir
defp maybe_clear_reader_cache_after_repair(_stats, _opts), do: :ok
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `stats` - карта timing/counter статистики.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1327: `defp repair_writer_index_path`

```elixir
defp repair_writer_index_path(volume, camera_name, index_path, source_bytes, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `index_path` - index map/path или durable index representation.
- `source_bytes` - binary payload/bytes/CRC для durable формата или IO.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1364: `defp repair_index_placement_bytes`

```elixir
defp repair_index_placement_bytes(%{hours: hours} = index, source_bytes) when is_map(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{hours: hours}` - hour key/path/update/placement для CameraIndex.
- `source_bytes` - binary payload/bytes/CRC для durable формата или IO.

### line 1378: `defp repair_index_placement_bytes`

```elixir
defp repair_index_placement_bytes(index, _source_bytes), do: {index, %{empty_repair_stats() | writer_indexes: 1}}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `source_bytes` - binary payload/bytes/CRC для durable формата или IO.

### line 1381: `defp repair_hour_placement_bytes`

```elixir
defp repair_hour_placement_bytes(hour_key, placements, source_bytes) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hour_key` - hour key/path/update/placement для CameraIndex.
- `placements` - CameraIndex placement записи часа на volume.
- `source_bytes` - binary payload/bytes/CRC для durable формата или IO.

### line 1409: `defp placement_byte_lookup`

```elixir
defp placement_byte_lookup(%{hours: hours}) when is_map(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{hours: hours}` - hour key/path/update/placement для CameraIndex.

### line 1427: `defp placement_byte_lookup`

```elixir
defp placement_byte_lookup(_index), do: %{}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.

### line 1429: `defp placement_bytes_repair_needed?`

```elixir
defp placement_bytes_repair_needed?(placement, bytes) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.
- `bytes` - binary payload/bytes/CRC для durable формата или IO.

### line 1436: `defp unknown_placement_bytes?`

```elixir
defp unknown_placement_bytes?(placement) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.

### line 1444: `defp put_placement_bytes`

```elixir
defp put_placement_bytes(placement, bytes) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.
- `bytes` - binary payload/bytes/CRC для durable формата или IO.

### line 1456: `defp merge_upsert_stats`

```elixir
defp merge_upsert_stats(left, right) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.

### line 1475: `defp merge_timing_stats`

```elixir
defp merge_timing_stats(acc, left, right, prefix) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.
- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.
- `prefix` - аргумент функции; конкретный смысл задаётся pattern match/guard `prefix`.

### line 1486: `defp sum_stat`

```elixir
defp sum_stat(left, right, key), do: int_stat(left, key) + int_stat(right, key)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.
- `key` - key или список keys для cache/index lookup.

### line 1488: `defp max_stat`

```elixir
defp max_stat(left, right, key), do: max(int_stat(left, key), int_stat(right, key))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.
- `key` - key или список keys для cache/index lookup.

### line 1490: `defp last_stat`

```elixir
defp last_stat(left, right, key, count_key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.
- `key` - key или список keys для cache/index lookup.
- `count_key` - key или список keys для cache/index lookup.

### line 1498: `defp int_stat`

```elixir
defp int_stat(stats, key) when is_map(stats) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `stats` - карта timing/counter статистики.
- `key` - key или список keys для cache/index lookup.

### line 1505: `defp int_stat`

```elixir
defp int_stat(_stats, _key), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `stats` - карта timing/counter статистики.
- `key` - key или список keys для cache/index lookup.

### line 1507: `defp put_camera_totals`

```elixir
defp put_camera_totals(index, hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `hours` - hour key/path/update/placement для CameraIndex.

### line 1521: `defp empty_index`

```elixir
defp empty_index(%Volume{id: volume_id}, camera_name, writer_id) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `%Volume{id: volume_id}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.

### line 1536: `def summary`

```elixir
def summary(index) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.

### line 1553: `defp indexes_for_config`

```elixir
defp indexes_for_config(%Config{} = config, camera_name, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1564: `defp load_or_build_readonly`

```elixir
defp load_or_build_readonly(volume, camera_name, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1591: `defp rebuild_missing_camera_index?`

```elixir
defp rebuild_missing_camera_index?(opts) do
```

**Роль.** строит индекс заново из lower-level источников.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1595: `defp storage_volumes`

```elixir
defp storage_volumes(%Config{} = config, camera_name, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Config{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Config{} = config`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1606: `defp volume_may_have_camera?`

```elixir
defp volume_may_have_camera?(volume, camera_name, opts) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1621: `defp load_volume_index_for_read`

```elixir
defp load_volume_index_for_read(volume, _camera_name, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1625: `defp online_volume_ids`

```elixir
defp online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{volumes: volumes}` - storage volume, volume id/root или volume-level key.

### line 1631: `defp online_volume_ids`

```elixir
defp online_volume_ids(_status_snapshot), do: nil
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `status_snapshot` - аргумент функции; конкретный смысл задаётся pattern match/guard `_status_snapshot`.

### line 1633: `defp placement_entries_in_range`

```elixir
defp placement_entries_in_range( volume, camera_name, placement, from_unix, to_unix, segment_duration, opts ) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `placement` - CameraIndex placement записи часа на volume.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_duration`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1652: `defp placement_recent_entries`

```elixir
defp placement_recent_entries(_volume, _camera_name, _placement, 0, _opts), do: []
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `placement` - CameraIndex placement записи часа на volume.
- `0` - аргумент функции; конкретный смысл задаётся pattern match/guard `0`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1654: `defp placement_recent_entries`

```elixir
defp placement_recent_entries(volume, camera_name, placement, limit, opts) when is_integer(limit) and limit > 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `placement` - CameraIndex placement записи часа на volume.
- `limit` - аргумент функции; конкретный смысл задаётся pattern match/guard `limit`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1666: `defp placement_latest_entry`

```elixir
defp placement_latest_entry(volume, camera_name, placement, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `placement` - CameraIndex placement записи часа на volume.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1675: `defp load_placement_hour_index`

```elixir
defp load_placement_hour_index(%Volume{} = volume, camera_name, placement, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `placement` - CameraIndex placement записи часа на volume.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1705: `defp hour_path_to_key`

```elixir
defp hour_path_to_key(hour_path, camera_name) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `hour_path` - hour key/path/update/placement для CameraIndex.
- `camera_name` - имя камеры, camera summary или camera-level delta.

### line 1714: `defp index_segments`

```elixir
defp index_segments(%{segments: segments}) when is_list(segments), do: segments
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{segments: segments}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{segments: segments}`.

### line 1715: `defp index_segments`

```elixir
defp index_segments(_index), do: []
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.

### line 1717: `defp segment_entry`

```elixir
defp segment_entry(index, %Volume{} = volume, segment) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `segment` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment`.

### line 1739: `defp normalize_hour_updates`

```elixir
defp normalize_hour_updates(updates) do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `updates` - пачка upsert/delete изменений.

### line 1753: `defp load_or_ensure_hour_index`

```elixir
defp load_or_ensure_hour_index(camera_name, hour_key, hour_path, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_key` - hour key/path/update/placement для CameraIndex.
- `hour_path` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1791: `defp ensure_rebuild_or_build_hour_index`

```elixir
defp ensure_rebuild_or_build_hour_index(camera_name, hour_key, hour_path, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_key` - hour key/path/update/placement для CameraIndex.
- `hour_path` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1801: `defp hour_summary`

```elixir
defp hour_summary(index) when is_map(index) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `index` - index map/path или durable index representation.

### line 1805: `defp prefer_existing_hour_indexes?`

```elixir
defp prefer_existing_hour_indexes?(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1811: `defp hour_index_progress`

```elixir
defp hour_index_progress(progress, _camera_name, _hour_key, _hour_index, _hours_total, _totals) when not is_function(progress, 1), do: nil
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `progress` - аргумент функции; конкретный смысл задаётся pattern match/guard `progress`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_key` - hour key/path/update/placement для CameraIndex.
- `hour_index` - hour key/path/update/placement для CameraIndex.
- `hours_total` - hour key/path/update/placement для CameraIndex.
- `totals` - аргумент функции; конкретный смысл задаётся pattern match/guard `_totals`.

### line 1815: `defp hour_index_progress`

```elixir
defp hour_index_progress(progress, camera_name, hour_key, hour_index, hours_total, totals) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `progress` - аргумент функции; конкретный смысл задаётся pattern match/guard `progress`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `hour_key` - hour key/path/update/placement для CameraIndex.
- `hour_index` - hour key/path/update/placement для CameraIndex.
- `hours_total` - hour key/path/update/placement для CameraIndex.
- `totals` - аргумент функции; конкретный смысл задаётся pattern match/guard `totals`.

### line 1834: `defp emit_camera_progress`

```elixir
defp emit_camera_progress(progress, update) when is_function(progress, 1) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `progress` - аргумент функции; конкретный смысл задаётся pattern match/guard `progress`.
- `update` - аргумент функции; конкретный смысл задаётся pattern match/guard `update`.

### line 1850: `defp emit_camera_progress`

```elixir
defp emit_camera_progress(_progress, _update), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `progress` - аргумент функции; конкретный смысл задаётся pattern match/guard `_progress`.
- `update` - аргумент функции; конкретный смысл задаётся pattern match/guard `_update`.

### line 1852: `defp progress_interval_ms`

```elixir
defp progress_interval_ms do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1861: `defp normalize_progress_interval_ms`

```elixir
defp normalize_progress_interval_ms(value) when is_integer(value), do: max(value, 0)
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1862: `defp normalize_progress_interval_ms`

```elixir
defp normalize_progress_interval_ms(_value), do: @default_progress_interval_ms
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1864: `defp hour_placement`

```elixir
defp hour_placement(%Volume{root: root}, hour_key, hour_path, index, _writer_id, hour_writer_id) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id/root или volume-level key.
- `hour_key` - hour key/path/update/placement для CameraIndex.
- `hour_path` - hour key/path/update/placement для CameraIndex.
- `index` - index map/path или durable index representation.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `_writer_id`.
- `hour_writer_id` - hour key/path/update/placement для CameraIndex.

### line 1883: `defp index_ranges`

```elixir
defp index_ranges(%{hours: hours}) when is_map(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{hours: hours}` - hour key/path/update/placement для CameraIndex.

### line 1890: `defp index_ranges`

```elixir
defp index_ranges(_index), do: []
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.

### line 1892: `defp summary_ranges`

```elixir
defp summary_ranges(%{summary: %{ranges: ranges}}) when is_list(ranges), do: ranges
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{summary: %{ranges: ranges}}` - агрегированный summary камеры/часа без полного списка сегментов.

### line 1893: `defp summary_ranges`

```elixir
defp summary_ranges(%{ranges: ranges}) when is_list(ranges), do: ranges
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{ranges: ranges}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{ranges: ranges}`.

### line 1894: `defp summary_ranges`

```elixir
defp summary_ranges(_placement), do: []
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.

### line 1896: `defp merge_ranges`

```elixir
defp merge_ranges([], _segment_duration), do: []
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `_segment_duration`.

### line 1898: `defp merge_ranges`

```elixir
defp merge_ranges(ranges, segment_duration) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_duration`.

### line 1905: `defp merge_range`

```elixir
defp merge_range([], range, _segment_duration), do: [range]
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `range` - аргумент функции; конкретный смысл задаётся pattern match/guard `range`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `_segment_duration`.

### line 1907: `defp merge_range`

```elixir
defp merge_range([current | rest], range, segment_duration) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `[current | rest]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[current | rest]`.
- `range` - аргумент функции; конкретный смысл задаётся pattern match/guard `range`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_duration`.

### line 1919: `defp placement_intersects?`

```elixir
defp placement_intersects?(placement, from_unix, to_unix) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix`.

### line 1925: `defp range_intersects?`

```elixir
defp range_intersects?(%{from: range_from, duration: duration}, from_unix, to_unix) when is_number(range_from) and is_number(duration) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{from: range_from, duration: duration}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{from: range_from, duration: duration}`.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix`.

### line 1931: `defp range_intersects?`

```elixir
defp range_intersects?(_range, _from_unix, _to_unix), do: false
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `range` - аргумент функции; конкретный смысл задаётся pattern match/guard `_range`.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `_to_unix`.

### line 1933: `defp segment_intersects?`

```elixir
defp segment_intersects?(%{unix: segment_from} = segment, from_unix, to_unix, segment_duration) when is_number(segment_from) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{unix: segment_from}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{unix: segment_from} = segment`.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_duration`.

### line 1939: `defp segment_intersects?`

```elixir
defp segment_intersects?(_segment, _from_unix, _to_unix, _segment_duration), do: false
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `segment` - аргумент функции; конкретный смысл задаётся pattern match/guard `_segment`.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `_from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `_to_unix`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `_segment_duration`.

### line 1941: `defp entry_intersects?`

```elixir
defp entry_intersects?(entry, from_unix, to_unix, segment_duration) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `from_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix`.
- `to_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix`.
- `segment_duration` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_duration`.

### line 1947: `defp dedupe_entries`

```elixir
defp dedupe_entries(entries, camera_name, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1955: `defp entry_identity`

```elixir
defp entry_identity(entry) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 1959: `defp dedupe_group`

```elixir
defp dedupe_group([entry], _camera_name, _opts), do: entry
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `[entry]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[entry]`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1961: `defp dedupe_group`

```elixir
defp dedupe_group(entries, camera_name, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1982: `defp conflict_entry`

```elixir
defp conflict_entry(selected, alternatives, camera_name, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `selected` - аргумент функции; конкретный смысл задаётся pattern match/guard `selected`.
- `alternatives` - аргумент функции; конкретный смысл задаётся pattern match/guard `alternatives`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1990: `defp checksum_duplicate_entries`

```elixir
defp checksum_duplicate_entries(entries) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.

### line 2004: `defp file_sha256`

```elixir
defp file_sha256(path) when is_binary(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 2016: `defp file_sha256`

```elixir
defp file_sha256(_path), do: {:error, "missing_path"}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 2018: `defp sha256_stream`

```elixir
defp sha256_stream(io) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `io` - аргумент функции; конкретный смысл задаётся pattern match/guard `io`.

### line 2025: `defp sha256_stream`

```elixir
defp sha256_stream(io, context) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `io` - аргумент функции; конкретный смысл задаётся pattern match/guard `io`.
- `context` - аргумент функции; конкретный смысл задаётся pattern match/guard `context`.

### line 2032: `defp maybe_log_conflict`

```elixir
defp maybe_log_conflict(camera_name, entries, opts) do
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level delta.
- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2044: `defp conflict_alternative`

```elixir
defp conflict_alternative(entry) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 2050: `defp placement_latest_ms`

```elixir
defp placement_latest_ms(%{latest_segment_unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{latest_segment_unix_ms: unix_ms}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{latest_segment_unix_ms: unix_ms}`.

### line 2053: `defp placement_latest_ms`

```elixir
defp placement_latest_ms(%{summary: %{to_unix_ms: unix_ms}}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{summary: %{to_unix_ms: unix_ms}}` - агрегированный summary камеры/часа без полного списка сегментов.

### line 2056: `defp placement_latest_ms`

```elixir
defp placement_latest_ms(%{summary: %{ranges: ranges}}) when is_list(ranges) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{summary: %{ranges: ranges}}` - агрегированный summary камеры/часа без полного списка сегментов.

### line 2068: `defp placement_latest_ms`

```elixir
defp placement_latest_ms(_placement), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.

### line 2070: `defp placement_count`

```elixir
defp placement_count(%{segment_count: count}) when is_integer(count), do: count
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{segment_count: count}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{segment_count: count}`.

### line 2071: `defp placement_count`

```elixir
defp placement_count(%{summary: %{count: count}}) when is_integer(count), do: count
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{summary: %{count: count}}` - агрегированный summary камеры/часа без полного списка сегментов.

### line 2072: `defp placement_count`

```elixir
defp placement_count(_placement), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.

### line 2074: `defp placement_bytes`

```elixir
defp placement_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes >= 0, do: bytes
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{bytes: bytes}` - binary payload/bytes/CRC для durable формата или IO.

### line 2076: `defp placement_bytes`

```elixir
defp placement_bytes(%{summary: %{bytes: bytes}}) when is_integer(bytes) and bytes >= 0, do: bytes
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{summary: %{bytes: bytes}}` - агрегированный summary камеры/часа без полного списка сегментов.

### line 2079: `defp placement_bytes`

```elixir
defp placement_bytes(_placement), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.

### line 2081: `defp take_recent`

```elixir
defp take_recent(_entries, 0), do: []
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entries`.
- `0` - аргумент функции; конкретный смысл задаётся pattern match/guard `0`.

### line 2083: `defp take_recent`

```elixir
defp take_recent(entries, window) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `window` - аргумент функции; конкретный смысл задаётся pattern match/guard `window`.

### line 2090: `defp hour_totals`

```elixir
defp hour_totals(hours) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.

### line 2105: `defp hour_index_bytes`

```elixir
defp hour_index_bytes(%{summary: %{bytes: bytes}}) when is_integer(bytes) and bytes >= 0, do: bytes
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `%{summary: %{bytes: bytes}}` - агрегированный summary камеры/часа без полного списка сегментов.

### line 2108: `defp hour_index_bytes`

```elixir
defp hour_index_bytes(%{segments: segments}) when is_list(segments) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `%{segments: segments}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{segments: segments}`.

### line 2117: `defp hour_index_bytes`

```elixir
defp hour_index_bytes(_index), do: 0
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `index` - index map/path или durable index representation.

### line 2119: `defp hours_from_unix_ms`

```elixir
defp hours_from_unix_ms(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.

### line 2128: `defp hours_to_unix_ms`

```elixir
defp hours_to_unix_ms(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.

### line 2137: `defp hours_latest_segment_unix_ms`

```elixir
defp hours_latest_segment_unix_ms(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.

### line 2146: `defp merge_loaded_indexes`

```elixir
defp merge_loaded_indexes(volume, camera_name, loaded_indexes, opts) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `loaded_indexes` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2178: `defp normalize_loaded_index`

```elixir
defp normalize_loaded_index(%{hours: hours} = index, volume, opts) when is_map(hours) do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `%{hours: hours}` - hour key/path/update/placement для CameraIndex.
- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2185: `defp normalize_loaded_index`

```elixir
defp normalize_loaded_index(index, _volume, _opts), do: index
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `index` - index map/path или durable index representation.
- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2187: `defp maybe_repair_missing_hour_generations`

```elixir
defp maybe_repair_missing_hour_generations(index, %Volume{} = volume, camera_name, opts) when is_map(index) and is_binary(camera_name) do
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `index` - index map/path или durable index representation.
- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2205: `defp maybe_repair_missing_hour_generations`

```elixir
defp maybe_repair_missing_hour_generations(index, _volume, _camera_name, _opts), do: index
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `index` - index map/path или durable index representation.
- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2207: `defp repair_missing_hour_generations`

```elixir
defp repair_missing_hour_generations(%{hours: hours} = index, %Volume{} = volume, opts) when is_map(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{hours: hours}` - hour key/path/update/placement для CameraIndex.
- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2229: `defp repair_missing_hour_generations`

```elixir
defp repair_missing_hour_generations(index, _volume, _opts), do: {index, false}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2231: `defp repair_missing_hour_generation`

```elixir
defp repair_missing_hour_generation(%{generation: generation} = placement, _volume, _opts) when is_integer(generation), do: {placement, false}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{generation: generation}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{generation: generation} = placement`.
- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2235: `defp repair_missing_hour_generation`

```elixir
defp repair_missing_hour_generation(placement, %Volume{} = volume, opts) when is_map(placement) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.
- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2261: `defp repair_missing_hour_generation`

```elixir
defp repair_missing_hour_generation(placement, _volume, _opts), do: {placement, false}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.
- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2263: `defp camera_index_placement_full_hour_path`

```elixir
defp camera_index_placement_full_hour_path(%Volume{root: root}, hour_path) when is_binary(root) and is_binary(hour_path) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id/root или volume-level key.
- `hour_path` - hour key/path/update/placement для CameraIndex.

### line 2268: `defp camera_index_read_repair_write_enabled?`

```elixir
defp camera_index_read_repair_write_enabled?(opts) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2272: `defp deleted_hour_keys`

```elixir
defp deleted_hour_keys(indexes) when is_list(indexes) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `indexes` - index map/path или durable index representation.

### line 2278: `defp deleted_hour_keys`

```elixir
defp deleted_hour_keys(%{deleted_hours: hour_keys}) when is_list(hour_keys) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{deleted_hours: hour_keys}` - hour key/path/update/placement для CameraIndex.

### line 2284: `defp deleted_hour_keys`

```elixir
defp deleted_hour_keys(%{deleted_hours: %MapSet{} = hour_keys}), do: hour_keys
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{deleted_hours: %MapSet{}` - hour key/path/update/placement для CameraIndex.

### line 2285: `defp deleted_hour_keys`

```elixir
defp deleted_hour_keys(_index), do: MapSet.new()
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.

### line 2287: `defp hour_key_set`

```elixir
defp hour_key_set(%MapSet{} = hour_keys) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `%MapSet{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%MapSet{} = hour_keys`.

### line 2293: `defp hour_key_set`

```elixir
defp hour_key_set(hour_keys) when is_list(hour_keys) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `hour_keys` - hour key/path/update/placement для CameraIndex.

### line 2299: `defp hour_key_set`

```elixir
defp hour_key_set(hour_key) when is_binary(hour_key), do: MapSet.new([hour_key])
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `hour_key` - hour key/path/update/placement для CameraIndex.

### line 2300: `defp hour_key_set`

```elixir
defp hour_key_set(_hour_keys), do: MapSet.new()
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `hour_keys` - hour key/path/update/placement для CameraIndex.

### line 2302: `defp maybe_drop_empty_disk_placements`

```elixir
defp maybe_drop_empty_disk_placements(hours, volume, opts) do
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.
- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2310: `defp validate_loaded_placements?`

```elixir
defp validate_loaded_placements?(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2323: `defp dedupe_hour_placements`

```elixir
defp dedupe_hour_placements(hours) when is_map(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.

### line 2338: `defp drop_empty_disk_placements`

```elixir
defp drop_empty_disk_placements(hours, %Volume{} = volume) when is_map(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.
- `%Volume{}` - storage volume, volume id/root или volume-level key.

### line 2352: `defp placement_has_backing_files?`

```elixir
defp placement_has_backing_files?(%Volume{root: root}, placement) when is_map(placement) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id/root или volume-level key.
- `placement` - CameraIndex placement записи часа на volume.

### line 2367: `defp placement_has_backing_files?`

```elixir
defp placement_has_backing_files?(_volume, _placement), do: false
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `placement` - CameraIndex placement записи часа на volume.

### line 2369: `defp hour_has_segment_files?`

```elixir
defp hour_has_segment_files?(hour_path) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `hour_path` - hour key/path/update/placement для CameraIndex.

### line 2381: `defp maybe_compact_retention_tombstones`

```elixir
defp maybe_compact_retention_tombstones(index, volume, camera_name, protected_hour_keys, opts) do
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `index` - index map/path или durable index representation.
- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `protected_hour_keys` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2392: `defp retention_tombstone_hour_keys`

```elixir
defp retention_tombstone_hour_keys(%Volume{} = volume, camera_name, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2402: `defp retention_tombstone_index_paths`

```elixir
defp retention_tombstone_index_paths(camera_path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `camera_path` - имя камеры, camera summary или camera-level delta.

### line 2413: `defp canonical_camera_index_path`

```elixir
defp canonical_camera_index_path(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 2421: `defp read_retention_tombstone_hours`

```elixir
defp read_retention_tombstone_hours(index_path, volume, camera_name, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2433: `defp compact_tombstoned_hours`

```elixir
defp compact_tombstoned_hours(deleted_hour_keys, index) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `deleted_hour_keys` - hour key/path/update/placement для CameraIndex.
- `index` - index map/path или durable index representation.

### line 2443: `defp compact_hour_placements`

```elixir
defp compact_hour_placements(hours) when is_map(hours) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.

### line 2449: `defp compact_hour_placements`

```elixir
defp compact_hour_placements(_hours), do: %{}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.

### line 2451: `defp compact_hour_placement`

```elixir
defp compact_hour_placement(placement) when is_map(placement), do: Map.delete(placement, :ranges)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.

### line 2454: `defp compact_hour_placement`

```elixir
defp compact_hour_placement(placement), do: placement
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.

### line 2456: `defp placement_identity`

```elixir
defp placement_identity(placement, hour_key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.
- `hour_key` - hour key/path/update/placement для CameraIndex.

### line 2460: `defp placement_rank`

```elixir
defp placement_rank(placement) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `placement` - CameraIndex placement записи часа на volume.

### line 2469: `defp index_paths`

```elixir
defp index_paths(camera_path, volume, camera_name, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `camera_path` - имя камеры, camera summary или camera-level delta.
- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2477: `defp index_paths`

```elixir
defp index_paths(camera_path, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `camera_path` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2505: `defp camera_index_term_path?`

```elixir
defp camera_index_term_path?(path) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 2512: `defp camera_index_cidx_path?`

```elixir
defp camera_index_cidx_path?(path) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 2518: `defp retention_tombstone_index_path?`

```elixir
defp retention_tombstone_index_path?(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 2526: `defp reject_shadowed_legacy_shard_paths`

```elixir
defp reject_shadowed_legacy_shard_paths(paths) when is_list(paths) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `paths` - filesystem path/root для index или media files.

### line 2544: `defp legacy_shard_base_writer_id`

```elixir
defp legacy_shard_base_writer_id(writer_id) when is_binary(writer_id) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.

### line 2553: `defp legacy_shard_base_writer_id`

```elixir
defp legacy_shard_base_writer_id(_writer_id), do: nil
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `_writer_id`.

### line 2555: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 2562: `defp index_path_sort_key`

```elixir
defp index_path_sort_key(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 2569: `defp writer_id_from_index_path`

```elixir
defp writer_id_from_index_path(index_path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index_path` - index map/path или durable index representation.

### line 2586: `defp load_index_path`

```elixir
defp load_index_path(index_path, volume_id, camera_name, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2606: `defp validate`

```elixir
defp validate(%{camera: camera_name, hours: hours}, _volume_id, camera_name) when is_map(hours), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{camera: camera_name, hours: hours}` - имя камеры, camera summary или camera-level delta.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.

### line 2610: `defp validate`

```elixir
defp validate(_index, _volume_id, _camera_name), do: :error
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.

### line 2612: `defp load_cidx_or_term_index_path`

```elixir
defp load_cidx_or_term_index_path(index_path, volume_id, camera_name, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2627: `defp load_term_index_path`

```elixir
defp load_term_index_path(index_path) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `index_path` - index map/path или durable index representation.

### line 2636: `defp writer_id`

```elixir
defp writer_id(%Volume{} = volume, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2640: `defp hour_index_writer_id`

```elixir
defp hour_index_writer_id(%Volume{} = volume, opts) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2644: `defp filename_for_writer_id`

```elixir
defp filename_for_writer_id(writer_id), do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.

### line 2647: `defp decode`

```elixir
defp decode(body) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `body` - binary payload/bytes/CRC для durable формата или IO.

### line 2656: `defp maybe_clear_reader_cache`

```elixir
defp maybe_clear_reader_cache(opts) do
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 2668: `defp put_non_nil`

```elixir
defp put_non_nil(map, _key, nil) when is_map(map), do: map
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `map`.
- `key` - key или список keys для cache/index lookup.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 2669: `defp put_non_nil`

```elixir
defp put_non_nil(map, key, value) when is_map(map), do: Map.put(map, key, value)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `map`.
- `key` - key или список keys для cache/index lookup.
- `value` - входное значение для нормализации/валидации.

### line 2671: `defp drop_nil_values`

```elixir
defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `map`.
