# `SesameDvr.Web.ManagementAuth`

Проверка management token/admin auth для API.

- Исходник: `lib/sesame_dvr/web/management_auth.ex`
- Функций/клауза: 36

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Проверка management token/admin auth для API. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 10: `def init`

```elixir
def init(opts), do: opts
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.

### line 12: `def authorized`

```elixir
def authorized?(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 17: `def admin_session_or_token_authorized`

```elixir
def admin_session_or_token_authorized?(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 22: `def explicit_token_authorized`

```elixir
def explicit_token_authorized?(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 26: `def remote_allowed_request`

```elixir
def remote_allowed_request?(conn), do: remote_allowed?(conn)
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `?(conn)` - Plug.Conn request/response, который читает или изменяет controller.

### line 28: `def local_request`

```elixir
def local_request?(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 32: `def default_password_login_allowed`

```elixir
def default_password_login_allowed?(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 36: `def call`

```elixir
def call(%Plug.Conn{path_info: ["api", "admin", action]} = conn, _opts)
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 47: `def call`

```elixir
def call(%Plug.Conn{path_info: ["api", "agents", "enroll"]} = conn, _opts), do: conn
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 49: `def call`

```elixir
def call( %Plug.Conn{method: "POST", path_info: ["api", "agents", _id, "onvif", "events", "batch"]} = conn, _opts ), do: conn
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 56: `def call`

```elixir
def call(%Plug.Conn{path_info: ["api", "agents" | _rest]} = conn, _opts) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 60: `def call`

```elixir
def call(%Plug.Conn{path_info: ["api", api_group | _rest]} = conn, _opts)
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 65: `def call`

```elixir
def call(%Plug.Conn{path_info: ["streamer", "api", "v3" | _rest]} = conn, _opts) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 69: `def call`

```elixir
def call(conn, _opts), do: conn
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 71: `defp require_authorized_management`

```elixir
defp require_authorized_management(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 88: `defp remote_allowed`

```elixir
defp remote_allowed?(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 92: `defp forwarded_ips_local`

```elixir
defp forwarded_ips_local?(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 98: `defp forwarded_ips`

```elixir
defp forwarded_ips(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 118: `defp parse_ip`

```elixir
defp parse_ip(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 125: `defp local_ip`

```elixir
defp local_ip?({127, _b, _c, _d}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?({127, _b, _c, _d})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 126: `defp local_ip`

```elixir
defp local_ip?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?({0, 0, 0, 0, 0, 0, 0, 1})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 127: `defp local_ip`

```elixir
defp local_ip?(_ip), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_ip)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 129: `defp admin_session_allowed`

```elixir
defp admin_session_allowed?(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 143: `defp token_allowed`

```elixir
defp token_allowed?(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 147: `defp explicit_token_allowed`

```elixir
defp explicit_token_allowed?(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 161: `defp local_token_fallback_allowed`

```elixir
defp local_token_fallback_allowed?(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 169: `defp configured_management_token_hash`

```elixir
defp configured_management_token_hash do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- Нет явных параметров.

### line 178: `defp provided_hashed_token_valid`

```elixir
defp provided_hashed_token_valid?(conn, expected_hash) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn, expected_hash) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 184: `defp provided_token_valid`

```elixir
defp provided_token_valid?(conn, expected_token) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn, expected_token) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 190: `defp provided_tokens`

```elixir
defp provided_tokens(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 201: `defp bearer_token`

```elixir
defp bearer_token("Bearer " <> token), do: [String.trim(token)]
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `"Bearer " <> token` - management/internal/playback token или его signed payload.

### line 202: `defp bearer_token`

```elixir
defp bearer_token("bearer " <> token), do: [String.trim(token)]
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `"bearer " <> token` - management/internal/playback token или его signed payload.

### line 204: `defp bearer_token`

```elixir
defp bearer_token(header) when is_binary(header) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `header` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 214: `defp bearer_token`

```elixir
defp bearer_token(_header), do: []
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `_header` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 216: `defp secure_equal`

```elixir
defp secure_equal?(left, right)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(left, right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 221: `defp secure_equal`

```elixir
defp secure_equal?(_left, _right), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_left, _right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
