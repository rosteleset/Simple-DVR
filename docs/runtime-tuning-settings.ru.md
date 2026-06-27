# Runtime tuning в настройках UI

Этот документ описывает тонкие runtime-настройки, которые отображаются в админке в `Настройки -> Runtime tuning`.

Источник списка полей - `SesameDvr.RuntimeTuning`. UI получает его через `GET /api/system/runtime-tuning`, применяет изменения через `PATCH /api/system/runtime-tuning`, сброс временных изменений делает через `POST /api/system/runtime-tuning/reset`, а перенос текущих значимых значений в start-up env - через `POST /api/system/runtime-tuning/persist-startup`.

## Общая модель

Runtime tuning нужен для аккуратной настройки живого процесса без пересборки релиза. Обычное применение через `PATCH` остается временным: значения хранятся в текущем BEAM process/system env/app env/state и после рестарта сохранятся только если соответствующее значение внесено в start-up env/config релиза.

В UI есть отдельная кнопка `Сохранить текущие runtime-настройки в start-up конфиг`. Она записывает env-файл, который берется из `SESAME_DVR_ENV_FILE`, а если переменная не задана - из state-dir по пути `sesame-dvr.env`. Это не dump всех дефолтов: сохраняются только поля, которые сейчас отличаются от startup default или явно имеют source `runtime_*`, `env`, `app_env` либо `state`. Из этого же env-файла удаляются старые runtime tuning ключи, которые теперь вернулись к дефолтам. Неродственные строки env-файла сохраняются.

В UI рядом с полем показывается `source`:

- `default` - значение взято из дефолта кода.
- `env` - значение пришло из process environment, например `SESAME_DVR_RETENTION_CATCHUP_DELAY_MS`.
- `app_env` - значение пришло из `Application.get_env(:sesame_dvr, key)`.
- `state` - значение прочитано из живого GenServer state.
- `runtime_env`, `runtime_app_env`, `runtime_state` - значение было изменено через Runtime tuning после старта процесса.
- `unavailable` - процесс, из которого читается настройка, не отвечает или не запущен.

Тип `env` в Runtime tuning меняет только process env текущего BEAM. Тип `app_env` меняет `Application.put_env/3` текущего процесса. Тип `state` патчит живой GenServer state. Чтобы эти runtime изменения пережили restart, надо отдельно нажать сохранение в start-up config.

Каждое поле, для которого можно записать start-up значение, отдается API с `startupEnvName`. Для `app_env`-полей start-up значение тоже задается через `SESAME_DVR_*`: при старте код сначала смотрит `Application.fetch_env/2`, затем соответствующий system env, затем дефолт.

## Runtime diagnostics

| Поле | Default | Применение | Назначение |
| --- | ---: | --- | --- |
| `debug_enabled` | `false` | `env`, `SESAME_DVR_DEBUG_ENABLED` | Включает расширенные debug diagnostics и подробные dashboard/profile секции. Использовать кратковременно: часть endpoint-ов собирает более детальные данные и может добавлять нагрузку на наблюдение. Не включает per-packet native stage CPU profiling; он включается отдельной настройкой в секции `Direct archive`. |

## Native IO Gateway

`NativeIoGateway` - общий pressure gate для storage hot path. Через него проходят direct archive writes, commit/rename, index writes/materializers, delete lanes и repair/background IO. Scheduler внутри gateway не использует strict priority: классы получают permits по весам, поэтому горячая запись архива может иметь самую большую долю, но commit/index/delete не должны голодать бесконечно. Gateway всегда включён; runtime/env переключателя для возврата к passthrough-режиму больше нет.

| Поле | Default | Применение | Назначение |
| --- | ---: | --- | --- |
| `native_io_gateway_global_max_active_writes` | `256` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE_WRITES` | Глобальный лимит активных gateway permits. Меньше значение сглаживает storage pressure, но может зажать ingest. |
| `native_io_gateway_volume_max_active_writes` | `32` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE_WRITES` | Лимит активных gateway permits на один volume. Используется, чтобы один диск не получил слишком много параллельных операций. |
| `native_io_gateway_global_max_queued` | `0` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED` | Глобальный лимит ожидающих permit requests. `0` означает без жесткого лимита очереди. |
| `native_io_gateway_volume_max_queued` | `0` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED` | Лимит ожидающих permit requests на один volume. `0` отключает per-volume queue cap. |
| `native_io_gateway_global_max_queued_bytes` | `0` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES` | Глобальный лимит суммарных bytes в ожидающих permit requests. `0` означает без byte-limit очереди. |
| `native_io_gateway_volume_max_queued_bytes` | `0` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES` | Лимит суммарных bytes в ожидающих permit requests на один volume. `0` отключает per-volume byte-limit очереди. |
| `native_io_gateway_global_max_inflight_bytes` | `67108864` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES` | Глобальный byte-budget активных операций. `0` отключает byte-limit. |
| `native_io_gateway_volume_max_inflight_bytes` | `8388608` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES` | Byte-budget активных операций на один volume. `0` отключает per-volume byte-limit. |
| `native_io_gateway_archive_write_weight` | `16` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT` | Вес горячей записи packet data. Больше значение даёт archive writes большую долю permits при общей очереди. |
| `native_io_gateway_archive_commit_weight` | `4` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT` | Вес commit/rename после закрытия сегмента. Слишком низкое значение увеличивает commit wait и задерживает видимость сегментов. |
| `native_io_gateway_index_write_weight` | `3` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT` | Вес index writes и materializer IO. Увеличение ускоряет HIDX/CIDX materializers при ingest pressure. |
| `native_io_gateway_delete_file_weight` | `2` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT` | Вес удаления отдельных файлов в общем gateway. |
| `native_io_gateway_delete_dir_weight` | `1` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT` | Вес удаления директорий в общем gateway. |
| `native_io_gateway_repair_background_weight` | `1` | `env`, `SESAME_DVR_NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT` | Вес низкоприоритетного background IO в общем gateway: repair, preview и timelapse файловые операции. |

## Direct archive

Эта секция управляет native direct archive writer и диагностикой вокруг FFmpeg/movenc hot path. Важно различать две метрики Dashboard: `Movenc write` показывает wall-time внутри `packet.write()`/`av_write_frame`, а `File write` показывает реальные callbacks записи bytes в файл через Native IO Gateway.

| Поле | Default | Применение | Назначение |
| --- | ---: | --- | --- |
| `direct_archive_video_timeline_repair_mode` | `auto` | `env`, `SESAME_DVR_DIRECT_ARCHIVE_VIDEO_TIMELINE_REPAIR_MODE` | Управляет video timeline patch на закрытии direct archive segment. `auto` запускает patch только после обнаруженных timestamp/duration repairs; `always` запускает для video streams с duration cap; `off` отключает patch. |
| `direct_archive_segment_close_jitter_ms` | `0` | `env`, `SESAME_DVR_DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS` | Размазывает close/rotate direct archive/live-buffer сегментов стабильным offset по имени камеры. `0` выключает. При значении, равном длительности сегмента, первый неполный фазовый кусок пропускается, а дальше закрытия камер распределяются по всему окну. |
| `native_direct_write_cpu_profile_enabled` | `false` | `env`, `SESAME_DVR_NATIVE_DIRECT_WRITE_CPU_PROFILE_ENABLED` | Включает thread CPU profiling вокруг native `packet.write()`/movenc path. Использовать кратковременно: sampling добавляет работу в ingest hotpath, но позволяет понять, является ли высокий `Direct ingest archive -> write` реальным CPU burn или ожиданием внутри FFmpeg/kernel/IO. |

## Disk IO Scheduler lanes

`DiskIoScheduler` остаётся BEAM-side adapter'ом перед `NativeIoGateway` для index/materializer/delete/background операций. Preview и timelapse проходят в native gateway как `repair_background`: они остаются низкоприоритетными, но больше не обходят общий archive-write pressure gate. `priority` больше не является strict ordering для очереди: scheduler выбирает следующий grantable waiter по weighted grant counter, а `priority` используется только как tie-breaker. Иначе непрерывная `archive_index_hour` или retention lane могла бы скрывать CIDX materializer ещё до того, как он попадёт в общий native gateway.

В UI секция `Disk IO Scheduler` показывает глобальные лимиты scheduler-а и
основные lanes, которые конкурируют во время ingest/retention pressure. Для
лимитов `max_active` и `max_per_volume` значение `0` означает `unbounded`.

| Поле | Default | Startup env | Назначение |
| --- | ---: | --- | --- |
| `enabled` | `true` | `SESAME_DVR_DISK_IO_SCHEDULER_ENABLED` | Включает BEAM-side scheduler для metadata/delete/materializer IO. |
| `max_active` | `0` | `SESAME_DVR_DISK_IO_MAX_ACTIVE` | Глобальный лимит active permits; `0` - без лимита. |
| `max_active_per_volume` | `0` | `SESAME_DVR_DISK_IO_MAX_ACTIVE_PER_VOLUME` | Лимит active permits на один volume; `0` - без лимита. |
| `archive_index_hour_weight` | `91` | `SESAME_DVR_DISK_IO_ARCHIVE_INDEX_HOUR_WEIGHT` | Вес HourIndex writes от archive ingest. |
| `archive_index_hour_max_active` | `64` | `SESAME_DVR_DISK_IO_ARCHIVE_INDEX_HOUR_MAX_ACTIVE` | Глобальный fan-out HourIndex lane. |
| `archive_index_hour_max_per_volume` | `1` | `SESAME_DVR_DISK_IO_ARCHIVE_INDEX_HOUR_MAX_PER_VOLUME` | Fan-out HourIndex lane на один volume. |
| `camera_index_materializer_weight` | `69` | `SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_WEIGHT` | Вес CIDX materializer lane. |
| `camera_index_materializer_max_active` | `12` | `SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_MAX_ACTIVE` | Глобальный fan-out CIDX materializer lane. |
| `camera_index_materializer_max_per_volume` | `1` | `SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_MAX_PER_VOLUME` | Fan-out CIDX materializer lane на один volume. |
| `retention_index_weight` | `61` | `SESAME_DVR_DISK_IO_RETENTION_INDEX_WEIGHT` | Вес retention index lane. |
| `retention_index_max_active` | `8` | `SESAME_DVR_DISK_IO_RETENTION_INDEX_MAX_ACTIVE` | Глобальный fan-out retention index lane. |
| `retention_index_max_per_volume` | `1` | `SESAME_DVR_DISK_IO_RETENTION_INDEX_MAX_PER_VOLUME` | Fan-out retention index lane на один volume. |
| `delete_file_weight` | `51` | `SESAME_DVR_DISK_IO_DELETE_FILE_WEIGHT` | Вес file-delete lane. |
| `delete_file_max_active` | `256` | `SESAME_DVR_DISK_IO_DELETE_FILE_MAX_ACTIVE` | Глобальный fan-out file-delete lane. |
| `delete_file_max_per_volume` | `128` | `SESAME_DVR_DISK_IO_DELETE_FILE_MAX_PER_VOLUME` | Fan-out file-delete lane на один volume. |
| `delete_dir_weight` | `41` | `SESAME_DVR_DISK_IO_DELETE_DIR_WEIGHT` | Вес dir-delete lane. |
| `delete_dir_max_active` | `4` | `SESAME_DVR_DISK_IO_DELETE_DIR_MAX_ACTIVE` | Глобальный fan-out dir-delete lane. |
| `delete_dir_max_per_volume` | `1` | `SESAME_DVR_DISK_IO_DELETE_DIR_MAX_PER_VOLUME` | Fan-out dir-delete lane на один volume. |

Для каждой lane дополнительно можно задать start-up env, не вынесенные в UI:

- `SESAME_DVR_DISK_IO_<LANE>_PRIORITY` - числовой priority/tie-breaker. Меньше число означает более высокий tie-break.
- `SESAME_DVR_DISK_IO_<LANE>_ARCHIVE_PRESSURE_MAX_ACTIVE`
- `SESAME_DVR_DISK_IO_<LANE>_ARCHIVE_PRESSURE_MAX_PER_VOLUME`

Пример lane name в env: `CAMERA_INDEX_MATERIALIZER`, `RETENTION_INDEX`,
`DELETE_FILE`, `DELETE_DIR`.

## Retention scheduler / cleaner

Эта секция управляет планировщиком retention и логическим планированием удаления. Физическое удаление файлов выполняет отдельная `DeleteQueue`.

| Поле | Default | Применение | Назначение |
| --- | ---: | --- | --- |
| `enabled` | `true` | `state`, `SesameDvr.Retention.Scheduler` | Включает или выключает retention scheduler. При выключении новые cleanup ticks не запускаются, но уже запланированные физические удаления в `DeleteQueue` могут продолжить выполняться. |
| `retention_max_cameras_per_tick` | `25` | `env`, `SESAME_DVR_RETENTION_MAX_CAMERAS_PER_TICK` | Сколько камер cleaner обрабатывает за один retention tick. Больше - быстрее полный обход, но выше metadata IO/CPU burst. Меньше - ровнее нагрузка, но длиннее lag полного цикла. |
| `retention_max_expired_dirs_per_camera` | `5` | `env`, `SESAME_DVR_RETENTION_MAX_EXPIRED_DIRS_PER_CAMERA` | Лимит устаревших hour/directories, которые cleaner поставит на удаление за одну камеру за один проход. Ограничивает размер dir-delete batch и всплески metadata IO. |
| `retention_max_expired_files_per_camera` | `200` | `env`, `SESAME_DVR_RETENTION_MAX_EXPIRED_FILES_PER_CAMERA` | Лимит отдельных устаревших файлов за камеру за один проход. Работает как бюджет, когда удаление идет не целой hour-директорией. |
| `retention_timelapse_cleanup_interval_ms` | `300000` | `env`, `SESAME_DVR_RETENTION_TIMELAPSE_CLEANUP_INTERVAL_MS` | Минимальный интервал между timelapse cleanup проходами. Timelapse retention меньше основного архива и не должен сканироваться на каждом archive catch-up tick. `0` означает запускать при каждом tick. |
| `retention_timelapse_max_hours_per_volume` | `16` | `env`, `SESAME_DVR_RETENTION_TIMELAPSE_MAX_HOURS_PER_VOLUME` | Сколько timelapse hour-директорий на volume можно обработать за один cleanup pass. Ограничивает обход timelapse raw/chunk hours. |
| `retention_catchup_delay_ms` | `5000` | `env`, `SESAME_DVR_RETENTION_CATCHUP_DELAY_MS` | Базовая задержка следующего catch-up tick, когда cleanup не завершил работу полностью или есть pressure reason. Urgent причины могут снижать задержку до emergency cadence. |
| `retention_cursor_catchup_delay_ms` | `5000` | `env`, `SESAME_DVR_RETENTION_CURSOR_CATCHUP_DELAY_MS` | Задержка между cursor catch-up ticks, когда полный обход камер еще не завершен. Меньше - быстрее продвижение cursor, но чаще metadata работа. |
| `retention_volume_pressure_cursor_catchup_delay_ms` | `30000` | `env`, `SESAME_DVR_RETENTION_VOLUME_PRESSURE_CURSOR_CATCHUP_DELAY_MS` | Верхняя задержка cursor catch-up при high volume usage. Используется для pacing: high usage ускоряет обход относительно обычного режима, но не превращает его в непрерывный скан. |
| `retention_delete_backlog_cursor_catchup_delay_ms` | `30000` | `env`, `SESAME_DVR_RETENTION_DELETE_BACKLOG_CURSOR_CATCHUP_DELAY_MS` | Задержка cursor catch-up, когда уже есть delete backlog. Нужна, чтобы planner не наваливал новые задачи быстрее, чем физическая очередь успевает удалять. |
| `retention_delete_backlog_pause_pending` | `200` | `env`, `SESAME_DVR_RETENTION_DELETE_BACKLOG_PAUSE_PENDING` | Порог pending задач в `DeleteQueue`, после которого scheduler считает физическое удаление отстающим и начинает throttling/pausing новых планирований. |
| `retention_delete_backlog_resume_pending` | `50` | `env`, `SESAME_DVR_RETENTION_DELETE_BACKLOG_RESUME_PENDING` | Нижний порог hysteresis. Если scheduler уже вошел в `delete_backlog`, он продолжает паузу до падения pending к этому уровню. |
| `retention_delete_backlog_hard_pause_pending` | `250000` | `env`, `SESAME_DVR_RETENTION_DELETE_BACKLOG_HARD_PAUSE_PENDING` | Жесткий аварийный порог pending. При достижении всегда считается backlog pressure независимо от предыдущего состояния. |
| `retention_catalog_cache_max_bytes` | `2147483648` | `env`, `SESAME_DVR_RETENTION_CATALOG_CACHE_MAX_BYTES` | Максимальный объем ETS cache для retention catalog data. Больше - меньше повторных чтений индексов, но выше RSS. `0` фактически заставляет aggressive prune. |
| `retention_catalog_cache_prune_batch` | `512` | `env`, `SESAME_DVR_RETENTION_CATALOG_CACHE_PRUNE_BATCH` | Сколько cache keys удалять за один prune step при истечении TTL или превышении memory budget. Больше - быстрее освобождение, но более заметный prune burst. |
| `retention_volume_cleanup_concurrency` | `4` | `app_env` | Сколько volume cleanup веток cleaner может вести параллельно. Фактическое значение ограничивается числом volumes. Больше - быстрее сбор кандидатов, но выше одновременный metadata IO. |
| `retention_catalog_lookup_enabled` | `true` | `app_env` | Включает catalog-based retention lookup через индексы. Обычно должно быть включено: это основной путь без широких filesystem scans. |
| `retention_filesystem_fallback_enabled` | `true` | `app_env` | Разрешает fallback к filesystem scan, если catalog lookup не дал данных. Это страховка для неполных/поврежденных catalog/index данных; на больших nodes её можно временно выключить runtime/env override, если filesystem scan создаёт лишний metadata IO. |
| `retention_catalog_cache_ttl_ms` | `300000` | `app_env` | TTL volume/hour catalog cache entries в retention cleaner. Больше - меньше disk/index reads между ticks, но выше риск читать немного устаревшее состояние. |
| `retention_catalog_camera_cache_ttl_ms` | `3600000` | `app_env` | TTL camera-level retention catalog cache. Увеличение снижает повторные чтения CameraIndex/HourIndex для retention, но держит больше state в памяти. |
| `retention_volume_pressure_headroom_percent` | `12.0` | `app_env` | Запас ниже observed max volume usage при расчете pressure cutoff. Чем больше headroom, тем агрессивнее retention пытается освободить место на pressure volume. |
| `retention_volume_pressure_min_percent` | `85.0` | `app_env` | Минимальный порог used percent, с которого volume pressure вообще считается значимым. Ниже этого уровня pressure retention не должен включаться. |

## Delete queue

`DeleteQueue` отвечает за физическое удаление файлов и директорий после того, как retention уже обновил/запланировал index state. Эта секция патчит живой `SesameDvr.Retention.DeleteQueue`.

| Поле | Release default | Применение | Назначение |
| --- | ---: | --- | --- |
| `enabled` | `true` | `state` | Включает или выключает запуск новых delete drains. Выключение оставляет задачи в очереди, но не разгружает disk space. |
| `max_workers` | `storage volume count`, fallback `1` | `state` | Максимальное число delete worker процессов. Если env/app/runtime не задан, стартовое значение берется по числу storage volumes; на single-volume это `1`, на 12-volume node может быть `12`. Runtime override переводит source в `runtime_state`. |
| `max_active_tasks` | `256` | `state` | Глобальный лимит одновременно активных delete tasks. Ограничивает размер inflight набора, даже если workers могут взять больше. |
| `max_active_dirs` | `1` | `state` | Глобальный лимит одновременных directory deletes. Директории тяжелее отдельных file deletes, поэтому обычно держится низким. |
| `max_active_dirs_per_volume` | `1` | `state` | Лимит directory deletes на один volume. Защищает один диск от нескольких параллельных `rm_rf(hour)` операций. |
| `max_tasks_per_worker` | `256` | `state` | Сколько file tasks worker может забрать за один batch. Больше - меньше overhead на worker scheduling, но дольше один worker держит batch. |
| `max_ops_per_drain` | `5000` | `state` | Общий бюджет операций, которые drain может стартовать за один проход. Эффективный бюджет дополнительно ограничивается active task лимитами. |
| `max_dirs_per_drain` | `256` | `state` | Бюджет directory-delete задач на один drain. Эффективное число также ограничено `max_active_dirs` и per-volume лимитом. |
| `max_drain_ms` | `2000` | `state` | Максимальное wall-clock время, которое один drain loop может тратить на постановку задач. `0` отключает wall-time budget. |
| `drain_interval_ms` | `15000` | `state` | Обычный интервал между drain attempts, когда очередь не в fast mode. |
| `fast_drain_pending` | `5000` | `state` | Pending threshold для fast-drain cadence. Когда backlog выше порога, очередь использует более короткий drain interval. |
| `fast_drain_interval_ms` | `3000` | `state` | Интервал fast drain. Фактически не может быть больше обычного `drain_interval_ms`. |

## Archive index queue

`ArchiveIndexQueue` принимает segment commits и физически регистрирует новые сегменты в `HourIndex` (`.hidx`). Эти настройки управляют именно частотой и размером batch перед `RawFileIO.pwrite`, поэтому их удобно использовать для A/B сглаживания metadata IO.

Важно для node1-подобной схемы 12 volumes и 8s segments: `hour_flush_delay_ms` почти не помогает. Он coalesce-ит только повторные регистрации одного `{volume,camera,hour}`, а при round-robin по 12 дискам тот же ключ обычно повторяется примерно через `12 * 8s = 96s`. Малые delay вроде 5-10s не уменьшают число `.hidx` pwrite и в основном добавляют lag durable HourIndex. Этот knob имеет смысл проверять для single-volume/sticky-camera layouts, reconnect/startup bursts или сильно больших задержек, если такой lag приемлем.

| Поле | Release default | Применение | Назначение |
| --- | ---: | --- | --- |
| `max_segments_per_batch` | `512` | `state` | Сколько segment registrations один shard может записать в HourIndex за один drain batch. Больше значение уменьшает overhead на batch, но может удлинить один drain. |
| `hour_flush_delay_ms` | `0` | `state` | Debounce перед физической записью `.hidx` для одного `{volume,camera,hour}`. Больше значение coalesce-ит несколько сегментов в один HourIndex pwrite и сглаживает metadata IO, но увеличивает lag durable HourIndex. Для 12 volumes / 8s segments малые значения не являются рабочей оптимизацией. |

## Archive catalog queue

`ArchiveCatalogQueue` coalesce-ит HourIndex/catalog updates от ingest и отдает изменения в native HIDX/CIDX actual state. CIDX disk mirror обновляется отдельным materializer-ом и может отставать от actual state.

| Поле | Release default | Применение | Назначение |
| --- | ---: | --- | --- |
| `enabled` | `true` | `state` | Включает catalog queue flush. При выключении dirty HourIndex updates могут накапливаться и не попадать в cache/materializer pipeline. |
| `catalog_flush_max_updates` | `1000` | `state` | Сколько distinct dirty hour updates shard может coalesce-ить до flush. Значение применяется per shard, не делится на число shards. |
| `catalog_flush_max_cameras` | `25` | `state` | Сколько камер catalog flush обрабатывает за один batch. Ограничивает fan-out передачи изменений в native actual indexes/materializers. |
| `catalog_flush_delay_ms` | `600000` | `state` | Idle delay до catalog flush. Позволяет собрать много мелких ingest updates в один batch. |
| `catalog_force_flush_ms` | `1200000` | `state` | Максимальный возраст dirty updates до принудительного flush, даже если обычный delay/batch еще не сработал. |

## CIDX materializer

`CameraIndexMaterializer` теперь является CIDX materializer: он материализует CIDX disk mirror из CIDX actual state после materialized HIDX changes. Он нужен, чтобы изменения HIDX/CIDX actual не переписывали `.cidx` синхронно в ingest/retention hotpath.

| Поле | Release default | Применение | Назначение |
| --- | ---: | --- | --- |
| `enabled` | `true` | `state` | Включает CIDX materializer. При выключении pending deltas остаются в CIDX actual, а CIDX disk mirror отстаёт от HIDX actual. |
| `idle_delay_ms` | `5000` | `state` | Пауза перед следующим проходом, когда pending работы нет или slice закончился полностью. |
| `slice_delay_ms` | `250` | `state` | Пауза между slices, когда pending работа еще есть. Меньше - быстрее догоняет backlog, но больше постоянного metadata IO. |
| `max_cameras_per_slice` | `100` | `state` | Сколько `{volume,camera}` targets materializer обрабатывает за один slice. Больше - быстрее materialization, но длиннее один flush и больше IO burst. |
| `max_workers` | `12` | `state` | Сколько CIDX targets materializer может обрабатывать параллельно. |
| `max_workers_per_volume` | `1` | `state` | Сколько CIDX targets materializer может обрабатывать параллельно на одном volume. Обычно `1`, чтобы один диск не получил несколько конкурирующих `.cidx` patch. |

## Actual index state

Эта секция управляет native HIDX/CIDX actual state и disk mirror cache. Для новой модели это единственная runtime-поверхность для HIDX/CIDX index cache limits: старые `CameraIndex cache`, `HourIndex cache`, `CIDX disk format` и `VolumeIndex materializer` настройки больше не показываются в UI и удаляются из startup env при сохранении runtime tuning.

| Поле | Default | Применение | Назначение |
| --- | ---: | --- | --- |
| `actual_index_hidx_actual_head_ttl_ms` | `7200000` | `app_env` | TTL для HIDX actual head hours. |
| `actual_index_hidx_actual_tail_ttl_ms` | `0` | `app_env` | TTL для HIDX actual tail/delete hours; `0` означает native default/INF semantics для tail cache. |
| `actual_index_hidx_disk_mirror_ttl_ms` | `7200000` | `app_env` | TTL для HIDX disk mirror cache, который нужен materializer-у для diff actual vs disk. |
| `actual_index_cidx_actual_ttl_ms` | `7200000` | `app_env` | TTL для CIDX actual summaries. |
| `actual_index_cidx_disk_mirror_ttl_ms` | `7200000` | `app_env` | TTL для CIDX disk mirror cache, который нужен CIDX materializer-у для diff actual vs disk. |
| `actual_index_hidx_actual_max_entries` | `100000` | `app_env` | Max HIDX actual hours. |
| `actual_index_hidx_actual_max_bytes` | `536870912` | `app_env` | Memory budget HIDX actual cache. |
| `actual_index_hidx_disk_mirror_max_entries` | `100000` | `app_env` | Max HIDX disk mirror hours. |
| `actual_index_hidx_disk_mirror_max_bytes` | `268435456` | `app_env` | Memory budget HIDX disk mirror cache. |
| `actual_index_cidx_actual_max_entries` | `250000` | `app_env` | Max CIDX actual hour summaries. |
| `actual_index_cidx_actual_max_bytes` | `536870912` | `app_env` | Memory budget CIDX actual cache. |
| `actual_index_cidx_disk_mirror_max_entries` | `25000` | `app_env` | Max CIDX disk mirror cameras. |
| `actual_index_cidx_disk_mirror_max_bytes` | `268435456` | `app_env` | Memory budget CIDX disk mirror cache. |

## Recording status cache

`RecordingStatusCache` держит in-memory merged ranges по камерам для `recording_status`/timeline reads. Он ускоряет повторные запросы к тем же камерам и позволяет не merge-ить ranges из CameraIndex на каждый viewer refresh.

| Поле | Default | Применение | Назначение |
| --- | ---: | --- | --- |
| `recording_status_cache_ttl_ms` | `300000` | `app_env` | TTL готовых merged ranges. `0` отключает cache path. |
| `recording_status_cache_max_entries` | `4096` | `app_env` | Максимальное число camera entries в cache. При превышении старые entries удаляются. |

## Практические замечания

- Для production rollout предпочтительнее фиксировать стабильные значения в env/config релиза, а Runtime tuning использовать для проверки гипотез.
- Кнопка сохранения в start-up config пишет только текущие значимые отличия и не фиксирует весь набор дефолтов, чтобы будущие изменения release defaults не блокировались старым env-файлом.
- `DeleteQueue` и materializer `state`-поля меняются сразу в живом процессе, но после restart вернутся к стартовым значениям, если их не сохранить в start-up config.
- `env`-поля начинают влиять только в местах, где код перечитывает `System.get_env/1`; обычно это следующий retention tick или следующая операция cache/read path.
- `app_env`-поля начинают влиять там, где код перечитывает `Application.get_env/3`; уже существующие cache entries могут жить до TTL/prune.
- Перед увеличением throughput удаления проверять Dashboard: `DeleteQueue pending/active`, `Disk IO pressure`, `File flow`, `Retention index` и свободное место по volumes.
