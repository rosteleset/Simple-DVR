# Карта модулей SesameDVR

Документ описывает модули из `lib/` на уровне ответственности и основных
связей. Test-модули не перечислены. Список не заменяет
[elixir-architecture.ru.md](./elixir-architecture.ru.md), а дополняет его как
справочник по namespace-ам.

В колонке "Связи" указаны главные runtime-соседи модуля, а не полный список
всех `alias`/вызовов.

## Общий runtime

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr` | Центральные helpers для чтения app env, runtime flags, портов, debug/tuning-флагов и версии. | `Config.Store`, `Version`, все подсистемы через `SesameDvr.*?` helpers. |
| `SesameDvr.Application` | Старт supervision tree, разделение ролей `:dvr`, `:onvif`, `:all`, запуск web, очередей, кэшей, materializers и runtime workers. | `License`, `Config.Store`, `Camera.*`, `Ingest.*`, `Storage.*`, `Retention.*`, `Web.Router`, `Onvif.*`. |
| `SesameDvr.Boot` | Первичная подготовка DVR runtime: загрузка конфигурации, создание директорий, старт segment indexes и начальные storage migration/warmup шаги. | `Config.Store`, `Camera.Manager`, `Storage.ArchiveStorage`, `Storage.LegacyGlobalCatalogMigration`, `Retention.StartupExpiredHourScan`. |
| `SesameDvr.EventLogStore` | In-memory системный event log для admin UI/API с ограничением размера. | Пишут `Camera.Manager`, `FFmpegRunner`, `Retention`, `Failover`, `Web.*`; читают `LogController`, `SystemController`. |
| `SesameDvr.FallbackJournal` | Лёгкий журнал fallback/diagnostic событий, когда быстрый/native путь недоступен или требуется отладочная фиксация. | `DVR.*`, `StorageLayout`, playlist/range builders. |
| `SesameDvr.LogRedactor` | Маскирует URL credentials и чувствительные строки перед логированием. | `FFmpegRunner`, edge/failover/logging paths. |
| `SesameDvr.Names` | Нормализация runtime/supervisor/process names и ключей для камер. | `Camera.Supervisor`, `FFmpegRunner`, registry-based paths. |
| `SesameDvr.CanonicalJSON` | Каноническая JSON-сериализация для подписи/сравнения конфигов и license payload. | `License`, config writer/loader tests, signing/verification paths. |
| `SesameDvr.RuntimeEnv` | Тонкая оболочка над runtime app env/state для debug/tuning флагов. | `RuntimeTuning`, `TraceRegistry`, caches, retention/materializer settings. |
| `SesameDvr.RuntimeTuning` | Описание, чтение и применение runtime tuning-настроек, доступных через UI/API. | `Config.Store`, `RuntimeEnv`, `SystemController`, `ConfigController`, storage/retention/ingest settings. |

## Конфигурация

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Config` | Главный struct конфигурации DVR и helpers для stream names, roots, camera lookup, storage defaults. | `Config.Loader`, `Config.Writer`, `Config.Store`, почти все runtime подсистемы. |
| `SesameDvr.Config.Camera` | Struct одной камеры: source, archive/live flags, retention, timelapse, auth, failover и ingest settings. | `Camera.*`, `Streams`, `Ingest.*`, `Retention`, `Web.*`. |
| `SesameDvr.Config.Camera.Failover` | Struct настроек failover/backup/repair для камеры. | `Failover.*`, `Streams`, `Config.Loader/Writer`. |
| `SesameDvr.Config.Camera.Push` | Struct external/agent push ingest настроек. | `Ingest.PushEndpoint`, `PushSessionRegistry`, `EdgeAgents`, `Config.Loader/Writer`. |
| `SesameDvr.Config.Agent` | Struct edge-agent entity. | `EdgeAgents`, `AgentController`, `AgentSocket`, `Config.Loader/Writer`. |
| `SesameDvr.Config.AgentCamera` | Struct камеры, опубликованной edge-agent-ом. | `EdgeAgents`, `Streams`, `Config.Loader/Writer`. |
| `SesameDvr.Config.MultiBitrateStream` | Struct multi-bitrate virtual stream. | `Web.MultiBitrate*`, `Config.Loader/Writer`. |
| `SesameDvr.Config.MultiBitrateStream.Variant` | Struct одной variant-камеры в multi-bitrate stream. | `MultiBitrateLiveController`, `MultiBitratePlaylistBuilder`. |
| `SesameDvr.Config.OnvifDevice` | Struct ONVIF устройства и его event/capability state. | `Onvif.*`, `OnvifController`, `Config.Loader/Writer`. |
| `SesameDvr.Config.Storage` | Struct storage topology: single/multi volume и write policy. | `VolumeManager`, `ArchiveStorage`, `ArchiveTargetBroker`, retention/storage UI. |
| `SesameDvr.Config.Storage.Volume` | Struct volume: id, root, weight, writable flags, usage thresholds. | `VolumeManager`, `VolumeStatus`, `ArchiveStorage`, `DiskIoScheduler`. |
| `SesameDvr.Config.Storage.WritePolicy` | Struct политики выбора volume для записи. | `ArchiveTargetPlan`, `ArchiveTargetBroker`, `ArchiveStorage`. |
| `SesameDvr.Config.Loader` | Парсит JSON/config map в structs, нормализует legacy поля и defaults. | `Config.*`, `Config.RetentionDuration`, `Config.Store`. |
| `SesameDvr.Config.Writer` | Сериализует structs обратно в persistable config JSON. | `Config.*`, `Config.Store`, `ConfigController`. |
| `SesameDvr.Config.Migrator` | Offline/runtime migration config JSON между версиями schema. | `Config.Loader`, `Config.Writer`, Mix task `sesame_dvr.config`. |
| `SesameDvr.Config.RetentionDuration` | Парсинг и форматирование retention duration values. | `Config.Loader/Writer`, `Streams`, `Retention`, Failover cleanup. |
| `SesameDvr.Config.Store` | GenServer-источник текущей конфигурации, atomic persist/update и derived helpers. | `Config.Loader/Writer`, `Streams`, `Camera.RuntimeReconciler`, `Web.ConfigController`, почти все readers. |

## Камеры и ingest lifecycle

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Camera.Manager` | Start/stop/restart runtime камеры, supervisor lifecycle, segment index lifecycle, license/runtime checks. | `Camera.Supervisor`, `FFmpegRunner`, `RuntimeState`, `DVR.SegmentIndex`, `LicenseGuard`, `Config.Store`. |
| `SesameDvr.Camera.Supervisor` | Per-camera supervisor, запускающий runner. | `Camera.FFmpegRunner`, `Config.Camera`, `Names`. |
| `SesameDvr.Camera.FFmpegRunner` | Управляет жизненным циклом ingest producer: старт, restart backoff, runtime status, producer events/logs. | `Ingest.Producer`, `FFmpegNifProducer`, `FFmpegStartGate`, `RuntimeState`, `FFmpegLogStore`, `EventLogStore`, `DiskFlowMetrics`. |
| `SesameDvr.Camera.FFmpegStartGate` | Ограничивает волну одновременных стартов ingest producer-ов. | `FFmpegRunner`, runtime tuning/startup waves. |
| `SesameDvr.Camera.FFmpegLogStore` | Per-camera bounded log FFmpeg/producer событий и warning summary cache. | `FFmpegRunner`, `FFprobe`, `Streams`, `PlayerController`, `Failover.Log`. |
| `SesameDvr.Camera.FFprobe` | Асинхронная диагностика источника камеры и media metadata. | `Config.Store`, `FFprobeStore`, `FFmpegLogStore`, `EventLogStore`. |
| `SesameDvr.Camera.FFprobeStore` | ETS/GenServer cache результатов probe и push endpoint metadata. | `FFprobe`, `RuntimeReconciler`, `Streams`, `Web.*`, `Failover.PlacementPlanner`. |
| `SesameDvr.Camera.RuntimeState` | In-memory runtime status камер: running/archiveWriting/errors/metadata. | `Camera.Manager`, `FFmpegRunner`, `RuntimeReconciler`, `Streams`, `SystemMetrics`. |
| `SesameDvr.Camera.RuntimeReconciler` | Периодически приводит runtime процессов камер к config/runtime desired state. | `Config.Store`, `Camera.Manager`, `RuntimeState`, `FFprobeStore`, `LicenseGuard`, `DVR.SegmentIndex`. |
| `SesameDvr.Camera.AsyncStopper` | Асинхронно останавливает пачки камер при update, bulk stop, maintenance. | `Camera.Manager`, `RuntimeState`, `RuntimeEnv`, `BulkTaskSupervisor`. |
| `SesameDvr.Ingest.Producer` | Behaviour/adapter для ingest producer implementations. | `ProducerSelector`, `FFmpegRunner`, `FFmpegNifProducer`. |
| `SesameDvr.Ingest.ProducerSelector` | Выбирает producer для камеры/config; сейчас default/native path. | `Config.Camera`, `FFmpegRunner`, `FFmpegNifProducer`. |
| `SesameDvr.Ingest.FFmpegNifProducer` | Elixir wrapper над native FFmpeg ingest: runtime info, start/stop, direct archive options. | `Native.FFmpegIngest`, `ArchiveTargetBroker`, `FFmpegRunner`, `LicenseGuard`. |
| `SesameDvr.Ingest.NativeThreadWatchdog` | Отслеживает orphan native FFmpeg threads после stop/restart. | `Native.FFmpegIngest`, `RuntimeState`, update/restart diagnostics. |
| `SesameDvr.IngestProfiler` | Сбор и агрегация ingest CPU/wall-time counters для Dashboard. | Native metrics, `SystemMetrics`, `SystemMetricsHistory`, `MetricsController`. |

## Native layer и IO scheduling

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Native.FFmpegIngest` | Rustler NIF facade: FFmpeg ingest, WHEP/WebRTC, export, NativeIoGateway, native file ops/statistics. | `FFmpegNifProducer`, `DiskIoScheduler`, `RawFileIO`, `WhepController`, `Archive.Export`, `SystemMetrics`. |
| `SesameDvr.Native.SegmentIndex` | Native helpers для segment index/range/timestamp операций. | `DVR.RangeBuilder`, `DVR.StorageLayout`, `DVR.Timestamps`. |
| `SesameDvr.DiskIoScheduler` | Weighted permit scheduler для классов IO, volumes, pressure и диагностики Disk IO. | `Native.FFmpegIngest`, `RawFileIO`, `ArchiveTargetBroker`, `Retention.DeleteQueue`, `SystemMetrics`. |
| `SesameDvr.DiskFlowMetrics` | Counters по потокам записи/удаления/index IO для Dashboard/history. | Ingest, retention, archive/index queues, `SystemMetricsHistory`. |
| `SesameDvr.Storage.RawFileIO` | Единый wrapper файловых операций с native/raw backend, metrics, atomic write/delete/list/stat helpers. | `HourIndexHidx`, `CameraIndexCidx`, `VolumeIndex`, `Retention`, `Archive`, `Web` static/admin paths. |
| `SesameDvr.Storage.IndexWriteBudget` | Helpers/limits для index write pressure и throttling. | `HourIndex`, `CameraIndexMaterializer`, `VolumeIndexMaterializer`, tuning. |

## Native Rust crates

| Файл/crate | Ответственность | Связи |
| --- | --- | --- |
| `native/sesame_dvr_native/src/lib.rs` | Основной Rustler NIF: FFmpeg ingest loop, direct archive fMP4 writer, NativeIoGateway, RawFileIO worker pool, MP4 export, timelapse pack/export, metrics и NIF registration. | Elixir facade `SesameDvr.Native.FFmpegIngest`; вызывает `hls_playlist`, `license_guard`, `segment_index`, `srt_router`, `webrtc_live`; взаимодействует с FFmpeg, filesystem и BEAM через Rustler terms/messages. |
| `native/sesame_dvr_native/src/hls_playlist.rs` | Native builder HLS playlists из Elixir entry terms: target duration, media sequence, `EXT-X-MAP`, byteranges, discontinuities, VOD/EVENT/LIVE modes. | `DVR.PlaylistBuilder` через `Native.FFmpegIngest`; license gate через `license_guard`. |
| `native/sesame_dvr_native/src/segment_index.rs` | Native segment-index helpers: scan hour dirs, parse segment paths, compact resource state, ranges/durations, MP4 top-level box helpers. | Elixir facade `SesameDvr.Native.SegmentIndex`; используется `DVR.RangeBuilder`, `DVR.StorageLayout`, `DVR.Timestamps`, `SegmentIndex`. |
| `native/sesame_dvr_native/src/license_guard.rs` | Native license/anchor state, feature gates, limits, anchor loading/handshake, protected runtime policy для native функций. | `lib.rs`, `hls_playlist`, `segment_index`, `webrtc_live`; Elixir license state через `Native.FFmpegIngest`/`LicenseGuard`. |
| `native/sesame_dvr_native/src/srt_router.rs` | Native SRT listener/router: принимает SRT stream id, маршрутизирует payload в локальный TCP endpoint, ведёт active/stats и посылает события в BEAM. | Elixir `Ingest.SrtRouter`, `PushSessionRegistry`; использует `srt-tokio` и Tokio runtime. |
| `native/sesame_dvr_native/src/webrtc_live.rs` | Native WHEP/WebRTC runtime: peer connections, SDP answer, RTP samples, startup keyframe cache, H.264/H.265/G.711 track handling, session registry/stats. | `Web.WhepController`, `WebRTCSessionStore`, native ingest sample broadcaster в `lib.rs`, license sample plan из `license_guard`. |
| `native/sesame_dvr_native/build.rs` | Build script основного NIF crate. | Cargo/build pipeline, release artifact packaging. |
| `native/license_anchor/src/lib.rs` | Protected license anchor dynamic library: ABI metadata, challenge-response HMAC, capabilities/init JSON, anchor-backed segment-index duration helpers. | Загружается `license_guard` через `libloading`; используется protected builds/license policy. |
| `native/license_anchor/build.rs` | Build script license anchor: генерирует obfuscated anchor secret/source на этапе сборки. | Cargo/build pipeline, protected release artifacts. |

## DVR playback и segment index

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.DVR.SegmentIndex` | In-memory индекс сегментов камеры: live/archive ranges, playlists, hot head, reconciliation paths. | `ArchiveIndexQueue`, `FileContract`, `Playlist*`, `RangeBuilder`, `StorageLayout`, `Camera.Manager`, web controllers. |
| `SesameDvr.DVR.SegmentIndexShard` | Sharded backend для множества camera segment indexes в одном/нескольких process shards. | `SegmentIndex`, `SegmentIndexStateStore`, `Camera.Manager`. |
| `SesameDvr.DVR.SegmentIndexStateStore` | ETS-backed state store для sharded segment index. | `SegmentIndexShard`, diagnostics/status. |
| `SesameDvr.DVR.SegmentIndexDiagnostics` | Сбор diagnostic snapshot по segment index processes/shards. | `SegmentIndex`, `Config.Store`, `SystemController`. |
| `SesameDvr.DVR.RangeBuilder` | Сборка/merge ranges из segment entries для status/timeline. | `Native.SegmentIndex`, `FallbackJournal`, `SegmentIndex`. |
| `SesameDvr.DVR.PlaylistEntries` | Преобразует segment entries в HLS playlist entries с map/byterange/discontinuity metadata. | `MP4SegmentInfo`, `RangeBuilder`, `StorageLayout`, `ArchiveStorage`. |
| `SesameDvr.DVR.PlaylistBuilder` | Рендер HLS playlist text для live/archive/timelapse/event modes. | `PlaylistEntries`, `Native.FFmpegIngest`, `Version`, `FallbackJournal`. |
| `SesameDvr.DVR.MP4SegmentInfo` | Читает и кеширует MP4/fMP4 box ranges/timeline для segment files. | `RawFileIO`, `PlaylistEntries`, `ArchiveController`, `Timelapse.Generator`. |
| `SesameDvr.DVR.FMP4TimelineRewriter` | Переписывает fMP4 timeline для event/motion archive proxy. | `ArchiveController`, `MultiBitrateLiveController`. |
| `SesameDvr.DVR.StorageLayout` | Нормализует пути/URL relative path для segments по default/multivolume layout. | `ArchiveStorage`, `PlaylistEntries`, `Retention`, `Failover`, `Web.Router`. |
| `SesameDvr.DVR.Timestamps` | Парсинг/форматирование timestamps/hour keys/ranges. | `PlaylistEntries`, `ArchiveController`, `PreviewController`, `Retention`, native helpers. |

## Ingest archive pipeline

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Ingest.ArchiveTargetBroker` | Выдаёт native ingest-у target path/volume для следующего сегмента, учитывает storage policy и active writes. | `ArchiveTargetPlan`, `VolumeManager`, `VolumeWriteState`, `ActiveWrites`, `ArchiveIndexQueue`, `DiskIoScheduler`. |
| `SesameDvr.Ingest.ArchiveTargetPlan` | Чистая логика выбора volume по storage write policy. | `Config.Storage`, `VolumeStatus`, `ArchiveTargetBroker`. |
| `SesameDvr.Ingest.ArchiveCommitQueue` | Очередь commit/rename/finalization событий archive segment после native writer. | `ArchiveTargetBroker`, `ArchiveIndexQueue`, `FileContract`, `DiskFlowMetrics`. |
| `SesameDvr.Ingest.ArchiveIndexQueue` | Батчит регистрацию новых archive segments в HourIndex и SegmentIndex. | `FileContract`, `HourIndex`, `HourIndexCache`, `SegmentIndex`, `ArchiveCatalogQueue`. |
| `SesameDvr.Ingest.ArchiveCatalogQueue` | Батчит handoff HourIndex summaries/deltas дальше в CameraIndex materialization path. | `HourIndexCache`, `CameraIndexMaterializer`, `SystemMetrics`. |
| `SesameDvr.Ingest.ArchiveCacheDropQueue` | Асинхронно сбрасывает/освобождает page cache или temporary cache после archive writes. | `Native.FFmpegIngest`, `DiskIoScheduler`, archive write path. |
| `SesameDvr.Ingest.FileContract` | Контракт регистрации сегмента: metadata -> HourIndex/SegmentIndex/catalog update. | `HourIndex`, `HourIndexCache`, `SegmentIndex`, `CameraIndexMaterializer`, `ArchiveIndexQueue`. |
| `SesameDvr.Ingest.PushEndpoint` | Описание push ingest endpoint URL/token/transport для внешних publishers. | `Config.Camera.Push`, `EdgeAgents`, `PushIngestController`, `FFprobeStore`. |
| `SesameDvr.Ingest.PushSessionRegistry` | Runtime registry активных push sessions и publisher state. | `PushIngestController`, `EdgeAgents`, `SystemMetrics`. |
| `SesameDvr.Ingest.SrtRouter` | SRT routing/session support для push ingest. | `PushEndpoint`, `PushSessionRegistry`, native ingest/publisher path. |

## Storage indexes и materialization

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Storage.ArchiveStorage` | Абстракция archive roots/volumes, преобразование volume/camera/hour paths. | `VolumeManager`, `StorageLayout`, `ArchiveTargetBroker`, `Retention`, `Web`. |
| `SesameDvr.Storage.VolumeManager` | Runtime state storage volumes: online/writable/free space/mountpoint status. | `Config.Store`, `VolumeStatus`, `ArchiveTargetBroker`, `SystemMetrics`. |
| `SesameDvr.Storage.VolumeStatus` | Чтение mount/disk usage status и pressure flags. | `VolumeManager`, `Failover.PlacementPlanner`, `SystemMetrics`. |
| `SesameDvr.Storage.VolumeWriteState` | In-memory состояние активных записей и pending cleanup по volumes. | `ArchiveTargetBroker`, `VolumeManager`, tuning/status. |
| `SesameDvr.Storage.ActiveWrites` | Учет active archive writes по камерам/volumes. | `ArchiveTargetBroker`, `SystemMetrics`, Dashboard. |
| `SesameDvr.Storage.HourIndex` | Логическая модель hour index: merge/upsert/delete summaries/segments. | `HourIndexHidx`, `ArchiveIndexWriter`, `FileContract`, `Retention`, `Preview/Timelapse indexes`. |
| `SesameDvr.Storage.HourIndexHidx` | Основной durable формат `.hidx`: append/patch/read hour summaries и segments. | `HourIndex`, `RawFileIO`, `FileContract`, `Retention`. |
| `SesameDvr.Storage.HourIndexCache` | ETS cache полных HourIndex и latest deltas `{volume,camera,hour}` для materializers/planner. | `ArchiveIndexQueue`, `Retention.Cleaner`, `CameraIndexActualStateCache`, `CameraIndexDirtyJournal`. |
| `SesameDvr.Storage.CameraIndex` | Логическая модель CameraIndex: ranges/summaries по часам, legacy/cidx fallback. | `CameraIndexCidx`, `CameraIndexCache`, `CatalogReader`, `StatusController`, `Retention`. |
| `SesameDvr.Storage.CameraIndexCidx` | Fixed-slot durable `.cidx` format для CameraIndex patch/update/read. | `CameraIndex`, `CameraIndexCache`, `CameraIndexMaterializer`, `RawFileIO`. |
| `SesameDvr.Storage.CameraIndexCache` | Объединенный ETS cache для CameraIndex results, paths, cidx layout и volume-deltas. | `CameraIndex`, `CameraIndexCidx`, `VolumeIndexMaterializer`, `RecordingStatusCache`. |
| `SesameDvr.Storage.CameraIndexActualStateCache` | Thin facade над `HourIndexCache` camera delta queue для CameraIndex materializer. | `HourIndexCache`, `CameraIndexMaterializer`. |
| `SesameDvr.Storage.CameraIndexDurableStateCache` | Thin facade над `CameraIndexCache` volume delta queue для VolumeIndex materializer. | `CameraIndexCache`, `VolumeIndexMaterializer`. |
| `SesameDvr.Storage.CameraIndexDirtyJournal` | Durable journal dirty HourIndex/CameraIndex deltas для recovery после crash. | `HourIndexCache`, `CameraIndexMaterializer`, startup/recovery. |
| `SesameDvr.Storage.CameraIndexMaterializer` | Асинхронно применяет HourIndex deltas к `.cidx` CameraIndex. | `CameraIndexActualStateCache`, `CameraIndex`, `CameraIndexCidx`, `CameraIndexDurableStateCache`, `DiskIoScheduler`. |
| `SesameDvr.Storage.VolumeIndex` | Логическая модель VolumeIndex по camera summaries на volume. | `VolumeIndexMaterializer`, `VolumeIndexCache`, `Archive.StorageMap`, `CatalogReader`. |
| `SesameDvr.Storage.VolumeIndexCache` | ETS/cache слой для VolumeIndex reads/writes. | `VolumeIndex`, `VolumeIndexMaterializer`, `Archive.StorageMap`. |
| `SesameDvr.Storage.VolumeIndexMaterializer` | Асинхронно применяет CameraIndex deltas к VolumeIndex. | `CameraIndexDurableStateCache`, `CameraIndexCache`, `VolumeIndex`, `DiskIoScheduler`. |
| `SesameDvr.Storage.CatalogReader` | Высокоуровневое чтение storage catalog/ranges из индексов. | `HourIndex`, `CameraIndex`, `VolumeIndex`, `StatusController`, `Failover.Health`. |
| `SesameDvr.Storage.CatalogAudit` | Проверки консистентности catalog/indexes. | `CatalogReader`, `HourIndex`, `CameraIndex`, `VolumeIndex`, tests/admin diagnostics. |
| `SesameDvr.Storage.CatalogJobStore` | Состояние долгих rebuild/repair catalog jobs для UI. | `CatalogRepairQueue`, `SystemController`, admin settings UI. |
| `SesameDvr.Storage.CatalogRepairQueue` | Очередь пересборки каталогов/индексов. | `CatalogJobStore`, `HourIndex`, `CameraIndex`, `VolumeIndex`, `Config.Store`. |
| `SesameDvr.Storage.GlobalCatalog` | Legacy/global catalog compatibility layer. | `LegacyGlobalCatalogMigration`, `Migration`, old storage paths. |
| `SesameDvr.Storage.LegacyGlobalCatalogMigration` | Миграция legacy global catalog в current per-volume index hierarchy. | `GlobalCatalog`, `ArchiveStorage`, `Boot`. |
| `SesameDvr.Storage.Migration` | Offline/maintenance storage migration helpers. | `GlobalCatalog`, `HourIndex`, `CameraIndex`, `VolumeIndex`, Mix task. |
| `SesameDvr.Storage.IndexNaming` | Единые имена файлов/путей index files. | `HourIndex`, `CameraIndex`, `VolumeIndex`, migrations. |
| `SesameDvr.Storage.ArchiveIndexWriter` | Legacy/compat writer для archive index mutations. | `HourIndex`, `CameraIndex`, `Retention.IndexMutationQueue`; постепенно вытесняется materializers. |
| `SesameDvr.Storage.RecordingStatusCache` | Cache merged recording ranges per camera для `recording_status.json`. | `StatusController`, `CameraIndex`, `SegmentIndex` hot head. |
| `SesameDvr.Storage.PreviewHourIndex` | HourIndex-подобный индекс preview artifacts. | `PreviewCameraIndex`, `PreviewController`, `Previews.Generator`. |
| `SesameDvr.Storage.PreviewCameraIndex` | Camera-level индекс preview artifacts. | `PreviewHourIndex`, `PreviewIndexCache`, `PreviewController`. |
| `SesameDvr.Storage.PreviewIndexCache` | Cache preview indexes/listings. | `PreviewController`, `Previews.Scheduler`, `Previews.Generator`. |
| `SesameDvr.Storage.TimelapseHourIndex` | HourIndex-подобный индекс timelapse chunks. | `Timelapse.Generator`, `TimelapseCameraIndex`, `Retention`. |
| `SesameDvr.Storage.TimelapseCameraIndex` | Camera-level индекс timelapse chunks/ranges. | `Timelapse.Generator`, `TimelapseSegmentsCache`, `StatusController`. |
| `SesameDvr.Storage.TimelapseSegmentsCache` | Cache timelapse segment lists/ranges для timeline/status. | `StatusController`, `Timelapse.ManifestStore`, `TimelapseCameraIndex`. |

## Retention и cleanup

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Retention.Scheduler` | Периодический planner retention cycle, pause/resume/drain для updates, runtime timing. | `Cleaner`, `DeleteQueue`, `Config.Store`, `SystemMetrics`, `Archive.Orphans`. |
| `SesameDvr.Retention.Cleaner` | Вычисляет expired archive/preview/timelapse candidates и ставит физическое удаление. | `HourIndexCache`, `CatalogReader`, `DeleteQueue`, `IndexMutationQueue`, `Config.Store`. |
| `SesameDvr.Retention.DeleteQueue` | Durable/worker очередь физического удаления файлов/директорий через controlled IO. | `Cleaner`, `DiskIoScheduler`, `RawFileIO`, `IndexMutationQueue`, `SystemMetrics`. |
| `SesameDvr.Retention.IndexMutationQueue` | Очередь index feedback/tombstones от retention/delete paths. | `DeleteQueue`, `HourIndex`, `ArchiveIndexWriter`, `CameraIndexMaterializer`. |
| `SesameDvr.Retention.CatalogWarmup` | Startup warmup catalog/hour cache перед массовым запуском потоков. | `HourIndexCache`, `CatalogReader`, `Config.Store`, `Application`. |
| `SesameDvr.Retention.StartupCleanup` | Startup cleanup временных/benchmark/export artifacts. | `TmpCleanup`, `DeleteQueue`, `RawFileIO`. |
| `SesameDvr.Retention.StartupExpiredHourScan` | Startup scan уже просроченных hours для быстрой постановки cleanup. | `Config.Store`, `ArchiveStorage`, `HourIndex`, `DeleteQueue`. |
| `SesameDvr.Retention.TmpCleanup` | Очистка временных файлов `/tmp`/`dvr_root/tmp`, export artifacts и stale staging. | `StartupCleanup`, `RawFileIO`, `DeleteQueue`. |
| `SesameDvr.Retention.TombstoneCleanup` | Очистка старых tombstone/index mutation следов. | `IndexMutationQueue`, storage index paths. |
| `SesameDvr.Retention.Diagnostics` | Сбор детальной retention/delete/index диагностики для Dashboard. | `Cleaner`, `Scheduler`, `DeleteQueue`, `IndexMutationQueue`, caches. |

## Archive tools

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Archive.Export` | MP4 export/download архива через native FFmpeg remux. | `Native.FFmpegIngest`, `InternalPlaybackToken`, `Config.Store`, `EventLogStore`. |
| `SesameDvr.Archive.Orphans` | Поиск и удаление orphan archive dirs/cameras через согласованный retention/delete path. | `Config.Store`, `ArchiveStorage`, `Retention.Scheduler`, `DeleteQueue`, `RawFileIO`. |
| `SesameDvr.Archive.StorageMap` | Строит карту storage volumes/cameras/index coverage для admin UI. | `VolumeIndex`, `CameraIndex`, `Config.Store`, `ArchiveTaskSupervisor`. |

## Preview и timelapse

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Previews.Scheduler` | Планирует генерацию preview JPEG/MP4 по камерам. | `Previews.Generator`, `Config.Store`, `PreviewTaskSupervisor`. |
| `SesameDvr.Previews.Generator` | Генерирует preview artifacts из архива/static sources. | `Native.FFmpegIngest`, `SegmentIndex`, `PreviewIndexCache`, `RawFileIO`. |
| `SesameDvr.Timelapse.Generator` | Запись raw frames, сборка timelapse chunks, rebuild/repair/export timelapse. | `Native.FFmpegIngest`, `Timelapse.Metrics`, `TranscodeLimiter`, `ManifestStore`, storage timelapse indexes. |
| `SesameDvr.Timelapse.ManifestStore` | Материализует/читает timelapse HLS manifest. | `Timelapse.Generator`, `PlaylistBuilder`, `RawFileIO`, `ArchiveStorage`. |
| `SesameDvr.Timelapse.Cache` | In-memory cache состояния timelapse workflow. | `Timelapse.Generator`, Dashboard/status. |
| `SesameDvr.Timelapse.Metrics` | ETS counters workflow timelapse: attempts, chunks, errors, timings. | `Timelapse.Generator`, `SystemMetrics`, Dashboard. |
| `SesameDvr.Timelapse.TranscodeLimiter` | Ограничивает параллельность timelapse transcode/pack jobs. | `Timelapse.Generator`, runtime tuning/status. |

## ONVIF и события движения

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Onvif` | Высокоуровневый API ONVIF discovery/status/events. | `Onvif.Events`, `RuntimeProxy`, `Config.Store`, `OnvifController`. |
| `SesameDvr.Onvif.Boot` | Startup ONVIF event subscribers по конфигу. | `Config.Store`, `EventSubscriber`, `OnvifEventDynamicSupervisor`. |
| `SesameDvr.Onvif.Events` | ONVIF event parsing/pull message handling. | `EventSubscriber`, `EventStore`, `MotionEventRangeStore`. |
| `SesameDvr.Onvif.EventSubscriber` | Runtime process подписки/pull events для одного устройства. | `Events`, `EventStore`, `MotionEventRangeStore`, `Config.OnvifDevice`. |
| `SesameDvr.Onvif.EventStore` | Bounded storage последних ONVIF events. | `EventSubscriber`, `LogController`, `SystemController`. |
| `SesameDvr.Onvif.MotionEventRangeStore` | Хранит motion=true ranges для event-archive playback. | `EventSubscriber`, `ArchiveController`, `StatusController`. |
| `SesameDvr.Onvif.MotionTimelineCache` | Cache motion timeline/ranges для UI/status. | `StatusController`, `ArchiveController`. |
| `SesameDvr.Onvif.RuntimeProxy` | Proxy/adapter ONVIF runtime API в отдельной role/process. | `OnvifRuntimeRouter`, `LogController`, `SystemController`. |

## Web, API и player

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Web.Router` | Основной HTTP router: admin, management API, playback, WHEP, static/player routes. | Все `Web.*Controller`, `StorageLayout`, auth plugs/helpers. |
| `SesameDvr.Web.ControllerHelpers` | Общие helpers для JSON errors, auth, send_file/static, config lookup. | Все controllers, `LicenseGuard`, `Native.FFmpegIngest`. |
| `SesameDvr.Web.ManagementAuth` | Проверка management token/admin auth для API. | `ManagementToken`, `AdminPassword`, `Config.Store`, controllers. |
| `SesameDvr.Web.ManagementToken` | Hash/generate/verify management tokens. | `Config.Store`, `ManagementAuth`, `InternalPlaybackToken`, `ConfigController`. |
| `SesameDvr.Web.AdminPassword` | Hash/verify admin UI password. | `Config.Store`, `AdminAuthController`, `ManagementAuth`. |
| `SesameDvr.Web.AdminAuthController` | Login/logout/session для admin UI. | `AdminPassword`, `ManagementAuth`, `ControllerHelpers`. |
| `SesameDvr.Web.AdminController` | Отдаёт admin UI assets/bootstrap. | `HotPatch`, `RawFileIO`, static assets. |
| `SesameDvr.Web.DashboardController` | Отдаёт Dashboard UI assets. | `HotPatch`, `RawFileIO`. |
| `SesameDvr.Web.ConfigController` | Management API для чтения/изменения config/runtime/startup settings. | `Config.Store`, `Config.Writer`, `RuntimeTuning`, `ManagementToken`, `EventLogStore`. |
| `SesameDvr.Web.SystemController` | Management/system status, metrics, debug snapshots, update/hot patch endpoints. | `SystemMetrics`, `SystemMetricsHistory`, `BeamProfiler`, `TraceRegistry`, `HotPatch`, `Retention`, `Storage`, `IngestProfiler`. |
| `SesameDvr.Web.StreamController` | CRUD/API управления streams. | `Streams`, `ControllerHelpers`. |
| `SesameDvr.Web.FlussonicStreamController` | Flussonic-compatible stream API layer. | `Streams`, `Config.RetentionDuration`, `Config.Store`. |
| `SesameDvr.Web.PlayerController` | Отдаёт standalone/embed player pages и player bootstrap data. | `PlaybackAuth`, `RuntimeState`, `FFprobeStore`, `Timelapse.Generator`, `RawFileIO`. |
| `SesameDvr.Web.LiveController` | HLS live playlist/segments для камеры. | `SegmentIndex`, `PlaylistBuilder`, `PlaylistEntries`, `HLSSessionStore`, `PlaybackAuth`. |
| `SesameDvr.Web.ArchiveController` | HLS archive/event/motion playlists, segment proxy, MP4 export. | `SegmentIndex`, `PlaylistBuilder`, `Archive.Export`, `MotionEventRangeStore`, `FMP4TimelineRewriter`. |
| `SesameDvr.Web.PreviewController` | Preview JPEG/MP4 endpoints. | `PreviewIndexCache`, `PreviewCameraIndex`, `SegmentIndex`, `Previews.Generator`, `PlaybackAuth`. |
| `SesameDvr.Web.StatusController` | `recording_status.json`, `timeline_ranges.json`, timelapse/event status. | `RecordingStatusCache`, `SegmentIndex`, `CatalogReader`, `Onvif`, timelapse indexes. |
| `SesameDvr.Web.MetricsController` | Prometheus/metrics endpoints. | `SystemMetrics`, `DiskFlowMetrics`, `Native.FFmpegIngest`, auth helpers. |
| `SesameDvr.Web.LogController` | Event logs/ONVIF logs API. | `EventLogStore`, `Onvif.RuntimeProxy`. |
| `SesameDvr.Web.I18nController` | Отдаёт UI translations/static i18n bundles. | `Config.Store`, `RawFileIO`, `HotPatch`. |
| `SesameDvr.Web.WhepController` | WHEP POST/PATCH/DELETE для WebRTC playback. | `Native.FFmpegIngest`, `PlaybackAuth`, `PlaybackClientLimit`, `WebRTCSessionStore`, `FFprobeStore`. |
| `SesameDvr.Web.SessionController` | Playback session lifecycle API для HLS/WebRTC accounting. | `HLSSessionStore`, `WebRTCSessionStore`, `PlaybackClientLimit`, `Native.FFmpegIngest`. |
| `SesameDvr.Web.StaticLiveController` | Static/live native WebRTC helper endpoints. | `Native.FFmpegIngest`, `PlaybackClientLimit`, `HLSLiveRewriteStore`. |
| `SesameDvr.Web.MultiBitrateLiveController` | Live playback для multi-bitrate streams. | `Config.MultiBitrateStream`, `HLSMasterPlaylist`, `Storage.ArchiveStorage`, `FMP4TimelineRewriter`. |
| `SesameDvr.Web.MultiBitratePlaylistBuilder` | HLS playlists/master playlists для multi-bitrate variants. | `SegmentIndex`, `PlaylistBuilder`, `PlaylistEntries`, `HLSMasterPlaylist`. |
| `SesameDvr.Web.HLSMasterPlaylist` | Генерация master playlist по variants/probe metadata. | `FFprobeStore`, `SegmentIndex`, `RawFileIO`. |
| `SesameDvr.Web.HLSSessionStore` | Runtime accounting HLS клиентов. | `PlaybackClientIdentity`, `PlaybackClientLimit`, `Failover.StreamPolicy`. |
| `SesameDvr.Web.HLSLiveRewriteStore` | State/cache для live HLS URL rewrite/session rewrite. | `LiveController`, `StaticLiveController`, router. |
| `SesameDvr.Web.WebRTCSessionStore` | Runtime accounting WebRTC/WHEP клиентов. | `WhepController`, `PlaybackClientLimit`, `PlaybackClientIdentity`. |
| `SesameDvr.Web.PlaybackAuth` | Проверка доступа к playback endpoints: camera auth, management/internal token. | `Config.Store`, `ManagementAuth`, `InternalPlaybackToken`, `PlaybackAuthCache`. |
| `SesameDvr.Web.PlaybackAuthCache` | Cache результатов playback auth checks. | `PlaybackAuth`, controllers. |
| `SesameDvr.Web.InternalPlaybackToken` | Генерация/проверка внутренних signed playback URLs. | `ManagementAuth`, `Archive.Export`, `PlaybackAuth`. |
| `SesameDvr.Web.PlaybackClientIdentity` | Выделяет client identity из conn/headers/IP. | `HLSSessionStore`, `WebRTCSessionStore`, `PlaybackClientLimit`. |
| `SesameDvr.Web.PlaybackClientLimit` | Ограничивает число playback клиентов по license/config/failover policy. | `LicenseGuard`, `HLSSessionStore`, `WebRTCSessionStore`, `Native.FFmpegIngest`. |
| `SesameDvr.Web.PlaybackWarningThrottle` | Throttle warning/log messages от player/playback paths. | `PlayerController`, playback controllers. |
| `SesameDvr.Web.PushIngestController` | HTTP endpoint management для push ingest sessions. | `PushSessionRegistry`, `ControllerHelpers`. |
| `SesameDvr.Web.AgentController` | API edge agents: auth, sync, camera publish, logs. | `EdgeAgents`, `AuthRateLimiter`, `AgentSocket`. |
| `SesameDvr.Web.AgentSocket` | Long-lived agent socket/streaming communication. | `EdgeAgents.Registry`, `EdgeAgents`. |
| `SesameDvr.Web.OnvifController` | Management API ONVIF devices/events. | `Onvif`, `Config.Store`, `ControllerHelpers`. |
| `SesameDvr.Web.OnvifRuntimeRouter` | Мини-router для ONVIF-only runtime role. | `OnvifController`, `LogController`, `SystemController`, `ManagementAuth`. |
| `SesameDvr.Web.FailoverController` | Management API failover/repair/placement/backup cleanup. | `Failover.*`, `FFmpegLogStore`, `SegmentIndex`. |

## Streams API и bulk jobs

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Streams` | Высокоуровневый API управления streams: add/update/delete/start/stop/bulk, validation. | `Config.Store/Writer`, `Camera.Manager`, `RuntimeState`, `FFprobe`, `ArchiveStorage`, `DiskFlowMetrics`, `Streams.BulkJobStore`. |
| `SesameDvr.Streams.BulkJobStore` | In-memory state bulk operations по потокам. | `Streams`, `StreamController`, admin UI. |
| `SesameDvr.StreamBitrateHistory` | History bitrate/write metrics per stream. | `SystemMetricsHistory`, Dashboard/API. |

## Edge agents

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.EdgeAgents` | Основная бизнес-логика edge-agent registration/sync/publish camera updates. | `Config.Store`, `Camera.Manager`, `RuntimeState`, `PushEndpoint`, `PublishTokens`, `Registry`. |
| `SesameDvr.EdgeAgents.Registry` | Runtime registry connected agents, statuses, logs. | `AgentController`, `AgentSocket`, `EdgeAgents.Redaction`. |
| `SesameDvr.EdgeAgents.PublishTokens` | Генерация/проверка push tokens для agent-published cameras. | `Config.Camera`, `ManagementToken`, `EdgeAgents`. |
| `SesameDvr.EdgeAgents.AuthRateLimiter` | Rate limit agent auth attempts. | `AgentController`. |
| `SesameDvr.EdgeAgents.Redaction` | Маскирование чувствительных agent payload/log fields. | `Registry`, `EdgeAgents`. |

## Failover/backup/repair

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.Failover.Feature` | License/config gate failover features. | `LicenseGuard`, failover workers/controllers. |
| `SesameDvr.Failover.Auth` | Проверка failover API auth между peers. | `ManagementToken`, `Config.Store`, failover controllers/repair. |
| `SesameDvr.Failover.PeerUrl` | Нормализация URL peer DVR. | `BackupTrigger`, `Repair`, `Health`. |
| `SesameDvr.Failover.StreamPolicy` | Правила active/passive stream playback/runtime policy. | `HLSSessionStore`, `WebRTCSessionStore`, `PlaybackClientLimit`. |
| `SesameDvr.Failover.Health` | Сравнивает состояние локального и peer архива/runtime. | `RuntimeState`, `SegmentIndex`, `CatalogReader`, `VolumeManager`, `PeerUrl`. |
| `SesameDvr.Failover.EventStore` | Durable/in-memory log failover events. | `BackupTrigger`, `Repair`, `BackupCleanup`, `RawFileIO`. |
| `SesameDvr.Failover.Log` | Пишет failover события в per-camera/system logs. | `FFmpegLogStore`, `EventLogStore`. |
| `SesameDvr.Failover.BackupTrigger` | Автоматически включает/выключает backup stream при failover conditions. | `Camera.Manager`, `RuntimeState`, `EventStore`, `PeerUrl`, `Feature`. |
| `SesameDvr.Failover.BackupCleanup` | Удаляет устаревший backup archive по policy. | `SegmentIndex`, `Retention.IndexMutationQueue`, `DVR.StorageLayout`, `EventStore`. |
| `SesameDvr.Failover.BackupCleanupWorker` | Periodic worker для `BackupCleanup`. | `Config.Store`, `BackupCleanup`, `Feature`. |
| `SesameDvr.Failover.Repair` | Копирует/восстанавливает недостающие archive ranges с peer. | `SegmentIndex`, `ArchiveTargetBroker`, `ArchiveStorage`, `EventStore`, `PeerUrl`. |
| `SesameDvr.Failover.RepairWorker` | Periodic worker для `Repair`. | `RuntimeState`, `DiskFlowMetrics`, `Repair`, `Feature`. |
| `SesameDvr.Failover.PlacementPlanner` | Планирует размещение streams по узлам/volumes при failover. | `FFprobeStore`, `RuntimeState`, `VolumeStatus`, `Streams`, `SystemMetrics`. |

## License, update, hot patch

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.License` | License payload parsing/signature/limits. | `CanonicalJSON`, `HostFingerprint`, `LicenseGuard`, Mix task. |
| `SesameDvr.HostFingerprint` | Генерация fingerprint host machine. | `License`, Mix task, installer/support tooling. |
| `SesameDvr.LicenseGuard` | Runtime license state, checks, protected feature gates. | `Application`, `Camera.Manager`, `PlaybackClientLimit`, `Timelapse`, `UpdateChecker`. |
| `SesameDvr.LicenseLease` | Lease/check-in состояние license. | `LicenseRenewal`, `LicenseGuard`. |
| `SesameDvr.LicenseRenewal` | Обновление/renew license lease. | `LicenseLease`, `LicenseGuard`, installer/runtime. |
| `SesameDvr.LicenseTelemetry` | Telemetry по license/runtime для server-side license checks. | `LicenseGuard`, tests/support. |
| `SesameDvr.LicenseBlockedRuntime` | Fail-closed runtime behavior при license block. | `LicenseGuard`, `Camera.Manager`, Web/API. |
| `SesameDvr.HotPatch` | BEAM hot patch manifest/apply/replay journal. | `Application`, `UpdateChecker`, `UpdateLauncher`, `SystemController`, admin UI. |
| `SesameDvr.UpdateChecker` | Проверяет доступные release/hot-patch updates. | `HotPatch`, `Version`, `LicenseGuard`. |
| `SesameDvr.UpdateLauncher` | Запуск installer/update launcher и support tools из runtime/API. | `UpdateChecker`, `HotPatch`, `RawFileIO`, `SystemController`. |
| `SesameDvr.Version` | Читает build/version metadata. | `SystemController`, `MetricsController`, `PlaylistBuilder`, `UpdateChecker`. |

## Метрики, profiling, debug

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `SesameDvr.SystemMetrics` | Снимает текущий системный snapshot для Dashboard/API. | `Config.Store`, `RuntimeState`, `DiskIoScheduler`, `DiskFlowMetrics`, `Storage`, `Retention`, `Native`, `TraceRegistry`. |
| `SesameDvr.SystemMetricsHistory` | Периодически пишет time-series history для графиков. | `SystemMetrics`, `IngestProfiler`, `RawFileIO`, materializers. |
| `SesameDvr.BeamProfiler` | Классификация BEAM reductions/process CPU по подсистемам. | `SystemController`, Dashboard debug snapshot, runtime modules naming. |
| `SesameDvr.Profiling` | Lightweight profiling helpers around expensive paths. | `PlaylistBuilder`, `ArchiveController`, `PreviewController`, `Timelapse`. |
| `SesameDvr.ReconciliationProfiler` | Метрики reconciliation/segment index refresh paths. | `SegmentIndex`, `SystemMetrics`, Dashboard. |
| `SesameDvr.Debug.TraceRegistry` | Debug trace capture registry с ручным capture/snapshot. | `SystemController`, `RuntimeEnv`, materializers/diagnostic paths. |

## Mix tasks

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| `Mix.Tasks.SesameDvr.Config` | CLI миграция/валидация config JSON. | `Config.Migrator`. |
| `Mix.Tasks.SesameDvr.License` | CLI генерация fingerprint, подпись и проверка license. | `HostFingerprint`, `License`. |
| `Mix.Tasks.SesameDvr.Storage` | CLI audit/rebuild/migration storage catalogs. | `Config.Loader`, `Storage.Migration`. |
| `Mix.Tasks.SesameDvr.Streams` | CLI управление streams через HTTP API running DVR. | `Config.RetentionDuration`, management API. |
