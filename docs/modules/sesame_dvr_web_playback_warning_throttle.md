# `SesameDvr.Web.PlaybackWarningThrottle`

Throttle warning/log messages от player/playback paths.

- Исходник: `lib/sesame_dvr/web/playback_warning_throttle.ex`
- Функций/клауза: 15

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Throttle warning/log messages от player/playback paths. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 11: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/store/cache процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с web/API/playback flags.

### line 15: `def allow`

```elixir
def allow?(camera_name, params) when is_map(params) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `?(camera_name, params)` - HTTP request params или route params.

### line 25: `def stream_warning_summaries`

```elixir
def stream_warning_summaries(camera_names) when is_list(camera_names) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `camera_names` - имя камеры/stream или stream config.

### line 32: `def init`

```elixir
def init(state) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `state` - состояние GenServer/store/cache процесса.

### line 38: `def handle_call`

```elixir
def handle_call({:allow, key, camera_name, params, now_ms, now_unix}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `{:allow, key, camera_name, params, now_ms, now_unix}` - HTTP request params или route params.
- `_from` - временной диапазон playback/status запроса.
- `state` - состояние GenServer/store/cache процесса.

### line 81: `def handle_call`

```elixir
def handle_call({:stream_warning_summaries, camera_names, now}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `{:stream_warning_summaries, camera_names, now}` - имя камеры/stream или stream config.
- `_from` - временной диапазон playback/status запроса.
- `state` - состояние GenServer/store/cache процесса.

### line 112: `def handle_info`

```elixir
def handle_info(:cleanup, state) do
```

**Роль.** callback GenServer/OTP lifecycle для web/session/cache состояния.

**Параметры.**

- `:cleanup` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/store/cache процесса.

### line 126: `defp schedule_cleanup`

```elixir
defp schedule_cleanup do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.

### line 130: `defp warning_key`

```elixir
defp warning_key(camera_name, params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 138: `defp normalized`

```elixir
defp normalized(nil), do: ""
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 140: `defp normalized`

```elixir
defp normalized(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 148: `defp now_ms`

```elixir
defp now_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.

### line 149: `defp now_unix`

```elixir
defp now_unix, do: System.system_time(:second)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.

### line 151: `defp active_count`

```elixir
defp active_count(existing, now_ms) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 159: `defp warning_attrs`

```elixir
defp warning_attrs(camera_name, params, now_ms, now_unix) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
