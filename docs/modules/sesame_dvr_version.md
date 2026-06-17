# `SesameDvr.Version`

Читает build/version metadata.

- Исходник: `lib/sesame_dvr/version.ex`
- Функций/клауза: 34

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Читает build/version metadata. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 8: `def info`

```elixir
def info do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- Нет явных параметров.

### line 22: `def protected`

```elixir
def protected? do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 26: `def protected`

```elixir
def protected?(%{protected: true}), do: true
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `?(%{protected: true})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 27: `def protected`

```elixir
def protected?(_info), do: false
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `?(_info)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 29: `def version_info_path`

```elixir
def version_info_path do
```

**Роль.** читает build/version metadata.

**Параметры.**

- Нет явных параметров.

### line 35: `defp file_info`

```elixir
defp file_info do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 58: `defp require_protected_info`

```elixir
defp require_protected_info!(info) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `!(info) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 66: `defp version_info_required`

```elixir
defp version_info_required? do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 72: `defp protected_runtime_expected`

```elixir
defp protected_runtime_expected? do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 77: `defp git_info`

```elixir
defp git_info do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 105: `defp fallback_info`

```elixir
defp fallback_info do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 127: `defp normalize`

```elixir
defp normalize(info, source) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 149: `defp app_version`

```elixir
defp app_version do
```

**Роль.** читает build/version metadata.

**Параметры.**

- Нет явных параметров.

### line 156: `defp priv_version_info_path`

```elixir
defp priv_version_info_path do
```

**Роль.** читает build/version metadata.

**Параметры.**

- Нет явных параметров.

### line 163: `defp env_path`

```elixir
defp env_path(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 171: `defp env_bool`

```elixir
defp env_bool(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 178: `defp format_file_info_error`

```elixir
defp format_file_info_error({:read_failed, path, :enoent}), do: "#{path} does not exist"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:read_failed, path, :enoent}` - путь к artifact, manifest, journal или executable файлу.

### line 179: `defp format_file_info_error`

```elixir
defp format_file_info_error({:read_failed, path, reason}), do: "#{path} read failed: #{reason}"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:read_failed, path, reason}` - путь к artifact, manifest, journal или executable файлу.

### line 180: `defp format_file_info_error`

```elixir
defp format_file_info_error({:invalid_json, path, _error}), do: "#{path} is not valid JSON"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:invalid_json, path, _error}` - путь к artifact, manifest, journal или executable файлу.

### line 181: `defp format_file_info_error`

```elixir
defp format_file_info_error({:invalid_document, path}), do: "#{path} must contain a JSON object"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:invalid_document, path}` - путь к artifact, manifest, journal или executable файлу.

### line 182: `defp format_file_info_error`

```elixir
defp format_file_info_error({:missing, path}), do: "#{path} is missing"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:missing, path}` - путь к artifact, manifest, journal или executable файлу.

### line 183: `defp format_file_info_error`

```elixir
defp format_file_info_error(reason), do: inspect(reason)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 185: `defp git`

```elixir
defp git(args) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `args` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 198: `defp git_dirty`

```elixir
defp git_dirty? do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 213: `defp git_status`

```elixir
defp git_status(args) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `args` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 224: `defp string_value`

```elixir
defp string_value(info, key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 231: `defp boolean_value`

```elixir
defp boolean_value(info, key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 238: `defp target_value`

```elixir
defp target_value(info) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 257: `defp runtime_value`

```elixir
defp runtime_value(info) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 274: `defp anchor_value`

```elixir
defp anchor_value(info) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 292: `defp empty_map_to_nil`

```elixir
defp empty_map_to_nil(map) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 296: `defp map_value`

```elixir
defp map_value(info, key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 304: `defp blank_to_nil`

```elixir
defp blank_to_nil(""), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 305: `defp blank_to_nil`

```elixir
defp blank_to_nil(value), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
