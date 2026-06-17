# `SesameDvr.Timelapse.Generator`

Запись raw frames, сборка timelapse chunks, rebuild/repair/export timelapse.

- Исходник: `lib/sesame_dvr/timelapse/generator.ex`
- Функций/клауза: 197

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Запись raw frames, сборка timelapse chunks, rebuild/repair/export timelapse. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в preview/timelapse pipeline.

## Функции

### line 54: `def enabled`

```elixir
def enabled?(%Camera{timelapse_enabled: true, source_type: source_type})
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `?(%Camera{timelapse_enabled: true, source_type: source_type})` - имя камеры или camera-level preview/timelapse config.

### line 58: `def enabled`

```elixir
def enabled?(_camera), do: false
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `?(_camera)` - имя камеры или camera-level preview/timelapse config.

### line 60: `def frames_per_hour`

```elixir
def frames_per_hour(%Camera{} = camera) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `camera` - имя камеры или camera-level preview/timelapse config.

### line 66: `def frames_per_hour`

```elixir
def frames_per_hour(%Config{} = config, %Camera{} = camera) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.

### line 70: `def playback_fps`

```elixir
def playback_fps(%Camera{} = camera) do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `camera` - имя камеры или camera-level preview/timelapse config.

### line 76: `def frame_duration`

```elixir
def frame_duration(%Camera{} = camera), do: 1.0 / playback_fps(camera)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `camera` - имя камеры или camera-level preview/timelapse config.

### line 78: `def slot_unix_ms`

```elixir
def slot_unix_ms(unix_ms, frames_per_hour) when is_integer(unix_ms) do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `frames_per_hour` - raw timelapse frame или его timestamp/metadata.

### line 87: `def generate`

```elixir
def generate(%Config{} = config, %Camera{} = camera, entry) when is_map(entry) do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 106: `def generate`

```elixir
def generate(_config, _camera, _entry), do: :ok
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `_config` - конфигурация камеры или timelapse/preview workflow.
- `_camera` - имя камеры или camera-level preview/timelapse config.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 108: `def playlist`

```elixir
def playlist(%Config{} = config, %Camera{} = camera) do
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.

### line 120: `def playlist`

```elixir
def playlist(%Config{} = config, %Camera{} = camera, start_unix, end_unix)
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 133: `def playlist`

```elixir
def playlist(_config, _camera, _start_unix, _end_unix), do: {:error, :empty_timelapse}
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `_config` - конфигурация камеры или timelapse/preview workflow.
- `_camera` - имя камеры или camera-level preview/timelapse config.
- `_start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 135: `def rebuild_manifest`

```elixir
def rebuild_manifest(%Config{} = config, %Camera{} = camera, opts \\ []) do
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 157: `def cleanup_with_report`

```elixir
def cleanup_with_report(%Config{} = config, now_ms, opts \\ [])
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 176: `def cleanup`

```elixir
def cleanup(%Config{} = config, now_ms, opts \\ []) do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 181: `defp generate_enabled`

```elixir
defp generate_enabled(%Config{} = config, %Camera{} = camera, entry) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 199: `defp generate_claimed_slot`

```elixir
defp generate_claimed_slot(config, camera, source_path, timelapse_path) do
```

**Роль.** управляет лимитом параллельного transcode/pack.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `source_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `timelapse_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 233: `defp export_timelapse_fmp4_with_metrics`

```elixir
defp export_timelapse_fmp4_with_metrics(source_path, tmp_path, duration) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `source_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `tmp_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 253: `defp record_timelapse_raw_added`

```elixir
defp record_timelapse_raw_added(%Config{} = config, %Camera{} = camera, timelapse_path)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `timelapse_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 284: `defp record_timelapse_chunk_added`

```elixir
defp record_timelapse_chunk_added(%Config{} = config, %Camera{} = camera, chunk, record)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `chunk` - timelapse chunk/segment metadata или файл.
- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 322: `defp timelapse_source_ms`

```elixir
defp timelapse_source_ms(timelapse_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `timelapse_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 335: `defp timelapse_volume_for_path`

```elixir
defp timelapse_volume_for_path(%Config{} = config, path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 342: `defp timelapse_path_for_entry`

```elixir
defp timelapse_path_for_entry(config, %Camera{} = camera, entry) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 358: `defp timelapse_entries`

```elixir
defp timelapse_entries(config, camera_name, start_ms, end_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 373: `defp indexed_timelapse_entries`

```elixir
defp indexed_timelapse_entries(config, camera_name, start_ms, end_ms, kind, opts \\ [])
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 395: `defp normalize_indexed_timelapse_entry`

```elixir
defp normalize_indexed_timelapse_entry(%{kind: :raw} = entry) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 402: `defp normalize_indexed_timelapse_entry`

```elixir
defp normalize_indexed_timelapse_entry(%{kind: :chunk} = entry), do: entry
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 404: `defp scan_timelapse_entries`

```elixir
defp scan_timelapse_entries(config, camera_name, nil, nil) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 408: `defp scan_timelapse_entries`

```elixir
defp scan_timelapse_entries(config, camera_name, start_ms, end_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 412: `defp scan_timelapse_entries_in_range`

```elixir
defp scan_timelapse_entries_in_range(config, camera_name, start_ms, end_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 438: `defp scan_timelapse_entries`

```elixir
defp scan_timelapse_entries(config, camera_name) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.

### line 458: `defp timelapse_entry_from_file`

```elixir
defp timelapse_entry_from_file(volume, hour_path, relative_prefix, filename) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `relative_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filename` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 462: `defp dedupe_timelapse_entries`

```elixir
defp dedupe_timelapse_entries(entries) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 476: `defp timelapse_slot_exists`

```elixir
defp timelapse_slot_exists?(timelapse_path) when is_binary(timelapse_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(timelapse_path)` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 487: `defp timelapse_slot_claim_key`

```elixir
defp timelapse_slot_claim_key(camera_name, timelapse_path)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `timelapse_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 501: `defp claim_timelapse_slot`

```elixir
defp claim_timelapse_slot(slot_key) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `slot_key` - ключ или идентификатор cache/job/chunk записи.

### line 518: `defp expired_timelapse_slot_claim`

```elixir
defp expired_timelapse_slot_claim?(slot_key, now_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(slot_key, now_ms) do` - ключ или идентификатор cache/job/chunk записи.

### line 525: `defp release_timelapse_slot`

```elixir
defp release_timelapse_slot?({:error, _reason}), do: true
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?({:error, _reason})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 526: `defp release_timelapse_slot`

```elixir
defp release_timelapse_slot?(_result), do: false
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(_result)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 528: `defp release_timelapse_slot`

```elixir
defp release_timelapse_slot(slot_key) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `slot_key` - ключ или идентификатор cache/job/chunk записи.

### line 533: `defp timelapse_hour_slots`

```elixir
defp timelapse_hour_slots(hour_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 552: `defp scan_timelapse_hour_slots`

```elixir
defp scan_timelapse_hour_slots(hour_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 570: `defp mark_timelapse_slot_present`

```elixir
defp mark_timelapse_slot_present(timelapse_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `timelapse_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 587: `defp mark_timelapse_slot_absent`

```elixir
defp mark_timelapse_slot_absent(timelapse_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `timelapse_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 597: `defp timelapse_slot_ms`

```elixir
defp timelapse_slot_ms(timelapse_path) when is_binary(timelapse_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `timelapse_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 610: `defp ensure_timelapse_dir`

```elixir
defp ensure_timelapse_dir(dir) when is_binary(dir) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 624: `defp ensure_named_table`

```elixir
defp ensure_named_table(table_name) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 628: `defp ets_lookup`

```elixir
defp ets_lookup(table_name, key), do: with_named_table(table_name, &:ets.lookup(&1, key))
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cache/job/chunk записи.

### line 629: `defp ets_member`

```elixir
defp ets_member(table_name, key), do: with_named_table(table_name, &:ets.member(&1, key))
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cache/job/chunk записи.

### line 630: `defp ets_delete`

```elixir
defp ets_delete(table_name, key), do: with_named_table(table_name, &:ets.delete(&1, key))
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cache/job/chunk записи.

### line 631: `defp ets_insert`

```elixir
defp ets_insert(table_name, entry), do: with_named_table(table_name, &:ets.insert(&1, entry))
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 633: `defp ets_insert_new`

```elixir
defp ets_insert_new(table_name, entry), do: with_named_table(table_name, &:ets.insert_new(&1, entry))
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 636: `defp with_named_table`

```elixir
defp with_named_table(table_name, fun) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 650: `defp timelapse_entry_from_file`

```elixir
defp timelapse_entry_from_file(volume, hour_path, relative_prefix, filename, start_ms, end_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `relative_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filename` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 678: `defp timelapse_chunk_records`

```elixir
defp timelapse_chunk_records(%Config{} = config, %Camera{} = camera, nil, nil, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 693: `defp timelapse_chunk_records`

```elixir
defp timelapse_chunk_records(%Config{} = config, %Camera{} = camera, start_ms, end_ms, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 708: `defp scan_timelapse_chunk_records`

```elixir
defp scan_timelapse_chunk_records(config, camera, start_ms, end_ms, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 724: `defp timelapse_chunk_records_for_playlist_volume`

```elixir
defp timelapse_chunk_records_for_playlist_volume( %Config{} = config, %Camera{} = camera, volume, start_ms, end_ms, opts ) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 758: `defp timelapse_chunk_records_from_volume_hours`

```elixir
defp timelapse_chunk_records_from_volume_hours(config, camera, volume, nil, nil, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 780: `defp timelapse_chunk_records_from_volume_hours`

```elixir
defp timelapse_chunk_records_from_volume_hours(config, camera, volume, start_ms, end_ms, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 804: `defp timelapse_chunk_records_from_catalog`

```elixir
defp timelapse_chunk_records_from_catalog(config, camera, volume, start_ms, end_ms, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 829: `defp timelapse_chunk_records_from_hour`

```elixir
defp timelapse_chunk_records_from_hour( config, camera, volume, hour_path, relative_prefix, start_ms, end_ms, opts ) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `relative_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 852: `defp timelapse_chunk_records_from_hour_raw`

```elixir
defp timelapse_chunk_records_from_hour_raw( config, camera, volume, hour_path, relative_prefix, start_ms, end_ms, opts ) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `relative_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 916: `defp timelapse_chunk_records_for_volume`

```elixir
defp timelapse_chunk_records_for_volume(%Config{} = config, %Camera{} = camera, volume) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 938: `defp timelapse_chunk_record_from_index`

```elixir
defp timelapse_chunk_record_from_index( config, camera, volume, hour_path, relative_prefix, record, start_ms, end_ms, opts ) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `relative_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 1009: `defp timelapse_chunk_index_file_valid`

```elixir
defp timelapse_chunk_index_file_valid?(full_path, opts) when is_binary(full_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(full_path, opts)` - keyword/options map с preview/timelapse/runtime flags.

### line 1017: `defp timelapse_chunk_index_file_valid`

```elixir
defp timelapse_chunk_index_file_valid?(_full_path, _opts), do: false
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(_full_path, _opts)` - keyword/options map с preview/timelapse/runtime flags.

### line 1019: `defp timelapse_chunk_record_from_file`

```elixir
defp timelapse_chunk_record_from_file( config, camera, volume, hour_path, relative_prefix, filename, start_ms, end_ms ) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `relative_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filename` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1067: `defp timelapse_chunk_in_range`

```elixir
defp timelapse_chunk_in_range?(_start_unix_ms, _end_unix_ms, nil, nil), do: true
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(_start_unix_ms, _end_unix_ms, nil, nil)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1069: `defp timelapse_chunk_in_range`

```elixir
defp timelapse_chunk_in_range?(start_unix_ms, end_unix_ms, start_ms, end_ms)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(start_unix_ms, end_unix_ms, start_ms, end_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1075: `defp timelapse_chunk_in_range`

```elixir
defp timelapse_chunk_in_range?(_start_unix_ms, _end_unix_ms, _start_ms, _end_ms), do: false
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(_start_unix_ms, _end_unix_ms, _start_ms, _end_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1077: `defp dedupe_timelapse_chunk_records`

```elixir
defp dedupe_timelapse_chunk_records(records) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1100: `defp insert_timelapse_chunk_record`

```elixir
defp insert_timelapse_chunk_record(record, records) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1118: `defp timelapse_chunk_records_overlap`

```elixir
defp timelapse_chunk_records_overlap?(left, right) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(left, right) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1130: `defp better_timelapse_chunk_record`

```elixir
defp better_timelapse_chunk_record(left, right) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1138: `defp timelapse_chunk_record_score`

```elixir
defp timelapse_chunk_record_score(record) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1171: `defp timelapse_chunk_index_record_overlaps`

```elixir
defp timelapse_chunk_index_record_overlaps?(record, chunk) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(record, chunk) do` - timelapse chunk/segment metadata или файл.

### line 1182: `defp stale_timelapse_chunk_index_record`

```elixir
defp stale_timelapse_chunk_index_record?(record, chunk) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(record, chunk) do` - timelapse chunk/segment metadata или файл.

### line 1187: `defp timelapse_chunk_index_record_key`

```elixir
defp timelapse_chunk_index_record_key(record) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1196: `defp dedupe_timelapse_chunk_index_records`

```elixir
defp dedupe_timelapse_chunk_index_records(records) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1204: `defp reject_timelapse_entries_covered_by_chunks`

```elixir
defp reject_timelapse_entries_covered_by_chunks(entries, chunk_records) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `chunk_records` - timelapse chunk/segment metadata или файл.

### line 1208: `defp slot_covered_by_chunk_records`

```elixir
defp slot_covered_by_chunk_records?(slot_ms, chunk_records) when is_integer(slot_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(slot_ms, chunk_records)` - timelapse chunk/segment metadata или файл.

### line 1214: `defp slot_covered_by_chunk_records`

```elixir
defp slot_covered_by_chunk_records?(_slot_ms, _chunk_records), do: false
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(_slot_ms, _chunk_records)` - timelapse chunk/segment metadata или файл.

### line 1216: `defp timelapse_entries_with_freeze_gaps`

```elixir
defp timelapse_entries_with_freeze_gaps(entries, seed_entry, window_start, max_count, slot_ms)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `seed_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window_start` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `slot_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1249: `defp timelapse_entries_with_freeze_gaps`

```elixir
defp timelapse_entries_with_freeze_gaps( _entries, _seed_entry, _window_start, _max_count, _slot_ms ), do: []
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_seed_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_window_start` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_max_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_slot_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1258: `defp freeze_timelapse_entry`

```elixir
defp freeze_timelapse_entry(entry, slot_ms) when is_map(entry) and is_integer(slot_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `slot_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1266: `defp ensure_timelapse_chunk`

```elixir
defp ensure_timelapse_chunk(_config, _camera, entries)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `_config` - конфигурация камеры или timelapse/preview workflow.
- `_camera` - имя камеры или camera-level preview/timelapse config.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1270: `defp ensure_timelapse_chunk`

```elixir
defp ensure_timelapse_chunk(%Config{} = config, %Camera{} = camera, entries, opts \\ []) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 1321: `defp timelapse_chunk_relative`

```elixir
defp timelapse_chunk_relative(first, last, count)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `first` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1333: `defp build_timelapse_chunk`

```elixir
defp build_timelapse_chunk( %Config{} = config, %Camera{} = camera, entries, full_path, chunk, opts \\ [] ) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `full_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `chunk` - timelapse chunk/segment metadata или файл.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 1354: `defp do_build_timelapse_chunk`

```elixir
defp do_build_timelapse_chunk(config, camera, entries, full_path, chunk, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `full_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `chunk` - timelapse chunk/segment metadata или файл.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 1391: `defp ensure_timelapse_chunk_index_and_sources`

```elixir
defp ensure_timelapse_chunk_index_and_sources( %Config{} = config, %Camera{} = camera, entries, chunk ) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `chunk` - timelapse chunk/segment metadata или файл.

### line 1406: `defp write_timelapse_chunk_index`

```elixir
defp write_timelapse_chunk_index(%Config{} = config, %Camera{} = camera, chunk, info) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `chunk` - timelapse chunk/segment metadata или файл.
- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1431: `defp maybe_update_timelapse_manifest`

```elixir
defp maybe_update_timelapse_manifest(%Config{} = config, %Camera{} = camera, record) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1443: `defp maybe_update_timelapse_chunk_catalog`

```elixir
defp maybe_update_timelapse_chunk_catalog(config, camera, chunk, record) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `chunk` - timelapse chunk/segment metadata или файл.
- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1465: `defp maybe_seed_timelapse_chunk_catalog`

```elixir
defp maybe_seed_timelapse_chunk_catalog(config, camera, volume, records, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 1473: `defp write_timelapse_chunk_catalog`

```elixir
defp write_timelapse_chunk_catalog(config, camera, volume, records) when is_list(records) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1485: `defp timelapse_chunk_catalog_record`

```elixir
defp timelapse_chunk_catalog_record(%Config{} = config, %Camera{} = camera, record)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1514: `defp write_timelapse_chunk_index_file`

```elixir
defp write_timelapse_chunk_index_file(index_dir, records, opts \\ []) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `index_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 1541: `defp timelapse_chunk_catalog_header`

```elixir
defp timelapse_chunk_catalog_header do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- Нет явных параметров.

### line 1548: `defp timelapse_chunk_index_record`

```elixir
defp timelapse_chunk_index_record(%Config{} = config, %Camera{} = camera, chunk, info) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `chunk` - timelapse chunk/segment metadata или файл.
- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1578: `defp current_timelapse_chunk`

```elixir
defp current_timelapse_chunk?(chunk) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(chunk) do` - timelapse chunk/segment metadata или файл.

### line 1590: `defp timelapse_chunk_sources_available`

```elixir
defp timelapse_chunk_sources_available?(entries) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(entries) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1597: `defp current_timelapse_chunk_encoding`

```elixir
defp current_timelapse_chunk_encoding do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- Нет явных параметров.

### line 1609: `defp legacy_timelapse_chunk_encoding`

```elixir
defp legacy_timelapse_chunk_encoding do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- Нет явных параметров.

### line 1621: `defp read_timelapse_chunk_index`

```elixir
defp read_timelapse_chunk_index(hour_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 1643: `defp read_timelapse_chunk_catalog_index`

```elixir
defp read_timelapse_chunk_catalog_index(chunks_base) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `chunks_base` - timelapse chunk/segment metadata или файл.

### line 1653: `defp timelapse_chunk_catalog_header`

```elixir
defp timelapse_chunk_catalog_header?(%{"type" => @chunk_catalog_type}), do: true
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(%{"type"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1654: `defp timelapse_chunk_catalog_header`

```elixir
defp timelapse_chunk_catalog_header?(_record), do: false
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(_record)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1656: `defp prune_timelapse_chunk_index`

```elixir
defp prune_timelapse_chunk_index(hour_path, cutoff_ms, stale_chunk_paths, opts \\ []) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `stale_chunk_paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 1697: `defp prune_timelapse_chunk_catalog_index`

```elixir
defp prune_timelapse_chunk_catalog_index(camera_base, cutoff_ms, stale_chunk_paths, opts \\ []) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `camera_base` - имя камеры или camera-level preview/timelapse config.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `stale_chunk_paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 1732: `defp delete_timelapse_chunk_sources`

```elixir
defp delete_timelapse_chunk_sources(entries) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1774: `defp delete_timelapse_chunk_source_indexes`

```elixir
defp delete_timelapse_chunk_source_indexes(%Config{} = config, %Camera{} = camera, entries)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1788: `defp timelapse_source_delete_entry`

```elixir
defp timelapse_source_delete_entry(entry) when is_map(entry) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1826: `defp timelapse_source_delete_entry`

```elixir
defp timelapse_source_delete_entry(_entry), do: nil
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1828: `defp maybe_pack_completed_timelapse_chunk`

```elixir
defp maybe_pack_completed_timelapse_chunk( %Config{} = config, %Camera{} = camera, timelapse_path )
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `timelapse_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 1850: `defp latest_closed_timelapse_chunk_boundary`

```elixir
defp latest_closed_timelapse_chunk_boundary(slot_ms, slot_duration, max_count)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `slot_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `slot_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1863: `defp pack_timelapse_chunk_window`

```elixir
defp pack_timelapse_chunk_window( %Config{} = config, %Camera{} = camera, boundary_slot_ms, max_count, slot_duration ) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `boundary_slot_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `slot_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1916: `defp timelapse_chunk_window_covered`

```elixir
defp timelapse_chunk_window_covered?(chunk_records, window_start, window_end) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(chunk_records, window_start, window_end) do` - timelapse chunk/segment metadata или файл.

### line 1922: `defp previous_timelapse_raw_entry`

```elixir
defp previous_timelapse_raw_entry(config, camera_name, window_start, lookback_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `window_start` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lookback_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1936: `defp timelapse_slot_packed`

```elixir
defp timelapse_slot_packed?(%Config{} = config, %Camera{} = camera, timelapse_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(%Config{}` - конфигурация камеры или timelapse/preview workflow.

### line 1951: `defp timelapse_chunk_hour_covers_slot`

```elixir
defp timelapse_chunk_hour_covers_slot?(hour_path, slot_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(hour_path, slot_ms) do` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 1980: `defp timelapse_chunk_hour_path`

```elixir
defp timelapse_chunk_hour_path(volume, camera_name, hour_key) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `hour_key` - ключ или идентификатор cache/job/chunk записи.

### line 1986: `defp timelapse_chunks_base`

```elixir
defp timelapse_chunks_base(volume, camera_name) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level preview/timelapse config.

### line 1993: `defp index_record_relative`

```elixir
defp index_record_relative(relative_prefix, record) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `relative_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2006: `defp chunk_last_slot_from_relative`

```elixir
defp chunk_last_slot_from_relative(relative) when is_binary(relative) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2019: `defp chunk_last_slot_from_relative`

```elixir
defp chunk_last_slot_from_relative(_relative), do: nil
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `_relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2021: `defp byterange_to_json`

```elixir
defp byterange_to_json(%{offset: offset, length: length})
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2026: `defp byterange_to_json`

```elixir
defp byterange_to_json(_range), do: nil
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_range` - временной диапазон preview/timelapse.

### line 2028: `defp byterange_value`

```elixir
defp byterange_value(record, key) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cache/job/chunk записи.

### line 2042: `defp integer_value`

```elixir
defp integer_value(record, key) when is_map(record) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cache/job/chunk записи.

### line 2050: `defp numeric_value`

```elixir
defp numeric_value(record, key) when is_map(record) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `record` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cache/job/chunk записи.

### line 2058: `defp parse_integer`

```elixir
defp parse_integer(value) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2065: `defp parse_float`

```elixir
defp parse_float(value) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2072: `defp timelapse_chunk_frame_count`

```elixir
defp timelapse_chunk_frame_count(%Config{} = config, %Camera{} = camera) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.

### line 2082: `defp default_segment_duration`

```elixir
defp default_segment_duration do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- Нет явных параметров.

### line 2086: `defp timelapse_slot_duration_ms`

```elixir
defp timelapse_slot_duration_ms(%Config{} = config, %Camera{} = camera) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.

### line 2090: `defp timelapse_entry_in_range`

```elixir
defp timelapse_entry_in_range?(_slot_ms, nil, nil), do: true
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(_slot_ms, nil, nil)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2092: `defp timelapse_entry_in_range`

```elixir
defp timelapse_entry_in_range?(slot_ms, start_ms, end_ms)
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(slot_ms, start_ms, end_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2097: `defp timelapse_entry_in_range`

```elixir
defp timelapse_entry_in_range?(_slot_ms, _start_ms, _end_ms), do: false
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(_slot_ms, _start_ms, _end_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2099: `defp cleanup_camera`

```elixir
defp cleanup_camera( %Config{} = config, %Camera{} = camera, now_ms, retention_days_limit, report, opts ) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera` - имя камеры или camera-level preview/timelapse config.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_days_limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2161: `defp cleanup_volume_camera`

```elixir
defp cleanup_volume_camera( config, volume, camera_name, cutoff_ms, chunk_records, stale_chunk_paths, report, opts ) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `chunk_records` - timelapse chunk/segment metadata или файл.
- `stale_chunk_paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2198: `defp cleanup_volume_camera_indexed`

```elixir
defp cleanup_volume_camera_indexed(config, volume, camera_name, cutoff_ms, report, opts) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2220: `defp cleanup_volume_camera_indexed_full`

```elixir
defp cleanup_volume_camera_indexed_full(config, volume, camera_name, cutoff_ms, report, opts) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2319: `defp cleanup_volume_camera_indexed_bounded`

```elixir
defp cleanup_volume_camera_indexed_bounded( _config, volume, camera_name, cutoff_ms, report, opts ) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_config` - конфигурация камеры или timelapse/preview workflow.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2370: `defp timelapse_index_entry_expired`

```elixir
defp timelapse_index_entry_expired?(entry, cutoff_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(entry, cutoff_ms) do` - временной диапазон preview/timelapse.

### line 2377: `defp timelapse_index_entry_key`

```elixir
defp timelapse_index_entry_key(entry) when is_map(entry) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2390: `defp timelapse_index_entry_key`

```elixir
defp timelapse_index_entry_key(_entry), do: nil
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2392: `defp bounded_timelapse_cleanup`

```elixir
defp bounded_timelapse_cleanup?(opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(opts) do` - keyword/options map с preview/timelapse/runtime flags.

### line 2397: `defp cleanup_volume_camera_bounded`

```elixir
defp cleanup_volume_camera_bounded(base, cutoff_ms, report, opts) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `base` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2425: `defp cleanup_timelapse_hour_paths_bounded`

```elixir
defp cleanup_timelapse_hour_paths_bounded( hour_paths, cutoff_ms, max_hours, report, opts, type ) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `max_hours` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.
- `type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2453: `defp cleanup_timelapse_hour_bounded`

```elixir
defp cleanup_timelapse_hour_bounded(hour_path, cutoff_ms, report, opts, :raw) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.
- `:raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2461: `defp cleanup_timelapse_hour_bounded`

```elixir
defp cleanup_timelapse_hour_bounded(hour_path, cutoff_ms, report, opts, :chunk) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.
- `:chunk` - timelapse chunk/segment metadata или файл.

### line 2477: `defp cleanup_timelapse_partial_raw_hour`

```elixir
defp cleanup_timelapse_partial_raw_hour(hour_path, cutoff_ms, report, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2497: `defp cleanup_timelapse_hour`

```elixir
defp cleanup_timelapse_hour(hour_path, cutoff_ms, chunk_records, report) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `chunk_records` - timelapse chunk/segment metadata или файл.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2509: `defp cleanup_timelapse_file`

```elixir
defp cleanup_timelapse_file(hour_path, filename, cutoff_ms, chunk_records, report) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `filename` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `chunk_records` - timelapse chunk/segment metadata или файл.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2531: `defp cleanup_timelapse_chunks`

```elixir
defp cleanup_timelapse_chunks(base, cutoff_ms, stale_chunk_paths, report) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `base` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `stale_chunk_paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2549: `defp cleanup_timelapse_chunk_hour`

```elixir
defp cleanup_timelapse_chunk_hour(hour_path, cutoff_ms, stale_chunk_paths, report) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `stale_chunk_paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2562: `defp cleanup_timelapse_chunk_file`

```elixir
defp cleanup_timelapse_chunk_file(hour_path, filename, cutoff_ms, stale_chunk_paths, report) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `filename` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `stale_chunk_paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2566: `defp cleanup_timelapse_chunk_file`

```elixir
defp cleanup_timelapse_chunk_file( hour_path, filename, cutoff_ms, stale_chunk_paths, report, opts ) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `filename` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `cutoff_ms` - временной диапазон preview/timelapse.
- `stale_chunk_paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2589: `defp delete_timelapse_file`

```elixir
defp delete_timelapse_file(path, report, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2621: `defp delete_timelapse_dir`

```elixir
defp delete_timelapse_dir(path, report, opts) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2648: `defp timelapse_chunk_path_set`

```elixir
defp timelapse_chunk_path_set(records) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `records` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2655: `defp effective_timelapse_retention_days`

```elixir
defp effective_timelapse_retention_days(%Camera{} = camera, license_limit_days) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `camera` - имя камеры или camera-level preview/timelapse config.
- `license_limit_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2674: `defp valid_retention_days`

```elixir
defp valid_retention_days?(days), do: is_number(days) and days >= 0
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `?(days)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2676: `defp manifest_cutoff_ms`

```elixir
defp manifest_cutoff_ms(%Camera{} = camera) do
```

**Роль.** читает, строит или материализует HLS manifest.

**Параметры.**

- `camera` - имя камеры или camera-level preview/timelapse config.

### line 2686: `defp entry_full_path`

```elixir
defp entry_full_path(_config, _camera_name, %{full_path: full_path}) when is_binary(full_path), do: {:ok, full_path}
```

**Роль.** строит путь или ключ preview/timelapse сущности.

**Параметры.**

- `_config` - конфигурация камеры или timelapse/preview workflow.
- `_camera_name` - имя камеры или camera-level preview/timelapse config.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2689: `defp entry_full_path`

```elixir
defp entry_full_path(config, camera_name, %{volume_id: volume_id, relative: relative})
```

**Роль.** строит путь или ключ preview/timelapse сущности.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2703: `defp entry_full_path`

```elixir
defp entry_full_path(_config, _camera_name, _entry), do: {:error, :invalid_entry}
```

**Роль.** строит путь или ключ preview/timelapse сущности.

**Параметры.**

- `_config` - конфигурация камеры или timelapse/preview workflow.
- `_camera_name` - имя камеры или camera-level preview/timelapse config.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2705: `defp entry_volume`

```elixir
defp entry_volume(config, %{volume_id: volume_id}) when is_binary(volume_id) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2709: `defp entry_volume`

```elixir
defp entry_volume(_config, _entry), do: nil
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_config` - конфигурация камеры или timelapse/preview workflow.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2711: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2712: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2713: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(_entry), do: nil
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2715: `defp export_timelapse_fmp4`

```elixir
defp export_timelapse_fmp4(input_url, output_path, duration) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `input_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `output_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2722: `defp export_timelapse_chunk`

```elixir
defp export_timelapse_chunk(input_paths, output_path, frame_duration) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `input_paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `output_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `frame_duration` - raw timelapse frame или его timestamp/metadata.

### line 2741: `defp timelapse_chunk_encoding_opts`

```elixir
defp timelapse_chunk_encoding_opts do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- Нет явных параметров.

### line 2751: `defp timelapse_hour_keys`

```elixir
defp timelapse_hour_keys(_volume, start_ms, end_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `_volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2761: `defp hour_key_from_unix_ms`

```elixir
defp hour_key_from_unix_ms(unix_ms) do
```

**Роль.** строит путь или ключ preview/timelapse сущности.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2773: `defp list_files`

```elixir
defp list_files(path) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 2780: `defp list_hour_paths`

```elixir
defp list_hour_paths(base) do
```

**Роль.** строит путь или ключ preview/timelapse сущности.

**Параметры.**

- `base` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2795: `defp timelapse_hour_before_cutoff`

```elixir
defp timelapse_hour_before_cutoff?(hour_path, cutoff_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(hour_path, cutoff_ms) do` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 2802: `defp timelapse_hour_fully_expired`

```elixir
defp timelapse_hour_fully_expired?(hour_path, cutoff_ms) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `?(hour_path, cutoff_ms) do` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 2809: `defp timelapse_hour_start_ms`

```elixir
defp timelapse_hour_start_ms(hour_path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `hour_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 2829: `defp valid_date_part`

```elixir
defp valid_date_part?(value, length) when is_binary(value) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `?(value, length)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2833: `defp valid_date_part`

```elixir
defp valid_date_part?(_value, _length), do: false
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `?(_value, _length)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2835: `defp remove_empty_dirs_up`

```elixir
defp remove_empty_dirs_up(_path, 0), do: :ok
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2837: `defp remove_empty_dirs_up`

```elixir
defp remove_empty_dirs_up(path, remaining) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2844: `defp timelapse_io_opts`

```elixir
defp timelapse_io_opts(path) do
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 2852: `defp camera_window`

```elixir
defp camera_window(cameras, opts) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `cameras` - имя камеры или camera-level preview/timelapse config.
- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 2882: `defp new_report`

```elixir
defp new_report(window) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2931: `defp increment`

```elixir
defp increment(report, key, value) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cache/job/chunk записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2935: `defp positive_integer`

```elixir
defp positive_integer(value, _default) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2936: `defp positive_integer`

```elixir
defp positive_integer(_value, default), do: default
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2938: `defp max_frames_per_hour_for_config`

```elixir
defp max_frames_per_hour_for_config(%Config{segment_duration: duration})
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `%Config{}` - конфигурация камеры или timelapse/preview workflow.

### line 2947: `defp max_frames_per_hour_for_config`

```elixir
defp max_frames_per_hour_for_config(_config), do: @max_frames_per_hour
```

**Роль.** обрабатывает timelapse raw frames/chunks/workflow.

**Параметры.**

- `_config` - конфигурация камеры или timelapse/preview workflow.

### line 2949: `defp pad2`

```elixir
defp pad2(value), do: value |> Integer.to_string() |> String.pad_leading(2, "0")
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
