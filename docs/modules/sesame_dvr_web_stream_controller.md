# `SesameDvr.Web.StreamController`

CRUD/API управления streams.

- Исходник: `lib/sesame_dvr/web/stream_controller.ex`
- Функций/клауза: 69

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

CRUD/API управления streams. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 10: `def index`

```elixir
def index(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 16: `def show`

```elixir
def show(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 23: `def logs`

```elixir
def logs(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 32: `def ffprobe`

```elixir
def ffprobe(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 39: `def refresh_ffprobe`

```elixir
def refresh_ffprobe(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 46: `def rebuild_catalog`

```elixir
def rebuild_catalog(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 59: `def rebuild_timelapse_manifest`

```elixir
def rebuild_timelapse_manifest(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 66: `def upload_static_image`

```elixir
def upload_static_image(conn, name) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 76: `def bulk`

```elixir
def bulk(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 86: `def bulk_status`

```elixir
def bulk_status(conn, id) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 93: `def create`

```elixir
def create(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 103: `def update`

```elixir
def update(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 113: `def delete`

```elixir
def delete(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 123: `def start`

```elixir
def start(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 130: `def stop`

```elixir
def stop(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 137: `def restart`

```elixir
def restart(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 144: `def rotate_push_token`

```elixir
def rotate_push_token(conn, name) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 151: `def enable`

```elixir
def enable(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 158: `def disable`

```elixir
def disable(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 165: `defp read_json_object`

```elixir
defp read_json_object(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 177: `defp read_optional_json_object`

```elixir
defp read_optional_json_object(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 192: `defp stream_catalog_rebuild_opts`

```elixir
defp stream_catalog_rebuild_opts(params) when is_map(params) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `params` - HTTP request params или route params.

### line 208: `defp stream_catalog_rebuild_opts`

```elixir
defp stream_catalog_rebuild_opts(_params), do: []
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `_params` - HTTP request params или route params.

### line 210: `defp stream_catalog_rebuild_concurrency`

```elixir
defp stream_catalog_rebuild_concurrency(params) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `params` - HTTP request params или route params.

### line 216: `defp stream_catalog_rebuild_mode`

```elixir
defp stream_catalog_rebuild_mode(params) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `params` - HTTP request params или route params.

### line 227: `defp stream_catalog_rebuild_mode_from_files_flag`

```elixir
defp stream_catalog_rebuild_mode_from_files_flag(params) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `params` - HTTP request params или route params.

### line 235: `defp normalize_stream_catalog_rebuild_mode`

```elixir
defp normalize_stream_catalog_rebuild_mode(value) when is_binary(value) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 254: `defp normalize_stream_catalog_rebuild_mode`

```elixir
defp normalize_stream_catalog_rebuild_mode(_value), do: nil
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 256: `defp parse_int`

```elixir
defp parse_int(value) when is_integer(value), do: value
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 258: `defp parse_int`

```elixir
defp parse_int(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 265: `defp parse_int`

```elixir
defp parse_int(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 267: `defp parse_bool`

```elixir
defp parse_bool(value) when is_boolean(value), do: value
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 269: `defp parse_bool`

```elixir
defp parse_bool(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 283: `defp parse_bool`

```elixir
defp parse_bool(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 285: `defp read_body`

```elixir
defp read_body(conn, acc, max_bytes) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 310: `defp truthy_param`

```elixir
defp truthy_param?(value) when value in [true, "true", "1", "yes", "on"], do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 311: `defp truthy_param`

```elixir
defp truthy_param?(_value), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 313: `defp base_url`

```elixir
defp base_url(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 319: `defp host_with_port`

```elixir
defp host_with_port(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 326: `defp forwarded_header`

```elixir
defp forwarded_header(conn, name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 346: `defp send_error`

```elixir
defp send_error(conn, :not_found) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:not_found` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 350: `defp send_error`

```elixir
defp send_error(conn, :already_exists) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:already_exists` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 354: `defp send_error`

```elixir
defp send_error(conn, :name_mismatch) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:name_mismatch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 358: `defp send_error`

```elixir
defp send_error(conn, {:failover_identity_change_requires_confirmation, change}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:failover_identity_change_requires_confirmation, change}` - ключ или идентификатор session/job/cache записи.

### line 369: `defp send_error`

```elixir
defp send_error(conn, :edge_agent_offline) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:edge_agent_offline` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 373: `defp send_error`

```elixir
defp send_error(conn, :not_push_stream) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:not_push_stream` - имя камеры/stream или stream config.

### line 377: `defp send_error`

```elixir
defp send_error(conn, :push_token_rotation_not_supported) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:push_token_rotation_not_supported` - management/internal/playback token или его signed payload.

### line 381: `defp send_error`

```elixir
defp send_error(conn, :invalid_camera_name) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_camera_name` - имя камеры/stream или stream config.

### line 385: `defp send_error`

```elixir
defp send_error(conn, {:invalid_camera, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:invalid_camera, reason}` - имя камеры/stream или stream config.

### line 389: `defp send_error`

```elixir
defp send_error(conn, {:retention_days_exceeds_license_limit, retention_days, limit}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:retention_days_exceeds_license_limit, retention_days, limit}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 398: `defp send_error`

```elixir
defp send_error(conn, {:feature_disabled, feature}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:feature_disabled, feature}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 405: `defp send_error`

```elixir
defp send_error(conn, {:archive_purge_failed, report}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:archive_purge_failed, report}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 409: `defp send_error`

```elixir
defp send_error(conn, :invalid_json) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json` - ключ или идентификатор session/job/cache записи.

### line 413: `defp send_error`

```elixir
defp send_error(conn, :invalid_json_object) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json_object` - ключ или идентификатор session/job/cache записи.

### line 417: `defp send_error`

```elixir
defp send_error(conn, :timelapse_disabled) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:timelapse_disabled` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 421: `defp send_error`

```elixir
defp send_error(conn, :body_too_large) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:body_too_large` - временной диапазон playback/status запроса.

### line 425: `defp send_error`

```elixir
defp send_error(conn, :empty_static_image) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:empty_static_image` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 429: `defp send_error`

```elixir
defp send_error(conn, :invalid_static_image) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_static_image` - ключ или идентификатор session/job/cache записи.

### line 433: `defp send_error`

```elixir
defp send_error(conn, {:static_image_write_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:static_image_write_failed, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 440: `defp send_error`

```elixir
defp send_error(conn, :invalid_bulk_payload) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_bulk_payload` - HTTP/API payload или request body.

### line 444: `defp send_error`

```elixir
defp send_error(conn, :empty_bulk_selection) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:empty_bulk_selection` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 448: `defp send_error`

```elixir
defp send_error(conn, :invalid_bulk_action) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_bulk_action` - ключ или идентификатор session/job/cache записи.

### line 452: `defp send_error`

```elixir
defp send_error(conn, :bulk_job_not_found) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:bulk_job_not_found` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 456: `defp send_error`

```elixir
defp send_error(conn, {:bulk_job_start_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:bulk_job_start_failed, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 463: `defp send_error`

```elixir
defp send_error(conn, {:body_read_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:body_read_failed, reason}` - HTTP/API payload или request body.

### line 467: `defp send_error`

```elixir
defp send_error(conn, {:protected_ingest_producer_unsupported, locations}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:protected_ingest_producer_unsupported, locations}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 474: `defp send_error`

```elixir
defp send_error(conn, {:persist_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:persist_failed, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 481: `defp send_error`

```elixir
defp send_error(conn, reason) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 488: `defp list_opts`

```elixir
defp list_opts(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
