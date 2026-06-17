# `SesameDvr.Web.SystemController`

Management/system status, metrics, debug snapshots, update/hot patch endpoints.

- Исходник: `lib/sesame_dvr/web/system_controller.ex`
- Функций/клауза: 101

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Management/system status, metrics, debug snapshots, update/hot patch endpoints. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 29: `def show`

```elixir
def show(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 37: `def features`

```elixir
def features(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 48: `def version`

```elixir
def version(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 52: `def license`

```elixir
def license(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 56: `def renew_license`

```elixir
def renew_license(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 72: `def update_status`

```elixir
def update_status(conn) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 80: `def start_update`

```elixir
def start_update(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 94: `def hot_patch_status`

```elixir
def hot_patch_status(conn) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 98: `def start_hot_patch`

```elixir
def start_hot_patch(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 108: `defp do_start_update`

```elixir
defp do_start_update(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 131: `defp do_start_hot_patch`

```elixir
defp do_start_hot_patch(conn, params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `params` - HTTP request params или route params.

### line 153: `defp normalize_hot_patch_params`

```elixir
defp normalize_hot_patch_params(params) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `params` - HTTP request params или route params.

### line 161: `def rollback_update`

```elixir
def rollback_update(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 190: `def history`

```elixir
def history(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 211: `def stream_bitrate_history`

```elixir
def stream_bitrate_history(conn) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 225: `def archive_storage_map`

```elixir
def archive_storage_map(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 229: `def refresh_archive_storage_map`

```elixir
def refresh_archive_storage_map(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 233: `def runtime_tuning`

```elixir
def runtime_tuning(conn) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 237: `def update_runtime_tuning`

```elixir
def update_runtime_tuning(conn) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 250: `def reset_runtime_tuning`

```elixir
def reset_runtime_tuning(conn) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 255: `def persist_runtime_tuning_startup`

```elixir
def persist_runtime_tuning_startup(conn) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 265: `def orphan_archives`

```elixir
def orphan_archives(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 270: `def scan_orphan_archives`

```elixir
def scan_orphan_archives(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 275: `def delete_orphan_archives`

```elixir
def delete_orphan_archives(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 295: `def beam_profile`

```elixir
def beam_profile(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 310: `def ingest_profile`

```elixir
def ingest_profile(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 320: `def reconciliation_profile`

```elixir
def reconciliation_profile(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 334: `def segment_index_profile`

```elixir
def segment_index_profile(conn) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 356: `def debug_traces`

```elixir
def debug_traces(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 363: `def debug_trace_capture_next`

```elixir
def debug_trace_capture_next(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 395: `def debug_trace_manual`

```elixir
def debug_trace_manual(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 425: `def debug_trace_delete`

```elixir
def debug_trace_delete(conn, trace_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `trace_id` - ключ или идентификатор session/job/cache записи.

### line 438: `def debug_traces_clear`

```elixir
def debug_traces_clear(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 451: `def storage_volumes`

```elixir
def storage_volumes(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 456: `def storage_catalog_jobs`

```elixir
def storage_catalog_jobs(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 464: `def storage_catalog_job`

```elixir
def storage_catalog_job(conn, job_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `job_id` - ключ или идентификатор session/job/cache записи.

### line 477: `def storage_catalog_job_cancel`

```elixir
def storage_catalog_job_cancel(conn, job_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `job_id` - ключ или идентификатор session/job/cache записи.

### line 496: `def storage_catalog_job_concurrency`

```elixir
def storage_catalog_job_concurrency(conn, job_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `job_id` - ключ или идентификатор session/job/cache записи.

### line 530: `def audit_storage_volume`

```elixir
def audit_storage_volume(conn, volume_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.

### line 534: `def rebuild_storage_volume_catalog`

```elixir
def rebuild_storage_volume_catalog(conn, volume_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.

### line 548: `def enable_storage_volume`

```elixir
def enable_storage_volume(conn, volume_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.

### line 552: `def disable_storage_volume`

```elixir
def disable_storage_volume(conn, volume_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.

### line 556: `def storage_volume_writable_on`

```elixir
def storage_volume_writable_on(conn, volume_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.

### line 560: `def storage_volume_writable_off`

```elixir
def storage_volume_writable_off(conn, volume_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.

### line 564: `def drain_storage_volume`

```elixir
def drain_storage_volume(conn, volume_id) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.

### line 568: `defp send_runtime_tuning_error`

```elixir
defp send_runtime_tuning_error(conn, :invalid_runtime_tuning_payload) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_runtime_tuning_payload` - HTTP/API payload или request body.

### line 572: `defp send_runtime_tuning_error`

```elixir
defp send_runtime_tuning_error(conn, :empty_runtime_tuning_changes) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:empty_runtime_tuning_changes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 576: `defp send_runtime_tuning_error`

```elixir
defp send_runtime_tuning_error(conn, {:unknown_runtime_tuning_field, section, key}) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:unknown_runtime_tuning_field, section, key}` - ключ или идентификатор session/job/cache записи.

### line 584: `defp send_runtime_tuning_error`

```elixir
defp send_runtime_tuning_error(conn, {:invalid_runtime_tuning_value, section, key}) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:invalid_runtime_tuning_value, section, key}` - ключ или идентификатор session/job/cache записи.

### line 592: `defp send_runtime_tuning_error`

```elixir
defp send_runtime_tuning_error(conn, {:runtime_tuning_process_not_running, server}) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:runtime_tuning_process_not_running, server}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 599: `defp send_runtime_tuning_error`

```elixir
defp send_runtime_tuning_error(conn, {:read_startup_env_failed, path, reason}) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:read_startup_env_failed, path, reason}` - путь к static asset, segment, playlist или export файлу.

### line 607: `defp send_runtime_tuning_error`

```elixir
defp send_runtime_tuning_error(conn, {:write_startup_env_failed, path, reason}) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:write_startup_env_failed, path, reason}` - путь к static asset, segment, playlist или export файлу.

### line 615: `defp send_runtime_tuning_error`

```elixir
defp send_runtime_tuning_error(conn, reason) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 622: `defp with_debug_diagnostics`

```elixir
defp with_debug_diagnostics(conn, fun) when is_function(fun, 1) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 630: `defp send_debug_disabled`

```elixir
defp send_debug_disabled(conn) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 637: `defp parse_int`

```elixir
defp parse_int(value) when is_integer(value), do: value
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 639: `defp parse_int`

```elixir
defp parse_int(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 646: `defp parse_int`

```elixir
defp parse_int(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 648: `defp parse_float`

```elixir
defp parse_float(value) when is_float(value), do: value
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 649: `defp parse_float`

```elixir
defp parse_float(value) when is_integer(value), do: value / 1
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 651: `defp parse_float`

```elixir
defp parse_float(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 658: `defp parse_float`

```elixir
defp parse_float(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 660: `defp parse_bool`

```elixir
defp parse_bool(value) when is_boolean(value), do: value
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 662: `defp parse_bool`

```elixir
defp parse_bool(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 670: `defp parse_bool`

```elixir
defp parse_bool(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 672: `defp parse_csv`

```elixir
defp parse_csv(nil), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 673: `defp parse_csv`

```elixir
defp parse_csv(""), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 675: `defp parse_csv`

```elixir
defp parse_csv(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 682: `defp parse_csv`

```elixir
defp parse_csv(_value), do: nil
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 684: `defp read_optional_json_body`

```elixir
defp read_optional_json_body(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 699: `defp read_json_body`

```elixir
defp read_json_body(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 709: `defp read_body_chunks`

```elixir
defp read_body_chunks(conn, acc) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 728: `defp rebuild_storage_volume_catalog_opts`

```elixir
defp rebuild_storage_volume_catalog_opts(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 734: `defp storage_volume_catalog_rebuild_mode`

```elixir
defp storage_volume_catalog_rebuild_mode(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 755: `defp storage_volume_catalog_rebuild_opts`

```elixir
defp storage_volume_catalog_rebuild_opts("files") do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `"files"` - путь к static asset, segment, playlist или export файлу.

### line 766: `defp storage_volume_catalog_rebuild_opts`

```elixir
defp storage_volume_catalog_rebuild_opts("hour-indexes") do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `"hour-indexes"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 779: `defp storage_volume_catalog_rebuild_opts`

```elixir
defp storage_volume_catalog_rebuild_opts(_mode) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 788: `defp storage_volume_catalog_action`

```elixir
defp storage_volume_catalog_action(conn, volume_id, opts) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.
- `opts` - keyword/options map с web/API/playback flags.

### line 807: `defp storage_volume_config_action`

```elixir
defp storage_volume_config_action(conn, volume_id, field, value) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.
- `field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 853: `defp storage_volume_config_action_name`

```elixir
defp storage_volume_config_action_name(:enabled, true), do: "enable"
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `:enabled` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 854: `defp storage_volume_config_action_name`

```elixir
defp storage_volume_config_action_name(:enabled, false), do: "disable"
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `:enabled` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 855: `defp storage_volume_config_action_name`

```elixir
defp storage_volume_config_action_name(:writable, true), do: "writable_on"
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `:writable` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 856: `defp storage_volume_config_action_name`

```elixir
defp storage_volume_config_action_name(:writable, false), do: "writable_off"
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `:writable` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 858: `defp storage_volume_disable_action`

```elixir
defp storage_volume_disable_action(conn, volume_id) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.

### line 898: `defp storage_volume_drain_action`

```elixir
defp storage_volume_drain_action(conn, volume_id) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `volume_id` - ключ или идентификатор session/job/cache записи.

### line 941: `defp snapshot_opts`

```elixir
defp snapshot_opts(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 991: `defp update_status_opts`

```elixir
defp update_status_opts(params) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `params` - HTTP request params или route params.

### line 998: `defp hot_patch_mode`

```elixir
defp hot_patch_mode?(params) when is_map(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(params)` - HTTP request params или route params.

### line 1006: `defp include_os_processes`

```elixir
defp include_os_processes?(params, debug?) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(params, debug?) do` - HTTP request params или route params.

### line 1022: `defp ingest_profile_opts`

```elixir
defp ingest_profile_opts(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 1033: `defp ingest_profile_cpu_mode`

```elixir
defp ingest_profile_cpu_mode(params) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.

### line 1060: `defp ingest_profile_include_streams`

```elixir
defp ingest_profile_include_streams(params) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `params` - HTTP request params или route params.

### line 1071: `defp storage_opts`

```elixir
defp storage_opts(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 1081: `defp truthy`

```elixir
defp truthy?(true), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(true)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1083: `defp truthy`

```elixir
defp truthy?(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1092: `defp truthy`

```elixir
defp truthy?(_value), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1094: `defp falsey`

```elixir
defp falsey?(false), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(false)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1096: `defp falsey`

```elixir
defp falsey?(value) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1105: `defp falsey`

```elixir
defp falsey?(_value), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1107: `defp normalized_param`

```elixir
defp normalized_param(value) when is_binary(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1113: `defp normalized_param`

```elixir
defp normalized_param(value), do: value
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
