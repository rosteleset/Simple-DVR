# Архитектура Elixir-реализации

English version: [elixir-architecture.md](./elixir-architecture.md)

Этот документ описывает текущее состояние Elixir runtime после работ по
`ffmpeg_nif`, dashboard и оптимизации CPU. Старый Membrane ingest backend
сейчас сохранён только как экспериментальный reference-код в
`experimental/membrane_ingest/` и не входит в default build/runtime.

## Обзор рантайма

Sesame DVR — это Elixir supervision tree вокруг ingest камер, индекса DVR,
синтеза HLS-плейлистов, native WebRTC/WHEP, генерации preview, retention
cleanup и admin API. Базы данных в hot path нет: источником истины являются
segment files на каждом storage volume и primary `HourIndex` в формате `*.hidx`.
`CameraIndex` (`*.cidx`) и `VolumeIndex` являются производными индексами,
которые можно восстановить по `HourIndex`.

`ffmpeg_nif` является default ingest producer. Он использует FFmpeg libraries
через Rustler NIF для прямой записи self-initializing fMP4 segments в archive
volume и native H.264 плюс поддерживаемого браузером HEVC WebRTC/WHEP без
отдельного OS-процесса `ffmpeg`. В protected runtime недоступная native `.so`
завершает старт ошибкой `ffmpeg_nif_unavailable`; CLI fallback удалён.
Per-camera `ffmpegInputArgs` удалены: NIF сам открывает источник через libavformat, определяет
video/audio codecs и выбирает совместимый muxing.
`ingestProducer` поддерживает только `ffmpeg_nif`; `ffmpeg`/`ffmpeg_cli`
считаются invalid config.
Имя модуля
`SesameDvr.Camera.FFmpegRunner` историческое: сейчас он управляет
жизненным циклом выбранного ingest producer, а не обязательно OS-процессом
`ffmpeg`.

## Топология supervision

Верхнеуровневые runtime children:

```text
SesameDvr.Supervisor
├─ Config.Store
├─ EventLogStore
├─ Camera.RuntimeState
├─ Camera.FFmpegLogStore
├─ Camera.FFprobeStore / FFprobeRetry
├─ Streams.BulkJobStore
├─ Web.HLSSessionStore
├─ Registry (SesameDvr.Registry)
├─ DynamicSupervisor (SegmentIndexDynamicSupervisor)
├─ DynamicSupervisor (CameraDynamicSupervisor)
├─ Task supervisors (bulk, archive, preview, ffprobe)
├─ Ingest.ArchiveCommitQueue
├─ Storage.ActualIndexState
├─ Storage.CameraIndexMaterializer
├─ Storage.VolumeIndexMaterializer
├─ Retention.DeleteQueue
├─ Boot
├─ Camera.RuntimeReconciler
├─ Retention.Scheduler
├─ Previews.Scheduler
└─ Bandit -> Web.Router
```

Для каждой камеры из конфига `Boot` гарантирует:

- директорию архива в default volume `dvrRoot/segments/<camera>` или в
  выбранном storage volume;
- директорию preview `dvrRoot/previews/<camera>`;
- один процесс `DVR.SegmentIndex` под `SegmentIndexDynamicSupervisor`.

Runtime-поддерево камеры отделено и существует только когда поток сейчас должен
работать:

```text
Camera.Supervisor(<camera>)
└─ Camera.FFmpegRunner
   └─ selected ingest producer:
      └─ Ingest.FFmpegNifProducer
```

Disabled или runtime-stopped потоки сохраняют `SegmentIndex` для чтения архива,
но остановленные индексы hibernate'ятся и не держат периодические recent
reconciliation loops.

## Файловый контракт

При стандартном `dvrRoot=/var/dvr` default durable archive и preview разделены:

```text
/var/dvr/segments/<camera>/...
/var/dvr/previews/<camera>/...
```

Self-initializing archive fMP4 segments используют durable layout:

```text
dvrRoot/segments/<camera>/YYYY/MM/DD/HH/<unix_ms>.fmp4
dvrRoot/segments/<camera>/YYYY/MM/DD/HH/.hour_index.<writer>.hidx
```

Каждый `.fmp4` файл self-initializing: внутри одного immutable файла находятся
MP4 init boxes и media fragment. Публичные URL сегментов остаются
`/dvr/<camera>/...` для default volume и `/dvr/v/<volume_id>/<camera>/...` для
MultiVolume.

Primary hour index хранится рядом с сегментами. Legacy `.hour_index*.term`
читается только для совместимости и runtime-миграции; новые записи используют
`*.hidx`.

Производные индексы хранятся в служебной области volume:

```text
<volume>/.sesame-dvr/camera_indexes/.../*.cidx
<volume>/.sesame-dvr/volume_index*
```

Production `ffmpeg_nif` больше не пишет через staging HLS/fMP4 committer path:
он получает target от `ArchiveTargetBroker` и передаёт native writer'у режим
`archive_fmp4_direct`. H.264 и HEVC video packets дополнительно могут
передаваться в native WebRTC/WHEP broadcaster без транскодирования.

По умолчанию MP4 preview-файлы отделены от archive segments:

```text
dvrRoot/previews/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.mp4
dvrRoot/previews/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.jpg
```

JPEG preview генерируются только при включенном `previewJpegEnabled`. Они
отдаются как `/:camera/preview.jpg` для последнего изображения и
`/:camera/:timestamp-preview.jpg` для Unix timestamp; timestamp-запросы
возвращают ближайший доступный JPEG preview, если точной минуты нет.
Если `previewMp4CacheEnabled=false`, MP4 preview-файлы не пишутся, а
`/:camera/preview.mp4` и date-based MP4 preview URLs отдают ближайший
self-initializing архивный segment.

## Путь записи

1. `Camera.FFmpegRunner` обновляет config и выбирает producer через
   `Ingest.ProducerSelector`.
2. `Ingest.FFmpegNifProducer` является default path для direct fMP4 archive
   ingest и native H.264 плюс поддерживаемого браузером HEVC WebRTC/WHEP без
   custom input args и аудио-транскодирования.
3. `ArchiveTargetBroker` выбирает writable storage volume и выдаёт producer'у
   target path для следующего self-initializing `.fmp4` segment.
4. `ArchiveCommitQueue` передаёт metadata commit в `FileContract` /
   `ActualIndexState`; HIDX/CIDX actual state обновляется без старого BEAM
   index-queue слоя, а `DVR.SegmentIndex` получает append event напрямую.
5. `DVR.SegmentIndex` применяет обычные monotonic append events через fast-path,
   инкрементально обновляет recent ranges и держит горячий индекс в памяти.
   Full или targeted reconciliation остаются для runtime start,
   retention/archive events и debug/recovery.

В hot path `SegmentIndex` source of truth для live reads, archive range reads и
hot in-memory reads — это `entries_array`. `recent_hour_entries` является
derived view для более медленных reconciliation/update paths. Обычный
monotonic append сегмента инкрементально обновляет `entries_array`,
`latest_entry` и `ranges`, но не переписывает per-hour list на каждый сегмент;
вместо этого recent-hour view помечается dirty. Dirty view синхронизируется
лениво перед slow paths, которым она нужна: out-of-order insert, hour rotation,
incremental refresh, targeted reconciliation или замена hour.
Metadata hour-директорий работает по тому же принципу: segment append помечает
hour dirty, а точный filesystem `stat` обновляется небольшой пачкой после
накопления достаточного числа append-событий или перед slow paths, не на каждый
segment event.

Подробная логика работы индекса описана отдельно:
[segment-index.ru.md](./segment-index.ru.md).

Segment index больше не зависит от recursive `inotifywait` по
`dvrRoot/segments`. Native ingest commit идёт через `ArchiveTargetBroker`,
`ArchiveCommitQueue` и `ActualIndexState`; HIDX/CIDX disk mirror обновляются
асинхронно:

1. HIDX actual фиксирует свежий список сегментов часа.
2. HIDX materializer применяет diff к HIDX disk mirror.
3. CIDX actual получает изменение со статусом HIDX pending/materialized.
4. CIDX materializer применяет только materialized HIDX changes к CIDX disk mirror.
5. `VolumeIndexMaterializer` применяет изменения камер к `VolumeIndex`.

Этот каскад допускает небольшое отставание производных индексов от физической
записи сегмента и убирает полную перезапись крупных snapshots из ingest hot
path. Старый filesystem reconciliation guard оставлен только для
ручных/тестовых recovery-путей.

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

`LiveController` читает только хвост live window. `ArchiveController` использует
binary-search bounds в `SegmentIndex.entries_in_range/3`, поэтому archive
playlist request не копирует и не сканирует весь список сегментов.

Для совместимости обычный archive request остаётся VOD playlist с
`#EXT-X-ENDLIST`. Отдельный opt-in режим `sliding=1` строит archive playlist как
HLS `EVENT`: без `#EXT-X-ENDLIST`, с `Cache-Control: no-cache` и растущей правой
границей окна. Embed-плеер включает этот режим только при
`archive_playlist=sliding` и только для hls.js playback; native HLS browsers
остаются на VOD path.

Режим архива только по событиям движения строится отдельным
`motion_dvr.m3u8`. `ArchiveController` выбирает сегменты, пересекающиеся с
ONVIF motion=true окнами, и отдаёт их через internal `motion-segment` proxy.
Proxy переписывает fMP4 `tfdt`/`mfhd` timestamps в непрерывную media timeline,
а `motion_dvr_map.json` отдаёт sidecar mapping `media time -> archive time`,
чтобы UI timeline показывал реальное время архива.

MP4 archive export сначала использует `Native.FFmpegIngest.export_mp4/2`: Rustler
NIF открывает сгенерированный archive HLS playlist через libavformat и remux'ит
его в MP4 с packet copy и `faststart`. Runtime падает fail-closed при
native/license ошибках; CLI `ffmpeg` fallback для export удалён. Export
requests проходят тот же `PlaybackAuth`, что и archive HLS playlists, и
передают исходный query string во внутренний playlist URL.

Timelapse playback использует отдельный materialized path. Raw fMP4 timelapse
frames считаются staging: когда накопилось достаточно кадров для одного
accelerated chunk, background task собирает HLS/fMP4 chunk, обновляет timelapse
metadata/HourIndex и materialized manifest, затем удаляет staging.
`GET /:camera/timelapse.m3u8` читает готовый manifest и не строит playlist
полным обходом архива на каждый запрос.

## Native WebRTC/WHEP

`Web.WhepController` принимает `POST /:camera/whep/` с SDP offer
(`application/sdp`), применяет тот же `PlaybackAuth`, что и HLS playlists, и
вызывает `Native.FFmpegIngest.webrtc_whep_offer/4`. В Rust NIF создаётся
WebRTC peer connection на базе `webrtc-rs`; ICE, DTLS, SRTP, RTP и RTCP
обрабатывает готовая библиотека, а Sesame DVR прокидывает H.264/HEVC video
samples и optional G.711 audio packets из существующего libavformat ingest
loop. HEVC выбирается только когда stream metadata сообщает HEVC/H.265 и
browser offer содержит `H265/90000` или `HEVC/90000`.

Сессии WHEP живут в native registry по `session_id`; ответ возвращается как
`201 Created` с `Location: /:camera/whep/:session_id`, а cleanup доступен через
`DELETE /:camera/whep/:session_id`. Для защиты ingest hot path используется
bounded per-session queue; если viewer не успевает читать, сессия закрывается,
а архивная запись не блокируется.

Текущие ограничения экспериментальной ветки:

- только H.264/AVC или HEVC/H.265 video copy;
- optional G.711 audio passthrough для `pcm_alaw`/`pcm_mulaw` как WebRTC
  `PCMA/8000` или `PCMU/8000`;
- transcoding отсутствует;
- HEVC playback зависит от browser `video/H265`/`video/HEVC` WebRTC support;
- TURN/STUN configuration ещё не вынесен в config.

## Runtime-управление

`SesameDvr.Streams` — domain API за admin UI, HTTP management endpoints и
Mix CLI. Runtime-only операции `start`/`stop` хранятся в `Camera.RuntimeState`;
persistent `enable`/`disable` обновляют `config.json` через `Config.Store` и
`Config.Writer`.

`Camera.RuntimeReconciler` периодически проверяет, что desired потоки имеют
runtime supervisor, а stopped потоки не имеют. Он также делает stale-archive
restarts с jitter и cooldown, чтобы restart storm был размазан во времени.

## Фоновые задачи

`Previews.Scheduler` сканирует enabled камеры, deduplicate'ит работу по preview
minute key, применяет per-camera throttle через `previewMinIntervalMs` и
запускает generation с bounded concurrency. `Previews.Generator` использует
native preview/export helpers из `ffmpeg_nif`; CLI `ffmpeg` fallback удалён.
Генерацию preview можно отключить глобально через `previewEnabled`; только
генерацию отдельных MP4 preview-файлов можно отключить через
`previewMp4CacheEnabled`.

`Retention.Cleaner` планирует expired archive hour directories, segment files,
preview files и orphan archives в пределах per-camera budgets. Физическое
удаление не выполняется напрямую из planner: задания попадают в `DeleteQueue`,
а дальше проходят через Native IO / Disk IO scheduler вместе с остальными IO
классами. Для удаления целого archive hour cleaner берёт размер из `HourIndex`,
не обходя директорию рекурсивно перед постановкой задачи.

После физического удаления `DeleteQueue` отдаёт index feedback/tombstones в
index pipeline. Это нужно, чтобы удалённые или уже missing hour directories
были удалены из `HourIndex`/`CameraIndex`/`VolumeIndex` и не возвращались в
planner на следующих циклах.
`Retention.Scheduler` планирует cleanup по start-to-start интервалу
`cleanupIntervalMinutes`, обрабатывает камеры cursor-срезами
(`:retention_max_cameras_per_tick`, по умолчанию 200) и сразу продолжает проход,
если срез не завершил полный список. Короткие catch-up проходы также
включаются по cleanup budget, удалённому backlog, превышению интервала,
`:edquot`/ошибкам записи индексов и каталогов, а также высокой заполненности
volume. В retention log пишутся duration, фактический gap между стартами,
deleted bytes/files/dirs, cursor и catch-up reason.

## Диагностика и Dashboard

Старый standalone dashboard URL перенаправляет на `/admin#dashboard`; admin UI
содержит вкладку Dashboard. Режим `Графики` читает
`GET /api/system/history`: `SystemMetricsHistory` раз в минуту сохраняет
compact samples в state dir и держит 7 суток истории для масштаба неделя,
сутки, 6 часов и час. Backend для выбранного масштаба только фильтрует samples
по `unixMs`; downsampling, bucket aggregation и rolling average сейчас не
применяются. Frontend `drawTimeChart` рисует все полученные точки и ищет
ближайшую raw-точку для tooltip. Для CPU используется stacked-area chart, а
остальные графики остаются линейными. Поэтому значения на графиках нужно
читать так:

- `CPU` — процент за интервал между соседними samples по delta `busy/total`
  из `/proc/stat`;
- `Ingest CPU` — сумма per-stream CPU из `IngestProfiler`, нормированная на
  число logical cores; raw `totalCpuPercent` в профиле остаётся в шкале
  "один core = 100%";
- `Sesame DVR` — сумма измеримых CPU слоёв внутри сервиса: `Ingest` плюс
  `BEAM other`;
- `BEAM other` — OS CPU процесса `beam.smp` за вычетом измеренного ingest CPU
  внутри native ingest threads; сюда попадают HTTP/API,
  `SegmentIndex`, ONVIF, retention, stores, schedulers и прочая Elixir/OTP
  работа;
- `nginx` — отдельный OS CPU слой по nginx processes из `/proc/*/stat`;
- `Остальной CPU` — разница между total host CPU и измеренными слоями
  `Sesame DVR`/`nginx`;
- `RX/TX` — bytes delta между соседними samples, переведённая в bit/s;
- `Поток файлов` строится по монотонным ETS-счётчикам, которые инкрементятся
  только при commit архивных сегментов/preview и при удалении данных через
  retention/orphan cleanup. Sampler метрик не обходит дерево архива, поэтому
  счётчики сбрасываются при рестарте сервиса;
- `Потоки` — дешёвые gauges из config/runtime state плюс timestamp последнего
  archive commit по каждому потоку. Этот график не вызывает `Streams.list/0` и
  не перестраивает индексы архива;
- RAM, BEAM runtime/RSS и disks — point-in-time gauges, а не средние
  значения. `BEAM runtime` берётся из `:erlang.memory(:total)`, а
  `BEAM RSS / native` — из summed RSS процессов `beam.smp` Sesame DVR. Разница
  между ними обычно показывает native-память внутри BEAM process, включая
  `ffmpeg_nif`/libav и thread stacks.

Режим `Текущее состояние` использует
`GET /api/system/status`, который по умолчанию возвращает cached system
metrics: CPU/core load, memory, processes, network, disks и BEAM diagnostics.
Production segment updates отслеживаются через `ActualIndexState`, HIDX/CIDX
materializer diagnostics и SegmentIndex diagnostics. Дорогие BEAM state-size samples и полный список OS
process samples включаются только debug query options.

Расширенная storage-диагностика доступна только при debug diagnostics/manual
snapshot, чтобы обычный polling Dashboard не нагружал production-сервер. В неё
входят Native IO Gateway, RawFileIO, Disk IO pressure, DeleteQueue breakdown,
cache diagnostics, BEAM normal/dirty scheduler pools и materialization lag:
максимальное отставание `HourIndex`, `CameraIndex` и `VolumeIndex` от момента
физической записи сегмента.

`ffprobe` остаётся ручным diagnostic helper. Preview и archive export идут
через native `ffmpeg_nif` helpers, без external CLI `ffmpeg` fallback
processes. Dashboard не выделяет manual diagnostic jobs в отдельные CPU слои,
пока нет role registry для таких задач.

Детализация `BEAM other` показывается не как OS CPU percent, а как proxy по
BEAM reductions. `BeamProfiler` группирует reductions/sec по компонентам:
`DVR index/archive`, `Playback/API`, `WebRTC/session`, `ONVIF`,
`Runtime/config`, `Retention`, `Metrics/logs`, `Preview`, `Export`, `Probe` и
`BEAM runtime`. Это помогает понять, какая часть Elixir/OTP работы активна
внутри `BEAM other`, но reductions нельзя складывать с CPU percent.

`GET /api/system/beam_profile?light=true` делает low-impact total-reduction
sample. Detailed profiler может группировать reductions по process, current
function, camera и audio mode, но он может будить hibernated processes,
поэтому на production его нужно запускать осознанно.

В split-runtime deploy основной DVR service отдает этот endpoint на `:3000`, а
ONVIF runtime отдает тот же `/api/system/beam_profile` на internal port `:3001`.
Это позволяет отдельно снимать reductions profile для `sesame-dvr` и
`sesame-dvr-onvif`.

Production systemd units должны задавать:

```ini
Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"
```

Эти flags отключают BEAM scheduler busy-wait. На хостах с сотнями потоков
включенный busy-wait может давать заметную загрузку CPU даже у пустого
`beam.smp`.

## Карта модулей

- `Application`: запускает stores, registry, supervisors, pollers,
  schedulers и HTTP runtime children.
- `Boot`: создаёт storage-директории и запускает `SegmentIndex` для каждой
  configured camera; runtime стартует только для desired streams.
- `Camera.Manager`: запускает/останавливает runtime supervisors и segment
  indexes.
- `Camera.FFmpegRunner`: владелец lifecycle выбранного ingest producer; хранит
  bounded status/log state и hibernate'ится после idle work. Частые status/health
  reads не пишут runtime metadata в `FFprobeStore`; metadata из libavformat
  сохраняется отдельно и только пока cache не стал current для running source.
- `Ingest.ProducerSelector`: выбирает `ffmpeg_nif` и rejects удалённые или
  неизвестные producer names.
- `Ingest.FFmpegNifProducer` и `Native.FFmpegIngest`: default
  libavformat/libavcodec ingest через Rustler NIF с внутренним codec discovery;
  также даёт основной MP4 archive export remuxer.
- `DVR.SegmentIndex`: per-camera in-memory archive index,
  event-driven append, lazy sync recent-hour view, targeted reconciliation и
  hibernation.
- `DVR.StorageLayout`: парсит archive `.fmp4` layout.
- `DVR.PlaylistEntries`, `DVR.PlaylistBuilder`, `DVR.MP4SegmentInfo`:
  преобразуют indexed segment entries в HLS playlists, включая byte-range
  playlists для self-initializing `.fmp4`.
- `DVR.FMP4TimelineRewriter`: переписывает `tfdt`/`mfhd` в fMP4 media ranges
  для motion-only archive HLS, чтобы hls.js видел непрерывное media time при
  пропуске дыр без движения.
- `Previews.Scheduler` и `Previews.Generator`: bounded preview generation.
- `Retention.Cleaner`: cleanup archive и preview data.
- `Onvif.EventSubscriber`: один PullPoint collector на configured ONVIF device;
  следующий pull планируется только после завершения текущего запроса.
- `Onvif.EventStore`: JSONL-хранилище motion events, по умолчанию под
  `dvrRoot/onvif-events`. Append остаётся дешёвым; retention pruning throttled
  per file и не сканирует/переписывает историю после каждого сохранённого
  события. Event JSONL остаётся централизованным состоянием, не является
  archive volume shard и не попадает в `global_segment_catalog.term`.
- `SystemMetrics`, `SystemMetricsHistory` и `BeamProfiler`: dashboard,
  historical charts и BEAM CPU diagnostics.
