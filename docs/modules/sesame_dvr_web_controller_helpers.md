# `SesameDvr.Web.ControllerHelpers`

Общие helpers для JSON errors, auth, send_file/static и config lookup.

- Исходник: `lib/sesame_dvr/web/controller_helpers.ex`
- Функций/клауза: 30

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Общие helpers для JSON errors, auth, send_file/static и config lookup. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 10: `def fetch_camera`

```elixir
def fetch_camera(camera_name) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.

### line 19: `def fetch_playback_stream`

```elixir
def fetch_playback_stream(stream_name) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `stream_name` - имя камеры/stream или stream config.

### line 34: `def send_json`

```elixir
def send_json(conn, status, body) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `status` - status/metrics данные для API или Dashboard.
- `body` - HTTP/API payload или request body.

### line 42: `def authorize_license`

```elixir
def authorize_license(conn, features) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `features` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 49: `def send_hls_playlist`

```elixir
def send_hls_playlist(conn, playlist, opts \\ []) when is_binary(playlist) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `playlist` - HLS playlist/master playlist данные.
- `opts` - keyword/options map с web/API/playback flags.

### line 62: `def send_license_error`

```elixir
def send_license_error(conn, reason, status \\ 403) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status` - status/metrics данные для API или Dashboard.

### line 66: `def send_ranged_file`

```elixir
def send_ranged_file(conn, path, size) when is_binary(path) and is_integer(size) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `path` - путь к static asset, segment, playlist или export файлу.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 84: `def range_request`

```elixir
def range_request(conn, size) when is_integer(size) and size >= 0 do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 94: `defp parse_range_header`

```elixir
defp parse_range_header("bytes=" <> spec, size) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `"bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 104: `defp parse_range_header`

```elixir
defp parse_range_header(_other, _size), do: :invalid
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 106: `defp maybe_no_cache`

```elixir
defp maybe_no_cache(conn, opts) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `opts` - keyword/options map с web/API/playback flags.

### line 114: `defp build_range`

```elixir
defp build_range("", "", _size), do: :invalid
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 116: `defp build_range`

```elixir
defp build_range("", end_part, size) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_part` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 127: `defp build_range`

```elixir
defp build_range(start_part, "", size) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `start_part` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 137: `defp build_range`

```elixir
defp build_range(start_part, end_part, size) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `start_part` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_part` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 149: `defp license_error_code`

```elixir
defp license_error_code({:feature_disabled, _feature}), do: "feature_disabled"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `{:feature_disabled, _feature}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 150: `defp license_error_code`

```elixir
defp license_error_code(:max_streams_exceeded), do: "max_streams_exceeded"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:max_streams_exceeded` - имя камеры/stream или stream config.

### line 151: `defp license_error_code`

```elixir
defp license_error_code(:max_client_users_exceeded), do: "max_client_users_exceeded"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:max_client_users_exceeded` - playback/client session identity или accounting запись.

### line 152: `defp license_error_code`

```elixir
defp license_error_code(:max_client_connections_exceeded), do: "max_client_users_exceeded"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:max_client_connections_exceeded` - Plug.Conn request/response, который читает или изменяет controller.

### line 153: `defp license_error_code`

```elixir
defp license_error_code("license_not_loaded"), do: "license_required"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `"license_not_loaded"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 154: `defp license_error_code`

```elixir
defp license_error_code("missing_license"), do: "license_required"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `"missing_license"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 155: `defp license_error_code`

```elixir
defp license_error_code(:missing_license), do: "license_required"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:missing_license` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 156: `defp license_error_code`

```elixir
defp license_error_code("expired"), do: "license_expired"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `"expired"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 157: `defp license_error_code`

```elixir
defp license_error_code(:expired), do: "license_expired"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:expired` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 158: `defp license_error_code`

```elixir
defp license_error_code("lease_expired"), do: "lease_expired"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `"lease_expired"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 159: `defp license_error_code`

```elixir
defp license_error_code(:lease_expired), do: "lease_expired"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `:lease_expired` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 160: `defp license_error_code`

```elixir
defp license_error_code("feature_disabled:" <> _features), do: "feature_disabled"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `"feature_disabled:" <> _features` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 161: `defp license_error_code`

```elixir
defp license_error_code(reason) when is_binary(reason), do: reason
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 162: `defp license_error_code`

```elixir
defp license_error_code(reason) when is_atom(reason), do: Atom.to_string(reason)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 163: `defp license_error_code`

```elixir
defp license_error_code(reason), do: inspect(reason)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
