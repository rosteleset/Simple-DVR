# `SesameDvr.Web.PlaybackClientIdentity`

Выделяет client identity из conn/headers/IP.

- Исходник: `lib/sesame_dvr/web/playback_client_identity.ex`
- Функций/клауза: 11

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Выделяет client identity из conn/headers/IP. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 6: `def key`

```elixir
def key(%Plug.Conn{} = conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 10: `def key_from_entry`

```elixir
def key_from_entry(%{ip: ip, userAgent: user_agent}) when is_binary(ip) and ip != "" do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 14: `def key_from_entry`

```elixir
def key_from_entry(%{"ip" => ip, "userAgent" => user_agent}) when is_binary(ip) and ip != "" do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 18: `def key_from_entry`

```elixir
def key_from_entry(_entry), do: nil
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 20: `def client_ip`

```elixir
def client_ip(%Plug.Conn{} = conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 26: `def user_agent`

```elixir
def user_agent(%Plug.Conn{} = conn) do
```

**Роль.** обслуживает edge-agent API/socket workflow.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 36: `defp forwarded_ip`

```elixir
defp forwarded_ip(conn, header) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `header` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 48: `defp remote_ip`

```elixir
defp remote_ip(ip) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `ip` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 56: `defp truncate`

```elixir
defp truncate(nil, _max_bytes), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 58: `defp truncate`

```elixir
defp truncate(value, max_bytes) when is_binary(value) and byte_size(value) <= max_bytes, do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 61: `defp truncate`

```elixir
defp truncate(value, max_bytes) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
