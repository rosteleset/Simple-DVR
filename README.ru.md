# Simple DVR

Легковесный DVR-сервис на Elixir + FFmpeg для:

- live HLS-стриминга камер и других URL-источников видео;
- просмотра архива по диапазону времени;
- выгрузки архива в MP4;
- автоматической очистки старых записей по `retentionDays`;
- опциональной публикации RTMP в SRS/WebRTC с сохранением DVR-записи.

Репозиторий: `https://github.com/rosteleset/Simple-DVR.git`

## Что делает сервис

- Запускает и супервизит по одному `ffmpeg` процессу на каждую камеру из `config.json`.
- Сохраняет сегменты в `/var/dvr/<camera>/YYYY-MM-DD/HH/*.m4s`.
- Индексирует DVR-сегменты в памяти и сохраняет snapshot индекса для быстрых рестартов.
- Отдает live и archive плейлисты по HTTP.
- Генерирует минутные preview-ролики.
- Выполняет retention cleanup внутри Elixir supervision tree.

## Быстрый старт

1. Установите Elixir/Erlang и media tools. Production-детали описаны в [INSTALL-ELIXIR.ru.md](./INSTALL-ELIXIR.ru.md).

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

- `GET /:camera/live.m3u8` (алиасы: `index.m3u8`, `video.m3u8`, `*.fmp4.m3u8`)
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>`
- `GET /:camera/index-:timestamp-:duration.fmp4.m3u8`
- `GET /:camera/archive-:from-:duration.mp4`
- `GET /:camera/recording_status.json`
- `GET /:camera/:yyyy/:mm/:dd/:HH/:MM/:SS-preview.mp4`
- `GET /dvr/...` прямой доступ к DVR-файлам

Полные детали API и развертывания: [INSTALL-ELIXIR.ru.md](./INSTALL-ELIXIR.ru.md).

Полный howto по связке `Simple-DVR + SRS + nginx` с WebRTC/WHEP: [WEBRTC-SRS-HOWTO.ru.md](./WEBRTC-SRS-HOWTO.ru.md).

## Конфигурация

См. [config.example.json](./config.example.json).

Ключевые параметры:

- `dvrRoot`: корневая директория хранения DVR (по умолчанию `/var/dvr`)
- `segmentDuration`: длительность HLS-сегмента (секунды)
- `liveWindow`: размер live-окна (в сегментах)
- `cleanupIntervalMinutes`: интервал запуска очистки
- `cameras[]`: список камер (`name`, `source`, `retentionDays`, `audioArgs`, `ffmpegInputArgs`, `ffmpegArgs`, `rtmpPushUrl`)
- `source`: входной URL или путь к потоку камеры
- `audioArgs`: аргументы аудио на камеру для ffmpeg (например `["-an"]` или `["-c:a","aac","-b:a","96k"]`)
- `ffmpegInputArgs`: доп. входные аргументы для источника, добавляются перед `-i`
- `ffmpegArgs`: доп. выходные аргументы для камеры, добавляются перед итоговым путём плейлиста; для RTMP-пуша в SRS/WebRTC используйте именно набор из install-примера
- `rtmpPushUrl`: необязательный RTMP endpoint; если используется для SRS/WebRTC, соответствующие `ffmpegArgs` обязательны и не являются просто тюнингом
- `srsStreamMonitorEnabled`: opt-in watchdog через SRS API для камер с `rtmpPushUrl`; если stream пропал из SRS, перезапускает ffmpeg
- `srsApiUrl`: базовый URL HTTP API SRS для watchdog, обычно `http://127.0.0.1:1985`

Полный пример публикации камеры в локальный SRS и выдачи потока через WebRTC WHEP см. в [WEBRTC-SRS-HOWTO.ru.md](./WEBRTC-SRS-HOWTO.ru.md).

## Примечания по systemd

Если запускаете как сервис, проверьте:

- `WorkingDirectory` указывает на реальную директорию проекта.
- `ExecStart` указывает на release executable в `_build/prod/rel/simple_media_server/bin/simple_media_server`.

## Лицензия

Лицензия: [LICENSE](./LICENSE).
