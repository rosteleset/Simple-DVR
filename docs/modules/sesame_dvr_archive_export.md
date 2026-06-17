# `SesameDvr.Archive.Export`

MP4 export/download архива через native FFmpeg remux.

- Исходник: `lib/sesame_dvr/archive/export.ex`
- Функций/клауза: 19

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

MP4 export/download архива через native FFmpeg remux. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в archive tooling pipeline.

## Функции

### line 11: `def create`

```elixir
def create(camera_name, from, duration, base_url, query_string \\ nil) do
```

**Роль.** публичная функция archive tool модуля.

**Параметры.**

- `camera_name` - имя камеры или camera-level запись archive map.
- `from` - временной диапазон архива/export.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query_string` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 15: `def create_timelapse`

```elixir
def create_timelapse(camera_name, from, duration, base_url, query_string \\ nil) do
```

**Роль.** публичная функция archive tool модуля.

**Параметры.**

- `camera_name` - имя камеры или camera-level запись archive map.
- `from` - временной диапазон архива/export.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query_string` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 19: `defp create_from_playlist`

```elixir
defp create_from_playlist(kind, camera_name, from, duration, base_url, query_string) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level запись archive map.
- `from` - временной диапазон архива/export.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query_string` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 47: `defp export_with_nif`

```elixir
defp export_with_nif(playlist_url, tmp_file) do
```

**Роль.** готовит или выполняет archive export/download.

**Параметры.**

- `playlist_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tmp_file` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 54: `defp fail_closed_export`

```elixir
defp fail_closed_export(kind, camera_name, tmp_file, nif_reason, message) do
```

**Роль.** готовит или выполняет archive export/download.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level запись archive map.
- `tmp_file` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nif_reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 68: `defp export_completed`

```elixir
defp export_completed(kind, camera_name, from, duration, backend) do
```

**Роль.** готовит или выполняет archive export/download.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level запись archive map.
- `from` - временной диапазон архива/export.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `backend` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 79: `defp tmp_file`

```elixir
defp tmp_file(kind, camera_name) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level запись archive map.

### line 89: `defp archive_tmp_root`

```elixir
defp archive_tmp_root do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- Нет явных параметров.

### line 95: `defp playlist_url`

```elixir
defp playlist_url(:archive, base_url, camera_name, from, duration, query_string) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `:archive` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level запись archive map.
- `from` - временной диапазон архива/export.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query_string` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 104: `defp playlist_url`

```elixir
defp playlist_url(:timelapse, base_url, camera_name, from, duration, query_string) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `:timelapse` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры или camera-level запись archive map.
- `from` - временной диапазон архива/export.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query_string` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 117: `defp decode_query`

```elixir
defp decode_query(query) when is_binary(query) and query != "", do: URI.decode_query(query)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 118: `defp decode_query`

```elixir
defp decode_query(_query), do: %{}
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `_query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 120: `defp unix_iso8601`

```elixir
defp unix_iso8601(unix) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 126: `defp export_name`

```elixir
defp export_name(:timelapse), do: "timelapse"
```

**Роль.** готовит или выполняет archive export/download.

**Параметры.**

- `:timelapse` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 127: `defp export_name`

```elixir
defp export_name(_kind), do: "archive"
```

**Роль.** готовит или выполняет archive export/download.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 129: `defp export_label`

```elixir
defp export_label(:timelapse), do: "Timelapse"
```

**Роль.** готовит или выполняет archive export/download.

**Параметры.**

- `:timelapse` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 130: `defp export_label`

```elixir
defp export_label(_kind), do: "Archive"
```

**Роль.** готовит или выполняет archive export/download.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 132: `defp export_event`

```elixir
defp export_event(:timelapse, suffix), do: "timelapse_export_#{suffix}"
```

**Роль.** готовит или выполняет archive export/download.

**Параметры.**

- `:timelapse` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `suffix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 133: `defp export_event`

```elixir
defp export_event(_kind, suffix), do: "archive_export_#{suffix}"
```

**Роль.** готовит или выполняет archive export/download.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `suffix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
