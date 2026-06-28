# TODO: native actual-state engine для HourIndex/CameraIndex и retention

Дата создания: 2026-06-26.

Цель: заменить набор частично пересекающихся BEAM-кешей и очередей вокруг
`*.hidx` / `*.cidx` единым actual-state слоем, который является источником
свежего состояния головы и хвоста архива для записи, retention, playback/status
и materializer-ов.

## Почему это нужно

Сейчас свежесть archive state размазана между несколькими сущностями:

- `*.hidx` на диске;
- `*.cidx` на диске;
- full `HourIndexCache`;
- delta/actual-state `HourIndexCache`;
- `CameraIndexCache`;
- retention catalog workset/changed-hour/negative caches;
- durable camera/volume materializer queues;
- `DeleteQueue` и ее pending/active state.

Из-за этого разные участники могут видеть разные версии одного часа:

- retention planner может опираться на старый workset или stale `.cidx`;
- `DeleteQueue` уже держит задачу на физическое удаление, но planner снова
  видит тот же segment как доступную работу;
- `.cidx` может отставать на минуты, хотя для retention нужна не disk freshness,
  а actual runtime state;
- full-cache может занимать память и не давать hit-rate, если реальный hot path
  работает через delta/actual-state;
- whole-hour delete может повторно читать `.hidx` и заново создавать работу,
  если статус часа/сегментов не является частью единой модели.

Главный симптом: сложность отладки retention перестала быть локальной проблемой
одной функции. Проблема в том, что в системе нет одного владельца актуального
состояния сегмента между commit, постановкой на удаление, физическим удалением
и материализацией индексов.

## Базовая модель

В системе должны существовать два класса состояния для каждого индекса:
actual state и disk mirror state. Практически это четыре first-class cache/service:

| Индекс | Actual cache/service | Disk mirror cache |
| --- | --- | --- |
| `hidx` | native `HIDX actual cache` | native `HIDX disk mirror cache` |
| `cidx` | native `CIDX actual cache` | native `CIDX disk mirror cache` |
| `pidx` | `PIDX actual cache` | `PIDX disk mirror cache` |

`HIDX actual cache`, `CIDX actual cache` и целевой `PIDX actual cache` должны
быть native-сервисами. BEAM модули могут иметь только тонкие
wrappers/compatibility API, но не должны дублировать actual state в своих
ETS/process caches.

### 1. Actual state

Актуальное состояние в памяти. Именно его используют:

- ingest/write path;
- retention planner;
- DeleteQueue;
- live/archive playback и status API, когда им нужна свежесть головы/хвоста;
- materializer-ы, которые готовят запись в `*.hidx` / `*.cidx`;
- диагностика и Dashboard.

Actual state должен учитывать не только факт существования segment-а, но и его
операционный статус.

### 2. Disk mirror state

Копия того, что уже материализовано на диск в `*.hidx` / `*.cidx`.

Ее используют:

- materializer для вычисления minimal patch/append;
- crash recovery;
- fallback read path;
- repair/rebuild;
- сравнение actual vs materialized lag.

Disk mirror state не должен быть источником свежести для retention planner.
Он является только копией последнего известного состояния индекса на диске и
input-ом для materializer diff.
`HIDX disk mirror cache` и `CIDX disk mirror cache` являются внутренним
состоянием native actual services/materializer workers. Обычные BEAM-модули,
planner, playback/status и ingest/delete paths не должны работать с disk mirror
напрямую; для них disk mirror не должен быть даже видимым API.

## Контракт чтения HourIndex

Все модули, которым нужен `HourIndex`, должны обращаться через native
`HIDX actual cache` service. Внешние BEAM-модули не должны сами выбирать между
`HourIndex.load`, `HourIndexCache`, `.hidx` и filesystem fallback.

Внутренний порядок lookup внутри `HIDX actual cache`:

1. `HIDX actual cache`.
   - Если час найден, возвращается актуальный snapshot/projection со статусами
     segment-ов, если caller их запросил.
   - Если найден deleted-hour tombstone, возвращается `deleted` / `not_found`.
     После tombstone нельзя читать disk mirror или `.hidx`, чтобы не воскресить
     удаленный час до материализации удаления на диск.
2. `HIDX disk mirror cache`.
   - Если там есть копия часа, она используется как индексный source.
3. `.hidx` файл на диске.
   - Загружать файл можно только если часа нет ни в actual cache, ни в disk
     mirror cache, и нет tombstone.
   - Успешная загрузка из `.hidx` обновляет `HIDX disk mirror cache` и при
     необходимости инициализирует actual snapshot.
4. Если часа нет в `HIDX actual cache`, `HIDX disk mirror cache` и `.hidx`
   файле, результат - `not_found`.

Обычный HourIndex lookup, retention planner и materializer не должны сканировать
filesystem для восстановления отсутствующих segments. Если segment-а нет в
индексах, обычный путь считает, что его нет. Cleanup orphan/unindexed файлов
может существовать только как отдельная repair/cleanup процедура, не как
fallback чтения HourIndex.

## Segment lifecycle state

Для каждого segment в `ActualHourState` нужен явный статус:

- `present` - segment существует логически и не поставлен на удаление;
- `delete_queued` - segment уже поставлен в `DeleteQueue`, но физическое
  удаление еще не подтверждено;
- `delete_active` - worker уже выполняет удаление;
- `deleted` - физическое удаление подтверждено или hour dir удален целиком;
- `delete_failed` - удаление не удалось, нужна повторная попытка или
  диагностика.

Planner выбирает работу только из `present`.

`delete_queued`, `delete_active` и `deleted` не должны повторно попадать в
planner как новая работа.

Materializer `*.hidx` не должен материализовать segment как удаленный, пока он
только `delete_queued`, если выбран строгий режим "сначала физическое удаление,
потом логическое удаление". Если выбран режим optimistic-delete, он должен быть
явно отдельным policy и иметь crash-recovery story.

## ActualHourState

Ключ: `{volume_id, camera_name, hour_key}`.

Содержимое:

- `volume_id`;
- `camera_name`;
- `hour_key`;
- `hour_path`;
- список segment records;
- segment status map;
- hour summary для потребителей, которым не нужен полный список segments;
- `generation`;
- `dirty_hidx?`;
- `disk_generation`;
- `last_materialized_at_ms`;
- `loaded_from` (`:ingest`, `:hidx`, `:repair`, `:startup_warmup`, etc.);
- TTL/expiration deadline для actual cache entry;
- deleted-hour tombstone с коротким TTL.

`ActualHourState` не делится на отдельные head/tail caches. Это единый native
`HIDX actual cache`: любой модуль может upsert-нуть свежий segment, изменить
статус segment-а, пометить segment/hour удаленным или записать tombstone.

TTL/eviction policy может учитывать разные рабочие сценарии:

- свежие часы головы обычно вытесняются после смены часа, когда materializer
  принял их состояние;
- часы около retention cut-off держатся, пока planner/DeleteQueue/materializer
  работают с их segment status;
- часы с `delete_queued`, `delete_active` или `delete_failed` segment-ами нельзя
  вытеснять до завершения lifecycle или durable recovery;
- deleted-hour tombstone хранится коротко как предохранитель от повторного
  чтения `.hidx` с диска и воскрешения удаленного часа до materialization.

## ActualCameraState

Ключ: `{volume_id, camera_name}`.

Содержимое:

- актуальные hour summaries, которые должны попасть в `.cidx`;
- dirty hour keys;
- per-hour HIDX materialization state:
  `hidx_pending` / `hidx_materialized`;
- per-hour source HIDX generation and materialized HIDX generation;
- deleted hour keys;
- `generation`;
- `disk_generation`;
- `dirty_cidx?`;
- `last_materialized_at_ms`;
- capacity/layout metadata для `.cidx`;
- durable journal offset/ack state.

`ActualCameraState` не должен быть единственным источником для retention
freshness. Retention работает с `ActualHourState`. `ActualCameraState` нужен
для быстрых camera-level read/status paths и для materialization `.cidx`.

`ActualCameraState` / `CIDX actual cache` должен видеть изменения
`ActualHourState` / `HIDX actual cache` сразу, чтобы camera-level read/status
paths отражали свежую картину без ожидания `.hidx`/`.cidx` записи на диск. Но
такая запись получает статус `hidx_pending`, и CIDX materializer не имеет права
брать ее в disk materialization, пока соответствующий HIDX hour generation не
получил статус `hidx_materialized` от HIDX materializer. Это защищает от
расхождения, где `.cidx` уже указывает на изменение, которого еще нет в
`.hidx`.

## ActualPreviewState / PIDX Actual

Ключи:

- camera-level: `{volume_id, camera_name}`;
- hour-level: `{volume_id, camera_name, hour_key}`.

`PIDX actual cache` должен быть единой точкой работы с preview индексами, так же
как HIDX/CIDX actual являются единой точкой для archive indices.

Содержимое:

- актуальные preview placements по camera/hour;
- per-preview status (`present`, `delete_queued`, `delete_active`, `deleted`,
  `delete_failed`);
- dirty hour keys и dirty camera keys;
- `generation`;
- `disk_generation`;
- `dirty_pidx?`;
- `last_materialized_at_ms`;
- full disk baseline или `synced` marker для `.pidx`, чтобы отсутствие
  `PIDX disk mirror` означало только "disk copy совпадает с actual".

Внешние модули не должны знать о `.pidx`, `PIDX disk mirror`, generation diff или
layout details. Разрешенный внешний API:

- `preview_generated(...)`;
- `preview_delete_queued(...)`;
- `preview_delete_done(...)`;
- `preview_hour_deleted(...)`;
- `pidx_snapshot(...)` / lookup nearest preview;
- diagnostics/status.

Retention planner не должен делать synchronous
`PreviewCameraIndex.refresh_hour`, `PreviewHourIndex.rebuild/save` или прямую
запись `.pidx` в archive cleanup phase. Planner может только сообщить PIDX
Actual факты: какие preview/hour keys изменились или удалены. PIDX Actual
коалесцирует изменения, читает/пишет `.pidx` только внутри своего materializer-а
и не блокирует поиск/постановку archive delete work.

Playback, preview controllers, timeline/status consumers должны читать preview
наличие через PIDX Actual. Legacy `PreviewCameraIndex` / `PreviewHourIndex`
остаются временным internal compatibility layer для PIDX materializer/repair, но
не должны быть public read/write path после завершения миграции.

## Целевой flow записи головы

1. Native ingest получает/собирает segment.
2. Segment commit завершает физическую запись.
3. Native actual-state engine получает `segment_committed`.
4. Обновляется `ActualHourState`:
   - segment добавлен как `present`;
   - hour summary пересчитан/patch-нут;
   - `dirty_hidx? = true`.
5. Обновляется `ActualCameraState`:
   - hour summary для этого `hour_key`;
   - `dirty_cidx? = true`.
6. HIDX materializer быстро append/patch-ит `.hidx`.
7. После успешной HIDX materialization `HIDX actual cache` уведомляет
   `CIDX actual cache`, что конкретный `{volume,camera,hour_key,generation}`
   стал `hidx_materialized`.
8. CIDX materializer может отставать и коалесцировать изменения, но берет в
   disk materialization только `hidx_materialized` hour summaries.

Критично: свежие сегменты головы доступны из actual state до того, как `.cidx`
успел обновиться.

## Целевой flow preview записи головы

Preview должен быть частью ingest/actual-index lifecycle, а не отдельным
поздним scan-only pipeline-ом.

1. Для камер с включенным MP4 preview `ArchiveTargetBroker` при выдаче места
   записи проверяет preview freshness policy:
   - `preview_mp4_cache_enabled`;
   - `preview_duration`;
   - минимальную частоту генерации / `preview_min_interval_ms`;
   - settings hash текущего preview policy;
   - наличие более свежего preview в PIDX Actual.
2. Если MP4 preview нужен, target plan для native ingest содержит не только
   segment target, но и preview target:
   - `preview_path`;
   - `preview_tmp_path`;
   - `preview_duration`;
   - `preview_settings_hash`;
   - `preview_mode` (`archive`, `disk_live_buffer`, `memory_live_buffer`).
3. Для обычного archive native ingest пишет MP4 preview сразу в финальную
   `.previews` папку часа через temp+rename. Копию после создания делать нельзя,
   если native может сразу получить правильный final target path.
4. Для disk live-buffer native ingest пишет live preview в
   `<volume>/live-buffer/segments/<camera>/<hour>/.previews/...` через
   temp+rename. Это именно тот path, который потом должен читать read-path.
5. Для memory live-buffer native ingest не пишет файл, а сохраняет preview
   payload в native/memory preview store с тем же freshness contract, что и
   live-buffer segment payload.
6. После успешного segment commit native actual-state engine получает один
   fact, который включает:
   - `segment_committed` для HIDX Actual;
   - camera/hour summary update для CIDX Actual;
   - `preview_generated` для PIDX Actual, если MP4 preview был создан.
7. PIDX Actual сразу делает preview видимым для read-path. `.pidx`
   materialization может отставать и коалесцировать изменения, но read-path не
   должен ждать `.pidx`.
8. Ошибка preview generation не должна откатывать segment commit. Она
   записывается в diagnostics, а PIDX Actual не получает ложный
   `preview_generated`.
9. JPEG preview не должен блокировать ingest hot path. После успешного MP4
   preview/segment commit PIDX/Preview Actual кладет задачу в отдельную
   `JPEGGenerator` queue. JPEG queue читает свежий MP4 preview или source
   segment/payload и после успешной генерации уведомляет PIDX Actual
   `preview_generated(..., format=jpg)`.

Критично: life-preview запрос всегда должен отдавать самый свежий доступный
preview. Для disk live-buffer read-path/PIDX lookup должен читать preview state
из `live-buffer-disk:<base-volume>` volumes, а не из обычных archive volumes.
Для memory live-buffer read-path сначала проверяет memory preview store и только
потом PIDX Actual.

Критично: внешние модули не должны знать о `.pidx`, disk mirror или generation
diff. Они могут только сообщать факты (`segment_committed`,
`preview_generated`) и читать PIDX Actual snapshot/nearest/latest.

## Целевой flow удаления хвоста

1. Retention planner смотрит `ActualHourState`, а не `.cidx`.
2. Planner обращается в `HIDX actual cache` только для поиска работы: выбрать
   `present` segment/hour candidates, проверить, что они не
   `delete_queued/delete_active/deleted`, и сформировать delete intent.
3. Planner не меняет `.hidx`, `.cidx`, `HIDX disk mirror` или `CIDX disk
   mirror` и не вызывает legacy `HourIndex` / `CameraIndex` update path.
4. Planner передает delete intent в `DeleteQueue` и дальше считает ownership
   статусов удаления переданным в `DeleteQueue`/native actual-state engine.
5. Только после acceptance в `DeleteQueue` native actual-state engine переводит
   выбранные segment-ы в `delete_queued`. Если задача не принята лимитами
   очереди, `HIDX actual cache` не должен получать ложный `delete_queued`.
6. При старте worker-а segment может перейти в `delete_active`.
7. После физического удаления `DeleteQueue` completion callback уведомляет
   native actual-state engine, что segment/hour фактически удален.
8. После этого:
   - segment становится `deleted`;
   - `dirty_hidx? = true`;
   - соответствующий hour summary сразу отражается в `CIDX actual cache` /
     `ActualCameraState`, но только со статусом `hidx_pending`;
   - `dirty_cidx? = true`, но CIDX disk materialization еще не разрешена.
9. Если в hour не осталось `present/delete_queued/delete_active` segment-ов,
   planner может поставить whole-hour dir delete.
10. После удаления hour dir engine помечает hour как deleted/tombstone.
11. Только после успешной HIDX materialization deleted/prefix/whole-hour
    изменения переходят в `hidx_materialized`, и CIDX materializer получает право
    записать соответствующий `.cidx` delta.

Критично: повторный planner pass не должен видеть работу, уже поставленную в
DeleteQueue, даже если `.hidx` и `.cidx` еще не материализованы.

Критично: единственный дешевый BEAM-visible результат работы planner-а - это
статистика/diagnostics/status. Все freshness state transitions для удаления
живут в native actual-state engine; disk mirror state виден только worker-ам
materialization.

Критично: whole-hour delete не является исключением из HIDX-before-CIDX правила.
После physical delete hour summary в `CIDX actual cache` должен быть виден
сразу как deleted, но со статусом `hidx_pending`. Только HIDX materializer может
перевести этот deleted-hour summary в `hidx_materialized`, даже если HIDX
materialization для whole-hour выражается tombstone/deleted-hour state, а не
перезаписью segment blocks.

## Whole-hour delete

Если actual state показывает, что час полностью истек и внутри нет защищенных
event/archive ranges:

- если есть `present` сегменты, planner может поставить их как batch/dir delete;
  переход в `delete_queued` делает `DeleteQueue` только после acceptance;
- если после удаления по actual state час пуст, можно удалить hour dir целиком;
- orphan/unindexed remainder внутри hour dir удаляется вместе с директорией;
- отсутствие директории считается успешным физическим состоянием, но не должно
  заново создавать phantom work.

Whole-hour delete не должен требовать перечитывания `.hidx` при каждом цикле,
если actual state уже был загружен и не истек.

## Disk materialization file policy

Native materializers должны учитывать физический формат `.hidx` / `.cidx` и
выбирать самый дешевый корректный тип записи:

- header-only patch допустим, когда изменение выражается только счетчиками,
  generation, deleted prefix count, summary/range metadata или tombstone marker,
  и при этом существующие segment/block records на диске остаются валидными;
- prefix trim допустим только для строгого prefix delete, когда удаленные
  segment-ы идут с начала упорядоченного HIDX hour и достаточно изменить header /
  deleted-through metadata без переписывания оставшихся segment records;
- append/link update допустим, когда формат позволяет добавить новые records
  или переключить указатель/slot без full rewrite;
- non-prefix delete нельзя материализовать как prefix trim. Для него нужен
  native rewrite, deleted-filenames bitmap/list policy или явный repair режим;
- whole-hour delete должен материализоваться как tombstone/deleted-hour state,
  чтобы cold lookup не восстановил час из старого `.hidx` / `.cidx`;
- tombstone/deleted-hour materialization должна быть HIDX materializer ack-ом,
  который разблокирует CIDX materializer; CIDX materializer не имеет права
  самостоятельно считать physical delete достаточным подтверждением HIDX;
- CIDX block patch должен менять только затронутые hour blocks/table slots,
  если capacity/layout позволяет; full rewrite допустим только при resize,
  collision/corruption recovery или отсутствии безопасного patch path.

Full rewrite не является default operation. Worker обязан сначала проверить,
можно ли выразить delete/append/summary update через header/link/table/range
patch, и записать в diagnostics причину, если rewrite неизбежен.

Каждая materialization операция должна записывать в diagnostics тип фактической
disk операции: `header_patch`, `prefix_trim`, `block_patch`, `append`,
`rewrite`, `tombstone`, `repair_skip`.

## Durable state

Минимальный набор durable данных:

- CIDX materializer journal: dirty `{volume,camera,hour}` и latest summary;
- delete pending journal: segment/hour delete tasks, которые были поставлены,
  но еще не подтверждены;
- optional HIDX intent journal, если решим, что потеря последних HIDX changes
  после аварии недопустима.

Предпочтение:

- HIDX задержка материализации минимальна; потеря recent HIDX intent может быть
  восстановлена из actual/live state или repair.
- CIDX может материализоваться реже, поэтому его journal обязателен.
- Delete pending journal нужен, чтобы после crash не потерять знание о
  `delete_queued` и не начать плодить duplicate delete work.

## API native actual-state engine

Черновой интерфейс:

```text
segment_committed(volume_id, camera, hour_key, hour_path, segment_record)
segment_commit_reverted(volume_id, camera, hour_key, segment_id)

hidx_hour_snapshot(volume_id, camera, hour_key, projection)
hidx_hour_statuses(volume_id, camera, hour_key)
hidx_retention_candidates(volume_id, camera, cutoff_ms, limit, policy)
mark_delete_queued(volume_id, camera, hour_key, segment_ids, delete_task_id)
mark_delete_active(delete_task_id)
mark_delete_done(delete_task_id, deleted_paths)
mark_delete_failed(delete_task_id, reason)
mark_hour_deleted(volume_id, camera, hour_key, reason)

cidx_camera_snapshot(volume_id, camera, projection)
volume_snapshot(volume_id, projection)

materialize_hidx(volume_id, camera, hour_key, budget)
materialize_cidx(volume_id, camera, budget)
materialize_volume_index(volume_id, budget)

hidx_load_index_file(volume_id, camera, hour_key)
recover_delete_pending_journal()
```

BEAM wrappers должны быть тонкими и не дублировать состояние.
`hidx_load_index_file` - это внутренний индексный fallback native service-а,
а не разрешение caller-ам сканировать filesystem.

## Затронутые модули

### Ingest/write path

- `FFmpegIngest` / native ingest;
- `ArchiveTargetBroker`;
- `FileContract`;
- `ArchiveIndexQueue`;
- `ArchiveCatalogQueue`.

Нужно заменить handoff в текущие BEAM caches/materializer queues на вызов
native actual-state engine.

### HIDX

- `HourIndex`;
- `HourIndexHidx`;
- native HIDX queue;
- `HourIndexCache`.

Нужно разделить:

- actual hour state;
- disk mirror hidx state;
- hidx materialization stats.

Старый full `HourIndexCache` должен либо исчезнуть, либо стать disk mirror/read
cache без участия в retention freshness.

Все существующие вызовы `HourIndex.load`, `HourIndexCache.get_or_load`,
`HourIndex.delete_segments_from_index` и прямые `.hidx` reads/writes в
freshness-sensitive paths должны быть перенаправлены в native `HIDX actual cache`
/ `HIDX disk mirror cache` service. Если compatibility function остается в BEAM,
она должна быть thin wrapper-ом вокруг native service и иметь счетчик legacy
direct-read/direct-write usage.

### CIDX

- `CameraIndex`;
- `CameraIndexCidx`;
- `CameraIndexCache`;
- `CameraIndexMaterializer`;
- durable camera dirty journal.

`CameraIndexMaterializer` должен читать dirty state из native actual-state
engine/journal, а не из нескольких BEAM overlay caches.

`CIDX actual cache` и `CIDX disk mirror cache` должны быть такими же
first-class native service-ами, как HIDX caches. Старый `CameraIndexCache` может
остаться только как read/disk mirror compatibility слой без права быть
источником retention freshness.

`CameraIndex.load` / `CatalogReader` compatibility reads должны быть actual-first:
сначала native `CIDX actual cache` для camera-level projection, затем native
`HIDX actual cache` для hour-level segment list. Прямой BEAM disk read
`CameraIndex` / `HourIndex` допустим только при явном internal/legacy opt-out
(`actual_index_internal?` или `read_from_actual_index?: false`) для repair,
migration и старых fixture/compatibility сценариев.

### VolumeIndex

- `VolumeIndex`;
- `VolumeIndexMaterializer`;
- `VolumeIndexCache`.

VolumeIndex остается производным. Он не должен участвовать в принятии решений
retention freshness.

### Retention

- `Retention.Cleaner`;
- `Retention.Scheduler`;
- `Retention.DeleteQueue`;
- startup expired hour scan;
- archive orphan cleanup.

Planner должен перестать читать `.cidx` как source of truth для свежего хвоста.
`.cidx` допустим только как cold-start/disk-mirror bootstrap.

Planner также не должен напрямую читать `HourIndex.load`, `HourIndexCache`,
`.hidx` или filesystem. Все hour-level решения должны идти через native
`HIDX actual cache` service, который сам применяет порядок:
actual cache -> tombstone guard -> disk mirror cache -> `.hidx` file -> not_found.

### Read/status/playback

- `StatusController`;
- `RecordingStatusCache`;
- archive HLS/timeline ranges;
- timelapse/status consumers;
- admin Dashboard diagnostics.

Read path должен брать actual state через native services, чтобы не показывать
противоречивые ranges во время задержки materializer-а.

### Repair/rebuild

- stream rebuild;
- storage catalog rebuild;
- legacy `.term` migration;
- hidx/cidx repair modes.

Repair должен уметь заполнить actual state из диска, затем материализовать
`*.hidx` / `*.cidx`.

Обычный read/planner path не должен использовать repair как скрытый filesystem
fallback. Repair - отдельный явный режим. Глобальные runtime/env flags не должны
включать filesystem scan для обычного planner/read path; такой fallback допустим
только через явный repair/compatibility вызов с локальным opt-in.

## Rollout plan

### Phase 0. Документировать текущие инварианты и метрики

- Зафиксировать текущие форматы `.hidx`, `.cidx`, `VolumeIndex`.
- Зафиксировать, какие API требуют actual freshness, а какие могут читать disk
  mirror.
- Добавить Dashboard diff:
  - actual segments;
  - delete queued;
  - deleted;
  - dirty hidx;
  - dirty cidx;
  - materialized generation.

### Phase 1. Native actual-state engine в shadow mode

- Native engine получает события commit/delete, но не влияет на planner.
- Dashboard показывает расхождение:
  - текущий planner work;
  - native planned work;
  - duplicate candidates;
  - stale `.cidx` candidates;
  - missing actual state.
- Цель: доказать, что native state видит тот же архив и меньше phantom work.

### Phase 2. Перевести ingest head updates

- Segment commit пишет actual `present`.
- HIDX append/patch получает данные из native state.
- `.cidx` dirty enqueue идет из native state.
- Старые BEAM delta caches остаются только для сравнения.

### Phase 3. Перевести retention planner в shadow/canary

- Для выбранного volume/camera subset planner строит candidates через native
  actual state.
- Сначала только логирует отличие.
- Затем enqueue разрешается для canary subset.
- Duplicate delete prevention проверяется на каждом planner cycle.

### Phase 4. Интеграция DeleteQueue

- Enqueue становится атомарной операцией:
  - выбрать candidates;
  - записать pending delete state;
  - поставить задачу в DeleteQueue.
- DeleteQueue completion callback обновляет actual state.
- При crash recovery delete-pending journal восстанавливает `delete_queued`.

### Phase 5. HIDX materialization из actual state

- HIDX materializer берет dirty hours из native state.
- HIDX materializer делает diff между `HIDX actual cache` и
  `HIDX disk mirror cache`.
- Prefix trim/append/header patch выполняются native-side.
- После успешной HIDX materialization worker обновляет `HIDX disk mirror cache`
  и атомарно переводит соответствующий CIDX actual hour state из
  `hidx_pending` в `hidx_materialized`.
- Если HIDX materialization не удалась, CIDX actual state остается
  `hidx_pending`; CIDX materializer не должен записывать этот hour в `.cidx`.
- BEAM `HourIndex.delete_segments_from_index` уходит из retention hot path.
- Full `HourIndexCache` больше не является обязательным для retention.

### Phase 6. CIDX materialization из actual state

- CIDX materializer берет latest hour summaries из native state/durable journal.
- CIDX materializer выбирает только hour summaries со статусом
  `hidx_materialized`; `hidx_pending` summaries остаются в CIDX actual cache, но
  не уходят в CIDX disk mirror.
- CIDX disk mirror ack не должен продвигать generation выше последней
  materialized HIDX generation, включенной в `.cidx`.
- `.cidx` disk lag становится только read/status performance вопросом, а не
  retention correctness вопросом.
- `CameraIndexCache` остается коротким read cache для полного `.cidx`, если он
  еще нужен.

### Phase 7. Перевести read/status на actual overlay

- `recording_status.json` и timeline ranges берут snapshots через native HIDX/CIDX
  services.
- Для watched cameras можно кешировать merged ranges, но dirty должен быть
  точечным или TTL-only, без вечной пересборки неиспользуемых камер.

### Phase 7.5. Preview PIDX Actual

- Ввести PIDX Actual как owner preview placement state.
- `ArchiveTargetBroker` должен выдавать native ingest preview target для MP4
  preview, когда freshness policy требует новый preview.
- Native ingest должен писать MP4 preview в final read-path location через
  temp+rename для archive/disk live-buffer или в memory preview store для
  memory live-buffer.
- `segment_committed` fact должен расшириться preview частью:
  `preview_generated(..., format=mp4)`, если MP4 preview был успешно создан.
- JPEG generation выносится в отдельную `JPEGGenerator` queue, которая не
  блокирует ingest commit и после успеха уведомляет PIDX Actual.
- Retention planner переводится с sync `.pidx` refresh на enqueue facts в PIDX
  Actual/materializer.
- PIDX materializer коалесцирует changed/deleted hours и только он читает/пишет
  `.pidx`.
- Preview playback/read API переводятся с прямых `PreviewCameraIndex` /
  `PreviewHourIndex` lookups на PIDX snapshot/nearest lookup.
- После canary удалить legacy preview-root cleanup/statistics из diagnostics,
  оставив только PIDX Actual/materializer stats.

### Phase 8. Удалить старые кэши и fallback-и

После стабильного canary:

- удалить retention negative/workset layers, которые дублируют actual state;
- убрать `.cidx` fallback из freshness-sensitive retention path;
- оставить `.cidx`/`.hidx` disk readers только внутри native disk mirror/index
  file fallback; filesystem fallback в обычном HourIndex lookup запрещен;
- удалить устаревшие runtime settings, которые управляли старым cache maze.

### Phase 9. Full rollout

- Включить native planner для всех volumes.
- Оставить emergency env flag для rollback на старый planner на один релиз.
- После одного стабильного production окна удалить rollback path.

## Инварианты корректности

- Segment не может быть выбран planner-ом дважды, если первая задача уже
  `delete_queued` или `delete_active`.
- `.cidx` lag не влияет на retention correctness.
- `.hidx` lag не должен создавать duplicate delete work.
- Whole-hour delete не создает missing-dir loop.
- После физического удаления segment/hour изменения доходят до `.hidx` и
  `.cidx` через materializer cascade.
- Crash между enqueue и physical delete восстанавливает pending state.
- Crash после physical delete, но до materialization, восстанавливается через
  delete completion journal или targeted repair.
- Read/status API не показывают сегменты, которые actual state уже считает
  deleted или delete_queued, если API требует freshness.

## Метрики и Dashboard

Добавить отдельный раздел `Actual index state`:

- `HIDX actual cache`: hours, deleted-hour tombstones, segments, present
  segments, delete queued segments, delete active segments, deleted segments,
  delete failed segments, dirty hours, oldest dirty age;
- `HIDX disk mirror cache`: loaded hours, loaded segments, bytes, generations,
  disk mirror hits/misses, `.hidx` file loads, not found;
- `HIDX materializer`: pending dirty hours, diffs, writes, skipped queued/active
  deletes, empty-hour deletes, failures, lag;
- `CIDX actual cache`: cameras, hour summaries, dirty hours, deleted hours,
  dirty cameras, oldest dirty age;
- `CIDX disk mirror cache`: loaded cameras, loaded hours, bytes, generations,
  disk mirror hits/misses, `.cidx` file loads, not found;
- `CIDX materializer`: pending cameras/hours, coalesced updates, writes,
  failures, lag;
- `CIDX dirty journal`: pending, persisted, acked, oldest pending;
- `Delete pending journal`: pending, active, done, failed, recovered;
- oldest actual change age;
- oldest hidx dirty age;
- oldest cidx dirty age;
- duplicate planner skips;
- stale disk mirror skips;
- crash-recovered pending deletes;
- usage by module: retention planner reads, catalog reads, history/status reads,
  materializer reads;
- per-caller actual-cache TTL for HIDX/CIDX reads. Normal callers must pass
  explicit TTL (`hidx_actual_ttl_ms` / `cidx_actual_ttl_ms`) instead of relying
  on global cache defaults; global defaults are compatibility fallback only;
- legacy direct reads/writes: direct `HourIndex.load`, direct `HourIndexCache`,
  direct filesystem fallback. Эти счетчики должны стремиться к нулю.

Для диагностики нужны раздельные графики:

- ingest commit -> actual state latency;
- actual state -> HIDX materialized latency;
- actual state -> CIDX materialized latency;
- planner candidate selected -> delete queued latency;
- delete queued -> physical deleted latency;
- physical deleted -> hidx/cidx materialized latency.

## Тесты

### Unit

- segment state transitions;
- duplicate enqueue prevention;
- full hour delete;
- partial cutoff hour delete;
- event-protected ranges;
- crash recovery pending delete journal;
- materializer coalesce;
- hidx/cidx disk mirror generation compare.

### Integration

- 1 camera / 1 volume;
- 1 camera / 12 volumes;
- 1000 cameras / 12 volumes synthetic load;
- hour boundary: first 10 minutes after new hour;
- retention cut-off crossing while cidx materializer lags 5+ minutes;
- DeleteQueue backlog while planner continues cycling;
- restart during delete queued;
- restart after physical delete before materialization.

### Production canary

- enable native actual-state planner for one volume;
- compare old/new candidate sets;
- track duplicate work;
- track missing-dir index enqueued;
- track physical delete throughput;
- track archive write latency and index write latency.

## Open questions

- Текущая ветка добавляет native `cidx_camera_snapshot` / CIDX disk-mirror
  loader, и `Retention.Cleaner.load_retention_catalog_camera_workset/7` должен
  использовать только native CIDX actual projection. Возврат к
  `CameraIndex.load_logical` в этом пути запрещен: это прямой bypass CIDX actual.
- `Ingest.ArchiveTargetBroker` live-buffer archive prune переведен на native
  CIDX camera snapshot и native HIDX current-hour snapshot; legacy
  `CameraIndex.load`, `HourIndex.load`, `delete_segments_from_index` и `rebuild`
  не должны возвращаться в этот path. Оставшийся вопрос: direct physical delete
  в этом ingest path должен стать полноценной `DeleteQueue` задачей или
  отдельным native live-buffer prune worker-ом, чтобы owner статусов был единым
  и для live-buffer сценария.
- `Retention.TombstoneCleanup` на startup еще читает старые tombstone `.hidx`
  через `HourIndex.load`. Нужно заменить это native delete-pending/tombstone
  journal recovery или явно оставить только offline compatibility режимом,
  недоступным planner/read hot path.
- `CameraIndex.load` и `CatalogReader` переведены в actual-first compatibility
  wrapper: CIDX actual для camera projection, HIDX actual для hour segments.
  Следующий cleanup - удалить/изолировать оставшиеся callers, которым приходится
  явно ставить `read_from_actual_index?: false`.
- Текущий native HIDX materializer материализует только strict prefix delete:
  `deleted` segment-ы в начале hour. Non-prefix deletes нельзя silently
  материализовать prefix trim-ом. Любой non-prefix delete/whole-hour/current-hour
  prune должен идти через native HIDX rewrite/patch policy, который учитывает
  структуру `.hidx`/`.cidx` файлов и может менять только header/links/table
  entries, когда это безопасно. Legacy BEAM `HourIndex.delete_segments_from_index`
  не должен оставаться normal materialization path.
- `CameraIndexMaterializer` уже читает dirty state из native CIDX actual, но
  сам worker остается BEAM scheduler shell вокруг native `.cidx` patcher. Нужно
  решить, достаточно ли этого как "native materialization", или переносить весь
  drain loop в native service.
- Нужен ли strict режим "не удалять из `.hidx` до physical delete", или можно
  оставить optimistic logical delete для части сценариев?
- Какой durable формат использовать для delete pending journal?
- Должен ли `ActualHourState` хранить полный список segments или compressed
  prefix/range representation для хвоста?
- Где граница между actual state для live playback и `SegmentIndex`?
- Можно ли объединить часть текущего `SegmentIndex` hot-tail с новым
  `ActualHourState`, или их лучше оставить разными слоями?
- Какой режим repair должен считаться authoritative при расхождении files,
  `.hidx`, `.cidx` и delete pending journal?

## Definition of Done

- Retention planner не читает `.cidx` как источник свежего состояния хвоста.
- Повторный planner cycle не ставит в DeleteQueue уже queued/active/deleted
  segments.
- `missing-dir index enqueued` не растет циклически при пустой DeleteQueue.
- На границе часа нет 5-10 минутного окна, где planner не видит новый хвост.
- `.cidx` lag может быть большим, но не влияет на delete correctness.
- Все freshness-sensitive обращения к HourIndex идут через native
  `HIDX actual cache` service.
- Обычные `CameraIndex.load` / `CatalogReader` reads идут через native
  `CIDX actual cache`; hour-level segment reads из этих paths идут через native
  `HIDX actual cache`, а не через `HourIndex.load`.
- Все normal read callers явно задают TTL удержания HIDX/CIDX actual snapshot;
  дефолтные TTL actual-state cache не должны быть скрытой частью semantics
  конкретного read path.
- `HourIndexCache.full` либо удален из retention/read hot path, либо является
  thin compatibility wrapper/disk mirror layer без права принимать freshness
  решения.
- Обычный HourIndex lookup не сканирует filesystem при отсутствии записи в
  actual cache, disk mirror cache и `.hidx` файле.
- Dashboard показывает четыре cache/service: `HIDX actual cache`,
  `HIDX disk mirror cache`, `CIDX actual cache`, `CIDX disk mirror cache`.
- Dashboard показывает actual vs disk materialized lag по hidx/cidx и legacy
  direct-read/direct-write counters.
- MP4 preview для archive/disk live-buffer создается native ingest path-ом сразу
  в final `.previews` location через temp+rename, без последующей копии.
- Life-preview read-path всегда берет самый свежий preview из memory store или
  PIDX Actual, включая `live-buffer-disk:*` volumes для disk live-buffer камер.
- JPEG preview создается отдельной очередью и не блокирует segment commit.
