# План миграции с Node.js на Elixir

## Цель

Переписать текущий сервис на Elixir, полностью избавившись от Node.js, но без отказа от:

- `ffmpeg` как основного media engine
- `SRS` как live/WebRTC слоя
- текущей файловой структуры DVR
- текущего HTTP API
- текущего формата `config.json`

Идея миграции: сначала заменить orchestration и HTTP API, а не media pipeline.

## Что есть сейчас

Текущий код сосредоточен в нескольких файлах:

- [server.js](./server.js) запускает `ffmpeg` по камерам, отдает HTTP API, строит live/archive playlist, делает MP4 export и preview generation
- [cleanup-worker.js](./cleanup-worker.js) удаляет старые day/hour директории по `retentionDays`
- [config.json](./config.json) содержит runtime-конфиг
- [nginx_server.include](./nginx_server.include) отдает `/dvr/` и проксирует API на локальный HTTP-сервис

Node.js здесь не выполняет уникальной media-логики. Он в основном координирует внешний `ffmpeg` и работает как API-слой над `/var/dvr`.

## Рекомендуемый подход

Первый этап переписывания должен быть без Membrane в критическом пути.

Это самый низкорисковый вариант, потому что:

- `ffmpeg` уже стабильно пишет HLS/fMP4 архив
- `SRS` уже решает live/WebRTC сценарий
- nginx и файловая схема уже проверены в работе
- основная задача Elixir на первом этапе это supervision, API, cleanup, preview и export

Membrane можно оставить как возможный второй этап, когда появится отдельная цель заменить часть `ffmpeg`-пайплайна или перенести media routing внутрь Elixir.

## Целевая архитектура

На первом этапе достаточно `Plug + Bandit`. `Phoenix` можно не брать, так как сервис API-only и без UI.

Предлагаемое дерево процессов:

```text
SimpleMediaServer.Application
- Bandit / Plug.Router
- Registry (camera registry)
- DynamicSupervisor (camera supervisors)
- Task.Supervisor (archive export jobs)
- Task.Supervisor (preview jobs)
- Config.Store
- Retention.Scheduler
- Preview.Scheduler
- Boot
```

На каждую камеру:

```text
CameraSupervisor(cam)
- Camera.FFmpegRunner
- DVR.SegmentIndex
```

### Ответственность компонентов

- `Bandit / Plug.Router`
  Отдает API, совместимый с текущими route.
- `DynamicSupervisor`
  Поднимает и контролирует отдельные supervisor для камер.
- `Camera.FFmpegRunner`
  Запускает `ffmpeg`, следит за завершением, делает restart с задержкой.
- `DVR.SegmentIndex`
  Сканирует сегменты камеры и кэширует их для HTTP API.
- `Retention.Scheduler`
  Периодически запускает cleanup.
- `Preview.Scheduler`
  Периодически проверяет необходимость генерации preview.
- `Task.Supervisor`
  Изолирует долгие фоновые задачи вроде MP4 export и preview generation.

## Предлагаемые модули

### Конфиг

- `SimpleMediaServer.Config.Loader`
  Читает и валидирует `config.json`.
- `SimpleMediaServer.Config.Store`
  Держит актуальный конфиг в памяти и выдает настройки камер.

Нужно сохранить совместимость с текущими полями:

- `dvrRoot`
- `ffmpegRestartDelayMs`
- `cameraStopTimeoutMs`
- `previewDuration`
- `previewCheckInterval`
- `segmentDuration`
- `liveWindow`
- `cleanupIntervalMinutes`
- `cameras[].name`
- `cameras[].source`
- `cameras[].rtsp` как legacy fallback
- `cameras[].retentionDays`
- `cameras[].disableAudio`
- `cameras[].audioArgs`
- `cameras[].ffmpegInputArgs`
- `cameras[].ffmpegArgs`
- `cameras[].rtmpPushUrl`

### Камеры и `ffmpeg`

- `SimpleMediaServer.Camera.Supervisor`
  Supervisor для одной камеры.
- `SimpleMediaServer.Camera.FFmpegArgs`
  Собирает команду `ffmpeg` по той же логике, что сейчас в [server.js](./server.js).
- `SimpleMediaServer.Camera.FFmpegRunner`
  Запускает `ffmpeg` через `Port`, ловит `exit_status`, делает delayed restart, корректно останавливает процесс.

Требование: аргументы `ffmpeg` должны быть 1:1 совместимы с текущими, включая сценарий `tee` для одновременного `HLS + RTMP`.

### DVR-логика

- `SimpleMediaServer.DVR.SegmentIndex`
  Индексирует `.m4s` файлы конкретной камеры и хранит их в отсортированном виде.
- `SimpleMediaServer.DVR.PlaylistBuilder`
  Собирает live и vod playlist.
- `SimpleMediaServer.DVR.RangeBuilder`
  Строит `recording_status.json`.
- `SimpleMediaServer.DVR.Timestamps`
  Общие функции парсинга `YYYYMMDD_HHMMSS.m4s`.

Это даст выигрыш по сравнению с текущей реализацией: сейчас Node рекурсивно сканирует дерево сегментов на запросах.

### Preview и export

- `SimpleMediaServer.Previews.Scheduler`
  Раз в `previewCheckInterval` запускает проверку по камерам.
- `SimpleMediaServer.Previews.Generator`
  Создает `*_preview.mp4` из `init.mp4 + lastSegment`.
- `SimpleMediaServer.Archive.ExportTask`
  Запускает `ffmpeg` для `archive-:from-:duration.mp4`.

### Cleanup

- `SimpleMediaServer.Retention.Scheduler`
  Раз в `cleanupIntervalMinutes` инициирует cleanup.
- `SimpleMediaServer.Retention.Cleaner`
  Удаляет старые day/hour директории по `retentionDays`.

Логика cleanup должна повторять поведение текущего [cleanup-worker.js](./cleanup-worker.js).

### Web API

- `SimpleMediaServer.Web.Router`
  Главный Plug router.
- `SimpleMediaServer.Web.LiveController`
  Live playlist route.
- `SimpleMediaServer.Web.ArchiveController`
  Archive playlist и MP4 export.
- `SimpleMediaServer.Web.StatusController`
  `recording_status.json`.
- `SimpleMediaServer.Web.PreviewController`
  `*-preview.mp4`.

## API-совместимость

Новый Elixir-сервис должен сохранить текущие endpoint:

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

Это важно, чтобы:

- не менять frontend/клиентов
- не менять nginx-конфигурацию больше необходимого
- упростить миграцию и тестирование

## Поведение камеры

Для каждой камеры нужен собственный supervisor.

### `FFmpegRunner`

Требуемое поведение:

- стартует один `ffmpeg` на одну камеру
- хранит `port`, `os_pid`, время старта, последние аргументы
- при завершении планирует restart через `ffmpegRestartDelayMs`
- при штатной остановке сервиса сначала отправляет `SIGTERM`
- если `ffmpeg` не завершился за `cameraStopTimeoutMs`, отправляет `SIGKILL`

### `SegmentIndex`

Требуемое поведение:

- сканирует только директорию конкретной камеры
- держит кэш списка сегментов
- умеет быстро отдавать:
  - последние `liveWindow` сегментов
  - сегменты в заданном интервале
  - диапазоны записи
- может обновляться по таймеру или по file polling

Это лучше, чем пересчитывать все на каждый HTTP-запрос.

## Файловая структура

Ее нужно сохранить без изменений:

```text
/var/dvr/<camera>/index.m3u8
/var/dvr/<camera>/init.mp4
/var/dvr/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMMSS.m4s
/var/dvr/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.mp4
```

Это сохранит совместимость с:

- nginx alias `/dvr/`
- существующим архивом
- текущим MP4 export через loopback HTTP
- существующими ссылками на media-файлы

## Работа с nginx и SRS

### nginx

На первом этапе nginx остается почти без изменений:

- `/dvr/` по-прежнему отдается напрямую с диска
- `/` проксируется уже не на Node.js, а на Elixir-сервис

### SRS

SRS не меняется вообще.

Схема остается прежней:

```text
camera source
-> ffmpeg
-> HLS/fMP4 archive in /var/dvr
-> RTMP push
-> SRS
-> WebRTC/WHEP via nginx
```

Это принципиально снижает риск миграции.

## Технические решения

### HTTP слой

Рекомендуется:

- `Bandit` как HTTP server
- `Plug.Router` или `Plug.Builder`

Причина: сервис простой, а route и ответы контролируемые.

### Запуск внешних процессов

Рекомендуется:

- `Port.open/2` для долгоживущих `ffmpeg`
- отдельный helper для сигналов остановки процесса

Для коротких задач вроде MP4 export и preview generation допустим также `System.cmd/3`, но для единообразия лучше использовать общий процессный helper.

### Конфиг

Нужно сохранить `config.json` как runtime source of truth.

Причина:

- миграция получится безболезненной
- не придется сразу изобретать новую конфигурационную модель
- операционная модель в проде останется понятной

### Логирование

Нужно сразу логировать:

- start/stop/restart камер
- полный командный набор `ffmpeg`
- ошибки preview/export/cleanup
- изменения конфига

## Структура проекта

Примерная структура:

```text
lib/simple_media_server/
  application.ex
  boot.ex
  config/
    loader.ex
    store.ex
  camera/
    supervisor.ex
    ffmpeg_args.ex
    ffmpeg_runner.ex
  dvr/
    segment_index.ex
    timestamps.ex
    playlist_builder.ex
    range_builder.ex
  previews/
    scheduler.ex
    generator.ex
  retention/
    scheduler.ex
    cleaner.ex
  archive/
    export_task.ex
  web/
    router.ex
    live_controller.ex
    archive_controller.ex
    status_controller.ex
    preview_controller.ex
```

## Пошаговая миграция без даунтайма

### Этап 1. Read-only Elixir API

Поднять Elixir-сервис на отдельном локальном порту, например `127.0.0.1:3001`.

На этом этапе:

- Node.js продолжает управлять камерами
- Elixir только читает `/var/dvr` и отдает API
- `ffmpeg` в Elixir еще не запускается

Цель этапа: проверить API-совместимость без влияния на запись архива.

### Этап 2. Сравнение ответов Node.js и Elixir

Нужно сравнить:

- `live.m3u8`
- `dvr.m3u8`
- `recording_status.json`
- preview route
- `archive-...mp4`

Пока расхождения не устранены, переключать трафик нельзя.

### Этап 3. Перевод nginx на Elixir API

После выравнивания ответов:

- nginx начинает проксировать API на Elixir
- Node.js еще может оставаться владельцем камер

Это даст разделение этапов:

- сначала переносится HTTP API
- потом процессное управление камерами

### Этап 4. Перевод камер по одной

Для каждой камеры отдельно:

1. Остановить управление камерой в Node.js
2. Запустить ту же камеру под Elixir
3. Проверить появление новых сегментов
4. Проверить `live.m3u8`
5. Проверить RTMP push в `SRS`

Такой подход локализует риск и не требует единовременного переключения всех камер.

### Этап 5. Вывод Node.js из эксплуатации

Когда все камеры и API уже обслуживаются Elixir:

- остановить Node.js service
- обновить systemd unit
- оставить nginx и SRS без изменений

## Что не нужно делать на первом этапе

- не переписывать HLS muxing на Membrane
- не убирать `ffmpeg`
- не убирать `SRS`
- не менять файловую схему архива
- не менять URL API
- не вводить новый формат конфигурации

Это все только увеличит риск и объем работ, не давая прямой пользы для первой миграции.

## Membrane как второй этап

После успешного Elixir-порта можно заложить абстракцию:

- `MediaBackend` behaviour
- `FFmpegBackend` как текущая реализация
- `MembraneBackend` как будущая реализация

Тогда возможна поэтапная замена:

- preview generation
- archive muxing
- ingest/passthrough pipelines
- RTMP/HLS частей

Но это уже отдельный проект, а не обязательная часть миграции с Node.js.

## Резюме

Практически оптимальный путь такой:

1. Убрать Node.js
2. Сохранить `ffmpeg`
3. Сохранить `SRS`
4. Сохранить API и файловый layout
5. Перенести orchestration и HTTP слой на Elixir

Это не исследовательская перепись медиаплатформы, а контролируемая миграция инфраструктурного слоя вокруг уже работающего media pipeline.
