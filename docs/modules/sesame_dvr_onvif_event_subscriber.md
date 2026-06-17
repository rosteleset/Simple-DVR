# `SesameDvr.Onvif.EventSubscriber`

Runtime process подписки/pull events для одного ONVIF устройства.

- Исходник: `lib/sesame_dvr/onvif/event_subscriber.ex`
- Функций/клауза: 56

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Runtime process подписки/pull events для одного ONVIF устройства. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в ONVIF/event pipeline.

## Функции

### line 23: `def start_link`

```elixir
def start_link(%OnvifDevice{} = device) do
```

**Роль.** запускает GenServer/subscriber/cache процесс модуля.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 27: `def child_spec`

```elixir
def child_spec(%OnvifDevice{} = device) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 37: `def start`

```elixir
def start(%OnvifDevice{} = device) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 48: `def stop`

```elixir
def stop(device_id) when is_binary(device_id) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.

### line 58: `def status`

```elixir
def status(device_id) when is_binary(device_id) do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.

### line 67: `def registered_ids`

```elixir
def registered_ids do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- Нет явных параметров.

### line 76: `def filter_motion_transitions`

```elixir
def filter_motion_transitions(events, last_motion_state \\ %{})
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `events` - ONVIF event/pull message или нормализованная event запись.
- `last_motion_state` - состояние GenServer/cache/subscriber процесса.

### line 106: `def init`

```elixir
def init(%OnvifDevice{} = device) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 136: `def handle_call`

```elixir
def handle_call(:status, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `:status` - статус/counters для API/Dashboard.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 141: `def handle_info`

```elixir
def handle_info(:connect, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `:connect` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 192: `def handle_info`

```elixir
def handle_info(:pull, %{subscription: nil} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `:pull` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 198: `def handle_info`

```elixir
def handle_info(:pull, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `:pull` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 278: `def terminate`

```elixir
def terminate(_reason, %{subscription: subscription, device: device})
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `_reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 285: `def terminate`

```elixir
def terminate(_reason, %{device: device}) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `_reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 290: `def terminate`

```elixir
def terminate(_reason, _state), do: :ok
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `_reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_state` - состояние GenServer/cache/subscriber процесса.

### line 292: `defp lookup`

```elixir
defp lookup(device_id) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.

### line 299: `defp status_map`

```elixir
defp status_map(state) do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.

### line 320: `defp cached_status`

```elixir
defp cached_status(device_id, pid) do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.
- `pid` - ключ или идентификатор device/event/cache записи.

### line 332: `defp put_status`

```elixir
defp put_status(state) do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.

### line 338: `defp put_status_and_noreply`

```elixir
defp put_status_and_noreply(state) do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.

### line 348: `defp large_process_heap`

```elixir
defp large_process_heap? do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 355: `defp delete_status`

```elixir
defp delete_status(device_id) do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.

### line 364: `defp ensure_status_table`

```elixir
defp ensure_status_table do
```

**Роль.** возвращает runtime status/statistics для API/UI.

**Параметры.**

- Нет явных параметров.

### line 377: `defp event_retention_days`

```elixir
defp event_retention_days(%OnvifDevice{events_retention_days: days}) when is_number(days), do: days
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 380: `defp event_retention_days`

```elixir
defp event_retention_days(_device), do: SesameDvr.onvif_event_retention_days()
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_device` - ONVIF device config/client/event payload.

### line 382: `defp maybe_record_connection_lost`

```elixir
defp maybe_record_connection_lost(%{connectivity: :offline} = state, _reason, _request), do: state
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `_reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 385: `defp maybe_record_connection_lost`

```elixir
defp maybe_record_connection_lost(state, reason, request) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 401: `defp maybe_record_connection_restored`

```elixir
defp maybe_record_connection_restored(%{connectivity: :offline} = state, timestamp, request) do
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `timestamp` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 414: `defp maybe_record_connection_restored`

```elixir
defp maybe_record_connection_restored(state, _timestamp, _request), do: %{state | connectivity: :online}
```

**Роль.** обслуживает bounded store/cache и TTL/limit логику.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `_timestamp` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 417: `defp connection_event`

```elixir
defp connection_event(device, operation, timestamp, data) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `operation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timestamp` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 432: `defp event_log_meta`

```elixir
defp event_log_meta(%OnvifDevice{} = device, event, extra) when is_map(extra) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `event` - ONVIF event/pull message или нормализованная event запись.
- `extra` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 449: `defp event_log_device_reference`

```elixir
defp event_log_device_reference(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 461: `defp event_log_device_name`

```elixir
defp event_log_device_name(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 465: `defp event_log_device_endpoint`

```elixir
defp event_log_device_endpoint(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 478: `defp received_at`

```elixir
defp received_at, do: DateTime.utc_now() |> DateTime.to_iso8601()
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- Нет явных параметров.

### line 480: `defp pull_interval_ms`

```elixir
defp pull_interval_ms(%OnvifDevice{events_pull_interval_ms: ms}) when is_integer(ms) and ms > 0, do: clamp(ms, @min_pull_interval_ms, @max_pull_interval_ms)
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 483: `defp pull_interval_ms`

```elixir
defp pull_interval_ms(_device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_device` - ONVIF device config/client/event payload.

### line 488: `defp normalize_pull_interval_ms`

```elixir
defp normalize_pull_interval_ms(ms) when is_integer(ms) and ms > 0, do: clamp(ms, @min_pull_interval_ms, @max_pull_interval_ms)
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 491: `defp normalize_pull_interval_ms`

```elixir
defp normalize_pull_interval_ms(_ms), do: @pull_interval_ms
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 493: `defp next_pull_delay_ms`

```elixir
defp next_pull_delay_ms(notification_count, _state)
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `notification_count` - ONVIF event/pull message или нормализованная event запись.
- `_state` - состояние GenServer/cache/subscriber процесса.

### line 497: `defp next_pull_delay_ms`

```elixir
defp next_pull_delay_ms(_notification_count, state), do: state.pull_interval_ms
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_notification_count` - ONVIF event/pull message или нормализованная event запись.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 499: `defp pull_timeout`

```elixir
defp pull_timeout?(:timeout), do: true
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(:timeout)` - таймаут ожидания ONVIF/API ответа в миллисекундах.

### line 500: `defp pull_timeout`

```elixir
defp pull_timeout?({:timeout, _reason}), do: true
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?({:timeout, _reason})` - таймаут ожидания ONVIF/API ответа в миллисекундах.

### line 501: `defp pull_timeout`

```elixir
defp pull_timeout?({:exit, :timeout}), do: true
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?({:exit, :timeout})` - таймаут ожидания ONVIF/API ответа в миллисекундах.

### line 502: `defp pull_timeout`

```elixir
defp pull_timeout?({:exit, {:timeout, _reason}}), do: true
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?({:exit, {:timeout, _reason}})` - таймаут ожидания ONVIF/API ответа в миллисекундах.

### line 503: `defp pull_timeout`

```elixir
defp pull_timeout?(_reason), do: false
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(_reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 505: `defp maybe_refresh_camera_time_offset`

```elixir
defp maybe_refresh_camera_time_offset(state, force \\ false) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `force` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 531: `defp maybe_put_camera_time_offset`

```elixir
defp maybe_put_camera_time_offset(event, offset_ms) when is_integer(offset_ms), do: Map.put_new(event, :cameraTimeOffsetMs, offset_ms)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.
- `offset_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 534: `defp maybe_put_camera_time_offset`

```elixir
defp maybe_put_camera_time_offset(event, _offset_ms), do: event
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.
- `_offset_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 536: `defp motion_state_value`

```elixir
defp motion_state_value(event) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.

### line 543: `defp motion_state_key`

```elixir
defp motion_state_key(event) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.

### line 549: `defp source_key`

```elixir
defp source_key(source) when is_map(source) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 556: `defp source_key`

```elixir
defp source_key(_source), do: ""
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 558: `defp put_motion_transition`

```elixir
defp put_motion_transition(event, from, to) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 562: `defp event_value`

```elixir
defp event_value(event, key) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.
- `key` - ключ или идентификатор device/event/cache записи.

### line 570: `defp clamp`

```elixir
defp clamp(value, min, max), do: value |> max(min) |> min(max)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
