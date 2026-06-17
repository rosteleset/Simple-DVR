# `SesameDvr.Streams`

Высокоуровневый API управления streams: add/update/delete/start/stop/bulk и validation.

- Исходник: `lib/sesame_dvr/streams.ex`
- Функций/клауза: 242

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Высокоуровневый API управления streams: add/update/delete/start/stop/bulk и validation. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в streams/bulk pipeline.

## Функции

### line 168: `def list`

```elixir
def list(opts \\ []) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 177: `def clear_list_cache`

```elixir
def clear_list_cache do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- Нет явных параметров.

### line 184: `defp build_list`

```elixir
defp build_list(config) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.

### line 207: `defp cached_list`

```elixir
defp cached_list(config, ttl_ms) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 222: `defp list_cache_ttl_ms`

```elixir
defp list_cache_ttl_ms(opts) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 232: `defp list_config_cache_key`

```elixir
defp list_config_cache_key(%Config{} = config) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.

### line 236: `defp list_cache_get`

```elixir
defp list_cache_get(key) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `key` - ключ или идентификатор stream/job/history записи.

### line 249: `defp list_cache_put`

```elixir
defp list_cache_put(key, value) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `key` - ключ или идентификатор stream/job/history записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 258: `defp ensure_list_cache_table`

```elixir
defp ensure_list_cache_table do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- Нет явных параметров.

### line 277: `def fetch`

```elixir
def fetch(name) when is_binary(name) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 301: `def logs`

```elixir
def logs(name, limit \\ 300) when is_binary(name) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 308: `def ffprobe`

```elixir
def ffprobe(name) when is_binary(name) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 315: `def refresh_ffprobe`

```elixir
def refresh_ffprobe(name) when is_binary(name) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 331: `def rebuild_catalog`

```elixir
def rebuild_catalog(name, opts \\ []) when is_binary(name) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 343: `def rebuild_timelapse_manifest`

```elixir
def rebuild_timelapse_manifest(name, opts \\ []) when is_binary(name) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 363: `defp stream_catalog_rebuild_opts`

```elixir
defp stream_catalog_rebuild_opts(opts) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 370: `defp stream_catalog_rebuild_mode_opts`

```elixir
defp stream_catalog_rebuild_mode_opts("hour-indexes") do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `"hour-indexes"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 383: `defp stream_catalog_rebuild_mode_opts`

```elixir
defp stream_catalog_rebuild_mode_opts("files") do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `"files"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 393: `defp stream_catalog_rebuild_mode_opts`

```elixir
defp stream_catalog_rebuild_mode_opts(_mode) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 401: `defp maybe_put_catalog_camera_concurrency`

```elixir
defp maybe_put_catalog_camera_concurrency(base_opts, opts) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `base_opts` - keyword/options map с stream/bulk/runtime flags.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 411: `def store_static_image`

```elixir
def store_static_image(name, body) when is_binary(name) and is_binary(body) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 426: `def bulk`

```elixir
def bulk(payload, opts \\ [])
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 428: `def bulk`

```elixir
def bulk(%{"action" => action, "names" => names} = payload, opts)
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 457: `def bulk`

```elixir
def bulk(_payload, _opts), do: {:error, :invalid_bulk_payload}
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `_payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с stream/bulk/runtime flags.

### line 459: `def bulk_job`

```elixir
def bulk_job(id) when is_binary(id), do: BulkJobStore.get(id)
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `id` - ключ или идентификатор stream/job/history записи.

### line 461: `def add`

```elixir
def add(raw_camera, opts \\ []) when is_map(raw_camera) and is_list(opts) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `raw_camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 482: `def modify`

```elixir
def modify(name, raw_patch, opts \\ [])
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `raw_patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 514: `def delete`

```elixir
def delete(name, opts \\ []) when is_binary(name) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 543: `defp maybe_purge_archive`

```elixir
defp maybe_purge_archive(_config, _camera_name, false) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_config` - stream configuration или API attrs payload.
- `_camera_name` - stream/camera name, config или runtime record.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 547: `defp maybe_purge_archive`

```elixir
defp maybe_purge_archive(config, camera_name, true) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `camera_name` - stream/camera name, config или runtime record.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 620: `defp archive_purge_paths`

```elixir
defp archive_purge_paths(config, camera_name) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `camera_name` - stream/camera name, config или runtime record.

### line 659: `defp queue_archive_path`

```elixir
defp queue_archive_path({root, path}) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `{root, path}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 672: `defp archive_purge_task`

```elixir
defp archive_purge_task(%{status: "queued", path: path}) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 676: `defp archive_purge_task`

```elixir
defp archive_purge_task(_result), do: []
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_result` - результат bulk/stream операции или ошибка validation.

### line 678: `defp purge_status`

```elixir
defp purge_status([]), do: "skipped"
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 679: `defp purge_status`

```elixir
defp purge_status(_tasks), do: "queued"
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `_tasks` - bulk job/task или его идентификатор.

### line 681: `defp safe_child_path`

```elixir
defp safe_child_path?(root, path) when is_binary(root) and is_binary(path) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(root, path)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 685: `defp purge_archive_catalogs`

```elixir
defp purge_archive_catalogs(config, camera_name) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `camera_name` - stream/camera name, config или runtime record.

### line 700: `def start`

```elixir
def start(name, opts \\ []) when is_binary(name) and is_list(opts) do
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 723: `def stop`

```elixir
def stop(name, opts \\ []) when is_binary(name) and is_list(opts) do
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 742: `def restart`

```elixir
def restart(name, opts \\ []) when is_binary(name) and is_list(opts) do
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 765: `def rotate_push_token`

```elixir
def rotate_push_token(name, opts \\ []) when is_binary(name) and is_list(opts) do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 800: `def enable`

```elixir
def enable(name, opts \\ []) when is_binary(name) and is_list(opts), do: set_enabled(name, true, opts)
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 803: `def disable`

```elixir
def disable(name, opts \\ []) when is_binary(name) and is_list(opts), do: set_enabled(name, false, opts)
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 806: `def stream_status`

```elixir
def stream_status(%Camera{} = camera) do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.

### line 822: `defp stream_status`

```elixir
defp stream_status( %Camera{} = camera, config, ffprobe_summaries, runtime_statuses, onvif_statuses, latest_entries, warning_statuses, active_writes ) do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `config` - stream configuration или API attrs payload.
- `ffprobe_summaries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `runtime_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `onvif_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `latest_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `warning_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_writes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 885: `defp stream_warning_statuses`

```elixir
defp stream_warning_statuses(cameras) when is_list(cameras) do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `cameras` - stream/camera name, config или runtime record.

### line 891: `defp warning_status`

```elixir
defp warning_status(camera_name, warning_statuses) when is_map(warning_statuses) do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `camera_name` - stream/camera name, config или runtime record.
- `warning_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 898: `defp warning_status`

```elixir
defp warning_status(_camera_name, _warning_statuses), do: inactive_warning_status()
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `_camera_name` - stream/camera name, config или runtime record.
- `_warning_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 900: `defp inactive_warning_status`

```elixir
defp inactive_warning_status do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- Нет явных параметров.

### line 904: `defp effective_ingest_producer`

```elixir
defp effective_ingest_producer(_config, %Camera{source_type: "push"}), do: "push"
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_config` - stream configuration или API attrs payload.
- `%Camera{}` - stream/camera name, config или runtime record.

### line 905: `defp effective_ingest_producer`

```elixir
defp effective_ingest_producer(config, camera), do: Producer.name(config, camera)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `camera` - stream/camera name, config или runtime record.

### line 907: `defp failover_status`

```elixir
defp failover_status(%Camera{name: name, failover: %Config.Camera.Failover{} = failover}) do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 940: `defp failover_status`

```elixir
defp failover_status(_camera), do: %{mode: "none"}
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `_camera` - stream/camera name, config или runtime record.

### line 942: `defp archive_enabled`

```elixir
defp archive_enabled?(%Camera{archive_enabled: false}), do: false
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(%Camera{archive_enabled: false})` - stream/camera name, config или runtime record.

### line 943: `defp archive_enabled`

```elixir
defp archive_enabled?(_camera), do: true
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(_camera)` - stream/camera name, config или runtime record.

### line 945: `defp push_status`

```elixir
defp push_status(nil), do: nil
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 947: `defp push_status`

```elixir
defp push_status(push) do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `push` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 963: `defp push_agent_status`

```elixir
defp push_agent_status(%{publisher_kind: "agent", agent_id: agent_id})
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 976: `defp push_agent_status`

```elixir
defp push_agent_status(_push), do: nil
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `_push` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 978: `defp push_agent_camera_status`

```elixir
defp push_agent_camera_status(%{ publisher_kind: "agent", agent_id: agent_id, agent_camera_id: agent_camera_id })
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1008: `defp push_agent_camera_status`

```elixir
defp push_agent_camera_status(_push), do: nil
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `_push` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1010: `defp drop_nil_values`

```elixir
defp drop_nil_values(map) when is_map(map) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1014: `defp onvif_event_source`

```elixir
defp onvif_event_source( %Camera{source_type: "push", push: %{publisher_kind: "agent"}}, _local_onvif_status, push )
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.
- `_local_onvif_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `push` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1064: `defp onvif_event_source`

```elixir
defp onvif_event_source(%Camera{}, "on", _push), do: %{source: "local", status: "on"}
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.
- `"on"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_push` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1066: `defp onvif_event_source`

```elixir
defp onvif_event_source(%Camera{}, "off", _push), do: %{source: "local", status: "disabled"}
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.
- `"off"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_push` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1069: `defp onvif_event_source`

```elixir
defp onvif_event_source(%Camera{}, "err", _push), do: %{source: "local", status: "offline"}
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.
- `"err"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_push` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1072: `defp onvif_event_source`

```elixir
defp onvif_event_source(%Camera{}, _status, _push), do: %{source: "none", status: "disabled"}
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_push` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1075: `defp agent_onvif_event_state`

```elixir
defp agent_onvif_event_state(%{} = status) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1088: `defp agent_onvif_event_state`

```elixir
defp agent_onvif_event_state(status), do: status
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1090: `defp onvif_statuses`

```elixir
defp onvif_statuses(config) do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `config` - stream configuration или API attrs payload.

### line 1103: `defp event_collectors_by_device_id_best_effort`

```elixir
defp event_collectors_by_device_id_best_effort do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- Нет явных параметров.

### line 1115: `defp event_collectors_by_device_id`

```elixir
defp event_collectors_by_device_id do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- Нет явных параметров.

### line 1134: `defp onvif_status`

```elixir
defp onvif_status(device, _collector) when device.events_enabled != true, do: "off"
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `device` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_collector` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1136: `defp onvif_status`

```elixir
defp onvif_status(_device, collector) when is_map(collector) do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `_device` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `collector` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1148: `defp onvif_status`

```elixir
defp onvif_status(_device, _collector), do: "err"
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `_device` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_collector` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1150: `defp merge_onvif_status`

```elixir
defp merge_onvif_status("on", _other), do: "on"
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `"on"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1151: `defp merge_onvif_status`

```elixir
defp merge_onvif_status(_existing, "on"), do: "on"
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `_existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"on"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1152: `defp merge_onvif_status`

```elixir
defp merge_onvif_status("err", _other), do: "err"
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `"err"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1153: `defp merge_onvif_status`

```elixir
defp merge_onvif_status(_existing, "err"), do: "err"
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `_existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"err"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1154: `defp merge_onvif_status`

```elixir
defp merge_onvif_status(existing, _other), do: existing
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1156: `defp archive_status`

```elixir
defp archive_status( %Camera{} = camera, runtime, config, ffprobe_summary, latest_entries, active_writes ) do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - stream configuration или API attrs payload.
- `ffprobe_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `latest_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_writes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1203: `defp archive_status_for_enabled_archive`

```elixir
defp archive_status_for_enabled_archive( runtime, config, ffprobe_summary, latest_entry, latest_unix, current_write ) do
```

**Роль.** возвращает status/statistics для API/UI.

**Параметры.**

- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - stream configuration или API attrs payload.
- `ffprobe_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `latest_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `latest_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `current_write` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1248: `defp indexed_archive_fresh`

```elixir
defp indexed_archive_fresh?(lag_seconds, stale_after_seconds)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(lag_seconds, stale_after_seconds)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1253: `defp indexed_archive_fresh`

```elixir
defp indexed_archive_fresh?(_lag_seconds, _stale_after_seconds), do: false
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(_lag_seconds, _stale_after_seconds)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1255: `defp recent_live_ingest_activity`

```elixir
defp recent_live_ingest_activity?(runtime, now_unix) when is_map(runtime) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(runtime, now_unix)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1264: `defp recent_live_ingest_activity`

```elixir
defp recent_live_ingest_activity?(_runtime, _now_unix), do: false
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(_runtime, _now_unix)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1266: `defp ingest_processed_packets`

```elixir
defp ingest_processed_packets?(stats) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(stats) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1270: `defp stat_int`

```elixir
defp stat_int(stats, key) when is_map(stats) and is_atom(key) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `stats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор stream/job/history записи.

### line 1278: `defp stat_int`

```elixir
defp stat_int(_stats, _key), do: 0
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_stats` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор stream/job/history записи.

### line 1280: `defp current_archive_write`

```elixir
defp current_archive_write(_config, camera, _runtime, active_writes)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_config` - stream configuration или API attrs payload.
- `camera` - stream/camera name, config или runtime record.
- `_runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `active_writes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1285: `defp current_archive_write`

```elixir
defp current_archive_write(config, camera, runtime, _active_writes) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `camera` - stream/camera name, config или runtime record.
- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_active_writes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1291: `defp active_archive_writes_by_camera`

```elixir
defp active_archive_writes_by_camera(%Config{} = config, runtime_statuses)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `runtime_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1306: `defp active_archive_writes_by_camera`

```elixir
defp active_archive_writes_by_camera(_config, _runtime_statuses), do: %{}
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_config` - stream configuration или API attrs payload.
- `_runtime_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1308: `defp archive_problem`

```elixir
defp archive_problem( true, _runtime, _latest_unix, _lag, _stale, _summary ) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_latest_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_lag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_stale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1319: `defp archive_problem`

```elixir
defp archive_problem(_writing, %{running: true}, nil, _lag, _stale, summary) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_writing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_lag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_stale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1324: `defp archive_problem`

```elixir
defp archive_problem( _writing, %{running: true}, _latest_unix, lag_seconds, stale_after_seconds, ffprobe_summary )
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_writing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_latest_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lag_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stale_after_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ffprobe_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1341: `defp archive_problem`

```elixir
defp archive_problem( _writing, _runtime, _latest_unix, _lag, _stale, _summary ) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_writing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_latest_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_lag` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_stale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1352: `defp source_archive_problem`

```elixir
defp source_archive_problem(%{status: "error"} = summary) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1361: `defp source_archive_problem`

```elixir
defp source_archive_problem(_summary), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1363: `defp source_error_message`

```elixir
defp source_error_message(%{error: error}) when is_binary(error) and error != "", do: error
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1364: `defp source_error_message`

```elixir
defp source_error_message(_summary), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1366: `defp message_suffix`

```elixir
defp message_suffix(nil), do: ""
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1367: `defp message_suffix`

```elixir
defp message_suffix(""), do: ""
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1368: `defp message_suffix`

```elixir
defp message_suffix(message), do: ": #{message}"
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1370: `defp problem_code`

```elixir
defp problem_code(%{code: code}), do: code
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1371: `defp problem_code`

```elixir
defp problem_code(_problem), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_problem` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1373: `defp problem_message`

```elixir
defp problem_message(%{message: message}), do: message
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1374: `defp problem_message`

```elixir
defp problem_message(_problem), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_problem` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1376: `defp latest_archive_entries`

```elixir
defp latest_archive_entries(%Config{} = config, cameras, opts \\ []) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `cameras` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1389: `defp catalog_latest_archive_entries`

```elixir
defp catalog_latest_archive_entries(%Config{storage: %Config.Storage{}} = config, cameras) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `cameras` - stream/camera name, config или runtime record.

### line 1426: `defp catalog_latest_archive_entries`

```elixir
defp catalog_latest_archive_entries(_config, _cameras), do: %{}
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_config` - stream configuration или API attrs payload.
- `_cameras` - stream/camera name, config или runtime record.

### line 1428: `defp storage_volume_available`

```elixir
defp storage_volume_available?(volume, online_ids) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(volume, online_ids) do` - ключ или идентификатор stream/job/history записи.

### line 1432: `defp online_volume_ids`

```elixir
defp online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1438: `defp online_volume_ids`

```elixir
defp online_volume_ids(_snapshot), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1440: `defp volume_latest_summary_entry`

```elixir
defp volume_latest_summary_entry(volume, summary) when is_map(summary) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1450: `defp volume_latest_summary_entry`

```elixir
defp volume_latest_summary_entry(_volume, _summary), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_volume` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1452: `defp metrics_latest_archive_entries`

```elixir
defp metrics_latest_archive_entries(cameras) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `cameras` - stream/camera name, config или runtime record.

### line 1463: `defp metrics_latest_archive_entry`

```elixir
defp metrics_latest_archive_entry(camera_name) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `camera_name` - stream/camera name, config или runtime record.

### line 1477: `defp maybe_merge_hot_latest_archive_entries`

```elixir
defp maybe_merge_hot_latest_archive_entries(entries, cameras, opts) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cameras` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1485: `defp merge_latest_archive_entries`

```elixir
defp merge_latest_archive_entries(left, right) when is_map(left) and is_map(right) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1491: `defp hot_latest_archive_entries`

```elixir
defp hot_latest_archive_entries(cameras) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `cameras` - stream/camera name, config или runtime record.

### line 1508: `defp latest_archive_entry`

```elixir
defp latest_archive_entry(%Config{storage: %Config.Storage{}} = config, camera_name) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `camera_name` - stream/camera name, config или runtime record.

### line 1520: `defp latest_archive_entry`

```elixir
defp latest_archive_entry(_config, camera_name) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_config` - stream configuration или API attrs payload.
- `camera_name` - stream/camera name, config или runtime record.

### line 1528: `defp hot_latest_archive_entry`

```elixir
defp hot_latest_archive_entry(camera_name, timeout_ms \\ 500) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `camera_name` - stream/camera name, config или runtime record.
- `timeout_ms` - таймаут ожидания ответа в миллисекундах.

### line 1536: `defp newer_latest_entry`

```elixir
defp newer_latest_entry(left, right) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1548: `defp normalize_latest_entry`

```elixir
defp normalize_latest_entry(%{} = entry), do: entry
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1549: `defp normalize_latest_entry`

```elixir
defp normalize_latest_entry(_entry), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1551: `defp latest_entry_sort_key`

```elixir
defp latest_entry_sort_key(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1552: `defp latest_entry_sort_key`

```elixir
defp latest_entry_sort_key(%{unix: unix}) when is_integer(unix), do: unix * 1_000
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1553: `defp latest_entry_sort_key`

```elixir
defp latest_entry_sort_key(_entry), do: -1
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1555: `defp latest_entry_unix`

```elixir
defp latest_entry_unix(%{unix: unix}) when is_integer(unix), do: unix
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1556: `defp latest_entry_unix`

```elixir
defp latest_entry_unix(_entry), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1558: `defp archive_stale_after_seconds`

```elixir
defp archive_stale_after_seconds(config, ffprobe_summary, latest_unix) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `ffprobe_summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `latest_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1579: `defp hevc`

```elixir
defp hevc?(%{videoCodec: codec}) when is_binary(codec) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(%{videoCodec: codec})` - ключ или идентификатор stream/job/history записи.

### line 1590: `defp hevc`

```elixir
defp hevc?(_summary), do: false
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(_summary)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1592: `defp segment_stale_after_seconds`

```elixir
defp segment_stale_after_seconds(segment_duration) when is_number(segment_duration) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1596: `defp segment_stale_after_seconds`

```elixir
defp segment_stale_after_seconds(_segment_duration), do: 60
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_segment_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1598: `defp set_enabled`

```elixir
defp set_enabled(name, enabled, opts) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `enabled` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1618: `defp temporarily_set_runtime`

```elixir
defp temporarily_set_runtime(%Camera{name: name}, override) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.
- `override` - ключ или идентификатор stream/job/history записи.

### line 1623: `defp start_stream_runtime`

```elixir
defp start_stream_runtime(camera, opts)
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1625: `defp start_stream_runtime`

```elixir
defp start_stream_runtime( %Camera{source_type: "push", push: %{publisher_kind: "agent"}} = camera, opts ) do
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1632: `defp start_stream_runtime`

```elixir
defp start_stream_runtime(%Camera{} = camera, _opts), do: Manager.start_runtime(camera)
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `_opts` - keyword/options map с stream/bulk/runtime flags.

### line 1634: `defp stop_stream_runtime`

```elixir
defp stop_stream_runtime(camera, opts)
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1636: `defp stop_stream_runtime`

```elixir
defp stop_stream_runtime( %Camera{source_type: "push", push: %{publisher_kind: "agent"}} = camera, opts ) do
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1645: `defp stop_stream_runtime`

```elixir
defp stop_stream_runtime(%Camera{} = camera, opts) do
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1653: `defp restart_stream_runtime`

```elixir
defp restart_stream_runtime(camera, opts)
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1655: `defp restart_stream_runtime`

```elixir
defp restart_stream_runtime( %Camera{source_type: "push", push: %{publisher_kind: "agent"}} = camera, opts ) do
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1665: `defp restart_stream_runtime`

```elixir
defp restart_stream_runtime(%Camera{} = camera, _opts) do
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `_opts` - keyword/options map с stream/bulk/runtime flags.

### line 1671: `defp start_agent_push_runtime`

```elixir
defp start_agent_push_runtime(camera, command, opts) do
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1684: `defp dispatch_agent_media_command`

```elixir
defp dispatch_agent_media_command(%Camera{push: push} = camera, command, opts) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1698: `defp clear_runtime_override`

```elixir
defp clear_runtime_override(name) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1703: `defp ingest_restart_required`

```elixir
defp ingest_restart_required?(%Camera{} = existing, %Camera{} = updated) do
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `?(%Camera{}` - stream/camera name, config или runtime record.

### line 1709: `defp ensure_added_runtime`

```elixir
defp ensure_added_runtime(%Camera{enabled: true} = camera, opts), do: start_stream_runtime(camera, opts)
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1712: `defp ensure_added_runtime`

```elixir
defp ensure_added_runtime(%Camera{} = camera, _opts), do: Manager.ensure_started(camera)
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `_opts` - keyword/options map с stream/bulk/runtime flags.

### line 1714: `defp apply_enabled_runtime`

```elixir
defp apply_enabled_runtime(%Camera{} = camera, true, opts), do: restart_stream_runtime(camera, opts)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1717: `defp apply_enabled_runtime`

```elixir
defp apply_enabled_runtime(%Camera{} = camera, false, opts), do: stop_stream_runtime(camera, opts)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1720: `defp validate_external_push_camera`

```elixir
defp validate_external_push_camera(%Camera{ source_type: "push", push: %{publisher_kind: "external"} }), do: LicenseGuard.require_any_feature(EdgeAgents.license_features())
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.

### line 1726: `defp validate_external_push_camera`

```elixir
defp validate_external_push_camera(%Camera{source_type: "push"}), do: {:error, :push_token_rotation_not_supported}
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.

### line 1729: `defp validate_external_push_camera`

```elixir
defp validate_external_push_camera(%Camera{}), do: {:error, :not_push_stream}
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.

### line 1731: `defp validate_source_license`

```elixir
defp validate_source_license(%Camera{} = camera) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.

### line 1737: `defp validate_failover_license`

```elixir
defp validate_failover_license(%Camera{failover: %Camera.Failover{mode: mode}})
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.

### line 1742: `defp validate_failover_license`

```elixir
defp validate_failover_license(%Camera{}), do: :ok
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.

### line 1744: `defp validate_source_feature_license`

```elixir
defp validate_source_feature_license(%Camera{source_type: "push"}) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.

### line 1748: `defp validate_source_feature_license`

```elixir
defp validate_source_feature_license(%Camera{}), do: :ok
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.

### line 1750: `defp maybe_restart_ingest`

```elixir
defp maybe_restart_ingest(%Camera{enabled: true} = camera, true, opts), do: restart_stream_runtime(camera, opts)
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1753: `defp maybe_restart_ingest`

```elixir
defp maybe_restart_ingest(%Camera{} = camera, true, opts), do: stop_stream_runtime(camera, opts)
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1754: `defp maybe_restart_ingest`

```elixir
defp maybe_restart_ingest(%Camera{}, false, _opts), do: :ok
```

**Роль.** управляет runtime состоянием stream.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с stream/bulk/runtime flags.

### line 1756: `defp failover_identity_change`

```elixir
defp failover_identity_change(%Camera{} = existing, %Camera{} = updated) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `updated` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1778: `defp failover_identity`

```elixir
defp failover_identity(%Camera{ failover: %Config.Camera.Failover{mode: mode, peer_url: peer_url} })
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.

### line 1802: `defp failover_identity`

```elixir
defp failover_identity(_camera), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_camera` - stream/camera name, config или runtime record.

### line 1804: `defp validate_failover_identity_change`

```elixir
defp validate_failover_identity_change(nil, _raw_patch), do: :ok
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_raw_patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1806: `defp validate_failover_identity_change`

```elixir
defp validate_failover_identity_change(change, raw_patch) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `change` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `raw_patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1814: `defp maybe_purge_old_failover_archive`

```elixir
defp maybe_purge_old_failover_archive(_config, _existing, nil, _raw_patch), do: {:ok, nil}
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_config` - stream configuration или API attrs payload.
- `_existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_raw_patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1817: `defp maybe_purge_old_failover_archive`

```elixir
defp maybe_purge_old_failover_archive(config, %Camera{} = existing, _change, raw_patch) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_change` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `raw_patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1830: `defp maybe_put_failover_identity_change`

```elixir
defp maybe_put_failover_identity_change(status, nil, _purge_result), do: status
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_purge_result` - результат bulk/stream операции или ошибка validation.

### line 1832: `defp maybe_put_failover_identity_change`

```elixir
defp maybe_put_failover_identity_change(status, change, purge_result) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `change` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `purge_result` - результат bulk/stream операции или ошибка validation.

### line 1841: `defp bulk_one`

```elixir
defp bulk_one(action, name, opts) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1858: `defp run_bulk_job`

```elixir
defp run_bulk_job(job_id, action, names, opts) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `job_id` - bulk job/task или его идентификатор.
- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1906: `defp run_bulk_action`

```elixir
defp run_bulk_action("start", name, opts), do: start(name, opts)
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `"start"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1907: `defp run_bulk_action`

```elixir
defp run_bulk_action("enable", name, opts), do: enable(name, opts)
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `"enable"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1908: `defp run_bulk_action`

```elixir
defp run_bulk_action("stop", name, opts), do: stop(name, opts)
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `"stop"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1909: `defp run_bulk_action`

```elixir
defp run_bulk_action("disable", name, opts), do: disable(name, opts)
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `"disable"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1910: `defp run_bulk_action`

```elixir
defp run_bulk_action("delete", name, _opts), do: delete(name)
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `"delete"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с stream/bulk/runtime flags.

### line 1911: `defp run_bulk_action`

```elixir
defp run_bulk_action("delete_purge", name, _opts), do: delete(name, purge_archive: true)
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `"delete_purge"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с stream/bulk/runtime flags.

### line 1913: `defp run_bulk_names`

```elixir
defp run_bulk_names(job_id, action, names, opts) when action in ["start", "stop"] do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `job_id` - bulk job/task или его идентификатор.
- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1934: `defp run_bulk_names`

```elixir
defp run_bulk_names(job_id, action, names, opts) when action in ["enable", "disable"] do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `job_id` - bulk job/task или его идентификатор.
- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1979: `defp run_bulk_names`

```elixir
defp run_bulk_names(job_id, action, names, opts) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `job_id` - bulk job/task или его идентификатор.
- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 1985: `defp bulk_one_runtime`

```elixir
defp bulk_one_runtime(action, name, opts) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 2002: `defp bulk_one_config_runtime`

```elixir
defp bulk_one_config_runtime(action, %Camera{} = camera, opts) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 2019: `defp run_bulk_runtime_action`

```elixir
defp run_bulk_runtime_action("start", name, opts) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `"start"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 2042: `defp run_bulk_runtime_action`

```elixir
defp run_bulk_runtime_action("stop", name, opts) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `"stop"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 2064: `defp run_bulk_config_runtime_action`

```elixir
defp run_bulk_config_runtime_action(action, %Camera{} = camera, opts)
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera` - stream/camera name, config или runtime record.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 2085: `defp bulk_runtime_result`

```elixir
defp bulk_runtime_result(%Camera{} = camera) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.

### line 2099: `defp bulk_runtime_concurrency`

```elixir
defp bulk_runtime_concurrency do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- Нет явных параметров.

### line 2107: `defp bulk_run_action`

```elixir
defp bulk_run_action("delete", payload) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `"delete"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2118: `defp bulk_run_action`

```elixir
defp bulk_run_action(action, _payload), do: action
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2120: `defp truthy_bulk_flag`

```elixir
defp truthy_bulk_flag(true), do: true
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2121: `defp truthy_bulk_flag`

```elixir
defp truthy_bulk_flag(value) when is_integer(value), do: value != 0
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2123: `defp truthy_bulk_flag`

```elixir
defp truthy_bulk_flag(value) when is_binary(value) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2127: `defp truthy_bulk_flag`

```elixir
defp truthy_bulk_flag(_value), do: false
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2129: `defp parse_int`

```elixir
defp parse_int(value) when is_integer(value), do: value
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2131: `defp parse_int`

```elixir
defp parse_int(value) when is_binary(value) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2138: `defp parse_int`

```elixir
defp parse_int(_value), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2140: `defp payload_flag`

```elixir
defp payload_flag?(payload, keys) when is_map(payload) and is_list(keys) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(payload, keys)` - ключ или идентификатор stream/job/history записи.

### line 2146: `defp payload_flag`

```elixir
defp payload_flag?(_payload, _keys), do: false
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `?(_payload, _keys)` - ключ или идентификатор stream/job/history записи.

### line 2148: `defp normalize_bulk_action`

```elixir
defp normalize_bulk_action(action) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2158: `defp normalize_bulk_names`

```elixir
defp normalize_bulk_names(names) do
```

**Роль.** создаёт, обновляет или читает bulk operation state.

**Параметры.**

- `names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2173: `defp error_code`

```elixir
defp error_code(:not_found), do: "stream_not_found"
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `:not_found` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2174: `defp error_code`

```elixir
defp error_code(:edge_agent_offline), do: "edge_agent_offline"
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `:edge_agent_offline` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2175: `defp error_code`

```elixir
defp error_code(:invalid_camera_name), do: "invalid_stream_name"
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `:invalid_camera_name` - stream/camera name, config или runtime record.

### line 2176: `defp error_code`

```elixir
defp error_code({:persist_failed, reason}), do: "config_persist_failed:#{inspect(reason)}"
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `{:persist_failed, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2177: `defp error_code`

```elixir
defp error_code(reason), do: inspect(reason)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2179: `defp fetch_camera_config`

```elixir
defp fetch_camera_config(name) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2186: `defp build_camera`

```elixir
defp build_camera(raw_camera) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `raw_camera` - stream/camera name, config или runtime record.

### line 2193: `defp merge_camera`

```elixir
defp merge_camera(%Camera{} = existing, raw_patch, name) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `existing` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `raw_patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2210: `defp preserve_existing_nested_fields`

```elixir
defp preserve_existing_nested_fields(existing_map, patch) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `existing_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2216: `defp preserve_existing_push_fields`

```elixir
defp preserve_existing_push_fields(existing_map, %{"push" => %{} = patch_push} = patch) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `existing_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `patch_push` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2223: `defp preserve_existing_push_fields`

```elixir
defp preserve_existing_push_fields(_existing_map, patch), do: patch
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_existing_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2225: `defp preserve_existing_failover_fields`

```elixir
defp preserve_existing_failover_fields( %{"failover" => %{} = patch_failover} = patch, existing_map ) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `patch_failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `existing_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2246: `defp preserve_existing_failover_fields`

```elixir
defp preserve_existing_failover_fields(patch, _existing_map), do: patch
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_existing_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2248: `defp merge_nested_failover_map`

```elixir
defp merge_nested_failover_map(merged, existing_failover, patch_failover, key) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `merged` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `existing_failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `patch_failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор stream/job/history записи.

### line 2264: `defp normalize_failover_patch_map`

```elixir
defp normalize_failover_patch_map(raw) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2272: `defp normalize_legacy_failover_repair_enabled`

```elixir
defp normalize_legacy_failover_repair_enabled(%{"repairEnabled" => value} = failover) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2284: `defp normalize_legacy_failover_repair_enabled`

```elixir
defp normalize_legacy_failover_repair_enabled(failover), do: failover
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2286: `defp normalize_nested_key_map`

```elixir
defp normalize_nested_key_map(raw, key, key_map) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор stream/job/history записи.
- `key_map` - ключ или идентификатор stream/job/history записи.

### line 2293: `defp normalize_key_map`

```elixir
defp normalize_key_map(raw, key_map) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key_map` - ключ или идентификатор stream/job/history записи.

### line 2299: `defp normalize_camera_map`

```elixir
defp normalize_camera_map(raw) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2312: `defp validate_new_camera_name`

```elixir
defp validate_new_camera_name(name) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2316: `defp validate_updated_camera_name`

```elixir
defp validate_updated_camera_name(existing_name, updated_name)
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `existing_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `updated_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2325: `defp validate_updated_camera_name`

```elixir
defp validate_updated_camera_name(_existing_name, updated_name) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `_existing_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `updated_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2329: `defp validate_retention_days_limit`

```elixir
defp validate_retention_days_limit(retention_days) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2342: `defp validate_retention_days_limit_days`

```elixir
defp validate_retention_days_limit_days(retention_days) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2352: `defp validate_event_archive_retention`

```elixir
defp validate_event_archive_retention(%Camera{} = camera) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `camera` - stream/camera name, config или runtime record.

### line 2360: `defp validate_event_archive_retention_feature`

```elixir
defp validate_event_archive_retention_feature(%Camera{event_archive_retention_enabled: true}) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.

### line 2364: `defp validate_event_archive_retention_feature`

```elixir
defp validate_event_archive_retention_feature(%Camera{}), do: :ok
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `%Camera{}` - stream/camera name, config или runtime record.

### line 2366: `defp validate_retention_duration`

```elixir
defp validate_retention_duration(nil), do: :ok
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2368: `defp validate_retention_duration`

```elixir
defp validate_retention_duration(value) do
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2376: `defp validate_static_image`

```elixir
defp validate_static_image(body) when byte_size(body) == 0, do: {:error, :empty_static_image}
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2378: `defp validate_static_image`

```elixir
defp validate_static_image(<<0xFF, 0xD8, _rest::binary>>), do: :ok
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `<<0xFF` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0xD8` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_rest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2380: `defp validate_static_image`

```elixir
defp validate_static_image(_body), do: {:error, :invalid_static_image}
```

**Роль.** обрабатывает CRUD/validation для stream config.

**Параметры.**

- `_body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2382: `defp persist_static_image`

```elixir
defp persist_static_image(%Config{} = config, name, body) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `config` - stream configuration или API attrs payload.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
