# `SesameDvr.Onvif`

Высокоуровневый API ONVIF discovery/status/events.

- Исходник: `lib/sesame_dvr/onvif.ex`
- Функций/клауза: 213

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Высокоуровневый API ONVIF discovery/status/events. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в ONVIF/event pipeline.

## Функции

### line 46: `def list_devices`

```elixir
def list_devices(params \\ %{}) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `params` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 63: `def add_device`

```elixir
def add_device(raw) when is_map(raw) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 78: `def modify_device`

```elixir
def modify_device(id, raw) when is_binary(id) and is_map(raw) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.
- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 96: `def delete_device`

```elixir
def delete_device(id) when is_binary(id) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 112: `def events_status`

```elixir
def events_status(id) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 120: `def list_event_collectors`

```elixir
def list_event_collectors do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- Нет явных параметров.

### line 126: `def stop_all_event_collectors`

```elixir
def stop_all_event_collectors(reason \\ :license_feature_disabled) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 146: `def bulk_event_collectors`

```elixir
def bulk_event_collectors(action, ids) when is_list(ids) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ids` - ключ или идентификатор device/event/cache записи.

### line 161: `def bulk_event_collectors`

```elixir
def bulk_event_collectors(_action, _ids), do: {:error, :invalid_ids}
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_ids` - ключ или идентификатор device/event/cache записи.

### line 163: `def bulk_devices`

```elixir
def bulk_devices("delete", ids) when is_list(ids), do: delete_devices(ids)
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `"delete"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ids` - ключ или идентификатор device/event/cache записи.

### line 164: `def bulk_devices`

```elixir
def bulk_devices(_action, ids) when is_list(ids), do: {:error, :invalid_bulk_action}
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `_action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ids` - ключ или идентификатор device/event/cache записи.

### line 165: `def bulk_devices`

```elixir
def bulk_devices(_action, _ids), do: {:error, :invalid_ids}
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `_action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_ids` - ключ или идентификатор device/event/cache записи.

### line 167: `def delete_devices`

```elixir
def delete_devices(ids) when is_list(ids) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `ids` - ключ или идентификатор device/event/cache записи.

### line 210: `def delete_devices`

```elixir
def delete_devices(_ids), do: {:error, :invalid_ids}
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `_ids` - ключ или идентификатор device/event/cache записи.

### line 212: `def subscribe_events`

```elixir
def subscribe_events(id) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 220: `def subscribe_events_runtime`

```elixir
def subscribe_events_runtime(id) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 225: `def unsubscribe_events_runtime`

```elixir
def unsubscribe_events_runtime(id) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 230: `defp subscribe_events_local`

```elixir
defp subscribe_events_local(id, opts \\ []) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 248: `def unsubscribe_events`

```elixir
def unsubscribe_events(id) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 256: `defp unsubscribe_events_local`

```elixir
defp unsubscribe_events_local(id, opts \\ []) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 269: `def start_configured_event_collectors`

```elixir
def start_configured_event_collectors do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- Нет явных параметров.

### line 286: `def list_events`

```elixir
def list_events(id, params \\ %{}) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.
- `params` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 297: `def clear_events`

```elixir
def clear_events(id) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 315: `def rebuild_motion_event_ranges`

```elixir
def rebuild_motion_event_ranges(opts \\ []) when is_list(opts) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 319: `def start_motion_event_ranges_rebuild`

```elixir
def start_motion_event_ranges_rebuild(opts \\ []) when is_list(opts) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 323: `def motion_event_ranges_rebuild_status`

```elixir
def motion_event_ranges_rebuild_status do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- Нет явных параметров.

### line 327: `def cancel_motion_event_ranges_rebuild`

```elixir
def cancel_motion_event_ranges_rebuild do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- Нет явных параметров.

### line 331: `def motion_timeline_for_stream`

```elixir
def motion_timeline_for_stream(camera_name, params \\ %{}) when is_binary(camera_name) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `camera_name` - имя камеры/stream или связь ONVIF device с камерой.
- `params` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 367: `defp motion_timeline_devices_fingerprint`

```elixir
defp motion_timeline_devices_fingerprint(devices_json) when is_list(devices_json) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `devices_json` - ONVIF device config/client/event payload.

### line 376: `defp motion_timeline_bounds`

```elixir
defp motion_timeline_bounds(params) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `params` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 388: `defp motion_timeline_bucket_seconds`

```elixir
defp motion_timeline_bucket_seconds(params) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `params` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 401: `defp integer_param`

```elixir
defp integer_param(value) when is_integer(value), do: value
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 402: `defp integer_param`

```elixir
defp integer_param(value) when is_float(value), do: trunc(value)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 404: `defp integer_param`

```elixir
defp integer_param(value) when is_binary(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 411: `defp integer_param`

```elixir
defp integer_param(_value), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 413: `defp motion_timeline_intervals`

```elixir
defp motion_timeline_intervals(_camera_name, [], _from, _to), do: []
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `_camera_name` - имя камеры/stream или связь ONVIF device с камерой.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_to` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 415: `defp motion_timeline_intervals`

```elixir
defp motion_timeline_intervals(camera_name, devices, from, to) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `camera_name` - имя камеры/stream или связь ONVIF device с камерой.
- `devices` - ONVIF device config/client/event payload.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 423: `defp motion_timeline_range_interval`

```elixir
defp motion_timeline_range_interval( %{from_ms: from_ms, to_ms: to_ms}, %OnvifDevice{} = device ) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `device` - ONVIF device config/client/event payload.

### line 439: `defp agent_event_devices`

```elixir
defp agent_event_devices(camera_name) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `camera_name` - имя камеры/stream или связь ONVIF device с камерой.

### line 460: `defp agent_event_camera`

```elixir
defp agent_event_camera?( %Camera{ name: name, source_type: "push", push: %{publisher_kind: "agent", agent_id: agent_id, agent_camera_id: agent_camera_id} }, camera_name )
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?( %Camera{ name: name, source_type: "push", push: %{publisher_kind: "agent", agent_id: agent_id, agent_camera_id: agent_camera_id} }, camera_name )` - имя камеры/stream или связь ONVIF device с камерой.

### line 471: `defp agent_event_camera`

```elixir
defp agent_event_camera?(_camera, _camera_name), do: false
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(_camera, _camera_name)` - имя камеры/stream или связь ONVIF device с камерой.

### line 473: `defp merge_motion_timeline_intervals`

```elixir
defp merge_motion_timeline_intervals(intervals) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `intervals` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 495: `defp aggregate_motion_timeline_intervals`

```elixir
defp aggregate_motion_timeline_intervals(intervals, bucket_seconds)
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `intervals` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bucket_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 499: `defp aggregate_motion_timeline_intervals`

```elixir
defp aggregate_motion_timeline_intervals(intervals, bucket_seconds) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `intervals` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bucket_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 506: `defp aggregate_motion_timeline_state`

```elixir
defp aggregate_motion_timeline_state(intervals, state, bucket_seconds, covered_states) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `intervals` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.
- `bucket_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `covered_states` - состояние GenServer/cache/subscriber процесса.

### line 535: `defp merge_motion_timeline_intervals_by_gap`

```elixir
defp merge_motion_timeline_intervals_by_gap(intervals, gap_seconds, blockers_by_device) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `intervals` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `gap_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `blockers_by_device` - ONVIF device config/client/event payload.

### line 559: `defp motion_timeline_blocked`

```elixir
defp motion_timeline_blocked?(_blockers, from, to) when to <= from, do: false
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `?(_blockers, from, to)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 561: `defp motion_timeline_blocked`

```elixir
defp motion_timeline_blocked?(blockers, from, to) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `?(blockers, from, to) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 565: `defp subtract_motion_timeline_covers`

```elixir
defp subtract_motion_timeline_covers(interval, covers) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `interval` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `covers` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 571: `defp subtract_motion_timeline_cover`

```elixir
defp subtract_motion_timeline_cover(interval, cover) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `interval` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 583: `defp motion_timeline_piece`

```elixir
defp motion_timeline_piece(_interval, from, to) when to <= from, do: nil
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `_interval` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 585: `defp motion_timeline_piece`

```elixir
defp motion_timeline_piece(interval, from, to), do: %{interval | from: from, to: to, duration: to - from}
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `interval` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 588: `defp motion_timeline_device_json`

```elixir
defp motion_timeline_device_json(%OnvifDevice{} = device) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 596: `defp motion_timeline_device_name`

```elixir
defp motion_timeline_device_name(%OnvifDevice{} = device) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 600: `defp motion_unix_second_param`

```elixir
defp motion_unix_second_param(nil), do: nil
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 602: `defp motion_unix_second_param`

```elixir
defp motion_unix_second_param(value) when is_integer(value), do: normalize_motion_unix_seconds(value)
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 605: `defp motion_unix_second_param`

```elixir
defp motion_unix_second_param(value) when is_float(value), do: value |> trunc() |> normalize_motion_unix_seconds()
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 608: `defp motion_unix_second_param`

```elixir
defp motion_unix_second_param(value) when is_binary(value) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 626: `defp motion_unix_second_param`

```elixir
defp motion_unix_second_param(_value), do: nil
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 628: `defp normalize_motion_unix_seconds`

```elixir
defp normalize_motion_unix_seconds(value) when value > 10_000_000_000, do: div(value, 1000)
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 629: `defp normalize_motion_unix_seconds`

```elixir
defp normalize_motion_unix_seconds(value), do: value
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 631: `defp ceil_unix_second`

```elixir
defp ceil_unix_second(unix_ms), do: div(unix_ms + 999, 1_000)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 633: `def check_device`

```elixir
def check_device(id, opts \\ []) when is_binary(id) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 645: `def check_capabilities`

```elixir
def check_capabilities(ids, opts \\ []) when is_list(ids) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `ids` - ключ или идентификатор device/event/cache записи.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 699: `def scan_from_config`

```elixir
def scan_from_config(opts \\ []) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 704: `def scan_stream_from_config`

```elixir
def scan_stream_from_config(name, opts \\ [])
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 706: `def scan_stream_from_config`

```elixir
def scan_stream_from_config(name, opts) when is_binary(name) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 726: `def scan_stream_from_config`

```elixir
def scan_stream_from_config(_name, _opts), do: {:error, :invalid_stream_name}
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 728: `defp scan_cameras_from_config`

```elixir
defp scan_cameras_from_config( config, cameras, opts, log_label, event_prefix, extra_metadata \\ %{} ) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `config` - конфигурация ONVIF устройства или runtime settings.
- `cameras` - имя камеры/stream или связь ONVIF device с камерой.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.
- `log_label` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event_prefix` - ONVIF event/pull message или нормализованная event запись.
- `extra_metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 802: `def candidates_from_cameras`

```elixir
def candidates_from_cameras(cameras, opts \\ []) when is_list(cameras) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `cameras` - имя камеры/stream или связь ONVIF device с камерой.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 810: `defp split_existing_scan_candidates`

```elixir
defp split_existing_scan_candidates(existing_devices, candidates) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `existing_devices` - ONVIF device config/client/event payload.
- `candidates` - ключ или идентификатор device/event/cache записи.

### line 831: `defp merge_scan_metadata`

```elixir
defp merge_scan_metadata(%OnvifDevice{} = existing, %OnvifDevice{} = candidate) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `candidate` - ключ или идентификатор device/event/cache записи.

### line 844: `defp onvif_scan_metadata_changed`

```elixir
defp onvif_scan_metadata_changed?({existing, updated}) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?({existing, updated}) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 848: `defp update_existing_scan_devices`

```elixir
defp update_existing_scan_devices([]), do: {:ok, []}
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 849: `defp update_existing_scan_devices`

```elixir
defp update_existing_scan_devices(devices), do: Store.update_onvif_devices(devices)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `devices` - ONVIF device config/client/event payload.

### line 851: `defp maybe_update_existing_scan_devices`

```elixir
defp maybe_update_existing_scan_devices(devices, true), do: update_existing_scan_devices(devices)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `devices` - ONVIF device config/client/event payload.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 854: `defp maybe_update_existing_scan_devices`

```elixir
defp maybe_update_existing_scan_devices(devices, false), do: {:ok, devices}
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `devices` - ONVIF device config/client/event payload.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 856: `defp maybe_merge_onvif_devices`

```elixir
defp maybe_merge_onvif_devices(devices, true), do: Store.merge_onvif_devices(devices)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `devices` - ONVIF device config/client/event payload.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 857: `defp maybe_merge_onvif_devices`

```elixir
defp maybe_merge_onvif_devices(_devices, false), do: {:ok, []}
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_devices` - ONVIF device config/client/event payload.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 859: `def device_json`

```elixir
def device_json(%OnvifDevice{} = device), do: Writer.onvif_device_to_map(device)
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 861: `defp events_status_local`

```elixir
defp events_status_local(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 877: `defp list_event_collectors_local`

```elixir
defp list_event_collectors_local do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- Нет явных параметров.

### line 896: `defp event_collectors_payload`

```elixir
defp event_collectors_payload do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- Нет явных параметров.

### line 904: `defp event_collector_json`

```elixir
defp event_collector_json(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 922: `defp bulk_event_collectors_checked`

```elixir
defp bulk_event_collectors_checked(action, ids) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ids` - ключ или идентификатор device/event/cache записи.

### line 930: `defp bulk_event_collectors_sequential`

```elixir
defp bulk_event_collectors_sequential(action, ids) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ids` - ключ или идентификатор device/event/cache записи.

### line 945: `defp bulk_event_collectors_local`

```elixir
defp bulk_event_collectors_local("start", ids) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `"start"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ids` - ключ или идентификатор device/event/cache записи.

### line 986: `defp bulk_event_collectors_local`

```elixir
defp bulk_event_collectors_local("stop", ids) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `"stop"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ids` - ключ или идентификатор device/event/cache записи.

### line 1016: `defp bulk_event_collector_action`

```elixir
defp bulk_event_collector_action("start", id), do: subscribe_events(id)
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `"start"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `id` - ключ или идентификатор device/event/cache записи.

### line 1017: `defp bulk_event_collector_action`

```elixir
defp bulk_event_collector_action("stop", id), do: unsubscribe_events(id)
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `"stop"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `id` - ключ или идентификатор device/event/cache записи.

### line 1019: `defp event_collector_start_result`

```elixir
defp event_collector_start_result(%OnvifDevice{} = device, status) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `status` - статус/counters для API/Dashboard.

### line 1032: `defp event_collector_stop_result`

```elixir
defp event_collector_stop_result(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 1041: `defp event_collector_error_result`

```elixir
defp event_collector_error_result(id, reason) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1050: `defp bulk_event_collectors_response`

```elixir
defp bulk_event_collectors_response(action, ids, results) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ids` - ключ или идентификатор device/event/cache записи.
- `results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1071: `defp subscribe_events_via_runtime`

```elixir
defp subscribe_events_via_runtime(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 1081: `defp unsubscribe_events_via_runtime`

```elixir
defp unsubscribe_events_via_runtime(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 1090: `defp normalize_ids`

```elixir
defp normalize_ids(ids, max) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `ids` - ключ или идентификатор device/event/cache записи.
- `max` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1099: `defp persist_events_enabled`

```elixir
defp persist_events_enabled(%OnvifDevice{} = device, enabled) when is_boolean(enabled) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `enabled` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1103: `defp stop_event_subscription_for_delete`

```elixir
defp stop_event_subscription_for_delete(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 1117: `defp maybe_persist_events_enabled`

```elixir
defp maybe_persist_events_enabled(%OnvifDevice{} = device, enabled, opts) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `enabled` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 1125: `defp event_subscription_status`

```elixir
defp event_subscription_status(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 1142: `defp restart_event_subscription_if_running`

```elixir
defp restart_event_subscription_if_running(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 1150: `defp local_event_runtime`

```elixir
defp local_event_runtime?, do: SesameDvr.runtime_role() != :dvr
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1152: `defp restart_event_subscription_local`

```elixir
defp restart_event_subscription_local(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 1174: `defp restart_event_subscription_via_runtime`

```elixir
defp restart_event_subscription_via_runtime(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 1186: `defp probe_candidates`

```elixir
defp probe_candidates(candidates, opts) do
```

**Роль.** выполняет ONVIF discovery/probe.

**Параметры.**

- `candidates` - ключ или идентификатор device/event/cache записи.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 1210: `defp probe_capability_candidates`

```elixir
defp probe_capability_candidates(candidates, opts) do
```

**Роль.** выполняет ONVIF discovery/probe.

**Параметры.**

- `candidates` - ключ или идентификатор device/event/cache записи.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 1234: `defp normalize_device`

```elixir
defp normalize_device(raw, existing \\ nil) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1257: `defp fetch_device`

```elixir
defp fetch_device(id) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 1264: `defp validate_events_subscription_device`

```elixir
defp validate_events_subscription_device(%OnvifDevice{enabled: false}), do: {:error, :disabled}
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1266: `defp validate_events_subscription_device`

```elixir
defp validate_events_subscription_device(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 1275: `defp events_supported`

```elixir
defp events_supported?(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1280: `defp event_retention_days`

```elixir
defp event_retention_days(%OnvifDevice{events_retention_days: days}) when is_number(days), do: days
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1283: `defp event_retention_days`

```elixir
defp event_retention_days(_device), do: SesameDvr.onvif_event_retention_days()
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_device` - ONVIF device config/client/event payload.

### line 1285: `defp event_pull_interval_ms`

```elixir
defp event_pull_interval_ms(%OnvifDevice{events_pull_interval_ms: ms})
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1289: `defp event_pull_interval_ms`

```elixir
defp event_pull_interval_ms(_device), do: SesameDvr.onvif_event_pull_interval_ms()
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_device` - ONVIF device config/client/event payload.

### line 1291: `defp stringify_keys`

```elixir
defp stringify_keys(raw) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1298: `defp normalize_alias_keys`

```elixir
defp normalize_alias_keys(raw) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1315: `defp alias_key`

```elixir
defp alias_key(raw, from, to) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1323: `defp maybe_put_existing_id`

```elixir
defp maybe_put_existing_id(raw, %OnvifDevice{id: id}), do: Map.put(raw, "id", id)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1324: `defp maybe_put_existing_id`

```elixir
defp maybe_put_existing_id(raw, _existing), do: raw
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1326: `defp error_name`

```elixir
defp error_name(reason) when is_atom(reason), do: Atom.to_string(reason)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1327: `defp error_name`

```elixir
defp error_name({reason, _detail}) when is_atom(reason), do: Atom.to_string(reason)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `{reason, _detail}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1328: `defp error_name`

```elixir
defp error_name(_reason), do: "onvif_failed"
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1330: `defp candidates_from_camera`

```elixir
defp candidates_from_camera(%Camera{source: source, name: name}, ports) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `%Camera{}` - имя камеры/stream или связь ONVIF device с камерой.
- `ports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1356: `defp merge_candidate_duplicates`

```elixir
defp merge_candidate_duplicates(candidates) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `candidates` - ключ или идентификатор device/event/cache записи.

### line 1378: `defp credentials_from_userinfo`

```elixir
defp credentials_from_userinfo(nil), do: {nil, nil}
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1380: `defp credentials_from_userinfo`

```elixir
defp credentials_from_userinfo(userinfo) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `userinfo` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1387: `defp decode_userinfo`

```elixir
defp decode_userinfo(nil), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1388: `defp decode_userinfo`

```elixir
defp decode_userinfo(value), do: URI.decode(value)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1390: `defp ports_from_uri`

```elixir
defp ports_from_uri(nil, ports), do: ports
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1391: `defp ports_from_uri`

```elixir
defp ports_from_uri(554, ports), do: ports
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `554` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1392: `defp ports_from_uri`

```elixir
defp ports_from_uri(port, ports) when is_integer(port), do: Enum.uniq([80, port | ports])
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `port` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ports` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1394: `defp scan_ports`

```elixir
defp scan_ports(opts) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 1407: `defp page_size`

```elixir
defp page_size(nil), do: @default_page_size
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1409: `defp page_size`

```elixir
defp page_size(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1416: `defp page`

```elixir
defp page(nil, _total, _page_size), do: 1
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_page_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1418: `defp page`

```elixir
defp page(value, total, page_size) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `page_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1427: `defp filter_devices`

```elixir
defp filter_devices(devices, nil), do: devices
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `devices` - ONVIF device config/client/event payload.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1428: `defp filter_devices`

```elixir
defp filter_devices(devices, ""), do: devices
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `devices` - ONVIF device config/client/event payload.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1430: `defp filter_devices`

```elixir
defp filter_devices(devices, query) when is_binary(query) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `devices` - ONVIF device config/client/event payload.
- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1452: `defp filter_devices`

```elixir
defp filter_devices(devices, _query), do: devices
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `devices` - ONVIF device config/client/event payload.
- `_query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1454: `defp filter_devices_by_event_state`

```elixir
defp filter_devices_by_event_state(devices, state) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `devices` - ONVIF device config/client/event payload.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 1467: `defp event_state_filter_value`

```elixir
defp event_state_filter_value("events:stoped"), do: "stopped"
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `"events:stoped"` - ONVIF event/pull message или нормализованная event запись.

### line 1469: `defp event_state_filter_value`

```elixir
defp event_state_filter_value("events:" <> state) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `"events:" <> state` - ONVIF event/pull message или нормализованная event запись.

### line 1473: `defp event_state_filter_value`

```elixir
defp event_state_filter_value(_query), do: nil
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1475: `defp event_collectors_by_device_id`

```elixir
defp event_collectors_by_device_id do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- Нет явных параметров.

### line 1486: `defp payload_collectors`

```elixir
defp payload_collectors(payload) when is_map(payload) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1493: `defp payload_collectors`

```elixir
defp payload_collectors(_payload), do: []
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1495: `defp device_event_display_state`

```elixir
defp device_event_display_state(%OnvifDevice{} = device, collector) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `collector` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1516: `defp collector_events_enabled`

```elixir
defp collector_events_enabled?(collector, %OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(collector, %OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1523: `defp collector_events_supported`

```elixir
defp collector_events_supported?(collector, %OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(collector, %OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1532: `defp map_value`

```elixir
defp map_value(map, key) when is_map(map) and is_atom(key) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.

### line 1539: `defp map_value`

```elixir
defp map_value(_map, _key), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор device/event/cache записи.

### line 1541: `defp device_search_text`

```elixir
defp device_search_text(%OnvifDevice{} = device) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 1559: `defp device_status_filter_text`

```elixir
defp device_status_filter_text(%OnvifDevice{last_status: "ok"}), do: "status:ok"
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1560: `defp device_status_filter_text`

```elixir
defp device_status_filter_text(%OnvifDevice{last_status: "error"}), do: "status:error"
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1561: `defp device_status_filter_text`

```elixir
defp device_status_filter_text(%OnvifDevice{}), do: "status:unchecked"
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1563: `defp device_capabilities_filter_text`

```elixir
defp device_capabilities_filter_text(%OnvifDevice{capabilities_status: "ok"}), do: "capabilities:ok"
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1566: `defp device_capabilities_filter_text`

```elixir
defp device_capabilities_filter_text(%OnvifDevice{capabilities_status: "error"}), do: "capabilities:error"
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1569: `defp device_capabilities_filter_text`

```elixir
defp device_capabilities_filter_text(%OnvifDevice{}), do: "capabilities:unchecked"
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1571: `defp device_events_filter_text`

```elixir
defp device_events_filter_text(%OnvifDevice{events_enabled: true}), do: "events:enabled"
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1574: `defp device_events_filter_text`

```elixir
defp device_events_filter_text(%OnvifDevice{}), do: "events:off events:disabled"
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 1576: `defp search_value`

```elixir
defp search_value(nil), do: ""
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1577: `defp search_value`

```elixir
defp search_value(value), do: to_string(value)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1579: `defp parse_integer`

```elixir
defp parse_integer(value) when is_integer(value), do: value
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1581: `defp parse_integer`

```elixir
defp parse_integer(value) when is_binary(value) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1588: `defp parse_integer`

```elixir
defp parse_integer(_value), do: nil
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1590: `defp probe_device`

```elixir
defp probe_device(%OnvifDevice{} = device, opts) do
```

**Роль.** выполняет ONVIF discovery/probe.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 1605: `defp probe_capabilities`

```elixir
defp probe_capabilities(%OnvifDevice{} = device, opts) do
```

**Роль.** выполняет ONVIF discovery/probe.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 1626: `defp soap_probe`

```elixir
defp soap_probe(%OnvifDevice{} = device, timeout_ms) do
```

**Роль.** выполняет ONVIF discovery/probe.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `timeout_ms` - таймаут ожидания ONVIF/API ответа в миллисекундах.

### line 1656: `defp soap_capabilities_probe`

```elixir
defp soap_capabilities_probe(%OnvifDevice{} = device, timeout_ms) do
```

**Роль.** выполняет ONVIF discovery/probe.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `timeout_ms` - таймаут ожидания ONVIF/API ответа в миллисекундах.

### line 1686: `defp parse_device_information`

```elixir
defp parse_device_information(body) when is_binary(body) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1709: `defp parse_capabilities`

```elixir
defp parse_capabilities(body) when is_binary(body) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1738: `defp apply_probe_result`

```elixir
defp apply_probe_result(device, checked_at, {:ok, info}) when is_map(info) do
```

**Роль.** выполняет ONVIF discovery/probe.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `checked_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:ok, info}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1752: `defp apply_probe_result`

```elixir
defp apply_probe_result(device, checked_at, {:error, reason}) do
```

**Роль.** выполняет ONVIF discovery/probe.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `checked_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1756: `defp apply_probe_result`

```elixir
defp apply_probe_result(device, checked_at, other) do
```

**Роль.** выполняет ONVIF discovery/probe.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `checked_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1760: `defp apply_capabilities_result`

```elixir
defp apply_capabilities_result(device, checked_at, {:ok, capabilities})
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `checked_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:ok, capabilities}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1771: `defp apply_capabilities_result`

```elixir
defp apply_capabilities_result(device, checked_at, {:error, reason}) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `checked_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1780: `defp apply_capabilities_result`

```elixir
defp apply_capabilities_result(device, checked_at, other) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `checked_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1789: `defp merge_probe_result`

```elixir
defp merge_probe_result(device, checked) do
```

**Роль.** выполняет ONVIF discovery/probe.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `checked` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1803: `defp normalize_capabilities`

```elixir
defp normalize_capabilities(capabilities) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `capabilities` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1811: `defp normalize_capability_value`

```elixir
defp normalize_capability_value(value) when is_map(value) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1815: `defp normalize_capability_value`

```elixir
defp normalize_capability_value(value) when is_list(value) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1819: `defp normalize_capability_value`

```elixir
defp normalize_capability_value(value)
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1824: `defp normalize_capability_value`

```elixir
defp normalize_capability_value(nil), do: nil
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1825: `defp normalize_capability_value`

```elixir
defp normalize_capability_value(value), do: inspect(value)
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1827: `defp with_scan_id`

```elixir
defp with_scan_id(%OnvifDevice{} = device) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 1831: `defp generated_id`

```elixir
defp generated_id(%OnvifDevice{} = device) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 1839: `defp onvif_url`

```elixir
defp onvif_url(%OnvifDevice{} = device) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 1844: `defp format_host`

```elixir
defp format_host(host) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `host` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1852: `defp device_information_envelope`

```elixir
defp device_information_envelope(username, password) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `username` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1866: `defp capabilities_envelope`

```elixir
defp capabilities_envelope(username, password) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `username` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1882: `defp tag_block`

```elixir
defp tag_block(body, tag) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1891: `defp capability_entry`

```elixir
defp capability_entry(block) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `block` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1897: `defp capability_leaf_values`

```elixir
defp capability_leaf_values(block) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `block` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1913: `defp put_capability_optional`

```elixir
defp put_capability_optional(map, _key, nil), do: map
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор device/event/cache записи.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1914: `defp put_capability_optional`

```elixir
defp put_capability_optional(map, _key, value) when value == %{}, do: map
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор device/event/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1915: `defp put_capability_optional`

```elixir
defp put_capability_optional(map, key, value), do: Map.put(map, key, value)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1916: `defp empty_map_to_nil`

```elixir
defp empty_map_to_nil(value) when value == %{}, do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1917: `defp empty_map_to_nil`

```elixir
defp empty_map_to_nil(value), do: value
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1919: `defp wsse_security_header`

```elixir
defp wsse_security_header(nil, _password), do: ""
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1920: `defp wsse_security_header`

```elixir
defp wsse_security_header("", _password), do: ""
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1922: `defp wsse_security_header`

```elixir
defp wsse_security_header(username, password) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `username` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1942: `defp tag_text`

```elixir
defp tag_text(body, tag) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1949: `defp fault_text`

```elixir
defp fault_text(body) when is_binary(body) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1953: `defp auth_fault`

```elixir
defp auth_fault?(body) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(body) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1958: `defp strip_xml`

```elixir
defp strip_xml(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1964: `defp xml_escape`

```elixir
defp xml_escape(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1974: `defp xml_unescape`

```elixir
defp xml_unescape(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1983: `defp string_or_nil`

```elixir
defp string_or_nil(nil), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1985: `defp string_or_nil`

```elixir
defp string_or_nil(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1990: `defp normalize_host`

```elixir
defp normalize_host(host) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `host` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
