# Установка и запуск Elixir-версии

## Что это

В репозитории есть Elixir-реализация сервиса, которая заменяет Node.js-слой, но сохраняет:

- `ffmpeg` как media engine
- текущий `config.json`
- файловую структуру DVR
- совместимые HTTP endpoint
- возможность использовать `SRS` и `nginx`

Основная точка входа теперь находится в `mix`-проекте `simple_media_server`.

## Требования

- Elixir 1.19+
- Erlang/OTP 28+
- `ffmpeg`
- `nginx` для production-схемы с `/dvr/` alias
- `SRS` если нужен текущий RTMP/WebRTC сценарий

## Конфиг

Используется тот же `config.json`, что и раньше.

По умолчанию приложение читает:

```text
./config.json
```

Можно переопределить путь:

```bash
export SIMPLE_MEDIA_SERVER_CONFIG_PATH=/opt/simple-dvr/config.json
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
- запускает по одному `ffmpeg` на камеру
- перезапускает `ffmpeg` при падении
- индексирует сегменты DVR
- отдает live/archive API
- генерирует preview-файлы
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

Это полезно для локального запуска и для MP4 export через loopback без обязательной зависимости от nginx. Для production все равно рекомендуется оставить nginx alias.

## Production-сборка

Собрать release:

```bash
MIX_ENV=prod mix deps.get --only prod
MIX_ENV=prod mix compile
MIX_ENV=prod mix release
```

Запуск release:

```bash
PORT=3000 \
SIMPLE_MEDIA_SERVER_CONFIG_PATH=/opt/simple-dvr/config.json \
_build/prod/rel/simple_media_server/bin/simple_media_server start
```

## Пример systemd unit

```ini
[Unit]
Description=Simple Media Server (Elixir)
After=network.target

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=/opt/simple-dvr
Environment=PORT=3000
Environment=SIMPLE_MEDIA_SERVER_CONFIG_PATH=/opt/simple-dvr/config.json
ExecStart=/opt/simple-dvr/_build/prod/rel/simple_media_server/bin/simple_media_server start
ExecStop=/opt/simple-dvr/_build/prod/rel/simple_media_server/bin/simple_media_server stop
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
```

## nginx

Можно сохранить прежнюю схему:

- `/dvr/` отдается напрямую с диска
- `/` проксируется на `127.0.0.1:3000`

То есть существующий `nginx_server.include` можно адаптировать минимально, просто поменяв upstream на Elixir-сервис.

## Важное поведение конфига

- path к `config.json` можно менять через `SIMPLE_MEDIA_SERVER_CONFIG_PATH`
- базовые настройки процесса читаются при старте приложения
- cleanup на каждом цикле перечитывает `config.json`, чтобы подхватывать изменения `retentionDays`

Если меняются камеры, источники или общие интервалы, сервис нужно перезапустить.
