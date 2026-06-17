# `SesameDvr.Storage.GlobalCatalog`

Legacy/global catalog compatibility layer для старых storage layouts.

- Исходник: `lib/sesame_dvr/storage/global_catalog.ex`
- Функций/клауза: 78

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Legacy/global catalog compatibility layer для старых storage layouts. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 17: `def path`

```elixir
def path(%Volume{root: root}) when is_binary(root) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.

### line 21: `def load`

```elixir
def load(%Volume{} = volume) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.

### line 35: `defp load_uncached`

```elixir
defp load_uncached(%Volume{} = volume, catalog_path) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `catalog_path` - путь к index/artifact файлу или каталогу.

### line 45: `def save`

```elixir
def save(%Volume{} = volume, catalog, opts \\ []) when is_map(catalog) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 65: `def rebuild`

```elixir
def rebuild(%Volume{} = volume, opts \\ []) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 80: `def concurrency_limits`

```elixir
def concurrency_limits(cameras_total \\ nil) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `cameras_total` - имя камеры, camera summary или camera-level ключ.

### line 90: `def upsert_hour`

```elixir
def upsert_hour( %Volume{} = volume, camera, hour_key, hour_path, hour_index, opts \\ [] )
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `hour_path` - hour key/path или hour-level summary/delta.
- `hour_index` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 114: `def upsert_hours`

```elixir
def upsert_hours(%Volume{} = volume, updates, opts \\ []) when is_list(updates) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 124: `defp do_upsert_hours`

```elixir
defp do_upsert_hours(%Volume{} = volume, updates, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 145: `defp normalize_hour_updates`

```elixir
defp normalize_hour_updates(updates) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `updates` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 171: `defp normalize_delete_hours_by_camera`

```elixir
defp normalize_delete_hours_by_camera(deletes_by_camera) when is_map(deletes_by_camera) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `deletes_by_camera` - имя камеры, camera summary или camera-level ключ.

### line 190: `defp normalize_delete_hour_keys`

```elixir
defp normalize_delete_hour_keys(%MapSet{} = hour_keys), do: MapSet.to_list(hour_keys)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hour_keys` - hour key/path или hour-level summary/delta.

### line 192: `defp normalize_delete_hour_keys`

```elixir
defp normalize_delete_hour_keys(hour_keys) when is_list(hour_keys), do: Enum.filter(hour_keys, &is_binary/1)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hour_keys` - hour key/path или hour-level summary/delta.

### line 195: `defp normalize_delete_hour_keys`

```elixir
defp normalize_delete_hour_keys(hour_key) when is_binary(hour_key), do: [hour_key]
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hour_key` - hour key/path или hour-level summary/delta.

### line 196: `defp normalize_delete_hour_keys`

```elixir
defp normalize_delete_hour_keys(_other), do: []
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 198: `defp apply_deleted_hours`

```elixir
defp apply_deleted_hours(cameras, deletes_by_camera) when is_map(cameras) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `cameras` - имя камеры, camera summary или camera-level ключ.
- `deletes_by_camera` - имя камеры, camera summary или camera-level ключ.

### line 213: `defp upsert_hour_update`

```elixir
defp upsert_hour_update( %Volume{} = volume, %{camera: camera, hour_key: hour_key, hour_path: hour_path, hour_index: hour_index}, cameras ) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cameras` - имя камеры, camera summary или camera-level ключ.

### line 225: `def delete_hours`

```elixir
def delete_hours(%Volume{} = volume, camera, hour_keys)
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level ключ.
- `hour_keys` - hour key/path или hour-level summary/delta.

### line 264: `def delete_camera`

```elixir
def delete_camera(%Volume{} = volume, camera) when is_binary(camera) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level ключ.

### line 281: `def apply_retention_changes`

```elixir
def apply_retention_changes(%Volume{} = volume, deletes_by_camera, hour_updates, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `deletes_by_camera` - имя камеры, camera summary или camera-level ключ.
- `hour_updates` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 313: `def build`

```elixir
def build(%Volume{} = volume, opts \\ []) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 369: `def merge`

```elixir
def merge(catalogs) when is_list(catalogs) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `catalogs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 388: `defp camera_catalog`

```elixir
defp camera_catalog(volume, camera, camera_path, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level ключ.
- `camera_path` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 445: `defp build_camera_catalogs`

```elixir
defp build_camera_catalogs(volume, camera_infos, _hours_total, concurrency, opts)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_infos` - имя камеры, camera summary или camera-level ключ.
- `_hours_total` - hour key/path или hour-level summary/delta.
- `concurrency` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 498: `defp build_camera_catalogs`

```elixir
defp build_camera_catalogs(volume, camera_infos, hours_total, concurrency, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_infos` - имя камеры, camera summary или camera-level ключ.
- `hours_total` - hour key/path или hour-level summary/delta.
- `concurrency` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 553: `defp run_parallel_camera_catalogs`

```elixir
defp run_parallel_camera_catalogs( volume, pending, running, results, counter, progress, opts, concurrency_provider, fallback_concurrency ) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `pending` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `running` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `counter` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `concurrency_provider` - ключ или идентификатор записи/задачи/индекса.
- `fallback_concurrency` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 652: `defp start_pending_camera_catalogs`

```elixir
defp start_pending_camera_catalogs( volume, pending, running, counter, progress, opts, concurrency_provider, fallback_concurrency ) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `pending` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `running` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `counter` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `concurrency_provider` - ключ или идентификатор записи/задачи/индекса.
- `fallback_concurrency` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 679: `defp start_camera_catalog_task`

```elixir
defp start_camera_catalog_task(volume, info, counter, progress, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `counter` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 712: `defp do_camera_catalog`

```elixir
defp do_camera_catalog(volume, camera, _camera_path, hour_dirs, opts, progress_fun) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level ключ.
- `_camera_path` - имя камеры, camera summary или camera-level ключ.
- `hour_dirs` - hour key/path или hour-level summary/delta.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `progress_fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 748: `defp update_parallel_progress`

```elixir
defp update_parallel_progress( counter, progress, phase, volume_id, camera, hour_index, segment_delta, camera_hours_total ) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `counter` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `phase` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level ключ.
- `hour_index` - hour key/path или hour-level summary/delta.
- `segment_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_hours_total` - имя камеры, camera summary или camera-level ключ.

### line 787: `defp progress_hour_increment`

```elixir
defp progress_hour_increment("hour_done"), do: 1
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `"hour_done"` - hour key/path или hour-level summary/delta.

### line 788: `defp progress_hour_increment`

```elixir
defp progress_hour_increment("hour_skipped"), do: 1
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `"hour_skipped"` - hour key/path или hour-level summary/delta.

### line 789: `defp progress_hour_increment`

```elixir
defp progress_hour_increment(_phase), do: 0
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_phase` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 791: `defp progress_segment_increment`

```elixir
defp progress_segment_increment("hour_done", segment_delta) when is_integer(segment_delta), do: segment_delta
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `"hour_done"` - hour key/path или hour-level summary/delta.
- `segment_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 794: `defp progress_segment_increment`

```elixir
defp progress_segment_increment(_phase, _segment_delta), do: 0
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `_phase` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_segment_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 796: `defp emit_parallel_camera_done`

```elixir
defp emit_parallel_camera_done(counter, progress, volume_id, camera, camera_counts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `counter` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level ключ.
- `camera_counts` - имя камеры, camera summary или camera-level ключ.

### line 821: `defp update_counter_concurrency`

```elixir
defp update_counter_concurrency(counter, target_concurrency, active_concurrency) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `counter` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `target_concurrency` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_concurrency` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 832: `defp concurrency_progress`

```elixir
defp concurrency_progress(snapshot, opts \\ []) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 847: `defp catalog_concurrency_provider`

```elixir
defp catalog_concurrency_provider(opts, cameras_total, fallback) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `cameras_total` - имя камеры, camera summary или camera-level ключ.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 864: `defp current_catalog_concurrency`

```elixir
defp current_catalog_concurrency(provider, fallback) when is_function(provider, 0) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `provider` - ключ или идентификатор записи/задачи/индекса.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 874: `defp camera_concurrency`

```elixir
defp camera_concurrency(_opts, cameras_total) when cameras_total <= 1, do: 1
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `cameras_total` - имя камеры, camera summary или camera-level ключ.

### line 876: `defp camera_concurrency`

```elixir
defp camera_concurrency(opts, cameras_total) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `cameras_total` - имя камеры, camera summary или camera-level ключ.

### line 885: `defp max_camera_concurrency`

```elixir
defp max_camera_concurrency(cameras_total)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `cameras_total` - имя камеры, camera summary или camera-level ключ.

### line 893: `defp max_camera_concurrency`

```elixir
defp max_camera_concurrency(_cameras_total), do: max(System.schedulers_online(), 1)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_cameras_total` - имя камеры, camera summary или camera-level ключ.

### line 895: `defp default_camera_concurrency`

```elixir
defp default_camera_concurrency do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- Нет явных параметров.

### line 908: `defp ceil_div`

```elixir
defp ceil_div(value, divisor), do: div(value + divisor - 1, divisor)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `divisor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 910: `defp normalize_concurrency`

```elixir
defp normalize_concurrency(value, fallback)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 912: `defp normalize_concurrency`

```elixir
defp normalize_concurrency(value, _fallback) when is_integer(value), do: value
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 914: `defp normalize_concurrency`

```elixir
defp normalize_concurrency(value, fallback) when is_binary(value) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 921: `defp normalize_concurrency`

```elixir
defp normalize_concurrency(_value, fallback), do: fallback
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 923: `defp tag_volume`

```elixir
defp tag_volume(hours, volume_id) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `hours` - hour key/path или hour-level summary/delta.
- `volume_id` - storage volume, volume id/root или volume-level key.

### line 930: `defp catalog_camera_names`

```elixir
defp catalog_camera_names(opts) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 941: `defp catalog_for_rebuild_save`

```elixir
defp catalog_for_rebuild_save(catalog, _volume, []), do: catalog
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level key.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 943: `defp catalog_for_rebuild_save`

```elixir
defp catalog_for_rebuild_save(catalog, %Volume{} = volume, camera_names) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level key.
- `camera_names` - имя камеры, camera summary или camera-level ключ.

### line 963: `defp empty_catalog`

```elixir
defp empty_catalog(%Volume{id: volume_id}) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.

### line 972: `defp with_write_lock`

```elixir
defp with_write_lock(%Volume{} = volume, fun) when is_function(fun, 0) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 976: `defp write_lock_key`

```elixir
defp write_lock_key(%Volume{id: id, root: root}) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.

### line 980: `defp hour_placement`

```elixir
defp hour_placement(%Volume{root: root} = volume, hour_path, index) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `hour_path` - hour key/path или hour-level summary/delta.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 993: `defp encode`

```elixir
defp encode(catalog, compression_level)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `compression_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 998: `defp encode`

```elixir
defp encode(catalog, _compression_level), do: :erlang.term_to_binary(catalog)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_compression_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1000: `defp decode`

```elixir
defp decode(body) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1011: `defp validate`

```elixir
defp validate(%{volume_id: volume_id, cameras: cameras}, volume_id) when is_map(cameras), do: :ok
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_id` - storage volume, volume id/root или volume-level key.

### line 1014: `defp validate`

```elixir
defp validate(_catalog, _volume_id), do: :error
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume_id` - storage volume, volume id/root или volume-level key.

### line 1016: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 1023: `defp emit_progress`

```elixir
defp emit_progress(nil, _progress), do: :ok
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1025: `defp emit_progress`

```elixir
defp emit_progress(progress, update) when is_function(progress, 1) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `update` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1034: `defp emit_progress`

```elixir
defp emit_progress(_progress, _update), do: :ok
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_update` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1036: `defp progress_percent`

```elixir
defp progress_percent(_done, total) when total in [nil, 0], do: 100
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_done` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1038: `defp progress_percent`

```elixir
defp progress_percent(done, total) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `done` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1046: `defp progress_percent`

```elixir
defp progress_percent(done, total, current_done, current_total) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `done` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `current_done` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `current_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1057: `defp file_fingerprint`

```elixir
defp file_fingerprint(path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 1064: `defp cached_catalog`

```elixir
defp cached_catalog(catalog_path, volume_id, fingerprint) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `catalog_path` - путь к index/artifact файлу или каталогу.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `fingerprint` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1074: `defp put_cached_catalog`

```elixir
defp put_cached_catalog(catalog_path, volume_id, fingerprint, catalog) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `catalog_path` - путь к index/artifact файлу или каталогу.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `fingerprint` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1082: `defp refresh_cached_catalog`

```elixir
defp refresh_cached_catalog(catalog_path, volume_id, catalog) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `catalog_path` - путь к index/artifact файлу или каталогу.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1089: `defp maybe_clear_reader_view_cache`

```elixir
defp maybe_clear_reader_view_cache(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 1097: `defp clear_reader_view_cache`

```elixir
defp clear_reader_view_cache do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 1105: `defp ensure_cache_table`

```elixir
defp ensure_cache_table do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 1125: `defp prune_cache`

```elixir
defp prune_cache(table) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
