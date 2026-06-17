# `SesameDvr.Web.AdminPassword`

Hash/verify admin UI password.

- Исходник: `lib/sesame_dvr/web/admin_password.ex`
- Функций/клауза: 20

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Hash/verify admin UI password. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 13: `def cookie_name`

```elixir
def cookie_name, do: @cookie_name
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 14: `def cookie_max_age`

```elixir
def cookie_max_age, do: @cookie_max_age
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 16: `def password_hash`

```elixir
def password_hash do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- Нет явных параметров.

### line 20: `def configured_password_hash`

```elixir
def configured_password_hash do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- Нет явных параметров.

### line 29: `def password_configured`

```elixir
def password_configured? do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 33: `def password_change_required`

```elixir
def password_change_required? do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 37: `def default_password`

```elixir
def default_password?(password) when is_binary(password) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(password)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 41: `def default_password`

```elixir
def default_password?(_password), do: false
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(_password)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 43: `defp default_password_hash`

```elixir
defp default_password_hash do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- Нет явных параметров.

### line 55: `def hash_password`

```elixir
def hash_password(password) when is_binary(password) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 68: `def verify_password`

```elixir
def verify_password(password, stored_hash)
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stored_hash` - временной диапазон playback/status запроса.

### line 79: `def verify_password`

```elixir
def verify_password(_password, _stored_hash), do: false
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `_password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_stored_hash` - временной диапазон playback/status запроса.

### line 81: `def issue_session_token`

```elixir
def issue_session_token(password_hash) when is_binary(password_hash) and password_hash != "" do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `password_hash` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 85: `def valid_session_token`

```elixir
def valid_session_token?(token, password_hash)
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(token, password_hash)` - management/internal/playback token или его signed payload.

### line 93: `def valid_session_token`

```elixir
def valid_session_token?(_token, _password_hash), do: false
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(_token, _password_hash)` - management/internal/playback token или его signed payload.

### line 95: `defp derive_key`

```elixir
defp derive_key(password, salt, iterations) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `salt` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `iterations` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 99: `defp parse_hash`

```elixir
defp parse_hash("pbkdf2_sha256$" <> rest) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `"pbkdf2_sha256$" <> rest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 115: `defp parse_hash`

```elixir
defp parse_hash(_other), do: :error
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 117: `defp secure_equal`

```elixir
defp secure_equal?(left, right)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(left, right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 122: `defp secure_equal`

```elixir
defp secure_equal?(_left, _right), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_left, _right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
