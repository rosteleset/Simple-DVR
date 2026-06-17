# `SesameDvr.Web.PushIngestController`

HTTP endpoint management для push ingest sessions.

- Исходник: `lib/sesame_dvr/web/push_ingest_controller.ex`
- Функций/клауза: 35

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

HTTP endpoint management для push ingest sessions. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 11: `def sessions`

```elixir
def sessions(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 15: `def rtmp_publish`

```elixir
def rtmp_publish(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 28: `def rtmp_update`

```elixir
def rtmp_update(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 40: `def rtmp_done`

```elixir
def rtmp_done(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 51: `defp callback_params`

```elixir
defp callback_params(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 68: `defp read_body`

```elixir
defp read_body(conn, acc) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 93: `defp decode_callback_body`

```elixir
defp decode_callback_body("", _content_type), do: {:ok, %{}}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_content_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 95: `defp decode_callback_body`

```elixir
defp decode_callback_body(body, content_type) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `body` - HTTP/API payload или request body.
- `content_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 111: `defp content_type`

```elixir
defp content_type(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 119: `defp expand_rtmp_args`

```elixir
defp expand_rtmp_args(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 136: `defp stringify_keys`

```elixir
defp stringify_keys(map) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 140: `defp stream_name`

```elixir
defp stream_name(params) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `params` - HTTP request params или route params.

### line 150: `defp publish_token`

```elixir
defp publish_token(params) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `params` - HTTP request params или route params.

### line 160: `defp active_session`

```elixir
defp active_session(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 180: `defp callback_attrs`

```elixir
defp callback_attrs(conn, params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `params` - HTTP request params или route params.

### line 192: `defp callback_stats`

```elixir
defp callback_stats(params) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `params` - HTTP request params или route params.

### line 208: `defp close_reason`

```elixir
defp close_reason(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 213: `defp first_param`

```elixir
defp first_param(params, keys) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
- `keys` - ключ или идентификатор session/job/cache записи.

### line 222: `defp normalize_string`

```elixir
defp normalize_string(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 231: `defp normalize_string`

```elixir
defp normalize_string(nil), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 232: `defp normalize_string`

```elixir
defp normalize_string(value), do: value |> to_string() |> normalize_string()
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 234: `defp remote_ip`

```elixir
defp remote_ip(conn), do: conn.remote_ip |> :inet.ntoa() |> to_string()
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 236: `defp first_header`

```elixir
defp first_header(conn, name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `defp maybe_put`

```elixir
defp maybe_put(acc, _key, nil), do: acc
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 244: `defp maybe_put`

```elixir
defp maybe_put(acc, _key, ""), do: acc
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 245: `defp maybe_put`

```elixir
defp maybe_put(acc, key, value), do: [{key, value} | acc]
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 247: `defp maybe_map_put`

```elixir
defp maybe_map_put(map, _key, nil), do: map
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 248: `defp maybe_map_put`

```elixir
defp maybe_map_put(map, _key, ""), do: map
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 249: `defp maybe_map_put`

```elixir
defp maybe_map_put(map, key, value), do: Map.put(map, key, value)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 251: `defp send_callback_error`

```elixir
defp send_callback_error(conn, {:push_session_already_active, session}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:push_session_already_active, session}` - playback/client session identity или accounting запись.

### line 259: `defp send_callback_error`

```elixir
defp send_callback_error(conn, {:push_session_not_active, status}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:push_session_not_active, status}` - playback/client session identity или accounting запись.

### line 267: `defp send_callback_error`

```elixir
defp send_callback_error(conn, reason) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 285: `defp error_code`

```elixir
defp error_code(reason) when is_atom(reason), do: Atom.to_string(reason)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 286: `defp error_code`

```elixir
defp error_code({:feature_disabled, feature}), do: "license_feature_disabled:#{feature}"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `{:feature_disabled, feature}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 287: `defp error_code`

```elixir
defp error_code(reason), do: inspect(reason)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
