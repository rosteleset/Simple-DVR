# `SesameDvr.Web.PlaybackAuthCache`

Cache результатов playback auth checks.

- Исходник: `lib/sesame_dvr/web/playback_auth_cache.ex`
- Функций/клауза: 16

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Cache результатов playback auth checks. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 9: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/store/cache процесс модуля.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.

### line 13: `def get_or_authorize`

```elixir
def get_or_authorize(key, ttl_ms, fun)
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `key` - ключ или идентификатор session/job/cache записи.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 26: `def get_or_authorize`

```elixir
def get_or_authorize(_key, _ttl_ms, fun) when is_function(fun, 0), do: safe_call(fun)
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `_key` - ключ или идентификатор session/job/cache записи.
- `_ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 28: `def clear`

```elixir
def clear do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 37: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `_opts` - keyword/options map с web/API/playback flags.

### line 42: `def handle_call`

```elixir
def handle_call({:acquire, key, now_ms}, from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `{:acquire, key, now_ms}` - ключ или идентификатор session/job/cache записи.
- `from` - временной диапазон playback/status запроса.
- `state` - состояние GenServer/store/cache процесса.

### line 60: `def handle_call`

```elixir
def handle_call({:finish, key, result, ttl_ms, now_ms}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `{:finish, key, result, ttl_ms, now_ms}` - ключ или идентификатор session/job/cache записи.
- `_from` - временной диапазон playback/status запроса.
- `state` - состояние GenServer/store/cache процесса.

### line 76: `def handle_call`

```elixir
def handle_call(:clear, _from, _state) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `:clear` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - временной диапазон playback/status запроса.
- `_state` - состояние GenServer/store/cache процесса.

### line 80: `defp acquire`

```elixir
defp acquire(key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `key` - ключ или идентификатор session/job/cache записи.

### line 86: `defp finish`

```elixir
defp finish(key, result, ttl_ms) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `key` - ключ или идентификатор session/job/cache записи.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 92: `defp fresh_entry`

```elixir
defp fresh_entry(entries, key, now_ms) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 102: `defp delete_entry`

```elixir
defp delete_entry(state, key), do: %{state | entries: Map.delete(state.entries, key)}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `state` - состояние GenServer/store/cache процесса.
- `key` - ключ или идентификатор session/job/cache записи.

### line 104: `defp limit_entries`

```elixir
defp limit_entries(entries) when map_size(entries) <= @max_entries, do: entries
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 106: `defp limit_entries`

```elixir
defp limit_entries(entries) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 113: `defp safe_call`

```elixir
defp safe_call(fun) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 121: `defp now_ms`

```elixir
defp now_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.
