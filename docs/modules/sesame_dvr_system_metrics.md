# `SesameDvr.SystemMetrics`

Снимает текущий системный snapshot для Dashboard/API.

- Исходник: `lib/sesame_dvr/system_metrics.ex`
- Функций/клауза: 354

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Снимает текущий системный snapshot для Dashboard/API. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в metrics/profiling/debug pipeline.

## Функции

### line 118: `def snapshot`

```elixir
def snapshot(opts \\ []) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 124: `def snapshot_json`

```elixir
def snapshot_json(opts \\ []) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 136: `defp snapshot_from_opts`

```elixir
defp snapshot_from_opts(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 144: `defp snapshot_opts`

```elixir
defp snapshot_opts(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 175: `defp cached_snapshot`

```elixir
defp cached_snapshot(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 192: `defp cached_snapshot_json`

```elixir
defp cached_snapshot_json(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 213: `defp snapshot_cache_key`

```elixir
defp snapshot_cache_key(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 221: `defp build_snapshot`

```elixir
defp build_snapshot(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 358: `defp maybe_timed`

```elixir
defp maybe_timed(%{include_timing: true}, phase, timings, fun) when is_function(fun, 0) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `phase` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 365: `defp maybe_timed`

```elixir
defp maybe_timed(_opts, _phase, timings, fun) when is_function(fun, 0), do: {fun.(), timings}
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.
- `_phase` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 367: `defp timing_snapshot`

```elixir
defp timing_snapshot(timings) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `timings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 376: `defp ui_snapshot`

```elixir
defp ui_snapshot(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 386: `defp retention_wal_debug_snapshot`

```elixir
defp retention_wal_debug_snapshot(%{include_retention_wal_debug: true}, snapshot_fun), do: snapshot_fun.()
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `snapshot_fun` - метрический sample/snapshot для history или Dashboard.

### line 389: `defp retention_wal_debug_snapshot`

```elixir
defp retention_wal_debug_snapshot(_opts, _snapshot_fun), do: %{status: "disabled"}
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.
- `_snapshot_fun` - метрический sample/snapshot для history или Dashboard.

### line 391: `defp debug_diagnostics_snapshot`

```elixir
defp debug_diagnostics_snapshot(%{debug_diagnostics: true}, snapshot_fun), do: snapshot_fun.()
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `snapshot_fun` - метрический sample/snapshot для history или Dashboard.

### line 392: `defp debug_diagnostics_snapshot`

```elixir
defp debug_diagnostics_snapshot(_opts, _snapshot_fun), do: %{status: "disabled"}
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.
- `_snapshot_fun` - метрический sample/snapshot для history или Dashboard.

### line 394: `defp cache_snapshot`

```elixir
defp cache_snapshot(retention) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `retention` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 425: `defp segment_index_live_head_stats`

```elixir
defp segment_index_live_head_stats do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 437: `defp native_io_gateway_snapshot`

```elixir
defp native_io_gateway_snapshot(disk_io_scheduler) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `disk_io_scheduler` - BEAM process/scheduler profiling input.

### line 448: `defp native_io_gateway_with_disk_io_breakdown`

```elixir
defp native_io_gateway_with_disk_io_breakdown(%{} = snapshot, %{} = disk_io_scheduler) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `disk_io_scheduler` - BEAM process/scheduler profiling input.

### line 467: `defp native_io_gateway_with_disk_io_breakdown`

```elixir
defp native_io_gateway_with_disk_io_breakdown(snapshot, _disk_io_scheduler), do: snapshot
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `_disk_io_scheduler` - BEAM process/scheduler profiling input.

### line 469: `defp disk_io_native_gateway_breakdown`

```elixir
defp disk_io_native_gateway_breakdown(%{} = disk_io_scheduler) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disk_io_scheduler` - BEAM process/scheduler profiling input.

### line 492: `defp disk_io_native_gateway_breakdown`

```elixir
defp disk_io_native_gateway_breakdown(_disk_io_scheduler), do: %{}
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_disk_io_scheduler` - BEAM process/scheduler profiling input.

### line 494: `defp disk_io_native_gateway_lane_breakdown`

```elixir
defp disk_io_native_gateway_lane_breakdown(%{} = lane) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `lane` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 519: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label("archive_index_hour"), do: "hour"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"archive_index_hour"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 520: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label("catalog_camera_index"), do: "camera catalog"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"catalog_camera_index"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 521: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label("camera_index_materializer"), do: "camera mat"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"camera_index_materializer"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 522: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label("catalog_volume_index"), do: "volume catalog"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"catalog_volume_index"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 523: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label("volume_index_materializer"), do: "volume mat"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"volume_index_materializer"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 524: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label("retention_index"), do: "retention"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"retention_index"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 525: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label("delete_file"), do: "delete files"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"delete_file"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 526: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label("delete_dir"), do: "delete dirs"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"delete_dir"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 527: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label("timelapse"), do: "timelapse"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"timelapse"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 528: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label("preview"), do: "preview"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"preview"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 529: `defp disk_io_native_gateway_lane_label`

```elixir
defp disk_io_native_gateway_lane_label(lane), do: lane || "-"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `lane` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 531: `defp native_io_gateway_with_rates`

```elixir
defp native_io_gateway_with_rates(%{} = snapshot) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.

### line 539: `defp native_io_gateway_with_rates`

```elixir
defp native_io_gateway_with_rates(snapshot), do: snapshot
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.

### line 541: `defp enrich_native_io_gateway_rates`

```elixir
defp enrich_native_io_gateway_rates(snapshot, %{at_ms: previous_ms, snapshot: previous}, now_ms)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 562: `defp enrich_native_io_gateway_rates`

```elixir
defp enrich_native_io_gateway_rates(snapshot, _previous, _now_ms), do: snapshot
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `_previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 564: `defp enrich_native_io_gateway_volume_rates`

```elixir
defp enrich_native_io_gateway_volume_rates(volumes, previous_by_volume, elapsed_seconds)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `volumes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_by_volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 581: `defp enrich_native_io_gateway_volume_rates`

```elixir
defp enrich_native_io_gateway_volume_rates(volumes, _previous_by_volume, _elapsed_seconds), do: volumes
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `volumes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous_by_volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 584: `defp enrich_native_io_gateway_class_rates`

```elixir
defp enrich_native_io_gateway_class_rates(classes, previous_by_class, elapsed_seconds)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `classes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_by_class` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 601: `defp enrich_native_io_gateway_class_rates`

```elixir
defp enrich_native_io_gateway_class_rates(classes, _previous_by_class, _elapsed_seconds), do: classes
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `classes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous_by_class` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 604: `defp native_io_gateway_class_rates`

```elixir
defp native_io_gateway_class_rates(row, previous, elapsed_seconds) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `row` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 655: `defp map_by_key`

```elixir
defp map_by_key(items, key) when is_list(items) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `items` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 663: `defp map_by_key`

```elixir
defp map_by_key(_items, _key), do: %{}
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_items` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор trace/history/cache записи.

### line 665: `defp native_gateway_update`

```elixir
defp native_gateway_update(%{} = map, key, default, fun) when is_function(fun, 1) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 670: `defp native_gateway_get`

```elixir
defp native_gateway_get(%{} = map, key) when is_atom(key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 674: `defp native_gateway_get`

```elixir
defp native_gateway_get(_map, _key), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор trace/history/cache записи.

### line 676: `defp native_gateway_key`

```elixir
defp native_gateway_key(%{} = map, key) when is_atom(key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 686: `defp ns_counter_rate_ms`

```elixir
defp ns_counter_rate_ms(current, previous, key, elapsed_seconds) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.
- `elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 693: `defp native_gateway_counter_rate`

```elixir
defp native_gateway_counter_rate(current, previous, key, elapsed_seconds) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.
- `elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 700: `defp native_gateway_counter_delta`

```elixir
defp native_gateway_counter_delta(current, previous, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 711: `defp native_gateway_number`

```elixir
defp native_gateway_number(%{} = row, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `row` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 719: `defp native_gateway_number`

```elixir
defp native_gateway_number(_row, _key), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_row` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор trace/history/cache записи.

### line 721: `defp avg_ns_delta_ms`

```elixir
defp avg_ns_delta_ms(ns_delta, count_delta)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `ns_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `count_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 725: `defp avg_ns_delta_ms`

```elixir
defp avg_ns_delta_ms(_ns_delta, _count_delta), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_ns_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_count_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 727: `defp maybe_put_rate`

```elixir
defp maybe_put_rate(map, _key, nil), do: map
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор trace/history/cache записи.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 728: `defp maybe_put_rate`

```elixir
defp maybe_put_rate(map, key, value), do: Map.put(map, key, value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 730: `defp raw_file_io_snapshot`

```elixir
defp raw_file_io_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 740: `defp raw_file_io_with_rates`

```elixir
defp raw_file_io_with_rates(%{} = snapshot) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.

### line 748: `defp raw_file_io_with_rates`

```elixir
defp raw_file_io_with_rates(snapshot), do: snapshot
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.

### line 750: `defp enrich_raw_file_io_rates`

```elixir
defp enrich_raw_file_io_rates(snapshot, %{at_ms: previous_ms, snapshot: previous}, now_ms)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 778: `defp enrich_raw_file_io_rates`

```elixir
defp enrich_raw_file_io_rates(snapshot, _previous, _now_ms), do: snapshot
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `_previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 780: `defp enrich_raw_file_io_operation_rates`

```elixir
defp enrich_raw_file_io_operation_rates(operations, previous_by_operation, elapsed_seconds)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `operations` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_by_operation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 797: `defp enrich_raw_file_io_operation_rates`

```elixir
defp enrich_raw_file_io_operation_rates(operations, _previous_by_operation, _elapsed_seconds), do: operations
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `operations` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous_by_operation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 800: `defp enrich_raw_file_io_error_rates`

```elixir
defp enrich_raw_file_io_error_rates(rows, previous_by_key, elapsed_seconds)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `rows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_by_key` - ключ или идентификатор trace/history/cache записи.
- `elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 817: `defp enrich_raw_file_io_error_rates`

```elixir
defp enrich_raw_file_io_error_rates(rows, _previous_by_key, _elapsed_seconds), do: rows
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `rows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous_by_key` - ключ или идентификатор trace/history/cache записи.
- `_elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 819: `defp raw_file_io_error_breakdown_by_key`

```elixir
defp raw_file_io_error_breakdown_by_key(rows) when is_list(rows) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `rows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 826: `defp raw_file_io_error_breakdown_by_key`

```elixir
defp raw_file_io_error_breakdown_by_key(_rows), do: %{}
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_rows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 828: `defp raw_file_io_error_breakdown_key`

```elixir
defp raw_file_io_error_breakdown_key(row) when is_map(row) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `row` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 836: `defp raw_file_io_counter_rates`

```elixir
defp raw_file_io_counter_rates(row, previous, elapsed_seconds) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `row` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 868: `defp avg_delta`

```elixir
defp avg_delta(total_delta, count_delta)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `total_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `count_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 872: `defp avg_delta`

```elixir
defp avg_delta(_total_delta, _count_delta), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_total_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_count_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 874: `defp hour_index_hidx_snapshot`

```elixir
defp hour_index_hidx_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 883: `defp camera_index_cidx_snapshot`

```elixir
defp camera_index_cidx_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 892: `defp motion_event_range_store_snapshot`

```elixir
defp motion_event_range_store_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 902: `defp motion_event_range_store_with_rates`

```elixir
defp motion_event_range_store_with_rates(%{} = snapshot) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.

### line 910: `defp motion_event_range_store_with_rates`

```elixir
defp motion_event_range_store_with_rates(snapshot), do: snapshot
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.

### line 912: `defp enrich_motion_event_range_store_rates`

```elixir
defp enrich_motion_event_range_store_rates( snapshot, %{at_ms: previous_ms, snapshot: previous}, now_ms )
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 937: `defp enrich_motion_event_range_store_rates`

```elixir
defp enrich_motion_event_range_store_rates(snapshot, _previous, _now_ms), do: snapshot
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `_previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 939: `defp motion_event_range_store_operation_rates`

```elixir
defp motion_event_range_store_operation_rates(%{} = current, previous, elapsed_seconds) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 959: `defp motion_event_range_store_operation_rates`

```elixir
defp motion_event_range_store_operation_rates(current, _previous, _elapsed_seconds), do: current
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_elapsed_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 961: `defp disk_io_scheduler_snapshot`

```elixir
defp disk_io_scheduler_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 970: `defp timelapse_snapshot`

```elixir
defp timelapse_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 975: `defp write_queue_snapshot`

```elixir
defp write_queue_snapshot(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1009: `defp compact_write_queue_snapshot`

```elixir
defp compact_write_queue_snapshot(snapshot, true), do: snapshot
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1011: `defp compact_write_queue_snapshot`

```elixir
defp compact_write_queue_snapshot(snapshot, false) when is_map(snapshot) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1018: `defp compact_write_queue_snapshot`

```elixir
defp compact_write_queue_snapshot(snapshot, _include_details?), do: snapshot
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `_include_details?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1020: `defp drop_shard_details`

```elixir
defp drop_shard_details(stats) when is_map(stats), do: Map.delete(stats, :shards)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `stats` - runtime metrics/statistics map.

### line 1021: `defp drop_shard_details`

```elixir
defp drop_shard_details(stats), do: stats
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `stats` - runtime metrics/statistics map.

### line 1023: `defp write_queue_stats`

```elixir
defp write_queue_stats(stats_fun) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `stats_fun` - runtime metrics/statistics map.

### line 1032: `defp ingest_profile_summary_snapshot`

```elixir
defp ingest_profile_summary_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 1045: `defp await_write_queue_stats`

```elixir
defp await_write_queue_stats(task, deadline_ms) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `task` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `deadline_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1055: `defp retention_snapshot`

```elixir
defp retention_snapshot(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1099: `defp json_safe`

```elixir
defp json_safe(value) when is_map(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1105: `defp json_safe`

```elixir
defp json_safe(value) when is_list(value), do: Enum.map(value, &json_safe/1)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1107: `defp json_safe`

```elixir
defp json_safe(value) when is_tuple(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1120: `defp json_safe`

```elixir
defp json_safe(value), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1122: `defp edge_agent_snapshot`

```elixir
defp edge_agent_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 1140: `defp host_snapshot`

```elixir
defp host_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 1151: `defp hardware_snapshot`

```elixir
defp hardware_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 1163: `defp collect_hardware_snapshot`

```elixir
defp collect_hardware_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 1173: `defp system_hardware`

```elixir
defp system_hardware do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1183: `defp kernel_release`

```elixir
defp kernel_release do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1192: `defp sys_dmi_value`

```elixir
defp sys_dmi_value(name) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1202: `defp cpu_hardware`

```elixir
defp cpu_hardware do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1214: `defp proc_cpuinfo`

```elixir
defp proc_cpuinfo do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1229: `defp cpuinfo_section`

```elixir
defp cpuinfo_section(section) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `section` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1241: `defp cpu_model_counts`

```elixir
defp cpu_model_counts(cpuinfo) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `cpuinfo` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1253: `defp model_name`

```elixir
defp model_name(%{model: model}), do: model
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1254: `defp model_name`

```elixir
defp model_name(_other), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1256: `defp physical_package_count`

```elixir
defp physical_package_count(cpuinfo) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `cpuinfo` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1269: `defp memory_hardware`

```elixir
defp memory_hardware do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1278: `defp gpu_hardware`

```elixir
defp gpu_hardware do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1293: `defp gpu_pci_line`

```elixir
defp gpu_pci_line?(line) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(line) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1297: `defp gpu_from_lspci_line`

```elixir
defp gpu_from_lspci_line(line) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1308: `defp block_devices`

```elixir
defp block_devices do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1330: `defp normalize_block_device`

```elixir
defp normalize_block_device(device) when is_map(device) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `device` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1348: `defp normalize_block_device`

```elixir
defp normalize_block_device(_device), do: %{}
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_device` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1350: `defp rotational_value`

```elixir
defp rotational_value(true), do: true
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1351: `defp rotational_value`

```elixir
defp rotational_value(false), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1352: `defp rotational_value`

```elixir
defp rotational_value(1), do: true
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `1` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1353: `defp rotational_value`

```elixir
defp rotational_value(0), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1354: `defp rotational_value`

```elixir
defp rotational_value("1"), do: true
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"1"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1355: `defp rotational_value`

```elixir
defp rotational_value("0"), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `"0"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1356: `defp rotational_value`

```elixir
defp rotational_value(_value), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1358: `defp hostname`

```elixir
defp hostname do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1365: `defp os_label`

```elixir
defp os_label do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1370: `defp proc_uptime_seconds`

```elixir
defp proc_uptime_seconds do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1387: `defp beam_uptime_seconds`

```elixir
defp beam_uptime_seconds do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1392: `defp cpu_snapshot`

```elixir
defp cpu_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 1404: `defp beam_scheduler_snapshot`

```elixir
defp beam_scheduler_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 1457: `defp scheduler_wall_time_all_sample`

```elixir
defp scheduler_wall_time_all_sample do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- Нет явных параметров.

### line 1466: `defp scheduler_wall_time_rows`

```elixir
defp scheduler_wall_time_rows(current, previous, normal, dirty_cpu, dirty_io)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `normal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dirty_cpu` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `dirty_io` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1504: `defp scheduler_wall_time_rows`

```elixir
defp scheduler_wall_time_rows(_current, _previous, _normal, _dirty_cpu, _dirty_io), do: []
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_normal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dirty_cpu` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_dirty_io` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1506: `defp scheduler_pool_summary`

```elixir
defp scheduler_pool_summary(rows, pool) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `rows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `pool` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1530: `defp rounded_sum`

```elixir
defp rounded_sum([]), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1531: `defp rounded_sum`

```elixir
defp rounded_sum(values), do: values |> Enum.sum() |> rounded_float()
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1533: `defp rounded_max`

```elixir
defp rounded_max([]), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1534: `defp rounded_max`

```elixir
defp rounded_max(values), do: values |> Enum.max() |> rounded_float()
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1536: `defp rounded_avg`

```elixir
defp rounded_avg([]), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1538: `defp rounded_avg`

```elixir
defp rounded_avg(values), do: values |> Enum.sum() |> Kernel./(length(values)) |> rounded_float()
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1541: `defp rounded_float`

```elixir
defp rounded_float(value) when is_number(value), do: Float.round(value * 1.0, 2)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1542: `defp rounded_float`

```elixir
defp rounded_float(_value), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1544: `defp safe_system_info`

```elixir
defp safe_system_info(item, default) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `item` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1552: `defp safe_statistics`

```elixir
defp safe_statistics(item) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `item` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1560: `defp cpu_and_process_usage`

```elixir
defp cpu_and_process_usage(cpu, processes) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `cpu` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `processes` - BEAM process/scheduler profiling input.

### line 1569: `defp usage_sample`

```elixir
defp usage_sample(cpu, processes) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `cpu` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `processes` - BEAM process/scheduler profiling input.

### line 1586: `defp annotate_cpu_usage`

```elixir
defp annotate_cpu_usage(cpu, nil), do: annotate_cpu_usage(cpu, %{})
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `cpu` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1588: `defp annotate_cpu_usage`

```elixir
defp annotate_cpu_usage(cpu, previous) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `cpu` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1608: `defp put_usage_percent`

```elixir
defp put_usage_percent(nil, _usage_percent), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_usage_percent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1609: `defp put_usage_percent`

```elixir
defp put_usage_percent(sample, usage_percent), do: Map.put(sample, :usagePercent, usage_percent)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.
- `usage_percent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1611: `defp cpu_usage_percent`

```elixir
defp cpu_usage_percent(%{total: total, busy: busy}, %{ total: previous_total, busy: previous_busy })
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1628: `defp cpu_usage_percent`

```elixir
defp cpu_usage_percent(_current, _previous), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1630: `defp annotate_process_usage`

```elixir
defp annotate_process_usage(processes, nil, _current, _cores), do: annotate_process_usage(processes, %{}, %{}, nil)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `processes` - BEAM process/scheduler profiling input.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1633: `defp annotate_process_usage`

```elixir
defp annotate_process_usage(processes, previous, current, cores) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `processes` - BEAM process/scheduler profiling input.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1652: `defp process_cpu_percent`

```elixir
defp process_cpu_percent( %{cpuTimeJiffies: current_cpu_time}, previous_cpu_time, total_delta, cores )
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_cpu_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1669: `defp process_cpu_percent`

```elixir
defp process_cpu_percent(_process, _previous_cpu_time, _total_delta, _cores), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_process` - BEAM process/scheduler profiling input.
- `_previous_cpu_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total_delta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1671: `defp counter_delta`

```elixir
defp counter_delta(current, previous, key) when is_map(current) and is_map(previous) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 1680: `defp counter_delta`

```elixir
defp counter_delta(_current, _previous, _key), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор trace/history/cache записи.

### line 1682: `defp logical_core_count`

```elixir
defp logical_core_count(%{logicalCores: cores}) when is_integer(cores) and cores > 0, do: cores
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1684: `defp logical_core_count`

```elixir
defp logical_core_count(%{cores: cores}) when is_list(cores) and length(cores) > 0 do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1688: `defp logical_core_count`

```elixir
defp logical_core_count(_cpu), do: 1
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_cpu` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1690: `defp clamp_percent`

```elixir
defp clamp_percent(value) when is_number(value), do: min(max(value, 0), 100)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1691: `defp clamp_percent`

```elixir
defp clamp_percent(_value), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1693: `defp logical_cores`

```elixir
defp logical_cores do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1700: `defp proc_cpu_samples`

```elixir
defp proc_cpu_samples do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- Нет явных параметров.

### line 1716: `defp cpu_sample_from_line`

```elixir
defp cpu_sample_from_line(line) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1747: `defp counter_at`

```elixir
defp counter_at(values, index), do: Enum.at(values, index, 0) || 0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1749: `defp load_average`

```elixir
defp load_average do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1770: `defp system_pressure_snapshot`

```elixir
defp system_pressure_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 1786: `defp put_system_pressure_line`

```elixir
defp put_system_pressure_line(line, acc) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1820: `defp parse_process_counts`

```elixir
defp parse_process_counts(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1827: `defp memory_snapshot`

```elixir
defp memory_snapshot(sesame_dvr_processes, processes) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `sesame_dvr_processes` - BEAM process/scheduler profiling input.
- `processes` - BEAM process/scheduler profiling input.

### line 1900: `defp ingest_native_memory_bytes`

```elixir
defp ingest_native_memory_bytes(dvr_total_bytes, beam_total_bytes, ingest_process_bytes, true) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `dvr_total_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `beam_total_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ingest_process_bytes` - BEAM process/scheduler profiling input.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1906: `defp ingest_native_memory_bytes`

```elixir
defp ingest_native_memory_bytes( _dvr_total_bytes, _beam_total_bytes, _ingest_process_bytes, _running ), do: 0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_dvr_total_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_beam_total_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_ingest_process_bytes` - BEAM process/scheduler profiling input.
- `_running` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1914: `defp native_ingest_running`

```elixir
defp native_ingest_running? do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1928: `defp stream_counts_snapshot`

```elixir
defp stream_counts_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 1966: `defp empty_stream_counts`

```elixir
defp empty_stream_counts do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 1979: `defp increment_bool`

```elixir
defp increment_bool(map, key, true), do: Map.update!(map, key, &(&1 + 1))
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1980: `defp increment_bool`

```elixir
defp increment_bool(map, _key, _value), do: map
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор trace/history/cache записи.
- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1982: `defp archive_writing_stale_ms`

```elixir
defp archive_writing_stale_ms(%Config{} = config) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `config` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1998: `defp recent_live_ingest_activity`

```elixir
defp recent_live_ingest_activity?(runtime, now_ms) when is_map(runtime) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(runtime, now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2007: `defp recent_live_ingest_activity`

```elixir
defp recent_live_ingest_activity?(_runtime, _now_ms), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(_runtime, _now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2009: `defp ingest_processed_packets`

```elixir
defp ingest_processed_packets?(stats) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(stats) do` - runtime metrics/statistics map.

### line 2013: `defp stat_int`

```elixir
defp stat_int(stats, key) when is_map(stats) and is_atom(key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `stats` - runtime metrics/statistics map.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2021: `defp stat_int`

```elixir
defp stat_int(_stats, _key), do: 0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_stats` - runtime metrics/statistics map.
- `_key` - ключ или идентификатор trace/history/cache записи.

### line 2023: `defp erlang_memory_snapshot`

```elixir
defp erlang_memory_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 2028: `defp erlang_memory_key`

```elixir
defp erlang_memory_key(:total), do: :total
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `:total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2029: `defp erlang_memory_key`

```elixir
defp erlang_memory_key(:processes), do: :processes
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `:processes` - BEAM process/scheduler profiling input.

### line 2030: `defp erlang_memory_key`

```elixir
defp erlang_memory_key(:processes_used), do: :processesUsed
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `:processes_used` - BEAM process/scheduler profiling input.

### line 2031: `defp erlang_memory_key`

```elixir
defp erlang_memory_key(:system), do: :system
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `:system` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2032: `defp erlang_memory_key`

```elixir
defp erlang_memory_key(:atom), do: :atom
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `:atom` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2033: `defp erlang_memory_key`

```elixir
defp erlang_memory_key(:atom_used), do: :atomUsed
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `:atom_used` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2034: `defp erlang_memory_key`

```elixir
defp erlang_memory_key(:binary), do: :binary
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `:binary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2035: `defp erlang_memory_key`

```elixir
defp erlang_memory_key(:code), do: :code
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `:code` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2036: `defp erlang_memory_key`

```elixir
defp erlang_memory_key(:ets), do: :ets
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `:ets` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2037: `defp erlang_memory_key`

```elixir
defp erlang_memory_key(key), do: key
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `key` - ключ или идентификатор trace/history/cache записи.

### line 2039: `defp proc_meminfo`

```elixir
defp proc_meminfo do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 2058: `defp process_samples`

```elixir
defp process_samples(%{include_os_processes: false}), do: current_beam_process_samples()
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2060: `defp process_samples`

```elixir
defp process_samples(_opts) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.

### line 2064: `defp current_beam_process_samples`

```elixir
defp current_beam_process_samples do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- Нет явных параметров.

### line 2094: `defp linux_process_samples`

```elixir
defp linux_process_samples do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- Нет явных параметров.

### line 2108: `defp linux_process_sample`

```elixir
defp linux_process_sample(pid_text) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `pid_text` - BEAM process/scheduler profiling input.

### line 2140: `defp proc_status`

```elixir
defp proc_status(pid_text) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `pid_text` - BEAM process/scheduler profiling input.

### line 2160: `defp process_pss_bytes`

```elixir
defp process_pss_bytes(pid_text, name, service_role) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `pid_text` - BEAM process/scheduler profiling input.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `service_role` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2169: `defp proc_smaps_rollup`

```elixir
defp proc_smaps_rollup(pid_text) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `pid_text` - BEAM process/scheduler profiling input.

### line 2191: `defp proc_pid_stat`

```elixir
defp proc_pid_stat(pid_text) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `pid_text` - BEAM process/scheduler profiling input.

### line 2212: `defp proc_service_unit`

```elixir
defp proc_service_unit(pid_text) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `pid_text` - BEAM process/scheduler profiling input.

### line 2223: `defp service_unit_from_cgroup`

```elixir
defp service_unit_from_cgroup(content) when is_binary(content) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `content` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2233: `defp sesame_dvr_service_role`

```elixir
defp sesame_dvr_service_role(pid, unit) when is_integer(pid) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `pid` - BEAM process/scheduler profiling input.
- `unit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2246: `defp sesame_dvr_service_role`

```elixir
defp sesame_dvr_service_role(_pid, _unit), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_pid` - BEAM process/scheduler profiling input.
- `_unit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2248: `defp fallback_process_samples`

```elixir
defp fallback_process_samples do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- Нет явных параметров.

### line 2265: `defp process_snapshot`

```elixir
defp process_snapshot(processes, opts, sesame_dvr_processes) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `processes` - BEAM process/scheduler profiling input.
- `opts` - keyword/options map с metrics/profiling/debug flags.
- `sesame_dvr_processes` - BEAM process/scheduler profiling input.

### line 2296: `defp sesame_dvr_process_snapshot`

```elixir
defp sesame_dvr_process_snapshot(processes) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `processes` - BEAM process/scheduler profiling input.

### line 2326: `defp role_process_snapshot`

```elixir
defp role_process_snapshot(processes, role) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `processes` - BEAM process/scheduler profiling input.
- `role` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2348: `defp service_role_matches`

```elixir
defp service_role_matches?("all", "dvr"), do: true
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?("all", "dvr")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2349: `defp service_role_matches`

```elixir
defp service_role_matches?(role, role), do: true
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(role, role)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2350: `defp service_role_matches`

```elixir
defp service_role_matches?(_service_role, _role), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(_service_role, _role)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2352: `defp ingest_rss_bytes`

```elixir
defp ingest_rss_bytes(processes) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `processes` - BEAM process/scheduler profiling input.

### line 2358: `defp ingest_memory_bytes`

```elixir
defp ingest_memory_bytes(processes) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `processes` - BEAM process/scheduler profiling input.

### line 2364: `defp sesame_dvr_process`

```elixir
defp sesame_dvr_process?(%{serviceRole: role}) when is_binary(role), do: role != ""
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(%{serviceRole: role})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2366: `defp sesame_dvr_process`

```elixir
defp sesame_dvr_process?(%{serviceUnit: unit}) when is_binary(unit) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(%{serviceUnit: unit})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2370: `defp sesame_dvr_process`

```elixir
defp sesame_dvr_process?(_process), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(_process)` - BEAM process/scheduler profiling input.

### line 2372: `defp beam_os_process`

```elixir
defp beam_os_process?(%{name: name}) when is_binary(name) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(%{name: name})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2376: `defp beam_os_process`

```elixir
defp beam_os_process?(_process), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(_process)` - BEAM process/scheduler profiling input.

### line 2378: `defp ingest_os_process`

```elixir
defp ingest_os_process?(%{name: name}) when is_binary(name) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(%{name: name})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2382: `defp ingest_os_process`

```elixir
defp ingest_os_process?(_process), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(_process)` - BEAM process/scheduler profiling input.

### line 2384: `defp nginx_rss_bytes`

```elixir
defp nginx_rss_bytes(processes) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `processes` - BEAM process/scheduler profiling input.

### line 2390: `defp nginx_memory_bytes`

```elixir
defp nginx_memory_bytes(processes) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `processes` - BEAM process/scheduler profiling input.

### line 2396: `defp nginx_process_sample`

```elixir
defp nginx_process_sample?(%{name: name}) when is_binary(name), do: name == "nginx"
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `?(%{name: name})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2397: `defp nginx_process_sample`

```elixir
defp nginx_process_sample?(_process), do: false
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `?(_process)` - BEAM process/scheduler profiling input.

### line 2399: `defp beam_process_snapshot`

```elixir
defp beam_process_snapshot(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 2407: `defp beam_process_snapshot_full`

```elixir
defp beam_process_snapshot_full(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 2429: `defp beam_process_snapshot_summary`

```elixir
defp beam_process_snapshot_summary do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 2442: `defp beam_process_samples`

```elixir
defp beam_process_samples do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- Нет явных параметров.

### line 2447: `defp beam_process_sample`

```elixir
defp beam_process_sample(pid) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `pid` - BEAM process/scheduler profiling input.

### line 2487: `defp process_initial_call`

```elixir
defp process_initial_call(info) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2497: `defp registered_name`

```elixir
defp registered_name([]), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2498: `defp registered_name`

```elixir
defp registered_name(name) when is_atom(name), do: Atom.to_string(name)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2499: `defp registered_name`

```elixir
defp registered_name(name), do: inspect(name)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2501: `defp grouped_by_initial_call`

```elixir
defp grouped_by_initial_call(samples) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `samples` - метрический sample/snapshot для history или Dashboard.

### line 2515: `defp counts_by_module`

```elixir
defp counts_by_module(samples) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `samples` - метрический sample/snapshot для history или Dashboard.

### line 2528: `defp top_state_size_samples`

```elixir
defp top_state_size_samples(samples) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `samples` - метрический sample/snapshot для history или Dashboard.

### line 2536: `defp state_sample_candidate`

```elixir
defp state_sample_candidate?(%{initialCallModule: module}) when is_binary(module) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `?(%{initialCallModule: module})` - module/category label для классификации profiling.

### line 2540: `defp state_sample_candidate`

```elixir
defp state_sample_candidate?(_sample), do: false
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `?(_sample)` - метрический sample/snapshot для history или Dashboard.

### line 2542: `defp state_size_sample`

```elixir
defp state_size_sample(%{pidRef: pid} = sample) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.

### line 2564: `defp drop_internal_process_fields`

```elixir
defp drop_internal_process_fields(sample) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.

### line 2568: `defp sum_key`

```elixir
defp sum_key(items, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `items` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2574: `defp sum_number_field`

```elixir
defp sum_number_field(items, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `items` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2580: `defp numeric_value`

```elixir
defp numeric_value(value) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2581: `defp numeric_value`

```elixir
defp numeric_value(value) when is_float(value) and value >= 0, do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2582: `defp numeric_value`

```elixir
defp numeric_value(_value), do: 0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2584: `defp sum_memory_bytes`

```elixir
defp sum_memory_bytes(items) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `items` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2590: `defp process_memory_bytes`

```elixir
defp process_memory_bytes(process) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `process` - BEAM process/scheduler profiling input.

### line 2594: `defp mfa_to_string`

```elixir
defp mfa_to_string({module, function, arity})
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `{module, function, arity}` - module/category label для классификации profiling.

### line 2599: `defp mfa_to_string`

```elixir
defp mfa_to_string({module, function, args})
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `{module, function, args}` - module/category label для классификации profiling.

### line 2604: `defp mfa_to_string`

```elixir
defp mfa_to_string(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2605: `defp mfa_to_string`

```elixir
defp mfa_to_string(value), do: inspect(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2607: `defp mfa_module`

```elixir
defp mfa_module({module, _function, _arity}) when is_atom(module), do: Atom.to_string(module)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `{module, _function, _arity}` - module/category label для классификации profiling.

### line 2608: `defp mfa_module`

```elixir
defp mfa_module(_value), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2610: `defp state_type`

```elixir
defp state_type(%struct{}), do: Atom.to_string(struct)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `%struct{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2611: `defp state_type`

```elixir
defp state_type(state) when is_map(state), do: "map"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.

### line 2612: `defp state_type`

```elixir
defp state_type(state) when is_list(state), do: "list"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.

### line 2613: `defp state_type`

```elixir
defp state_type(state) when is_tuple(state), do: "tuple"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.

### line 2614: `defp state_type`

```elixir
defp state_type(state) when is_binary(state), do: "binary"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.

### line 2615: `defp state_type`

```elixir
defp state_type(state) when is_atom(state), do: "atom"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.

### line 2616: `defp state_type`

```elixir
defp state_type(state) when is_pid(state), do: "pid"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.

### line 2617: `defp state_type`

```elixir
defp state_type(_state), do: "term"
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_state` - состояние GenServer/history/debug store.

### line 2619: `defp top_by`

```elixir
defp top_by(processes, key, limit) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `processes` - BEAM process/scheduler profiling input.
- `key` - ключ или идентификатор trace/history/cache записи.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2625: `defp network_snapshot`

```elixir
defp network_snapshot(%{include_timing: true} = opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 2654: `defp network_snapshot`

```elixir
defp network_snapshot(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 2664: `defp network_part_timed`

```elixir
defp network_part_timed(phase, timings, fun) when is_function(fun, 0) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `phase` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2671: `defp maybe_network_tuning_snapshot`

```elixir
defp maybe_network_tuning_snapshot(%{include_network_tuning: true}), do: network_tuning_snapshot()
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2674: `defp maybe_network_tuning_snapshot`

```elixir
defp maybe_network_tuning_snapshot(_opts), do: %{status: "disabled"}
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.

### line 2676: `defp proc_network_interfaces`

```elixir
defp proc_network_interfaces do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 2692: `defp network_interface_from_line`

```elixir
defp network_interface_from_line(line) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2714: `defp proc_net_section`

```elixir
defp proc_net_section(file, section, fields) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `file` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `section` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fields` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2739: `defp matching_proc_net_lines`

```elixir
defp matching_proc_net_lines(lines, section) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `lines` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `section` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2749: `defp proc_softnet_stat`

```elixir
defp proc_softnet_stat do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 2767: `defp empty_softnet_stat`

```elixir
defp empty_softnet_stat do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 2778: `defp softnet_cpu_sample`

```elixir
defp softnet_cpu_sample(line) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2791: `defp softnet_counter_at`

```elixir
defp softnet_counter_at(values, index) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2797: `defp merge_softnet_sample`

```elixir
defp merge_softnet_sample(sample, acc) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2801: `defp network_tuning_snapshot`

```elixir
defp network_tuning_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 2808: `defp network_sysctl_snapshot`

```elixir
defp network_sysctl_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 2819: `defp proc_sys_value`

```elixir
defp proc_sys_value(path) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2835: `defp parse_sysctl_value`

```elixir
defp parse_sysctl_value(value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2847: `defp network_queue_tuning_snapshot`

```elixir
defp network_queue_tuning_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 2866: `defp network_interface_tuning`

```elixir
defp network_interface_tuning(name) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2897: `defp rps_queue_sample`

```elixir
defp rps_queue_sample(interface, queue) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `interface` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `queue` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2909: `defp xps_queue_sample`

```elixir
defp xps_queue_sample(interface, queue) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `interface` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `queue` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2920: `defp sysfs_trimmed`

```elixir
defp sysfs_trimmed(path) do
```

**Роль.** ограничивает размер history/debug buffers.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2929: `defp queue_mask_enabled`

```elixir
defp queue_mask_enabled?(mask) when is_binary(mask) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(mask)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2936: `defp queue_mask_enabled`

```elixir
defp queue_mask_enabled?(_mask), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(_mask)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2938: `defp sum_queue_counts`

```elixir
defp sum_queue_counts(samples, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `samples` - метрический sample/snapshot для history или Dashboard.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2945: `defp bond_slaves`

```elixir
defp bond_slaves(root) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2955: `defp disk_snapshot`

```elixir
defp disk_snapshot(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 2963: `defp do_disk_snapshot`

```elixir
defp do_disk_snapshot(opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 2979: `defp cached_disk_snapshot`

```elixir
defp cached_disk_snapshot(sources, cache_ttl_ms) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `sources` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cache_ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2996: `defp cache_get`

```elixir
defp cache_get(key, default \\ nil) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3009: `defp cache_put`

```elixir
defp cache_put(key, value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `key` - ключ или идентификатор trace/history/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3018: `defp cache_table`

```elixir
defp cache_table do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 3022: `defp ensure_cache_table`

```elixir
defp ensure_cache_table do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 3041: `defp disk_snapshot_uncached`

```elixir
defp disk_snapshot_uncached(sources) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `sources` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3052: `defp disk_sources`

```elixir
defp disk_sources(%Config{} = config) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `config` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3060: `defp disk_sources`

```elixir
defp disk_sources(_config) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_config` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3067: `defp storage_volume_disk_sources`

```elixir
defp storage_volume_disk_sources(%Config{} = config) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `config` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3084: `defp disk_source_key`

```elixir
defp disk_source_key(%{path: path}) when is_binary(path) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3090: `defp disk_source_key`

```elixir
defp disk_source_key(source), do: inspect(source)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3092: `defp disk_source_cache_key`

```elixir
defp disk_source_cache_key(source) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3104: `defp store_config`

```elixir
defp store_config do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 3112: `defp dvr_root`

```elixir
defp dvr_root do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 3120: `defp df_snapshot`

```elixir
defp df_snapshot(%{path: path} = source) when is_binary(path) and path != "" do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3136: `defp df_snapshot`

```elixir
defp df_snapshot(_source), do: []
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `_source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3138: `defp df_snapshots`

```elixir
defp df_snapshots(sources) when is_list(sources) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `sources` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3175: `defp df_snapshots`

```elixir
defp df_snapshots(_sources), do: :error
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `_sources` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3177: `defp fallback_df_snapshot`

```elixir
defp fallback_df_snapshot(%{volumeId: volume_id} = source)
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3193: `defp fallback_df_snapshot`

```elixir
defp fallback_df_snapshot(_source), do: []
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `_source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3195: `defp parse_df_line`

```elixir
defp parse_df_line(nil, source), do: fallback_df_snapshot(source)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3197: `defp parse_df_line`

```elixir
defp parse_df_line(line, source) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3221: `defp disk_source_metadata`

```elixir
defp disk_source_metadata(source) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3233: `defp archive_orphan_snapshot`

```elixir
defp archive_orphan_snapshot(%{include_archive_orphans: false}), do: nil
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3235: `defp archive_orphan_snapshot`

```elixir
defp archive_orphan_snapshot(_opts) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.

### line 3244: `defp percent_value`

```elixir
defp percent_value(value, _total, _used) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_used` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3248: `defp percent_value`

```elixir
defp percent_value(_value, total, used) when is_integer(total) and total > 0 do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `used` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3252: `defp percent_value`

```elixir
defp percent_value(_value, _total, _used), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_used` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3254: `defp blocks_to_bytes`

```elixir
defp blocks_to_bytes(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3255: `defp blocks_to_bytes`

```elixir
defp blocks_to_bytes(blocks), do: blocks * 1024
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `blocks` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3257: `defp bytes_from_kb`

```elixir
defp bytes_from_kb(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3258: `defp bytes_from_kb`

```elixir
defp bytes_from_kb(value) when is_integer(value), do: value * 1024
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3259: `defp bytes_from_kb`

```elixir
defp bytes_from_kb(value) when is_binary(value), do: value |> parse_int() |> bytes_from_kb()
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3261: `defp sum_present`

```elixir
defp sum_present(values) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3265: `defp subtract_present`

```elixir
defp subtract_present(total, available) when is_integer(total) and is_integer(available) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3269: `defp subtract_present`

```elixir
defp subtract_present(_total, _available), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_available` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3271: `defp non_negative_or_zero`

```elixir
defp non_negative_or_zero(value) when is_integer(value), do: max(value, 0)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3272: `defp non_negative_or_zero`

```elixir
defp non_negative_or_zero(_value), do: 0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3274: `defp numeric`

```elixir
defp numeric?(value), do: String.match?(value, ~r/^\d+$/)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3276: `defp state_code`

```elixir
defp state_code(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3277: `defp state_code`

```elixir
defp state_code(<<state::binary-size(1), _rest::binary>>), do: state
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `<<state::binary-size(1)` - состояние GenServer/history/debug store.
- `_rest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3279: `defp first_integer`

```elixir
defp first_integer(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3281: `defp first_integer`

```elixir
defp first_integer(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3288: `defp parse_int`

```elixir
defp parse_int(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3290: `defp parse_int`

```elixir
defp parse_int(value) when is_integer(value), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3292: `defp parse_int`

```elixir
defp parse_int(value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3309: `defp parse_hex_int`

```elixir
defp parse_hex_int(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3311: `defp parse_hex_int`

```elixir
defp parse_hex_int(value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3328: `defp parse_float`

```elixir
defp parse_float(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3330: `defp parse_float`

```elixir
defp parse_float(value) when is_float(value), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3332: `defp parse_float`

```elixir
defp parse_float(value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3339: `defp blank_to_nil`

```elixir
defp blank_to_nil(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3341: `defp blank_to_nil`

```elixir
defp blank_to_nil(value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 3348: `defp blank_to_nil`

```elixir
defp blank_to_nil(value), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
