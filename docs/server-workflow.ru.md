# Workflow SesameDVR-сервера

Документ описывает текущую модель работы DVR-узла в ветке `elexir-webrtc`:
как ingest producer пишет сегменты, как обновляются `HourIndex`,
`CameraIndex` и `VolumeIndex`, как retention planner выбирает устаревшие
данные и как `DeleteQueue` физически удаляет файлы.

Смежные документы:

- [elixir-architecture.ru.md](./elixir-architecture.ru.md) - общий runtime и
  HLS/WebRTC path.
- [dvr-storage-configuration.ru.md](./dvr-storage-configuration.ru.md) - схема
  storage volumes и политики записи.
- [runtime-tuning-settings.ru.md](./runtime-tuning-settings.ru.md) - полный
  справочник Runtime tuning UI.
- [retention-index-mutation-architecture.ru.md](./retention-index-mutation-architecture.ru.md) -
  инварианты retention и мутаций индексов.

## Главные инварианты

1. `HourIndex` - ближайший durable source of truth после файлов сегментов.
   Новый сегмент должен быстро попасть в `.hour_index*.hidx`.
2. `CameraIndex` и `VolumeIndex` - материализованные индексы верхнего уровня.
   Они ускоряют чтение и retention lookup, но могут отставать от `HourIndex`.
3. Запись сегмента не должна ждать retention, `CameraIndexMaterializer` или
   `VolumeIndexMaterializer`.
4. Retention ставит устаревшие files/dirs в `DeleteQueue`, физическое удаление
   проходит через общий IO pipeline, а затем index feedback/tombstones убирают
   удалённые часы из `HourIndex`/`CameraIndex`/`VolumeIndex`. После аварии
   возможны orphan-файлы, их добирают repair/orphan scan.
5. Разные уровни индекса не должны писать один и тот же файл из нескольких
   процессов. Один key - один логический writer.
6. Тяжелое metadata IO и delete IO проходят через Native IO Gateway /
   Disk IO scheduler lanes, чтобы не превратить запись и удаление в
   неограниченный параллельный шторм.

## Участники процесса

| Участник | Роль |
| --- | --- |
| `Boot` / `Camera.RuntimeReconciler` | Приводят runtime камер к config: запускают и останавливают `Camera.Supervisor`. |
| `Camera.FFmpegRunner` | Управляет жизненным циклом ingest producer для одной камеры. Название историческое: сейчас основной producer - native `ffmpeg_nif`. |
| `Ingest.FFmpegNifProducer` / native writer | Читает источник, режет поток на self-initializing fMP4 segments и пишет их в выбранный volume. |
| `ArchiveTargetBroker` | Выбирает путь и volume для следующего сегмента, принимает commit events от native writer. |
| `ArchiveCommitQueue` | Шардированно обрабатывает commit events, чтобы producer не выполнял metadata registration напрямую. |
| `ArchiveIndexQueue` | Шардированно и пакетно регистрирует новые сегменты в `HourIndex`. |
| `ArchiveCatalogQueue` | Coalesce-ит dirty hour updates и обновляет `HourIndexCache` для последующей материализации верхних индексов. |
| `HourIndexCache` | In-memory cache последних `HourIndex` payload и pending deltas по `{volume,camera}` для `CameraIndexMaterializer`. |
| `CameraIndexMaterializer` | Асинхронно собирает `CameraIndex` из `HourIndexCache` deltas. |
| `CameraIndexCache` | Cache `.camera_index` reads и отдельная pending delta table для `VolumeIndexMaterializer`. |
| `VolumeIndexMaterializer` | Асинхронно обновляет `VolumeIndex` из готовых CameraIndex summaries. |
| `Retention.Scheduler` | Решает, когда запускать retention tick и сколько камер обрабатывать. |
| `Retention.Cleaner` | Строит кандидатов на удаление через catalog/cache/filesystem fallback и формирует логические изменения. |
| `Retention.IndexMutationQueue` | Шардированно применяет retention mutations к `HourIndex` и обновляет `HourIndexCache`. |
| `Retention.DeleteQueue` | Физически удаляет файлы и hour-директории с лимитами concurrency. |
| `DiskIoScheduler` | Общий регулятор metadata IO lanes: archive/index/delete/materializer operations. |
| `RecordingStatusCache` | Держит merged ranges по камерам для `recording_status`/timeline UI. |

## Общая схема данных

```mermaid
flowchart LR
  A["Camera.FFmpegRunner"] --> B["FFmpegNifProducer / native ingest"]
  B --> C["ArchiveTargetBroker target_for(camera, ts)"]
  C --> B
  B --> D["fMP4 segment on volume"]
  B --> E["archive segment committed event"]
  E --> F["ArchiveCommitQueue"]
  F --> G["ArchiveTargetBroker.register_committed_segment"]
  G --> H["ArchiveIndexQueue"]
  H --> I["HourIndex file"]
  H --> J["ArchiveCatalogQueue"]
  J --> K["HourIndexCache latest + camera deltas"]
  K --> L["CameraIndexMaterializer"]
  L --> M["CameraIndex file"]
  L --> N["CameraIndexCache volume deltas"]
  N --> O["VolumeIndexMaterializer"]
  O --> P["VolumeIndex file"]

  Q["Retention.Scheduler"] --> R["Retention.Cleaner"]
  R --> S["IndexMutationQueue"]
  R --> T["DeleteQueue"]
  S --> I
  S --> K
  T --> U["rm files / rm_rf hour dirs"]
  T -. "missing dir feedback" .-> S
```

## Запуск потоков и ingest producers

Config хранится в `Config.Store`. При старте `Boot` и дальше
`Camera.RuntimeReconciler` смотрят, какие камеры должны работать, и для каждой
активной камеры поднимают:

```text
Camera.Supervisor(<camera>)
└─ Camera.FFmpegRunner
   └─ Ingest.FFmpegNifProducer
```

`FFmpegRunner` выбирает producer через `Ingest.ProducerSelector`. В текущей
production-модели основной producer - `ffmpeg_nif`: native Rustler NIF на базе
FFmpeg libraries. Он открывает источник камеры, читает packets, формирует
self-initializing fMP4 segments и может параллельно отдавать video samples в
native WebRTC/WHEP path.

Для записи каждого сегмента native writer делает два логических шага:

1. Получает target у `ArchiveTargetBroker`: volume id, tmp path, final segment
   path, relative path, hour key.
2. Пишет tmp fMP4, патчит metadata/byteranges, атомарно переименовывает tmp в
   final path и отправляет commit event.

`ArchiveTargetBroker` выбирает volume согласно storage policy:

- `single` - один заданный volume;
- `round_robin` / `weighted_round_robin` - распределение по курсору;
- `least_used` - выбор менее заполненного volume;
- `scope=camera` - камера закрепляется за volume по hash имени камеры;
- `scope=camera_segment` - сегменты одной камеры размазываются по volumes;
- `scope=global` - общий cursor для всех камер.

Для режима "одна камера пишет на один диск" нужен `MultiVolume` с
`scope=camera` и policy type `round_robin` или `weighted_round_robin`.
`single` тоже не размазывает сегменты одной камеры, но пишет все камеры в один
выбранный primary volume, поэтому для распределения камер по дискам он не
подходит.

## Путь записи сегмента

После commit event запись проходит так:

1. `ArchiveCommitQueue` принимает событие
   `:sesame_dvr_archive_segment_committed` и шардирует его по имени камеры.
2. `ArchiveCommitQueue` вызывает
   `ArchiveTargetBroker.register_committed_segment`.
3. Broker собирает metadata сегмента: duration, byteranges, MP4 timing,
   `volume_id`, `hour_key`, full path.
4. Для обычного archive path broker отправляет регистрацию в
   `ArchiveIndexQueue.enqueue`.
5. `ArchiveIndexQueue` группирует регистрации по ключу
   `{volume_id,camera,hour_key,hour_path}`.
6. При drain очередь пишет пакет segment registrations в `HourIndex`.
7. Из результата регистрации формируются catalog updates для
   `ArchiveCatalogQueue`.
8. `SegmentIndex` соответствующей камеры получает append event для горячего
   playback/status path.

Важное следствие: media bytes пишутся native writer'ом, а metadata registration
идет отдельным BEAM pipeline. Нормальный ingest hot path не должен выполнять
`CameraIndex` или `VolumeIndex` rewrite на каждый сегмент.

## HourIndex

`HourIndex` живет на каждом volume рядом с hour-директорией:

```text
segments/<camera>/YYYY/MM/DD/HH/.hour_index.<writer>.hidx
```

`.term` остаётся legacy fallback для старых архивов и migration/repair paths.

Он описывает содержимое одного часа:

- camera/hour identity;
- список segment entries;
- from/to timestamps;
- bytes/segment count;
- summary/ranges;
- generation/fingerprint metadata;
- tombstones от retention writer.

Новый сегмент добавляется через ingest writer. Retention не переписывает горячий
ingest writer-файл: он пишет tombstones/changes своим shard writer id. Read path
мерджит writer states и получает логическое состояние часа.

`HourIndex` используется:

- HLS/archive playback и `SegmentIndex` updates;
- retention lookup для точного пограничного часа;
- `CameraIndexMaterializer` как входные summaries;
- repair modes, которые восстанавливают `CameraIndex` по `HourIndex`.

## ArchiveCatalogQueue и HourIndexCache

`ArchiveCatalogQueue` не является writer-ом `CameraIndex` или `VolumeIndex`.
Ее задача - coalesce dirty `HourIndex` updates и обновить in-memory состояние,
из которого верхние materializers потом сами построят свои индексы.

Что хранит `HourIndexCache`:

- latest loaded `HourIndex` payload по `{volume_id,hour_path,generation}`;
- pending camera deltas по `{volume_id,camera}`;
- для каждого delta - hour entries в состоянии `:present` или `:deleted`;
- queued time/generation для ack и сортировки oldest-first.

Новый более свежий `HourIndex` для того же `{volume,camera,hour}` заменяет
старый pending entry. Это важно: materializer-у не нужно применять 100
промежуточных состояний часа, ему нужна самая свежая версия summary.

Если `HourIndex` удален полностью, `HourIndexCache.mark_latest_deleted` кладет
delete marker. Тогда `CameraIndexMaterializer` удалит этот час из
соответствующего `CameraIndex`.

## CameraIndexMaterializer

`CameraIndexMaterializer` работает автономно. Он не вызывается синхронно из
ingest producer и не должен блокировать запись сегмента.

Алгоритм одного slice:

1. Берет pending keys из `HourIndexCache.camera_delta_keys(order: :oldest)`.
2. Выбирает до `max_cameras_per_slice`.
3. Interleave-ит keys по volumes, чтобы не обрабатывать все задачи одного
   диска подряд.
4. Параллелит обработку через `Task.async_stream` до `max_workers`.
5. Каждая задача проходит через `DiskIoScheduler` lane
   `:camera_index_materializer`.
6. Для `{volume,camera}` materializer читает delta из `HourIndexCache`.
7. Из `:present` entries берет готовые `HourIndex` snapshots.
8. Из `:deleted` entries формирует список удаляемых `hour_key`.
9. Вызывает `CameraIndex.apply_hour_changes_with_stats`.
10. При успехе ack-ает delta в `HourIndexCache`.
11. Если `CameraIndex` изменился, кладет summary/upsert/delete в
    `CameraIndexCache.mark_volume_index_pending`.

`CameraIndex` содержит, по сути, per-camera map часов на конкретном volume:

- `hour_key`;
- `hour_path`;
- `index_file`;
- `from_unix_ms` / `to_unix_ms`;
- `segment_count`;
- `bytes`;
- latest segment timestamp;
- generation/status;
- summary/ranges часа.

`CameraIndex` может отставать от `HourIndex`. Это нормально, если lag находится
в допустимом окне. Playback для горячего хвоста может опираться на `SegmentIndex`
и cache, а retention/catalog repair должны уметь работать с source of truth
ниже по цепочке.

## CameraIndexCache

`CameraIndexCache` сейчас выполняет две разные роли:

1. Cache чтения `.camera_index` файлов и списков paths для playback/status
   read paths.
2. Pending delta table для `VolumeIndexMaterializer`.

Вторая роль не делает `VolumeIndex` зависимым от `HourIndex`: в эту table
кладутся уже готовые `CameraIndex.summary(camera_index)` после успешной
материализации `CameraIndex`.

Формат pending delta для `VolumeIndex`:

```text
{volume_id, volume_root, camera, generation, queued_ms, action, camera_summary}
```

`action` обычно `:upsert` или `:delete`. Если для той же камеры пришло новое
изменение до обработки старого, generation увеличивается, а queued time
остается старым, чтобы task не становился моложе и не отъезжал в конец очереди.

Для `VolumeIndexMaterializer` cache также умеет отдавать отдельный список
pending volumes через `volume_delta_volume_keys/1` и фильтровать pending camera
deltas по выбранным volumes. Это нужно, чтобы materializer сначала равномерно
продвигался по volumes, а уже внутри выбранных volumes брал самые старые camera
summaries.

## VolumeIndexMaterializer

`VolumeIndexMaterializer` тоже автономный. Он ничего не знает о `HourIndex`.
Его вход - pending camera summaries из `CameraIndexCache`.

Алгоритм:

1. Берет список pending volumes из `CameraIndexCache.volume_delta_volume_keys()`.
2. Проходит volumes курсором, выбирая до `max_volumes_per_tick`.
3. Только для выбранных volumes берет pending camera summaries через
   `CameraIndexCache.volume_delta_keys(order: :oldest, volumes: selected)`.
4. Внутри выбранных volumes берет до `max_cameras_per_slice` самых старых
   camera deltas.
5. Группирует targets по `{volume_id, root}`.
6. Для каждого volume один раз загружает текущий `VolumeIndex`.
7. Собирает map upserts и список deletes по камерам.
8. Одним вызовом `VolumeIndex.apply_camera_summary_changes` применяет изменения.
9. Делает один save `VolumeIndex` на volume, если реально были изменения.
10. Ack-ает обработанные camera deltas по generation.

Volume cursor нужен для fairness между дисками. Без него глобальная сортировка
по самым старым camera deltas могла долго переобрабатывать один volume и
оставлять остальные volumes с растущим lag. С cursor-ом ключевой порядок такой:
сначала bounded slice volumes, затем oldest camera summaries внутри выбранных
volumes.

`VolumeIndex` - coarse summary volume-level. В нормальном режиме на каждом
volume нужен один такой индекс. Он ускоряет lookup: можно быстро понять, какие
камеры/часы на volume потенциально имеют данные, не обходя все директории.

`VolumeIndex` может отставать от `CameraIndex`, а `CameraIndex` может отставать
от `HourIndex`. Свежесть распространяется волной:

```text
segment files -> HourIndex -> HourIndexCache -> CameraIndex -> CameraIndexCache -> VolumeIndex
```

## Retention Scheduler

`Retention.Scheduler` - coordinator. Сам GenServer не делает долгий cleanup:
он запускает Task под `RetentionTaskSupervisor`, чтобы Dashboard/API оставались
отзывчивыми.

На каждом tick scheduler:

1. Загружает config или берет `Config.Store` при cursor catch-up.
2. Проверяет `DeleteQueue` backlog.
3. Если delete backlog выше порога, делает pause tick: archive/previews не
   планируются, следующий tick ставится с backlog delay.
4. Если backlog acceptable, вызывает:
   - `Cleaner.cleanup_with_report` для archive retention;
   - `Cleaner.cleanup_previews_with_report` для preview retention;
   - `TimelapseGenerator.cleanup_with_report`, если timelapse interval due.
5. Обновляет metrics для Dashboard: phases, cursor, work counters, lookup
   timings, next delay.
6. Выбирает следующий interval: обычный config interval, catch-up delay,
   cursor catch-up delay, pressure delay или urgent 1s path.

Scheduler использует cursor по камерам. Это не "каждый tick все 1017 камер":
он берет slice до `retention_max_cameras_per_tick` и продолжает с места, где
остановился. Поэтому ключевая метрика - продвижение cursor и возраст полного
цикла.

## Retention Cleaner

`Retention.Cleaner` отвечает за выбор того, что уже устарело.

Основной catalog path:

1. Для каждого online volume строится retention catalog handle.
2. По `VolumeIndex`/`CameraIndex`/retention catalog cache определяется, есть ли
   для камеры потенциальная работа.
3. Для candidate hours загружается/используется cached workset.
4. Для полностью просроченных hour-директорий cleaner может поставить dir task.
5. Для пограничного часа cleaner должен читать `HourIndex`, потому что надо
   удалить только часть segment entries, а не весь час.
6. Результат cleanup превращается в:
   - index mutations для `IndexMutationQueue`;
   - physical delete tasks для `DeleteQueue`;
   - updates retention catalog cache.

Filesystem fallback используется только как страховка, когда catalog lookup не
дал данных или catalog поврежден/неполон. На больших nodes fallback может быть
дорогим, поэтому он вынесен в runtime setting.

Retention catalog cache внутри `Cleaner` хранит:

- camera summary cache;
- changed hour cache;
- deleted hours markers;
- camera worksets;
- счетчики hit/miss/expired/load ms/prune.

Этот cache нужен именно Planner/Cleaner path, чтобы на повторном tick не читать
те же `CameraIndex`/`HourIndex` с диска.

## IndexMutationQueue

`Retention.IndexMutationQueue` применяет логические изменения, найденные
Cleaner-ом.

Вход:

```text
%{
  volume: Volume,
  deletes_by_camera: %{camera => [hour_key]},
  upserts: [%{camera, hour_key, hour_path, hour_index, deleted_filenames}]
}
```

Очередь:

- шардируется;
- coalesce-ит mutations по `{volume_id, root, camera}`;
- объединяет delete hours;
- оставляет только последний upsert для `{camera,hour_key,hour_path}`;
- flush-ится по delay/force delay;
- применяет IO через `DiskIoScheduler` lane `:retention_index`.

При flush:

1. Для частично очищенных часов вызывает `HourIndex.tombstone_segments`.
2. Кладет свежий logical hour state в `HourIndexCache.put_latest`.
3. Для удаленных часов вызывает `HourIndexCache.mark_latest_deleted`.
4. Не переписывает `CameraIndex` напрямую.
5. `CameraIndexMaterializer` позже увидит deltas из `HourIndexCache`.

Так retention не конкурирует с ingest writer за один и тот же hot
`.hour_index` writer file.

## DeleteQueue

`DeleteQueue` - физическое удаление. В нее попадают file tasks и dir tasks.

Основные свойства:

- дедупликация tasks по path/type;
- приоритет hour-dir deletes над отдельными files;
- учет очередей по volume;
- лимиты active tasks и active dir deletes;
- отдельный лимит dir deletes per volume;
- пакетное удаление нескольких dir tasks одним worker-ом, если это безопасно;
- completed cache, чтобы повторно не ставить уже завершенные deletes;
- cached stats, чтобы Dashboard не блокировался на тяжелом GenServer call.

Физическое удаление идет через `RawFileIO.rm`/`RawFileIO.rm_rf` и
`DiskIoScheduler` lanes `:delete_file` / `:delete_dir`.

Если dir delete обнаружил missing hour dir, это считается успешным физическим
состоянием для удаления, но может породить index feedback: missing dir означает,
что индекс еще мог считать этот час существующим. Тогда `DeleteQueue` ставит
tombstone feedback в `IndexMutationQueue`. При `DeleteQueue.flush()` этот
feedback не обязан каскадно дожидаться `CameraIndex/VolumeIndex` materializers:
логический feedback попадает в `HourIndexCache`, а верхние индексы догоняют
автономно.

Почему очередь может расти при остановленном Planner:

- в нее уже были поставлены tasks раньше;
- DeleteQueue может принимать feedback/queued tasks от уже выполнявшихся
  cleanup операций;
- active worker может обрабатывать большие dir batches, пока новые задачи еще
  находятся в queued;
- график pending показывает queued + active, поэтому на коротких интервалах
  pending может расти или стоять, даже если planner уже paused.

## DiskIoScheduler

`DiskIoScheduler` регулирует metadata IO по lanes и volumes. Его задача -
ограничить одновременные операции, которые конкурируют за filesystem metadata:

- archive index writes;
- archive catalog queue handoff;
- retention index writes;
- delete file/dir;
- camera index materializer;
- volume index materializer.

Если `Disk IO pressure` растет, это не обязательно значит, что один конкретный
процесс "завис". Часто это значит, что несколько lanes одновременно хотят
metadata IO, а permits ограничивают fan-out. Для CameraIndex materializer есть
отдельные runtime поля lane max active и max per volume.

## RecordingStatusCache и playback ranges

`recording_status.json` и timeline ranges могут требовать merge ranges из
множества `CameraIndex` placements. Чтобы viewer refresh не делал это каждый
раз, `RecordingStatusCache` держит готовые merged ranges per camera.

Cache работает как request cache: один запрос собирает storage ranges из
`CameraIndex`, следующие запросы к той же камере в пределах
`recording_status_cache_ttl_ms` получают готовый merged result. Live hot-tail
добавляется отдельно при формировании ответа, поэтому cache не пересобирается
фоном на каждое изменение `CameraIndex`.

## Настройки обычной админки

| Настройка | Где | Влияние |
| --- | --- | --- |
| `segmentDuration` | Основные настройки DVR | Длина fMP4 segment. При 4s и 1000 камерах ingest создает около 250 segment commits/sec. |
| `liveWindow` | Основные настройки DVR | Размер live buffer/window. Влияет на live HLS и live-buffer prune. |
| `cleanupIntervalMinutes` | Основные настройки DVR | Базовый retention interval. В pressure/catch-up режимах scheduler часто выбирает меньшие delays. |
| `retentionDays` | Stream config | Срок хранения архива камеры. Может быть глобальный/default или per-camera. |
| `timelapseEnabled` | Stream config | Включает timelapse workflow для камеры. |
| `timelapseFramesPerHour` | Stream config | Частота raw timelapse frames. |
| `timelapseRetentionDays` | Stream config | Срок хранения timelapse chunks. |
| `timelapsePlaybackFps` | Stream config | FPS playback timelapse. |
| `storage.mode` | Storage settings | `SingleVolume` или `MultiVolume`. |
| `storage.writePolicy.type` | Storage settings | Как выбирается volume: single/round_robin/weighted_round_robin/least_used. |
| `storage.writePolicy.scope` | Storage settings | Гранулярность распределения: camera, camera_segment, global. |
| `storage.requireMountpoints` | Storage settings | Защита от записи в пустую директорию, если диск не смонтирован. |
| `volume.enabled` | Storage volume | Volume читается сервером. |
| `volume.writable` | Storage volume | Volume может принимать новые segments. |
| `volume.maxUsagePercent` / `minFreeBytes` | Storage volume | Исключают volume из writer path при заполнении. |

## Runtime tuning: как читать source

Runtime tuning доступен в UI `Настройки -> Runtime tuning` и через API:

- `GET /api/system/runtime-tuning`;
- `PATCH /api/system/runtime-tuning`;
- `POST /api/system/runtime-tuning/reset`;
- `POST /api/system/runtime-tuning/persist-startup`.

`source` рядом с полем показывает, откуда взято значение:

- `default` - дефолт кода;
- `env` - process environment;
- `app_env` - `Application.get_env`;
- `state` - живой GenServer state;
- `runtime_env` / `runtime_app_env` / `runtime_state` - изменено через UI/API;
- `unavailable` - процесс не отвечает или не запущен.

Кнопка `Сохранить текущие runtime-настройки в start-up конфиг` переносит только
значимые отличия в env-файл. Она не дампит все дефолты.

## Runtime tuning: Retention scheduler / cleaner

| Поле | Startup env | Что меняет |
| --- | --- | --- |
| `enabled` | `SESAME_DVR_RETENTION_SCHEDULER_ENABLED` | Запуск новых retention ticks. Уже поставленные delete tasks продолжают жить в DeleteQueue. |
| `retention_max_cameras_per_tick` | `SESAME_DVR_RETENTION_MAX_CAMERAS_PER_TICK` | Размер camera slice за tick. Больше - быстрее полный обход, выше burst metadata IO. |
| `retention_max_expired_dirs_per_camera` | `SESAME_DVR_RETENTION_MAX_EXPIRED_DIRS_PER_CAMERA` | Сколько hour dirs можно поставить за камеру за проход. |
| `retention_max_expired_files_per_camera` | `SESAME_DVR_RETENTION_MAX_EXPIRED_FILES_PER_CAMERA` | Сколько отдельных files можно поставить за камеру за проход. |
| `retention_catchup_delay_ms` | `SESAME_DVR_RETENTION_CATCHUP_DELAY_MS` | Базовая задержка catch-up tick. |
| `retention_cursor_catchup_delay_ms` | `SESAME_DVR_RETENTION_CURSOR_CATCHUP_DELAY_MS` | Задержка между cursor catch-up ticks. |
| `retention_volume_pressure_cursor_catchup_delay_ms` | `SESAME_DVR_RETENTION_VOLUME_PRESSURE_CURSOR_CATCHUP_DELAY_MS` | Cadence при pressure по volumes. |
| `retention_delete_backlog_cursor_catchup_delay_ms` | `SESAME_DVR_RETENTION_DELETE_BACKLOG_CURSOR_CATCHUP_DELAY_MS` | Cadence, когда DeleteQueue backlog уже большой. |
| `retention_delete_backlog_pause_pending` | `SESAME_DVR_RETENTION_DELETE_BACKLOG_PAUSE_PENDING` | Верхний hysteresis threshold для pause planner из-за delete backlog. |
| `retention_delete_backlog_resume_pending` | `SESAME_DVR_RETENTION_DELETE_BACKLOG_RESUME_PENDING` | Нижний hysteresis threshold для resume planner. |
| `retention_delete_backlog_hard_pause_pending` | `SESAME_DVR_RETENTION_DELETE_BACKLOG_HARD_PAUSE_PENDING` | Жесткий аварийный threshold pending. |
| `retention_catalog_lookup_enabled` | `SESAME_DVR_RETENTION_CATALOG_LOOKUP_ENABLED` | Включает быстрый catalog-based lookup. |
| `retention_filesystem_fallback_enabled` | `SESAME_DVR_RETENTION_FILESYSTEM_FALLBACK_ENABLED` | Разрешает filesystem fallback. Полезно для repair, но дорого на больших nodes. |
| `retention_directory_delete_queue_limit` | `SESAME_DVR_RETENTION_DIRECTORY_DELETE_QUEUE_LIMIT` | Глобальный лимит dir-delete tasks за tick. |
| `retention_catalog_cache_ttl_ms` | `SESAME_DVR_RETENTION_CATALOG_CACHE_TTL_MS` | TTL volume/hour catalog cache. |
| `retention_catalog_camera_cache_ttl_ms` | `SESAME_DVR_RETENTION_CATALOG_CAMERA_CACHE_TTL_MS` | TTL camera worksets и camera summary cache. |
| `retention_catalog_cache_max_bytes` | `SESAME_DVR_RETENTION_CATALOG_CACHE_MAX_BYTES` | Memory budget retention catalog cache. |
| `retention_catalog_cache_prune_batch` | `SESAME_DVR_RETENTION_CATALOG_CACHE_PRUNE_BATCH` | Размер prune batch cache. |
| `retention_volume_cleanup_concurrency` | `SESAME_DVR_RETENTION_VOLUME_CLEANUP_CONCURRENCY` | Сколько volume cleanup веток cleaner ведет параллельно. |
| `retention_volume_pressure_headroom_percent` | `SESAME_DVR_RETENTION_VOLUME_PRESSURE_HEADROOM_PERCENT` | Насколько агрессивно считать volume pressure. |
| `retention_volume_pressure_min_percent` | `SESAME_DVR_RETENTION_VOLUME_PRESSURE_MIN_PERCENT` | Минимальный used percent для pressure logic. |

## Runtime tuning: DeleteQueue

| Поле | Startup env | Что меняет |
| --- | --- | --- |
| `enabled` | `SESAME_DVR_RETENTION_DELETE_QUEUE_ENABLED` | Запуск новых drain cycles. |
| `max_workers` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_WORKERS` | Максимум delete worker processes. |
| `max_active_tasks` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_TASKS` | Глобальный лимит active delete tasks. |
| `max_active_dirs` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_DIRS` | Глобальный лимит одновременных dir deletes. |
| `max_active_dirs_per_volume` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_ACTIVE_DIRS_PER_VOLUME` | Лимит dir deletes на volume. |
| `max_tasks_per_worker` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_TASKS_PER_WORKER` | Размер file batch на worker. |
| `max_dirs_per_worker` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DIRS_PER_WORKER` | Размер dir batch на worker. |
| `max_ops_per_drain` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_OPS_PER_DRAIN` | Сколько операций drain может стартовать за проход. |
| `max_dirs_per_drain` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DIRS_PER_DRAIN` | Сколько dir tasks drain может стартовать за проход. |
| `max_drain_ms` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_DRAIN_MS` | Wall-clock budget одного drain. |
| `drain_interval_ms` | `SESAME_DVR_RETENTION_DELETE_QUEUE_DRAIN_INTERVAL_MS` | Обычный interval drain. |
| `fast_drain_pending` | `SESAME_DVR_RETENTION_DELETE_QUEUE_FAST_DRAIN_PENDING` | Pending threshold для fast mode. |
| `fast_drain_interval_ms` | `SESAME_DVR_RETENTION_DELETE_QUEUE_FAST_DRAIN_INTERVAL_MS` | Interval fast mode. |
| `max_queued_files` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_QUEUED_FILES` | Жесткий лимит queued file tasks, `0` - отключен. |
| `max_queued_dirs` | `SESAME_DVR_RETENTION_DELETE_QUEUE_MAX_QUEUED_DIRS` | Жесткий лимит queued dir tasks, `0` - отключен. |

## Runtime tuning: Archive catalog queue

| Поле | Startup env | Что меняет |
| --- | --- | --- |
| `enabled` | `SESAME_DVR_ARCHIVE_CATALOG_QUEUE_ENABLED` | Включает handoff dirty HourIndex updates в cache/materializer pipeline. |
| `catalog_flush_max_updates` | `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_UPDATES` | Max distinct dirty hours на shard до flush. |
| `catalog_flush_max_cameras` | `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_CAMERAS` | Max cameras за catalog flush batch. |
| `catalog_flush_delay_ms` | `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS` | Idle delay перед flush. |
| `catalog_force_flush_ms` | `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS` | Максимальный возраст dirty updates до принудительного flush. |

## Runtime tuning: Index materializers

| Секция | Поле | Startup env | Что меняет |
| --- | --- | --- | --- |
| CameraIndex materializer | `enabled` | `SESAME_DVR_CAMERA_INDEX_MATERIALIZER_ENABLED` | Включает materialization из `HourIndexCache`. |
| CameraIndex materializer | `idle_delay_ms` | `SESAME_DVR_CAMERA_INDEX_MATERIALIZER_IDLE_MS` | Пауза при отсутствии pending. |
| CameraIndex materializer | `slice_delay_ms` | `SESAME_DVR_CAMERA_INDEX_MATERIALIZER_SLICE_DELAY_MS` | Пауза между slices при backlog. |
| CameraIndex materializer | `max_cameras_per_slice` | `SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_CAMERAS_PER_SLICE` | Размер slice `{volume,camera}`. |
| CameraIndex materializer | `max_workers` | `SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS` | Параллельные workers materializer-а. |
| CameraIndex materializer | `max_workers_per_volume` | `SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME` | Максимум параллельных workers на один volume; `1` означает один `.cidx` patch на диск. |
| Disk IO Scheduler | `max_active` | `SESAME_DVR_DISK_IO_MAX_ACTIVE` | Глобальный BEAM-side fan-out; `0` - без лимита. |
| Disk IO Scheduler | `max_active_per_volume` | `SESAME_DVR_DISK_IO_MAX_ACTIVE_PER_VOLUME` | BEAM-side fan-out на один volume; `0` - без лимита. |
| Disk IO Scheduler | `*_weight` | `SESAME_DVR_DISK_IO_<LANE>_WEIGHT` | Вес lane в weighted dispatch. В UI вынесены основные lanes: `archive_index_hour`, `camera_index_materializer`, `volume_index_materializer`, `retention_index`, `delete_file`, `delete_dir`. |
| Disk IO Scheduler | `*_max_active` | `SESAME_DVR_DISK_IO_<LANE>_MAX_ACTIVE` | Глобальный fan-out конкретной lane. |
| Disk IO Scheduler | `*_max_per_volume` | `SESAME_DVR_DISK_IO_<LANE>_MAX_PER_VOLUME` | Fan-out конкретной lane на один volume. |
| VolumeIndex materializer | `enabled` | `SESAME_DVR_VOLUME_INDEX_MATERIALIZER_ENABLED` | Включает materialization из `CameraIndexCache`. |
| VolumeIndex materializer | `idle_delay_ms` | `SESAME_DVR_VOLUME_INDEX_MATERIALIZER_IDLE_MS` | Пауза при отсутствии pending. |
| VolumeIndex materializer | `slice_delay_ms` | `SESAME_DVR_VOLUME_INDEX_MATERIALIZER_SLICE_DELAY_MS` | Пауза между slices при backlog. |
| VolumeIndex materializer | `max_volumes_per_tick` | `SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_VOLUMES_PER_TICK` | Сколько volumes обойти за один tick volume cursor-а. |
| VolumeIndex materializer | `max_cameras_per_slice` | `SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_CAMERAS_PER_SLICE` | Сколько самых старых camera summaries внутри выбранных volumes обработать за slice. |

## Runtime tuning: caches

| Секция | Поле | Startup env | Что меняет |
| --- | --- | --- | --- |
| CameraIndex cache | `storage_camera_index_cache_ttl_ms` | `SESAME_DVR_STORAGE_CAMERA_INDEX_CACHE_TTL_MS` | TTL `.camera_index` cache. |
| CameraIndex cache | `storage_camera_index_cache_max_size` | `SESAME_DVR_STORAGE_CAMERA_INDEX_CACHE_MAX_SIZE` | Max entries cache. |
| CameraIndex cache | `storage_camera_index_cache_max_bytes` | `SESAME_DVR_STORAGE_CAMERA_INDEX_CACHE_MAX_BYTES` | Memory budget cache. |
| CameraIndex volume delta cache | `storage_camera_index_delta_cache_max_size` | `SESAME_DVR_STORAGE_CAMERA_INDEX_DELTA_CACHE_MAX_SIZE` | Max pending rows для `VolumeIndexMaterializer`. Отдельного поля UI сейчас нет; если не задано, используется `storage_hour_index_cache_delta_max_size`. |
| HourIndex cache | `storage_hour_index_cache_ttl_ms` | `SESAME_DVR_STORAGE_HOUR_INDEX_CACHE_TTL_MS` | TTL latest/delta HourIndex cache. |
| HourIndex cache | `storage_hour_index_cache_max_size` | `SESAME_DVR_STORAGE_HOUR_INDEX_CACHE_MAX_SIZE` | Max latest HourIndex payload entries. |
| HourIndex cache | `storage_hour_index_cache_delta_max_size` | `SESAME_DVR_STORAGE_HOUR_INDEX_CACHE_DELTA_MAX_SIZE` | Max pending camera delta rows для `CameraIndexMaterializer`; также fallback limit для CameraIndex volume delta cache. |
| Recording status cache | `recording_status_cache_ttl_ms` | `SESAME_DVR_RECORDING_STATUS_CACHE_TTL_MS` | TTL merged ranges cache. |
| Recording status cache | `recording_status_cache_max_entries` | `SESAME_DVR_RECORDING_STATUS_CACHE_MAX_ENTRIES` | Max camera entries. |

## Что смотреть на Dashboard

| Симптом | Секции Dashboard |
| --- | --- |
| Ingest CPU растет | `CPU`, `Ingest CPU`, `Archive write catalog`, `Disk IO pressure`. |
| Запись сегментов падает | `File flow`, `Archive write catalog`, `Archive target broker`, native thread stats. |
| CameraIndex отстает | `Retention index -> Camera materializer`: pending, oldest age, slice age, apply p50/p95/max, active workers. |
| VolumeIndex отстает | `Retention index -> Volume materializer`: pending cameras/volumes, oldest age, volume cursor, slice volumes/cameras, write ms. |
| Planner долго работает | `Planner timing`: archive phase, archive lookup breakdown, archive index timings. |
| DeleteQueue не разгружается | `DeleteQueue`, `Delete queue graph`, volume queue breakdown, blocked reasons. |
| Disk IO забит | `Disk IO operations`, `Disk IO pressure`, lane/volume pressure. |
| Ranges рваные или stale | `Recording status cache`, `CameraIndex materializer`, repair job status. |

## Как безопасно обновлять сервер

Для минимального риска перед restart/update:

1. Остановить запуск новых ingest streams или дождаться контролируемого режима,
   если цель - drain индексов без write pressure.
2. Выключить/поставить на паузу planner, если надо не наваливать новые deletes.
3. Дождаться `DeleteQueue` до приемлемого pending.
4. Дождаться `IndexMutationQueue.pending = 0`.
5. Дождаться `CameraIndexMaterializer.pending = 0`.
6. Дождаться `VolumeIndexMaterializer.pending = 0`.
7. Только потом перезапускать release.

Идея не в том, что все индексы обязаны быть свежими всегда, а в том, что перед
обновлением лучше не оставлять большой каскад незавершенной работы, если сервер
и так находится под disk pressure.

## Практическая интерпретация lag

- Большой `DeleteQueue.pending` ограничивает planner: scheduler может войти в
  `delete_backlog` и перестать добавлять новые задачи, пока физическое удаление
  не догонит.
- Большой `CameraIndexMaterializer.oldestPendingAgeMs` означает, что
  `HourIndex` уже изменился, но per-camera materialized view еще старый.
- Большой `VolumeIndexMaterializer.oldestPendingAgeMs` означает, что
  `CameraIndex` уже изменился, но coarse volume summary еще старый. Cursor в
  этой секции показывает продвижение по pending volumes, а `slice volumes` и
  `slice cameras` показывают, сколько volumes и camera summaries реально
  попали в последний проход.
- Большой `ArchiveCatalogQueue.backlog` означает, что `HourIndex` записи могут
  быть durable, но cache/materializer handoff задерживается.
- Большой `RecordingStatusCache.stale` может объяснять, почему UI сначала
  показывает старые ranges, а потом они исправляются после refresh.

## Короткая модель в одну строку

Нормальная работа сервера - это не синхронная транзакция через все индексы, а
pipeline с контролируемым lag:

```text
Native segment write
  -> ArchiveCommitQueue
  -> ArchiveIndexQueue
  -> durable HourIndex
  -> ArchiveCatalogQueue / HourIndexCache
  -> CameraIndexMaterializer
  -> CameraIndexCache
  -> VolumeIndexMaterializer
  -> VolumeIndex
```

Retention идет параллельно:

```text
Scheduler
  -> Cleaner
  -> IndexMutationQueue -> HourIndexCache -> CameraIndexMaterializer -> VolumeIndexMaterializer
  -> DeleteQueue -> physical files/dirs removed
```

Такой дизайн допускает небольшое отставание верхних индексов, но защищает
ingest hot path от массовых rewrite-ов `CameraIndex`/`VolumeIndex` и от
физического удаления файлов.
