# SegmentIndex: текущая логика работы

Этот документ описывает фактическую логику
`SesameDvr.DVR.SegmentIndex` после последних оптимизаций CPU.
Основной код находится в
`lib/sesame_dvr/dvr/segment_index.ex`.

## Назначение

`SegmentIndex` это один GenServer на одну камеру. Он держит в памяти индекс
архивных сегментов камеры и отвечает за быстрые ответы на запросы live/archive:

- последние сегменты для live playlist;
- сегменты в диапазоне времени для archive playlist;
- последний сегмент камеры;
- непрерывные диапазоны архива.

Файловая система под `dvrRoot/segments/<camera>` остается источником истины.
`SegmentIndex` ускоряет чтение и снижает количество сканирований диска, но при
сомнениях может пересобрать состояние из файлов.

## Кто с ним взаимодействует

- `Boot` и `Camera.Manager` запускают индекс для каждой камеры под
  `SegmentIndexDynamicSupervisor`.
- `DVR.SegmentWatcher` сообщает о готовых HLS `.m4s` сегментах через
  `segment_created/3`, а также о появлении hour-директорий через
  `archive_changed/2`. Self-indexed archive `.fmp4` события watcher
  отфильтровывает, чтобы не дублировать native/direct index path.
- `Retention.Cleaner` сообщает `archive_changed(camera, :retention_deleted)`,
  если реально удалял archive data.
- `Camera.Manager` сообщает `archive_changed(camera, :runtime_start)` при
  старте runtime и `runtime_stopped/1` при остановке runtime.
- `LiveController`, `ArchiveController`, `PreviewController` и другие
  runtime-компоненты читают `latest_entry`,
  `live_entries`, `entries_in_range` или `ranges`.

## Публичный API

`start_link(%Camera{})`
: стартует GenServer с именем `Names.segment_index(camera.name)` и
  `hibernate_after: 5000`.

`live_entries(camera_name, window)`
: возвращает `%{entries: entries, total_count: total_count}`. Берется хвост
  `entries_array`, затем записи hydrate'ятся полным путем.

`entries_in_range(camera_name, from_unix, to_unix)`
: возвращает записи в диапазоне Unix seconds. Границы ищутся binary search по
  `entries_array`, поэтому archive playlist не сканирует весь архив.

`latest_entry(camera_name)`
: возвращает последнюю известную запись с восстановленным `full_path`.

`ranges(camera_name)`
: возвращает рассчитанные непрерывные диапазоны архива.

`segment_created(camera_name, full_path, metadata \\ %{})`
: асинхронное событие нового сегмента. Сейчас из metadata используется только
  положительная `duration`.

`archive_changed(camera_name, reason \\ :external)`
: асинхронный сигнал, что archive layout мог измениться вне обычного append
  path. Обычно запускает targeted/full reconciliation.

`runtime_stopped/1`, `watcher_available/1`, `watcher_unavailable/2`
: runtime/watchdog сигналы, которые управляют polling/reconciliation режимом.

## Основные структуры состояния

В state есть несколько разных представлений одних и тех же сегментов:

- `entries_array`: главный source of truth для live reads, archive range reads
  и snapshot persistence. Это `:array`, отсортированный по
  `StorageLayout.entry_sort_key(entry)`.
- `total_count`: количество валидных entries в `entries_array`.
- `latest_entry`: последний entry для быстрых проверок и preview/status.
- `ranges`: непрерывные archive ranges, рассчитанные из entries.
- `historical_entries`: старые entries, которые уже не входят в recent hours.
- `historical_ranges`: ranges только для historical entries.
- `recent_hour_entries`: map `%{hour_key => [entries]}` для текущего и
  предыдущего hour в обоих поддерживаемых layouts.
- `recent_hour_entries_dirty`: флаг, что `recent_hour_entries` отстает от
  `entries_array` и должен быть восстановлен перед slow path.
- `recent_hour_keys`: список recent hour keys из `StorageLayout.recent_hour_keys/0`.
- `pending_segment_paths`: dedupe-очередь segment events до применения.
- `segment_apply_scheduled`: защищает от лишних timers применения pending queue.
- `hour_metadata`: metadata hour-директорий, используемая для reconciliation.
- `hour_metadata_dirty_keys`: hour keys, где надо обновить metadata перед
  snapshot, но не на каждый segment event.
- `refresh_in_progress`, `reconciliation_in_progress`,
  `reconcile_queue`, `reconcile_current`: состояние фонового refresh/reconcile.
- `archive_change_pending`, `archive_change_reasons`: отложенные archive
  изменения, если refresh/reconcile уже идет.
- `unsaved_segment_count`, `snapshot_loaded`: управление snapshot persistence.
- `event_driven`, `watcher_available`, `polling_enabled`, `runtime_active`,
  `recent_reconciliation_enabled`: режимы работы при watcher/runtime событиях.

Ключевой инвариант: `entries_array` должен оставаться отсортированным и должен
содержать canonical entries без `full_path`. Полный путь восстанавливается
только на чтении через `hydrate_entry`.

## Старт процесса

При `init/1` процесс:

1. Ставит `Process.flag(:fullsweep_after, 10)`.
2. Читает текущий config, `segments_root`, `camera_path`, интервалы refresh и
   reconcile из `SesameDvr`.
3. Определяет режим event-driven через
   `SesameDvr.segment_index_event_driven?/0`.
4. Определяет `runtime_active` через `Camera.RuntimeState`, с fallback на
   `camera.enabled`.
5. Пытается загрузить snapshot из
   `dvrRoot/segments/<camera>/.segment_index.term`.
6. Если snapshot валиден, фильтрует entries, rebuild'ит все derived views и
   ставит `snapshot_loaded: true`.
7. Если runtime активен, отправляет себе `:refresh` и планирует
   `:reconcile_check`.
8. Уходит в `:hibernate`.

Snapshot считается валидным только если совпадают `camera_name`, `dvr_root` и
`segment_duration`. Это защищает от использования старого индекса после смены
корневой директории или длительности сегмента.

## Модель recent и historical

`StorageLayout.recent_hour_keys/0` возвращает recent keys для двух layouts:

- HLS fMP4 `.m4s`: текущий и предыдущий local hour в формате
  `YYYY-MM-DD/HH`;
- archive self-initializing `.fmp4`: текущий и предыдущий UTC hour в формате
  `YYYY/MM/DD/HH`.

Все entries делятся на:

- recent: текущий/предыдущий hour, где чаще всего идут append события;
- historical: старые hours, которые обычно меняются только через retention,
  recovery или ручное вмешательство.

Такое разделение нужно, чтобы обычный ingest path не пересобирал весь архив.

## Путь чтения

`live_entries/2`
: берет последние `window` entries из `entries_array` через index slice.
  Если `window == 0` или entries нет, возвращается пустой список.

`entries_in_range/3`
: делает `lower_bound(from_unix)` и `upper_bound(to_unix)` по `entries_array`,
  затем возвращает только нужный slice.

`latest_entry/1`
: возвращает `state.latest_entry`.

Во всех случаях compact entry hydrate'ится: если есть `relative`, добавляется
`full_path = Path.join(camera_path, relative)`.

## Путь нового segment event

Обычный путь от watcher:

```text
SegmentWatcher
  -> SegmentIndex.segment_created(camera, full_path, metadata)
  -> GenServer cast {:segment_created, full_path, metadata}
  -> pending_segment_paths
  -> self-message :apply_pending_segment_paths
  -> apply_segment_path
  -> add_segment_entry
```

Если в момент события идет refresh или reconciliation, путь не применяется
сразу: segment кладется в `pending_segment_paths`.

Если refresh/reconcile не идет, событие все равно проходит через
`pending_segment_paths` и `send(self(), :apply_pending_segment_paths)`. Это
намеренно сохраненный batching/yield point. Production A/B показал, что прямой
apply из `handle_cast` ухудшал профиль BEAM reductions, поэтому очередь
вернули. Нулевой `Process.send_after/3` здесь не используется: на каждом
segment event он создавал timer object без полезной задержки.

`pending_segment_paths` dedupe'ит события по `full_path`. Если одно и то же
событие пришло несколько раз, metadata merge'ится, а segment применяется один
раз. При обработке берется batch до `@segment_apply_batch_size = 100`,
отсортированный по path; если остались pending записи, планируется следующий
batch.

## Разбор и валидация сегмента

`apply_segment_path/3` делает:

1. `StorageLayout.segment_entry_from_path(camera_path, full_path)`.
2. Проверяет, что файл внутри camera root, является regular file и подходит
   под один из layouts.
3. Для archive `.fmp4` дополнительно проверяет
   `MP4SegmentInfo.for_file(path)`. Невалидный `.fmp4` не попадает в индекс.
4. Проставляет duration:
   - если event metadata содержит положительную `duration`, используется она;
   - для HLS fMP4 `.m4s` может попробовать взять duration из local
     `index.m3u8` через `LocalPlaylist.segment_duration/2`;
   - иначе duration будет выведена позже по соседним entries или заменена
     default `segment_duration`.
5. Убирает `full_path` через `compact_entry/1`.
6. Передает entry в `add_segment_entry/2`.

Поддерживаемые layouts:

- `YYYY-MM-DD/HH/<timestamp>.m4s`, layout `:hls_fmp4_m4s`;
- `YYYY/MM/DD/HH/<unix_ms>.fmp4`, layout `:archive_fmp4`.

Sort key всегда `{unix, relative}`. Для `.fmp4` дополнительно хранится
`unix_ms`, но основные range-запросы идут по Unix seconds.

## Добавление entry

`add_segment_entry/2` сначала вызывает `rotate_recent_hours/1`, чтобы recent
hour set соответствовал текущему времени. Затем выбирает один из путей:

1. Fast monotonic append.
2. Duplicate/preferred existing entry.
3. Replacement same Unix.
4. Recent slow insert.
5. Historical targeted reconciliation.

После успешного добавления вызывается `finalize_segment_entry/2`: он помечает
hour metadata dirty и, при достижении snapshot threshold, запускает snapshot
save.

## Fast monotonic append

Это основной hot path для обычного ingest.

Он используется, если:

- entry относится к recent hour;
- индекс пустой или есть `latest_entry`;
- `latest_entry` тоже recent;
- новый sort key строго больше latest sort key;
- latest entry находится в последнем range.

Для первого entry индекс создает `entries_array` из одного элемента и ranges
через `RangeBuilder.from_entries/2`.

Для следующего monotonic append:

1. Предыдущий latest entry получает уточненную duration, если delta до нового
   entry нормальная и previous duration еще не была exact.
2. Новый entry получает default duration, если duration еще нет.
3. `entries_array` resize'ится на один элемент.
4. Последний старый элемент заменяется на обновленный previous entry.
5. Новый entry записывается в конец array.
6. `total_count`, `latest_entry` и `ranges` обновляются инкрементально.
7. `recent_hour_entries_dirty` ставится в `true`.

Важная оптимизация: fast path не переписывает per-hour list
`recent_hour_entries` на каждый segment close. Для live/archive reads это не
нужно, потому что они читают из `entries_array`.

## Slow paths

### Duplicate и preferred existing

Если в индексе уже есть entry с таким же Unix second, выбирается preferred
entry. Сейчас preferred entry отдает приоритет self-initializing archive
`.fmp4` перед HLS `.m4s`, если оба описывают одно время.

Если существующая запись предпочтительнее новой, новая игнорируется.

### Replacement same Unix

Если новая entry предпочтительнее:

- для historical replacement обновляется `historical_entries`,
  `entries_array` и metadata без полной пересборки recent state;
- для recent или mixed replacement индекс пересобирается из
  `entries_array` с заменой entry.

При replacement сохраняется старая exact duration, если она уже была известна.

### Recent slow insert

Если segment recent, но не подходит под monotonic append, например пришел
out-of-order, индекс:

1. Синхронизирует `recent_hour_entries`, если dirty.
2. Вставляет entry в список hour entries по sort key.
3. Пересчитывает inferred durations для этого hour.
4. Пытается заменить только slice этого hour внутри `entries_array`.
5. Если slice не совпадает, делает fallback на rebuild recent entries.

### Historical segment event

Если segment относится не к recent hour, точечное добавление не делается.
Вместо этого запускается targeted reconciliation для hour:

```text
start_reconciliation_for_hour(hour_key, "historical segment event: ...")
```

Это сознательный выбор: historical события редкие, а точечная правка старого
часа сложнее и рискованнее для ranges.

## Lazy sync recent_hour_entries

`recent_hour_entries` теперь является derived view. Оно может отставать от
`entries_array` после обычных monotonic appends.

Синхронизация выполняется только перед slow paths, которым нужен per-hour view:

- out-of-order recent insert;
- hour rotation;
- incremental refresh;
- targeted reconciliation;
- `replace_hour_entries/3`.

`sync_recent_hour_entries/1` идет с хвоста `entries_array` назад и собирает
только entries, hour которых входит в текущие `recent_hour_keys`. Как только
встречается не recent hour, обход останавливается. Затем entries группируются
по hour.

Это одна из главных CPU-оптимизаций: обычный append больше не создает новый
per-hour list на каждый закрытый segment.

## Hour metadata

`hour_metadata` хранит `%{mtime: ..., size: ...}` для hour-директорий. Оно
нужно, чтобы понять, какие hours изменились и требуют reconciliation.

До оптимизации append мог делать filesystem `stat` слишком часто. Сейчас
`update_hour_metadata_for_entry/2` только добавляет `hour_key` в
`hour_metadata_dirty_keys`.

Точный `File.stat` для dirty hours выполняется позже пачкой:

- перед snapshot flush через `sync_dirty_hour_metadata/1`;
- при full refresh;
- при reconciliation scan/missing result.

Так `File.stat` убран из per-segment hot path.

## Snapshot persistence

Snapshot лежит в:

```text
dvrRoot/segments/<camera>/.segment_index.term
```

Формат: Erlang term binary с version `1`. Уровень сжатия задается через
`SesameDvr.segment_index_snapshot_compression_level()`; default `6`.
Для production CPU A/B можно поставить
`SESAME_DVR_SEGMENT_INDEX_SNAPSHOT_COMPRESSION_LEVEL=0` или `1`, если
размер `.segment_index.term` менее важен, чем CPU snapshot save.

## Idle heap shrink

`SegmentIndex` не делает принудительный GC после каждого запроса или segment
event: это слишком дорого для большого числа потоков. Вместо этого после
операций, которые могут временно раздуть heap процесса, индекс проверяет свою
process memory. Если она выше порога, ставится отложенный timer; при отсутствии
новых тяжёлых операций timer делает `garbage_collect(self())` и возвращает
GenServer в `:hibernate`.

Даже когда delayed heap shrink не нужен, idle/API ветки (`init`, playlist/range
calls, inactive refresh/reconcile checks, пустой apply queue) возвращают
`:hibernate`. Это сохраняет поведение версии `619ab73cc149`: выключенные или
runtime-stopped индексы остаются доступными для чтения архива, но не держат
раздутые временные heap после загрузки snapshot или коротких API-запросов.

Параметры:

- `SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_AFTER_MS`, default `15000`;
- `SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_THRESHOLD_BYTES`, default `67108864`.

Значение `0` у любого из параметров отключает delayed heap shrink.

В snapshot сохраняются:

- `camera_name`;
- `dvr_root`;
- `segment_duration`;
- `saved_at_unix`;
- compact entries;
- `hour_metadata`.

Entries сохраняются без `full_path`, только с `relative`, `unix`, `layout`,
`unix_ms`, `hour_key`. При загрузке `full_path` восстанавливается из
`camera_path`.

`maybe_persist_snapshot/1` увеличивает `unsaved_segment_count`. Когда счетчик
достигает `SesameDvr.segment_index_snapshot_flush_segments()`, индекс:

1. Синхронизирует dirty hour metadata.
2. Запускает low-priority `Task`.
3. Конвертирует `entries_array` в list.
4. Пишет snapshot через tmp file и atomic rename.
5. Сбрасывает `unsaved_segment_count`.

Snapshot также сохраняется после полного reconciliation, если есть
несохраненные изменения или snapshot еще не был загружен.

## Refresh

`SegmentIndex` использует два типа refresh:

- full refresh: сканирует все hour-директории камеры;
- incremental refresh: сканирует только recent hour keys.

`handle_info(:refresh, state)`:

- если runtime inactive, ничего не делает и hibernate'ится;
- если уже идет refresh или reconciliation, пропускает tick;
- если `polling_enabled == false`, запускает reconciliation с причиной
  `scheduled event-driven refresh`;
- иначе запускает background Task и помечает `refresh_in_progress: true`.

Full refresh выбирается, если `last_full_refresh_ms == 0` или прошел
`full_refresh_interval_ms`. Иначе выполняется incremental refresh.

После завершения refresh:

1. Применяется full или incremental data.
2. Применяются pending segment paths, накопленные во время refresh.
3. `refresh_in_progress` сбрасывается.
4. Если был отложенный archive change, запускается reconciliation.
5. Иначе планируется следующий refresh.

В event-driven режиме при доступном watcher частый polling не нужен. При
потере watcher `watcher_unavailable/2` включает `polling_enabled: true` и
планирует refresh/reconcile checks.

## Reconciliation

Reconciliation нужен, когда filesystem мог измениться вне обычного segment
event path:

- runtime start;
- retention deleted archive data;
- watcher startup или fallback;
- появление hour-директории;
- recent metadata mismatch;
- historical segment event;
- внешний `archive_changed`.

Полная `reconciliation_queue/1` строится в low-priority Task, а не в самом
GenServer. Она сравнивает текущие hour directories из
`StorageLayout.list_hour_dirs(camera_path)` с `state.hour_metadata`.

Queue состоит из work items:

- `{:scan, hour_dir}`: hour существует и metadata отличается или появился
  новый hour;
- `{:missing, hour_key}`: hour был в metadata, но исчез с диска.

Построение полной queue и каждый work item выполняются в low-priority Task.
Filesystem work обернут в
`:global.trans({SegmentIndex, :reconcile_work}, ..., [node()], :infinity)`,
поэтому тяжелые directory walks/scans serialized на node и не идут одновременно
из сотен индексов.

Результат scan:

1. Сканирует файлы hour-директории.
2. Парсит entries через `StorageLayout`.
3. Валидирует `.fmp4` через `MP4SegmentInfo`.
4. Заменяет entries только для этого hour через `replace_hour_entries/3`.
5. Обновляет `hour_metadata`.
6. Удаляет hour из `hour_metadata_dirty_keys`.

Результат missing удаляет entries этого hour и удаляет metadata.

После каждого work item применяются pending segment paths, накопленные во
время reconciliation, затем планируется следующий `:reconcile_tick` с паузой
`SesameDvr.segment_index_reconcile_pause_ms()`.

Когда queue пустая, индекс:

- сбрасывает `reconciliation_in_progress`;
- обновляет `last_full_refresh_ms`;
- логирует completion;
- сохраняет snapshot async;
- запускает отложенный archive change, если он накопился;
- иначе планирует следующий refresh.

## Recent reconciliation check

`reconcile_check` это легкая страховка от пропущенных filesystem events.

Он не выполняется, если:

- runtime inactive;
- recent reconciliation disabled;
- event-driven watcher сейчас available;
- идет refresh или reconciliation.

В остальных случаях индекс сравнивает metadata current/previous recent hours с
`hour_metadata`. Если metadata отличается, строится reason:

- added hours;
- removed hours;
- changed hours с size/mtime diff.

Если grace не активен, recent mismatch запускает targeted reconciliation
только affected recent hours (`added_hours`, `changed_hours`, `removed_hours`).
Полная `reconciliation_queue/1` с обходом всех hour-директорий камеры для
такого случая не строится.

Для штатной гонки с watcher есть grace:
`SesameDvr.segment_index_recent_mtime_grace_ms()`. Если recent hour
имеет очень свежий `mtime`, индекс ждет следующей проверки вместо немедленного
warning и reconciliation. Это снижает ложные срабатывания сразу после записи
сегмента.

## Runtime и watcher режимы

`watcher_available/1`
: в event-driven режиме ставит `watcher_available: true` и
  `polling_enabled: false`.

При старте `SegmentIndex` дополнительно читает текущее
`SegmentWatcher.ready_for?(segments_root)`. Это закрывает startup race, когда
root watcher уже поднялся и разослал `watcher_available`, но конкретный индекс
камеры еще не был создан `Boot`/`Camera.Manager`.

`watcher_unavailable/2`
: в event-driven режиме включает polling fallback и планирует refresh plus
  reconcile check.

`runtime_stopped/1`
: ставит `runtime_active: false`. После этого periodic refresh/reconcile
  перестают планироваться, индекс остается доступен для чтения архива и
  hibernate'ится.

`archive_changed/2`
: если runtime inactive и reason равен `:watcher_started` или binary reason,
  событие игнорируется. Это защищает остановленные камеры от лишних rescans.
  `:runtime_start` наоборот ставит `runtime_active: true` и запускает
  reconciliation.

Если `archive_changed` пришел во время refresh/reconciliation, он не теряется:
reason добавляется в `archive_change_reasons`, а reconciliation запускается
после завершения текущей операции.

## Ranges и duration

Ranges строятся через `DVR.RangeBuilder`.

Для monotonic append ranges обновляются без полной пересборки:

- если новый entry продолжает последний range, duration последнего range
  расширяется;
- если есть gap, добавляется новый range.

Duration entries берется по приоритету:

1. Exact duration из event metadata.
2. Duration из local playlist для `.m4s`, если найдено.
3. Inferred duration по delta до следующего segment.
4. Default `segment_duration`, минимум 1 секунда.

Если previous entry уже имеет exact duration, monotonic append не перетирает
ее inferred duration.

## Preferred entries и mixed layouts

Индекс может одновременно видеть старые HLS `.m4s` и новые archive `.fmp4`.
Если две записи имеют один `unix`, они считаются конкурирующими.

`preferred_entry/2` предпочитает self-initializing `.fmp4`, потому что такой
segment сам содержит init boxes и надежнее для archive playback/export. Это
важно во время миграций layouts или при параллельном появлении файлов.

## Профилирование и логи

Ключевые операции обернуты в `SesameDvr.Profiling.span/3`:

- `dvr.segment_index.live_entries`;
- `dvr.segment_index.entries_in_range`;
- `dvr.segment_index.apply_segment_path`;
- `dvr.segment_index.full_refresh`;
- `dvr.segment_index.incremental_refresh`;
- `dvr.segment_index.reconciliation_queue`;
- `dvr.segment_index.reconciliation_queue_serial`;
- `dvr.segment_index.reconcile_hour`;
- `dvr.segment_index.snapshot_load`;
- `dvr.segment_index.snapshot_save`.

В `EventLogStore` пишутся события:

- snapshot loaded;
- full refresh completed;
- archive changed;
- reconciliation started/completed;
- recent hour appeared;
- recent metadata changed without watcher event.

Дополнительно reconciliation path пишет легкие cumulative counters в
`SesameDvr.ReconciliationProfiler`. Их можно смотреть через:

```text
GET /api/system/reconciliation_profile
GET /api/system/reconciliation_profile?duration_ms=60000&limit=50
```

Endpoint возвращает `summary`, `byStage`, `byCamera` и `byCameraStage`.
Точного per-operation OS CPU time внутри BEAM нет, поэтому CPU измеряется через
`beam_reductions`; `wallMs` показывает суммарное wall time завершенных spans и
может включать ожидание filesystem I/O. Для interval-запросов дополнительно
возвращается `beamPercent`: доля reconciliation reductions от всех BEAM
reductions за выбранный интервал.

## Native fast path

Для самой дорогой части reconciliation включен optional native fast path в
`sesame_dvr_native`.

Управляется переменной:

```bash
SESAME_DVR_SEGMENT_INDEX_BACKEND=native   # default
SESAME_DVR_SEGMENT_INDEX_BACKEND=elixir   # принудительный fallback на Elixir
```

Legacy `SESAME_DVR_SEGMENT_INDEX_NATIVE=0|1` всё ещё поддерживается, если
`SESAME_DVR_SEGMENT_INDEX_BACKEND` не задан.

Native path сейчас покрывает:

- batch scan одного hour directory: `File.ls`/sort/parse/normalize entries
  выполняются в dirty IO NIF;
- parsing `segment_entry_from_path` для event-driven append;
- построение archive ranges из entries в dirty CPU NIF.

OTP orchestration остается в Elixir: `GenServer`, pending queue,
reconciliation scheduling, snapshot save/load, event logging и fallback. Если
NIF недоступен или возвращает ошибку, `SegmentIndex` автоматически использует
прежнюю Elixir-реализацию.

## Важные performance-инварианты

Эти ограничения лучше сохранять при дальнейших правках:

- Не читать filesystem metadata на каждый segment append. Использовать
  `hour_metadata_dirty_keys` и batch sync.
- Не переписывать `recent_hour_entries` на каждый monotonic append.
- Не форсировать `:hibernate` после каждого segment apply. `SegmentIndex`
  запускается с `hibernate_after`, поэтому активные камеры остаются горячими
  между сегментами, реально idle процессы всё равно уходят в hibernate, а
  активный hot path может hibernate'иться после snapshot flush для ограничения
  heap growth.
  `entries_array` является source of truth для чтения.
- Не убирать pending queue без повторного production A/B. Direct apply из
  `handle_cast` уже проверялся и дал худший профиль reductions.
- Не делать full archive scan на обычный recent segment event.
- Historical events обрабатывать через targeted reconciliation, а не через
  сложную точечную правку старого диапазона.
- Disabled/runtime-stopped индексы должны оставаться доступными для чтения, но
  не должны держать periodic reconciliation loops.
- Archive range reads должны оставаться binary-search по `entries_array`, а не
  линейным фильтром по всему архиву.

## Тестовое покрытие

Основные тесты лежат в
`test/sesame_dvr/dvr/segment_index_test.exs`. Они проверяют:

- добавление сегмента из filesystem event без full rescan;
- duplicate events;
- monotonic append fast path;
- gap как новый range;
- exact duration из event metadata;
- duration из local playlist;
- out-of-order recent insert;
- watcher available skip и fallback resume;
- missed-event reconciliation;
- disabled/runtime-stopped поведение;
- retention deleted notification;
- snapshot load/save;
- self-initializing `.fmp4`;
- приоритет `.fmp4` над `.m4s`;
- lazy recent sync перед out-of-order insert.

При изменениях в `SegmentIndex` минимум нужно запускать:

```bash
mix test test/sesame_dvr/dvr/segment_index_test.exs
```

Для изменений в playlist/archive path дополнительно нужны router/archive tests,
потому что `SegmentIndex.entries_in_range/3` напрямую влияет на HLS responses.

## Benchmark Harness

Для локального baseline перед переносом hot functions в NIF есть synthetic
harness:

```bash
mix run --no-start scripts/segment-index-benchmark.exs \
  --segments 10000 \
  --iterations 200 \
  --json-out /tmp/segment-index-benchmark.json
```

Он создаёт временный `dvrRoot` с HLS/fMP4-like `.m4s` archive fixture,
стартует один `SegmentIndex` и пишет JSON с:

- временем генерации fixture;
- временем initial refresh;
- p50/p95/p99 для `live_entries`, `entries_in_range`, `ranges`;
- process reductions delta на каждую группу запросов;
- memory/heap snapshot и размером `entries_array`.

Опция `--backend elixir|native|configured` позволяет сравнивать текущий backend
с forced Elixir/native path. По умолчанию временный root удаляется; для
разбора fixture можно добавить `--keep-root`. Если передан `--root`, он должен
указывать на новую или пустую директорию и автоматически не удаляется.

Для повторяемого A/B запуска есть wrapper:

```bash
scripts/segment-index-backend-compare.sh \
  --segments 10000 \
  --iterations 200 \
  --out-dir /tmp/segment-index-ab
```

Он запускает benchmark под `SESAME_DVR_SEGMENT_INDEX_BACKEND=elixir|native`,
пишет `elixir.json`, `native.json`, `summary.json` и падает, если базовая
совместимость counts/ranges не совпала.

Duration inference для `RangeBuilder.with_inferred_durations/2` тоже проходит
через batch NIF. В protected runtime используется guarded path
`segment_index_infer_entry_durations`, который при `anchorRequired=true`
вызывает anchor export
`sesame_anchor_segment_index_normalize_entry_durations_us` одним batch-вызовом.
В unprotected/dev сохраняется common-core NIF и Elixir fallback.

Live/archive media playlist для обычного HLS fMP4 `.m4s` path строится прямо
из `SegmentIndex` native resource:

- `SegmentIndex.live_playlist/2`;
- `SegmentIndex.archive_playlist/3`;
- NIF `segment_index_resource_live_playlist`;
- NIF `segment_index_resource_archive_playlist`.

Этот fast path выбирает entries из native resource, применяет batch duration
inference/anchor normalization, резолвит `init_map.json` ranges и формирует HLS
media playlist без промежуточного BEAM списка hydrated entries. Если выбранные
entries содержат self-initializing archive `.fmp4`, NIF возвращает
`:unsupported`, и web layer использует существующий Elixir fallback с
byterange/MP4 probing только в unprotected/dev runtime. В protected runtime
недоступный `SegmentIndex` native playlist считается fail-closed ошибкой:
live/archive web path не собирает media playlist из hydrated Elixir entries,
чтобы не обходить native-resource boundary.

Для проверки уже запущенного сервиса есть management endpoint:

```text
GET /api/system/segment_index_profile?iterations=20&range_seconds=3600
```

Он выполняется внутри живой VM и поэтому видит реальные `SegmentIndex`
процессы, `nativeResource` presence, process reductions delta и latency
live/range/latest/ranges plus live/archive playlist generation. Для RBT и
production-like стендов основной wrapper собирает evidence bundle:

```bash
SESAME_DVR_BASE_URL=https://rbt.sesameware.com:8443 \
SESAME_DVR_MANAGEMENT_TOKEN=... \
scripts/segment-index-production-evidence.sh \
  --baseline /tmp/segment-index-live-before.json \
  --out-dir /tmp/segment-index-production-evidence \
  --soak-duration-seconds 86400 \
  --soak-interval-seconds 300
```

Он пишет `manifest.json`, текущий `live-sample.json`, optional
`live-soak/summary.json`, optional `anchor-overhead.json` и formal
`live-acceptance.json`, если задан `--baseline`. Если вместе с baseline
запущен soak, wrapper дополнительно пишет `live-soak-acceptance.json`, где
candidate это `live-soak/summary.json`. Soak acceptance дополнительно требует,
чтобы `observedDurationSeconds` был не меньше requested soak duration, а
`completedRequestedWindow` был `true`, sample count был не меньше ожидаемого
`ceil(duration/interval)`, а `versionValues` содержал ровно один build/version
value без rollback/drift. Anchor overhead по умолчанию пропускается, потому что
его надо снимать на production-like CPU; для acceptance его надо требовать явно
через `--with-anchor-overhead`. Этот режим добавляет strict acceptance:
production evidence bundle падает, если `withinNoise.ok != true`.
Live API запросы в sample/soak runner-ах имеют bounded curl timeout
(`--curl-connect-timeout`, `--curl-max-time`), поэтому один подвисший HTTP
запрос превращается в failed sample, а не в бесконечно зависший 24h soak.

Отдельный live sample можно собрать низкоуровневым wrapper-ом:

```bash
SESAME_DVR_BASE_URL=https://rbt.sesameware.com:8443 \
SESAME_DVR_MANAGEMENT_TOKEN=... \
scripts/segment-index-live-ab-sample.sh \
  --iterations 40 \
  --range-seconds 3600 \
  --beam-duration-ms 5000 \
  --out /tmp/segment-index-live-ab.json
```

Wrapper сохраняет в один JSON `segment_index_profile`, `beam_profile` и
`system/status`, чтобы одним файлом закрывать production A/B/soak evidence.
Для длительного окна есть soak wrapper:

```bash
SESAME_DVR_BASE_URL=https://rbt.sesameware.com:8443 \
SESAME_DVR_MANAGEMENT_TOKEN=... \
scripts/segment-index-live-soak.sh \
  --duration-seconds 86400 \
  --interval-seconds 300 \
  --iterations 20 \
  --out-dir /tmp/segment-index-live-soak
```

Он сохраняет отдельный sample на каждый interval и пишет `summary.json`.
Exit code `2` означает failed samples/curl/API errors, `3` означает, что хотя
бы в одном sample был `nativeResourceMissing > 0`. Такой отчёт нужен для
закрытия production-like 24h no-crash/no-rollback evidence. Summary также
содержит `requestedDurationSeconds`, `observedDurationSeconds` и
`completedRequestedWindow`, чтобы acceptance мог отличить полный 24h soak от
короткого smoke.

Для A/B acceptance есть отдельный checker:

```bash
scripts/segment-index-live-ab-acceptance.py \
  --baseline /tmp/segment-index-live-before.json \
  --candidate /tmp/segment-index-live-after.json \
  --out /tmp/segment-index-live-acceptance.json
```

Он принимает live sample JSON или live soak `summary.json` и проверяет:
native resource present, no failures/errors, `entries_in_range` p99 не хуже
baseline и SegmentIndex reductions drop не меньше 50%. Для soak summary можно
добавить `--min-duration-seconds 86400`, чтобы проверить длительность окна.
Для soak evidence также есть `--min-samples` и `--require-single-version`.
Если reductions нет в одном из отчётов, можно явно добавить
`--allow-missing-reductions`, но такой режим не закрывает CPU acceptance
checkbox.

Для проверки уже собранного evidence bundle без повторного запуска сервиса есть
offline verifier:

```bash
scripts/segment-index-production-evidence-verify.py \
  --bundle /tmp/segment-index-production-evidence \
  --require-soak \
  --min-duration-seconds 86400 \
  --min-samples 288 \
  --require-single-version \
  --require-anchor-overhead \
  --out /tmp/segment-index-production-evidence/verify.json
```

Он проверяет `manifest.json`, live sample, acceptance reports, soak duration /
sample count / version stability и `anchor-overhead.json` с
`withinNoise.ok == true`.

Для anchor overhead используется:

```bash
scripts/segment-index-anchor-overhead.sh \
  --entries 10000 \
  --iterations 200 \
  --require-within-noise \
  --json-out /tmp/segment-index-anchor-overhead.json
```

Отчёт сравнивает common core, повторный common core и guarded anchor path. Поля
`noise` и `withinNoise` показывают, находится ли guarded overhead внутри
core/core noise envelope для конкретного host-а. Production acceptance по
anchor overhead закрывать только отчётом с production-like CPU, где
`withinNoise.ok == true`; с `--require-within-noise` нарушение этого условия
даёт exit code `2`.

Production-like synthetic A/B 2026-05-07 на `rbt.rosintek.net` (Ubuntu 24.04
x86_64, 10000 segments, 200 iterations) показал:

- compatibility: `totalCount`, `ranges`, `entriesArray` совпали;
- initial refresh: `4402 ms` Elixir -> `497 ms` native;
- `ranges` p99: `15968 us` Elixir -> `11653 us` native;
- process memory after benchmark: `4.7 MB` Elixir -> `2.1 MB` native;
- `live_entries` p99 и `entries_in_range` p99 в этом synthetic steady-state
  стали медленнее примерно в `1.65x` и `1.08x` соответственно.

Вывод: текущий common NIF core даёт хороший bulk refresh/range/RSS эффект и
сохраняет совместимость, но не является финальным CPU-решением для live
per-segment runtime path. Следующий большой шаг должен переносить больше
состояния/батчей в native resource или уменьшать число per-segment
GenServer/message операций.

## Native Core

`RangeBuilder.from_entries/2` использует common NIF
`segment_index_core_ranges_from_entries` без license guard. Это pure CPU path:
он не читает диск, не зависит от lease/anchor и остаётся сравнимым с Elixir
fallback. Старый guarded `segment_index_ranges_from_entries` сохранён для
native capability/license tests.

`StorageLayout.segment_entry_from_relative/1` использует common NIF
`segment_index_core_entry_from_relative` для pure path parsing. Файловая
валидация archive `.fmp4` остаётся только в `segment_entry_from_path` и
hour-scan paths, где она действительно нужна.

`Timestamps.parse_segment_filename/1` использует common NIF
`segment_index_core_parse_segment_filename` для `.m4s`/`.fmp4` имён сегментов.
`parse_request_time/1` остаётся в Elixir, потому что это не SegmentIndex hot
path.

`SegmentIndex.apply_segment_path` идёт через common NIF
`segment_index_core_entry_from_path`: path normalization и file validation для
одиночного сегмента больше не проходят через license guard. Guarded
`segment_index_entry_from_path` сохранён для native capability/license tests.

Guarded `segment_index_ranges_from_entries` теперь отличается от common
`segment_index_core_ranges_from_entries`: после common range build он
финализирует duration ranges через загруженный license anchor export
`sesame_anchor_segment_index_finalize_range_durations_us`, если runtime license
требует anchor. Это batch boundary: native передаёт массивы `range.from` и
`range.end_us`, anchor возвращает массив duration-us одним FFI вызовом. Common
`*_core_*` API намеренно остаются без license guard, чтобы dev/test fallback и
synthetic A/B могли сравнивать чистую CPU-часть с Elixir.

HLS playlist protected path теперь тоже имеет anchor boundary, но вне
`SegmentIndex`: перед отправкой live/archive master/media playlist web layer
вызывает common NIF `hls_playlist_finalize`. Если runtime license требует
anchor, common NIF вызывает anchor export `sesame_anchor_hls_playlist_tag_write`
и добавляет per-instance HMAC comment к playlist. При `anchor.required=false`
playlist остаётся byte-for-byte прежним.
