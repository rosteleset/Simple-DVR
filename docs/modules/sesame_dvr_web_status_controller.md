# `SesameDvr.Web.StatusController`

recording_status.json, timeline_ranges.json, timelapse/event status.

- Исходник: `lib/sesame_dvr/web/status_controller.ex`
- Функций/клауза: 119

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

recording_status.json, timeline_ranges.json, timelapse/event status. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 27: `def show`

```elixir
def show(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 56: `defp archive_status`

```elixir
defp archive_status(config, camera_name, camera, params \\ %{})
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `camera` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 58: `defp archive_status`

```elixir
defp archive_status(_config, camera_name, %{archive_enabled: false}, _params) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_params` - HTTP request params или route params.

### line 62: `defp archive_status`

```elixir
defp archive_status(%Config{storage: %Config.Storage{}} = config, camera_name, _camera, params) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `_camera` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 79: `defp archive_status`

```elixir
defp archive_status(_config, camera_name, _camera, params), do: legacy_archive_status(camera_name, params)
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `_camera` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 82: `defp send_no_store_json`

```elixir
defp send_no_store_json(conn, status, body) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `status` - status/metrics данные для API или Dashboard.
- `body` - HTTP/API payload или request body.

### line 88: `defp no_store`

```elixir
defp no_store(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 92: `defp archive_disabled_status`

```elixir
defp archive_disabled_status(camera_name) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.

### line 102: `defp storage_archive_status_fallback`

```elixir
defp storage_archive_status_fallback(camera_name) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.

### line 112: `defp legacy_archive_status`

```elixir
defp legacy_archive_status(camera_name, params) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 131: `def normalize_ranges_for_response`

```elixir
def normalize_ranges_for_response(ranges) when is_list(ranges) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `ranges` - временной диапазон playback/status запроса.

### line 135: `def normalize_ranges_for_response`

```elixir
def normalize_ranges_for_response(ranges), do: ranges
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `ranges` - временной диапазон playback/status запроса.

### line 138: `def timeline_direct_cache_stats`

```elixir
def timeline_direct_cache_stats do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- Нет явных параметров.

### line 165: `defp storage_archive_ranges_for_response`

```elixir
defp storage_archive_ranges_for_response( %Config{} = config, camera_name, status_snapshot, params ) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `status_snapshot` - status/metrics данные для API или Dashboard.
- `params` - HTTP request params или route params.

### line 201: `defp runtime_archive_ranges`

```elixir
defp runtime_archive_ranges(camera_name) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.

### line 212: `defp hot_archive_ranges`

```elixir
defp hot_archive_ranges(camera_name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.

### line 223: `defp merge_ranges`

```elixir
defp merge_ranges(left_ranges, right_ranges) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `left_ranges` - временной диапазон playback/status запроса.
- `right_ranges` - временной диапазон playback/status запроса.

### line 232: `defp merge_range_bounds`

```elixir
defp merge_range_bounds({from, to}, []), do: [{from, to}]
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `{from, to}` - временной диапазон playback/status запроса.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 234: `defp merge_range_bounds`

```elixir
defp merge_range_bounds({from, to}, [{current_from, current_to} | rest])
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `{from, to}` - временной диапазон playback/status запроса.
- `[{current_from, current_to} | rest]` - временной диапазон playback/status запроса.

### line 239: `defp merge_range_bounds`

```elixir
defp merge_range_bounds(range, acc), do: [range | acc]
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `range` - временной диапазон playback/status запроса.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 241: `defp range_bounds`

```elixir
defp range_bounds(%{from: from, duration: duration})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 246: `defp range_bounds`

```elixir
defp range_bounds(%{"from" => from, "duration" => duration})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 251: `defp range_bounds`

```elixir
defp range_bounds(_range), do: []
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_range` - временной диапазон playback/status запроса.

### line 253: `defp storage_archive_ranges`

```elixir
defp storage_archive_ranges(%Config{} = config, camera_name, status_snapshot) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `status_snapshot` - status/metrics данные для API или Dashboard.

### line 270: `defp storage_unavailable_volumes`

```elixir
defp storage_unavailable_volumes(%Config{} = config, status_snapshot) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `status_snapshot` - status/metrics данные для API или Dashboard.

### line 290: `defp storage_gap_reasons`

```elixir
defp storage_gap_reasons(unavailable_volumes, camera_name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `unavailable_volumes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.

### line 307: `defp storage_online_volume_ids`

```elixir
defp storage_online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 313: `defp storage_online_volume_ids`

```elixir
defp storage_online_volume_ids(_status_snapshot), do: MapSet.new()
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_status_snapshot` - status/metrics данные для API или Dashboard.

### line 315: `defp storage_statuses_by_id`

```elixir
defp storage_statuses_by_id(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 319: `defp storage_statuses_by_id`

```elixir
defp storage_statuses_by_id(_status_snapshot), do: %{}
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `_status_snapshot` - status/metrics данные для API или Dashboard.

### line 321: `defp drop_nil_values`

```elixir
defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 323: `defp normalize_range`

```elixir
defp normalize_range(%{from: from, duration: duration} = range) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `range` - временной диапазон playback/status запроса.

### line 327: `defp normalize_range`

```elixir
defp normalize_range(%{"from" => from, "duration" => duration} = range) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `range` - временной диапазон playback/status запроса.

### line 331: `defp normalize_range`

```elixir
defp normalize_range(range), do: range
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `range` - временной диапазон playback/status запроса.

### line 333: `defp integer_from`

```elixir
defp integer_from(value) when is_integer(value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 334: `defp integer_from`

```elixir
defp integer_from(value) when is_float(value), do: floor(value)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 335: `defp integer_from`

```elixir
defp integer_from(value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 337: `defp integer_duration`

```elixir
defp integer_duration(value) when is_integer(value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 339: `defp integer_duration`

```elixir
defp integer_duration(value) when is_float(value) and value > 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 343: `defp integer_duration`

```elixir
defp integer_duration(value) when is_number(value), do: max(0, round(value))
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 344: `defp integer_duration`

```elixir
defp integer_duration(value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 346: `def timeline_ranges`

```elixir
def timeline_ranges(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 370: `defp timeline_archive_status`

```elixir
defp timeline_archive_status(%Config{}, camera_name, %{archive_enabled: false}, _params) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `%Config{}` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_params` - HTTP request params или route params.

### line 374: `defp timeline_archive_status`

```elixir
defp timeline_archive_status(%Config{} = config, camera_name, camera, params) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `camera` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 417: `defp empty_timeline_ranges`

```elixir
defp empty_timeline_ranges(camera_name, archive_enabled \\ true) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `archive_enabled` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 431: `defp normalized_range_bounds`

```elixir
defp normalized_range_bounds(ranges) when is_list(ranges) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `ranges` - временной диапазон playback/status запроса.

### line 441: `defp normalized_range_bounds`

```elixir
defp normalized_range_bounds(_ranges), do: []
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_ranges` - временной диапазон playback/status запроса.

### line 443: `defp archive_bounds`

```elixir
defp archive_bounds([]), do: {nil, nil}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 445: `defp archive_bounds`

```elixir
defp archive_bounds([{first_from, _first_to} | _rest] = bounds) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `[{first_from, _first_to} | _rest]` - временной диапазон playback/status запроса.

### line 450: `defp min_present_archive_bound`

```elixir
defp min_present_archive_bound(nil, value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 451: `defp min_present_archive_bound`

```elixir
defp min_present_archive_bound(value, nil), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 452: `defp min_present_archive_bound`

```elixir
defp min_present_archive_bound(left, right), do: min(left, right)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 454: `defp max_present_archive_bound`

```elixir
defp max_present_archive_bound(nil, value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 455: `defp max_present_archive_bound`

```elixir
defp max_present_archive_bound(value, nil), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 456: `defp max_present_archive_bound`

```elixir
defp max_present_archive_bound(left, right), do: max(left, right)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 458: `defp timeline_response_bounds`

```elixir
defp timeline_response_bounds( %Config{storage: %Config.Storage{}} = config, camera_name, params, bounds, window_from, window_to )
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.
- `bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window_from` - временной диапазон playback/status запроса.
- `window_to` - временной диапазон playback/status запроса.

### line 478: `defp timeline_response_bounds`

```elixir
defp timeline_response_bounds(_config, _camera_name, _params, bounds, _window_from, _window_to), do: bounds
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_params` - HTTP request params или route params.
- `bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_window_from` - временной диапазон playback/status запроса.
- `_window_to` - временной диапазон playback/status запроса.

### line 481: `defp explicit_timeline_window`

```elixir
defp explicit_timeline_window?(params) when is_map(params), do: Map.has_key?(params, "from") and Map.has_key?(params, "to")
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(params)` - HTTP request params или route params.

### line 484: `defp explicit_timeline_window`

```elixir
defp explicit_timeline_window?(_params), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_params)` - HTTP request params или route params.

### line 486: `defp direct_timeline_fallback`

```elixir
defp direct_timeline_fallback?(bounds, window_from, window_to)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(bounds, window_from, window_to)` - временной диапазон playback/status запроса.

### line 503: `defp direct_timeline_fallback`

```elixir
defp direct_timeline_fallback?(_bounds, _window_from, _window_to), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_bounds, _window_from, _window_to)` - временной диапазон playback/status запроса.

### line 505: `defp direct_timeline_range_bounds`

```elixir
defp direct_timeline_range_bounds(%Config{} = config, camera_name, window_from, window_to) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `window_from` - временной диапазон playback/status запроса.
- `window_to` - временной диапазон playback/status запроса.

### line 533: `defp direct_timeline_range_bounds_uncached`

```elixir
defp direct_timeline_range_bounds_uncached( %Config{} = config, camera_name, window_from, window_to ) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `window_from` - временной диапазон playback/status запроса.
- `window_to` - временной диапазон playback/status запроса.

### line 558: `defp direct_timeline_cache_key`

```elixir
defp direct_timeline_cache_key(%Config{} = config, camera_name, window_from, window_to) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `window_from` - временной диапазон playback/status запроса.
- `window_to` - временной диапазон playback/status запроса.

### line 568: `defp direct_timeline_cache_get`

```elixir
defp direct_timeline_cache_get(key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `key` - ключ или идентификатор session/job/cache записи.

### line 596: `defp direct_timeline_cache_put`

```elixir
defp direct_timeline_cache_put(key, bounds) when is_list(bounds) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `key` - ключ или идентификатор session/job/cache записи.
- `bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 615: `defp ensure_direct_timeline_cache_table`

```elixir
defp ensure_direct_timeline_cache_table do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.

### line 634: `defp ensure_direct_timeline_cache_stats_table`

```elixir
defp ensure_direct_timeline_cache_stats_table do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- Нет явных параметров.

### line 653: `defp direct_timeline_cache_bump`

```elixir
defp direct_timeline_cache_bump(key, amount \\ 1) when is_atom(key) and is_integer(amount) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `key` - ключ или идентификатор session/job/cache записи.
- `amount` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 662: `defp direct_timeline_cache_record_build_ms`

```elixir
defp direct_timeline_cache_record_build_ms(elapsed_ms) when is_integer(elapsed_ms) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `elapsed_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 679: `defp direct_timeline_cache_update_min`

```elixir
defp direct_timeline_cache_update_min(table, key, value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 687: `defp direct_timeline_cache_update_max`

```elixir
defp direct_timeline_cache_update_max(table, key, value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `table` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 695: `defp direct_timeline_cache_counter`

```elixir
defp direct_timeline_cache_counter(key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `key` - ключ или идентификатор session/job/cache записи.

### line 708: `defp direct_timeline_cache_optional_counter`

```elixir
defp direct_timeline_cache_optional_counter(key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `key` - ключ или идентификатор session/job/cache записи.

### line 721: `defp ets_table_size`

```elixir
defp ets_table_size(table_name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 728: `defp ets_table_memory_bytes`

```elixir
defp ets_table_memory_bytes(table_name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 738: `defp average_ms`

```elixir
defp average_ms(_total, builds) when builds in [nil, 0], do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_total` - временной диапазон playback/status запроса.
- `builds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 739: `defp average_ms`

```elixir
defp average_ms(total, builds), do: round(total / builds)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `total` - временной диапазон playback/status запроса.
- `builds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 741: `defp direct_archive_ranges`

```elixir
defp direct_archive_ranges(%Config{} = config, camera_name, window_from, window_to) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `window_from` - временной диапазон playback/status запроса.
- `window_to` - временной диапазон playback/status запроса.

### line 748: `defp bounds_to_ranges`

```elixir
defp bounds_to_ranges(bounds) when is_list(bounds) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 752: `defp timeline_catalog_reader_opts`

```elixir
defp timeline_catalog_reader_opts do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.

### line 762: `defp timeline_status_snapshot`

```elixir
defp timeline_status_snapshot do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- Нет явных параметров.

### line 768: `defp maybe_put_status_snapshot`

```elixir
defp maybe_put_status_snapshot(opts, nil), do: opts
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 770: `defp maybe_put_status_snapshot`

```elixir
defp maybe_put_status_snapshot(opts, snapshot), do: Keyword.put(opts, :status_snapshot, snapshot)
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 773: `defp entry_range`

```elixir
defp entry_range(entry, segment_duration) when is_map(entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 780: `defp entry_duration`

```elixir
defp entry_duration(entry, segment_duration) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 787: `defp timeline_window`

```elixir
defp timeline_window(_params, nil, nil), do: {nil, nil}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_params` - HTTP request params или route params.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 789: `defp timeline_window`

```elixir
defp timeline_window(params, archive_start, archive_end) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
- `archive_start` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `archive_end` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 804: `defp explicit_window`

```elixir
defp explicit_window(params) when is_map(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 815: `defp explicit_window`

```elixir
defp explicit_window(_params), do: :none
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_params` - HTTP request params или route params.

### line 817: `defp maybe_clip_ranges`

```elixir
defp maybe_clip_ranges(ranges, {:ok, window_from, window_to}) when is_list(ranges) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `ranges` - временной диапазон playback/status запроса.
- `{:ok, window_from, window_to}` - временной диапазон playback/status запроса.

### line 832: `defp maybe_clip_ranges`

```elixir
defp maybe_clip_ranges(ranges, _window), do: ranges
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `ranges` - временной диапазон playback/status запроса.
- `_window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 834: `defp timeline_bucket_seconds`

```elixir
defp timeline_bucket_seconds(_bounds, nil, nil, _requested_bucket), do: 0
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_requested_bucket` - HTTP/API payload или request body.

### line 836: `defp timeline_bucket_seconds`

```elixir
defp timeline_bucket_seconds(bounds, window_from, window_to, requested_bucket) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window_from` - временной диапазон playback/status запроса.
- `window_to` - временной диапазон playback/status запроса.
- `requested_bucket` - HTTP/API payload или request body.

### line 854: `defp clipped_range_count`

```elixir
defp clipped_range_count(bounds, window_from, window_to) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window_from` - временной диапазон playback/status запроса.
- `window_to` - временной диапазон playback/status запроса.

### line 858: `defp timeline_ranges_for_response`

```elixir
defp timeline_ranges_for_response(_bounds, nil, nil, _bucket), do: []
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_bucket` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 860: `defp timeline_ranges_for_response`

```elixir
defp timeline_ranges_for_response(bounds, window_from, window_to, bucket) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window_from` - временной диапазон playback/status запроса.
- `window_to` - временной диапазон playback/status запроса.
- `bucket` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 876: `defp maybe_bucket_ranges`

```elixir
defp maybe_bucket_ranges(bounds, bucket, window_from, window_to)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bucket` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `window_from` - временной диапазон playback/status запроса.
- `window_to` - временной диапазон playback/status запроса.

### line 890: `defp maybe_bucket_ranges`

```elixir
defp maybe_bucket_ranges(bounds, _bucket, _window_from, _window_to), do: bounds
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `bounds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_bucket` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_window_from` - временной диапазон playback/status запроса.
- `_window_to` - временной диапазон playback/status запроса.

### line 892: `defp ceil_div`

```elixir
defp ceil_div(value, divisor) when divisor > 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `divisor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 896: `defp integer_param`

```elixir
defp integer_param(params, key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
- `key` - ключ или идентификатор session/job/cache записи.

### line 912: `defp non_negative_integer_param`

```elixir
defp non_negative_integer_param(params, key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
- `key` - ключ или идентификатор session/job/cache записи.

### line 916: `def motion_events`

```elixir
def motion_events(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 939: `def timelapse_segments`

```elixir
def timelapse_segments(conn, camera_name) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 964: `defp timelapse_segments_status`

```elixir
defp timelapse_segments_status(config, camera_name, camera, params) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `camera` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 972: `defp build_timelapse_segments_status`

```elixir
defp build_timelapse_segments_status(config, camera_name, camera, from_unix, to_unix) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `camera` - имя камеры/stream или stream config.
- `from_unix` - временной диапазон playback/status запроса.
- `to_unix` - временной диапазон playback/status запроса.

### line 1031: `defp timelapse_segments_window`

```elixir
defp timelapse_segments_window(params) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `params` - HTTP request params или route params.

### line 1045: `defp timelapse_index_entries`

```elixir
defp timelapse_index_entries(config, camera_name, start_ms, end_ms) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1066: `defp timelapse_entry_kind`

```elixir
defp timelapse_entry_kind(entry) when is_map(entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1074: `defp timelapse_chunk_range_ms`

```elixir
defp timelapse_chunk_range_ms(entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1092: `defp timelapse_raw_range_ms`

```elixir
defp timelapse_raw_range_ms(entry, slot_duration_ms) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `slot_duration_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1103: `defp timelapse_raw_covered_by_chunks`

```elixir
defp timelapse_raw_covered_by_chunks?(raw, chunk_ranges) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(raw, chunk_ranges) do` - временной диапазон playback/status запроса.

### line 1111: `defp merge_timelapse_ranges`

```elixir
defp merge_timelapse_ranges(ranges, max_gap_ms) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `ranges` - временной диапазон playback/status запроса.
- `max_gap_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1137: `defp timelapse_range_response`

```elixir
defp timelapse_range_response(%{from_ms: from_ms, to_ms: to_ms, frames: frames}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1145: `defp timelapse_chunk_frame_count`

```elixir
defp timelapse_chunk_frame_count(config, camera) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.

### line 1149: `defp timelapse_segment_duration`

```elixir
defp timelapse_segment_duration(%Config{segment_duration: duration})
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%Config{}` - config snapshot или settings payload из API.

### line 1153: `defp timelapse_segment_duration`

```elixir
defp timelapse_segment_duration(_config), do: struct(Config).segment_duration
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_config` - config snapshot или settings payload из API.

### line 1155: `defp timelapse_slot_duration_ms`

```elixir
defp timelapse_slot_duration_ms(config, camera) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera` - имя камеры/stream или stream config.

### line 1160: `defp integer_value`

```elixir
defp integer_value(map, atom_key, string_key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `atom_key` - временной диапазон playback/status запроса.
- `string_key` - ключ или идентификатор session/job/cache записи.
