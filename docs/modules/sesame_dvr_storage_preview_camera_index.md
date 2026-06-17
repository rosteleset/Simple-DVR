# `SesameDvr.Storage.PreviewCameraIndex`

Camera-level индекс preview artifacts и ranges.

- Исходник: `lib/sesame_dvr/storage/preview_camera_index.ex`
- Функций/клауза: 64

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Camera-level индекс preview artifacts и ranges. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 20: `def filename`

```elixir
def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 22: `def path`

```elixir
def path(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 28: `def paths`

```elixir
def paths(%Volume{} = volume, camera_name) when is_binary(camera_name) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 34: `def load`

```elixir
def load(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 51: `def save`

```elixir
def save(%Volume{} = volume, camera_name, index, opts \\ [])
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 81: `defp raw_io_opts`

```elixir
defp raw_io_opts(opts, volume) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `volume` - storage volume, volume id/root или volume-level key.

### line 87: `def build`

```elixir
def build(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 114: `def rebuild`

```elixir
def rebuild(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 119: `def refresh_hour`

```elixir
def refresh_hour(%Volume{} = volume, camera_name, hour_key, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 152: `def delete_hours`

```elixir
def delete_hours(%Volume{} = volume, camera_name, hour_keys, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_keys` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 186: `def upsert_preview`

```elixir
def upsert_preview(%Config{} = config, camera_name, entry, format, preview_path, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `entry` - запись index/cache/job store, обрабатываемая функцией.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_path` - путь к index/artifact файлу или каталогу.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 214: `def latest_preview_path`

```elixir
def latest_preview_path(%Config{} = config, camera_name, format, opts \\ [])
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 237: `def nearest_preview_path`

```elixir
def nearest_preview_path(%Config{} = config, camera_name, unix, format, opts \\ [])
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 270: `def fallback_preview_path`

```elixir
def fallback_preview_path(%Config{} = config, camera_name, unix, format, opts \\ [])
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 298: `defp latest_index_candidate`

```elixir
defp latest_index_candidate(volume, camera_name, index, format, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 320: `defp latest_summary_candidates`

```elixir
defp latest_summary_candidates(%{latest_by_format: latest_by_format} = index, format)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 346: `defp latest_summary_candidates`

```elixir
defp latest_summary_candidates(index, format) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 350: `defp preview_summary_candidate`

```elixir
defp preview_summary_candidate(%{unix_ms: unix_ms, path: path}, hour_summary)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_summary` - hour key/path или hour-level summary/delta.

### line 355: `defp preview_summary_candidate`

```elixir
defp preview_summary_candidate(_preview, _hour_summary), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_preview` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_hour_summary` - hour key/path или hour-level summary/delta.

### line 357: `defp format_map_get`

```elixir
defp format_map_get(map, format) when is_map(map) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 361: `defp format_map_get`

```elixir
defp format_map_get(_map, _format), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 363: `defp preview_full_path`

```elixir
defp preview_full_path(%Volume{root: root}, path) when is_binary(path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `path` - путь к index/artifact файлу или каталогу.

### line 370: `defp upsert_hour`

```elixir
defp upsert_hour(%Volume{} = volume, camera_name, hour_key, preview_dir, hour_index, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_index` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 391: `defp load_or_build_readonly`

```elixir
defp load_or_build_readonly(volume, camera_name, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 401: `defp maybe_build_readonly`

```elixir
defp maybe_build_readonly(volume, camera_name, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 418: `defp load_or_build_hour_preview_index`

```elixir
defp load_or_build_hour_preview_index(volume, camera_name, hour_key, preview_dir, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 446: `defp latest_hour_candidate`

```elixir
defp latest_hour_candidate(volume, camera_name, hour_summary, format, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_summary` - hour key/path или hour-level summary/delta.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 451: `defp hour_candidates`

```elixir
defp hour_candidates(volume, camera_name, hour_summary, format, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_summary` - hour key/path или hour-level summary/delta.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 475: `defp hour_intersects`

```elixir
defp hour_intersects?(hour_summary, requested_unix_ms, window_ms, format) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(hour_summary, requested_unix_ms, window_ms, format) do` - hour key/path или hour-level summary/delta.

### line 485: `defp hour_has_format`

```elixir
defp hour_has_format?(hour_summary, format) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(hour_summary, format) do` - hour key/path или hour-level summary/delta.

### line 492: `defp fallback_candidate`

```elixir
defp fallback_candidate(candidates, requested_unix_ms) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `candidates` - ключ или идентификатор записи/задачи/индекса.
- `requested_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 498: `defp hour_summary`

```elixir
defp hour_summary(%Volume{root: root}, preview_dir, hour_index, writer_id) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_index` - hour key/path или hour-level summary/delta.
- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 513: `defp preview_dir`

```elixir
defp preview_dir(%Volume{root: root}, %{preview_dir: preview_dir}) when is_binary(preview_dir), do: Path.join(root, preview_dir)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 516: `defp preview_dir`

```elixir
defp preview_dir(_volume, _hour_summary), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level key.
- `_hour_summary` - hour key/path или hour-level summary/delta.

### line 518: `defp put_camera_totals`

```elixir
defp put_camera_totals(index, hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hours` - hour key/path или hour-level summary/delta.

### line 531: `defp empty_index`

```elixir
defp empty_index(%Volume{id: volume_id}, camera_name, writer_id) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 544: `defp storage_volumes`

```elixir
defp storage_volumes(%Config{} = config, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 554: `defp online_volume_ids`

```elixir
defp online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 560: `defp online_volume_ids`

```elixir
defp online_volume_ids(_status_snapshot), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_status_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 562: `defp hour_totals`

```elixir
defp hour_totals(hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 573: `defp preview_counts_total`

```elixir
defp preview_counts_total(counts) when is_map(counts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `counts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 577: `defp hours_from_unix_ms`

```elixir
defp hours_from_unix_ms(hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 586: `defp hours_to_unix_ms`

```elixir
defp hours_to_unix_ms(hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 595: `defp hours_latest_by_format`

```elixir
defp hours_latest_by_format(hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 613: `defp merge_loaded_indexes`

```elixir
defp merge_loaded_indexes(volume, camera_name, loaded_indexes, _opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `loaded_indexes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 642: `defp index_paths`

```elixir
defp index_paths(camera_path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `camera_path` - имя камеры, camera summary или camera-level ключ.

### line 652: `defp preview_camera_index_term_path`

```elixir
defp preview_camera_index_term_path?(path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `?(path) do` - путь к index/artifact файлу или каталогу.

### line 659: `defp index_path_sort_key`

```elixir
defp index_path_sort_key(path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 666: `defp load_index_path`

```elixir
defp load_index_path(index_path, volume_id, camera_name, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `index_path` - путь к index/artifact файлу или каталогу.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 687: `defp validate`

```elixir
defp validate(%{camera: camera_name, hours: hours}, _volume_id, camera_name)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 691: `defp validate`

```elixir
defp validate(_index, _volume_id, _camera_name), do: :error
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume_id` - storage volume, volume id/root или volume-level key.
- `_camera_name` - имя камеры, camera summary или camera-level ключ.

### line 693: `defp writer_id`

```elixir
defp writer_id(%Volume{} = volume, opts) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 697: `defp preview_index_opts`

```elixir
defp preview_index_opts(volume, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 701: `defp filename_for_writer_id`

```elixir
defp filename_for_writer_id(writer_id), do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 704: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 705: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 706: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(_entry), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_entry` - запись index/cache/job store, обрабатываемая функцией.

### line 708: `defp encode`

```elixir
defp encode(index, compression_level)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `compression_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 712: `defp encode`

```elixir
defp encode(index, _compression_level), do: :erlang.term_to_binary(index)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_compression_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 714: `defp write_tmp_index`

```elixir
defp write_tmp_index(index_path, tmp_path, payload, opts) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `index_path` - путь к index/artifact файлу или каталогу.
- `tmp_path` - путь к index/artifact файлу или каталогу.
- `payload` - payload/index data, сериализуемые или записываемые на диск.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 726: `defp write_tmp_index_assuming_dir`

```elixir
defp write_tmp_index_assuming_dir(index_dir, tmp_path, payload, opts) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `index_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tmp_path` - путь к index/artifact файлу или каталогу.
- `payload` - payload/index data, сериализуемые или записываемые на диск.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 741: `defp decode`

```elixir
defp decode(body) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 750: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 757: `defp drop_nil_values`

```elixir
defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
