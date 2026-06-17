# `SesameDvr.Web.WebRTCSessionStore`

Runtime accounting WebRTC/WHEP клиентов.

- Исходник: `lib/sesame_dvr/web/webrtc_session_store.ex`
- Функций/клауза: 22

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Runtime accounting WebRTC/WHEP клиентов. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 11: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/store/cache процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с web/API/playback flags.

### line 15: `def track`

```elixir
def track(%Plug.Conn{} = conn, stream_name, session_id)
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `stream_name` - имя камеры/stream или stream config.
- `session_id` - playback/client session identity или accounting запись.

### line 41: `def track`

```elixir
def track(_conn, _stream_name, _session_id), do: :ok
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `_conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_stream_name` - имя камеры/stream или stream config.
- `_session_id` - playback/client session identity или accounting запись.

### line 43: `def remove`

```elixir
def remove(session_id) when is_binary(session_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `session_id` - playback/client session identity или accounting запись.

### line 51: `def remove`

```elixir
def remove(_session_id), do: :ok
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `_session_id` - playback/client session identity или accounting запись.

### line 53: `def list`

```elixir
def list(native_sessions) when is_list(native_sessions) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `native_sessions` - playback/client session identity или accounting запись.

### line 68: `def list`

```elixir
def list(_native_sessions), do: []
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `_native_sessions` - playback/client session identity или accounting запись.

### line 70: `def known_client`

```elixir
def known_client?(%Plug.Conn{} = conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `?(%Plug.Conn{}` - Plug.Conn request/response, который читает или изменяет controller.

### line 85: `def known_client`

```elixir
def known_client?(_conn), do: false
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `?(_conn)` - Plug.Conn request/response, который читает или изменяет controller.

### line 87: `def count`

```elixir
def count(native_sessions) when is_list(native_sessions) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `native_sessions` - playback/client session identity или accounting запись.

### line 93: `def count`

```elixir
def count(_native_sessions), do: 0
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `_native_sessions` - playback/client session identity или accounting запись.

### line 95: `def client_keys`

```elixir
def client_keys(native_sessions) when is_list(native_sessions) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `native_sessions` - playback/client session identity или accounting запись.

### line 104: `def client_keys`

```elixir
def client_keys(_native_sessions), do: MapSet.new()
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `_native_sessions` - playback/client session identity или accounting запись.

### line 106: `def client_count`

```elixir
def client_count(native_sessions), do: native_sessions |> client_keys() |> MapSet.size()
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `native_sessions` - playback/client session identity или accounting запись.

### line 108: `def clear`

```elixir
def clear do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 116: `defp public_entry`

```elixir
defp public_entry(native_session, tracked) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `native_session` - playback/client session identity или accounting запись.
- `tracked` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 135: `defp public_client_key`

```elixir
defp public_client_key(%{id: id} = entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 139: `defp reject_backup_sessions`

```elixir
defp reject_backup_sessions(native_sessions) when is_list(native_sessions) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `native_sessions` - playback/client session identity или accounting запись.

### line 152: `defp request_path`

```elixir
defp request_path(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 163: `defp truncate`

```elixir
defp truncate(nil, _max_bytes), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 165: `defp truncate`

```elixir
defp truncate(value, max_bytes) when is_binary(value) and byte_size(value) <= max_bytes, do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 168: `defp truncate`

```elixir
defp truncate(value, max_bytes) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
