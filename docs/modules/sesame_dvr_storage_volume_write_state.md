# `SesameDvr.Storage.VolumeWriteState`

Читает и пишет durable состояние cursors/write policy на volume.

- Исходник: `lib/sesame_dvr/storage/volume_write_state.ex`
- Функций/клауза: 12

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Читает и пишет durable состояние cursors/write policy на volume. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и её роль в storage pipeline.

## Функции

### line 11: `def path`

```elixir
def path(%Volume{root: root}) when is_binary(root) do
```

**Роль.** возвращает путь durable write state на volume.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id или volume-related status/cursor.

### line 15: `def load`

```elixir
def load(%Volume{} = volume) do
```

**Роль.** читает state одной volume.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.

### line 25: `def load_latest`

```elixir
def load_latest(volumes) when is_list(volumes) do
```

**Роль.** читает newest state среди volumes.

**Параметры.**

- `volumes` - storage volume, volume id или volume-related status/cursor.

### line 44: `def save`

```elixir
def save(%Volume{} = volume, state, opts \\ []) when is_map(state) do
```

**Роль.** атомарно пишет state одной volume.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `state` - внутреннее состояние GenServer/cache/manager.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 65: `def save_all`

```elixir
def save_all(volumes, cursors, opts \\ []) when is_list(volumes) and is_map(cursors) do
```

**Роль.** пишет cursor state на несколько volumes.

**Параметры.**

- `volumes` - storage volume, volume id или volume-related status/cursor.
- `cursors` - cursor write policy/materialization state.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 86: `defp encode`

```elixir
defp encode(state, compression_level) when is_integer(compression_level) and compression_level > 0 do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `compression_level` - аргумент функции; конкретный смысл задаётся pattern match/guard `compression_level`.

### line 91: `defp encode`

```elixir
defp encode(state, _compression_level), do: :erlang.term_to_binary(state)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
- `compression_level` - аргумент функции; конкретный смысл задаётся pattern match/guard `_compression_level`.

### line 93: `defp write_tmp_state`

```elixir
defp write_tmp_state(state_path, tmp_path, payload, opts) do
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `state_path` - filesystem path/root, используемый для чтения или записи storage data.
- `tmp_path` - filesystem path/root, используемый для чтения или записи storage data.
- `payload` - binary payload, который кодируется/декодируется.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 105: `defp write_tmp_state_assuming_dir`

```elixir
defp write_tmp_state_assuming_dir(state_dir, tmp_path, payload, opts) do
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `state_dir` - аргумент функции; конкретный смысл задаётся pattern match/guard `state_dir`.
- `tmp_path` - filesystem path/root, используемый для чтения или записи storage data.
- `payload` - binary payload, который кодируется/декодируется.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 120: `defp decode`

```elixir
defp decode(body) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.

### line 131: `defp validate`

```elixir
defp validate(%{updated_at_unix_ms: updated_at, cursors: cursors}) when is_integer(updated_at) and is_map(cursors) do
```

**Роль.** валидирует структуру после чтения/декодирования.

**Параметры.**

- `%{updated_at_unix_ms: updated_at, cursors: cursors}` - cursor write policy/materialization state.

### line 136: `defp validate`

```elixir
defp validate(_state), do: :error
```

**Роль.** валидирует структуру после чтения/декодирования.

**Параметры.**

- `state` - внутреннее состояние GenServer/cache/manager.
