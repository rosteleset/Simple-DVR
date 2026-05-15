# Миграция с `elexir-membrane` на `elexir-webrtc`

Документ описывает production-миграцию Sesame DVR с protected ветки
`elexir-membrane` на ветку `elexir-webrtc`.

Главное отличие `elexir-webrtc`: live WebRTC больше не зависит от SRS и RTMP
push. Sesame DVR сам отдаёт WHEP endpoint `POST /:camera/whep/`, а
`ffmpeg_nif` передаёт H.264 или HEVC samples из существующего ingest loop в
WebRTC viewer'ов через Rust `webrtc-rs`.

## Что меняется

- Активный ingest producer: `ffmpeg_nif`.
- Native WHEP работает on demand, без постоянного RTMP push в SRS.
- SRS runtime, SRS monitor, SRS indicators и RTMP push URL больше не нужны.
- Устаревшие SRS/RTMP и pre-canonical config поля должны быть удалены из config
  до обновления. Текущие сборки принимают только canonical schema и больше не
  нормализуют старые имена полей loader-ом.
- Legacy `ffmpeg-args-rules.json` больше не используется текущим runtime:
  `ffmpeg_nif` сам определяет codecs через libavformat. `ffmpegInputArgs`
  и legacy output args больше не сохраняются в canonical config и не выбирают
  отдельный CLI ingest producer.
- WebRTC playback сейчас рассчитан на active `ffmpeg_nif` stream и H.264/AVC
  или HEVC/H.265 video. HEVC выбирается только если browser offer содержит
  `H265/90000` или `HEVC/90000`; `pcm_alaw`/`pcm_mulaw` могут передаваться
  passthrough как WebRTC `PCMA/8000` или `PCMU/8000`, transcoding отсутствует.

## Предварительные проверки

На сервере зафиксируйте текущее состояние:

```bash
SERVICE=sesame-dvr

systemctl is-active "$SERVICE"
systemctl status "$SERVICE" --no-pager -n 20
systemctl cat "$SERVICE"

curl -fsS http://127.0.0.1:3000/api/system/version || true
```

Если management API защищён токеном, используйте header
`X-Management-Token: $SESAME_DVR_MANAGEMENT_TOKEN`. Не записывайте
реальный токен в shell history, документацию или логи.

Проверьте, где лежат runtime state и license:

```bash
systemctl show "$SERVICE" -p User -p Group -p WorkingDirectory -p MainPID
ls -la /var/lib/sesame-dvr
ls -la /opt/sesame-dvr
```

Для серверов с маленьким `/tmp` сразу используйте `/var/dvr/tmp`:

```bash
sudo install -d -m 1777 /var/dvr/tmp
export TMPDIR=/var/dvr/tmp
```

## Backup перед миграцией

Backup держите вне `/`, например в `/var/dvr/tmp`:

```bash
SERVICE=sesame-dvr
BACKUP_ROOT=/var/dvr/tmp/sesame-dvr-migration-$(date +%Y%m%d-%H%M%S)
sudo install -d "$BACKUP_ROOT"

sudo systemctl cat "$SERVICE" > "$BACKUP_ROOT/${SERVICE}.systemd.txt"
sudo cp -a /etc/systemd/system/${SERVICE}.service "$BACKUP_ROOT/" 2>/dev/null || true
sudo cp -a /etc/systemd/system/${SERVICE}.service.d "$BACKUP_ROOT/" 2>/dev/null || true

sudo cp -a /var/lib/sesame-dvr/config.json "$BACKUP_ROOT/config.json" 2>/dev/null || true
sudo cp -a /var/lib/sesame-dvr/ffmpeg-args-rules.json "$BACKUP_ROOT/ffmpeg-args-rules.json" 2>/dev/null || true
sudo cp -a /var/lib/sesame-dvr/license.json "$BACKUP_ROOT/license.json" 2>/dev/null || true

sudo rsync -a --delete \
  --exclude '_build/' \
  --exclude 'deps/' \
  /opt/sesame-dvr/ "$BACKUP_ROOT/opt-sesame-dvr/"
```

Архив `/var/dvr/segments` обычно не бэкапится перед этой миграцией: ветка
`elexir-webrtc` использует тот же durable archive layout.

Если SRS установлен и может понадобиться для rollback, сначала сохраните его:

```bash
sudo systemctl cat srs > "$BACKUP_ROOT/srs.systemd.txt" 2>/dev/null || true
sudo cp -a /etc/systemd/system/srs.service "$BACKUP_ROOT/srs.service" 2>/dev/null || true
sudo tar -C /opt -czf "$BACKUP_ROOT/srs.tgz" srs 2>/dev/null || true
```

## Подготовка ветки

На build/admin машине:

```bash
git fetch origin
git switch elexir-webrtc
git pull --ff-only origin elexir-webrtc

mix test
scripts/write-version-info.sh
```

`scripts/write-version-info.sh` должен выполняться из Git checkout перед
сборкой release. Он пишет `priv/server-version.json`, который попадёт в release
и будет виден через `/api/system/version`.

Если сервер сам является Git checkout:

```bash
cd /opt/sesame-dvr
git fetch origin
git switch elexir-webrtc
git pull --ff-only origin elexir-webrtc
scripts/write-version-info.sh
```

Если на сервере лежит разложенная копия без `.git`, синхронизируйте рабочее
дерево с build/admin машины:

```bash
rsync -a --delete \
  --exclude '.git/' \
  --exclude '_build/' \
  --exclude 'deps/' \
  --exclude 'config.json' \
  ./ root@<server>:/opt/sesame-dvr/
```

`config.json` исключается намеренно: production config живёт на сервере и не
должен случайно заменяться локальным примером.

## Сборка release на сервере

Для protected production сохраните текущий `license.json` и systemd override с:

```ini
Environment=SESAME_DVR_LICENSE_REQUIRED=true
Environment=SESAME_DVR_LICENSE_PATH=/var/lib/sesame-dvr/license.json
```

Сборка:

```bash
cd /opt/sesame-dvr

export MIX_ENV=prod
export TMPDIR=/var/dvr/tmp
export RELEASE_TMP=/var/lib/sesame-dvr/tmp
export CARGO_HOME=/var/dvr/tmp/cargo
export RUSTUP_HOME=/var/dvr/tmp/rustup
export CARGO_TARGET_DIR=/var/dvr/tmp/sesame_dvr_native-target

mix deps.get --only prod
mix compile
mix release --overwrite
```

Если на сервере уже есть `deps/` и Cargo cache, повторная сборка обычно
компилирует только изменённые Elixir/Rust части.

## systemd настройки

Минимальные production overrides:

```ini
[Service]
Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"
Environment=TMPDIR=/var/dvr/tmp
EnvironmentFile=-/var/lib/sesame-dvr/sesame-dvr.env
```

Site-specific tuning держать в `/var/lib/sesame-dvr/sesame-dvr.env`, а не в
managed unit/drop-in, чтобы installer/update не терял локальные настройки:

```bash
SESAME_DVR_SEGMENT_INDEX_RECONCILE_CHECK_MS=60000
```

Проверьте, что service user может писать в state dir:

```bash
sudo install -d -o sesame-dvr -g sesame-dvr -m 0750 /var/lib/sesame-dvr
sudo install -d -o sesame-dvr -g sesame-dvr -m 0750 /var/lib/sesame-dvr/tmp
```

И в archive root:

```bash
sudo install -d -o sesame-dvr -g sesame-dvr -m 0750 /var/dvr/segments /var/dvr/previews
```

Затем перезапустите:

```bash
sudo systemctl daemon-reload
sudo systemctl restart sesame-dvr
```

## nginx

Нужны две вещи:

- `/dvr/` отдаёт `dvrRoot/segments`;
- `/dvr/v/default/<camera>/YYYY/MM/DD/HH/<unix>.m4s` отдаётся nginx'ом напрямую
  из `dvrRoot/segments/<camera>/YYYY/MM/DD/HH/<unix>.fmp4`;
- `/dvr/v/` без `default` проксируется в Sesame DVR как fallback для нестандартных volumes;
- `/:camera/whep/` и `/:camera/whep/:session_id` проксируются в Sesame DVR.

Для нового archive fMP4 layout playlist может ссылаться на self-initializing fMP4
как на `/dvr/v/default/<camera>/YYYY/MM/DD/HH/<unix>.m4s`: публичное `.m4s`
имя в nginx мапится на локальный `.fmp4` файл, а init/media части читаются
range-запросами. Не делайте этот regex шире: legacy HLS fMP4 layout
`/dvr/v/default/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMMSS.m4s` должен попадать в
обычный `/dvr/v/default/` alias и отдаваться как реальный `.m4s`.
Не проксируйте весь `/dvr/v/default/` в backend: иначе HLS будет работать, но
горячий путь сегментов уйдёт с nginx static на приложение.

Пример WHEP location:

```nginx
location ~ ^/[A-Za-z0-9_-]+/whep(/.*)?$ {
    if ($request_method = OPTIONS) {
        add_header Access-Control-Allow-Origin "*" always;
        add_header Access-Control-Allow-Methods "POST, DELETE, OPTIONS" always;
        add_header Access-Control-Allow-Headers "Content-Type, Authorization" always;
        add_header Content-Length 0;
        add_header Content-Type text/plain;
        return 204;
    }

    proxy_pass http://127.0.0.1:3000;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header Connection "";
    proxy_buffering off;
    proxy_request_buffering off;

    add_header Access-Control-Allow-Origin "*" always;
    add_header Access-Control-Allow-Methods "POST, DELETE, OPTIONS" always;
    add_header Access-Control-Allow-Headers "Content-Type, Authorization" always;
}
```

Применение:

```bash
sudo nginx -t
sudo systemctl reload nginx
```

## Legacy FFmpeg args rules

В текущем `elexir-webrtc` FFmpeg args rules больше не читаются и не
редактируются через admin/API. Если на старом сервере остался файл, его можно
сохранить как backup и удалить:

```bash
RULES=/var/lib/sesame-dvr/ffmpeg-args-rules.json
if [ -f "$RULES" ]; then
  sudo cp -a "$RULES" "/var/dvr/tmp/ffmpeg-args-rules.backup.$(date +%Y%m%d-%H%M%S).json"
fi
sudo rm -f "$RULES"
sudo systemctl restart sesame-dvr
```

## SRS и RTMP push

На этапе первого A/B можно только остановить SRS и оставить backup:

```bash
sudo systemctl stop srs 2>/dev/null || true
sudo systemctl disable srs 2>/dev/null || true
```

После подтверждения, что native WHEP работает и rollback на SRS не нужен, SRS
можно удалить:

```bash
BACKUP=/var/dvr/tmp/srs-removed-$(date +%Y%m%d-%H%M%S).tgz
sudo tar -C /opt -czf "$BACKUP" srs 2>/dev/null || true

sudo systemctl stop srs 2>/dev/null || true
sudo systemctl disable srs 2>/dev/null || true
sudo rm -f /etc/systemd/system/srs.service
sudo systemctl daemon-reload
sudo systemctl reset-failed srs 2>/dev/null || true
sudo rm -rf /opt/srs
sudo userdel srs 2>/dev/null || true
sudo groupdel srs 2>/dev/null || true
```

Проверка, что SRS не слушает старые порты:

```bash
ss -ltnup | grep -E ':(1935|1985|8000)\b' || true
```

## Проверки после deploy

Сервис и версия:

```bash
source /var/lib/sesame-dvr/sesame-dvr.env 2>/dev/null || true
TOKEN_HEADER=()
if [ -n "${SESAME_DVR_MANAGEMENT_TOKEN:-}" ]; then
  TOKEN_HEADER=(-H "X-Management-Token: ${SESAME_DVR_MANAGEMENT_TOKEN}")
fi

systemctl is-active sesame-dvr
systemctl status sesame-dvr --no-pager -n 20

curl -fsS "${TOKEN_HEADER[@]}" http://127.0.0.1:3000/api/system/version | jq .version
```

Runtime:

```bash
curl -fsS "${TOKEN_HEADER[@]}" http://127.0.0.1:3000/api/system/status | jq '{streams, totals}'
curl -fsS "${TOKEN_HEADER[@]}" http://127.0.0.1:3000/api/sessions | jq .
```

Через admin UI проверьте:

- enabled потоки вернулись в `running`;
- HLS live/archive работает;
- для H.264 потоков с active `ffmpeg_nif`, а также для HEVC потоков в
  браузерах с HEVC WebRTC support, доступна кнопка `Live WebRTC`;
- вкладка clients показывает WebRTC clients и HLS clients без SRS counters;
- в UI нет `SRS live`, `SRS net`, `RTMP push URL`.

## Rollback

Если нужно быстро вернуться к `elexir-membrane`, сначала восстановите код и
release:

```bash
SERVICE=sesame-dvr
BACKUP_ROOT=/var/dvr/tmp/sesame-dvr-migration-YYYYmmdd-HHMMSS

sudo systemctl stop "$SERVICE"
sudo rsync -a --delete "$BACKUP_ROOT/opt-sesame-dvr/" /opt/sesame-dvr/
sudo systemctl daemon-reload
sudo systemctl start "$SERVICE"
```

Если сервер является Git checkout:

```bash
cd /opt/sesame-dvr
git fetch origin
git switch elexir-membrane
git pull --ff-only origin elexir-membrane
scripts/write-version-info.sh
MIX_ENV=prod TMPDIR=/var/dvr/tmp mix release --overwrite
sudo systemctl restart sesame-dvr
```

Если rollback требует SRS:

```bash
BACKUP_ROOT=/var/dvr/tmp/sesame-dvr-migration-YYYYmmdd-HHMMSS
sudo tar -C /opt -xzf "$BACKUP_ROOT/srs.tgz"
sudo cp -a "$BACKUP_ROOT/srs.service" /etc/systemd/system/srs.service 2>/dev/null || true
sudo systemctl daemon-reload
sudo systemctl enable --now srs
```

Если SRS уже удалён без backup, rollback на старый RTMP/SRS контур потребует
отдельной переустановки SRS.

## Критерии успешной миграции

- `/api/system/version` показывает branch `elexir-webrtc` и ожидаемый commit.
- `sesame-dvr` стабильно `active`.
- В nginx нет активных SRS upstream/location.
- SRS service остановлен или удалён.
- Архивные HLS и MP4 export работают на выбранных диапазонах.
- Native WebRTC открывается на H.264 потоках и на HEVC потоках в клиентах,
  которые advertise `H265/90000`/`HEVC/90000`, а `/api/sessions` видит WebRTC
  clients.
- Количество `restarting` потоков не выросло относительно состояния до deploy;
  отдельные source timeouts разбираются как проблемы камер/сети, а не миграции.
