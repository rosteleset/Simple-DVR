# `SesameDvr.Web.ManagementToken`

Hash/generate/verify management tokens.

- Исходник: `lib/sesame_dvr/web/management_token.ex`
- Функций/клауза: 9

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Hash/generate/verify management tokens. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 9: `def generate`

```elixir
def generate do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 15: `def hash_token`

```elixir
def hash_token(token) when is_binary(token) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `token` - management/internal/playback token или его signed payload.

### line 28: `def verify_token`

```elixir
def verify_token(token, stored_hash)
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `token` - management/internal/playback token или его signed payload.
- `stored_hash` - временной диапазон playback/status запроса.

### line 39: `def verify_token`

```elixir
def verify_token(_token, _stored_hash), do: false
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `_token` - management/internal/playback token или его signed payload.
- `_stored_hash` - временной диапазон playback/status запроса.

### line 41: `defp derive_key`

```elixir
defp derive_key(token, salt, iterations) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `token` - management/internal/playback token или его signed payload.
- `salt` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `iterations` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 45: `defp parse_hash`

```elixir
defp parse_hash("pbkdf2_sha256$" <> rest) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `"pbkdf2_sha256$" <> rest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 61: `defp parse_hash`

```elixir
defp parse_hash(_other), do: :error
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 63: `defp secure_equal`

```elixir
defp secure_equal?(left, right)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(left, right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 68: `defp secure_equal`

```elixir
defp secure_equal?(_left, _right), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_left, _right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
