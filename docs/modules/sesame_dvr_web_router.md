# `SesameDvr.Web.Router`

Основной HTTP router: admin, management API, playback, WHEP, static/player routes.

- Исходник: `lib/sesame_dvr/web/router.ex`
- Функций/клауза: 75

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Основной HTTP router: admin, management API, playback, WHEP, static/player routes. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 811: `defp inside_root`

```elixir
defp inside_root?(full_path, expanded_root) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(full_path, expanded_root) do` - путь к static asset, segment, playlist или export файлу.

### line 815: `defp ingest_request`

```elixir
defp ingest_request?([first_part | _rest]), do: first_part == "_ingest"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?([first_part | _rest])` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 816: `defp ingest_request`

```elixir
defp ingest_request?(_path_parts), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_path_parts)` - путь к static asset, segment, playlist или export файлу.

### line 818: `defp send_dvr_file`

```elixir
defp send_dvr_file(conn, full_path, path_parts) when is_binary(full_path) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.
- `path_parts` - путь к static asset, segment, playlist или export файлу.

### line 835: `defp send_dvr_file`

```elixir
defp send_dvr_file(conn, _full_path, _path_parts), do: send_resp(conn, 404, "Not found")
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_full_path` - путь к static asset, segment, playlist или export файлу.
- `_path_parts` - путь к static asset, segment, playlist или export файлу.

### line 837: `defp send_dvr_media_file`

```elixir
defp send_dvr_media_file(conn, full_path, size, path_parts) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path_parts` - путь к static asset, segment, playlist или export файлу.

### line 856: `defp send_hls_init_file`

```elixir
defp send_hls_init_file(conn, full_path) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.

### line 870: `defp hls_init_request`

```elixir
defp hls_init_request?(conn) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 874: `defp dvr_hls_timeline_rewrite_request`

```elixir
defp dvr_hls_timeline_rewrite_request?(conn) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 879: `defp send_rewritten_dvr_media_file`

```elixir
defp send_rewritten_dvr_media_file(conn, full_path, size, path_parts) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path_parts` - путь к static asset, segment, playlist или export файлу.

### line 903: `defp send_rewritten_dvr_media_range`

```elixir
defp send_rewritten_dvr_media_range( conn, full_path, _size, path_parts, offset, length, content_range, status ) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.
- `_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path_parts` - путь к static asset, segment, playlist или export файлу.
- `offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `length` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `content_range` - временной диапазон playback/status запроса.
- `status` - status/metrics данные для API или Dashboard.

### line 930: `defp rewrite_dvr_media_chunk`

```elixir
defp rewrite_dvr_media_chunk(conn, data, chunk, path_parts) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `chunk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path_parts` - путь к static asset, segment, playlist или export файлу.

### line 945: `defp maybe_put_dvr_track_timescales`

```elixir
defp maybe_put_dvr_track_timescales(opts, track_timescales)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `track_timescales` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 950: `defp maybe_put_dvr_track_timescales`

```elixir
defp maybe_put_dvr_track_timescales(opts, _track_timescales), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_track_timescales` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 952: `defp maybe_put_dvr_timeline`

```elixir
defp maybe_put_dvr_timeline(opts, query_params, timescale, path_parts) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `query_params` - HTTP request params или route params.
- `timescale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path_parts` - путь к static asset, segment, playlist или export файлу.

### line 971: `defp maybe_rebase_live_hls_timeline`

```elixir
defp maybe_rebase_live_hls_timeline( [camera | _relative_parts], %{"hls_session" => session_id}, base_time_us, fragment_sequence )
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `[camera | _relative_parts]` - имя камеры/stream или stream config.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_time_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fragment_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 985: `defp maybe_rebase_live_hls_timeline`

```elixir
defp maybe_rebase_live_hls_timeline( _path_parts, _query_params, base_time_us, fragment_sequence ), do: {base_time_us, fragment_sequence}
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_path_parts` - путь к static asset, segment, playlist или export файлу.
- `_query_params` - HTTP request params или route params.
- `base_time_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fragment_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 993: `defp maybe_put_dvr_sequence_number`

```elixir
defp maybe_put_dvr_sequence_number(opts, sequence_number)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `sequence_number` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 999: `defp maybe_put_dvr_sequence_number`

```elixir
defp maybe_put_dvr_sequence_number(opts, %{"frag_seq" => value}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1009: `defp maybe_put_dvr_sequence_number`

```elixir
defp maybe_put_dvr_sequence_number(opts, _query_params), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_query_params` - HTTP request params или route params.

### line 1011: `defp maybe_put_dvr_base_decode_time`

```elixir
defp maybe_put_dvr_base_decode_time(opts, timescale, base_time_us)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `timescale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_time_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1019: `defp maybe_put_dvr_base_decode_time`

```elixir
defp maybe_put_dvr_base_decode_time(opts, timescale, %{"base_us" => value})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `timescale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1032: `defp maybe_put_dvr_base_decode_time`

```elixir
defp maybe_put_dvr_base_decode_time(opts, _timescale, _query_params), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_timescale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_query_params` - HTTP request params или route params.

### line 1034: `defp maybe_put_dvr_content_range`

```elixir
defp maybe_put_dvr_content_range(conn, nil), do: conn
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1036: `defp maybe_put_dvr_content_range`

```elixir
defp maybe_put_dvr_content_range(conn, content_range), do: put_resp_header(conn, "content-range", content_range)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `content_range` - временной диапазон playback/status запроса.

### line 1039: `defp resolve_hls_mp4_segment_alias`

```elixir
defp resolve_hls_mp4_segment_alias(full_path) when is_binary(full_path) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `full_path` - путь к static asset, segment, playlist или export файлу.

### line 1054: `defp resolve_hls_mp4_segment_alias`

```elixir
defp resolve_hls_mp4_segment_alias(full_path), do: full_path
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `full_path` - путь к static asset, segment, playlist или export файлу.

### line 1056: `defp authorize_dvr_request`

```elixir
defp authorize_dvr_request(conn, [camera | _relative_parts]) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `[camera | _relative_parts]` - имя камеры/stream или stream config.

### line 1060: `defp authorize_dvr_request`

```elixir
defp authorize_dvr_request(_conn, _path_parts), do: :ok
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `_conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_path_parts` - путь к static asset, segment, playlist или export файлу.

### line 1062: `defp maybe_log_request`

```elixir
defp maybe_log_request(conn, _opts) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 1070: `defp put_playback_cors_headers`

```elixir
defp put_playback_cors_headers(conn, _opts) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 1083: `defp maybe_send_playback_cors_preflight`

```elixir
defp maybe_send_playback_cors_preflight(%Plug.Conn{method: "OPTIONS"} = conn, _opts) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 1093: `defp maybe_send_playback_cors_preflight`

```elixir
defp maybe_send_playback_cors_preflight(conn, _opts), do: conn
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 1095: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: ["dvr" | _rest]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: ["dvr" | _rest]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1097: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_stream, "hls-segment", _variant | _rest]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_stream, "hls-segment", _variant | _rest]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1100: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "motion-segment" | _rest]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "motion-segment" | _rest]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1103: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "archive-segment" | _rest]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "archive-segment" | _rest]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1106: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "dvr.m3u8"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "dvr.m3u8"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1107: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "motion_dvr.m3u8"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "motion_dvr.m3u8"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1108: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "timelapse.m3u8"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "timelapse.m3u8"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1109: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "motion_dvr_map.json"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "motion_dvr_map.json"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1110: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "embed.html"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "embed.html"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1111: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "preview.mp4"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "preview.mp4"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1112: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "preview.jpg"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "preview.jpg"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1113: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "playback_info.json"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "playback_info.json"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1114: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "playback_warning.json"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "playback_warning.json"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1115: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "recording_status.json"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "recording_status.json"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1116: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "timeline_ranges.json"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "timeline_ranges.json"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1117: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "motion_events.json"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "motion_events.json"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1118: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "whep"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "whep"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1119: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "whep", _session_id]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "whep", _session_id]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1121: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{path_info: [_camera, resource]}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, resource]}) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 1127: `defp playback_cors_request`

```elixir
defp playback_cors_request?(%Plug.Conn{ path_info: [_camera, _year, _month, _day, _hour, _minute, resource] }), do:
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{ path_info: [_camera, _year, _month, _day, _hour, _minute, resource] })` - Plug.Conn request/response, который читает или изменяет controller.

### line 1134: `defp playback_cors_request`

```elixir
defp playback_cors_request?(_conn), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_conn)` - Plug.Conn request/response, который читает или изменяет controller.

### line 1136: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: ["dvr" | _rest]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: ["dvr" | _rest]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1138: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_stream, "hls-segment", _variant | _rest]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_stream, "hls-segment", _variant | _rest]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1141: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_camera, "motion-segment" | _rest]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "motion-segment" | _rest]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1144: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_camera, "archive-segment" | _rest]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "archive-segment" | _rest]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1147: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_camera, "dvr.m3u8"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "dvr.m3u8"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1148: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_camera, "motion_dvr.m3u8"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "motion_dvr.m3u8"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1149: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_camera, "timelapse.m3u8"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "timelapse.m3u8"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1150: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_camera, "playback_warning.json"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "playback_warning.json"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1151: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_camera, "preview.jpg"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "preview.jpg"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1152: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_camera, "whep"]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "whep"]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1153: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_camera, "whep", _session_id]}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, "whep", _session_id]})` - Plug.Conn request/response, который читает или изменяет controller.

### line 1155: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{path_info: [_camera, resource]}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{path_info: [_camera, resource]}) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 1160: `defp hot_media_request`

```elixir
defp hot_media_request?(%Plug.Conn{ path_info: [_camera, _year, _month, _day, _hour, _minute, resource] }), do:
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{ path_info: [_camera, _year, _month, _day, _hour, _minute, resource] })` - Plug.Conn request/response, который читает или изменяет controller.

### line 1167: `defp hot_media_request`

```elixir
defp hot_media_request?(_conn), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_conn)` - Plug.Conn request/response, который читает или изменяет controller.

### line 1169: `defp dvr_cache_control`

```elixir
defp dvr_cache_control(full_path) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `full_path` - путь к static asset, segment, playlist или export файлу.

### line 1184: `defp put_dvr_content_type`

```elixir
defp put_dvr_content_type(conn, full_path) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.

### line 1199: `defp track_dvr_request`

```elixir
defp track_dvr_request(conn, [camera | relative_parts]) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `[camera | relative_parts]` - имя камеры/stream или stream config.

### line 1203: `defp track_dvr_request`

```elixir
defp track_dvr_request(_conn, _path_parts), do: :ok
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_path_parts` - путь к static asset, segment, playlist или export файлу.

### line 1205: `defp maybe_authorize_onvif_license`

```elixir
defp maybe_authorize_onvif_license(%Plug.Conn{path_info: ["api", "onvif" | _]} = conn, _opts) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 1217: `defp maybe_authorize_onvif_license`

```elixir
defp maybe_authorize_onvif_license(conn, _opts), do: conn
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 1219: `defp dvr_request_type`

```elixir
defp dvr_request_type(relative_parts) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `relative_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
