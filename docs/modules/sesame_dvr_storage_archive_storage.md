# `SesameDvr.Storage.ArchiveStorage`

Преобразует storage config/volume/camera/hour в реальные пути archive, preview и timelapse.

- Исходник: `lib/sesame_dvr/storage/archive_storage.ex`
- Функций/клауза: 36

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Преобразует storage config/volume/camera/hour в реальные пути archive, preview и timelapse. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и её роль в storage pipeline.

## Функции

### line 12: `def volumes`

```elixir
def volumes(%Config{} = config), do: Config.storage_volumes(config)
```

**Роль.** возвращает configured storage volumes.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.

### line 14: `def ensure_base_dirs`

```elixir
def ensure_base_dirs(%Config{} = config, opts \\ []) do
```

**Роль.** создаёт базовые директории archive/timelapse для volumes.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 28: `def ensure_camera_dirs`

```elixir
def ensure_camera_dirs(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** создаёт camera-level директории на volumes.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `camera_name` - имя камеры или camera-level ключ.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 45: `def volume`

```elixir
def volume(%Config{} = config, volume_id) when is_binary(volume_id) do
```

**Роль.** ищет volume по id.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `volume_id` - storage volume, volume id или volume-related status/cursor.

### line 49: `def volume!`

```elixir
def volume!(%Config{} = config, volume_id) when is_binary(volume_id) do
```

**Роль.** ищет volume по id и падает при отсутствии.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `volume_id` - storage volume, volume id или volume-related status/cursor.

### line 56: `def writable_roots`

```elixir
def writable_roots(%Config{} = config, opts \\ []) do
```

**Роль.** возвращает writable roots для записи.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 71: `defp writable_roots_from_opts`

```elixir
defp writable_roots_from_opts(%Config{} = config, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 78: `defp writable_roots_for_config`

```elixir
defp writable_roots_for_config(%Config{} = config, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 86: `defp mkdir_p`

```elixir
defp mkdir_p(path) when is_binary(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 93: `def default_write_volume`

```elixir
def default_write_volume(%Config{} = config) do
```

**Роль.** выбирает default write volume.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.

### line 105: `def segments_root`

```elixir
def segments_root(%Volume{root: root}) when is_binary(root), do: Path.join(root, "segments")
```

**Роль.** строит root директории сегментов.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id или volume-related status/cursor.

### line 107: `def segments_root`

```elixir
def segments_root(%Config{} = config) do
```

**Роль.** строит root директории сегментов.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.

### line 113: `def timelapse_root`

```elixir
def timelapse_root(%Volume{root: root}) when is_binary(root), do: Path.join(root, "timelapse")
```

**Роль.** строит root директории timelapse.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id или volume-related status/cursor.

### line 115: `def ingest_archive_benchmark_root`

```elixir
def ingest_archive_benchmark_root(%Volume{root: root}) when is_binary(root) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id или volume-related status/cursor.

### line 119: `def ingest_archive_benchmark_tmp_path`

```elixir
def ingest_archive_benchmark_tmp_path( %Volume{} = volume, camera_name, hour_key, filename ) when is_binary(camera_name) and is_binary(hour_key) and is_binary(filename) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `filename` - аргумент функции; конкретный смысл задаётся pattern match/guard `filename`.

### line 133: `def cleanup_ingest_archive_benchmark_dirs`

```elixir
def cleanup_ingest_archive_benchmark_dirs(%Config{} = config) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.

### line 143: `defp cleanup_ingest_archive_benchmark_dir`

```elixir
defp cleanup_ingest_archive_benchmark_dir(%Volume{} = volume) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.

### line 152: `def camera_path`

```elixir
def camera_path(%Volume{} = volume, camera_name) when is_binary(camera_name) do
```

**Роль.** строит путь камеры на volume/root.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.

### line 156: `def camera_path`

```elixir
def camera_path(%Config{} = config, camera_name) when is_binary(camera_name) do
```

**Роль.** строит путь камеры на volume/root.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `camera_name` - имя камеры или camera-level ключ.

### line 162: `def timelapse_camera_path`

```elixir
def timelapse_camera_path(%Volume{} = volume, camera_name) when is_binary(camera_name) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.

### line 166: `def timelapse_hour_path`

```elixir
def timelapse_hour_path(%Volume{} = volume, camera_name, hour_key) when is_binary(camera_name) and is_binary(hour_key) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.

### line 173: `def hour_path`

```elixir
def hour_path(%Volume{} = volume, camera_name, hour_key) when is_binary(camera_name) and is_binary(hour_key) do
```

**Роль.** строит путь часа камеры.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.

### line 178: `def preview_dir_for_hour`

```elixir
def preview_dir_for_hour(hour_path) when is_binary(hour_path) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.

### line 182: `def preview_path_for_entry`

```elixir
def preview_path_for_entry(%Config{} = config, camera_name, entry, format) when is_binary(camera_name) and format in [:mp4, :jpg] do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `camera_name` - имя камеры или camera-level ключ.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `format` - аргумент функции; конкретный смысл задаётся pattern match/guard `format`.

### line 196: `def preview_path_for_entry`

```elixir
def preview_path_for_entry( %Volume{} = volume, camera_name, %{hour_key: hour_key} = entry, format ) when is_binary(camera_name) and format in [:mp4, :jpg] do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.
- `%{hour_key: hour_key}` - hour path/hour key или данные HourIndex.
- `format` - аргумент функции; конкретный смысл задаётся pattern match/guard `format`.

### line 211: `def preview_path_for_entry`

```elixir
def preview_path_for_entry(_volume, _camera_name, _entry, _format), do: nil
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.
- `format` - аргумент функции; конкретный смысл задаётся pattern match/guard `_format`.

### line 213: `def segment_path`

```elixir
def segment_path(%Volume{} = volume, camera_name, relative) when is_binary(camera_name) and is_binary(relative) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.
- `relative` - аргумент функции; конкретный смысл задаётся pattern match/guard `relative`.

### line 218: `def timelapse_path`

```elixir
def timelapse_path(%Volume{} = volume, camera_name, relative) when is_binary(camera_name) and is_binary(relative) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.
- `relative` - аргумент функции; конкретный смысл задаётся pattern match/guard `relative`.

### line 223: `def volume_media_url`

```elixir
def volume_media_url(%Volume{id: volume_id}, camera_name, relative) when is_binary(camera_name) and is_binary(relative) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `%Volume{id: volume_id}` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.
- `relative` - аргумент функции; конкретный смысл задаётся pattern match/guard `relative`.

### line 228: `def volume_timelapse_url`

```elixir
def volume_timelapse_url(%Volume{id: volume_id}, camera_name, relative) when is_binary(camera_name) and is_binary(relative) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `%Volume{id: volume_id}` - storage volume, volume id или volume-related status/cursor.
- `camera_name` - имя камеры или camera-level ключ.
- `relative` - аргумент функции; конкретный смысл задаётся pattern match/guard `relative`.

### line 233: `def safe_join`

```elixir
def safe_join(root, relative) when is_binary(root) and is_binary(relative) do
```

**Роль.** безопасно соединяет root и relative path.

**Параметры.**

- `root` - filesystem path/root, используемый для чтения или записи storage data.
- `relative` - аргумент функции; конкретный смысл задаётся pattern match/guard `relative`.

### line 244: `defp preview_filename`

```elixir
defp preview_filename(%{unix_ms: unix_ms}, format) when is_integer(unix_ms) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{unix_ms: unix_ms}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{unix_ms: unix_ms}`.
- `format` - аргумент функции; конкретный смысл задаётся pattern match/guard `format`.

### line 248: `defp preview_filename`

```elixir
defp preview_filename(%{unix: unix}, format) when is_integer(unix) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{unix: unix}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{unix: unix}`.
- `format` - аргумент функции; конкретный смысл задаётся pattern match/guard `format`.

### line 252: `defp preview_filename`

```elixir
defp preview_filename(_entry, _format), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.
- `format` - аргумент функции; конкретный смысл задаётся pattern match/guard `_format`.

### line 254: `defp source_shard_preview_entry?`

```elixir
defp source_shard_preview_entry?(%{volume_id: volume_id, hour_key: hour_key} = entry) when is_binary(volume_id) and is_binary(hour_key) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{volume_id: volume_id, hour_key: hour_key}` - storage volume, volume id или volume-related status/cursor.

### line 259: `defp source_shard_preview_entry?`

```elixir
defp source_shard_preview_entry?(_entry), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.
