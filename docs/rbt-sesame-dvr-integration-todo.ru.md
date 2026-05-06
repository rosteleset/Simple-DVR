# TODO: интеграция RBT и SesameDVR

Дата актуализации: 2026-05-06.

Цель: через механизмы кастомизации RBT управлять потоками видеокамер на
SesameDVR, не правя tracked core-код RBT для самой бизнес-интеграции. В RBT
уже принят минимальный upstream PR с явным DVR type `sesame`, совместимым с
существующим Flussonic playback/archive поведением:

- RBT PR: https://github.com/rosteleset/SmartYard-Server/pull/101
- merge commit: `1f3ccc6e2e5daa9ea9ab612f504fbc8a2923c4db`
- RBT custom-компонент: https://gitap.ru/SesameWare/RBT-Sesame-intergation
- live demo install: `rbt.sesameware.com:/opt/rbt`
- второй live SesameDVR server для проверки multi-DVR сценария: `FreeDom1`
  (`https://video-server.freedom1.ru`)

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

RBT custom-пакет вынесен в отдельный репозиторий:

- https://gitap.ru/SesameWare/RBT-Sesame-intergation

Текущие файлы custom-пакета:

- `client/modules/addresses/custom/dvr.js`
- `client/modules/addresses/custom/dvr.css`
- `client/modules/addresses/custom/i18n/ru.json`
- `client/modules/addresses/custom/i18n/en.json`
- `client/modules/map/custom/fullscreen.js`
- `client/modules/asterisk/custom/fullscreenGuard.js`
- `server/backends/cameras/custom/custom.php`
- `server/api/custom/dvr.php`
- `server/api/cameras/custom/dvr.php`
- `server/api/cameras/custom/cameras.php`

`server/api/cameras/dvr.php` не нужен и не должен появляться в tracked RBT
code: UI вызывает `/api/custom/dvr/:id`, public endpoint лежит в
`server/api/custom/dvr.php`, а общий handler — в
`server/api/cameras/custom/dvr.php`.

### Расширение `server/backends/cameras/custom/custom.php`

`server/backends/cameras/custom/custom.php` должен быть не отдельным API, а
lifecycle-hook поверх штатного cameras backend. Он наследуется от
`backends\cameras\internal` и переопределяет штатные операции камеры, чтобы
автоматически синхронизировать SesameDVR после успешного сохранения RBT.

Скелет:

```php
namespace backends\cameras;

require_once __DIR__ . "/../internal/internal.php";

class custom extends internal {
    public function addCamera(...) { ... }
    public function modifyCamera(...) { ... }
    public function deleteCamera($cameraId) { ... }

    public function sesameSyncCamera($cameraId) { ... }
    public function sesameStartStream($cameraId) { ... }
    public function sesameStopStream($cameraId) { ... }
    public function sesameDeleteStream($cameraId) { ... }
    public function sesameGetStreamStatus($cameraId) { ... }
}
```

#### `addCamera(...)`

- принимает обычные параметры камеры;
- вызывает `parent::addCamera(...)`, чтобы RBT сохранил камеру штатно;
- после успешного сохранения читает созданную камеру;
- если `ext.sesameDvr.autoManage=true`, запускает sync в SesameDVR;
- если sync упал, камера остаётся сохранённой в RBT, а ошибка записывается в
  `ext.sesameDvr.lastSyncError`.

Смысловой псевдокод:

```php
public function addCamera(..., $ext, $tree = '') {
    $cameraId = parent::addCamera(..., $ext, $tree);

    if ($cameraId !== false) {
        $this->sesameSyncCameraIfNeeded($cameraId, null);
    }

    return $cameraId;
}
```

#### `modifyCamera(...)`

Перед изменением нужно прочитать старое состояние, потому что sync зависит от
изменившихся DVR-параметров и возможной смены имени потока.

Смысловой псевдокод:

```php
$oldCamera = $this->getCamera($cameraId);
$success = parent::modifyCamera(...);
$newCamera = $this->getCamera($cameraId);

if ($success) {
    $this->sesameSyncCameraIfNeeded($cameraId, $oldCamera, $newCamera);
}
```

Sync запускается только если `autoManage=true` и изменилось что-то
DVR-релевантное:

- `camera.stream` / RTSP URL;
- `camera.dvrStream`;
- `ext.sesameDvr.streamName`;
- `ext.sesameDvr.retentionDays`;
- `ext.sesameDvr.playbackToken`;
- `ext.sesameDvr.autoManage`.

Если изменился `streamName`:

1. создать/обновить новый stream на SesameDVR;
2. если старый stream был auto-managed этой камерой, удалить старый;
3. если удаление старого stream упало, не откатывать RBT, а записать ошибку в
   `lastSyncError`.

#### `deleteCamera($cameraId)`

До удаления нужно прочитать камеру, чтобы знать её `dvrStream`, `streamName` и
`autoManage`.

Смысловой псевдокод:

```php
$oldCamera = $this->getCamera($cameraId);
$success = parent::deleteCamera($cameraId);

if ($success && $this->shouldAutoManage($oldCamera)) {
    $this->sesameDeleteStreamByCamera($oldCamera);
}
```

Если удаление stream на SesameDVR упало, удаление камеры в RBT не откатывается.
Ошибка логируется backend-side, потому что после удаления камеры уже некуда
надёжно сохранить `lastSyncError`.

#### Helper-методы в `custom.php`

Минимальный набор:

```php
private function sesameExt($camera): array
private function shouldAutoManage($camera): bool
private function dvrRelevantChanged($old, $new): bool
private function resolveSesameServer($dvrStream): ?array
private function streamNameFromCamera($camera): ?string
private function playbackTokenFromCamera($camera): ?string
private function buildSesamePayload($camera): array
private function sesameRequest($server, $method, $path, $payload = null)
private function updateSesameSyncState($cameraId, $lastSyncAt, $lastSyncError)
```

`resolveSesameServer($dvrStream)` обязан брать `camera.dvrStream` и искать
matching server в `config["backends"]["dvr"]["servers"]` по scheme/host/port.
Selector в UI только помогает сформировать `dvrStream`; backend не должен
доверять UI selector как source of truth.

`buildSesamePayload($camera)` формирует payload из штатных и custom-полей:

- `name` = `ext.sesameDvr.streamName`;
- `source` = `camera.stream`;
- `retentionDays` = `ext.sesameDvr.retentionDays`;
- `authMode` = `static`;
- `authToken` = `ext.sesameDvr.playbackToken`;
- `enabled` = `true` по умолчанию для auto-managed потока.

`sesameRequest(...)` отправляет management token только backend-to-backend:

```http
Authorization: Bearer <managementToken>
```

или `X-Management-Token`, если так удобнее для реализации.

#### Роль `server/api/custom/dvr.php` и `server/api/cameras/custom/dvr.php`

`custom.php` ловит автоматические события сохранения/удаления камеры.
Public API для кнопок DVR-вкладки — `server/api/custom/dvr.php`, маршрут
`/api/custom/dvr/:cameraId`. Он наследует права от штатных `cameras/*` через
`#same(...)` и делегирует в общий handler
`server/api/cameras/custom/dvr.php`.

`server/api/cameras/custom/dvr.php` нужен только для действий DVR-вкладки:

- `status`;
- `sync` / `add` / `update`;
- `start`;
- `stop`;
- `delete`.

Handler не должен дублировать бизнес-логику. Он загружает cameras backend и
вызывает методы `custom.php`:

```php
$cameras = loadBackend("cameras");
return $cameras->sesameStartStream($cameraId);
```

Так вся логика общения с SesameDVR живёт в одном месте — в cameras custom
backend, а API/UI только вызывают её.

Custom backend выполняет операции управления потоками через SesameDVR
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

## Текущее состояние реализации

На 2026-05-05 custom-слой уже реализован и задеплоен на live demo
`rbt.sesameware.com:/opt/rbt` из standalone repo
`SesameWare/RBT-Sesame-intergation`.

Фактически реализовано:

- frontend DVR tab через custom submodule `addresses.dvr`;
- backend lifecycle hooks `addCamera/modifyCamera/deleteCamera` в
  `server/backends/cameras/custom/custom.php`;
- public endpoint `/api/custom/dvr/:id` без `server/api/cameras/dvr.php`;
- sanitized `dvrServers` в ответе `GET /api/cameras/cameras` без
  `managementToken`;
- backend-to-backend management calls с `Authorization: Bearer <token>`;
- `lastSyncAt` / `lastSyncError` в `camera.ext.sesameDvr`;
- cache-bust через untracked `client/modules/custom/version`, без изменения
  tracked RBT `client/version.cli`;
- fullscreen workaround: RBT/Leaflet используют pseudo-fullscreen, а iframe
  SesameDVR preview получает `allowfullscreen` / `allow="fullscreen"`.
- live config содержит два SesameDVR server'а (`SesameDVR local` и
  `FreeDom1`); selector и backend management-доступ к `FreeDom1` проверены без
  раскрытия management token в браузер/документацию.

## TODO

### Готово

- [x] Upstream RBT: добавить явный DVR `type: "sesame"` как
      Flussonic-compatible media server.
- [x] RBT custom вынесен в отдельный repo
      `SesameWare/RBT-Sesame-intergation`.
- [x] RBT custom: добавить вкладку DVR в форму камеры.
- [x] RBT custom: добавить selector SesameDVR server из
      `config.backends.dvr.servers`.
- [x] RBT custom: реализовать генерацию `streamName` из RTSP hostname.
- [x] RBT custom: реализовать генерацию/смену `playbackToken`.
- [x] RBT custom: формировать `camera.dvrStream` из выбранного DVR server,
      `streamName` и `playbackToken`.
- [x] RBT custom backend: реализовать resolver DVR server по
      `camera.dvrStream`.
- [x] RBT custom backend: реализовать create/update/start/stop/delete/status
      через SesameDVR management API.
- [x] RBT custom backend: реализовать auto-sync после сохранения камеры.
- [x] RBT custom backend: реализовать auto-delete stream при удалении камеры.
- [x] RBT custom backend: сохранять `lastSyncAt` / `lastSyncError`.
- [x] RBT custom UI: показать статус потока и iframe embed player.
- [x] RBT custom UI: не отдавать management token в браузер.
- [x] RBT custom API: убрать зависимость от `server/api/cameras/dvr.php`,
      использовать `/api/custom/dvr/:id`.
- [x] RBT custom UI: добавить fullscreen workaround для RBT/Leaflet и
      `allowfullscreen` для SesameDVR iframe preview.
- [x] Live demo: компонент установлен на `rbt.sesameware.com:/opt/rbt`,
      config подключен, `client/modules/custom/version` используется для
      cache-bust без правки tracked `client/version.cli`.
- [x] Live demo: добавить второй SesameDVR server `FreeDom1` и проверить
      multi-DVR selector/resolver на live-конфиге.

### Осталось сделать / проверить

- [ ] Проверить полный happy path на существующей камере с уже заполненным RTSP
      URL: открыть вкладку DVR, выбрать сервер, сохранить, убедиться что stream
      появился в SesameDVR и playback/archive работают через RBT.
- [ ] Проверить смену `playbackToken` при `autoManage=true`: после сохранения
      SesameDVR stream должен получить новый `authToken`, старый token должен
      перестать открывать playback.
- [ ] Проверить смену `streamName`: создать/обновить новый stream и удалить
      старый auto-managed stream; проверить отображение `lastSyncError`, если
      удаление старого stream упало.
- [ ] Проверить ручные кнопки DVR-вкладки `sync/start/stop/delete/status` на
      live SesameDVR и сопоставить их с фактической семантикой management API.
- [ ] Проверить, что после hard reload / service-worker refresh в браузере нет
      старых вызовов `cameras/dvr` и нет Permissions Policy violation от
      fullscreen. Если RBT сам вложен во внешний iframe/webview, внешний iframe
      тоже должен иметь `allow="fullscreen"`.
- [ ] После smoke-тестов зафиксировать известные ограничения и процедуру
      деплоя/отката в README custom-компонента.
