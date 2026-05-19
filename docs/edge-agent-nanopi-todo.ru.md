# TODO: SesameDVR Edge Agent для NanoPi

Дата создания: 2026-05-17.

Цель: добавить в SesameDVR поддержку удалённых edge-агентов, которые стоят в
локальных сетях за NAT, имеют собственный локальный web-интерфейс и сами
подключаются к SesameDVR. Агент должен давать SesameDVR управляемый доступ к
локальным камерам, собирать ONVIF-события и доставлять RTSP-потоки камер до
центрального SesameDVR.

Первый target device: `NanoPi NEO3 Plus 1G`.

## Принятые решения

- Агент является отдельным продуктовым компонентом: `SesameDVR Edge Agent`.
- Агент работает за NAT без входящих портов снаружи: все связи с SesameDVR
  инициирует сам агент.
- У агента есть локальный web UI, доступный из локальной сети.
- Один SesameDVR обслуживает несколько агентов.
- Первичная авторизация агента выполняется по паролю, заданному на SesameDVR
  или в enrollment flow.
- После успешной регистрации агент получает долгоживущий agent token/secret и
  дальше не хранит исходный пароль.
- Control plane: исходящий `WebSocket over HTTPS` от агента к SesameDVR.
- Media plane MVP: агент читает локальные камеры по RTSP и публикует поток в
  SesameDVR через общий push ingest endpoint.
- Push ingest endpoint должен быть общим для Edge Agent и камер, которые сами
  умеют публиковать поток наружу.
- Первый push ingest транспорт: `RTMP publish`; добавлен live-вариант
  `SRT/MPEG-TS` для участка Edge Agent -> SesameDVR.
- Транскодирование не является задачей MVP. Агент должен по возможности делать
  stream copy/remux и не тратить CPU на decode/encode.
- ONVIF collectors запускаются на агенте, потому что камеры находятся в его
  локальной сети.
- ONVIF events доставляются в SesameDVR через control connection или HTTPS
  batch API.
- SesameDVR остаётся владельцем архива, playback, пользователей, лицензии,
  retention и публичных ссылок.
- Серверная часть Edge Agent в SesameDVR включается отдельной license feature
  `edge_agent`.
- Agent config хранит локальные credentials камер, потому что SesameDVR не
  должен напрямую ходить к камерам за NAT.

## Целевая модель

```text
Browser in LAN
  -> http://nanopi.local:8080
     -> SesameDVR Edge Agent local UI

SesameDVR Edge Agent
  -> HTTPS/WebSocket control connection
     -> https://dvr.example.com/agent/v1/connect

SesameDVR Edge Agent
  -> RTSP
     -> local camera 192.168.1.20

SesameDVR Edge Agent
  -> RTMP publish or SRT/MPEG-TS caller
     -> rtmp://dvr.example.com/push/<streamName>?token=...
     -> srt://dvr.example.com:<shared-srt-port>?mode=caller&streamid=sesame:stream=<streamName>

SesameDVR
  -> archive fMP4 writer
  -> SegmentIndex / GlobalCatalog
  -> HLS / WebRTC / MP4 export
```

## Terminology

- `agent` — установленный edge-agent instance.
- `agentId` — стабильный идентификатор агента на SesameDVR.
- `agentSecret` — долгоживущий секрет агента после регистрации.
- `agentPassword` — пароль для первичной регистрации или re-enroll.
- `agentCameraId` — стабильный ID локальной камеры внутри агента.
- `agent stream` — поток SesameDVR, source которого обслуживается агентом.
- `push ingest session` — активная публикация media в SesameDVR.
- `publishToken` — секрет публикации media. Для внешней камеры это
  долгоживущий ротируемый token потока, для агента — короткоживущий session
  token, выданный командой `start_media`.

## Конфиг агента

Минимальный локальный config:

```json
{
  "agentName": "home-nanopi-1",
  "listen": "0.0.0.0:8080",
  "serverUrl": "https://rbt.sesameware.com:8443",
  "agentId": "agt_...",
  "agentSecret": "...",
  "cameras": [
    {
      "id": "garage",
      "name": "Гараж",
      "rtspUrl": "rtsp://admin:password@192.168.1.20:554/Streaming/Channels/101",
      "rtspTransport": "tcp",
      "snapshotUrl": "http://admin:password@192.168.1.20/snapshot.jpg",
      "onvif": {
        "enabled": true,
        "host": "192.168.1.20",
        "port": 80,
        "path": "/onvif/device_service",
        "username": "admin",
        "password": "password"
      }
    }
  ]
}
```

## SesameDVR: data model

- [x] Добавить `Config.Agent`:
  - `id`;
  - `name`;
  - `enabled`;
  - `passwordHash` или enrollment password hash;
  - `secretHash`;
  - `createdAt`;
  - `lastSeenAt`;
  - `version`;
  - `capabilities`;
  - `status`.
- [x] Добавить `Config.AgentCamera` или отдельный `agentCameras` snapshot:
  - `agentId`;
  - `agentCameraId`;
  - `name`;
  - `sourceKind`;
  - `rtspUrlRedacted`;
  - `rtspTransport`: `tcp` по умолчанию, `udp` для камер с проблемами
    RTSP interleaved-over-TCP;
  - `snapshotUrlRedacted`;
  - `onvifStatus`;
  - `mediaStatus`;
  - `lastSeenAt`.
- [x] Расширить `Config.Camera` для push source:
  - `sourceType: "direct" | "push"`;
  - `push.transport: "rtmp" | "srt"`;
  - `push.publisherKind: "external" | "agent"`;
  - `push.streamName`;
  - `push.tokenHash` для внешнего publisher-а;
  - `push.agentId` только для agent publisher;
  - `push.agentCameraId` только для agent publisher;
  - `push.requested: true | false`.
- [x] Не смешивать playback authorization и ingest authorization:
  - существующий `authMode` остаётся настройкой доступа зрителей к
    playback/embed/API потока: `none`, `static`, `auth_backend`;
  - авторизация агента выполняется отдельно через `agentId + agentSecret`;
  - авторизация media publish выполняется через `publishToken`;
  - для agent publisher SesameDVR выдаёт короткоживущий `publishToken`
    командой `start_media`;
  - для external publisher SesameDVR хранит hash долгоживущего ротируемого
    token конкретного потока.
- [x] Сохранить совместимость существующих direct RTSP/HTTP sources.
- [x] Не хранить полный RTSP URL локальной камеры в SesameDVR, если камера
  обслуживается агентом. Для UI достаточно redacted URL/host.

## SesameDVR: agent control plane

- [x] Добавить endpoint регистрации агента:
  - `POST /api/agents/enroll`;
  - вход: `agentName`, `password`, `hardware`, `version`, `capabilities`;
  - выход: `agentId`, `agentSecret`, `serverTime`, `controlUrl`.
- [x] Добавить endpoint WebSocket control connection:
  - `/agent/v1/connect`;
  - auth: `agentId + agentSecret`;
  - heartbeat/ping;
  - reconnect с backoff на стороне агента.
- [x] Реализовать registry активных агентов в SesameDVR:
  - online/offline;
  - last heartbeat;
  - remote address;
  - version;
  - uptime;
  - active media sessions;
  - active ONVIF collectors.
- [x] Добавить транспорт команд SesameDVR -> агент:
  - `list_cameras`;
  - `scan_onvif`;
  - `test_camera`;
  - `start_media`;
  - `stop_media`;
  - `restart_media`;
  - `start_onvif_events`;
  - `stop_onvif_events`;
  - `get_snapshot`;
  - `update_camera_config`;
  - `delete_camera_config`;
  - `collect_diagnostics`.
- [x] Добавить базовые ответы агент -> SesameDVR:
  - `command_ack`;
  - `command_result`;
  - `camera_snapshot`;
  - `media_status`;
  - `onvif_status`;
- [x] Реализовать прикладную обработку команд на стороне Edge Agent:
  - [x] `list_cameras`;
  - [x] `scan_onvif`;
  - [x] `test_camera`;
  - [x] `start_media`;
  - [x] `stop_media`;
  - [x] `restart_media`;
  - [x] `start_onvif_events`;
  - [x] `stop_onvif_events`;
  - [x] `get_snapshot`;
  - [x] `update_camera_config`;
  - [x] `delete_camera_config`;
  - [x] `collect_diagnostics`.
  - [x] `diagnostics_result`;
  - [x] `agent_log_tail`.
- [x] Сделать idempotency для команд, чтобы reconnect не запускал дублирующие
  media sessions.
- [x] Добавить server-side timeout команд.
- [x] Показать понятные причины ошибок команд в UI.
  - [x] Показывать reason/error/message рядом со статусом команды в списке
    последних команд агента.
- [x] Реализовать low-latency camshot через агента:
  - [x] `GET /api/agents/:id/cameras/:cameraId/snapshot.jpg` на стороне
    SesameDVR проксирует запрос через WebSocket команду `get_snapshot`;
  - [x] на NanoPi cache снимков хранится только в RAM, без записи на flash;
  - [x] cache TTL короткий, по умолчанию 1 секунда;
  - [x] параллельные запросы к одной камере coalesced в один fetch;
  - [x] порядок источников: ручной HTTP/HTTPS `snapshotUrl`, ONVIF
    `GetSnapshotUri`, затем fallback один кадр из RTSP через ffmpeg process;
  - [x] ручной `snapshotUrl` нужен для камер без ONVIF snapshot endpoint.
  - [x] Добавить отдельный `snapshotFfmpegPath`, чтобы RTSP snapshot fallback
    мог использовать отдельный ffmpeg с software H.264 decoder, не меняя
    основной `ffmpegPath` для RTSP -> RTMP forwarding.

## SesameDVR: push media ingest

- [x] Добавить абстракцию `push ingest endpoint`, отделённую от прямого
  RTSP-ingest.
  - [x] Добавить server-side реестр `push ingest sessions` для общей
    авторизации publish, диагностики и single-publisher lock.
  - [x] Добавить HTTP callback API для RTMP frontend:
    `/api/push-ingest/rtmp/publish`, `/update`, `/done`.
- [ ] Реализовать RTMP publish endpoint MVP:
  - [x] общий URL вида
    `rtmp://<host>/push/<streamName>?token=<publishToken>`;
  - внешний publisher использует долгоживущий ротируемый token потока;
  - [x] Edge Agent получает короткоживущий token в команде `start_media`;
  - [x] token привязан к stream, publisher kind и ожидаемому publisher;
  - [x] publish без валидного token отклоняется на уровне session registry.
- [ ] Связать RTMP publish session с `Config.Camera`:
  - [x] `camera.name`;
  - [x] `push.streamName`;
  - [x] `push.publisherKind`;
  - [x] `agentId`/`agentCameraId`, если publisher является Edge Agent;
  - expected codecs;
  - retention;
  - [x] license stream count.
- [x] Подключить входящий push media к существующему archive pipeline:
  - [x] запускать обычный native ingest runtime для push-камер через локальный
    RTMP pull URL;
  - [x] fMP4 segment writer;
  - [x] `ArchiveTargetBroker`;
  - [x] `ArchiveIndexQueue`;
  - [x] `SegmentIndex`;
  - [x] previews;
  - [x] live HLS;
  - live WebRTC.
- [ ] Поддержать минимум:
  - H.264 video;
  - AAC audio;
  - no-audio streams.
- [ ] Проверить H.265/HEVC через RTMP отдельно. Если RTMP-клиенты/камеры
  ограничивают HEVC, вынести в отдельный compatibility item.
- [x] Не запускать `ffmpeg` CLI как обязательный server-side ingest fallback.
- [x] Добавить диагностику push ingest на уровне session registry:
  - connected/disconnected;
  - bytes/sec;
  - packets/sec;
  - codec;
  - last keyframe;
  - last segment;
  - restart reason;
  - publish auth failures.
- [x] Добавить защиту от нескольких одновременных publishers для одной камеры.
- [x] Добавить cleanup stale push sessions.
- [ ] Добавить нагрузочные тесты с несколькими агентами и десятками потоков.

## SesameDVR: ONVIF events через агента

- [x] Добавить API для приёма ONVIF events от агента:
  - по WebSocket control connection;
  - или `POST /api/agents/:agentId/onvif/events/batch`.
- [x] Схема event:
  - `agentId`;
  - `agentCameraId`;
  - `streamName`;
  - `eventId`;
  - `eventType`;
  - `topic`;
  - `utcMs`;
  - `payload`;
  - `sourceStatus`.
- [x] Дедупликация событий по `{agentId, agentCameraId, eventId}` или
  `{topic, utcMs, payloadHash}`.
- [x] Подключить agent ONVIF events к существующему `Onvif.EventStore`.
- [x] В UI потока показывать источник событий:
  - [x] `local SesameDVR ONVIF`;
  - [x] `agent ONVIF`;
  - [x] `disabled`;
  - [x] `offline`.
- [x] Реализовать lifecycle collectors:
  - [x] start/stop from SesameDVR UI;
  - [x] restart media on agent reconnect;
  - [x] restart ONVIF collectors on agent reconnect;
  - [x] degraded status при offline agent.

## SesameDVR: Web UI

- [x] Добавить раздел `Агенты`.
- [x] Список агентов:
  - [x] name;
  - [x] online/offline;
  - [x] version;
  - [x] uptime;
  - [x] lastSeen;
  - [x] cameras count;
  - [x] active media;
  - [x] active ONVIF collectors;
  - [x] errors.
- [x] Карточка агента:
  - [x] общая информация;
  - [x] local network info;
  - [x] capabilities;
  - [x] cameras discovered/configured;
  - [x] diagnostics request;
  - [x] logs tail.
- [x] Enrollment UI:
  - [x] создать agent password;
  - [x] показать server URL;
  - [x] показать инструкцию настройки агента;
  - [x] revoke agent secret;
  - [x] delete agent config;
  - [x] rotate agent secret.
- [x] В форме потока добавить единый source type:
  - `Прямой RTSP/HTTP`;
  - `RTMP push`, без разделения external/agent на уровне source type.
- [x] Для `RTMP push`, когда publisher является внешним устройством:
  - [x] backend API генерирует RTMP publish URL;
  - [x] backend API генерирует/ротирует publish token;
  - [x] показать RTMP publish URL в UI;
  - [x] сгенерировать/ротировать publish token в UI;
  - [x] показать статус последнего publisher;
  - [x] показать ошибку последней авторизации publish.
- [x] Для `RTMP push`, когда publisher является Edge Agent камерой:
  - [x] select agent;
  - [x] select agent camera;
  - [x] кнопка refresh cameras;
  - [x] кнопка scan;
  - [x] кнопка test;
  - [x] статус media/ONVIF;
  - [x] redacted локальный RTSP URL.
- [x] На карточке потока показывать бейджи:
  - [x] `agent`;
  - [x] `agent online/offline`;
  - [x] `push ingest connected`;
  - [x] `ONVIF via agent`.
- [x] Добавить bulk actions для agent cameras:
  - [x] start media;
  - [x] stop media;
  - [x] restart media;
  - [x] start ONVIF events;
  - [x] stop ONVIF events.
- [x] Не показывать agent secret/token в браузере после enrollment.

## SesameDVR: API

- [x] `GET /api/agents`
- [x] `POST /api/agents`
- [x] `GET /api/agents/:id`
- [x] `PATCH /api/agents/:id`
- [x] `DELETE /api/agents/:id`
- [x] `POST /api/agents/:id/enrollment-password`
- [x] `POST /api/agents/:id/revoke`
- [x] `POST /api/agents/:id/commands`
- [x] `GET /api/agents/:id/commands`
- [x] `GET /api/agents/:id/cameras`
- [x] `POST /api/agents/:id/cameras/scan`
- [x] `POST /api/agents/:id/diagnostics`
- [x] `GET /api/agents/:id/logs`
  - in-memory tail from `log` / `logs` / `log_batch` WebSocket messages.
- [x] Добавить API docs для agent endpoints и сообщений:
  `docs/edge-agent-api.ru.md`.

## SesameDVR Edge Agent: platform

- [x] Выбрать implementation language.
  - Рекомендация для NanoPi 1G: Go.
  - Причины: один статический binary, низкий RSS, простая cross-compile,
    удобный systemd service, встроенный HTTP/WebSocket stack.
- [x] Target OS:
  - Armbian/Debian на ARM64;
  - systemd service;
  - read-only friendly config/state paths.
- [x] Runtime paths:
  - binary: `/usr/local/bin/sesame-dvr-edge-agent`;
  - config: `/etc/sesame-dvr-edge-agent/config.json`;
  - state: `/var/lib/sesame-dvr-edge-agent`;
  - logs: journald.
- [x] Сделать installer script для NanoPi: detect architecture, install binary,
  create user, write systemd unit, start service.
- [x] Сделать installer script для NanoPi OpenWrt/FriendlyWrt:
  - `apk add ffmpeg`;
  - script `install/build-ffmpeg-snapshot-openwrt.sh` для сборки отдельного
    `/usr/bin/ffmpeg-snapshot` с native H.264 decoder на OpenWrt, где пакетный
    ffmpeg собран без H.264 decode;
  - script `install/build-ffmpeg-edge-openwrt.sh` для сборки
    `/usr/bin/ffmpeg-edge` с RTSP/RTMP, FLV muxer и H.264/H.265 parsers для
    RTSP -> RTMP forwarding;
  - procd init script;
  - `/usr/bin/sesame-dvr-edge-agent`;
  - `/etc/sesame-dvr-edge-agent/config.json`.
- [x] Доработать installer script для NanoPi:
  - [x] open local HTTP port only on LAN interface if requested;
  - [x] optional firewall helper;
  - [x] optional config bootstrap from command-line flags.
- [ ] Поддержать update mechanism:
  - manual install initially;
  - future: SesameDVR-managed update command.

## SesameDVR Edge Agent: local web UI

- [x] Local UI на `http://<agent-lan-ip>:8080`.
- [x] Локальная авторизация:
  - admin password;
  - first-run password setup;
  - session cookie.
- [x] Страница подключения к SesameDVR:
  - server URL;
  - agent name;
  - enrollment password;
  - connect/register;
  - connection status.
- [x] Страница камер: manual add/edit RTSP camera, RTSP reachability test,
  ONVIF scan, enable/disable media forwarding, enable/disable ONVIF flag.
- [x] Доработать страницу камер:
  - test ONVIF;
- [x] Доработать страницу камер:
  - preview snapshot if cheap enough;
- [x] Страница статуса: uptime, memory, active media sessions, WebSocket
  status, last server command, errors.
- [x] Доработать страницу статуса:
  - CPU/RAM;
  - disk usage;
  - uptime;
  - active RTSP sessions;
  - active push sessions;
  - WebSocket status;
  - last server command;
  - errors.
- [x] Страница logs: last N logs with redaction.
- [x] Страница diagnostics:
  - last N logs;
  - download diagnostics bundle;
  - redaction of passwords/tokens/RTSP credentials.

## SesameDVR Edge Agent: control client

- [x] WebSocket client with reconnect/backoff.
- [x] Heartbeat:
  - agent -> server ping/status every N seconds;
  - server marks offline after timeout.
- [x] Persistent command runner:
  - command queue;
  - cancellation;
  - per-command timeout;
  - idempotency key.
- [x] Camera inventory sync: agent reports configured cameras and redacted
  URLs.
- [x] Camera discovery sync:
  - agent reports configured cameras;
  - agent reports discovered ONVIF candidates;
  - agent reports redacted URLs only.
- [x] Agent capabilities:
  - supported media transports;
  - supported codecs;
  - ONVIF modes;
  - local version/build;
  - platform/arch.

## SesameDVR Edge Agent: RTSP -> SesameDVR media

- [ ] Implement native RTSP client.
- [x] Implement MVP RTSP handling through external `ffmpeg` process.
- [x] Ввести базовый интерфейс `MediaRunner`:
  - единый lifecycle для `start_media` / `stop_media` / `restart_media`;
- [x] Доработать единую диагностику `MediaRunner`:
  - [x] единая диагностика: codec, keyframe, last packet, reconnect reason;
  - [x] единая redaction policy для RTSP URL и publish token.
- [x] Добавить базовую диагностику `ffmpeg_process` runner:
  - connected;
  - output bytes;
  - output bitrate;
  - output time;
  - video frames;
  - speed;
  - restarts / next retry.
- [x] Оставить `ffmpeg_process` runner как MVP и fallback:
  - запуск отдельного процесса `ffmpeg`;
  - `-c copy`, без decode/encode;
  - простой rollback, если native backend нестабилен.
- [x] Добавить build-tag skeleton для опционального `native_ffmpeg` runner.
- [x] Реализовать initial опциональный `native_ffmpeg` runner:
  - build tag: `ffmpeg_native`;
  - [x] использовать libavformat/libavcodec/libavutil для RTSP demux и RTMP/FLV mux;
  - [x] не использовать decode/encode;
  - [x] interrupt callback для корректного stop/reconnect/timeouts;
  - [x] базовые counters/metrics без парсинга stderr;
  - [x] оставить `ffmpeg_process` fallback.
  - [x] для `rtmpTimestampRewriteFps` использовать native `setts` bitstream
    filter, чтобы timestamp rewrite совпадал с `ffmpeg_process`;
  - [x] для HEVC/RTMP выставлять FLV codec tag `hvc1`, иначе серверный pull
    может получать непригодный HEVC stream header;
  - [x] собрать минимальные shared FFmpeg libs на NanoPi и пройти
    `go test -tags ffmpeg_native ./internal/agent` на целевой `linux/arm64`.
- [ ] Production hardening для `native_ffmpeg` runner:
  - [x] first recovery target: Tapo/`uae-1`-style RTSP streams with `CSeq`
    warnings, packet stalls and non-monotonic timestamps;
  - [x] short production soak on RBT NanoPi agent: `uae-1` H.264 stream1 and
    `h265-1` HEVC publish both write archive through SesameDVR native ingest;
  - [x] restart/reopen RTSP session on packet-level no-progress, then resume
    publishing from a fresh timestamp anchor;
  - repeated protocol errors should feed the same restart path;
  - structured libav log callback с привязкой к camera id;
  - fault-injection тесты stop/reconnect/no-progress;
  - отдельный soak-test перед включением по умолчанию.
- [x] Для NanoPi default backend на первом этапе:
  - [x] `ffmpeg_process`;
  - [x] переключение на `native_ffmpeg` только после soak-тестов;
  - [x] fallback на `ffmpeg_process` должен оставаться доступным.
- [x] MVP media mode:
  - read RTSP camera locally;
  - remux or packet-forward into RTMP publish;
  - no transcode by default.
- [x] Handle basic camera reconnect:
  - persistent `start_media` session;
  - retry loop with exponential backoff;
  - keep command/session status updated.
- [x] Improve reconnect classification:
  - exponential backoff;
  - distinguish auth failure, timeout, EOF, codec unsupported.
- [x] Handle server reconnect:
  - [x] server reconnect restores requested media and issues fresh publish token;
  - [x] `start_media` with changed publish URL replaces the old publish session;
  - [x] old runner shutdown cannot mark the replacement session as stopped;
  - [x] duplicate `start_media` with the same publish URL is idempotent.
- [x] Collect basic ffmpeg process metrics:
  - output bitrate;
  - output bytes;
  - output time;
  - video frames;
  - speed.
- [x] Collect native/full media metrics:
  - [x] input bitrate;
  - [x] packet counters;
  - [x] last packet time;
  - [x] last keyframe time;
  - [x] reconnect count;
  - [x] current error.
- [x] Redact credentials in logs.
- [x] CPU/RAM budget for NanoPi 1G:
  - [x] avoid per-stream decode;
  - [x] limit concurrent cameras by config;
  - [x] expose memory pressure warning.

## SesameDVR Edge Agent: ONVIF

- [x] ONVIF discovery in local LAN:
  - WS-Discovery;
  - manual host fallback.
- [x] ONVIF device management MVP:
  - credentials per camera;
  - device service endpoint;
  - capabilities;
  - media profiles;
- [x] ONVIF device management hardening:
  - [x] event support.
- [x] ONVIF events:
  - [x] базовый PullPoint collector, если камера его поддерживает;
  - [x] polling fallback if needed;
  - [x] reconnect/backoff;
  - [x] event normalization.
- [x] Event forwarding:
  - [x] WebSocket event batches;
  - [x] at-least-once delivery;
  - [x] dedupe IDs;
  - [x] local spool while server disconnected, with bounded size;
  - [x] persistent local spool across agent restart.
- [x] Show event collector state in local UI and SesameDVR UI.
  - [x] local UI;
  - [x] SesameDVR UI.

## Security

- [ ] Use TLS for all agent <-> SesameDVR control traffic.
- [ ] Never send local camera credentials to SesameDVR unless explicitly
  requested for diagnostics and confirmed.
- [x] Store agent secret locally with restrictive file permissions.
  - NanoPi/OpenWrt installers create config/state dirs as `0700`;
  - `saveConfig` writes config via atomic temp file with mode `0600`.
- [x] Hash agent password/secret server-side.
- [x] Support revoke agent.
- [x] Support rotate agent secret.
- [x] Support disable agent without deleting config.
- [x] Limit agent capabilities by server-side policy:
  - [x] media allowed;
  - [x] ONVIF events allowed;
  - [x] diagnostics allowed;
  - [x] update allowed.
- [x] Add rate limits for enrollment/auth failures.
  - `POST /api/agents/enroll`, `/agent/v1/connect` и agent-auth endpoints
    ограничиваются по `scope + remote ip + agent id`;
  - при превышении возвращается `429 agent_auth_rate_limited` и
    `Retry-After`.
- [x] Redact secrets in logs, diagnostics, UI and event payloads.
  - server-side redaction применяется к command payload/result, agent logs и
    ONVIF event `payload`/`data`/`raw`;
  - маскируются password/secret/token/authorization keys, query secrets,
    Bearer tokens и user:password в URLs.

## Licensing

- [x] Gate SesameDVR Edge Agent functionality by license feature `edge_agent`.
- [x] Decide how agent streams count against SesameDVR license:
  - each active pushed camera counts as one stream;
  - agent itself does not count as a stream.
- [x] Decide whether number of agents is licensed:
  - MVP: not licensed separately;
  - active pushed cameras count against `maxStreams`;
  - future: optional limit by license field `maxAgents`.
- [x] Ensure push ingest cannot bypass stream limit.
- [x] Show license errors in agent/session UI.
  - agent-backed push UI показывает ошибку feature `edge_agent`;
  - кнопки agent actions отключаются, если license/capability не разрешает
    команду.

## Observability

- [x] SesameDVR metrics:
  - [x] connected agents;
  - [x] offline agents;
  - [x] active push sessions;
  - [x] push ingest bitrate;
  - [x] ONVIF events counters/spool from agents;
  - [x] command queue/failure counters.
- [x] Agent metrics:
  - CPU/RAM;
  - disk usage;
  - websocket reconnects;
  - RTSP reconnects;
  - ONVIF reconnects;
  - per-camera bitrate.
- [x] Journals/logs:
  - [x] command lifecycle;
  - [x] media session lifecycle;
  - [x] ONVIF collector lifecycle;
  - [x] auth failures.
- [x] Diagnostics bundle:
  - config redacted;
  - status snapshot;
  - resource snapshot;
  - logs tail;
  - network info;
  - active sessions.

## Compatibility and future transports

- [x] SRT agent media transport MVP for unstable WAN links:
  - agent -> SesameDVR media publish over SRT/MPEG-TS as an alternative to
    RTMP/FLV;
  - RTSP camera pull remains local to the agent, so SRT only covers the
    NanoPi -> SesameDVR leg;
  - per-stream transport choice: `rtmp` by default, optional `srt`;
  - SesameDVR generates SRT caller URLs from `SESAME_DVR_SRT_BASE_PORT`,
    `SESAME_DVR_SRT_PUBLISH_HOST`, `SESAME_DVR_SRT_BIND_HOST`,
    `SESAME_DVR_SRT_LATENCY_MS`;
  - optional `SESAME_DVR_SRT_PASSPHRASE` protects the SRT UDP port with a shared
    SRT passphrase;
  - current MVP does not provide per-session token validation inside the SRT
    handshake; RTMP callback authorization remains token-based, SRT relies on
    agent control authorization plus optional passphrase;
  - SRT is not expected to fix RTSP camera-side `CSeq`/packet loss problems and
    is not a store-and-forward buffer.
- [x] Replace per-stream SRT listener MVP with shared SRT acceptor/router on one
  public UDP port:
  - accept multiple agent/external SRT callers on one listener;
  - route connections by `streamid=sesame:stream=<streamName>`;
  - authorize by configured stream route plus optional shared SRT passphrase;
  - feed each accepted MPEG-TS byte stream into the existing per-stream ingest
    pipeline through local loopback TCP without requiring one public OS UDP port
    per camera.
- [ ] Future: WHIP/WebRTC ingest for browser/mobile/app publishers.
- [ ] Future: agent-to-SesameDVR encrypted media tunnel without RTMP if RTMP
  codec/container limitations become a blocker.
- [ ] Future: local low-res preview generation on agent.
- [ ] Future: local failover buffer on agent during short WAN outages.

## MVP scope

MVP should be intentionally small:

- [x] Agent can be installed on NanoPi and opened from LAN browser.
- [x] Agent can enroll to one SesameDVR using password.
- [x] SesameDVR can show multiple online/offline agents.
- [x] Agent can store one or more local RTSP cameras.
- [x] SesameDVR UI can create/select a stream source from an agent camera.
- [x] SesameDVR can command agent to start/stop media forwarding.
- [ ] Agent forwards one H.264 RTSP camera to SesameDVR.
- [ ] SesameDVR archives the pushed stream using existing fMP4 archive path.
- [ ] SesameDVR playback works through existing HLS/WebRTC UI.
- [x] Agent can collect ONVIF events for one camera and forward them to
  SesameDVR.
- [x] SesameDVR shows those events in the existing event/timeline UI.

## Phase plan

### Phase 1: Architecture skeleton

- [x] Add docs and schemas for agent/control/media/event messages.
- [x] Add SesameDVR config structs and JSON loader/writer support.
- [x] Add agent API stubs.
- [x] Add local Agent Registry process.
- [x] Add tests for config compatibility.

### Phase 2: Control plane

- [x] Implement enrollment.
- [x] Implement agent WebSocket auth.
- [x] Implement heartbeat/online/offline.
- [x] Implement command/response protocol.
- [x] Implement SesameDVR UI list/detail for agents.
- [x] Implement minimal Go agent that connects and reports status.

### Phase 3: unified RTMP push ingest

- [x] Add common SesameDVR RTMP publish endpoint.
- [x] Add direct stream publish token generation/rotation.
- [x] Add agent session token issuance.
- [x] Connect push media to archive pipeline.
- [ ] Add one-camera manual test from direct RTMP push camera.
- [x] Add one-camera manual test from agent.
- [x] Add stream card/status diagnostics.

### Phase 4: Agent RTSP forwarding

- [x] Add agent RTSP camera config.
- [x] Add `MediaRunner` interface.
- [x] Add RTSP read/reconnect.
- [x] Add RTMP publish from agent.
- [x] Add start/stop media commands.
- [ ] Test H.264/AAC/no-audio cameras.

### Phase 5: ONVIF via agent

- [x] Add agent ONVIF config and scan.
- [x] Add PullPoint/polling collector.
  - [x] PullPoint collector;
  - [x] polling fallback.
- [x] Add event forwarding to SesameDVR.
- [x] Connect events to existing `Onvif.EventStore`.
- [x] Show status/events in UI.
  - [x] local Agent UI;
  - [x] SesameDVR UI.

### Phase 6: Product hardening

- [x] Installer for NanoPi.
- [x] Local UI first-run password.
- [ ] Add optional `native_ffmpeg` backend with soak-test evidence.
- [x] Secret rotation/revoke.
- [x] Diagnostics.
- [ ] Resource limits and watchdogs.
  - [x] resource metrics/warnings;
  - [ ] hard runtime limits/watchdog actions.
- [ ] Multi-agent load test.
- [x] Documentation for installation and troubleshooting.

## Acceptance criteria

- [ ] NanoPi behind home NAT requires no inbound port forwarding.
- [ ] SesameDVR can manage at least 3 agents simultaneously.
- [ ] One agent can forward at least 2 H.264 RTSP cameras without transcoding on
  NanoPi NEO3 Plus 1G.
- [ ] Agent reconnect after WAN outage restores control connection and media
  sessions without manual restart.
- [ ] ONVIF motion events generated in local LAN appear in SesameDVR timeline.
- [x] Disabling agent on SesameDVR stops new media sessions and marks existing
  streams degraded.
- [x] Agent secrets and camera credentials are not visible in SesameDVR browser
  UI or logs.
- [ ] Existing direct RTSP SesameDVR streams keep working unchanged.

## Open questions

- [ ] Нужно ли в MVP поддерживать HEVC over RTMP, или достаточно H.264?
- [ ] Должен ли агент иметь local buffer на случай потери WAN, или это future?
- [ ] Нужен ли отдельный public hostname/port для RTMP ingest, или можно
  проксировать через существующий edge/nginx?
- [ ] Нужно ли разрешить агенту создавать streams в SesameDVR автоматически, или
  SesameDVR должен явно подтверждать каждую локальную камеру?
- [ ] Нужна ли поддержка нескольких SesameDVR серверов одним агентом?
- [ ] Нужно ли лицензировать число агентов отдельно от числа потоков?
