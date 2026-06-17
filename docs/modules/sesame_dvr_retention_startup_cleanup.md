# `SesameDvr.Retention.StartupCleanup`

Startup cleanup временных, benchmark и export artifacts.

- Исходник: `lib/sesame_dvr/retention/startup_cleanup.ex`
- Функций/клауза: 18

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Startup cleanup временных, benchmark и export artifacts. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в retention/delete pipeline.

## Функции

### line 17: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/queue/worker процесс модуля.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 22: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 50: `def terminate`

```elixir
def terminate(reason, %{marker_path: marker_path}) when reason in [:normal, :shutdown] do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `reason` - причина pause/failure/retry или ошибка операции.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 55: `def terminate`

```elixir
def terminate({:shutdown, _detail}, %{marker_path: marker_path}) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `{:shutdown, _detail}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 60: `def terminate`

```elixir
def terminate(_reason, _state), do: :ok
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `_reason` - причина pause/failure/retry или ошибка операции.
- `_state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 63: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:stats` - структура runtime counters/timings для Dashboard/API.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 74: `def handle_info`

```elixir
def handle_info(:cleanup_tmp_after_startup, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:cleanup_tmp_after_startup` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 87: `def handle_info`

```elixir
def handle_info(:cleanup_after_unclean_restart, state) do
```

**Роль.** callback GenServer/OTP lifecycle для retention/delete состояния.

**Параметры.**

- `:cleanup_after_unclean_restart` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/queue/planner, обновляемое обработчиком.

### line 101: `defp marker_path`

```elixir
defp marker_path(%Config{} = config, opts) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 107: `defp write_marker`

```elixir
defp write_marker(path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 115: `defp startup_cleanup_enabled`

```elixir
defp startup_cleanup_enabled? do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 130: `defp startup_cleanup_delay_ms`

```elixir
defp startup_cleanup_delay_ms(opts) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 139: `defp tmp_startup_cleanup_enabled`

```elixir
defp tmp_startup_cleanup_enabled? do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 154: `defp tmp_startup_cleanup_delay_ms`

```elixir
defp tmp_startup_cleanup_delay_ms(opts) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 167: `defp env_or_app_ms`

```elixir
defp env_or_app_ms(env_name, app_key, default) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `env_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `app_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 174: `defp normalize_ms`

```elixir
defp normalize_ms(value, _default) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 176: `defp normalize_ms`

```elixir
defp normalize_ms(value, default) when is_binary(value) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 183: `defp normalize_ms`

```elixir
defp normalize_ms(_value, default), do: default
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
