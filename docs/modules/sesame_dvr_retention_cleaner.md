# `SesameDvr.Retention.Cleaner`

Вычисляет expired archive/preview/timelapse candidates и ставит физическое удаление.

- Исходник: `lib/sesame_dvr/retention/cleaner.ex`
- Функций/клауза: 461

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Вычисляет expired archive/preview/timelapse candidates и ставит физическое удаление. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в retention/delete pipeline.

## Функции

### line 84: `def warm_retention_catalog_cache`

```elixir
def warm_retention_catalog_cache(%Config{} = config, opts \\ []) when is_list(opts) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 105: `def cleanup`

```elixir
def cleanup(dvr_root, cameras) when is_binary(dvr_root) and is_list(cameras) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `dvr_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cameras` - имя камеры, camera config или camera-level cleanup key.

### line 109: `def cleanup`

```elixir
def cleanup(%Config{} = config, now_ms) when is_integer(now_ms) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 113: `def cleanup`

```elixir
def cleanup(%Config{} = config, now_ms, opts) when is_integer(now_ms) and is_list(opts) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 118: `def cleanup`

```elixir
def cleanup(dvr_root, cameras, now_ms) when is_integer(now_ms) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `dvr_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cameras` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 129: `def ensure_retention_catalog_cache`

```elixir
def ensure_retention_catalog_cache! do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `! do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 135: `def retention_catalog_cache_stats`

```elixir
def retention_catalog_cache_stats do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 203: `defp retention_catalog_cache_buckets`

```elixir
defp retention_catalog_cache_buckets(table_stats, values, camera, runtime) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table_stats` - структура runtime counters/timings для Dashboard/API.
- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - имя камеры, camera config или camera-level cleanup key.
- `runtime` - timestamp/deadline/cutoff для retention или TTL логики.

### line 262: `defp retention_catalog_cache_lookup_stats`

```elixir
defp retention_catalog_cache_lookup_stats(hits, misses, expired, empty \\ 0) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hits` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `misses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expired` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `empty` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 275: `defp retention_catalog_cache_counter_values`

```elixir
defp retention_catalog_cache_counter_values do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 311: `defp retention_catalog_cache_table_stats`

```elixir
defp retention_catalog_cache_table_stats do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 412: `defp retention_catalog_cache_empty_table_stats`

```elixir
defp retention_catalog_cache_empty_table_stats(running?) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `running?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 434: `defp retention_catalog_cache_sampled_memory_bytes`

```elixir
defp retention_catalog_cache_sampled_memory_bytes(_table, _match_spec, entries)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_match_spec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 438: `defp retention_catalog_cache_sampled_memory_bytes`

```elixir
defp retention_catalog_cache_sampled_memory_bytes(table, match_spec, entries) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `match_spec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 458: `defp estimate_retention_catalog_cache_memory_from_sample`

```elixir
defp estimate_retention_catalog_cache_memory_from_sample([], _entries), do: 0
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 460: `defp estimate_retention_catalog_cache_memory_from_sample`

```elixir
defp estimate_retention_catalog_cache_memory_from_sample(sample, entries)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `sample` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 467: `defp estimate_retention_catalog_cache_memory_from_sample`

```elixir
defp estimate_retention_catalog_cache_memory_from_sample(_sample, _entries), do: 0
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_sample` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 470: `defp retention_catalog_cache_info`

```elixir
defp retention_catalog_cache_info(table, key) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 477: `defp retention_catalog_cache_select_count`

```elixir
defp retention_catalog_cache_select_count(table, match_spec) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `match_spec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 485: `defp retention_catalog_has_camera_worksets`

```elixir
defp retention_catalog_has_camera_worksets?(table, key) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(table, key) do` - ключ или идентификатор cleanup/index/delete сущности.

### line 497: `defp retention_catalog_cache_counters`

```elixir
defp retention_catalog_cache_counters do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 509: `defp retention_catalog_cache_counter_value`

```elixir
defp retention_catalog_cache_counter_value(key) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 513: `defp increment_retention_catalog_cache_counter`

```elixir
defp increment_retention_catalog_cache_counter(key, amount \\ 1)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `amount` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 515: `defp increment_retention_catalog_cache_counter`

```elixir
defp increment_retention_catalog_cache_counter(_key, amount)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_key` - ключ или идентификатор cleanup/index/delete сущности.
- `amount` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 519: `defp increment_retention_catalog_cache_counter`

```elixir
defp increment_retention_catalog_cache_counter(key, amount) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `amount` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 529: `defp note_retention_catalog_cache_load`

```elixir
defp note_retention_catalog_cache_load(result, started_at_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 539: `defp put_retention_catalog_cache_counter`

```elixir
defp put_retention_catalog_cache_counter(key, value) when is_integer(value) and value >= 0 do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 549: `defp update_retention_catalog_cache_max_counter`

```elixir
defp update_retention_catalog_cache_max_counter(key, value)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 561: `defp percent_or_nil`

```elixir
defp percent_or_nil(_part, total) when not is_number(total) or total <= 0, do: nil
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_part` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 562: `defp percent_or_nil`

```elixir
defp percent_or_nil(part, total), do: part / total * 100.0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `part` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 564: `defp estimated_saved_ms_total`

```elixir
defp estimated_saved_ms_total(_hits, nil), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_hits` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 565: `defp estimated_saved_ms_total`

```elixir
defp estimated_saved_ms_total(hits, load_avg_ms), do: round(hits * load_avg_ms)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `hits` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `load_avg_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 568: `defp retention_catalog_cache_counter_index`

```elixir
defp retention_catalog_cache_counter_index(unquote(key)), do: unquote(index)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `unquote` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 571: `def cleanup_with_report`

```elixir
def cleanup_with_report(%Config{} = config, now_ms) when is_integer(now_ms) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 575: `def cleanup_with_report`

```elixir
def cleanup_with_report(%Config{} = config, now_ms, opts)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 580: `defp cleanup_storage_with_report`

```elixir
defp cleanup_storage_with_report(%Config{} = config, now_ms, opts) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 631: `defp cleanup_storage_camera_with_report`

```elixir
defp cleanup_storage_camera_with_report( storage_volumes, %Camera{} = camera, now_ms, retention_days_limit, status_by_id, active_paths_by_volume_camera, retention_catalogs, filesystem_fallback?, opts )
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `storage_volumes` - storage volume, volume id/root или volume-level cleanup key.
- `camera` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_days_limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status_by_id` - ключ или идентификатор cleanup/index/delete сущности.
- `active_paths_by_volume_camera` - имя камеры, camera config или camera-level cleanup key.
- `retention_catalogs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 682: `defp cleanup_storage_camera_volumes`

```elixir
defp cleanup_storage_camera_volumes( storage_volumes, %Camera{} = camera, now_ms, retention_days, retention_ms, status_by_id, active_paths_by_volume_camera, retention_catalogs, filesystem_fallback?, opts ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `storage_volumes` - storage volume, volume id/root или volume-level cleanup key.
- `camera` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status_by_id` - ключ или идентификатор cleanup/index/delete сущности.
- `active_paths_by_volume_camera` - имя камеры, camera config или camera-level cleanup key.
- `retention_catalogs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 739: `defp cleanup_storage_volume_placement`

```elixir
defp cleanup_storage_volume_placement( volume, %Camera{} = camera, now_ms, retention_days, retention_ms, status_by_id, active_paths_by_volume_camera, retention_catalogs, filesystem_fallback?, opts ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status_by_id` - ключ или идентификатор cleanup/index/delete сущности.
- `active_paths_by_volume_camera` - имя камеры, camera config или camera-level cleanup key.
- `retention_catalogs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 790: `def cleanup_previews`

```elixir
def cleanup_previews(previews_root, cameras) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `previews_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cameras` - имя камеры, camera config или camera-level cleanup key.

### line 794: `def cleanup_previews`

```elixir
def cleanup_previews(previews_root, cameras, now_ms) when is_integer(now_ms) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `previews_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cameras` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 799: `def cleanup_previews_with_report`

```elixir
def cleanup_previews_with_report(previews_root, cameras, now_ms, opts \\ [])
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `previews_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cameras` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 820: `defp cleanup_camera`

```elixir
defp cleanup_camera(dvr_root, %Camera{} = camera, now_ms, retention_days_limit) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `dvr_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_days_limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 830: `defp cleanup_camera_with_retention`

```elixir
defp cleanup_camera_with_retention( dvr_root, %Camera{name: camera_name}, now_ms, retention_days ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `dvr_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%Camera{}` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 864: `defp cleanup_preview_camera`

```elixir
defp cleanup_preview_camera( previews_root, %Camera{} = camera, now_ms, retention_days_limit, opts ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `previews_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_days_limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 880: `defp cleanup_preview_camera_with_retention`

```elixir
defp cleanup_preview_camera_with_retention( previews_root, %Camera{name: camera_name}, now_ms, retention_days, opts ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `previews_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%Camera{}` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 923: `defp effective_retention_days`

```elixir
defp effective_retention_days(configured_days, license_limit_days) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `configured_days` - runtime/configuration snapshot, влияющий на retention cycle.
- `license_limit_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 942: `defp valid_retention_days`

```elixir
defp valid_retention_days?(days), do: is_number(days) and days >= 0
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(days)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 944: `defp cleanup_archive_hour`

```elixir
defp cleanup_archive_hour(%{hour_key: hour_key, path: hour_path}, retention_ms, now_ms, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 964: `defp cleanup_storage_volume_camera`

```elixir
defp cleanup_storage_volume_camera( volume, %Camera{name: camera_name} = camera, now_ms, _retention_days, retention_ms, active_paths, retention_catalog, filesystem_fallback?, opts ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_paths` - путь к archive/preview/timelapse файлу или директории.
- `retention_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1062: `defp refresh_storage_preview_indexes`

```elixir
defp refresh_storage_preview_indexes(_volume, _camera_name, %{deleted?: false} = result) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1066: `defp refresh_storage_preview_indexes`

```elixir
defp refresh_storage_preview_indexes( _volume, _camera_name, %{index_flush_mode: :async} = result ) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1074: `defp refresh_storage_preview_indexes`

```elixir
defp refresh_storage_preview_indexes(volume, camera_name, result) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1098: `defp put_preview_index_update_result`

```elixir
defp put_preview_index_update_result(:ok, result), do: result
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `:ok` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1100: `defp put_preview_index_update_result`

```elixir
defp put_preview_index_update_result({:error, reason}, result) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `{:error, reason}` - причина pause/failure/retry или ошибка операции.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1106: `defp put_preview_index_update_result`

```elixir
defp put_preview_index_update_result(_other, result), do: result
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1108: `defp event_archive_retention_policy`

```elixir
defp event_archive_retention_policy( %Camera{event_archive_retention_enabled: true} = camera, now_ms, retention_ms )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `camera` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1139: `defp event_archive_retention_policy`

```elixir
defp event_archive_retention_policy(_camera, _now_ms, _retention_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_camera` - имя камеры, camera config или camera-level cleanup key.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1143: `defp retention_duration_ms`

```elixir
defp retention_duration_ms(value) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1150: `defp event_archive_policy_with_ranges`

```elixir
defp event_archive_policy_with_ranges( %{enabled?: true} = policy, hour_dirs, _volume, camera_name )
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_dirs` - hour key/path или hour-level retention/index record.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 1165: `defp event_archive_policy_with_ranges`

```elixir
defp event_archive_policy_with_ranges(policy, _hour_dirs, _volume, _camera_name), do: policy
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_hour_dirs` - hour key/path или hour-level retention/index record.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 1167: `defp event_archive_ranges_from_motion_store`

```elixir
defp event_archive_ranges_from_motion_store(hour_dirs, %{enabled?: true} = policy, camera_name)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `hour_dirs` - hour key/path или hour-level retention/index record.
- `policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 1193: `defp event_archive_ranges_from_motion_store`

```elixir
defp event_archive_ranges_from_motion_store(_hour_dirs, _policy, _camera_name), do: []
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_hour_dirs` - hour key/path или hour-level retention/index record.
- `_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 1195: `defp event_archive_hour_dir_bytes`

```elixir
defp event_archive_hour_dir_bytes(%{metadata: %{bytes: bytes}}) when is_integer(bytes), do: bytes
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1198: `defp event_archive_hour_dir_bytes`

```elixir
defp event_archive_hour_dir_bytes(_hour_dir), do: nil
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_hour_dir` - hour key/path или hour-level retention/index record.

### line 1200: `defp event_archive_apply_budgets`

```elixir
defp event_archive_apply_budgets(ranges, %{ max_duration_ms: max_duration_ms, max_bytes: max_bytes }) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1235: `defp event_archive_hour_protected`

```elixir
defp event_archive_hour_protected?(%{enabled?: true} = policy, from_ms, to_ms)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(%{enabled?: true}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1244: `defp event_archive_hour_protected`

```elixir
defp event_archive_hour_protected?(_policy, _from_ms, _to_ms), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_policy, _from_ms, _to_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1246: `defp event_archive_segment_protected`

```elixir
defp event_archive_segment_protected?( %{enabled?: true}, event_ranges, segment_unix_ms, segment_duration_ms )
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?( %{enabled?: true}, event_ranges, segment_unix_ms, segment_duration_ms )` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1257: `defp event_archive_segment_protected`

```elixir
defp event_archive_segment_protected?( _policy, _event_ranges, _segment_unix_ms, _segment_duration_ms ), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?( _policy, _event_ranges, _segment_unix_ms, _segment_duration_ms )` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1265: `defp event_archive_ranges_for_hour`

```elixir
defp event_archive_ranges_for_hour(%{enabled?: true} = policy, hour_path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_path` - hour key/path или hour-level retention/index record.

### line 1271: `defp event_archive_ranges_for_hour`

```elixir
defp event_archive_ranges_for_hour(_policy, _hour_path), do: []
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_hour_path` - hour key/path или hour-level retention/index record.

### line 1273: `defp event_archive_ranges_for_policy_window`

```elixir
defp event_archive_ranges_for_policy_window(ranges, %{enabled?: true} = policy) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1285: `defp event_archive_ranges_for_policy_window`

```elixir
defp event_archive_ranges_for_policy_window(_ranges, _policy), do: []
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1287: `defp normalize_event_archive_ranges`

```elixir
defp normalize_event_archive_ranges(ranges) when is_list(ranges) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1306: `defp normalize_event_archive_ranges`

```elixir
defp normalize_event_archive_ranges(_ranges), do: []
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1308: `defp event_archive_intersects`

```elixir
defp event_archive_intersects?(%{from_ms: from_ms, to_ms: to_ms}, left_ms, right_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(%{from_ms: from_ms, to_ms: to_ms}, left_ms, right_ms) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1312: `defp retention_catalogs_by_volume`

```elixir
defp retention_catalogs_by_volume(volumes, opts) when is_list(volumes) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level cleanup key.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1327: `defp do_warm_retention_catalog_cache`

```elixir
defp do_warm_retention_catalog_cache(%Config{} = config, opts, started_at_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `started_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1387: `defp maybe_order_warm_retention_catalog_targets`

```elixir
defp maybe_order_warm_retention_catalog_targets(targets, %Config{} = config, opts) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `targets` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1396: `defp order_warm_retention_catalog_targets`

```elixir
defp order_warm_retention_catalog_targets(targets, %Config{cameras: cameras}, opts)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `targets` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%Config{}` - runtime/configuration snapshot, влияющий на retention cycle.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1441: `defp order_warm_retention_catalog_targets`

```elixir
defp order_warm_retention_catalog_targets(targets, _config, _opts), do: targets
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `targets` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_config` - runtime/configuration snapshot, влияющий на retention cycle.
- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1443: `defp maybe_take_unique_cameras`

```elixir
defp maybe_take_unique_cameras(camera_names, max_unique)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `camera_names` - имя камеры, camera config или camera-level cleanup key.
- `max_unique` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1448: `defp maybe_take_unique_cameras`

```elixir
defp maybe_take_unique_cameras(camera_names, _max_unique), do: camera_names
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `camera_names` - имя камеры, camera config или camera-level cleanup key.
- `_max_unique` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1450: `defp normalize_warmup_cursor`

```elixir
defp normalize_warmup_cursor(cursor, total)
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1457: `defp normalize_warmup_cursor`

```elixir
defp normalize_warmup_cursor(_cursor, _total), do: 0
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `_cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1459: `defp normalize_non_negative_int`

```elixir
defp normalize_non_negative_int(value, _default) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1462: `defp normalize_non_negative_int`

```elixir
defp normalize_non_negative_int(_value, default), do: default
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1464: `defp warmup_volume_id`

```elixir
defp warmup_volume_id(%{id: id}) when is_binary(id), do: id
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1465: `defp warmup_volume_id`

```elixir
defp warmup_volume_id(%{name: name}) when is_binary(name), do: name
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1466: `defp warmup_volume_id`

```elixir
defp warmup_volume_id(%{root: root}) when is_binary(root), do: root
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1467: `defp warmup_volume_id`

```elixir
defp warmup_volume_id(_volume), do: ""
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.

### line 1469: `defp warm_retention_catalog_volume`

```elixir
defp warm_retention_catalog_volume(volume, camera_ttl_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 1483: `defp warm_retention_catalog_cameras`

```elixir
defp warm_retention_catalog_cameras([], _opts) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1487: `defp warm_retention_catalog_cameras`

```elixir
defp warm_retention_catalog_cameras(targets, opts) when is_list(targets) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `targets` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1531: `defp warm_retention_catalog_camera`

```elixir
defp warm_retention_catalog_camera({volume, catalog, camera_name, summary}) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `{volume, catalog, camera_name, summary}` - имя камеры, camera config или camera-level cleanup key.

### line 1555: `defp retention_catalog_summary_edge_hour_keys`

```elixir
defp retention_catalog_summary_edge_hour_keys(summary) when is_map(summary) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1584: `defp retention_catalog_summary_edge_hour_keys`

```elixir
defp retention_catalog_summary_edge_hour_keys(_summary), do: []
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1586: `defp legacy_second_unix_to_ms`

```elixir
defp legacy_second_unix_to_ms(value) when is_integer(value) and value >= 0, do: value * 1_000
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1587: `defp legacy_second_unix_to_ms`

```elixir
defp legacy_second_unix_to_ms(_value), do: nil
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1589: `defp retention_catalog_hour_key_from_unix_ms`

```elixir
defp retention_catalog_hour_key_from_unix_ms(unix_ms)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1600: `defp retention_catalog_hour_key_from_unix_ms`

```elixir
defp retention_catalog_hour_key_from_unix_ms(_unix_ms), do: nil
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1602: `defp retention_catalog_lookup_enabled`

```elixir
defp retention_catalog_lookup_enabled?(opts) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(opts) do` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1615: `defp retention_filesystem_fallback_enabled`

```elixir
defp retention_filesystem_fallback_enabled?(opts) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(opts) do` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1628: `defp put_retention_directory_delete_queue_budget`

```elixir
defp put_retention_directory_delete_queue_budget(opts, storage_volumes) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `storage_volumes` - storage volume, volume id/root или volume-level cleanup key.

### line 1640: `defp new_retention_directory_delete_queue_budget`

```elixir
defp new_retention_directory_delete_queue_budget(storage_volumes) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `storage_volumes` - storage volume, volume id/root или volume-level cleanup key.

### line 1668: `defp new_atomic_budget`

```elixir
defp new_atomic_budget(limit) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1674: `defp fair_retention_storage_volumes`

```elixir
defp fair_retention_storage_volumes(storage_volumes, camera_name)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `storage_volumes` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 1679: `defp fair_retention_storage_volumes`

```elixir
defp fair_retention_storage_volumes(storage_volumes, _camera_name), do: storage_volumes
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `storage_volumes` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 1681: `defp rotate_list`

```elixir
defp rotate_list([], _offset), do: []
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1683: `defp rotate_list`

```elixir
defp rotate_list(list, offset) when is_list(list) and is_integer(offset) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `list` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1690: `defp retention_delete_mode`

```elixir
defp retention_delete_mode(opts) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1698: `defp retention_index_flush_mode`

```elixir
defp retention_index_flush_mode(opts) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 1706: `defp cached_retention_catalog`

```elixir
defp cached_retention_catalog(volume, _now_ms, ttl_ms, camera_ttl_ms) when ttl_ms <= 0 do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 1710: `defp cached_retention_catalog`

```elixir
defp cached_retention_catalog(volume, now_ms, ttl_ms, camera_ttl_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 1730: `defp retention_catalog_handle`

```elixir
defp retention_catalog_handle(key, volume, camera_ttl_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 1734: `def record_retention_catalog_deleted_hours`

```elixir
def record_retention_catalog_deleted_hours(%Volume{} = volume, camera_name, hour_keys)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_keys` - hour key/path или hour-level retention/index record.

### line 1770: `def record_retention_catalog_deleted_hours`

```elixir
def record_retention_catalog_deleted_hours(_volume, _camera_name, _hour_keys), do: :ok
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `_hour_keys` - hour key/path или hour-level retention/index record.

### line 1772: `defp retention_catalog_cache_active`

```elixir
defp retention_catalog_cache_active?(table, key) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(table, key) do` - ключ или идентификатор cleanup/index/delete сущности.

### line 1779: `defp retention_catalog_meta_key`

```elixir
defp retention_catalog_meta_key(key), do: {:meta, key}
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 1780: `defp retention_catalog_camera_key`

```elixir
defp retention_catalog_camera_key(key, camera_name), do: {:camera, key, camera_name}
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 1782: `defp retention_catalog_changed_hours_key`

```elixir
defp retention_catalog_changed_hours_key(key, camera_name), do: {:changed_hours, key, camera_name}
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 1785: `defp retention_catalog_hour_key`

```elixir
defp retention_catalog_hour_key(key, camera_name, hour_key), do: {:hour, key, camera_name, hour_key}
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_key` - hour key/path или hour-level retention/index record.

### line 1788: `defp retention_catalog_known_camera_key`

```elixir
defp retention_catalog_known_camera_key(key, camera_name), do: {:known_camera, key, camera_name}
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 1790: `defp retention_catalog_deleted_hours_key`

```elixir
defp retention_catalog_deleted_hours_key(key, camera_name), do: {:deleted_hours, key, camera_name}
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 1793: `defp update_retention_catalog_cache`

```elixir
defp update_retention_catalog_cache(%{volume: volume} = change, hour_updates)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `change` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_updates` - hour key/path или hour-level retention/index record.

### line 1838: `defp apply_retention_catalog_cache_deletes`

```elixir
defp apply_retention_catalog_cache_deletes(table, key, deletes_by_camera, now_ms, camera_ttl_ms)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `deletes_by_camera` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 1877: `defp apply_retention_catalog_cache_upserts`

```elixir
defp apply_retention_catalog_cache_upserts( table, key, volume, hour_updates, now_ms, camera_ttl_ms, edge_workset_ttl_ms )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `hour_updates` - hour key/path или hour-level retention/index record.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.
- `edge_workset_ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1923: `defp normalize_retention_catalog_hour_keys`

```elixir
defp normalize_retention_catalog_hour_keys(%MapSet{} = hour_keys), do: MapSet.to_list(hour_keys)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hour_keys` - hour key/path или hour-level retention/index record.

### line 1924: `defp normalize_retention_catalog_hour_keys`

```elixir
defp normalize_retention_catalog_hour_keys(hour_keys) when is_list(hour_keys), do: hour_keys
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hour_keys` - hour key/path или hour-level retention/index record.

### line 1925: `defp normalize_retention_catalog_hour_keys`

```elixir
defp normalize_retention_catalog_hour_keys(hour_key) when is_binary(hour_key), do: [hour_key]
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hour_key` - hour key/path или hour-level retention/index record.

### line 1926: `defp normalize_retention_catalog_hour_keys`

```elixir
defp normalize_retention_catalog_hour_keys(_other), do: []
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1928: `defp retention_catalog_cache_placement`

```elixir
defp retention_catalog_cache_placement(volume, %{ hour_key: hour_key, hour_path: hour_path, hour_index: hour_index }) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1960: `defp drop_nil_map_values`

```elixir
defp drop_nil_map_values(map) when is_map(map) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1966: `defp retention_catalog_cache_hour_path`

```elixir
defp retention_catalog_cache_hour_path(%{root: root}, hour_path)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_path` - hour key/path или hour-level retention/index record.

### line 1971: `defp retention_catalog_cache_hour_path`

```elixir
defp retention_catalog_cache_hour_path(_volume, hour_path), do: hour_path
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `hour_path` - hour key/path или hour-level retention/index record.

### line 1973: `def clear_retention_catalog_cache`

```elixir
def clear_retention_catalog_cache(volume) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 1980: `defp enqueue_catalog_repair`

```elixir
defp enqueue_catalog_repair(volume, camera_name, reason) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `reason` - причина pause/failure/retry или ошибка операции.

### line 1990: `defp ensure_retention_catalog_cache_table`

```elixir
defp ensure_retention_catalog_cache_table do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 2010: `defp retention_catalog_cache_ttl_ms`

```elixir
defp retention_catalog_cache_ttl_ms do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 2018: `defp retention_catalog_camera_cache_ttl_ms`

```elixir
defp retention_catalog_camera_cache_ttl_ms do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 2026: `defp retention_catalog_edge_workset_ttl_ms`

```elixir
defp retention_catalog_edge_workset_ttl_ms(camera_ttl_ms)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 2031: `defp retention_catalog_edge_workset_ttl_ms`

```elixir
defp retention_catalog_edge_workset_ttl_ms(_camera_ttl_ms), do: 0
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 2033: `defp retention_catalog_edge_cache_ttl_ms`

```elixir
defp retention_catalog_edge_cache_ttl_ms do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 2042: `defp retention_catalog_cache_max_bytes`

```elixir
defp retention_catalog_cache_max_bytes do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 2049: `defp retention_catalog_cache_prune_batch`

```elixir
defp retention_catalog_cache_prune_batch do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 2056: `defp put_retention_catalog_known_summary`

```elixir
defp put_retention_catalog_known_summary(table, key, true) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2067: `defp put_retention_catalog_known_summary`

```elixir
defp put_retention_catalog_known_summary(table, key, summary) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2072: `defp retention_catalog_known_summary`

```elixir
defp retention_catalog_known_summary(summary) when is_map(summary) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2086: `defp retention_catalog_known_summary`

```elixir
defp retention_catalog_known_summary(_summary), do: true
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2088: `defp put_retention_catalog_changed_hour`

```elixir
defp put_retention_catalog_changed_hour( _table, _changed_hours_key, _hour_key, _placement, _now_ms, ttl_ms )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_changed_hours_key` - hour key/path или hour-level retention/index record.
- `_hour_key` - hour key/path или hour-level retention/index record.
- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2099: `defp put_retention_catalog_changed_hour`

```elixir
defp put_retention_catalog_changed_hour( table, changed_hours_key, hour_key, placement, now_ms, ttl_ms )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `changed_hours_key` - hour key/path или hour-level retention/index record.
- `hour_key` - hour key/path или hour-level retention/index record.
- `placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2122: `defp put_retention_catalog_changed_hour`

```elixir
defp put_retention_catalog_changed_hour( _table, _changed_hours_key, _hour_key, _placement, _now_ms, _ttl_ms ), do: :ok
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_changed_hours_key` - hour key/path или hour-level retention/index record.
- `_hour_key` - hour key/path или hour-level retention/index record.
- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2132: `defp put_retention_catalog_changed_hours`

```elixir
defp put_retention_catalog_changed_hours(table, changed_hours_key, hours, now_ms)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `changed_hours_key` - hour key/path или hour-level retention/index record.
- `hours` - hour key/path или hour-level retention/index record.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 2142: `defp load_retention_catalog_changed_hour_entries`

```elixir
defp load_retention_catalog_changed_hour_entries(table, changed_hours_key) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `changed_hours_key` - hour key/path или hour-level retention/index record.

### line 2159: `defp put_retention_catalog_camera_workset`

```elixir
defp put_retention_catalog_camera_workset(_table, _camera_key, _hours, _now_ms, ttl_ms)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera_key` - имя камеры, camera config или camera-level cleanup key.
- `_hours` - hour key/path или hour-level retention/index record.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2164: `defp put_retention_catalog_camera_workset`

```elixir
defp put_retention_catalog_camera_workset(table, camera_key, hours, now_ms, ttl_ms)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_key` - имя камеры, camera config или camera-level cleanup key.
- `hours` - hour key/path или hour-level retention/index record.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2176: `defp mark_retention_catalog_pending_delete_hours`

```elixir
defp mark_retention_catalog_pending_delete_hours( volume, camera_name, %{ delete_mode: :async, delete_queue_flushed?: true, pending_hour_keys: pending_hour_keys } )
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2225: `defp mark_retention_catalog_pending_delete_hours`

```elixir
defp mark_retention_catalog_pending_delete_hours(_volume, _camera_name, _result), do: :ok
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2227: `defp mark_retention_catalog_placements_delete_pending`

```elixir
defp mark_retention_catalog_placements_delete_pending(placements) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `placements` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2239: `defp update_retention_catalog_camera_workset_deletes`

```elixir
defp update_retention_catalog_camera_workset_deletes( _table, _camera_key, [], _now_ms, _ttl_ms ), do: :ok
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera_key` - имя камеры, camera config или camera-level cleanup key.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2248: `defp update_retention_catalog_camera_workset_deletes`

```elixir
defp update_retention_catalog_camera_workset_deletes( table, camera_key, hour_keys, now_ms, ttl_ms )
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_key` - имя камеры, camera config или camera-level cleanup key.
- `hour_keys` - hour key/path или hour-level retention/index record.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2276: `defp update_retention_catalog_camera_workset_upsert`

```elixir
defp update_retention_catalog_camera_workset_upsert( table, camera_key, hour_key, placement, now_ms, ttl_ms )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_key` - имя камеры, camera config или camera-level cleanup key.
- `hour_key` - hour key/path или hour-level retention/index record.
- `placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2310: `defp update_retention_catalog_camera_workset_upsert`

```elixir
defp update_retention_catalog_camera_workset_upsert( _table, _camera_key, _hour_key, _placement, _now_ms, _ttl_ms ), do: :ok
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera_key` - имя камеры, camera config или camera-level cleanup key.
- `_hour_key` - hour key/path или hour-level retention/index record.
- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2320: `defp put_retention_catalog_deleted_hours`

```elixir
defp put_retention_catalog_deleted_hours(_table, _deleted_hours_key, [], _now_ms, _ttl_ms), do: :ok
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_deleted_hours_key` - hour key/path или hour-level retention/index record.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2323: `defp put_retention_catalog_deleted_hours`

```elixir
defp put_retention_catalog_deleted_hours(table, deleted_hours_key, hour_keys, now_ms, ttl_ms)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `deleted_hours_key` - hour key/path или hour-level retention/index record.
- `hour_keys` - hour key/path или hour-level retention/index record.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2357: `defp drop_retention_catalog_changed_hours`

```elixir
defp drop_retention_catalog_changed_hours(_table, _changed_hours_key, [], _now_ms), do: :ok
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_changed_hours_key` - hour key/path или hour-level retention/index record.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 2360: `defp drop_retention_catalog_changed_hours`

```elixir
defp drop_retention_catalog_changed_hours(table, changed_hours_key, hour_keys, now_ms)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `changed_hours_key` - hour key/path или hour-level retention/index record.
- `hour_keys` - hour key/path или hour-level retention/index record.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 2370: `defp cached_retention_catalog_deleted_hours`

```elixir
defp cached_retention_catalog_deleted_hours(table, deleted_hours_key, now_ms, ttl_ms) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `deleted_hours_key` - hour key/path или hour-level retention/index record.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2385: `defp cached_retention_catalog_camera_workset`

```elixir
defp cached_retention_catalog_camera_workset( table, camera_key, now_ms, ttl_ms, deleted_hour_keys, count? \\ true )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_key` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `count?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2394: `defp cached_retention_catalog_camera_workset`

```elixir
defp cached_retention_catalog_camera_workset( _table, _camera_key, _now_ms, ttl_ms, _deleted, _count? )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera_key` - имя камеры, camera config или camera-level cleanup key.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_deleted` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_count?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2406: `defp cached_retention_catalog_camera_workset`

```elixir
defp cached_retention_catalog_camera_workset( table, camera_key, now_ms, ttl_ms, deleted_hour_keys, count? ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_key` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `count?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2465: `defp empty_camera_workset_expired`

```elixir
defp empty_camera_workset_expired?(hours, loaded_at_ms, now_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(hours, loaded_at_ms, now_ms) do` - hour key/path или hour-level retention/index record.

### line 2469: `defp count_retention_catalog_workset_hit`

```elixir
defp count_retention_catalog_workset_hit(hours, true) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hours` - hour key/path или hour-level retention/index record.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2475: `defp count_retention_catalog_workset_hit`

```elixir
defp count_retention_catalog_workset_hit(_hours, _count?), do: :ok
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_hours` - hour key/path или hour-level retention/index record.
- `_count?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2477: `defp count_retention_catalog_workset_miss`

```elixir
defp count_retention_catalog_workset_miss(true), do: increment_retention_catalog_cache_counter(:workset_miss)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2480: `defp count_retention_catalog_workset_miss`

```elixir
defp count_retention_catalog_workset_miss(_count?), do: :ok
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_count?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2482: `defp count_retention_catalog_workset_expired`

```elixir
defp count_retention_catalog_workset_expired(true), do: increment_retention_catalog_cache_counter(:workset_expired)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2485: `defp count_retention_catalog_workset_expired`

```elixir
defp count_retention_catalog_workset_expired(_count?), do: :ok
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_count?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2487: `defp prune_retention_catalog_camera_cache`

```elixir
defp prune_retention_catalog_camera_cache(table, key, now_ms, ttl_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2527: `defp enforce_retention_catalog_cache_limit`

```elixir
defp enforce_retention_catalog_cache_limit(table, now_ms, ttl_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2561: `defp prune_retention_catalog_cache_over_limit`

```elixir
defp prune_retention_catalog_cache_over_limit(table, max_bytes, batch) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - размер данных/лимит в байтах или счётчик объёма.
- `batch` - очередь или batch элементов, обрабатываемых вместе.

### line 2585: `defp prune_retention_catalog_cache_keys`

```elixir
defp prune_retention_catalog_cache_keys(table, specs, limit) when is_list(specs) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `specs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2606: `defp select_retention_catalog_cache_keys`

```elixir
defp select_retention_catalog_cache_keys(_table, _spec, limit) when limit <= 0, do: []
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_spec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2608: `defp select_retention_catalog_cache_keys`

```elixir
defp select_retention_catalog_cache_keys(table, spec, limit) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `spec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2616: `defp expired_retention_catalog_cache_key_specs`

```elixir
defp expired_retention_catalog_cache_key_specs(cutoff_ms, now_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 2641: `defp heavy_retention_catalog_cache_key_specs`

```elixir
defp heavy_retention_catalog_cache_key_specs do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 2658: `defp retention_catalog_cache_memory_bytes`

```elixir
defp retention_catalog_cache_memory_bytes(table) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2665: `defp retention_storage_hour_dirs`

```elixir
defp retention_storage_hour_dirs( result, volume, camera_name, base_dir, now_ms, retention_ms, {:ok, catalog}, filesystem_fallback?, cleanup_decision ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:ok, catalog}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cleanup_decision` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2767: `defp retention_storage_hour_dirs`

```elixir
defp retention_storage_hour_dirs( result, volume, camera_name, base_dir, now_ms, retention_ms, _catalog, filesystem_fallback?, _changed_hours ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_changed_hours` - hour key/path или hour-level retention/index record.

### line 2793: `defp retention_catalog_camera_hour_dirs`

```elixir
defp retention_catalog_camera_hour_dirs( result, catalog, volume, camera_name, base_dir, cutoff_ms, filesystem_fallback?, changed_hours, target_hour_keys ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `changed_hours` - hour key/path или hour-level retention/index record.
- `target_hour_keys` - hour key/path или hour-level retention/index record.

### line 2870: `defp maybe_cache_retention_catalog_candidate_workset`

```elixir
defp maybe_cache_retention_catalog_candidate_workset( %{cache_key: key}, camera_name, hours, cutoff_ms, deleted_hour_keys, true )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hours` - hour key/path или hour-level retention/index record.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2891: `defp maybe_cache_retention_catalog_candidate_workset`

```elixir
defp maybe_cache_retention_catalog_candidate_workset( _catalog, _camera_name, _hours, _cutoff_ms, _deleted_hour_keys, _full_load? ), do: :ok
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `_hours` - hour key/path или hour-level retention/index record.
- `_cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `_full_load?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2901: `defp retention_catalog_changed_hour_dirs`

```elixir
defp retention_catalog_changed_hour_dirs( result, catalog, volume, camera_name, base_dir, cutoff_ms, changed_hours ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `changed_hours` - hour key/path или hour-level retention/index record.

### line 2919: `defp retention_catalog_exact_hour_dirs`

```elixir
defp retention_catalog_exact_hour_dirs( result, catalog, volume, camera_name, base_dir, cutoff_ms, exact_hours_result, changed_hours ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `exact_hours_result` - hour key/path или hour-level retention/index record.
- `changed_hours` - hour key/path или hour-level retention/index record.

### line 2965: `defp retention_catalog_missing_camera_hour_dirs`

```elixir
defp retention_catalog_missing_camera_hour_dirs( result, volume, camera_name, base_dir, cutoff_ms, filesystem_fallback? ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2989: `defp timed_retention_fallback_hour_dirs`

```elixir
defp timed_retention_fallback_hour_dirs(result, base_dir, cutoff_ms, true) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2995: `defp timed_retention_fallback_hour_dirs`

```elixir
defp timed_retention_fallback_hour_dirs(result, base_dir, cutoff_ms, filesystem_fallback?) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2999: `defp retention_fallback_hour_dirs`

```elixir
defp retention_fallback_hour_dirs(base_dir, cutoff_ms, true) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3003: `defp retention_fallback_hour_dirs`

```elixir
defp retention_fallback_hour_dirs(_base_dir, _cutoff_ms, _filesystem_fallback?), do: []
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3005: `defp log_retention_filesystem_fallback`

```elixir
defp log_retention_filesystem_fallback(reason, volume, camera_name, base_dir, cutoff_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `reason` - причина pause/failure/retry или ошибка операции.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3021: `defp volume_id`

```elixir
defp volume_id(%{id: id}), do: id
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3022: `defp volume_id`

```elixir
defp volume_id(_volume), do: nil
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.

### line 3027: `defp retention_catalog_camera_hours`

```elixir
defp retention_catalog_camera_hours( %{cache_key: key, volume: volume, camera_cache_ttl_ms: camera_ttl_ms}, camera_name )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 3058: `defp retention_catalog_camera_hours`

```elixir
defp retention_catalog_camera_hours(%{cameras: cameras}, camera_name) when is_map(cameras) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 3062: `defp retention_catalog_camera_hours`

```elixir
defp retention_catalog_camera_hours(_catalog, _camera_name), do: nil
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 3064: `defp retention_catalog_changed_camera_hours`

```elixir
defp retention_catalog_changed_camera_hours( table, key, _volume, camera_name, now_ms, ttl_ms, deleted_hour_keys ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.

### line 3119: `defp retention_catalog_changed_hours_from_group`

```elixir
defp retention_catalog_changed_hours_from_group( table, changed_hours_key, entries, now_ms, ttl_ms, deleted_hour_keys ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `changed_hours_key` - hour key/path или hour-level retention/index record.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.

### line 3172: `defp retention_catalog_changed_hour_entry`

```elixir
defp retention_catalog_changed_hour_entry({loaded_at_ms, placement})
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `{loaded_at_ms, placement}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3176: `defp retention_catalog_changed_hour_entry`

```elixir
defp retention_catalog_changed_hour_entry({:hour, loaded_at_ms, placement})
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `{:hour, loaded_at_ms, placement}` - hour key/path или hour-level retention/index record.

### line 3180: `defp retention_catalog_changed_hour_entry`

```elixir
defp retention_catalog_changed_hour_entry(_other), do: :error
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3182: `defp load_retention_catalog_camera_workset_hours`

```elixir
defp load_retention_catalog_camera_workset_hours( catalog, volume, camera_name, deleted_hour_keys, opts )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 3190: `defp load_retention_catalog_camera_workset_hours`

```elixir
defp load_retention_catalog_camera_workset_hours( %{cache_key: key, camera_cache_ttl_ms: camera_ttl_ms}, volume, camera_name, deleted_hour_keys, opts )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 3236: `defp load_retention_catalog_camera_workset_hours`

```elixir
defp load_retention_catalog_camera_workset_hours( %{cameras: cameras}, _volume, camera_name, deleted_hour_keys, opts )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 3260: `defp load_retention_catalog_camera_workset_hours`

```elixir
defp load_retention_catalog_camera_workset_hours( _catalog, _volume, _camera_name, _deleted_hour_keys, _opts ), do: nil
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `_deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 3269: `defp load_retention_catalog_full_camera_workset_hours`

```elixir
defp load_retention_catalog_full_camera_workset_hours( table, camera_key, volume, camera_name, deleted_hour_keys, now_ms, camera_ttl_ms ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_key` - имя камеры, camera config или camera-level cleanup key.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 3314: `defp load_retention_catalog_requested_camera_workset_hours`

```elixir
defp load_retention_catalog_requested_camera_workset_hours( table, camera_key, volume, camera_name, deleted_hour_keys, requested_hour_keys, now_ms, cache_ttl_ms, legacy_ttl_ms ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_key` - имя камеры, camera config или camera-level cleanup key.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `requested_hour_keys` - hour key/path или hour-level retention/index record.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `cache_ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `legacy_ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3372: `defp load_retention_catalog_camera_workset_hour_keys`

```elixir
defp load_retention_catalog_camera_workset_hour_keys( volume, camera_name, deleted_hour_keys, hour_keys ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `hour_keys` - hour key/path или hour-level retention/index record.

### line 3394: `defp retention_catalog_requested_hour_keys`

```elixir
defp retention_catalog_requested_hour_keys(opts, deleted_hour_keys) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.

### line 3403: `defp load_retention_catalog_camera_workset`

```elixir
defp load_retention_catalog_camera_workset( _table, _camera_key, volume, camera_name, deleted_hour_keys, _now_ms, _camera_ttl_ms ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera_key` - имя камеры, camera config или camera-level cleanup key.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 3433: `defp retention_catalog_cleanup_needed`

```elixir
defp retention_catalog_cleanup_needed?(_catalog, _volume, _camera_name, _cutoff_ms, true), do: true
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_catalog, _volume, _camera_name, _cutoff_ms, true)` - имя камеры, camera config или camera-level cleanup key.

### line 3436: `defp retention_catalog_cleanup_needed`

```elixir
defp retention_catalog_cleanup_needed?({:ok, catalog}, volume, camera_name, cutoff_ms, false) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?({:ok, catalog}, volume, camera_name, cutoff_ms, false) do` - имя камеры, camera config или camera-level cleanup key.

### line 3461: `defp retention_catalog_cleanup_needed`

```elixir
defp retention_catalog_cleanup_needed?(:error, volume, camera_name, _cutoff_ms, false) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(:error, volume, camera_name, _cutoff_ms, false) do` - имя камеры, camera config или camera-level cleanup key.

### line 3466: `defp retention_catalog_cleanup_needed`

```elixir
defp retention_catalog_cleanup_needed?(_catalog, _volume, _camera_name, _cutoff_ms, _fallback?), do: false
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_catalog, _volume, _camera_name, _cutoff_ms, _fallback?)` - имя камеры, camera config или camera-level cleanup key.

### line 3469: `defp retention_catalog_changed_hours_cleanup_decision`

```elixir
defp retention_catalog_changed_hours_cleanup_decision(catalog, camera_name, cutoff_ms) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3483: `defp retention_catalog_camera_summary`

```elixir
defp retention_catalog_camera_summary( %{cache_key: key}, camera_name ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 3505: `defp retention_catalog_camera_summary`

```elixir
defp retention_catalog_camera_summary(%{cameras: cameras}, camera_name) when is_map(cameras) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 3513: `defp retention_catalog_camera_summary`

```elixir
defp retention_catalog_camera_summary(_catalog, _camera_name), do: :missing
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 3515: `defp retention_catalog_known_camera_summary`

```elixir
defp retention_catalog_known_camera_summary(table, known_camera_key) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `known_camera_key` - имя камеры, camera config или camera-level cleanup key.

### line 3523: `defp retention_catalog_deleted_hour_keys`

```elixir
defp retention_catalog_deleted_hour_keys( %{cache_key: key, camera_cache_ttl_ms: camera_ttl_ms}, camera_name ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 3538: `defp retention_catalog_deleted_hour_keys`

```elixir
defp retention_catalog_deleted_hour_keys(_catalog, _camera_name), do: MapSet.new()
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.

### line 3540: `defp retention_catalog_deleted_hour_keys`

```elixir
defp retention_catalog_deleted_hour_keys(table, key, camera_name, now_ms, ttl_ms) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3556: `defp retention_catalog_hours_need_cleanup`

```elixir
defp retention_catalog_hours_need_cleanup?(hours, cutoff_ms) when is_map(hours) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(hours, cutoff_ms)` - hour key/path или hour-level retention/index record.

### line 3565: `defp retention_catalog_summary_needs_cleanup`

```elixir
defp retention_catalog_summary_needs_cleanup?(summary, cutoff_ms) when is_map(summary) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(summary, cutoff_ms)` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3581: `defp cutoff_hour_end_ms`

```elixir
defp cutoff_hour_end_ms(cutoff_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3590: `defp cutoff_hour_key`

```elixir
defp cutoff_hour_key(cutoff_ms) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3600: `defp positive_count`

```elixir
defp positive_count?(value) when is_integer(value), do: value > 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3601: `defp positive_count`

```elixir
defp positive_count?(_value), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3603: `defp retention_catalog_summary_hour_dirs`

```elixir
defp retention_catalog_summary_hour_dirs( catalog, volume, camera_name, base_dir, cutoff_ms, filesystem_fallback?, changed_hours ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `filesystem_fallback?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `changed_hours` - hour key/path или hour-level retention/index record.

### line 3662: `defp retention_catalog_candidate_hour_dirs`

```elixir
defp retention_catalog_candidate_hour_dirs( hours, volume, base_dir, cutoff_ms, deleted_hour_keys )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hours` - hour key/path или hour-level retention/index record.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.

### line 3680: `defp retention_catalog_candidate_hour_dirs`

```elixir
defp retention_catalog_candidate_hour_dirs( hours, volume, base_dir, cutoff_ms, deleted_hour_keys, overlay_hours )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hours` - hour key/path или hour-level retention/index record.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.
- `overlay_hours` - hour key/path или hour-level retention/index record.

### line 3699: `defp retention_catalog_candidate_hour_subset`

```elixir
defp retention_catalog_candidate_hour_subset(hours, cutoff_ms, deleted_hour_keys)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hours` - hour key/path или hour-level retention/index record.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `deleted_hour_keys` - hour key/path или hour-level retention/index record.

### line 3717: `defp retention_catalog_candidate_hour_subset`

```elixir
defp retention_catalog_candidate_hour_subset(_hours, _cutoff_ms, _deleted_hour_keys), do: %{}
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_hours` - hour key/path или hour-level retention/index record.
- `_cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `_deleted_hour_keys` - hour key/path или hour-level retention/index record.

### line 3719: `defp retention_catalog_candidate_hour_skipped`

```elixir
defp retention_catalog_candidate_hour_skipped?(hour_key, deleted_hour_keys, overlay_hours) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(hour_key, deleted_hour_keys, overlay_hours) do` - hour key/path или hour-level retention/index record.

### line 3724: `defp retention_catalog_deleted_hour_key`

```elixir
defp retention_catalog_deleted_hour_key?(%MapSet{} = hour_keys, hour_key)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(%MapSet{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3728: `defp retention_catalog_deleted_hour_key`

```elixir
defp retention_catalog_deleted_hour_key?(_hour_keys, _hour_key), do: false
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(_hour_keys, _hour_key)` - hour key/path или hour-level retention/index record.

### line 3730: `defp retention_catalog_overlay_hour_key`

```elixir
defp retention_catalog_overlay_hour_key?(overlay_hours, hour_key)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(overlay_hours, hour_key)` - hour key/path или hour-level retention/index record.

### line 3734: `defp retention_catalog_overlay_hour_key`

```elixir
defp retention_catalog_overlay_hour_key?(_overlay_hours, _hour_key), do: false
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(_overlay_hours, _hour_key)` - hour key/path или hour-level retention/index record.

### line 3736: `defp retention_catalog_candidate_hour_dir`

```elixir
defp retention_catalog_candidate_hour_dir(hour_key, placements, volume, base_dir, cutoff_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hour_key` - hour key/path или hour-level retention/index record.
- `placements` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3747: `defp retention_catalog_active_placements`

```elixir
defp retention_catalog_active_placements(placements) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `placements` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3753: `defp retention_catalog_valid_hours_generation`

```elixir
defp retention_catalog_valid_hours_generation?(hours) when is_map(hours) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(hours)` - hour key/path или hour-level retention/index record.

### line 3761: `defp retention_catalog_valid_hours_generation`

```elixir
defp retention_catalog_valid_hours_generation?(_hours), do: false
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(_hours)` - hour key/path или hour-level retention/index record.

### line 3763: `defp retention_catalog_valid_placement_generation`

```elixir
defp retention_catalog_valid_placement_generation?(%{generation: generation})
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(%{generation: generation})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3767: `defp retention_catalog_valid_placement_generation`

```elixir
defp retention_catalog_valid_placement_generation?(_placement), do: false
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(_placement)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3769: `defp retention_catalog_delete_queue_pending`

```elixir
defp retention_catalog_delete_queue_pending?(placement) when is_map(placement) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `?(placement)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3773: `defp retention_catalog_delete_queue_pending`

```elixir
defp retention_catalog_delete_queue_pending?(_placement), do: false
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `?(_placement)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3775: `defp retention_catalog_placement_hour_dir`

```elixir
defp retention_catalog_placement_hour_dir( volume, base_dir, hour_key, %{hour_path: hour_path} = placement )
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_key` - hour key/path или hour-level retention/index record.
- `placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3800: `defp retention_catalog_placement_hour_dir`

```elixir
defp retention_catalog_placement_hour_dir(_volume, base_dir, hour_key, _placement) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_key` - hour key/path или hour-level retention/index record.
- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3804: `defp retention_cutoff_hour_dirs`

```elixir
defp retention_cutoff_hour_dirs(base_dir, cutoff_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3817: `defp normalize_positive_int`

```elixir
defp normalize_positive_int(value, _default) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3818: `defp normalize_positive_int`

```elixir
defp normalize_positive_int(_value, default), do: default
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3820: `defp retention_volume_cleanup_concurrency`

```elixir
defp retention_volume_cleanup_concurrency(volume_count) when is_integer(volume_count) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume_count` - storage volume, volume id/root или volume-level cleanup key.

### line 3833: `defp retention_storage_layout_hour_dir`

```elixir
defp retention_storage_layout_hour_dir(base_dir, hour_key, opts) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_key` - hour key/path или hour-level retention/index record.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 3844: `defp retention_storage_layout_hour_dir_no_stat`

```elixir
defp retention_storage_layout_hour_dir_no_stat(base_dir, hour_key, source)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_key` - hour key/path или hour-level retention/index record.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3860: `defp retention_storage_layout_hour_dir_no_stat`

```elixir
defp retention_storage_layout_hour_dir_no_stat(_base_dir, _hour_key, _source), do: []
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_hour_key` - hour key/path или hour-level retention/index record.
- `_source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3862: `defp retention_filesystem_candidate_hour_dirs`

```elixir
defp retention_filesystem_candidate_hour_dirs(base_dir, cutoff_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3876: `defp retention_filesystem_year_dirs`

```elixir
defp retention_filesystem_year_dirs(base_dir, year_name, cutoff) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `year_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3889: `defp retention_filesystem_month_dirs`

```elixir
defp retention_filesystem_month_dirs(base_dir, year_name, year, month_name, cutoff) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `year_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `year` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3906: `defp retention_filesystem_day_dirs`

```elixir
defp retention_filesystem_day_dirs( base_dir, year_name, month_name, year, month, day_name, cutoff ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `year_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `year` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3947: `defp retention_filesystem_hour_dir`

```elixir
defp retention_filesystem_hour_dir( base_dir, year_name, month_name, day_name, year, month, day, hour_name, cutoff ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `year_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `year` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_name` - hour key/path или hour-level retention/index record.
- `cutoff` - timestamp/deadline/cutoff для retention или TTL логики.

### line 3975: `defp parse_hour_key`

```elixir
defp parse_hour_key(hour_key) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `hour_key` - hour key/path или hour-level retention/index record.

### line 3988: `defp parse_fixed_int`

```elixir
defp parse_fixed_int(value, size) when is_binary(value) and byte_size(value) == size do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `size` - размер данных/лимит в байтах или счётчик объёма.

### line 3995: `defp parse_fixed_int`

```elixir
defp parse_fixed_int(_value, _size), do: :error
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_size` - размер данных/лимит в байтах или счётчик объёма.

### line 3997: `defp retention_indexed_hour_dir`

```elixir
defp retention_indexed_hour_dir(hour_key, hour_path, metadata, source)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4009: `defp maybe_put_retention_hour_source`

```elixir
defp maybe_put_retention_hour_source(hour_dir, source)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hour_dir` - hour key/path или hour-level retention/index record.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4013: `defp maybe_put_retention_hour_source`

```elixir
defp maybe_put_retention_hour_source(hour_dir, _source), do: hour_dir
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hour_dir` - hour key/path или hour-level retention/index record.
- `_source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4015: `defp retention_hour_metadata_from_placement`

```elixir
defp retention_hour_metadata_from_placement(placement) when is_map(placement) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4022: `defp retention_hour_metadata_from_placement`

```elixir
defp retention_hour_metadata_from_placement(_placement), do: %{}
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4024: `defp placement_bytes_estimate`

```elixir
defp placement_bytes_estimate(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4027: `defp placement_bytes_estimate`

```elixir
defp placement_bytes_estimate(%{summary: %{bytes: bytes}})
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4031: `defp placement_bytes_estimate`

```elixir
defp placement_bytes_estimate(_placement), do: nil
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4033: `defp uniq_retention_hour_dirs`

```elixir
defp uniq_retention_hour_dirs(hour_dirs) when is_list(hour_dirs) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hour_dirs` - hour key/path или hour-level retention/index record.

### line 4039: `defp catalog_hour_needs_retention`

```elixir
defp catalog_hour_needs_retention?(hour_key, placements, cutoff_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(hour_key, placements, cutoff_ms) do` - hour key/path или hour-level retention/index record.

### line 4049: `defp catalog_hour_needs_retention_for_active_placements`

```elixir
defp catalog_hour_needs_retention_for_active_placements?(hour_key, placements, cutoff_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(hour_key, placements, cutoff_ms) do` - hour key/path или hour-level retention/index record.

### line 4059: `defp cleanup_storage_hour`

```elixir
defp cleanup_storage_hour( volume, camera_name, base_dir, %{hour_key: hour_key, path: hour_path} = hour_dir, retention_ms, now_ms, result, active_paths, event_archive_policy ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_dir` - hour key/path или hour-level retention/index record.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_paths` - путь к archive/preview/timelapse файлу или директории.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4140: `defp cleanup_storage_hour_segments`

```elixir
defp cleanup_storage_hour_segments( volume, camera_name, base_dir, hour_key, hour_path, retention_ms, now_ms, result, active_paths, hour_metadata, event_archive_policy ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_paths` - путь к archive/preview/timelapse файлу или директории.
- `hour_metadata` - hour key/path или hour-level retention/index record.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4268: `defp active_write_paths_by_volume_camera`

```elixir
defp active_write_paths_by_volume_camera(status_snapshot) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `status_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4289: `defp active_path_under`

```elixir
defp active_path_under?(active_paths, path) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?(active_paths, path) do` - путь к archive/preview/timelapse файлу или директории.

### line 4297: `defp retention_hour_index_segments`

```elixir
defp retention_hour_index_segments(volume, camera_name, hour_path, metadata) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_path` - hour key/path или hour-level retention/index record.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4317: `defp retention_hour_segments`

```elixir
defp retention_hour_segments( volume, camera_name, hour_path, metadata, _retention_ms, _active_paths ) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_path` - hour key/path или hour-level retention/index record.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_active_paths` - путь к archive/preview/timelapse файлу или директории.

### line 4328: `defp retention_hour_index_paths`

```elixir
defp retention_hour_index_paths(volume, camera_name, hour_path, metadata) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_path` - hour key/path или hour-level retention/index record.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4349: `defp safe_hour_index_filename`

```elixir
defp safe_hour_index_filename(filename) when is_binary(filename) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `filename` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4353: `defp safe_hour_index_filename`

```elixir
defp safe_hour_index_filename(_filename), do: nil
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_filename` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4355: `defp retention_hour_index_after_delete`

```elixir
defp retention_hour_index_after_delete( volume, camera_name, hour_key, hour_path, {:indexed, hour_index}, deleted_filenames, :async ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `{:indexed, hour_index}` - hour key/path или hour-level retention/index record.
- `deleted_filenames` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `:async` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4377: `defp retention_hour_index_after_delete`

```elixir
defp retention_hour_index_after_delete( volume, camera_name, hour_key, hour_path, :rebuild, _deleted_filenames, :async ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `:rebuild` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_deleted_filenames` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `:async` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4397: `defp retention_hour_index_after_delete`

```elixir
defp retention_hour_index_after_delete( volume, camera_name, hour_key, hour_path, {:indexed, hour_index}, deleted_filenames, _mode ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `{:indexed, hour_index}` - hour key/path или hour-level retention/index record.
- `deleted_filenames` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4417: `defp retention_hour_index_after_delete`

```elixir
defp retention_hour_index_after_delete( volume, camera_name, hour_key, hour_path, :rebuild, _deleted_filenames, _mode ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `:rebuild` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_deleted_filenames` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4432: `defp cleanup_storage_index_segment`

```elixir
defp cleanup_storage_index_segment( hour_key, hour_path, segment, retention_ms, now_ms, result, preview_dir_exists?, active_paths, event_archive_policy, event_ranges )
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_dir_exists?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_paths` - путь к archive/preview/timelapse файлу или директории.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event_ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4474: `defp cleanup_storage_index_segment`

```elixir
defp cleanup_storage_index_segment( hour_key, hour_path, file_name, retention_ms, now_ms, result, preview_dir_exists?, active_paths, event_archive_policy, event_ranges ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `file_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_dir_exists?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_paths` - путь к archive/preview/timelapse файлу или директории.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event_ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4503: `defp cleanup_storage_segment`

```elixir
defp cleanup_storage_segment( _hour_key, _hour_path, file_name, _segment_unix_ms, _segment_size, _segment_duration_ms, _retention_ms, _now_ms, result, _preview_dir_exists?, _active_paths, _event_archive_policy, _event_ranges )
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_hour_key` - hour key/path или hour-level retention/index record.
- `_hour_path` - hour key/path или hour-level retention/index record.
- `file_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_segment_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_segment_size` - размер данных/лимит в байтах или счётчик объёма.
- `_segment_duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_preview_dir_exists?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_active_paths` - путь к archive/preview/timelapse файлу или директории.
- `_event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_event_ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4522: `defp cleanup_storage_segment`

```elixir
defp cleanup_storage_segment( hour_key, hour_path, file_name, segment_unix_ms, segment_size, segment_duration_ms, retention_ms, now_ms, result, preview_dir_exists?, active_paths, event_archive_policy, event_ranges ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `file_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_size` - размер данных/лимит в байтах или счётчик объёма.
- `segment_duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_dir_exists?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_paths` - путь к archive/preview/timelapse файлу или директории.
- `event_archive_policy` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event_ranges` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4571: `defp active_path`

```elixir
defp active_path?(active_paths, path) do
```

**Роль.** строит или нормализует ключи/пути retention/delete сущностей.

**Параметры.**

- `?(active_paths, path) do` - путь к archive/preview/timelapse файлу или директории.

### line 4575: `defp retention_segment_unix_ms`

```elixir
defp retention_segment_unix_ms(_file_name, unix_ms) when is_integer(unix_ms) and unix_ms >= 0 do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_file_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4579: `defp retention_segment_unix_ms`

```elixir
defp retention_segment_unix_ms(file_name, _unix_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `file_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4596: `defp retention_segment_duration_ms`

```elixir
defp retention_segment_duration_ms(%{duration: duration})
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4601: `defp retention_segment_duration_ms`

```elixir
defp retention_segment_duration_ms(_segment), do: nil
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4603: `defp retention_configured_segment_duration_ms`

```elixir
defp retention_configured_segment_duration_ms(duration)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4610: `defp retention_configured_segment_duration_ms`

```elixir
defp retention_configured_segment_duration_ms(_duration), do: 1
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4612: `defp delete_adjacent_previews`

```elixir
defp delete_adjacent_previews(_hour_path, _file_name, false, result), do: result
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_hour_path` - hour key/path или hour-level retention/index record.
- `_file_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4614: `defp delete_adjacent_previews`

```elixir
defp delete_adjacent_previews(hour_path, file_name, true, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `hour_path` - hour key/path или hour-level retention/index record.
- `file_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4626: `defp maybe_mark_changed_hour`

```elixir
defp maybe_mark_changed_hour(result, hour_key, deleted_count_before) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_key` - hour key/path или hour-level retention/index record.
- `deleted_count_before` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4634: `defp retention_catalog_changes_for_result`

```elixir
defp retention_catalog_changes_for_result(_volume, _camera_name, %{deleted?: false}) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4638: `defp retention_catalog_changes_for_result`

```elixir
defp retention_catalog_changes_for_result(volume, camera_name, result) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4678: `defp retention_catalog_hour_update`

```elixir
defp retention_catalog_hour_update(volume, camera_name, camera_path, hour_key) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `camera_path` - имя камеры, camera config или camera-level cleanup key.
- `hour_key` - hour key/path или hour-level retention/index record.

### line 4694: `defp put_changed_hour_index`

```elixir
defp put_changed_hour_index( result, volume, camera_name, hour_key, hour_path, {:ok, hour_index}, _deleted_filenames )
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `{:ok, hour_index}` - hour key/path или hour-level retention/index record.
- `_deleted_filenames` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4717: `defp put_changed_hour_index`

```elixir
defp put_changed_hour_index( result, _volume, _camera_name, _hour_key, _hour_path, {:error, reason}, _deleted_filenames ) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `_hour_key` - hour key/path или hour-level retention/index record.
- `_hour_path` - hour key/path или hour-level retention/index record.
- `{:error, reason}` - причина pause/failure/retry или ошибка операции.
- `_deleted_filenames` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4731: `defp put_changed_hour_index`

```elixir
defp put_changed_hour_index( result, _volume, _camera_name, _hour_key, _hour_path, _other, _deleted_filenames ) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `_hour_key` - hour key/path или hour-level retention/index record.
- `_hour_path` - hour key/path или hour-level retention/index record.
- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_deleted_filenames` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4743: `defp retention_catalog_hour_index`

```elixir
defp retention_catalog_hour_index(hour_index) when is_map(hour_index) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `hour_index` - hour key/path или hour-level retention/index record.

### line 4747: `defp new_retention_catalog_changes`

```elixir
defp new_retention_catalog_changes, do: %{}
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 4749: `defp put_retention_catalog_deletes`

```elixir
defp put_retention_catalog_deletes(changes, _volume, _camera_name, []), do: changes
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `_camera_name` - имя камеры, camera config или camera-level cleanup key.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4751: `defp put_retention_catalog_deletes`

```elixir
defp put_retention_catalog_deletes(changes, volume, camera_name, hour_keys)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_keys` - hour key/path или hour-level retention/index record.

### line 4772: `defp put_retention_catalog_upserts`

```elixir
defp put_retention_catalog_upserts(changes, _volume, []), do: changes
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4774: `defp put_retention_catalog_upserts`

```elixir
defp put_retention_catalog_upserts(changes, volume, hour_updates) when is_list(hour_updates) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `hour_updates` - hour key/path или hour-level retention/index record.

### line 4789: `defp update_retention_catalog_change`

```elixir
defp update_retention_catalog_change(changes, volume, fun) when is_function(fun, 1) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4794: `defp merge_retention_catalog_changes`

```elixir
defp merge_retention_catalog_changes(left, right) when is_map(left) and is_map(right) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4809: `defp flush_retention_catalog_changes`

```elixir
defp flush_retention_catalog_changes(changes, opts) when is_map(changes) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 4817: `defp enqueue_retention_catalog_changes`

```elixir
defp enqueue_retention_catalog_changes(changes) when is_map(changes) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4827: `defp enqueue_retention_catalog_changes`

```elixir
defp enqueue_retention_catalog_changes(changes, report) when is_map(changes) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4858: `defp flush_retention_catalog_changes_sync`

```elixir
defp flush_retention_catalog_changes_sync(changes) when is_map(changes) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4890: `defp empty_retention_catalog_change`

```elixir
defp empty_retention_catalog_change(volume) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 4898: `defp retention_catalog_change_key`

```elixir
defp retention_catalog_change_key(%{id: id, root: root}), do: {id, root}
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4900: `defp load_or_rebuild_hour_index`

```elixir
defp load_or_rebuild_hour_index(volume, camera_name, hour_key, hour_path) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.

### line 4909: `defp mark_retention_pending`

```elixir
defp mark_retention_pending(volume, camera_name, now_ms, retention_ms, opts) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 4917: `defp mark_retention_pending_sync`

```elixir
defp mark_retention_pending_sync(volume, camera_name, now_ms, retention_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4951: `defp retention_catalog`

```elixir
defp retention_catalog(volume, camera_ttl_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 4958: `defp load_retention_catalog`

```elixir
defp load_retention_catalog(volume, camera_ttl_ms) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_ttl_ms` - имя камеры, camera config или camera-level cleanup key.

### line 4983: `defp elapsed_millisecond_clock_ms`

```elixir
defp elapsed_millisecond_clock_ms(started_at_ms) when is_integer(started_at_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `started_at_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 4987: `defp clear_retention_catalog_cache`

```elixir
defp clear_retention_catalog_cache(table, key, drop_worksets?) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `drop_worksets?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5009: `defp placement_needs_retention`

```elixir
defp placement_needs_retention?(%{summary: %{from_unix_ms: from_ms}}, cutoff_ms)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(%{summary: %{from_unix_ms: from_ms}}, cutoff_ms)` - timestamp/deadline/cutoff для retention или TTL логики.

### line 5014: `defp placement_needs_retention`

```elixir
defp placement_needs_retention?(%{summary: %{ranges: ranges}}, cutoff_ms)
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(%{summary: %{ranges: ranges}}, cutoff_ms)` - timestamp/deadline/cutoff для retention или TTL логики.

### line 5022: `defp placement_needs_retention`

```elixir
defp placement_needs_retention?(_placement, _cutoff_ms), do: false
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `?(_placement, _cutoff_ms)` - timestamp/deadline/cutoff для retention или TTL логики.

### line 5024: `defp cleanup_segment`

```elixir
defp cleanup_segment(hour_path, file_name, retention_ms, now_ms, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `hour_path` - hour key/path или hour-level retention/index record.
- `file_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5043: `defp cleanup_preview_day`

```elixir
defp cleanup_preview_day(base_dir, day_name, retention_ms, now_ms, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5077: `defp cleanup_preview_hour`

```elixir
defp cleanup_preview_hour(day_path, day_name, hour_name, retention_ms, now_ms, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `day_path` - путь к archive/preview/timelapse файлу или директории.
- `day_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_name` - hour key/path или hour-level retention/index record.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5107: `defp cleanup_preview_file`

```elixir
defp cleanup_preview_file(hour_path, file_name, retention_ms, now_ms, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `hour_path` - hour key/path или hour-level retention/index record.
- `file_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - timestamp/deadline/cutoff для retention или TTL логики.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5126: `defp new_cleanup_result`

```elixir
defp new_cleanup_result(opts \\ []) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 5192: `defp new_retention_report`

```elixir
defp new_retention_report(mode) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5252: `defp camera_window`

```elixir
defp camera_window(cameras, opts) when is_list(cameras) and is_list(opts) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `cameras` - имя камеры, camera config или camera-level cleanup key.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 5272: `defp normalize_cursor`

```elixir
defp normalize_cursor(cursor, total) when is_integer(cursor) and cursor >= 0 do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5276: `defp normalize_cursor`

```elixir
defp normalize_cursor(_cursor, _total), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_cursor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5278: `defp normalize_max_cameras`

```elixir
defp normalize_max_cameras(nil, total), do: max(total, 1)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5280: `defp normalize_max_cameras`

```elixir
defp normalize_max_cameras(max_cameras, _total)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `max_cameras` - имя камеры, camera config или camera-level cleanup key.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5285: `defp normalize_max_cameras`

```elixir
defp normalize_max_cameras(_max_cameras, total), do: max(total, 1)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_max_cameras` - имя камеры, camera config или camera-level cleanup key.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5287: `defp put_camera_window`

```elixir
defp put_camera_window(report, camera_window) when is_map(camera_window) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_window` - имя камеры, camera config или camera-level cleanup key.

### line 5291: `defp put_volume_pressure_report`

```elixir
defp put_volume_pressure_report(report, %{volumes: volumes}) when is_list(volumes) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5308: `defp put_volume_pressure_report`

```elixir
defp put_volume_pressure_report(report, _snapshot), do: report
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5310: `defp numeric_percent`

```elixir
defp numeric_percent(value) when is_integer(value), do: value / 1
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5311: `defp numeric_percent`

```elixir
defp numeric_percent(value) when is_float(value), do: value
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5312: `defp numeric_percent`

```elixir
defp numeric_percent(_value), do: 0.0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5314: `defp volume_high_usage`

```elixir
defp volume_high_usage?(volume, used_percent) when is_number(used_percent) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(volume, used_percent)` - storage volume, volume id/root или volume-level cleanup key.

### line 5320: `defp volume_high_usage_threshold`

```elixir
defp volume_high_usage_threshold(volume) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 5342: `def reset_retention_catalog_cache_metrics_for_test`

```elixir
def reset_retention_catalog_cache_metrics_for_test do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 5348: `def volume_high_usage_threshold_for_test`

```elixir
def volume_high_usage_threshold_for_test(volume), do: volume_high_usage_threshold(volume)
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 5350: `def volume_high_usage_for_test`

```elixir
def volume_high_usage_for_test?(volume, used_percent), do: volume_high_usage?(volume, used_percent)
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `?(volume, used_percent)` - storage volume, volume id/root или volume-level cleanup key.

### line 5354: `defp volume_max_usage_percent`

```elixir
defp volume_max_usage_percent(volume) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 5362: `defp retention_volume_pressure_headroom_percent`

```elixir
defp retention_volume_pressure_headroom_percent do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 5370: `defp retention_volume_pressure_min_percent`

```elixir
defp retention_volume_pressure_min_percent do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- Нет явных параметров.

### line 5378: `defp retention_volume_status_opts`

```elixir
defp retention_volume_status_opts(opts) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 5382: `defp configured_positive_int`

```elixir
defp configured_positive_int(env_key, default) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `env_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5393: `defp configured_non_negative_int`

```elixir
defp configured_non_negative_int(env_key, default) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `env_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5404: `defp env_name`

```elixir
defp env_name(env_key) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `env_key` - ключ или идентификатор cleanup/index/delete сущности.

### line 5408: `defp env_positive_int`

```elixir
defp env_positive_int(name) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5424: `defp env_non_negative_int`

```elixir
defp env_non_negative_int(name) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5440: `defp increment_report`

```elixir
defp increment_report(report, key, value) when is_integer(value) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5444: `defp merge_retention_reports`

```elixir
defp merge_retention_reports(report, addition) when is_map(addition) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `addition` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5467: `defp merge_cleanup_result`

```elixir
defp merge_cleanup_result(report, result) when is_map(result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5553: `defp merge_cleanup_result`

```elixir
defp merge_cleanup_result(report, _result), do: report
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5555: `defp cleanup_budget_exhausted`

```elixir
defp cleanup_budget_exhausted?(%{directory_enqueue_limited: limited})
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(%{directory_enqueue_limited: limited})` - очередь или batch элементов, обрабатываемых вместе.

### line 5560: `defp cleanup_budget_exhausted`

```elixir
defp cleanup_budget_exhausted?(%{expired_dirs_left: dirs, expired_files_left: files}) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `?(%{expired_dirs_left: dirs, expired_files_left: files}) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5564: `defp increment_result`

```elixir
defp increment_result(result, key, value) when is_integer(value) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5568: `defp delete_expired_dir`

```elixir
defp delete_expired_dir(path, result), do: delete_expired_dir(path, result, :unknown, :dir, [])
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5570: `defp delete_expired_dir`

```elixir
defp delete_expired_dir( _path, %{expired_dirs_left: dirs_left} = result, _bytes_estimate, _metric, _meta )
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.
- `_metric` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5581: `defp delete_expired_dir`

```elixir
defp delete_expired_dir(path, result, bytes_estimate, metric, meta) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.
- `metric` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5595: `defp take_retention_directory_delete_queue_budget`

```elixir
defp take_retention_directory_delete_queue_budget( %{directory_delete_queue_budget: budget} = result ) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5628: `defp take_retention_directory_delete_queue_budget`

```elixir
defp take_retention_directory_delete_queue_budget(_result), do: :ok
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5630: `defp take_atomic_budget`

```elixir
defp take_atomic_budget(nil), do: :ok
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5632: `defp take_atomic_budget`

```elixir
defp take_atomic_budget(budget) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5643: `defp delete_expired_dir_sync`

```elixir
defp delete_expired_dir_sync(path, result, bytes_estimate) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.

### line 5674: `defp delete_expired_hour_dir`

```elixir
defp delete_expired_hour_dir( %Volume{} = volume, camera_name, base_dir, hour_key, hour_path, result, bytes_estimate, opts )
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 5708: `defp delete_expired_hour_dir`

```elixir
defp delete_expired_hour_dir( hour_key, hour_path, result, bytes_estimate \\ :unknown, opts \\ [] ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 5750: `defp indexed_hour_delete_task`

```elixir
defp indexed_hour_delete_task( volume, camera_name, base_dir, hour_key, hour_path, metadata, opts ) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_key` - hour key/path или hour-level retention/index record.
- `hour_path` - hour key/path или hour-level retention/index record.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 5793: `defp indexed_hour_segment_files`

```elixir
defp indexed_hour_segment_files( hour_path, preview_dir, preview_dir_exists?, %{filename: filename} = segment )
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `hour_path` - hour key/path или hour-level retention/index record.
- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_dir_exists?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5809: `defp indexed_hour_segment_files`

```elixir
defp indexed_hour_segment_files(hour_path, preview_dir, preview_dir_exists?, filename)
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `hour_path` - hour key/path или hour-level retention/index record.
- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `preview_dir_exists?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filename` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5815: `defp indexed_hour_segment_files`

```elixir
defp indexed_hour_segment_files(_hour_path, _preview_dir, _preview_dir_exists?, _segment), do: []
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_hour_path` - hour key/path или hour-level retention/index record.
- `_preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_preview_dir_exists?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5818: `defp indexed_hour_preview_files`

```elixir
defp indexed_hour_preview_files(_preview_dir, _filename, false), do: []
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_filename` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5820: `defp indexed_hour_preview_files`

```elixir
defp indexed_hour_preview_files(preview_dir, filename, true) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filename` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5832: `defp indexed_hour_index_files`

```elixir
defp indexed_hour_index_files(volume, camera_name, hour_path, metadata) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.
- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `hour_path` - hour key/path или hour-level retention/index record.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5838: `defp indexed_hour_delete_bytes`

```elixir
defp indexed_hour_delete_bytes(files, metadata) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `files` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5852: `defp enqueue_indexed_hour_dir`

```elixir
defp enqueue_indexed_hour_dir(_task, %{expired_dirs_left: dirs_left} = result, _bytes_estimate)
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `_task` - задача cleanup/delete/rebuild или её идентификатор.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.

### line 5857: `defp enqueue_indexed_hour_dir`

```elixir
defp enqueue_indexed_hour_dir(task, result, bytes_estimate) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.

### line 5889: `defp hour_bytes_estimate`

```elixir
defp hour_bytes_estimate(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5890: `defp hour_bytes_estimate`

```elixir
defp hour_bytes_estimate(%{byte_size: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5891: `defp hour_bytes_estimate`

```elixir
defp hour_bytes_estimate(_metadata), do: :unknown
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5893: `defp known_bytes_estimate`

```elixir
defp known_bytes_estimate?(bytes) when is_integer(bytes) and bytes > 0, do: true
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(bytes)` - размер данных/лимит в байтах или счётчик объёма.

### line 5894: `defp known_bytes_estimate`

```elixir
defp known_bytes_estimate?(_bytes), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_bytes)` - размер данных/лимит в байтах или счётчик объёма.

### line 5896: `defp delete_expired_file`

```elixir
defp delete_expired_file(path, result), do: delete_expired_file(path, result, nil)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5898: `defp delete_expired_file`

```elixir
defp delete_expired_file(_path, %{expired_files_left: files_left} = result, _bytes_estimate)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.

### line 5903: `defp delete_expired_file`

```elixir
defp delete_expired_file(path, result, bytes_estimate) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.

### line 5911: `defp delete_expired_file_sync`

```elixir
defp delete_expired_file_sync(path, result, bytes_estimate) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.

### line 5935: `defp delete_file_for_disk_metrics`

```elixir
defp delete_file_for_disk_metrics(path, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5943: `defp delete_file_for_disk_metrics_sync`

```elixir
defp delete_file_for_disk_metrics_sync(path, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 5967: `defp enqueue_delete_dir`

```elixir
defp enqueue_delete_dir(path, result, bytes_estimate, metric, meta) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.
- `metric` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6003: `defp enqueue_delete_file`

```elixir
defp enqueue_delete_file(path, result, bytes_estimate) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.

### line 6039: `defp enqueue_adjacent_delete_file`

```elixir
defp enqueue_adjacent_delete_file(path, result) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6051: `defp buffer_delete_queue_task`

```elixir
defp buffer_delete_queue_task(result, task) when is_map(task) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 6055: `defp flush_delete_queue_tasks`

```elixir
defp flush_delete_queue_tasks(%{delete_queue_tasks: []} = result), do: result
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6057: `defp flush_delete_queue_tasks`

```elixir
defp flush_delete_queue_tasks(%{delete_queue_tasks: tasks} = result) when is_list(tasks) do
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6081: `defp flush_delete_queue_tasks`

```elixir
defp flush_delete_queue_tasks(result), do: result
```

**Роль.** дожидается слива очереди или выполняет batch обработки.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6083: `defp mark_delete_queue_enqueue_error`

```elixir
defp mark_delete_queue_enqueue_error(result, %{metric: :adjacent_preview}) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6087: `defp mark_delete_queue_enqueue_error`

```elixir
defp mark_delete_queue_enqueue_error(result, %{type: :file}) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6091: `defp mark_delete_queue_enqueue_error`

```elixir
defp mark_delete_queue_enqueue_error(result, _task), do: result
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 6093: `defp undo_rejected_delete_queue_task`

```elixir
defp undo_rejected_delete_queue_task(result, %{metric: :adjacent_preview}) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6097: `defp undo_rejected_delete_queue_task`

```elixir
defp undo_rejected_delete_queue_task(result, %{type: :dir} = task) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 6109: `defp undo_rejected_delete_queue_task`

```elixir
defp undo_rejected_delete_queue_task(result, %{type: :file} = task) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `task` - задача cleanup/delete/rebuild или её идентификатор.

### line 6120: `defp undo_rejected_delete_queue_task`

```elixir
defp undo_rejected_delete_queue_task(result, _task), do: result
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 6122: `defp maybe_put_delete_queue_task_hour_key`

```elixir
defp maybe_put_delete_queue_task_hour_key(task, hour_key) when is_binary(hour_key), do: Map.put(task, :hour_key, hour_key)
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `hour_key` - hour key/path или hour-level retention/index record.

### line 6125: `defp maybe_put_delete_queue_task_hour_key`

```elixir
defp maybe_put_delete_queue_task_hour_key(task, _hour_key), do: task
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `_hour_key` - hour key/path или hour-level retention/index record.

### line 6127: `defp maybe_put_delete_queue_task_source`

```elixir
defp maybe_put_delete_queue_task_source(task, source) when is_atom(source), do: Map.put(task, :source, source)
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6130: `defp maybe_put_delete_queue_task_source`

```elixir
defp maybe_put_delete_queue_task_source(task, _source), do: task
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `task` - задача cleanup/delete/rebuild или её идентификатор.
- `_source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6132: `defp maybe_delete_pending_hour_key`

```elixir
defp maybe_delete_pending_hour_key(result, %{hour_key: hour_key}) when is_binary(hour_key) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6136: `defp maybe_delete_pending_hour_key`

```elixir
defp maybe_delete_pending_hour_key(result, _task), do: result
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 6138: `defp maybe_decrement_unknown_rejected_dir`

```elixir
defp maybe_decrement_unknown_rejected_dir(result, %{bytes: :unknown}) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6142: `defp maybe_decrement_unknown_rejected_dir`

```elixir
defp maybe_decrement_unknown_rejected_dir(result, _task), do: result
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 6144: `defp delete_queue_task_bytes`

```elixir
defp delete_queue_task_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6145: `defp delete_queue_task_bytes`

```elixir
defp delete_queue_task_bytes(_task), do: 0
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `_task` - задача cleanup/delete/rebuild или её идентификатор.

### line 6147: `defp file_bytes_for_delete`

```elixir
defp file_bytes_for_delete(_path, result, bytes_estimate)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `_path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.

### line 6152: `defp file_bytes_for_delete`

```elixir
defp file_bytes_for_delete(path, result, _bytes_estimate) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_bytes_estimate` - размер данных/лимит в байтах или счётчик объёма.

### line 6158: `defp regular_file_bytes`

```elixir
defp regular_file_bytes(path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 6166: `defp estimated_archive_hour_bytes`

```elixir
defp estimated_archive_hour_bytes(hour_path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `hour_path` - hour key/path или hour-level retention/index record.

### line 6181: `defp timed_cleanup_result`

```elixir
defp timed_cleanup_result(result, ms_key, count_key, fun) when is_function(fun, 0) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ms_key` - ключ или идентификатор cleanup/index/delete сущности.
- `count_key` - ключ или идентификатор cleanup/index/delete сущности.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6193: `defp timed_cleanup_result_with_result`

```elixir
defp timed_cleanup_result_with_result(result, ms_key, count_key, fun)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ms_key` - ключ или идентификатор cleanup/index/delete сущности.
- `count_key` - ключ или идентификатор cleanup/index/delete сущности.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6206: `defp timed_retention_report`

```elixir
defp timed_retention_report(report, ms_key, count_key, fun) when is_function(fun, 0) do
```

**Роль.** вычисляет retention candidates и проверяет границы хранения.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ms_key` - ключ или идентификатор cleanup/index/delete сущности.
- `count_key` - ключ или идентификатор cleanup/index/delete сущности.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6218: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_at) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `started_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6224: `defp edquot_reason`

```elixir
defp edquot_reason?(:edquot), do: true
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(:edquot)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6225: `defp edquot_reason`

```elixir
defp edquot_reason?({:error, reason}), do: edquot_reason?(reason)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?({:error, reason})` - причина pause/failure/retry или ошибка операции.

### line 6226: `defp edquot_reason`

```elixir
defp edquot_reason?({reason, _detail}), do: edquot_reason?(reason)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?({reason, _detail})` - причина pause/failure/retry или ошибка операции.

### line 6227: `defp edquot_reason`

```elixir
defp edquot_reason?(_reason), do: false
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_reason)` - причина pause/failure/retry или ошибка операции.

### line 6229: `defp notify_archive_retention_deleted`

```elixir
defp notify_archive_retention_deleted(camera_name, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `camera_name` - имя камеры, camera config или camera-level cleanup key.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6239: `defp day_end_ms`

```elixir
defp day_end_ms(day_name) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `day_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6252: `defp hour_end_ms`

```elixir
defp hour_end_ms(day_name, hour_name) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `day_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour_name` - hour key/path или hour-level retention/index record.

### line 6266: `defp preview_unix`

```elixir
defp preview_unix(file_name) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `file_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6283: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 6290: `defp cleanup_io_opts`

```elixir
defp cleanup_io_opts(lane, path, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `lane` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6304: `defp put_cleanup_io_volume`

```elixir
defp put_cleanup_io_volume(result, %{id: id}) when is_binary(id) and id != "" do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6308: `defp put_cleanup_io_volume`

```elixir
defp put_cleanup_io_volume(result, _volume), do: result
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level cleanup key.

### line 6310: `defp remove_empty_dir`

```elixir
defp remove_empty_dir(path), do: remove_empty_dir(path, nil)
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 6312: `defp remove_empty_dir`

```elixir
defp remove_empty_dir(path, result) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6326: `defp prune_empty_child_dirs`

```elixir
defp prune_empty_child_dirs(base_dir) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6334: `defp prune_empty_dir`

```elixir
defp prune_empty_dir(path) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.

### line 6344: `defp prune_empty_parent_dirs`

```elixir
defp prune_empty_parent_dirs(path, stop_dir, result) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `stop_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 6348: `defp prune_empty_parent_dir`

```elixir
defp prune_empty_parent_dir(path, stop_dir, result) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `path` - путь к archive/preview/timelapse файлу или директории.
- `stop_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
