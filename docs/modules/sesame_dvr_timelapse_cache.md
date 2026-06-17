# `SesameDvr.Timelapse.Cache`

In-memory cache состояния timelapse workflow.

- Исходник: `lib/sesame_dvr/timelapse/cache.ex`
- Функций/клауза: 14

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

In-memory cache состояния timelapse workflow. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в preview/timelapse pipeline.

## Функции

### line 13: `def start_link`

```elixir
def start_link(opts) do
```

**Роль.** запускает GenServer/worker/limiter процесс модуля.

**Параметры.**

- `opts` - keyword/options map с preview/timelapse/runtime flags.

### line 20: `def tables`

```elixir
def tables, do: @tables
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- Нет явных параметров.

### line 23: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `_opts` - keyword/options map с preview/timelapse/runtime flags.

### line 29: `def handle_call`

```elixir
def handle_call({:ensure_table, table_name}, _from, state) when table_name in @tables do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `{:ensure_table, table_name}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - временной диапазон preview/timelapse.
- `state` - состояние GenServer/cache/limiter процесса.

### line 34: `def handle_call`

```elixir
def handle_call(:ensure_tables, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `:ensure_tables` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - временной диапазон preview/timelapse.
- `state` - состояние GenServer/cache/limiter процесса.

### line 39: `def handle_call`

```elixir
def handle_call(:clear, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для preview/timelapse состояния.

**Параметры.**

- `:clear` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - временной диапазон preview/timelapse.
- `state` - состояние GenServer/cache/limiter процесса.

### line 44: `def ensure_table`

```elixir
def ensure_table(table_name) when table_name in @tables do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 59: `def ensure_tables`

```elixir
def ensure_tables do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- Нет явных параметров.

### line 69: `def clear`

```elixir
def clear do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- Нет явных параметров.

### line 79: `defp clear_owned_tables`

```elixir
defp clear_owned_tables do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- Нет явных параметров.

### line 87: `defp clear_existing_tables`

```elixir
defp clear_existing_tables do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- Нет явных параметров.

### line 95: `defp ensure_owned_table`

```elixir
defp ensure_owned_table(table_name) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 113: `defp ensure_existing_table`

```elixir
defp ensure_existing_table(table_name) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 126: `defp create_table`

```elixir
defp create_table(table_name) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
