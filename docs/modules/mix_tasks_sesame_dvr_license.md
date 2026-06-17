# `Mix.Tasks.SesameDvr.License`

CLI генерация fingerprint, подпись и проверка license.

- Исходник: `lib/mix/tasks/sesame_dvr.license.ex`
- Функций/клауза: 22

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

CLI генерация fingerprint, подпись и проверка license. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в CLI/Mix task pipeline.

## Функции

### line 71: `def run`

```elixir
def run(args) do
```

**Роль.** entrypoint Mix task, обрабатывает CLI аргументы.

**Параметры.**

- `args` - CLI аргументы Mix task.

### line 84: `defp run_command`

```elixir
defp run_command(_opts, ["fingerprint"]) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `_opts` - CLI/options map для task operation.
- `["fingerprint"]` - license/fingerprint payload для CLI операции.

### line 90: `defp run_command`

```elixir
defp run_command(_opts, ["public-key"]) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `_opts` - CLI/options map для task operation.
- `["public-key"]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 94: `defp run_command`

```elixir
defp run_command(opts, ["sign"]) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.
- `["sign"]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 138: `defp run_command`

```elixir
defp run_command(opts, ["verify"]) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.
- `["verify"]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 173: `defp run_command`

```elixir
defp run_command(_opts, _argv) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `_opts` - CLI/options map для task operation.
- `_argv` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 177: `defp warn_if_key_mismatch`

```elixir
defp warn_if_key_mismatch(private_key) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `private_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 187: `defp put_optional`

```elixir
defp put_optional(map, _key, nil), do: map
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 188: `defp put_optional`

```elixir
defp put_optional(map, _key, ""), do: map
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 189: `defp put_optional`

```elixir
defp put_optional(map, key, value), do: Map.put(map, key, value)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 191: `defp put_optional_list`

```elixir
defp put_optional_list(map, _key, []), do: map
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 192: `defp put_optional_list`

```elixir
defp put_optional_list(map, key, values), do: Map.put(map, key, Enum.uniq(values))
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 194: `defp put_optional_map`

```elixir
defp put_optional_map(map, _key, value) when value == %{}, do: map
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 195: `defp put_optional_map`

```elixir
defp put_optional_map(map, key, value), do: Map.put(map, key, value)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 197: `defp maybe_put`

```elixir
defp maybe_put(opts, _key, nil), do: opts
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.
- `_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 198: `defp maybe_put`

```elixir
defp maybe_put(opts, key, value), do: Keyword.put(opts, key, value)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 200: `defp limits_payload`

```elixir
defp limits_payload(opts) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.

### line 214: `defp parse_limit_value`

```elixir
defp parse_limit_value(value) do
```

**Роль.** парсит CLI аргументы или печатает usage.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 226: `defp artifact_constraints_payload`

```elixir
defp artifact_constraints_payload(opts) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.

### line 240: `defp protected_constraint`

```elixir
defp protected_constraint(opts) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.

### line 260: `defp default_license_id`

```elixir
defp default_license_id do
```

**Роль.** выполняет license/fingerprint CLI шаг.

**Параметры.**

- Нет явных параметров.

### line 264: `defp now_iso`

```elixir
defp now_iso do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- Нет явных параметров.
