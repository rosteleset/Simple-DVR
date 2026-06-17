# `SesameDvr.Previews.Generator`

Генерирует preview artifacts из архива/static sources.

- Исходник: `lib/sesame_dvr/previews/generator.ex`
- Функций/клауза: 31

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Генерирует preview artifacts из архива/static sources. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в preview/timelapse pipeline.

## Функции

### line 27: `def generate`

```elixir
def generate(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.

### line 33: `def generate`

```elixir
def generate(camera_name, %{relative: _relative, full_path: _full_path} = entry)
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 40: `def generate`

```elixir
def generate(camera_name, %{relative: _relative, full_path: _full_path} = entry, format)
```

**Роль.** публичная функция preview/timelapse модуля.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 47: `def preview_key`

```elixir
def preview_key(%{relative: relative, unix: unix})
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 54: `def preview_key`

```elixir
def preview_key(_entry), do: nil
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 56: `def preview_path`

```elixir
def preview_path(%Config{} = config, camera_name, entry) when is_binary(camera_name) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 60: `def preview_path`

```elixir
def preview_path(%Config{} = config, camera_name, entry, format)
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 65: `defp do_generate`

```elixir
defp do_generate(camera_name) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.

### line 75: `defp do_generate`

```elixir
defp do_generate(camera_name, %{relative: _relative, full_path: _full_path} = entry) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 79: `defp do_generate`

```elixir
defp do_generate(camera_name, %{relative: relative, full_path: full_path} = entry, formats) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `formats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 89: `defp preview_key_from_unix`

```elixir
defp preview_key_from_unix(unix) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 106: `def jpeg_preview_width`

```elixir
def jpeg_preview_width(%Config{preview_jpeg_scale: preview_jpeg_scale}) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `%Config{}` - конфигурация камеры или timelapse/preview workflow.

### line 110: `def jpeg_preview_width`

```elixir
def jpeg_preview_width(preview_jpeg_scale) when is_binary(preview_jpeg_scale) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `preview_jpeg_scale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 114: `def jpeg_preview_width`

```elixir
def jpeg_preview_width(_preview_jpeg_scale), do: 320
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `_preview_jpeg_scale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 116: `defp generate_self_initializing_previews`

```elixir
defp generate_self_initializing_previews(config, camera_name, segment_path, entry, formats) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `segment_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `formats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 172: `defp maybe_index_preview`

```elixir
defp maybe_index_preview(config, camera_name, entry, format, preview_path, :ok)
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `:ok` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 199: `defp maybe_index_preview`

```elixir
defp maybe_index_preview(_config, _camera_name, _entry, _format, _preview_path, _result), do: :ok
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `_config` - конфигурация камеры или timelapse/preview workflow.
- `_camera_name` - имя камеры или camera-level preview/timelapse config.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_format` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_preview_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 202: `defp preview_settings_hash`

```elixir
defp preview_settings_hash(%Config{} = config, :mp4) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `:mp4` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 207: `defp preview_settings_hash`

```elixir
defp preview_settings_hash(%Config{} = config, :jpg) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `:jpg` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 212: `defp ensure_preview_dirs`

```elixir
defp ensure_preview_dirs(paths) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `paths` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 224: `defp combined_result`

```elixir
defp combined_result(results) do
```

**Роль.** внутренний helper preview/timelapse pipeline.

**Параметры.**

- `results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 228: `defp maybe_run_self_initializing_preview_ffmpeg`

```elixir
defp maybe_run_self_initializing_preview_ffmpeg( camera_name, preview_duration, segment_path, preview_path ) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `preview_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `preview_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 246: `defp maybe_run_self_initializing_preview_jpeg_ffmpeg`

```elixir
defp maybe_run_self_initializing_preview_jpeg_ffmpeg( config, camera_name, segment_path, preview_path ) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `segment_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `preview_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 259: `defp run_self_initializing_preview_ffmpeg`

```elixir
defp run_self_initializing_preview_ffmpeg( camera_name, preview_duration, segment_path, preview_path ) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `preview_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `preview_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 274: `defp run_self_initializing_preview_jpeg_ffmpeg`

```elixir
defp run_self_initializing_preview_jpeg_ffmpeg(config, camera_name, segment_path, preview_path) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `config` - конфигурация камеры или timelapse/preview workflow.
- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `segment_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `preview_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.

### line 284: `defp run_mp4_export`

```elixir
defp run_mp4_export( camera_name, input_url, segment_path, preview_path, preview_duration ) do
```

**Роль.** выполняет repair/rebuild/export workflow.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `input_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `preview_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `preview_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 317: `defp preview_mp4_export_available`

```elixir
defp preview_mp4_export_available? do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 325: `defp preview_mp4_export`

```elixir
defp preview_mp4_export(input_url, preview_path, preview_duration) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `input_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `preview_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 332: `defp run_jpeg_export`

```elixir
defp run_jpeg_export( camera_name, input_url, segment_path, preview_path, preview_jpeg_width ) do
```

**Роль.** выполняет repair/rebuild/export workflow.

**Параметры.**

- `camera_name` - имя камеры или camera-level preview/timelapse config.
- `input_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `preview_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `preview_jpeg_width` - ключ или идентификатор cache/job/chunk записи.

### line 367: `defp preview_jpeg_export_available`

```elixir
defp preview_jpeg_export_available? do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 375: `defp preview_jpeg_export`

```elixir
defp preview_jpeg_export(input_url, preview_path, preview_jpeg_width) do
```

**Роль.** планирует, читает или генерирует preview artifact.

**Параметры.**

- `input_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_path` - путь к preview/timelapse artifact, raw frame, chunk или manifest.
- `preview_jpeg_width` - ключ или идентификатор cache/job/chunk записи.
