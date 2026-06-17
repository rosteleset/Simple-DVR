# `SesameDvr.Web.AdminAuthController`

Login/logout/session для admin UI.

- Исходник: `lib/sesame_dvr/web/admin_auth_controller.ex`
- Функций/клауза: 13

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Login/logout/session для admin UI. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 12: `def session`

```elixir
def session(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 22: `def login`

```elixir
def login(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 65: `def logout`

```elixir
def logout(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 79: `defp session_payload`

```elixir
defp session_payload(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 87: `defp session_authenticated`

```elixir
defp session_authenticated?(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 95: `defp maybe_issue_session_cookie`

```elixir
defp maybe_issue_session_cookie(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 103: `defp put_admin_session_cookie`

```elixir
defp put_admin_session_cookie(conn, password_hash) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `password_hash` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 115: `defp read_json_object`

```elixir
defp read_json_object(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 127: `defp read_body_chunks`

```elixir
defp read_body_chunks(conn, acc) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 152: `defp send_error`

```elixir
defp send_error(conn, :invalid_json) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json` - ключ или идентификатор session/job/cache записи.

### line 156: `defp send_error`

```elixir
defp send_error(conn, :invalid_json_object) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json_object` - ключ или идентификатор session/job/cache записи.

### line 160: `defp send_error`

```elixir
defp send_error(conn, :body_too_large) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:body_too_large` - временной диапазон playback/status запроса.

### line 164: `defp send_error`

```elixir
defp send_error(conn, {:body_read_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:body_read_failed, reason}` - HTTP/API payload или request body.
