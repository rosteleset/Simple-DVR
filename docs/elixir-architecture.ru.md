# Архитектура Elixir-реализации

English version: [elixir-architecture.md](./elixir-architecture.md)

Этот документ описывает текущее состояние Elixir runtime после работ по
`ffmpeg_nif`, dashboard и оптимизации CPU. Старый Membrane ingest backend
сейчас сохранён только как экспериментальный reference-код в
`experimental/membrane_ingest/` и не входит в default build/runtime.

## Обзор рантайма

SimpleDVR — это Elixir supervision tree вокруг ingest камер, индекса DVR,
синтеза HLS-плейлистов, native WebRTC/WHEP, генерации preview, retention
cleanup, SRS monitoring и admin API. Файловая система под `dvrRoot` остаётся
источником истины; базы данных нет.

`ffmpeg_nif` является default ingest producer. Он использует FFmpeg libraries
через Rustler NIF для HLS/fMP4 ingest и native H.264 WebRTC/WHEP без отдельного
OS-процесса `ffmpeg`; при недоступном `.so` или неподдержанных опциях камера
откатывается к обычному ffmpeg CLI producer. `ingestProducer:
"ffmpeg"`/`"ffmpeg_cli"` принудительно включает CLI producer.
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
      ├─ Ingest.FFmpegNifProducer
      └─ Ingest.FFmpegProducer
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

Self-initializing archive fMP4 segments используют durable layout:

```text
dvrRoot/segments/<camera>/YYYY/MM/DD/HH/<unix_ms>.fmp4
```

Каждый `.fmp4` файл self-initializing: внутри одного immutable файла находятся
MP4 init boxes и media fragment. Публичные URL сегментов остаются
`/dvr/<camera>/...`.

Текущий `ffmpeg_nif` и `ffmpeg` HLS/fMP4 output использует:

```text
YYYY-MM-DD/HH/YYYYMMDD_HHMMSS.m4s
init.mp4
init-<from>.mp4
init_map.json
index.m3u8
```

`ffmpeg_nif` на текущем этапе пишет такой же HLS/fMP4 output через libavformat,
но делает это из native thread внутри BEAM OS process, а не через отдельный
процесс `ffmpeg`. H.264 video packets дополнительно могут передаваться в
native WebRTC/WHEP broadcaster без RTMP/SRS и без транскодирования. Для H.264
потоков с отключенным audio или известным AAC audio copy он также может через
legacy native libavformat `tee` output одновременно писать HLS/fMP4 и
публиковать вторую FLV/RTMP копию в `rtmpPushUrl`; для H.265/HEVC RTMP должен
оставаться выключенным, если другой компонент не транскодирует поток в H.264.

Preview-файлы отделены от archive segments:

```text
dvrRoot/previews/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.mp4
dvrRoot/previews/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.jpg
```

JPEG preview генерируются только при включенном `previewJpegEnabled`. Они
отдаются как `/:camera/preview.jpg` для последнего изображения и
`/:camera/:timestamp-preview.jpg` для Unix timestamp; timestamp-запросы
возвращают ближайший доступный JPEG preview, если точной минуты нет.

## Путь записи

1. `Camera.FFmpegRunner` обновляет config и выбирает producer через
   `Ingest.ProducerSelector`.
2. `Ingest.FFmpegNifProducer` является default path для простого HLS/fMP4
   ingest, native H.264 WebRTC/WHEP и legacy H.264 RTMP push с отключенным
   audio или известным AAC copy без custom input args и
   аудио-транскодирования; для неподдержанных случаев используется
   `Ingest.FFmpegProducer`. Native WHEP не требует `rtmpPushUrl`; H.264/AAC
   потоки по-прежнему могут дополнительно публиковаться в `rtmpPushUrl`; HEVC
   потоки пишутся в архив, но RTMP/SRS publish пропускается, если камера или
   `ffmpeg` override не транскодирует в H.264.
3. `DVR.SegmentWatcher` запускается один раз на всё дерево `dvrRoot/segments`.
   Он маршрутизирует завершенные `.m4s`/`.fmp4` файлы и события новых
   hour-директорий к нужной камере.
4. `DVR.SegmentIndex` применяет обычные monotonic append events через fast-path,
   инкрементально обновляет recent ranges и сохраняет компактные snapshots.
   Full или targeted reconciliation остаются для runtime start,
   retention/archive events, watcher fallback и debug/recovery.

В hot path `SegmentIndex` source of truth для live reads, archive range reads и
snapshot persistence — это `entries_array`. `recent_hour_entries` является
derived view для более медленных reconciliation/update paths. Обычный
monotonic append сегмента инкрементально обновляет `entries_array`,
`latest_entry` и `ranges`, но не переписывает per-hour list на каждый сегмент;
вместо этого recent-hour view помечается dirty. Dirty view синхронизируется
лениво перед slow paths, которым она нужна: out-of-order insert, hour rotation,
incremental refresh, targeted reconciliation или замена hour.
Metadata hour-директорий работает по тому же принципу: segment append помечает
hour dirty, а точный filesystem `stat` обновляется небольшой пачкой перед
snapshot persistence, не на каждый segment event.

Подробная логика работы индекса описана отдельно:
[segment-index.ru.md](./segment-index.ru.md).

Segment index по-прежнему раз в 10 секунд проверяет metadata
текущего/предыдущего hour, чтобы поймать пропущенные filesystem events.
`SegmentWatcher` намеренно дебаунсит событие завершенного сегмента перед
`SegmentIndex.segment_created/2`, поэтому сразу после записи файла metadata
hour-директории может измениться раньше, чем event дойдёт до индекса. Для этой
штатной гонки действует `SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_RECENT_MTIME_GRACE_MS`
по умолчанию `2000`: если изменённые recent hour-директории имеют совсем свежий
`mtime`, индекс ждёт следующую проверку вместо warning `segment_index_recent_reconcile_needed`
и targeted reconciliation. Grace применяется только к изменённым recent hours;
новые или удалённые hour-директории по-прежнему сразу уходят в reconciliation.

## Путь playlist

Live и archive playlists синтезируются Elixir'ом из `SegmentIndex`, а не
отдаются из producer-written playlists.

Для self-initializing archive `.fmp4` segments:

- `DVR.MP4SegmentInfo` парсит и кеширует top-level MP4 box ranges по
  `{path, size, mtime}`;
- `DVR.PlaylistEntries` указывает `#EXT-X-MAP` на init byte range внутри того же
  segment file;
- `DVR.PlaylistBuilder` пишет `#EXT-X-BYTERANGE` для media range;
- discontinuity вставляется при реальном archive gap между соседними entries
  или reset MP4 decode timeline.

Для HLS fMP4 `.m4s` segments playlist использует `DVR.InitMap`, чтобы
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

## Native WebRTC/WHEP

`Web.WhepController` принимает `POST /:camera/whep/` с SDP offer
(`application/sdp`), применяет тот же `PlaybackAuth`, что и HLS playlists, и
вызывает `Native.FFmpegIngest.webrtc_whep_offer/2`. В Rust NIF создаётся
WebRTC peer connection на базе `webrtc-rs`; ICE, DTLS, SRTP, RTP и RTCP
обрабатывает готовая библиотека, а SimpleDVR только прокидывает H.264 samples
из существующего libavformat ingest loop.

Сессии WHEP живут в native registry по `session_id`; ответ возвращается как
`201 Created` с `Location: /:camera/whep/:session_id`, а cleanup доступен через
`DELETE /:camera/whep/:session_id`. Для защиты ingest hot path используется
bounded per-session queue; если viewer не успевает читать, сессия закрывается,
а архивная запись не блокируется.

Текущие ограничения экспериментальной ветки:

- только H.264/AVC video copy;
- audio track пока не публикуется;
- transcoding отсутствует;
- TURN/STUN configuration ещё не вынесен в config;
- SRS остаётся только legacy/diagnostic контуром для старого RTMP/WHEP A/B.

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
function, camera, RTMP push и audio mode, но он может будить hibernated
processes, поэтому на production его нужно запускать осознанно.

Production systemd units должны задавать:

```ini
Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"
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
- `Ingest.ProducerSelector`: выбирает default `ffmpeg_nif`, явный CLI
  `ffmpeg` и нормализует удалённые/неизвестные producer names обратно к
  поддерживаемым значениям.
- `Ingest.FFmpegProducer` и `Camera.FFmpegArgs`: legacy/fallback `ffmpeg`
  producer и CLI builder.
- `Ingest.FFmpegNifProducer` и `Native.FFmpegIngest`: default
  libavformat/libavcodec ingest через Rustler NIF с fallback к `FFmpegProducer`;
  также даёт основной MP4 archive export remuxer.
- `DVR.SegmentWatcher`: один root `inotifywait` watcher для
  `dvrRoot/segments`.
- `DVR.SegmentIndex`: per-camera in-memory archive index со snapshots,
  event-driven append, lazy sync recent-hour view, targeted reconciliation и
  hibernation.
- `DVR.StorageLayout`: парсит archive `.fmp4` и HLS fMP4 `.m4s` layouts.
- `DVR.PlaylistEntries`, `DVR.PlaylistBuilder`, `DVR.MP4SegmentInfo`:
  преобразуют indexed segment entries в HLS playlists, включая byte-range
  playlists для self-initializing `.fmp4`.
- `DVR.InitMap`: init-map epoch support для `.m4s` archives.
- `Previews.Scheduler` и `Previews.Generator`: bounded preview generation.
- `Retention.Cleaner`: cleanup archive и preview data.
- `SystemMetrics` и `BeamProfiler`: dashboard и BEAM CPU diagnostics.
