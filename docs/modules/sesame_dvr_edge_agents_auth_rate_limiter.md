# `SesameDvr.EdgeAgents.AuthRateLimiter`

Rate limit agent auth attempts.

- Исходник: `lib/sesame_dvr/edge_agents/auth_rate_limiter.ex`
- Функций/клауза: 24

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Rate limit agent auth attempts. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в edge-agent pipeline.

## Функции

### line 10: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/registry/rate limiter процесс.

**Параметры.**

- `opts` - keyword/options map с edge-agent/runtime flags.

### line 14: `def check`

```elixir
def check(key, opts \\ []) when is_binary(key) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `key` - ключ или идентификатор agent/session/cache записи.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 18: `def record_failure`

```elixir
def record_failure(key, opts \\ []) when is_binary(key) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `key` - ключ или идентификатор agent/session/cache записи.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 22: `def record_success`

```elixir
def record_success(key) when is_binary(key) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `key` - ключ или идентификатор agent/session/cache записи.

### line 26: `def reset`

```elixir
def reset do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- Нет явных параметров.

### line 31: `def init`

```elixir
def init(_opts), do: {:ok, %{}}
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `_opts` - keyword/options map с edge-agent/runtime flags.

### line 34: `def handle_call`

```elixir
def handle_call({:check, key, _opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:check, key, _opts}` - keyword/options map с edge-agent/runtime flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 45: `def handle_call`

```elixir
def handle_call({:record_failure, key, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:record_failure, key, opts}` - keyword/options map с edge-agent/runtime flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 54: `def handle_call`

```elixir
def handle_call({:record_success, key}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `{:record_success, key}` - ключ или идентификатор agent/session/cache записи.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/registry/rate limiter.

### line 59: `def handle_call`

```elixir
def handle_call(:reset, _from, _state), do: {:reply, :ok, %{}}
```

**Роль.** callback GenServer/OTP lifecycle для edge-agent состояния.

**Параметры.**

- `:reset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_state` - состояние GenServer/registry/rate limiter.

### line 61: `defp call`

```elixir
defp call(message, fallback) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 67: `defp next_failure_entry`

```elixir
defp next_failure_entry(nil, limits, now), do: new_failure_entry(1, limits, now)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limits` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 69: `defp next_failure_entry`

```elixir
defp next_failure_entry(%{blocked_until_ms: blocked_until} = entry, _limits, now)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_limits` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 74: `defp next_failure_entry`

```elixir
defp next_failure_entry(%{first_ms: first_ms, count: count}, limits, now)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limits` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 79: `defp next_failure_entry`

```elixir
defp next_failure_entry(_entry, limits, now), do: new_failure_entry(1, limits, now)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limits` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 81: `defp new_failure_entry`

```elixir
defp new_failure_entry(count, limits, now, first_ms \\ nil) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limits` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `first_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 94: `defp rate_limited`

```elixir
defp rate_limited?(%{blocked_until_ms: blocked_until}, now)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(%{blocked_until_ms: blocked_until}, now)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 100: `defp rate_limited`

```elixir
defp rate_limited?(_entry, _now), do: :ok
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(_entry, _now)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 102: `defp prune`

```elixir
defp prune(state, now) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `state` - состояние GenServer/registry/rate limiter.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 109: `defp limits`

```elixir
defp limits(opts) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `opts` - keyword/options map с edge-agent/runtime flags.

### line 130: `defp positive_integer`

```elixir
defp positive_integer(value, _default) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 132: `defp positive_integer`

```elixir
defp positive_integer(value, default) when is_binary(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 139: `defp positive_integer`

```elixir
defp positive_integer(_value, default), do: default
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 141: `defp now_ms`

```elixir
defp now_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- Нет явных параметров.
