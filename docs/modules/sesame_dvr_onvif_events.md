# `SesameDvr.Onvif.Events`

ONVIF event parsing и pull message handling.

- Исходник: `lib/sesame_dvr/onvif/events.ex`
- Функций/клауза: 98

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

ONVIF event parsing и pull message handling. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в ONVIF/event pipeline.

## Функции

### line 11: `def event_xaddr`

```elixir
def event_xaddr(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 17: `def supports_pull_point`

```elixir
def supports_pull_point?(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 22: `def device_time_offset_ms`

```elixir
def device_time_offset_ms(%OnvifDevice{} = device, opts \\ []) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 34: `def create_subscription`

```elixir
def create_subscription(%OnvifDevice{} = device, opts \\ []) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 50: `def pull_messages`

```elixir
def pull_messages(%OnvifDevice{} = device, subscription, opts \\ [])
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `subscription` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 58: `def pull_messages_with_metadata`

```elixir
def pull_messages_with_metadata(%OnvifDevice{} = device, subscription, opts \\ [])
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `subscription` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 81: `def unsubscribe`

```elixir
def unsubscribe(%OnvifDevice{} = device, subscription, opts \\ []) when is_map(subscription) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `subscription` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 95: `def parse_pull_messages`

```elixir
def parse_pull_messages(body) when is_binary(body) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 102: `defp parse_pull_messages_metadata`

```elixir
defp parse_pull_messages_metadata(body) when is_binary(body) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 127: `def motion_event`

```elixir
def motion_event?(event) when is_map(event) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(event)` - ONVIF event/pull message или нормализованная event запись.

### line 132: `defp create_subscription_request`

```elixir
defp create_subscription_request(device, events_url, use_motion_filter?, opts) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.
- `events_url` - ONVIF event/pull message или нормализованная event запись.
- `use_motion_filter?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 150: `defp parse_subscription_response`

```elixir
defp parse_subscription_response(body, events_url, use_motion_filter?) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `events_url` - ONVIF event/pull message или нормализованная event запись.
- `use_motion_filter?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 180: `defp retry_unfiltered_subscription`

```elixir
defp retry_unfiltered_subscription?(reason)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 184: `defp retry_unfiltered_subscription`

```elixir
defp retry_unfiltered_subscription?({:http_status, status, _fault}) when status in 500..599, do: true
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?({:http_status, status, _fault})` - статус/counters для API/Dashboard.

### line 187: `defp retry_unfiltered_subscription`

```elixir
defp retry_unfiltered_subscription?({:http_status, status, fault}) when status in 400..499, do: topic_filter_fault?(fault)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?({:http_status, status, fault})` - статус/counters для API/Dashboard.

### line 190: `defp retry_unfiltered_subscription`

```elixir
defp retry_unfiltered_subscription?({:soap_fault, fault}), do: topic_filter_fault?(fault)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?({:soap_fault, fault})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 192: `defp retry_unfiltered_subscription`

```elixir
defp retry_unfiltered_subscription?(_reason), do: false
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(_reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 194: `defp topic_filter_fault`

```elixir
defp topic_filter_fault?(fault) when is_binary(fault) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(fault)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 203: `defp topic_filter_fault`

```elixir
defp topic_filter_fault?(_fault), do: false
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(_fault)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 205: `defp events_url`

```elixir
defp events_url(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 224: `defp device_url`

```elixir
defp device_url(%OnvifDevice{} = device) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 238: `defp soap_post`

```elixir
defp soap_post(url, body, timeout_ms) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `url` - ONVIF service endpoint или URI.
- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout_ms` - таймаут ожидания ONVIF/API ответа в миллисекундах.

### line 276: `defp create_subscription_envelope`

```elixir
defp create_subscription_envelope(username, password, use_motion_filter?, termination_time) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `username` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `use_motion_filter?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `termination_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 298: `defp get_system_date_and_time_envelope`

```elixir
defp get_system_date_and_time_envelope(username, password) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `username` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 314: `defp motion_filter`

```elixir
defp motion_filter do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- Нет явных параметров.

### line 322: `defp parse_device_time_offset_response`

```elixir
defp parse_device_time_offset_response(body, server_now_ms) when is_binary(body) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `server_now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 363: `defp system_date_time_ms`

```elixir
defp system_date_time_ms(nil, _tag), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 365: `defp system_date_time_ms`

```elixir
defp system_date_time_ms(body, tag) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 386: `defp naive_date_time_ms`

```elixir
defp naive_date_time_ms(nil, _tag), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 388: `defp naive_date_time_ms`

```elixir
defp naive_date_time_ms(body, tag) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 411: `defp date_time_parts`

```elixir
defp date_time_parts(nil), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 413: `defp date_time_parts`

```elixir
defp date_time_parts(body) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 426: `defp int_tag`

```elixir
defp int_tag(body, tag) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 439: `defp pull_messages_envelope`

```elixir
defp pull_messages_envelope(username, password, url, reference_parameters, timeout, limit) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `username` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `url` - ONVIF service endpoint или URI.
- `reference_parameters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ONVIF/API ответа в миллисекундах.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 463: `defp unsubscribe_envelope`

```elixir
defp unsubscribe_envelope(username, password, url, reference_parameters) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `username` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `url` - ONVIF service endpoint или URI.
- `reference_parameters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 484: `defp wsa_to`

```elixir
defp wsa_to(nil), do: ""
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 485: `defp wsa_to`

```elixir
defp wsa_to(url), do: "<wsa:To>#{xml_escape(url)}</wsa:To>"
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `url` - ONVIF service endpoint или URI.

### line 487: `defp reference_parameters_header`

```elixir
defp reference_parameters_header(nil), do: ""
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 488: `defp reference_parameters_header`

```elixir
defp reference_parameters_header(""), do: ""
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 489: `defp reference_parameters_header`

```elixir
defp reference_parameters_header(value), do: value
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 491: `defp notification_blocks`

```elixir
defp notification_blocks(body) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 497: `defp notification_event`

```elixir
defp notification_event(block) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `block` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 515: `defp simple_items`

```elixir
defp simple_items(nil), do: %{}
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 517: `defp simple_items`

```elixir
defp simple_items(block) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `block` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 533: `defp motion_value`

```elixir
defp motion_value(%{data: data} = event) when is_map(data) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.

### line 540: `defp motion_item_value`

```elixir
defp motion_item_value(data) when is_map(data) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 554: `defp state_item_motion_value`

```elixir
defp state_item_motion_value(data, event) when is_map(data) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event` - ONVIF event/pull message или нормализованная event запись.

### line 560: `defp simple_item_bool`

```elixir
defp simple_item_bool(data, names) when is_map(data) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 575: `defp motion_context`

```elixir
defp motion_context?(event) when is_map(event) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `?(event)` - ONVIF event/pull message или нормализованная event запись.

### line 581: `defp motion_context_text`

```elixir
defp motion_context_text(event) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.

### line 594: `defp normalize_bool`

```elixir
defp normalize_bool(value) when is_boolean(value), do: value
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 596: `defp normalize_bool`

```elixir
defp normalize_bool(value) when is_binary(value) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 608: `defp normalize_bool`

```elixir
defp normalize_bool(_value), do: nil
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 610: `defp normalize_simple_value`

```elixir
defp normalize_simple_value(nil), do: nil
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 612: `defp normalize_simple_value`

```elixir
defp normalize_simple_value(value) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 619: `defp tag_attrs`

```elixir
defp tag_attrs(body, tag) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 626: `defp parse_attrs`

```elixir
defp parse_attrs(attrs) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 638: `defp attr_value`

```elixir
defp attr_value(value, _other) when is_binary(value) and value != "", do: value
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 639: `defp attr_value`

```elixir
defp attr_value(_value, other) when is_binary(other), do: other
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 640: `defp attr_value`

```elixir
defp attr_value(_value, _other), do: ""
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 642: `defp local_name`

```elixir
defp local_name(key) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `key` - ключ или идентификатор device/event/cache записи.

### line 648: `defp advertised_event_xaddr`

```elixir
defp advertised_event_xaddr(%OnvifDevice{} = device) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 652: `defp device_xaddr`

```elixir
defp device_xaddr(%OnvifDevice{} = device) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device` - ONVIF device config/client/event payload.

### line 658: `defp xaddr_for_configured_endpoint`

```elixir
defp xaddr_for_configured_endpoint(nil, _device), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_device` - ONVIF device config/client/event payload.

### line 660: `defp xaddr_for_configured_endpoint`

```elixir
defp xaddr_for_configured_endpoint(xaddr, %OnvifDevice{} = device) when is_binary(xaddr) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `xaddr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `device` - ONVIF device config/client/event payload.

### line 678: `defp xaddr_for_configured_endpoint`

```elixir
defp xaddr_for_configured_endpoint(_xaddr, _device), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_xaddr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_device` - ONVIF device config/client/event payload.

### line 680: `defp configured_host`

```elixir
defp configured_host(%OnvifDevice{host: host}) when is_binary(host) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `%OnvifDevice{}` - ONVIF device config/client/event payload.

### line 685: `defp configured_host`

```elixir
defp configured_host(_device), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_device` - ONVIF device config/client/event payload.

### line 687: `defp subscription_url`

```elixir
defp subscription_url(address, events_url) when is_binary(address) and is_binary(events_url) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `address` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `events_url` - ONVIF event/pull message или нормализованная event запись.

### line 707: `defp subscription_url`

```elixir
defp subscription_url(_address, events_url), do: events_url
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_address` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `events_url` - ONVIF event/pull message или нормализованная event запись.

### line 709: `defp same_origin`

```elixir
defp same_origin?(left, right) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(left, right) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 714: `defp same_host`

```elixir
defp same_host?(left, right) when is_binary(left) and is_binary(right) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(left, right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 718: `defp same_host`

```elixir
defp same_host?(_left, _right), do: false
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(_left, _right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 720: `defp normalize_host`

```elixir
defp normalize_host(host) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `host` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 726: `defp unbracket_host`

```elixir
defp unbracket_host(host) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `host` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 733: `defp uri_port`

```elixir
defp uri_port(%URI{port: port}) when is_integer(port), do: port
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `%URI{}` - ONVIF service endpoint или URI.

### line 734: `defp uri_port`

```elixir
defp uri_port(%URI{scheme: scheme}), do: default_port(scheme)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `%URI{}` - ONVIF service endpoint или URI.

### line 736: `defp default_port`

```elixir
defp default_port("https"), do: 443
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `"https"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 737: `defp default_port`

```elixir
defp default_port(_scheme), do: 80
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_scheme` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 739: `defp tag_block`

```elixir
defp tag_block(nil, _tag), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 741: `defp tag_block`

```elixir
defp tag_block(body, tag) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 750: `defp tag_text`

```elixir
defp tag_text(body, tag) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 757: `defp fault_text`

```elixir
defp fault_text(body) when is_binary(body) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 761: `defp auth_fault`

```elixir
defp auth_fault?(body) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(body) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 766: `defp truthy`

```elixir
defp truthy?(true), do: true
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(true)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 767: `defp truthy`

```elixir
defp truthy?("1"), do: true
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?("1")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 768: `defp truthy`

```elixir
defp truthy?(value) when is_binary(value), do: String.downcase(value) == "true"
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 769: `defp truthy`

```elixir
defp truthy?(_value), do: false
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 771: `defp wsse_security_header`

```elixir
defp wsse_security_header(nil, _password), do: ""
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 772: `defp wsse_security_header`

```elixir
defp wsse_security_header("", _password), do: ""
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 774: `defp wsse_security_header`

```elixir
defp wsse_security_header(username, password) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `username` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 794: `defp strip_xml`

```elixir
defp strip_xml(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 800: `defp xml_escape`

```elixir
defp xml_escape(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 810: `defp xml_unescape`

```elixir
defp xml_unescape(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 819: `defp string_or_nil`

```elixir
defp string_or_nil(nil), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 821: `defp string_or_nil`

```elixir
defp string_or_nil(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 826: `defp truncate`

```elixir
defp truncate(value, max_bytes) when byte_size(value) <= max_bytes, do: value
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 827: `defp truncate`

```elixir
defp truncate(value, max_bytes), do: String.slice(value, 0, max_bytes) <> "..."
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
