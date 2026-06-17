# Sesame DVR

Легковесный DVR-сервис на Elixir + FFmpeg для:

- live HLS-стриминга камер и других URL-источников видео;
- просмотра архива по диапазону времени;
- выгрузки архива в MP4;
- автоматической очистки старых записей по `retentionDays`;
- native WebRTC/WHEP-воспроизведения H.264 и поддерживаемых браузером HEVC
  live-потоков с optional G.711 audio passthrough.

Репозиторий: `https://gitap.ru/SesameWare/SesameDVR.git`

## Что делает сервис

- Запускает и супервизит по одному ingest producer на каждую enabled-камеру из `config.json`.
- Позволяет на горячую добавлять, удалять, запускать, останавливать и менять потоки через HTTP API или CLI.
- Даёт встроенную web-панель для администрирования потоков и мониторинга архива.
- Сохраняет durable archive-сегменты в default volume `/var/dvr/segments/<camera>/...` или в настроенных `storage` volumes.
- Использует `ffmpeg_nif` как default protected ingest producer: FFmpeg libraries работают через Rustler NIF вместо отдельного OS-процесса `ffmpeg` на совместимый поток и пишут self-initializing fMP4 segments сразу в archive volume.
- Поддерживает статические JPEG-источники: загруженный JPEG сохраняется в `/var/dvr/static-sources`, а `ffmpeg_nif` формирует из него статический H.264/fMP4 поток для архива/HLS и WHEP.
- Индексирует DVR-сегменты через `HourIndex`, `CameraIndex` и `VolumeIndex`;
  основные runtime-форматы индексов - `*.hidx` и `*.cidx`, а производные
  индексы обновляются асинхронными materializer-очередями.
- Проводит запись сегментов, commit, index writes и retention deletes через
  общий Native IO Gateway / Disk IO scheduler с приоритетами и per-volume
  лимитами.
- Отдает live и archive плейлисты по HTTP.
- Поддерживает отдельный timelapse-архив: raw timelapse frames используются как
  staging, затем фоновая задача собирает HLS/fMP4 chunks и готовый manifest.
- По умолчанию генерирует MP4 preview-ролики в `/var/dvr/previews/<camera>/YYYY-MM-DD/HH/*.mp4`
  и, если включено, соответствующие JPEG preview. MP4 preview-cache можно
  отключить, тогда preview endpoints будут отдавать ближайший архивный сегмент.
- Сохраняет JSONL-файлы ONVIF motion events в `/var/dvr/onvif-events`.
- Выполняет retention cleanup внутри Elixir supervision tree.
- Учитывает лицензионные лимиты камер, retention и активных playback client users.

## Быстрый старт

### Public protected install

Для внешнего protected развёртывания не нужен Git checkout, Mix, Cargo
или локальная сборка на сервере клиента. Сервер получает signed host-bound license
через license server, скачивает подходящий protected artifact из public matrix
и ставит его в versioned layout:

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-protected-install.sh | sudo bash -s -- \
  --license-key SDVR-XXXX-XXXX \
  --dvr-root /var/dvr \
  --tmp-dir /var/dvr/tmp
```

Runtime layout:

```text
/opt/sesame-dvr/current -> /opt/sesame-dvr/releases/<build-id>
/var/lib/sesame-dvr/config.json
/var/lib/sesame-dvr/license.json
/var/lib/sesame-dvr/license-lease.json
/var/dvr/segments        # default storage volume
/var/dvr/onvif-events    # centralized ONVIF events
```

Детали: [docs/INSTALL-PROTECTED.ru.md](./docs/INSTALL-PROTECTED.ru.md).

### Локальный запуск из исходников

1. Установите Elixir/Erlang и media tools. Для production protected
   установки используйте artifact-only flow из
   [docs/INSTALL-PROTECTED.ru.md](./docs/INSTALL-PROTECTED.ru.md); исходники,
   Mix и Cargo на сервер клиента не ставятся.

2. Скопируйте шаблон конфига:

```bash
cp config.example.json config.json
```

3. Обновите URL источников в поле `source` и параметры камер в `config.json`.

4. Установите Mix-зависимости и прогоните тесты:

```bash
mix deps.get
mix test
```

5. Запустите локально:

```bash
mix run --no-halt
```

Если используется стандартный `/var/dvr`, запускайте сервис от пользователя, который должен владеть DVR-файлами.

## Основные эндпоинты

Ниже перечислены основные playback/runtime endpoints для быстрой навигации.
Полный справочник всех HTTP API методов, параметров и payloads:
[docs/sesame-dvr-api.ru.md](./docs/sesame-dvr-api.ru.md).
Отдельное руководство по Prometheus/OpenMetrics endpoint:
[docs/prometheus-metrics-endpoint.ru.md](./docs/prometheus-metrics-endpoint.ru.md).

- `GET /:camera/live.m3u8` (алиасы: `index.m3u8`, `video.m3u8`, `*.fmp4.m3u8`)
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>`
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>&sliding=1` растущий archive HLS playlist для opt-in режима embed-плеера
- `GET /:camera/motion_dvr.m3u8?start=<ISO>&end=<ISO>` archive HLS playlist только по участкам движения для embed-плеера
- `GET /:camera/motion_dvr_map.json?start=<ISO>&end=<ISO>` карта соответствия media time и реального archive time для воспроизведения по событиям
- `GET /:camera/timelapse.m3u8` полный сохранённый timelapse HLS playlist, если для потока включена запись timelapse; опциональные `start=<ISO>&end=<ISO>` ограничивают playlist окном архива
- `GET /:camera/index-:timestamp-:duration.fmp4.m3u8`
- `GET /:camera/archive-:from-:duration.mp4`
- `GET /:camera/embed.html?dvr=true&token=<token>` пользовательский embed-плеер
- `POST /:camera/whep/` native WebRTC/WHEP SDP offer endpoint
- `DELETE /:camera/whep/:session_id` native WebRTC/WHEP session cleanup
- `GET /:camera/recording_status.json`
- `GET /:camera/motion_events.json?from=<unix>&to=<unix>` ONVIF motion events для timeline
- `GET /:camera/preview.mp4` самый свежий MP4 preview или ближайший архивный сегмент, если MP4 preview-cache отключён
- `GET /:camera/preview.jpg` самый свежий JPEG preview при включенном `previewJpegEnabled`
- `GET /:camera/:yyyy/:mm/:dd/:HH/:MM/:SS-preview.mp4`
- `GET /:camera/:timestamp-preview.jpg` JPEG preview, ближайший к Unix timestamp
- `GET /dvr/...` прямой доступ к DVR-файлам
- `GET /dvr/v/:volume_id/...` прямой доступ к DVR-файлам MultiVolume архива
- `GET /admin` встроенная панель администрирования, мониторинга и dashboard состояния сервера
- `GET /dashboard` совместимый redirect на `/admin#dashboard`
- `GET /api/system/status`
- `GET /api/system/history`
- `GET /api/system/ingest_profile`
- `GET /metrics` OpenMetrics endpoint для Prometheus
- `GET /api/system/version`
- `GET /api/config`
- `GET /api/sessions`
- `GET /api/logs`
- `GET /api/storage/volumes`
- `GET /api/storage/catalog-jobs/:job_id`
- `POST /api/storage/volumes/:volume_id/audit`
- `POST /api/storage/volumes/:volume_id/rebuild-catalog`
- `POST /api/storage/volumes/:volume_id/enable`
- `POST /api/storage/volumes/:volume_id/disable`
- `POST /api/storage/volumes/:volume_id/writable-on`
- `POST /api/storage/volumes/:volume_id/writable-off`
- `POST /api/storage/volumes/:volume_id/drain`
- `GET /api/onvif/devices`
- `POST /api/onvif/devices/scan`
- `POST /api/onvif/devices/scan-stream`
- `POST /api/onvif/devices`
- `PUT /api/onvif/devices/:id` или `PATCH /api/onvif/devices/:id`
- `POST /api/onvif/devices/:id/check`
- `DELETE /api/onvif/devices/:id`
- `GET /api/onvif/devices/:id/events` (`from`/`to` фильтруют страницу событий; начальные `motionTransition.from=null` скрываются из списка, а `timeline=true` добавляет полный `timelineEvents` для масштабируемой UI timeline без влияния на пагинацию)
- `GET /api/onvif/devices/:id/events/status`
- `POST /api/onvif/devices/:id/events/subscribe`
- `POST /api/onvif/devices/:id/events/unsubscribe`
- `GET /api/onvif/events/subscriptions`
- `POST /api/onvif/events/subscriptions/bulk`
- `GET /api/streams`
- `GET /api/streams/:name`
- `GET /api/streams/:name/logs`
- `GET /api/streams/:name/ffprobe`
- `POST /api/streams/:name/ffprobe`
- `PUT /api/streams/:name/static-image` загрузить JPEG-источник для `sourceType=image`
- `POST /api/streams`
- `POST /api/streams/bulk`
- `GET /api/streams/bulk/:id`
- `PUT /api/streams/:name` или `PATCH /api/streams/:name`
- `POST /api/streams/:name/start`
- `POST /api/streams/:name/stop`
- `POST /api/streams/:name/enable`
- `POST /api/streams/:name/disable`
- `DELETE /api/streams/:name`

Playback/media endpoints (`m3u8`, `/dvr/...`, `/dvr/v/...`, previews,
recording status и выгрузка archive MP4) отдают CORS headers для player-страниц
на другом origin.
Management API endpoints под `/api/...` CORS headers не отдают.
`recording_status.json` отдаёт совместимые с Flussonic диапазоны архива, где
Unix `from` и `duration` в секундах всегда являются integer.

Protected-развертывание описано в
[docs/INSTALL-PROTECTED.ru.md](./docs/INSTALL-PROTECTED.ru.md), публичная
evaluation-установка - в
[docs/TRIAL-INSTALL.ru.md](./docs/TRIAL-INSTALL.ru.md).
Миграция с `elexir-membrane` на native WebRTC ветку описана отдельно:
[docs/migration-elexir-membrane-to-elexir-webrtc.ru.md](./docs/migration-elexir-membrane-to-elexir-webrtc.ru.md).

Native WHEP endpoint отдаёт само приложение Sesame DVR. RTMP/SRS publish больше не используется; старые ключи конфига вроде `rtmpPushUrl` игнорируются при чтении.

## Конфигурация

См. [config.example.json](./config.example.json).

Ключевые параметры:

- `dvrRoot`: базовая директория DVR (по умолчанию `/var/dvr`); для default SingleVolume сегменты пишутся в `dvrRoot/segments`, timelapse-файлы в `dvrRoot/timelapse`, preview-ролики в `dvrRoot/previews`, загруженные статические JPEG-источники в `dvrRoot/static-sources`, JSONL-файлы ONVIF events в `dvrRoot/onvif-events`
- `storage`: опциональный блок SingleVolume/MultiVolume хранилища; без него автоматически используется volume `default` с root=`dvrRoot`. В MultiVolume режиме archive URLs используют `/dvr/v/<volume_id>/...`, а writer выбирает volume по policy `single`, `round_robin`, `weighted_round_robin` или `least_used`. Подробно: [docs/dvr-storage-configuration.ru.md](./docs/dvr-storage-configuration.ru.md).
- `previewEnabled`: включает периодическую генерацию preview-роликов; на больших инсталляциях можно отключить
- `previewMp4CacheEnabled`: если true, хранит отдельные MP4 preview-файлы с длительностью `previewDuration`; если false, MP4 preview-файлы не пишутся, а MP4 preview endpoints отдают ближайший архивный сегмент
- `previewJpegEnabled`: дополнительно сохраняет JPEG preview рядом с MP4 preview и отдает их через `/:camera/preview.jpg` и `/:camera/:timestamp-preview.jpg`
- `previewJpegScale`: ширина JPEG preview, одно из `240p`, `320p`, `480p`, `720p`, `1080p` или `original`; по умолчанию `320p`
- `previewCheckInterval`, `previewMaxConcurrency`, `previewMinIntervalMs`: период сканирования, параллелизм и минимальный интервал повторной попытки генерации preview для одной камеры
- `ffprobeMaxConcurrency`: глобальный лимит одновременно запущенных задач ffprobe, по умолчанию 3
- `onvifEventPullIntervalMs`: глобальный интервал опроса ONVIF PullPoint событий по умолчанию в миллисекундах, по умолчанию `5000`. На уровне устройства его переопределяет `eventsPullIntervalMs`; в web UI оба значения редактируются в секундах.
- `segmentDuration`: длительность HLS-сегмента (секунды)
- `liveWindow`: размер live-окна (в сегментах)
- `ingestProducer`: ingest producer, поддерживается только `ffmpeg_nif`; недоступная native library завершает старт ошибкой `ffmpeg_nif_unavailable`.
- `cleanupIntervalMinutes`: интервал запуска очистки
- `archiveStaleRestartEnabled`: watchdog stale-архива; если ingest producer жив, но новые сегменты не появляются, поток перезапускается
- `archiveStaleRestartAfterSeconds`: задержка stale-архива перед перезапуском ingest producer, по умолчанию 300 секунд
- `authBackendUrl`: опциональный глобальный URL auth backend, совместимый с Flussonic play auth request
- `whepExternalBaseUrl`: опциональный внешний base URL для WHEP `Location`,
  если Sesame DVR находится за NAT/reverse proxy и внешний origin отличается
  от внутреннего host/port сервиса
- `metricsAuthMode`: режим доступности/авторизации `/metrics` для Prometheus/OpenMetrics: `disabled`, `none`, `bearer` или `basic`; `disabled` заставляет `/metrics` отвечать `404`
- `metricsBearerToken`, `metricsBasicUsername`, `metricsBasicPassword`: write-only credentials для `/metrics`; в `config.json` сохраняются только hashes
- `webrtcUdpPortRange`: опциональный диапазон UDP-портов для native WebRTC ICE sockets, например `40000-40100`; пустое или отсутствующее значение оставляет системный ephemeral range
- `cameras[]`: список камер (`name`, `source`, `sourceType`, `enabled`, `retentionDays`, `timelapseEnabled`, `timelapseFramesPerHour`, `timelapseRetentionDays`, `timelapsePlaybackFps`, `disableAudio`, `ingestProducer`, `authMode`, `authToken`)
- `name`: стабильный id камеры для API paths, archive paths и stream names; `/`, `.` и `..` запрещены, вместо path separators используйте `_` или `-`
- `sourceType`: тип источника, одно из `direct`, `udp_multicast`, `push` или `image`. `udp_multicast` принимает UDP multicast через native ingest; `image` хранит JPEG на сервере и генерирует из него статический видеопоток.
- `source`: входной URL или путь к потоку камеры; для `sourceType=udp_multicast` используйте UDP multicast URL, например `udp://@239.10.10.10:5000?localaddr=192.168.0.1&overrun_nonfatal=1&fifo_size=5000000`; для `sourceType=image` это путь к сохранённому JPEG в `dvrRoot/static-sources`, при загрузке может добавляться version query
- `enabled`: желаемое состояние в config; enabled-потоки стартуют при запуске сервиса, disabled-потоки остаются в config
- `retentionDays`: retention в днях по умолчанию; строковые значения могут использовать `d`, `h` или `m`, например `1`, `3d`, `6h`, `180m`. Строковые значения сохраняются в `config.json` и отображаются в UI как были введены; числовые значения считаются днями для обратной совместимости. Если активная лицензия содержит `limits.retentionDays`, настройки потоков выше этого значения отклоняются, а cleanup ограничивает уже сохранённый или пустой stream retention лимитом лицензии.
- `timelapseEnabled`: включает отдельную timelapse-запись для потока. Raw
  timelapse frames сохраняются как staging, затем фоновая задача собирает из
  них ускоренные HLS/fMP4 chunks, обновляет materialized manifest и отдаёт его
  через `/:camera/timelapse.m3u8`; опциональные query-параметры `start`/`end`
  ограничивают playlist реальным окном архива.
- `timelapseFramesPerHour`: целевая частота сохранения кадров timelapse в час, по умолчанию `60`. Хранится не больше одного timelapse-кадра на архивный segment/slot, поэтому фактический максимум также ограничен частотой архивных сегментов и keyframe.
- `timelapseRetentionDays`: отдельная глубина хранения timelapse в том же формате `d`/`h`/`m`, что и `retentionDays`; числовые значения считаются днями. Если поле пустое, timelapse чистится только по лимиту активной лицензии.
- `timelapsePlaybackFps`: FPS итогового timelapse HLS playlist, по умолчанию `25`.
- `disableAudio`: принудительное отключение звука. Если `false`, Sesame DVR сам решает по каждому output: HLS пишет только совместимое copy-аудио, WebRTC публикует только поддержанные passthrough codecs.
- `authMode`: режим playback-авторизации для endpoints воспроизведения потока: HLS playlists, player/archive metadata, previews, MP4 export и Sesame-DVR WHEP: `none`, `static` или `authBackend`
- `authToken`: статический playback token для `authMode=static`; клиент передаёт его как `?token=...`
- `onvifDevices[]`: сохранённый список ONVIF устройств (`id`, `name`, `host`, `port`, `path`, `username`, `password`, `enabled`, `eventsEnabled`, опциональный `eventsPullIntervalMs` и metadata последней проверки). Сканер строит кандидатов из RTSP `source` камер, проверяет `GetDeviceInformation` и добавляет только успешно проверенные устройства без дублей. Если камера в ONVIF capabilities отдаёт Events/Device XAddr на другой host, Sesame DVR переписывает этот XAddr на host/port настроенного устройства, чтобы PullPoint работал за NAT/VPN и с камерами, рекламирующими недоступный адрес. `eventsEnabled` хранит persistent-желание запускать PullPoint сборщик событий; такие сборщики поднимаются при boot и видны через `/api/onvif/events/subscriptions`. Каждый сборщик планирует следующий `PullMessages` только после завершения предыдущего запроса, поэтому один проблемный опрос не размножает параллельные очереди запросов по устройству.

Дополнительные runtime-настройки индекса DVR задаются через environment:

- `SESAME_DVR_SEGMENT_INDEX_APPLY_DELAY_MS`: маленькое coalescing-окно перед применением накопленных segment events внутри `SegmentIndex`, по умолчанию `250`. Это батчит `writer_committed` уведомления без изменения durability архива; `0` включает немедленное применение для тестов или диагностики.
- `SESAME_DVR_SEGMENT_INDEX_RECENT_MTIME_GRACE_MS`: compatibility grace-period перед `segment_index_recent_reconcile_needed` для свежего `mtime` текущей/предыдущей hour-директории, по умолчанию `2000`. Production catalog-storage path не использует старый recursive filesystem watcher; настройка оставлена для manual/test reconciliation paths. `0` отключает grace-period.
- `SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_AFTER_MS`: idle-delay перед delayed GC/hibernate для раздутого `SegmentIndex`, по умолчанию `15000`. `0` отключает delayed heap shrink.
- `SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_THRESHOLD_BYTES`: порог памяти одного процесса `SegmentIndex` для delayed heap shrink, по умолчанию `67108864` bytes.
- `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS`: idle debounce перед flush накопленных
  `ArchiveIndexQueue` updates в live HourIndex cache/materializer handoff, по
  умолчанию `600000`.
- `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS`: максимальная задержка dirty
  catalog handoff при постоянном ingest, по умолчанию `1200000`. Primary
  `*.hidx` hour indexes пишутся отдельно в ingest index path; coalescing
  касается передачи summary в производные `CameraIndex`/`VolumeIndex`.
- `SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH`: максимальное число segment registrations в одном batch `ArchiveIndexQueue`, по умолчанию `128`.
- `SESAME_DVR_STREAM_BULK_CONCURRENCY`: максимальная параллельность runtime start/stop/enable/disable в `POST /api/streams/bulk`, по умолчанию `20`. Bulk enable/disable пишут persistent config один раз на пачку, а затем перезапускают затронутые runtime с этим лимитом параллельности. Delete остаётся последовательным.

`ffmpeg_nif` является единственным ingest backend. Он открывает RTSP/URL через libavformat, пишет self-initializing fMP4 segments напрямую в archive volume, поддерживает native H.264 плюс поддерживаемый браузером HEVC WebRTC/WHEP forwarding, G.711 PCMA/PCMU audio passthrough для WebRTC и умеет генерировать статический H.264/fMP4 archive/HLS и WHEP samples из JPEG-источника. В protected runtime нет CLI fallback при недоступной native `.so`. Сборка локального NIF:

Для firewall-friendly WebRTC deployment задайте глобальный `webrtcUdpPortRange`, например `40000-40100`, и откройте этот UDP диапазон на firewall.

```bash
scripts/build-sesame-dvr-native.sh
```

## Web-панель администратора

Пользовательский полноэкранный плеер доступен по `/:camera/embed.html`. Например:
`https://example.net/cam1/embed.html?dvr=true&token=<token>`.
Он использует live HLS, DVR-таймлайн, переход к архивному времени и MP4-выгрузку через существующие playback endpoints. При `authMode=static` передавайте playback token в query-параметре `token`; при `dvr=false` архивные элементы управления скрываются.
По умолчанию архив воспроизводится через старый конечный VOD playlist для совместимости. Для новых интеграций можно включить растущий архивный playlist параметром `archive_playlist=sliding` в embed URL: плеер будет запрашивать `dvr.m3u8` с `sliding=1`, а сервер отдаст HLS `EVENT` playlist без `#EXT-X-ENDLIST` и будет расширять окно архива по мере продвижения playback. Этот режим используется только через hls.js; браузеры с native HLS остаются на конечном VOD playlist.
В embed-плеере также есть режим просмотра архива только по событиям движения. Для него плеер запрашивает `motion_dvr.m3u8` и `motion_dvr_map.json`, проигрывает только ONVIF motion-окна с запасом по краям, а UI timeline продолжает показывать реальное время архива. Media fragments отдаются через внутренний proxy `motion-segment`, который переписывает fMP4 decode timestamps в непрерывную media timeline, поэтому hls.js перескакивает промежутки без движения без смены media source между событиями.
Если у потока включена запись timelapse, embed-плеер показывает режим
`Timelapse`, который использует `timelapse.m3u8`. В этом режиме playlist
читается из materialized timelapse manifest. Плеер показывает длительность
ускоренного media-файла отдельно, а timeline и курсор остаются привязаны к
реальному времени архива, как в обычном DVR-режиме.

Откройте `http://127.0.0.1:3000/admin`, чтобы управлять потоками и смотреть доступность архива из браузера.

Admin UI поддерживает прямые ссылки на выбранный поток. URL
`/admin?stream=<urlencoded-stream-name>&tab=manage` сразу выберет поток и откроет
его вкладку `Управление`; если `tab` не указан, ссылка с `stream` тоже откроет
`manage`. Другие вкладки потока: `monitor`, `webrtc`, `logs` и `ffprobe`.
Предзагрузку management token можно совмещать с той же ссылкой, например
`/admin?token=<management-token>&stream=cam1&tab=manage`; token по-прежнему
сохраняется в `sessionStorage` и удаляется из адресной строки.

Панель умеет:

- показывать список потоков со статусами `enabled`, `runtimeDesired`, `running`, archive-writing, supervisor, restart, PID и ingest uptime из `GET /api/streams`
- показывать в списке теги из `ffprobeSummary`: video codec, audio codec, bitrate и готовность native WebRTC
- фильтровать список потоков кликом по карточкам сводной статистики
- показывать сводные счетчики по всем, включенным, отключенным, пишущим архив, включенным потокам без активной записи архива, запущенным ingest producers, потокам без producer, потокам с последней ошибкой ffprobe и restarting
- искать и постранично показывать потоки по имени/source URL, выделять видимую страницу и выполнять массовый старт/стоп/включение/отключение/удаление
- добавлять, изменять, временно запускать/останавливать runtime, постоянно включать/выключать и удалять потоки через management API
- задавать глобальный `Auth backend URL` и per-stream режим/token playback-авторизации
- показывать ограниченный in-memory stdout/stderr-style log ingest producer для выбранного потока
- показывать ограниченный in-memory глобальный лог Sesame DVR по управлению потоками, lifecycle ingest, retention cleanup, индексации архива, preview и export
- показывать последнюю сохранённую информацию `ffprobe` о выбранном потоке во вкладке `Ffprobe инфо` и запускать ffprobe по кнопке
- не показывать редактор FFmpeg CLI arguments в штатном admin surface
- показывать клиентские сессии во вкладке `Клиенты`: активных playback client
  users, активных native WebRTC/WHEP clients и недавних HLS playlist/segment
  clients, которые видел Sesame DVR
- сканировать ONVIF устройства из RTSP URL потоков и работать с ними в едином списке ONVIF камер; строки показывают runtime PullPoint сборщика, если у камеры включена запись событий
- открывать отдельный detail экран ONVIF камеры с вкладками `Журнал событий движения`, `Редактировать устройство` и `ONVIF возможности`; связанные потоки можно открыть во вкладке `Потоки`, а выбранный поток может открыть соответствующий ONVIF detail экран
- управлять PullPoint сборщиками событий из единого ONVIF списка: массовые операции запускают/останавливают выбранные сборщики и сохраняют `eventsEnabled`, чтобы подписка переживала restart сервиса
- показывать в `Журнале событий движения` общий двухстрочный timeline: доступные интервалы архива связанного потока и интервалы motion=true из ONVIF событий в одном масштабе, с подсказками на каждом интервале
- показывать ONVIF возможности в detail экране: список возможностей слева, а выбранная возможность открывает рабочий блок справа
- показывать состояние сервера во вкладке `Dashboard`: режим `Графики` берёт 7-дневную историю из `GET /api/system/history` с масштабом неделя/сутки/6 часов/час, а режим `Текущее состояние` использует `GET /api/system/status` и `GET /api/system/ingest_profile` для CPU/ядер, load average, RAM/swap, top OS-процессов, per-stream ingest CPU/stage counters, сетевых counters/rates, дисков и BEAM diagnostics
- управлять `storage` volumes в Settings: SingleVolume/MultiVolume, write
  policy, audit, rebuild catalog, enable/disable volume и writable on/off/drain
- включено `segmentWatcher`: `pendingSegments` (сколько сегментов сейчас в debounce-пула) и `staleMessageDrops` (сколько устаревших `segment_ready` сообщений сброшено, чтобы не раздувать mailbox при массовом старте потоков)
- показывать таймлайн архива из `/:camera/recording_status.json`
- воспроизводить live HLS из `/:camera/live.m3u8`
- воспроизводить live WebRTC через native Sesame DVR WHEP endpoint для H.264 потоков и HEVC потоков, когда браузер поддерживает HEVC WebRTC; для `pcm_alaw`/`pcm_mulaw` доступен audio passthrough как `PCMA/8000` или `PCMU/8000`
- воспроизводить архивный HLS из `/:camera/dvr.m3u8?start=<ISO>&end=<ISO>`
- опционально воспроизводить архив через растущий HLS `EVENT` playlist, если embed URL открыт с `archive_playlist=sliding`
- воспроизводить архив в режиме только движения из `/:camera/motion_dvr.m3u8`, пропуская промежутки без событий и отображая позицию на реальном timeline архива
- воспроизводить архив в режиме timelapse из `/:camera/timelapse.m3u8`, если для потока включена запись timelapse
- формировать MP4-ссылку на архив через `/:camera/archive-:from-:duration.mp4`
- включать отдельный режим выделения интервала на embed timeline, чтобы клики по motion-интервалам не меняли export selection случайно
- показывать URL playback/archive и management API для выбранного потока с кнопками копирования

Старый URL `/dashboard` для совместимости перенаправляет на `/admin#dashboard`.

Статическую страницу `/admin` отдаёт приложение, но операции управления и данные состояния сервера всё равно идут через `/api/streams*`, `/api/onvif*`, `/api/config`, `/api/logs`, `/api/sessions` или `/api/system/*` и используют ту же local-only/token защиту. Для production-доступа предпочтителен SSH tunnel до `127.0.0.1:3000`; если remote-управление включается намеренно, задайте токен и `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=true`.

Панель может подхватить токен из `/admin?token=<token>` или `/dashboard?token=<token>`; `management_token` и `managementToken` тоже поддерживаются. Браузер сохранит его в `sessionStorage` и уберёт токен из адресной строки. Query-string токены всё равно могут попасть в access logs до этой очистки, поэтому такие ссылки считаются чувствительными.

В Settings можно сгенерировать новый management token. Сервер возвращает новый token один раз, в `config.json` сохраняет только `managementTokenHash`, а панель кладёт новый token в `sessionStorage`. Если `managementTokenHash` присутствует, он становится effective source и старый `SESAME_DVR_MANAGEMENT_TOKEN` из environment больше не принимается; environment-token остаётся только bootstrap/fallback до первой ротации. Если rotated token потерян, удалите `managementTokenHash` из config вне приложения и перезапустите сервис, чтобы вернуться к environment-token.

Native WHEP доступен на том же origin, с которого открыта панель, через endpoint `/:camera/whep/`.

Тег `WebRTC ready`/`WebRTC HEVC` в списке потоков означает, что последняя metadata потока сообщает H.264/AVC или HEVC/H.265 video codec и браузер может попробовать native WHEP playback. Для HEVC сервер выбирает H.265 только если browser offer содержит `H265/90000` или `HEVC/90000`; для `pcm_alaw`/`pcm_mulaw` добавляется optional G.711 audio passthrough, если browser offer содержит `PCMA/8000` или `PCMU/8000`. Иначе остаётся fallback на HLS. Это не доказывает, что ICE/DTLS подключился или что браузер декодировал frames; при диагностике WebRTC playback разделяйте создание WHEP-сессии, ICE connection state и реальное воспроизведение в video element.

Sesame DVR больше не запускает ffprobe автоматически. Запущенные через `ffmpeg_nif` потоки заполняют ffprobe-compatible cache из metadata libavformat после открытия input, и cache переиспользуется, пока у потока не изменился `source`. Web-панель или `POST /api/streams/:name/ffprobe` по-прежнему запускают настоящий ffprobe по требованию для ручной диагностики без per-camera FFmpeg arguments. Глобальная настройка `ffprobeMaxConcurrency` ограничивает эти ручные ffprobe-задачи. Если ручной ffprobe завершился ошибкой, последняя ошибка сохраняется в `ffprobeSummary`, пока её не заменит runtime metadata libavformat или следующий ручной ffprobe.

Playback-авторизация применяется к endpoints воспроизведения потока: HLS playlists, player/archive metadata, previews, MP4 export и Sesame-DVR endpoint `/:camera/whep/`. DVR segment URLs под `/dvr/...` и `/dvr/v/...` не дополняются token в сгенерированных playlists. `authBackend` вызывает настроенный `authBackendUrl` с Flussonic-compatible play auth query parameters; поля, которые Sesame-DVR не отслеживает, передаются как `NonAvailable`.

`GET /api/sessions` возвращает `playbackClients`: суммарное число активных playback client users, HLS/WebRTC breakdown и effective license limit. Client user считается по `client_ip + User-Agent`; HLS-активность живёт коротким TTL после последних playlist/segment запросов, WebRTC берётся из live WHEP registry. Если лицензия содержит `limits.maxClientUsers` или legacy `limits.maxClientConnections`, новый HLS/WHEP клиент сверх лимита получает `max_client_users_exceeded`.

## Горячее управление потоками

Runtime-управление синхронизирует camera supervisor без перезапуска сервиса. `enable` и `disable` обновляют in-memory config, записывают нормализованный `config.json` и определяют, стартует ли поток после рестарта сервиса. `start` и `stop` меняют только текущий runtime: можно временно запустить disabled-поток или временно остановить enabled-поток до следующего явного enable/disable/config change или рестарта сервиса. Удаление потока останавливает его процессы и убирает его из конфига, но не удаляет уже записанные DVR-файлы.

Настройки безопасности по умолчанию:

- management API доступен только локально: прямые loopback-запросы принимаются, proxied-запросы с нелокальными `X-Forwarded-For`/`X-Real-IP` отклоняются
- `SESAME_DVR_MANAGEMENT_TOKEN` включает обязательный токен в `Authorization: Bearer <token>` или `X-Management-Token: <token>`
- после ротации токена из Settings `managementTokenHash` в `config.json` имеет приоритет над `SESAME_DVR_MANAGEMENT_TOKEN`
- remote-доступ к management API требует одновременно `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=true` и валидный токен

Примеры HTTP API:

```bash
curl http://127.0.0.1:3000/api/streams

curl -X POST http://127.0.0.1:3000/api/streams \
  -H 'content-type: application/json' \
  -d '{"name":"cam3","source":"rtsp://login:password@camera-host/stream","enabled":true,"retentionDays":7}'

curl -X PUT http://127.0.0.1:3000/api/streams/static_cam/static-image \
  -H 'content-type: image/jpeg' \
  --data-binary @/path/to/image.jpg

curl -X POST http://127.0.0.1:3000/api/streams \
  -H 'content-type: application/json' \
  -d '{"name":"static_cam","sourceType":"image","source":"/var/dvr/static-sources/static_cam.jpg","enabled":true}'

curl -X PUT http://127.0.0.1:3000/api/streams/cam3 \
  -H 'content-type: application/json' \
  -d '{"source":"rtsp://login:password@camera-host/new-stream","disableAudio":true,"retentionDays":"6h"}'

curl -X POST http://127.0.0.1:3000/api/streams/cam3/stop
curl -X POST http://127.0.0.1:3000/api/streams/cam3/start
curl -X POST http://127.0.0.1:3000/api/streams/cam3/restart
curl -X POST http://127.0.0.1:3000/api/streams/cam3/disable
curl -X POST http://127.0.0.1:3000/api/streams/cam3/enable
curl http://127.0.0.1:3000/api/streams/cam3/ffprobe
curl -X POST http://127.0.0.1:3000/api/streams/cam3/ffprobe
curl -X DELETE http://127.0.0.1:3000/api/streams/cam3

curl -X POST http://127.0.0.1:3000/api/streams/bulk \
  -H 'content-type: application/json' \
  -d '{"action":"start","names":["cam1","cam2"]}'

# POST /api/streams/bulk отвечает 202 и возвращает id задачи.
curl http://127.0.0.1:3000/api/streams/bulk/bulk-1

curl http://127.0.0.1:3000/api/storage/volumes
curl -X POST http://127.0.0.1:3000/api/storage/volumes/default/audit
curl -X POST http://127.0.0.1:3000/api/storage/volumes/default/rebuild-catalog

# Prometheus/OpenMetrics endpoint. В зависимости от metricsAuthMode используйте
# disabled, no auth, Authorization: Bearer <metrics-token> или Basic auth.
curl http://127.0.0.1:3000/metrics

curl -X POST http://127.0.0.1:3000/api/onvif/devices/scan
curl -X POST http://127.0.0.1:3000/api/onvif/devices/scan-stream \
  -H 'content-type: application/json' \
  -d '{"name":"cam1","dryRun":true}'
curl 'http://127.0.0.1:3000/api/onvif/devices?page=1&pageSize=50'
curl -X POST http://127.0.0.1:3000/api/onvif/devices \
  -H 'content-type: application/json' \
  -d '{"host":"camera-host","port":80,"username":"login","password":"password"}'
curl http://127.0.0.1:3000/api/onvif/events/subscriptions
curl -X POST http://127.0.0.1:3000/api/onvif/events/subscriptions/bulk \
  -H 'content-type: application/json' \
  -d '{"action":"start","ids":["onvif-device-id"]}'
```

Примеры CLI:

```bash
mix sesame_dvr.streams list
mix sesame_dvr.streams add --name cam3 --source rtsp://login:password@camera-host/stream --retention-days 7
mix sesame_dvr.streams modify cam3 --source rtsp://login:password@camera-host/new-stream --disable-audio --retention-days 180m
mix sesame_dvr.streams stop cam3
mix sesame_dvr.streams start cam3
mix sesame_dvr.streams disable cam3
mix sesame_dvr.streams enable cam3
mix sesame_dvr.streams delete cam3
mix sesame_dvr.streams bulk start cam1 cam2
mix sesame_dvr.streams bulk-status bulk-1
mix sesame_dvr.streams stop cam1 cam2
```

Если задан токен, передайте его как `--token <token>` или экспортируйте `SESAME_DVR_MANAGEMENT_TOKEN`.

## Привязка к серверу

Sesame DVR поддерживает опциональную host-bound лицензию. По умолчанию проверка выключена, поэтому локальная разработка и тестовые инсталляции не требуют лицензии. Если включить `SESAME_DVR_LICENSE_REQUIRED=true`, приложение при старте проверит подписанный JSON-файл лицензии и завершит запуск, если подпись неверна, лицензия просрочена или fingerprint текущего сервера не входит в список разрешённых.

Модель такая: приватный RSA-ключ хранится вне сервера и вне основного репозитория, публичный ключ лежит в `priv/license/sesame-dvr-license-public.pem` и компилируется в release, а `license.json` содержит разрешённый host fingerprint и подпись payload. Это защищает от простого копирования release/config на другой сервер. Это не абсолютная DRM-защита от администратора с root-доступом, который может заменить бинарник или окружение.

Где что хранить:

- основной репозиторий `Sesame DVR`: только публичный verification key в `priv/license/sesame-dvr-license-public.pem`; приватные ключи и выданные license-файлы сюда не добавлять
- приватный Gitap-репозиторий `SesameWare/SesameDVR-License-Keys`: production private key, production public key, fingerprints серверов и выданные `license.json`
- сервер с Sesame DVR: только свой `license.json` и systemd-переменные `SESAME_DVR_LICENSE_REQUIRED=true` / `SESAME_DVR_LICENSE_PATH=...`; private key на сервер не копировать

Рекомендуемая структура приватного key-repo:

```text
private/production/sesame-dvr-license-private.pem
public/production/sesame-dvr-license-public.pem
clients/<server-name>/fingerprint.txt
clients/<server-name>/license.json
clients/<server-name>/public/
```

`clients/<server-name>/public/` можно использовать для публичных ключей клиента или оператора, если они нужны для обмена доступами, интеграций или будущей ротации. Секретные клиентские ключи туда не складывать.

Короткий workflow:

Для protected installs штатный путь теперь artifact-only: клиенты получают уже
собранный artifact из license server и не собирают проект у себя. Обычные
`protected/devel` профили тоже не запускаются вручную после каждого push:
на `license.sesameware.com` выбранный набор профилей автоматически поддерживает
свежими `sesame-dvr-auto-devel-build.timer`. Набор профилей настраивается в
License Admin `Settings` через `artifactRegistry.builder.develProfiles`. Ручная
сборка ниже относится к локальной разработке, ротации ключей, release/full
matrix и support/debug сценариям.

```bash
# Один раз на машине выпуска лицензий. Приватный ключ писать только в private key-repo.
mkdir -p ../SesameDVR-License-Keys/private/production ../SesameDVR-License-Keys/public/production
openssl genrsa -out ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem 3072
openssl rsa -in ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem -pubout -out ../SesameDVR-License-Keys/public/production/sesame-dvr-license-public.pem

# Если ключ ротируется, замените priv/license/sesame-dvr-license-public.pem.
# Обычная production-сборка автоматически встраивает этот public key в BEAM-код.
scripts/write-version-info.sh
MIX_ENV=prod mix release

# На целевом сервере получить fingerprint можно без исходников через release eval.
/opt/sesame-dvr/_build/prod/rel/sesame_dvr/bin/sesame_dvr eval \
  'IO.puts(Jason.encode!(SesameDvr.HostFingerprint.snapshot(), pretty: true))'

# На машине выпуска лицензий подписать license.json.
mix sesame_dvr.license sign \
  --fingerprint <fingerprint> \
  --private-key ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem \
  --server-name video-server-1 \
  --out ../SesameDVR-License-Keys/clients/video-server-1/license.json

# На сервере положить лицензию и включить обязательную проверку.
sudo install -m 0640 -o sesame-dvr -g sesame-dvr ../SesameDVR-License-Keys/clients/video-server-1/license.json /var/lib/sesame-dvr/license.json
sudo systemctl edit sesame-dvr
```

В override systemd добавьте:

```ini
[Service]
Environment=SESAME_DVR_LICENSE_REQUIRED=true
Environment=SESAME_DVR_LICENSE_PATH=/var/lib/sesame-dvr/license.json
```

Если `license.json` лежит по указанному пути даже без `SESAME_DVR_LICENSE_REQUIRED=true`, Sesame DVR всё равно проверит его и не стартует с повреждённой или неподходящей лицензией.

## Deploy на rbt

`rbt.sesameware.com` сейчас разворачивается как protected artifact-only install:
active release переключается через `/opt/sesame-dvr/current`, версии лежат в
`/opt/sesame-dvr/releases/<build-id>`, config/license/state остаются в
`/var/lib/sesame-dvr`, private key на сервер не копируется, исходники и build
cache на сервер не ставятся. Подробный runbook со спецификой exact OTP/no-ERTS,
Linux x86-64 NIF и public protected activation flow находится в
[docs/deploy-runbook.ru.md](docs/deploy-runbook.ru.md).

План интеграции управления потоками из RBT через механизмы кастомизации:
[docs/rbt-sesame-dvr-integration-todo.ru.md](docs/rbt-sesame-dvr-integration-todo.ru.md).

После deploy можно запустить smoke-check:

```bash
RBT_HOST=openclaw@rbt.sesameware.com SERVICE=sesame-dvr scripts/rbt-smoke-check.sh
```

`scripts/deploy-rbt-unprotected.sh` оставлен только как явно согласованный
временный throwaway-путь для внутренней диагностики.

## Экспериментальный Membrane backend

Старый код Membrane ingest producer сохранён в `experimental/membrane_ingest/` для справки и будущих прототипов. Он не входит в default Mix build, не показывается в admin UI/API config и не используется runtime проекта. Текущий поддерживаемый ingest producer: `ffmpeg_nif`.

## Примечания по systemd

Если запускаете как сервис, проверьте:

- `WorkingDirectory` указывает на реальную директорию проекта.
- `ExecStart` указывает на release executable в `_build/prod/rel/sesame_dvr/bin/sesame_dvr`.
- Production unit обязательно должен задавать `Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"`. Это отключает BEAM scheduler busy-wait; на хостах с сотнями потоков включенный busy-wait может давать заметную загрузку CPU даже у пустого `beam.smp`.
- Production unit должен хранить crash diagnostics в закрытом writable path service user, например `Environment=ERL_CRASH_DUMP=/var/lib/sesame-dvr/crash/erl_crash.dump` с `Environment=ERL_CRASH_DUMP_SECONDS=30`. Каталог должен иметь mode `0750`; dump может содержать state процессов, environment, config values и license/runtime data.
- Production unit должен давать service user writable state-dir: предпочтительно `StateDirectory=sesame-dvr` и `StateDirectoryMode=0750`, либо вручную созданный `/var/lib/sesame-dvr` с владельцем service user. По умолчанию там лежат `ffprobe-cache.json`, история system metrics и часто `license.json`; старые установки могут также содержать legacy `ffmpeg-args-rules.json`, но текущий runtime больше не читает и не редактирует FFmpeg args rules.
- Перед production build/deploy запускайте `scripts/write-version-info.sh`. Он пишет `priv/server-version.json`, который попадает в release и отображается в admin UI через `/api/system/version`.
- Практический server-specific deploy runbook: [docs/deploy-runbook.ru.md](docs/deploy-runbook.ru.md).

## Лицензия

Лицензия: [LICENSE](./LICENSE).
