# `SesameDvr.HostFingerprint`

Генерация fingerprint host machine.

- Исходник: `lib/sesame_dvr/host_fingerprint.ex`
- Функций/клауза: 17

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Генерация fingerprint host machine. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 27: `def snapshot`

```elixir
def snapshot do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- Нет явных параметров.

### line 36: `def fingerprint`

```elixir
def fingerprint do
```

**Роль.** строит host fingerprint.

**Параметры.**

- Нет явных параметров.

### line 40: `def components`

```elixir
def components(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 53: `def hash_components`

```elixir
def hash_components(%{} = components) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `components` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 64: `defp read_dmi`

```elixir
defp read_dmi(dmi_paths) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `dmi_paths` - путь к artifact, manifest, journal или executable файлу.

### line 71: `defp read_first`

```elixir
defp read_first(paths) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `paths` - путь к artifact, manifest, journal или executable файлу.

### line 75: `defp read_value`

```elixir
defp read_value(path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.

### line 84: `defp world_readable_regular_file`

```elixir
defp world_readable_regular_file?(path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(path) do` - путь к artifact, manifest, journal или executable файлу.

### line 93: `defp normalize_value`

```elixir
defp normalize_value(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 103: `defp hostname`

```elixir
defp hostname do
```

**Роль.** строит host fingerprint.

**Параметры.**

- Нет явных параметров.

### line 110: `defp mac_addresses`

```elixir
defp mac_addresses(net_path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `net_path` - путь к artifact, manifest, journal или executable файлу.

### line 131: `defp stable_interface`

```elixir
defp stable_interface?(net_path, interface) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(net_path, interface) do` - путь к artifact, manifest, journal или executable файлу.

### line 140: `defp put_if_present`

```elixir
defp put_if_present(map, _key, nil), do: map
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 141: `defp put_if_present`

```elixir
defp put_if_present(map, _key, ""), do: map
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 142: `defp put_if_present`

```elixir
defp put_if_present(map, key, value), do: Map.put(map, key, value)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 144: `defp put_list_if_present`

```elixir
defp put_list_if_present(map, _key, []), do: map
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 145: `defp put_list_if_present`

```elixir
defp put_list_if_present(map, key, values), do: Map.put(map, key, values)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.
- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
