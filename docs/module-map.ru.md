# Карта модулей SesameDVR

Документ описывает модули из `lib/` на уровне ответственности и основных
связей. Test-модули не перечислены. Список не заменяет
[elixir-architecture.ru.md](./elixir-architecture.ru.md), а дополняет его как
справочник по namespace-ам.

В колонке "Связи" указаны главные runtime-соседи модуля, а не полный список
всех `alias`/вызовов.

## Актуальность

- Карта и ссылки на module docs актуализированы для source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- В каждом файле `docs/modules/*.md` указан свой source commit, восстановленный по source path и function anchors.
- Единые filesystem birth/mtime этих файлов не используются как источник истины: они были перезаписаны финальной нормализацией перед docs-коммитом.

## Общий runtime

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr`](./modules/sesame_dvr.md) | Центральные helpers для чтения app env, runtime flags, портов, debug/tuning-флагов и версии. | `Config.Store`, `Version`, все подсистемы через `SesameDvr.*?` helpers. |
| [`SesameDvr.Application`](./modules/sesame_dvr_application.md) | Старт supervision tree, разделение ролей `:dvr`, `:onvif`, `:all`, запуск web, очередей, кэшей, materializers и runtime workers. | `License`, `Config.Store`, `Camera.*`, `Ingest.*`, `Storage.*`, `Retention.*`, `Web.Router`, `Onvif.*`. |
| [`SesameDvr.Boot`](./modules/sesame_dvr_boot.md) | Первичная подготовка DVR runtime: загрузка конфигурации, создание директорий, старт segment indexes и начальные storage migration/warmup шаги. | `Config.Store`, `Camera.Manager`, `Storage.ArchiveStorage`, `Storage.LegacyGlobalCatalogMigration`, `Retention.StartupExpiredHourScan`. |
| [`SesameDvr.EventLogStore`](./modules/sesame_dvr_event_log_store.md) | In-memory системный event log для admin UI/API с ограничением размера. | Пишут `Camera.Manager`, `FFmpegRunner`, `Retention`, `Failover`, `Web.*`; читают `LogController`, `SystemController`. |
| [`SesameDvr.FallbackJournal`](./modules/sesame_dvr_fallback_journal.md) | Лёгкий журнал fallback/diagnostic событий, когда быстрый/native путь недоступен или требуется отладочная фиксация. | `DVR.*`, `StorageLayout`, playlist/range builders. |
| [`SesameDvr.LogRedactor`](./modules/sesame_dvr_log_redactor.md) | Маскирует URL credentials и чувствительные строки перед логированием. | `FFmpegRunner`, edge/failover/logging paths. |
| [`SesameDvr.Names`](./modules/sesame_dvr_names.md) | Нормализация runtime/supervisor/process names и ключей для камер. | `Camera.Supervisor`, `FFmpegRunner`, registry-based paths. |
| [`SesameDvr.CanonicalJSON`](./modules/sesame_dvr_canonical_json.md) | Каноническая JSON-сериализация для подписи/сравнения конфигов и license payload. | `License`, config writer/loader tests, signing/verification paths. |
| [`SesameDvr.RuntimeEnv`](./modules/sesame_dvr_runtime_env.md) | Тонкая оболочка над runtime app env/state для debug/tuning флагов. | `RuntimeTuning`, `TraceRegistry`, caches, retention/materializer settings. |
| [`SesameDvr.RuntimeTuning`](./modules/sesame_dvr_runtime_tuning.md) | Описание, чтение и применение runtime tuning-настроек, доступных через UI/API. | `Config.Store`, `RuntimeEnv`, `SystemController`, `ConfigController`, storage/retention/ingest settings. |

## Конфигурация

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Config`](./modules/sesame_dvr_config.md) | Главный struct конфигурации DVR и helpers для stream names, roots, camera lookup, storage defaults. | `Config.Loader`, `Config.Writer`, `Config.Store`, почти все runtime подсистемы. |
| [`SesameDvr.Config.Camera`](./modules/sesame_dvr_config_camera.md) | Struct одной камеры: source, archive/live flags, retention, timelapse, auth, failover и ingest settings. | `Camera.*`, `Streams`, `Ingest.*`, `Retention`, `Web.*`. |
| [`SesameDvr.Config.Camera.Failover`](./modules/sesame_dvr_config_camera_failover.md) | Struct настроек failover/backup/repair для камеры. | `Failover.*`, `Streams`, `Config.Loader/Writer`. |
| [`SesameDvr.Config.Camera.Push`](./modules/sesame_dvr_config_camera_push.md) | Struct external/agent push ingest настроек. | `Ingest.PushEndpoint`, `PushSessionRegistry`, `EdgeAgents`, `Config.Loader/Writer`. |
| [`SesameDvr.Config.Agent`](./modules/sesame_dvr_config_agent.md) | Struct edge-agent entity. | `EdgeAgents`, `AgentController`, `AgentSocket`, `Config.Loader/Writer`. |
| [`SesameDvr.Config.AgentCamera`](./modules/sesame_dvr_config_agent_camera.md) | Struct камеры, опубликованной edge-agent-ом. | `EdgeAgents`, `Streams`, `Config.Loader/Writer`. |
| [`SesameDvr.Config.MultiBitrateStream`](./modules/sesame_dvr_config_multi_bitrate_stream.md) | Struct multi-bitrate virtual stream. | `Web.MultiBitrate*`, `Config.Loader/Writer`. |
| [`SesameDvr.Config.MultiBitrateStream.Variant`](./modules/sesame_dvr_config_multi_bitrate_stream_variant.md) | Struct одной variant-камеры в multi-bitrate stream. | `MultiBitrateLiveController`, `MultiBitratePlaylistBuilder`. |
| [`SesameDvr.Config.OnvifDevice`](./modules/sesame_dvr_config_onvif_device.md) | Struct ONVIF устройства и его event/capability state. | `Onvif.*`, `OnvifController`, `Config.Loader/Writer`. |
| [`SesameDvr.Config.Storage`](./modules/sesame_dvr_config_storage.md) | Struct storage topology: single/multi volume и write policy. | `VolumeManager`, `ArchiveStorage`, `ArchiveTargetBroker`, retention/storage UI. |
| [`SesameDvr.Config.Storage.Volume`](./modules/sesame_dvr_config_storage_volume.md) | Struct volume: id, root, weight, writable flags, usage thresholds. | `VolumeManager`, `VolumeStatus`, `ArchiveStorage`, `DiskIoScheduler`. |
| [`SesameDvr.Config.Storage.WritePolicy`](./modules/sesame_dvr_config_storage_write_policy.md) | Struct политики выбора volume для записи. | `ArchiveTargetPlan`, `ArchiveTargetBroker`, `ArchiveStorage`. |
| [`SesameDvr.Config.Loader`](./modules/sesame_dvr_config_loader.md) | Парсит JSON/config map в structs, нормализует legacy поля и defaults. | `Config.*`, `Config.RetentionDuration`, `Config.Store`. |
| [`SesameDvr.Config.Writer`](./modules/sesame_dvr_config_writer.md) | Сериализует structs обратно в persistable config JSON. | `Config.*`, `Config.Store`, `ConfigController`. |
| [`SesameDvr.Config.Migrator`](./modules/sesame_dvr_config_migrator.md) | Offline/runtime migration config JSON между версиями schema. | `Config.Loader`, `Config.Writer`, Mix task `sesame_dvr.config`. |
| [`SesameDvr.Config.RetentionDuration`](./modules/sesame_dvr_config_retention_duration.md) | Парсинг и форматирование retention duration values. | `Config.Loader/Writer`, `Streams`, `Retention`, Failover cleanup. |
| [`SesameDvr.Config.Store`](./modules/sesame_dvr_config_store.md) | GenServer-источник текущей конфигурации, atomic persist/update и derived helpers. | `Config.Loader/Writer`, `Streams`, `Camera.RuntimeReconciler`, `Web.ConfigController`, почти все readers. |

## Камеры и ingest lifecycle

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Camera.Manager`](./modules/sesame_dvr_camera_manager.md) | Start/stop/restart runtime камеры, supervisor lifecycle, segment index lifecycle, license/runtime checks. | `Camera.Supervisor`, `FFmpegRunner`, `RuntimeState`, `DVR.SegmentIndex`, `LicenseGuard`, `Config.Store`. |
| [`SesameDvr.Camera.Supervisor`](./modules/sesame_dvr_camera_supervisor.md) | Per-camera supervisor, запускающий runner. | `Camera.FFmpegRunner`, `Config.Camera`, `Names`. |
| [`SesameDvr.Camera.FFmpegRunner`](./modules/sesame_dvr_camera_ffmpeg_runner.md) | Управляет жизненным циклом ingest producer: старт, restart backoff, runtime status, producer events/logs. | `Ingest.Producer`, `FFmpegNifProducer`, `FFmpegStartGate`, `RuntimeState`, `FFmpegLogStore`, `EventLogStore`, `DiskFlowMetrics`. |
| [`SesameDvr.Camera.FFmpegStartGate`](./modules/sesame_dvr_camera_ffmpeg_start_gate.md) | Ограничивает волну одновременных стартов ingest producer-ов. | `FFmpegRunner`, runtime tuning/startup waves. |
| [`SesameDvr.Camera.FFmpegLogStore`](./modules/sesame_dvr_camera_ffmpeg_log_store.md) | Per-camera bounded log FFmpeg/producer событий и warning summary cache. | `FFmpegRunner`, `FFprobe`, `Streams`, `PlayerController`, `Failover.Log`. |
| [`SesameDvr.Camera.FFprobe`](./modules/sesame_dvr_camera_ffprobe.md) | Асинхронная диагностика источника камеры и media metadata. | `Config.Store`, `FFprobeStore`, `FFmpegLogStore`, `EventLogStore`. |
| [`SesameDvr.Camera.FFprobeStore`](./modules/sesame_dvr_camera_ffprobe_store.md) | ETS/GenServer cache результатов probe и push endpoint metadata. | `FFprobe`, `RuntimeReconciler`, `Streams`, `Web.*`, `Failover.PlacementPlanner`. |
| [`SesameDvr.Camera.RuntimeState`](./modules/sesame_dvr_camera_runtime_state.md) | In-memory runtime status камер: running/archiveWriting/errors/metadata. | `Camera.Manager`, `FFmpegRunner`, `RuntimeReconciler`, `Streams`, `SystemMetrics`. |
| [`SesameDvr.Camera.RuntimeReconciler`](./modules/sesame_dvr_camera_runtime_reconciler.md) | Периодически приводит runtime процессов камер к config/runtime desired state. | `Config.Store`, `Camera.Manager`, `RuntimeState`, `FFprobeStore`, `LicenseGuard`, `DVR.SegmentIndex`. |
| [`SesameDvr.Camera.AsyncStopper`](./modules/sesame_dvr_camera_async_stopper.md) | Асинхронно останавливает пачки камер при update, bulk stop, maintenance. | `Camera.Manager`, `RuntimeState`, `RuntimeEnv`, `BulkTaskSupervisor`. |
| [`SesameDvr.Ingest.Producer`](./modules/sesame_dvr_ingest_producer.md) | Behaviour/adapter для ingest producer implementations. | `ProducerSelector`, `FFmpegRunner`, `FFmpegNifProducer`. |
| [`SesameDvr.Ingest.ProducerSelector`](./modules/sesame_dvr_ingest_producer_selector.md) | Выбирает producer для камеры/config; сейчас default/native path. | `Config.Camera`, `FFmpegRunner`, `FFmpegNifProducer`. |
| [`SesameDvr.Ingest.FFmpegNifProducer`](./modules/sesame_dvr_ingest_ffmpeg_nif_producer.md) | Elixir wrapper над native FFmpeg ingest: runtime info, start/stop, direct archive options. | `Native.FFmpegIngest`, `ArchiveTargetBroker`, `FFmpegRunner`, `LicenseGuard`. |
| [`SesameDvr.Ingest.NativeThreadWatchdog`](./modules/sesame_dvr_ingest_native_thread_watchdog.md) | Отслеживает orphan native FFmpeg threads после stop/restart. | `Native.FFmpegIngest`, `RuntimeState`, update/restart diagnostics. |
| [`SesameDvr.IngestProfiler`](./modules/sesame_dvr_ingest_profiler.md) | Сбор и агрегация ingest CPU/wall-time counters для Dashboard. | Native metrics, `SystemMetrics`, `SystemMetricsHistory`, `MetricsController`. |

## Native layer и IO scheduling

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Native.FFmpegIngest`](./modules/sesame_dvr_native_ffmpeg_ingest.md) | Rustler NIF facade: FFmpeg ingest, WHEP/WebRTC, export, NativeIoGateway, native file ops/statistics. | `FFmpegNifProducer`, `DiskIoScheduler`, `RawFileIO`, `WhepController`, `Archive.Export`, `SystemMetrics`. |
| [`SesameDvr.Native.SegmentIndex`](./modules/sesame_dvr_native_segment_index.md) | Native helpers для segment index/range/timestamp операций. | `DVR.RangeBuilder`, `DVR.StorageLayout`, `DVR.Timestamps`. |
| [`SesameDvr.DiskIoScheduler`](./modules/sesame_dvr_disk_io_scheduler.md) | Weighted permit scheduler для классов IO, volumes, pressure и диагностики Disk IO. | `Native.FFmpegIngest`, `RawFileIO`, `ArchiveTargetBroker`, `Retention.DeleteQueue`, `SystemMetrics`. |
| [`SesameDvr.DiskFlowMetrics`](./modules/sesame_dvr_disk_flow_metrics.md) | Counters по потокам записи/удаления/index IO для Dashboard/history. | Ingest, retention, archive/index queues, `SystemMetricsHistory`. |
| [`SesameDvr.Storage.RawFileIO`](./modules/sesame_dvr_storage_raw_file_io.md) | Единый wrapper файловых операций с native/raw backend, metrics, atomic write/delete/list/stat helpers. | `HourIndexHidx`, `CameraIndexCidx`, `VolumeIndex`, `Retention`, `Archive`, `Web` static/admin paths. |
| [`SesameDvr.Storage.IndexWriteBudget`](./modules/sesame_dvr_storage_index_write_budget.md) | Helpers/limits для index write pressure и throttling. | `HourIndex`, `CameraIndexMaterializer`, `VolumeIndexMaterializer`, tuning. |

## Native Rust crates

| Файл/crate | Ответственность | Связи |
| --- | --- | --- |
| [`native/sesame_dvr_native/src/lib.rs`](./modules/native_sesame_dvr_native_src_lib_rs.md) | Основной Rustler NIF: FFmpeg ingest loop, direct archive fMP4 writer, NativeIoGateway, RawFileIO worker pool, MP4 export, timelapse pack/export, metrics и NIF registration. | Elixir facade `SesameDvr.Native.FFmpegIngest`; вызывает `hls_playlist`, `license_guard`, `segment_index`, `srt_router`, `webrtc_live`; взаимодействует с FFmpeg, filesystem и BEAM через Rustler terms/messages. |
| [`native/sesame_dvr_native/src/hls_playlist.rs`](./modules/native_sesame_dvr_native_src_hls_playlist_rs.md) | Native builder HLS playlists из Elixir entry terms: target duration, media sequence, `EXT-X-MAP`, byteranges, discontinuities, VOD/EVENT/LIVE modes. | `DVR.PlaylistBuilder` через `Native.FFmpegIngest`; license gate через `license_guard`. |
| [`native/sesame_dvr_native/src/segment_index.rs`](./modules/native_sesame_dvr_native_src_segment_index_rs.md) | Native segment-index helpers: scan hour dirs, parse segment paths, compact resource state, ranges/durations, MP4 top-level box helpers. | Elixir facade `SesameDvr.Native.SegmentIndex`; используется `DVR.RangeBuilder`, `DVR.StorageLayout`, `DVR.Timestamps`, `SegmentIndex`. |
| [`native/sesame_dvr_native/src/license_guard.rs`](./modules/native_sesame_dvr_native_src_license_guard_rs.md) | Native license/anchor state, feature gates, limits, anchor loading/handshake, protected runtime policy для native функций. | `lib.rs`, `hls_playlist`, `segment_index`, `webrtc_live`; Elixir license state через `Native.FFmpegIngest`/`LicenseGuard`. |
| [`native/sesame_dvr_native/src/srt_router.rs`](./modules/native_sesame_dvr_native_src_srt_router_rs.md) | Native SRT listener/router: принимает SRT stream id, маршрутизирует payload в локальный TCP endpoint, ведёт active/stats и посылает события в BEAM. | Elixir `Ingest.SrtRouter`, `PushSessionRegistry`; использует `srt-tokio` и Tokio runtime. |
| [`native/sesame_dvr_native/src/webrtc_live.rs`](./modules/native_sesame_dvr_native_src_webrtc_live_rs.md) | Native WHEP/WebRTC runtime: peer connections, SDP answer, RTP samples, startup keyframe cache, H.264/H.265/G.711 track handling, session registry/stats. | `Web.WhepController`, `WebRTCSessionStore`, native ingest sample broadcaster в `lib.rs`, license sample plan из `license_guard`. |
| [`native/sesame_dvr_native/build.rs`](./modules/native_sesame_dvr_native_build_rs.md) | Build script основного NIF crate. | Cargo/build pipeline, release artifact packaging. |
| [`native/license_anchor/src/lib.rs`](./modules/native_license_anchor_src_lib_rs.md) | Protected license anchor dynamic library: ABI metadata, challenge-response HMAC, capabilities/init JSON, anchor-backed segment-index duration helpers. | Загружается `license_guard` через `libloading`; используется protected builds/license policy. |
| [`native/license_anchor/build.rs`](./modules/native_license_anchor_build_rs.md) | Build script license anchor: генерирует obfuscated anchor secret/source на этапе сборки. | Cargo/build pipeline, protected release artifacts. |

## DVR playback и segment index

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.DVR.SegmentIndex`](./modules/sesame_dvr_dvr_segment_index.md) | In-memory индекс сегментов камеры: live/archive ranges, playlists, hot head, reconciliation paths. | `ArchiveIndexQueue`, `FileContract`, `Playlist*`, `RangeBuilder`, `StorageLayout`, `Camera.Manager`, web controllers. |
| [`SesameDvr.DVR.SegmentIndexShard`](./modules/sesame_dvr_dvr_segment_index_shard.md) | Sharded backend для множества camera segment indexes в одном/нескольких process shards. | `SegmentIndex`, `SegmentIndexStateStore`, `Camera.Manager`. |
| [`SesameDvr.DVR.SegmentIndexStateStore`](./modules/sesame_dvr_dvr_segment_index_state_store.md) | ETS-backed state store для sharded segment index. | `SegmentIndexShard`, diagnostics/status. |
| [`SesameDvr.DVR.SegmentIndexDiagnostics`](./modules/sesame_dvr_dvr_segment_index_diagnostics.md) | Сбор diagnostic snapshot по segment index processes/shards. | `SegmentIndex`, `Config.Store`, `SystemController`. |
| [`SesameDvr.DVR.RangeBuilder`](./modules/sesame_dvr_dvr_range_builder.md) | Сборка/merge ranges из segment entries для status/timeline. | `Native.SegmentIndex`, `FallbackJournal`, `SegmentIndex`. |
| [`SesameDvr.DVR.PlaylistEntries`](./modules/sesame_dvr_dvr_playlist_entries.md) | Преобразует segment entries в HLS playlist entries с map/byterange/discontinuity metadata. | `MP4SegmentInfo`, `RangeBuilder`, `StorageLayout`, `ArchiveStorage`. |
| [`SesameDvr.DVR.PlaylistBuilder`](./modules/sesame_dvr_dvr_playlist_builder.md) | Рендер HLS playlist text для live/archive/timelapse/event modes. | `PlaylistEntries`, `Native.FFmpegIngest`, `Version`, `FallbackJournal`. |
| [`SesameDvr.DVR.MP4SegmentInfo`](./modules/sesame_dvr_dvr_mp4_segment_info.md) | Читает и кеширует MP4/fMP4 box ranges/timeline для segment files. | `RawFileIO`, `PlaylistEntries`, `ArchiveController`, `Timelapse.Generator`. |
| [`SesameDvr.DVR.FMP4TimelineRewriter`](./modules/sesame_dvr_dvr_fmp4_timeline_rewriter.md) | Переписывает fMP4 timeline для event/motion archive proxy. | `ArchiveController`, `MultiBitrateLiveController`. |
| [`SesameDvr.DVR.StorageLayout`](./modules/sesame_dvr_dvr_storage_layout.md) | Нормализует пути/URL relative path для segments по default/multivolume layout. | `ArchiveStorage`, `PlaylistEntries`, `Retention`, `Failover`, `Web.Router`. |
| [`SesameDvr.DVR.Timestamps`](./modules/sesame_dvr_dvr_timestamps.md) | Парсинг/форматирование timestamps/hour keys/ranges. | `PlaylistEntries`, `ArchiveController`, `PreviewController`, `Retention`, native helpers. |

## Ingest archive pipeline

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Ingest.ArchiveTargetBroker`](./modules/sesame_dvr_ingest_archive_target_broker.md) | Выдаёт native ingest-у target path/volume для следующего сегмента, учитывает storage policy и active writes. | `ArchiveTargetPlan`, `VolumeManager`, `VolumeWriteState`, `ActiveWrites`, `ArchiveIndexQueue`, `DiskIoScheduler`. |
| [`SesameDvr.Ingest.ArchiveTargetPlan`](./modules/sesame_dvr_ingest_archive_target_plan.md) | Чистая логика выбора volume по storage write policy. | `Config.Storage`, `VolumeStatus`, `ArchiveTargetBroker`. |
| [`SesameDvr.Ingest.ArchiveCommitQueue`](./modules/sesame_dvr_ingest_archive_commit_queue.md) | Очередь commit/rename/finalization событий archive segment после native writer. | `ArchiveTargetBroker`, `ArchiveIndexQueue`, `FileContract`, `DiskFlowMetrics`. |
| [`SesameDvr.Ingest.ArchiveIndexQueue`](./modules/sesame_dvr_ingest_archive_index_queue.md) | Батчит регистрацию новых archive segments в HourIndex и SegmentIndex. | `FileContract`, `HourIndex`, `HourIndexCache`, `SegmentIndex`, `ArchiveCatalogQueue`. |
| [`SesameDvr.Ingest.ArchiveCatalogQueue`](./modules/sesame_dvr_ingest_archive_catalog_queue.md) | Батчит handoff HourIndex summaries/deltas дальше в CameraIndex materialization path. | `HourIndexCache`, `CameraIndexMaterializer`, `SystemMetrics`. |
| [`SesameDvr.Ingest.ArchiveCacheDropQueue`](./modules/sesame_dvr_ingest_archive_cache_drop_queue.md) | Асинхронно сбрасывает/освобождает page cache или temporary cache после archive writes. | `Native.FFmpegIngest`, `DiskIoScheduler`, archive write path. |
| [`SesameDvr.Ingest.FileContract`](./modules/sesame_dvr_ingest_file_contract.md) | Контракт регистрации сегмента: metadata -> HourIndex/SegmentIndex/catalog update. | `HourIndex`, `HourIndexCache`, `SegmentIndex`, `CameraIndexMaterializer`, `ArchiveIndexQueue`. |
| [`SesameDvr.Ingest.PushEndpoint`](./modules/sesame_dvr_ingest_push_endpoint.md) | Описание push ingest endpoint URL/token/transport для внешних publishers. | `Config.Camera.Push`, `EdgeAgents`, `PushIngestController`, `FFprobeStore`. |
| [`SesameDvr.Ingest.PushSessionRegistry`](./modules/sesame_dvr_ingest_push_session_registry.md) | Runtime registry активных push sessions и publisher state. | `PushIngestController`, `EdgeAgents`, `SystemMetrics`. |
| [`SesameDvr.Ingest.SrtRouter`](./modules/sesame_dvr_ingest_srt_router.md) | SRT routing/session support для push ingest. | `PushEndpoint`, `PushSessionRegistry`, native ingest/publisher path. |

## Storage indexes и materialization

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Storage.ArchiveStorage`](./modules/sesame_dvr_storage_archive_storage.md) | Абстракция archive roots/volumes, преобразование volume/camera/hour paths. | `VolumeManager`, `StorageLayout`, `ArchiveTargetBroker`, `Retention`, `Web`. |
| [`SesameDvr.Storage.VolumeManager`](./modules/sesame_dvr_storage_volume_manager.md) | Runtime state storage volumes: online/writable/free space/mountpoint status. | `Config.Store`, `VolumeStatus`, `ArchiveTargetBroker`, `SystemMetrics`. |
| [`SesameDvr.Storage.VolumeStatus`](./modules/sesame_dvr_storage_volume_status.md) | Чтение mount/disk usage status и pressure flags. | `VolumeManager`, `Failover.PlacementPlanner`, `SystemMetrics`. |
| [`SesameDvr.Storage.VolumeWriteState`](./modules/sesame_dvr_storage_volume_write_state.md) | In-memory состояние активных записей и pending cleanup по volumes. | `ArchiveTargetBroker`, `VolumeManager`, tuning/status. |
| [`SesameDvr.Storage.ActiveWrites`](./modules/sesame_dvr_storage_active_writes.md) | Учет active archive writes по камерам/volumes. | `ArchiveTargetBroker`, `SystemMetrics`, Dashboard. |
| [`SesameDvr.Storage.HourIndex`](./modules/sesame_dvr_storage_hour_index.md) | Логическая модель hour index: merge/upsert/delete summaries/segments. | `HourIndexHidx`, `ArchiveIndexWriter`, `FileContract`, `Retention`, `Preview/Timelapse indexes`. |
| [`SesameDvr.Storage.HourIndexHidx`](./modules/sesame_dvr_storage_hour_index_hidx.md) | Основной durable формат `.hidx`: append/patch/read hour summaries и segments. | `HourIndex`, `RawFileIO`, `FileContract`, `Retention`. |
| [`SesameDvr.Storage.HourIndexCache`](./modules/sesame_dvr_storage_hour_index_cache.md) | ETS cache полных HourIndex и latest deltas `{volume,camera,hour}` для materializers/planner. | `ArchiveIndexQueue`, `Retention.Cleaner`, `CameraIndexActualStateCache`, `CameraIndexDirtyJournal`. |
| [`SesameDvr.Storage.CameraIndex`](./modules/sesame_dvr_storage_camera_index.md) | Логическая модель CameraIndex: ranges/summaries по часам, legacy/cidx fallback. | `CameraIndexCidx`, `CameraIndexCache`, `CatalogReader`, `StatusController`, `Retention`. |
| [`SesameDvr.Storage.CameraIndexCidx`](./modules/sesame_dvr_storage_camera_index_cidx.md) | Fixed-slot durable `.cidx` format для CameraIndex patch/update/read. | `CameraIndex`, `CameraIndexCache`, `CameraIndexMaterializer`, `RawFileIO`. |
| [`SesameDvr.Storage.CameraIndexCache`](./modules/sesame_dvr_storage_camera_index_cache.md) | Объединенный ETS cache для CameraIndex results, paths, cidx layout и volume-deltas. | `CameraIndex`, `CameraIndexCidx`, `VolumeIndexMaterializer`, `RecordingStatusCache`. |
| [`SesameDvr.Storage.CameraIndexActualStateCache`](./modules/sesame_dvr_storage_camera_index_actual_state_cache.md) | Thin facade над `HourIndexCache` camera delta queue для CameraIndex materializer. | `HourIndexCache`, `CameraIndexMaterializer`. |
| [`SesameDvr.Storage.CameraIndexDurableStateCache`](./modules/sesame_dvr_storage_camera_index_durable_state_cache.md) | Thin facade над `CameraIndexCache` volume delta queue для VolumeIndex materializer. | `CameraIndexCache`, `VolumeIndexMaterializer`. |
| [`SesameDvr.Storage.CameraIndexDirtyJournal`](./modules/sesame_dvr_storage_camera_index_dirty_journal.md) | Durable journal dirty HourIndex/CameraIndex deltas для recovery после crash. | `HourIndexCache`, `CameraIndexMaterializer`, startup/recovery. |
| [`SesameDvr.Storage.CameraIndexMaterializer`](./modules/sesame_dvr_storage_camera_index_materializer.md) | Асинхронно применяет HourIndex deltas к `.cidx` CameraIndex. | `CameraIndexActualStateCache`, `CameraIndex`, `CameraIndexCidx`, `CameraIndexDurableStateCache`, `DiskIoScheduler`. |
| [`SesameDvr.Storage.VolumeIndex`](./modules/sesame_dvr_storage_volume_index.md) | Логическая модель VolumeIndex по camera summaries на volume. | `VolumeIndexMaterializer`, `VolumeIndexCache`, `Archive.StorageMap`, `CatalogReader`. |
| [`SesameDvr.Storage.VolumeIndexCache`](./modules/sesame_dvr_storage_volume_index_cache.md) | ETS/cache слой для VolumeIndex reads/writes. | `VolumeIndex`, `VolumeIndexMaterializer`, `Archive.StorageMap`. |
| [`SesameDvr.Storage.VolumeIndexMaterializer`](./modules/sesame_dvr_storage_volume_index_materializer.md) | Асинхронно применяет CameraIndex deltas к VolumeIndex. | `CameraIndexDurableStateCache`, `CameraIndexCache`, `VolumeIndex`, `DiskIoScheduler`. |
| [`SesameDvr.Storage.CatalogReader`](./modules/sesame_dvr_storage_catalog_reader.md) | Высокоуровневое чтение storage catalog/ranges из индексов. | `HourIndex`, `CameraIndex`, `VolumeIndex`, `StatusController`, `Failover.Health`. |
| [`SesameDvr.Storage.CatalogAudit`](./modules/sesame_dvr_storage_catalog_audit.md) | Проверки консистентности catalog/indexes. | `CatalogReader`, `HourIndex`, `CameraIndex`, `VolumeIndex`, tests/admin diagnostics. |
| [`SesameDvr.Storage.CatalogJobStore`](./modules/sesame_dvr_storage_catalog_job_store.md) | Состояние долгих rebuild/repair catalog jobs для UI. | `CatalogRepairQueue`, `SystemController`, admin settings UI. |
| [`SesameDvr.Storage.CatalogRepairQueue`](./modules/sesame_dvr_storage_catalog_repair_queue.md) | Очередь пересборки каталогов/индексов. | `CatalogJobStore`, `HourIndex`, `CameraIndex`, `VolumeIndex`, `Config.Store`. |
| [`SesameDvr.Storage.GlobalCatalog`](./modules/sesame_dvr_storage_global_catalog.md) | Legacy/global catalog compatibility layer. | `LegacyGlobalCatalogMigration`, `Migration`, old storage paths. |
| [`SesameDvr.Storage.LegacyGlobalCatalogMigration`](./modules/sesame_dvr_storage_legacy_global_catalog_migration.md) | Миграция legacy global catalog в current per-volume index hierarchy. | `GlobalCatalog`, `ArchiveStorage`, `Boot`. |
| [`SesameDvr.Storage.Migration`](./modules/sesame_dvr_storage_migration.md) | Offline/maintenance storage migration helpers. | `GlobalCatalog`, `HourIndex`, `CameraIndex`, `VolumeIndex`, Mix task. |
| [`SesameDvr.Storage.IndexNaming`](./modules/sesame_dvr_storage_index_naming.md) | Единые имена файлов/путей index files. | `HourIndex`, `CameraIndex`, `VolumeIndex`, migrations. |
| [`SesameDvr.Storage.ArchiveIndexWriter`](./modules/sesame_dvr_storage_archive_index_writer.md) | Legacy/compat writer для archive index mutations. | `HourIndex`, `CameraIndex`, `Retention.IndexMutationQueue`; постепенно вытесняется materializers. |
| [`SesameDvr.Storage.RecordingStatusCache`](./modules/sesame_dvr_storage_recording_status_cache.md) | Cache merged recording ranges per camera для `recording_status.json`. | `StatusController`, `CameraIndex`, `SegmentIndex` hot head. |
| [`SesameDvr.Storage.PreviewHourIndex`](./modules/sesame_dvr_storage_preview_hour_index.md) | HourIndex-подобный индекс preview artifacts. | `PreviewCameraIndex`, `PreviewController`, `Previews.Generator`. |
| [`SesameDvr.Storage.PreviewCameraIndex`](./modules/sesame_dvr_storage_preview_camera_index.md) | Camera-level индекс preview artifacts. | `PreviewHourIndex`, `PreviewIndexCache`, `PreviewController`. |
| [`SesameDvr.Storage.PreviewIndexCache`](./modules/sesame_dvr_storage_preview_index_cache.md) | Cache preview indexes/listings. | `PreviewController`, `Previews.Scheduler`, `Previews.Generator`. |
| [`SesameDvr.Storage.TimelapseHourIndex`](./modules/sesame_dvr_storage_timelapse_hour_index.md) | HourIndex-подобный индекс timelapse chunks. | `Timelapse.Generator`, `TimelapseCameraIndex`, `Retention`. |
| [`SesameDvr.Storage.TimelapseCameraIndex`](./modules/sesame_dvr_storage_timelapse_camera_index.md) | Camera-level индекс timelapse chunks/ranges. | `Timelapse.Generator`, `TimelapseSegmentsCache`, `StatusController`. |
| [`SesameDvr.Storage.TimelapseSegmentsCache`](./modules/sesame_dvr_storage_timelapse_segments_cache.md) | Cache timelapse segment lists/ranges для timeline/status. | `StatusController`, `Timelapse.ManifestStore`, `TimelapseCameraIndex`. |

## Retention и cleanup

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Retention.Scheduler`](./modules/sesame_dvr_retention_scheduler.md) | Периодический planner retention cycle, pause/resume/drain для updates, runtime timing. | `Cleaner`, `DeleteQueue`, `Config.Store`, `SystemMetrics`, `Archive.Orphans`. |
| [`SesameDvr.Retention.Cleaner`](./modules/sesame_dvr_retention_cleaner.md) | Вычисляет expired archive/preview/timelapse candidates и ставит физическое удаление. | `HourIndexCache`, `CatalogReader`, `DeleteQueue`, `IndexMutationQueue`, `Config.Store`. |
| [`SesameDvr.Retention.DeleteQueue`](./modules/sesame_dvr_retention_delete_queue.md) | Durable/worker очередь физического удаления файлов/директорий через controlled IO. | `Cleaner`, `DiskIoScheduler`, `RawFileIO`, `IndexMutationQueue`, `SystemMetrics`. |
| [`SesameDvr.Retention.IndexMutationQueue`](./modules/sesame_dvr_retention_index_mutation_queue.md) | Очередь index feedback/tombstones от retention/delete paths. | `DeleteQueue`, `HourIndex`, `ArchiveIndexWriter`, `CameraIndexMaterializer`. |
| [`SesameDvr.Retention.CatalogWarmup`](./modules/sesame_dvr_retention_catalog_warmup.md) | Startup warmup catalog/hour cache перед массовым запуском потоков. | `HourIndexCache`, `CatalogReader`, `Config.Store`, `Application`. |
| [`SesameDvr.Retention.StartupCleanup`](./modules/sesame_dvr_retention_startup_cleanup.md) | Startup cleanup временных/benchmark/export artifacts. | `TmpCleanup`, `DeleteQueue`, `RawFileIO`. |
| [`SesameDvr.Retention.StartupExpiredHourScan`](./modules/sesame_dvr_retention_startup_expired_hour_scan.md) | Startup scan уже просроченных hours для быстрой постановки cleanup. | `Config.Store`, `ArchiveStorage`, `HourIndex`, `DeleteQueue`. |
| [`SesameDvr.Retention.TmpCleanup`](./modules/sesame_dvr_retention_tmp_cleanup.md) | Очистка временных файлов `/tmp`/`dvr_root/tmp`, export artifacts и stale staging. | `StartupCleanup`, `RawFileIO`, `DeleteQueue`. |
| [`SesameDvr.Retention.TombstoneCleanup`](./modules/sesame_dvr_retention_tombstone_cleanup.md) | Очистка старых tombstone/index mutation следов. | `IndexMutationQueue`, storage index paths. |
| [`SesameDvr.Retention.Diagnostics`](./modules/sesame_dvr_retention_diagnostics.md) | Сбор детальной retention/delete/index диагностики для Dashboard. | `Cleaner`, `Scheduler`, `DeleteQueue`, `IndexMutationQueue`, caches. |

## Archive tools

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Archive.Export`](./modules/sesame_dvr_archive_export.md) | MP4 export/download архива через native FFmpeg remux. | `Native.FFmpegIngest`, `InternalPlaybackToken`, `Config.Store`, `EventLogStore`. |
| [`SesameDvr.Archive.Orphans`](./modules/sesame_dvr_archive_orphans.md) | Поиск и удаление orphan archive dirs/cameras через согласованный retention/delete path. | `Config.Store`, `ArchiveStorage`, `Retention.Scheduler`, `DeleteQueue`, `RawFileIO`. |
| [`SesameDvr.Archive.StorageMap`](./modules/sesame_dvr_archive_storage_map.md) | Строит карту storage volumes/cameras/index coverage для admin UI. | `VolumeIndex`, `CameraIndex`, `Config.Store`, `ArchiveTaskSupervisor`. |

## Preview и timelapse

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Previews.Scheduler`](./modules/sesame_dvr_previews_scheduler.md) | Планирует генерацию preview JPEG/MP4 по камерам. | `Previews.Generator`, `Config.Store`, `PreviewTaskSupervisor`. |
| [`SesameDvr.Previews.Generator`](./modules/sesame_dvr_previews_generator.md) | Генерирует preview artifacts из архива/static sources. | `Native.FFmpegIngest`, `SegmentIndex`, `PreviewIndexCache`, `RawFileIO`. |
| [`SesameDvr.Timelapse.Generator`](./modules/sesame_dvr_timelapse_generator.md) | Запись raw frames, сборка timelapse chunks, rebuild/repair/export timelapse. | `Native.FFmpegIngest`, `Timelapse.Metrics`, `TranscodeLimiter`, `ManifestStore`, storage timelapse indexes. |
| [`SesameDvr.Timelapse.ManifestStore`](./modules/sesame_dvr_timelapse_manifest_store.md) | Материализует/читает timelapse HLS manifest. | `Timelapse.Generator`, `PlaylistBuilder`, `RawFileIO`, `ArchiveStorage`. |
| [`SesameDvr.Timelapse.Cache`](./modules/sesame_dvr_timelapse_cache.md) | In-memory cache состояния timelapse workflow. | `Timelapse.Generator`, Dashboard/status. |
| [`SesameDvr.Timelapse.Metrics`](./modules/sesame_dvr_timelapse_metrics.md) | ETS counters workflow timelapse: attempts, chunks, errors, timings. | `Timelapse.Generator`, `SystemMetrics`, Dashboard. |
| [`SesameDvr.Timelapse.TranscodeLimiter`](./modules/sesame_dvr_timelapse_transcode_limiter.md) | Ограничивает параллельность timelapse transcode/pack jobs. | `Timelapse.Generator`, runtime tuning/status. |

## ONVIF и события движения

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Onvif`](./modules/sesame_dvr_onvif.md) | Высокоуровневый API ONVIF discovery/status/events. | `Onvif.Events`, `RuntimeProxy`, `Config.Store`, `OnvifController`. |
| [`SesameDvr.Onvif.Boot`](./modules/sesame_dvr_onvif_boot.md) | Startup ONVIF event subscribers по конфигу. | `Config.Store`, `EventSubscriber`, `OnvifEventDynamicSupervisor`. |
| [`SesameDvr.Onvif.Events`](./modules/sesame_dvr_onvif_events.md) | ONVIF event parsing/pull message handling. | `EventSubscriber`, `EventStore`, `MotionEventRangeStore`. |
| [`SesameDvr.Onvif.EventSubscriber`](./modules/sesame_dvr_onvif_event_subscriber.md) | Runtime process подписки/pull events для одного устройства. | `Events`, `EventStore`, `MotionEventRangeStore`, `Config.OnvifDevice`. |
| [`SesameDvr.Onvif.EventStore`](./modules/sesame_dvr_onvif_event_store.md) | Bounded storage последних ONVIF events. | `EventSubscriber`, `LogController`, `SystemController`. |
| [`SesameDvr.Onvif.MotionEventRangeStore`](./modules/sesame_dvr_onvif_motion_event_range_store.md) | Хранит motion=true ranges для event-archive playback. | `EventSubscriber`, `ArchiveController`, `StatusController`. |
| [`SesameDvr.Onvif.MotionTimelineCache`](./modules/sesame_dvr_onvif_motion_timeline_cache.md) | Cache motion timeline/ranges для UI/status. | `StatusController`, `ArchiveController`. |
| [`SesameDvr.Onvif.RuntimeProxy`](./modules/sesame_dvr_onvif_runtime_proxy.md) | Proxy/adapter ONVIF runtime API в отдельной role/process. | `OnvifRuntimeRouter`, `LogController`, `SystemController`. |

## Web, API и player

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Web.Router`](./modules/sesame_dvr_web_router.md) | Основной HTTP router: admin, management API, playback, WHEP, static/player routes. | Все `Web.*Controller`, `StorageLayout`, auth plugs/helpers. |
| [`SesameDvr.Web.ControllerHelpers`](./modules/sesame_dvr_web_controller_helpers.md) | Общие helpers для JSON errors, auth, send_file/static, config lookup. | Все controllers, `LicenseGuard`, `Native.FFmpegIngest`. |
| [`SesameDvr.Web.ManagementAuth`](./modules/sesame_dvr_web_management_auth.md) | Проверка management token/admin auth для API. | `ManagementToken`, `AdminPassword`, `Config.Store`, controllers. |
| [`SesameDvr.Web.ManagementToken`](./modules/sesame_dvr_web_management_token.md) | Hash/generate/verify management tokens. | `Config.Store`, `ManagementAuth`, `InternalPlaybackToken`, `ConfigController`. |
| [`SesameDvr.Web.AdminPassword`](./modules/sesame_dvr_web_admin_password.md) | Hash/verify admin UI password. | `Config.Store`, `AdminAuthController`, `ManagementAuth`. |
| [`SesameDvr.Web.AdminAuthController`](./modules/sesame_dvr_web_admin_auth_controller.md) | Login/logout/session для admin UI. | `AdminPassword`, `ManagementAuth`, `ControllerHelpers`. |
| [`SesameDvr.Web.AdminController`](./modules/sesame_dvr_web_admin_controller.md) | Отдаёт admin UI assets/bootstrap. | `HotPatch`, `RawFileIO`, static assets. |
| [`SesameDvr.Web.DashboardController`](./modules/sesame_dvr_web_dashboard_controller.md) | Отдаёт Dashboard UI assets. | `HotPatch`, `RawFileIO`. |
| [`SesameDvr.Web.ConfigController`](./modules/sesame_dvr_web_config_controller.md) | Management API для чтения/изменения config/runtime/startup settings. | `Config.Store`, `Config.Writer`, `RuntimeTuning`, `ManagementToken`, `EventLogStore`. |
| [`SesameDvr.Web.SystemController`](./modules/sesame_dvr_web_system_controller.md) | Management/system status, metrics, debug snapshots, update/hot patch endpoints. | `SystemMetrics`, `SystemMetricsHistory`, `BeamProfiler`, `TraceRegistry`, `HotPatch`, `Retention`, `Storage`, `IngestProfiler`. |
| [`SesameDvr.Web.StreamController`](./modules/sesame_dvr_web_stream_controller.md) | CRUD/API управления streams. | `Streams`, `ControllerHelpers`. |
| [`SesameDvr.Web.FlussonicStreamController`](./modules/sesame_dvr_web_flussonic_stream_controller.md) | Flussonic-compatible stream API layer. | `Streams`, `Config.RetentionDuration`, `Config.Store`. |
| [`SesameDvr.Web.PlayerController`](./modules/sesame_dvr_web_player_controller.md) | Отдаёт standalone/embed player pages и player bootstrap data. | `PlaybackAuth`, `RuntimeState`, `FFprobeStore`, `Timelapse.Generator`, `RawFileIO`. |
| [`SesameDvr.Web.LiveController`](./modules/sesame_dvr_web_live_controller.md) | HLS live playlist/segments для камеры. | `SegmentIndex`, `PlaylistBuilder`, `PlaylistEntries`, `HLSSessionStore`, `PlaybackAuth`. |
| [`SesameDvr.Web.ArchiveController`](./modules/sesame_dvr_web_archive_controller.md) | HLS archive/event/motion playlists, segment proxy, MP4 export. | `SegmentIndex`, `PlaylistBuilder`, `Archive.Export`, `MotionEventRangeStore`, `FMP4TimelineRewriter`. |
| [`SesameDvr.Web.PreviewController`](./modules/sesame_dvr_web_preview_controller.md) | Preview JPEG/MP4 endpoints. | `PreviewIndexCache`, `PreviewCameraIndex`, `SegmentIndex`, `Previews.Generator`, `PlaybackAuth`. |
| [`SesameDvr.Web.StatusController`](./modules/sesame_dvr_web_status_controller.md) | `recording_status.json`, `timeline_ranges.json`, timelapse/event status. | `RecordingStatusCache`, `SegmentIndex`, `CatalogReader`, `Onvif`, timelapse indexes. |
| [`SesameDvr.Web.MetricsController`](./modules/sesame_dvr_web_metrics_controller.md) | Prometheus/metrics endpoints. | `SystemMetrics`, `DiskFlowMetrics`, `Native.FFmpegIngest`, auth helpers. |
| [`SesameDvr.Web.LogController`](./modules/sesame_dvr_web_log_controller.md) | Event logs/ONVIF logs API. | `EventLogStore`, `Onvif.RuntimeProxy`. |
| [`SesameDvr.Web.I18nController`](./modules/sesame_dvr_web_i18n_controller.md) | Отдаёт UI translations/static i18n bundles. | `Config.Store`, `RawFileIO`, `HotPatch`. |
| [`SesameDvr.Web.WhepController`](./modules/sesame_dvr_web_whep_controller.md) | WHEP POST/PATCH/DELETE для WebRTC playback. | `Native.FFmpegIngest`, `PlaybackAuth`, `PlaybackClientLimit`, `WebRTCSessionStore`, `FFprobeStore`. |
| [`SesameDvr.Web.SessionController`](./modules/sesame_dvr_web_session_controller.md) | Playback session lifecycle API для HLS/WebRTC accounting. | `HLSSessionStore`, `WebRTCSessionStore`, `PlaybackClientLimit`, `Native.FFmpegIngest`. |
| [`SesameDvr.Web.StaticLiveController`](./modules/sesame_dvr_web_static_live_controller.md) | Static/live native WebRTC helper endpoints. | `Native.FFmpegIngest`, `PlaybackClientLimit`, `HLSLiveRewriteStore`. |
| [`SesameDvr.Web.MultiBitrateLiveController`](./modules/sesame_dvr_web_multi_bitrate_live_controller.md) | Live playback для multi-bitrate streams. | `Config.MultiBitrateStream`, `HLSMasterPlaylist`, `Storage.ArchiveStorage`, `FMP4TimelineRewriter`. |
| [`SesameDvr.Web.MultiBitratePlaylistBuilder`](./modules/sesame_dvr_web_multi_bitrate_playlist_builder.md) | HLS playlists/master playlists для multi-bitrate variants. | `SegmentIndex`, `PlaylistBuilder`, `PlaylistEntries`, `HLSMasterPlaylist`. |
| [`SesameDvr.Web.HLSMasterPlaylist`](./modules/sesame_dvr_web_hls_master_playlist.md) | Генерация master playlist по variants/probe metadata. | `FFprobeStore`, `SegmentIndex`, `RawFileIO`. |
| [`SesameDvr.Web.HLSSessionStore`](./modules/sesame_dvr_web_hls_session_store.md) | Runtime accounting HLS клиентов. | `PlaybackClientIdentity`, `PlaybackClientLimit`, `Failover.StreamPolicy`. |
| [`SesameDvr.Web.HLSLiveRewriteStore`](./modules/sesame_dvr_web_hls_live_rewrite_store.md) | State/cache для live HLS URL rewrite/session rewrite. | `LiveController`, `StaticLiveController`, router. |
| [`SesameDvr.Web.WebRTCSessionStore`](./modules/sesame_dvr_web_webrtc_session_store.md) | Runtime accounting WebRTC/WHEP клиентов. | `WhepController`, `PlaybackClientLimit`, `PlaybackClientIdentity`. |
| [`SesameDvr.Web.PlaybackAuth`](./modules/sesame_dvr_web_playback_auth.md) | Проверка доступа к playback endpoints: camera auth, management/internal token. | `Config.Store`, `ManagementAuth`, `InternalPlaybackToken`, `PlaybackAuthCache`. |
| [`SesameDvr.Web.PlaybackAuthCache`](./modules/sesame_dvr_web_playback_auth_cache.md) | Cache результатов playback auth checks. | `PlaybackAuth`, controllers. |
| [`SesameDvr.Web.InternalPlaybackToken`](./modules/sesame_dvr_web_internal_playback_token.md) | Генерация/проверка внутренних signed playback URLs. | `ManagementAuth`, `Archive.Export`, `PlaybackAuth`. |
| [`SesameDvr.Web.PlaybackClientIdentity`](./modules/sesame_dvr_web_playback_client_identity.md) | Выделяет client identity из conn/headers/IP. | `HLSSessionStore`, `WebRTCSessionStore`, `PlaybackClientLimit`. |
| [`SesameDvr.Web.PlaybackClientLimit`](./modules/sesame_dvr_web_playback_client_limit.md) | Ограничивает число playback клиентов по license/config/failover policy. | `LicenseGuard`, `HLSSessionStore`, `WebRTCSessionStore`, `Native.FFmpegIngest`. |
| [`SesameDvr.Web.PlaybackWarningThrottle`](./modules/sesame_dvr_web_playback_warning_throttle.md) | Throttle warning/log messages от player/playback paths. | `PlayerController`, playback controllers. |
| [`SesameDvr.Web.PushIngestController`](./modules/sesame_dvr_web_push_ingest_controller.md) | HTTP endpoint management для push ingest sessions. | `PushSessionRegistry`, `ControllerHelpers`. |
| [`SesameDvr.Web.AgentController`](./modules/sesame_dvr_web_agent_controller.md) | API edge agents: auth, sync, camera publish, logs. | `EdgeAgents`, `AuthRateLimiter`, `AgentSocket`. |
| [`SesameDvr.Web.AgentSocket`](./modules/sesame_dvr_web_agent_socket.md) | Long-lived agent socket/streaming communication. | `EdgeAgents.Registry`, `EdgeAgents`. |
| [`SesameDvr.Web.OnvifController`](./modules/sesame_dvr_web_onvif_controller.md) | Management API ONVIF devices/events. | `Onvif`, `Config.Store`, `ControllerHelpers`. |
| [`SesameDvr.Web.OnvifRuntimeRouter`](./modules/sesame_dvr_web_onvif_runtime_router.md) | Мини-router для ONVIF-only runtime role. | `OnvifController`, `LogController`, `SystemController`, `ManagementAuth`. |
| [`SesameDvr.Web.FailoverController`](./modules/sesame_dvr_web_failover_controller.md) | Management API failover/repair/placement/backup cleanup. | `Failover.*`, `FFmpegLogStore`, `SegmentIndex`. |

## Streams API и bulk jobs

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Streams`](./modules/sesame_dvr_streams.md) | Высокоуровневый API управления streams: add/update/delete/start/stop/bulk, validation. | `Config.Store/Writer`, `Camera.Manager`, `RuntimeState`, `FFprobe`, `ArchiveStorage`, `DiskFlowMetrics`, `Streams.BulkJobStore`. |
| [`SesameDvr.Streams.BulkJobStore`](./modules/sesame_dvr_streams_bulk_job_store.md) | In-memory state bulk operations по потокам. | `Streams`, `StreamController`, admin UI. |
| [`SesameDvr.StreamBitrateHistory`](./modules/sesame_dvr_stream_bitrate_history.md) | History bitrate/write metrics per stream. | `SystemMetricsHistory`, Dashboard/API. |

## Edge agents

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.EdgeAgents`](./modules/sesame_dvr_edge_agents.md) | Основная бизнес-логика edge-agent registration/sync/publish camera updates. | `Config.Store`, `Camera.Manager`, `RuntimeState`, `PushEndpoint`, `PublishTokens`, `Registry`. |
| [`SesameDvr.EdgeAgents.Registry`](./modules/sesame_dvr_edge_agents_registry.md) | Runtime registry connected agents, statuses, logs. | `AgentController`, `AgentSocket`, `EdgeAgents.Redaction`. |
| [`SesameDvr.EdgeAgents.PublishTokens`](./modules/sesame_dvr_edge_agents_publish_tokens.md) | Генерация/проверка push tokens для agent-published cameras. | `Config.Camera`, `ManagementToken`, `EdgeAgents`. |
| [`SesameDvr.EdgeAgents.AuthRateLimiter`](./modules/sesame_dvr_edge_agents_auth_rate_limiter.md) | Rate limit agent auth attempts. | `AgentController`. |
| [`SesameDvr.EdgeAgents.Redaction`](./modules/sesame_dvr_edge_agents_redaction.md) | Маскирование чувствительных agent payload/log fields. | `Registry`, `EdgeAgents`. |

## Failover/backup/repair

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.Failover.Feature`](./modules/sesame_dvr_failover_feature.md) | License/config gate failover features. | `LicenseGuard`, failover workers/controllers. |
| [`SesameDvr.Failover.Auth`](./modules/sesame_dvr_failover_auth.md) | Проверка failover API auth между peers. | `ManagementToken`, `Config.Store`, failover controllers/repair. |
| [`SesameDvr.Failover.PeerUrl`](./modules/sesame_dvr_failover_peer_url.md) | Нормализация URL peer DVR. | `BackupTrigger`, `Repair`, `Health`. |
| [`SesameDvr.Failover.StreamPolicy`](./modules/sesame_dvr_failover_stream_policy.md) | Правила active/passive stream playback/runtime policy. | `HLSSessionStore`, `WebRTCSessionStore`, `PlaybackClientLimit`. |
| [`SesameDvr.Failover.Health`](./modules/sesame_dvr_failover_health.md) | Сравнивает состояние локального и peer архива/runtime. | `RuntimeState`, `SegmentIndex`, `CatalogReader`, `VolumeManager`, `PeerUrl`. |
| [`SesameDvr.Failover.EventStore`](./modules/sesame_dvr_failover_event_store.md) | Durable/in-memory log failover events. | `BackupTrigger`, `Repair`, `BackupCleanup`, `RawFileIO`. |
| [`SesameDvr.Failover.Log`](./modules/sesame_dvr_failover_log.md) | Пишет failover события в per-camera/system logs. | `FFmpegLogStore`, `EventLogStore`. |
| [`SesameDvr.Failover.BackupTrigger`](./modules/sesame_dvr_failover_backup_trigger.md) | Автоматически включает/выключает backup stream при failover conditions. | `Camera.Manager`, `RuntimeState`, `EventStore`, `PeerUrl`, `Feature`. |
| [`SesameDvr.Failover.BackupCleanup`](./modules/sesame_dvr_failover_backup_cleanup.md) | Удаляет устаревший backup archive по policy. | `SegmentIndex`, `Retention.IndexMutationQueue`, `DVR.StorageLayout`, `EventStore`. |
| [`SesameDvr.Failover.BackupCleanupWorker`](./modules/sesame_dvr_failover_backup_cleanup_worker.md) | Periodic worker для `BackupCleanup`. | `Config.Store`, `BackupCleanup`, `Feature`. |
| [`SesameDvr.Failover.Repair`](./modules/sesame_dvr_failover_repair.md) | Копирует/восстанавливает недостающие archive ranges с peer. | `SegmentIndex`, `ArchiveTargetBroker`, `ArchiveStorage`, `EventStore`, `PeerUrl`. |
| [`SesameDvr.Failover.RepairWorker`](./modules/sesame_dvr_failover_repair_worker.md) | Periodic worker для `Repair`. | `RuntimeState`, `DiskFlowMetrics`, `Repair`, `Feature`. |
| [`SesameDvr.Failover.PlacementPlanner`](./modules/sesame_dvr_failover_placement_planner.md) | Планирует размещение streams по узлам/volumes при failover. | `FFprobeStore`, `RuntimeState`, `VolumeStatus`, `Streams`, `SystemMetrics`. |

## License, update, hot patch

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.License`](./modules/sesame_dvr_license.md) | License payload parsing/signature/limits. | `CanonicalJSON`, `HostFingerprint`, `LicenseGuard`, Mix task. |
| [`SesameDvr.HostFingerprint`](./modules/sesame_dvr_host_fingerprint.md) | Генерация fingerprint host machine. | `License`, Mix task, installer/support tooling. |
| [`SesameDvr.LicenseGuard`](./modules/sesame_dvr_license_guard.md) | Runtime license state, checks, protected feature gates. | `Application`, `Camera.Manager`, `PlaybackClientLimit`, `Timelapse`, `UpdateChecker`. |
| [`SesameDvr.LicenseLease`](./modules/sesame_dvr_license_lease.md) | Lease/check-in состояние license. | `LicenseRenewal`, `LicenseGuard`. |
| [`SesameDvr.LicenseRenewal`](./modules/sesame_dvr_license_renewal.md) | Обновление/renew license lease. | `LicenseLease`, `LicenseGuard`, installer/runtime. |
| [`SesameDvr.LicenseTelemetry`](./modules/sesame_dvr_license_telemetry.md) | Telemetry по license/runtime для server-side license checks. | `LicenseGuard`, tests/support. |
| [`SesameDvr.LicenseBlockedRuntime`](./modules/sesame_dvr_license_blocked_runtime.md) | Fail-closed runtime behavior при license block. | `LicenseGuard`, `Camera.Manager`, Web/API. |
| [`SesameDvr.HotPatch`](./modules/sesame_dvr_hot_patch.md) | BEAM hot patch manifest/apply/replay journal. | `Application`, `UpdateChecker`, `UpdateLauncher`, `SystemController`, admin UI. |
| [`SesameDvr.UpdateChecker`](./modules/sesame_dvr_update_checker.md) | Проверяет доступные release/hot-patch updates. | `HotPatch`, `Version`, `LicenseGuard`. |
| [`SesameDvr.UpdateLauncher`](./modules/sesame_dvr_update_launcher.md) | Запуск installer/update launcher и support tools из runtime/API. | `UpdateChecker`, `HotPatch`, `RawFileIO`, `SystemController`. |
| [`SesameDvr.Version`](./modules/sesame_dvr_version.md) | Читает build/version metadata. | `SystemController`, `MetricsController`, `PlaylistBuilder`, `UpdateChecker`. |

## Метрики, profiling, debug

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`SesameDvr.SystemMetrics`](./modules/sesame_dvr_system_metrics.md) | Снимает текущий системный snapshot для Dashboard/API. | `Config.Store`, `RuntimeState`, `DiskIoScheduler`, `DiskFlowMetrics`, `Storage`, `Retention`, `Native`, `TraceRegistry`. |
| [`SesameDvr.SystemMetricsHistory`](./modules/sesame_dvr_system_metrics_history.md) | Периодически пишет time-series history для графиков. | `SystemMetrics`, `IngestProfiler`, `RawFileIO`, materializers. |
| [`SesameDvr.BeamProfiler`](./modules/sesame_dvr_beam_profiler.md) | Классификация BEAM reductions/process CPU по подсистемам. | `SystemController`, Dashboard debug snapshot, runtime modules naming. |
| [`SesameDvr.Profiling`](./modules/sesame_dvr_profiling.md) | Lightweight profiling helpers around expensive paths. | `PlaylistBuilder`, `ArchiveController`, `PreviewController`, `Timelapse`. |
| [`SesameDvr.ReconciliationProfiler`](./modules/sesame_dvr_reconciliation_profiler.md) | Метрики reconciliation/segment index refresh paths. | `SegmentIndex`, `SystemMetrics`, Dashboard. |
| [`SesameDvr.Debug.TraceRegistry`](./modules/sesame_dvr_debug_trace_registry.md) | Debug trace capture registry с ручным capture/snapshot. | `SystemController`, `RuntimeEnv`, materializers/diagnostic paths. |

## Mix tasks

| Модуль | Ответственность | Связи |
| --- | --- | --- |
| [`Mix.Tasks.SesameDvr.Config`](./modules/mix_tasks_sesame_dvr_config.md) | CLI миграция/валидация config JSON. | `Config.Migrator`. |
| [`Mix.Tasks.SesameDvr.License`](./modules/mix_tasks_sesame_dvr_license.md) | CLI генерация fingerprint, подпись и проверка license. | `HostFingerprint`, `License`. |
| [`Mix.Tasks.SesameDvr.Storage`](./modules/mix_tasks_sesame_dvr_storage.md) | CLI audit/rebuild/migration storage catalogs. | `Config.Loader`, `Storage.Migration`. |
| [`Mix.Tasks.SesameDvr.Streams`](./modules/mix_tasks_sesame_dvr_streams.md) | CLI управление streams через HTTP API running DVR. | `Config.RetentionDuration`, management API. |
