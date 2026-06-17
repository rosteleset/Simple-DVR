# `Mix.Tasks.SesameDvr.Storage`

CLI audit/rebuild/migration storage catalogs.

- Исходник: `lib/mix/tasks/sesame_dvr.storage.ex`
- Функций/клауза: 21

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

CLI audit/rebuild/migration storage catalogs. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в CLI/Mix task pipeline.

## Функции

### line 42: `def run`

```elixir
def run(args) do
```

**Роль.** entrypoint Mix task, обрабатывает CLI аргументы.

**Параметры.**

- `args` - CLI аргументы Mix task.

### line 55: `defp run_command`

```elixir
defp run_command(opts, [command]) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.
- `[command]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 67: `defp run_command`

```elixir
defp run_command(_opts, _argv), do: Mix.raise(@usage)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `_opts` - CLI/options map для task operation.
- `_argv` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 69: `defp command_atom`

```elixir
defp command_atom("audit"), do: :audit
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `"audit"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 70: `defp command_atom`

```elixir
defp command_atom("rebuild-catalog"), do: :rebuild_catalog
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `"rebuild-catalog"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 71: `defp command_atom`

```elixir
defp command_atom("rebuild-hour-indexes"), do: :rebuild_hour_indexes
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `"rebuild-hour-indexes"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 72: `defp command_atom`

```elixir
defp command_atom("smoke"), do: :smoke
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `"smoke"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 73: `defp command_atom`

```elixir
defp command_atom("reverse-merge-report"), do: :reverse_merge_report
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `"reverse-merge-report"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 74: `defp command_atom`

```elixir
defp command_atom("reverse-merge"), do: :reverse_merge
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `"reverse-merge"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 75: `defp command_atom`

```elixir
defp command_atom(other), do: Mix.raise("Unknown storage command: #{other}\n\n#{@usage}")
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 77: `defp migration_opts`

```elixir
defp migration_opts(opts) do
```

**Роль.** выполняет config validation/migration CLI шаг.

**Параметры.**

- `opts` - CLI/options map для task operation.

### line 85: `defp print_report`

```elixir
defp print_report(report, true) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 89: `defp print_report`

```elixir
defp print_report(report, false) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 100: `defp volume_detail`

```elixir
defp volume_detail(command, volume) when command in [:reverse_merge_report, :reverse_merge] do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 111: `defp volume_detail`

```elixir
defp volume_detail(_command, volume) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `_command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 123: `defp compact_summary`

```elixir
defp compact_summary(%{command: command} = report)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 133: `defp compact_summary`

```elixir
defp compact_summary(%{command: :smoke} = report) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 144: `defp compact_summary`

```elixir
defp compact_summary(report) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 151: `defp stringify`

```elixir
defp stringify(term) when is_map(term) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `term` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 155: `defp stringify`

```elixir
defp stringify(term) when is_list(term), do: Enum.map(term, &stringify/1)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `term` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 156: `defp stringify`

```elixir
defp stringify(term), do: term
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `term` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
