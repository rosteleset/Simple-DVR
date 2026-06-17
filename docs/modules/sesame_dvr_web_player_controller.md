# `SesameDvr.Web.PlayerController`

Отдаёт standalone/embed player pages и player bootstrap data.

- Исходник: `lib/sesame_dvr/web/player_controller.ex`
- Функций/клауза: 32

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Отдаёт standalone/embed player pages и player bootstrap data. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 24: `def index`

```elixir
def index(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 48: `def asset`

```elixir
def asset(conn, filename) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `filename` - путь к static asset, segment, playlist или export файлу.

### line 55: `def playback_info`

```elixir
def playback_info(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 69: `def playback_warning`

```elixir
def playback_warning(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 86: `defp serve_file`

```elixir
defp serve_file(conn, filename, content_type) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `filename` - путь к static asset, segment, playlist или export файлу.
- `content_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 99: `defp dvr_enabled`

```elixir
defp dvr_enabled?("false"), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?("false")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 100: `defp dvr_enabled`

```elixir
defp dvr_enabled?("0"), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?("0")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 101: `defp dvr_enabled`

```elixir
defp dvr_enabled?("no"), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?("no")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 102: `defp dvr_enabled`

```elixir
defp dvr_enabled?("off"), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?("off")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 103: `defp dvr_enabled`

```elixir
defp dvr_enabled?(_value), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 105: `defp playback_info_payload`

```elixir
defp playback_info_payload(config, camera) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.

### line 147: `defp maybe_put_display_name`

```elixir
defp maybe_put_display_name(payload, %{display_name: display_name})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `payload` - HTTP/API payload или request body.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 155: `defp maybe_put_display_name`

```elixir
defp maybe_put_display_name(payload, _camera), do: payload
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `payload` - HTTP/API payload или request body.
- `_camera` - имя камеры/stream или stream config.

### line 157: `defp playback_summary`

```elixir
defp playback_summary(%Camera{} = camera) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera` - имя камеры/stream или stream config.

### line 165: `defp static_image_live_only`

```elixir
defp static_image_live_only?(%Camera{} = camera) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `?(%Camera{}` - имя камеры/stream или stream config.

### line 169: `defp log_playback_warning`

```elixir
defp log_playback_warning(conn, camera) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera` - имя камеры/stream или stream config.

### line 181: `defp write_playback_warning`

```elixir
defp write_playback_warning(camera, params, suppressed) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.
- `suppressed` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 215: `defp playback_warning_message`

```elixir
defp playback_warning_message(params, suppressed) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
- `suppressed` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 225: `defp log_value`

```elixir
defp log_value(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 238: `defp log_value`

```elixir
defp log_value(value) when is_integer(value) or is_float(value), do: to_string(value)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 239: `defp log_value`

```elixir
defp log_value(_value), do: "-"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 241: `defp webrtc_video_codec`

```elixir
defp webrtc_video_codec(%{status: "ok", videoCodec: codec}), do: normalize_video_codec(codec)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `defp webrtc_video_codec`

```elixir
defp webrtc_video_codec(%{"status" => "ok", "videoCodec" => codec}), do: normalize_video_codec(codec)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 246: `defp webrtc_video_codec`

```elixir
defp webrtc_video_codec(nil), do: {nil, "codec_metadata_unavailable"}
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 247: `defp webrtc_video_codec`

```elixir
defp webrtc_video_codec(_summary), do: {nil, "codec_metadata_unavailable"}
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 249: `defp normalize_video_codec`

```elixir
defp normalize_video_codec(codec) when is_binary(codec) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `codec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 258: `defp normalize_video_codec`

```elixir
defp normalize_video_codec(_codec), do: {nil, "codec_metadata_unavailable"}
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_codec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 260: `defp webrtc_audio_codec`

```elixir
defp webrtc_audio_codec(%{status: "ok", audioCodec: codec}), do: normalize_audio_codec(codec)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 262: `defp webrtc_audio_codec`

```elixir
defp webrtc_audio_codec(%{"status" => "ok", "audioCodec" => codec}), do: normalize_audio_codec(codec)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 265: `defp webrtc_audio_codec`

```elixir
defp webrtc_audio_codec(_summary), do: "none"
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 267: `defp normalize_audio_codec`

```elixir
defp normalize_audio_codec(codec) when is_binary(codec) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `codec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 275: `defp normalize_audio_codec`

```elixir
defp normalize_audio_codec(_codec), do: "none"
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_codec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
