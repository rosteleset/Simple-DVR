# `SesameDvr.Web.StaticLiveController`

Static/live native WebRTC helper endpoints.

- Исходник: `lib/sesame_dvr/web/static_live_controller.ex`
- Функций/клауза: 13

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Static/live native WebRTC helper endpoints. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 14: `def segment`

```elixir
def segment(conn, camera_name, resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 47: `defp static_image_live_only`

```elixir
defp static_image_live_only?(%Camera{} = camera) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `?(%Camera{}` - имя камеры/stream или stream config.

### line 51: `defp parse_segment_resource`

```elixir
defp parse_segment_resource(resource) when is_binary(resource) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 61: `defp parse_segment_resource`

```elixir
defp parse_segment_resource(_resource), do: {:error, :invalid_static_live_segment}
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 63: `defp parse_segment_params`

```elixir
defp parse_segment_params(params, camera_name, sequence) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `params` - HTTP request params или route params.
- `camera_name` - имя камеры/stream или stream config.
- `sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 86: `defp parse_positive_integer`

```elixir
defp parse_positive_integer(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 93: `defp parse_fragment_sequence`

```elixir
defp parse_fragment_sequence(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 100: `defp parse_non_negative_integer`

```elixir
defp parse_non_negative_integer(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 107: `defp parse_non_negative_integer`

```elixir
defp parse_non_negative_integer(value) when is_integer(value) and value >= 0, do: {:ok, value}
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 108: `defp parse_non_negative_integer`

```elixir
defp parse_non_negative_integer(_value), do: {:error, :invalid_integer}
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 110: `defp send_mp4_data`

```elixir
defp send_mp4_data(conn, data) when is_binary(data) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 134: `defp put_static_mp4_headers`

```elixir
defp put_static_mp4_headers(conn, size) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 142: `defp send_error`

```elixir
defp send_error(conn, reason) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
