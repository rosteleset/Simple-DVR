# Аудит обходов DiskIoScheduler / NativeIoGateway

Дата: 2026-06-11.

Цель: не потерять места, где код пишет, переименовывает или удаляет файлы в обход общей IO-очереди. В этом документе под:

- `covered` понимается путь `RawFileIO` с `io_lane` -> `DiskIoScheduler` -> `NativeIoGateway`.
- `gateway-only` понимается намеренный прямой native path, который не проходит через `DiskIoScheduler`, но берёт permit в `NativeIoGateway`.
- `bypass` понимается прямой `File.*`, `:file.*`, `System.cmd`, либо `RawFileIO.*` без `io_lane`.

## Короткий вывод

Главный подозреваемый для archive/index IO spikes был горячий путь `.hidx`: append и prefix-trim патчили файл через прямой `:file.pwrite`, а не через scheduler/gateway. Исправлено: append/header patch теперь идут через `RawFileIO.pwrite` и берут короткий NativeIoGateway permit при наличии `io_lane`. Full rewrite `.hidx` уже проходил через `RawFileIO` и покрывается, если вызывающий код передал `io_lane`.

Второй важный класс - физические удаления архива вне общей очереди: orphan cleanup и failover backup cleanup. Они не должны конкурировать с retention/delete queue напрямую.

Config/runtime/static image/ffprobe/ONVIF/history/failover event store - реальные bypass, но в основном control-plane или small periodic IO. Они полезны для порядка и диагностики, но сами по себе не объясняют большие archive IO spikes.

## Checklist

| ID | Место | Операция | Текущий маршрут | Риск | Статус / проверка | Что делать |
| --- | --- | --- | --- | --- | --- | --- |
| HOT-HIDX-APPEND | `lib/sesame_dvr/storage/hour_index_hidx.ex` | append records + patch superblock | `RawFileIO.pwrite` с caller opts | высокий | исправлено: горячий HourIndex append больше не делает прямой `:file.pwrite` | Проверить на node1: `hidx append`, `hidx headerPatch`, `index_write HELD`, NativeIoGateway class `index_write`. |
| HOT-HIDX-TRIM | `lib/sesame_dvr/storage/hour_index_hidx.ex` | prefix trim через `deleted_through_seq` | `RawFileIO.pwrite` с caller opts | высокий | исправлено: retention prefix trim больше не делает прямой `:file.pwrite` | Проверить на node1 под retention: `hidx headerPatch`, `retention_index`, `index_write HELD`. |
| HOT-HIDX-REWRITE | `lib/sesame_dvr/storage/hour_index_hidx.ex` | full rewrite `.hidx` | `RawFileIO.write/rename` | средний | `covered` при наличии `io_lane`; retention передаёт `:retention_index` | Оставить, но проверять, что все production callers передают opts с `io_lane`. |
| HOT-CIDX-PWRITE | `lib/sesame_dvr/storage/camera_index_cidx.ex` | `.cidx` pwrite/rewrite | `RawFileIO.pwrite/write/rename` | средний | `covered` при наличии `io_lane` от materializer | Оставить. Проверить метриками после изменения границ permit. |
| DELETE-RETENTION | `lib/sesame_dvr/retention/delete_queue.ex` | file/dir delete | `RawFileIO.rm/rm_batch/rm_rf` с `delete_io_opts` | низкий | `covered`: есть `io_lane` и `io_volume` | Оставить. |
| DELETE-ORPHANS | `lib/sesame_dvr/archive/orphans.ex` | orphan file/dir delete | `File.rm`, `System.cmd("rm", "-rf")`, fallback `File.rm_rf` | высокий при запуске orphan cleanup | `bypass`: удаляет мимо DeleteQueue/DiskIoScheduler | Подружить с Retention Planner/DeleteQueue: planner обнаруживает orphan dirs, delete queue физически удаляет. |
| DELETE-FAILOVER-BACKUP | `lib/sesame_dvr/failover/backup_cleanup.ex` | удаление backup/archive segment files | `File.rm` | средний/высокий при failover cleanup | `bypass`: может удалять реальные archive files | Перевести физическое удаление в DeleteQueue либо `RawFileIO` с delete lane. |
| WRITE-FAILOVER-REPAIR | `lib/sesame_dvr/failover/repair.ex` | download/write recovered segment | `RawFileIO.write/append/rename` без `io_lane` | средний/высокий при repair | `bypass`: repair пишет archive-like файлы | Передавать background/repair lane и canonical volume. |
| STARTUP-BENCH-CLEANUP | `lib/sesame_dvr/storage/archive_storage.ex` | очистка benchmark dirs при старте | `File.rm_rf` | средний/низкий | `bypass`, но startup-only | При необходимости ограничить через DeleteQueue или native batch delete; не главный hotpath. |
| FILE-CONTRACT-HELPERS | `lib/sesame_dvr/ingest/file_contract.ex` | write/copy/commit/move helpers | `RawFileIO.*` без opts, `File.cp` | средний, если появится production caller | Проверено: сейчас в `lib/` явных production callers не найдено, в основном tests/helpers | Добавить opts или guard, чтобы будущий production caller не писал мимо gateway. |
| CONFIG-WRITER | `lib/sesame_dvr/config/writer.ex` | atomic config write | `File.mkdir_p/write/rename/rm` | низкий | `bypass`, control-plane | Можно оставить или перевести на control-plane lane для единообразия. |
| RUNTIME-TUNING-ENV | `lib/sesame_dvr/runtime_tuning.ex` | persist startup env | `File.write/rename/rm` | низкий | `bypass`, explicit admin action | Можно оставить; archive spikes не объясняет. |
| WEB-CONFIG-ENV | `lib/sesame_dvr/web/config_controller.ex` | env-file update | `RawFileIO.mkdir_p/write` без `io_lane` | низкий | `bypass`, explicit admin action | При желании перевести на control-plane lane. |
| STATIC-IMAGE | `lib/sesame_dvr/streams.ex` | static image persist | `File.mkdir_p/write/rename/rm` | низкий | `bypass`, admin/user action | Можно оставить; archive spikes не объясняет. |
| FFPROBE-CACHE | `lib/sesame_dvr/camera/ffprobe_store.ex` | ffprobe cache persist | `File.mkdir_p/write/rename/rm` | низкий/средний | `bypass`, cache/config storage | Можно перевести на control-plane lane, но не archive hotpath. |
| LICENSE-CACHE | `lib/sesame_dvr/license_renewal.ex` | license/cache file write | прямой file write | низкий | `bypass`, control-plane | Оставить или control-plane lane. |
| ONVIF-EVENT-STORE | `lib/sesame_dvr/onvif/event_store.ex`, `lib/sesame_dvr/onvif/motion_event_range_store.ex` | append/trim/delete event logs и camera-level motion ranges | `RawFileIO`/stream rewrite через `io_lane: :onvif_event_log` | низкий/средний | `scheduled`, low-priority background/native-gateway class | Закрыто: ONVIF event/range writes больше не обходят DiskIoScheduler. |
| HISTORY-METRICS | `lib/sesame_dvr/system_metrics_history.ex` | write/append/rewrite history | `RawFileIO.write/append/rename` без `io_lane` | низкий/средний | `bypass`, periodic UI/history IO | Перевести на log/control lane, если хотим единый IO accounting. |
| HISTORY-BITRATE | `lib/sesame_dvr/stream_bitrate_history.ex` | write/append/rewrite bitrate history | `RawFileIO.write/append/rename` без `io_lane` | низкий/средний | `bypass`, periodic UI/history IO | То же. |
| FAILOVER-EVENT-STORE | `lib/sesame_dvr/failover/event_store.ex` | failover event store persist | `RawFileIO.mkdir_p/write/rename` без `io_lane` | низкий | `bypass`, control/event log | Control/log lane по желанию. |
| ARCHIVE-EXPORT-TMP | `lib/sesame_dvr/archive/export.ex`, `lib/sesame_dvr/web/archive_controller.ex` | tmp mkdir/rm for export/download | `File.mkdir_p`, `File.rm` | низкий | `bypass`, user export temp files | Не hotpath; можно оставить. |
| RETENTION-STARTUP-MARKER | `lib/sesame_dvr/retention/startup_cleanup.ex` | runtime marker write/remove | `RawFileIO.write/rm` без `io_lane` | низкий | `bypass`, startup/shutdown marker | Можно оставить; не archive hotpath. |
| PREVIEW-GENERATOR-CLEANUP | `lib/sesame_dvr/previews/generator.ex` | cleanup failed preview outputs | `File.rm` | низкий/средний при массовых preview failures | `bypass`, но только error cleanup | При необходимости заменить на `RawFileIO.rm(..., preview opts)`. |
| STORAGE-MIGRATION-COPY | `lib/sesame_dvr/storage/migration.ex` | copy migrated file | `File.cp` после `RawFileIO.mkdir_p` | средний при ручной/служебной миграции | `bypass`, не regular hotpath | Если миграция может идти на production volumes под нагрузкой, добавить scheduler/background lane. |
| LEGACY-CATALOG-MIGRATION | `lib/sesame_dvr/storage/legacy_global_catalog_migration.ex` | rename legacy catalog | `RawFileIO.rename` без `io_lane` | низкий | `bypass`, one-shot migration | Оставить или background lane для чистоты accounting. |
| VOLUME-WRITE-STATE | `lib/sesame_dvr/storage/volume_write_state.ex`, caller `storage/volume_manager.ex` | persist volume cursors | `RawFileIO.write/rename` без `io_lane` в current caller | низкий | `bypass`, cursor persist | Если станет виден в idle IO, добавить low-priority control lane. |
| GLOBAL-CATALOG | `lib/sesame_dvr/storage/global_catalog.ex`, caller `storage/archive_index_writer.ex` | write legacy global catalog | `RawFileIO.write/rename` с `raw_io_opts` | низкий | `covered` когда legacy hot updates включены; сами updates по умолчанию выключены | Оставить; legacy/global catalog не должен влиять на новый hotpath. |
| FFPROBE-TMP-CLEANUP | `lib/sesame_dvr/camera/ffprobe.ex` | cleanup ffprobe stderr tmp | `File.rm` | низкий | `bypass`, temp diagnostic file | Можно оставить. |
| DIRECT-INGEST-WRITE | `native/sesame_dvr_native/src/lib.rs` | direct archive data write | direct native write with `ArchiveWrite` permit | средний | `gateway-only`: намеренно не через BEAM scheduler | Оставить; смотреть NativeIoGateway metrics. |
| DIRECT-INGEST-COMMIT | `native/sesame_dvr_native/src/lib.rs` | native archive commit/rename | direct native commit with `ArchiveCommit` permit | средний | `gateway-only`: покрыто NativeIoGateway | Оставить; приоритеты уже должны быть weighted, не strict. |
| PREVIEW-TIMELAPSE | `lib/sesame_dvr/preview*`, `lib/sesame_dvr/timelapse/*` | preview/timelapse index/media writes | `RawFileIO` с `:preview` / `:timelapse` opts | низкий | `covered` по inspected paths | Оставить. |

## Порядок дальнейшей проверки

1. Проверить live metrics после фикса `.hidx`: `hidx append`, `hidx patch`, `hidx rewrite`, `index_write HELD`, NativeIoGateway wait/held по volume.
2. После этого заняться физическими delete bypass: `DELETE-ORPHANS`, `DELETE-FAILOVER-BACKUP`, `WRITE-FAILOVER-REPAIR`.
3. Control-plane/log/history bypass перевести только если нужна полная прозрачность графиков или если они покажут заметный вклад в idle CPU/IO.

## Почему control-plane bypass не главный подозреваемый

`config/writer.ex`, `runtime_tuning.ex`, `streams.ex` static image, `ffprobe_store.ex`, ONVIF/failover/history logs могут писать напрямую или через `RawFileIO` без `io_lane`, но их частота и объём обычно малы по сравнению с:

- записью archive segments;
- обновлением HourIndex на каждый segment;
- retention prefix trim;
- delete queue;
- camera/volume materialization.

Поэтому их надо держать в списке для порядка. После фикса `.hidx` следующий практический слой - физический delete bypass.
