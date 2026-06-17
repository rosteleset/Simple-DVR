# `SesameDvr.Storage.CatalogReader`

Высокоуровневое чтение storage catalog/ranges из HourIndex, CameraIndex и VolumeIndex.

- Исходник: `lib/sesame_dvr/storage/catalog_reader.ex`
- Функций/клауза: 88

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Высокоуровневое чтение storage catalog/ranges из HourIndex, CameraIndex и VolumeIndex. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 22: `def load`

```elixir
def load(%Config{} = config, opts \\ []) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 30: `def clear_cache`

```elixir
def clear_cache do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 37: `defp cached_load`

```elixir
defp cached_load(%Config{} = config, opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 57: `defp load_uncached`

```elixir
defp load_uncached(%Config{} = config, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 80: `defp status_snapshot_and_opts`

```elixir
defp status_snapshot_and_opts(%Config{} = config, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 91: `def ranges`

```elixir
def ranges(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 99: `defp legacy_ranges`

```elixir
defp legacy_ranges(%Config{} = config, camera_name, opts) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 111: `def gap_reasons`

```elixir
def gap_reasons(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 118: `def entries_in_range`

```elixir
def entries_in_range(%Config{} = config, camera_name, from_unix, to_unix, opts \\ [])
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 127: `defp legacy_entries_in_range`

```elixir
defp legacy_entries_in_range(%Config{} = config, camera_name, from_unix, to_unix, opts) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 153: `def playlist_entries`

```elixir
def playlist_entries(%Config{} = config, camera_name, from_unix, to_unix, opts \\ []) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 159: `def live_entries`

```elixir
def live_entries(%Config{} = config, camera_name, window, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 168: `defp legacy_live_entries`

```elixir
defp legacy_live_entries(%Config{} = config, camera_name, window, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 212: `def latest_entry`

```elixir
def latest_entry(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 220: `defp legacy_latest_entry`

```elixir
defp legacy_latest_entry(%Config{} = config, camera_name, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 233: `def latest_summary_entry`

```elixir
def latest_summary_entry(%Config{} = config, camera_name, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 242: `defp legacy_latest_summary_entry`

```elixir
defp legacy_latest_summary_entry(%Config{} = config, camera_name, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 253: `defp hierarchical_read_path`

```elixir
defp hierarchical_read_path?(opts) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `?(opts) do` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 259: `defp online_volume_ids`

```elixir
defp online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 266: `defp online_volume_ids`

```elixir
defp online_volume_ids(_status_snapshot), do: MapSet.new()
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_status_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 268: `defp unavailable_volumes`

```elixir
defp unavailable_volumes(volumes, status_snapshot, online_ids) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.
- `status_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `online_ids` - ключ или идентификатор записи/задачи/индекса.

### line 289: `defp gap_reason`

```elixir
defp gap_reason(%{state: "disabled"} = volume, camera_name) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 293: `defp gap_reason`

```elixir
defp gap_reason(volume, camera_name) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 297: `defp unavailable_gap_reason`

```elixir
defp unavailable_gap_reason(volume, camera_name, reason) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 309: `defp load_volume_catalog`

```elixir
defp load_volume_catalog(%Volume{} = volume, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 342: `defp legacy_global_catalog_read_fallback`

```elixir
defp legacy_global_catalog_read_fallback?(opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(opts) do` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 354: `defp summary_ranges`

```elixir
defp summary_ranges(%{summary: %{ranges: ranges}}) when is_list(ranges), do: ranges
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 355: `defp summary_ranges`

```elixir
defp summary_ranges(_placement), do: []
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 357: `defp merge_ranges`

```elixir
defp merge_ranges([], _segment_duration), do: []
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 359: `defp merge_ranges`

```elixir
defp merge_ranges(ranges, segment_duration) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `ranges` - диапазон времени/архива, который читается, merge-ится или кешируется.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 366: `defp merge_range`

```elixir
defp merge_range([], range, _segment_duration), do: [range]
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `range` - диапазон времени/архива, который читается, merge-ится или кешируется.
- `_segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 368: `defp merge_range`

```elixir
defp merge_range([current | rest], range, segment_duration) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `[current | rest]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `range` - диапазон времени/архива, который читается, merge-ится или кешируется.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 380: `defp placement_intersects`

```elixir
defp placement_intersects?(placement, from_unix, to_unix) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(placement, from_unix, to_unix) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 386: `defp range_intersects`

```elixir
defp range_intersects?(%{from: range_from, duration: duration}, from_unix, to_unix)
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `?(%{from: range_from, duration: duration}, from_unix, to_unix)` - диапазон времени/архива, который читается, merge-ится или кешируется.

### line 392: `defp range_intersects`

```elixir
defp range_intersects?(_range, _from_unix, _to_unix), do: false
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `?(_range, _from_unix, _to_unix)` - диапазон времени/архива, который читается, merge-ится или кешируется.

### line 394: `defp placement_entries_in_range`

```elixir
defp placement_entries_in_range( volumes_by_id, camera_name, %{volume_id: volume_id} = placement, from_unix, to_unix, segment_duration, opts ) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `volumes_by_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 415: `defp placement_recent_entries`

```elixir
defp placement_recent_entries(_volumes_by_id, _camera_name, _placement, 0, _opts), do: []
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_volumes_by_id` - storage volume, volume id/root или volume-level key.
- `_camera_name` - имя камеры, camera summary или camera-level ключ.
- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 417: `defp placement_recent_entries`

```elixir
defp placement_recent_entries( volumes_by_id, camera_name, %{volume_id: volume_id} = placement, limit, opts )
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volumes_by_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 437: `defp placement_latest_entry`

```elixir
defp placement_latest_entry( volumes_by_id, camera_name, %{volume_id: volume_id} = placement, opts ) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volumes_by_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 453: `defp live_acc_entries`

```elixir
defp live_acc_entries({entries, _count}), do: entries
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `{entries, _count}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 454: `defp live_acc_entries`

```elixir
defp live_acc_entries(entries) when is_list(entries), do: entries
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 456: `defp index_segments`

```elixir
defp index_segments(%{segments: segments}) when is_list(segments), do: segments
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 457: `defp index_segments`

```elixir
defp index_segments(_index), do: []
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 459: `defp load_hour_index`

```elixir
defp load_hour_index(%Volume{} = volume, camera_name, %{hour_path: hour_path} = placement, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 478: `defp hour_path_to_key`

```elixir
defp hour_path_to_key(hour_path, camera_name) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `hour_path` - hour key/path или hour-level summary/delta.
- `camera_name` - имя камеры, camera summary или camera-level ключ.

### line 487: `defp segment_entry`

```elixir
defp segment_entry(index, %Volume{} = volume, segment) do
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level key.
- `segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 509: `defp placement_latest_ms`

```elixir
defp placement_latest_ms(%{summary: %{to_unix_ms: unix_ms}}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 512: `defp placement_latest_ms`

```elixir
defp placement_latest_ms(%{summary: %{ranges: ranges}}) when is_list(ranges) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 524: `defp placement_latest_ms`

```elixir
defp placement_latest_ms(_placement), do: 0
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 526: `defp placement_summary_entry`

```elixir
defp placement_summary_entry(nil), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 528: `defp placement_summary_entry`

```elixir
defp placement_summary_entry(placement) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 542: `defp placement_count`

```elixir
defp placement_count(%{summary: %{count: count}}) when is_integer(count), do: count
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 543: `defp placement_count`

```elixir
defp placement_count(_placement), do: 0
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 545: `defp take_recent`

```elixir
defp take_recent(_entries, 0), do: []
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 547: `defp take_recent`

```elixir
defp take_recent(entries, window) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 554: `defp segment_intersects`

```elixir
defp segment_intersects?(%{unix: segment_from} = segment, from_unix, to_unix, segment_duration)
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `?(%{unix: segment_from}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 560: `defp segment_intersects`

```elixir
defp segment_intersects?(_segment, _from_unix, _to_unix, _segment_duration), do: false
```

**Роль.** работает с временными диапазонами/segments для playback/status.

**Параметры.**

- `?(_segment, _from_unix, _to_unix, _segment_duration)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 562: `defp entry_intersects`

```elixir
defp entry_intersects?(entry, from_unix, to_unix, segment_duration) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(entry, from_unix, to_unix, segment_duration) do` - запись index/cache/job store, обрабатываемая функцией.

### line 568: `defp dedupe_entries`

```elixir
defp dedupe_entries(entries, camera_name, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 576: `defp entry_identity`

```elixir
defp entry_identity(entry) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.

### line 583: `defp dedupe_group`

```elixir
defp dedupe_group([entry], _camera_name, _opts), do: entry
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `[entry]` - запись index/cache/job store, обрабатываемая функцией.
- `_camera_name` - имя камеры, camera summary или camera-level ключ.
- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 585: `defp dedupe_group`

```elixir
defp dedupe_group(entries, camera_name, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 606: `defp conflict_entry`

```elixir
defp conflict_entry(selected, alternatives, camera_name, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `selected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `alternatives` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 614: `defp checksum_duplicate_entries`

```elixir
defp checksum_duplicate_entries(entries) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 628: `defp file_sha256`

```elixir
defp file_sha256(path) when is_binary(path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 640: `defp file_sha256`

```elixir
defp file_sha256(_path), do: {:error, "missing_path"}
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_path` - путь к index/artifact файлу или каталогу.

### line 642: `defp sha256_stream`

```elixir
defp sha256_stream(io) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `io` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 649: `defp sha256_stream`

```elixir
defp sha256_stream(io, context) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `io` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `context` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 656: `defp maybe_log_conflict`

```elixir
defp maybe_log_conflict(camera_name, entries, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 670: `defp conflict_alternative`

```elixir
defp conflict_alternative(entry) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `entry` - запись index/cache/job store, обрабатываемая функцией.

### line 683: `defp drop_nil_values`

```elixir
defp drop_nil_values(map) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 687: `defp view_cache_enabled`

```elixir
defp view_cache_enabled?(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `?(opts) do` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 694: `defp view_cache_ttl_ms`

```elixir
defp view_cache_ttl_ms(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 706: `defp normalize_view_cache_ttl_ms`

```elixir
defp normalize_view_cache_ttl_ms(value) when is_integer(value), do: max(value, 0)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 707: `defp normalize_view_cache_ttl_ms`

```elixir
defp normalize_view_cache_ttl_ms(_value), do: @default_view_cache_ttl_ms
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 709: `defp cached_status_snapshot`

```elixir
defp cached_status_snapshot(%Config{} = config, opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 732: `defp status_snapshot_cache_enabled`

```elixir
defp status_snapshot_cache_enabled?(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `?(opts) do` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 741: `defp status_snapshot_cache_ttl_ms`

```elixir
defp status_snapshot_cache_ttl_ms(opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 753: `defp normalize_status_snapshot_cache_ttl_ms`

```elixir
defp normalize_status_snapshot_cache_ttl_ms(value) when is_integer(value), do: max(value, 0)
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 754: `defp normalize_status_snapshot_cache_ttl_ms`

```elixir
defp normalize_status_snapshot_cache_ttl_ms(_value), do: @default_status_snapshot_cache_ttl_ms
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 756: `defp status_snapshot_cache_key`

```elixir
defp status_snapshot_cache_key(%Config{} = config, opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 763: `defp view_cache_key`

```elixir
defp view_cache_key(%Config{} = config, status_snapshot, opts) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `status_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 771: `defp status_snapshot_key`

```elixir
defp status_snapshot_key(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 785: `defp status_snapshot_key`

```elixir
defp status_snapshot_key(_snapshot), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 787: `defp ensure_view_cache_table`

```elixir
defp ensure_view_cache_table do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 807: `defp ensure_status_snapshot_cache_table`

```elixir
defp ensure_status_snapshot_cache_table do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- Нет явных параметров.

### line 827: `defp clear_table`

```elixir
defp clear_table(table_name) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 834: `defp prune_view_cache`

```elixir
defp prune_view_cache(table) do
```

**Роль.** обслуживает ETS/cache состояние и его инвалидацию/TTL.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
