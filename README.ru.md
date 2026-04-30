# Simple DVR

Легковесный DVR-сервис на Elixir + Membrane/FFmpeg для:

- live HLS-стриминга камер и других URL-источников видео;
- просмотра архива по диапазону времени;
- выгрузки архива в MP4;
- автоматической очистки старых записей по `retentionDays`;
- опциональной публикации RTMP в SRS/WebRTC с сохранением DVR-записи.

Репозиторий: `https://github.com/rosteleset/Simple-DVR.git`

## Что делает сервис

- Запускает и супервизит по одному ingest producer на каждую enabled-камеру из `config.json`.
- Позволяет на горячую добавлять, удалять, запускать, останавливать и менять потоки через HTTP API или CLI.
- Даёт встроенную web-панель для администрирования потоков и мониторинга архива.
- Сохраняет durable archive-сегменты в `/var/dvr/segments/<camera>/...`.
- Использует `ffmpeg_nif` как default ingest producer: FFmpeg libraries работают через Rustler NIF вместо отдельного OS-процесса `ffmpeg` на совместимый поток, а неподдержанные опции камеры или недоступная native library откатываются к обычному ffmpeg CLI producer.
- Membrane остаётся доступен через `ingestProducer: "membrane"` для RTSP и прямых HTTP(S) MPEG-TS `.ts` источников. Он может публиковать H.264/AAC потоки в `rtmpPushUrl`; H.265/HEVC потоки продолжают писать DVR, но для SRS/WebRTC требуют ffmpeg или транскодирование на стороне камеры.
- Membrane producer пишет self-initializing EMS-lite `.fmp4` archive-файлы напрямую в `/var/dvr/segments/<camera>/YYYY/MM/DD/HH/<unix_ms>.fmp4`.
- ffmpeg и ffmpeg_nif producers могут зеркалировать transient `.m4s` из `_ingest` в self-initializing `.fmp4` EMS-lite layout через `emsLiteMirrorEnabled`.
- Индексирует DVR-сегменты в памяти и сохраняет snapshot индекса для быстрых рестартов.
- Отдает live и archive плейлисты по HTTP.
- Генерирует минутные preview-ролики в `/var/dvr/previews/<camera>/YYYY-MM-DD/HH/*.mp4`.
- Выполняет retention cleanup внутри Elixir supervision tree.

## Быстрый старт

1. Установите Elixir/Erlang и media tools. Production-детали описаны в [INSTALL-ELIXIR.ru.md](./INSTALL-ELIXIR.ru.md).

2. Скопируйте шаблон конфига:

```bash
mkdir -p ../SimpleDVR-License-Keys/private/production ../SimpleDVR-License-Keys/public/production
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

- `GET /:camera/live.m3u8` (алиасы: `index.m3u8`, `video.m3u8`, `*.fmp4.m3u8`)
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>`
- `GET /:camera/index-:timestamp-:duration.fmp4.m3u8`
- `GET /:camera/archive-:from-:duration.mp4`
- `GET /:camera/recording_status.json`
- `GET /:camera/:yyyy/:mm/:dd/:HH/:MM/:SS-preview.mp4`
- `GET /dvr/...` прямой доступ к DVR-файлам
- `GET /admin` встроенная панель администрирования, мониторинга и dashboard состояния сервера
- `GET /dashboard` совместимый redirect на `/admin#dashboard`
- `GET /api/system/status`
- `GET /api/config`
- `GET /api/sessions`
- `GET /api/logs`
- `GET /api/streams`
- `GET /api/streams/:name`
- `GET /api/streams/:name/logs`
- `GET /api/streams/:name/ffprobe`
- `POST /api/streams`
- `POST /api/streams/bulk`
- `GET /api/streams/bulk/:id`
- `PUT /api/streams/:name` или `PATCH /api/streams/:name`
- `POST /api/streams/:name/start`
- `POST /api/streams/:name/stop`
- `POST /api/streams/:name/enable`
- `POST /api/streams/:name/disable`
- `DELETE /api/streams/:name`

Полные детали API и развертывания: [INSTALL-ELIXIR.ru.md](./INSTALL-ELIXIR.ru.md).

Полный howto по связке `Simple-DVR + SRS + nginx` с WebRTC/WHEP: [WEBRTC-SRS-HOWTO.ru.md](./WEBRTC-SRS-HOWTO.ru.md).

## Конфигурация

См. [config.example.json](./config.example.json).

Ключевые параметры:

- `dvrRoot`: базовая директория хранения DVR (по умолчанию `/var/dvr`); сегменты пишутся в `dvrRoot/segments`, preview-ролики в `dvrRoot/previews`
- `previewEnabled`: включает периодическую генерацию preview-роликов; на больших инсталляциях можно отключить
- `previewCheckInterval`, `previewMaxConcurrency`, `previewMinIntervalMs`: период сканирования, параллелизм и минимальный интервал повторной попытки генерации preview для одной камеры
- `segmentDuration`: длительность HLS-сегмента (секунды)
- `liveWindow`: размер live-окна (в сегментах)
- `ingestProducer`: ingest producer, по умолчанию `ffmpeg_nif`; неподдержанные опции или недоступная native library откатываются к обычному ffmpeg CLI producer; `ffmpeg`/`ffmpeg_cli` можно задать глобально или на камере для принудительного CLI ffmpeg, `membrane` — для принудительного Membrane на поддержанных RTSP и прямых HTTP(S) MPEG-TS `.ts` источниках
- `membraneStorage`: режим хранилища Membrane, по умолчанию `archive`; `blackhole` — debug/profile режим, в котором Membrane ingest path работает, но сегменты не пишутся в архив
- `emsLiteMirrorEnabled`: экспериментальный mirror из ffmpeg `.m4s` + init в EMS-lite-compatible self-initializing `.fmp4`; можно задать глобально или переопределить на камере
- при включенном EMS-lite mirror ffmpeg producer пишет transient HLS-файлы в `dvrRoot/segments/_ingest/<camera>`, а durable archive остается в `dvrRoot/segments/<camera>`
- `emsLitePruneMirroredLegacyEnabled`: opt-in очистка mirrored legacy `.m4s` во время retention cycles; берутся только камеры с включенным EMS-lite mirror
- `emsLitePruneMirroredLegacyMinAgeSeconds`: минимальный возраст legacy-сегмента для автоматической очистки, по умолчанию 3600 секунд
- `cleanupIntervalMinutes`: интервал запуска очистки
- `archiveStaleRestartEnabled`: watchdog stale-архива; если ingest producer жив, но новые сегменты не появляются, поток перезапускается
- `archiveStaleRestartAfterSeconds`: задержка stale-архива перед перезапуском ingest producer, по умолчанию 300 секунд
- `authBackendUrl`: опциональный глобальный URL auth backend, совместимый с Flussonic play auth request
- `cameras[]`: список камер (`name`, `source`, `enabled`, `retentionDays`, `audioArgs`, `ffmpegInputArgs`, `ffmpegArgs`, `rtmpPushUrl`, `ingestProducer`, `membraneStorage`, `emsLiteMirrorEnabled`, `authMode`, `authToken`)
- `name`: стабильный id камеры для API paths, archive paths и stream names; `/`, `.` и `..` запрещены, вместо path separators используйте `_` или `-`
- `source`: входной URL или путь к потоку камеры
- `enabled`: желаемое состояние в config; enabled-потоки стартуют при запуске сервиса, disabled-потоки остаются в config
- `retentionDays`: retention в днях по умолчанию; строковые значения могут использовать `d`, `h` или `m`, например `1`, `3d`, `6h`, `180m`
- `audioArgs`: аргументы аудио на камеру для ffmpeg (например `["-an"]` или `["-c:a","aac","-b:a","96k"]`)
- `ffmpegInputArgs`: доп. входные аргументы для источника, добавляются перед `-i`
- `ffmpegArgs`: доп. выходные аргументы для камеры, добавляются перед итоговым путём плейлиста при использовании ffmpeg producer
- `rtmpPushUrl`: необязательный RTMP endpoint; небезопасные символы SRS stream path, например точки, нормализуются в безопасное имя stream. Membrane публикует в RTMP только H.264 video с опциональным AAC audio.
- `authMode`: режим playback-авторизации для HLS playlists и Simple-DVR WHEP endpoint: `none`, `static` или `authBackend`
- `authToken`: статический playback token для `authMode=static`; клиент передаёт его как `?token=...`
- `srsStreamMonitorEnabled`: opt-in watchdog через SRS API для камер с `rtmpPushUrl`; если stream пропал из SRS, перезапускает ingest producer
- `srsApiUrl`: базовый URL HTTP API SRS для watchdog, обычно `http://127.0.0.1:1985`

`ffmpeg_nif` теперь является default backend. Он поддерживает простой HLS/fMP4 ingest path и H.264 RTMP push с отключенным audio или известным AAC audio copy через native libavformat `tee` output. Для H.265/HEVC камер оставляйте `rtmpPushUrl` выключенным, если другой компонент не транскодирует их в H.264. `ffmpeg_nif` всё ещё не поддерживает custom `ffmpegInputArgs`, произвольные `ffmpegArgs` и audio transcoding; неподдержанные камеры автоматически выбирают обычный ffmpeg CLI producer. Если native `.so` не собрана или не загрузилась, `FFmpegNifProducer` также делегирует запуск обычному `ffmpeg`. Сборка локального NIF:

```bash
scripts/build-ffmpeg-ingest-nif.sh
```

EMS-lite mirror можно проверить без записи уже накопленного архива:

```bash
mix simple_media_server.dvr.mirror_backfill --camera cam1 --limit 100
```

Для фактической записи `.fmp4` добавьте `--write`. Без `--write` задача всегда работает как dry-run.

После проверки mirror можно проверить и удалить legacy `.m4s`, для которых уже есть
соответствующие `.fmp4`:

```bash
mix simple_media_server.dvr.prune_mirrored_legacy --camera cam1 --limit 1000
```

Для удаления legacy `.m4s` добавьте `--write`. По умолчанию задача тоже работает как
dry-run и не трогает файлы младше одного часа, если не задан `--min-age SECONDS`.
После проверки можно включить `emsLitePruneMirroredLegacyEnabled`, чтобы retention
cycles удаляли mirrored legacy автоматически. При включенном флаге новые
mirrored-сегменты также удаляются сразу после создания `.fmp4`, как только это
разрешает `emsLitePruneMirroredLegacyMinAgeSeconds`.

Полный пример публикации камеры в локальный SRS и выдачи потока через WebRTC WHEP см. в [WEBRTC-SRS-HOWTO.ru.md](./WEBRTC-SRS-HOWTO.ru.md).

## Web-панель администратора

Откройте `http://127.0.0.1:3000/admin`, чтобы управлять потоками и смотреть доступность архива из браузера.

Панель умеет:

- показывать список потоков со статусами `enabled`, `runtimeDesired`, `running`, archive-writing, supervisor, restart, PID, ingest uptime, EMS-lite mirror stats и SRS publish из `GET /api/streams`
- показывать в списке теги из `ffprobeSummary`: video codec, audio codec, bitrate и готовность SRS/WebRTC publish
- фильтровать список потоков кликом по карточкам сводной статистики
- показывать сводные счетчики по всем, включенным, отключенным, пишущим архив, включенным потокам без активной записи архива, запущенным ingest producers, потокам без producer, потокам с последней ошибкой ffprobe, restarting и SRS live/viewer/bitrate stats
- искать и постранично показывать потоки по имени/source URL, выделять видимую страницу и выполнять массовый старт/стоп/включение/отключение/удаление
- добавлять, изменять, временно запускать/останавливать runtime, постоянно включать/выключать и удалять потоки через management API
- задавать глобальный `Auth backend URL` и per-stream режим/token playback-авторизации
- показывать ограниченный in-memory stdout/stderr-style log ingest producer для выбранного потока
- показывать ограниченный in-memory глобальный лог SimpleDVR по управлению потоками, lifecycle ingest, SRS watchdog, retention cleanup, индексации архива, preview и export
- показывать последнюю сохранённую информацию `ffprobe` о выбранном потоке во вкладке `Ffprobe инфо`
- показывать клиентские сессии во вкладке `Клиенты`: SRS playback clients из SRS API и недавние HLS playlist/segment clients, которые видел Simple-DVR; собственные RTMP publisher-сессии Simple-DVR скрываются и считаются отдельно
- показывать состояние сервера во вкладке `Dashboard` из `GET /api/system/status`: загрузку CPU/ядер, load average, RAM/swap, счетчики и top OS-процессов, сетевые counters/rates, использование дисков и BEAM memory/process diagnostics
- включено `segmentWatcher`: `pendingSegments` (сколько сегментов сейчас в debounce-пула) и `staleMessageDrops` (сколько устаревших `segment_ready` сообщений сброшено, чтобы не раздувать mailbox при массовом старте потоков)
- показывать таймлайн архива из `/:camera/recording_status.json`
- воспроизводить live HLS из `/:camera/live.m3u8`
- воспроизводить live WebRTC через SRS/nginx WHEP endpoint; если имя stream в SRS отличается от имени камеры, панель использует `srsStreamName`
- воспроизводить архивный HLS из `/:camera/dvr.m3u8?start=<ISO>&end=<ISO>`
- формировать MP4-ссылку на архив через `/:camera/archive-:from-:duration.mp4`
- показывать URL playback/archive и management API для выбранного потока с кнопками копирования

Старый URL `/dashboard` для совместимости перенаправляет на `/admin#dashboard`.

Статическую страницу `/admin` отдаёт приложение, но операции управления и данные состояния сервера всё равно идут через `/api/streams*`, `/api/config`, `/api/logs`, `/api/sessions` или `/api/system/status` и используют ту же local-only/token защиту. Для production-доступа предпочтителен SSH tunnel до `127.0.0.1:3000`; если remote-управление включается намеренно, задайте токен и `SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE=true`.

Панель может подхватить токен из `/admin?token=<token>` или `/dashboard?token=<token>`; `management_token` и `managementToken` тоже поддерживаются. Браузер сохранит его в `sessionStorage` и уберёт токен из адресной строки. Query-string токены всё равно могут попасть в access logs до этой очистки, поэтому такие ссылки считаются чувствительными.

Если панель открыта через Elixir-порт `3000`, WebRTC недоступен на том же origin, потому что WHEP отдаёт nginx/SRS endpoint. Укажите в панели `WHEP base URL` на публичный WHEP origin, например `https://example.net:8443`.

Тег `SRS publish ok` в списке потоков означает, что у потока есть `rtmpPushUrl`, а SRS сейчас видит опубликованный stream. Это не доказывает, что браузер декодирует видео. При диагностике WebRTC playback разделяйте SRS publish, установление WHEP-сессии и реальное воспроизведение frames в video element.

Если ffprobe завершился ошибкой, SimpleDVR сохраняет ошибку в `ffprobeSummary`, показывает поток в счетчике `Ffprobe error` и автоматически пробует повторить ffprobe через 5 минут, пока статус не станет успешным или настройки потока не изменятся.

Playback-авторизация применяется к HLS playlist endpoints и Simple-DVR endpoint `/:camera/whep/`. DVR segment URLs под `/dvr/...` не дополняются token в сгенерированных playlists. `authBackend` вызывает настроенный `authBackendUrl` с Flussonic-compatible play auth query parameters; поля, которые Simple-DVR не отслеживает, передаются как `NonAvailable`.

## Горячее управление потоками

Runtime-управление синхронизирует camera supervisor без перезапуска сервиса. `enable` и `disable` обновляют in-memory config, записывают нормализованный `config.json` и определяют, стартует ли поток после рестарта сервиса. `start` и `stop` меняют только текущий runtime: можно временно запустить disabled-поток или временно остановить enabled-поток до следующего явного enable/disable/config change или рестарта сервиса. Удаление потока останавливает его процессы и убирает его из конфига, но не удаляет уже записанные DVR-файлы.

Настройки безопасности по умолчанию:

- management API доступен только локально: прямые loopback-запросы принимаются, proxied-запросы с нелокальными `X-Forwarded-For`/`X-Real-IP` отклоняются
- `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN` включает обязательный токен в `Authorization: Bearer <token>` или `X-Management-Token: <token>`
- remote-доступ к management API требует одновременно `SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE=true` и валидный токен

Примеры HTTP API:

```bash
curl http://127.0.0.1:3000/api/streams

curl -X POST http://127.0.0.1:3000/api/streams \
  -H 'content-type: application/json' \
  -d '{"name":"cam3","source":"rtsp://login:password@camera-host/stream","enabled":true,"retentionDays":7}'

curl -X PUT http://127.0.0.1:3000/api/streams/cam3 \
  -H 'content-type: application/json' \
  -d '{"source":"rtsp://login:password@camera-host/new-stream","audioArgs":["-an"],"retentionDays":"6h"}'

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
```

Примеры CLI:

```bash
mix simple_media_server.streams list
mix simple_media_server.streams add --name cam3 --source rtsp://login:password@camera-host/stream --retention-days 7
mix simple_media_server.streams modify cam3 --source rtsp://login:password@camera-host/new-stream --audio-arg=-an --retention-days 180m
mix simple_media_server.streams stop cam3
mix simple_media_server.streams start cam3
mix simple_media_server.streams disable cam3
mix simple_media_server.streams enable cam3
mix simple_media_server.streams delete cam3
mix simple_media_server.streams bulk start cam1 cam2
mix simple_media_server.streams bulk-status bulk-1
mix simple_media_server.streams stop cam1 cam2
```

Если задан токен, передайте его как `--token <token>` или экспортируйте `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN`.

Для сложных `ffmpegArgs` или `ffmpegInputArgs` удобнее использовать `--file camera.json` или `--data '{"ffmpegArgs":["-bsf:v","dump_extra"]}'`, чтобы shell не съедал ffmpeg-флаги.

## Привязка к серверу

SimpleDVR поддерживает опциональную host-bound лицензию. По умолчанию проверка выключена, поэтому локальная разработка и тестовые инсталляции не требуют лицензии. Если включить `SIMPLE_DVR_LICENSE_REQUIRED=true`, приложение при старте проверит подписанный JSON-файл лицензии и завершит запуск, если подпись неверна, лицензия просрочена или fingerprint текущего сервера не входит в список разрешённых.

Модель такая: приватный RSA-ключ хранится вне сервера и вне основного репозитория, публичный ключ лежит в `priv/license/simple-dvr-license-public.pem` и компилируется в release, а `license.json` содержит разрешённый host fingerprint и подпись payload. Это защищает от простого копирования release/config на другой сервер. Это не абсолютная DRM-защита от администратора с root-доступом, который может заменить бинарник или окружение.

Где что хранить:

- основной репозиторий `SimpleDVR`: только публичный verification key в `priv/license/simple-dvr-license-public.pem`; приватные ключи и выданные license-файлы сюда не добавлять
- приватный Gitap-репозиторий `SesameWare/SimpleDVR-License-Keys`: production private key, production public key, fingerprints серверов и выданные `license.json`
- сервер с SimpleDVR: только свой `license.json` и systemd-переменные `SIMPLE_DVR_LICENSE_REQUIRED=true` / `SIMPLE_DVR_LICENSE_PATH=...`; private key на сервер не копировать

Рекомендуемая структура приватного key-repo:

```text
private/production/simple-dvr-license-private.pem
public/production/simple-dvr-license-public.pem
clients/<server-name>/fingerprint.txt
clients/<server-name>/license.json
clients/<server-name>/public/
```

`clients/<server-name>/public/` можно использовать для публичных ключей клиента или оператора, если они нужны для обмена доступами, интеграций или будущей ротации. Секретные клиентские ключи туда не складывать.

Короткий workflow:

```bash
# Один раз на машине выпуска лицензий. Приватный ключ писать только в private key-repo.
mkdir -p ../SimpleDVR-License-Keys/private/production ../SimpleDVR-License-Keys/public/production
openssl genrsa -out ../SimpleDVR-License-Keys/private/production/simple-dvr-license-private.pem 3072
openssl rsa -in ../SimpleDVR-License-Keys/private/production/simple-dvr-license-private.pem -pubout -out ../SimpleDVR-License-Keys/public/production/simple-dvr-license-public.pem

# Если ключ ротируется, замените priv/license/simple-dvr-license-public.pem.
# Обычная production-сборка автоматически встраивает этот public key в BEAM-код.
MIX_ENV=prod mix release

# На целевом сервере получить fingerprint можно без исходников через release eval.
/opt/simple-dvr/_build/prod/rel/simple_media_server/bin/simple_media_server eval \
  'IO.puts(Jason.encode!(SimpleMediaServer.HostFingerprint.snapshot(), pretty: true))'

# На машине выпуска лицензий подписать license.json.
mix simple_media_server.license sign \
  --fingerprint <fingerprint> \
  --private-key ../SimpleDVR-License-Keys/private/production/simple-dvr-license-private.pem \
  --server-name video-server-1 \
  --out ../SimpleDVR-License-Keys/clients/video-server-1/license.json

# На сервере положить лицензию и включить обязательную проверку.
sudo install -m 0640 -o simple-dvr -g simple-dvr ../SimpleDVR-License-Keys/clients/video-server-1/license.json /var/lib/simple-dvr/license.json
sudo systemctl edit simple-dvr
```

В override systemd добавьте:

```ini
[Service]
Environment=SIMPLE_DVR_LICENSE_REQUIRED=true
Environment=SIMPLE_DVR_LICENSE_PATH=/var/lib/simple-dvr/license.json
```

Если `license.json` лежит по указанному пути даже без `SIMPLE_DVR_LICENSE_REQUIRED=true`, SimpleDVR всё равно проверит его и не стартует с повреждённой или неподходящей лицензией.

## Тестовый unprotected deploy на rbt

Для внутреннего стенда `rbt` можно ускорить проверку изменений без выпуска host-bound лицензии:

```bash
scripts/deploy-rbt-unprotected.sh
```

Скрипт синхронизирует текущий checkout на `rbt:/opt/simple-dvr`, собирает `MIX_ENV=prod` release на самом сервере и ставит systemd override с:

```ini
[Service]
Environment=SIMPLE_DVR_LICENSE_REQUIRED=false
Environment=SIMPLE_DVR_LICENSE_PATH=/var/lib/simple-dvr/unprotected-license-disabled.json
```

`config.json` намеренно не копируется и не перезаписывается. Если на стенде другие пути или имя unit, задайте переменные:

```bash
RBT_HOST=rbt REMOTE_DIR=/opt/simple-dvr SERVICE=simple-dvr \
REMOTE_CONFIG_PATH=/opt/simple-dvr/config.json scripts/deploy-rbt-unprotected.sh
```

Для хостов с пустым `/tmp` можно принудительно указать tmpdir для сборки:

```bash
BUILD_TMP_DIR=/var/dvr/tmp RBT_HOST=rbt ... scripts/deploy-rbt-unprotected.sh
```

После deploy можно запустить smoke-check: он проверит состояние сервиса,
effective producer по камерам, свежий рост архива, live playlist, preview и
последние error-like строки journal без вывода source URL:

```bash
RBT_HOST=rbt SERVICE=simple-dvr scripts/rbt-smoke-check.sh
```

Этот режим предназначен только для внутреннего тестирования миграций вроде перехода к EMS-lite/Membrane storage contract.

## Примечания по systemd

Если запускаете как сервис, проверьте:

- `WorkingDirectory` указывает на реальную директорию проекта.
- `ExecStart` указывает на release executable в `_build/prod/rel/simple_media_server/bin/simple_media_server`.
- Production unit обязательно должен задавать `Environment=ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none`. Это отключает BEAM scheduler busy-wait; на хостах с сотнями потоков включенный busy-wait может давать заметную загрузку CPU даже у пустого `beam.smp`.

## Лицензия

Лицензия: [LICENSE](./LICENSE).
