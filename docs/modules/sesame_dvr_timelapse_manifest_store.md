# `SesameDvr.Timelapse.ManifestStore`

Материализует и читает timelapse HLS manifest.

- Исходник: `lib/sesame_dvr/timelapse/manifest_store.ex`
- Функций/клауза: 46

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Материализует и читает timelapse HLS manifest. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в preview/timelapse pipeline.

## Функции

### line 18: `def playlist`

```elixir
def playlist(%Config{} = config, %Camera{} = camera) do
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.

### line 38: `def playlist`

```elixir
def playlist(%Config{} = config, %Camera{} = camera, start_unix, end_unix)
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 51: `def add_chunk`

```elixir
def add_chunk(%Config{} = config, %Camera{} = camera, record, opts \\ []) when is_map(record) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 72: `def rebuild`

```elixir
def rebuild(%Config{} = config, %Camera{} = camera, records, opts \\ [])
```

**Роль.** выполняет repair/rebuild/export workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 91: `def prune`

```elixir
def prune(%Config{} = config, %Camera{} = camera, cutoff_ms, opts \\ [])
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 105: `def read_records`

```elixir
def read_records(%Config{} = config, camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.

### line 124: `def records_path`

```elixir
def records_path(%Config{} = config, camera_name) when is_binary(camera_name) do
```

**Роль.** строит путь или ключ preview/timelapse сущности.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.

### line 131: `def playlist_path`

```elixir
def playlist_path(%Config{} = config, camera_name) when is_binary(camera_name) do
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.

### line 138: `defp decode_record_line`

```elixir
defp decode_record_line(line) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 154: `defp materialized_records`

```elixir
defp materialized_records(records, opts) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 162: `defp prune_by_cutoff`

```elixir
defp prune_by_cutoff(records, cutoff_ms) when is_integer(cutoff_ms) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - временной диапазон preview/timelapse.

### line 169: `defp prune_by_cutoff`

```elixir
defp prune_by_cutoff(records, _cutoff_ms), do: records
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_cutoff_ms` - временной диапазон preview/timelapse.

### line 171: `defp prune_stale_paths`

```elixir
defp prune_stale_paths(records, stale_paths, opts) do
```

**Роль.** строит путь или ключ preview/timelapse сущности.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stale_paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 187: `defp record_full_path`

```elixir
defp record_full_path(record, opts) do
```

**Роль.** строит путь или ключ preview/timelapse сущности.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 197: `defp write_materialized`

```elixir
defp write_materialized(%Config{} = config, %Camera{} = camera, records) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 215: `defp build_playlist`

```elixir
defp build_playlist(%Config{} = config, %Camera{} = camera, records) do
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 229: `defp playlist_entry`

```elixir
defp playlist_entry(%Config{} = config, %Camera{} = camera, record) do
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 254: `defp records_payload`

```elixir
defp records_payload(records) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 261: `defp write_atomic`

```elixir
defp write_atomic(path, payload, %Volume{} = volume)
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 276: `defp normalize_record`

```elixir
defp normalize_record(record) when is_map(record) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 322: `defp normalize_record`

```elixir
defp normalize_record(_record), do: nil
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 324: `defp record_to_json`

```elixir
defp record_to_json(record) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 349: `defp reject_record_overlaps`

```elixir
defp reject_record_overlaps(records, record) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 355: `defp dedupe_records`

```elixir
defp dedupe_records(records) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 361: `defp insert_record`

```elixir
defp insert_record(record, records) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 374: `defp records_overlap`

```elixir
defp records_overlap?(left, right) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `?(left, right) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 378: `defp better_record`

```elixir
defp better_record(left, right) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 382: `defp record_score`

```elixir
defp record_score(record) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 395: `defp sort_records`

```elixir
defp sort_records(records), do: Enum.sort_by(records, &record_sort_key/1)
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 397: `defp record_sort_key`

```elixir
defp record_sort_key(record), do: {record.start_unix_ms, record.volume_id, record.relative}
```

**Роль.** строит путь или ключ preview/timelapse сущности.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 399: `defp record_in_range`

```elixir
defp record_in_range?(record, start_ms, end_ms) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `?(record, start_ms, end_ms) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 403: `defp with_manifest_lock`

```elixir
defp with_manifest_lock(camera_name, fun) when is_binary(camera_name) and is_function(fun, 0) do
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 409: `defp manifest_volume`

```elixir
defp manifest_volume(%Config{} = config), do: ArchiveStorage.default_write_volume(config)
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.

### line 411: `defp io_opts`

```elixir
defp io_opts(%Volume{} = volume), do: [io_lane: :timelapse, io_volume: volume]
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 413: `defp program_date_time`

```elixir
defp program_date_time(unix_ms) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 420: `defp chunk_last_slot_from_relative`

```elixir
defp chunk_last_slot_from_relative(relative) when is_binary(relative) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 435: `defp chunk_last_slot_from_relative`

```elixir
defp chunk_last_slot_from_relative(_relative), do: nil
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `_relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 437: `defp string_or_atom`

```elixir
defp string_or_atom(record, string_key, atom_key) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `string_key` - ключ или идентификатор cache/job/chunk записи.
- `atom_key` - ключ или идентификатор cache/job/chunk записи.

### line 441: `defp integer_value`

```elixir
defp integer_value(record, string_key, atom_key) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `string_key` - ключ или идентификатор cache/job/chunk записи.
- `atom_key` - ключ или идентификатор cache/job/chunk записи.

### line 449: `defp numeric_value`

```elixir
defp numeric_value(record, string_key, atom_key) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `string_key` - ключ или идентификатор cache/job/chunk записи.
- `atom_key` - ключ или идентификатор cache/job/chunk записи.

### line 457: `defp byterange_value`

```elixir
defp byterange_value(record, string_key, atom_key) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `string_key` - ключ или идентификатор cache/job/chunk записи.
- `atom_key` - ключ или идентификатор cache/job/chunk записи.

### line 470: `defp byterange_to_json`

```elixir
defp byterange_to_json(%{offset: offset, length: length})
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 475: `defp byterange_to_json`

```elixir
defp byterange_to_json(_range), do: nil
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_range` - временной диапазон preview/timelapse.

### line 477: `defp parse_integer`

```elixir
defp parse_integer(value) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 484: `defp parse_float`

```elixir
defp parse_float(value) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 491: `defp drop_nil_values`

```elixir
defp drop_nil_values(map) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
