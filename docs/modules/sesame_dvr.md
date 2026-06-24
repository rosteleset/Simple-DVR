# `SesameDvr`

Файл: `lib/sesame_dvr.ex`

Центральный модуль runtime-настроек. Содержит helpers для чтения переменных
окружения, application env, runtime-config значений и флагов, которыми
пользуются web, ingest, ONVIF, segment index и diagnostic подсистемы.

## Публичные функции

### `app_port()`

Возвращает HTTP-порт DVR runtime.

Параметры: нет.

Источник значения: `PORT`, затем `Application.get_env(:sesame_dvr, :port)`,
затем дефолт `3000`.

### `runtime_role()`

Возвращает роль текущего runtime: `:dvr`, `:onvif` или `:all`.

Параметры: нет.

Источник значения: `SESAME_DVR_ROLE`, затем app env `:runtime_role`, затем
`"all"`. Неизвестные значения нормализуются в `:all`.

### `onvif_runtime_port()`

Возвращает порт ONVIF runtime.

Параметры: нет.

Источник значения: `SESAME_DVR_ONVIF_PORT`, затем app env
`:onvif_runtime_port`, затем дефолт `3001`.

### `onvif_runtime_url()`

Возвращает внешний URL ONVIF runtime, если он задан.

Параметры: нет.

Источник значения: `SESAME_DVR_ONVIF_RUNTIME_URL`, затем app env
`:onvif_runtime_url`.

### `archive_base_url()`

Возвращает локальный base URL архива вида `http://127.0.0.1:<port>`.

Параметры: нет.

Порт берётся из `app_port/0`.

### `config_path()`

Возвращает путь к основному JSON config.

Параметры: нет.

Источник значения: `SESAME_DVR_CONFIG_PATH`, затем app env `:config_path`,
затем `config.json` в текущей рабочей директории.

### `state_dir()`

Возвращает директорию runtime-state.

Параметры: нет.

Источник значения: `SESAME_DVR_STATE_DIR`, затем app env `:state_dir`, затем
`default_state_dir/0`.

### `ffprobe_cache_path()`

Возвращает путь к persisted cache probe-результатов.

Параметры: нет.

Источник значения: `SESAME_DVR_FFPROBE_CACHE_PATH`, затем app env
`:ffprobe_cache_path`, затем `ffprobe-cache.json` внутри `state_dir/0`.

### `system_metrics_history_path()`

Возвращает путь к JSONL истории system metrics.

Параметры: нет.

Источник значения: `SESAME_DVR_SYSTEM_METRICS_HISTORY_PATH`, затем app env
`:system_metrics_history_path`, затем `system-metrics-history.jsonl` внутри
`state_dir/0`.

### `system_metrics_history_interval_ms()`

Возвращает интервал записи history snapshot в миллисекундах.

Параметры: нет.

Источник значения: `SESAME_DVR_SYSTEM_METRICS_HISTORY_INTERVAL_MS`, затем app
env `:system_metrics_history_interval_ms`, затем дефолт `60000`.

### `system_metrics_history_retention_ms()`

Возвращает срок хранения history snapshot в миллисекундах.

Параметры: нет.

Источник значения: `SESAME_DVR_SYSTEM_METRICS_HISTORY_RETENTION_MS`, затем app
env `:system_metrics_history_retention_ms`, затем дефолт `7` дней.

### `system_metrics_history_snapshot_cache_ttl_ms()`

Возвращает TTL cache для чтения history snapshot.

Параметры: нет.

Источник значения: `SESAME_DVR_SYSTEM_METRICS_HISTORY_SNAPSHOT_CACHE_TTL_MS`,
затем app env `:system_metrics_history_snapshot_cache_ttl_ms`, затем дефолт
`1000`.

### `system_metrics_history_native_cpu_sample_interval_ms()`

Возвращает интервал native CPU sampling для system metrics history.

Параметры: нет.

Источник значения:
`SESAME_DVR_SYSTEM_METRICS_HISTORY_NATIVE_CPU_SAMPLE_INTERVAL_MS`, затем app env
`:system_metrics_history_native_cpu_sample_interval_ms`, затем дефолт
`60000`.

### `stream_bitrate_history_path()`

Возвращает путь к JSONL истории bitrate по потокам.

Параметры: нет.

Источник значения: `SESAME_DVR_STREAM_BITRATE_HISTORY_PATH`, затем app env
`:stream_bitrate_history_path`, затем `stream-bitrate-history.jsonl` внутри
`state_dir/0`.

### `stream_bitrate_history_interval_ms()`

Возвращает интервал записи bitrate history.

Параметры: нет.

Источник значения: `SESAME_DVR_STREAM_BITRATE_HISTORY_INTERVAL_MS`, затем app
env `:stream_bitrate_history_interval_ms`, затем дефолт `60000`.

### `stream_bitrate_history_retention_ms()`

Возвращает срок хранения bitrate history.

Параметры: нет.

Источник значения: `SESAME_DVR_STREAM_BITRATE_HISTORY_RETENTION_MS`, затем app
env `:stream_bitrate_history_retention_ms`, затем дефолт `7` дней.

### `stream_bitrate_history_detail_retention_ms()`

Возвращает срок хранения детальной bitrate history.

Параметры: нет.

Источник значения: `SESAME_DVR_STREAM_BITRATE_HISTORY_DETAIL_RETENTION_MS`,
затем app env `:stream_bitrate_history_detail_retention_ms`, затем дефолт
`6` часов.

### `stream_bitrate_history_stream_limit()`

Возвращает лимит количества потоков в детальной bitrate history.

Параметры: нет.

Источник значения: `SESAME_DVR_STREAM_BITRATE_HISTORY_STREAM_LIMIT`, затем app
env `:stream_bitrate_history_stream_limit`, затем дефолт `200`.

### `onvif_events_dir()`

Возвращает директорию persisted ONVIF events.

Параметры: нет.

Источник значения: `SESAME_DVR_ONVIF_EVENTS_DIR`, затем app env
`:onvif_events_dir`, затем `onvif-events` внутри `onvif_events_root/0`.

### `onvif_event_retention_days()`

Возвращает срок хранения ONVIF events в днях.

Параметры: нет.

Источник значения: `SESAME_DVR_ONVIF_EVENT_RETENTION_DAYS`, затем app env
`:onvif_event_retention_days`, затем дефолт `7`.

### `onvif_event_pull_interval_ms()`

Возвращает интервал pull ONVIF events.

Параметры: нет.

Источник значения: `SESAME_DVR_ONVIF_EVENT_PULL_INTERVAL_MS`, затем runtime
config `:onvif_event_pull_interval_ms`, затем app env
`:onvif_event_pull_interval_ms`, затем дефолт `10000`.

### `segment_index_refresh_ms()`

Возвращает период refresh segment index.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_REFRESH_MS`, затем app env
`:segment_index_refresh_ms`, затем дефолт `5000`.

### `segment_index_full_refresh_ms()`

Возвращает период полного refresh segment index.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_FULL_REFRESH_MS`, затем app env
`:segment_index_full_refresh_ms`, затем дефолт `3600000`.

### `profiling_enabled?()`

Возвращает, включён ли profiling.

Параметры: нет.

Источник значения: `SESAME_DVR_PROFILING_ENABLED`, затем app env
`:profiling_enabled`, затем дефолт `false`.

### `profiling_log_threshold_ms()`

Возвращает threshold логирования profiling-событий.

Параметры: нет.

Источник значения: `SESAME_DVR_PROFILING_LOG_THRESHOLD_MS`, затем app env
`:profiling_log_threshold_ms`, затем дефолт `0`.

### `segment_index_event_driven?()`

Возвращает, включён ли event-driven режим segment index.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_EVENT_DRIVEN`, затем app env
`:segment_index_event_driven`, затем дефолт `true`.

### `segment_index_apply_delay_ms()`

Возвращает задержку применения segment index updates.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_APPLY_DELAY_MS`, затем app env
`:segment_index_apply_delay_ms`, затем дефолт `250`.

### `segment_index_reconcile_pause_ms()`

Возвращает паузу reconcile segment index.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_RECONCILE_PAUSE_MS`, затем app env
`:segment_index_reconcile_pause_ms`, затем дефолт `100`.

### `segment_index_reconcile_check_ms()`

Возвращает период проверки reconcile segment index.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_RECONCILE_CHECK_MS`, затем app env
`:segment_index_reconcile_check_ms`, затем дефолт `60000`.

### `segment_index_recent_reconciliation_enabled?()`

Возвращает, включён ли legacy filesystem reconciliation fallback для recent
hours старого in-memory `SegmentIndex`.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_RECENT_RECONCILIATION_ENABLED`,
затем app env `:segment_index_recent_reconciliation_enabled`, затем дефолт
`false`.

### `segment_index_recent_mtime_grace_ms()`

Возвращает grace window для недавно изменённых файлов segment index.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_RECENT_MTIME_GRACE_MS`, затем app
env `:segment_index_recent_mtime_grace_ms`, затем дефолт `2000`.

### `segment_index_heap_shrink_after_ms()`

Возвращает задержку перед shrink heap segment index process.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_AFTER_MS`, затем app
env `:segment_index_heap_shrink_after_ms`, затем дефолт `15000`.
Отрицательные значения нормализуются в `0`.

### `segment_index_heap_shrink_threshold_bytes()`

Возвращает byte-threshold для heap shrink segment index.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_THRESHOLD_BYTES`,
затем app env `:segment_index_heap_shrink_threshold_bytes`, затем дефолт
`64 MiB`. Отрицательные значения нормализуются в `0`.

### `segment_index_native?()`

Возвращает `true`, если backend segment index равен `:native`.

Параметры: нет.

Использует `segment_index_backend/0`.

### `segment_index_backend()`

Возвращает backend segment index: `:native` или `:elixir`.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_BACKEND`, затем app env
`:segment_index_backend`, затем `:native`. Если ожидается protected runtime,
принудительно возвращается `:native`.

### `segment_index_elixir_fallback_allowed?()`

Возвращает, разрешён ли Elixir fallback для segment index.

Параметры: нет.

Fallback запрещён для protected runtime и protected build.

### `segment_index_sharded?()`

Возвращает `true`, если process model segment index равен `:sharded`.

Параметры: нет.

Использует `segment_index_process_model/0`.

### `segment_index_process_model()`

Возвращает process model segment index: `:per_camera` или `:sharded`.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_PROCESS_MODEL`, затем app env
`:segment_index_process_model`, затем дефолт `:per_camera`.

### `segment_index_shards()`

Возвращает число shard-ов segment index.

Параметры: нет.

Источник значения: `SESAME_DVR_SEGMENT_INDEX_SHARDS`, затем app env
`:segment_index_shards`, затем дефолт `64`. Значение нормализуется как
positive integer и ограничивается сверху `1024`.

### `camera_runtime_direct?()`

Возвращает `true`, если camera runtime process model равен `:direct`.

Параметры: нет.

Использует `camera_runtime_process_model/0`.

### `camera_runtime_process_model()`

Возвращает process model camera runtime: `:direct` или `:supervisor`.

Параметры: нет.

Источник значения: `SESAME_DVR_CAMERA_RUNTIME_PROCESS_MODEL`, затем app env
`:camera_runtime_process_model`, затем дефолт `:direct`.

### `management_allow_remote?()`

Возвращает, разрешён ли remote-доступ к management API.

Параметры: нет.

Источник значения: `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE`, затем app env
`:management_allow_remote`, затем дефолт `false`.

### `management_token()`

Возвращает management token.

Параметры: нет.

Источник значения: `SESAME_DVR_MANAGEMENT_TOKEN`, затем app env
`:management_token`.

### `debug_enabled?()`

Возвращает, включён ли debug diagnostics режим.

Параметры: нет.

Источник значения: `SESAME_DVR_DEBUG_ENABLED`, затем app env
`:debug_enabled`, затем дефолт `false`.

### `event_log_store_enabled?()`

Возвращает, включён ли системный event log store.

Параметры: нет.

Источник значения: `SESAME_DVR_EVENT_LOG_STORE_ENABLED`, затем app env
`:event_log_store_enabled`, затем дефолт `true`.

### `ffmpeg_log_store_enabled?()`

Возвращает, включён ли FFmpeg log store.

Параметры: нет.

Источник значения: `SESAME_DVR_FFMPEG_LOG_STORE_ENABLED`, затем app env
`:ffmpeg_log_store_enabled`, затем дефолт `true`.

## Внутренние функции

### `runtime_config_value(key)`

Параметры:

- `key` - atom ключа в текущем config struct/map.

Если `SesameDvr.Config.Store` запущен, читает текущий config и возвращает
`Map.get(config, key)`. Любая ошибка или отсутствие процесса приводит к `nil`.

### `normalize_segment_index_backend(value)`

Параметры:

- `value` - atom, boolean, binary или другое значение.

Нормализует legacy и string значения backend в `:native`, `:elixir` или `nil`.
Поддерживает `"beam"` как alias для `:elixir`, `true` как `:native`, `false`
как `:elixir`.

### `normalize_segment_index_process_model(value)`

Параметры:

- `value` - atom, binary или другое значение.

Нормализует process model segment index. Legacy значения `:legacy`, `"legacy"`
и `"process"` приводятся к `:per_camera`; `"ets"` и `"shard"` приводятся к
`:sharded`.

### `normalize_camera_runtime_process_model(value)`

Параметры:

- `value` - atom, binary или другое значение.

Нормализует camera runtime model. Значения `:runner`, `:ffmpeg_runner`,
`"runner"` и `"ffmpeg-runner"` приводятся к `:direct`; legacy/supervisor
значения приводятся к `:supervisor`.

### `normalize_positive_int(value, fallback)`

Параметры:

- `value` - проверяемое значение.
- `fallback` - значение, возвращаемое при невалидном `value`.

Возвращает `value`, если это положительный integer, иначе `fallback`.

### `protected_runtime_expected?()`

Параметры: нет.

Возвращает `true`, если `SESAME_DVR_PROTECTED_RUNTIME` или app env
`:protected_runtime` явно включены.

### `default_state_dir()`

Параметры: нет.

Возвращает `/var/lib/sesame-dvr`, если директория существует; иначе директорию
рядом с `config_path/0`.

### `onvif_events_root()`

Параметры: нет.

Возвращает корень ONVIF events: runtime config `:dvr_root`, app env `:dvr_root`
или дефолт `/var/dvr`.

### `env_int(name)`

Параметры:

- `name` - имя environment variable.

Читает integer из `System.get_env(name)`. Возвращает `nil` для отсутствующего,
пустого или нецелого значения.

### `env_number(name)`

Параметры:

- `name` - имя environment variable.

Читает неотрицательное число из environment. Целое float-значение возвращается
как integer; невалидные и отрицательные значения дают `nil`.

### `env_bool(name)`

Параметры:

- `name` - имя environment variable.

Читает boolean из environment. True-значения: `1`, `true`, `yes`, `on`.
False-значения: `0`, `false`, `no`, `off`. Пустое, отсутствующее или
неизвестное значение даёт `nil`.

### `env_path(name)`

Параметры:

- `name` - имя environment variable.

Возвращает строковое значение environment variable, кроме отсутствующего или
пустого значения, где возвращается `nil`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
