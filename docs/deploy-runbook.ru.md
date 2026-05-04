# Deploy runbook Sesame DVR

Этот документ фиксирует практические нюансы deploy на разные серверы. Секреты
сюда не записывать: SSH passwords, Gitap credentials, management tokens,
private keys и `license.json` живут во внешнем secret-channel или на самом
сервере.

## Перед любым deploy

1. Проверить локальную ветку и commit:

```bash
git status --short
git branch --show-current
git rev-parse --short HEAD
mix test
```

2. Проверить тип remote install:

```bash
ssh <server> '
  hostname
  systemctl list-units --type=service --all --no-pager | grep -Ei "sesame|simple|dvr|media" || true
  systemctl cat <service>
  for d in /opt/sesame-dvr /opt/simple-dvr; do
    cd "$d" 2>/dev/null && { echo "install_dir=$d"; test -d .git && echo git=yes || echo git=no; }
  done
  command -v elixir || true
  command -v mix || true
  command -v cargo || true
  df -h / /var/dvr /var/dvr/tmp /var/lib/sesame-dvr /var/lib/simple-dvr 2>/dev/null || true
'
```

3. Перед `rsync --delete` всегда понять, что нельзя удалять на remote:

- `config.json` production/staging config;
- `license.json` и private/public license material;
- `_build/`, `deps/` можно не копировать;
- локальные `native/ffmpeg_ingest_nif/target/` и `native/.../tmp/` нельзя
  копировать: это гигабайты локального build cache и частая причина долгого
  deploy;
- `priv/native/ffmpeg_ingest_nif.so` не копировать между архитектурами без
  проверки `file`, иначе можно получить несовместимый NIF.

## Матрица серверов

| Сервер | Назначение | SSH | Unit | Install dir | Config/state | License | Temp/build dirs | Инструменты |
|---|---|---|---|---|---|---|---|---|
| `video-server.freedom1.ru` | production/protected | `root@video-server.freedom1.ru`, пароль только из secret-channel | сейчас `simple-dvr` + `simple-dvr-onvif`; целевой migration unit `sesame-dvr` + `sesame-dvr-onvif` | сейчас `/opt/simple-dvr`; целевой `/opt/sesame-dvr` | сейчас `/var/lib/simple-dvr/config.json`, `/var/lib/simple-dvr/simple-dvr.env`; целевой `/var/lib/sesame-dvr/...` | protected, сейчас `/var/lib/simple-dvr/license.json`; целевой `/var/lib/sesame-dvr/license.json` | `/var/dvr/tmp`, Cargo target `/var/dvr/tmp/ffmpeg_ingest_nif-target` | `/usr/local/bin/mix`, `/usr/local/bin/elixir`, `/usr/bin/cargo`, `/usr/bin/rustc`; не использовать `/opt/elixir/bin` |
| `rbt.sesameware.com` | internal staging/unprotected | `openclaw@rbt.sesameware.com` | `simple-media-server` | `/opt/sesame-dvr` | config: `/opt/sesame-dvr/config.json`; state: `/var/lib/sesame-dvr` | unprotected override | `/var/dvr/tmp`; Cargo/Rust через `~openclaw/.cargo/bin` | через `scripts/deploy-rbt-unprotected.sh` |

## `video-server.freedom1.ru`

Текущая специфика production на 2026-05-04:

- это разложенная копия без `.git` в `/opt/simple-dvr`;
- `systemd` units: `simple-dvr` и `simple-dvr-onvif`;
- config/env/license сейчас лежат в `/var/lib/simple-dvr`;
- для раздельного ONVIF runtime используется второй unit `simple-dvr-onvif` с
  тем же release. В основном unit задано `SIMPLE_DVR_ROLE=dvr` и
  `SIMPLE_MEDIA_SERVER_ONVIF_RUNTIME_URL=http://127.0.0.1:3001`; в ONVIF unit
  задано `SIMPLE_DVR_ROLE=onvif` и `SIMPLE_MEDIA_SERVER_ONVIF_PORT=3001`.
  Это даёт отдельный `beam.smp` для PullPoint collectors и позволяет
  рестартовать ONVIF без остановки потоков;
- код уже поддерживает новое имя `Sesame DVR` и env `SESAME_DVR_*`, но сам
  `video-server` ещё не мигрирован на новые unit/path. Не переименовывать units
  и каталоги в рамках обычного deploy; делать это отдельным migration-шагом;
- целевое новое имя после миграции: `sesame-dvr`/`sesame-dvr-onvif`,
  `/opt/sesame-dvr`, `/var/lib/sesame-dvr`, `SESAME_DVR_*`;
- protected license включена через drop-in:

```ini
Environment=SIMPLE_DVR_LICENSE_REQUIRED=true
Environment=SIMPLE_DVR_LICENSE_PATH=/var/lib/simple-dvr/license.json
```

- env file: `/var/lib/simple-dvr/simple-dvr.env`;
- места в `/` мало, build/temp держать в `/var/dvr/tmp`;
- `/tmp` на этом сервере может отсутствовать, быть слишком маленьким или
  выглядеть как существующий каталог, но падать на записи с `No such file or
  directory`. Перед build/deploy проверять его наличие и права, но все
  временные файлы, включая Mix lock/user-check files, направлять в
  `/var/dvr/tmp`;
- `scripts/build-ffmpeg-ingest-nif.sh` использует переменную `TMP_DIR` и внутри
  выставляет `TMPDIR="$TMP_DIR"`. Для сборки NIF на этом сервере нужно
  задавать оба параметра: `TMPDIR` и `TMP_DIR`;
- `mix` и `elixir` доступны как `/usr/local/bin/mix` и
  `/usr/local/bin/elixir`; `/opt/elixir/bin` на этом сервере отсутствует;
- Rust/Cargo: `/usr/bin/rustc` и `/usr/bin/cargo`;
- admin/browser token не коммитить. Для локальных smoke-check берите token из
  env file на сервере и передавайте header `X-Management-Token`.

### Protected deploy только через artifact

Для customer/protected сервера `video-server.freedom1.ru` исходники на сервер не
копировать и сборку на сервере не выполнять. На сервер должны попадать только:

- готовый release artifact (`tar.gz`/`tar.zst`/`.deb`);
- server license (`license.json`);
- systemd/nginx конфигурация без исходников.

Репозиторий исходников, `mix.exs`, `lib/`, `native/`, `test/`, `docs/`, Cargo
cache и build cache не должны оставаться на клиентском сервере. Если случайно
синхронизировали исходники в `/opt/sesame-dvr`, сразу удалить эту копию:

```bash
ssh root@video-server.freedom1.ru '
  rm -rf /opt/sesame-dvr
  install -d -o root -g root -m 0755 /opt/sesame-dvr
'
```

Собирать artifact нужно на нашем builder host/CI под target architecture. До
появления полноценного Linux `x86_64` builder допустим только временный
no-ERTS artifact, собранный локально и проверенный на серверном ERTS. Любой
artifact, установленный клиенту, должен быть сохранён в приватном репозитории
ключей:

```text
SimpleDVR-License-Keys/clients/<server>/artifacts/<installed-at>_<commit>_<kind>/
  simple_media_server-...tar.gz
  license.json
  manifest.json
  sha256.txt
  README.md
```

Для `video-server.freedom1.ru` последняя установленная копия хранится здесь:

```text
clients/video-server.freedom1.ru/artifacts/
  2026-05-04T05-21-20Z_88ef207_protected_noerts_otp281_linux_amd64/
```

`manifest.json` обязан фиксировать source repo/branch/commit, dirty flag,
target OS/arch, artifact SHA256, license id/fingerprint, install path, service
units и smoke-check результат. Это даёт rollback без повторной сборки и без
попадания исходников на сервер клиента.

### Установка artifact на video-server

Текущий server state до финальной миграции всё ещё legacy:
`simple-dvr`/`simple-dvr-onvif`, `/opt/simple-dvr`, `/var/lib/simple-dvr`.
После миграции использовать `sesame-dvr`/`sesame-dvr-onvif`, `/opt/sesame-dvr`,
`/var/lib/sesame-dvr`.

Общий порядок:

```bash
SERVER=root@video-server.freedom1.ru
CLIENT=video-server.freedom1.ru
ART_DIR=../SimpleDVR-License-Keys/clients/$CLIENT/artifacts/<artifact-dir>
ARTIFACT=$ART_DIR/simple_media_server-...tar.gz
LICENSE=$ART_DIR/license.json
REMOTE_TMP=/var/dvr/tmp/sesame-dvr-artifact-$(date -u +%Y%m%dT%H%M%SZ)

ssh "$SERVER" "install -d -m 0755 '$REMOTE_TMP'"
scp "$ARTIFACT" "$LICENSE" "$ART_DIR/manifest.json" "$ART_DIR/sha256.txt" "$SERVER:$REMOTE_TMP/"

ssh "$SERVER" "
  cd '$REMOTE_TMP' && sha256sum -c sha256.txt
"
```

Перед переключением распаковать во временный каталог и проверить release без
замены production:

```bash
ssh "$SERVER" '
  set -euo pipefail
  TEST_DIR=/var/dvr/tmp/sesame-dvr-release-test-$(date -u +%Y%m%dT%H%M%SZ)
  install -d -m 0755 "$TEST_DIR"
  tar -xzf "$REMOTE_TMP"/*.tar.gz -C "$TEST_DIR"
  "$TEST_DIR/simple_media_server/bin/simple_media_server" eval '\''
    path = SimpleMediaServer.License.license_path()
    lic = SimpleMediaServer.License.verify_file(path)
    nif = SimpleMediaServer.Native.FFmpegIngest.version()
    IO.inspect(%{license: lic, nif: nif, version: SimpleMediaServer.Version.info()})
  '\''
'
```

Если eval не видит core Erlang modules, release собран с несовместимым ERTS или
без корректного server PATH. Для no-ERTS deployment на `video-server` в unit
нужен drop-in:

```ini
[Service]
Environment=PATH=/usr/local/bin:/usr/bin:/bin
```

После успешного eval остановить старые units, сделать backup release/state,
распаковать artifact в целевой install dir, положить `license.json` в state dir
и стартовать новые units. Для финальной миграции на `sesame-dvr`:

```bash
ssh "$SERVER" '
  set -euo pipefail
  TS=$(date -u +%Y%m%dT%H%M%SZ)
  BACKUP=/var/dvr/tmp/sesame-dvr-migration-$TS
  install -d -m 0755 "$BACKUP"
  cp -a /etc/systemd/system/simple-dvr.service* "$BACKUP/" 2>/dev/null || true
  cp -a /etc/systemd/system/simple-dvr-onvif.service* "$BACKUP/" 2>/dev/null || true
  cp -a /opt/simple-dvr "$BACKUP/opt-simple-dvr" 2>/dev/null || true
  cp -a /var/lib/simple-dvr "$BACKUP/var-lib-simple-dvr" 2>/dev/null || true

  systemctl stop simple-dvr-onvif simple-dvr 2>/dev/null || true

  getent group sesame-dvr >/dev/null || groupadd --system sesame-dvr
  id -u sesame-dvr >/dev/null 2>&1 || \
    useradd --system --gid sesame-dvr --home-dir /var/lib/sesame-dvr --shell /usr/sbin/nologin sesame-dvr

  rm -rf /opt/sesame-dvr
  install -d -o root -g root -m 0755 /opt/sesame-dvr
  tar -xzf "$REMOTE_TMP"/*.tar.gz -C /opt/sesame-dvr --strip-components=1

  install -d -o sesame-dvr -g sesame-dvr -m 0750 /var/lib/sesame-dvr
  rsync -a /var/lib/simple-dvr/ /var/lib/sesame-dvr/ 2>/dev/null || true
  install -m 0640 -o sesame-dvr -g sesame-dvr "$REMOTE_TMP/license.json" /var/lib/sesame-dvr/license.json
  chown -R sesame-dvr:sesame-dvr /var/lib/sesame-dvr
'
```

Создать `sesame-dvr.service` и `sesame-dvr-onvif.service` без ссылок на
`simple-dvr`. После запуска smoke-check должен проверить license, version,
NIF, API и отсутствие ingest CLI fallback. Только после этого удалять legacy
`simple-dvr*` units и каталоги.

### Временный protected deploy с локальной no-ERTS сборкой

Этот путь использовать только как временный workaround, когда нужно собрать
protected artifact на локальной машине, а полноценного Linux `x86_64` builder
ещё нет.

Проверенные ограничения:

- `video-server.freedom1.ru` работает на Linux `x86_64` и OTP/ERTS 28.1
  (`erts-16.1`);
- amd64 Docker/QEMU на Apple Silicon может ломать startup/compile Erlang/OTP
  28, поэтому сборка полного self-contained release с ERTS на локальном Mac
  ненадёжна;
- локально можно собрать `include_erts: false` release в native Docker arm64,
  но такой release обязан запускаться серверным `/usr/local/bin/elixir`/ERTS;
- `ffmpeg_ingest_nif.so` должен быть Linux `x86-64`. Не копировать macOS/arm64
  NIF. Если Rust/NIF код менялся, нужен настоящий Linux `x86_64` builder или
  сборка NIF на сервере. Переиспользовать серверный `.so` допустимо только
  когда ABI/NIF hotpath не менялись и это явно проверено diff'ом;
- перед заменой release обязательно проверить artifact в `/var/dvr/tmp` через
  `bin/simple_media_server eval`: license, version и
  `SimpleMediaServer.Native.FFmpegIngest.version()`.

Минимальный smoke перед переключением:

```bash
/var/dvr/tmp/<unpacked-release>/bin/simple_media_server eval '
  path = SimpleMediaServer.License.license_path()
  lic = SimpleMediaServer.License.verify_file(path)
  nif = SimpleMediaServer.Native.FFmpegIngest.version()
  IO.inspect(%{license: lic, nif: nif, version: SimpleMediaServer.Version.info()})
'
```

Если eval не видит core Erlang modules, release собран с несовместимым ERTS или
без корректного server PATH. Для no-ERTS deployment на `video-server` в unit
нужен drop-in:

```ini
[Service]
Environment=PATH=/usr/local/bin:/usr/bin:/bin
```

Restart и smoke-check:

```bash
ssh "$SERVER" '
  systemctl restart simple-dvr simple-dvr-onvif
  sleep 4
  systemctl is-active simple-dvr simple-dvr-onvif

  set -a
  . /var/lib/simple-dvr/simple-dvr.env 2>/dev/null || true
  set +a

  H=()
  MANAGEMENT_TOKEN="${SESAME_DVR_MANAGEMENT_TOKEN:-${SIMPLE_DVR_MANAGEMENT_TOKEN:-${SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN:-}}}"
  if [ -n "$MANAGEMENT_TOKEN" ]; then
    H=(-H "X-Management-Token: $MANAGEMENT_TOKEN")
  fi

  curl -fsS "${H[@]}" http://127.0.0.1:3000/api/system/version | jq .version
  curl -fsS "${H[@]}" "http://127.0.0.1:3000/api/system/history?range=1h" | jq "{range, samples:(.samples|length)}"
  curl -fsS "${H[@]}" "http://127.0.0.1:3000/api/onvif/devices?page=1&pageSize=1" | jq "{total,page,pageSize}"
  curl -fsS "${H[@]}" "http://127.0.0.1:3000/api/onvif/events/subscriptions" | jq "{total,running,desired}"

  find /opt/simple-dvr/_build/prod/rel/simple_media_server \
    -path "*/priv/native/ffmpeg_ingest_nif.so" -type f -print -exec file {} \;
  ps -eo comm=,args= | awk '"'"'$1=="ffmpeg" && $0 ~ /\/var\/dvr\/segments\// {n++} END {print "ingest ffmpeg CLI processes:", n+0}'"'"'
'
```

Для браузера использовать:

```text
https://video-server.freedom1.ru/admin?token=<management-token>
```

`<management-token>` брать из secret-channel или server env, в git не писать.

## `rbt.sesameware.com`

Текущее состояние стенда:

- ветка runtime: `elexir-webrtc`;
- service unit: `simple-media-server`, не `sesame-dvr`;
- install dir: `/opt/sesame-dvr`, это rsync-копия без `.git`;
- config намеренно остаётся в `/opt/sesame-dvr/config.json` и не копируется
  deploy script'ом;
- state dir: `/var/lib/sesame-dvr`; там лежат runtime files вроде
  `ffprobe-cache.json`, `system-metrics-history.jsonl`; старые installs могут
  содержать legacy `ffmpeg-args-rules.json`, но текущий runtime его не читает;
- protected license отключена drop-in'ом `zz-unprotected-rbt.conf`;
- build temp: `/var/dvr/tmp`;
- Rust/Cargo ставились через rustup в `~openclaw/.cargo/bin`; deploy script
  добавляет этот путь в `PATH`, потому что apt Rust на Ubuntu 24.04 слишком
  старый для текущего `rustler`;
- SRS удалён с сервера. Порты `1935`, `1985`, `8000` не должны слушаться;
- nginx `/[camera]/whep/` должен проксировать native WHEP в Sesame DVR
  `http://127.0.0.1:3000`, а не старый SRS API `127.0.0.1:1985`;
- публичная панель открывается через nginx `https://rbt.sesameware.com:8443/admin`,
  management token передавать только из secret-channel.

Для `rbt` использовать готовый скрипт:

```bash
scripts/deploy-rbt-unprotected.sh
```

Если пути отличаются:

```bash
RBT_HOST=openclaw@rbt.sesameware.com \
REMOTE_DIR=/opt/sesame-dvr \
REMOTE_CONFIG_PATH=/opt/sesame-dvr/config.json \
SERVICE=simple-media-server \
PORT=3000 \
BUILD_TMP_DIR=/var/dvr/tmp \
scripts/deploy-rbt-unprotected.sh
```

Скрипт уже:

- пишет `priv/server-version.json` локально;
- делает `rsync --delete` с exclude для `.git`, `_build`, `deps`,
  `config.json`, `license.json`, native target cache и snapshots;
- собирает release на сервере;
- ставит override `SESAME_DVR_LICENSE_REQUIRED=false`;
- перезапускает `simple-media-server`.

Если деплоится незакоммиченный checkout, `/api/system/version` будет показывать
`dirty=true`. Для clean version metadata сначала commit/push нужные изменения,
затем запускайте deploy из чистого рабочего дерева.

Перед первым deploy после изменения Rust NIF API удалите remote `.so`, чтобы
он пересобрался, а не был переиспользован:

```bash
ssh openclaw@rbt.sesameware.com \
  'rm -f /opt/sesame-dvr/priv/native/ffmpeg_ingest_nif.so \
         /opt/sesame-dvr/_build/prod/rel/simple_media_server/lib/simple_media_server-0.1.0/priv/native/ffmpeg_ingest_nif.so'
```

Обычный deploy:

```bash
BUILD_TMP_DIR=/var/dvr/tmp scripts/deploy-rbt-unprotected.sh
```

Smoke-check:

```bash
RBT_HOST=openclaw@rbt.sesameware.com \
SERVICE=simple-media-server \
MANAGEMENT_TOKEN=<management-token-from-secret-channel> \
scripts/rbt-smoke-check.sh
```

После deploy дополнительно проверить server-specific invariants:

```bash
ssh openclaw@rbt.sesameware.com '
  systemctl is-active simple-media-server
  systemctl is-active srs 2>/dev/null || true
  ss -ltnup | grep -E ":(1935|1985|8000)\b" || true
  sudo nginx -T 2>/dev/null | grep -nE "whep|1985|127\.0\.0\.1:3000" | sed -n "1,120p"
  find /opt/sesame-dvr/_build/prod/rel/simple_media_server \
    -path "*/priv/native/ffmpeg_ingest_nif.so" -type f -print -exec file {} \;
'
```

Ожидаемо: `simple-media-server` active, `srs` отсутствует или inactive,
старые SRS-порты не слушаются, WHEP proxy идёт в `127.0.0.1:3000`, native NIF
является Linux ELF для архитектуры сервера.

## Если remote install является git checkout

Такой путь подходит только если `/opt/sesame-dvr/.git` реально существует:

```bash
ssh <server> '
  cd /opt/sesame-dvr
  git fetch origin
  git switch elexir-webrtc
  git pull --ff-only origin elexir-webrtc
  scripts/write-version-info.sh

  export MIX_ENV=prod
  export TMPDIR=/var/dvr/tmp
  mix deps.get --only prod
  mix compile
  mix release --overwrite
  systemctl restart <service>
'
```

Не применять этот путь к `video-server.freedom1.ru`, пока там нет `.git`.

## Частые ошибки и как их не повторять

- Не проверил service name: на `video-server.freedom1.ru` сейчас
  `simple-dvr`/`simple-dvr-onvif`, на целевой новой схеме будут
  `sesame-dvr`/`sesame-dvr-onvif`, на `rbt` используется `simple-media-server`.
- Предположил, что remote `/opt/sesame-dvr` или `/opt/simple-dvr` это git
  checkout. На `video-server.freedom1.ru` это не так.
- Скопировал локальный `native/ffmpeg_ingest_nif/target/`: это гигабайты и
  долгий `rsync`; всегда исключать.
- Скопировал `config.json` или `license.json`: можно затереть production
  config/license. Всегда исключать.
- Сохранил владельца или `0700` права временного локального export-каталога на
  install dir: сервис упадёт с `status=200/CHDIR`. Для rsync на
  `video-server.freedom1.ru` использовать `--no-owner --no-group
  --chmod=Du=rwx,Dgo=rx` и после sync проверять `chown root:root
  "$REMOTE_DIR" && chmod 755 "$REMOTE_DIR"`.
- Использовал `/opt/elixir/bin` на сервере, где такого пути нет. Сначала
  `command -v mix` и `command -v elixir`.
- Не задал `TMPDIR=/var/dvr/tmp` на сервере с маленьким `/`: сборка может
  упереться в место.
- Не создал `/tmp` с правами `1777`: rustup/mktemp могут падать даже при
  отдельном `TMPDIR`, если утилита внутри ожидает стандартный `/tmp`.
- Собрал `ffmpeg_ingest_nif.so` после `mix release` или не проверил его наличие
  внутри release: все потоки с `ffmpeg_nif` уйдут в CLI fallback и поднимут
  память сервиса примерно на десятки MiB на поток.
- Не записал `priv/server-version.json` с правильным commit на rsync-сервере
  без `.git`: UI покажет старую/пустую версию.
- Не подставил management token в smoke-check: `/api/system/*` может вернуть
  `401`, хотя сервис исправен.
- Запустил protected service без актуального public key/license: сервис упадёт
  на startup license check.

## Минимальный финальный отчёт после deploy

Всегда фиксировать в ответе:

- server и unit;
- branch/commit, который собран;
- protected или unprotected;
- `systemctl is-active`;
- `/api/system/version` commit;
- какие smoke endpoints проверены;
- деплоились ли только backend/assets или менялись runtime config/license.
