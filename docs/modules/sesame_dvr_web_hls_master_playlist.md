# `SesameDvr.Web.HLSMasterPlaylist`

Генерация master playlist по variants/probe metadata.

- Исходник: `lib/sesame_dvr/web/hls_master_playlist.ex`
- Функций/клауза: 74

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Генерация master playlist по variants/probe metadata. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 25: `def master_request`

```elixir
def master_request?(%Plug.Conn{} = conn, resource) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `?(%Plug.Conn{}` - Plug.Conn request/response, который читает или изменяет controller.

### line 29: `def media_playlist_uri`

```elixir
def media_playlist_uri(%Plug.Conn{} = conn, camera_name, resource, opts \\ [])
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с web/API/playback flags.

### line 36: `def live_hls_session_id`

```elixir
def live_hls_session_id(%Plug.Conn{} = conn) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 43: `def build`

```elixir
def build(camera, child_uri, opts \\ [])
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `camera` - имя камеры/stream или stream config.
- `child_uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с web/API/playback flags.

### line 45: `def build`

```elixir
def build(%Camera{} = camera, child_uri, opts) when is_binary(child_uri) and is_list(opts) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `camera` - имя камеры/stream или stream config.
- `child_uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с web/API/playback flags.

### line 62: `def build`

```elixir
def build(_camera, _child_uri, _opts), do: :error
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `_camera` - имя камеры/stream или stream config.
- `_child_uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с web/API/playback flags.

### line 64: `def stream_inf_attributes`

```elixir
def stream_inf_attributes(%Camera{} = camera, opts \\ []) when is_list(opts) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `camera` - имя камеры/stream или stream config.
- `opts` - keyword/options map с web/API/playback flags.

### line 73: `defp playlist_resource`

```elixir
defp playlist_resource?(resource) when is_binary(resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `?(resource)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 78: `defp playlist_resource`

```elixir
defp playlist_resource?(_resource), do: false
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `?(_resource)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 80: `defp media_playlist_query`

```elixir
defp media_playlist_query("", opts) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с web/API/playback flags.

### line 85: `defp media_playlist_query`

```elixir
defp media_playlist_query(query, opts) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с web/API/playback flags.

### line 94: `defp media_query_param`

```elixir
defp media_query_param?(param) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(param) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 102: `defp live_hls_session_query`

```elixir
defp live_hls_session_query(opts) when is_list(opts) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.

### line 110: `defp live_hls_session_query`

```elixir
defp live_hls_session_query(_opts), do: []
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_opts` - keyword/options map с web/API/playback flags.

### line 112: `defp new_live_hls_session_id`

```elixir
defp new_live_hls_session_id do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- Нет явных параметров.

### line 118: `defp valid_live_hls_session_id`

```elixir
defp valid_live_hls_session_id(value) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 122: `defp stream_inf_attributes`

```elixir
defp stream_inf_attributes(%Camera{} = camera, info, opts) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `camera` - имя камеры/stream или stream config.
- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с web/API/playback flags.

### line 150: `defp find_stream`

```elixir
defp find_stream(streams, codec_type) when is_list(streams) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `streams` - имя камеры/stream или stream config.
- `codec_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 154: `defp find_stream`

```elixir
defp find_stream(_streams, _codec_type), do: nil
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `_streams` - имя камеры/stream или stream config.
- `_codec_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 156: `defp apply_attribute_overrides`

```elixir
defp apply_attribute_overrides(attributes, overrides) when is_map(overrides) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `attributes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `overrides` - ключ или идентификатор session/job/cache записи.

### line 163: `defp apply_attribute_overrides`

```elixir
defp apply_attribute_overrides(attributes, _overrides), do: attributes
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `attributes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_overrides` - ключ или идентификатор session/job/cache записи.

### line 165: `defp codecs_override`

```elixir
defp codecs_override(value, nil), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 167: `defp codecs_override`

```elixir
defp codecs_override(value, override) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `override` - ключ или идентификатор session/job/cache записи.

### line 181: `defp codec_list`

```elixir
defp codec_list(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 191: `defp codec_list`

```elixir
defp codec_list(_value), do: []
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 193: `defp audio_codec_string`

```elixir
defp audio_codec_string?("mp4a." <> _rest), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?("mp4a." <> _rest)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 194: `defp audio_codec_string`

```elixir
defp audio_codec_string?("ac-3"), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?("ac-3")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 195: `defp audio_codec_string`

```elixir
defp audio_codec_string?("ec-3"), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?("ec-3")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 196: `defp audio_codec_string`

```elixir
defp audio_codec_string?(_codec), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_codec)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 198: `defp video_codec_string`

```elixir
defp video_codec_string(%Camera{} = camera, stream, opts) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera` - имя камеры/stream или stream config.
- `stream` - имя камеры/stream или stream config.
- `opts` - keyword/options map с web/API/playback flags.

### line 206: `defp hevc_codec_string`

```elixir
defp hevc_codec_string(%Camera{} = camera, opts) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera` - имя камеры/stream или stream config.
- `opts` - keyword/options map с web/API/playback flags.

### line 210: `defp hevc_codec_string_from_init`

```elixir
defp hevc_codec_string_from_init(%Camera{name: camera_name}, opts)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%Camera{}` - имя камеры/stream или stream config.
- `opts` - keyword/options map с web/API/playback flags.

### line 223: `defp hevc_codec_string_from_init`

```elixir
defp hevc_codec_string_from_init(_camera, _opts), do: :error
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_camera` - имя камеры/stream или stream config.
- `_opts` - keyword/options map с web/API/playback flags.

### line 225: `defp segment_path_for_master`

```elixir
defp segment_path_for_master(camera_name, opts) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `opts` - keyword/options map с web/API/playback flags.

### line 243: `defp first_entry_path`

```elixir
defp first_entry_path([entry | _rest]), do: entry_path(entry)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `[entry | _rest]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 244: `defp first_entry_path`

```elixir
defp first_entry_path(_entries), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 246: `defp entry_path`

```elixir
defp entry_path(%{full_path: full_path}) when is_binary(full_path), do: full_path
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 247: `defp entry_path`

```elixir
defp entry_path(_entry), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 249: `defp hevc_codec_string_from_init_data`

```elixir
defp hevc_codec_string_from_init_data(data) when is_binary(data) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 268: `defp hevc_codec_string_from_init_data`

```elixir
defp hevc_codec_string_from_init_data(_data), do: :error
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 270: `defp hevc_profile_space`

```elixir
defp hevc_profile_space(0), do: ""
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 271: `defp hevc_profile_space`

```elixir
defp hevc_profile_space(1), do: "A"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `1` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 272: `defp hevc_profile_space`

```elixir
defp hevc_profile_space(2), do: "B"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `2` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 273: `defp hevc_profile_space`

```elixir
defp hevc_profile_space(3), do: "C"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `3` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 275: `defp format_hevc_constraints`

```elixir
defp format_hevc_constraints(constraint_bytes) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `constraint_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 287: `defp reverse_bits_32`

```elixir
defp reverse_bits_32(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 293: `defp h264_codec_string`

```elixir
defp h264_codec_string(stream) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 319: `defp audio_codec_strings`

```elixir
defp audio_codec_strings(%Camera{} = camera, streams) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera` - имя камеры/stream или stream config.
- `streams` - имя камеры/stream или stream config.

### line 329: `defp audio_stream_codec_strings`

```elixir
defp audio_stream_codec_strings(%Camera{audio_codec: "aac"}, _audio_stream), do: {:ok, ["mp4a.40.2"]}
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `%Camera{}` - имя камеры/stream или stream config.
- `_audio_stream` - имя камеры/stream или stream config.

### line 332: `defp audio_stream_codec_strings`

```elixir
defp audio_stream_codec_strings(_camera, nil), do: {:ok, []}
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `_camera` - имя камеры/stream или stream config.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 334: `defp audio_stream_codec_strings`

```elixir
defp audio_stream_codec_strings(_camera, audio_stream) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `_camera` - имя камеры/stream или stream config.
- `audio_stream` - имя камеры/stream или stream config.

### line 344: `defp audio_disabled`

```elixir
defp audio_disabled?(%Camera{disable_audio: true}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Camera{disable_audio: true})` - имя камеры/stream или stream config.

### line 345: `defp audio_disabled`

```elixir
defp audio_disabled?(_camera), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_camera)` - имя камеры/stream или stream config.

### line 347: `defp bandwidth`

```elixir
defp bandwidth(format, streams) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `streams` - имя камеры/stream или stream config.

### line 354: `defp average_bandwidth`

```elixir
defp average_bandwidth(bandwidth) when is_integer(bandwidth) and bandwidth > 0, do: max(round(bandwidth * 0.75), 1)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `bandwidth` - ключ или идентификатор session/job/cache записи.

### line 357: `defp average_bandwidth`

```elixir
defp average_bandwidth(_bandwidth), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_bandwidth` - ключ или идентификатор session/job/cache записи.

### line 359: `defp format_bitrate`

```elixir
defp format_bitrate(format) when is_map(format), do: parse_int(Map.get(format, "bit_rate"))
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 360: `defp format_bitrate`

```elixir
defp format_bitrate(_format), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 362: `defp stream_bitrate`

```elixir
defp stream_bitrate(streams) when is_list(streams) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `streams` - имя камеры/stream или stream config.

### line 380: `defp stream_bitrate`

```elixir
defp stream_bitrate(_streams), do: nil
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `_streams` - имя камеры/stream или stream config.

### line 382: `defp estimated_stream_bitrate`

```elixir
defp estimated_stream_bitrate(streams) when is_list(streams) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `streams` - имя камеры/stream или stream config.

### line 392: `defp estimated_stream_bitrate`

```elixir
defp estimated_stream_bitrate(%{"codec_type" => "video"} = stream) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 402: `defp estimated_stream_bitrate`

```elixir
defp estimated_stream_bitrate(stream) when is_map(stream), do: parse_int(Map.get(stream, "bit_rate"))
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 405: `defp estimated_stream_bitrate`

```elixir
defp estimated_stream_bitrate(_stream), do: nil
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `_stream` - имя камеры/stream или stream config.

### line 407: `defp resolution`

```elixir
defp resolution(stream) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 416: `defp frame_rate`

```elixir
defp frame_rate(stream) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 426: `defp codecs_attribute`

```elixir
defp codecs_attribute(codecs) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `codecs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 430: `defp parse_int`

```elixir
defp parse_int(value) when is_integer(value), do: value
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 432: `defp parse_int`

```elixir
defp parse_int(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 439: `defp parse_int`

```elixir
defp parse_int(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 441: `defp parse_ratio`

```elixir
defp parse_ratio(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 460: `defp parse_ratio`

```elixir
defp parse_ratio(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 462: `defp normalize_codec`

```elixir
defp normalize_codec(value) when is_binary(value), do: value |> String.trim() |> String.downcase()
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 465: `defp normalize_codec`

```elixir
defp normalize_codec(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
