# SesameDVR Edge Agent API

Этот документ фиксирует текущий контракт между SesameDVR и `SesameDVR Edge Agent`.
Функциональность доступна только при наличии license feature `edge_agent`.

## Термины

- `agentId` - стабильный идентификатор агента в SesameDVR.
- `agentSecret` - долгоживущий секрет агента после enrollment. В браузере
  администратора он не должен показываться после первичной регистрации.
- `agentCameraId` - стабильный идентификатор локальной камеры внутри агента.
- `push stream` - поток SesameDVR с `sourceType: "push"`.
- `publisherKind` - тип publisher-а внутри единого push source:
  `external` или `agent`.
- `push.transport` - live-транспорт push media: `rtmp` по умолчанию или `srt`.

## HTTP API Для Администратора

Все admin endpoints используют обычную авторизацию web/admin API SesameDVR.

### `GET /api/agents`

Возвращает список агентов с runtime-статусом.

Ответ:

```json
{
  "agents": [
    {
      "id": "agt-home-1",
      "name": "Home NanoPi",
      "enabled": true,
      "enrolled": true,
      "status": "online",
      "version": "0.1.0",
      "capabilities": ["rtmp_push", "onvif_events"],
      "lastSeenAt": "2026-05-18T00:00:00Z",
      "cameraCount": 2,
      "uptimeSeconds": 3600,
      "activeMediaSessions": 1,
      "activeOnvifCollectors": 1
    }
  ]
}
```

### `POST /api/agents`

Создаёт agent config. Опциональный `password` сохраняется только как hash.

Запрос:

```json
{
  "id": "agt-home-1",
  "name": "Home NanoPi",
  "password": "enrollment-password",
  "capabilities": ["rtmp_push", "onvif_events"],
  "enabled": true
}
```

Ответ содержит публичную карточку агента и признак сохранённого enrollment password.

### `PATCH /api/agents/:id`

Обновляет `name`, `enabled`, `capabilities`, `status`, `version`.

### `DELETE /api/agents/:id`

Удаляет agent config и переводит runtime registry агента в offline.

### `POST /api/agents/:id/enrollment-password`

Задаёт новый enrollment password для повторной регистрации.

```json
{ "password": "new-enrollment-password" }
```

### `POST /api/agents/:id/revoke`

Отзывает текущий `agentSecret`. Агент должен пройти enrollment заново.

### `POST /api/agents/:id/rotate-secret`

Заменяет текущий `agentSecret` и возвращает новый secret один раз. Старый
secret сразу перестаёт работать.

Ответ:

```json
{
  "agent": {
    "id": "agt-home-1",
    "enrolled": true,
    "status": "offline"
  },
  "agentSecret": "new-secret-visible-once"
}
```

### `GET /api/agents/:id/cameras`

Возвращает последний camera snapshot агента.

### `GET /api/agents/:id/cameras/:cameraId/snapshot.jpg`

Low-latency proxy для получения camshot через агента. SesameDVR отправляет
агенту WebSocket команду `get_snapshot` и возвращает бинарное изображение.

Query:

- `timeoutMs` - бюджет ожидания снимка, 100..5000 мс, по умолчанию 1500;
- `fresh=true` - обойти короткий RAM-cache агента.

Ответ:

- `200 image/jpeg` или другой `image/*`, если камера вернула PNG/WebP;
- `X-Sesame-Snapshot-Source`: `manual_url`, `onvif_snapshot_uri` или
  `rtsp_ffmpeg`;
- `X-Sesame-Snapshot-Cache`: `hit` или `miss`.

Агент хранит snapshot cache только в RAM. На flash/SD-карту снимки не пишутся.

### `PUT /api/agents/:id/cameras`

Административно заменяет snapshot камер агента. Обычно snapshot присылает сам
агент через WebSocket.

### `POST /api/agents/:id/cameras/scan`

Ставит агенту команду `scan_onvif`.

### `POST /api/agents/:id/diagnostics`

Ставит агенту команду `collect_diagnostics`.

### `GET /api/agents/:id/commands`

Возвращает последние команды и их lifecycle: `queued`, `sent`, `acked`,
`done`, `failed`, `timeout`, `offline`.

### `POST /api/agents/:id/commands`

Ставит произвольную команду агенту.

```json
{
  "command": "test_camera",
  "idempotencyKey": "agt-home-1:cam1:test",
  "timeoutMs": 30000,
  "payload": {
    "agentCameraId": "cam1"
  }
}
```

### `GET /api/agents/:id/logs`

Возвращает tail логов, присланных агентом.

SesameDVR дополнительно редактирует чувствительные данные на сервере перед
сохранением/выдачей: `password`, `secret`, `token`, `authorization`,
credentials в URL и query-параметры с секретами заменяются на `[redacted]`.

## Enrollment

### `POST /api/agents/enroll`

Агент вызывает endpoint один раз после настройки.

Запрос:

```json
{
  "agentId": "agt-home-1",
  "password": "enrollment-password",
  "version": "0.1.0",
  "capabilities": ["rtmp_push", "onvif_events"],
  "hardware": {
    "model": "NanoPi R2S",
    "arch": "aarch64"
  }
}
```

Ответ:

```json
{
  "agentId": "agt-home-1",
  "agentSecret": "secret-visible-once",
  "serverTime": "2026-05-18T00:00:00Z",
  "controlUrl": "wss://dvr.example.com/agent/v1/connect"
}
```

Ошибки enrollment/auth ограничиваются rate limit-ом по
`scope + remote address + agentId`. При превышении SesameDVR возвращает:

```http
HTTP/1.1 429 Too Many Requests
Retry-After: 900
```

```json
{
  "error": "agent_auth_rate_limited",
  "retryAfterSeconds": 900
}
```

## Agent WebSocket

### `GET /agent/v1/connect`

Поддерживаются способы авторизации:

- `Authorization: Bearer <agentSecret>`;
- `X-Agent-Id: <agentId>` + `X-Agent-Secret: <agentSecret>`;
- query parameters `agentId` и `agentSecret` для простого bootstrap.

Ошибки авторизации connection попадают под тот же rate limit, что и
enrollment. Валидная авторизация сбрасывает счётчик ошибок для этой пары
`remote address + agentId`.

После подключения сервер отправляет:

```json
{
  "type": "welcome",
  "agentId": "agt-home-1",
  "serverTime": "2026-05-18T00:00:00Z",
  "heartbeatIntervalMs": 30000
}
```

### Agent -> Server Messages

`heartbeat` / `status`:

```json
{
  "type": "heartbeat",
  "version": "0.1.0",
  "capabilities": ["rtmp_push", "onvif_events"],
  "uptimeSeconds": 3600,
  "activeMediaSessions": 1,
  "activeOnvifCollectors": 1,
  "metrics": {
    "cpuPercent": 12.3,
    "memoryBytes": 123456789
  }
}
```

`camera_snapshot`:

```json
{
  "type": "camera_snapshot",
  "cameras": [
    {
      "agentCameraId": "cam1",
      "name": "Gate",
      "sourceKind": "rtsp",
      "rtspUrlRedacted": "rtsp://user:***@192.168.1.10/stream1",
      "snapshotUrlRedacted": "http://user:***@192.168.1.10/snapshot.jpg",
      "mediaStatus": "ready",
      "onvifStatus": "on",
      "lastSeenAt": "2026-05-18T00:00:00Z"
    }
  ]
}
```

`command_ack`:

```json
{
  "type": "command_ack",
  "commandId": "cmd-123",
  "status": "running"
}
```

`command_result`:

```json
{
  "type": "command_result",
  "commandId": "cmd-123",
  "status": "done",
  "result": {
    "message": "started"
  }
}
```

`log_batch`:

```json
{
  "type": "log_batch",
  "entries": [
    {
      "timestamp": "2026-05-18T00:00:00Z",
      "level": "info",
      "message": "agent started"
    }
  ]
}
```

`onvif_events_batch`:

```json
{
  "type": "onvif_events_batch",
  "agentCameraId": "cam1",
  "events": [
    {
      "eventId": "camera-event-id",
      "topic": "tns1:RuleEngine/CellMotionDetector/Motion",
      "utcMs": 1777777000000,
      "motion": true,
      "payload": {}
    }
  ]
}
```

Перед записью событий SesameDVR применяет server-side redaction к `payload`,
`data` и `raw`, чтобы случайно присланные RTSP credentials, tokens и passwords
не попадали в event timeline/API.

Ack:

```json
{
  "type": "onvif_events_batch_ack",
  "serverTime": "2026-05-18T00:00:00Z",
  "stored": 1,
  "failed": 0,
  "duplicate": 0
}
```

### Server -> Agent Commands

Все команды имеют общий envelope:

```json
{
  "type": "command",
  "commandId": "cmd-123",
  "command": "start_media",
  "payload": {},
  "issuedAt": "2026-05-18T00:00:00Z",
  "expiresAt": "2026-05-18T00:00:30Z"
}
```

Основные команды:

- `scan_onvif`;
- `collect_diagnostics`;
- `test_camera`;
- `start_media`;
- `stop_media`;
- `start_onvif_events`;
- `stop_onvif_events`;
- `get_snapshot`.

`start_media` payload содержит short-lived publish параметры:

```json
{
  "cameraId": "cam1",
  "agentCameraId": "cam1",
  "cameraName": "gate",
  "streamName": "gate",
  "publish": {
    "transport": "rtmp",
    "url": "rtmp://dvr.example.com/push/gate?token=short-lived-token",
    "token": "short-lived-token",
    "expiresAt": "2026-05-18T00:01:00Z"
  }
}
```

Для `transport: "srt"` структура та же, но `publish.url` указывает SRT caller
URL. Агент публикует RTSP camera stream как MPEG-TS без decode/encode:

```json
{
  "publish": {
    "transport": "srt",
    "url": "srt://dvr.example.com:10080?mode=caller&transtype=live&pkt_size=1316&streamid=sesame%3Astream%3Dgate",
    "token": "short-lived-token",
    "expiresAt": "2026-05-18T00:01:00Z"
  }
}
```

`start_onvif_events` и `stop_onvif_events` принимают тот же идентификатор
камеры агента:

```json
{
  "cameraId": "cam1",
  "agentCameraId": "cam1",
  "cameraName": "gate",
  "streamName": "gate"
}
```

SesameDVR сохраняет desired state в `push.onvifEventsRequested`.
Если агент переподключится, сервер повторно отправит `start_onvif_events`
для всех включённых push-камер этого агента, где этот флаг равен `true`.

`get_snapshot` payload:

```json
{
  "cameraId": "cam1",
  "agentCameraId": "cam1",
  "snapshotTimeoutMs": 1500,
  "fresh": false
}
```

Агент выбирает самый быстрый доступный источник:

1. Ручной `snapshotUrl` из локального конфига камеры агента, только
   `http://` или `https://`.
2. ONVIF `GetSnapshotUri`, если камера поддерживает media profile snapshot.
3. Fallback: один JPEG-кадр из RTSP через ffmpeg process.

Для RTSP fallback агент использует `snapshotFfmpegPath`, если он задан в
локальном конфиге агента. Если поле пустое, используется обычный `ffmpegPath`.
На OpenWrt/NanoPi пакетный ffmpeg может быть собран без H.264/H.265 parsers и
decoder-ов; тогда для RTSP -> RTMP forwarding и снимков нужно использовать
`install/build-ffmpeg-edge-openwrt.sh` и указать `/usr/bin/ffmpeg-edge` в
`ffmpegPath` и `snapshotFfmpegPath`.

`command_result.result`:

```json
{
  "cameraId": "cam1",
  "contentType": "image/jpeg",
  "source": "manual_url",
  "capturedAt": "2026-05-18T00:00:00Z",
  "cacheHit": false,
  "ageMs": 0,
  "bytes": 18432,
  "dataBase64": "/9j/..."
}
```

`dataBase64` передаётся только в ответе на команду. В локальном агенте cache
снимков in-memory, TTL по умолчанию 1 секунда; параллельные запросы к одной
камере объединяются, чтобы не создавать лишние подключения к камере.

## ONVIF Events HTTP Fallback

### `POST /api/agents/:id/onvif/events/batch`

Альтернативный путь доставки ONVIF events без WebSocket message. Требует
`agentSecret` в `Authorization: Bearer` или `X-Agent-Secret`.

Ответ совпадает с WebSocket ack по счётчикам:

```json
{
  "agentId": "agt-home-1",
  "stored": 1,
  "failed": 0,
  "duplicate": 0
}
```

## RTMP Publish Callback API

SesameDVR не принимает RTMP-пакеты в HTTP API. RTMP frontend
(`nginx-rtmp`, SRS или другой) принимает media, а SesameDVR через callback API
авторизует publisher-а и ведёт lifecycle push session.

Ожидаемая RTMP publish URL форма:

```text
rtmp://dvr.example.com/push/<streamName>?token=<publishToken>
```

RTMP frontend должен передавать в callbacks минимум:

- `name` или `streamName` - имя publish stream;
- `token` - publish token из query string;
- `addr` - IP publisher-а, если frontend его знает.

Поддерживаются `application/x-www-form-urlencoded`, query string и JSON body.
Если frontend передаёт query string RTMP publisher-а в поле `args`, SesameDVR
достаёт `token` и из него.

Для записи media SesameDVR запускает обычный native ingest runtime и читает
локальный RTMP pull URL:

```text
rtmp://127.0.0.1/push/<streamName>
```

Публичный URL для publisher-а задаётся через
`SESAME_DVR_RTMP_PUBLISH_BASE_URL`, а локальный pull URL для DVR runtime - через
`SESAME_DVR_RTMP_PULL_BASE_URL`. Если pull URL не задан, используется publish
root. Это позволяет публиковать наружу `rtmp://dvr.example.com/push/...`, но
читать media локально без внешнего маршрута.

## SRT Push

SRT используется как альтернативный live-транспорт для того же
`sourceType: "push"`. SesameDVR поднимает единый SRT acceptor/router на одном
публичном UDP-порту. Edge Agent подключается как SRT caller, передаёт MPEG-TS и
указывает поток через `streamid=sesame:stream=<streamName>`. Router принимает
соединение и прокидывает байты в локальный listener соответствующего native
ingest producer, поэтому внешний UDP-порт не выделяется на каждую камеру.

Настройки SesameDVR:

- `SESAME_DVR_SRT_PUBLISH_HOST` - публичный host для agent caller URL;
- `SESAME_DVR_SRT_BIND_HOST` - bind host router-а, по умолчанию `0.0.0.0`;
- `SESAME_DVR_SRT_BASE_PORT` - единый публичный UDP-порт, по умолчанию `10080`;
- `SESAME_DVR_SRT_LATENCY_MS` - SRT latency, по умолчанию `120`;
- `SESAME_DVR_SRT_PASSPHRASE` - опциональный общий SRT passphrase;
- `SESAME_DVR_SRT_ROUTER_LOCAL_PORT_BASE`,
  `SESAME_DVR_SRT_ROUTER_LOCAL_PORT_COUNT` - локальный loopback-диапазон для
  router -> native ingest delivery.

В отличие от RTMP callback API, текущая SRT-маршрутизация не проверяет
short-lived token внутри SRT handshake: агент получает URL только после
авторизованной control-команды, а сетевую защиту SRT port обеспечивает
`SESAME_DVR_SRT_PASSPHRASE`.
SRT не является локальным буфером догрузки и не решает проблемы RTSP-участка
камера -> агент.

### `POST /api/push-ingest/rtmp/publish`

Вызывается на `on_publish`. Валидирует token, проверяет license limit,
закрывает повторную публикацию второго publisher-а на тот же stream и создаёт
active push session.

Пример form body:

```text
app=push&name=gate&token=publish-token&addr=203.0.113.10
```

Успешный ответ:

```json
{
  "ok": true,
  "session": {
    "sessionId": "push-...",
    "status": "active",
    "transport": "rtmp",
    "cameraName": "gate",
    "streamName": "gate",
    "publisherKind": "agent",
    "agentId": "agt-home-1",
    "agentCameraId": "cam1",
    "remoteAddress": "203.0.113.10"
  }
}
```

Любой non-2xx ответ должен трактоваться RTMP frontend-ом как отказ publish.

### `POST /api/push-ingest/rtmp/update`

Вызывается периодически на `on_update`. Обновляет `lastSeenAt` и диагностические
счётчики session.

Пример form body:

```text
name=gate&bytes=1048576&vcodec=h264&acodec=aac
```

### `POST /api/push-ingest/rtmp/done`

Вызывается на `on_publish_done`. Закрывает active session по `sessionId` или
`name`.

Пример form body:

```text
name=gate&reason=publish_done
```

## Push Stream Config

Для Edge Agent камеры поток SesameDVR остаётся обычным `sourceType: "push"`:

```json
{
  "name": "gate",
  "sourceType": "push",
  "source": "push://gate",
  "push": {
    "transport": "rtmp",
    "publisherKind": "agent",
    "streamName": "gate",
    "agentId": "agt-home-1",
    "agentCameraId": "cam1",
    "requested": true,
    "onvifEventsRequested": true
  }
}
```

Для внешней RTMP/SRT-камеры используется тот же `sourceType: "push"`, но
`publisherKind: "external"` и соответствующий `push.transport`.
