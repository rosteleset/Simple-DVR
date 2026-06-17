# `SesameDvr.Retention.StartupExpiredHourScan`

Startup scan уже просроченных hours для быстрой постановки cleanup.

- Исходник: `lib/sesame_dvr/retention/startup_expired_hour_scan.ex`
- Функций/клауза: 48

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Startup scan уже просроченных hours для быстрой постановки cleanup. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в retention/delete pipeline.

## Функции

### line 23: `def enqueue_expired_hour_deletes`

```elixir
def enqueue_expired_hour_deletes( %Config{} = config, now_ms \\ System.system_time(:millisecond), opts \\ [] )
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 56: `defp do_enqueue_expired_hour_deletes`

```elixir
defp do_enqueue_expired_hour_deletes(%Config{} = config, now_ms, opts) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 95: `defp new_report`

```elixir
defp new_report(volumes) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level cleanup key.

### line 110: `defp scan_camera_volume`

```elixir
defp scan_camera_volume( report, %Volume{} = volume, camera_name, cutoff, batch_size, event_archive_policy ) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `cutoff` - timestamp/deadline/cutoff для retention или TTL логики.
- `batch_size` - очередь или batch элементов, обрабатываемых вместе.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 130: `defp scan_camera_volume`

```elixir
defp scan_camera_volume( report, _volume, _camera_name, _cutoff, _batch_size, _event_archive_policy ), do: report
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `_cutoff` - timestamp/deadline/cutoff для retention или TTL логики.
- `_batch_size` - очередь или batch элементов, обрабатываемых вместе.
- `_event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 140: `defp enqueue_tasks`

```elixir
defp enqueue_tasks(report, [], _batch_size), do: report
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_batch_size` - очередь или batch элементов, обрабатываемых вместе.

### line 142: `defp enqueue_tasks`

```elixir
defp enqueue_tasks(report, tasks, batch_size) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tasks` - задача cleanup/delete/rebuild или её идентификатор.
- `batch_size` - очередь или batch элементов, обрабатываемых вместе.

### line 168: `defp expired_hour_delete_tasks`

```elixir
defp expired_hour_delete_tasks(%Volume{} = volume, camera_path, cutoff, event_archive_policy) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_path` - имя камеры, camera config или camera-level cleanup key.
- `cutoff` - timestamp/deadline/cutoff для retention или TTL логики.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 179: `defp expired_year_hour_tasks`

```elixir
defp expired_year_hour_tasks(volume, camera_path, year_name, cutoff, event_archive_policy) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_path` - имя камеры, camera config или camera-level cleanup key.
- `year_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff` - timestamp/deadline/cutoff для retention или TTL логики.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 203: `defp expired_month_hour_tasks`

```elixir
defp expired_month_hour_tasks( volume, year_path, year_name, year, month_name, cutoff, event_archive_policy ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `year_path` - путь к archive/preview/timelapse файлу или директории.
- `year_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `year` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff` - timestamp/deadline/cutoff для retention или TTL логики.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 238: `defp expired_day_hour_tasks`

```elixir
defp expired_day_hour_tasks( volume, month_path, year_name, month_name, year, month, day_name, cutoff, event_archive_policy ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `month_path` - путь к archive/preview/timelapse файлу или директории.
- `year_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `year` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff` - timestamp/deadline/cutoff для retention или TTL логики.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 277: `defp expired_hour_task`

```elixir
defp expired_hour_task( volume, day_path, year_name, month_name, day_name, year, month, day, hour_name, cutoff, event_archive_policy ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `day_path` - путь к archive/preview/timelapse файлу или директории.
- `year_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `year` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_name` - hour key/path или hour-level retention/index record.
- `cutoff` - timestamp/deadline/cutoff для retention или TTL логики.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 317: `defp merge_task_accumulators`

```elixir
defp merge_task_accumulators(accumulators) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `accumulators` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 327: `defp date_prefix_expired_or_boundary`

```elixir
defp date_prefix_expired_or_boundary?(year, month, cutoff) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(year, month, cutoff) do` - timestamp/deadline/cutoff для retention или TTL логики.

### line 331: `defp date_prefix_expired_or_boundary`

```elixir
defp date_prefix_expired_or_boundary?(year, month, day, cutoff) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(year, month, day, cutoff) do` - timestamp/deadline/cutoff для retention или TTL логики.

### line 336: `defp hour_fully_expired`

```elixir
defp hour_fully_expired?(year, month, day, hour, cutoff) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(year, month, day, hour, cutoff) do` - hour key/path или hour-level retention/index record.

### line 344: `defp cutoff_datetime`

```elixir
defp cutoff_datetime(cutoff_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 360: `defp effective_retention_days`

```elixir
defp effective_retention_days(configured_days, license_limit_days) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `configured_days` - runtime/configuration snapshot, влияющий на retention cycle.
- `license_limit_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 379: `defp valid_retention_days`

```elixir
defp valid_retention_days?(days), do: is_number(days) and days >= 0
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(days)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 381: `defp event_archive_policy`

```elixir
defp event_archive_policy(%Camera{event_archive_retention_enabled: true} = camera, cutoff_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `camera` - имя камеры, camera config или camera-level cleanup key.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 406: `defp event_archive_policy`

```elixir
defp event_archive_policy(_camera, _cutoff_ms), do: %{protected_hour_keys: MapSet.new()}
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_camera` - имя камеры, camera config или camera-level cleanup key.
- `_cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 408: `defp event_archive_ranges`

```elixir
defp event_archive_ranges(camera_name, from_ms, cutoff_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `from_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 423: `defp event_archive_apply_duration_budget`

```elixir
defp event_archive_apply_duration_budget(ranges, max_duration_ms)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 440: `defp event_archive_apply_duration_budget`

```elixir
defp event_archive_apply_duration_budget(ranges, _max_duration_ms), do: ranges
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_max_duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 442: `defp event_archive_protected_hour_keys`

```elixir
defp event_archive_protected_hour_keys(ranges, from_ms, cutoff_ms) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 448: `defp event_archive_hour_keys_for_range`

```elixir
defp event_archive_hour_keys_for_range( %{from_ms: range_from_ms, to_ms: range_to_ms}, from_ms, cutoff_ms ) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 469: `defp hour_key_from_unix_ms`

```elixir
defp hour_key_from_unix_ms(unix_ms) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 485: `defp event_archive_hour_protected`

```elixir
defp event_archive_hour_protected?(%{protected_hour_keys: protected_hour_keys}, hour_key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(%{protected_hour_keys: protected_hour_keys}, hour_key) do` - hour key/path или hour-level retention/index record.

### line 489: `defp event_archive_hour_protected`

```elixir
defp event_archive_hour_protected?(_policy, _hour_key), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_policy, _hour_key)` - hour key/path или hour-level retention/index record.

### line 491: `defp retention_duration_ms`

```elixir
defp retention_duration_ms(value) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 498: `defp pad_int`

```elixir
defp pad_int(value, size) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - размер данных/лимит в байтах или счётчик объёма.

### line 504: `defp parse_fixed_int`

```elixir
defp parse_fixed_int(value, size) when is_binary(value) and byte_size(value) == size do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - размер данных/лимит в байтах или счётчик объёма.

### line 511: `defp parse_fixed_int`

```elixir
defp parse_fixed_int(_value, _size), do: :error
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_size` - размер данных/лимит в байтах или счётчик объёма.

### line 513: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 520: `defp dir`

```elixir
defp dir?(path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(path) do` - путь к archive/preview/timelapse файлу или директории.

### line 527: `defp volume_key`

```elixir
defp volume_key(%Volume{id: id}) when is_binary(id) and id != "", do: {:volume, id}
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level cleanup key.

### line 528: `defp volume_key`

```elixir
defp volume_key(%Volume{root: root}) when is_binary(root), do: {:path, Path.expand(root)}
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level cleanup key.

### line 529: `defp volume_key`

```elixir
defp volume_key(_volume), do: :unknown
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.

### line 531: `defp enqueue_batch_size`

```elixir
defp enqueue_batch_size(opts) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 537: `defp normalize_positive_int`

```elixir
defp normalize_positive_int(value, _default) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 539: `defp normalize_positive_int`

```elixir
defp normalize_positive_int(value, default) when is_binary(value) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 546: `defp normalize_positive_int`

```elixir
defp normalize_positive_int(_value, default), do: default
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 548: `defp startup_expired_hour_scan_enabled`

```elixir
defp startup_expired_hour_scan_enabled?(opts) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(opts) do` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 565: `defp truthy`

```elixir
defp truthy?(value) when value in [true, 1, "1", "true", "TRUE", "yes", "YES"], do: true
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 566: `defp truthy`

```elixir
defp truthy?(_value), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 568: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_ms), do: max(System.monotonic_time(:millisecond) - started_ms, 0)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 570: `defp log_report`

```elixir
defp log_report(%{enabled: true} = report) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 582: `defp log_report`

```elixir
defp log_report(_report), do: :ok
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
