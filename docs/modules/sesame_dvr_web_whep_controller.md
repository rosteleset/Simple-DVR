# `SesameDvr.Web.WhepController`

WHEP POST/PATCH/DELETE для WebRTC playback.

- Исходник: `lib/sesame_dvr/web/whep_controller.ex`
- Функций/клауза: 55

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

WHEP POST/PATCH/DELETE для WebRTC playback. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 18: `def play`

```elixir
def play(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 55: `def patch`

```elixir
def patch(conn, camera_name, session_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `session_id` - playback/client session identity или accounting запись.

### line 75: `def delete`

```elixir
def delete(conn, camera_name, session_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `session_id` - playback/client session identity или accounting запись.

### line 92: `defp read_sdp`

```elixir
defp read_sdp(conn, acc), do: read_body(conn, acc, @max_sdp_bytes)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 94: `defp read_body`

```elixir
defp read_body(conn, acc, max_bytes) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 119: `defp whep_session_path`

```elixir
defp whep_session_path(camera_name, session_id) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `session_id` - playback/client session identity или accounting запись.

### line 123: `defp whep_session_location`

```elixir
defp whep_session_location(%Config{} = config, camera_name, session_id) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `session_id` - playback/client session identity или accounting запись.

### line 132: `defp external_whep_base_url`

```elixir
defp external_whep_base_url(%Config{whep_external_base_url: value}) when is_binary(value) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%Config{}` - config snapshot или settings payload из API.

### line 142: `defp external_whep_base_url`

```elixir
defp external_whep_base_url(_config), do: nil
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_config` - config snapshot или settings payload из API.

### line 144: `defp send_error`

```elixir
defp send_error(conn, :body_too_large) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:body_too_large` - временной диапазон playback/status запроса.

### line 148: `defp send_error`

```elixir
defp send_error(conn, {:body_read_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:body_read_failed, reason}` - HTTP/API payload или request body.

### line 152: `defp send_error`

```elixir
defp send_error(conn, :invalid_trickle_ice_body) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_trickle_ice_body` - HTTP/API payload или request body.

### line 156: `defp send_error`

```elixir
defp send_error(conn, :no_trickle_ice_candidates) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:no_trickle_ice_candidates` - ключ или идентификатор session/job/cache записи.

### line 160: `defp send_error`

```elixir
defp send_error(conn, :codec_metadata_unavailable) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:codec_metadata_unavailable` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 164: `defp send_error`

```elixir
defp send_error(conn, {:unsupported_video_codec, codec}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:unsupported_video_codec, codec}` - ключ или идентификатор session/job/cache записи.

### line 168: `defp send_error`

```elixir
defp send_error(conn, "webrtc_session_not_found") do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `"webrtc_session_not_found"` - playback/client session identity или accounting запись.

### line 172: `defp send_error`

```elixir
defp send_error(conn, "webrtc_session_camera_mismatch") do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `"webrtc_session_camera_mismatch"` - имя камеры/stream или stream config.

### line 176: `defp send_error`

```elixir
defp send_error(conn, "webrtc_session_closed") do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `"webrtc_session_closed"` - playback/client session identity или accounting запись.

### line 180: `defp send_error`

```elixir
defp send_error(conn, reason) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 199: `defp native_unavailable`

```elixir
defp native_unavailable?(%ErlangError{original: :nif_not_loaded}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%ErlangError{original: :nif_not_loaded})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 200: `defp native_unavailable`

```elixir
defp native_unavailable?(:nif_not_loaded), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(:nif_not_loaded)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 202: `defp native_unavailable`

```elixir
defp native_unavailable?(reason) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(reason) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 208: `defp offer_error`

```elixir
defp offer_error?(reason) when is_binary(reason), do: String.contains?(reason, "offer")
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 209: `defp offer_error`

```elixir
defp offer_error?(_reason), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 211: `defp ice_candidate_error`

```elixir
defp ice_candidate_error?(reason) when is_binary(reason), do: String.contains?(reason, "ice_candidate") or String.contains?(reason, "candidate")
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 214: `defp ice_candidate_error`

```elixir
defp ice_candidate_error?(_reason), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 216: `defp add_ice_candidates`

```elixir
defp add_ice_candidates(camera_name, session_id, candidates) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `session_id` - playback/client session identity или accounting запись.
- `candidates` - ключ или идентификатор session/job/cache записи.

### line 225: `defp add_ice_candidate`

```elixir
defp add_ice_candidate(camera_name, session_id, candidate) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `session_id` - playback/client session identity или accounting запись.
- `candidate` - ключ или идентификатор session/job/cache записи.

### line 240: `defp parse_trickle_ice_body`

```elixir
defp parse_trickle_ice_body(body) when is_binary(body) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 252: `defp parse_trickle_ice_body`

```elixir
defp parse_trickle_ice_body(_body), do: {:error, :invalid_trickle_ice_body}
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_body` - HTTP/API payload или request body.

### line 254: `defp parse_trickle_ice_json`

```elixir
defp parse_trickle_ice_json(body) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 264: `defp candidate_from_json`

```elixir
defp candidate_from_json(payload) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `payload` - HTTP/API payload или request body.

### line 275: `defp parse_trickle_ice_sdpfrag`

```elixir
defp parse_trickle_ice_sdpfrag(body) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 291: `defp parse_trickle_line`

```elixir
defp parse_trickle_line(line, state) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 328: `defp add_candidate_line`

```elixir
defp add_candidate_line(state, line) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `state` - состояние GenServer/store/cache процесса.
- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 341: `defp candidates_from_trickle_state`

```elixir
defp candidates_from_trickle_state(%{candidates: candidates}) when candidates != [] do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 345: `defp candidates_from_trickle_state`

```elixir
defp candidates_from_trickle_state(%{end_of_candidates: true} = state) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `state` - состояние GenServer/store/cache процесса.

### line 359: `defp candidates_from_trickle_state`

```elixir
defp candidates_from_trickle_state(_state), do: {:error, :no_trickle_ice_candidates}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_state` - состояние GenServer/store/cache процесса.

### line 361: `defp normalize_candidate_line`

```elixir
defp normalize_candidate_line(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 367: `defp normalize_candidate_line`

```elixir
defp normalize_candidate_line(_value), do: ""
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 369: `defp maybe_put_string`

```elixir
defp maybe_put_string(opts, _key, nil), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_key` - ключ или идентификатор session/job/cache записи.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 370: `defp maybe_put_string`

```elixir
defp maybe_put_string(opts, _key, ""), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_key` - ключ или идентификатор session/job/cache записи.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 372: `defp maybe_put_string`

```elixir
defp maybe_put_string(opts, key, value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `key` - ключ или идентификатор session/job/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 379: `defp maybe_put_string`

```elixir
defp maybe_put_string(opts, _key, _value), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_key` - ключ или идентификатор session/job/cache записи.
- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 381: `defp maybe_put_mline_index`

```elixir
defp maybe_put_mline_index(opts, value)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 385: `defp maybe_put_mline_index`

```elixir
defp maybe_put_mline_index(opts, _value), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 387: `defp blank_to_nil`

```elixir
defp blank_to_nil(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 394: `defp webrtc_whep_offer`

```elixir
defp webrtc_whep_offer(config, camera, body) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `body` - HTTP/API payload или request body.

### line 402: `defp webrtc_static_image_whep_offer`

```elixir
defp webrtc_static_image_whep_offer(config, camera, body) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `body` - HTTP/API payload или request body.

### line 419: `defp webrtc_indexed_whep_offer`

```elixir
defp webrtc_indexed_whep_offer(config, camera, body) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.
- `body` - HTTP/API payload или request body.

### line 443: `defp static_image_live_only`

```elixir
defp static_image_live_only?(%Camera{} = camera) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `?(%Camera{}` - имя камеры/stream или stream config.

### line 447: `defp webrtc_video_codec`

```elixir
defp webrtc_video_codec(camera) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera` - имя камеры/stream или stream config.

### line 455: `defp normalize_video_codec`

```elixir
defp normalize_video_codec(codec) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `codec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 464: `defp webrtc_audio_codec`

```elixir
defp webrtc_audio_codec(camera) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera` - имя камеры/stream или stream config.

### line 472: `defp normalize_audio_codec`

```elixir
defp normalize_audio_codec(codec) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `codec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
