# `SesameDvr.Web.FailoverController`

Management API failover/repair/placement/backup cleanup.

- Исходник: `lib/sesame_dvr/web/failover_controller.ex`
- Функций/клауза: 49

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Management API failover/repair/placement/backup cleanup. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 24: `def health`

```elixir
def health(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 42: `def repair_ack`

```elixir
def repair_ack(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 81: `def backup_start`

```elixir
def backup_start(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 85: `def backup_stop`

```elixir
def backup_stop(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 89: `def repair_run`

```elixir
def repair_run(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 93: `def cleanup_run`

```elixir
def cleanup_run(conn, camera_name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.

### line 97: `def local_resources`

```elixir
def local_resources(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 110: `def placement_plan`

```elixir
def placement_plan(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 139: `def placement_apply`

```elixir
def placement_apply(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 169: `def segments`

```elixir
def segments(conn, camera_name, params) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 214: `defp fetch_camera`

```elixir
defp fetch_camera(camera_name) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.

### line 221: `defp fetch_config_camera`

```elixir
defp fetch_config_camera(camera_name) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.

### line 228: `defp authorize_health`

```elixir
defp authorize_health(conn, camera) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera` - имя камеры/stream или stream config.

### line 241: `defp maybe_log_repair_segments_requested`

```elixir
defp maybe_log_repair_segments_requested(_camera_name, _from_unix, _to_unix, []), do: :ok
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_camera_name` - имя камеры/stream или stream config.
- `_from_unix` - временной диапазон playback/status запроса.
- `_to_unix` - временной диапазон playback/status запроса.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `defp maybe_log_repair_segments_requested`

```elixir
defp maybe_log_repair_segments_requested(camera_name, from_unix, to_unix, entries) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `from_unix` - временной диапазон playback/status запроса.
- `to_unix` - временной диапазон playback/status запроса.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 263: `defp log_repair_ack`

```elixir
defp log_repair_ack(camera_name, payload) when is_map(payload) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `payload` - HTTP/API payload или request body.

### line 288: `defp log_repair_ack`

```elixir
defp log_repair_ack(_camera_name, _payload), do: :ok
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_camera_name` - имя камеры/stream или stream config.
- `_payload` - HTTP/API payload или request body.

### line 290: `defp recent_stream_event`

```elixir
defp recent_stream_event?(camera_name, event_name, window_sec) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `?(camera_name, event_name, window_sec) do` - имя камеры/stream или stream config.

### line 303: `defp entry_unix`

```elixir
defp entry_unix(entry) when is_map(entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 312: `defp entry_unix`

```elixir
defp entry_unix(_entry), do: 0
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 314: `defp manual_operation`

```elixir
defp manual_operation(conn, camera_name, operation) when is_function(operation, 0) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `camera_name` - имя камеры/stream или stream config.
- `operation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 349: `defp run_manual_operation`

```elixir
defp run_manual_operation(operation) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `operation` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 361: `defp read_body`

```elixir
defp read_body(conn, acc) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 386: `defp empty_body_to_json`

```elixir
defp empty_body_to_json(""), do: "{}"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 387: `defp empty_body_to_json`

```elixir
defp empty_body_to_json(body), do: body
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 389: `defp parse_range`

```elixir
defp parse_range(params) when is_map(params) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `params` - HTTP request params или route params.

### line 398: `defp parse_time_param`

```elixir
defp parse_time_param(value) when is_integer(value) and value >= 0, do: {:ok, value}
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 400: `defp parse_time_param`

```elixir
defp parse_time_param(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 407: `defp parse_time_param`

```elixir
defp parse_time_param(_value), do: {:error, :bad_range}
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 409: `defp segment_entry`

```elixir
defp segment_entry(config, camera_name, entry) when is_map(entry) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 438: `defp segment_entry`

```elixir
defp segment_entry(_config, _camera_name, _entry), do: nil
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 440: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix_ms: unix_ms}, _relative) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 442: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix: unix}, _relative) when is_integer(unix), do: unix * 1_000
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 444: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(_entry, relative) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 451: `defp entry_full_path`

```elixir
defp entry_full_path(_config, _camera_name, %{full_path: full_path})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 456: `defp entry_full_path`

```elixir
defp entry_full_path(config, camera_name, %{volume_id: volume_id, relative: relative})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 464: `defp entry_full_path`

```elixir
defp entry_full_path(config, camera_name, %{relative: relative}) when is_binary(relative) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 470: `defp entry_full_path`

```elixir
defp entry_full_path(_config, _camera_name, _entry), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_camera_name` - имя камеры/stream или stream config.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 472: `defp media_url`

```elixir
defp media_url(config, camera_name, entry, relative) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `camera_name` - имя камеры/stream или stream config.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 487: `defp hls_media_relative`

```elixir
defp hls_media_relative(relative) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 495: `defp legacy_media_url`

```elixir
defp legacy_media_url(camera_name, relative), do: "/dvr/#{camera_name}/#{relative}"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 497: `defp numeric_or_nil`

```elixir
defp numeric_or_nil(value) when is_number(value), do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 498: `defp numeric_or_nil`

```elixir
defp numeric_or_nil(_value), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 500: `defp drop_nil_values`

```elixir
defp drop_nil_values(map) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 506: `defp send_license_error`

```elixir
defp send_license_error(conn, {:feature_disabled, feature}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:feature_disabled, feature}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 513: `defp send_license_error`

```elixir
defp send_license_error(conn, reason) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 520: `defp license_error`

```elixir
defp license_error?({:feature_disabled, _feature}), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?({:feature_disabled, _feature})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 521: `defp license_error`

```elixir
defp license_error?(reason) when reason in ["missing_license", "license_invalid"], do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 522: `defp license_error`

```elixir
defp license_error?(_reason), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
