# `Mix.Tasks.SesameDvr.Config`

CLI миграция/валидация config JSON.

- Исходник: `lib/mix/tasks/sesame_dvr.config.ex`
- Функций/клауза: 10

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

CLI миграция/валидация config JSON. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в CLI/Mix task pipeline.

## Функции

### line 34: `def run`

```elixir
def run(args) do
```

**Роль.** entrypoint Mix task, обрабатывает CLI аргументы.

**Параметры.**

- `args` - CLI аргументы Mix task.

### line 47: `defp run_command`

```elixir
defp run_command(opts, ["migrate"]) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.
- `["migrate"]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 64: `defp run_command`

```elixir
defp run_command(_opts, _argv) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `_opts` - CLI/options map для task operation.
- `_argv` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 68: `defp handle_result`

```elixir
defp handle_result(%{canonical_json: json, dry_run: true}, false) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 72: `defp handle_result`

```elixir
defp handle_result(%{target_path: path, changed: true}, true) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 76: `defp handle_result`

```elixir
defp handle_result(%{target_path: path, changed: false}, true) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 80: `defp handle_result`

```elixir
defp handle_result(%{target_path: path, changed: true}, false) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 84: `defp handle_result`

```elixir
defp handle_result(%{target_path: path, changed: false}, false) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 88: `defp maybe_put`

```elixir
defp maybe_put(opts, _key, nil), do: opts
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.
- `_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 89: `defp maybe_put`

```elixir
defp maybe_put(opts, key, value), do: Keyword.put(opts, key, value)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
