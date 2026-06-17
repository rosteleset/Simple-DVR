# `SesameDvr.Archive.Orphans`

Поиск и удаление orphan archive dirs/cameras через согласованный retention/delete path.

- Исходник: `lib/sesame_dvr/archive/orphans.ex`
- Функций/клауза: 139

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Поиск и удаление orphan archive dirs/cameras через согласованный retention/delete path. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в archive tooling pipeline.

## Функции

### line 22: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/worker процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с режимами archive/export/storage map операции.

### line 27: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для archive tool состояния.

**Параметры.**

- `_opts` - keyword/options map с режимами archive/export/storage map операции.

### line 32: `def handle_call`

```elixir
def handle_call(:ensure_table, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для archive tool состояния.

**Параметры.**

- `:ensure_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - временной диапазон архива/export.
- `state` - состояние GenServer/job/cache операции.

### line 37: `def stats`

```elixir
def stats(%Config{} = config, opts \\ []) do
```

**Роль.** возвращает статус/statistics для API/UI.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `opts` - keyword/options map с режимами archive/export/storage map операции.

### line 66: `def start_refresh`

```elixir
def start_refresh(%Config{} = config) do
```

**Роль.** публичная функция archive tool модуля.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 75: `def refresh_stats`

```elixir
def refresh_stats(%Config{} = config) do
```

**Роль.** возвращает статус/statistics для API/UI.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 82: `def delete`

```elixir
def delete(%Config{} = config) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 91: `def plan_delete_slice`

```elixir
def plan_delete_slice(%Config{} = config, opts \\ []) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `opts` - keyword/options map с режимами archive/export/storage map операции.

### line 106: `def clear_cache`

```elixir
def clear_cache do
```

**Роль.** публичная функция archive tool модуля.

**Параметры.**

- Нет явных параметров.

### line 116: `defp scan`

```elixir
defp scan(%Config{} = config) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 125: `defp collect`

```elixir
defp collect(%Config{} = config) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 149: `defp build_stats`

```elixir
defp build_stats(%Config{} = config, collected, started_at, started_monotonic_ms) do
```

**Роль.** возвращает статус/statistics для API/UI.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `collected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_monotonic_ms` - временной диапазон архива/export.

### line 188: `defp pending_stats`

```elixir
defp pending_stats(%Config{} = config) do
```

**Роль.** возвращает статус/statistics для API/UI.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 220: `defp orphan_entries`

```elixir
defp orphan_entries(root, active_names, kind) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 237: `defp entry_for_name`

```elixir
defp entry_for_name(root, name, kind) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 247: `defp loose_archive_file_entries`

```elixir
defp loose_archive_file_entries(root, active_names) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 281: `defp empty_archive_parent_entries`

```elixir
defp empty_archive_parent_entries(root, active_names) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 290: `defp empty_archive_parent_entries_for_camera`

```elixir
defp empty_archive_parent_entries_for_camera(camera_name, camera_path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `camera_name` - имя камеры или camera-level запись archive map.
- `camera_path` - имя камеры или camera-level запись archive map.

### line 337: `defp empty_archive_parent_entry`

```elixir
defp empty_archive_parent_entry(camera_name, parts, path, camera_path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `camera_name` - имя камеры или camera-level запись archive map.
- `parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - путь к archive/export/orphan файлу или директории.
- `camera_path` - имя камеры или camera-level запись archive map.

### line 345: `defp date_child_dirs`

```elixir
defp date_child_dirs(root, valid_name?) when is_function(valid_name?, 1) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `valid_name?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 360: `defp empty_dir`

```elixir
defp empty_dir?(path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(path) do` - путь к archive/export/orphan файлу или директории.

### line 367: `defp year_dir`

```elixir
defp year_dir?(<<a, b, c, d>>), do: digits?([a, b, c, d])
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(<<a, b, c, d>>)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 368: `defp year_dir`

```elixir
defp year_dir?(_name), do: false
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(_name)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 370: `defp month_day_dir`

```elixir
defp month_day_dir?(<<a, b>>), do: digits?([a, b])
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(<<a, b>>)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 371: `defp month_day_dir`

```elixir
defp month_day_dir?(_name), do: false
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(_name)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 373: `defp digits`

```elixir
defp digits?(chars), do: Enum.all?(chars, &(&1 >= ?0 and &1 <= ?9))
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(chars)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 375: `defp loose_preview_file_entries`

```elixir
defp loose_preview_file_entries(root) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 401: `defp safe_child_dir`

```elixir
defp safe_child_dir?(root, path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(root, path) do` - путь к archive/export/orphan файлу или директории.

### line 408: `defp safe_child_file`

```elixir
defp safe_child_file?(root, path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(root, path) do` - путь к archive/export/orphan файлу или директории.

### line 415: `defp reserved_name`

```elixir
defp reserved_name?(:archive, name), do: MapSet.member?(@reserved_segment_dirs, name)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(:archive, name)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 416: `defp reserved_name`

```elixir
defp reserved_name?(_kind, _name), do: false
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(_kind, _name)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 418: `defp directory_size_bytes`

```elixir
defp directory_size_bytes(path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `path` - путь к archive/export/orphan файлу или директории.

### line 422: `defp du_bytes`

```elixir
defp du_bytes(path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `path` - путь к archive/export/orphan файлу или директории.

### line 431: `defp du_kbytes`

```elixir
defp du_kbytes(path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `path` - путь к archive/export/orphan файлу или директории.

### line 446: `defp parse_du_size`

```elixir
defp parse_du_size(output) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `output` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 453: `defp recursive_file_size`

```elixir
defp recursive_file_size(path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `path` - путь к archive/export/orphan файлу или директории.

### line 468: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `path` - путь к archive/export/orphan файлу или директории.

### line 475: `defp delete_entry`

```elixir
defp delete_entry(entry) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `entry` - запись storage map/export/orphan результата.

### line 486: `defp record_deleted_entry_bytes`

```elixir
defp record_deleted_entry_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes > 0 do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 490: `defp record_deleted_entry_bytes`

```elixir
defp record_deleted_entry_bytes(_entry), do: :ok
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `_entry` - запись storage map/export/orphan результата.

### line 492: `defp remove_entry`

```elixir
defp remove_entry(%{entry_type: :file, path: path}) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 500: `defp remove_entry`

```elixir
defp remove_entry(%{entry_type: :directory, reason: :empty_archive_parent, path: path}) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 508: `defp remove_entry`

```elixir
defp remove_entry(%{path: path}), do: remove_dir(path)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 510: `defp remove_dir`

```elixir
defp remove_dir(path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `path` - путь к archive/export/orphan файлу или директории.

### line 526: `defp failed_entry`

```elixir
defp failed_entry(entry) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `entry` - запись storage map/export/orphan результата.

### line 538: `defp names`

```elixir
defp names(entries), do: Enum.map(entries, & &1.name)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 540: `defp sum_bytes`

```elixir
defp sum_bytes(entries), do: Enum.reduce(entries, 0, &(&1.bytes + &2))
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 542: `defp sum_bytes`

```elixir
defp sum_bytes(entries, kind) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 548: `defp count_entry_type`

```elixir
defp count_entry_type(entries, entry_type) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry_type` - запись storage map/export/orphan результата.

### line 552: `defp start_background_delete`

```elixir
defp start_background_delete(config, key) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 598: `defp start_planner_delete`

```elixir
defp start_planner_delete(config, key) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 627: `defp ensure_planner_delete_job`

```elixir
defp ensure_planner_delete_job(config, key, table) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 657: `defp planner_delete_job`

```elixir
defp planner_delete_job(%Config{} = config, key) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 679: `defp planner_delete_progress`

```elixir
defp planner_delete_progress(job, started_at, started_monotonic_ms) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `job` - задача export/orphan scan/delete или её идентификатор.
- `started_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_monotonic_ms` - временной диапазон архива/export.

### line 716: `defp collect_planner_delete_entries`

```elixir
defp collect_planner_delete_entries(%Config{} = config) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 737: `defp orphan_entries_without_size`

```elixir
defp orphan_entries_without_size(root, active_names, kind) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 754: `defp entry_for_name_without_size`

```elixir
defp entry_for_name_without_size(root, name, kind) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 764: `defp loose_archive_file_entries_without_size`

```elixir
defp loose_archive_file_entries_without_size(root, active_names) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 796: `defp loose_preview_file_entries_without_size`

```elixir
defp loose_preview_file_entries_without_size(root) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 822: `defp planner_delete_group_name`

```elixir
defp planner_delete_group_name(%{reason: :orphan_camera, name: name}) when is_binary(name), do: name
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 825: `defp planner_delete_group_name`

```elixir
defp planner_delete_group_name(%{kind: :archive, name: name}) when is_binary(name) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 829: `defp planner_delete_group_name`

```elixir
defp planner_delete_group_name(%{kind: :preview, name: name}) when is_binary(name), do: name
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 830: `defp planner_delete_group_name`

```elixir
defp planner_delete_group_name(_entry), do: "_orphans"
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `_entry` - запись storage map/export/orphan результата.

### line 832: `defp plan_delete_job_slice`

```elixir
defp plan_delete_job_slice(_config, _key, _table, job, progress, max_cameras)
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `_config` - конфигурация камеры/storage/runtime.
- `_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `job` - задача export/orphan scan/delete или её идентификатор.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_cameras` - имя камеры или camera-level запись archive map.

### line 837: `defp plan_delete_job_slice`

```elixir
defp plan_delete_job_slice(config, key, table, job, progress, max_cameras) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `job` - задача export/orphan scan/delete или её идентификатор.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_cameras` - имя камеры или camera-level запись archive map.

### line 939: `defp skip_planner_delete_entry`

```elixir
defp skip_planner_delete_entry?(%{reason: :orphan_camera, name: name}) when is_binary(name), do: active_camera_now?(name)
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `?(%{reason: :orphan_camera, name: name})` - имя камеры или camera-level запись archive map.

### line 942: `defp skip_planner_delete_entry`

```elixir
defp skip_planner_delete_entry?(_entry), do: false
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `?(_entry)` - запись storage map/export/orphan результата.

### line 944: `defp delete_queue_task`

```elixir
defp delete_queue_task(%{entry_type: :directory, reason: :empty_archive_parent} = entry) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `entry` - запись storage map/export/orphan результата.

### line 952: `defp delete_queue_task`

```elixir
defp delete_queue_task(%{entry_type: :directory} = entry) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `entry` - запись storage map/export/orphan результата.

### line 959: `defp delete_queue_task`

```elixir
defp delete_queue_task(%{entry_type: :file} = entry) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `entry` - запись storage map/export/orphan результата.

### line 966: `defp delete_queue_task_base`

```elixir
defp delete_queue_task_base(entry) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `entry` - запись storage map/export/orphan результата.

### line 977: `defp maybe_put_delete_stop_path`

```elixir
defp maybe_put_delete_stop_path(task, stop_path) when is_binary(stop_path), do: Map.put(task, :stop_path, stop_path)
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `task` - задача export/orphan scan/delete или её идентификатор.
- `stop_path` - путь к archive/export/orphan файлу или директории.

### line 980: `defp maybe_put_delete_stop_path`

```elixir
defp maybe_put_delete_stop_path(task, _stop_path), do: task
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `task` - задача export/orphan scan/delete или её идентификатор.
- `_stop_path` - путь к archive/export/orphan файлу или директории.

### line 982: `defp rejected_delete_path`

```elixir
defp rejected_delete_path(%{path: path}) when is_binary(path), do: path
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 983: `defp rejected_delete_path`

```elixir
defp rejected_delete_path(_task), do: nil
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `_task` - задача export/orphan scan/delete или её идентификатор.

### line 985: `defp delete_plan_report`

```elixir
defp delete_plan_report( job, progress, processed_cameras, queued_dirs, queued_files, errors, status ) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `job` - задача export/orphan scan/delete или её идентификатор.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `processed_cameras` - имя камеры или camera-level запись archive map.
- `queued_dirs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `queued_files` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `errors` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1027: `defp empty_delete_plan_report`

```elixir
defp empty_delete_plan_report(%Config{} = config) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 1054: `defp planner_delete_final_stats`

```elixir
defp planner_delete_final_stats(%Config{} = config, started_at, started_monotonic_ms)
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `started_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_monotonic_ms` - временной диапазон архива/export.

### line 1072: `defp planner_delete_final_stats`

```elixir
defp planner_delete_final_stats(%Config{} = config, progress, status) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1096: `defp clear_planner_delete_job`

```elixir
defp clear_planner_delete_job(table, key) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1103: `defp normalize_slice_limit`

```elixir
defp normalize_slice_limit(value) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1104: `defp normalize_slice_limit`

```elixir
defp normalize_slice_limit(_value), do: 0
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1106: `defp start_delete_task`

```elixir
defp start_delete_task(config, key, table, inflight) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `inflight` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1115: `defp run_background_delete`

```elixir
defp run_background_delete(config, key, table, inflight) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `inflight` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1207: `defp normalize_delete_result`

```elixir
defp normalize_delete_result({:ok, {:ok, entry}}), do: {:ok, entry}
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `{:ok, {:ok, entry}}` - запись storage map/export/orphan результата.

### line 1208: `defp normalize_delete_result`

```elixir
defp normalize_delete_result({:ok, {:skip, entry}}), do: {:skip, entry}
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `{:ok, {:skip, entry}}` - запись storage map/export/orphan результата.

### line 1209: `defp normalize_delete_result`

```elixir
defp normalize_delete_result({:ok, {:error, entry}}), do: {:error, entry}
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `{:ok, {:error, entry}}` - запись storage map/export/orphan результата.

### line 1210: `defp normalize_delete_result`

```elixir
defp normalize_delete_result({:exit, reason}), do: {:error, %{error: inspect(reason), bytes: 0}}
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `{:exit, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1212: `defp delete_entry_with_progress`

```elixir
defp delete_entry_with_progress(table, key, entry) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - запись storage map/export/orphan результата.

### line 1222: `defp delete_entry_unless_active`

```elixir
defp delete_entry_unless_active(%{reason: :orphan_camera, name: name} = entry)
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `entry` - запись storage map/export/orphan результата.

### line 1231: `defp delete_entry_unless_active`

```elixir
defp delete_entry_unless_active(entry), do: delete_entry(entry)
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `entry` - запись storage map/export/orphan результата.

### line 1233: `defp active_camera_now`

```elixir
defp active_camera_now?(name) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(name) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1242: `defp update_delete_entry_started`

```elixir
defp update_delete_entry_started(table, key, entry) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - запись storage map/export/orphan результата.

### line 1248: `defp update_delete_entry_finished`

```elixir
defp update_delete_entry_finished(table, key, entry) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - запись storage map/export/orphan результата.

### line 1253: `defp active_delete_entry`

```elixir
defp active_delete_entry(entry, started_monotonic_ms) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `entry` - запись storage map/export/orphan результата.
- `started_monotonic_ms` - временной диапазон архива/export.

### line 1265: `defp update_delete_entry_progress`

```elixir
defp update_delete_entry_progress(table, key, entry, status) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - запись storage map/export/orphan результата.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1305: `defp update_delete_progress`

```elixir
defp update_delete_progress(table, key, fields) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fields` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1315: `defp update_deleted_kind`

```elixir
defp update_deleted_kind(progress, %{kind: :archive, bytes: bytes}) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1319: `defp update_deleted_kind`

```elixir
defp update_deleted_kind(progress, %{kind: :preview, bytes: bytes}) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1323: `defp update_deleted_kind`

```elixir
defp update_deleted_kind(progress, _entry), do: progress
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_entry` - запись storage map/export/orphan результата.

### line 1325: `defp update_deleted_type`

```elixir
defp update_deleted_type(progress, %{entry_type: :directory}) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1329: `defp update_deleted_type`

```elixir
defp update_deleted_type(progress, %{entry_type: :file}) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1333: `defp update_deleted_type`

```elixir
defp update_deleted_type(progress, _entry), do: progress
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_entry` - запись storage map/export/orphan результата.

### line 1335: `defp update_skipped_progress`

```elixir
defp update_skipped_progress(progress, :skip) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `:skip` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1339: `defp update_skipped_progress`

```elixir
defp update_skipped_progress(progress, _status), do: progress
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1341: `defp delete_concurrency`

```elixir
defp delete_concurrency(%Config{} = config, entries) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1354: `defp put_delete_progress_estimates`

```elixir
defp put_delete_progress_estimates(progress, now_ms) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1377: `defp delete_entry_rate`

```elixir
defp delete_entry_rate(completed, started_ms, now_ms \\ System.monotonic_time(:millisecond))
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `completed` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1379: `defp delete_entry_rate`

```elixir
defp delete_entry_rate(completed, started_ms, now_ms)
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `completed` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1385: `defp delete_entry_rate`

```elixir
defp delete_entry_rate(_completed, _started_ms, _now_ms), do: nil
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `_completed` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1387: `defp delete_eta_ms`

```elixir
defp delete_eta_ms(remaining, rate)
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `rate` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1392: `defp delete_eta_ms`

```elixir
defp delete_eta_ms(_remaining, _rate), do: nil
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `_remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_rate` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1394: `defp start_background_scan`

```elixir
defp start_background_scan(config, key) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1420: `defp start_scan_task`

```elixir
defp start_scan_task(config, key, table, inflight) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `inflight` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1429: `defp run_background_scan`

```elixir
defp run_background_scan(config, key, table, inflight) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `inflight` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1445: `defp failed_scan_stats`

```elixir
defp failed_scan_stats(%Config{} = config, inflight, error) do
```

**Роль.** возвращает статус/statistics для API/UI.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `inflight` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `error` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1468: `defp failed_delete_stats`

```elixir
defp failed_delete_stats(%Config{} = config, inflight, error) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `inflight` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `error` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1492: `defp inflight`

```elixir
defp inflight?(key), do: :ets.member(ensure_table(), {:inflight, key})
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(key)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1493: `defp delete_inflight`

```elixir
defp delete_inflight?(key), do: :ets.member(ensure_table(), {:delete, key})
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `?(key)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1495: `defp put_inflight_metadata`

```elixir
defp put_inflight_metadata(stats, key) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `stats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1501: `defp inflight_metadata`

```elixir
defp inflight_metadata(key) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1521: `defp delete_metadata`

```elixir
defp delete_metadata(key) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1540: `defp expose_active_delete_entries`

```elixir
defp expose_active_delete_entries(progress, key, now_ms) do
```

**Роль.** ищет или удаляет orphan archive данные.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1557: `defp cached_stats`

```elixir
defp cached_stats do
```

**Роль.** возвращает статус/statistics для API/UI.

**Параметры.**

- Нет явных параметров.

### line 1564: `defp put_cached_stats`

```elixir
defp put_cached_stats(key, stats) do
```

**Роль.** возвращает статус/statistics для API/UI.

**Параметры.**

- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1571: `defp fresh_cache`

```elixir
defp fresh_cache?(cached, key, now_ms, ttl_ms) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `?(cached, key, now_ms, ttl_ms) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1575: `defp cache_for_key`

```elixir
defp cache_for_key?(%{key: key}, key), do: true
```

**Роль.** строит или нормализует путь/ключ archive сущности.

**Параметры.**

- `?(%{key: key}, key)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1576: `defp cache_for_key`

```elixir
defp cache_for_key?(_cached, _key), do: false
```

**Роль.** строит или нормализует путь/ключ archive сущности.

**Параметры.**

- `?(_cached, _key)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1578: `defp cache_key`

```elixir
defp cache_key(%Config{} = config) do
```

**Роль.** строит или нормализует путь/ключ archive сущности.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 1588: `defp archive_roots`

```elixir
defp archive_roots(%Config{} = config) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 1597: `defp volume_roots`

```elixir
defp volume_roots(%Config{} = config) do
```

**Роль.** строит/обновляет карту storage coverage.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.

### line 1606: `defp active_camera_paths`

```elixir
defp active_camera_paths(root, active_names) do
```

**Роль.** строит или нормализует путь/ключ archive сущности.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1612: `defp loose_archive_file_reason`

```elixir
defp loose_archive_file_reason(name, path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - путь к archive/export/orphan файлу или директории.

### line 1625: `defp file_size_bytes`

```elixir
defp file_size_bytes(path) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `path` - путь к archive/export/orphan файлу или директории.

### line 1633: `defp entry_for_path`

```elixir
defp entry_for_path(kind, name, path, entry_type, bytes, reason) do
```

**Роль.** строит или нормализует путь/ключ archive сущности.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - путь к archive/export/orphan файлу или директории.
- `entry_type` - запись storage map/export/orphan результата.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1644: `defp ensure_table`

```elixir
defp ensure_table do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- Нет явных параметров.

### line 1659: `defp create_table`

```elixir
defp create_table do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- Нет явных параметров.

### line 1677: `defp parse_int`

```elixir
defp parse_int(nil), do: nil
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1679: `defp parse_int`

```elixir
defp parse_int(value) when is_binary(value) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
