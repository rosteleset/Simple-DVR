# `SesameDvr.Web.HLSSessionStore`

Runtime accounting HLS клиентов.

- Исходник: `lib/sesame_dvr/web/hls_session_store.ex`
- Функций/клауза: 24

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Runtime accounting HLS клиентов. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 13: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/store/cache процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с web/API/playback flags.

### line 17: `def track`

```elixir
def track(conn, stream_name, request_type, path \\ nil)
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `stream_name` - имя камеры/stream или stream config.
- `request_type` - HTTP/API payload или request body.
- `path` - путь к static asset, segment, playlist или export файлу.

### line 19: `def track`

```elixir
def track(%Plug.Conn{} = conn, stream_name, request_type, path)
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `stream_name` - имя камеры/stream или stream config.
- `request_type` - HTTP/API payload или request body.
- `path` - путь к static asset, segment, playlist или export файлу.

### line 57: `def track`

```elixir
def track(_conn, _stream_name, _request_type, _path), do: :ok
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `_conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_stream_name` - имя камеры/stream или stream config.
- `_request_type` - HTTP/API payload или request body.
- `_path` - путь к static asset, segment, playlist или export файлу.

### line 59: `def known`

```elixir
def known?(%Plug.Conn{} = conn, stream_name) when is_binary(stream_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `?(%Plug.Conn{}` - Plug.Conn request/response, который читает или изменяет controller.

### line 73: `def known`

```elixir
def known?(_conn, _stream_name), do: false
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `?(_conn, _stream_name)` - Plug.Conn request/response, который читает или изменяет controller.

### line 75: `def known_client`

```elixir
def known_client?(%Plug.Conn{} = conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `?(%Plug.Conn{}` - Plug.Conn request/response, который читает или изменяет controller.

### line 80: `def known_client`

```elixir
def known_client?(_conn), do: false
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `?(_conn)` - Plug.Conn request/response, который читает или изменяет controller.

### line 82: `def count`

```elixir
def count do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 95: `def client_keys`

```elixir
def client_keys do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 116: `def client_count`

```elixir
def client_count, do: client_keys() |> MapSet.size()
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 118: `def list`

```elixir
def list do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 138: `def active_ttl_seconds`

```elixir
def active_ttl_seconds, do: @active_ttl_seconds
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 140: `def clear`

```elixir
def clear do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 148: `defp session_key`

```elixir
defp session_key(%Plug.Conn{} = conn, stream_name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `stream_name` - имя камеры/stream или stream config.

### line 152: `defp update_entry`

```elixir
defp update_entry(entry, request_type, method, path, now) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request_type` - HTTP/API payload или request body.
- `method` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - путь к static asset, segment, playlist или export файлу.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 166: `defp public_entry`

```elixir
defp public_entry(entry, now) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 172: `defp prune_sessions`

```elixir
defp prune_sessions(sessions, now) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `sessions` - playback/client session identity или accounting запись.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 180: `defp limit_sessions`

```elixir
defp limit_sessions(sessions) when map_size(sessions) <= @max_sessions, do: sessions
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `sessions` - playback/client session identity или accounting запись.

### line 182: `defp limit_sessions`

```elixir
defp limit_sessions(sessions) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `sessions` - playback/client session identity или accounting запись.

### line 189: `defp request_path`

```elixir
defp request_path(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 200: `defp truncate`

```elixir
defp truncate(nil, _max_bytes), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 202: `defp truncate`

```elixir
defp truncate(value, max_bytes) when is_binary(value) and byte_size(value) <= max_bytes, do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 205: `defp truncate`

```elixir
defp truncate(value, max_bytes) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
