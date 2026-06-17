# `SesameDvr.EdgeAgents.Redaction`

Маскирование чувствительных agent payload/log fields.

- Исходник: `lib/sesame_dvr/edge_agents/redaction.ex`
- Функций/клауза: 10

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Маскирование чувствительных agent payload/log fields. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в edge-agent pipeline.

## Функции

### line 15: `def redacted`

```elixir
def redacted, do: @redacted
```

**Роль.** маскирует чувствительные поля agent payload/log.

**Параметры.**

- Нет явных параметров.

### line 17: `def redact`

```elixir
def redact(value) when is_map(value) do
```

**Роль.** маскирует чувствительные поля agent payload/log.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 27: `def redact`

```elixir
def redact(value) when is_list(value), do: Enum.map(value, &redact/1)
```

**Роль.** маскирует чувствительные поля agent payload/log.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 28: `def redact`

```elixir
def redact(value) when is_binary(value), do: redact_string(value)
```

**Роль.** маскирует чувствительные поля agent payload/log.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 29: `def redact`

```elixir
def redact(value), do: value
```

**Роль.** маскирует чувствительные поля agent payload/log.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 31: `def redact_string`

```elixir
def redact_string(value) when is_binary(value) do
```

**Роль.** маскирует чувствительные поля agent payload/log.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 38: `defp sensitive_key`

```elixir
defp sensitive_key?(key) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(key) do` - ключ или идентификатор agent/session/cache записи.

### line 48: `defp redact_url_credentials`

```elixir
defp redact_url_credentials(value) do
```

**Роль.** маскирует чувствительные поля agent payload/log.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 56: `defp redact_query_secrets`

```elixir
defp redact_query_secrets(value) do
```

**Роль.** маскирует чувствительные поля agent payload/log.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 64: `defp redact_bearer_tokens`

```elixir
defp redact_bearer_tokens(value) do
```

**Роль.** генерирует/проверяет token или применяет rate limit auth.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
