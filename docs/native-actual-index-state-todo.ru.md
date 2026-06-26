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

В системе должны существовать два класса состояния для `hidx` и `cidx`.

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
- TTL/expiration deadline для head/tail cache.

Head cache:

- держим текущий час головы;
- после смены часа прошлый час можно вытеснять, когда он больше не
  модифицируется и все materializer-и приняли его summary.

Tail cache:

- держим часы около retention cut-off;
- дополнительно держим часы, в которых есть pending/active/delete_failed
  сегменты;
- TTL должен быть привязан к cut-off/hour boundary + grace, а не быть просто
  большим глобальным TTL.

## ActualCameraState

Ключ: `{volume_id, camera_name}`.

Содержимое:

- актуальные hour summaries, которые должны попасть в `.cidx`;
- dirty hour keys;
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
7. CIDX materializer может отставать и коалесцировать изменения.

Критично: свежие сегменты головы доступны из actual state до того, как `.cidx`
успел обновиться.

## Целевой flow удаления хвоста

1. Retention planner смотрит `ActualHourState`, а не `.cidx`.
2. Planner выбирает только segment-ы со статусом `present`.
3. Перед enqueue в `DeleteQueue` engine атомарно переводит выбранные segment-ы в
   `delete_queued`.
4. `DeleteQueue` получает задачи.
5. При старте worker-а segment может перейти в `delete_active`.
6. После физического удаления:
   - segment становится `deleted`;
   - `dirty_hidx? = true`;
   - соответствующий hour summary в `ActualCameraState` обновляется;
   - `dirty_cidx? = true`.
7. Если в hour не осталось `present/delete_queued/delete_active` segment-ов,
   planner может поставить whole-hour dir delete.
8. После удаления hour dir engine помечает hour как deleted/tombstone.

Критично: повторный planner pass не должен видеть работу, уже поставленную в
DeleteQueue, даже если `.hidx` и `.cidx` еще не материализованы.

## Whole-hour delete

Если actual state показывает, что час полностью истек и внутри нет защищенных
event/archive ranges:

- если есть `present` сегменты, planner может поставить их как batch/dir delete,
  предварительно переведя их в `delete_queued`;
- если после удаления по actual state час пуст, можно удалить hour dir целиком;
- orphan/unindexed remainder внутри hour dir удаляется вместе с директорией;
- отсутствие директории считается успешным физическим состоянием, но не должно
  заново создавать phantom work.

Whole-hour delete не должен требовать перечитывания `.hidx` при каждом цикле,
если actual state уже был загружен и не истек.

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

retention_candidates(volume_id, camera, cutoff_ms, limit, policy)
mark_delete_queued(volume_id, camera, hour_key, segment_ids, delete_task_id)
mark_delete_active(delete_task_id)
mark_delete_done(delete_task_id, deleted_paths)
mark_delete_failed(delete_task_id, reason)

hour_snapshot(volume_id, camera, hour_key, freshness: actual | disk)
camera_snapshot(volume_id, camera, freshness: actual | disk)
volume_snapshot(volume_id, freshness: actual | disk)

materialize_hidx(volume_id, camera, hour_key, budget)
materialize_cidx(volume_id, camera, budget)
materialize_volume_index(volume_id, budget)

recover_from_disk(volume_id, camera, hour_key)
recover_delete_pending_journal()
```

BEAM wrappers должны быть тонкими и не дублировать состояние.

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

### CIDX

- `CameraIndex`;
- `CameraIndexCidx`;
- `CameraIndexCache`;
- `CameraIndexMaterializer`;
- durable camera dirty journal.

`CameraIndexMaterializer` должен читать dirty state из native actual-state
engine/journal, а не из нескольких BEAM overlay caches.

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

### Read/status/playback

- `StatusController`;
- `RecordingStatusCache`;
- archive HLS/timeline ranges;
- timelapse/status consumers;
- admin Dashboard diagnostics.

Для головы и хвоста read path должен уметь брать actual state, чтобы не
показывать противоречивые ranges во время задержки materializer-а.

### Repair/rebuild

- stream rebuild;
- storage catalog rebuild;
- legacy `.term` migration;
- hidx/cidx repair modes.

Repair должен уметь заполнить actual state из диска, затем материализовать
`*.hidx` / `*.cidx`.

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
- Prefix trim/append/header patch выполняются native-side.
- BEAM `HourIndex.delete_segments_from_index` уходит из retention hot path.
- Full `HourIndexCache` больше не является обязательным для retention.

### Phase 6. CIDX materialization из actual state

- CIDX materializer берет latest hour summaries из native state/durable journal.
- `.cidx` disk lag становится только read/status performance вопросом, а не
  retention correctness вопросом.
- `CameraIndexCache` остается коротким read cache для полного `.cidx`, если он
  еще нужен.

### Phase 7. Перевести read/status на actual overlay

- `recording_status.json` и timeline ranges берут disk/cidx base + actual
  head/tail overlay.
- Для watched cameras можно кешировать merged ranges, но dirty должен быть
  точечным или TTL-only, без вечной пересборки неиспользуемых камер.

### Phase 8. Удалить старые кэши и fallback-и

После стабильного canary:

- удалить retention negative/workset layers, которые дублируют actual state;
- убрать `.cidx` fallback из freshness-sensitive retention path;
- оставить `.cidx`/`.hidx` disk readers только для bootstrap/repair/read fallback;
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

- actual hour entries;
- actual camera entries;
- head entries;
- tail entries;
- delete queued segments;
- delete active segments;
- deleted-not-materialized segments;
- dirty hidx hours;
- dirty cidx cameras/hours;
- oldest actual change age;
- oldest hidx dirty age;
- oldest cidx dirty age;
- duplicate planner skips;
- stale disk mirror skips;
- crash-recovered pending deletes.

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
- `HourIndexCache.full` либо удален из retention hot path, либо имеет понятный
  hit-rate и ограниченную роль disk mirror cache.
- Dashboard показывает actual vs disk materialized lag по hidx/cidx.
