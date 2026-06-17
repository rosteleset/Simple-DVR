# `SesameDvr.Web.ArchiveController`

HLS archive/event/motion playlists, segment proxy и MP4 export.

- Исходник: `lib/sesame_dvr/web/archive_controller.ex`
- Функций/клауза: 142

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

HLS archive/event/motion playlists, segment proxy и MP4 export. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 46: `def playlist_from_query`

```elixir
def playlist_from_query(conn, camera_name, params) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 59: `def motion_playlist_from_query`

```elixir
def motion_playlist_from_query(conn, camera_name, params) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 73: `def timelapse_playlist_from_query`

```elixir
def timelapse_playlist_from_query(conn, camera_name, params) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 93: `def motion_map_from_query`

```elixir
def motion_map_from_query(conn, camera_name, params) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 107: `def motion_segment`

```elixir
def motion_segment(conn, camera_name, relative_parts) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `relative_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 134: `def archive_segment`

```elixir
def archive_segment(conn, camera_name, relative_parts) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `relative_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 161: `def playlist_from_resource`

```elixir
def playlist_from_resource(conn, camera_name, resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 177: `def export_mp4`

```elixir
def export_mp4(conn, camera_name, resource) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 186: `defp parse_mp4_export_resource`

```elixir
defp parse_mp4_export_resource(resource) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 199: `defp parse_mp4_export_match`

```elixir
defp parse_mp4_export_match(kind, [from, duration]) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `[from, duration]` - временной диапазон playback/status запроса.

### line 206: `defp playlist`

```elixir
defp playlist(conn, camera_name, start_unix, end_unix, resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 232: `defp motion_archive_playlist`

```elixir
defp motion_archive_playlist(conn, camera_name, start_unix, request) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - HTTP/API payload или request body.

### line 261: `defp timelapse_playlist`

```elixir
defp timelapse_playlist(conn, camera_name, start_unix, end_unix) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 290: `defp timelapse_playlist`

```elixir
defp timelapse_playlist(conn, camera_name) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 318: `defp motion_archive_map`

```elixir
defp motion_archive_map(conn, camera_name, start_unix, request) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - HTTP/API payload или request body.

### line 347: `defp send_playlist`

```elixir
defp send_playlist(conn, config, camera, camera_name, start_unix, end_unix, resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 362: `defp send_master_playlist`

```elixir
defp send_master_playlist(conn, camera_name, playlist, request) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `playlist` - HLS playlist/master playlist данные.
- `request` - HTTP/API payload или request body.

### line 368: `defp send_media_playlist`

```elixir
defp send_media_playlist(conn, config, camera_name, start_unix, request) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - HTTP/API payload или request body.

### line 397: `defp send_media_playlist_from_segment_index`

```elixir
defp send_media_playlist_from_segment_index( conn, config, camera_name, start_unix, end_unix, request ) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - HTTP/API payload или request body.

### line 432: `defp maybe_send_media_playlist_from_entries`

```elixir
defp maybe_send_media_playlist_from_entries( conn, config, camera_name, start_unix, end_unix, request ) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - HTTP/API payload или request body.

### line 464: `defp send_media_playlist_from_entries`

```elixir
defp send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix, request) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - HTTP/API payload или request body.

### line 484: `defp build_media_playlist_from_catalog`

```elixir
defp build_media_playlist_from_catalog( %Config{storage: %Config.Storage{}} = config, camera_name, start_unix, end_unix, mode ) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 528: `defp build_media_playlist_from_catalog`

```elixir
defp build_media_playlist_from_catalog(_config, _camera_name, _start_unix, _end_unix, _mode), do: :unavailable
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 531: `defp build_motion_archive_playlist`

```elixir
defp build_motion_archive_playlist(config, camera_name, start_unix, request)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - HTTP/API payload или request body.

### line 545: `defp build_motion_archive_playlist`

```elixir
defp build_motion_archive_playlist(_config, _camera_name, _start_unix, _request), do: {:error, "archive_playlist_invalid_range"}
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_request` - HTTP/API payload или request body.

### line 548: `defp build_motion_archive_map`

```elixir
defp build_motion_archive_map(config, camera_name, start_unix, request)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - HTTP/API payload или request body.

### line 556: `defp build_motion_archive_map`

```elixir
defp build_motion_archive_map(_config, _camera_name, _start_unix, _request), do: {:error, "archive_playlist_invalid_range"}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_request` - HTTP/API payload или request body.

### line 559: `defp build_motion_archive_payload`

```elixir
defp build_motion_archive_payload(config, camera_name, start_unix, request) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - HTTP/API payload или request body.

### line 592: `defp motion_archive_windows`

```elixir
defp motion_archive_windows(camera_name, start_unix, end_unix) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 631: `defp limit_motion_archive_windows`

```elixir
defp limit_motion_archive_windows(windows, nil), do: windows
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `windows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 632: `defp limit_motion_archive_windows`

```elixir
defp limit_motion_archive_windows([], _media_window), do: []
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_media_window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 634: `defp limit_motion_archive_windows`

```elixir
defp limit_motion_archive_windows(windows, media_window)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `windows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `media_window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 659: `defp limit_motion_archive_windows`

```elixir
defp limit_motion_archive_windows(windows, _media_window), do: windows
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `windows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_media_window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 661: `defp motion_archive_payload_to`

```elixir
defp motion_archive_payload_to(_start_unix, end_unix, _windows, _mapping, %{ motion_media_window: nil }), do: end_unix
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_windows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_mapping` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 666: `defp motion_archive_payload_to`

```elixir
defp motion_archive_payload_to(start_unix, _end_unix, windows, mapping, _request) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `windows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `mapping` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_request` - HTTP/API payload или request body.

### line 676: `defp merge_motion_windows`

```elixir
defp merge_motion_windows(windows) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `windows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 693: `defp motion_archive_entries`

```elixir
defp motion_archive_entries(_config, _camera_name, [], _start_unix, _end_unix), do: {:ok, []}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 695: `defp motion_archive_entries`

```elixir
defp motion_archive_entries(config, camera_name, windows, start_unix, end_unix) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `windows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 711: `defp dedupe_motion_playlist_entries`

```elixir
defp dedupe_motion_playlist_entries(entries) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 715: `defp motion_hls_playlist_entries`

```elixir
defp motion_hls_playlist_entries(entries) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 720: `defp motion_playlist_entry_key`

```elixir
defp motion_playlist_entry_key(entry) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 727: `defp put_motion_program_date_times`

```elixir
defp put_motion_program_date_times(entries) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 736: `defp motion_program_date_time`

```elixir
defp motion_program_date_time(%{unix_ms: unix_ms}) when is_integer(unix_ms) and unix_ms >= 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 742: `defp motion_program_date_time`

```elixir
defp motion_program_date_time(%{unix: unix}) when is_number(unix) and unix >= 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 749: `defp motion_program_date_time`

```elixir
defp motion_program_date_time(_entry), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 751: `defp put_archive_segment_proxy_uris`

```elixir
defp put_archive_segment_proxy_uris(entries, camera_name, segment_duration) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 755: `defp put_motion_segment_proxy_uris`

```elixir
defp put_motion_segment_proxy_uris(entries, camera_name, segment_duration) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 759: `defp put_rewritten_segment_proxy_uris`

```elixir
defp put_rewritten_segment_proxy_uris(entries, camera_name, segment_duration, proxy_kind) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `proxy_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 790: `defp rewritten_segment_proxy_entry`

```elixir
defp rewritten_segment_proxy_entry?(entry) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `?(entry) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 794: `defp rewritten_segment_proxy_uri`

```elixir
defp rewritten_segment_proxy_uri(camera_name, proxy_kind, entry, media_from, fragment_sequence) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `proxy_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `media_from` - временной диапазон playback/status запроса.
- `fragment_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 821: `defp motion_segment_base_us`

```elixir
defp motion_segment_base_us(media_from) when is_number(media_from) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `media_from` - временной диапазон playback/status запроса.

### line 827: `defp motion_segment_base_us`

```elixir
defp motion_segment_base_us(_media_from), do: 0
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_media_from` - временной диапазон playback/status запроса.

### line 829: `defp motion_segment_hls_relative`

```elixir
defp motion_segment_hls_relative(relative) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 837: `defp encode_motion_path_segment`

```elixir
defp encode_motion_path_segment(segment), do: URI.encode(segment, &URI.char_unreserved?/1)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 839: `defp maybe_append_motion_volume_query`

```elixir
defp maybe_append_motion_volume_query(query, volume_id)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_id` - ключ или идентификатор session/job/cache записи.

### line 844: `defp maybe_append_motion_volume_query`

```elixir
defp maybe_append_motion_volume_query(query, _volume_id), do: query
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume_id` - ключ или идентификатор session/job/cache записи.

### line 846: `defp put_motion_init_proxy_uri`

```elixir
defp put_motion_init_proxy_uri(%{init_uri: init_uri} = entry, proxy_uri)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `proxy_uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 851: `defp put_motion_init_proxy_uri`

```elixir
defp put_motion_init_proxy_uri(%{init_byterange: init_byterange} = entry, proxy_uri)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `proxy_uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 856: `defp put_motion_init_proxy_uri`

```elixir
defp put_motion_init_proxy_uri(entry, _proxy_uri), do: entry
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_proxy_uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 858: `defp entry_fragment_count`

```elixir
defp entry_fragment_count(%{fragment_count: fragment_count})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 862: `defp entry_fragment_count`

```elixir
defp entry_fragment_count(_entry), do: 1
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 864: `defp archive_entries_in_range`

```elixir
defp archive_entries_in_range( %Config{storage: %Config.Storage{}} = config, camera_name, start_unix, end_unix ) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 894: `defp archive_entries_in_range`

```elixir
defp archive_entries_in_range(_config, camera_name, start_unix, end_unix) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 898: `defp segment_overlaps_windows`

```elixir
defp segment_overlaps_windows?(entry, segment_duration, windows) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `?(entry, segment_duration, windows) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 909: `defp build_motion_playlist`

```elixir
defp build_motion_playlist([], :event, segment_duration) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `:event` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 922: `defp build_motion_playlist`

```elixir
defp build_motion_playlist([], _mode, segment_duration) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 935: `defp build_motion_playlist`

```elixir
defp build_motion_playlist(playlist_entries, mode, segment_duration) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `playlist_entries` - HLS playlist/master playlist данные.
- `mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 939: `defp motion_archive_mapping`

```elixir
defp motion_archive_mapping(playlist_entries, segment_duration) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `playlist_entries` - HLS playlist/master playlist данные.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 964: `defp motion_media_duration`

```elixir
defp motion_media_duration([]), do: 0
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 966: `defp motion_media_duration`

```elixir
defp motion_media_duration(mapping) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `mapping` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 972: `defp entry_duration`

```elixir
defp entry_duration(%{duration: duration}, _segment_duration)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 976: `defp entry_duration`

```elixir
defp entry_duration(_entry, segment_duration)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 980: `defp entry_duration`

```elixir
defp entry_duration(_entry, _segment_duration), do: 1
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 982: `defp target_duration`

```elixir
defp target_duration(segment_duration)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 992: `defp target_duration`

```elixir
defp target_duration(_segment_duration), do: 1
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 994: `defp numeric_value`

```elixir
defp numeric_value(value) when is_integer(value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 995: `defp numeric_value`

```elixir
defp numeric_value(value) when is_float(value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 996: `defp numeric_value`

```elixir
defp numeric_value(_value), do: 0
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 998: `defp map_numeric_value`

```elixir
defp map_numeric_value(nil, _key), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.

### line 1000: `defp map_numeric_value`

```elixir
defp map_numeric_value(map, key) when is_map(map) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.

### line 1007: `defp map_numeric_value`

```elixir
defp map_numeric_value(_value, _key), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.

### line 1009: `defp round_media_time`

```elixir
defp round_media_time(value) when is_number(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1013: `defp parse_archive_end`

```elixir
defp parse_archive_end(params, start_unix) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `params` - HTTP request params или route params.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1027: `defp archive_playlist_request`

```elixir
defp archive_playlist_request(params, start_unix, requested_end_unix) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `params` - HTTP request params или route params.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `requested_end_unix` - HTTP/API payload или request body.

### line 1052: `defp motion_archive_media_window`

```elixir
defp motion_archive_media_window(params) when is_map(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 1076: `defp motion_archive_media_window`

```elixir
defp motion_archive_media_window(_params), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_params` - HTTP request params или route params.

### line 1078: `defp motion_archive_media_window_value`

```elixir
defp motion_archive_media_window_value(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 1085: `defp archive_request_cap_end`

```elixir
defp archive_request_cap_end(params, start_unix, requested_end_unix) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `requested_end_unix` - HTTP/API payload или request body.

### line 1096: `defp archive_sliding_request`

```elixir
defp archive_sliding_request?(params) when is_map(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(params)` - HTTP request params или route params.

### line 1100: `defp archive_sliding_request`

```elixir
defp archive_sliding_request?(_params), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_params)` - HTTP request params или route params.

### line 1102: `defp archive_sliding_end_unix`

```elixir
defp archive_sliding_end_unix(params, start_unix, requested_end_unix) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `requested_end_unix` - HTTP/API payload или request body.

### line 1129: `defp archive_dynamic_window_seconds`

```elixir
defp archive_dynamic_window_seconds(params, window) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
- `window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1149: `defp parse_optional_request_time`

```elixir
defp parse_optional_request_time(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1156: `defp parse_optional_request_time`

```elixir
defp parse_optional_request_time(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1158: `defp truthy`

```elixir
defp truthy?(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1163: `defp truthy`

```elixir
defp truthy?(true), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(true)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1164: `defp truthy`

```elixir
defp truthy?(_value), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1166: `defp bounded_integer`

```elixir
defp bounded_integer(value, default, min_value, max_value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1177: `defp integer_value`

```elixir
defp integer_value(value) when is_integer(value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1179: `defp integer_value`

```elixir
defp integer_value(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1186: `defp integer_value`

```elixir
defp integer_value(_value), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1188: `defp bounded_float`

```elixir
defp bounded_float(value, default, min_value, max_value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1209: `defp ensure_fast_playlist_metadata`

```elixir
defp ensure_fast_playlist_metadata(entries) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1217: `defp missing_self_initializing_metadata`

```elixir
defp missing_self_initializing_metadata?(entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(entry) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1223: `defp catalog_reader_opts`

```elixir
defp catalog_reader_opts do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.

### line 1240: `defp safe_segment_index_archive_playlist`

```elixir
defp safe_segment_index_archive_playlist(camera_name, start_unix, end_unix, mode) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1247: `defp safe_segment_index_entries_in_range`

```elixir
defp safe_segment_index_entries_in_range(camera_name, start_unix, end_unix) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `start_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1254: `defp send_archive_playlist_error`

```elixir
defp send_archive_playlist_error(conn, "archive_playlist_missing_fmp4_byte_ranges") do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `"archive_playlist_missing_fmp4_byte_ranges"` - временной диапазон playback/status запроса.

### line 1262: `defp send_archive_playlist_error`

```elixir
defp send_archive_playlist_error(conn, "archive_playlist_catalog_unavailable") do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `"archive_playlist_catalog_unavailable"` - HLS playlist/master playlist данные.

### line 1266: `defp send_archive_playlist_error`

```elixir
defp send_archive_playlist_error(conn, "archive_playlist_segment_index_" <> _reason) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `"archive_playlist_segment_index_" <> _reason` - HLS playlist/master playlist данные.

### line 1270: `defp send_archive_playlist_error`

```elixir
defp send_archive_playlist_error(conn, reason) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1274: `defp fetch_motion_segment_camera`

```elixir
defp fetch_motion_segment_camera(camera_name) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.

### line 1278: `defp motion_segment_path`

```elixir
defp motion_segment_path(config, camera_name, relative_parts, query_params)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `relative_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query_params` - HTTP request params или route params.

### line 1289: `defp motion_segment_path`

```elixir
defp motion_segment_path(_config, _camera_name, _relative_parts, _query_params), do: {:error, :invalid_path}
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_relative_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_query_params` - HTTP request params или route params.

### line 1292: `defp motion_segment_relative`

```elixir
defp motion_segment_relative([]), do: {:error, :invalid_path}
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1294: `defp motion_segment_relative`

```elixir
defp motion_segment_relative(relative_parts) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `relative_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1307: `defp resolve_motion_segment_path`

```elixir
defp resolve_motion_segment_path(config, camera_name, relative, %{"volume" => volume_id})
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1321: `defp resolve_motion_segment_path`

```elixir
defp resolve_motion_segment_path(config, camera_name, relative, _query_params) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_query_params` - HTTP request params или route params.

### line 1330: `defp send_motion_segment_response`

```elixir
defp send_motion_segment_response(conn, full_path, relative) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1342: `defp send_motion_proxy_init_file`

```elixir
defp send_motion_proxy_init_file(conn, full_path) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.

### line 1356: `defp send_rewritten_motion_media_file`

```elixir
defp send_rewritten_motion_media_file(conn, full_path, relative, size) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1379: `defp send_rewritten_motion_media_range`

```elixir
defp send_rewritten_motion_media_range( conn, full_path, relative, offset, length, content_range, status ) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `length` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `content_range` - временной диапазон playback/status запроса.
- `status` - status/metrics данные для API или Dashboard.

### line 1404: `defp rewrite_motion_media_chunk`

```elixir
defp rewrite_motion_media_chunk(conn, data, chunk, relative) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `chunk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1420: `defp maybe_put_motion_sequence_number`

```elixir
defp maybe_put_motion_sequence_number(opts, %{"frag_seq" => value}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1430: `defp maybe_put_motion_sequence_number`

```elixir
defp maybe_put_motion_sequence_number(opts, _query_params), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_query_params` - HTTP request params или route params.

### line 1432: `defp maybe_put_motion_track_timescales`

```elixir
defp maybe_put_motion_track_timescales(opts, track_timescales)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `track_timescales` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1437: `defp maybe_put_motion_track_timescales`

```elixir
defp maybe_put_motion_track_timescales(opts, _track_timescales), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_track_timescales` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1439: `defp maybe_put_motion_base_decode_time`

```elixir
defp maybe_put_motion_base_decode_time(opts, _relative, timescale, %{"base_us" => value})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timescale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1452: `defp maybe_put_motion_base_decode_time`

```elixir
defp maybe_put_motion_base_decode_time(opts, relative, timescale, _query_params)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timescale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_query_params` - HTTP request params или route params.

### line 1471: `defp maybe_put_motion_base_decode_time`

```elixir
defp maybe_put_motion_base_decode_time(opts, _relative, _timescale, _query_params), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_timescale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_query_params` - HTTP request params или route params.

### line 1473: `defp motion_hls_init_request`

```elixir
defp motion_hls_init_request?(conn) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 1477: `defp put_motion_mp4_content_headers`

```elixir
defp put_motion_mp4_content_headers(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 1483: `defp maybe_put_motion_content_range`

```elixir
defp maybe_put_motion_content_range(conn, nil), do: conn
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1485: `defp maybe_put_motion_content_range`

```elixir
defp maybe_put_motion_content_range(conn, content_range), do: put_resp_header(conn, "content-range", content_range)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `content_range` - временной диапазон playback/status запроса.

### line 1488: `defp do_export_mp4`

```elixir
defp do_export_mp4(conn, camera_name, from, duration, kind) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `from` - временной диапазон playback/status запроса.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1505: `defp ensure_mp4_export_source`

```elixir
defp ensure_mp4_export_source(:timelapse, camera) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:timelapse` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - имя камеры/stream или stream config.

### line 1509: `defp ensure_mp4_export_source`

```elixir
defp ensure_mp4_export_source(_kind, _camera), do: :ok
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera` - имя камеры/stream или stream config.

### line 1511: `defp send_mp4_export`

```elixir
defp send_mp4_export(conn, camera_name, from, duration, kind) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `from` - временной диапазон playback/status запроса.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1548: `defp create_mp4_export`

```elixir
defp create_mp4_export(:timelapse, camera_name, from, duration, query_string) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:timelapse` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `from` - временной диапазон playback/status запроса.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query_string` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1558: `defp create_mp4_export`

```elixir
defp create_mp4_export(_kind, camera_name, from, duration, query_string) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `from` - временной диапазон playback/status запроса.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query_string` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1568: `defp mp4_export_filename`

```elixir
defp mp4_export_filename(:timelapse, camera_name, from, duration), do: "#{camera_name}-timelapse-#{from}-#{duration}.mp4"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:timelapse` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `from` - временной диапазон playback/status запроса.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1571: `defp mp4_export_filename`

```elixir
defp mp4_export_filename(_kind, camera_name, from, duration), do: "#{camera_name}-#{from}-#{duration}.mp4"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `from` - временной диапазон playback/status запроса.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
