# `SesameDvr.Storage.LegacyGlobalCatalogMigration`

Миграция legacy global catalog в текущую per-volume иерархию индексов.

- Исходник: `lib/sesame_dvr/storage/legacy_global_catalog_migration.ex`
- Функций/клауза: 28

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Миграция legacy global catalog в текущую per-volume иерархию индексов. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 13: `def legacy_path`

```elixir
def legacy_path(%Volume{} = volume), do: GlobalCatalog.path(volume)
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.

### line 15: `def legacy_present`

```elixir
def legacy_present?(%Volume{} = volume), do: RawFileIO.regular?(legacy_path(volume))
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `?(%Volume{}` - storage volume, volume id/root или volume-level key.

### line 17: `def migrate_volume`

```elixir
def migrate_volume(%Volume{} = volume, opts \\ []) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 44: `defp write_camera_indexes`

```elixir
defp write_camera_indexes(%Volume{} = volume, cameras, opts) when is_map(cameras) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `cameras` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 64: `defp camera_index_from_legacy`

```elixir
defp camera_index_from_legacy(%Volume{id: volume_id}, camera_name, legacy_hours, writer_id) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `legacy_hours` - hour key/path или hour-level summary/delta.
- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 86: `defp normalize_legacy_hours`

```elixir
defp normalize_legacy_hours(legacy_hours, writer_id) when is_map(legacy_hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `legacy_hours` - hour key/path или hour-level summary/delta.
- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 100: `defp normalize_legacy_hours`

```elixir
defp normalize_legacy_hours(_legacy_hours, _writer_id), do: []
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_legacy_hours` - hour key/path или hour-level summary/delta.
- `_writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 102: `defp normalize_legacy_placement`

```elixir
defp normalize_legacy_placement(placement, hour_key, writer_id) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_key` - hour key/path или hour-level summary/delta.
- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 118: `defp archive_legacy_catalog`

```elixir
defp archive_legacy_catalog(legacy_path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `legacy_path` - путь к index/artifact файлу или каталогу.

### line 127: `defp next_archive_path`

```elixir
defp next_archive_path(legacy_path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `legacy_path` - путь к index/artifact файлу или каталогу.

### line 136: `defp do_next_archive_path`

```elixir
defp do_next_archive_path(path, 0) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 140: `defp do_next_archive_path`

```elixir
defp do_next_archive_path(path, attempt) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.
- `attempt` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 145: `defp volume_index_report`

```elixir
defp volume_index_report(%Volume{} = volume, _catalog, camera_indexes) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_indexes` - имя камеры, camera summary или camera-level ключ.

### line 166: `defp camera_hour_count`

```elixir
defp camera_hour_count(hours) when is_map(hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 173: `defp camera_segment_count`

```elixir
defp camera_segment_count(hours) when is_map(hours) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 182: `defp retention_pending_count`

```elixir
defp retention_pending_count(%{hours: hours}) when is_map(hours) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 189: `defp retention_pending_count`

```elixir
defp retention_pending_count(_index), do: 0
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 191: `defp hours_from_unix_ms`

```elixir
defp hours_from_unix_ms(hours), do: hours |> hour_values(:from_unix_ms) |> Enum.min(fn -> nil end)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 194: `defp hours_to_unix_ms`

```elixir
defp hours_to_unix_ms(hours), do: hours |> hour_values(:to_unix_ms) |> Enum.max(fn -> nil end)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 196: `defp hours_latest_segment_unix_ms`

```elixir
defp hours_latest_segment_unix_ms(hours) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.

### line 205: `defp hour_values`

```elixir
defp hour_values(hours, key) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 213: `defp placement_count`

```elixir
defp placement_count(%{segment_count: count}) when is_integer(count), do: count
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 214: `defp placement_count`

```elixir
defp placement_count(%{summary: %{count: count}}) when is_integer(count), do: count
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 215: `defp placement_count`

```elixir
defp placement_count(_placement), do: 0
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 217: `defp placement_latest_ms`

```elixir
defp placement_latest_ms(%{latest_segment_unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 220: `defp placement_latest_ms`

```elixir
defp placement_latest_ms(%{summary: %{to_unix_ms: unix_ms}}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 223: `defp placement_latest_ms`

```elixir
defp placement_latest_ms(_placement), do: 0
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 225: `defp drop_nil_values`

```elixir
defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
