# Реализация durable index queue journal

Дата: 2026-06-04.

Обновление 2026-06-05: направление изменено. Отдельная глобальная архитектура
`IndexWal + in-memory overlay + отдельный compactor` признана нецелевой для
production multivolume. Вместо этого нужно доработать стабильную legacy-схему
`ArchiveIndexQueue` / `ArchiveCatalogQueue` / retention index queue:

- на каждый storage volume писать append-only durable mutations рядом с этим
  volume;
- существующие queues продолжают batch/coalesce и materialize текущие
  `HourIndex` / `CameraIndex` / `VolumeIndex`;
- после успешной materialization queue двигает volume-local checkpoint;
- compacted prefix durable queue подчищается через trim/rotate;
- после restart queue replay'ит только незачекпоинченный хвост и продолжает
  обычную materialization;
- прежний global `IndexWal`, read overlay, WAL-first bypass и отдельный
  compactor должны быть удалены из active code path.

Новая цель - не заменить legacy indexes новой индексной базой, а добавить
durable crash-recovery журнал к уже работающим legacy очередям без общего WAL
диска, без multi-GB overlay и без параллельного source of truth.

## Новый TODO: volume-local durable queue

### Целевая схема

```text
segment/retention event
  -> append durable mutation в journal конкретного volume
  -> enqueue в существующую legacy queue
  -> batch/coalesce как сейчас
  -> materialize HourIndex/CameraIndex/VolumeIndex
  -> checkpoint journal offset
  -> trim/rotate compacted journal prefix
```

### Что нужно сделать вместо global IndexWal

- Добавить общий низкоуровневый append-only journal primitive:
  - length-prefixed records;
  - tolerant replay до последней валидной записи;
  - checkpoint file per journal;
  - trim/rotate compacted prefix;
  - optional fsync policy.
- Разместить journal per volume, например:
  - `<volume>/.sesame-dvr/index-queue/hour/shard-*.log`;
  - `<volume>/.sesame-dvr/index-queue/catalog/shard-*.log`;
  - `<volume>/.sesame-dvr/index-queue/retention/shard-*.log`.
- Интегрировать journal в existing queues:
  - `ArchiveIndexQueue` journal'ит segment registrations до batch flush;
  - `ArchiveCatalogQueue` journal'ит hierarchy updates до delayed flush;
  - `Retention.IndexMutationQueue` journal'ит tombstone/index feedback до
    materialization.
- Replay после restart должен восстанавливать pending queue state из
  незачекпоинченного хвоста.
- Checkpoint должен двигаться только после успешной записи соответствующих
  `HourIndex` / `CameraIndex` / `VolumeIndex`.
- Удалить прежний global `SesameDvr.Storage.IndexWal` active path:
  - supervision children;
  - env/runtime tuning fields `SESAME_DVR_INDEX_WAL_*`;
  - read overlay hooks в `CameraIndex` / `VolumeIndex` / timelapse indexes;
  - catalog/retention WAL bypass;
  - separate WAL compactor worker и dashboard/status секции.

### TODO: общий Disk IO Scheduler вместо разрозненных writers

Цель - не переносить всю индексную бизнес-логику в native, а ввести единый
диспетчер disk IO, который не даёт metadata/index/delete/timelapse операциям
конкурировать с archive media write без контроля.

- Ввести общий `DiskIoScheduler` с priority lanes:
  - `archive_write` - высокий приоритет, existing native ingest/movenc path;
  - `archive_index_hour` - durable hour index/journal writes;
  - `catalog_camera_index` и `catalog_volume_index` - coalesced низкоприоритетные
    metadata writes;
  - `retention_index` - tombstone/delete index feedback;
  - `delete_file` / `delete_dir` - bounded physical delete workers;
  - `timelapse` / `preview` - низкий приоритет и отдельные лимиты.
- Лимитировать concurrency per volume, а не только глобально:
  - archive media write не должен ждать пачку catalog/retention metadata flush;
  - на volume должен быть ограничен одновременный metadata writer/delete lane;
  - dir/file deletes должны учитывать текущий archive write pressure.
- Первый безопасный этап: оставить merge/encode индексной логики в BEAM, но
  отдавать финальные blocking file operations (`tmp write`, `rename`, `unlink`,
  `rmdir`, возможно `fsync/fdatasync`) в native IO queue с метриками и
  backpressure.
- Не делать бесконечную async-очередь для archive media bytes: native ingest
  уже пишет media в Rust/FFmpeg, и при отставании диска там нужна backpressure,
  а не накопление видео-байт в памяти.
- Dashboard должен показывать IO queue по типам и volume:
  queued/active, wait ms, write/unlink ms, bytes/files/sec, throttled/paused
  из-за archive write pressure.
- После появления scheduler можно постепенно объединять `ArchiveCatalogQueue` и
  `Retention.IndexMutationQueue` на уровне coalesced logical mutations, чтобы
  одним проходом обновлять `CameraIndex`/`VolumeIndex` и для добавлений, и для
  tombstone/delete.

### Статус реализации `io-scheduler`

Обновление 2026-06-06:

- Создан `SesameDvr.DiskIoScheduler` как supervised BEAM scheduler с priority
  lanes и permit/backpressure моделью. Важно: первый этап не создаёт
  бесконечную async queue и не буферизует archive media bytes. Caller ждёт
  permit и выполняет blocking IO сам, поэтому при перегрузе диска давление
  возвращается в существующие очереди, а не превращается в рост памяти.
- Scheduler fail-open, если он не запущен. Это нужно для unit tests,
  maintenance scripts и частичных supervision trees: `DiskIoScheduler` не
  является durability source of truth и не должен ломать индексный write path
  при отсутствии полного приложения.
- Подключены первые blocking lanes:
  - `archive_index_hour` вокруг `HourIndex.upsert_segments` в
    `FileContract.register_archive_segment_group`;
  - `catalog_camera_index` вокруг `ArchiveIndexWriter.upsert_hours_with_stats`
    в catalog hierarchy flush path;
  - `retention_index` вокруг retention tombstone/upsert mutations и volume sync;
  - `delete_file` / `delete_dir` вокруг physical delete workers в
    `Retention.DeleteQueue`.
- `SystemMetrics.snapshot/1` теперь публикует `diskIoScheduler` со сводкой
  `queued/active`, lane limits, per-lane wait/run ms и per-volume counters.
- Dashboard получил отдельную live-секцию `Disk IO Scheduler` на основе
  существующего `/api/system/status`: summary, lanes table и top volumes table.
  Новых опросов и hotpath-сканов для этой секции нет.
- Добавлены scheduler counters и rates: `bytes/files/dirs/ops` totals и
  `*PerSecond` за configurable window (`SESAME_DVR_DISK_IO_RATE_WINDOW_MS`,
  default 60s). Эти counters заполняются только из уже выполненных операций:
  index flush stats, delete worker counters и committed archive segment
  metadata. Новых `stat`/`ls` проходов ради scheduler metrics нет.
- `ArchiveIndexWriter` теперь разделяет `catalog_camera_index` и
  `catalog_volume_index` внутри себя: `CameraIndex.upsert_hours_with_stats`
  и `VolumeIndex.upsert_cameras` получают разные lanes. Внешний wrapper из
  `FileContract` убран специально, чтобы не получить nested permit той же lane
  на том же volume при `max_per_volume=1`.
- `archive_write` пока подключён как дешёвый segment-level signal в
  `ArchiveTargetBroker.register_committed_segment`: один `DiskIoScheduler.record/4`
  на committed segment, bytes берутся из уже переданного
  `segment_byterange.length`. Это не native media write queue и не per-packet
  backpressure hook; сигнал нужен для Dashboard и будущего pressure-aware
  управления delete lanes без риска разогнать BEAM mailbox на packet hotpath.
- `SystemMetricsHistory.sample_from_snapshot/2` сохраняет scheduler rates в
  history JSON (`diskIoArchiveWriteBytesPerSecond`, `diskIoDeleteBytesPerSecond`,
  `diskIo*OpsPerSecond`, active/queued/pressure volumes/throttled). Это даёт
  длительную диагностику без повторного чтения scheduler state на frontend.
- `delete_file` / `delete_dir` теперь реально учитывают `archive_write`
  pressure: если на volume недавно были committed archive segments, scheduler
  применяет отдельные `archive_pressure_max_active` /
  `archive_pressure_max_per_volume` limits. Это намеренно throttle, а не
  pause: под постоянной записью полная остановка deletes снова разгонит backlog
  и риск заполнения дисков. Default:
  - `delete_file`: base `max_active=256`, `max_per_volume=128`, under pressure
    `archive_pressure_max_active=128`, `archive_pressure_max_per_volume=16`;
  - `delete_dir`: base `max_active=4`, `max_per_volume=1`, under pressure
    `archive_pressure_max_active=2`, `archive_pressure_max_per_volume=1`.
  Env overrides:
  `SESAME_DVR_DISK_IO_DELETE_FILE_ARCHIVE_PRESSURE_MAX_ACTIVE`,
  `SESAME_DVR_DISK_IO_DELETE_FILE_ARCHIVE_PRESSURE_MAX_PER_VOLUME`,
  `SESAME_DVR_DISK_IO_DELETE_DIR_ARCHIVE_PRESSURE_MAX_ACTIVE`,
  `SESAME_DVR_DISK_IO_DELETE_DIR_ARCHIVE_PRESSURE_MAX_PER_VOLUME`.
  Dashboard/status показывают `archivePressureThrottled`, чтобы отличать
  обычную очередь от задержки именно pressure-limit'ом.
- В `Retention.DeleteQueue` исправлен важный крайний случай: если batch
  `rm -f` fallback'ится на individual file deletes, он больше не входит
  повторно в `DiskIoScheduler.run(:delete_file, ...)` из уже выданного
  `delete_file` permit. Иначе при жёстком `max_per_volume=1` fallback мог
  сам себя заблокировать.
- `Retention.DeleteQueue.flush/1` теперь является barrier'ом не только для
  физических delete workers, но и для уже отправленного missing-dir index
  feedback: после завершения workers queue вызывает `IndexMutationQueue.flush/0`
  из того же процесса, который делал `IndexMutationQueue.enqueue/1`. Это важно,
  потому что иначе внешний тест/operator мог вызвать `IndexMutationQueue.flush/0`
  из другого процесса и обогнать async cast с tombstone feedback.
- Admin Dashboard получил визуальные history charts для scheduler metrics:
  `Disk IO throughput` (`archive_write` и delete bytes/s),
  `Disk IO operations` (archive files/s, hour/catalog/retention ops/s,
  delete files/dirs/s) и `Disk IO pressure` (active/queued,
  pressure volumes/throttled). Они читают уже существующий
  `/api/system/history`, поэтому не добавляют отдельного polling и не тянут
  scheduler state повторно с frontend.
- `RawFileIO.write/append/rename` получили optional `io_lane` / `io_volume`
  hook. Без opts поведение осталось прежним и fail-open. С opts операция
  берёт permit через `DiskIoScheduler.run/4` и пишет raw operation counters.
  В `DiskIoScheduler` для этого добавлена reentrant защита: если тот же
  процесс уже держит permit для того же lane+volume, вложенный RawFileIO
  выполняется под внешним permit и не может сам себя заблокировать при
  `max_per_volume=1`.
- `RawFileIO.rm/rmdir/rm_rf` теперь покрывают низкоуровневые delete primitives
  тем же optional `io_lane` / `io_volume` hook. `Retention.DeleteQueue`
  использует их в single-file и dir delete paths, поэтому final `unlink` /
  `rm_rf(hour)` идёт через общий RawFileIO contract и reentrant guard. Batch
  `rm -f` для плотных file-delete пачек оставлен отдельной batch-операцией
  внутри одного `delete_file` permit: разворачивать его в N отдельных RawFileIO
  вызовов снова увеличило бы syscall/process overhead и ухудшило бы throughput
  удаления под disk pressure.
- `Retention.Cleaner` sync fallback теперь тоже использует `RawFileIO` для
  финальных `rm`, `rm_rf` и `rmdir` операций. Это важно не только для legacy
  tests: если operator или runtime opts временно вернут `retention_delete_mode`
  в `:sync`, physical delete больше не обходит `delete_file/delete_dir` lanes и
  archive-write pressure limits.
- `ArchiveTargetBroker` live-buffer prune переведён на `RawFileIO` для
  `rm`, `rm_rf` и `rmdir`. Этот cleanup запускается рядом с archive target
  selection, поэтому он особенно не должен удалять файлы напрямую мимо
  `delete_file/delete_dir` pressure limits.
- `Timelapse.Generator` больше не делает финальные `File.write/rename/rm/rm_rf`
  для generated tmp files, chunk index files и sync cleanup напрямую. Native
  export по-прежнему пишет tmp media file сам, но discard/replace/rename/index
  update/delete операции идут через low-priority `timelapse` lane. Это
  сохраняет запрет на BEAM queue per media packet и всё равно закрывает
  разрозненные timelapse writers/deleters.
- Existing index save paths теперь прокидывают raw IO opts в
  `HourIndex` / `CameraIndex` / `VolumeIndex`, retention tombstone/index
  writes, preview indexes, timelapse indexes, volume write-state и legacy
  global catalog. Это ещё BEAM-level primitive, не native media writer:
  archive media bytes по-прежнему не заводятся через GenServer, чтобы не
  создавать packet hotpath и накопление видео в памяти.
- Error cleanup для tmp index/catalog files теперь также использует
  `RawFileIO.rm(..., opts)`, а `CameraIndex.delete_hours` при полном удалении
  empty camera index и `CameraIndex.delete_camera` сохраняют те же opts. Это
  закрывает редкий, но важный consistency gap: write/rename уже шли через lane,
  а cleanup unlink при ошибке или management-delete мог обходить тот же
  scheduler.
- Следующий этап:
  - если потребуется настоящий media write backpressure на уровне scheduler,
    добавлять его в native/Rust как bounded volume-local primitive, а не через
    GenServer call на каждый packet;
  - если live-профиль покажет bottleneck в close/rename/fsync archive media
    path, переносить именно этот native path в bounded volume-local primitive,
    а не добавлять BEAM call на каждый packet.

## Исторический postmortem прежнего IndexWal подхода

Текст ниже фиксирует состояние экспериментальной ветки
`codex/index-wal-compaction`, где проверялась архитектура
`snapshot index + WAL overlay + budgeted compaction`. После решения от
2026-06-05 он оставлен только как postmortem прежнего подхода и больше не
описывает целевую архитектуру.

- Добавлен `SesameDvr.Storage.IndexWal` с sharded append-only WAL.
- WAL mutations имеют stable idempotency identity и replay в `Overlay`.
- Overlay поддерживает разные namespaces для archive, preview и timelapse
  segment mutations.
- Archive read path может читать logical view:
  - `CameraIndex.load_logical/3`;
  - `VolumeIndex.load_logical/2`;
  - `CameraIndex.ranges/3` и `entries_in_range/5` через `index_wal_overlay`.
- `CameraIndex.load_logical/3` и `VolumeIndex.load_logical/2` умеют строить
  logical view даже без snapshot-файла, если нужные данные есть в WAL overlay.
- Tombstone сильнее старого snapshot:
  - `hour_deleted` скрывает старый `CameraIndex` hour;
  - `segment_deleted` скрывает старый `HourIndex` segment.
- WAL replay после restart восстанавливает:
  - WAL-only hour summary;
  - hour tombstone;
  - segment tombstone.
- Retention `IndexMutationQueue` зеркалит в WAL:
  - `hour_deleted`;
  - `segment_deleted`;
  - `hour_summary_upsert`.
- Retention может работать в WAL-first/bypass режиме: при успешном required WAL
  append snapshot tombstone/upsert flush пропускается.
- Retention planner читает `VolumeIndex.load_logical/2`, поэтому expired данные,
  которые уже есть в WAL, но ещё не попали в snapshot после compaction, тоже
  попадают в cleanup plan.
- Missing hour-dir из `DeleteQueue` подтверждается index feedback и доезжает до
  WAL как `hour_deleted`.
- Добавлен budgeted `IndexWal.Compactor` для archive `HourIndex`,
  `CameraIndex` и `VolumeIndex`.
- Compactor materializes preview WAL tail через существующие
  `PreviewHourIndex`/`PreviewCameraIndex` snapshot-файлы.
- Добавлены `TimelapseHourIndex` и `TimelapseCameraIndex`: compactor
  materializes `timelapse_segment_added`/`timelapse_segment_deleted` в
  timelapse hour/camera snapshots, а `timelapse.m3u8` и timelapse cleanup
  читают logical index + WAL overlay.
- Для переходного периода partial timelapse indexes (`scan_complete=false`)
  дополняются scan fallback, чтобы новые WAL/index entries не скрывали старые
  ещё не материализованные timelapse файлы.
- Compactor worker поддерживает replay budgets:
  - `max_overlay_heap_bytes`;
  - `max_replay_record_bytes`;
  - `max_mutations`;
  - `max_hours`;
  - `max_cameras`;
  - `max_shards`;
  - `max_wall_ms`;
  - `max_written_bytes`.
- `max_hours` и `max_cameras` применяются как budget на checkpointable WAL
  prefix: replay останавливается до добавления следующей mutation в overlay, а
  checkpoint двигается только по уже материализованному byte-prefix. Это важно
  для первого включения WAL-first на большом tail: compactor должен сходиться
  несколькими проходами, а не падать `budget_exhausted` и не checkpoint'ить
  нематериализованные часы.
- В sharded WAL этот prefix-budget применяется локально к каждому shard.
  Budget-hit внутри `shard-0000` не должен останавливать обход остальных
  shards, иначе плотный 64-shard узел будет бесконечно compact'ить только
  первый занятый shard. Чтобы это не превратилось в runaway materialization по
  всем 64 shards сразу, worker имеет отдельный `max_shards` и выбирает shards с
  самым большим pending WAL backlog.
- Archive compaction разделяет запись hour snapshots и обновление camera/volume
  snapshots: `HourIndex` materializes per WAL hour key, затем `CameraIndex`
  upserts batching'ом по volume/camera, а `VolumeIndex` sync использует свежие
  `CameraIndex`, которые вернул batch. Это убирает повторный load каждого camera
  index после materialize и сокращает время до checkpoint на плотных 900+
  stream узлах. Внутренний cache не пишется в checkpoint metadata/result.
- `materialized.phase_micros` показывает длительность фаз compactor
  (`archive_hours`, `volume_indexes`, `camera_summaries`, `preview_indexes`,
  `timelapse_indexes`), чтобы следующий live canary сразу показывал, какая
  фаза держит checkpoint.
- После checkpoint усечённого replay (`replay.truncated=true` или
  `compactionKeyBudgetExceeded=true`) worker не делает синхронный
  `IndexWal.refresh_overlay(from_checkpoint: true)`. Такой refresh перечитывает
  весь оставшийся WAL tail внутри WAL GenServer и на плотном первом tail может
  блокировать hot path дольше, чем сама materialization. В `overlayRefresh`
  возвращается `skipped=true, reason=:truncated_replay`; полный refresh
  выполняется на неусечённом проходе, когда compactor догнал tail.
- Default compaction batch для worker и one-shot compactor снижен до 5 hour
  keys / 5 camera keys и дополнительно ограничен `max_shards=8`. На node1 с
  1017 потоками clean-tail canary показал, что 100-key batch даже без refresh
  storm даёт слишком длинные проходы и CPU spikes; 25-key и 10-key batch держат
  WAL backlog в малых MB, но всё ещё дают повторяемые CPU spikes выше live gate.
  Больше batch можно включать только явными
  `SESAME_DVR_INDEX_WAL_COMPACTOR_MAX_HOURS/MAX_CAMERAS/MAX_SHARDS`.
- Compactor worker теперь по умолчанию уважает delete backlog pressure:
  `max_delete_queue_pending=1000`, `resume_delete_queue_pending=250`,
  `pressure_interval_ms=30000`. Это не даёт compactor конкурировать с
  retention delete queue после restart/catch-up. Чтобы WAL tail не рос
  бесконечно, pressure bypass'ится, когда pending WAL backlog достигает
  `128MB` (`SESAME_DVR_INDEX_WAL_COMPACTOR_MAX_PRESSURE_WAL_BACKLOG_BYTES`).
- `IndexWal.append_best_effort/2` имеет отдельный hard cap
  `best_effort_append_timeout_ms=250`. Ingest/retention/timelapse callers могут
  передавать 30s timeout для required write path, но best-effort mirror не должен
  превращаться в multi-second hot path при занятом WAL shard. Direct append теперь
  передаёт оставшийся budget в `Shard.append/3` и в финальный owner call.
- Live supervision не поддерживает in-memory WAL overlay, если read overlay
  выключен: `IndexWal` стартует с `maintain_overlay=false`, а compactor worker с
  `refresh_overlay=false`, когда `SESAME_DVR_INDEX_WAL_READ_OVERLAY=0`. Это
  убирает `Overlay.apply/2` из append hot path во время WAL-first canary, где
  читающий путь всё равно не использует overlay. Явные
  `SESAME_DVR_INDEX_WAL_MAINTAIN_OVERLAY` и
  `SESAME_DVR_INDEX_WAL_COMPACTOR_REFRESH_OVERLAY` могут переопределить fallback.
- Live startup/refresh in-memory overlay теперь bounded отдельно от append path.
  В production supervision `SESAME_DVR_INDEX_WAL_STARTUP_MAX_OVERLAY_HEAP_BYTES`
  по умолчанию равен `1`: startup fail-open быстро останавливает replay на
  первой pending mutation, сбрасывает частичный overlay, публикует
  `overlayReady=false`, считает `walBacklog` по фактическим shard-файлам на
  диске и продолжает запуск приложения без синхронной сборки многогигабайтного
  overlay до HTTP. `SESAME_DVR_INDEX_WAL_REFRESH_MAX_OVERLAY_HEAP_BYTES` имеет
  отдельный default 256 MiB, чтобы последующий compactor refresh мог сделать
  overlay ready, если хвост уже компактный. Частичный overlay не применяется к
  reads и не поддерживается на append, пока полный bounded refresh не завершится
  без `truncated/overlayLimitExceeded/compactionKeyBudgetExceeded`.
- `SESAME_DVR_INDEX_WAL_CATALOG_BYPASS=auto` и retention bypass `auto` теперь
  требуют не только WAL/compactor/read-overlay flags, но и
  `IndexWal.overlay_ready?() == true`. Пока overlay не готов, ingest и retention
  остаются в snapshot режиме; ingest WAL mirror в этом bootstrap-auto состоянии
  по умолчанию выключен, потому что snapshot hour/catalog indexes уже являются
  durable source of truth, а mirror только наращивает хвост WAL быстрее compactor.
  Явные `SESAME_DVR_INDEX_WAL_INGEST_APPEND=required|best_effort|off` и bypass
  `=1` по-прежнему являются force mode для ручных экспериментов.
- `IndexWal.stats/2` собирает per-shard stats параллельно с коротким
  `shard_timeout=100ms`; недоступный shard помечается в `shards` как
  `status="unavailable", timeout=true`, а status/API не ждёт внутренний
  `Shard.stats/2` по 5 секунд.
- После успешной compaction worker может trim'ить compacted WAL tail.
- Compactor worker накапливает `materializedTotals` в stats для live
  диагностики: archive hour/camera/volume writes, preview refreshes,
  materialized timelapse hours и written bytes.
- При materialization `hour_deleted` compactor переиспользует camera index,
  только что сохранённый через `CameraIndex.tombstone_hours_with_index/4`, для
  последующего `VolumeIndex` sync. Это сохраняет прежний safety rule: WAL offset
  двигается только после materialization, но `volume_indexes` phase больше не
  перечитывает с диска те же camera indexes сразу после tombstone write.
- Startup replay WAL ограничивается по heap и record size.
- Retention WAL mirror counters доступны в `IndexMutationQueue.stats/1` и
  history samples:
  - `walMirrorMutations`;
  - `walMirrorHourDeletes`;
  - `walMirrorSegmentDeletes`;
  - `walMirrorHourSummaries`.
- Retention WAL-first counters доступны в `IndexMutationQueue.stats/1`:
  - `walCompactionBypass`;
  - `walCompactionBypassSource`;
  - `walAppendMode`;
  - `walAppendFailures`;
  - `bypassedMutations`.
- `Retention.DeleteQueue` получил отдельный cap на одновременно активные file
  delete tasks: `max_active_tasks` /
  `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_TASKS`. Этот cap ограничивает
  ширину async `rm -f` batches и effective background drain budget, чтобы
  live-настройка `maxWorkers=4` / `maxOpsPerDrain=1000` не превращалась в
  ~1000 file deletes за один metadata burst во время retention catch-up. Manual
  `flush/1` остаётся operator/test escape hatch и не переписывает steady-state
  pacing. Текущие значения видны в stats как `maxActiveDeleteTasks` и
  `effectiveMaxOpsPerDrain`.
- `Retention.DeleteQueue` отдельно ограничивает recursive directory deletes:
  `max_active_dirs` / `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_DIRS`,
  default `1`. Один dir task может удалить целый hour-dir, поэтому он тяжелее
  одного file task; live stats показывает `activeDirDeletes`,
  `maxActiveDirDeletes` и `effectiveMaxDirsPerDrain`.
- Для recursive directory deletes добавлен отдельный per-volume guard:
  `max_active_dirs_per_volume` /
  `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_DIRS_PER_VOLUME`, default `1`.
  Причина не в CPU самого `DeleteQueue`, а в конкуренции `rm -rf(hour)` с
  archive writers за metadata/journal path конкретного диска. Глобальный
  `max_active_dirs` задаёт общий ceiling, а per-volume guard не даёт нескольким
  тяжелым dir deletes одновременно ударить в один storage volume. Если оператор
  сознательно хочет прежнее поведение, его можно включить явным значением `>1`.
- `SystemMetrics.streams.archiveWriting` больше не полагается только на
  `DiskFlowMetrics.archive_commit` cache. Этот cache может быть неполным после
  live runtime perturbation, хотя `/api/streams` уже видит свежие
  `archiveStatus.writing=true` по indexed/latest ingest activity. Snapshot
  теперь считает поток пишущим, если runtime running и есть свежий
  `ingest_stats.lastPacketUnixMs` с обработанными packet/bytes/write counters.
  Это сохраняет `/api/system/status` cheap, но убирает ложный fail benchmark
  gate по `archiveWriting`.
- `Retention.Scheduler` больше не запускает timelapse retention cleanup на
  каждом archive catch-up tick. Один проход всё ещё bounded через
  `retention_timelapse_max_hours_per_volume`, но сам timelapse cleanup теперь
  paced через `retention_timelapse_cleanup_interval_ms` /
  `SESAME_DVR_RETENTION_TIMELAPSE_CLEANUP_INTERVAL_MS`, default `300000`.
  Причина: на node1 при `max_cameras_per_tick=5` archive slice занимал около
  17.6s, а timelapse slice добавлял ещё около 12.3s на каждом tick; при
  volume/delete pressure это конкурировало с physical delete и archive writers.
  Пропущенный tick виден в metrics как `timelapse.cleanupSkipped=1` и
  `timelapse.skipReason=interval`.
- Archive Cleaner budgets, влияющие на размер одной enqueue-порции, теперь
  можно менять через runtime env без пересборки:
  `SESAME_DVR_RETENTION_MAX_EXPIRED_FILES_PER_CAMERA`,
  `SESAME_DVR_RETENTION_MAX_EXPIRED_DIRS_PER_CAMERA`,
  `SESAME_DVR_RETENTION_SUMMARY_CANDIDATE_HOURS`. Env имеет приоритет над
  `Application.get_env/3`, чтобы live tuning после update не требовал RPC-patch
  в процессе.
- Для maintenance/update canary добавлен guard
  `SESAME_DVR_CAMERA_RUNTIME_AUTOSTART=0`. Он запрещает только config-based
  autostart камер при boot/reconciler, но не запрещает явный Runtime Start:
  `RuntimeState` override `started` остаётся сильнее guard. Причина: bulk stop
  хранит `runtimeOverride=stopped` в ETS и этот override теряется при service
  restart; без отдельного guard штатный update поднимает все config-enabled
  камеры до того, как можно продолжить stop-state retention debug или
  ступенчатый запуск 50/100/200/400/600/800/1017 потоков.

## Флаги включения

WAL supervisor выключен по умолчанию:

```text
SESAME_DVR_INDEX_WAL_ENABLED=1
```

Compactor worker тоже выключен по умолчанию:

```text
SESAME_DVR_INDEX_WAL_COMPACTOR_ENABLED=1
```

Read path overlay можно включать точечно через opts:

```elixir
index_wal_overlay: true
```

или глобально:

```text
SESAME_DVR_INDEX_WAL_READ_OVERLAY=1
```

Catalog snapshot flush можно выключать для проверки WAL/compactor режима:

```text
SESAME_DVR_INDEX_WAL_CATALOG_BYPASS=1
```

Более безопасный режим для эксперимента:

```text
SESAME_DVR_INDEX_WAL_CATALOG_BYPASS=auto
```

Для обслуживания узла без автоматического запуска всех config-enabled камер
после restart:

```text
SESAME_DVR_CAMERA_RUNTIME_AUTOSTART=0
```

Этот флаг не заменяет Runtime Stop/Start. Он нужен только как boot/reconciler
guard: ручной `start` через API всё равно выставляет runtime override `started`
и запускает выбранные камеры.

`auto` включает bypass только если одновременно включены:

```text
SESAME_DVR_INDEX_WAL_ENABLED=1
SESAME_DVR_INDEX_WAL_COMPACTOR_ENABLED=1
SESAME_DVR_INDEX_WAL_READ_OVERLAY=1
```

В `ArchiveCatalogQueue.stats/1` видны `walCompactionBypass`,
`walCompactionBypassSource` и `bypassedUpdates`.

Когда catalog bypass реально включён, ingest-регистрация сегмента требует
успешный durable `IndexWal.append`. Без запущенного WAL регистрация вернёт
ошибку, чтобы `ArchiveIndexQueue` мог повторить batch, а не потерять свежий
логический index state.

Для точечной проверки можно принудительно задать режим ingest WAL append:

```text
SESAME_DVR_INDEX_WAL_INGEST_APPEND=required
SESAME_DVR_INDEX_WAL_INGEST_APPEND=best_effort
SESAME_DVR_INDEX_WAL_INGEST_APPEND=off
```

Best-effort mirror timeout отдельно ограничен, даже если caller передал большой
required-path timeout:

```text
SESAME_DVR_INDEX_WAL_BEST_EFFORT_APPEND_TIMEOUT_MS=250
```

Retention snapshot flush можно выключать отдельно от ingest catalog flush:

```text
SESAME_DVR_INDEX_WAL_RETENTION_BYPASS=1
```

Более безопасный режим:

```text
SESAME_DVR_INDEX_WAL_RETENTION_BYPASS=auto
```

`auto` включает retention bypass только если одновременно включены:

```text
SESAME_DVR_INDEX_WAL_ENABLED=1
SESAME_DVR_INDEX_WAL_COMPACTOR_ENABLED=1
SESAME_DVR_INDEX_WAL_READ_OVERLAY=1
```

Режим WAL append для retention:

```text
SESAME_DVR_INDEX_WAL_RETENTION_APPEND=required
SESAME_DVR_INDEX_WAL_RETENTION_APPEND=best_effort
SESAME_DVR_INDEX_WAL_RETENTION_APPEND=off
```

В bypass режиме snapshot flush пропускается только после успешного required WAL
append. Если WAL недоступен или append падает, retention возвращается к
snapshot flush path, чтобы не потерять tombstone/update.

## Текущие ограничения

- WAL compactor поддерживает только известные logical index mutations:
  `segment_added`, `segment_deleted`, `hour_deleted`, `hour_summary_upsert`,
  `camera_summary_upsert`, `preview_added`, `preview_deleted`,
  `timelapse_segment_added`, `timelapse_segment_deleted`.
- Timelapse read/cleanup path уже переведён на logical index, но transition
  fallback на scan сохраняется для partial indexes до полного
  `TimelapseCameraIndex.rebuild/3` по камере/volume.
- Production default пока остаётся snapshot-first: WAL-first ingest catalog и
  retention bypass включаются только флагами.
- Retention по умолчанию всё ещё пишет совместимые retention tombstone
  snapshot-файлы как переходный слой. В экспериментальном режиме это можно
  выключить через `SESAME_DVR_INDEX_WAL_RETENTION_BYPASS=auto`.
- Старый ingest catalog flush path по умолчанию ещё не выключен. Для
  экспериментальной проверки WAL-first режима его можно отключить через
  `SESAME_DVR_INDEX_WAL_CATALOG_BYPASS=auto`.
- Durable ingest WAL append включается только в WAL-first/bypass режиме или
  через явный `SESAME_DVR_INDEX_WAL_INGEST_APPEND=required|best_effort`.
  Обычный snapshot-first production path без `CATALOG_BYPASS=auto` пока остаётся
  best-effort mirror, но bootstrap `CATALOG_BYPASS=auto` с неготовым overlay
  mirror не пишет, чтобы дать compactor догнать старый хвост.
- Для старого ingest mirror хвоста compactor пропускает файловые rewrite не
  только hour index, но и camera/volume hierarchy, если существующие snapshot
  `HourIndex`, merged `CameraIndex` и merged `VolumeIndex` уже покрывают WAL hour
  по generation/summary. Если покрыт только `CameraIndex`, compactor пропускает
  camera rewrite, но всё ещё синхронизирует `VolumeIndex` из уже загруженного
  camera snapshot. Для частичного WAL prefix достаточно, чтобы writer snapshot
  уже содержал все `segment_added` filenames из prefix; парный `hour_summary_upsert`
  в том же compaction batch не обязателен. Deletes/tombstones под этот fast-path не
  попадают.
- На первом большом tail включать read overlay и catalog/retention bypass
  следует только после того, как compactor прошёл до неусечённого refresh.
  Иначе checkpointed prefix уже попадает в snapshot, но in-memory overlay ещё
  содержит старый prefix до финального refresh; это допустимо для staged catch-up,
  но не должно становиться production read режимом без отдельной проверки.
- Live canary надо начинать с чистого или явно сохранённого WAL tail. На node1
  старый экспериментальный mirror tail около 552 MB искажал замер: restart/replay
  создавал CPU/API spikes даже при выключенном compactor. Так как read overlay и
  bypass были выключены, tail был перенесён в
  `/var/dvr/.sesame-dvr/index-wal.disabled-20260603T221025Z`, а source of truth
  оставался в snapshot indexes.
- `/api/system/status` не должен синхронно ждать занятый WAL/compactor/shard
  stats по сотням миллисекунд на каждый процесс. Index WAL snapshot собирается
  параллельно с коротким timeout; если WAL GenServer занят, статус остаётся
  доступным как `processRunning=true, status="timeout"`. Обычный status теперь
  запрашивает compact WAL stats без `shards`; полный per-shard payload остаётся
  opt-in через `debug=1`, `walDetails=1` или `includeIndexWalDetails=1`.
  Retention `indexMutationQueue.shards` тоже hidden-by-default и включается
  через `debug=1`, `retentionDetails=1` или `includeRetentionDetails=1`.
- Для плотных узлов с несколькими delete workers включён отдельный concurrency
  guard: `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_TASKS` ограничивает
  суммарное число active file delete tasks во всех async workers и одновременно
  caps effective background `maxOpsPerDrain`. Значение `0` отключает этот guard;
  default равен `256`.
- Live canary 2026-06-04:
  - `25/25 @ 60s` подтвердил быстрый status и короткие 2.5-3.5s проходы, но
    дал CPU spikes 39-47%.
  - `15/15 @ 30s` держал backlog ниже, но из-за более частых проходов и
    конкуренции с delete queue дал spikes до 75-79% и API до 1.2s.
  - `10/10 @ 60s` с delete pressure gate держал API <0.62s и CPU обычно
    30-36% на 950+ archiveWriting, но compactor корректно не стартовал при
    delete backlog ~3.5k; поэтому нужен WAL backlog override, а не только
    delete-pressure skip.
  - Canary `7963608` с live-safe defaults (`10/10 @ 60s`, pressure 30s,
    backlog override 128MB) подтвердил, что defaults применились и compactor
    запускается через WAL backlog cap даже при delete queue pressure. При этом
    gate провален: `sample_43` дал `/api/system/status` 3.95s,
    `appendAvgUs=11705`, `appendMaxUs=6462588`, после чего `archiveWriting`
    просел ниже 900. Причина не в размере compaction batch: best-effort append
    всё ещё наследовал 30s caller timeout из ingest/retention и direct shard
    append не уважал короткий budget, а stats мог зависать на `Shard.stats/2`.
    Follow-up fix: hard cap `best_effort_append_timeout_ms=250`, budget-aware
    direct shard append и bounded per-shard stats.
  - Canary `669453b` подтвердил, что old hot path с multi-second append закрыт:
    `appendMaxUs` остался около 0.5s вместо 6.4s, `shardStatsTimeouts=0`,
    compaction прошла за 1.77s и backlog reset сработал. Gate всё равно
    провален: обычный `/api/system/status` держался около 1.25-2.02s, CPU
    давал spikes 51/70/78% до первой compaction и 58/67% вокруг неё. Новая
    причина не в direct append, а в том, что frequent status и compactor
    backlog tick тянули полный WAL stats payload с per-shard details. Follow-up
    fix: compact WAL stats по умолчанию в system status и backlog tick, full
    `shards` только по debug/explicit flag.
  - Canary `82f8556` подтвердил compact status fix: обычный status отдаёт
    `hasShards=false`, API держался около 0.22-0.43s вместо 1.25-2.02s,
    первая compaction сбросила backlog примерно `100MB -> 3MB` за 1.14s,
    `archiveWriting` держался около 947-961. WAL-specific gate по API/append
    улучшен, но общий CPU gate всё ещё провален: canary samples давали
    55-79% CPU. Контрольный no-WAL baseline сразу после cleanup на том же
    build тоже давал 64-67% CPU при `archiveWriting` 957-961 и delete queue
    jump до ~15k pending / `activeDeleteTasks=1000`; значит этот CPU fail нельзя
    честно списывать на WAL status path. Следующий замер должен отделять WAL
    canary от retention/delete catch-up baseline или отдельно чинить delete
    queue pressure/backpressure.
  - Canary `95e2f3e` подтвердил compact retention status fix: обычный status
    больше не отдаёт ни `indexWal.wal.shards`, ни
    `retention.indexMutationQueue.shards`; API во время WAL canary держался
    ниже 1s, `archiveWriting` был около 958-962, compaction сбросила WAL backlog
    примерно `134MB -> 2MB` за 1.25s. CPU всё ещё давал spikes 45-53%, и они
    совпадали с jumps delete queue (`activeDeleteTasks` до ~1000). Live env на
    node1 задаёт `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_WORKERS=4` и
    `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_OPS_PER_DRAIN=1000`; без отдельного
    active-task cap один drain мог запускать сотни file delete задач параллельно.
    Follow-up fix: `maxActiveDeleteTasks` guard в `DeleteQueue`.
  - Canary `6da3090` подтвердил первую часть delete queue fix: после restart
    `activeDeleteTasks` больше не превышал 256 вместо прежних ~1000, API держался
    около 0.2-0.8s, `archiveWriting` восстановился до 955-960, WAL backlog
    compacted примерно `128MB -> 5MB` за 1.48s, status оставался compact
    (`walHasShards=false`). Но strict CPU gate всё ещё провален: live
    `maxOpsPerDrain=1000` позволял нескольким 256-task waves пройти подряд в
    одном background drain window, и CPU spikes совпадали с очередными drop'ами
    delete backlog на ~1000 tasks. Follow-up fix: `maxActiveDeleteTasks` теперь
    также caps effective background drain ops; live stats показывает это как
    `effectiveMaxOpsPerDrain`.
  - Canary `7924bd0` подтвердил, что `effectiveMaxOpsPerDrain=256` применяется
    на node1 при live env `maxOpsPerDrain=1000`, и restart baseline держал CPU
    в основном ниже 36% при `archiveWriting > 900`. Но WAL canary всё ещё
    провалил strict CPU gate: spikes появлялись при small `activeDeleteTasks`
    (вероятно recursive dir deletes) и на 10/10 compactor run
    (`129MB -> 4MB`, `lastMs=1885`). Follow-up fix: отдельный dir cap
    `maxActiveDirDeletes=1/effectiveMaxDirsPerDrain=1` и compactor default
    `5/5`. Runtime canary с явными `MAX_HOURS=5/MAX_CAMERAS=5` подтвердил, что
    API/append/archiveWriting остаются в норме, но короткая 30-sample серия не
    дошла до compactor run из-за delete pressure; полноценный post-deploy
    canary должен проверить 5/5 compaction convergence.
  - Canary `6b3b750` проверил эти defaults уже из кода без явных
    `MAX_HOURS/MAX_CAMERAS`: `maxHours=5/maxCameras=5`, 36 samples, stable
    `archiveWriting` минимум 938 при `runtimeOn=1017`, API max 407ms,
    `appendMax=419ms`. Compactor сделал 2 runs; первый сбросил WAL backlog
    примерно `126MB -> 0MB` за 962ms, второй прошёл за 658ms. На compactor run
    CPU/API spikes не повторились, но strict CPU gate всё ещё fail: max CPU
    71.8% на sample 26 при `compactorRuns=0`, `activeDeleteTasks=0`,
    `activeDirDeletes=0`, WAL backlog 117MB; ещё один spike 61.8% был после
    compaction при WAL backlog 14MB. Следующая точка оптимизации — write/ingest
    hot path WAL under 950+ archive writers, а не размер compactor batch.
    Follow-up fix: выключать live overlay maintenance/refresh, пока read overlay
    выключен.
  - Live retention recovery после `94156b4`: агрессивный runtime
    `maxWorkers=32/maxActiveDirDeletes=16/fastDrain=1s` сначала быстро снижал
    backlog, но затем дал `/api/system/status` 3.6-10s и просадку
    `archiveWriting` ниже 900 при низком BEAM CPU. Это подтвердило, что главный
    лимит при write+delete - filesystem I/O/metadata contention, а не
    retention scheduler CPU. Runtime `maxActiveDirDeletes=2` вернул API к
    ~0.24-0.32s и `archiveWriting` к ~946-950, но физическое освобождение места
    стало медленнее входящей записи. Поэтому следующий code fix - не просто
    снижать глобальный dir cap, а распределять recursive deletes по volume через
    `max_active_dirs_per_volume=1`.
  - Во время этой же проверки `/api/system/status` показывал
    `streams.archiveWriting≈460`, а `/api/streams` по `archiveStatus.writing`
    показывал ≈953. Расхождение оказалось в источнике метрики: system snapshot
    считал только `DiskFlowMetrics.archive_writing?`, а stream list учитывал
    свежую runtime ingest activity. Исправление `SystemMetrics` нужно для
    честного live gate; иначе benchmark мог считать 900+ stream условие
    проваленным при реально пишущих потоках.
  - После `713a569` live метрики показали, что новый per-volume dir cap работает,
    но scheduler всё ещё делает слишком дорогие planning bursts: при runtime
    `max_cameras_per_tick=5` один tick дал `archiveMs≈17600`,
    `timelapseMs≈12263`, `deletedFiles≈2087`, `deletedDirs≈89`.
    Следующий hotfix переносит bounded timelapse cleanup из `568b97b` на текущую
    scheduler architecture: timelapse cleanup остаётся bounded, но больше не
    находится в hot path каждого archive catch-up tick.
  - Stop-state WAL/compaction debug 2026-06-04 после остановки всех streams
    (`runtimeOn=0/archiveWriting=0`) показал, что WAL/compactor можно поднять
    runtime без restart сервиса, но старый `trim_compacted` path ломал
    `walBacklog`: при `offset < trim_min_bytes` shard возвращал
    `fileBytes=0/tailBytes=0`, и `IndexWal` затирал internal
    `wal_file_bytes_by_shard`, хотя `shard-*.wal` оставались на диске. Fix:
    skipped trim должен возвращать текущий размер файла как tail, чтобы backlog
    stats не становились ложным empty WAL.
  - В этом же stop-state `maxHours/maxCameras=5/5` безопасен, но слишком медленно
    сходится для catch-up: около 2 KB checkpoint за run при 120-300ms. Runtime
    `50/50` давал около 20 KB за 0.6-1.2s; `200/200` около 80 KB за 2.6-4.5s;
    `500/500` около 202 KB за 5-7s, где основная цена была в
    `materialized.phase_micros.volume_indexes`. Для live write pressure прежние
    5/5 defaults остаются safer, а для maintenance/stop-state нужен отдельный
    профиль compaction batch.
  - Live catalog-bypass canary на `9cb01fc` при `runtimeOn=1017` подтвердил,
    что старый `ArchiveCatalogQueue` backlog уходит: `catalog.pending=0`,
    `walCompactionBypass=true`, `bypassedUpdates` рос, `archiveWriting≈967-973`.
    Но WAL backlog при defaults `5/5` рос примерно `233MB -> 245MB -> 303MB`,
    потому что replay останавливал весь compactor run на первом shard после
    `compactionKeyBudgetExceeded`. Runtime `50/50` только увеличил длительность
    run до `8-11s`, но всё равно checkpoint'ил один shard и не догонял tail.
    Fix: budget-hit теперь shard-local, compactor выбирает top pending shards,
    а отдельный `max_shards` ограничивает общий объём materialization за run.
  - Stop-state delete test после deploy `f2ef0ea` показал отдельный bottleneck:
    крупные file batches удаляются быстро при CPU около 1-5%, но когда остаётся
    только `dir` хвост ниже `fastDrainPending`, очередь чистит его порциями по
    `maxDirsPerDrain` и засыпает на `drainIntervalMs`. Runtime-тюнинг
    `maxDirsPerDrain=240`, `fastDrainPending=1`, `fastDrainIntervalMs=250`
    довёл `pending` до 0 без роста CPU. Durable fix: dir-only backlog должен
    оставаться на fast drain, не увеличивая одновременный `rm -rf` per volume.
  - Follow-up stop-state debug на `cb9e145` показал ещё один хвостовой limiter:
    после запуска `effectiveMaxDirsPerDrain=12` dir workers очередь ждала
    завершения всей волны, прежде чем выдать новый dir budget. Из-за разной
    длительности `rm -rf(hour)` активность деградировала `12 -> 5 -> 1`, хотя
    pending dirs оставались на всех 12 volumes и per-volume slots уже
    освободились. Durable fix: если остался dir-only backlog, dir budget
    исчерпан и появился свободный dir slot, `DeleteQueue` планирует следующий
    fast drain, не дожидаясь `inflight == 0`. Это сохраняет caps
    `maxActiveDirDeletes` / `maxActiveDirDeletesPerVolume`, но держит
    разрешённый параллелизм заполненным.
  - В этом же live-состоянии мешал старый env scheduler backpressure:
    `SESAME_DVR_RETENTION_DELETE_BACKLOG_PAUSE_PENDING=3000`,
    `RESUME_PENDING=1000`, `HARD_PAUSE_PENDING=20000`,
    `DELETE_BACKLOG_CURSOR_CATCHUP_DELAY_MS=60000`. При stop-state и
    `pending≈2311` scheduler уже уходил в `paused/delete_backlog` на 60s, хотя
    физическая очередь ещё активно освобождала место. Runtime maintenance
    workaround для остановленных потоков: временно вернуть thresholds к
    `50000/10000/250000` и короткий catch-up delay, чтобы planner не работал
    волнами. Перед mixed write+delete canary эти значения надо явно выбрать как
    production/backpressure профиль, а не оставлять аварийный stop-state
    профиль молча.
  - Отдельный memory риск нашёлся в `:sesame_dvr_retention_catalog_cache`:
    при short-retention/live cleanup тяжёлые per-camera hour maps занимали
    гигабайты ETS. Cache патчится после retention mutations
    (`:deleted_hours` + удаление часов из `:camera` entry), но переиспользование
    между полными cursor pass не должно быть обязательной оптимизацией для
    инстансов с retention порядка 80 минут. Добавлен hard-limit
    `SESAME_DVR_RETENTION_CATALOG_CACHE_MAX_BYTES` (default 2 GiB) и batch
    `SESAME_DVR_RETENTION_CATALOG_CACHE_PRUNE_BATCH`: при превышении лимита
    сначала удаляются expired heavy entries, затем тяжёлые `:camera` /
    `:deleted_hours` entries, оставляя дешёвые `:known_camera` summaries.
    TTL-prune переведён с `:ets.match_object` на `:ets.select_delete`, чтобы не
    копировать большие values из ETS в process heap.
  - Staged start 2026-06-04 после возврата production delete/runtime profile
    показал два отдельных наблюдения, которые нельзя смешивать:
    `runtimeOn/archiveWriting/API/retention` могут выглядеть нормально, пока
    `storageArchiveWriteBytesPerSecond` уже провалился. При `runtimeOn=900`
    до диагностического окна archive commit rate был около `265-305 MB/s`,
    затем после серии тяжёлых `ingest_profile?cpu=aggregate&cpuSampleIntervalMs=1000`
    появились status gaps/timeouts и history упал до `105 MB/s`, затем
    `63-73 MB/s` при `archiveWriting≈839-849`. Дальнейшие 1000/1017 runtime
    держали `archiveWriting≈923-949`, но прямые дельты
    `diskFlow.archiveWrittenBytes` были только около `148-163 MB/s`. Откат
    хвоста обратно к 800 runtime стабилизировал API/retention, но archive rate
    сразу не вернулся к прежним `~280-305 MB/s`; позже он плавно разогнался до
    `~180-222 MB/s`. Вывод для benchmark gate: `archiveWriting >= 900` сам по
    себе не доказывает, что запись успевает; нужно дополнительно смотреть
    `diskFlow.archiveWrittenBytes` delta/history `storageArchiveWriteBytesPerSecond`
    и трактовать эту метрику как скорость закрытых/скоммиченных archive
    segments, а не мгновенный `write(2)` throughput.
  - В этом же окне dashboard начал показывать `Ingest 0%`, хотя live `ps` по
    `dvr:*` native threads давал около `1990 core%` (`~31%` host CPU на 64
    ядрах). Причина была не во frontend: `/api/system/history` реально писал
    `ingestCpuPercent=0.0`, а весь service CPU попадал в `BEAM other`.
    Aggregate sampler в `IngestProfiler` считал native CPU как дельту общей
    суммы jiffies по текущему набору `dvr:*` threads. При churn native threads
    эта сумма может уменьшиться: старый thread с большим accumulated CPU уже
    исчез, новый thread появился с маленьким счётчиком. Старый код превращал
    отрицательную дельту в `0`, кэшировал этот `0`, и dashboard рисовал ложный
    провал. Durable fix: хранить `by_tid` в aggregate sample и считать только
    положительные per-TID deltas для threads, присутствующих в двух соседних
    samples; если matched threads нет, использовать cached summary/unknown, а
    не изобретать ноль. Это сохраняет дешёвый aggregate path без per-stream
    `/proc` walk и не маскирует реальный CPU как `BEAM other`.

## TODO: снятие текущих ограничений

- Оформить registry известных WAL operations: для каждой mutation должен быть
  явный контракт `validate -> replay -> materialize -> checkpoint scope`.
  Неизвестные operations не должны trim'иться молча: в `required` режиме append
  должен отклоняться, а в compactor tail должен оставаться не checkpointable до
  появления поддержанного materializer.
- [x] Добавить полноценный timelapse index вместо scan-backed playback path:
  materialize `timelapse_segment_added` и `timelapse_segment_deleted` в
  timelapse hour/camera index, перевести `timelapse.m3u8` и timelapse retention
  cleanup на logical index + WAL overlay, а scan оставить как audit/shadow
  fallback на переходный период.
- Перевести ingest catalog в WAL-first режим: durable WAL append должен стать
  обязательным перед ack index update, append failure должен приводить к retry
  или backpressure, а не к silent best-effort mirror. После проверки включать
  `SESAME_DVR_INDEX_WAL_CATALOG_BYPASS=auto` как основной production path.
- Перевести retention tombstones в WAL-first режим: `hour_deleted`,
  `segment_deleted` и `hour_summary_upsert` должны писаться в WAL required mode,
  planner/readers должны работать по logical view, а совместимые snapshot
  tombstone-файлы должны остаться только как rollback/rebuild compatibility.
- Сменить production default поэтапно: mirror mode -> read overlay shadow
  compare -> required WAL append -> ingest/retention bypass auto -> WAL-first
  default -> snapshot flush только как emergency/rebuild path.
- Перед отключением snapshot-first fallback добавить эксплуатационные gates:
  `walAppendFailures == 0`, compaction tail/lag не растут, restart replay
  укладывается в budgets, logical index совпадает со scan/snapshot audit,
  retention delete/index deltas сходятся, rollback на snapshot-first не теряет
  индексное состояние.

## Live-проверка 2026-06-04: full runtime после `adbb3a7`

- Сервер обновлён на `adbb3a7ee342-20260604191747Z`
  (`elexir-webrtc`, `Add indexed catalog rebuild mode`). Update smoke прошёл
  без failures; rollback target сохранён на предыдущий `ff2ea900118c`.
- После рестарта runtime WAL compactor поднялся с дефолтами
  `maxShards=8`, `trimWal=true`. Первый run успел стартовать до runtime patch и
  занял `63227 ms` (`40 hours`, `80 mutations`, `8 files`). Повторно применён
  временный live-профиль `max_shards=2`, `trim_wal=false`; следующий run занял
  `2429 ms` (`10 hours`, `20 mutations`, `2 files`) без trim timeout.
  Вывод: shard starvation исправлен, но production default `8 shards + trim`
  всё ещё слишком тяжёлый для full-write pressure; durable fix должен либо
  делать trim условным/дешёвым, либо снижать дефолт compactor parallelism.
- При `runtimeOn=1017`, `archiveWriting≈970`, `DeleteQueue.pending=0`,
  `ArchiveCatalogQueue.pending=0` CPU держался около `70%+` host CPU. Cached и
  aggregate `/api/system/ingest_profile` показали `nativeThreadCpuPercent`
  порядка `3900-4100 core%` на 64 ядрах. `ArchiveTargetWait` был только
  `~0.2-0.3 s/s`, то есть гипотеза про блокировку Native на `ArchiveBroker`
  не подтверждается как главный bottleneck.
- Основной hotpath сейчас в native direct archive packet loop:
  `totalPacketProcessMsPerSecond≈125-150k`,
  `totalWritePacketMsPerSecond≈110-140k`,
  `totalDirectReorderMsPerSecond≈112-140k`; direct archive открывает порядка
  `190-200` сегментов/сек на весь узел. Эти значения не равны CPU напрямую
  (часть `inputRead` - wall wait), но они показывают, где проходит массовая
  работа на каждом packet tick.
- Минимальный native hotpath patch:
  1. В `write_direct_archive_packet_with_time_base` больше не вызываем
     `segment.octx.stream(mapped)` на каждый пакет. Output time base уже
     фиксируется после `write_header_with` в `segment.output_time_bases`, и в
     течение открытого сегмента не меняется.
  2. Для single-output-stream сегментов (типичный video-only RTSP) оставляем
     one-packet delay для расчёта duration по следующему DTS, но пишем
     предыдущий packet напрямую, без `BinaryHeap` watermark path. Multi-stream
     audio/video path оставлен прежним, потому что он нужен для физически
     близкого interleave AAC и video.
  Это не меняет формат архива и не отключает timestamp/duration guards; оно
  убирает лишнюю работу на каждом packet tick.
- Диагностическая правка для Dashboard/API: когда `/api/system/ingest_profile`
  работает в `cached`/`aggregate` режиме, строки потоков не имеют per-stream
  `cpuPercent`. В этом случае сортировка теперь использует суммарную stage
  pressure (`packetProcess`, `writePacket`, `directReorder`, segment open/close,
  `ArchiveTargetWait`), а уже потом packet rate. Иначе таблица "Нагрузка по
  потокам" могла выводить наверх поток с большим packet rate, но не самый
  дорогой native path.

## Live-проверка 2026-06-05: `667ecc2` и direct mux diagnostics

- Сервер обновлён на `667ecc284063-20260604200042Z`
  (`elexir-webrtc`, `Use direct archive reorder only as fallback`). Update
  smoke прошёл без failures; rollback target сохранён на
  `99b2fa7fa353-20260604195129Z`. После рестарта повторно применён временный
  live-профиль WAL compactor: `max_shards=2`, `trim_wal=false`.
- Benchmark:
  `/var/lib/sesame-dvr/benchmarks/wal-live-667ecc2-20260604T201152Z.json`.
  Короткий результат: `streams=970/1017 writing`, `memPct=25.5`,
  `serviceRSS≈5.25 GB`, `nativeRSS≈1.41 GB`, `maxApiSeconds=0.976`,
  `hostCpuPercentAvg=47.9`. Retention/delete за окно benchmark не отставал:
  `deleteFailures=0`, `indexFailures=0`, `deletePending` оставался низким,
  физически удалено `≈45.8 GB`, `12753 files`, `575 dirs`.
- Rerun после rollback обратно на `667ecc2`:
  `/var/lib/sesame-dvr/benchmarks/wal-live-667ecc2-rerun-20260604T210228Z.json`.
  Результат воспроизводит тот же gate split: `streams=974/1017 writing`,
  `memPct=26.62`, `maxApiSeconds=0.882`, `hostCpuPercentAvg=46.48`.
  Retention/delete снова не отставал: `deleteFailures=0`, `indexFailures=0`,
  `retentionRpcPendingMax=26`, физически удалено `≈57.1 GB`, `2521 files`,
  `742 dirs`, `retentionIndexNetHoursDelta=-545`. Это закрепляет вывод:
  при текущей архитектуре главный незакрытый gate - CPU native/direct archive
  path, а не API latency, RAM или physical delete throughput.
- Gate status после `667ecc2`: API `<1s`, RAM на коротком окне без явной
  утечки, retention/delete без backlog; CPU gate не закрыт (`47.9%` против
  цели `<=36%`). Значит оптимизация `ArchiveBroker`/WAL/delete уже не главный
  ограничитель, следующий bottleneck всё ещё в native direct archive packet/mux
  path и/или связанных syscalls.
- Обнаружен диагностический gap: native stats и
  `FFmpegIngest.decode_stats/1` уже отдавали `directMuxMode`,
  `directReorderFallbacks`, `directReorderFallbackMaxGapUs`, но
  `IngestProfiler.normalize_stats/1` эти поля отбрасывал. Из-за этого
  `/api/system/ingest_profile` и Dashboard показывали `directMuxMode=null` и
  нельзя было понять, действительно ли `667ecc2` держит поток в fast mux path
  или быстро уходит в reorder fallback.
- Минимальный fix: сохранить `directMuxMode` и fallback counters в
  `IngestProfiler`, добавить `directReorderFallbacksPerSecond`,
  `directMuxModes` summary и max fallback gap в `ingest_profile`, а в Dashboard
  вывести отдельную карточку `Direct mux`. Это не добавляет новых обходов
  файлов, камер или `/proc`; используются только counters, уже лежащие в
  runtime ingest stats, собранных для существующей секции `Ingest CPU`.
- Сервер обновлён на `af9721eca265-20260604202950Z`
  (`Expose direct mux fallback ingest metrics`). Live `/api/system/ingest_profile`
  подтвердил, что текущая нагрузка не уходит в fallback:
  `directMuxModes={"fast":984}`, `totalDirectReorderFallbacksPerSecond=0`,
  `directReorderFallbackMaxGapMs=0`. Все `984` running streams в profile были
  `copyAudio=false`, значит активный hotpath - video-only/single-stream direct
  archive mux, а не AAC interleave/reorder.
- Benchmark:
  `/var/lib/sesame-dvr/benchmarks/wal-live-af9721e-20260604T203915Z.json`.
  Результат: `streams=973/1017 writing`, `memPct=25.45`,
  `serviceRSS≈4.81 GB`, `nativeRSS≈0.59 GB`, `maxApiSeconds=0.862`,
  `hostCpuPercentAvg=52.7`. Retention/delete за окно benchmark успевал:
  `deleteFailures=0`, `indexFailures=0`, физически удалено `≈56.7 GB`,
  `30046 files`, `650 dirs`, `retentionDeletePendingMax=659`. CPU gate всё
  ещё не закрыт.
- Следующий диагностический patch разделяет старый `directReorderNs` на buckets:
  `directMuxSingleStreamNs`, `directMuxFastMultiStreamNs`,
  `directMuxReorderFallbackNs`. Причина: после `667ecc2` old
  `directReorderNs` оборачивает и single-stream fast write, и multi-stream fast
  write, и fallback flush. Название `reorder` больше не описывает реальную
  работу; без split buckets Dashboard заставляет искать fallback, которого на
  live node уже нет. Новый split переиспользует тот же `Instant` вокруг mux
  write и не добавляет второй таймер в per-packet hotpath.
- Сервер обновлён на `a2181d1216a8-20260604205123Z` (`Split direct mux
  ingest timing metrics`). Live `/api/system/ingest_profile` при
  `archiveWriting≈967/1017` показал: `directMuxModes={"fast":975}`,
  `totalDirectMuxSingleStreamMsPerSecond≈148.4k`, `muxN=0`, `fallback=0`,
  `totalDirectReorderFallbacksPerSecond=0`. Значит текущий CPU bottleneck -
  не reorder fallback и не multi-stream AAC interleave, а обычный video-only
  single-stream `Packet::write()` через movenc.
- На реальном archive segment проверены `movflags`: текущий
  `+frag_keyframe+empty_moov+default_base_moof+skip_trailer` пишет несколько
  внутренних `moof/mdat` fragments внутри одного HLS segment; режим
  `+frag_custom+empty_moov+default_base_moof+skip_trailer` даёт один
  `moof/mdat` на segment. Так как `open_direct_archive_segment` и rotation уже
  выравнивают HLS segment boundary по video keyframe, дополнительный
  `frag_keyframe` внутри segment не нужен для границы HLS, но заставляет movenc
  чаще flush'ить fragments на keyframes.
- Добавлен canary-флаг
  `SESAME_DVR_DIRECT_ARCHIVE_FRAGMENT_MODE=segment`: он меняет movflags только
  для live direct archive ingest path на `frag_custom`, оставляя default
  `keyframe` и не меняя static-image/timelapse/export writers. Флаг читается на
  `open_direct_archive_segment`, то есть не добавляет per-packet работу. В
  `/api/system/ingest_profile`/Dashboard протянут `directMp4FragmentMode` и
  summary `directMp4FragmentModes`, чтобы canary было видно без чтения systemd
  env.
- Live baseline `667ecc284063-20260604200042Z` был повторно установлен и
  проверен после rollback: `archiveWriting≈970-975/1017`, API
  `≈0.54-0.85 s`, delete queue без опасного backlog, но host CPU оставался
  высоким. Old ingest profile на этой сборке показывал
  `totalDirectReorderMsPerSecond≈132k` без split-полей fragment mode, поэтому
  дальше проверялся canary build.
- Сервер обновлён на `a4677385bb1a-20260604213624Z` с env
  `SESAME_DVR_DIRECT_ARCHIVE_FRAGMENT_MODE=segment`. На fresh archive segment
  физически проверено, что `frag_custom` пишет один fragment на HLS segment:
  `moov=1`, `moof=1`, `mdat=1`. Live profile подтвердил canary:
  `directMuxModes={"fast":969..985}`,
  `directMp4FragmentModes={"segment":969..985}`,
  `totalDirectMuxSingleStreamMsPerSecond≈37k-86k` против `≈148k` на
  `a2181d`. Значит fragment canary реально снижает native mux wall time, но
  сам по себе ещё не закрывал CPU gate: manual benchmark
  `/var/lib/sesame-dvr/benchmarks/wal-live-a467738-segment-frag-manual-20260604T221709Z.json`
  дал `cpuAvg≈50.1%`, `cpuMax≈56.3%`, `apiMaxMs=783`,
  `deletePendingMax=0`.
- Official `scripts/sesame-dvr-build-benchmark.sh` на live node в этом прогоне
  завис до создания report/log и был остановлен без перезапуска DVR service;
  для доказательной точки использован ручной server-local benchmark теми же
  API/status/profile метриками.
- Следующий runtime/config canary был сделан без изменения кода: глобальный
  `segmentDuration` временно поднят с `4` до `8` секунд, backup конфига:
  `/var/lib/sesame-dvr/config.json.bak-segment-duration-4-to-8-20260604T222544Z`.
  После bulk stop/start всех `1017` потоков manual benchmark
  `/var/lib/sesame-dvr/benchmarks/wal-live-a467738-segment-frag-seg8-manual-20260604T223020Z.json`
  при `archiveWriting=973..975/1017` показал `cpuAvg≈32.9%`,
  `cpuMax≈42.6%`, `apiAvgMs=302`, `apiMaxMs=480`,
  `deletePendingMax=0`, `indexPendingMax=46`, `serviceBeamRss≈8.1 GB`.
  Ingest profile в конце: `directMuxModes={"fast":982}`,
  `directMp4FragmentModes={"segment":982}`,
  `nativeThreadCpuPercent≈1619`, `totalPacketProcessMsPerSecond≈15.6k`,
  `totalWritePacketMsPerSecond≈10.9k`,
  `totalDirectMuxSingleStreamMsPerSecond≈10.9k`,
  `directSegmentOpenMsPerSecond≈379`,
  `directSegmentCloseMsPerSecond≈4135`. Это указывает, что оставшийся высокий
  CPU был связан не с delete/index очередями, а с частотой segment close/movenc
  и файловой churn-нагрузкой; удвоение segment length резко снижает её.
- После live-проверки `frag_custom` перестал быть canary-only и стал production
  default для direct archive MP4 writer. Явный rollback/opt-out оставлен через
  `SESAME_DVR_DIRECT_ARCHIVE_FRAGMENT_MODE=keyframe` или `frag_keyframe`.
  Причина default-а: direct archive сам закрывает HLS segment на video keyframe
  boundary, поэтому внутренние fragments на каждом keyframe не добавляют HLS
  совместимости, но воспроизводимо увеличивают `Packet::write()`/movenc close
  стоимость на 900+ потоках.
- Сервер обновлён на `e6813056b849-20260604224050Z`, после чего env
  `SESAME_DVR_DIRECT_ARCHIVE_FRAGMENT_MODE=segment` удалён
  (`/var/lib/sesame-dvr/sesame-dvr.env.bak-remove-fragment-mode-20260604T224839Z`).
  Live `/api/system/ingest_profile` без env подтвердил новый default:
  `directMp4FragmentModes={"segment":981}`.
- Post-restart benchmark
  `/var/lib/sesame-dvr/benchmarks/wal-live-e681305-segment-default-seg8-manual-20260604T225448Z.json`
  был намеренно признан не steady-state: после restart WAL compactor вернулся к
  default `maxShards=8`, `trimWal=true`, один run занял `≈69s`, начал блокировать
  WAL append (`Archive index queue failed ... index_wal_append_exit timeout`) и
  дал `cpuAvg≈65.7%`, `apiMaxMs=1180`, `deletePendingMax=4598`. Это не
  опровергает fragment default, а показывает, что WAL compactor default сам
  небезопасен под full-write pressure.
- Durable fix для этого restart-regression: production default compactor снижен
  до `maxShards=2`, `trimWal=false`. Trim остаётся явным runtime/env opt-in,
  пока cheap/pressure-aware trim не доказан отдельно. Дополнительно stats
  compactor теперь JSON-safe: timeout/error tuples из trim/refresh/lastError
  stringified перед попаданием в public stats. Иначе PATCH
  `/api/system/runtime-tuning` мог применить state patch, но ответить `500`,
  потому что `Jason` не умеет encode raw tuple вроде
  `{:exit, {:timeout, {GenServer, :call, ...}}}`.
- После отдельного требования проверить `667ecc2` сервер был снова откатан на
  `667ecc284063-20260604200042Z`. Без durable WAL defaults первый compactor run
  снова занял `≈67s` при `maxShards=8`, `trimWal=true` и дал
  `lastTrimResult=timeout`. Runtime patch `max_shards=2`, `trim_wal=false`
  применился фактически, но `GET/PATCH /api/system/runtime-tuning` на этой
  старой сборке начал отвечать `500` из-за raw tuple в snapshot; это
  подтверждает необходимость JSON-safe stats fix из `abab63f`.
- Benchmark `667ecc2` после runtime-safe WAL:
  `/var/lib/sesame-dvr/benchmarks/wal-live-667ecc2-runtime-wal-safe-steady-20260604T232734Z.summary.json`.
  При `runtimeOnMin=1017`, `writing=968..972`, `deletePendingMax=0`,
  `walLastDurationMaxMs=2689` сборка всё равно не прошла gate:
  `cpuAvg≈50.8%`, `cpuMax≈68.0%`, `apiMaxMs=1531`,
  `rss≈6.4..9.7 GB`. Это закрепляет: `667ecc2` не является финальным
  кандидатом даже если WAL вручную обезопасить.
- Сервер возвращён на `abab63f28146-20260604230513Z`. Fresh restart без runtime
  WAL patch подтвердил durable defaults: `maxShards=2`, `trimWal=false`;
  env `SESAME_DVR_DIRECT_ARCHIVE_FRAGMENT_MODE` отсутствует, то есть direct
  archive использует кодовый default `segment`.
- Post-restart `abab63f` сначала попал в retention catch-up: planner slice
  `5` камер находил десятки GB старых hour dirs за tick, а DeleteQueue
  физически чистил их с высоким I/O pressure. В этот период CPU spikes
  объяснялись не WAL и не ArchiveBroker: `deleteQueue.pending` пилообразно
  рос/дренился, `activeDirDeletes` был до `4`, `perf` оказался недоступен
  (`/proc/sys/kernel/perf_event_paranoid=4`), а `top` показывал высокий
  `iowait`/kernel writeback.
- Для изоляции ingest hotpath были сделаны только runtime diagnostics:
  временно снижались `deleteQueue maxWorkers/maxActiveDirs`, затем
  `retention_max_cameras_per_tick`, затем catch-up delays поднимались до
  `600000ms`. Эти изменения не признаны финальными: после диагностики
  `POST /api/system/runtime-tuning/reset` восстановил delete queue env
  (`maxWorkers=8`, `maxActiveDirs=4`, `maxActiveTasks=512`), WAL остался на
  кодовых `2/false`, process env canary
  `SESAME_DVR_DIRECT_ARCHIVE_FRAGMENT_MODE=keyframe` удалён. Уже
  запланированный delayed tick был сброшен ручным `send(pid, :tick)`.
- Calm benchmark `abab63f` при retention/delete idle:
  `/var/lib/sesame-dvr/benchmarks/wal-live-abab63f-retention-delayed-calm-20260605T000854Z.summary.json`.
  Условия: `runtimeOnMin=1017`, `writing=959..962`,
  `deletePendingMax=0`, `apiMaxMs=729`, `walLastDurationMaxMs=2524`,
  `directMuxModes={"fast":937}`, `directMp4FragmentModes={"segment":937}`.
  Gate всё равно провален по CPU: `cpuAvg≈63.1%`, `cpuMax≈81.6%`.
  Ingest summary в конце: `totalDirectMuxSingleStreamMsPerSecond≈116k`,
  `totalWritePacketMsPerSecond≈115.6k`, `totalPacketProcessMsPerSecond≈125.6k`,
  `totalArchiveTargetAvgWaitMs≈1.6`, `fallback=0`. Значит текущий незакрытый
  bottleneck после `abab63f` - не retention/delete, не WAL, не ArchiveBroker и
  не reorder fallback, а video-only single-stream direct MP4 `Packet::write()`
  / movenc write path под full stream load.
- Дополнительная OS-диагностика в том же окне: `vmstat`/`mpstat` показывали
  сотни MB/s `bo`, порядка `1M` context switches/s и CPU, доминирующий в
  kernel/system time. Пример `mpstat 1 5`: среднее `usr≈12%`, `sys≈40%`,
  `soft≈5%`, `iowait≈4%`, `idle≈39%`. `pidstat -t` показывал, что множество
  `dvr:*` native ingest threads потребляют в основном `%system` по нескольку
  процентов каждый. `strace -c` на отдельных hot threads видел в основном
  `futex`, `poll/recvfrom` и небольшое число `write/writev`, а `perf` недоступен
  из-за `perf_event_paranoid=4`. Практический вывод: следующий шаг должен
  снижать syscall/context-switch pressure на per-stream native path или давать
  более точную встроенную диагностику вокруг native loop, потому что внешним
  perf сейчас подтвердить flamegraph нельзя.
- Важное уточнение к более раннему успешному
  `a467 + segmentDuration=8` benchmark: тот результат больше нельзя считать
  финальным доказательством прохождения CPU gate. На свежем `abab63f` при том
  же `segmentDuration=8` и `fragmentModes=segment` спокойный замер без
  retention всё равно дал `cpuAvg≈63%`. Следующий fix должен целиться уже в
  per-packet single-stream mux/write cost или в причину резкой разницы между
  ранним `directMuxSingleStream≈10.9k` и текущими `≈100k+` ms/s.
- По отдельному требованию сервер 2026-06-05 повторно обновлён на
  `667ecc284063-20260604200042Z`. Первый update/smoke был осложнён тем, что
  release поднял BEAM node, но приложение `:sesame_dvr` не было автоматически
  started; ручной release RPC `Application.ensure_all_started(:sesame_dvr)`
  восстановил API, затем повторный update прошёл штатный smoke. На этой старой
  сборке пришлось runtime-патчем снова выставить WAL compactor в safe profile
  `max_shards=2`, `trim_wal=false`, потому что кодовых durable defaults там ещё
  нет.
- Live status на `667ecc2` после safe WAL patch: `runtimeOn=1017`,
  `archiveWriting≈967..968`, `deleteQueue.pending=0`, retention `ok`,
  WAL `maxShards=2`, `trimWal=false`, но CPU остаётся высоким
  (`≈55..75%` в коротких проверках). Ingest/OS профиль показывает, что текущий
  dominant cost не ArchiveBroker wait (`≈1ms`) и не retention/delete, а native
  ingest threads с большим system/kernel time (`mpstat` видел `sys≈57%`,
  `soft≈5%`), поэтому `667ecc2` не является финальным кандидатом.
- Для следующей live-проверки добавлен диагностический canary
  `SESAME_DVR_FFMPEG_NIF_RTSP_TRANSPORT=udp|tcp`. Production default
  намеренно остаётся `tcp`: много RTSP-камер и routed-сетей завязаны на
  interleaved TCP. `udp` нужен только как явный runtime canary, чтобы отделить
  kernel/network pressure RTSP/TCP от cost MP4 mux/write path. Новые stats
  прокидывают `rtspTransport` в per-stream ingest profile и агрегируют
  `rtspTransports` в summary; для не-RTSP sources поле остаётся пустым, чтобы
  Dashboard не показывал ложный `tcp`.
- `ecae9461d9a8-20260605011035Z` собран, запушен в `elexir-webrtc` и установлен
  на `sesamedvr-node1.apsny.camera`. Smoke прошёл, rollback target сохранён на
  `667ecc284063-20260604200042Z-20260605T003939Z`. После update:
  `runtimeOn=1017`, обычно `archiveWriting≈966..973`, WAL compactor держит
  durable safe profile `maxShards=2`, `trimWal=false`, API probes с самого
  сервера держались в `≈0.5..0.97s`.
- После startup fail-open fix `7289f7d` live API снова поднимался быстро с
  `overlayReady=false`, но WAL tail продолжал расти до `≈3.1GB`: default
  `maxShards=2/maxHours=5` checkpoint'ил только килобайты-десятки килобайт за
  run. Runtime canary `maxHours/maxCameras=50`, `maxShards=2`, `trimWal=false`
  подтвердил, что простое увеличение key budget не является достаточным fix:
  один run занял `≈11.7s`, materialized `100` hours и checkpoint'ил только
  `≈123KB`. Главная цена была не replay, а повторный index I/O в materialization,
  поэтому compactor получил cache tombstoned camera indexes между
  `CameraIndex.tombstone_hours*` и `VolumeIndex` sync. Это не fast-checkpoint:
  WAL offset не продвигается без materialization, потому что при
  `walCompactionBypass=false` WAL остаётся mirror, но append всё равно может
  опережать snapshot flush.
- После `d4b4c5c` live canary показал, что cache снял прежний bottleneck
  `materialized.phase_micros.volume_indexes`, но dominant phase стала
  `archive_hours`: `50/50/maxShards=2` всё ещё занимал `≈11.1..11.4s`, при этом
  `volume_indexes` упал до сотен миллисекунд, а `archive_hours` держался около
  `≈11s`. Причина: при `walCompactionBypass=false` ingest snapshot path уже
  сделал durable `HourIndex.upsert_segments(...)`, а WAL содержит mirror
  `segment_added/hour_summary_upsert` с `metadata.source=:ingest`. Compactor
  теперь не переписывает такой hour index повторно, если writer-specific
  snapshot уже существует и его segments/summary покрывают logical WAL view.
  Это безопасно только для covered snapshot: retention tombstones/deletes и
  WAL-only additions по-прежнему требуют materialization перед checkpoint.
  В `materialized` добавлен счётчик `snapshot_covered_hour_indexes`; он должен
  расти на live, если новый fast-path реально снимает `archive_hours`.
- Первая live-проверка fast-path на `c53f601` с runtime `50/50/maxShards=2`
  подтвердила covered режим: `snapshot_covered_hour_indexes=100`,
  `saved_hour_indexes=0`, checkpointed prefix `≈144KB`, `archive_hours≈5.9s`,
  `volume_indexes≈0.88s`. Это лучше прежних `≈11s`, но всё ещё дорого из-за
  двойного чтения hour index: общий `load_or_empty_hour_index` плюс writer-only
  load для validation. Следующий локальный шаг убирает это: covered candidate
  сначала грузит writer-specific snapshot один раз, применяет overlay к нему и
  только при полном совпадении segments/summary/generation пропускает save;
  любой miss падает в старый materialization path.
- После restart retention catch-up нашёл большой backlog устаревших dirs.
  Чтобы отделить delete pressure от ingest hotpath, временно был выставлен
  runtime-only backlog pause
  `pause_pending=1`, `resume_pending=1`, `cursor_catchup_delay_ms=600000`.
  Planner перестал добавлять новые cursor slices, а DeleteQueue физически
  дренировал уже поставленные задачи до `pending=0`, удалив `≈453 GB`. После
  измерений временный patch восстановлен на live env values
  `15000/3000/5000`, process env canary удалён, scheduler разбужен ручным
  `:tick`. После восстановления planner снова добавлял slices:
  `pending` поднимался до `≈5981`, но затем быстро дренировался до сотен задач;
  то есть delete queue не зависает, но retention catch-up сам создаёт CPU spikes.
- RTSP UDP canary проверен и откатан. Механически важно: env надо держать в
  `udp`, пока реально стартуют native ingest threads; bulk start завершается
  раньше, чем все потоки успевают прочитать env. Проверенные уровни:
  `≈82 UDP`, затем `≈273 UDP`, затем `≈533 UDP`; после каждого batch env
  возвращался в `tcp`, чтобы будущие случайные restarts не уходили в UDP.
  Пакетный поток после стабилизации оставался нормальным (`≈22..24k packets/s`),
  но CPU gate не закрылся. При `≈533 UDP / ≈436 TCP` `mpstat 30x10` показал
  average `usr≈16.2%`, `sys≈24.1%`, `soft≈5.8%`, `iowait≈1.8%`; status CPU
  держался `≈44..50%`. Per-transport split тоже не подтвердил выигрыш UDP:
  на срезе `≈534 UDP` TCP давал `process≈1.92 ms/packet`,
  `write≈1.57 ms/packet`, а UDP `process≈2.06`, `write≈1.78`.
  Поэтому UDP не является фикс-кандидатом для production default; все UDP
  canary streams перезапущены обратно под TCP, итоговый `rtspTransports={"tcp":969..973}`.
- Текущий незакрытый bottleneck после `ecae946`: при 1017 runtime streams,
  `≈970` writing, deleteQueue `pending≈0..сотни`, WAL safe и RTSP TCP default
  средний CPU всё ещё выше целевых `36%`. ArchiveBroker wait остаётся низким
  (`≈0.8..1.4ms`), reorder fallback `0`, fragment mode `segment`. Следующий
  fix должен целиться не в RTSP transport, а в native ingest packet/write path:
  `Packet::write()`/direct MP4 mux, syscall/context-switch pressure, либо
  снижение per-packet work без потери архивной целостности.
- Следующая диагностическая правка добавляет `directOutputWriteNs` в native
  direct archive stats и выводит его как `directOutputWriteMsPerSecond` /
  `totalDirectOutputWriteMsPerSecond` в `/api/system/ingest_profile`,
  Dashboard и history snapshot. Старый `writePacketNs` намеренно оставлен как
  широкий счётчик: он включает timestamp normalization, duration/reorder
  bookkeeping и вызов direct mux helper. Новый счётчик стоит только вокруг
  фактического `Packet::write()` / `write_interleaved()` внутри direct archive
  path, включая flush/drain при close segment. Это нужно, чтобы следующий live
  замер разделил две причины высокого CPU: наша Rust-обвязка вокруг packet loop
  или сама работа FFmpeg movenc/syscall write path. Счётчик не добавляет
  сканов, IPC или дополнительных `/proc` чтений; на packet hot path это один
  `Instant` и один relaxed atomic add вокруг уже выполняемого write.

## Проверочные контракты

Основные тесты:

```text
mix test test/sesame_dvr/storage/index_wal_test.exs
mix test test/sesame_dvr/retention
mix test test/sesame_dvr/system_metrics_history_test.exs
```

На момент последней проверки проходили:

```text
mix test test/sesame_dvr/storage/index_wal_test.exs -> 65 tests, 0 failures
mix test test/sesame_dvr/timelapse/generator_test.exs \
  test/sesame_dvr/retention/scheduler_test.exs \
  test/sesame_dvr/web/system_controller_test.exs \
  test/sesame_dvr/ingest/archive_index_queue_test.exs \
  -> 81 tests, 0 failures
mix test -> 934 tests, 0 failures
mix test test/sesame_dvr/retention/delete_queue_test.exs -> 25 tests, 0 failures
mix test test/sesame_dvr/retention/delete_queue_test.exs \
  test/sesame_dvr/storage/index_wal_test.exs \
  -> 89 tests, 0 failures
mix test test/sesame_dvr/retention/delete_queue_test.exs \
  test/sesame_dvr/ingest/archive_index_queue_test.exs \
  test/sesame_dvr/retention/scheduler_test.exs \
  test/sesame_dvr/web/system_controller_test.exs \
  test/sesame_dvr/storage/index_wal_test.exs \
  -> 154 tests, 0 failures
mix test test/sesame_dvr/retention/delete_queue_test.exs -> 29 tests, 0 failures
mix test test/sesame_dvr/retention/delete_queue_test.exs \
  test/sesame_dvr/retention/scheduler_test.exs \
  test/sesame_dvr/web/system_controller_test.exs \
  -> 83 tests, 0 failures
mix test test/sesame_dvr/ingest_profiler_test.exs -> 8 tests, 0 failures
mix test test/sesame_dvr/system_metrics_history_test.exs -> 7 tests, 0 failures
cargo fmt --check (native/sesame_dvr_native) -> ok
cargo test direct_archive_reorder --lib (native/sesame_dvr_native) -> 2 passed
mix test test/sesame_dvr/ingest_profiler_test.exs -> 10 tests, 0 failures
cargo test --lib (native/sesame_dvr_native) -> 109 tests, 0 failures
mix test test/sesame_dvr/ingest_profiler_test.exs \
  test/sesame_dvr/system_metrics_history_test.exs -> 17 tests, 0 failures
mix test test/sesame_dvr/ingest_profiler_test.exs \
  test/sesame_dvr/web/system_controller_test.exs \
  test/sesame_dvr/system_metrics_history_test.exs -> 59 tests, 0 failures
cargo fmt --check (native/sesame_dvr_native) -> ok
cargo test direct_archive_reorder --lib (native/sesame_dvr_native) -> 2 passed
cargo test --lib (native/sesame_dvr_native) -> 111 tests, 0 failures
mix test test/sesame_dvr/ingest_profiler_test.exs \
  test/sesame_dvr/web/system_controller_test.exs \
  test/sesame_dvr/system_metrics_history_test.exs -> 59 tests, 0 failures
cargo fmt --check (native/sesame_dvr_native) -> ok
cargo test direct_archive_fragment_mode --lib (native/sesame_dvr_native) -> 2 passed
cargo test direct_archive_reorder --lib (native/sesame_dvr_native) -> 2 passed
cargo test --lib (native/sesame_dvr_native) -> 113 tests, 0 failures
mix format --check-formatted lib/sesame_dvr/native/ffmpeg_ingest.ex \
  lib/sesame_dvr/ingest_profiler.ex \
  test/sesame_dvr/ingest_profiler_test.exs -> ok
mix test test/sesame_dvr/ingest_profiler_test.exs \
  test/sesame_dvr/web/system_controller_test.exs \
  test/sesame_dvr/system_metrics_history_test.exs -> 59 tests, 0 failures
cargo fmt --check (native/sesame_dvr_native) -> ok
mix test test/sesame_dvr/ingest_profiler_test.exs \
  test/sesame_dvr/system_metrics_history_test.exs -> 17 tests, 0 failures
cargo test direct_archive_fragment_mode --lib (native/sesame_dvr_native) -> 3 passed
cargo test direct_archive_reorder --lib (native/sesame_dvr_native) -> 2 passed
cargo test --lib (native/sesame_dvr_native) -> 114 tests, 0 failures
mix format --check-formatted lib/sesame_dvr/storage/index_wal/compactor_worker.ex \
  lib/sesame_dvr/storage/index_wal/compactor.ex \
  test/sesame_dvr/storage/index_wal_test.exs -> ok
mix test test/sesame_dvr/storage/index_wal_test.exs -> 69 tests, 0 failures
mix test test/sesame_dvr/runtime_tuning_test.exs \
  test/sesame_dvr/web/system_controller_test.exs -> 47 tests, 0 failures
mix test test/sesame_dvr/storage/index_wal_test.exs \
  test/sesame_dvr/runtime_tuning_test.exs \
  test/sesame_dvr/web/system_controller_test.exs -> 116 tests, 0 failures
mix test test/sesame_dvr/ingest/ffmpeg_nif_producer_test.exs \
  test/sesame_dvr/ingest_profiler_test.exs \
  test/sesame_dvr/web/system_controller_test.exs -> 60 tests, 0 failures
mix format --check-formatted lib/sesame_dvr/ingest/ffmpeg_nif_producer.ex \
  lib/sesame_dvr/ingest_profiler.ex \
  lib/sesame_dvr/native/ffmpeg_ingest.ex \
  test/sesame_dvr/ingest/ffmpeg_nif_producer_test.exs \
  test/sesame_dvr/ingest_profiler_test.exs -> ok
cargo fmt --check (native/sesame_dvr_native) -> ok
cargo test rtsp_input_options --lib (native/sesame_dvr_native) -> 5 passed
cargo test --lib (native/sesame_dvr_native) -> 117 tests, 0 failures
mix format --check-formatted lib/sesame_dvr/ingest_profiler.ex \
  lib/sesame_dvr/system_metrics_history.ex \
  test/sesame_dvr/ingest_profiler_test.exs -> ok
mix test test/sesame_dvr/ingest_profiler_test.exs \
  test/sesame_dvr/system_metrics_history_test.exs \
  test/sesame_dvr/web/system_controller_test.exs -> 59 tests, 0 failures
cargo fmt --check (native/sesame_dvr_native) -> ok
cargo test --lib (native/sesame_dvr_native) -> 117 tests, 0 failures
```

### Live-наблюдение 2026-06-05: startup overlay и хвост WAL

- Снимок с `b3e5916 Expose direct archive output write timing` показал опасный startup path:
  при `SESAME_DVR_INDEX_WAL_READ_OVERLAY=1` процесс мог строить большой in-memory
  overlay до поднятия HTTP/API. В stacktrace top process был
  `SesameDvr.Storage.IndexWal.replay_overlay -> replay_open_file_overlay ->
  stream_decode_records -> Overlay.apply/2`.
- На текущем live build `ef8531c8b0c8-20260605052718Z` startup уже fail-open:
  `startupMaxOverlayHeapBytes=1`, `overlayReady=false`, `overlayLimitExceeded=true`,
  сам `IndexWal` занимал около 6.6 MB heap. HTTP `:3000` поднят, `:sesame_dvr`
  находится в `Application.started_applications()`. Большой `memory.current`
  в cgroup был в основном page cache: около 5.5 GB anon против около 13 GB file cache.
- Оставшийся tail: `walBacklog.pendingBytes` около 4.3 GB. Авто-compactor с
  live-safe defaults `maxShards=2`, `maxHours=5` checkpoint-ит только несколько
  KB на shard, потому что WAL перемешан по большому числу `{volume,camera,hour}`.
- Разовый replay-probe без materialize на 2 shard показал масштаб:
  `maxHours=5` -> около 14 KB complete prefix, `maxHours=50` -> около 175 KB,
  `maxHours=200` -> около 669 KB. При `maxHours/maxCameras=1000` и
  `maxMutations=1000` replay занял около 30 ms и дал около 873 KB complete prefix,
  но materialize занял около 28 s, почти полностью в фазе `archive_hours`.
- Причина текущего bottleneck: для snapshot-covered ingest mirror хвоста compactor
  в основном не пишет новые hour files (`207/222` hour были snapshot-covered в
  live-прогоне), но повторно делает мелкие `CameraIndex.load` / `VolumeIndex.load`
  проверки покрытия hierarchy. Исправление: кешировать hierarchy coverage indexes
  в пределах одного compaction run и экспонировать counters
  `hierarchy_*_loads/cache_hits` в `materialized`.
- Следующий live-срез на `d78c9e08d3ae-20260605055958Z` показал, что текущий top
  prefix WAL уже не ingest mirror, а retention tail: первые records были
  `hour_deleted`, затем плотная пачка `segment_deleted` по одному часу. Старый
  replay budget считал `hour_deleted` обычным hour key, поэтому первые несколько
  tombstone часов съедали весь `maxHours=5`, compactor checkpoint-ил только
  десятки KB и даже не доходил до плотной `segment_deleted` пачки. Это нельзя
  чинить простым увеличением `maxHours`, потому что тот же лимит защищает
  дорогие `segment_added/segment_deleted` materialization runs под write pressure.
- Добавлен отдельный prefix budget для archive `hour_deleted`:
  `max_delete_hours` / `SESAME_DVR_INDEX_WAL_COMPACTOR_MAX_DELETE_HOURS`, default
  `50`. Обычный `maxHours=5` остаётся лимитом для дорогих non-delete hour keys,
  а retention tombstones могут пройти дальше по checkpointable prefix и открыть
  следующую плотную delete-пачку. В `replay` stats добавлены
  `compactionDeleteHourKeys` и `maxCompactionDeleteHourKeys`, чтобы было видно,
  какой именно лимит остановил проход. Если `IndexWal.replay/2` вызывается
  напрямую со старым `%{max_hours, max_cameras}`, `max_delete_hours` остаётся
  равным `max_hours`, то есть backward-compat поведение сохраняется вне
  compactor worker.
- Post-deploy benchmark `e865232` прошёл live gate (`hostCpuPercentAvg=31.36`,
  `maxApiSeconds=0.962`, `969/1017 writing`, retention delete `204GB`, failures
  `0`), но WAL tail всё равно рос: retention snapshot writer уже не bypass'ил
  snapshot (`walCompactionBypass=false`), однако default retention mirror
  продолжал писать best-effort WAL (`walMirrorMutations=75077`,
  `walMirrorSegmentDeletes=67651`). Для bootstrap-auto это лишняя durable debt:
  snapshot path уже является source of truth, overlay ещё не ready, а compactor
  вынужден догонять хвост, который сам же retention продолжает наращивать.
- Поэтому retention mirror получает тот же bootstrap rule, что ingest mirror:
  если глобальные WAL bootstrap flags включены (`WAL_ENABLED`, `COMPACTOR`,
  `READ_OVERLAY`), но `IndexWal.overlay_ready?() == false`, default
  `RETENTION_APPEND` становится `:disabled` даже при
  `walCompactionBypassSource="default"`. Если `RETENTION_BYPASS=auto` / option
  `:auto` дал `*:auto_disabled`, действует тот же fallback. Явные
  `SESAME_DVR_INDEX_WAL_RETENTION_APPEND=best_effort|required|off` и option
  `index_wal_append` остаются force-mode и не переопределяются этим fallback.
- Проверен, но отклонён вариант ускорить bootstrap через default
  `ArchiveCatalogQueue` flush window `60s/120s` при
  `CATALOG_BYPASS=auto && overlay_ready? == false`. На live restart build
  `4ea4df0` это резко подняло metadata I/O: queue успела сделать `161` catalog
  flush, `≈19k` hierarchy upserts, API sample доходил до `≈5.4s`, CPU держался
  около `60-68%`, retention `DeleteQueue.pending` вырос до `≈11k`, один WAL
  compactor run занял `≈69s`. Runtime window был сразу возвращён на
  `600s/1200s`, а durable code change откатывается. Вывод: catalog hierarchy
  lag действительно связан с WAL checkpoint progress, но лечить его частыми
  full-load catalog flushes нельзя; нужен более точный checkpoint/coverage
  механизм или отдельный controlled maintenance режим.
- Live watch на `f41958a339e6-20260605075031Z` с `1017` runtime-on потоками
  подтвердил, что текущий CPU gate провален не startup overlay и не retention
  mirror: за 18 server-local samples `archiveWriting=901..965`, API max
  `770ms`, service RSS `6.01 -> 6.10GB`, delete queue быстро догоняла
  (`pending=0..2258`), но CPU avg был `66.45%`. В это окно WAL tail почти не
  двигался (`4164.5 -> 4164.4MB`), а `ArchiveCatalogQueue` оставался
  `walCompactionBypassSource=env:auto_disabled`, то есть bootstrap-auto не
  bypass'ил snapshot hierarchy из-за `overlayReady=false`.
- Runtime canary без restart отложил только hierarchy snapshot flush:
  `ArchiveCatalogQueue.update_runtime(%{catalog_flush_delay_ms: 3600000,
  catalog_force_flush_ms: 7200000, catalog_flush_max_updates: 0})`. После
  завершения active flush `flushRunning=false`, `pending≈11.4k`, API max
  `940ms`, delete queue оставалась без failures и в среднем физически удаляла
  больше, чем писалось (`write≈362MB/s`, `delete≈481MB/s`). CPU avg упал до
  `48.04%`, но strict gate `<=36%` всё ещё не закрыт. Вывод: catalog hierarchy
  waves являются существенной частью CPU pressure, но оставшийся постоянный
  snapshot `HourIndex.upsert_segments` в `ArchiveIndexQueue` всё ещё держит
  ingest/index hot path слишком дорогим.
- Durable follow-up для этого слоя: когда `SESAME_DVR_INDEX_WAL_CATALOG_BYPASS=auto`
  дал `*:auto_disabled` при включённых `WAL_ENABLED`, `COMPACTOR` и
  `READ_OVERLAY`, `ArchiveCatalogQueue` теперь по умолчанию использует
  maintenance window `1h/2h` и `catalog_flush_max_updates=0`. Это не включает
  WAL-first reads и не теряет durable hour snapshot source: `HourIndex` остаётся
  источником истины, а Camera/Volume hierarchy - rebuildable cache. Explicit
  `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS`,
  `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS` и
  `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_UPDATES` продолжают
  переопределять этот bootstrap default.
- Следующий вывод по CPU: после снятия hierarchy flush pressure оставшийся hotpath
  - это не native write и не retention delete сама по себе, а частый snapshot
  `HourIndex.upsert_segments` внутри `ArchiveIndexQueue`. При 900-1000 активных
  потоках очередь постоянно берёт по одному свежему segment registration на
  `{volume,camera,hour}` и переписывает `.hour_index.*.term`; параллельный
  retention/delete только усиливает competition за BEAM/FS. Чтобы убрать эту
  работу из массового ingest/retention hotpath без переключения на unsafe
  `wal_only`, добавлен per-key debounce hour snapshot flush:
  `SESAME_DVR_ARCHIVE_INDEX_HOUR_FLUSH_DELAY_MS`. Production default остаётся
  `0`, но в WAL bootstrap-auto disabled состоянии (`CATALOG_BYPASS=auto`,
  `WAL_ENABLED`, `COMPACTOR`, `READ_OVERLAY`, `overlayReady=false`) default теперь
  `30s`. Ручные `ArchiveIndexQueue.flush/1` и `drain_once/1` принудительно
  сбрасывают накопленное, так что shutdown/ручная диагностика не ждут debounce.
  В stats добавлены `hourFlushDelayMs`, `pendingKeys`, `dueKeys`,
  `oldestPendingAgeMs`. Rollback: env `SESAME_DVR_ARCHIVE_INDEX_HOUR_FLUSH_DELAY_MS=0`
  или откат одного commit.
