# `SesameDvr.Storage.TimelapseCameraIndex`

Camera-level индекс timelapse chunks, ranges и manifests.

- Исходник: `lib/sesame_dvr/storage/timelapse_camera_index.ex`
- Функций/клауза: 69

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Camera-level индекс timelapse chunks, ranges и manifests. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 22: `def filename`

```elixir
def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 24: `def path`

```elixir
def path(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 30: `def paths`

```elixir
def paths(%Volume{} = volume, camera_name) when is_binary(camera_name) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 36: `def load`

```elixir
def load(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 53: `def load_logical`

```elixir
def load_logical(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 57: `def save`

```elixir
def save(%Volume{} = volume, camera_name, index, opts \\ [])
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 88: `defp raw_io_opts`

```elixir
defp raw_io_opts(opts, volume) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `volume` - storage volume, volume id/root или volume-level key.

### line 94: `def build`

```elixir
def build(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 119: `def rebuild`

```elixir
def rebuild(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 124: `def refresh_hour`

```elixir
def refresh_hour(%Volume{} = volume, camera_name, hour_key, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 148: `def upsert_entry`

```elixir
def upsert_entry(%Config{} = config, camera_name, kind, entry, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - запись index/cache/job store, обрабатываемая функцией.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 171: `def delete_entries`

```elixir
def delete_entries(%Config{} = config, camera_name, entries, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 204: `def delete_hours`

```elixir
def delete_hours(%Volume{} = volume, camera_name, hour_keys, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_keys` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 238: `def delete_hour_summaries`

```elixir
def delete_hour_summaries(%Volume{} = volume, camera_name, summaries, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `summaries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 292: `def indexed_entries`

```elixir
def indexed_entries(%Config{} = config, camera_name, start_ms, end_ms, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 300: `def indexed_entries_with_meta`

```elixir
def indexed_entries_with_meta(%Config{} = config, camera_name, start_ms, end_ms, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 330: `def indexed_entries_for_volume`

```elixir
def indexed_entries_for_volume(%Volume{} = volume, camera_name, start_ms, end_ms, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 338: `def indexed_entries_for_volume_with_meta`

```elixir
def indexed_entries_for_volume_with_meta( %Volume{} = volume, camera_name, start_ms, end_ms, opts \\ [] )
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 356: `def expired_entries`

```elixir
def expired_entries(%Config{} = config, camera_name, cutoff_ms, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `cutoff_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 375: `def expired_hour_summaries`

```elixir
def expired_hour_summaries(%Config{} = config, camera_name, cutoff_ms, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `cutoff_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 402: `def expired_hour_summaries_for_volume`

```elixir
def expired_hour_summaries_for_volume(%Volume{} = volume, camera_name, cutoff_ms, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `cutoff_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 410: `def expired_hour_summaries_for_volume_with_meta`

```elixir
def expired_hour_summaries_for_volume_with_meta( %Volume{} = volume, camera_name, cutoff_ms, opts \\ [] )
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `cutoff_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 437: `defp upsert_built_hour`

```elixir
defp upsert_built_hour(acc, volume, camera_name, hour_key, hour_path, kind, writer_id, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `hour_path` - hour key/path или hour-level summary/delta.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `writer_id` - ключ или идентификатор записи/задачи/индекса.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 456: `defp refresh_hour_kind`

```elixir
defp refresh_hour_kind(volume, camera_name, hour_key, hour_path, kind, writer_id, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `hour_path` - hour key/path или hour-level summary/delta.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `writer_id` - ключ или идентификатор записи/задачи/индекса.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 475: `defp upsert_hour_summaries`

```elixir
defp upsert_hour_summaries(volume, camera_name, hour_key, summaries, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `summaries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 515: `defp index_entries`

```elixir
defp index_entries(volume, camera_name, index, start_ms, end_ms, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 530: `defp hour_entries`

```elixir
defp hour_entries(volume, camera_name, hour_summary, start_ms, end_ms, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_summary` - hour key/path или hour-level summary/delta.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 554: `defp entry_for_read`

```elixir
defp entry_for_read(volume, camera_name, :raw, entry, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `:raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - запись index/cache/job store, обрабатываемая функцией.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 570: `defp entry_for_read`

```elixir
defp entry_for_read(volume, camera_name, :chunk, entry, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `:chunk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - запись index/cache/job store, обрабатываемая функцией.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 589: `defp valid_read_file`

```elixir
defp valid_read_file?(full_path, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(full_path, opts) do` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 595: `defp hour_path_for_kind`

```elixir
defp hour_path_for_kind(volume, camera_name, hour_key, :chunk), do: timelapse_chunk_hour_path(volume, camera_name, hour_key)
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `:chunk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 598: `defp hour_path_for_kind`

```elixir
defp hour_path_for_kind(volume, camera_name, hour_key, _raw), do: ArchiveStorage.timelapse_hour_path(volume, camera_name, hour_key)
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `_raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 601: `defp timelapse_chunk_hour_path`

```elixir
defp timelapse_chunk_hour_path(volume, camera_name, hour_key) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.

### line 607: `defp timelapse_chunks_base`

```elixir
defp timelapse_chunks_base(volume, camera_name) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 614: `defp load_or_build_hour_index`

```elixir
defp load_or_build_hour_index(volume, camera_name, hour_key, hour_path, kind, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `hour_path` - hour key/path или hour-level summary/delta.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 643: `defp hour_intersects`

```elixir
defp hour_intersects?(_summary, nil, nil), do: true
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(_summary, nil, nil)` - summary block индекса или агрегированная статистика диапазонов.

### line 645: `defp hour_intersects`

```elixir
defp hour_intersects?(summary, start_ms, end_ms)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(summary, start_ms, end_ms)` - summary block индекса или агрегированная статистика диапазонов.

### line 653: `defp hour_intersects`

```elixir
defp hour_intersects?(_summary, _start_ms, _end_ms), do: false
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(_summary, _start_ms, _end_ms)` - summary block индекса или агрегированная статистика диапазонов.

### line 655: `defp hour_fully_expired`

```elixir
defp hour_fully_expired?(summary, cutoff_ms) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(summary, cutoff_ms) do` - summary block индекса или агрегированная статистика диапазонов.

### line 662: `defp entry_in_range`

```elixir
defp entry_in_range?(_entry, nil, nil), do: true
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `?(_entry, nil, nil)` - запись index/cache/job store, обрабатываемая функцией.

### line 664: `defp entry_in_range`

```elixir
defp entry_in_range?(entry, start_ms, end_ms)
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `?(entry, start_ms, end_ms)` - запись index/cache/job store, обрабатываемая функцией.

### line 673: `defp entry_in_range`

```elixir
defp entry_in_range?(_entry, _start_ms, _end_ms), do: false
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `?(_entry, _start_ms, _end_ms)` - запись index/cache/job store, обрабатываемая функцией.

### line 675: `defp entry_start_ms`

```elixir
defp entry_start_ms(entry), do:
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.

### line 679: `defp entry_end_ms`

```elixir
defp entry_end_ms(entry), do: Map.get(entry, :end_unix_ms) || entry_start_ms(entry)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.

### line 681: `defp put_camera_totals`

```elixir
defp put_camera_totals(index, hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hours` - hour key/path или hour-level summary/delta.

### line 694: `defp hour_totals`

```elixir
defp hour_totals(hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 707: `defp hours_from_unix_ms`

```elixir
defp hours_from_unix_ms(hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 716: `defp hours_to_unix_ms`

```elixir
defp hours_to_unix_ms(hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 725: `defp empty_index`

```elixir
defp empty_index(%Volume{id: volume_id}, camera_name, writer_id) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 740: `defp storage_volumes`

```elixir
defp storage_volumes(%Config{} = config, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 750: `defp online_volume_ids`

```elixir
defp online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 756: `defp online_volume_ids`

```elixir
defp online_volume_ids(_status_snapshot), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_status_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 758: `defp merge_loaded_indexes`

```elixir
defp merge_loaded_indexes(volume, camera_name, loaded_indexes) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `loaded_indexes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 785: `defp scan_complete`

```elixir
defp scan_complete?(%{scan_complete: true}), do: true
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(%{scan_complete: true})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 786: `defp scan_complete`

```elixir
defp scan_complete?(_index), do: false
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(_index)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 788: `defp index_paths`

```elixir
defp index_paths(camera_path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `camera_path` - имя камеры, camera summary или camera-level ключ.

### line 798: `defp timelapse_camera_index_term_path`

```elixir
defp timelapse_camera_index_term_path?(path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `?(path) do` - путь к index/artifact файлу или каталогу.

### line 805: `defp index_path_sort_key`

```elixir
defp index_path_sort_key(path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 812: `defp load_index_path`

```elixir
defp load_index_path(index_path, volume_id, camera_name, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `index_path` - путь к index/artifact файлу или каталогу.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 833: `defp validate`

```elixir
defp validate(%{camera: camera_name, hours: hours}, _volume_id, camera_name)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 837: `defp validate`

```elixir
defp validate(_index, _volume_id, _camera_name), do: :error
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume_id` - storage volume, volume id/root или volume-level key.
- `_camera_name` - имя камеры, camera summary или camera-level ключ.

### line 839: `defp writer_id`

```elixir
defp writer_id(%Volume{} = volume, opts) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 843: `defp timelapse_index_opts`

```elixir
defp timelapse_index_opts(volume, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 847: `defp filename_for_writer_id`

```elixir
defp filename_for_writer_id(writer_id), do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 850: `defp write_tmp_index`

```elixir
defp write_tmp_index(index_path, tmp_path, payload, opts) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `index_path` - путь к index/artifact файлу или каталогу.
- `tmp_path` - путь к index/artifact файлу или каталогу.
- `payload` - payload/index data, сериализуемые или записываемые на диск.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 862: `defp encode`

```elixir
defp encode(index, compression_level)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `compression_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 866: `defp encode`

```elixir
defp encode(index, _compression_level), do: :erlang.term_to_binary(index)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_compression_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 868: `defp decode`

```elixir
defp decode(body) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 877: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.
