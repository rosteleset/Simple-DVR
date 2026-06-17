# `SesameDvr.Storage.TimelapseHourIndex`

HourIndex-подобный индекс timelapse chunks по часам.

- Исходник: `lib/sesame_dvr/storage/timelapse_hour_index.ex`
- Функций/клауза: 68

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

HourIndex-подобный индекс timelapse chunks по часам. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 21: `def filename`

```elixir
def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 23: `def path`

```elixir
def path(hour_path, opts \\ []) when is_binary(hour_path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `hour_path` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 27: `def paths`

```elixir
def paths(hour_path) when is_binary(hour_path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `hour_path` - hour key/path или hour-level summary/delta.

### line 37: `def load`

```elixir
def load(hour_path, opts \\ []) when is_binary(hour_path) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `hour_path` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 53: `def save`

```elixir
def save(hour_path, index, opts \\ []) when is_binary(hour_path) and is_map(index) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `hour_path` - hour key/path или hour-level summary/delta.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 79: `def build`

```elixir
def build(%Volume{} = volume, camera_name, hour_key, hour_path, kind, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `hour_path` - hour key/path или hour-level summary/delta.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 108: `def rebuild`

```elixir
def rebuild(%Volume{} = volume, camera_name, hour_key, hour_path, kind, opts \\ []) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `hour_path` - hour key/path или hour-level summary/delta.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 113: `def upsert_entry`

```elixir
def upsert_entry(%Volume{} = volume, camera_name, hour_key, hour_path, kind, entry, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `hour_path` - hour key/path или hour-level summary/delta.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - запись index/cache/job store, обрабатываемая функцией.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 160: `def delete_entries`

```elixir
def delete_entries( %Volume{} = volume, camera_name, hour_key, hour_path, kind, entries, opts \\ [] )
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `hour_path` - hour key/path или hour-level summary/delta.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 226: `def summary`

```elixir
def summary(%Volume{root: root}, hour_path, index, writer_id) when is_map(index) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `hour_path` - hour key/path или hour-level summary/delta.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 242: `def entry_key`

```elixir
def entry_key(%{relative: relative}) when is_binary(relative), do: {:relative, relative}
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `def entry_key`

```elixir
def entry_key(%{filename: filename}) when is_binary(filename), do: {:filename, filename}
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 244: `def entry_key`

```elixir
def entry_key(%{"relative" => relative}) when is_binary(relative), do: {:relative, relative}
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 245: `def entry_key`

```elixir
def entry_key(%{"filename" => filename}) when is_binary(filename), do: {:filename, filename}
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 246: `def entry_key`

```elixir
def entry_key(filename) when is_binary(filename), do: {:filename, filename}
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `filename` - имя или путь файла индекса/artifact.

### line 247: `def entry_key`

```elixir
def entry_key(_entry), do: nil
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `_entry` - запись index/cache/job store, обрабатываемая функцией.

### line 249: `def relative_kind`

```elixir
def relative_kind(relative) when is_binary(relative) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 253: `defp build_raw_entries`

```elixir
defp build_raw_entries(%Volume{} = volume, camera_name, hour_path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_path` - hour key/path или hour-level summary/delta.

### line 260: `defp build_chunk_entries`

```elixir
defp build_chunk_entries(%Volume{} = volume, camera_name, hour_path, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_path` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 289: `defp raw_entry_from_filename`

```elixir
defp raw_entry_from_filename(%Volume{} = volume, camera_name, hour_path, filename) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_path` - hour key/path или hour-level summary/delta.
- `filename` - имя или путь файла индекса/artifact.

### line 324: `defp chunk_entry_from_index`

```elixir
defp chunk_entry_from_index(%Volume{} = volume, camera_name, hour_path, record, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_path` - hour key/path или hour-level summary/delta.
- `record` - запись index/cache/job store, обрабатываемая функцией.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 371: `defp chunk_entry_from_filename`

```elixir
defp chunk_entry_from_filename(%Volume{} = volume, camera_name, hour_path, filename) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_path` - hour key/path или hour-level summary/delta.
- `filename` - имя или путь файла индекса/artifact.

### line 408: `defp normalize_entry`

```elixir
defp normalize_entry(entry, %Volume{} = volume, camera_name, hour_path, kind) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.
- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_path` - hour key/path или hour-level summary/delta.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 462: `defp maybe_put_stat`

```elixir
defp maybe_put_stat(entry, nil), do: entry
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 464: `defp maybe_put_stat`

```elixir
defp maybe_put_stat(entry, stat) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.
- `stat` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 470: `defp atomize_entry`

```elixir
defp atomize_entry(entry) when is_map(entry) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.

### line 483: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 484: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{"unix_ms" => unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 485: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{"unixMs" => unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 486: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{slot_unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 487: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{start_unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 488: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{"startUnixMs" => unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 489: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 490: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(_entry), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_entry` - запись index/cache/job store, обрабатываемая функцией.

### line 492: `defp entry_unix`

```elixir
defp entry_unix(entry) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.

### line 499: `defp put_entries`

```elixir
defp put_entries(index, entries) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 510: `defp same_entry`

```elixir
defp same_entry?(left, right), do: entry_key(left) == entry_key(right)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(left, right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 512: `defp dedupe_entries`

```elixir
defp dedupe_entries(entries) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 518: `defp sort_entries`

```elixir
defp sort_entries(entries) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 525: `defp entries_bytes`

```elixir
defp entries_bytes(entries) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 534: `defp entries_from_unix_ms`

```elixir
defp entries_from_unix_ms(entries) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 541: `defp entries_to_unix_ms`

```elixir
defp entries_to_unix_ms(entries) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 545: `defp entry_start_ms`

```elixir
defp entry_start_ms(entry), do:
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.

### line 549: `defp entry_end_ms`

```elixir
defp entry_end_ms(entry), do: Map.get(entry, :end_unix_ms) || entry_start_ms(entry)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.

### line 551: `defp read_chunk_index`

```elixir
defp read_chunk_index(hour_path) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `hour_path` - hour key/path или hour-level summary/delta.

### line 573: `defp chunk_catalog_header`

```elixir
defp chunk_catalog_header?(%{"type" => @chunk_catalog_type}), do: true
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(%{"type"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 574: `defp chunk_catalog_header`

```elixir
defp chunk_catalog_header?(_record), do: false
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(_record)` - запись index/cache/job store, обрабатываемая функцией.

### line 576: `defp index_record_relative`

```elixir
defp index_record_relative(relative_prefix, record) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `relative_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `record` - запись index/cache/job store, обрабатываемая функцией.

### line 589: `defp chunk_relative_prefix`

```elixir
defp chunk_relative_prefix(%Volume{} = volume, camera_name, hour_path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_path` - hour key/path или hour-level summary/delta.

### line 594: `defp valid_index_file`

```elixir
defp valid_index_file?(full_path, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(full_path, opts) do` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 600: `defp integer_value`

```elixir
defp integer_value(map, key) when is_map(map) and is_binary(key) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 619: `defp numeric_value`

```elixir
defp numeric_value(map, key) when is_map(map) and is_binary(key) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 635: `defp byterange_value`

```elixir
defp byterange_value(map, key) when is_map(map) and is_binary(key) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 648: `defp chunk_last_slot_from_relative`

```elixir
defp chunk_last_slot_from_relative(relative) when is_binary(relative) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 661: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 668: `defp merge_loaded_indexes`

```elixir
defp merge_loaded_indexes(loaded_indexes) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `loaded_indexes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 685: `defp timelapse_index_term_path`

```elixir
defp timelapse_index_term_path?(path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `?(path) do` - путь к index/artifact файлу или каталогу.

### line 692: `defp index_path_sort_key`

```elixir
defp index_path_sort_key(path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 699: `defp load_index_path`

```elixir
defp load_index_path(index_path, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `index_path` - путь к index/artifact файлу или каталогу.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 720: `defp validate`

```elixir
defp validate(%{entries: entries}) when is_list(entries), do: :ok
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 721: `defp validate`

```elixir
defp validate(_index), do: :error
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 723: `defp opts_for_save`

```elixir
defp opts_for_save(writer_id, opts, volume) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `writer_id` - ключ или идентификатор записи/задачи/индекса.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `volume` - storage volume, volume id/root или volume-level key.

### line 731: `defp filename_for_writer_id`

```elixir
defp filename_for_writer_id(writer_id), do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 734: `defp write_tmp_index`

```elixir
defp write_tmp_index(index_dir, tmp_path, payload, opts) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `index_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tmp_path` - путь к index/artifact файлу или каталогу.
- `payload` - payload/index data, сериализуемые или записываемые на диск.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 744: `defp encode`

```elixir
defp encode(index, compression_level)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `compression_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 748: `defp encode`

```elixir
defp encode(index, _compression_level), do: :erlang.term_to_binary(index)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_compression_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 750: `defp decode`

```elixir
defp decode(body) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 759: `defp drop_nil_values`

```elixir
defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
