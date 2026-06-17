# `SesameDvr.Storage.ActiveWrites`

Нормализует список активных archive writes по runtime state и volume paths.

- Исходник: `lib/sesame_dvr/storage/active_writes.ex`
- Функций/клауза: 17

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Нормализует список активных archive writes по runtime state и volume paths. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и её роль в storage pipeline.

## Функции

### line 8: `def list`

```elixir
def list(%Config{} = config, opts \\ []) do
```

**Роль.** возвращает normalized active writes из runtime state.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 23: `def normalize`

```elixir
def normalize(writes, volumes) when is_list(writes) and is_list(volumes) do
```

**Роль.** нормализует raw writes относительно known volumes.

**Параметры.**

- `writes` - аргумент функции; конкретный смысл задаётся pattern match/guard `writes`.
- `volumes` - storage volume, volume id или volume-related status/cursor.

### line 27: `def normalize`

```elixir
def normalize(_writes, _volumes), do: []
```

**Роль.** нормализует raw writes относительно known volumes.

**Параметры.**

- `writes` - аргумент функции; конкретный смысл задаётся pattern match/guard `_writes`.
- `volumes` - storage volume, volume id или volume-related status/cursor.

### line 29: `defp from_runtime`

```elixir
defp from_runtime(%Config{cameras: cameras}, volumes) when is_list(cameras) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Config{cameras: cameras}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `volumes` - storage volume, volume id или volume-related status/cursor.

### line 43: `defp from_runtime`

```elixir
defp from_runtime(_config, _volumes), do: []
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `config` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `volumes` - storage volume, volume id или volume-related status/cursor.

### line 45: `defp normalize_one`

```elixir
defp normalize_one(write, volumes) when is_map(write) do
```

**Роль.** превращает одну запись runtime write в публичный map.

**Параметры.**

- `write` - аргумент функции; конкретный смысл задаётся pattern match/guard `write`.
- `volumes` - storage volume, volume id или volume-related status/cursor.

### line 86: `defp normalize_one`

```elixir
defp normalize_one(_write, _volumes), do: []
```

**Роль.** превращает одну запись runtime write в публичный map.

**Параметры.**

- `write` - аргумент функции; конкретный смысл задаётся pattern match/guard `_write`.
- `volumes` - storage volume, volume id или volume-related status/cursor.

### line 88: `defp running?`

```elixir
defp running?(write) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `write` - аргумент функции; конкретный смысл задаётся pattern match/guard `write`.

### line 95: `defp write_volume_id`

```elixir
defp write_volume_id(write) do
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `write` - аргумент функции; конкретный смысл задаётся pattern match/guard `write`.

### line 106: `defp write_path`

```elixir
defp write_path(write) do
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `write` - аргумент функции; конкретный смысл задаётся pattern match/guard `write`.

### line 122: `defp segment_pattern_from_args`

```elixir
defp segment_pattern_from_args(args) when is_list(args) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `args` - аргумент функции; конкретный смысл задаётся pattern match/guard `args`.

### line 131: `defp segment_pattern_from_args`

```elixir
defp segment_pattern_from_args(_args), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `args` - аргумент функции; конкретный смысл задаётся pattern match/guard `_args`.

### line 133: `defp volume_id_for_path`

```elixir
defp volume_id_for_path(volumes, path) when is_list(volumes) and is_binary(path) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `volumes` - storage volume, volume id или volume-related status/cursor.
- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 145: `defp volume_id_for_path`

```elixir
defp volume_id_for_path(_volumes, _path), do: nil
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `volumes` - storage volume, volume id или volume-related status/cursor.
- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 147: `defp inside_path?`

```elixir
defp inside_path?(path, root) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `root` - filesystem path/root, используемый для чтения или записи storage data.

### line 151: `defp first_present`

```elixir
defp first_present(map, keys) when is_map(map) and is_list(keys) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `map`.
- `keys` - ключ cache/index/queue lookup.

### line 161: `defp drop_nil_values`

```elixir
defp drop_nil_values(map) do
```

**Роль.** удаляет данные из cache/index/state или готовит deletion.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `map`.
