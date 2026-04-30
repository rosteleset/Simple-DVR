# TODO: оптимизация CPU SimpleDVR

Дата актуализации: 2026-04-30.

Этот документ оставлен как текущий список CPU follow-up после очистки
production runtime. Исторические заметки по удаленным ingest/backend
экспериментам вынесены из активной документации, чтобы не смешивать их с
поддерживаемой сборкой.

Текущее состояние:

- активные ingest producers: `ffmpeg_nif` и `ffmpeg`/`ffmpeg_cli`;
- Membrane backend сохранен только в `experimental/membrane_ingest/`;
- archive mirror/backfill/prune compatibility layer удален из build, runtime,
  API и admin UI;
- durable archive пишется и индексируется из
  `dvrRoot/segments/<camera>/...`;
- новые CPU-задачи нужно вести вокруг `ffmpeg_nif`, `FFmpegRunner`,
  `SegmentIndex`, SRS watchdog и preview/retention schedulers.

Проверено 2026-04-30 на `video-server.freedom1.ru`:

- `ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none` уже включен и остается
  обязательным production-tuning для отключения BEAM scheduler busy-wait;
- `SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_RECONCILE_CHECK_MS=60000` применен через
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
  `193k reductions/sec`; общий OS CPU остался шумным из-за native FFmpeg/RTMP.
- после проверки RTMP на production обнаружено `145` running RTMP publishers в
  SRS, суммарно примерно `185 Mbps` входящего RTMP, при этом `viewerClients=0`.
  Это подтверждает RTMP/SRS push как один из главных кандидатов для экономии
  native CPU/network, если WebRTC не нужен постоянно.

Актуальные follow-up:

- повторить large-runtime profile после каждого изменения `ffmpeg_nif`;
- держать problematic cameras в отдельном списке и исключать их из CPU A/B;
- проверять memory plateau только на clean window без start/stop churn;
- при новом росте RSS сравнить allocator tunables или изоляцию ingest в worker
  process.

Приоритетный список практичных CPU-оптимизаций:

- `P0`, уже применено: держать `ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none`
  во всех production units. Это снижает idle CPU от BEAM scheduler busy-wait.
- `P0`, уже применено на `video-server.freedom1.ru`: поднять
  `SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_RECONCILE_CHECK_MS` с `10000` до `60000`.
  Если event-driven watcher стабилен, это снижает фоновую BEAM-нагрузку
  `SegmentIndex` без изменения ingest path.
- `P1`, реализовано в code path, требуется production A/B: сделать
  `SegmentIndex` watcher-aware. Пока `SegmentWatcher` доступен, recent
  reconciliation выключается; частый fallback включается снова при
  `watcher_unavailable`. Retention/archive events, runtime start и
  debug/recovery по-прежнему запускают targeted reconciliation явно.
- `P1`, реализовано в code path, требуется production A/B: убрать
  `Config.Store.fetch_camera/1` из hot path `SegmentWatcher` per-segment events.
  `SegmentWatcher` держит cached `MapSet` имен камер и refresh'ит его только
  при неизвестной камере/перезапуске watcher.
- `P1`, реализовано в code path, требуется production A/B: добавить индекс
  `%{name => camera}` в `Config.Store`, чтобы `fetch_camera`,
  update/delete/set_enabled и частые API/runtime lookups не делали линейный
  проход по списку из сотен камер.
- `P1`, реализовано в code path, требуется production A/B: per-camera/per-stage
  ingest profile для `ffmpeg_nif` и CLI `ffmpeg`. Native thread id привязан к
  камере, CPU считается по `/proc/<beam_pid>/task/<tid>/stat`, данные отдаются
  через `GET /api/system/ingest_profile` и показываются в Dashboard-таблице с
  CPU, packets/sec и stage wall counters (`read`, `timestamp normalize`,
  `mux/write`). После снижения Elixir reductions общий OS CPU почти полностью
  доминируется `ffmpeg_nif` native threads внутри `beam.smp`, поэтому это
  главный инструмент диагностики следующего production A/B.
- `P1`, реализован глобальный runtime lever, требуется production A/B: проверить
  стоимость RTMP `tee`/push в `ffmpeg_nif`. Для камер, где RTMP/SRS не нужен
  или фактически не используется, можно выключить `rtmpPushEnabled`, не удаляя
  per-camera `rtmpPushUrl`; после restart affected streams ffmpeg/ffmpeg_nif не
  создают второй RTMP output. Для H.265/HEVC без транскодирования RTMP должен
  оставаться выключенным.
- `P1`: продолжить автоотключение audio там, где звук не нужен или несовместим
  с HLS/RTMP copy. Это уменьшает packet processing и снижает риск fallback на
  CLI/transcoding path.
- `P1`, реализовано в code path, требуется production A/B: разделить изменения
  настроек потока на ingest-affecting и metadata-only. Изменение `retentionDays`,
  `authMode` и `authToken` теперь обновляет config/runtime state без restart
  ingest producer; input URL, enabled, ingest producer, audio/video args и RTMP
  push по-прежнему перезапускают ingest.
- `P1`, реализовано в code path, требуется production A/B: для
  browser-compatible HLS master playlist запускать `ffprobe` в фоне, если
  current cache пустой, либо если последняя неудачная попытка была более
  1 часа назад; до готовности результата отдавать текущий media playlist.
  Одновременно запущенные ffprobe ограничены глобальной настройкой
  `ffprobeMaxConcurrency`.
- `P2`: сделать `FFmpegRunner` health-check interval конфигурируемым и
  протестировать `30s` вместо `10s` на large runtime. Более правильный вариант:
  научить Rust NIF thread отправлять BEAM-сообщение при exit/failure, чтобы
  runner не опрашивал native resource часто.
- `P2`: оптимизировать `SegmentWatcher` startup path. Сейчас при старте watcher
  может рассылать `watcher_available`/`archive_changed(:watcher_started)` для
  большого количества камер; нужно проверить, можно ли не провоцировать
  массовые rescans при чистом restart.
- `P2`: проверить preview generation на production. Если preview не критичен,
  увеличить `previewCheckInterval`, уменьшить `previewMaxConcurrency` или
  выключить `previewEnabled`, потому что preview использует отдельный `ffmpeg`
  с H.264 encode и напрямую тратит CPU.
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
