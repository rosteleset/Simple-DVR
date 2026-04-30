# Howto: Simple-DVR + SRS + nginx для WebRTC/WHEP

## Цель

Поднять на одном сервере рабочую связку:

- `Simple-DVR` пишет архив HLS
- `SRS` отдает live по WebRTC
- `nginx` дает удобный endpoint вида `https://<host>:8443/<camera>/whep/`

Итог: один источник камеры, архив в `Simple-DVR` и live WebRTC через `SRS`.

## Итоговая схема

```text
Camera source
   -> Simple-DVR (Membrane по умолчанию, ffmpeg опционально)
      -> HLS archive (/var/dvr/segments/<camera>/...)
      -> RTMP publish -> SRS (rtmp://127.0.0.1/live/<camera>)
SRS
   -> WebRTC WHEP play (rtc/v1/whep)
nginx
   -> proxy /<camera>/whep/ -> SRS rtc/v1/whep
```

## Что нужно заранее

- Ubuntu/Debian сервер
- рабочий `Simple-DVR` из этого репозитория
- `nginx` для HTTPS и проксирования WHEP
- внешнее DNS-имя или публичный IP для `rtc_server.candidate`
- открытый наружу `UDP 8000` для WebRTC media-трафика

## 1. Установка SRS без Docker

Ниже путь, который был успешно пройден на Ubuntu.

### Зависимости

```bash
sudo apt update
sudo apt install -y git build-essential tclsh cmake pkg-config nasm ffmpeg
```

### Сборка

```bash
cd /opt
sudo rm -rf /opt/srs
sudo git clone -b 5.0release https://github.com/ossrs/srs.git /opt/srs
cd /opt/srs/trunk

sudo ./configure --with-rtc --sanitizer=off
sudo make -j"$(nproc)"

ls -l /opt/srs/trunk/objs/srs
```

Если `objs/srs` существует, сборка успешна.

### systemd unit `/etc/systemd/system/srs.service`

```ini
[Unit]
Description=SRS Media Server
After=network.target

[Service]
Type=simple
WorkingDirectory=/opt/srs/trunk
ExecStart=/opt/srs/trunk/objs/srs -c /opt/srs/trunk/conf/srs.conf
Restart=always
RestartSec=2
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
```

Применить:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now srs
sudo systemctl status srs --no-pager -l
```

## 2. Конфиг SRS

Файл: `/opt/srs/trunk/conf/srs.conf`

```conf
# RTMP принимаем только локально (Simple-DVR -> SRS)
listen              127.0.0.1:1935;
max_connections     1000;
daemon              off;

# API только локально (nginx -> SRS)
http_api {
    enabled on;
    listen 127.0.0.1:1985;
}

# В проде встроенный web SRS наружу не нужен
http_server {
    enabled off;
}

rtc_server {
    enabled on;
    listen 8000;
    candidate demo.example.net;
}

# Simple-DVR публикует в rtmp://127.0.0.1/live/<camera>, поэтому SRS видит vhost=127.0.0.1.
vhost 127.0.0.1 {
    rtc {
        enabled on;
        rtmp_to_rtc on;
        rtc_to_rtmp off;
    }
}
```

Важно:

- замените `candidate demo.example.net;` на реальное публичное DNS-имя или IP сервера
- убедитесь, что `UDP 8000` доступен снаружи, иначе WebRTC negotiation может проходить, а media-трафика не будет
- `1935` и `1985` намеренно слушают только `127.0.0.1`

Применить:

```bash
sudo systemctl restart srs
sudo ss -ltnup | grep -E ':(1935|1985|8000)\b'
curl -sS http://127.0.0.1:1985/api/v1/versions
```

Ожидаемо после запуска:

- `127.0.0.1:1935` для локального RTMP publish
- `127.0.0.1:1985` для локального API
- `0.0.0.0:8000/udp` или интерфейс сервера для WebRTC media

## 3. Настройка Simple-DVR для RTMP publish в SRS

Текущий код в этом репозитории уже поддерживает:

- `source` как основной ключ входного потока
- legacy fallback на `rtsp`
- `rtmpPushUrl`
- Membrane RTMP publish для поддержанных H.264/AAC RTSP и HTTP MPEG-TS sources
- опциональный ffmpeg `tee` output в `HLS + RTMP`, если задан `ingestProducer: "ffmpeg"`
- опциональный watchdog stream'ов SRS через `srsStreamMonitorEnabled`
- явный `-map 0:v:0` в ffmpeg producer

### Модель статусов WebRTC

Не трактуйте `SRS publish ok` в admin panel как доказательство, что браузер точно покажет видео. Этот статус означает только, что у потока есть `rtmpPushUrl`, ffprobe увидел H.264, а SRS API видит опубликованный stream.

При диагностике разделяйте состояния:

- SRS publish OK: Simple-DVR публикует RTMP, и SRS видит stream.
- WHEP session OK: браузер создал WebRTC-сессию через WHEP, ICE/DTLS подключились, SRS отправляет RTP.
- Playback OK: браузер получил track, декодирует video frames, и video element реально играет.

Поток может пройти первые две проверки и всё равно показывать spinner, если браузер не может декодировать H.264 bitstream, который получается в SRS RTMP-to-RTC цепочке.

### Требования к codec для browser WebRTC

Для WebRTC через эту схему SRS RTMP-to-RTC лучше настраивать камеры на H.264 Baseline или Constrained Baseline с `packetization-mode=1`. Избегайте High/Main profiles, если конкретная связка SRS/browser переваривает их нестабильно. Известный сценарий проблемы: камера отдаёт H.264 Main level 4.2, а SRS в SDP объявляет более низкий `profile-level-id`; WHEP может установиться, RTP может идти, но браузер не будет рисовать frames.

Simple-DVR обычно копирует видео; без транскодирования он не исправит несовместимый H.264 profile, level, SPS/PPS или GOP. Если камера позволяет, выставляйте keyframe/GOP interval 2-5 секунд.

Не задавайте `rtmpPushUrl` для H.265/HEVC потоков без транскодирования в H.264. H.265 можно архивировать как HLS/fMP4 через copy-stream, но RTMP/FLV плюс SRS WebRTC в этой схеме следует считать H.264-only.

### Важные ffmpeg args

Эти опции применяются только к камерам, которые принудительно переведены на
`ingestProducer: "ffmpeg"`. Для Membrane-supported H.264/AAC sources начинайте
только с `rtmpPushUrl` и настроек codec на камере.

Рекомендуемый ffmpeg baseline для H.264 камер с SRS/WebRTC:

```json
"ffmpegArgs": ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
```

Используйте опции по области применения:

- `-bsf:v dump_extra`: для H.264 RTMP push, если SRS/WebRTC ненадёжно получает SPS/PPS или новые зрители видят чёрный экран до keyframe. Опция добавляет codec extra data к keyframes.
- `-max_interleave_delta 0`: когда ffmpeg пишет interleave/timestamp warnings или одна ветка `tee` output задерживает другую. Часто полезно для `HLS + RTMP`.
- `-fflags +genpts`: input arg; добавляйте через `ffmpegInputArgs` для RTSP-камер с плохими или отсутствующими PTS, `Timestamps are unset`, `Non-monotonous DTS` или нестабильным HLS/RTMP output.
- `-use_wallclock_as_timestamps 1`: input arg; пробуйте только если `+genpts` не помог и у камеры явно плохие timestamps. Может ухудшить часть потоков, поэтому не делайте дефолтом.
- `-tag:v hvc1`: HLS/fMP4-only workaround для HEVC, когда ffmpeg пишет `Stream HEVC is not hvc1, you should use tag:v hvc1`. Не применяйте к камере с `rtmpPushUrl`, потому что тот же ffmpeg пишет FLV/RTMP ветку, и этот tag может сломать FLV header.
- `-tag:v 7`: RTMP/FLV-specific workaround для H.264 codec tag. Не делайте дефолтом. В текущих тестах более безопасный общий baseline для SRS/WebRTC: `["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]`.

Важно, куда попадают args:

- `ffmpegInputArgs` вставляются до `-i`.
- Simple-DVR добавляет common video args, включая `-map 0:v:0` и `-c:v copy`.
- `ffmpegArgs` являются common output args. При `rtmpPushUrl` они применяются перед `tee` output и влияют сразу на HLS/fMP4 и RTMP/FLV ветки.
- HLS/fMP4-only args безопасны только для камер без `rtmpPushUrl` в текущей модели конфига.
- RTMP/FLV-only args сейчас нельзя нацелить отдельно через `ffmpegArgs`; не смешивайте output-specific flags, пока код не расширен per-output args.

### Пример рабочего Membrane `config.json`

```json
{
  "dvrRoot": "/var/dvr",
  "segmentDuration": 4,
  "liveWindow": 6,
  "cleanupIntervalMinutes": 5,
  "srsApiUrl": "http://127.0.0.1:1985",
  "srsStreamMonitorEnabled": true,
  "srsStreamMonitorInitialDelayMs": 30000,
  "srsStreamMonitorIntervalMs": 15000,
  "srsStreamMonitorMissingThreshold": 3,
  "srsStreamMonitorRequestTimeoutMs": 2000,
  "srsStreamMonitorRestartGraceMs": 30000,
  "cameras": [
    {
      "name": "example-camera",
      "source": "https://streams.example.test/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/video1.ts",
      "retentionDays": 1,
      "audioArgs": ["-an"],
      "rtmpPushUrl": "rtmp://127.0.0.1/live/example-camera"
    }
  ]
}
```

### Пример ffmpeg override

Используйте эту форму только если нужны ffmpeg-specific args или source не
поддержан Membrane:

```json
{
  "dvrRoot": "/var/dvr",
  "segmentDuration": 4,
  "liveWindow": 6,
  "cleanupIntervalMinutes": 5,
  "srsApiUrl": "http://127.0.0.1:1985",
  "srsStreamMonitorEnabled": true,
  "cameras": [
    {
      "name": "example-camera",
      "source": "rtsp://camera.example.test/stream1",
      "ingestProducer": "ffmpeg",
      "retentionDays": 1,
      "rtmpPushUrl": "rtmp://127.0.0.1/live/example-camera",
      "ffmpegArgs": ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
    }
  ]
}
```

Важно:

- не дублируйте `-map 0:v:0` в `ffmpegArgs`, если он уже добавляется кодом
- для ffmpeg H.264 камер с WebRTC начинайте с baseline `ffmpegArgs` выше, а timestamp input args добавляйте точечно только нужным камерам
- для H.265 камер без транскодирования не задавайте `rtmpPushUrl`; архивируйте их только как HLS/fMP4 и применяйте `-tag:v hvc1` только к HLS/fMP4 output, когда ffmpeg просит это сделать
- имена камер или RTMP stream path segments с точками и другими небезопасными символами нормализуются перед публикацией в SRS, например `vi.pribrejny-cam4` становится `vi-pribrejny-cam4`; если имя stream отличается от имени камеры, для WHEP URL используйте `srsStreamName` из `GET /api/streams`
- для SRS-инсталляций держите `srsStreamMonitorEnabled` включённым: если publisher пропадёт из SRS после рестарта SRS, watchdog увидит missing stream в SRS API и перезапустит ingest producer
- запускать `simple-dvr` лучше от `www-data:www-data`, чтобы не получить `root:root` в `/var/dvr`

Перезапуск и проверка:

```bash
sudo systemctl restart simple-dvr
sudo journalctl -u simple-dvr -n 120 --no-pager -o cat | grep -E 'Starting (membrane|ffmpeg)|ingest producer exited|example-camera'
curl -sS http://127.0.0.1:1985/api/v1/streams/ | grep -E '"name":"example-camera"|"publish"|"video"|"clients"'
```

Ожидаемо:

- `publish.active: true`
- `video` не `null`

## 4. Настройка nginx

### DVR + API на HTTP порту

Если нужен обычный HTTP endpoint для DVR/API, можно использовать отдельный server block:

```nginx
server {
    listen 5080 default_server;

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

    location / {
        proxy_pass http://127.0.0.1:3000;
        add_header Cache-Control no-cache;
    }
}
```

### HTTPS + WHEP endpoint на `8443`

```nginx
server {
    listen 8443 ssl http2 default_server;

    ssl_certificate     /etc/ssl/cert.pem;
    ssl_certificate_key /etc/ssl/key.pem;

    client_max_body_size 100M;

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

    location ~ ^/(?<cam>[A-Za-z0-9_-]+)/whep/?$ {

        if ($request_method = OPTIONS) {
            add_header Access-Control-Allow-Origin "*" always;
            add_header Access-Control-Allow-Methods "POST, OPTIONS" always;
            add_header Access-Control-Allow-Headers "Content-Type, Authorization" always;
            add_header Content-Length 0;
            add_header Content-Type text/plain;
            return 204;
        }

        if ($request_method != POST) { return 405; }

        rewrite ^/(?<cam>[A-Za-z0-9_-]+)/whep/?$ /rtc/v1/whep/?app=live&stream=$cam break;

        proxy_pass http://127.0.0.1:1985;
        proxy_http_version 1.1;
        proxy_set_header Host 127.0.0.1;
        proxy_set_header Connection "";
        proxy_buffering off;
        proxy_request_buffering off;

        proxy_hide_header Access-Control-Allow-Origin;
        proxy_hide_header Access-Control-Allow-Methods;
        proxy_hide_header Access-Control-Allow-Headers;

        add_header Access-Control-Allow-Origin "*" always;
        add_header Access-Control-Allow-Methods "POST, OPTIONS" always;
        add_header Access-Control-Allow-Headers "Content-Type, Authorization" always;
    }

    location / {
        proxy_pass http://127.0.0.1:3000;
        add_header Cache-Control no-cache;
    }
}
```

Применить:

```bash
sudo nginx -t
sudo systemctl reload nginx
```

Проверка маршрута:

```bash
curl -k -i -X OPTIONS https://demo.example.net:8443/example-camera/whep/
curl -k -i https://demo.example.net:8443/example-camera/whep/
```

Ожидаемо:

- `OPTIONS` -> `204`
- `GET` -> `405`, это нормально

Для реального воспроизведения нужен WebRTC-клиент, который делает `POST` с SDP offer на `/example-camera/whep/`.

## 5. Автозапуск и проверка после ребута

```bash
sudo systemctl enable srs simple-dvr
sudo systemctl status srs simple-dvr --no-pager
```

Проверка после ребута:

```bash
curl -sS http://127.0.0.1:1985/api/v1/streams/ | grep -E '"name":"example-camera"|"publish"|"video"'
```

## 6. Что можно почистить в `/opt/srs`

Можно удалить для экономии места:

```bash
sudo rm -rf /opt/srs/.git
sudo rm -rf /opt/srs/trunk/objs/Platform-*
sudo find /opt/srs/trunk/objs -maxdepth 1 -type f -name '*.log' -delete
```

Не удалять:

- `/opt/srs/trunk/objs/srs`
- `/opt/srs/trunk/conf/srs.conf`
- `/opt/srs/trunk/objs/nginx/html`, если используются встроенные статики или тестовые страницы SRS

## 7. Примечание про "WHEP"

Внешний URL `/.../whep/` в этой схеме проксируется на SRS `rtc/v1/whep` API. Завершающий slash важен для SRS test player: его JavaScript валидирует URL по наличию подстроки `/whep/`.
