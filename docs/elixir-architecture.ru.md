# Архитектура Elixir-реализации

English version: [elixir-architecture.md](./elixir-architecture.md)

Этот документ описывает текущее состояние ветки `elexir-membrane` после работ
по Membrane ingest, EMS-lite storage, dashboard и оптимизации CPU.

## Обзор рантайма

SimpleDVR — это Elixir supervision tree вокруг ingest камер, индекса DVR,
синтеза HLS-плейлистов, генерации preview, retention cleanup, SRS monitoring и
admin API. Файловая система под `dvrRoot` остаётся источником истины; базы
данных нет.

`ffmpeg_nif` является default ingest producer. Он использует FFmpeg libraries
через Rustler NIF для HLS/fMP4 ingest без отдельного OS-процесса `ffmpeg`; при
недоступном `.so` или неподдержанных опциях камера откатывается к обычному
ffmpeg CLI producer. Membrane остаётся доступен через
`ingestProducer: "membrane"` для RTSP и прямых HTTP(S) MPEG-TS `.ts` источников, а
`ingestProducer: "ffmpeg"`/`"ffmpeg_cli"` принудительно включает CLI producer.
Имя модуля
`SimpleMediaServer.Camera.FFmpegRunner` историческое: сейчас он управляет
жизненным циклом выбранного ingest producer, а не обязательно OS-процессом
`ffmpeg`.

## Топология supervision

Верхнеуровневые runtime children:

```text
SimpleMediaServer.Supervisor
├─ Config.Store
├─ EventLogStore
├─ DVR.EmsLiteMirrorStats
├─ Camera.RuntimeState
├─ Camera.FFmpegLogStore
├─ Camera.FFprobeStore / FFprobeRetry
├─ Streams.BulkJobStore
├─ Web.HLSSessionStore
├─ Registry (SimpleMediaServer.Registry)
├─ DynamicSupervisor (SegmentIndexDynamicSupervisor)
├─ DynamicSupervisor (CameraDynamicSupervisor)
├─ Task supervisors (bulk, archive, preview, ffprobe)
├─ SRS.StreamMonitor
├─ DVR.SegmentWatcher
├─ Boot
├─ Camera.RuntimeReconciler
├─ Retention.Scheduler
├─ Previews.Scheduler
└─ Bandit -> Web.Router
```

Для каждой камеры из конфига `Boot` гарантирует:

- директорию архива `dvrRoot/segments/<camera>`;
- директорию preview `dvrRoot/previews/<camera>`;
- один процесс `DVR.SegmentIndex` под `SegmentIndexDynamicSupervisor`.

Runtime-поддерево камеры отделено и существует только когда поток сейчас должен
работать:

```text
Camera.Supervisor(<camera>)
└─ Camera.FFmpegRunner
   └─ selected ingest producer:
      ├─ Ingest.MembraneProducer
      ├─ Ingest.FFmpegProducer
      └─ Ingest.FFmpegNifProducer
```

Disabled или runtime-stopped потоки сохраняют `SegmentIndex` для чтения архива,
но остановленные индексы hibernate'ятся и не держат периодические recent
reconciliation loops.

## Файловый контракт

При стандартном `dvrRoot=/var/dvr` durable archive и preview разделены:

```text
/var/dvr/segments/<camera>/...
/var/dvr/previews/<camera>/...
```

Текущие Membrane-сегменты архива используют EMS-lite-compatible layout:

```text
dvrRoot/segments/<camera>/YYYY/MM/DD/HH/<unix_ms>.fmp4
```

Каждый `.fmp4` файл self-initializing: внутри одного immutable файла находятся
MP4 init boxes и media fragment. Публичные URL сегментов остаются
`/dvr/<camera>/...`.

Legacy `ffmpeg` HLS/fMP4 output использует:

```text
YYYY-MM-DD/HH/YYYYMMDD_HHMMSS.m4s
init.mp4
init-<from>.mp4
init_map.json
index.m3u8
```

`ffmpeg_nif` на текущем этапе пишет такой же HLS/fMP4 output через libavformat,
но делает это из native thread внутри BEAM OS process, а не через отдельный
процесс `ffmpeg`. Для H.264 потоков с отключенным audio или известным AAC audio
copy он может через native libavformat `tee` output одновременно писать HLS/fMP4
и публиковать вторую FLV/RTMP копию в `rtmpPushUrl`; для H.265/HEVC RTMP должен
оставаться выключенным, если другой компонент не транскодирует поток в H.264. Если для
`ffmpeg`/`ffmpeg_nif`-потока включен
`emsLiteMirrorEnabled`, producer пишет этот legacy output в
`dvrRoot/segments/_ingest/<camera>/...`; root segment watcher зеркалирует
завершенные `.m4s` fragments в durable self-initializing `.fmp4` файлы под
`dvrRoot/segments/<camera>/...`. `_ingest` является transient-деревом и не
отдается `/dvr/` HTTP handler'ом.

Preview-файлы отделены от archive segments:

```text
dvrRoot/previews/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.mp4
```

## Путь записи

1. `Camera.FFmpegRunner` обновляет config и выбирает producer через
   `Ingest.ProducerSelector`.
2. `Ingest.FFmpegNifProducer` является default path для простого HLS/fMP4
   ingest и H.264 RTMP push с отключенным audio или известным AAC copy без
   custom input args и аудио-транскодирования; для неподдержанных случаев
   используется `Ingest.FFmpegProducer`. `Ingest.MembraneProducer` можно выбрать
   явно для RTSP или HTTP MPEG-TS источников. H.264/AAC потоки могут
   публиковаться в `rtmpPushUrl`; HEVC потоки пишутся в архив, но RTMP/SRS
   publish пропускается, если камера или `ffmpeg` override не транскодирует в
   H.264.
3. `Ingest.Membrane.EmsLiteStorage` атомарно пишет каждый завершенный segment
   как `[init, media]` iodata в EMS-lite `.fmp4` path и после `File.rename/2`
   отправляет `SegmentIndex.segment_created(camera, path)`.
4. `DVR.SegmentWatcher` запускается один раз на всё дерево `dvrRoot/segments`.
   Он маршрутизирует завершенные legacy `.m4s` файлы и события новых
   hour-директорий к нужной камере, но игнорирует durable Membrane `.fmp4`,
   которые уже были проиндексированы storage callback'ом.
5. `DVR.SegmentIndex` применяет обычные monotonic append events через fast-path,
   инкрементально обновляет recent ranges и сохраняет компактные snapshots.
   Full или targeted reconciliation остаются для runtime start,
   retention/archive events, watcher fallback и debug/recovery.

Для Membrane-потоков frequent recent reconciliation отключён: SimpleDVR является
единственным writer'ом и индексирует segment сразу после atomic write. Для
`ffmpeg` и fallback потоков индекс по-прежнему раз в 10 секунд проверяет metadata
текущего/предыдущего hour, чтобы поймать пропущенные filesystem events.

## Путь playlist

Live и archive playlists синтезируются Elixir'ом из `SegmentIndex`, а не
отдаются из producer-written playlists.

Для self-initializing EMS-lite `.fmp4` segments:

- `DVR.MP4SegmentInfo` парсит и кеширует top-level MP4 box ranges по
  `{path, size, mtime}`;
- `DVR.PlaylistEntries` указывает `#EXT-X-MAP` на init byte range внутри того же
  segment file;
- `DVR.PlaylistBuilder` пишет `#EXT-X-BYTERANGE` для media range;
- discontinuity вставляется при реальном archive gap между соседними entries
  или reset MP4 decode timeline.

Для legacy `.m4s` segments playlist по-прежнему использует `DVR.InitMap`, чтобы
найти правильный `init-<from>.mp4` epoch и вставить `#EXT-X-MAP` при смене init.

`LiveController` читает только хвост live window. `ArchiveController` использует
binary-search bounds в `SegmentIndex.entries_in_range/3`, поэтому archive
playlist request не копирует и не сканирует весь список сегментов.

MP4 archive export сначала использует `Native.FFmpegIngest.export_mp4/2`: Rustler
NIF открывает сгенерированный archive HLS playlist через libavformat и remux'ит
его в MP4 с packet copy и `faststart`. Если NIF недоступен или remux падает,
`Archive.Export` откатывается к обычному CLI `ffmpeg`. Export requests проходят
тот же `PlaybackAuth`, что и archive HLS playlists, и передают исходный query
string во внутренний playlist URL.

## Runtime-управление

`SimpleMediaServer.Streams` — domain API за admin UI, HTTP management endpoints и
Mix CLI. Runtime-only операции `start`/`stop` хранятся в `Camera.RuntimeState`;
persistent `enable`/`disable` обновляют `config.json` через `Config.Store` и
`Config.Writer`.

`Camera.RuntimeReconciler` периодически проверяет, что desired потоки имеют
runtime supervisor, а stopped потоки не имеют. Он также делает stale-archive
restarts с jitter и cooldown, чтобы restart storm был размазан во времени.

`SRS.StreamMonitor` — один общий poller, а не процесс на каждую камеру. Он один
раз за интервал забирает `/api/v1/streams`, строит map по stream name, отдаёт
cached lookup для `/api/streams` и перезапускает missing SRS publishers только
после проверки threshold, archive freshness, grace и suppression.

## Фоновые задачи

`Previews.Scheduler` сканирует enabled камеры, deduplicate'ит работу по preview
minute key, применяет per-camera throttle через `previewMinIntervalMs` и
запускает generation с bounded concurrency. `Previews.Generator` всё ещё
использует `ffmpeg` с одним thread и `ultrafast` H.264 output, чтобы создавать
browser-friendly preview MP4. Генерацию preview можно отключить глобально через
`previewEnabled`.

`Retention.Cleaner` удаляет expired archive hour directories и preview files в
пределах per-camera budgets, прекращает сканирование текущего hour, когда
filename показывает non-expired content, и отправляет
`SegmentIndex.archive_changed/2` только если archive data реально удалялась.

## Диагностика и Dashboard

Старый standalone dashboard URL перенаправляет на `/admin#dashboard`; admin UI
содержит вкладку Dashboard. `GET /api/system/status` по умолчанию возвращает
cached system metrics: CPU/core load, memory, processes, network, disks и BEAM
diagnostics. Также в snapshot отдаётся `segmentWatcher` с `pendingSegments` и
`staleMessageDrops`, что помогает отслеживать churn debounce-очереди сегментов.
Дорогие BEAM state-size samples и полный список OS process samples включаются
только debug query options.

`GET /api/system/beam_profile?light=true` делает low-impact total-reduction
sample. Detailed profiler может группировать reductions по process, current
function, Membrane component, camera, codec, resolution, FPS label, RTMP push и
audio mode, но он может будить hibernated processes, поэтому на production его
нужно запускать осознанно.

Production systemd units должны задавать:

```ini
Environment=ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none
```

Эти flags отключают BEAM scheduler busy-wait. На хостах с сотнями потоков
включенный busy-wait может давать заметную загрузку CPU даже у пустого
`beam.smp`.

## Карта модулей

- `Application`: запускает stores, registry, supervisors, watcher, pollers,
  schedulers и HTTP runtime children.
- `Boot`: создаёт storage-директории и запускает `SegmentIndex` для каждой
  configured camera; runtime стартует только для desired streams.
- `Camera.Manager`: запускает/останавливает runtime supervisors и segment
  indexes.
- `Camera.FFmpegRunner`: владелец lifecycle выбранного ingest producer; хранит
  bounded status/log state и hibernate'ится после idle work.
- `Ingest.ProducerSelector`: выбирает default `ffmpeg_nif`, явный `membrane`
  для RTSP и прямых HTTP(S) MPEG-TS `.ts` sources и fallback'ится к CLI
  `ffmpeg` для неподдержанных опций или явных `ffmpeg`/`ffmpeg_cli`.
- `Ingest.MembraneProducer`: владеет Membrane pipeline process, reconnect
  backoff, RTMP failure classification и segment watchdog.
- `Ingest.Membrane.EmsLiteStorage`: пишет self-initializing EMS-lite `.fmp4`
  archive segments и сообщает created paths runner'у.
- `Ingest.FFmpegProducer` и `Camera.FFmpegArgs`: legacy/fallback `ffmpeg`
  producer и CLI builder.
- `Ingest.FFmpegNifProducer` и `Native.FFmpegIngest`: default
  libavformat/libavcodec ingest через Rustler NIF с fallback к `FFmpegProducer`;
  также даёт основной MP4 archive export remuxer.
- `DVR.SegmentWatcher`: один root `inotifywait` watcher для
  `dvrRoot/segments`.
- `DVR.SegmentIndex`: per-camera in-memory archive index со snapshots,
  event-driven append, targeted reconciliation и hibernation.
- `DVR.StorageLayout`: парсит и EMS-lite `.fmp4`, и legacy `.m4s` layouts.
- `DVR.PlaylistEntries`, `DVR.PlaylistBuilder`, `DVR.MP4SegmentInfo`:
  преобразуют indexed segment entries в HLS playlists, включая byte-range
  playlists для self-initializing `.fmp4`.
- `DVR.InitMap`: legacy epoch-init support для `.m4s` archives.
- `Previews.Scheduler` и `Previews.Generator`: bounded preview generation.
- `Retention.Cleaner`: cleanup archive, preview и mirrored legacy data.
- `SystemMetrics` и `BeamProfiler`: dashboard и BEAM CPU diagnostics.
