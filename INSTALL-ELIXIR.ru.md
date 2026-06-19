# Установка и запуск

Этот документ описывает запуск и production-сборку из исходников. Для
клиентского protected install используйте source-less bootstrap flow из
[docs/INSTALL-PROTECTED.ru.md](docs/INSTALL-PROTECTED.ru.md): он скачивает
готовый protected artifact, ставит его в `/opt/sesame-dvr/releases/<build-id>`
и переключает `/opt/sesame-dvr/current`, без Git/Mix/Cargo на сервере клиента.

## Что это

Sesame DVR — Elixir-сервис, который использует:

- `ffmpeg_nif` как единственный ingest engine без отдельного OS-процесса `ffmpeg` на совместимый поток
- конфигурацию через `config.json`
- файловую структуру DVR под `dvrRoot/segments` и `dvrRoot/previews`
- HTTP endpoint для live, archive, preview, export и status
- `nginx` как опциональный production reverse proxy и file alias

Основная точка входа находится в `mix`-проекте `sesame_dvr`.

## Требования

- Elixir 1.19+
- Erlang/OTP 28+
- `ffmpeg` для MP4 preview generation и MP4 export
- для default `ingestProducer: "ffmpeg_nif"`: Rust/Cargo, `pkg-config`, `libclang` для bindgen и FFmpeg development headers/libraries (`libavformat`, `libavcodec`, `libavutil`, `libavdevice`, `libswresample`, `libswscale`); protected runtime падает с ошибкой, если native library отсутствует или не загрузилась
- `inotifywait` из `inotify-tools` на Linux для event-driven индексации архива
- `nginx` для production-схемы с `/dvr/` alias

## Конфиг

Используется тот же `config.json`, что и раньше.

По умолчанию приложение читает:

```text
./config.json
```

Можно переопределить путь:

```bash
export SESAME_DVR_CONFIG_PATH=/opt/sesame-dvr/config.json
```

Порт HTTP API по умолчанию: `3000`.

Можно переопределить:

```bash
export PORT=3000
```

## Локальный запуск

1. Установить зависимости:

```bash
mix deps.get
```

2. Прогнать тесты:

```bash
mix test
```

3. Запустить сервис:

```bash
mix run --no-halt
```

API будет доступен на:

```text
http://127.0.0.1:3000/
```

## Что делает Elixir-версия

- поднимает supervision tree
- запускает по одному ingest producer на камеру
- перезапускает producer при падении
- индексирует сегменты DVR
- отдает live/archive API
- генерирует preview-файлы в отдельном дереве `dvrRoot/previews`
- делает retention cleanup

## Совместимость API

Поддерживаются те же route:

- `GET /:camera/live.m3u8`
- `GET /:camera/index.m3u8`
- `GET /:camera/video.m3u8`
- `GET /:camera/live.fmp4.m3u8`
- `GET /:camera/index.fmp4.m3u8`
- `GET /:camera/video.fmp4.m3u8`
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>`
- `GET /:camera/index-:timestamp-:duration.fmp4.m3u8`
- `GET /:camera/index-:timestamp-:duration.m3u8`
- `GET /:camera/archive-:from-:duration.mp4`
- `GET /:camera/recording_status.json`
- `GET /:camera/:yyyy/:mm/:dd/:HH/:MM/:SS-preview.mp4`

Дополнительно приложение умеет само отдавать:

- `GET /dvr/...`
- `GET /admin`
- `GET /admin/app.js`
- `GET /admin/styles.css`
- `GET /dashboard`
- `GET /dashboard/app.js`
- `GET /dashboard/styles.css`

Endpoint для runtime-management:

- `GET /api/system/status`
- `GET /api/system/history`
- `GET /api/system/ingest_profile`
- `GET /api/system/version`
- `GET /api/config`
- `GET /api/sessions`
- `GET /api/logs`
- `GET /api/onvif/devices`
- `POST /api/onvif/devices/scan`
- `POST /api/onvif/devices`
- `PUT /api/onvif/devices/:id`
- `PATCH /api/onvif/devices/:id`
- `POST /api/onvif/devices/:id/check`
- `DELETE /api/onvif/devices/:id`
- `GET /api/onvif/devices/:id/events`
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
- `POST /api/streams`
- `POST /api/streams/bulk`
- `GET /api/streams/bulk/:id`
- `PUT /api/streams/:name`
- `PATCH /api/streams/:name`
- `POST /api/streams/:name/start`
- `POST /api/streams/:name/stop`
- `POST /api/streams/:name/enable`
- `POST /api/streams/:name/disable`
- `DELETE /api/streams/:name`

Это полезно для локального запуска и для MP4 export через loopback без обязательной зависимости от nginx. Для production все равно рекомендуется оставить nginx alias.

## Runtime-управление потоками

Payload для создания или обновления потока использует те же поля камеры, что и `config.json`: `name`, `source`, `enabled`, `retentionDays`, `disableAudio`, `ingestProducer`, `authMode` и `authToken`. `name` используется в API paths и archive paths; `/`, `.` и `..` запрещены, поэтому вместо path separators используйте `_` или `-`. `retentionDays` принимает число дней или строку с суффиксом `d`, `h` или `m`, например `1`, `3d`, `6h` или `180m`; строковые значения сохраняются и возвращаются как введены, а числовые значения считаются днями для обратной совместимости.

ONVIF inventory хранится в `config.json` как `onvifDevices[]`. `POST /api/onvif/devices/scan` строит кандидатов из RTSP `source` камер: берёт host, login и password из URL, пробует стандартные ONVIF ports, проверяет `GetDeviceInformation` через WS-Security UsernameToken и добавляет только успешные устройства без дублей. Список можно вести вручную через `GET/POST/PUT/PATCH/DELETE /api/onvif/devices*`; `GET /api/onvif/devices?page=1&pageSize=50` отдаёт постраничный список. Если ONVIF capabilities рекламируют Events/Device XAddr на другой host, Sesame DVR переписывает этот XAddr на host/port настроенного устройства, чтобы PullPoint работал за NAT/VPN и с камерами, публикующими недоступный адрес. Поле `eventsEnabled` хранит persistent-желание запускать ONVIF PullPoint сборщик событий; включённые сборщики поднимаются при boot, а текущий список доступен через `GET /api/onvif/events/subscriptions`. Глобальная настройка `onvifEventPullIntervalMs` задаёт интервал опроса сборщиков по умолчанию, сейчас 5000 мс; `eventsPullIntervalMs` на устройстве его переопределяет. Следующий `PullMessages` планируется только после завершения предыдущего запроса.

Отключенные потоки остаются в config и в `GET /api/streams`, но их camera runtime supervisor не запускается при boot. При включении потока runtime supervisor и ingest producer runner стартуют лениво; при отключении снова останавливаются. Root segment watcher живёт на уровне приложения, а segment index управляется отдельно, чтобы metadata архива оставалась доступной без runtime-процессов на каждую отключенную камеру.

`start` и `stop` — runtime-only операции. Они не обновляют `config.json`: `start` может временно запустить disabled-поток, а `stop` может временно остановить enabled-поток. `enable` и `disable` — persistent операции: меняют `enabled` в config, сбрасывают временный runtime override и синхронизируют runtime с новым желаемым состоянием.

Sesame DVR также запускает runtime reconciler и health-check внутри ingest producer runner. Если у потока, который должен работать, пропал camera supervisor, reconciler поднимает его снова. Если runner жив, но внутри него нет producer process и нет уже запланированного restart, health-check планирует restart и пишет событие в глобальный лог Sesame DVR. Если producer жив, но архив stale и новые сегменты не появляются дольше `archiveStaleRestartAfterSeconds` (по умолчанию 300 секунд), reconciler перезапускает producer и пишет событие `archive_stale_restart`.

Sesame DVR пишет durable archive-сегменты в `dvrRoot/segments/<camera>/...`, а preview MP4 — в `dvrRoot/previews/<camera>/...`. `ingestProducer` по умолчанию равен `ffmpeg_nif`: FFmpeg libraries работают через Rustler NIF для HLS/fMP4 ingest без отдельного OS-процесса `ffmpeg`. У него есть внутренний codec discovery, поэтому ffprobe-based рекомендации FFmpeg arguments для штатного запуска не нужны. В protected runtime отсутствующая или не загрузившаяся native `.so` возвращает ошибку вместо делегирования в CLI ffmpeg. Публичные URL сегментов остаются `/dvr/<camera>/...`; HTTP handler мапит их на `dvrRoot/segments`.

Sesame DVR запускает один root segment watcher на `dvrRoot/segments`, а не отдельный watcher на каждую камеру. На Linux он запускает `inotifywait` напрямую и подписывается только на `close_write`, `moved_to` и `create`, поэтому шум от `modify` во время записи `.m4s` не попадает в mailbox BEAM. Завершенные `.m4s` события маршрутизируются по archive path, а новые archive hour-директории запускают targeted reconciliation архива. Если `inotifywait` не смог смотреть `dvrRoot/segments`, watcher пишет warning в глобальный лог, включает polling в segment index и retry'ится с backoff от 1 до 60 секунд. При старте runtime Sesame DVR делает первичный rescan архива. Segment index дополнительно раз в 10 секунд сверяет metadata текущего/предыдущего hour-dir; если archive-файлы появились без watcher event, индекс пересобирается с диска. Preview пишутся вне дерева сегментов, поэтому создание preview-файлов не меняет metadata watched hour-директорий.

Предыдущий Membrane ingest producer сохранён только как экспериментальный reference-код в `experimental/membrane_ingest/`. Он находится вне default Mix build, недоступен в admin UI/API config и не используется текущим runtime проекта. Поддерживаемое значение `ingestProducer`: `ffmpeg_nif`.

По умолчанию management API доступен только локально. Прямые запросы с `127.0.0.1`/`::1` принимаются, а proxied-запросы с нелокальными `X-Forwarded-For` или `X-Real-IP` отклоняются. Не публикуйте `/api/streams`, `/api/config`, `/api/logs`, `/api/sessions` или `/api/system/*` через nginx, если remote-управление не включено осознанно.

Playback-авторизация:

- глобальный `authBackendUrl` управляется через `GET/PATCH /api/config`
- per-stream `authMode` принимает `none`, `static` или `authBackend`
- `static` сверяет `?token=...` с per-stream `authToken`
- `authBackend` отправляет Flussonic-compatible play authorization request в `authBackendUrl`; недоступные поля передаются как `NonAvailable`
- Playback authorization проверяется на endpoints воспроизведения потока: HLS playlists, player/archive metadata, previews, MP4 export и WHEP. Сгенерированные playlists оставляют `/dvr/...` segment URLs чистыми и не добавляют token query parameters.

Опциональные настройки безопасности:

```bash
export SESAME_DVR_MANAGEMENT_TOKEN='change-this-token'
export SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=false
```

Если задан `SESAME_DVR_MANAGEMENT_TOKEN`, каждый management-запрос должен содержать `Authorization: Bearer <token>` или `X-Management-Token: <token>`. Remote-клиенты принимаются только при `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=true` и валидном токене.

Примеры:

```bash
curl -X POST http://127.0.0.1:3000/api/streams \
  -H 'content-type: application/json' \
  -d '{"name":"cam3","source":"rtsp://login:password@camera-host/stream","enabled":true}'

curl -X PATCH http://127.0.0.1:3000/api/streams/cam3 \
  -H 'content-type: application/json' \
  -d '{"retentionDays":"6h"}'

curl -X POST http://127.0.0.1:3000/api/streams/cam3/stop
curl -X POST http://127.0.0.1:3000/api/streams/cam3/start
curl -X POST http://127.0.0.1:3000/api/streams/cam3/disable
curl -X POST http://127.0.0.1:3000/api/streams/cam3/enable
curl http://127.0.0.1:3000/api/streams/cam3/ffprobe
curl -X DELETE http://127.0.0.1:3000/api/streams/cam3

curl -X POST http://127.0.0.1:3000/api/streams/bulk \
  -H 'content-type: application/json' \
  -d '{"action":"start","names":["cam1","cam2"]}'

# POST /api/streams/bulk отвечает 202 Accepted с id/pollUrl задачи.
curl http://127.0.0.1:3000/api/streams/bulk/bulk-1

curl -X POST http://127.0.0.1:3000/api/onvif/devices/scan
curl 'http://127.0.0.1:3000/api/onvif/devices?page=1&pageSize=50'
curl -X POST http://127.0.0.1:3000/api/onvif/devices \
  -H 'content-type: application/json' \
  -d '{"host":"camera-host","port":80,"username":"login","password":"password"}'
curl http://127.0.0.1:3000/api/onvif/events/subscriptions
curl -X POST http://127.0.0.1:3000/api/onvif/events/subscriptions/bulk \
  -H 'content-type: application/json' \
  -d '{"action":"start","ids":["onvif-device-id"]}'
```

Массовый `action` принимает `start`, `stop`, `enable`, `disable` и `delete`. `POST /api/streams/bulk` работает асинхронно: валидирует запрос, создаёт in-memory задачу, отвечает `202 Accepted` и выполняет выбранные потоки в фоне. Статус нужно опрашивать через `GET /api/streams/bulk/:id`, пока `status` не станет `completed` или `failed`. `start`/`stop` управляют только runtime; `enable`/`disable` сохраняют `enabled` в config.

CLI из исходного дерева вызывает тот же HTTP API:

```bash
mix sesame_dvr.streams list
mix sesame_dvr.streams add --name cam3 --source rtsp://login:password@camera-host/stream
mix sesame_dvr.streams modify cam3 --retention-days 180m
mix sesame_dvr.streams stop cam3
mix sesame_dvr.streams start cam3
mix sesame_dvr.streams disable cam3
mix sesame_dvr.streams enable cam3
mix sesame_dvr.streams delete cam3
mix sesame_dvr.streams bulk start cam1 cam2
mix sesame_dvr.streams bulk-status bulk-1
mix sesame_dvr.streams stop cam1 cam2
```

CLI использует `SESAME_DVR_API_URL`, либо `http://127.0.0.1:$PORT`, либо `http://127.0.0.1:3000`. Для явного адреса используйте `--base-url`. Токен передавайте через `--token` или `SESAME_DVR_MANAGEMENT_TOKEN`.

## Web-панель администратора

Встроенные browser-панели доступны по адресам:

```text
http://127.0.0.1:3000/admin
http://127.0.0.1:3000/dashboard
```

Это статические UI, которые отдаёт Elixir-приложение. Изменение, runtime start/stop, config enable/disable, массовые операции, удаление потоков, чтение клиентских сессий и чтение состояния сервера защищены через `SesameDvr.Web.ManagementAuth`.

Панель также использует endpoints мониторинга и воспроизведения:

- `GET /api/streams` для config и runtime status потоков
- stream responses включают top-level поля `runtimeDesired`, `runtimeOverride` и `running`; `runtimeOverride` равен `started` или `stopped` только после временного runtime-only start/stop, а `running=true` означает, что ingest producer сейчас запущен
- stream responses включают `ffmpegStartedAtUnix` и `ffmpegUptimeSeconds` для текущего запущенного ingest producer; admin panel показывает этот uptime в списке потоков и status pills выбранного потока
- stream responses включают `ffprobeSummary` с video codec, audio codec и bitrate из последнего сохранённого `ffprobe`; admin panel показывает эти значения и WebRTC codec readiness тегами в списке потоков
- stream responses включают `archiveStatus`; `writing=true` означает, что ingest producer запущен и последний проиндексированный сегмент ещё свежий
- сводные счетчики потоков считаются в браузере из `GET /api/streams`
- карточки сводных счетчиков кликабельны и фильтруют список потоков; `Всего` сбрасывает поиск и фильтр
- поиск и пагинация списка потоков выполняются в браузере по уже загруженному списку
- `POST /api/streams/bulk` для массового runtime start/stop, persistent enable/disable и удаления выбранных потоков; admin panel опрашивает `GET /api/streams/bulk/:id` для прогресса задачи
- `GET /api/streams/:name/logs` для ограниченного in-memory stdout/stderr-style log ingest producer выбранного потока
- `GET /api/logs` для ограниченного in-memory глобального лога Sesame DVR: управление потоками, lifecycle ingest, retention cleanup, индексация архива, preview generation и archive export
- `GET /api/streams/:name/ffprobe` для кешированной информации `ffprobe`, соответствующей текущим source/input args потока; `POST /api/streams/:name/ffprobe` запускает ffprobe по требованию
- ffprobe-based recommendation endpoints для FFmpeg arguments и редактируемые FFmpeg args rules удалены из штатной admin surface; `ffprobe` остался только on-demand diagnostic endpoint
- `GET/PATCH /api/config` для глобальных настроек вроде `authBackendUrl`
- `GET/POST/PUT/PATCH/DELETE /api/onvif/devices*` для сохранённого ONVIF inventory, ручного редактирования, скана из RTSP URL потоков и раздела ONVIF `Камеры` с выбором строк и переходом к связанному потоку
- `GET /api/onvif/events/subscriptions` и `POST /api/onvif/events/subscriptions/bulk` для раздела ONVIF `События`, отдельного списка сборщиков, выбора строки для просмотра событий и массового persistent start/stop через `eventsEnabled`
- `GET /api/sessions` для клиентских сессий: native WebRTC sessions читаются из NIF, а HLS clients приблизительно считаются по недавним playlist/segment-запросам, которые видел Sesame DVR
- `GET /:camera/recording_status.json` для диапазонов таймлайна архива
- `GET /:camera/live.m3u8` для live HLS playback
- `POST /:camera/whep/` для native live WebRTC playback
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>` для archive HLS playback
- `GET /:camera/archive-:from-:duration.mp4` для MP4-ссылок на архив

Для текущего выбранного потока панель также показывает поддерживаемые playback/archive и management API URL и копирует их в формате `METHOD URL`.

Страница `/dashboard` перенаправляет на `/admin#dashboard`. Dashboard имеет режимы `Графики` и `Текущее состояние`. Режим `Графики` читает `GET /api/system/history`, где Sesame DVR хранит компактную историю системных показателей за 7 суток в state dir; доступны масштабы неделя, сутки, 6 часов и час. По умолчанию сбор идёт раз в 60 секунд в `system-metrics-history.jsonl`; путь, период и retention можно переопределить через `SESAME_DVR_SYSTEM_METRICS_HISTORY_PATH`, `SESAME_DVR_SYSTEM_METRICS_HISTORY_INTERVAL_MS` и `SESAME_DVR_SYSTEM_METRICS_HISTORY_RETENTION_MS`. Режим `Текущее состояние` опрашивает `GET /api/system/status` и `GET /api/system/ingest_profile`, показывает загрузку CPU/ядер, load average, RAM/swap, top процессов, per-stream ingest CPU/stage counters, сетевые counters/rates и использование дисков. На Linux данные читаются из `/proc`; на non-Linux host возвращается доступный fallback. Dashboard принимает тот же query/session management token, что и `/admin`, но намеренно не показывает видимую форму ввода токена.

Заметки по безопасности:

- Локальное использование через `http://127.0.0.1:3000/admin` или `/dashboard` работает в рамках стандартной local-only политики management API.
- Для production remote-доступа предпочтителен SSH tunnel до локального порта сервиса.
- Если remote-управление осознанно публикуется через nginx, задайте `SESAME_DVR_MANAGEMENT_TOKEN`, включите `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=true` и убедитесь, что nginx передаёт `X-Forwarded-For` и `X-Real-IP`.
- Не публикуйте `/api/streams*`, `/api/onvif*`, `/api/config`, `/api/logs`, `/api/sessions` или `/api/system/*` без токена.
- Чтобы открыть панель с уже заданным токеном, используйте `/admin?token=<token>` или `/dashboard?token=<token>`. Панели также принимают `management_token` и `managementToken`, сохраняют токен в `sessionStorage` и убирают токен из адресной строки. Query-string токены всё равно могут попасть в proxy logs до очистки.
- Для ротации токена используйте кнопку в Settings или `POST /api/admin/management-token/rotate` из уже авторизованной сессии. Ответ содержит новый token один раз; в config сохраняется только `managementTokenHash`. После ротации config-hash имеет приоритет над `SESAME_DVR_MANAGEMENT_TOKEN`. Если rotated token потерян, нужен out-of-band recovery: удалить `managementTokenHash` из config и перезапустить сервис.

Заметка по WebRTC:

- WHEP отдаёт само Elixir-приложение на `POST /:camera/whep/`; в production nginx может проксировать этот endpoint.
- Если операторы открывают панель через другой origin, укажите в панели `WHEP base URL` на публичный Sesame DVR origin.
- WebRTC playback требует активный `ffmpeg_nif` producer и H.264/AVC или HEVC/H.265 video.
- HEVC WebRTC включается только если browser offer содержит `H265/90000` или `HEVC/90000`; неподдерживаемые браузеры должны использовать HLS или fallback на H.264 source/transcode.
- G.711 audio поддерживается только passthrough: `pcm_alaw` и `pcm_mulaw` могут публиковаться как WebRTC `PCMA/8000` и `PCMU/8000`, если browser offer содержит эти codecs.
- Для browser WebRTC без транскодирования лучше использовать H.264 Baseline/Constrained Baseline для максимальной совместимости, либо HEVC только на клиентах с `video/H265`/`video/HEVC` в WebRTC capabilities; GOP/keyframe interval держите 2-5 секунд.

## Production-сборка

Собрать release:

```bash
MIX_ENV=prod mix deps.get --only prod
scripts/write-version-info.sh
MIX_ENV=prod mix compile
scripts/build-sesame-dvr-native.sh
MIX_ENV=prod mix release
test -f _build/prod/rel/sesame_dvr/lib/sesame_dvr-0.1.0/priv/native/sesame_dvr_native.so
```

Если на хосте сборки `/tmp` малый или забит, используйте отдельный temp:

```bash
install -d -m 1777 /tmp
TMPDIR=/var/dvr/tmp MIX_ENV=prod mix deps.get --only prod
scripts/write-version-info.sh
TMPDIR=/var/dvr/tmp MIX_ENV=prod mix compile
TMPDIR=/var/dvr/tmp scripts/build-sesame-dvr-native.sh
TMPDIR=/var/dvr/tmp MIX_ENV=prod mix release
test -f _build/prod/rel/sesame_dvr/lib/sesame_dvr-0.1.0/priv/native/sesame_dvr_native.so
```

`sesame_dvr_native.so` должен быть собран до `mix release`: release забирает
`priv/native/sesame_dvr_native.so` в момент сборки. Если NIF отсутствует или не
попал в release, protected runtime должен падать на smoke/preflight, а не тихо
запускать внешние `/usr/bin/ffmpeg` ingest-процессы. Production deploy должен
падать на отсутствии
`_build/prod/rel/sesame_dvr/lib/sesame_dvr-0.1.0/priv/native/sesame_dvr_native.so`,
а не продолжать установку degraded-сборки.

Если `rustup` или `mktemp` падает с ошибкой создания `/tmp/tmp.XXXXXXXXXX`,
создайте стандартный `/tmp` с правами `1777`, но build/cache всё равно держите
в `/var/dvr/tmp`:

```bash
install -d -m 1777 /tmp
export TMPDIR=/var/dvr/tmp
export CARGO_HOME=/var/dvr/tmp/cargo
export RUSTUP_HOME=/var/dvr/tmp/rustup
export CARGO_TARGET_DIR=/var/dvr/tmp/sesame_dvr_native-target
```

`scripts/write-version-info.sh` записывает `priv/server-version.json` из
текущего Git checkout. Файл попадает в release и отдается через
`GET /api/system/version`; admin UI показывает commit и дату commit в верхней
панели. В CI/Gitap Actions генерируйте этот файл в checked-out workspace перед
сборкой или deploy release. Не коммитьте его обратно в ветку автоматически:
auto-commit получит другой SHA, чем сборка, которую он описывает.

Запуск release:

```bash
PORT=3000 \
SESAME_DVR_CONFIG_PATH=/opt/sesame-dvr/config.json \
_build/prod/rel/sesame_dvr/bin/sesame_dvr start
```

## Опциональная привязка к серверу

Сервис можно привязать к конкретному серверу через подписанный `license.json`. По умолчанию проверка выключена. Включайте её только после того, как release собран с публичным ключом из репозитория или другим выбранным публичным ключом и на сервер установлен соответствующий license-файл.

Места хранения:

- основной репозиторий `Sesame DVR`: `priv/license/sesame-dvr-license-public.pem`
- приватный Gitap-репозиторий `SesameWare/SesameDVR-License-Keys`: `private/production/sesame-dvr-license-private.pem`, `public/production/sesame-dvr-license-public.pem`, `clients/<server>/fingerprint.txt`, `clients/<server>/license.json` и при необходимости `clients/<server>/public/`
- production-сервер: только установленный `license.json`, например `/var/lib/sesame-dvr/license.json` или другой путь из `SESAME_DVR_LICENSE_PATH`

Один раз создайте production-ключ для выпуска лицензий и запишите приватный ключ только в приватный key-repo:

```bash
mkdir -p ../SesameDVR-License-Keys/private/production ../SesameDVR-License-Keys/public/production
openssl genrsa -out ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem 3072
openssl rsa -in ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem -pubout -out ../SesameDVR-License-Keys/public/production/sesame-dvr-license-public.pem
```

Публичный ключ по умолчанию лежит в `priv/license/sesame-dvr-license-public.pem` и компилируется в release. Если ключ ротируется, замените этот public key перед сборкой:

```bash
cp ../SesameDVR-License-Keys/public/production/sesame-dvr-license-public.pem priv/license/sesame-dvr-license-public.pem
MIX_ENV=prod mix release
```

Для разовой сборки также можно переопределить public key на этапе компиляции через `SESAME_DVR_LICENSE_PUBLIC_KEY_PATH=/secure/sesame-dvr-license-public.pem`.

Получите fingerprint целевого сервера. Если исходники есть, можно использовать Mix task:

```bash
mix sesame_dvr.license fingerprint
```

На сервере только с release без исходников используйте release eval:

```bash
/opt/sesame-dvr/_build/prod/rel/sesame_dvr/bin/sesame_dvr eval \
  'IO.puts(Jason.encode!(SesameDvr.HostFingerprint.snapshot(), pretty: true))'
```

Подпишите license на машине выпуска лицензий:

```bash
mix sesame_dvr.license sign \
  --fingerprint <fingerprint> \
  --private-key ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem \
  --server-name video-server-1 \
  --out ../SesameDVR-License-Keys/clients/video-server-1/license.json
```

Дополнительные поля лицензии:

- `--license-id ID`
- `--not-before 2026-04-28T00:00:00Z`
- `--expires-at 2027-04-28T00:00:00Z`
- несколько `--fingerprint FP`, если одна лицензия должна разрешать несколько серверов

Установите лицензию и включите обязательную проверку:

```bash
sudo install -m 0640 -o sesame-dvr -g sesame-dvr ../SesameDVR-License-Keys/clients/video-server-1/license.json /var/lib/sesame-dvr/license.json
sudo systemctl edit sesame-dvr
```

Systemd override:

```ini
[Service]
Environment=SESAME_DVR_LICENSE_REQUIRED=true
Environment=SESAME_DVR_LICENSE_PATH=/var/lib/sesame-dvr/license.json
```

Проверить license перед рестартом можно так:

```bash
mix sesame_dvr.license verify --path license.json --fingerprint <fingerprint>
```

Эта проверка защищает от случайного или простого переиспользования одного release на другой машине. Она не является абсолютной DRM-защитой от пользователя с root-доступом, который может заменить release или поменять runtime-окружение.

## Deploy на rbt

`rbt.sesameware.com` сейчас ставится как protected artifact-only install.
Практические server-specific детали поддерживаются в
[docs/deploy-runbook.ru.md](docs/deploy-runbook.ru.md): unit `sesame-dvr`,
active release через `/opt/sesame-dvr/current`, версии в
`/opt/sesame-dvr/releases/<build-id>`, config/license/state в
`/var/lib/sesame-dvr`, build только вне RBT, private key на сервер не
копируется, SRS удалён, а `/:camera/whep/` в nginx проксируется в Sesame DVR
`127.0.0.1:3000`.

`scripts/deploy-rbt-unprotected.sh` оставлен только как явно согласованный
временный throwaway-путь для внутренней диагностики.

После deploy можно запустить smoke-check из source tree:

```bash
RBT_HOST=openclaw@rbt.sesameware.com \
SERVICE=sesame-dvr \
CONFIG_PATH=/var/lib/sesame-dvr/config.json \
scripts/rbt-smoke-check.sh
```

Проверка выводит состояние сервиса, effective ingest producer, свежий рост
архива, наличие сегментов в live playlist, HTTP status preview и свежие
producer-события journal. Source URL камер не выводятся.

## Пример systemd unit

```ini
[Unit]
Description=Sesame DVR
After=network.target

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=/opt/sesame-dvr
StateDirectory=sesame-dvr
StateDirectoryMode=0750
Environment=PORT=3000
Environment=SESAME_DVR_CONFIG_PATH=/opt/sesame-dvr/config.json
Environment=ERL_CRASH_DUMP=/var/lib/sesame-dvr/crash/erl_crash.dump
Environment=ERL_CRASH_DUMP_SECONDS=30
Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"
Environment=RUST_BACKTRACE=full
ExecStart=/opt/sesame-dvr/_build/prod/rel/sesame_dvr/bin/sesame_dvr start
ExecStop=/opt/sesame-dvr/_build/prod/rel/sesame_dvr/bin/sesame_dvr stop
Restart=always
RestartSec=3
LimitCORE=infinity

[Install]
WantedBy=multi-user.target
```

Строка `ERL_AFLAGS` в кавычках обязательна для production-инсталляций, особенно на хостах с сотнями потоков. Она отключает BEAM scheduler busy-wait для обычных, dirty CPU и dirty IO scheduler'ов. Без неё даже пустой `beam.smp` может заметно грузить CPU только из-за вращения scheduler threads. На `video-server.freedom1.ru` это снизило CPU пустого `beam.smp` примерно с `13.4%` до `2.5-2.9%` одного ядра на 20-секундном `/proc`-сэмпле.

Production unit должен хранить crash diagnostics в закрытом writable path service user, например `ERL_CRASH_DUMP=/var/lib/sesame-dvr/crash/erl_crash.dump` с `ERL_CRASH_DUMP_SECONDS=30`. BEAM crash dump может содержать state процессов, environment, config values и license/runtime data, поэтому каталог crash должен быть mode `0750`, а dump надо просматривать перед передачей наружу. Для native/systemd coredump задавайте `LimitCORE=infinity` и bounded `/etc/systemd/coredump.conf.d` policy.

`StateDirectory=sesame-dvr` создаёт `/var/lib/sesame-dvr` с владельцем service user (`www-data` в примере). Этот каталог должен быть writable для процесса Sesame DVR: туда по умолчанию пишутся `ffprobe-cache.json` и история system metrics, а в protected-инсталляциях там часто лежит `license.json`. JSONL-файлы ONVIF events считаются data, а не state, и по умолчанию лежат в `dvrRoot/onvif-events` (обычно `/var/dvr/onvif-events`). Если `StateDirectory` не используется, создайте каталог вручную, например `sudo install -d -o www-data -g www-data -m 0750 /var/lib/sesame-dvr`, либо задайте writable путь через `SESAME_DVR_STATE_DIR`.

### Раздельный ONVIF runtime

Тот же release можно запустить двумя systemd-сервисами, чтобы ONVIF collectors
жили в отдельном `beam.smp` процессе и могли перезапускаться независимо от DVR:

- `sesame-dvr.service`: `SESAME_DVR_ROLE=dvr`,
  `SESAME_DVR_ONVIF_RUNTIME_URL=http://127.0.0.1:3001`;
- `sesame-dvr-onvif.service`: `SESAME_DVR_ROLE=onvif`,
  `SESAME_DVR_ONVIF_PORT=3001`.

DVR-сервис оставляет web UI/API, запись, HLS, preview и `SegmentIndex`.
ONVIF-сервис поднимает только `Config.Store`, `EventLogStore`,
`Onvif.EventStore`, `OnvifEventDynamicSupervisor`, configured PullPoint
collectors и local-only runtime API на `127.0.0.1:<ONVIF_PORT>`. Основной API
остаётся владельцем `config.json`: при start/stop сборщика он сохраняет
`eventsEnabled`, затем просит ONVIF-сервис перечитать config и применить
runtime-операцию. Для диагностики CPU/RSS сравнивайте два отдельных процесса
через `systemctl status sesame-dvr sesame-dvr-onvif`, `systemd-cgtop` или
`/proc/<pid>/stat`.

## nginx

Можно сохранить прежнюю схему:

- `/dvr/` отдается с `dvrRoot/segments`, а `/dvr/t/default/` - с `dvrRoot/timelapse`
- `/` проксируется на `127.0.0.1:3000`
- proxy locations должны передавать `X-Forwarded-For` и `X-Real-IP`, чтобы local-only защита management API отличала внешних клиентов от прямых loopback-запросов

При стандартном `dvrRoot=/var/dvr` nginx alias для `/dvr/` должен смотреть на `/var/dvr/segments/`, а не на `/var/dvr/`. Если включён timelapse, `/dvr/t/default/` должен смотреть на `/var/dvr/timelapse/`; нестандартные timelapse volumes под `/dvr/t/<volume>/...` можно проксировать в Sesame DVR.
Если player-страницы отдаются с другого origin, CORS headers нужно добавить и
в nginx `location /dvr/`: playlists может проксировать Elixir, но init/media
сегменты обычно отдаются nginx напрямую.

nginx worker также должен иметь право пройти в публичный media root. Директории
state/config остаются приватными, но `/var/dvr`, `/var/dvr/segments` и
`/var/dvr/timelapse` должны быть executable для nginx, например через
`sudo chmod 755 /var/dvr /var/dvr/segments /var/dvr/timelapse`. Если этого нет, HLS playlists могут
отдаваться с `200`, но `/dvr/.../init-*.mp4` и `.m4s` вернут `403`; browser
player после этого показывает `The element has no supported sources`.

То есть существующий `nginx_server.include` можно адаптировать минимально, просто поменяв upstream на Elixir-сервис.

## Миграция DVR layout

Версии до разделения storage layout писали всё в `/var/dvr/<camera>/...`: сегменты, init-файлы, `init_map.json` и preview MP4. Новая схема использует:

- `/var/dvr/segments/<camera>/...` для HLS/fMP4 архива;
- `/var/dvr/previews/<camera>/...` для `*_preview.mp4`;
- `/var/dvr/onvif-events/...` для JSONL-файлов ONVIF motion events;
- публичные URL сегментов остаются `/dvr/<camera>/...`.

Если обновить код и nginx alias без миграции, старый архив в `/var/dvr/<camera>/...` не будет найден. Миграцию нужно делать при остановленном Sesame DVR, чтобы ffmpeg не писал файлы в старое дерево во время переноса.

Команды для стандартного `dvrRoot=/var/dvr`. Задайте имя systemd unit, который реально запускает Elixir-сервис; на rbt staging это `sesame-dvr`.

```bash
SERVICE=sesame-dvr

sudo systemctl stop "$SERVICE"

sudo mkdir -p /var/dvr/segments /var/dvr/previews

# Перенос старых top-level директорий камер в segments.
sudo find /var/dvr -mindepth 1 -maxdepth 1 -type d \
  ! -name segments ! -name previews -print0 |
sudo xargs -0 -r -I{} mv "{}" /var/dvr/segments/

# Перенос уже созданных preview-файлов из segments в previews с сохранением пути камеры/дня/часа.
sudo find /var/dvr/segments -type f -name '*_preview.mp4' -print0 |
sudo bash -c '
while IFS= read -r -d "" path; do
  rel="${path#/var/dvr/segments/}"
  dest="/var/dvr/previews/$rel"
  mkdir -p "$(dirname "$dest")"
  mv "$path" "$dest"
done
'

DVR_USER="$(systemctl show "$SERVICE" -p User --value)"
DVR_GROUP="$(systemctl show "$SERVICE" -p Group --value)"
[ -n "$DVR_USER" ] || DVR_USER=www-data
[ -n "$DVR_GROUP" ] || DVR_GROUP="$DVR_USER"
sudo chown -R "$DVR_USER:$DVR_GROUP" /var/dvr

# nginx должен иметь право пройти в media root, иначе playlist откроется,
# но /dvr/.../init-*.mp4 и .m4s будут возвращать 403.
sudo chmod 755 /var/dvr /var/dvr/segments
```

После этого в nginx нужно заменить alias:

```nginx
location /dvr/ {
    alias /var/dvr/segments/;
    types {
        application/vnd.apple.mpegurl m3u8;
        video/mp4 mp4 m4s fmp4;
    }
    access_log off;
    add_header Cache-Control no-cache always;
    add_header Access-Control-Allow-Origin "*" always;
    add_header Access-Control-Allow-Methods "GET, HEAD, OPTIONS" always;
    add_header Access-Control-Allow-Headers "accept, content-type, origin, range" always;
    add_header Access-Control-Expose-Headers "accept-ranges, cache-control, content-length, content-range, content-type" always;
    if ($request_method = OPTIONS) { return 204; }
}
```

И применить конфиг:

```bash
sudo nginx -t
sudo systemctl reload nginx
sudo systemctl start "$SERVICE"
```

Проверки после миграции:

```bash
find /var/dvr/segments -mindepth 1 -maxdepth 1 -type d | head
find /var/dvr/previews -type f -name '*_preview.mp4' | head
find /var/dvr/segments -type f -name '*_preview.mp4' | head
systemctl status sesame-dvr --no-pager
```

Последняя команда `find` по `segments` в идеале ничего не выводит: preview больше не должны лежать рядом с сегментами.

## Важное поведение конфига

- path к `config.json` можно менять через `SESAME_DVR_CONFIG_PATH`
- `SESAME_DVR_MANAGEMENT_TOKEN` защищает `/api/streams*`, `/api/config`, `/api/logs`, `/api/sessions` и `/api/system/*` bearer/header токеном
- `managementTokenHash` в `config.json`, созданный ротацией токена в Settings, имеет приоритет над `SESAME_DVR_MANAGEMENT_TOKEN` и не хранит plaintext token
- `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE` по умолчанию `false`; remote-управление также требует валидный токен
- API/CLI управления потоками обновляет in-memory конфиг и записывает нормализованный `config.json`
- `enabled: false` оставляет поток в config и не запускает его автоматически; `POST /start` всё ещё может временно запустить его до изменения config или рестарта сервиса
- большинство глобальных runtime-настроек всё ещё читается при старте приложения
- cleanup на каждом цикле перечитывает `config.json`, чтобы подхватывать изменения `retentionDays`

Изменения камер, источников и per-stream параметров больше не требуют рестарта, если сделаны через management API или CLI. Для изменения глобальных интервалов сервис всё ещё нужно перезапустить.
