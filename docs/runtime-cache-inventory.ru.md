# Инвентаризация runtime-кэшей SesameDVR

Дата: 2026-06-25.

Документ фиксирует текущие runtime-кэши, их назначение, источники данных,
потребителей, лимиты и первичные кандидаты на упрощение. Live-цифры ниже сняты
с `sesamedvr-node1.apsny.camera` через `/api/system/status` с включённой debug
диагностикой. Токен управления в документации не сохраняется.

## Короткий вывод

Большая часть кешей не дублирует друг друга напрямую: они держат разные уровни
состояния.

- `SegmentIndex` - горячая голова/live-buffer для playback до и независимо от
  физической материализации `.hidx`/`.cidx`.
- `HourIndexCache` - фактическое состояние часов и дельты для материализации
  `CameraIndex`.
- `CameraIndexCache` - короткий кеш полных `CameraIndex`, layout `.cidx` и
  volume-delta для `VolumeIndexMaterializer`.
- `Retention catalog cache` - рабочие наборы retention planner, чтобы не читать
  `CameraIndex`/`HourIndex` на каждом тике.
- `RecordingStatusCache`, `TimelapseSegmentsCache`, `MotionTimelineCache`,
  `TimelineDirectCache` - response-level кеши для пользовательских запросов.
- `PreviewIndexCache`, `MP4SegmentInfo`, `SegmentPartCache`,
  `PlaybackAuthCache`, `Preview.MemoryCache` - локальные вспомогательные кеши.

Самые крупные наблюдаемые потребители памяти на node1:

| Кеш | Live размер |
| --- | ---: |
| `HourIndexCache.full + delta` | ~327 MB |
| `Retention catalog cache` | ~113 MB |
| `SegmentIndex` ETS | ~111 MB, плюс ~43 MB shard processes |
| `PreviewIndexCache` | ~31 MB |
| `CameraIndexCache` | ~7 MB |

Основные подозрительные места:

- `PreviewIndexCache` почти заполнен и в основном хранит negative/error entries:
  `22k` error entries из `32k`. Исправлено: error entries получили отдельные
  короткий TTL и лимит, чтобы не вытеснять positive preview indexes.
- `Retention catalog cache` полезный по hit-rate, но `slowWorksetLoads` часто
  идут через `requested_hours_expired`, то есть повторно проверяются часы, по
  которым уже известно отсутствие полезной работы. Исправлено: negative
  requested-hour entries теперь живут до смены релевантной часовой границы +
  grace, а не фиксированные 5 секунд.
- `RecordingStatusCache` почти не занимает память, но miss стоит дорого:
  на live-срезе `syncBuildMsAvg ~= 3843 ms`, `max ~= 8576 ms`.
- `MotionTimelineCache` сейчас имеет низкий hit-rate (`2` hits на `153`
  misses) при runtime TTL `300s`; память маленькая, но эффективность
  сомнительная.
- `SegmentIndex.latestLagMsMax` на live-срезе был `~708s`: это не обязательно
  проблема кеша. Исправлено: status теперь отдаёт `latestLagTop`, чтобы было
  видно конкретные stale cameras.

## Основная таблица

| Кеш / модуль | Что хранит | Кто пишет | Кто читает | TTL / лимиты | Live node1 | Оценка |
| --- | --- | --- | --- | --- | --- | --- |
| `SesameDvr.Dvr.SegmentIndex` + `SegmentIndexStateStore` | Live/head entries сегментов по камерам, pending paths, native state snapshot. | Native ingest commit, live-buffer commit, repair/replace paths. | Live HLS, archive HLS, embed timeline, recording status hot-tail overlay, preview/playback. | Sharded 64; live HLS timeline session TTL `180s`; отдельного entry TTL нет, состояние режется логикой live/archive. | `1290` cameras, `91626` entries, `~111 MB` ETS, `~43 MB` shard processes, `p95=85` entries/camera. | Нужен. Это не дубликат `.hidx`: он закрывает live/head до durable materialization. Оптимизировать только stale pruning/диагностику. |
| `SesameDvr.Storage.HourIndexCache.full` | Полные загруженные/актуальные HourIndex по `{volume, hour_path, generation}` или latest. | `FileContract`, `HourIndex`, `ArchiveTargetBroker`, retention mutation paths, repair. | Retention planner, `CameraIndex`/actual-state readers, catalog readers, materializers. | Runtime `TTL=3600s`, `max=25000` на node1; code default max `4096`. | `12893` entries, `~212 MB`, hits `100858`, misses `138072`. | Крупный, но полезный. Размер соответствует 12 volumes * head/tail часов. Убирать нельзя; можно отдельно смотреть miss reasons. |
| `SesameDvr.Storage.HourIndexCache.delta` | Дельты/actual summaries для `{volume,camera,hour}` и pending camera deltas для `.cidx`. | Запись `.hidx`, retention tombstones/deletes, native/cidx intent handoff. | `CameraIndexMaterializer`, `CameraIndexActualStateCache`, retention actual-state readers. | Runtime `TTL=3600s`, `max=65536`. | `13060` entries, `~115 MB`, writes `333429`, deletes `10037`. | Core-cache для материализации. Низкий raw hit-rate нельзя читать как провал: много lookups по отсутствующим deltas. |
| `SesameDvr.Storage.CameraIndexCache.index` | Полный `CameraIndex` result по path/generation. | `CameraIndex.get_or_load`, `CameraIndex.put`, invalidation после writes. | `VolumeIndexMaterializer`, playback/status/rebuild fallback paths. | Runtime `TTL=3600s`, `max=1000`, `maxBytes=128 MB`; code default max `25000`, `512 MB`. | `12` entries, `~2.3 MB`, hits `84`, misses `12`. | Сейчас маленький и здоровый. Можно оставить как короткий full-index cache. |
| `CameraIndexCache.paths` | Списки путей CameraIndex для volume/camera. | `CameraIndex` path/list operations. | Materializers, repair/rebuild, fallback catalog listing. | Те же лимиты, что `index`. | `12` entries, `~288 KB`. | Низкий риск. |
| `CameraIndexCache.layout` | Layout/header/table metadata `.cidx`, нужные для patch offsets. | `CameraIndexCidx` load/open/patch path. | `CameraIndexCidx.patch`, materializer. | Runtime TTL настраивается `storage_camera_index_cidx_layout_cache_ttl_ms`, max `storage_camera_index_cidx_layout_cache_max_size`. | `12967` entries, `~4.3 MB`. | Полезен и дешёв. Его можно оставить долгоживущим; table entries внутри должны инвалидироваться по часовой границе/retention logic. |
| `CameraIndexCache.volumeDelta` | Dirty `{volume,camera}` для последующей материализации `VolumeIndex`. | `CameraIndex`/`CameraIndexDurableStateCache` после успешной `.cidx` materialization. | `VolumeIndexMaterializer`. | Runtime `TTL=3600s`, `max=65536`. | `0` entries, `~304 KB`, `63000` writes/acks. | Сейчас разгружается корректно; не bottleneck. |
| `Retention catalog cache: cameraWorksets` | Workset часов/placements для retention planner по `{volume,camera}`. | `Retention.Cleaner` catalog lookup, startup warmup, updates from changed/deleted hours. | Retention planner archive phase. | Runtime `cameraTtl=3600s`; edge workset TTL до конца релевантного hour + grace. | `13181` entries, `~65 MB`, hit-rate `~89.8%`, expired `4513`. | Самый важный retention-cache. Оптимизировать не удалением, а better negative/edge caching. |
| `Retention catalog cache: changedHours` | Изменённые edge hours из `HourIndex` для retention planner. | `HourIndexCache`/retention update path. | Retention candidate builder. | Runtime `TTL=3600s`. | `11387` entries, `~38 MB`, hits `111018`, misses `19692`. | Нужен для ускорения хвоста/головы. Следить, чтобы entries были только edge/head/tail, а не вся середина архива. |
| `Retention catalog cache: deletedHours` | Маркеры полностью удалённых часов. | Retention/delete feedback. | Retention planner, candidate builder. | Runtime `TTL=3600s`. | `9997` entries, `~2.7 MB`. | Дешёвый и полезный для consistency. |
| `Retention catalog cache: knownCameraSummaries` | Camera-level summaries для быстрого понимания, где есть retention work. | `CameraIndex`/catalog summary load. | Retention planner summary phase. | Runtime `cameraTtl=3600s`. | `15524` entries, `~5.2 MB`, hit-rate `~99.7%`. | Очень эффективен; не трогать первым. |
| `SesameDvr.Storage.PreviewIndexCache` | Preview index/path results, включая ok и error/negative entries для `.pidx` и legacy preview. | Preview generator/native queue, preview controller/read paths. | Admin UI, preview endpoints, embed thumbnails. | Positive TTL/runtime `3600s`, max `32000`; error TTL default `300s`, error max `8000`. | `32113` entries, `~31 MB`; `22042` error entries; legacy error `11016` до исправления. | Исправлено: negative/error entries больше не живут как positive cache и не могут занять весь общий лимит. |
| `SesameDvr.Storage.RecordingStatusCache` | Уже merged ranges для `recording_status.json` по `{camera, online_volumes}`. | Первый miss запроса `recording_status.json`. | Повторные status/timeline запросы; затем накладывается actual/live overlay. | Runtime `TTL=300s`, `max=4096`. | `1` entry, `18 KB`; hits `174`, misses `8`; build avg `~3843 ms`, max `8576 ms`. | Размер не проблема. Важнее ускорять miss/build path и избегать случайных массовых misses. |
| `SesameDvr.Storage.TimelapseSegmentsCache` | Response cache для `timelapse_segments.json`. | Первый miss timelapse segments request. | Timelapse UI/player. | Runtime `TTL=60s` на node1, max `4096`; code default TTL `10s`. | `0` entries, `6.6 KB`, `144` invalidations. | Сейчас неактивен. |
| `SesameDvr.Onvif.MotionTimelineCache` | Bucketed ONVIF motion timeline response by camera/time/bucket/devices fingerprint. | Motion timeline requests. | Embed/admin timeline events. | Runtime `TTL=300s` на node1, max `4096`; code default TTL `30s`. | `23` entries, `18 KB`; hits `2`, misses `153`, expired `130`. | Маленький, но hit-rate слабый. Если рост появится, TTL стоит уменьшить или нормализовать окна запросов. |
| `TimelineDirectCache` | Response cache для direct timeline/ranges path. | `StatusController` timeline direct path. | Timeline/ranges UI. | TTL `10s`, max `4096`. | `0` entries. | Сейчас не участвует. |
| `SesameDvr.Storage.VolumeIndexCache` | Полный `VolumeIndex` и list-path cache. | `VolumeIndex` load/list operations. | `VolumeIndexMaterializer`, storage readers/fallback. | Code default `TTL=10s`, max `1024`. | Не показан в `/api/system/status`. | Узкий локальный cache. Не выглядит кандидатом на большую экономию. |
| `SesameDvr.Dvr.MP4SegmentInfo` | Parsed MP4 metadata/duration by path/size/mtime. | Playback/export/playlist parsing. | HLS/playback/export. | Code default max `4096`, TTL нет; key включает file size/mtime. | Не показан в status. | Дешёвый локальный parse-cache; потенциально prune через full sort при переполнении, но hotness надо мерить. |
| `SesameDvr.Web.SegmentPartCache` | HTTP body cache для segment byte-ranges/parts. | Segment part controller on first read. | Повторные live/archive segment part requests. | Default max `512 MB`, max entry `16 MB`, archive TTL `10m`, live TTL `30s`. | Не показан в status. | Может быть крупным при playback нагрузке; нужен отдельный stats exposure, если растёт RSS. |
| `SesameDvr.Web.PlaybackAuthCache` | Authorization result by playback key. | Playback auth path. | Playback controllers. | Max `20000`; TTL задаётся caller-ом. | Не показан в status. | Control-plane cache, не главный memory/cpu кандидат. |
| `SesameDvr.Previews.MemoryCache` | In-memory latest preview payload для live-buffer/no-archive previews. | Preview generation for memory/live-buffer mode. | Preview HTTP endpoints for no-archive streams. | Явного TTL/max нет; один `mp4` и один `jpg` per camera, чистится `clear_camera`. | До исправления `previewMemory` не попадал в live status snapshot. | Исправлено: `Preview.MemoryCache.stats()` добавлен в cache snapshot. Отдельно ещё стоит проверить cleanup при removal/disable. |
| `SesameDvr.Timelapse.Cache` | ETS tables для slot/chunk claims, slot presence, prepared dirs. | Timelapse generator/repair. | Timelapse generation workflow. | TTL нет, таблицы чистятся вручную/startup ownership. | Не показан в status. | Это state/claim tables, не response cache. Трогать отдельно от timelapse workflow не стоит. |
| `EventLogStore` / throttled logs | Последние UI log entries и throttle keys. | Runtime events/logging wrappers. | Admin logs/UI. | Max entries `1000`, throttle keys `1000`. | Не в cache section. | Важнее CPU/log noise, чем память. |
| `TraceRegistry` | Debug trace events/drop stats. | Debug trace instrumentation. | Debug traces API/UI. | Trace TTL default `6h`, bounded capture/drop logic. | Не в cache section. | Debug-only. Убедиться, что disabled path не строит payloads в hot path. |

## TTL и размер: текущая адекватность

### Что выглядит адекватно

- `Retention catalog knownCameraSummaries`: высокий hit-rate и маленькая память.
- `Retention catalog cameraWorksets`: `~65 MB` при `~90%` hit-rate выглядит
  оправданно, потому что без него planner снова полезет в индексы.
- `CameraIndexCache.index/paths/layout`: живые размеры небольшие; это не место,
  где сейчас можно получить заметную экономию.
- `TimelapseSegmentsCache`: неактивен в текущем live-срезе.

### Что стоит пересмотреть

1. `PreviewIndexCache`.
   Сейчас max `32000` фактически занят, и `~69%` entries - error/negative.
   Positive preview entries и negative legacy/pidx misses имеют разную ценность.
   Их стоит разделить:
   - `preview_index_positive_ttl_ms`,
   - `preview_index_negative_ttl_ms`,
   - `preview_index_negative_max_entries`.

2. `Retention catalog requested_hours_expired`.
   Slow-load samples показывают много `requested_hours_expired` с
   `cachedHours=0`, `requestedHourKeys=2`, `missingHours=2`. Это похоже на
   повторные дорогие проверки edge-hours, по которым полезной работы нет.
   Оптимизация должна быть точечной: negative/empty workset должен жить до
   конца релевантного hour + grace, а не пересобираться по обычному короткому
   пути.

3. `RecordingStatusCache` miss.
   Кеш маленький, но miss дорогой. Тут не надо увеличивать размер; нужно
   профилировать build path:
   - сколько времени уходит на `CameraIndex.ranges_with_actual_overlay`;
   - сколько на merge ranges;
   - сколько на actual/live overlay.

4. `MotionTimelineCache`.
   При текущем hit-rate TTL `300s` не даёт пользы. Возможные причины:
   разные окна `from/to`, разные bucket, меняющийся devices fingerprint. Если
   UI часто двигает окно, полезнее нормализовать window/bucket, а не держать
   длинный TTL.

5. `Preview.MemoryCache`.
   У него нет явного TTL/max. По текущей модели это может быть нормально, если
   гарантированно хранится только последний preview per camera и камера чистится
   при stop/delete. Но нужно вывести stats в Dashboard/status, иначе рост
   памяти будет трудно объяснить.

## Где есть пересечения

### `HourIndexCache` и `Retention catalog cache`

Они не дублируют друг друга полностью.

- `HourIndexCache` хранит actual/full hour state и дельты для материализации.
- `Retention catalog cache` хранит рабочие представления, удобные planner-у:
  summaries, worksets, changed/deleted hour markers.

Пересечение есть вокруг edge-hour summaries. Полное объединение сейчас рискованно:
retention workset имеет другой lifetime и другой consumer. Но можно уменьшать
перекладывание данных:

- не держать в retention workset часы середины архива, где нет изменений;
- для empty edge workset задавать TTL до следующей часовой границы + grace;
- при delete/update событиях инвалидировать только затронутые keys.

### `CameraIndexCache` и `CameraIndexCidx.LayoutCache`

`CameraIndexCache.index` - полный decoded index, `layout` - дешёвый map offsets
для patch `.cidx`. Они разные по содержанию и consumers. Объединять их в один
payload не нужно. Более полезная граница:

- layout entry может жить долго;
- материализованные hour table entries внутри layout можно инвалидировать по
  часовой границе/retention depth, если они начнут расти.

### `RecordingStatusCache` и `SegmentIndex`

`RecordingStatusCache` держит merged durable ranges, а `SegmentIndex` даёт live
head overlay. Они намеренно разделены: первый защищает UI от повторного full
merge, второй даёт актуальность последних сегментов.

## Кандидаты на оптимизацию

Приоритеты ниже отсортированы по ожидаемой отдаче и риску.

1. **Разделить positive/negative entries в `PreviewIndexCache`.**
   Сделано: error entries получили `storage_preview_index_cache_error_ttl_ms`
   и `storage_preview_index_cache_error_max_size` в Runtime tuning/app env.
   Positive cache не изменён.

2. **Усилить negative/empty edge caching в retention workset.**
   Сделано: negative requested-hour entries живут до конца релевантного cutoff
   hour + materialization grace. Инвалидация через существующие
   `clear_retention_catalog_negative_hours/3` при loaded/update hours сохранена.

3. **Добавить `Preview.MemoryCache.stats` в system status.**
   Сделано. Это не оптимизация сама по себе, но закрывает слепую зону после
   перехода preview для live-buffer/no-archive в память.

4. **Разложить `RecordingStatusCache` miss build на фазы.**
   Сейчас размер кеша не проблема, но один miss может занимать секунды. Нужны
   counters: load camera ranges, merge, actual overlay, result encode.

5. **Добавить top stale cameras для `SegmentIndex.latestLagMsMax`.**
   Сделано: `SegmentIndexStateStore.stats()` отдаёт `latestLagTop`.

6. **Пересмотреть TTL `MotionTimelineCache` или нормализацию query window.**
   Если запросы не повторяются с тем же key, TTL не помогает. Сначала надо
   добавить top keys/hit reasons или нормализовать `from/to` на bucket window.

7. **Expose stats для `SegmentPartCache` и `PlaybackAuthCache`.**
   Сейчас они не видны в Dashboard. Делать только если RSS продолжит расти под
   playback/API нагрузкой.

## Что пока не стоит удалять

- `HourIndexCache`: он снимает дисковые чтения и является мостом к actual
  materialization. Его размер заметный, но объяснимый.
- `Retention catalog cache`: hit-rate высокий, а planner без него снова станет
  дорогим.
- `SegmentIndex`: это live/head state, а не дубликат durable индексов.
- `CameraIndexCache.layout`: маленький и важный для дешёвого `.cidx` patch.

Важно: backlog/lag `.cidx` сам по себе не доказывает проблему свежести архива.
Когда нужна свежесть, проверять надо actual HourIndex/HIDX и live/actual overlay,
а не только состояние `CameraIndexMaterializer`.
