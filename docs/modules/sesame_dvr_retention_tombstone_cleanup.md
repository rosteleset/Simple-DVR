# `SesameDvr.Retention.TombstoneCleanup`

Очистка старых tombstone/index mutation следов.

- Исходник: `lib/sesame_dvr/retention/tombstone_cleanup.ex`
- Функций/клауза: 24

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Очистка старых tombstone/index mutation следов. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в retention/delete pipeline.

## Функции

### line 11: `def enqueue_stale_deletes`

```elixir
def enqueue_stale_deletes(%Config{} = config) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.

### line 18: `def enqueue_volume_stale_deletes`

```elixir
def enqueue_volume_stale_deletes(%Volume{} = volume) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 26: `defp enqueue_hour_tombstone_deletes`

```elixir
defp enqueue_hour_tombstone_deletes(%Volume{} = volume, report) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 53: `defp enqueue_camera_tombstone_deletes`

```elixir
defp enqueue_camera_tombstone_deletes(%Volume{} = volume, report) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 85: `defp enqueue_tombstone_file`

```elixir
defp enqueue_tombstone_file(index_path) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `index_path` - путь к archive/preview/timelapse файлу или директории.

### line 89: `defp hour_tombstone_index_paths`

```elixir
defp hour_tombstone_index_paths(%Volume{} = volume) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 106: `defp camera_tombstone_index_paths`

```elixir
defp camera_tombstone_index_paths(%Volume{} = volume) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 118: `defp read_tombstone_index`

```elixir
defp read_tombstone_index(path) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 126: `defp read_hour_tombstone_index`

```elixir
defp read_hour_tombstone_index(path) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 139: `defp read_term_tombstone_index`

```elixir
defp read_term_tombstone_index(path) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 151: `defp hour_index_tombstone_path`

```elixir
defp hour_index_tombstone_path?(path) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `?(path) do` - путь к archive/preview/timelapse файлу или директории.

### line 157: `defp hour_tombstone_index_path`

```elixir
defp hour_tombstone_index_path?(path) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `?(path) do` - путь к archive/preview/timelapse файлу или директории.

### line 165: `defp camera_tombstone_index_path`

```elixir
defp camera_tombstone_index_path?(path) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `?(path) do` - путь к archive/preview/timelapse файлу или директории.

### line 173: `defp child_dirs`

```elixir
defp child_dirs(path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 180: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 187: `defp tombstone_index`

```elixir
defp tombstone_index?(%{deleted_filenames: filenames}) when is_list(filenames), do: true
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `?(%{deleted_filenames: filenames})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 188: `defp tombstone_index`

```elixir
defp tombstone_index?(%{deleted_hours: hour_keys}) when is_list(hour_keys), do: true
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `?(%{deleted_hours: hour_keys})` - hour key/path или hour-level retention/index record.

### line 189: `defp tombstone_index`

```elixir
defp tombstone_index?(_index), do: false
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `?(_index)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 191: `defp safe_child_filename`

```elixir
defp safe_child_filename?(filename) when is_binary(filename) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(filename)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 195: `defp safe_child_filename`

```elixir
defp safe_child_filename?(_filename), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_filename)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 197: `defp valid_hour_key`

```elixir
defp valid_hour_key?(hour_key) when is_binary(hour_key) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?(hour_key)` - hour key/path или hour-level retention/index record.

### line 208: `defp valid_hour_key`

```elixir
defp valid_hour_key?(_hour_key), do: false
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?(_hour_key)` - hour key/path или hour-level retention/index record.

### line 210: `defp fixed_digits`

```elixir
defp fixed_digits?(value, size) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(value, size) do` - размер данных/лимит в байтах или счётчик объёма.

### line 214: `defp merge_reports`

```elixir
defp merge_reports(reports) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `reports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
