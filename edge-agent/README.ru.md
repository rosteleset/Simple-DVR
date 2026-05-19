# SesameDVR Edge Agent

Первичный NanoPi-side MVP для edge-агента SesameDVR.

Агент рассчитан на NanoPi NEO3 Plus 1G / Armbian / Debian ARM64 и работает как
отдельный сервис за NAT. Все внешние соединения инициируются агентом:

- локальный web UI: `http://<nanopi-lan-ip>:8080`;
- control plane: WebSocket over HTTPS к SesameDVR;
- media plane: локальный RTSP camera pull и RTMP publish в SesameDVR;
- ONVIF config хранится локально на агенте, события собираются агентом через
  PullPoint, если камера его поддерживает.

## Что уже реализовано

- Локальный HTTP UI/API.
- First-run локальный admin password.
- Локальный JSON config с правами `0600`.
- Enrollment-запрос на `POST /api/agents/enroll`.
- WebSocket control client `/agent/v1/connect` с reconnect/backoff.
- Heartbeat/status сообщений в SesameDVR.
- Команды control plane:
  - `list_cameras`;
  - `scan_onvif`;
  - `test_camera`;
  - `collect_diagnostics`;
  - `agent_log_tail`;
  - `update_camera_config`;
  - `delete_camera_config`;
  - `start_media`;
  - `stop_media`;
  - `restart_media`;
  - `start_onvif_events`;
  - `stop_onvif_events`.
- Локальная очередь команд с `commandId`-идемпотентностью, per-command
  timeout, отменой через `cancel_command` и краткой историей в `/api/status`.
- RTSP reachability test.
- ONVIF WS-Discovery scan в локальной сети.
- Кэш последнего ONVIF discovery scan в `/api/status` и отправка
  `onvif_discovery` в control plane.
- ONVIF SOAP test для камеры:
  - WS-Security UsernameToken Digest;
  - `GetCapabilities`;
  - `GetProfiles`.
- Базовый ONVIF PullPoint collector:
  - `CreatePullPointSubscription`;
  - периодический `PullMessages`;
  - fallback polling через короткоживущую subscription +
    `SetSynchronizationPoint`, если постоянный PullPoint loop срывается;
  - reconnect/backoff;
  - отправка `onvif_events_batch` в SesameDVR по control WebSocket.
- Bounded persistent spool для ONVIF events на время WAN/control disconnect:
  события пишутся в state-dir агента, восстанавливаются после рестарта и
  отправляются повторно до подтверждённой доставки; dedupe выполняется по
  `eventId`.
- Resource monitor:
  - CPU/load;
  - RAM;
  - process RSS/runtime memory;
  - root/config disk usage;
  - network interface summary;
  - warnings для high memory/disk/load.
- Diagnostics bundle с redacted config/status/logs/network info.
- `MediaRunner` interface.
- RTSP -> RTMP forwarding через backend `ffmpeg_process`
  (`ffmpeg -c copy -f flv`).
- Reconnect loop с exponential backoff для активных media sessions.
- Базовая диагностика `ffmpeg_process`: output bitrate, bytes, output time,
  frames, speed, restarts, next retry, classified reconnect reason.
- Заготовка под backend `native_ffmpeg` через build tag `ffmpeg_native`.
- Ring log с redaction токенов/паролей.
- systemd unit и install script для NanoPi.
- OpenWrt/FriendlyWrt install script для NanoPi с `apk`/`procd`.

## Что ещё не реализовано

- Реализация `native_ffmpeg` backend без внешнего процесса `ffmpeg`.
- Расширенная нормализация ONVIF events.
- Managed update агента с SesameDVR.

## Сборка

На машине с Go:

```bash
cd edge-agent
GOOS=linux GOARCH=arm64 go build -o bin/sesame-dvr-edge-agent ./cmd/sesame-dvr-edge-agent
```

Для локальной проверки на macOS/Linux:

```bash
cd edge-agent
go run ./cmd/sesame-dvr-edge-agent -config ./config.local.json
```

В текущей рабочей среде Codex `go` может быть не установлен; в этом случае
проверить сборку можно на builder-машине или непосредственно на NanoPi.

## Установка на NanoPi Debian/Armbian

Скопировать каталог `edge-agent` или только бинарник, `config.example.json` и
`install/` на NanoPi, затем:

```bash
cd edge-agent
sudo install/install-nanopi.sh \
  --binary ./bin/sesame-dvr-edge-agent \
  --agent-name home-nanopi-1 \
  --server-url https://dvr.example.com
```

Сервис:

```bash
sudo systemctl status sesame-dvr-edge-agent
sudo journalctl -u sesame-dvr-edge-agent -f
```

Конфиг:

```text
/etc/sesame-dvr-edge-agent/config.json
```

## Установка на NanoPi OpenWrt/FriendlyWrt

Если устройство работает на OpenWrt/FriendlyWrt с `apk` и `procd`:

```bash
cd edge-agent
sudo install/install-openwrt.sh \
  --binary ./bin/sesame-dvr-edge-agent \
  --agent-name home-nanopi-1 \
  --server-url https://dvr.example.com
```

Скрипт ставит `ffmpeg` через `apk add ffmpeg`, если его ещё нет. Если `ffmpeg`
надо поставить отдельно:

```bash
sudo install/install-openwrt.sh --binary ./bin/sesame-dvr-edge-agent --skip-ffmpeg
```

На OpenWrt пакетный `ffmpeg` может быть собран без H.264/H.265 parsers и
decoder-ов. В таком виде он не подходит даже для RTSP -> RTMP forwarding через
`-c copy`: FFmpeg не может получить параметры потока и записать FLV/RTMP
header. Для NanoPi/FriendlyWrt соберите отдельный минимальный binary для edge
forwarding:

```bash
sudo install/build-ffmpeg-edge-openwrt.sh
```

После сборки укажите в `/etc/sesame-dvr-edge-agent/config.json`:

```json
{
  "ffmpegPath": "/usr/bin/ffmpeg-edge",
  "snapshotFfmpegPath": "/usr/bin/ffmpeg-edge"
}
```

`build-ffmpeg-edge-openwrt.sh` включает RTSP/RTMP, FLV muxer, H.264/H.265
parsers и минимальный decode path для JPEG snapshot fallback. Старый
`build-ffmpeg-snapshot-openwrt.sh` оставлен только для случаев, когда системный
`ffmpegPath` уже умеет RTSP -> RTMP forwarding, но не умеет делать снимки.

Bootstrap-флаги `--agent-name`, `--listen`, `--server-url`,
`--max-concurrent-media` применяются только при первом создании
`/etc/sesame-dvr-edge-agent/config.json`. Если config уже существует, installer
его не перезаписывает.

Сервис:

```bash
/etc/init.d/sesame-dvr-edge-agent status
logread -f | grep sesame-dvr-edge-agent
```

## Локальный UI/API

Открыть:

```text
http://<nanopi-lan-ip>:8080
```

При первом запуске UI попросит задать локальный admin password. После этого в UI
можно:

- указать `serverUrl`;
- выполнить enrollment по enrollment password;
- добавить RTSP-камеры;
- проверить TCP-доступность RTSP endpoint;
- смотреть status/logs.

## Media forwarding

Команда `start_media` от SesameDVR должна передавать:

```json
{
  "cameraId": "garage",
  "streamName": "agent-garage",
  "publishToken": "short-lived-token",
  "rtmpBaseUrl": "rtmp://dvr.example.com"
}
```

Агент построит publish URL:

```text
rtmp://dvr.example.com/push/agent-garage?token=<publishToken>
```

Если сервер уже передал полный `publishUrl`, агент использует его как есть.

По умолчанию используется media backend `ffmpeg_process`. Он запускает `ffmpeg`
в режиме stream copy:

```text
ffmpeg -rtsp_transport <rtspTransport> -timeout 5000000 \
  -fflags +genpts+igndts+discardcorrupt \
  -analyzeduration 5000000 -probesize 5000000 \
  -i <rtspUrl> -map 0:v:0? -map 0:a:0? -c copy \
  -avoid_negative_ts make_zero -max_interleave_delta 0 \
  -muxdelay 0 -muxpreload 0 -f flv <publishUrl>
```

Это MVP-режим. Он не декодирует видео и не должен создавать большую CPU-нагрузку,
но требует установленный `ffmpeg` на NanoPi. Для камер, которые отдают RTSP с
немонотонными DTS, можно включить `rtmpTimestampRewriteFps` в camera config.
Тогда агент добавит `-bsf:v setts=...`, перепишет video PTS/DTS без
перекодирования и отключит audio в RTMP publish, чтобы не публиковать второй
битый таймлайн. По умолчанию `rtspTransport=tcp`; для камер, которые ломают
RTSP-over-TCP interleaved поток (`CSeq ... expected, ... received`), можно
поставить `rtspTransport=udp` в настройках конкретной камеры.

Активная media session живёт до команды `stop_media`. Если `ffmpeg` завершился
из-за сетевого обрыва или EOF, агент перезапускает runner с exponential backoff
до 30 секунд. Прогресс берётся из `ffmpeg -progress pipe:1` и отображается в
локальном `/api/status` и local UI.

Опциональный backend `native_ffmpeg` использует libavformat/libavcodec/libavutil
для RTSP demux и RTMP/FLV mux без decode/encode. Он собирается только с build
tag `ffmpeg_native`; обычная сборка по умолчанию продолжает использовать
`ffmpeg_process`.

Для OpenWrt/FriendlyWrt можно сначала собрать минимальные shared FFmpeg
headers/libs:

```sh
edge-agent/install/build-ffmpeg-native-openwrt.sh
```

После этого агент собирается так:

```sh
export CGO_ENABLED=1
export CGO_CFLAGS="-I/opt/sesame-ffmpeg-native/include"
export CGO_LDFLAGS="-L/opt/sesame-ffmpeg-native/lib/cgo-shims -L/opt/sesame-ffmpeg-native/lib -Wl,-rpath,/opt/sesame-ffmpeg-native/lib"
go build -tags ffmpeg_native -o bin/sesame-dvr-edge-agent ./cmd/sesame-dvr-edge-agent
```

На FriendlyWrt/OpenWrt helper создаёт build-time shims для `-lpthread` и
`-lresolv`, потому что musl держит эти символы в `libc`, а Go CGO всё равно
передаёт эти linker flags.

Если для камеры задан `rtmpTimestampRewriteFps`, native backend применяет
libavcodec `setts` bitstream filter и отключает audio passthrough, как
`ffmpeg_process`. Для HEVC publish в RTMP/FLV backend выставляет codec tag
`hvc1`; без этого некоторые RTMP pull-клиенты получают HEVC stream header,
который не подходит для дальнейшего fMP4 archive ingest.

Перед включением `mediaRunner=native_ffmpeg` на камерах нужен отдельный
soak-test. `ffmpeg_process` должен оставаться fallback.
