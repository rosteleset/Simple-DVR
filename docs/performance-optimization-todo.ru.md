# TODO: оптимизация CPU Sesame DVR

Дата актуализации: 2026-06-09.

Этот документ оставлен как текущий список CPU follow-up после очистки
production runtime. Исторические заметки по удаленным ingest/backend
экспериментам вынесены из активной документации, чтобы не смешивать их с
поддерживаемой сборкой.

Текущее состояние:

- активный ingest producer: `ffmpeg_nif`;
- Membrane backend сохранен только в `experimental/membrane_ingest/`;
- archive mirror/backfill/prune compatibility layer удален из build, runtime,
  API и admin UI;
- durable archive пишется и индексируется из
  `dvrRoot/segments/<camera>/...`;
- новые CPU-задачи нужно вести вокруг `ffmpeg_nif`, `FFmpegRunner`,
  `SegmentIndex`, native WebRTC и preview/retention schedulers.
- ветка `elexir-webrtc` переведена на native Sesame DVR WHEP:
  ICE/DTLS/SRTP/RTP/RTCP делает готовая Rust `webrtc-rs` библиотека, а
  `ffmpeg_nif` передаёт viewer'ам H.264 или HEVC samples из уже существующего
  ingest packet loop. SRS/RTMP publish и связанные runtime-модули удалены из
  поддерживаемого runtime; старые SRS/RTMP config keys должны быть удалены до
  обновления и больше не принимаются API как silent fallback.

Проверено 2026-06-08 на `sesamedvr-node1.apsny.camera`:

- при массовом `ffmpeg_nif` ingest на `1017` desired-on / примерно `962-964`
  реально пишущих потоках `irqbalance` улучшил ровность CPU после стабилизации
  нагрузки: сетевые i40e TxRx IRQ были перераспределены по отдельным CPU, а
  10-минутный срез дал средний host CPU около `37.6%`;
- `irqbalance` не является полным исправлением CPU gate: в том же окне
  оставались редкие короткие пики выше `50%`, поэтому следующий анализ должен
  оставаться вокруг FFmpeg input options, socket buffers, start/reconnect waves
  и per-thread native read/write CPU;
- для production-узлов с сотнями RTSP/TCP потоков `irqbalance` должен быть
  установлен, включён и активен:

```bash
apt-get install -y irqbalance
systemctl enable --now irqbalance
systemctl is-active irqbalance
```

Проверено 2026-04-30 на `video-server.freedom1.ru`:

- `ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none` уже включен и остается
  обязательным production-tuning для отключения BEAM scheduler busy-wait;
- `SESAME_DVR_SEGMENT_INDEX_RECONCILE_CHECK_MS=60000` применен через
  systemd override вместо default `10000`;
- после restart все `791` enabled streams снова `running`, `restarting=0`;
- BEAM profile снизился примерно с `9.5-9.8M reductions/sec` до
  `4.3-4.6M reductions/sec`; общий OS CPU `beam.smp` изменился слабо
  (`~711%` -> `~702%` на 20-секундном `/proc` sample), потому что основная
  нагрузка процесса сейчас находится в native FFmpeg threads внутри
  `ffmpeg_nif`.
- после `SegmentWatcher` camera-name cache и индекса камер в `Config.Store`
  light/detailed BEAM profile показал примерно `3.1-3.4M reductions/sec`.
  `Config.Store` упал примерно до `65k reductions/sec`, `SegmentWatcher` до
  `193k reductions/sec`; общий OS CPU остался шумным из-за native FFmpeg.
- проверка старого RTMP/SRS publish на production показала, что постоянная
  публикация без viewers была лишней нагрузкой на native CPU/network. После
  перехода на native WHEP этот контур удалён из активного runtime.

Проверено 2026-05-01 на `video-server.freedom1.ru`, commit `cef11301aa60`:

- сервис обслуживал `900` streams, из них `792` enabled/running; `ffprobe`
  процессов не было; MP4/JPG preview generation теперь идёт через native
  `ffmpeg_nif` helpers, без CLI fallback;
- 30-секундный `/proc` sample показал `beam.smp` около `694%` CPU; ingest
  profile по `792` native ingest threads объяснил около `597%` CPU, то есть
  основная нагрузка остается внутри native ingest, но BEAM control plane снова
  заметен;
- light BEAM profile показал около `8.5M reductions/sec`; detailed profile
  отнес основную часть к `SegmentIndex`: примерно `7.5-7.8M reductions/sec`
  (`~92%` BEAM reductions). Это уже не похоже на `Config.Store` lookup hot path
  или частый fallback polling: текущий главный BEAM hot path — обработка
  event-driven per-segment updates в `SegmentIndex`;
- `SegmentWatcher` остался примерно `204-211k reductions/sec`, `Config.Store`
  примерно `58-59k reductions/sec`, `FFmpegRunner` примерно `86k
  reductions/sec`; это подтверждает, что camera-name cache в watcher и индекс
  `%{name => camera}` в `Config.Store` не являются текущим главным bottleneck;
- `FFprobeStore` был около `117k reductions/sec`; `/api/streams` отвечал без
  timeout, фоновых `ffprobe` запусков не было. Cache содержал `868` записей:
  `794 ok`, `74 error`; `291` успешная запись была заполнена новым
  `libavformat` runtime path, старые успешные ffprobe-записи не перетирались;
- ingest profile показал суммарно около `30k packets/sec`; stage counters
  `inputReadMsPerSecond` отражают wall time ожидания `av_read_frame`, а не CPU,
  поэтому для CPU-разложения сейчас надежнее использовать per-thread CPU из
  ingest profile, а stage counters читать как индикатор блокировок/latency.

Проверено 2026-05-01 на `video-server.freedom1.ru`, commit `08f42a39a502`:

- реализован lazy sync для `SegmentIndex.recent_hour_entries`: монотонный
  append сегмента больше не переписывает per-hour list на каждый segment close.
  Source of truth для live/range hot reads остается `entries_array`, а
  `recent_hour_entries` синхронизируется перед slow path: out-of-order insert,
  hour rotation, incremental refresh/reconciliation;
- после deploy все `792/792` enabled streams вернулись в `running`,
  `restarting=0`, `ffprobe` процессов не было;
- BEAM profile до изменения: `SegmentIndex` около `7.5-7.8M reductions/sec`,
  общий BEAM около `8.1-8.5M reductions/sec`;
- BEAM profile после изменения: первый срез `SegmentIndex` около
  `2.86M reductions/sec`, общий BEAM около `3.5M reductions/sec`; повторный
  срез показал `SegmentIndex` около `3.21M reductions/sec`, общий BEAM около
  `3.82M reductions/sec`;
- 30-секундный `/proc` sample после изменения показал `beam.smp` около `527%`
  CPU против около `694%` на предыдущем срезе. Абсолютные OS CPU числа шумные
  из-за разной активности камер, но снижение BEAM reductions устойчивое.

Проверено 2026-05-01 на `video-server.freedom1.ru`, commit `6f0d3bc0135e`:

- direct apply `SegmentIndex.segment_created/3` без очереди оказался хуже:
  production profile на commit `fd44672ba3e3` показал рост `SegmentIndex` до
  `~7.0M reductions/sec`, поэтому event batching через
  `pending_segment_paths`/`:apply_pending_segment_paths` был возвращен;
- оставлена оптимизация `hour_metadata`: на каждый segment append индекс теперь
  только помечает hour dirty, а filesystem `stat` dirty hour-директорий делает
  пачкой после накопления достаточного числа append-событий или на slow paths.
  Это убирает per-segment `File.stat` из hot path;
- после deploy на `6f0d3bc0135e` сервис был `active`, `ffprobe` процессов не
  было, `792/792` enabled streams вернулись в `running`;
- BEAM profile после исправления: первый срез показал общий BEAM около
  `1.75M reductions/sec`, `SegmentIndex` около `1.18M reductions/sec`;
  повторный срез показал общий BEAM около `2.51M reductions/sec`,
  `SegmentIndex` около `1.93M reductions/sec`. Это ниже предыдущего устойчивого
  уровня после lazy recent view (`~3.5-3.8M` общий BEAM и `~2.86-3.21M`
  `SegmentIndex`).

Проверено 2026-05-03 на `video-server.freedom1.ru`, commit `b91eba725924`:

- отдельный `sesame-dvr-onvif.service` обслуживал `522` desired collectors,
  примерно `480` running; ONVIF RSS был около `0.26 GB`;
- 5-секундный BEAM reductions sample показал главный ONVIF hot path не в
  PullMessages/httpc, а в `Onvif.EventStore`: один процесс делал около `104M`
  reductions и находился в `prim_file.read_line_1/4`;
- причина: `EventStore.append/3` после каждого сохранённого события запускал
  `trim_file/2`, а тот полностью перечитывал JSONL файл событий камеры и
  переписывал его. При сотнях collectors это превращало append одного события в
  O(size_of_file) работу.

Актуальные follow-up:

- выделить ONVIF collector runtime в отдельный OS service без отдельного
  репозитория: тот же release запускается с `SESAME_DVR_ROLE=dvr` для DVR/web
  и с `SESAME_DVR_ROLE=onvif` для PullPoint collectors. Первый шаг реализует
  раздельные `beam.smp` процессы и independent restart ONVIF без остановки
  потоков; следующий production A/B должен проверить CPU/RSS через
  `systemctl status`, `systemd-cgtop`, `/proc/<pid>/stat` и сравнить UI/API
  поведение массовых start/stop сборщиков.
- повторить large-runtime profile после каждого изменения `ffmpeg_nif`;
- держать problematic cameras в отдельном списке и исключать их из CPU A/B;
- проверять memory plateau только на clean window без start/stop churn;
- при новом росте RSS сравнить allocator tunables или изоляцию ingest в worker
  process.
- если после throttled trim ONVIF всё ещё заметен в BEAM profile, следующий шаг
  не обязательно сразу PostgreSQL/ClickHouse: сначала проверить day-sharded JSONL
  (`onvif-events/<device>/<YYYY-MM-DD>.jsonl`) или SQLite/PostgreSQL индекс по
  `(device_id, unix_ms)` для `list/timeline`.
- `SegmentIndex` native fast path добавлен в `sesame_dvr_native`:
  `scan_hour_entries`, `segment_entry_from_path`, timestamp/path parsing и
  `RangeBuilder.from_entries` могут выполняться через dirty NIF с fallback на
  Elixir (`SESAME_DVR_SEGMENT_INDEX_BACKEND=elixir` отключает native path).
  Synthetic A/B
  2026-05-07 на `rbt.rosintek.net` показал, что compatibility совпала, initial
  refresh ускорился `4402 ms -> 497 ms`, `ranges` p99 улучшился
  `15968 us -> 11653 us`, memory after benchmark снизилась `4.7 MB -> 2.1 MB`.
  Но `live_entries`/`entries_in_range` в steady-state synthetic profile не
  ускорились. Вывод: common native core полезен для bulk refresh/range/RSS, но
  главный live-runtime cost всё ещё находится в per-segment GenServer/message
  path множества `SegmentIndex` процессов, а не только в pure parse/range
  batch-операциях.
- следующий BEAM-кандидат после native scan/ranges: снизить число и стоимость
  сообщений/timers в hot path. Direct apply без очереди проверен и ухудшил
  профиль; configurable apply coalescing delay тоже проверен и не подтвердился.
  Текущая правка убирает forced `:hibernate` после каждого
  `:apply_pending_segment_paths` и заменяет нулевой `Process.send_after/3` на
  обычный self-message, чтобы активные stream indexes не создавали timer object
  и не проходили wake/sleep цикл на каждый сегмент. Для контроля RSS оставлен
  delayed heap shrink через `SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_*`; старого
  snapshot flush больше нет.
- `ArchiveIndexQueue` теперь debounce-ит сброс pending hour-index updates в
  `global_segment_catalog.term`: `.hour_index*.term` остаётся immediate source
  of truth, а global catalog пишется после idle delay
  `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS` или не позже
  `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS` при постоянном ingest.
  Production A/B: сравнить `ArchiveIndexQueue` reductions/sec и частоту
  изменения `/var/dvr/.sesame-dvr/global_segment_catalog.term` до/после.
- Не считать `ArchiveIndexQueue.hour_flush_delay_ms` практичной оптимизацией
  для node1-режима 12 volumes / 8s segments. Этот delay coalesce-ит только
  повторные регистрации одного `{volume,camera,hour}`, а в round-robin по 12
  томам тот же ключ повторяется примерно через 96s. Малые значения вроде
  5-10s не уменьшают число `.hidx` pwrite и только добавляют lag HourIndex;
  возвращаться к этому месту имеет смысл только для single-volume/sticky-camera
  layout, startup/reconnect bursts или сознательно больших задержек.
- для обычного live append одного сегмента в конец `.hour_index*.term`
  `HourIndex` больше не вызывает native `RangeBuilder.from_entries`: новый
  single-segment range строится напрямую и merge-ится с последним range. NIF
  остаётся для rebuild, replace/out-of-order и multi-segment cases. Цель -
  снизить `ArchiveIndexQueue` reductions/sec на production runtime с сотнями
  потоков.
- `Retention.Cleaner` больше не делает полный `list_hour_dirs` по дереву
  каждой камеры на обычном cleanup tick. Для explicit storage список часов на
  удаление строится из per-volume `global_segment_catalog.term`: полностью
  истекшие часы определяются по hour key, частично истекший boundary hour
  проверяется по summary и `.hour_index*.term`. Список файлов внутри часа
  берётся из hour-index и этот же index обновляется после удаления. Полный
  filesystem scan оставлен только как fallback для отсутствующего/битого
  catalog или камеры, которой ещё нет в catalog; исторически stale hour-index
  чинится явным rebuild, а не сканом на каждом cleanup tick.
- для retention boundary hour добавлен fast path удаления префикса сегментов:
  когда cleanup удаляет старые файлы с начала hour-index, `summary.ranges`
  больше не пересчитывается по всем оставшимся сегментам часа, а подрезается
  от timestamp первого оставшегося сегмента. Out-of-order/non-prefix удаления
  остаются на старом безопасном полном пересчёте.

Главные кандидаты на оптимизацию после профиля `sesamedvr-node1`
2026-06-13:

1. `RawFileIO.pwrite` всё ещё держит BEAM DirtyIO почти заполненным. Live
   срезы при 970+ потоках показывали `pwrite` примерно `4.9-10.4 s/s wall`,
   avg около `49 ms`, при этом `index_write wait` в `NativeIoGateway` был
   около нуля. Это означает, что узкое место не в ожидании permit, а в том,
   что маленькие `.hidx/.cidx` записи физически выполняются на BEAM dirty IO
   scheduler-ах. Первый practical slice: после получения
   `DiskIoScheduler`/`NativeIoGateway` permit быстро копировать pwrite-batch и
   отдавать его в native worker pool, а BEAM-процессу ждать result message.
   Fairness и gateway `held` accounting при этом сохраняются, но DirtyIO pool
   перестаёт быть местом ожидания диска. Размер pool задаётся на старте через
   `SESAME_DVR_RAW_FILE_IO_WORKERS`, default `16`.
   - 2026-06-13: кодовая проверка показала, что этот practical slice уже
     реализован: `RawFileIO.pwrite` идёт через
     `nif_raw_file_pwrite_async`/`SESAME_DVR_RAW_FILE_IO_WORKERS`, а BEAM ждёт
     result message. Поэтому дальнейшая оптимизация должна уменьшать частоту
     `.hidx/.cidx` patch/write или искать лишние read/stat/ls вокруг этих
     операций, а не повторно переносить pwrite в native.
2. `RawFileIO.regular?/exists?/ls` остаются дорогими hot-path проверками.
   Live срезы показывали `regular` до `~4.2 s/s`, `exists` до `~6.1 s/s`,
   `ls` до `~2.1 s/s`. Следующий шаг: убрать redundant target/index
   existence checks из archive/index/materializer paths, где факт существования
   уже известен из layout/cache/protocol или может быть обработан как нормальная
   ошибка записи.
   - 2026-06-13: убран `RawFileIO.regular?(cidx_path)` preflight из
     `CameraIndex` writer/materializer/read paths. `.cidx` теперь пробуется
     напрямую через open/read/patch; missing/corrupt остаётся штатным fallback
     сигналом.
   - 2026-06-13: после обновления на `631e0f53062e` live `RawFileIO` показал
     около `106 read ENOENT/s` по `pathClass=hour_index`. Причина: writer-only
     `HourIndex.load/2` строил unchecked пару кандидатов `.hidx + legacy .term`
     и продолжал читать отсутствующий `.term` даже после успешной загрузки
     `.hidx`. Исправлено stop-on-first-success: legacy `.term` остаётся
     fallback для runtime migration, но не читается на каждом segment close при
     рабочем `.hidx`.
   - 2026-06-14: дефолтная validation `CameraIndex.load/3` теперь следует
     runtime-настройке `retention_filesystem_fallback_enabled`. Когда fallback
     выключен, CameraIndex доверяет индексам и не делает `ls` hour-directory
     только для проверки placements; repair/audit paths могут явно передать
     `validate_loaded_placements: true`.
3. `CameraIndexMaterializer` тратит заметный BEAM CPU на orchestration:
   `Task.async_stream`, per-slice merge stats, map updates и lifecycle workers.
   В профиле он давал до `~1.1M reductions/s`. После стабилизации IO нужно
   заменить per-slice task churn на постоянный worker pool с per-volume queues
   и более дешёвым ack/stat path.
   - 2026-06-14: первый slice выполнен: per-slice `Task.async_stream` заменён
     на постоянный worker pool внутри `CameraIndexMaterializer`. Внешняя
     семантика slice/flush сохранена: GenServer ждёт завершения slice,
     успешные камеры ack-аются независимо, первая ошибка возвращается наружу,
     статистика worker chunks суммируется как раньше. Следующие шаги: отдельные
     per-volume queues и удешевление ack/stat path.
   - 2026-06-14: убрана лишняя orchestration work в обычном slice:
     `materialize_slice` больше не делает второй `interleave_keys_by_volume`
     перед dispatch в workers, а trace payload для каждого hour delta строится
     только когда `TraceRegistry` реально включён. Это сохраняет семантику
     worker fairness/trace, но не держит disabled diagnostics в hot path.
4. `DiskIoScheduler` остаётся заметным BEAM consumer из-за rich accounting на
   каждый grant/release и выборки следующего waiter. В профиле это было около
   `0.9M reductions/s`. Оптимизация: держать counters агрегированными,
   периодически materialize snapshot для Dashboard, а не обновлять тяжёлые
   структуры на каждое событие.
   - 2026-06-14: выбор следующего waiter уже переведён на one-pass scan без
     построения grantable-list и `sort_by` на каждый permit. Weighted fairness
     сохранён через `lane_grants / weight`, `priority` оставлен только
     tie-breaker, чтобы lower-priority materializer/delete lanes не исчезали за
     постоянно refilled high-priority lane.
5. Detailed Dashboard profiling сам становится нагрузкой. `beam_profile`
   через полный `Process.info/2` scan виден как `Playback/API` в профиле.
   Detailed diagnostics должны оставаться manual-refresh/debug-only и не
   попадать в regular polling.
   - 2026-06-14: Dashboard regular polling оставлен лёгким
     (`STATUS_SNAPSHOT_URL` без `debugDiagnostics`, `retentionWalDebug`,
     `retentionDetails`). Native IO Gateway, RawFileIO и Retention/WAL секции
     теперь берутся из ручного debug snapshot по кнопке, чтобы автообновление
     графиков само не создавало storage/debug load.
   - 2026-06-14: `TraceRegistry` защищён от самоуничтожения диагностикой:
     события больше не отправляются через `cast`, когда mailbox registry уже
     выше лимита, `snapshot/capture_next` различают `timeout`, `overloaded` и
     `not_running`, а `clear` стал recovery-операцией и может сбросить забитый
     registry без ожидания хвоста mailbox. HTTP trace-control endpoints
     оставлены доступными независимо от global debug flag, потому что они нужны
     именно для аварийной очистки и ручного capture.
- `NativeIoGateway`: вынести запись/удаление storage IO в единый native
  scheduler, через который монопольно проходят и native ingest writes, и BEAM
  metadata/delete/index jobs. Цель - убрать конкурирующие независимые IO
  контуры, где `ffmpeg_nif` пишет сегменты напрямую, а BEAM параллельно пишет
  индексы и удаляет файлы через свои очереди.

  Целевая модель:

  - один `NativeIoGateway` владеет lanes по `volume_id`/mountpoint;
  - для каждого volume есть отдельная bounded queue и лимиты active workers,
    in-flight bytes и queued bytes;
  - есть global queue и глобальные лимиты, чтобы 1000 native ingest threads не
    могли одновременно продавить filesystem;
  - классы операций имеют явные приоритеты:
    `archive_write`, `archive_commit_rename`, `index_write`, `delete_file`,
    `delete_dir`, `repair_background`;
  - native ingest thread не делает `write(2)` сам: он открывает segment writer
    через gateway, отправляет chunks в bounded queue и получает backpressure,
    если lane или global budget заполнены;
  - BEAM `DiskIoScheduler` на первом этапе становится adapter'ом к
    `NativeIoGateway`, а потом постепенно теряет собственные direct file
    operations для hot storage paths;
  - `rename`/commit операций должны иметь более высокий приоритет, чем bulk
    deletes и background repair, чтобы не держать готовые сегменты в tmp дольше
    необходимого;
  - delete jobs из retention/orphan cleanup должны идти через тот же gateway и
    уважать per-volume pressure, а не создавать отдельную IO конкуренцию.

  Минимальный rollout slice:

  1. Реализовать `NativeIoGateway` только для `archive_fmp4_direct` data writes:
     per-volume lanes, bounded queued bytes, max in-flight bytes, backpressure
     wait metrics.
  2. Оставить BEAM index/delete path без изменений и проверить, снижается ли
     CPU/IO storm при 900-1017 streams.
  3. Перенести `archive_commit_rename` в gateway как high-priority op.
  4. Перевести BEAM `DiskIoScheduler` index writes на gateway adapter.
  5. Перевести retention/delete queue file/dir deletes на gateway adapter.
  6. После стабилизации удалить обходные direct storage writes из hot paths.

  Текущий rollout state на 2026-06-10:

  - `archive_fmp4_direct` data writes уже берут permit в `NativeIoGateway`;
  - `archive_commit_rename` уже берёт permit в `NativeIoGateway`; gateway
    больше не использует strict priority, а распределяет permits по весам:
    `archive_write` получает максимальную долю, но `archive_commit`,
    `index_write`, delete и repair/background не голодают бесконечно;
    commit/rename учитывается как bounded metadata work, а не как полный размер
    MP4-сегмента, чтобы несколько готовых сегментов не съедали весь data-write
    byte budget;
  - BEAM index lanes (`archive_index_hour`, camera/volume materializers,
    `retention_index`) идут через `DiskIoScheduler` adapter в native gateway.
    Сам `DiskIoScheduler` теперь тоже не использует strict priority при выборе
    следующей lane: он распределяет grants по lane weight и оставляет priority
    только tie-breaker'ом. Это нужно, чтобы непрерывная high-priority BEAM lane
    не скрывала materializer/delete work ещё до входа в `NativeIoGateway`;
  - retention `delete_file`/`delete_dir` lanes также берут native gateway
    permit через тот же adapter, поэтому физическое удаление больше не обходит
    общий pressure gate;
  - `RawFileIO` использует native syscall backend как основной путь: после
    получения `DiskIoScheduler`/`NativeIoGateway` permit write/append/rename/
    unlink/rmdir и `rm_rf` batch выполняются в dirty IO NIF. BEAM fallback
    остаётся только как аварийная совместимость при недоступном native module,
    а не как runtime/env режим. Это не меняет fairness model: scheduling и
    weights остаются в `DiskIoScheduler`/`NativeIoGateway`;
  - preview/timelapse file operations идут через `DiskIoScheduler` с BEAM-side
    lanes `:preview`/`:timelapse`, а adapter отправляет их в native class
    `repair_background`. Это сохраняет низкий приоритет background работы и
    одновременно не даёт ей конкурировать с ingest write в обход gateway.
  - В runtime tuning/env доступны лимиты `NativeIoGateway`
    (`global/per-volume active`, `global/per-volume queued`,
    `global/per-volume queued bytes`, `global/per-volume inflight bytes`) и
    веса классов `archive_write`, `archive_commit`, `index_write`,
    `delete_file`, `delete_dir`, `repair_background`. Последний class также
    покрывает preview/timelapse background file operations.
  - В runtime tuning/env доступны и BEAM-side лимиты `DiskIoScheduler`:
    `enabled`, `global/per-volume active`, а также `weight`,
    `max_active`, `max_per_volume` для основных lanes
    (`archive_index_hour`, `camera_index_materializer`,
    `volume_index_materializer`, `retention_index`, `delete_file`,
    `delete_dir`). Hard queue caps остаются на уровне `NativeIoGateway`,
    чтобы не превращать BEAM scheduler в bypass/drop path.

  Метрики, без которых rollout не считается проверенным:

  - per-volume queued bytes, active writes, active deletes, in-flight bytes;
  - queue wait ms p50/p95/max по классам операций;
  - write latency ms p50/p95/max и real `write(2)` bytes/write;
  - backpressure wait ms в native ingest thread;
  - dropped/failed/cancelled ops по классу;
  - Dashboard breakdown: `archive_write`, `commit_rename`, `index_write`,
    `delete_file`, `delete_dir`, `repair_background`;
  - correlation с CPU spikes: starts/reconnect waves, segment close waves,
    DeleteQueue waves, materializer/index waves.

План оптимизации `archive_commit` MP4 patch pipeline:

- Проблема: direct archive close path после `write_trailer()` держит
  `NativeIoGateway` permit класса `archive_commit` и последовательно делает
  несколько полных проходов по tmp fMP4 segment: initial `tfdt` patch,
  video timeline repair, continuous timeline / `mfhd` patch, затем `rename`.
  На 900-1017 streams это может давать заметный `archive_commit HELD`, даже
  когда очередь gateway не является узким местом.
- Текущее назначение patch-pass-ов:
  - initial `tfdt` patch исторически переписывает `baseMediaDecodeTime` от
    первого DTS/PTS segment-а, но normal direct archive path затем всё равно
    запускает continuous timeline pass, который заново переписывает `tfdt` и
    отдаёт итоговый `base_decode_time` для BEAM metadata;
  - video timeline repair чинит только video tracks с duration cap:
    `tfhd.default_sample_duration`, `trun` sample durations и fragment-local
    `tfdt` при плохих source/movenc durations;
  - continuous timeline / `mfhd` patch делает decode timeline непрерывным
    между archive segments и обновляет fragment sequence.
- Реализовано:
  1. В normal direct archive close path убрать initial `tfdt` pass и брать
     `mp4_info` из continuous timeline pass. Static image path оставить как есть.
  2. Добавить runtime/env настройку `direct_archive_video_timeline_repair_mode`
     (`auto`/`always`/`off`). `auto` запускает video timeline repair только
     когда в segment есть video duration cap и уже были packet
     duration/timestamp repairs; `always` сохраняет прежний cap-based repair;
     `off` полностью отключает video timeline repair.
  3. Сохранять один `posix_fadvise(DONTNEED)` только после успешного rename,
     вне `archive_commit` permit.
  4. Вынести per-pass timings в diagnostics/history:
     `tfdtPatch`, `videoTimelinePatch`, `continuousTimelinePatch`, `rename`,
     плюс counters `repairRun`, `repairSkip`, `repairSignal`.
  5. Добавить per-stream override `directArchiveVideoTimelineRepairMode` в
     настройки потока (`default`/`auto`/`always`/`off`), передавать его в native
     ingest opts и показывать в диагностике effective mode source
     (`stream`/`global`).
- Rollout validation:
  - сравнить `archive_commit run/held ms`, `directMp4Patch ms/s`,
    `archive_commit wait`, HLS playback seek/start и recording metadata;
  - отдельно проверить камеры, где раньше были freeze/gap проблемы из-за
    bad video durations, чтобы `video_timeline` short-circuit не отключал
    нужный repair.

План append-friendly `HourIndex`:

- Проблема: текущий `.hour_index.<writer-id>.term` является snapshot-файлом.
  Даже для обычного monotonic append одного нового segment record hot path
  пересобирает Elixir map, сериализует весь индекс часа, пишет tmp-файл и делает
  rename. `CameraIndex` и `VolumeIndex` можно материализовать реже, но
  `HourIndex` обновляется на каждый segment close, поэтому именно здесь
  write amplification критичен.
- Цель: заменить hot archive `HourIndex` storage на append-friendly бинарный
  формат, где новый сегмент стоит маленький append record плюс patch
  superblock/header, а full rewrite нужен только для compaction, repair или
  редких non-append операций.
- Scope первого шага: только durable archive `HourIndex`.
  `CameraIndex`, `VolumeIndex`, preview/timelapse индексы и старый `.term`
  compatibility path не менять в этом slice.
- Формат:
  - файл `.hour_index.<writer-id>.hidx` рядом с legacy `.term`;
  - два fixed superblock slot'а A/B с `magic`, `format_version`,
    `generation`, `committed_offset`, `record_count`, `live_count`,
    `deleted_through_seq`, `created_at_unix`, `updated_at_unix`,
    `from_unix_ms`, `to_unix_ms`, `latest_segment_unix_ms`, `bytes_total`,
    `coverage_bitmap`, flags и checksum;
  - `coverage_bitmap`: 450 bytes, 3600 bits на час, один бит на секунду.
    Границы segment/range округляются до целых секунд (`floor` start,
    `ceil` end). Это достаточно точно для `summary.ranges`/timeline, а
    точный playback path всё равно читает segment records;
  - далее append-only record frames переменной длины: `frame_magic`,
    `frame_len`, `record_type`, `record_version`, `seq`, `payload_crc`,
    `payload`;
  - TLV не использовать. Расширение формата делать через `record_version`:
    reader выбирает явный decoder `decode_segment_v1/1`,
    `decode_segment_v2/1` и т.п.
- `segment_append` payload v1 должен быть ручным binary layout, без
  `term_to_binary`:
  - `unix_ms`;
  - `duration_ms` и флаг exact duration;
  - `size`;
  - `layout`;
  - `init_offset`, `init_length`;
  - `media_offset`, `media_length`;
  - `base_decode_time`;
  - `init_signature` как length-prefixed binary или fixed hash, если для read
    path достаточно hash;
  - `filename` не хранить, если его можно детерминированно восстановить из
    `hour_key` и `unix_ms`; иначе хранить как length-prefixed binary.
- Crash consistency:
  - сначала append record frame с checksum;
  - затем записать новый superblock в неактивный slot A/B;
  - при чтении выбирать валидный superblock с максимальной `generation`;
  - если committed tail повреждён, откатиться к предыдущему валидному
    superblock или проигнорировать неполный хвост.
- Retention:
  - prefix delete старого хвоста должен быть дешёвым: обновить только
    superblock (`deleted_through_seq`, summary fields), без append record и без
    переписывания segment records;
  - prefix delete должен патчить primary `.hidx` writer напрямую. Retention
    tombstone shard не должен быть нормальным путём для `.hidx`: он был нужен
    только snapshot `.term` модели, где удаление одного segment означало rewrite
    всего hour index;
  - non-prefix delete остаётся редким full rewrite `.hidx`. Это не hot path;
  - старые segment records остаются в файле до полного удаления hour directory /
    hourIndex retention-ом.
- Read path:
  - `HourIndex.load/2` читает `.hidx`, если он есть;
  - если найден только legacy `.term`, read path не мутирует диск. Первый
    следующий write этого HourIndex делает full rewrite текущего состояния в
    `.hidx`, после чего normal path больше не использует retention tombstone
    writer-файлы;
  - `HourIndex.load_summary/2` для `.hidx` читает только superblock и строит
    `summary.ranges` из `coverage_bitmap`, без replay segment records;
  - hot writer cache и `HourIndexCache` остаются, но durable append больше не
    требует full snapshot rewrite.
- Pending/in-memory модель следующего шага:
  - добавить `PendingHourIndexQueue` / authoritative workset по ключу
    `{volume_id, camera, hour_key}`;
  - coalesce-ить многократные append/delete одного HourIndex в памяти и
    materialize-ить X самых старых dirty ключей, как сейчас делается для
    `CameraIndexMaterializer` и `VolumeIndexMaterializer`;
  - не писать дополнительные delta/tombstone файлы: durable source для
    восстановимого состояния - segment files плюс primary `.hidx`;
  - full HourIndex cache держать role-aware, а не fixed TTL:
    `:write_head` до конца текущего head hour + grace,
    `:retention_tail` до конца активного tail hour + grace,
    `:dirty_materialization` до successful ack;
  - после истечения роли full `segments` освобождать, оставляя при необходимости
    только compact summary/coverage bitmap для верхних индексов.
- Rollout:
  1. Добавить `HourIndexHidx` module: encode/decode superblock, append frame,
     replay frames, validate crc, legacy map conversion.
  2. Включить read compatibility: `.hidx` preferred, `.term` fallback.
  3. Перевести только `archive_index_hour` monotonic append на `.hidx` append.
  4. Оставить legacy `.term` writer выключаемым compatibility mode'ом до A/B.
  5. Добавить metrics: append bytes/op, header patch ms, replay ms,
     compaction ms, corrupt-tail recoveries, legacy fallback count.
  6. Production A/B: сравнить `index_write HELD`, `archive_index_hour run_ms`,
     ingest CPU и write latency при 900-1017 streams.
- Текущий implementation slice:
  - добавлен `SesameDvr.Storage.HourIndexHidx`;
  - archive `HourIndex.upsert_segments` умеет писать monotonic append в `.hidx`
    без full snapshot rewrite;
  - retention prefix-delete обновляет только `deleted_through_seq` в superblock
    `.hidx` вместо full rewrite;
  - `.hidx` superblock хранит 1-second coverage bitmap, поэтому
    `HourIndex.load_summary/2` восстанавливает `summary.ranges` без чтения
    append-record tail;
  - read path предпочитает `.hidx` рядом с legacy `.term`;
  - legacy `.term` мигрирует в `.hidx` на первой реальной записи, не на чтении;
  - `.hidx` является основным и единственным write-path для `HourIndex`;
    legacy `.term` читается только для runtime migration/compatibility, а
    следующий write переписывает состояние в `.hidx` и ставит старый `.term`
    на удаление;
  - diagnostic API отдаёт `hourIndexHidx` metrics: append/header patch/replay/
    summary-header/rewrite ms+bytes, fallback rewrite count и corrupt-tail
    recoveries; `rewrite.reasons` дополнительно раскладывает full rewrite по
    причинам (`missingHidxFirstWrite`, `mergeModeReplace`, `deleteNonPrefix`,
    `appendExistingError`, `prefixTrimError`, `rebuild`, `repairSummary`,
    `save`);
  - non-prefix mutation пока остаётся full rewrite `.hidx`;
  - retention tombstone shard больше не является нормальным `.hidx` write path;
    его читать можно только для rollback/migration совместимости со старыми
    индексами.

Следующий evolution path: native segment-close index fast path + coalesced
`CameraIndex` patch intents:

- Мотивация: один закрытый archive segment логически меняет ровно один
  `HourIndex` и ровно один `CameraIndex`, но физическая запись этих индексов не
  должна расширять critical media close path. Segment rename остаётся commit
  boundary; `.hidx` является primary индексом segment records, но допускает
  bounded async lag порядка длины segment-а. `.cidx` является derived
  summary/materialized view и не обязан физически патчиться на каждое
  промежуточное состояние живого часа.
- Цель первого шага: при закрытии segment-а в native close path построить новое
  actual-state состояние `HourIndex` и вернуть BEAM готовый `HourIndex`
  summary/metadata result для catalog handoff, но физическую запись `.hidx`
  вынести в native hidx intent queue:
  `native close segment -> rename segment -> update native actual hidx state ->
  enqueue hidx append/create intent -> return`.
  Flusher пишет `.hidx` отдельно через существующий `NativeIoGateway` permit
  class `index_write`, а не через `archive_commit`.
- Граница безопасности rollout: normal ingest hot path больше не ждёт durable
  `.hidx` write. Если native hidx intent нельзя безопасно подготовить (`old
  target request`, corrupt/out-of-order `.hidx`, IO error при cold load), commit
  уходит в sync fallback, но этот fallback тоже должен брать `index_write`
  permit. При crash между rename segment-а и физической `.hidx` материализацией
  допустима потеря последнего ещё не материализованного segment-а; orphan файл
  уйдёт при последующей cleanup/rebuild операции.
- `HourIndex` upsert в этом native fast path должен сразу формировать
  `CameraIndex` patch intent:
  `{volume, camera, hour_key, hour_summary, generation, cidx_path, maybe_slot}`.
  В intent кладётся уже последнее известное состояние summary часа после
  upsert-а `.hidx`; materializer больше не должен заново выяснять, какой
  `HourSummary` надо положить в `.cidx`.
- `maybe_slot` заполняется, если layout/slot для `.cidx` уже известен из
  native/BEAM layout cache. Если slot неизвестен, intent всё равно durable
  enough для очереди: background flusher при обработке intent прочитает/создаст
  `.cidx` header/layout, определит slot и обновит cache. Missing/corrupt/resize
  остаются controlled full rewrite/migration case, а не hot path close case.
- Write flow:
  1. direct ingest закрывает segment и получает final metadata/byteranges;
  2. native close path выполняет rename/commit segment-а и освобождает
     `archive_commit` permit;
  3. native actual `HourIndex` state обновляется in-memory, и физический `.hidx`
     append/create intent кладётся в native queue с ключом `.hidx path`;
  4. тот же native result формирует `CameraIndex` patch intent;
  5. intent кладётся в native/batched queue с ключом
     `{volume, camera, hour_key}`;
  6. close path возвращается без ожидания `.hidx`/`.cidx` physical write;
  7. hidx flusher сериализует writes по `.hidx path`, ограничивает параллелизм
     по volume и пишет через `index_write`;
  8. background flusher берёт latest intent по каждому ключу и делает batched
     `.cidx` patch/write.
- Coalescing rule: очередь `cidx` intents хранит только latest intent по
  `{volume, camera, hour_key}`. Если за один hour пришло несколько segment
  updates, более свежий intent перетирает старый. Это сохраняет смысл `.cidx`
  как materialized latest summary и не платит disk/BEAM cost за промежуточные
  состояния часа.
- Durability/recovery для `cidx` intents:
  - минимальный production-safe вариант: native queue имеет append-only
    volume-local journal с compact/checkpoint. На restart flusher replay-ит
    latest intents и догоняет `.cidx` до последних `.hidx` summaries;
  - если journal повреждён/потерян, `.cidx` считается rebuildable derived data:
    repair/warmup восстанавливает его из `.hidx`;
  - ack intent можно делать только после успешного `.cidx` patch или после
    controlled full rewrite, подтвердившего этот `generation`.
- Backpressure:
  - `.hidx` queue не должна использовать `archive_commit`; для physical writes
    используется существующий `index_write` permit class;
  - `.hidx` intent queue сериализует один `.hidx path`, но может работать
    параллельно по разным volumes;
  - `.cidx` queue может иметь per-volume/global limits, но при pressure должна
    coalesce/update latest intent, а не раздувать очередь одинаковыми
    `{volume,camera,hour}`;
  - если queue переполнена, safe fallback - пометить `{volume,camera}` dirty
    for rebuild/materialization, но не блокировать ingest дольше, чем нужно для
    bounded actual-state update.
- Метрики:
  - [x] `.hidx` native materializer: intent queue pending groups/intents,
    oldest age, flusher running, append/create/append-record/header-patch/
    prefix-trim ms, bytes/op, failures, fallback count. Эти counters отдаются
    через `HourIndexHidx.stats().native.intentQueue`, сохраняются в
    `SystemMetricsHistory` как `hourIndexHidxNativeQueue*` и отображаются в
    Dashboard в `Archive write catalog -> Native hidx queue` плюс в графике
    `HourIndex hidx`;
  - `cidxIntentQueue`: pending keys, replaced intents/sec, journal bytes,
    oldest intent age, flush batch size, flush ms, patch success/error;
  - coalescing efficiency: `intents_received`, `intents_replaced`,
    `cidx_patches_written`, ratio `received / written`;
  - recovery: replay ms, replayed intents, dropped stale intents.
- Открыто после async `.hidx` slice:
  - Retention/DeleteQueue prefix trim уже идёт через native hidx materializer и
    виден как `native.prefixTrim`/`intentQueue`. Остался редкий non-prefix
    delete/replace: он пока остаётся full rewrite compatibility path и может
    конкурировать за тот же `.hidx` только в repair/нестандартных retention
    сценариях.
  - Durable journal для hidx intents сознательно не делаем: контракт допускает
    lag порядка длины segment-а и возможную потерю последнего ещё не
    материализованного segment-а при crash; восстановление идёт через scan/
    repair segment files.
- Статус текущего implementation slice:
  - сделан безопасный partial fast path для hot-path `FileContract ->
    HourIndex.upsert_segments` после archive segment commit;
  - `FileContract.register_archive_segment_group/1` включает
    `fast_summary_append` только для writer-only archive segment registration;
  - `HourIndex.upsert_segments/5` при `fast_summary_append=true`,
    `load_writer_only=true` и обычном write-mode сначала пробует
    `HourIndexHidx.append_segments_fast/5`, не загружая полный HourIndex и не
    пересобирая `segments/ranges` в BEAM;
  - `HourIndexHidx.append_segments_fast/5` разрешает только monotonic append без
    non-prefix tombstones/deleted filenames: append segment frame tail + patch
    superblock/header (`generation`, `committed_offset`, counts, bytes,
    from/to, layout, coverage bitmap), затем возвращает compact
    summary-only `HourIndex` для `HourIndexCache`/catalog handoff;
  - если `.hidx` отсутствует, append не monotonic, есть deleted filenames или
    pwrite падает, код откатывается на прежний full load/merge/save path;
  - добавлена метрика `hourIndexHidx.fastAppend` и regression test
    `fast summary append patches hidx header without loading full hour index`.
  - native `archive_fmp4_direct` target plan теперь передаёт
    `hourIndexWriterId`, а native close path после успешного MP4 patch +
    `rename` создаёт или патчит volume-local `.hidx` прямо внутри close
    transaction boundary;
  - native `.hidx` writer пишет metadata record при создании файла, append
    segment frame, alternate superblock patch и отдаёт compact `HourIndex`
    summary в commit event как `native_hour_index`;
  - `ArchiveTargetBroker` сохраняет `native_hour_index` в segment metadata, а
    `FileContract.register_archive_segment_group/1` при валидном native summary
    не делает повторный `HourIndex.upsert_segments`, а только сбрасывает stale
    writer/header cache и передаёт summary в catalog/materializer handoff;
  - для native-indexed commits `ArchiveTargetBroker` больше не ставит segment
    registration в `ArchiveIndexQueue`: commit shard сразу вызывает
    `FileContract.register_archive_segments/2`, который кладёт latest
    `HourIndex` summary в `HourIndexCache` и append-only
    `CameraIndexDirtyJournal`; `ArchiveIndexQueue` остаётся normal fallback для
    сегментов без native summary/старого target request/live-buffer special
    cases;
  - `CameraIndexDirtyJournal` теперь пишет в durable journal не только dirty
    pointer, но и compact `HourIndex` summary без `segments`; после restart
    replay может восстановить latest `.cidx` intent из journal без повторного
    чтения `.hidx` с диска. Старый v1 journal без summary остаётся
    совместимым и при replay по-прежнему догружается из `HourIndex`;
  - `CameraIndexMaterializer` больше не делает отдельный cache lookup на каждую
    `{volume,camera}` внутри worker loop: slice забирает coalesced deltas
    batch-ом из `HourIndexCache.camera_deltas/2`, после чего каждый worker
    применяет уже готовые intent records. Это уменьшает BEAM orchestration
    вокруг `.cidx` patch, но не переносит сам flusher/ack в Rust;
  - нижний слой `.cidx` patch вынесен в native batch primitive:
    `CameraIndexCidx.patch_hour_changes_batch/2` сначала пробует
    `FFmpegIngest.cidx_patch_batch/1`, а Rust читает active `.cidx`
    header/table, применяет deletes/upserts, пересчитывает summary, пишет
    изменённые 1KB blocks и alternate header без BEAM encode/pwrite loop.
    BEAM full/prepare/write path остаётся fallback при недоступном native NIF
    или ошибке конкретного request;
  - одиночные `.cidx` writes (`patch_hour_changes/7`, full rewrite/migration)
    также переведены с `RawFileIO.pwrite/3` на `RawFileIO.pwrite_batch/2`,
    чтобы даже fallback-path не делал много отдельных BEAM DirtyIO вызовов;
  - retention prefix-delete для `.hidx` больше не делает предварительный
    physical `exists?` gate и не обязан писать header patch из BEAM: он сначала
    отправляет prefix-trim intent в native hidx materializer, который берёт
    actual header из `HIDX_ACTUAL_HEADERS` или с диска и пишет alternate
    superblock через `index_write`; операция видна в native метриках отдельно
    как `prefixTrim` и одновременно учитывается в общем `headerPatch`; если
    native path выключен/недоступен/нет header, остаётся старый rewrite/fallback;
  - добавлен batch `.cidx` intent flusher на BEAM-side:
    `CameraIndexCidx.patch_hour_changes_batch/2` принимает несколько
    `{volume,camera,hour}` intents, coalesce уже выполняется выше в
    `HourIndexCache`, а затем применяет их через native `.cidx` batch primitive
    или BEAM fallback. `CameraIndex.apply_hour_changes_fast_batch_with_stats/1`
    группирует requests по volume, чтобы один raw batch не смешивал разные
    `io_volume` permits, а `CameraIndexMaterializer` теперь применяет worker
    deltas через этот batch path и ack-ает pending только после успешного
    результата;
  - выделен отдельный BEAM-side `CameraIndexIntentFlusher`: materializer теперь
    отдаёт ему `.cidx` requests, flusher считает `received/written/errors` и
    вызывает batch `.cidx` write. Это делает границу будущего native durable
    flusher явной, а не спрятанной внутри worker loop materializer-а;
  - `CameraIndexIntentFlusher` теперь является supervised process. Его
    `flush_requests/2` остаётся синхронной ack boundary для
    `CameraIndexMaterializer`, но сам `.cidx` write выполняется в отдельной
    task, поэтому flusher-process не сериализует все materializer workers.
    Dashboard показывает `running`, active/max-active flushes и batch metrics;
  - старый BEAM fast append остаётся fallback/shadow path для случаев, где
    native не может безопасно приложить append: old target request без local
    plan, invalid/corrupt `.hidx`, out-of-order append, tombstone/deleted
    filenames, IO error.
- Что это ещё не закрывает:
  - `.cidx` intent пока durability/coalescing получает через существующий
    BEAM-supervised `HourIndexCache` + `CameraIndexDirtyJournal` поверх
    `RawFileIO/native file ops` и native `.cidx` patch primitive, а не через
    отдельный native background flusher; это уже убирает повторный `HourIndex`
    upsert, disk read на replay нового journal-format и `ArchiveIndexQueue` из
    native-indexed normal path, но ещё оставляет BEAM commit handoff и
    BEAM-side `CameraIndexIntentFlusher` вместо native durable background
    flusher;
  - `.hidx` native metrics append/create/headerPatch/prefixTrim/fallback уже
    есть; следующий diagnostic критерий - на live нагрузке проверять, что
    `intentQueue.pendingGroups/pendingIntents/oldestQueuedMs` не растут
    монотонно, а `fallbacks`/BEAM `rewrite` остаются около нуля;
  - если захотим убрать последний BEAM handoff, отдельная native/batched
    durable queue для `.cidx` intents с replay/ack/compaction всё ещё не
    реализована;
  - Retention/DeleteQueue mutations `.hidx` доведены до native materializer
    только для prefix trim. Non-prefix delete/replace пока остаётся full
    rewrite compatibility path и всё ещё может конкурировать с archive commit
    за один hour-index при редких non-prefix сценариях.
- Rollout status:
  1. [x] Native API для `.hidx` append/create/superblock patch из close path
     добавлен, BEAM writer оставлен fallback/compatibility path.
  2. [x] Native close path возвращает compact `HourIndex` summary result;
     `FileContract` принимает его как already-indexed segment registration и
     передаёт дальше в catalog/materializer handoff.
  3. [x] `.hidx` physical write вынесен в native intent queue с per-path/per-volume
     serialization и counters.
  4. [x] Retention prefix trim отправляется в native hidx materializer.
  5. [ ] Отдельная native durable `.cidx` intent queue с replay/ack/compaction
     остаётся future work; текущий production slice использует BEAM-supervised
     `HourIndexCache`/`CameraIndexDirtyJournal` и native `.cidx` batch patch.
  6. [ ] Non-prefix `.hidx` delete/replace остаётся full rewrite fallback; трогать
     только если live metrics покажут заметные rewrite spikes.

Preview index `.pidx` / native preview path:

- Current implementation:
  - `PreviewHourIndex` primary disk format теперь `.preview_index*.pidx`.
    Legacy `.preview_index*.term` читается только как fallback/migration input.
  - `PreviewCameraIndex` primary disk format теперь `.preview_camera_index*.pidx`.
    Legacy `.preview_camera_index*.term` читается только как fallback/migration
    input.
  - `.pidx` хранит dual superblock header (`generation`, active slot,
    `committed_offset`, `record_count`, crc) и append-only term records. Rebuild
    / first migration пишет snapshot record; normal preview upsert пишет append
    record + alternate-superblock header patch.
  - Физический write/append идёт через `RawFileIO` с `io_lane: :preview`, то
    есть через существующий `DiskIoScheduler` + `NativeIoGateway` raw/native IO
    path. Старый full `.term` rewrite в normal preview upsert-path убран.
- `.pidx` сейчас хранит:
  - snapshot records для rebuild/migration;
  - hour preview upsert records (`jpg/mp4`, relative path, unix_ms, bytes,
    mtime, source segment metadata);
  - camera preview `upsert_hour` records;
  - camera preview `delete_hours` tombstone records.
- Native boundary:
  - done: physical `.pidx` write/append/header patch проходит через native
    RawFileIO / `NativeIoGateway` raw path;
  - done: BEAM legacy `.term` read остаётся только fallback/runtime migration
    path;
  - pending: dedicated native preview-index intent queue, если live metrics
    покажут, что BEAM-side record materialization или pidx read replay стали
    bottleneck.
- Метрики для rollout:
  - available now: `RawFileIO` source/path breakdown по
    `preview_pidx_snapshot`, `preview_pidx_append`, `preview_hour_index_load`,
    `preview_camera_index_load`;
  - pending: отдельные `.pidx` append/headerPatch/rewriteFallback ms,
    bytes/op, ops/sec, failures;
  - pending: preview index queue pending groups/intents, oldest age,
    coalescing ratio;
  - preview cache hit/miss/expired плюс `safe_ls` calls после rollout должны
    стремиться к нулю на steady-state preview generation.

Live-only buffer optimizations for `archiveEnabled=false`:

- [ ] `P0`: добавить отдельные runtime/env настройки для live-only buffer:
  - `live_buffer_mode`: `disk` или `memory`;
  - `live_segment_duration_ms`: длительность live-only segment-а отдельно от
    архивного `segment_duration`;
  - `live_segment_count`: число segment-ов в live ring.
  Для `archiveEnabled=false + disk live-buffer` эти настройки управляют
  текущей записью временных fMP4 segment-ов на диск. Для
  `archiveEnabled=false + memory live-buffer` native пишет fMP4 segment payload
  в память `SegmentIndex` через memory AVIO, а HLS/read path отдаёт payload из
  hot-entry без tmpfs-файлов. После restart memory live-buffer пустой до новых
  segment-ов; filesystem scan для восстановления memory live не нужен.
- [ ] `P1`: добавить опцию тонких настроек `reuse live-buffer files instead of
  delete` для disk live-buffer. Для stale segment-а, который уже удалён из
  `SegmentIndex`/playlist, допустима схема `old final -> new final -> truncate
  + write in place`, потому что новый final path не публикуется до успешного
  close/trailer/commit. Если запись/commit падает, path остаётся
  непубликованным и должен быть удалён фоновой live-buffer cleanup-задачей.
- [ ] `P1`: не дёргать `ArchiveTargetBroker` на каждый segment для
  `archiveEnabled=false`. Native должен использовать локальный
  `ArchiveTargetPlan`/target cache и строить следующие target path сам; Broker
  нужен только когда local plan недоступен или после явного изменения storage
  policy/config.
  4. Включить background `.cidx` flusher в shadow mode: сравнивать результат с
     текущим `CameraIndexMaterializer`, но read path ещё оставлять на старом
     `.cidx`.
  5. Переключить production на `hidx native direct + cidx intent flusher`,
     отключив old changed-hour materializer для normal ingest path. Retention
     deletes/repair остаются отдельными producers patch/delete intents.
  6. После canary удалить лишнюю BEAM orchestration вокруг normal live-head
     `CameraIndexMaterializer`, оставив repair/rebuild/depth-resize paths.
- Важное архитектурное правило: `.hidx` fast path оптимизируется на минимальную
  latency и durability; `.cidx` fast path оптимизируется на coalescing latest
  state. Нельзя снова превратить `.cidx` в синхронный write-on-every-segment
  hot path, иначе мы возвращаемся к удвоению metadata write на каждый segment.

План fixed-slot `CameraIndex`:

- Проблема: текущий `.camera_index.<writer-id>.term` является snapshot-файлом.
  Даже если `CameraIndexMaterializer` меняет один `HourSummary`, `CameraIndex`
  пересобирает map `hours`, сериализует весь индекс, пишет tmp-файл и делает
  rename. При постоянном ingest это превращает дешёвую материализацию
  `HourIndex -> CameraIndex` в metadata rewrite amplification.
- Наблюдение: durable `CameraIndex` по сути состоит из `CameraSummary` и
  ограниченного retention window массива `HourSummary`. Горизонт заранее
  известен из глубины архива потока, поэтому формат не обязан быть append-log.
- Цель: заменить hot archive `CameraIndex` storage на fixed-slot бинарный
  формат `.camera_index.<writer-id>.cidx`, где обновление одного часа стоит
  `pwrite` одного fixed `HourSummary` block плюс patch маленького header/table,
  а full rewrite нужен только при смене глубины архива, repair или migration.
- Scope первого шага: только durable archive `CameraIndex`.
  `VolumeIndex`, preview/timelapse indexes и legacy `.term` compatibility path
  остаются.
- Формат:
  - файл `.camera_index.<writer-id>.cidx` рядом с legacy `.term`;
  - два fixed header/superblock slot'а A/B с `magic`, `format_version`,
    `generation`, `capacity`, `retention_hours`, `created_at_unix`,
    `updated_at_unix`, `camera_summary`, `active_slot_count`,
    table checksum и body checksum;
  - table фиксированной длины на `capacity` entries. Entry хранит:
    `state` (`empty`/`present`/`deleted`), `epoch_hour`, `block_index`,
    `hour_generation`, `block_crc`, `from_unix_ms`, `to_unix_ms`,
    `latest_segment_unix_ms`, `segment_count`, `bytes`,
    `retention_pending`;
  - после header slots идут `capacity` fixed `HourSummary` blocks;
  - `hour_key`, `hour_path` и `index_file` не хранить строками в hot block:
    `hour_key` восстанавливается из `epoch_hour`, `hour_path` из
    `segments/<camera>/<hour_key>`, `index_file` из writer id;
  - ranges хранить не как list, а как 1-second coverage bitmap на час
    (`3600 bits = 450 bytes`), как в `.hidx`. На load список ranges
    восстанавливается из bitmap;
  - block payload хранится ручным fixed binary layout с `block_crc`, без
    `term_to_binary`.
- Slot allocation:
  - `capacity = retention_hours + warm_tail + safety`, например
    `retention_hours + 4` или `ceil(retention_hours * 1.1)`;
  - capacity считается для каждого `{volume,camera}`, не делится на число
    volumes, потому что каждый volume может иметь summary почти для каждого
    часа retention horizon;
  - table хранит явное соответствие `epoch_hour -> block_index`;
  - если час уже есть в table, обновляется его block in-place;
  - если час новый, берётся первый `empty` block, а если таких нет — первый
    `deleted` block;
  - если свободного block нет, это resize case: выполнить controlled full
    rewrite с большим capacity или fallback `.term`.
- Crash consistency:
  - сначала `pwrite` изменённых `HourSummary` blocks;
  - затем записать новый header в неактивный A/B slot;
  - при чтении выбирать валидный header с максимальной `generation`;
  - если header указывает на block с неверным crc, считать файл повреждённым и
    fallback на legacy `.term` или rebuild по `HourIndex`.
- Изменение глубины архива:
  - `capacity` считается immutable свойством конкретного `.cidx`;
  - если retention depth/archive depth изменился, один раз сделать full rewrite:
    прочитать `.cidx` или fallback `.term`, отбросить часы вне нового окна,
    построить новый fixed-slot layout, записать tmp `.cidx`, rename;
  - после rewrite hot path снова работает patch/update blocks без resize.
- Durable delete intents:
  - при уменьшении глубины архива перед full rewrite записать durable intent
    для часов, выпавших из нового окна, в volume-local journal, например
    `.retention_delete_intents/<camera>/<hour>.term`;
  - intent хранит `volume_id`, `camera`, `hour_key`, `hour_path`, `reason`,
    `cutoff_unix_ms`, `created_at_unix_ms`, `camera_index_generation`;
  - `Retention.Planner` читает эти intents как дополнительный source работы и
    ставит удаление в обычную `DeleteQueue` через существующие budgets/priority;
  - intent ack/delete выполняется только после успешного физического удаления,
    чтобы аварийный перезапуск не терял pending deletions.
- Read path:
  - `CameraIndex.load/3` читает `.cidx`, если он есть и валиден, иначе fallback
    на legacy `.term`;
  - `CameraIndex.summary/3`/`VolumeIndexMaterializer` могут читать только header
    без materialize full hours map;
  - `recording_status` и playback path получают привычный `%{hours: ...}` после
    reconstruct из blocks, поэтому внешний contract не меняется.
- Write path:
  - `CameraIndex.rebuild/save` пишет `.cidx` full layout;
  - `CameraIndex.apply_hour_changes_with_stats` применяет changed hours как
    patch: block writes + inactive header patch;
  - при unsupported mutation/collision/corrupt state выполняется controlled
    full rewrite, а не silent fallback с потерей данных.
- Rollout:
  1. [x] Добавить `SesameDvr.Storage.CameraIndexCidx`: encode/decode header,
     fixed blocks, bitmap ranges, full rewrite, patch changes, stats.
  2. [x] Включить read compatibility: `.cidx` preferred, `.term` fallback.
  3. [x] Перевести `CameraIndex.save/rebuild` на `.cidx` full rewrite.
  4. [x] Перевести `CameraIndex.apply_hour_changes_with_stats` на patch-update.
  5. [x] Добавить metrics: full rewrite ms/bytes, block patch ms/bytes,
     header patch ms, load header/full ms, fallback/collision/corrupt counts.
  6. [x] Добавить Dashboard/API `cameraIndexCidx` stats и production A/B:
     `camera_index_materializer run_ms`, `index_write HELD`, ingest CPU,
     write latency, recording_status correctness.
  7. [x] Добавить runtime/env control для capacity safety:
     `SESAME_DVR_STORAGE_CAMERA_INDEX_CIDX_SAFETY_HOURS`. Capacity horizon
     `.cidx` берётся из `retentionDays` конкретной камеры.
  8. [x] Сделать `.cidx` основным и единственным write-path для `CameraIndex`.
     Legacy `.term` остаётся только read fallback для runtime migration.
- Осталось не закрыто по `CameraIndex .cidx`:
  - [ ] реализовать durable delete intents для resize/depth-shrink case.
    Сейчас это зафиксировано как design contract выше, но кода
    `.retention_delete_intents/<camera>/<hour>.term` ещё нет. Пока глубина
    архива не меняется, hot path `.cidx` работает без этого механизма.
  - [ ] после default-on rollout на production проверить, что
    `cameraIndexCidx.rewrite` быстро уходит в ноль после первичной миграции,
    `patch` становится основным путём, а `fallbackRewriteCount`,
    `corruptCount` и `collisionCount` остаются нулевыми.

Архитектурная идея: hash-local/global metadata indexes:

- Статус: только идея для оценки и отдельного design review. Не реализовывать
  автоматически в рамках текущих hotfix-ов `hidx/cidx`.
- Наблюдение из production: при текущей схеме `CameraIndex` volume-local,
  то есть для камеры, пишущей на 12 volumes, существует до 12 отдельных
  `.cidx` файлов `{volume,camera}`. При segment duration `8s` конкретный
  `{volume,camera}` получает новый segment примерно раз в `12 * 8 = 96s`.
  Поэтому короткий materializer delay хорошо батчит разные камеры, но почти
  не может схлопнуть несколько updates одной и той же `.cidx`: чтобы получить
  хотя бы 2 новых segment updates для одного `{volume,camera}`, надо ждать
  порядка `192s` и платить latency актуальности индекса.
- Вариант для `CameraIndex`: сделать durable `.cidx` не volume-local, а
  camera-local. Для каждой камеры выбрать один metadata volume по stable hash
  или rendezvous hashing и хранить один `.camera_index.<writer-id>.cidx` на
  этот volume. Тогда:
  - число `.cidx` файлов и layout-cache entries падает примерно с
    `volumes * cameras` до `cameras`;
  - `recording_status`/timeline/playback metadata read path читает один
    `CameraIndex`, а не fan-out по всем volumes;
  - materializer queue становится keyed by `camera`, а не `{volume,camera}`;
  - coalescing начинает работать на частоте новых segments камеры
    (`~8s`), а не на частоте попадания этой камеры на конкретный volume
    (`~96s`);
  - при допустимом lag `16-32s` можно схлопывать несколько segment updates
    одной камеры в один `.cidx` patch, а при lag около `96s` теоретически
    получить до `~12x` меньше `.cidx` writes.
- Требование к формату global `.cidx`: `HourSummary` должен сохранять
  `volume_id`/placements так, чтобы retention и playback понимали, на каких
  volumes лежат сегменты часа. Если час размазан по нескольким volumes, формат
  должен хранить per-volume placements или компактный per-hour volume map.
- Вариант для `HourIndex`: более радикально хранить `.hidx` тоже не рядом с
  segment files на каждом volume, а на metadata volume, выбранном по
  `{camera,hour}` hash, возможно с rotation по часу для равномерности. Это
  может уменьшить metadata fan-out, но риск выше, потому что `.hidx` ближе к
  source-of-truth для retention/repair, а segment files физически остаются на
  data volumes.
- Failure model:
  - metadata files должны считаться восстановимыми derived data;
  - при потере metadata volume потерянные `.hidx` восстанавливаются сканом
    segment files на всех data volumes;
  - потерянные `.cidx` восстанавливаются из `.hidx`;
  - нужен явный repair/rebuild режим и понятный degraded read behavior, пока
    metadata volume offline;
  - hashing должен быть stable/rendezvous, чтобы добавление/удаление volume
    не приводило к полному reshuffle всех metadata файлов.
- Влияние на соседние подсистемы:
  - `VolumeIndex` semantics надо пересмотреть: он больше не может считаться
    простым summary локальных `CameraIndex` этого же volume;
  - retention delete intents должны оставаться durable и идти через обычную
    `DeleteQueue`, чтобы при аварийном restart не потерять физические удаления;
  - rebuild/repair должен уметь восстановить metadata из segment files без
    доверия к старому per-volume `CameraIndex`;
  - migration должна сохранять read compatibility со старыми volume-local
    `.cidx` до завершения rollout.
- Вариант runtime/deploy режима: dedicated SSD metadata volume:
  - сохранить текущий режим `volume_local` как default-compatible layout:
    `volume_index.term`, preview `.term`, `.hidx` и `.cidx` лежат рядом с
    segment files на соответствующих archive volumes;
  - добавить альтернативный режим `dedicated_metadata`, в котором оператор
    указывает отдельный metadata mount/volume, например SSD:
    `SESAME_DVR_METADATA_PLACEMENT=dedicated`,
    `SESAME_DVR_METADATA_VOLUME_ID=ssd01`,
    `SESAME_DVR_METADATA_ROOT=/dvr/ssd01`;
  - в dedicated режиме хранить metadata в отдельном дереве, например:
    `metadata/volumes/<volume_id>/volume_index.term`,
    `metadata/cameras/<camera>/.camera_index.cidx`,
    `metadata/hours/<camera>/<yyyy>/<mm>/<dd>/<hh>.hidx`,
    `metadata/previews/<camera>/.preview_camera_index.pidx`;
  - главный выигрыш должен идти от смены cardinality, а не только от SSD:
    `.cidx` может стать camera-local вместо `{volume,camera}` и уменьшить
    число файлов/patch writes примерно до `cameras` вместо
    `volumes * cameras`;
  - `.hidx` переводить осторожнее: первый safe step - хранить volume-scoped
    `.hidx` на SSD, сохранив семантику `{volume,camera,hour}`; отдельный
    следующий шаг - camera/hour-local `.hidx` с `volume_id`/placements внутри
    record-а, если `.hidx` остаётся bottleneck;
  - `volume_index.term` и preview indexes можно перенести на SSD без большого
    изменения semantics; выигрыш там в latency и снятии metadata IO с HDD,
    а не в количестве файлов;
  - нужен общий модуль path routing, например `Storage.MetadataPlacement`,
    чтобы `HourIndex`, `CameraIndex`, `VolumeIndex`, `PreviewCameraIndex`,
    repair/rebuild и retention не собирали пути самостоятельно;
  - SSD становится single point of metadata failure, поэтому metadata должны
    оставаться rebuildable: потерянные `.hidx` восстанавливаются из segment
    files, `.cidx` - из `.hidx`, `VolumeIndex` - из camera indexes;
  - Dashboard/diagnostics должны показывать metadata placement mode,
    metadata volume health/free space, rebuild required/degraded state,
    materializer lag и ошибки записи metadata volume;
  - старый `volume_local` режим должен остаться write-compatible и
    read-compatible как минимум на период rollout, чтобы можно было откатиться
    без пересборки всего архива.
- Online migration между `volume_local` и `dedicated_metadata`:
  - миграция должна выполняться на работающем сервере без остановки ingest и
    playback. Допустима только короткая quiesce-фаза для materializer-ов на
    момент переключения write-target, но не остановка потоков записи;
  - добавить durable state machine миграции:
    `idle -> preparing -> switching_writers -> copying -> verifying -> active`
    и такие же состояния для обратного направления
    `dedicated_metadata -> volume_local`;
  - `Storage.MetadataPlacement` должен хранить сразу два placement-а:
    `active_write` и `read_fallback`. При старте миграции новый placement
    становится `active_write`, старый переводится в read-only
    `read_fallback`;
  - materializer-ы (`.hidx`, `.cidx`, `VolumeIndex`, preview indexes) после
    `switching_writers` пишут только в новый placement. Старые index files не
    патчатся и не переписываются, но остаются доступными для чтения и fallback;
  - read path во время миграции читает сначала новый placement, затем old
    read-only placement. Для `.cidx`/`VolumeIndex` нужно явно учитывать
    generation/updated_at и не считать отсутствие файла в новом placement
    ошибкой, пока migration state не `active`;
  - background copier переносит оставшиеся index files из old placement в new
    placement. Копирование должно быть resumable, bounded по IO и идти через
    общий NativeIoGateway/RawFileIO, а не обходить scheduler;
  - если целевой файл уже существует, copier не делает blind overwrite, а
    выполняет merge:
    - `.hidx`: объединить records по segment identity/sequence, выбрать более
      свежий superblock/summary после merge, сохранить volume-scoped semantics;
    - `.cidx`: объединить hour slots по `{camera,hour_key}`; при конфликте
      выбрать запись с более свежей generation/summary timestamp, а если одна
      сторона содержит tombstone/delete marker - применять его только если он
      новее upsert-а;
    - `VolumeIndex`: пересобрать из актуальных camera indexes нового placement
      после batch copy, а не пытаться line-by-line мерджить старый summary;
    - preview indexes: latest-wins по generation/mtime, потому что preview
      rebuildable cache;
  - migration job должен иметь UI/API кнопки:
    `Мигрировать индексы на dedicated storage`,
    `Вернуть индексы на per-volume storage`, `Пауза`, `Продолжить`,
    `Проверить`, `Отменить до commit`;
  - UI обязан показывать direction, source/target placement, copied/merged/
    skipped/failed counts, текущий phase, lag materializer-ов, ошибки target
    volume и признак `old placement read-only`;
  - после успешной verification runtime config фиксирует новый placement как
    единственный active. Старый placement можно оставить read-only до ручного
    cleanup окна; удаление старых index files должно идти отдельной безопасной
    задачей, не как часть переключения;
  - rollback до `active` означает только смену `active_write` обратно на старый
    placement и сохранение нового placement как read-only fallback. Rollback
    после `active` должен идти тем же resumable migration job в обратном
    направлении, с merge и verify, а не простым удалением нового дерева.
- Предлагаемый rollout, если решим проверять идею:
  1. Сначала реализовать global/hash `.cidx` как parallel-derived index, не
     меняя `.hidx` и не отключая старые volume-local `.cidx`.
  2. Сравнивать ranges/summary global `.cidx` с текущим fan-out path в
     диагностике и repair tests.
  3. Переключить `recording_status`/timeline на global `.cidx` + hot-tail/
     `HourIndex` overlay.
  4. После production A/B отключить materialization volume-local `.cidx`.
  5. Только если `.hidx` останется bottleneck, отдельно оценивать hash/rotated
     `.hidx` placement. Не смешивать миграцию `.cidx` и `.hidx` в один шаг.

План `beam_hot_patch` для BEAM-only обновлений без restart сервиса:

- Цель: дать оператору возможность обновлять код отдельных BEAM-модулей,
  работу которых можно безопасно остановить, заменить и запустить заново, не
  останавливая ingest/native threads и не перезапуская `beam.smp`.
- Не цель: заменить обычный protected release. Любое изменение NIF/native
  `.so`, dependencies, supervision tree, systemd units, installer scripts,
  `priv/static`, assets, boot-only env/app config или persistent state schema
  остаётся только full release/update path.
- Начальный safe scope:
  - `Retention.Scheduler` / `Retention.Cleaner` planner code;
  - `Storage.CameraIndexMaterializer`;
  - `Storage.VolumeIndexMaterializer`;
  - read-only/dashboard helper modules вокруг их stats, если они не меняют
    supervision/state contract;
  - explicit denylist: `Application`, `Config.Store`, `ArchiveTargetBroker`,
    `ArchiveCommitQueue`, `ArchiveIndexQueue`, `DeleteQueue`,
    `IndexMutationQueue`, `Camera.Manager`, `Camera.FFmpegRunner`,
    `Ingest.FFmpegNifProducer`, `Native.FFmpegIngest`, router/controllers с
    изменением API contract, все NIF/native modules.
- Runtime protocol:
  1. Ввести `SesameDvr.HotPatch` с операциями `plan/1`, `prepare/1`,
     `load/1`, `resume/1`, `rollback/1`, `status/0`.
  2. `prepare/1` ставит систему в quiesce только для заявленных подсистем:
     выключает retention planner, выключает materializer scheduling, ждёт
     `active_workers == 0` и `running_task == nil`, но не останавливает камеры,
     `ArchiveTargetBroker`, `ArchiveIndexQueue`, `DeleteQueue` и запись
     сегментов.
  3. Pending index/materializer work во время quiesce продолжает копиться в
     существующих очередях/кешах. Это допустимо только для подсистем, где
     backlog durable или восстановим из текущего runtime state.
  4. Перед загрузкой нового кода проверять, что module allowlist совпадает с
     manifest, old/new exported functions совместимы для нужных callbacks, а
     target build совпадает с текущим `buildId`.
  5. Загружать `.beam` через safe code path: `:code.soft_purge(module)`,
     `:code.load_binary(module, beam_path, beam_bytes)`; если soft purge
     возвращает `false`, abort и resume старый код без hard purge.
  6. После загрузки выполнить smoke callbacks: `stats/0`, `update_runtime/1`,
     `flush/1` или module-specific `hot_patch_smoke/0`, если модуль его
     реализует.
  7. `resume/1` снова включает materializer scheduling и retention planner,
     фиксирует `appliedPatchId`, duration quiesce и backlog до/после.
  8. `rollback/1` грузит сохранённые old `.beam` из текущего release или
     staged backup и затем выполняет `resume/1`.
- Artifact/registry на `license`:
  1. Добавить новый тип артефакта `beam_hot_patch` рядом с full release.
  2. Manifest должен содержать:
     `schema`, `artifactType=beam_hot_patch`, `patchId`, `fromBuildId`,
     `toBuildId`, `commitSha`, `moduleAllowlist`, `beamFiles`,
     `sha256`, `bytes`, `requiresQuiesce`, `deniesRestart`,
     `rollbackFiles`, `createdAt`.
  3. Builder должен сравнивать два release build-а и падать, если diff
     содержит запрещённые файлы: `priv/`, `native/`, `.so`, `erts/`,
     `releases/COOKIE`, `sys.config`, `vm.args`, dependency app beams вне
     allowlist.
  4. `protected/index.json` получает optional `hotPatches[]`, где patch
     выбирается только если `installed.buildId == fromBuildId`.
  5. Подписывать patch тем же release-signing ключом, что и protected package;
     updater обязан проверять detached signature и SHA256 до передачи runtime.
     Runtime-flow для `source=available` скачивает `manifestJsonUrl`, сверяет
     `manifestBytes`/`manifestSha256`, проверяет detached signature при
     `signatureRequired=true`, затем stages `.beam` файлы локально и повторно
     проверяет bytes/SHA каждого файла перед `load_binary`.
  6. License publisher (`publish-protected-artifact-matrix*` и
     `run-protected-artifact-builder-job.sh`) умеет по явному
     `--beam-hot-patch` собрать patch между предыдущим опубликованным full
     release и новым full release, подписать `manifest.json` и дописать
     `hotPatches[]` в protected index.
- Update/UI flow:
  1. `UpdateChecker` показывает два разных действия:
     `Обновить без перезапуска` для compatible `beam_hot_patch` и
     `Обновить с перезапуском` для full release.
  2. `POST /api/system/update/start` принимает mode `hot_patch` или отдельный
     endpoint `POST /api/system/update/hot-patch/start`.
  3. Hot patch запускается внутри текущего runtime или через lightweight helper
     без `systemctl restart`; full release остаётся через
     `sesame-dvr-update.service`.
  4. UI status должен явно показывать: patch id, quiesced subsystems,
     paused duration, loaded modules, smoke result, rollback availability,
     current backlog.
- Safety/observability:
  - если quiesce не завершился за timeout, patch не применяется;
  - если хотя бы один модуль не soft-purgeable, patch не применяется;
  - после abort/rollback подсистемы обязательно resume-ятся;
  - runtime hot patch status пишется в
    `/var/lib/sesame-dvr/update/hot_patch_status.json`; full release update
    продолжает писать `/var/lib/sesame-dvr/update/status.json` и
    `/var/lib/sesame-dvr/update/update.log`;
  - Dashboard показывает last hot patch, status, modules, duration и ошибку.
- Rollout:
  1. [x] Добавить docs/contract для `beam_hot_patch` manifest.
  2. [x] Реализовать runtime `SesameDvr.HotPatch` без интеграции с license:
     локальный staged directory + manual RPC/API apply.
  3. [x] Добавить module-level `hot_patch_quiesce/0` или centralized adapters
     для Retention Scheduler, Camera materializer и Volume materializer.
  4. [x] Добавить tests: successful patch, soft-purge busy abort, smoke fail,
     rollback, resume after abort.
  5. [x] Добавить update API/UI mode `hot_patch` и status rendering.
  6. [x] Добавить builder job для генерации patch из `fromBuildId -> toBuildId`
     с strict file-diff validation.
  7. [x] Расширить protected artifact index и updater selection logic.
  8. [x] Подключить генерацию/подпись/publish hot patch в license matrix
     publisher как optional step после full release build.
  9. [ ] Production canary: один BEAM-only materializer change, проверить, что
     ingest threads не останавливались, build status обновился, backlog догнал.
  10. [ ] После canary расширять allowlist только по одному классу модулей за
     раз; не добавлять modules со state migration без отдельного protocol.

План H.265/HEVC WebRTC:

- [x] `P1`: обновить Rust WebRTC stack до версии `webrtc-rs` с
  `MIME_TYPE_HEVC` и `HevcPayloader`, не ломая текущий H.264 WHEP path.
- [x] `P1`: передавать в NIF ожидаемый codec выбранной камеры из актуальной
  ffprobe/runtime metadata, чтобы WHEP создавал H.264 или H.265 track по
  реальному source codec, а не только по browser offer.
- [x] `P1`: для HEVC WebRTC отдавать samples в Annex B с VPS/SPS/PPS перед
  keyframe; не использовать `sprop-vps/sprop-sps/sprop-pps` в SDP.
- [x] `P1`: выбирать H.265 только если browser offer содержит `H265/90000` или
  `HEVC/90000`; иначе возвращать понятную ошибку и оставлять fallback на
  HLS/H.264.
- [x] `P2`: обновить admin UI: показывать HEVC WebRTC как условно доступный,
  проверять `RTCRtpReceiver.getCapabilities("video")` на `video/H265` или
  `video/HEVC` и оставлять HLS fallback для неподдерживаемых клиентов.
- [ ] `P2`: провести production A/B на отдельной HEVC-камере: Chrome 136+
  hardware-only и Safari 18, затем проверить `/api/sessions`, CPU и latency.

План оптимизации `SegmentIndex`:

- [x] `P1`: сделать recent metadata mismatch targeted reconciliation только
  для affected current/previous hour keys, без построения полной
  `reconciliation_queue/1` через обход всех hour-директорий камеры. Реализовано
  локально; полный `mix test` прошел.
- [x] `P1`: вынести построение полной `reconciliation_queue/1` из GenServer
  path в low-priority background task и, при необходимости, сериализовать этот
  filesystem walk вместе с тяжелыми scan/missing work items. Реализовано
  локально; полный `mix test` прошел.
- [x] `P1`: убрать CPU/RSS spikes от per-camera snapshot persistence.
  `.segment_index.term` удалён из runtime/migration path; durable storage model
  теперь состоит из самих segment files, `.hour_index*.term` и
  `global_segment_catalog.term`. Env-настройки snapshot flush/compression
  удалены.
- [ ] `P2`: уменьшить память entry representation: заменить внутренние maps на
  compact tuple/struct-like entries и убрать повторяющийся hour prefix из
  каждого historical segment.
- [ ] `P3`: рассмотреть hot/cold индекс: держать в памяти recent entries,
  ranges и hour summary, а historical entries читать из per-hour index/LRU
  cache по archive запросу.
- [ ] `P2`: сделать scanning layout-aware, чтобы камера, которая пишет только
  один поддерживаемый layout, не сканировала второй layout и не держала лишние
  recent hour keys.
- [ ] `P2`: убрать лишние filesystem checks из trusted native segment
  events, оставив строгую валидацию для reconciliation/manual paths.
- [ ] `P2`: заменить `pending_segment_paths` sort-per-batch на queue + dedupe
  map, чтобы при больших bursts не сортировать один и тот же backlog повторно.
- [ ] `P3`: хранить `ranges_by_hour` и пересчитывать только затронутый hour
  плюс границы соседей при historical replacement/deletion.

Приоритетный список практичных CPU-оптимизаций:

- `P0`, уже применено: держать `ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none`
  во всех production units. Это снижает idle CPU от BEAM scheduler busy-wait.
- `P0`, уже применено: recent filesystem reconciliation fallback старого
  `SegmentIndex` выключен по умолчанию
  (`SESAME_DVR_SEGMENT_INDEX_RECENT_RECONCILIATION_ENABLED=0`). Это убирает
  периодический `stat` current/previous hour dirs по всем активным камерам.
  При ручной диагностике fallback можно включить и ограничить частоту через
  `SESAME_DVR_SEGMENT_INDEX_RECONCILE_CHECK_MS`.
- `P1`, реализовано и проверено на production: снять recursive
  `SegmentWatcher` с runtime path. Новые сегменты приходят через
  `ArchiveTargetBroker -> ArchiveIndexQueue -> SegmentIndex`, а fallback
  filesystem reconciliation остаётся только для ручного recovery/debug.
- `P1`, реализовано и проверено на production: убрать
  `Config.Store.fetch_camera/1` из hot path per-segment events. Проверка имени
  камеры теперь делается через indexed config/cache без линейного прохода по
  списку камер.
- `P1`, реализовано и проверено на production: добавить индекс
  `%{name => camera}` в `Config.Store`, чтобы `fetch_camera`,
  update/delete/set_enabled и частые API/runtime lookups не делали линейный
  проход по списку из сотен камер.
- `P1`, реализовано и проверено на production: per-camera/per-stage
  ingest profile для `ffmpeg_nif` и CLI `ffmpeg`. Native thread id привязан к
  камере, CPU считается по `/proc/<beam_pid>/task/<tid>/stat`, данные отдаются
  через `GET /api/system/ingest_profile` и показываются в Dashboard-таблице с
  CPU, packets/sec и stage wall counters (`read`, `timestamp normalize`,
  `mux/write`). После снижения Elixir reductions общий OS CPU почти полностью
  доминируется `ffmpeg_nif` native threads внутри `beam.smp`, поэтому это
  главный инструмент диагностики следующего production A/B.
- `P1`, выполнено в ветке `elexir-webrtc`: постоянный RTMP/SRS push заменён на
  native WHEP on-demand. Следующий A/B нужно делать уже без SRS: сравнивать
  production CPU/network до/после деплоя по `ingest_profile`, `beam.smp` CPU,
  числу native threads и сетевому трафику.
- `P1`: продолжить автоотключение audio там, где звук не нужен или несовместим
  с HLS/fMP4 copy. Это уменьшает packet processing и снижает риск fallback на
  CLI/transcoding path.
- `P1`, реализовано в code path, покрыто тестами, требуется осторожная
  production-проверка на отдельной камере: разделить изменения
  настроек потока на ingest-affecting и metadata-only. Изменение `retentionDays`,
  `authMode` и `authToken` теперь обновляет config/runtime state без restart
  ingest producer; input URL, enabled, ingest producer и audio/video args
  по-прежнему перезапускают ingest.
- `P1`, реализовано и проверено на production: отказаться от
  автоматического фонового `ffprobe` для runtime-потоков. `ffmpeg_nif`
  заполняет ffprobe-compatible cache из уже открытого libavformat input, а
  настоящий `ffprobe` остаётся ручным инструментом в UI/API для диагностики и
  подбора аргументов до запуска камеры.
- `P1`, реализовано локально, требуется production-проверка: убрать full-scan
  ONVIF event retention из hot path `EventStore.append/3`. Retention trim для
  каждого JSONL файла теперь throttled с jitter и выполняется не чаще одного
  раза в час на файл, поэтому обычный append больше не перечитывает всю историю
  событий камеры.
- `P0`: вынести motion/event archive ranges из `HourIndex`/`CameraIndex` в
  отдельный camera-level append-friendly store. Текущая старая схема
  `motion event -> все volumes -> HourIndex.upsert_event_range -> CameraIndex`
  создаёт fan-out на 12 дисков и не должна жить в ONVIF hot path.
  План:
  1. [x] Сохранить внешний API `EventStore.append/list/clear` и
     `Onvif.motion_timeline_for_stream/2`.
  2. [x] Добавить `MotionEventRangeStore`: один append-only `.mev` файл на
     `{camera, UTC day}`, записи fixed-size, crash recovery по CRC/truncated
     tail.
  3. [x] Перестать писать `event_ranges` в `HourIndex.summary` из
     `EventStore.append/3`.
  4. [x] Переключить retention event-archive protection на camera-level ranges;
     runtime больше не читает старые `HourIndex.summary.event_ranges`.
  5. [x] Добавить API-метрики `MotionEventRangeStore`: append/read calls,
     ops/s, bytes/s, errors, missing files, corrupt tail, min/avg/max ms.
  6. [x] Добавить Dashboard-секцию `MotionEventRangeStore` после синхронизации
     текущего Monitoring renderer с HTML-блоками диагностики.
  7. [x] Добавить core bounded repair/rebuild:
     `EventStore.rebuild_motion_ranges/1` читает legacy JSONL events только для
     камер из текущего config и строит `.mev` ranges для выбранной камеры/всех
     камер без HourIndex/CameraIndex fan-out.
  8. [x] Добавить API запуск bounded rebuild для operator-driven миграции:
     `POST /api/onvif/events/motion-ranges/rebuild`.
  9. [x] Добавить UI-кнопку bounded rebuild после синхронизации ONVIF/Settings
     frontend: ONVIF toolbar вызывает
     `POST /api/onvif/events/motion-ranges/rebuild` с bounded лимитами.
  10. [x] Удалить materialization `event_summary` из `CameraIndex` write path,
     когда legacy fallback перестанет быть нужен.
  11. [x] Удалить legacy `HourIndex.upsert_event_range/5` и перестать
      сохранять `summary.event_ranges` в новые `.hidx`; старые `.hidx` с этим
      payload читаются, но ranges отбрасываются.
  12. [x] Перевести новые `.hidx` metadata records на v4 без legacy
      `event_ranges` payload; v3 decoder оставить только для чтения старых
      индексов.
- `P2`: сделать `FFmpegRunner` health-check interval конфигурируемым и
  протестировать `30s` вместо `10s` на large runtime. Более правильный вариант:
  научить Rust NIF thread отправлять BEAM-сообщение при exit/failure, чтобы
  runner не опрашивал native resource часто.
- `P2`: `SegmentWatcher` startup path снят с production hot path. Recursive
  watcher удалён из supervisor; archive events идут через `ArchiveIndexQueue`.
- `P2`: проверить preview generation на production. Если preview не критичен,
  увеличить `previewCheckInterval`, уменьшить `previewMaxConcurrency` или
  выключить `previewEnabled`. MP4/JPG preview идут через `ffmpeg_nif`; CLI
  `ffmpeg` fallback удалён.
- `P2`: упростить retention scheduler. Сейчас cleanup tick перечитывает config
  через `Loader.load()`; можно читать текущий config из `Config.Store`, если не
  требуется поддерживать внешнее редактирование файла без API.
- `P2`: добавить Rust release profile для NIF и сравнить A/B:
  `opt-level = 3`, `lto = "thin"`, `codegen-units = 1`, `strip = "symbols"`.
  Ожидаемый эффект ограничен, потому что основная работа идет в FFmpeg C libs,
  но wrapper overhead можно проверить дешево.
- `P2`: `RUSTFLAGS="-C target-cpu=native"` тестировать только для server-local
  build, не для переносимых release artifacts.
- `P3`: сравнить сборку FFmpeg libraries, оптимизированную под host CPU/LTO.
  Потенциально это влияет на native CPU, но maintenance cost выше, а текущий
  workload в основном stream-copy/remux, не encode.
- `P3`: рассмотреть перенос ingest из NIF threads в отдельный worker process.
  Это не обязательно снизит суммарный CPU, но изолирует RSS/CPU ingest от BEAM
  control plane и упростит диагностику per-stream native load.
- `P3`: экспериментально проверить `+S N` для ограничения BEAM schedulers
  только на отдельном A/B окне. Для текущего профиля это не первый кандидат:
  много CPU находится в native FFmpeg threads, а ограничение schedulers может
  ухудшить latency HTTP/control plane.

Отклоненные гипотезы:

- `SegmentIndex` configurable apply coalescing delay перед
  `:apply_pending_segment_paths`. Production A/B на `video-server.freedom1.ru`
  2026-05-01 проверил `0/10/25/50/100` ms. Первый 30-секундный проход дал
  шумный плюс на `100` ms, но контрольный 60-секундный проход показал ухудшение
  относительно `0` ms (`SegmentIndex` примерно `2.22M` против `2.11M`
  reductions/sec). Гипотеза не подтвердилась; код и env-настройка удалены.
