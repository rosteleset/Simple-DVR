# `SesameDvr.Web.AgentController`

API edge agents: auth, sync, camera publish, logs.

- Исходник: `lib/sesame_dvr/web/agent_controller.ex`
- Функций/клауза: 101

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

API edge agents: auth, sync, camera publish, logs. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 12: `def index`

```elixir
def index(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 20: `def show`

```elixir
def show(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 30: `def create`

```elixir
def create(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 42: `def update`

```elixir
def update(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 54: `def delete`

```elixir
def delete(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 64: `def set_enrollment_password`

```elixir
def set_enrollment_password(conn, id) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 76: `def revoke`

```elixir
def revoke(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 86: `def rotate_secret`

```elixir
def rotate_secret(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 96: `def cameras`

```elixir
def cameras(conn, id) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 106: `def snapshot`

```elixir
def snapshot(conn, id, camera_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.
- `camera_id` - имя камеры/stream или stream config.

### line 139: `def camera_onvif_events`

```elixir
def camera_onvif_events(conn, id, camera_id) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.
- `camera_id` - имя камеры/stream или stream config.

### line 151: `def replace_cameras`

```elixir
def replace_cameras(conn, id) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 165: `def update_remote_config`

```elixir
def update_remote_config(conn, id) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 181: `def update_camera_config`

```elixir
def update_camera_config(conn, id, camera_id) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.
- `camera_id` - имя камеры/stream или stream config.

### line 203: `def delete_camera_config`

```elixir
def delete_camera_config(conn, id, camera_id) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.
- `camera_id` - имя камеры/stream или stream config.

### line 223: `def onvif_events_batch`

```elixir
def onvif_events_batch(conn, id) do
```

**Роль.** обслуживает ONVIF management/runtime endpoint.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 238: `def scan_cameras`

```elixir
def scan_cameras(conn, id) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 250: `def diagnostics`

```elixir
def diagnostics(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 263: `def logs`

```elixir
def logs(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 273: `def commands`

```elixir
def commands(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 283: `def command`

```elixir
def command(conn, id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `id` - ключ или идентификатор session/job/cache записи.

### line 298: `def enroll`

```elixir
def enroll(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 310: `def connect`

```elixir
def connect(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 336: `defp authorize`

```elixir
defp authorize(conn), do: ControllerHelpers.authorize_license(conn, EdgeAgents.license_features())
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 339: `defp enroll_agent`

```elixir
defp enroll_agent(conn, body) when is_map(body) do
```

**Роль.** обслуживает edge-agent API/socket workflow.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `body` - HTTP/API payload или request body.

### line 353: `defp authenticate_agent`

```elixir
defp authenticate_agent(conn, scope, agent_id, secret) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `scope` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `agent_id` - ключ или идентификатор session/job/cache записи.
- `secret` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 367: `defp auth_rate_key`

```elixir
defp auth_rate_key(conn, scope, agent_id) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `scope` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `agent_id` - ключ или идентификатор session/job/cache записи.

### line 373: `defp normalize_rate_key_part`

```elixir
defp normalize_rate_key_part(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 378: `defp normalize_rate_key_part`

```elixir
defp normalize_rate_key_part(_value), do: "-"
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 380: `defp auth_failure_reason`

```elixir
defp auth_failure_reason?(reason), do:
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 391: `defp command_opts`

```elixir
defp command_opts(conn, body) when is_map(body) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `body` - HTTP/API payload или request body.

### line 399: `defp awaited_command_opts`

```elixir
defp awaited_command_opts(conn, body) when is_map(body) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `body` - HTTP/API payload или request body.

### line 403: `defp required_reason`

```elixir
defp required_reason(body) when is_map(body) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 413: `defp remote_config_payload`

```elixir
defp remote_config_payload(body) when is_map(body) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 433: `defp camera_config_payload`

```elixir
defp camera_config_payload(body, camera_id) when is_map(body) and is_binary(camera_id) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `body` - HTTP/API payload или request body.
- `camera_id` - имя камеры/stream или stream config.

### line 456: `defp require_delete_confirmation`

```elixir
defp require_delete_confirmation(body, camera_id) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `body` - HTTP/API payload или request body.
- `camera_id` - имя камеры/stream или stream config.

### line 465: `defp snapshot_timeout_ms`

```elixir
defp snapshot_timeout_ms(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 476: `defp truthy_param`

```elixir
defp truthy_param?(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 481: `defp truthy_param`

```elixir
defp truthy_param?(true), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(true)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 482: `defp truthy_param`

```elixir
defp truthy_param?(_value), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 484: `defp integer_param`

```elixir
defp integer_param(value) when is_integer(value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 486: `defp integer_param`

```elixir
defp integer_param(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 493: `defp integer_param`

```elixir
defp integer_param(_value), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 495: `defp normalized_string`

```elixir
defp normalized_string(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 500: `defp normalized_string`

```elixir
defp normalized_string(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 502: `defp snapshot_idempotency_key`

```elixir
defp snapshot_idempotency_key(_agent_id, _camera_id, true), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_agent_id` - ключ или идентификатор session/job/cache записи.
- `_camera_id` - имя камеры/stream или stream config.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 504: `defp snapshot_idempotency_key`

```elixir
defp snapshot_idempotency_key(agent_id, camera_id, false) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `agent_id` - ключ или идентификатор session/job/cache записи.
- `camera_id` - имя камеры/stream или stream config.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 509: `defp snapshot_result`

```elixir
defp snapshot_result(command) when is_map(command) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 530: `defp snapshot_result`

```elixir
defp snapshot_result(_command), do: {:error, :invalid_agent_snapshot}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 532: `defp snapshot_content_type`

```elixir
defp snapshot_content_type(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 544: `defp snapshot_content_type`

```elixir
defp snapshot_content_type(_value), do: "image/jpeg"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 546: `defp map_get`

```elixir
defp map_get(map, key) when is_map(map) and is_atom(key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.

### line 550: `defp read_json_object`

```elixir
defp read_json_object(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 562: `defp read_optional_json_object`

```elixir
defp read_optional_json_object(%{method: "GET"} = conn), do: {:ok, %{}, conn}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 564: `defp read_optional_json_object`

```elixir
defp read_optional_json_object(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 572: `defp read_body`

```elixir
defp read_body(conn, acc) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 597: `defp decode_json_object`

```elixir
defp decode_json_object(body, conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `body` - HTTP/API payload или request body.
- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 607: `defp base_url`

```elixir
defp base_url(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 613: `defp host_with_port`

```elixir
defp host_with_port(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 620: `defp forwarded_header`

```elixir
defp forwarded_header(conn, name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 640: `defp first_header`

```elixir
defp first_header(conn, name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 654: `defp bearer_token`

```elixir
defp bearer_token(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 664: `defp require_websocket_request`

```elixir
defp require_websocket_request(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 686: `defp header_contains`

```elixir
defp header_contains?(conn, name, expected) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(conn, name, expected) do` - Plug.Conn request/response, который читает или изменяет controller.

### line 699: `defp remote_address`

```elixir
defp remote_address(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 705: `defp format_remote_ip`

```elixir
defp format_remote_ip(nil), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 707: `defp format_remote_ip`

```elixir
defp format_remote_ip(remote_ip) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `remote_ip` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 715: `defp send_license_error`

```elixir
defp send_license_error(conn, status, message) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `status` - status/metrics данные для API или Dashboard.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 719: `defp send_error`

```elixir
defp send_error(conn, :not_found), do: ControllerHelpers.send_json(conn, 404, %{error: "agent_not_found"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:not_found` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 722: `defp send_error`

```elixir
defp send_error(conn, :already_exists), do: ControllerHelpers.send_json(conn, 409, %{error: "agent_already_exists"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:already_exists` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 725: `defp send_error`

```elixir
defp send_error(conn, :unauthorized), do: ControllerHelpers.send_json(conn, 401, %{error: "agent_unauthorized"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:unauthorized` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 728: `defp send_error`

```elixir
defp send_error(conn, {:rate_limited, retry_after_seconds}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:rate_limited, retry_after_seconds}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 737: `defp send_error`

```elixir
defp send_error(conn, :disabled), do: ControllerHelpers.send_json(conn, 403, %{error: "agent_disabled"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:disabled` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 740: `defp send_error`

```elixir
defp send_error(conn, {:capability_disabled, capability}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:capability_disabled, capability}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 747: `defp send_error`

```elixir
defp send_error(conn, :missing_agent), do: ControllerHelpers.send_json(conn, 422, %{error: "agent_required"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:missing_agent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 750: `defp send_error`

```elixir
defp send_error(conn, :enrollment_password_required), do: ControllerHelpers.send_json(conn, 403, %{error: "agent_enrollment_password_required"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:enrollment_password_required` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 753: `defp send_error`

```elixir
defp send_error(conn, :agent_not_enrolled), do: ControllerHelpers.send_json(conn, 409, %{error: "agent_not_enrolled"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:agent_not_enrolled` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 756: `defp send_error`

```elixir
defp send_error(conn, :offline), do: ControllerHelpers.send_json(conn, 503, %{error: "agent_offline"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:offline` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 759: `defp send_error`

```elixir
defp send_error(conn, :agent_command_timeout), do: ControllerHelpers.send_json(conn, 504, %{error: "agent_command_timeout"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:agent_command_timeout` - таймаут ожидания ответа в миллисекундах.

### line 762: `defp send_error`

```elixir
defp send_error(conn, :invalid_agent_snapshot), do: ControllerHelpers.send_json(conn, 502, %{error: "invalid_agent_snapshot"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_agent_snapshot` - ключ или идентификатор session/job/cache записи.

### line 765: `defp send_error`

```elixir
defp send_error(conn, {:agent_command_failed, command}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:agent_command_failed, command}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 772: `defp send_error`

```elixir
defp send_error(conn, :invalid_json), do: ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json` - ключ или идентификатор session/job/cache записи.

### line 775: `defp send_error`

```elixir
defp send_error(conn, :invalid_json_object), do: ControllerHelpers.send_json(conn, 400, %{error: "json_object_required"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json_object` - ключ или идентификатор session/job/cache записи.

### line 778: `defp send_error`

```elixir
defp send_error(conn, :body_too_large), do: ControllerHelpers.send_json(conn, 413, %{error: "body_too_large"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:body_too_large` - временной диапазон playback/status запроса.

### line 781: `defp send_error`

```elixir
defp send_error(conn, :invalid_password), do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_password"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_password` - ключ или идентификатор session/job/cache записи.

### line 784: `defp send_error`

```elixir
defp send_error(conn, :invalid_agent_cameras), do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_cameras"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_agent_cameras` - имя камеры/stream или stream config.

### line 787: `defp send_error`

```elixir
defp send_error(conn, :invalid_agent_camera_config), do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_camera_config"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_agent_camera_config` - имя камеры/stream или stream config.

### line 790: `defp send_error`

```elixir
defp send_error(conn, :invalid_agent_remote_config), do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_remote_config"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_agent_remote_config` - config snapshot или settings payload из API.

### line 793: `defp send_error`

```elixir
defp send_error(conn, :agent_config_reason_required), do: ControllerHelpers.send_json(conn, 422, %{error: "agent_config_reason_required"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:agent_config_reason_required` - config snapshot или settings payload из API.

### line 796: `defp send_error`

```elixir
defp send_error(conn, :agent_config_delete_confirmation_required), do:
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:agent_config_delete_confirmation_required` - config snapshot или settings payload из API.

### line 802: `defp send_error`

```elixir
defp send_error(conn, :invalid_agent_command), do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_command"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_agent_command` - ключ или идентификатор session/job/cache записи.

### line 805: `defp send_error`

```elixir
defp send_error(conn, :invalid_agent_onvif_events), do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_onvif_events"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_agent_onvif_events` - ключ или идентификатор session/job/cache записи.

### line 808: `defp send_error`

```elixir
defp send_error(conn, :agent_onvif_batch_too_large), do: ControllerHelpers.send_json(conn, 413, %{error: "agent_onvif_batch_too_large"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:agent_onvif_batch_too_large` - временной диапазон playback/status запроса.

### line 811: `defp send_error`

```elixir
defp send_error(conn, :websocket_required), do: ControllerHelpers.send_json(conn, 426, %{error: "websocket_upgrade_required"})
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:websocket_required` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 814: `defp send_error`

```elixir
defp send_error(conn, {:invalid_agent_onvif_event, index, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:invalid_agent_onvif_event, index, reason}` - ключ или идентификатор session/job/cache записи.

### line 822: `defp send_error`

```elixir
defp send_error(conn, {:invalid_agent, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:invalid_agent, reason}` - ключ или идентификатор session/job/cache записи.

### line 826: `defp send_error`

```elixir
defp send_error(conn, {:invalid_agent_camera, index, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:invalid_agent_camera, index, reason}` - имя камеры/stream или stream config.

### line 834: `defp send_error`

```elixir
defp send_error(conn, {:unknown_agent_fields, fields}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:unknown_agent_fields, fields}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 838: `defp send_error`

```elixir
defp send_error(conn, {:persist_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:persist_failed, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 845: `defp send_error`

```elixir
defp send_error(conn, {:body_read_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:body_read_failed, reason}` - HTTP/API payload или request body.

### line 849: `defp send_error`

```elixir
defp send_error(conn, reason) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
