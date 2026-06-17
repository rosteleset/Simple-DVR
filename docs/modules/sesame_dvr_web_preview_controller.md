# `SesameDvr.Web.PreviewController`

Preview JPEG/MP4 endpoints.

- Исходник: `lib/sesame_dvr/web/preview_controller.ex`
- Функций/клауза: 113

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Preview JPEG/MP4 endpoints. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 27: `def show`

```elixir
def show(conn, camera_name, year, month, day, hour, minute, resource) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `year` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `minute` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 55: `def latest_jpeg`

```elixir
def latest_jpeg(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 71: `def timestamp_jpeg`

```elixir
def timestamp_jpeg(conn, camera_name, resource) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 85: `def latest`

```elixir
def latest(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 101: `defp latest_preview_path`

```elixir
defp latest_preview_path(%Config{preview_mp4_cache_enabled: false} = config, camera_name, :mp4) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `:mp4` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 105: `defp latest_preview_path`

```elixir
defp latest_preview_path(%Config{storage: %Config.Storage{}} = config, camera_name, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 117: `defp latest_preview_path`

```elixir
defp latest_preview_path(%Config{} = config, camera_name, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 125: `defp latest_preview_path_from_hot_index`

```elixir
defp latest_preview_path_from_hot_index(%Config{} = config, camera_name, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 138: `defp latest_preview_path_from_index`

```elixir
defp latest_preview_path_from_index(%Config{} = config, camera_name, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 151: `defp latest_preview_path_from_recent_index_entries`

```elixir
defp latest_preview_path_from_recent_index_entries(%Config{} = config, camera_name, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 176: `defp latest_preview_path_from_filesystem`

```elixir
defp latest_preview_path_from_filesystem(dvr_root, camera_name, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `dvr_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 191: `defp latest_preview_in_day`

```elixir
defp latest_preview_in_day(day_path, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `day_path` - путь к static asset, segment, playlist или export файлу.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 204: `defp latest_preview_in_dir`

```elixir
defp latest_preview_in_dir(preview_dir, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 214: `defp cached_preview_dir_entries`

```elixir
defp cached_preview_dir_entries(path) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `path` - путь к static asset, segment, playlist или export файлу.

### line 233: `defp entry_unix`

```elixir
defp entry_unix(%{unix: unix}) when is_integer(unix), do: unix
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 234: `defp entry_unix`

```elixir
defp entry_unix(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: div(unix_ms, 1_000)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 235: `defp entry_unix`

```elixir
defp entry_unix(_entry), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 237: `defp entry_sort_key`

```elixir
defp entry_sort_key(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 238: `defp entry_sort_key`

```elixir
defp entry_sort_key(%{unix: unix}) when is_integer(unix), do: unix * 1_000
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 239: `defp entry_sort_key`

```elixir
defp entry_sort_key(_entry), do: -1
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 241: `defp preview_parts_from_unix_safe`

```elixir
defp preview_parts_from_unix_safe(unix) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 258: `defp preview_unix_from_utc_parts`

```elixir
defp preview_unix_from_utc_parts(year, month, day, hour, minute, second) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `year` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `minute` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `second` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 268: `defp date_based_preview_path`

```elixir
defp date_based_preview_path( %Config{preview_mp4_cache_enabled: false}, camera_name, unix, _preview_parts, :mp4 ) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%Config{}` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_preview_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `:mp4` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 278: `defp date_based_preview_path`

```elixir
defp date_based_preview_path( %Config{storage: %Config.Storage{}} = config, camera_name, unix, preview_parts, format ) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 308: `defp date_based_preview_path`

```elixir
defp date_based_preview_path(%Config{} = config, camera_name, unix, preview_parts, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 329: `defp latest_segment_path`

```elixir
defp latest_segment_path(%Config{storage: %Config.Storage{}}, camera_name) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%Config{}` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.

### line 338: `defp latest_segment_path`

```elixir
defp latest_segment_path(_config, camera_name), do: latest_segment_path(camera_name)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.

### line 340: `defp latest_segment_path`

```elixir
defp latest_segment_path(camera_name) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.

### line 349: `defp nearest_segment_path`

```elixir
defp nearest_segment_path(camera_name, unix) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 369: `defp segment_path_from_entry`

```elixir
defp segment_path_from_entry(%{full_path: path}) when is_binary(path) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 373: `defp segment_path_from_entry`

```elixir
defp segment_path_from_entry(%{path: path}) when is_binary(path) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 377: `defp segment_path_from_entry`

```elixir
defp segment_path_from_entry(_entry), do: {:error, :preview_not_found}
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 379: `defp resolve_preview_path`

```elixir
defp resolve_preview_path(dvr_root, camera_name, preview_parts, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `dvr_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `preview_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 394: `defp exact_preview_path`

```elixir
defp exact_preview_path(preview_dir, minute_key, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `minute_key` - ключ или идентификатор session/job/cache записи.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 400: `defp fetch_camera_config`

```elixir
defp fetch_camera_config(camera_name) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.

### line 407: `defp parse_preview_resource`

```elixir
defp parse_preview_resource(resource) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 420: `defp parse_preview_second`

```elixir
defp parse_preview_second(second, format) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `second` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 427: `defp parse_timestamp_jpeg_resource`

```elixir
defp parse_timestamp_jpeg_resource(resource) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 440: `defp timestamp_jpeg_preview_path`

```elixir
defp timestamp_jpeg_preview_path(config, camera_name, unix) when is_integer(unix) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 444: `defp timestamp_preview_path`

```elixir
defp timestamp_preview_path(config, camera_name, unix, format)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 449: `defp do_timestamp_preview_path`

```elixir
defp do_timestamp_preview_path( %Config{storage: %Config.Storage{}} = config, camera_name, unix, format ) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 482: `defp do_timestamp_preview_path`

```elixir
defp do_timestamp_preview_path(config, camera_name, unix, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 507: `defp source_shard_preview_path_from_hour_indexes`

```elixir
defp source_shard_preview_path_from_hour_indexes( %Config{storage: %Config.Storage{}} = config, camera_name, unix, format )
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 542: `defp source_shard_preview_path_from_hour_indexes`

```elixir
defp source_shard_preview_path_from_hour_indexes(_config, _camera_name, _unix, _format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 546: `defp source_shard_preview_path_from_filesystem`

```elixir
defp source_shard_preview_path_from_filesystem( %Config{storage: %Config.Storage{}} = config, camera_name, unix, format )
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 575: `defp source_shard_preview_path_from_filesystem`

```elixir
defp source_shard_preview_path_from_filesystem(_config, _camera_name, _unix, _format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 579: `defp latest_source_shard_preview_path_from_hour_indexes`

```elixir
defp latest_source_shard_preview_path_from_hour_indexes( %Config{storage: %Config.Storage{}} = config, camera_name, format )
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 601: `defp latest_source_shard_preview_path_from_hour_indexes`

```elixir
defp latest_source_shard_preview_path_from_hour_indexes(_config, _camera_name, _format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 605: `defp latest_source_shard_preview_path_from_filesystem`

```elixir
defp latest_source_shard_preview_path_from_filesystem( %Config{storage: %Config.Storage{}} = config, camera_name, format )
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 627: `defp latest_source_shard_preview_path_from_filesystem`

```elixir
defp latest_source_shard_preview_path_from_filesystem(_config, _camera_name, _format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 631: `defp preview_path_from_entry`

```elixir
defp preview_path_from_entry(%Config{} = config, camera_name, entry, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 641: `defp preview_path_candidates_from_entry`

```elixir
defp preview_path_candidates_from_entry(%Config{} = config, camera_name, entry, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 648: `defp second_aligned_preview_entry`

```elixir
defp second_aligned_preview_entry(entry) when is_map(entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 655: `defp second_aligned_preview_entry`

```elixir
defp second_aligned_preview_entry(entry), do: entry
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 657: `defp timestamp_preview_path_from_index`

```elixir
defp timestamp_preview_path_from_index(%Config{} = config, camera_name, unix, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 677: `defp nearest_preview_path_from_filesystem`

```elixir
defp nearest_preview_path_from_filesystem(dvr_root, camera_name, unix, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `dvr_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 681: `defp fallback_preview_path_from_filesystem`

```elixir
defp fallback_preview_path_from_filesystem(dvr_root, camera_name, unix, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `dvr_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 693: `defp older_preview_candidate`

```elixir
defp older_preview_candidate(candidates, requested_unix) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `candidates` - ключ или идентификатор session/job/cache записи.
- `requested_unix` - HTTP/API payload или request body.

### line 699: `defp nearest_preview_path`

```elixir
defp nearest_preview_path(preview_dir, requested_minute_key, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `requested_minute_key` - HTTP/API payload или request body.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 722: `defp list_preview_candidates`

```elixir
defp list_preview_candidates(preview_dir, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 735: `defp preview_candidates_with_unix`

```elixir
defp preview_candidates_with_unix(camera_path, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_path` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 744: `defp preview_candidates_in_day_with_unix`

```elixir
defp preview_candidates_in_day_with_unix(day_path, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `day_path` - путь к static asset, segment, playlist или export файлу.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 761: `defp preview_minute_key_to_unix`

```elixir
defp preview_minute_key_to_unix(minute_key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `minute_key` - ключ или идентификатор session/job/cache записи.

### line 774: `defp preview_key_naive`

```elixir
defp preview_key_naive(date, time) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `date` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 788: `defp enabled_storage_volumes`

```elixir
defp enabled_storage_volumes(volumes) when is_list(volumes) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `volumes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 792: `defp enabled_storage_volumes`

```elixir
defp enabled_storage_volumes(_volumes), do: []
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_volumes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 794: `defp source_shard_indexed_preview_candidates_for_time`

```elixir
defp source_shard_indexed_preview_candidates_for_time( volume, camera_name, unix, window, format ) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 808: `defp source_shard_indexed_preview_candidates_for_hour`

```elixir
defp source_shard_indexed_preview_candidates_for_hour( volume, camera_name, hour_key, format ) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `hour_key` - ключ или идентификатор session/job/cache записи.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 825: `defp source_shard_indexed_preview_candidate`

```elixir
defp source_shard_indexed_preview_candidate(volume, camera_name, index, segment, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 839: `defp source_shard_indexed_segment_candidates_for_time`

```elixir
defp source_shard_indexed_segment_candidates_for_time( volume, camera_name, unix, window ) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 852: `defp source_shard_indexed_segment_candidates_for_hour`

```elixir
defp source_shard_indexed_segment_candidates_for_hour(volume, camera_name, hour_key) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `hour_key` - ключ или идентификатор session/job/cache записи.

### line 864: `defp source_shard_indexed_segment_candidate`

```elixir
defp source_shard_indexed_segment_candidate(volume, camera_name, index, segment) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 876: `defp source_shard_entry_from_segment`

```elixir
defp source_shard_entry_from_segment(volume, camera_name, index, filename, unix_ms, segment) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filename` - путь к static asset, segment, playlist или export файлу.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 890: `defp generate_source_shard_preview_from_hour_indexes`

```elixir
defp generate_source_shard_preview_from_hour_indexes( %Config{storage: %Config.Storage{}} = config, camera_name, unix, format )
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 918: `defp generate_source_shard_preview_from_hour_indexes`

```elixir
defp generate_source_shard_preview_from_hour_indexes(_config, _camera_name, _unix, _format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 922: `defp generate_preview_from_segment_index`

```elixir
defp generate_preview_from_segment_index(%Config{} = config, camera_name, unix, format)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 944: `defp generatable_preview_entry`

```elixir
defp generatable_preview_entry?(%{relative: relative, full_path: full_path})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%{relative: relative, full_path: full_path})` - путь к static asset, segment, playlist или export файлу.

### line 948: `defp generatable_preview_entry`

```elixir
defp generatable_preview_entry?(_entry), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_entry)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 950: `defp generate_preview_for_entry`

```elixir
defp generate_preview_for_entry(config, camera_name, entry, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 965: `defp segment_unix_ms`

```elixir
defp segment_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 966: `defp segment_unix_ms`

```elixir
defp segment_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 968: `defp segment_unix_ms`

```elixir
defp segment_unix_ms(%{filename: filename}) when is_binary(filename) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 978: `defp segment_unix_ms`

```elixir
defp segment_unix_ms(_segment), do: nil
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 980: `defp source_shard_hour_index`

```elixir
defp source_shard_hour_index(volume, camera_name, hour_key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `hour_key` - ключ или идентификатор session/job/cache записи.

### line 991: `defp latest_source_shard_indexed_preview_candidate`

```elixir
defp latest_source_shard_indexed_preview_candidate(volume, camera_name, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1008: `defp latest_source_shard_indexed_preview_candidate_in_hour`

```elixir
defp latest_source_shard_indexed_preview_candidate_in_hour( volume, camera_name, hour_key, format ) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `hour_key` - ключ или идентификатор session/job/cache записи.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1019: `defp source_shard_preview_candidates_for_time`

```elixir
defp source_shard_preview_candidates_for_time(volume, camera_name, unix, window, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1030: `defp source_shard_hour_keys`

```elixir
defp source_shard_hour_keys(unix, window) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1042: `defp source_shard_hour_key`

```elixir
defp source_shard_hour_key(unix) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1054: `defp latest_source_shard_preview_candidate`

```elixir
defp latest_source_shard_preview_candidate(volume, camera_name, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1069: `defp source_shard_latest_hour_keys`

```elixir
defp source_shard_latest_hour_keys(camera_path, limit)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_path` - имя камеры/stream или stream config.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1097: `defp source_shard_latest_hour_keys`

```elixir
defp source_shard_latest_hour_keys(_camera_path, _limit), do: []
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_camera_path` - имя камеры/stream или stream config.
- `_limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1099: `defp source_shard_latest_hour_keys_in_year`

```elixir
defp source_shard_latest_hour_keys_in_year(year_path, parts, remaining) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `year_path` - путь к static asset, segment, playlist или export файлу.
- `parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1120: `defp source_shard_latest_hour_keys_in_month`

```elixir
defp source_shard_latest_hour_keys_in_month(month_path, parts, remaining) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `month_path` - путь к static asset, segment, playlist или export файлу.
- `parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1141: `defp source_shard_latest_hour_keys_in_day`

```elixir
defp source_shard_latest_hour_keys_in_day(day_path, parts, remaining) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `day_path` - путь к static asset, segment, playlist или export файлу.
- `parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1160: `defp source_shard_hour_dir_name`

```elixir
defp source_shard_hour_dir_name?(<<a, b>>) when a in ?0..?9 and b in ?0..?9, do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(<<a, b>>)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1161: `defp source_shard_hour_dir_name`

```elixir
defp source_shard_hour_dir_name?(_name), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_name)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1163: `defp latest_source_shard_preview_candidate_in_dir`

```elixir
defp latest_source_shard_preview_candidate_in_dir(preview_dir, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1169: `defp source_shard_preview_candidates_in_dir`

```elixir
defp source_shard_preview_candidates_in_dir(preview_dir, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1188: `defp pad_int`

```elixir
defp pad_int(value, size) when is_integer(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1194: `defp content_type`

```elixir
defp content_type(:mp4), do: "video/mp4"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:mp4` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1195: `defp content_type`

```elixir
defp content_type(:jpg), do: "image/jpeg"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:jpg` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1197: `defp descending_ls`

```elixir
defp descending_ls(path) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `path` - путь к static asset, segment, playlist или export файлу.

### line 1203: `defp requested_minute`

```elixir
defp requested_minute(minute_key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `minute_key` - ключ или идентификатор session/job/cache записи.

### line 1209: `defp serve_preview`

```elixir
defp serve_preview(conn, preview_path, format) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `preview_path` - путь к static asset, segment, playlist или export файлу.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1220: `defp send_preview_file`

```elixir
defp send_preview_file(conn, preview_path, size) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `preview_path` - путь к static asset, segment, playlist или export файлу.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1238: `defp preview_range`

```elixir
defp preview_range(conn, size) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1248: `defp parse_range_header`

```elixir
defp parse_range_header("bytes=" <> spec, size) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `"bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1258: `defp parse_range_header`

```elixir
defp parse_range_header(_other, _size), do: :invalid
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1260: `defp build_range`

```elixir
defp build_range("", "", _size), do: :invalid
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1262: `defp build_range`

```elixir
defp build_range("", end_part, size) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_part` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1273: `defp build_range`

```elixir
defp build_range(start_part, "", size) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `start_part` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1283: `defp build_range`

```elixir
defp build_range(start_part, end_part, size) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `start_part` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_part` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
