# `SesameDvr.Web.PlaybackClientLimit`

Ограничивает число playback клиентов по license/config/failover policy.

- Исходник: `lib/sesame_dvr/web/playback_client_limit.ex`
- Функций/клауза: 15

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Ограничивает число playback клиентов по license/config/failover policy. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 15: `def authorize_hls`

```elixir
def authorize_hls(%Plug.Conn{} = conn, %Camera{} = camera) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera` - имя камеры/stream или stream config.

### line 19: `def authorize_hls`

```elixir
def authorize_hls(%Plug.Conn{} = conn, stream_name), do: authorize_playback(conn, stream_name)
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `stream_name` - имя камеры/stream или stream config.

### line 20: `def authorize_hls`

```elixir
def authorize_hls(_conn, _stream_name), do: :ok
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `_conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_stream_name` - имя камеры/stream или stream config.

### line 22: `def authorize_webrtc`

```elixir
def authorize_webrtc(%Plug.Conn{} = conn, %Camera{} = camera) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera` - имя камеры/stream или stream config.

### line 26: `def authorize_webrtc`

```elixir
def authorize_webrtc(%Plug.Conn{} = conn), do: authorize_client(conn)
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 27: `def authorize_webrtc`

```elixir
def authorize_webrtc(_conn), do: :ok
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `_conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 29: `def status`

```elixir
def status(native_webrtc_sessions \\ native_webrtc_sessions()) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `native_webrtc_sessions` - playback/client session identity или accounting запись.

### line 42: `def limit`

```elixir
def limit do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 56: `defp authorize_playback`

```elixir
defp authorize_playback(conn, stream_or_camera) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `stream_or_camera` - имя камеры/stream или stream config.

### line 64: `defp authorize_client`

```elixir
defp authorize_client(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 81: `defp active_client_keys`

```elixir
defp active_client_keys do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.

### line 86: `defp native_webrtc_sessions`

```elixir
defp native_webrtc_sessions do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- Нет явных параметров.

### line 97: `defp normalize_limit`

```elixir
defp normalize_limit(value) when is_integer(value) and value > 0, do: value
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 99: `defp normalize_limit`

```elixir
defp normalize_limit(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 106: `defp normalize_limit`

```elixir
defp normalize_limit(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
