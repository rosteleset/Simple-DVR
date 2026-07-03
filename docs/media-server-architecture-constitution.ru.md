# Конституция архитектуры медиасервера SesameDVR

Статус: архитектурный контракт.

Этот документ фиксирует ключевые принципы, которые нельзя ломать при
рефакторинге, оптимизациях, переносе кода между BEAM/native и добавлении новых
функций. Если текущий код противоречит этому документу, это считается
техническим долгом или bug-ом, а не разрешением продолжать старую модель.

Если при реализации чего-то не хватает в этом документе или в связанных TODO,
нужно явно дописать недостающий пункт в TODO/документацию. Нельзя молча
достраивать поведение через legacy fallback, прямой filesystem scan или старые
BEAM-кеши только потому, что это проще локально.

Смежные документы:

- [native-actual-index-state-todo.ru.md](./native-actual-index-state-todo.ru.md)
  - план реализации HIDX/CIDX/PIDX Actual.
- [retention-index-mutation-architecture.ru.md](./retention-index-mutation-architecture.ru.md)
  - инварианты retention и мутаций индексов.
- [server-workflow.ru.md](./server-workflow.ru.md)
  - текущий workflow runtime.
- [dvr-index-hierarchy-todo.ru.md](./dvr-index-hierarchy-todo.ru.md)
  - целевая иерархия индексов.

## 0. Логические модули и зоны ответственности

Медиасервер состоит не из набора случайных GenServer-ов и cache-таблиц, а из
нескольких логических подсистем. Код может быть физически разложен по BEAM
модулям, native Rust modules и helper processes, но ownership должен оставаться
таким.

### 0.1. Control plane и runtime supervision

Отвечает за:

- чтение и применение config;
- запуск/остановку камер;
- runtime tuning;
- supervision/restart policy;
- лицензирование, update status и административные команды;
- предоставление статуса в UI/API.

Не отвечает за:

- принятие решений о свежести архива;
- чтение/запись `*.hidx`, `*.cidx`, `*.pidx`;
- выбор retention candidates;
- materialization индексов.

Control plane может только менять настройки и вызывать явные команды подсистем.
Он не должен становиться скрытым data path.

### 0.2. Stream runtime

Отвечает за жизненный цикл одного потока:

- подключение к source;
- backoff/restart;
- состояние `running/stopped/failed`;
- связь stream-а с producer-ом;
- runtime status по камере.

Не отвечает за:

- durable index state;
- retention;
- repair;
- materialization;
- выбор старых данных на удаление.

Stream runtime сообщает факты нижним подсистемам, но не владеет индексами.

### 0.3. Native ingest и media pipeline

Отвечает за hot media path:

- прием packets/frames;
- сборку self-initializing fMP4 segments;
- запись tmp/final segment files или live-buffer payload;
- native WebRTC/live path, если stream отдает live video;
- native memory/live-buffer payload store;
- генерацию MP4 preview в случаях, когда target plan требует preview.

Публикует факты:

- `segment_committed`;
- `segment_commit_failed`;
- `preview_generated`, если preview успешно создан;
- техническую ingest diagnostics.

Не отвечает за:

- CIDX/PIDX disk materialization;
- retention planning;
- physical delete;
- filesystem scan;
- repair индексов.

Ingest path должен оставаться коротким. Он не должен ждать heavy BEAM merge,
retention или full rewrite индексов верхнего уровня.

### 0.4. Storage placement и volume policy

Отвечает за:

- выбор volume для следующего segment-а;
- tmp/final path contract;
- writer id и naming policy;
- storage write policy;
- disk pressure inputs;
- target plan для archive/live-buffer/preview.

Публикует:

- target plan для native ingest;
- volume availability/write status;
- placement diagnostics.

Для камер с включенным MP4 preview Archive broker при запросе места записи
обязан проверить preview freshness policy из config: включена ли генерация,
какая допустимая частота/свежесть preview, нужен ли новый preview для этого
commit-а. Если preview нужен, broker возвращает в target plan не только место
для archive/live-buffer segment-а, но и признак/target для MP4 preview segment:

- final preview path и tmp path для archive preview;
- final live-preview path и tmp path для disk live-buffer preview;
- memory preview target для memory live-buffer camera;
- параметры duration/settings hash, нужные native ingest для генерации.

Preview target должен указывать сразу на то место, откуда preview будет читать
read path. Broker не должен планировать схему "сначала создать где-то рядом, а
потом скопировать в настоящее место", если native ingest может сразу писать в
целевой файл/буфер.

Не отвечает за:

- actual index transitions;
- retention candidate selection;
- disk mirror diff;
- materialization.

Storage placement выбирает, куда писать следующий объект. Он не решает, какие
старые объекты логически существуют или удалены.

### 0.5. Actual Index State

Главная подсистема freshness.

Содержит:

- `HIDX Actual` для archive hour segments;
- `CIDX Actual` для camera-level archive projections;
- `PIDX Actual` для preview placements;
- segment/preview lifecycle statuses;
- dirty state;
- tombstones;
- synced/pending state относительно disk mirror.

Публикует только Actual API:

- принять факты `segment_committed`, `preview_generated`, `delete_*`,
  `hour_deleted`;
- отдать snapshots/projections для planner/read/status;
- отдать diagnostics.

Внутри сама решает:

- есть ли full actual state;
- есть ли disk baseline;
- нужно ли читать index file;
- можно ли строить diff;
- когда запись стала materializable;
- какой tombstone защищает от resurrection.

Не отдает наружу:

- `disk_header`;
- `missing_mirror`;
- internal generation diff;
- layout/block offsets;
- raw disk mirror state.

### 0.6. Disk Mirror и materialization

Отвечает за превращение Actual changes в durable index files:

- `.hidx`;
- `.cidx`;
- `.pidx`;
- volume-level производные индексы, если они остаются.

Владеет:

- полными disk baselines;
- diff Actual vs Disk Mirror;
- file format policy;
- ack/fail materialization;
- lag metrics;
- operation type diagnostics.

Не отвечает за:

- выбор retention candidates;
- read freshness;
- ingest commit;
- UI decisions.

Materializer сам генерирует disk operations из Actual и Disk Mirror. Внешний
код не должен приносить ему полуготовые jobs, построенные из legacy cache.

Actual сам внутри себя уведомляет о необходимости материализации. Никакой
внешний по отношению к Actual код не должен знать, что materialization cycle,
materialization queue, disk baseline diff или ack/fail protocol вообще
существуют.

### 0.7. Retention planner

Отвечает за поиск работы на удаление:

- применить retention policy;
- получить archive candidates из `HIDX Actual`;
- получить preview candidates из `PIDX Actual`;
- отфильтровать только `present` entries в каждом индексном домене;
- сформировать единый physical delete plan из независимых indexed intents;
- учитывать disk pressure/pause/limits;
- отдать diagnostics по причинам отсутствия работы.

Не отвечает за:

- физическое удаление;
- запись индексов;
- materialization;
- repair;
- filesystem scan в normal path.

Planner не выводит preview paths из archive segment paths, не заглядывает в
`.previews` на filesystem и не использует adjacent-preview cleanup как normal
retention path. Preview retention candidates приходят только из `PIDX Actual`
по PIDX-правилам, cutoff и preview retention/freshness policy.

Planner не владеет статусом удаления. После acceptance task-а ownership
переходит к DeleteQueue/Actual lifecycle.

### 0.8. DeleteQueue и delete workers

Отвечает за physical delete lifecycle:

- acceptance/rejection с учетом лимитов;
- durable pending/done journal;
- `delete_queued`;
- `delete_active`;
- batch physical delete;
- retries/failures;
- accounting удаленных bytes/items;
- уведомление Actual о `delete_done` / `delete_failed`.

Не отвечает за:

- выбор кандидатов;
- rewrite индексов;
- CIDX/PIDX materialization;
- read path.

Для indexed retention delete целевой путь - native batch delete с прямым
переходом Actual state внутри native после успешного удаления.

### 0.9. Preview pipeline

Отвечает за preview lifecycle:

- MP4 preview target в ingest plan;
- запись MP4 preview через temp+rename в final read-path location;
- memory preview store для memory-live-buffer;
- JPEG generation в отдельной очереди;
- `preview_generated` facts;
- preview diagnostics.

Индексная свежесть preview принадлежит `PIDX Actual`.

Не отвечает за:

- archive segment truth;
- retention archive candidates;
- прямую запись `.pidx` из scheduler-а;
- blocking ingest commit ради JPEG.

### 0.10. Playback/read API

Отвечает за:

- HLS/archive playback;
- embed/player timeline;
- `recording_status.json`;
- ranges/timeline;
- preview/latest/nearest endpoints;
- user-facing status projections.

Читает:

- `CIDX Actual` для camera-level archive projection;
- `HIDX Actual` для hour-level segment lists;
- `PIDX Actual` или memory preview store для preview;
- live media path для текущего live playback.

Не отвечает за:

- repair;
- hidden filesystem fallback;
- запись индексов;
- materialization;
- retention decisions.

Read path может иметь response-level cache, но cache не становится source of
truth. При miss он строится из Actual, а не из старых disk/legacy readers.

### 0.11. Live playback hot state

Отвечает за состояние, нужное для live delivery:

- текущие live sessions;
- hot tail, нужный для live HLS/WebRTC;
- live-buffer payload references;
- short-lived playback helpers.

Не является:

- durable archive index;
- replacement for HIDX/CIDX Actual;
- source of retention truth.

Если live hot state содержит данные, которые должны быть видны archive/status
read path-у, они должны попасть в Actual через явные commit/fact transitions, а
не через отдельный overlay, который заново сканирует или мерджит весь мир.

### 0.12. Repair, rebuild и migration

Отвечает за явные административные режимы:

- scan filesystem;
- rebuild HIDX/CIDX/PIDX;
- migrate legacy `.term`;
- compare files vs indexes vs journals;
- восстановить Actual/Disk Mirror после corruption/crash;
- создать отчет о расхождениях.

Не является normal read/planner fallback.

Repair может делать тяжелые операции, но только как явный job с progress,
limits, diagnostics и возможностью cancel/pause.

Только этот класс сценариев имеет право не доверять индексам и проверять
реальное содержимое файловой системы перебором. Если такой перебор понадобился
обычному API или planner-у, это значит, что нужно запускать repair/recovery,
а не расширять normal path скрытым scan fallback-ом.

### 0.13. Resource governance

Отвечает за:

- Disk IO lanes;
- dirty IO/dirty CPU pressure;
- native payload hard limits;
- concurrency caps;
- backpressure;
- rate limits для delete/materialization/repair;
- single-flight/stale-cache для дорогих status snapshots.

Не отвечает за:

- изменение semantics;
- подмену source of truth;
- скрытое отключение инвариантов ради скорости.

Resource governance может замедлить или отложить работу, но не имеет права
менять логическую модель состояния.

### 0.14. Diagnostics, metrics и UI observability

Отвечает за:

- объяснимость текущего состояния;
- counters/timings по всем hot paths;
- slow request logs с method/path/status/duration/phase;
- BEAM/native resource split;
- actual vs disk materialization lag;
- legacy bypass counters;
- per-module ownership visibility.

Не отвечает за:

- computation-heavy scans в каждом polling request;
- изменение состояния без явной user action;
- вывод графиков из устаревшего backend source после переноса path-а.

UI должен показывать, что реально происходит в текущей архитектуре, а не
исторические метрики старого pipeline.

## 1. Главный источник истины

Durable media data - это segment/preview files на диске или в live-buffer
payload store, если stream работает в memory-live-buffer режиме.

Операционная свежесть медиасервера живет не в файлах `*.hidx`, `*.cidx`,
`*.pidx` на диске, а в Actual state:

- `HIDX Actual` - актуальное состояние archive hour segments;
- `CIDX Actual` - актуальное camera-level состояние archive hours;
- `PIDX Actual` - актуальное состояние preview placements.

Disk index files остаются durable mirror/cache слоем. Они важны для restart,
repair и дешевого cold read, но они не являются свежим источником решений для
ingest, retention, playback/status и preview read path.

При холодном старте отсутствие записи в `Actual` не означает отсутствие
соответствующего индекса на диске. Это состояние `unknown`: Actual обязан
проверить durable index file чтением с диска и только после этого хранить
явный факт `present` / `absent` / `deleted` / `not_found`. Внешние модули не
должны трактовать cold miss в Actual как окончательный факт отсутствия и не
должны обходить Actual прямым чтением/сканом filesystem.

В normal runtime path мы доверяем индексам и Actual state. Если нужной записи
нет в Actual, Disk Mirror или соответствующем index file, обычный caller
получает `not_found` / `deleted` / пустой результат. Он не начинает искать
media files перебором директорий, glob-ами, `ls`, `find`, recursive scan или
подбором имен файлов на файловой системе.

Filesystem enumeration разрешен только в явных recovery/repair/migration
сценариях: rebuild catalog, orphan cleanup, corruption audit, offline migration
или административная диагностика. Такой режим должен быть явно назван,
запущен как job/command, иметь progress/limits/diagnostics и не должен быть
скрытым fallback-ом normal read/planner/ingest path.

## 2. Actual и Disk Mirror

Для каждого индексного слоя есть два класса состояния:

- `Actual` - актуальное состояние, которое видят внешние потребители;
- `Disk Mirror` - копия состояния соответствующего индексного файла на диске.

Это правило одинаково для HIDX, CIDX и PIDX.

`Actual` и `Disk Mirror` должны быть полными логическими копиями индекса, а не
выжимкой из него. С ними должно быть возможно работать как с индексным файлом:
тем же набором операций и с теми же semantic fields. Summary-only mirror не
является полноценным disk baseline.

`Disk Mirror` имеет смысл хранить только когда он отличается от `Actual`.
Если запись `Actual` совпадает с диском, она должна иметь явный статус
`synced`, и отдельный mirror может быть освобожден. Отсутствие mirror допустимо
только в двух случаях:

- `Actual` явно помечен как `synced`, то есть disk copy существует и совпадает с
  actual;
- индекс новый и еще никогда не был материализован на диск.

Для индекса, который был загружен с диска, обязано существовать одно из двух:

- полная копия в `Disk Mirror`;
- полная копия в `Actual` со статусом `synced`.

Перед первым изменением `synced` actual прежнее состояние должно стать disk
baseline для diff, либо actual должен сохранить достаточно полной информации,
чтобы materializer мог построить корректный patch без чтения внешними модулями.

Для работы materialization допускаются только три копии одного логического
объекта:

1. `actual` - текущее самое актуальное состояние, ради которого существует
   подсистема Actual.
2. `tmp_copy` - временная копия `actual`, снятая на момент начала конкретной
   materialization операции.
3. `disk_mirror` - копия текущего известного состояния этого объекта на диске.

`tmp_copy` существует только на время materialization. Она нужна, чтобы запись
на диск работала с устойчивым snapshot-ом и не держала lock на live `actual`,
пока ingest/delete/read path продолжают менять актуальное состояние.

После завершения materialization применяется строго одно из двух правил:

- если за время materialization `actual` не менялся
  (`actual.changed_when_materialized = false`), `tmp_copy` и `disk_mirror`
  очищаются как избыточные копии, а `actual.dirty` становится `false`;
- если за время materialization `actual` менялся
  (`actual.changed_when_materialized = true`), `tmp_copy` становится новым
  `disk_mirror`, а `actual.dirty` остается `true`, потому что disk уже
  соответствует только старому snapshot-у, а не текущему `actual`.

Нельзя вводить четвертое состояние, surrogate dirty-queue или внешний
generation-fallback, который подменяет этот протокол. Если запись dirty, то
причина materialization должна следовать из состояния `actual` и наличия
`disk_mirror`/`tmp_copy`, а не из отдельной legacy структуры.

## 3. Граница API

Внешние модули знают только Actual API.

Разрешенные внешние операции:

- сообщить факт: `segment_committed`, `preview_generated`,
  `delete_queued`, `delete_active`, `delete_done`, `delete_failed`,
  `hour_deleted`;
- запросить snapshot/projection: `hidx_snapshot`, `cidx_snapshot`,
  `pidx_snapshot`, `ranges`, `latest`, `nearest_preview`;
- запросить диагностику/status.

Внешние модули не знают и не должны знать:

- `Disk Mirror`;
- `disk_header`;
- `disk_generation`;
- `missing_mirror`;
- format-specific block/table offsets;
- generation diff;
- materialization queue internals;
- materializer triggers/timers;
- materialization job cursors;
- materialization ack/fail protocol.

Если эти детали протекают наружу из Actual/materializer boundary, это
архитектурная ошибка.

## 4. Materializer принадлежит Actual-домену

HIDX/CIDX/PIDX materializer-ы являются внутренней частью Actual subsystem, а не
отдельным внешним сервисом.

Actual сам решает, когда конкретная запись стала materializable, сам будит свои
внутренние materializer-ы, сам строит disk operations из полного `Actual` и
полного `Disk Mirror`, сам применяет format policy соответствующего индексного
файла и сам обрабатывает ack/fail результата записи.

Никакой внешний BEAM/native-модуль не должен:

- вызывать periodic trigger/tick materializer-а;
- просить Actual "сделать проход материализации";
- получать готовые materialization jobs;
- приносить materializer-у jobs, построенные из legacy cache;
- подтверждать materialization ack/fail за Actual;
- читать или менять materialization queue напрямую.

Для всех внешних потребителей Actual выглядит как единая актуальная точка
доступа к HIDX/CIDX/PIDX. Внешний код сообщает факты и читает snapshots, а
durable index files появляются как внутренняя обязанность Actual, без отдельного
публичного materialization protocol.

Административные recovery/repair операции могут явно просить Actual выполнить
repair/flush, но это отдельный recovery path. Normal read/planner/ingest/delete
path не должен знать о существовании materialization.

## 5. Запрещенные bypass-и

В normal runtime path запрещено:

- читать `HourIndex.load`, `CameraIndex.load`, `PreviewCameraIndex` или
  `PreviewHourIndex` в обход Actual;
- писать `*.hidx`, `*.cidx`, `*.pidx` напрямую из planner/read/ingest/delete
  path;
- выполнять любые файловые операции с archive/index/preview/live-buffer data в
  обход `Disk IO Scheduler` / `Native IO Gateway` / `RawFileIO`;
- использовать filesystem scan как скрытый fallback обычного read/planner path;
- принимать freshness-решение по `.cidx` или `.pidx`, если Actual доступен;
- восстанавливать удаленный час из disk mirror или старого файла после
  tombstone в Actual;
- добавлять глобальный cache/fallback, который не имеет явного owner-а и
  diagnostics.

Legacy direct read/write допустим только в явных режимах:

- repair/rebuild;
- migration;
- test fixture;
- offline compatibility;
- аварийный административный режим с локальным opt-in.

Каждый legacy bypass должен иметь счетчик диагностики и понятную причину
существования.

## 6. Ingest path

Ingest hot path не должен ждать retention, CIDX/PIDX materialization,
VolumeIndex materialization или heavy BEAM merge.

Целевой порядок:

1. Archive broker выдает native ingest target plan. Для камер с включенным MP4
   preview этот plan может содержать вторую цель: сгенерировать MP4 preview
   segment вместе с обычным archive/live-buffer segment-ом.
2. Native ingest пишет segment bytes или live-buffer payload.
3. Если target plan содержит MP4 preview target, native ingest сразу создает
   MP4 preview segment:
   - в целевой `.previews` path для archive;
   - в целевой live-preview path/буфер для disk live-buffer;
   - в memory preview store для memory live-buffer.
4. Commit завершает физическую запись segment-а и, если preview был нужен,
   физическое создание MP4 preview.
5. Actual получает расширенный commit fact: `segment_committed` плюс
   `preview_generated`, если MP4 preview был успешно создан.
6. `HIDX Actual` сразу отражает новый segment как `present`.
7. `CIDX Actual` сразу отражает camera/hour summary как актуальную, но disk
   materialization CIDX разрешена только после HIDX materialization ack.
8. `PIDX Actual` сразу отражает новый preview segment как актуальный для
   read-path.
9. Если это не live-buffer preview, PIDX Actual ставит изменение в очередь
   materialization `.pidx`.
10. Если включена генерация JPEG preview, commit/preview fact ставит задачу в
    отдельную JPEG queue; `JPEGGenerator` работает с этой очередью вне ingest
    commit path.
11. HIDX/PIDX/CIDX disk files обновляются асинхронно и коалесцированно.

Новый segment должен быть доступен read/status path через Actual до того, как
`*.cidx` или `*.pidx` успеют обновиться на диске.

Ошибка MP4 preview generation не должна откатывать segment commit. В этом
случае Actual получает только segment fact, diagnostics фиксирует preview
failure, а PIDX Actual не получает ложный `preview_generated`.

## 7. Read path

Playback, timeline ranges, `recording_status.json`, admin status и preview
controllers читают актуальное состояние через Actual.

Для archive ranges:

- camera-level projection берется из `CIDX Actual`;
- hour-level segment list берется из `HIDX Actual`;
- live/head state не накладывается отдельным дорогим delta overlay, если он уже
  отражен в Actual.

Для preview:

- latest/nearest preview берется из `PIDX Actual` или memory preview store;
- disk live-buffer preview должен искаться в соответствующем
  `live-buffer-disk:*` состоянии, а не только в archive volumes;
- `.pidx` lag не должен скрывать свежий preview.

Read callers должны явно задавать желаемый TTL удержания snapshot в Actual,
если это влияет на memory/latency tradeoff. Глобальный default TTL - только
compatibility fallback, а не скрытая семантика caller-а.

## 8. Retention planner

Retention planner ищет работу только через Actual indexes:

- archive work: через `HIDX Actual`;
- preview work: через `PIDX Actual`.

Planner не пишет индексы, не читает `.cidx` как source of truth и не обновляет
Disk Mirror. Его задача:

1. получить archive candidates из `HIDX Actual`: hours/segments;
2. получить preview candidates из `PIDX Actual`: MP4/JPEG preview entries;
3. выбрать только `present` entries в каждом домене;
4. объединить archive и preview intents в один physical delete plan;
5. передать structured indexed tasks в `DeleteQueue`;
6. собрать дешевую статистику и diagnostics.

Источники candidates принципиально разные:

- archive delete entries приходят из `HIDX Actual`;
- preview delete entries приходят из `PIDX Actual`;
- planner не выводит preview path из segment path;
- planner не смотрит `.previews` на filesystem;
- planner не запускает adjacent cleanup как normal delete path.

Planner не имеет права повторно выбирать:

- `delete_queued`;
- `delete_pending`;
- `delete_active`;
- `deleted`;
- `delete_failed`, если нет явной retry policy.

Если planner не видит работу, причина должна быть видна в diagnostics: нет
actual state, tombstone, already queued, materialization lag, disk pressure
pause, delete queue pause, preview planner pause и т.п.

## 9. DeleteQueue и физическое удаление

`DeleteQueue` является owner-ом physical delete lifecycle.

При acceptance delete task-а Actual должен получить статус, который защищает от
повторного планирования той же работы. Для archive segment/hour это
`delete_queued`. Для preview PIDX task это `delete_pending`, потому что preview
file пока физически существует, но уже принят `DeleteQueue`. Если task не
принят лимитами очереди, Actual не получает ложный queued/pending state.

При старте удаления archive Actual может получить `delete_active`. PIDX preview
в normal path не имеет отдельных `delete_queued`, `delete_active` и
`delete_failed` состояний: preview entry либо `present`, либо `delete_pending`,
либо уже удален из PIDX Actual после подтвержденного physical rm.

После успешного physical delete Actual получает `delete_done`:

- segment/hour становится `deleted`;
- HIDX Actual становится dirty;
- CIDX Actual сразу видит deleted/patched hour summary, но со статусом
  `hidx_pending`;
- CIDX disk materialization запрещена до HIDX materialization ack.
- preview file/hour становится deleted в `PIDX Actual`, если task пришел из
  preview indexed path.

Для indexed retention delete предпочтителен native batch path: native worker
удаляет файл/директорию и сразу внутри native Actual делает переход
`queued/active -> deleted`. BEAM DeleteQueue в этом случае отвечает за
backpressure, retries, accounting и diagnostics, но не за per-task map churn в
hot path.

## 10. HIDX-before-CIDX

CIDX не должен материализовать на диск изменение, которого еще нет в HIDX disk
state.

Изменения HIDX сразу отражаются в CIDX Actual, но имеют статус:

- `hidx_pending` - visible for Actual/read/status, not materializable to CIDX
  disk;
- `hidx_materialized` - HIDX materializer подтвердил disk state, CIDX
  materializer может включать изменение в `.cidx`.

Это правило обязательно для:

- segment append;
- prefix delete;
- non-prefix delete;
- whole-hour delete;
- tombstone/deleted-hour state;
- repair/rebuild changes.

Whole-hour delete не является исключением: CIDX Actual может показывать deleted
hour сразу, но CIDX disk write ждет HIDX materialization ack.

## 11. Segment lifecycle

Каждый archive segment в Actual имеет явный статус:

- `present`;
- `delete_queued`;
- `delete_active`;
- `deleted`;
- `delete_failed`.

Статус является частью freshness model, а не вспомогательной статистикой.

Planner выбирает только `present`.

Materializer не должен превращать `delete_queued` в disk delete, если выбран
strict режим "сначала physical delete, потом logical disk materialization".
Optimistic delete может быть только явной policy с отдельной crash-recovery
историей.

## 12. Whole-hour delete и tombstone

Если Actual показывает, что час пуст или полностью удален:

- можно удалять hour dir целиком;
- orphan/unindexed remainder внутри hour dir удаляется вместе с директорией;
- отсутствие hour dir считается успешным physical state;
- deleted-hour tombstone защищает от повторного чтения старого `.hidx` и
  воскрешения часа до materialization.

Cold lookup после tombstone не имеет права читать disk mirror или `.hidx` для
того же часа, пока tombstone актуален.

## 13. Preview/PIDX

Preview - отдельный индексный домен, но с теми же правилами Actual/Disk Mirror.

MP4 preview создается только если это требуется config/freshness policy. Решение
принимает Archive broker при выдаче target plan: если новый preview нужен, plan
содержит MP4 preview target вместе с обычным segment target.

MP4 preview для archive/disk live-buffer должен создаваться native ingest path
сразу в final read-path location через temp+rename:

- archive preview - в `.previews` директорию archive hour;
- disk live-buffer preview - в live-buffer preview path, который сразу читает
  read path;
- memory live-buffer preview - в memory preview store, без промежуточного disk
  file.

Последующая копия из временного места запрещена, если native может сразу
получить правильный target.

Memory live-buffer preview хранится в native/memory preview store и читается
как актуальное состояние, а не через `.pidx`.

После успешного создания MP4 preview commit notification в Actual должен
обновить не только HIDX/CIDX archive state, но и PIDX Actual:

- PIDX Actual сразу делает preview видимым для read path;
- для non-live-buffer preview PIDX Actual ставит изменение в очередь
  materialization `.pidx`;
- для live-buffer preview durable `.pidx` materialization не обязательна, если
  preview живет только как live-buffer/memory state.

JPEG preview не блокирует ingest commit. Если генерация JPEG preview включена,
после успешного MP4 preview commit-а кладется отдельная задача в JPEG queue.
`JPEGGenerator` работает с этой очередью отдельно и после успеха сообщает
`preview_generated(..., format=jpg)` в PIDX Actual.

Retention не делает sync `.pidx` refresh. Он сообщает PIDX Actual facts о
preview/hour deletion, а PIDX materializer сам коалесцирует и пишет disk mirror.

Normal preview retention path является независимым индексным path-ом:

1. `PIDX Actual` сам выбирает MP4/JPEG preview candidates по своим PIDX
   правилам, cutoff и preview retention/freshness policy.
2. Эти candidates не обязаны быть связаны с конкретными archive segment
   candidates из `HIDX Actual`.
3. Retention planner объединяет archive candidates из `HIDX Actual` и preview
   candidates из `PIDX Actual` только на уровне physical delete plan.
4. `DeleteQueue` получает preview files как равноправные structured indexed
   tasks.
5. При acceptance preview task-а `PIDX Actual` получает `delete_pending`, чтобы
   следующий planner cycle не выбрал тот же preview file повторно при заторе в
   `DeleteQueue`.
6. После успешного native `rm_*` delete batch уведомляет `PIDX Actual` о
   physical delete, и только тогда entry/hour переходит в deleted state.

Запрещено в normal path:

- искать preview files перебором `.previews` на filesystem;
- выводить preview filenames из archive segment filenames;
- удалять preview через adjacent cleanup как побочный эффект удаления segment-а;
- обновлять `.pidx` напрямую из planner/DeleteQueue в обход `PIDX Actual`.

## 14. File format policy

Materializer обязан учитывать структуру индексных файлов и выбирать самый
дешевый корректный disk operation.

Разрешенные классы операций:

- append;
- header patch;
- table/block patch;
- link/slot update;
- prefix trim;
- tombstone/deleted-hour marker;
- rewrite;
- repair skip.

Full rewrite не является default. Он допустим только если patch/append/trim
невозможен или небезопасен: resize, collision, corruption recovery,
non-prefix delete без поддерживаемой patch policy и т.п.

Non-prefix delete нельзя маскировать под prefix trim.

Каждая disk operation должна быть видна в diagnostics с причиной выбора.

## 15. Durable recovery

После crash система должна восстановить операционную картину без скрытого
глобального scan в normal path.

Минимальные durable sources:

- delete pending/done journal;
- CIDX/PIDX dirty journal;
- optional HIDX intent journal, если политика требует durability до ближайшей
  HIDX materialization;
- disk index files как cold baseline;
- явный repair/rebuild mode.

Crash между enqueue и physical delete восстанавливает queued/active state.

Crash после physical delete, но до materialization, восстанавливается через
delete completion journal, tombstone или targeted repair.

Repair - явный режим. Он может сканировать filesystem и пересобирать Actual /
Disk Mirror, но обычный read/planner path не должен становиться repair-ом по
умолчанию.

## 16. BEAM и native граница

BEAM отвечает за orchestration, config, HTTP/API, UI diagnostics, supervision,
backpressure policy и совместимость.

Native отвечает за hot data structures и частые операции:

- ingest payload store;
- HIDX/CIDX/PIDX Actual;
- Disk Mirror diff;
- materializer scheduler/drain loop, где это возможно;
- indexed delete batch transitions;
- дешевые snapshots для read/status/planner.

Если BEAM начинает тратить существенную CPU на per-segment/per-hour map merge,
path/string churn, repeated status scans или materializer wakeups, это
кандидат на перенос в native или на single-flight/stale-cache.

В native Actual не должно быть общего lock-а, который заставляет работу с одним
ключом ждать несвязанную работу с другим ключом:

- HIDX операции по `{volume, camera, hour}` не должны ждать общий lock, если
  конфликтуют только другие `{volume, camera, hour}`;
- CIDX операции по `{volume, camera}` не должны ждать общий lock, если
  конфликтуют только другие `{volume, camera}`;
- HIDX, CIDX и PIDX не должны сериализоваться через общий mutex только потому,
  что они живут в одной подсистеме Actual.

Допустимы короткие shard/registry/metadata locks, если они не становятся
бутылочным горлышком hot path и не держатся во время disk IO, diff build,
materialization write, filesystem operation или long snapshot build. Основной
рабочий lock должен соответствовать реальному ключу ownership-а:
`{volume,camera,hour}` для HIDX, `{volume,camera}` для CIDX и соответствующему
preview key для PIDX.

## 17. Metrics are part of the contract

Каждый важный слой должен иметь diagnostics, иначе его нельзя безопасно
рефакторить.

Обязательные группы метрик:

- Actual memory, entries, dirty count, oldest dirty;
- Disk Mirror memory, baseline count, synced count, evicted mirrors;
- HIDX/CIDX/PIDX materialization lag и operation types;
- legacy direct reads/writes;
- planner candidate lookup time vs enqueue/mark time;
- DeleteQueue accepted/rejected/active/done/failed;
- HIDX file reads, CIDX file reads, PIDX file reads;
- Actual cache hits/misses/not_found/tombstone hits;
- BEAM reductions by subsystem;
- dirty IO/dirty CPU pressure;
- live-buffer/native payload hard limits and rejected puts;
- slow web request path with method/path/status/duration and phase timings for
  expensive snapshots.

Если UI показывает counter, backend должен считать его из актуального source.
Нельзя оставлять график подключенным к старому BEAM path после переноса записи
в native direct path.

## 18. Runtime tuning

Runtime tuning не должен ломать инварианты.

Разрешено менять:

- concurrency;
- TTL;
- memory caps;
- scheduler pause/enable flags;
- flush intervals;
- diagnostic verbosity.

Запрещено runtime flag-ом незаметно включать старый source of truth, hidden
filesystem fallback или прямую запись индекса в обход Actual.

Изменение tuning из UI не должно сбрасываться polling refresh-ом до применения.
Запущенная job должна явно показывать, какие параметры были приняты, какие
остались pending, и какие фактически используются worker-ами.

## 19. Tests and rollout

Нельзя считать изменение безопасным только потому, что оно ускоряет один
профиль.

Для изменений в Actual/materializer/delete/read path нужны тесты хотя бы на:

- append segment;
- duplicate planner prevention;
- delete queued -> active -> done;
- whole-hour delete;
- tombstone guard;
- HIDX-before-CIDX;
- CIDX/PIDX journal replay;
- absent HIDX as deleted, если это часть recovery policy;
- present dirty journal record reloads real HIDX/PIDX state instead of trusting
  stale journal summary;
- read path sees Actual before disk materialization;
- materializer does not read legacy index in hot path;
- crash/restart recovery boundary.

Rollout должен иметь canary/diagnostics. Если production symptom расходится с
ожиданием, сначала добавляются counters/timings, потом меняется architecture
path.

## 20. Правило недосказанности

Если будущий агент или разработчик не понимает, как применить эти принципы к
конкретному месту, он не должен "догадываться" через старую модель.

Правильное действие:

1. зафиксировать вопрос в TODO или рядом с этим документом;
2. оставить compatibility path только с явным названием и diagnostics;
3. не выдавать временный workaround за целевую архитектуру;
4. не расширять BEAM legacy structures вместо Actual API;
5. не добавлять новый cache без owner-а, TTL/eviction policy и dashboard stats.

Короткая формула: внешние модули говорят Actual факты и читают Actual
projections; Actual/materializer internally owns disk mirrors and files; disk
lag допустим, freshness lag в Actual - нет.
