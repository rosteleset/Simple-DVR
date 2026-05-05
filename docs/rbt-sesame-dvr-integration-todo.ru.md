# TODO: интеграция RBT и SesameDVR

Дата актуализации: 2026-05-05.

Цель: через механизмы кастомизации RBT управлять потоками видеокамер на
SesameDVR, не правя tracked core-код RBT для самой бизнес-интеграции. В RBT
уже принят минимальный upstream PR с явным DVR type `sesame`, совместимым с
существующим Flussonic playback/archive поведением:

- RBT PR: https://github.com/rosteleset/SmartYard-Server/pull/101
- merge commit: `1f3ccc6e2e5daa9ea9ab612f504fbc8a2923c4db`

## Принятые решения

- SesameDVR в RBT конфигурируется как отдельный DVR media-server type:
  `type: "sesame"`.
- Штатный playback/archive RBT использует Flussonic-compatible endpoints
  SesameDVR.
- Управление потоками делается отдельным RBT custom-слоем через SesameDVR
  management API.
- Management token не отдаётся в браузер и не подставляется в ссылки UI.
  Пользователь SesameDVR admin UI либо уже авторизован, либо авторизуется сам.
- RBT остаётся source of truth: если синхронизация в SesameDVR упала,
  изменения камеры в RBT сохраняются, а ошибка пишется в
  `ext.sesameDvr.lastSyncError` и показывается на DVR-вкладке.
- Playback authorization для потока: `authMode: "static"` и per-camera
  `authToken`.
- Playback token генерирует RBT custom-слой, хранит в `ext.sesameDvr`,
  дублирует в `camera.dvrStream` query-параметром `token=...` и синхронизирует
  в SesameDVR как `authToken`.
- Если у камеры включено `autoManage`, изменение `playbackToken` должно
  выполнять `PUT /api/streams/:name` с новым `authToken`.
- RTSP источник берётся из штатного поля RBT `camera.stream`.
- Глубина архива хранится строкой в формате SesameDVR: `7d`, `6h`, `180m`.
- Имя потока генерируется из hostname RTSP URL:
  - `rtsp://...@10.48.17.22:554/...` -> `cam-10-48-17-22`;
  - `rtsp://...@camera01.local:8554/...` -> `cam-camera01-local-8554`.
- Порт добавляется в имя только если он нестандартный для RTSP.
- Имя потока можно изменить вручную. После ручного изменения автогенерация не
  должна перетирать значение, пока пользователь явно не нажмёт
  «сгенерировать заново».

## Конфигурация RBT

В `server/config/config.json` RBT должна быть секция со всеми DVR серверами,
используемыми RBT. Принадлежность камеры к DVR серверу определяется по
`camera.dvrStream`: scheme/host/port должны совпасть с `servers[].url`.

Пример:

```json
{
  "backends": {
    "dvr": {
      "backend": "internal",
      "servers": [
        {
          "title": "DVR Тамбов",
          "type": "sesame",
          "url": "https://dvr-tmb.example.net",
          "managementUrl": "http://10.0.0.10:3000",
          "managementToken": "...",
          "defaultRetentionDays": "7d"
        },
        {
          "title": "DVR Москва",
          "type": "sesame",
          "url": "https://dvr-msk.example.net",
          "managementUrl": "http://10.0.1.10:3000",
          "managementToken": "...",
          "defaultRetentionDays": "7d"
        }
      ]
    },
    "cameras": {
      "backend": "custom"
    }
  }
}
```

`url` — публичный playback/admin origin SesameDVR.
`managementUrl` — server-to-server URL SesameDVR management API.
`managementToken` — secret только для RBT backend, в клиентский UI не отдаётся.

## Данные камеры

Штатные поля RBT:

- `camera.stream` — RTSP URL источника;
- `camera.dvrStream` — playback URL потока на SesameDVR, например:
  `https://dvr-tmb.example.net/cam-10-48-17-22?token=<playbackToken>`.

Дополнительные данные в `camera.ext`:

```json
{
  "sesameDvr": {
    "autoManage": true,
    "streamName": "cam-10-48-17-22",
    "streamNameManual": false,
    "retentionDays": "7d",
    "playbackToken": "...",
    "lastSyncAt": "2026-05-05T07:30:00Z",
    "lastSyncError": null
  }
}
```

`serverId` в `ext` не нужен как source of truth. Selector в UI должен только
помогать сформировать `dvrStream` из выбранного `servers[].url`; backend всё
равно обязан резолвить сервер по `dvrStream`.

## UX: вкладка DVR у камеры

Добавить отдельную вкладку DVR в форму камеры RBT.

Поля/блоки:

- checkbox: `Управлять DVR автоматически` (`autoManage`);
- selector DVR сервера из `config.backends.dvr.servers[]`, где
  `type == "sesame"`;
- RTSP URL readonly из `camera.stream`;
- DVR URL (`camera.dvrStream`), формируется по выбранному DVR server +
  `streamName` + `token`;
- `retentionDays` строкой;
- `streamName` + кнопка «сгенерировать заново»;
- `playbackToken` + кнопка «сгенерировать новый»;
- статус SesameDVR stream: exists/enabled/running/archive writing/last error;
- кнопки:
  - `Добавить/обновить на DVR`;
  - `Запустить`;
  - `Остановить`;
  - `Удалить`;
- ссылка на SesameDVR admin/detail stream page без management token;
- iframe embed player:
  `https://dvr.example.net/<streamName>/embed.html?dvr=true&token=<playbackToken>`.

Для уже существующей камеры с заполненным RTSP URL сценарий такой:

1. Открыть камеру -> вкладка DVR.
2. Выбрать DVR сервер в selector.
3. UI генерирует `streamName`, `playbackToken` и `dvrStream`.
4. Указать `retentionDays`.
5. Включить `Управлять DVR автоматически`.
6. Нажать `Сохранить` или `Добавить/обновить на DVR`.
7. Backend RBT создаёт/обновляет поток на выбранном SesameDVR.

## Backend custom-слой RBT

Предлагаемые файлы RBT custom-пакета:

- `client/modules/addresses/custom/dvr.js`
- `client/modules/addresses/custom/dvr.css`
- `client/modules/addresses/custom/i18n/ru.json`
- `server/backends/cameras/custom/custom.php`
- `server/api/cameras/custom/camera.php`
- `server/api/cameras/custom/dvr.php`

Custom API должен выполнять операции управления потоками через SesameDVR
management API:

- `GET /api/streams/:name` — получить статус;
- `POST /api/streams` — создать поток;
- `PUT /api/streams/:name` или `PATCH /api/streams/:name` — обновить поток;
- `POST /api/streams/:name/start` — временно запустить runtime;
- `POST /api/streams/:name/stop` — временно остановить runtime;
- `POST /api/streams/:name/enable` — включить persistent desired state, если
  понадобится отдельная кнопка;
- `POST /api/streams/:name/disable` — выключить persistent desired state, если
  понадобится отдельная кнопка;
- `DELETE /api/streams/:name` — удалить поток из config/runtime SesameDVR.

Минимальный payload create/update:

```json
{
  "name": "cam-10-48-17-22",
  "source": "rtsp://user:pass@10.48.17.22/stream",
  "enabled": true,
  "retentionDays": "7d",
  "authMode": "static",
  "authToken": "<playbackToken>"
}
```

## AutoManage правила

`autoManage` можно включить только если:

- задан `camera.stream`;
- задан `camera.dvrStream`;
- по `camera.dvrStream` найден DVR server в config;
- найденный server имеет `type: "sesame"`;
- у server заданы `managementUrl` и `managementToken`.

При сохранении камеры:

- если `autoManage=false`, RBT только сохраняет данные, SesameDVR не трогает;
- если `autoManage=true`, RBT сохраняет камеру и затем синхронизирует SesameDVR;
- если sync успешен, обновляет `lastSyncAt` и очищает `lastSyncError`;
- если sync упал, не откатывает сохранение RBT, а пишет `lastSyncError`.

Параметры, которые должны запускать sync при изменении:

- `camera.stream`;
- `camera.dvrStream`;
- `ext.sesameDvr.streamName`;
- `ext.sesameDvr.retentionDays`;
- `ext.sesameDvr.playbackToken`;
- `ext.sesameDvr.autoManage`.

Если изменился `streamName`:

1. создать/обновить новый поток;
2. если old stream был auto-managed этой камерой, удалить старый поток;
3. если удаление старого потока упало, сохранить ошибку в `lastSyncError`.

При удалении камеры из RBT:

- если `ext.sesameDvr.autoManage=true`, удалить поток на SesameDVR;
- если delete на SesameDVR упал, не блокировать удаление камеры в RBT, но
  залогировать ошибку на backend side.

## Несколько DVR серверов

Selector DVR сервера — это UX, а не отдельный source of truth.

При выборе сервера UI делает:

1. берёт `servers[].url`;
2. берёт/генерирует `streamName`;
3. берёт/генерирует `playbackToken`;
4. формирует `camera.dvrStream`:
   `servers[].url + "/" + streamName + "?token=" + playbackToken`.

Backend при любой операции повторно определяет сервер по `camera.dvrStream`, а
не доверяет выбранному в UI selector.

Ограничение текущей модели RBT: если два DVR сервера имеют одинаковые
scheme/host/port и отличаются только path, штатный match по `dvrStream` их не
различит. Такие конфигурации лучше не использовать.

## Ошибки и безопасность

- Не логировать `managementToken` и RTSP credentials полностью.
- В ошибках UI показывать короткий текст без secrets.
- Management API вызывать только с backend RBT.
- Browser UI не должен получать `managementToken`.
- Если `dvrStream` содержит playback token, это user-facing token, но всё равно
  не нужно лишний раз печатать его в server logs.

## TODO

- [x] Upstream RBT: добавить явный DVR `type: "sesame"` как
      Flussonic-compatible media server.
- [ ] RBT custom: добавить вкладку DVR в форму камеры.
- [ ] RBT custom: добавить selector SesameDVR server из `config.backends.dvr.servers`.
- [ ] RBT custom: реализовать генерацию `streamName` из RTSP hostname.
- [ ] RBT custom: реализовать генерацию/смену `playbackToken`.
- [ ] RBT custom: формировать `camera.dvrStream` из выбранного DVR server,
      `streamName` и `playbackToken`.
- [ ] RBT custom backend: реализовать resolver DVR server по `camera.dvrStream`.
- [ ] RBT custom backend: реализовать create/update/start/stop/delete/status
      через SesameDVR management API.
- [ ] RBT custom backend: реализовать auto-sync после сохранения камеры.
- [ ] RBT custom backend: реализовать auto-delete stream при удалении камеры.
- [ ] RBT custom backend: сохранять `lastSyncAt` / `lastSyncError`.
- [ ] RBT custom UI: показать статус потока и iframe embed player.
- [ ] RBT custom UI: не отдавать management token в браузер.
- [ ] Проверить сценарий существующей камеры с уже заполненным RTSP URL.
- [ ] Проверить сценарий нескольких SesameDVR серверов в RBT config.
- [ ] Проверить смену `playbackToken` при `autoManage=true`.
- [ ] Проверить смену `streamName` и удаление старого потока.
