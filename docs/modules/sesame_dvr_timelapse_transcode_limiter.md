# `SesameDvr.Timelapse.TranscodeLimiter`

Ограничивает параллельность timelapse transcode/pack jobs.

- Исходник: `lib/sesame_dvr/timelapse/transcode_limiter.ex`
- Функций/клауза: 13

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Ограничивает параллельность timelapse transcode/pack jobs. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в preview/timelapse pipeline.

## Функции

### line 8: `def stats`

```elixir
def stats(timeout \\ 500) do
```

**Роль.** обновляет или возвращает counters/timings для Dashboard.

**Параметры.**

- `timeout` - таймаут ожидания ответа в миллисекундах.

### line 21: `def run`

```elixir
def run(fun) when is_function(fun, 0) do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 32: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/worker/limiter процесс модуля.

**Параметры.**

- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 37: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `_opts` - keyword/options map с preview/timelapse/runtime flags.

### line 42: `def handle_call`

```elixir
def handle_call(:acquire, from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `:acquire` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from` - временной диапазон preview/timelapse.
- `state` - состояние GenServer/cache/limiter процесса.

### line 53: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `:stats` - counters/timings workflow для Dashboard/API.
- `_from` - временной диапазон preview/timelapse.
- `state` - состояние GenServer/cache/limiter процесса.

### line 62: `def handle_cast`

```elixir
def handle_cast(:release, state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `:release` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/limiter процесса.

### line 67: `defp grant_waiting`

```elixir
defp grant_waiting(state) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `state` - состояние GenServer/cache/limiter процесса.

### line 82: `defp refresh_limit`

```elixir
defp refresh_limit(state), do: %{state | limit: max_concurrency()}
```

**Роль.** управляет лимитом параллельного transcode/pack.

**Параметры.**

- `state` - состояние GenServer/cache/limiter процесса.

### line 84: `defp max_concurrency`

```elixir
defp max_concurrency do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- Нет явных параметров.

### line 90: `defp normalize_limit`

```elixir
defp normalize_limit(value) when is_integer(value) and value > 0, do: value
```

**Роль.** управляет лимитом параллельного transcode/pack.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 91: `defp normalize_limit`

```elixir
defp normalize_limit(_value), do: @default_max_concurrency
```

**Роль.** управляет лимитом параллельного transcode/pack.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 93: `defp ensure_started`

```elixir
defp ensure_started do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- Нет явных параметров.
