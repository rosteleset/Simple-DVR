# `SesameDvr.Storage.ArchiveIndexWriter`

Legacy/compat writer для archive index mutations и cascading index updates.

- Исходник: `lib/sesame_dvr/storage/archive_index_writer.ex`
- Функций/клауза: 34

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Legacy/compat writer для archive index mutations и cascading index updates. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 10: `def upsert_hours`

```elixir
def upsert_hours(%Volume{} = volume, updates, opts \\ []) when is_list(updates) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 18: `def upsert_hours_with_stats`

```elixir
def upsert_hours_with_stats(%Volume{} = volume, updates, opts \\ []) when is_list(updates) do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 65: `def apply_retention_changes`

```elixir
def apply_retention_changes(%Volume{} = volume, deletes_by_camera, hour_updates, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `deletes_by_camera` - имя камеры, camera summary или camera-level ключ.
- `hour_updates` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 93: `defp apply_camera_deletes`

```elixir
defp apply_camera_deletes(volume, deletes_by_camera, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `deletes_by_camera` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 102: `defp sync_volume_index`

```elixir
defp sync_volume_index(volume, affected_cameras, upserted_camera_indexes, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `affected_cameras` - имя камеры, camera summary или camera-level ключ.
- `upserted_camera_indexes` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 134: `defp normalize_hour_updates`

```elixir
defp normalize_hour_updates(updates) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 148: `defp normalize_delete_hours_by_camera`

```elixir
defp normalize_delete_hours_by_camera(deletes_by_camera) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `deletes_by_camera` - имя камеры, camera summary или camera-level ключ.

### line 168: `defp normalize_delete_hour_keys`

```elixir
defp normalize_delete_hour_keys(%MapSet{} = hour_keys), do: MapSet.to_list(hour_keys)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hour_keys` - hour key/path или hour-level summary/delta.

### line 169: `defp normalize_delete_hour_keys`

```elixir
defp normalize_delete_hour_keys(hour_keys) when is_list(hour_keys), do: hour_keys
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hour_keys` - hour key/path или hour-level summary/delta.

### line 170: `defp normalize_delete_hour_keys`

```elixir
defp normalize_delete_hour_keys(hour_key) when is_binary(hour_key), do: [hour_key]
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hour_key` - hour key/path или hour-level summary/delta.

### line 171: `defp normalize_delete_hour_keys`

```elixir
defp normalize_delete_hour_keys(_other), do: []
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 173: `defp maybe_upsert_volume_index`

```elixir
defp maybe_upsert_volume_index(volume, camera_indexes, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_indexes` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 192: `defp do_upsert_volume_index`

```elixir
defp do_upsert_volume_index(volume, camera_indexes, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_indexes` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 200: `defp put_volume_index_timing`

```elixir
defp put_volume_index_timing(%{volume_index_flushes: flushes} = stats, started_ms)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `stats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 210: `defp put_volume_index_timing`

```elixir
defp put_volume_index_timing(stats, _started_ms), do: stats
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `stats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 212: `defp empty_hierarchy_stats`

```elixir
defp empty_hierarchy_stats do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- Нет явных параметров.

### line 250: `defp merge_hierarchy_stats`

```elixir
defp merge_hierarchy_stats(left, right) do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 274: `defp merge_timing_stats`

```elixir
defp merge_timing_stats(acc, left, right, prefix, count_key) do
```

**Роль.** возвращает статистику или snapshot состояния для API/Dashboard.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `count_key` - ключ или идентификатор записи/задачи/индекса.

### line 285: `defp sum_stat`

```elixir
defp sum_stat(left, right, key), do: int_stat(left, key) + int_stat(right, key)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 287: `defp max_stat`

```elixir
defp max_stat(left, right, key), do: max(int_stat(left, key), int_stat(right, key))
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 289: `defp last_stat`

```elixir
defp last_stat(left, right, key, count_key) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.
- `count_key` - ключ или идентификатор записи/задачи/индекса.

### line 297: `defp int_stat`

```elixir
defp int_stat(stats, key) when is_map(stats) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `stats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор записи/задачи/индекса.

### line 304: `defp int_stat`

```elixir
defp int_stat(_stats, _key), do: 0
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_stats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор записи/задачи/индекса.

### line 306: `defp camera_index_metrics`

```elixir
defp camera_index_metrics({:ok, %{stats: stats}}) when is_map(stats) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `{:ok, %{stats: stats}}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 313: `defp camera_index_metrics`

```elixir
defp camera_index_metrics(_result), do: %{}
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 315: `defp volume_index_metrics`

```elixir
defp volume_index_metrics({:ok, stats}) when is_map(stats) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `{:ok, stats}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 322: `defp volume_index_metrics`

```elixir
defp volume_index_metrics(_result), do: %{}
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 324: `defp monotonic_ms`

```elixir
defp monotonic_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- Нет явных параметров.

### line 326: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 328: `defp volume_index_opts`

```elixir
defp volume_index_opts(opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 345: `defp raw_io_opts`

```elixir
defp raw_io_opts(opts, lane, volume) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `lane` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level key.

### line 351: `defp maybe_upsert_legacy_global_catalog`

```elixir
defp maybe_upsert_legacy_global_catalog(volume, updates, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 363: `defp maybe_apply_legacy_retention_changes`

```elixir
defp maybe_apply_legacy_retention_changes(volume, deletes_by_camera, hour_updates, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `deletes_by_camera` - имя камеры, camera summary или camera-level ключ.
- `hour_updates` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 371: `defp legacy_global_catalog_updates_enabled`

```elixir
defp legacy_global_catalog_updates_enabled?(opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(opts) do` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
