# `SesameDvr.Failover.Auth`

Проверка failover API auth между peers.

- Исходник: `lib/sesame_dvr/failover/auth.ex`
- Функций/клауза: 17

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Проверка failover API auth между peers. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 8: `def authorize`

```elixir
def authorize(%Plug.Conn{} = conn) do
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `conn` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 21: `defp explicit_token_allowed`

```elixir
defp explicit_token_allowed?(conn) do
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `?(conn) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 41: `defp no_management_token_configured`

```elixir
defp no_management_token_configured? do
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 49: `defp configured_management_token_hash`

```elixir
defp configured_management_token_hash do
```

**Роль.** проверяет failover API auth.

**Параметры.**

- Нет явных параметров.

### line 58: `defp provided_tokens`

```elixir
defp provided_tokens(conn) do
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `conn` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 80: `defp bearer_token`

```elixir
defp bearer_token("Bearer " <> token), do: [String.trim(token)]
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `"Bearer " <> token` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 81: `defp bearer_token`

```elixir
defp bearer_token("bearer " <> token), do: [String.trim(token)]
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `"bearer " <> token` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 82: `defp bearer_token`

```elixir
defp bearer_token(_header), do: []
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `_header` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 84: `defp local_request`

```elixir
defp local_request?(conn) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(conn) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 88: `defp forwarded_ips_local`

```elixir
defp forwarded_ips_local?(conn) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(conn) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 94: `defp forwarded_ips`

```elixir
defp forwarded_ips(conn) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `conn` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 114: `defp parse_ip`

```elixir
defp parse_ip(value) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 121: `defp local_ip`

```elixir
defp local_ip?({127, _b, _c, _d}), do: true
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?({127, _b, _c, _d})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 122: `defp local_ip`

```elixir
defp local_ip?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?({0, 0, 0, 0, 0, 0, 0, 1})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 123: `defp local_ip`

```elixir
defp local_ip?(_ip), do: false
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(_ip)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 125: `defp secure_equal`

```elixir
defp secure_equal?(left, right)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(left, right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 130: `defp secure_equal`

```elixir
defp secure_equal?(_left, _right), do: false
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(_left, _right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
