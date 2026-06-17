# `SesameDvr.Web.ConfigController`

Management API для чтения и изменения config/runtime/startup settings.

- Исходник: `lib/sesame_dvr/web/config_controller.ex`
- Функций/клауза: 39

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Management API для чтения и изменения config/runtime/startup settings. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 15: `def show`

```elixir
def show(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 20: `def multi_bitrate_streams`

```elixir
def multi_bitrate_streams(conn) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 28: `def update`

```elixir
def update(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 46: `def rotate_management_token`

```elixir
def rotate_management_token(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 72: `defp validate_sensitive_confirmations`

```elixir
defp validate_sensitive_confirmations(body) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 79: `defp require_current_admin_password`

```elixir
defp require_current_admin_password(%{"adminUiPassword" => _new_password} = body) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 93: `defp require_current_admin_password`

```elixir
defp require_current_admin_password(_body), do: :ok
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `_body` - HTTP/API payload или request body.

### line 95: `defp require_current_management_token`

```elixir
defp require_current_management_token(%{"managementToken" => _new_token} = body) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 99: `defp require_current_management_token`

```elixir
defp require_current_management_token(_body), do: :ok
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `_body` - HTTP/API payload или request body.

### line 101: `defp validate_current_management_token`

```elixir
defp validate_current_management_token(body) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 130: `defp current_management_token_state`

```elixir
defp current_management_token_state do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- Нет явных параметров.

### line 143: `defp normalized_secret`

```elixir
defp normalized_secret(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 150: `defp normalized_secret`

```elixir
defp normalized_secret(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 152: `defp secure_equal`

```elixir
defp secure_equal?(left, right)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(left, right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 157: `defp secure_equal`

```elixir
defp secure_equal?(_left, _right), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_left, _right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 159: `defp sync_management_token_env`

```elixir
defp sync_management_token_env(token) when is_binary(token) and token != "" do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `token` - management/internal/playback token или его signed payload.

### line 181: `defp sync_management_token_env`

```elixir
defp sync_management_token_env(_token), do: :ok
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `_token` - management/internal/playback token или его signed payload.

### line 183: `defp management_env_file_path`

```elixir
defp management_env_file_path do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.

### line 188: `defp read_optional_file`

```elixir
defp read_optional_file(path) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `path` - путь к static asset, segment, playlist или export файлу.

### line 196: `defp update_env_file`

```elixir
defp update_env_file(data, key, value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 208: `defp trim_trailing_blank_lines`

```elixir
defp trim_trailing_blank_lines(lines) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `lines` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 215: `defp env_quote`

```elixir
defp env_quote(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 219: `defp read_json_object`

```elixir
defp read_json_object(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 231: `defp read_body`

```elixir
defp read_body(conn, acc) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 256: `defp send_error`

```elixir
defp send_error(conn, :invalid_json) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json` - ключ или идентификатор session/job/cache записи.

### line 260: `defp send_error`

```elixir
defp send_error(conn, :invalid_json_object) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json_object` - ключ или идентификатор session/job/cache записи.

### line 264: `defp send_error`

```elixir
defp send_error(conn, :body_too_large) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:body_too_large` - временной диапазон playback/status запроса.

### line 268: `defp send_error`

```elixir
defp send_error(conn, {:unknown_global_config_fields, fields}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:unknown_global_config_fields, fields}` - config snapshot или settings payload из API.

### line 275: `defp send_error`

```elixir
defp send_error(conn, :invalid_global_config_value) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_global_config_value` - config snapshot или settings payload из API.

### line 279: `defp send_error`

```elixir
defp send_error(conn, :default_admin_password_forbidden) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:default_admin_password_forbidden` - ключ или идентификатор session/job/cache записи.

### line 283: `defp send_error`

```elixir
defp send_error(conn, :current_admin_password_required) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:current_admin_password_required` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 287: `defp send_error`

```elixir
defp send_error(conn, :current_admin_password_invalid) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:current_admin_password_invalid` - ключ или идентификатор session/job/cache записи.

### line 291: `defp send_error`

```elixir
defp send_error(conn, :current_management_token_required) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:current_management_token_required` - management/internal/playback token или его signed payload.

### line 295: `defp send_error`

```elixir
defp send_error(conn, :current_management_token_invalid) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:current_management_token_invalid` - management/internal/playback token или его signed payload.

### line 299: `defp send_error`

```elixir
defp send_error(conn, {:invalid_global_config, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:invalid_global_config, reason}` - config snapshot или settings payload из API.

### line 306: `defp send_error`

```elixir
defp send_error(conn, {:protected_ingest_producer_unsupported, locations}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:protected_ingest_producer_unsupported, locations}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 313: `defp send_error`

```elixir
defp send_error(conn, {:body_read_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:body_read_failed, reason}` - HTTP/API payload или request body.

### line 317: `defp send_error`

```elixir
defp send_error(conn, {:persist_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:persist_failed, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 324: `defp send_error`

```elixir
defp send_error(conn, reason) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
