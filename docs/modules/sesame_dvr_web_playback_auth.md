# `SesameDvr.Web.PlaybackAuth`

Проверка доступа к playback endpoints: camera auth, management/internal token.

- Исходник: `lib/sesame_dvr/web/playback_auth.ex`
- Функций/клауза: 31

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Проверка доступа к playback endpoints: camera auth, management/internal token. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 13: `def authorize`

```elixir
def authorize(%Plug.Conn{} = conn, %Camera{auth_mode: "none"}, _proto, _dvr), do: {:ok, conn}
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `%Camera{}` - имя камеры/stream или stream config.
- `_proto` - временной диапазон playback/status запроса.
- `_dvr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 15: `def authorize`

```elixir
def authorize(%Plug.Conn{} = conn, %Camera{auth_mode: "static"} = camera, _proto, _dvr) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera` - имя камеры/stream или stream config.
- `_proto` - временной диапазон playback/status запроса.
- `_dvr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 28: `def authorize`

```elixir
def authorize(%Plug.Conn{} = conn, %Camera{auth_mode: "authBackend"} = camera, proto, dvr) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera` - имя камеры/stream или stream config.
- `proto` - временной диапазон playback/status запроса.
- `dvr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 50: `def authorize`

```elixir
def authorize(%Plug.Conn{} = conn, _camera, _proto, _dvr), do: {:error, conn, 403, "Forbidden"}
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_camera` - имя камеры/stream или stream config.
- `_proto` - временной диапазон playback/status запроса.
- `_dvr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 52: `def auth_backend_params`

```elixir
def auth_backend_params(%Plug.Conn{} = conn, %Camera{} = camera, proto, dvr) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera` - имя камеры/stream или stream config.
- `proto` - временной диапазон playback/status запроса.
- `dvr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 77: `defp static_token_valid`

```elixir
defp static_token_valid?(provided, expected)
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(provided, expected)` - ключ или идентификатор session/job/cache записи.

### line 83: `defp static_token_valid`

```elixir
defp static_token_valid?(_provided, _expected), do: false
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(_provided, _expected)` - ключ или идентификатор session/job/cache записи.

### line 85: `defp management_playback_bypass`

```elixir
defp management_playback_bypass?(%Plug.Conn{} = conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{}` - Plug.Conn request/response, который читает или изменяет controller.

### line 89: `defp internal_playback_bypass`

```elixir
defp internal_playback_bypass?(%Plug.Conn{} = conn, %Camera{} = camera) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(%Plug.Conn{}` - Plug.Conn request/response, который читает или изменяет controller.

### line 93: `defp call_auth_backend`

```elixir
defp call_auth_backend(url, params) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `params` - HTTP request params или route params.

### line 113: `defp authorize_with_backend_cache`

```elixir
defp authorize_with_backend_cache(url, params) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `params` - HTTP request params или route params.

### line 122: `defp auth_backend_cache_key`

```elixir
defp auth_backend_cache_key(url, params) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `params` - HTTP request params или route params.

### line 129: `defp auth_backend_cache_ttl_ms`

```elixir
defp auth_backend_cache_ttl_ms do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- Нет явных параметров.

### line 134: `defp normalize_cache_ttl_ms`

```elixir
defp normalize_cache_ttl_ms(value) when is_integer(value), do: value |> max(0) |> min(60_000)
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 136: `defp normalize_cache_ttl_ms`

```elixir
defp normalize_cache_ttl_ms(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 143: `defp normalize_cache_ttl_ms`

```elixir
defp normalize_cache_ttl_ms(_value), do: 5_000
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 145: `defp append_query`

```elixir
defp append_query(path_or_url, query) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `path_or_url` - путь к static asset, segment, playlist или export файлу.
- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 150: `defp client_ip`

```elixir
defp client_ip(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 156: `defp forwarded_ip`

```elixir
defp forwarded_ip(conn, header) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `header` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 168: `defp remote_ip`

```elixir
defp remote_ip(ip) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `ip` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 176: `defp header_or_stub`

```elixir
defp header_or_stub(conn, "host") do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `"host"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 180: `defp header_or_stub`

```elixir
defp header_or_stub(conn, header) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `header` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 187: `defp value_or_stub`

```elixir
defp value_or_stub(nil), do: @non_available
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 188: `defp value_or_stub`

```elixir
defp value_or_stub(""), do: @non_available
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 189: `defp value_or_stub`

```elixir
defp value_or_stub(value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 191: `defp dvr_value`

```elixir
defp dvr_value(true), do: "true"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 192: `defp dvr_value`

```elixir
defp dvr_value(false), do: "false"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 193: `defp dvr_value`

```elixir
defp dvr_value(_unknown), do: @non_available
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_unknown` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 195: `defp session_id`

```elixir
defp session_id(name, ip, proto, token) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ip` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `proto` - временной диапазон playback/status запроса.
- `token` - management/internal/playback token или его signed payload.

### line 202: `defp format_uuid`

```elixir
defp format_uuid( <<a::binary-size(8), b::binary-size(4), c::binary-size(4), d::binary-size(4), e::binary-size(12)>> ) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `<<a::binary-size(8)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `b` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `c` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `d` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `e` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 209: `defp ensure_http_client_started`

```elixir
defp ensure_http_client_started do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.
