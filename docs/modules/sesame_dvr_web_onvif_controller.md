# `SesameDvr.Web.OnvifController`

Management API ONVIF devices/events.

- Исходник: `lib/sesame_dvr/web/onvif_controller.ex`
- Функций/клауза: 56

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Management API ONVIF devices/events. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 9: `def index`

```elixir
def index(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 14: `def scan`

```elixir
def scan(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 21: `def scan_stream`

```elixir
def scan_stream(conn) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 33: `defp scan_persist`

```elixir
defp scan_persist?(body) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(body) do` - HTTP/API payload или request body.

### line 37: `defp truthy`

```elixir
defp truthy?(value), do: value in [true, "true", 1, "1", "yes", "on"]
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 39: `def check_capabilities`

```elixir
def check_capabilities(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 51: `def event_collectors`

```elixir
def event_collectors(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 59: `def bulk_event_collectors`

```elixir
def bulk_event_collectors(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 72: `def rebuild_motion_ranges`

```elixir
def rebuild_motion_ranges(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 83: `def motion_ranges_rebuild_status`

```elixir
def motion_ranges_rebuild_status(conn) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 89: `def cancel_motion_ranges_rebuild`

```elixir
def cancel_motion_ranges_rebuild(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 96: `defp do_rebuild_motion_ranges`

```elixir
defp do_rebuild_motion_ranges(body) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 108: `defp motion_range_rebuild_opts`

```elixir
defp motion_range_rebuild_opts(body) when is_map(body) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 118: `defp maybe_put_opt`

```elixir
defp maybe_put_opt(opts, _key, nil), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_key` - ключ или идентификатор session/job/cache записи.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 119: `defp maybe_put_opt`

```elixir
defp maybe_put_opt(opts, _key, false), do: opts
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `_key` - ключ или идентификатор session/job/cache записи.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 120: `defp maybe_put_opt`

```elixir
defp maybe_put_opt(opts, key, value), do: Keyword.put(opts, key, value)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `opts` - keyword/options map с web/API/playback flags.
- `key` - ключ или идентификатор session/job/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 122: `def bulk_devices`

```elixir
def bulk_devices(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 135: `def create`

```elixir
def create(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 145: `def update`

```elixir
def update(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 155: `def delete`

```elixir
def delete(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 162: `def events`

```elixir
def events(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 171: `def event_status`

```elixir
def event_status(conn, id) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 178: `def clear_events`

```elixir
def clear_events(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 185: `def subscribe_events`

```elixir
def subscribe_events(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 192: `def unsubscribe_events`

```elixir
def unsubscribe_events(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 199: `def reload_runtime_config`

```elixir
def reload_runtime_config(conn) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 214: `def subscribe_events_runtime`

```elixir
def subscribe_events_runtime(conn, id) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 221: `def unsubscribe_events_runtime`

```elixir
def unsubscribe_events_runtime(conn, id) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 228: `def check`

```elixir
def check(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 235: `defp read_json_object`

```elixir
defp read_json_object(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 247: `defp read_body`

```elixir
defp read_body(conn, acc) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 272: `defp send_error`

```elixir
defp send_error(conn, :not_found) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:not_found` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 276: `defp send_error`

```elixir
defp send_error(conn, :already_exists) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:already_exists` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 280: `defp send_error`

```elixir
defp send_error(conn, {:invalid_onvif_device, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:invalid_onvif_device, reason}` - ключ или идентификатор session/job/cache записи.

### line 287: `defp send_error`

```elixir
defp send_error(conn, :invalid_json) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json` - ключ или идентификатор session/job/cache записи.

### line 291: `defp send_error`

```elixir
defp send_error(conn, :invalid_json_object) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json_object` - ключ или идентификатор session/job/cache записи.

### line 295: `defp send_error`

```elixir
defp send_error(conn, :body_too_large) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:body_too_large` - временной диапазон playback/status запроса.

### line 299: `defp send_error`

```elixir
defp send_error(conn, :empty_selection) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:empty_selection` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 303: `defp send_error`

```elixir
defp send_error(conn, :invalid_ids) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_ids` - ключ или идентификатор session/job/cache записи.

### line 307: `defp send_error`

```elixir
defp send_error(conn, :invalid_stream_name) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_stream_name` - имя камеры/stream или stream config.

### line 311: `defp send_error`

```elixir
defp send_error(conn, :camera_not_found) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:camera_not_found` - имя камеры/stream или stream config.

### line 315: `defp send_error`

```elixir
defp send_error(conn, :invalid_bulk_request) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_bulk_request` - HTTP/API payload или request body.

### line 319: `defp send_error`

```elixir
defp send_error(conn, :invalid_bulk_action) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_bulk_action` - ключ или идентификатор session/job/cache записи.

### line 323: `defp send_error`

```elixir
defp send_error(conn, :disabled) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:disabled` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 327: `defp send_error`

```elixir
defp send_error(conn, :events_not_supported) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:events_not_supported` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 331: `defp send_error`

```elixir
defp send_error(conn, :pull_point_not_supported) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:pull_point_not_supported` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 335: `defp send_error`

```elixir
defp send_error(conn, :events_xaddr_missing) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:events_xaddr_missing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 339: `defp send_error`

```elixir
defp send_error(conn, :onvif_runtime_not_configured) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:onvif_runtime_not_configured` - config snapshot или settings payload из API.

### line 343: `defp send_error`

```elixir
defp send_error(conn, {:body_read_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:body_read_failed, reason}` - HTTP/API payload или request body.

### line 347: `defp send_error`

```elixir
defp send_error(conn, {:protected_ingest_producer_unsupported, locations}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:protected_ingest_producer_unsupported, locations}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 354: `defp send_error`

```elixir
defp send_error(conn, {:persist_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:persist_failed, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 361: `defp send_error`

```elixir
defp send_error(conn, {:config_reload_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:config_reload_failed, reason}` - config snapshot или settings payload из API.

### line 368: `defp send_error`

```elixir
defp send_error(conn, {:onvif_runtime_status, status, body}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:onvif_runtime_status, status, body}` - HTTP/API payload или request body.

### line 376: `defp send_error`

```elixir
defp send_error(conn, {:onvif_runtime_unavailable, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:onvif_runtime_unavailable, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 383: `defp send_error`

```elixir
defp send_error(conn, {:onvif_runtime_exit, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:onvif_runtime_exit, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 390: `defp send_error`

```elixir
defp send_error(conn, reason) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
