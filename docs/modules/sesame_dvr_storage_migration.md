# `SesameDvr.Storage.Migration`

Offline/maintenance helpers для миграции storage catalog и index files.

- Исходник: `lib/sesame_dvr/storage/migration.ex`
- Функций/клауза: 49

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Offline/maintenance helpers для миграции storage catalog и index files. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 23: `def run`

```elixir
def run(config, command, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 25: `def run`

```elixir
def run(%Config{} = config, command, opts) when command in @commands do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 34: `def run`

```elixir
def run(%Config{}, command, _opts), do: {:error, {:unknown_command, command}}
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `%Config{}` - runtime/configuration структура или snapshot настроек.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 36: `defp run_catalog_command`

```elixir
defp run_catalog_command(%Config{} = config, command, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 51: `defp reverse_merge_report`

```elixir
defp reverse_merge_report(%Config{} = config, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 56: `defp storage_smoke`

```elixir
defp storage_smoke(%Config{} = config, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 91: `defp smoke_camera`

```elixir
defp smoke_camera(%Config{} = config, camera, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 114: `defp smoke_camera_status`

```elixir
defp smoke_camera_status(%{enabled: false}, _ranges, _latest, _latest_path_exists), do: "disabled"
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_ranges` - диапазон времени/архива, который читается, merge-ится или кешируется.
- `_latest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_latest_path_exists` - путь к index/artifact файлу или каталогу.

### line 117: `defp smoke_camera_status`

```elixir
defp smoke_camera_status(_camera, _ranges, %{full_path: full_path}, false)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_camera` - имя камеры, camera summary или camera-level ключ.
- `_ranges` - диапазон времени/архива, который читается, merge-ится или кешируется.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 121: `defp smoke_camera_status`

```elixir
defp smoke_camera_status(_camera, ranges, nil, _latest_path_exists) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_camera` - имя камеры, camera summary или camera-level ключ.
- `ranges` - диапазон времени/архива, который читается, merge-ится или кешируется.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_latest_path_exists` - путь к index/artifact файлу или каталогу.

### line 125: `defp smoke_camera_status`

```elixir
defp smoke_camera_status(_camera, _ranges, _latest, _latest_path_exists), do: "ok"
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_camera` - имя камеры, camera summary или camera-level ключ.
- `_ranges` - диапазон времени/архива, который читается, merge-ится или кешируется.
- `_latest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_latest_path_exists` - путь к index/artifact файлу или каталогу.

### line 127: `defp smoke_status`

```elixir
defp smoke_status(audit, camera_reports) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `audit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_reports` - имя камеры, camera summary или camera-level ключ.

### line 138: `defp smoke_summary`

```elixir
defp smoke_summary(audit, camera_reports, status_snapshot) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `audit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_reports` - имя камеры, camera summary или camera-level ключ.
- `status_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 161: `defp volume_status_summary`

```elixir
defp volume_status_summary(%{summary: summary}) when is_map(summary), do: summary
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 163: `defp volume_status_summary`

```elixir
defp volume_status_summary(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 171: `defp volume_status_summary`

```elixir
defp volume_status_summary(_status_snapshot), do: %{}
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_status_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 173: `defp reverse_merge`

```elixir
defp reverse_merge(%Config{} = config, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 223: `defp reverse_merge_plan`

```elixir
defp reverse_merge_plan(%Config{} = config, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 283: `defp reverse_merge_volume_report`

```elixir
defp reverse_merge_volume_report(volume, %{online: true} = status, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 303: `defp reverse_merge_volume_report`

```elixir
defp reverse_merge_volume_report(volume, status, _opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 307: `defp catalog_segments`

```elixir
defp catalog_segments(volume, camera_summaries) when is_map(camera_summaries) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_summaries` - имя камеры, camera summary или camera-level ключ.

### line 319: `defp catalog_segments`

```elixir
defp catalog_segments(_volume, _cameras), do: []
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level key.
- `_cameras` - имя камеры, camera summary или camera-level ключ.

### line 321: `defp load_or_build_camera_index`

```elixir
defp load_or_build_camera_index(volume, camera) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level ключ.

### line 332: `defp catalog_camera_segments`

```elixir
defp catalog_camera_segments(volume, camera, hours) when is_map(hours) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level ключ.
- `hours` - hour key/path или hour-level summary/delta.

### line 364: `defp load_or_build_hour_index`

```elixir
defp load_or_build_hour_index(camera, hour_key, hour_path) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `camera` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `hour_path` - hour key/path или hour-level summary/delta.

### line 374: `defp duplicate_groups`

```elixir
defp duplicate_groups(segments) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `segments` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 403: `defp copy_reverse_merge_segments`

```elixir
defp copy_reverse_merge_segments(target_volume, segments) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `target_volume` - storage volume, volume id/root или volume-level key.
- `segments` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 409: `defp copy_reverse_merge_group`

```elixir
defp copy_reverse_merge_group(target_volume, entries) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `target_volume` - storage volume, volume id/root или volume-level key.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 431: `defp copy_file`

```elixir
defp copy_file(source_path, target_path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `source_path` - путь к index/artifact файлу или каталогу.
- `target_path` - путь к index/artifact файлу или каталогу.

### line 438: `defp same_file`

```elixir
defp same_file?(left, right), do: file_sha256(left) == file_sha256(right)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(left, right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 440: `defp copy_result`

```elixir
defp copy_result(source, target_path, error \\ nil) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `target_path` - путь к index/artifact файлу или каталогу.
- `error` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 452: `defp copied_segments`

```elixir
defp copied_segments(results), do: results_for_status(results, :copied)
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 453: `defp kept_segments`

```elixir
defp kept_segments(results), do: results_for_status(results, :kept)
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 454: `defp copy_error_segments`

```elixir
defp copy_error_segments(results), do: results_for_status(results, :error)
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 456: `defp results_for_status`

```elixir
defp results_for_status(results, status) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 462: `defp count_result`

```elixir
defp count_result(results, status), do: results |> results_for_status(status) |> length()
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 464: `defp blocking_active_writes`

```elixir
defp blocking_active_writes(config, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 475: `defp file_sha256`

```elixir
defp file_sha256(path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 487: `defp skipped_volume`

```elixir
defp skipped_volume(volume, reason) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 500: `defp skip_reason`

```elixir
defp skip_reason(nil), do: "status_unavailable"
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 501: `defp skip_reason`

```elixir
defp skip_reason(%{lastError: error}) when is_binary(error), do: error
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 502: `defp skip_reason`

```elixir
defp skip_reason(%{state: state}) when is_binary(state), do: state
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 503: `defp skip_reason`

```elixir
defp skip_reason(_status), do: "offline"
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 505: `defp target_root`

```elixir
defp target_root(volumes, target_volume_id) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `target_volume_id` - storage volume, volume id/root или volume-level key.

### line 512: `defp write`

```elixir
defp write?(:audit, _opts), do: false
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `?(:audit, _opts)` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 513: `defp write`

```elixir
defp write?(:reverse_merge_report, _opts), do: false
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `?(:reverse_merge_report, _opts)` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 514: `defp write`

```elixir
defp write?(_command, opts), do: not Keyword.get(opts, :dry_run, false)
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `?(_command, opts)` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 516: `defp maybe_put_rebuild_hour_indexes`

```elixir
defp maybe_put_rebuild_hour_indexes(opts, command)
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 523: `defp maybe_put_rebuild_hour_indexes`

```elixir
defp maybe_put_rebuild_hour_indexes(opts, _command), do: opts
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `_command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
