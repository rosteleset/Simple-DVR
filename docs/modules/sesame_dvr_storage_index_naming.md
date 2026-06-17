# `SesameDvr.Storage.IndexNaming`

Единые имена файлов и путей HourIndex/CameraIndex/VolumeIndex.

- Исходник: `lib/sesame_dvr/storage/index_naming.ex`
- Функций/клауза: 6

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Единые имена файлов и путей HourIndex/CameraIndex/VolumeIndex. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 4: `def writer_id_for_volume`

```elixir
def writer_id_for_volume(%{id: id, root: root}) when is_binary(root) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 17: `def writer_id_for_volume`

```elixir
def writer_id_for_volume(%{id: id}), do: writer_id_component(id || "volume")
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 19: `def filename`

```elixir
def filename(default_filename, _prefix, _suffix, nil), do: default_filename
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `default_filename` - имя или путь файла индекса/artifact.
- `_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_suffix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 20: `def filename`

```elixir
def filename(default_filename, _prefix, _suffix, ""), do: default_filename
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `default_filename` - имя или путь файла индекса/artifact.
- `_prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_suffix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 22: `def filename`

```elixir
def filename(default_filename, prefix, suffix, writer_id) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `default_filename` - имя или путь файла индекса/artifact.
- `prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `suffix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 29: `def writer_id_component`

```elixir
def writer_id_component(value) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
