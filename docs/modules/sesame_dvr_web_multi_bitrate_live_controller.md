# `SesameDvr.Web.MultiBitrateLiveController`

Live playback для multi-bitrate streams.

- Исходник: `lib/sesame_dvr/web/multi_bitrate_live_controller.ex`
- Функций/клауза: 49

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Live playback для multi-bitrate streams. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 26: `def show`

```elixir
def show(conn, %Config{} = config, %MultiBitrateStream{enabled: true} = stream, resource) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `stream` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 41: `def show`

```elixir
def show(conn, %Config{}, %MultiBitrateStream{}, _resource) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `%Config{}` - config snapshot или settings payload из API.
- `%MultiBitrateStream{}` - имя камеры/stream или stream config.
- `_resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 45: `def segment`

```elixir
def segment(conn, stream_name, variant_name, relative_parts) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `stream_name` - имя камеры/stream или stream config.
- `variant_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `relative_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 74: `defp playback_auth_camera`

```elixir
defp playback_auth_camera(%MultiBitrateStream{} = stream) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 78: `defp variant_for_name`

```elixir
defp variant_for_name(%MultiBitrateStream{variants: variants}, variant_name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%MultiBitrateStream{}` - имя камеры/stream или stream config.
- `variant_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 85: `defp proxy_segment_path`

```elixir
defp proxy_segment_path(config, %Camera{} = camera, relative_parts, query_params)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `relative_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query_params` - HTTP request params или route params.

### line 95: `defp proxy_segment_path`

```elixir
defp proxy_segment_path(_config, _camera, _relative_parts, _query_params), do: {:error, :invalid_path}
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera` - имя камеры/stream или stream config.
- `_relative_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_query_params` - HTTP request params или route params.

### line 98: `defp proxy_segment_relative`

```elixir
defp proxy_segment_relative([]), do: {:error, :invalid_path}
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 100: `defp proxy_segment_relative`

```elixir
defp proxy_segment_relative(relative_parts) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `relative_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 113: `defp resolve_proxy_segment_path`

```elixir
defp resolve_proxy_segment_path(config, camera, relative, %{"volume" => volume_id})
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 127: `defp resolve_proxy_segment_path`

```elixir
defp resolve_proxy_segment_path(config, camera, relative, _query_params) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_query_params` - HTTP request params или route params.

### line 136: `defp send_segment_response`

```elixir
defp send_segment_response(conn, full_path, relative) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 148: `defp send_proxy_init_file`

```elixir
defp send_proxy_init_file(conn, full_path) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.

### line 162: `defp send_rewritten_media_file`

```elixir
defp send_rewritten_media_file(conn, full_path, relative, size) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 186: `defp send_rewritten_media_range`

```elixir
defp send_rewritten_media_range( conn, full_path, relative, _size, offset, length, content_range, status ) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `full_path` - путь к static asset, segment, playlist или export файлу.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `length` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `content_range` - временной диапазон playback/status запроса.
- `status` - status/metrics данные для API или Dashboard.

### line 212: `defp rewrite_media_chunk`

```elixir
defp rewrite_media_chunk(conn, data, chunk, relative) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `chunk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 228: `defp maybe_put_sequence_number`

```elixir
defp maybe_put_sequence_number(opts, %{"frag_seq" => value}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 238: `defp maybe_put_sequence_number`

```elixir
defp maybe_put_sequence_number(opts, _query_params), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_query_params` - HTTP request params или route params.

### line 240: `defp maybe_put_track_timescales`

```elixir
defp maybe_put_track_timescales(opts, track_timescales)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `track_timescales` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 245: `defp maybe_put_track_timescales`

```elixir
defp maybe_put_track_timescales(opts, _track_timescales), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_track_timescales` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 247: `defp maybe_put_base_decode_time`

```elixir
defp maybe_put_base_decode_time(opts, _relative, timescale, %{"base_us" => value})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timescale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 260: `defp maybe_put_base_decode_time`

```elixir
defp maybe_put_base_decode_time(opts, relative, timescale, _query_params)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timescale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_query_params` - HTTP request params или route params.

### line 279: `defp maybe_put_base_decode_time`

```elixir
defp maybe_put_base_decode_time(opts, _relative, _timescale, _query_params), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_timescale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_query_params` - HTTP request params или route params.

### line 281: `defp put_mp4_content_headers`

```elixir
defp put_mp4_content_headers(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 287: `defp maybe_put_content_range`

```elixir
defp maybe_put_content_range(conn, nil), do: conn
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 289: `defp maybe_put_content_range`

```elixir
defp maybe_put_content_range(conn, content_range), do: put_resp_header(conn, "content-range", content_range)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `content_range` - временной диапазон playback/status запроса.

### line 292: `defp hls_init_request`

```elixir
defp hls_init_request?(conn) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 296: `defp send_playlist`

```elixir
defp send_playlist(conn, config, stream, resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `stream` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 304: `defp send_master_playlist`

```elixir
defp send_master_playlist(conn, config, stream, resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `stream` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 318: `defp send_variant_media_playlist`

```elixir
defp send_variant_media_playlist(conn, config, stream) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `stream` - имя камеры/stream или stream config.

### line 337: `defp send_synchronized_variant_media_playlist`

```elixir
defp send_synchronized_variant_media_playlist(conn, config, stream, variant) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `stream` - имя камеры/stream или stream config.
- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 360: `defp requested_anchor_ms`

```elixir
defp requested_anchor_ms(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 373: `defp requested_variant`

```elixir
defp requested_variant(conn, %MultiBitrateStream{} = stream) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `stream` - имя камеры/stream или stream config.

### line 386: `defp build_master_playlist`

```elixir
defp build_master_playlist( conn, config, %MultiBitrateStream{variants: variants} = stream, resource ) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `config` - config snapshot или settings payload из API.
- `stream` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 420: `defp master_variant`

```elixir
defp master_variant(config, stream, %Variant{} = variant, conn, resource, anchor_ms)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `stream` - имя камеры/stream или stream config.
- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 438: `defp master_variant`

```elixir
defp master_variant(_config, _stream, %Variant{}, _conn, _resource, _anchor_ms), do: {:error, :variant_not_ready}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_stream` - имя камеры/stream или stream config.
- `%Variant{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 441: `defp variant_attributes`

```elixir
defp variant_attributes(%Camera{} = camera, %Variant{} = variant) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera` - имя камеры/stream или stream config.
- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 450: `defp attribute_overrides`

```elixir
defp attribute_overrides(%Variant{} = variant) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 459: `defp fallback_attributes`

```elixir
defp fallback_attributes(%Variant{bandwidth: bandwidth} = variant)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 476: `defp fallback_attributes`

```elixir
defp fallback_attributes(_variant), do: {:error, :variant_metadata_unavailable}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 478: `defp maybe_put_attribute`

```elixir
defp maybe_put_attribute(attributes, _key, nil), do: attributes
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `attributes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 479: `defp maybe_put_attribute`

```elixir
defp maybe_put_attribute(attributes, key, value), do: Map.put(attributes, key, value)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `attributes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 481: `defp frame_rate_attribute`

```elixir
defp frame_rate_attribute(value) when is_float(value) and value > 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 485: `defp frame_rate_attribute`

```elixir
defp frame_rate_attribute(_value), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 487: `defp codecs_attribute`

```elixir
defp codecs_attribute(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 491: `defp codecs_attribute`

```elixir
defp codecs_attribute(_value), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 493: `defp variant_media_uri`

```elixir
defp variant_media_uri(conn, stream_name, resource, variant_name, anchor_ms) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `stream_name` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `variant_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 498: `defp variant_media_query`

```elixir
defp variant_media_query(query, variant_name, anchor_ms) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `variant_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 514: `defp media_or_variant_query_param`

```elixir
defp media_or_variant_query_param?(param) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(param) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
