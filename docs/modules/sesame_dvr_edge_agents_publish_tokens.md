# `SesameDvr.EdgeAgents.PublishTokens`

Генерация/проверка push tokens для agent-published cameras.

- Исходник: `lib/sesame_dvr/edge_agents/publish_tokens.ex`
- Функций/клауза: 24

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Генерация/проверка push tokens для agent-published cameras. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в edge-agent pipeline.

## Функции

### line 12: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/registry/rate limiter процесс.

**Параметры.**

- `_opts` - keyword/options map с edge-agent/runtime flags.

### line 16: `def issue_agent_token`

```elixir
def issue_agent_token(%Camera{} = camera, opts \\ []) when is_list(opts) do
```

**Роль.** генерирует/проверяет token или применяет rate limit auth.

**Параметры.**

- `camera` - camera/stream config, публикуемый или синхронизируемый агентом.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 20: `def verify`

```elixir
def verify(stream_name, token, attrs \\ [])
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `stream_name` - camera/stream config, публикуемый или синхронизируемый агентом.
- `token` - push/publish token или signed token payload.
- `attrs` - API payload/attributes от агента или UI.

### line 28: `def init`

```elixir
def init(state), do: {:ok, state}
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.

### line 31: `def handle_call`

```elixir
def handle_call({:issue_agent_token, camera, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:issue_agent_token, camera, opts}` - keyword/options map с edge-agent/runtime flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 64: `def handle_call`

```elixir
def handle_call({:verify, stream_name, token, attrs}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:verify, stream_name, token, attrs}` - camera/stream config, публикуемый или синхронизируемый агентом.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 92: `defp replace_session_token`

```elixir
defp replace_session_token(state, session_key, token_hash) do
```

**Роль.** генерирует/проверяет token или применяет rate limit auth.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.
- `session_key` - ключ или идентификатор agent/session/cache записи.
- `token_hash` - push/publish token или signed token payload.

### line 102: `defp drop_expired`

```elixir
defp drop_expired(state, now_ms) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 116: `defp attrs_match`

```elixir
defp attrs_match?(entry, attrs) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(entry, attrs) do` - API payload/attributes от агента или UI.

### line 126: `defp blank_or_match`

```elixir
defp blank_or_match?(nil, _expected), do: true
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(nil, _expected)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 127: `defp blank_or_match`

```elixir
defp blank_or_match?("", _expected), do: true
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?("", _expected)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 128: `defp blank_or_match`

```elixir
defp blank_or_match?(value, expected), do: to_string(value) == to_string(expected)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(value, expected)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 130: `defp public_entry`

```elixir
defp public_entry(entry) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 136: `defp ttl_ms`

```elixir
defp ttl_ms(nil), do: configured_ttl_ms()
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 137: `defp ttl_ms`

```elixir
defp ttl_ms(value) when is_integer(value), do: value |> max(30_000) |> min(@max_ttl_ms)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 139: `defp ttl_ms`

```elixir
defp ttl_ms(value) when is_binary(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 146: `defp ttl_ms`

```elixir
defp ttl_ms(_value), do: configured_ttl_ms()
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 148: `defp configured_ttl_ms`

```elixir
defp configured_ttl_ms do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- Нет явных параметров.

### line 153: `defp ttl_ms_from_config`

```elixir
defp ttl_ms_from_config(value) when is_integer(value), do: value |> max(30_000) |> min(@max_ttl_ms)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 156: `defp ttl_ms_from_config`

```elixir
defp ttl_ms_from_config(_value), do: @default_ttl_ms
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 158: `defp session_key`

```elixir
defp session_key(%Camera{} = camera) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `camera` - camera/stream config, публикуемый или синхронизируемый агентом.

### line 162: `defp token_hash`

```elixir
defp token_hash(token) do
```

**Роль.** генерирует/проверяет token или применяет rate limit auth.

**Параметры.**

- `token` - push/publish token или signed token payload.

### line 167: `defp iso8601_from_ms`

```elixir
defp iso8601_from_ms(ms) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 173: `defp now_iso8601`

```elixir
defp now_iso8601 do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- Нет явных параметров.
