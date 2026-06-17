# `SesameDvr.Web.LiveController`

HLS live playlist/segments для камеры.

- Исходник: `lib/sesame_dvr/web/live_controller.ex`
- Функций/клауза: 23

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

HLS live playlist/segments для камеры. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 22: `def show`

```elixir
def show(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 26: `def show`

```elixir
def show(conn, camera_name, resource) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 52: `def effective_live_window`

```elixir
def effective_live_window(%Config{} = config, %Camera{} = camera) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.

### line 60: `defp send_playlist`

```elixir
defp send_playlist(conn, config, camera, camera_name, resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `camera_name` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 81: `defp send_static_image_master_playlist`

```elixir
defp send_static_image_master_playlist(conn, camera_name, resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 97: `defp send_master_playlist`

```elixir
defp send_master_playlist(conn, camera_name, playlist) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `playlist` - HLS playlist/master playlist данные.

### line 104: `def send_media_playlist`

```elixir
def send_media_playlist(conn, config, camera, camera_name) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `camera_name` - имя камеры/stream или stream config.

### line 112: `defp send_indexed_media_playlist`

```elixir
defp send_indexed_media_playlist(conn, config, camera, camera_name) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `camera_name` - имя камеры/stream или stream config.

### line 125: `defp maybe_send_media_playlist_from_entries`

```elixir
defp maybe_send_media_playlist_from_entries(conn, config, camera, camera_name) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `camera_name` - имя камеры/stream или stream config.

### line 147: `defp send_static_image_media_playlist`

```elixir
defp send_static_image_media_playlist(conn, config, camera_name) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.

### line 184: `defp static_image_segment_lines`

```elixir
defp static_image_segment_lines( camera_name, first_sequence, media_sequence, duration_ms, duration_seconds, hls_session ) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `first_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `media_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `duration_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hls_session` - playback/client session identity или accounting запись.

### line 223: `defp maybe_put_hls_session_query`

```elixir
defp maybe_put_hls_session_query(query, session_id) when is_binary(session_id) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `session_id` - playback/client session identity или accounting запись.

### line 227: `defp maybe_put_hls_session_query`

```elixir
defp maybe_put_hls_session_query(query, _session_id), do: query
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_session_id` - playback/client session identity или accounting запись.

### line 229: `defp send_media_playlist_from_entries`

```elixir
defp send_media_playlist_from_entries(conn, config, _camera, camera_name) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `_camera` - имя камеры/stream или stream config.
- `camera_name` - имя камеры/stream или stream config.

### line 265: `defp live_hls_fallback_base_time_us`

```elixir
defp live_hls_fallback_base_time_us(media_sequence, segment_duration)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `media_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 274: `defp live_hls_fallback_base_time_us`

```elixir
defp live_hls_fallback_base_time_us(_media_sequence, _segment_duration), do: 0
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_media_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 276: `defp live_playlist_opts`

```elixir
defp live_playlist_opts(conn) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 283: `defp static_image_master_playlist`

```elixir
defp static_image_master_playlist?(conn, %Camera{} = camera, resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `?(conn, %Camera{}` - Plug.Conn request/response, который читает или изменяет controller.

### line 287: `defp static_image_live_only`

```elixir
defp static_image_live_only?(%Camera{} = camera) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `?(%Camera{}` - имя камеры/stream или stream config.

### line 291: `defp static_image_live_window`

```elixir
defp static_image_live_window(live_window) when is_integer(live_window) and live_window > 0 do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `live_window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 295: `defp static_image_live_window`

```elixir
defp static_image_live_window(_live_window), do: @static_image_live_window
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `_live_window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 297: `defp static_image_live_segment_duration_ms`

```elixir
defp static_image_live_segment_duration_ms(duration)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 305: `defp static_image_live_segment_duration_ms`

```elixir
defp static_image_live_segment_duration_ms(_duration), do: 4_000
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
