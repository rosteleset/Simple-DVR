# Deploy runbook SimpleDVR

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
  systemctl list-units --type=service --all --no-pager | grep -Ei "simple|dvr|media" || true
  systemctl cat <service>
  cd /opt/simple-dvr 2>/dev/null && { test -d .git && echo git=yes || echo git=no; }
  command -v elixir || true
  command -v mix || true
  command -v cargo || true
  df -h / /var/dvr /var/dvr/tmp /var/lib/simple-dvr 2>/dev/null || true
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
| `video-server.freedom1.ru` | production/protected | `root@video-server.freedom1.ru`, пароль только из secret-channel | `simple-dvr` | `/opt/simple-dvr` | `/var/lib/simple-dvr/config.json`, `/var/lib/simple-dvr/simple-dvr.env` | protected, `/var/lib/simple-dvr/license.json` | `/var/dvr/tmp`, Cargo target `/var/dvr/tmp/ffmpeg_ingest_nif-target` | `/usr/local/bin/mix`, `/usr/local/bin/elixir`, `/usr/bin/cargo`, `/usr/bin/rustc`; не использовать `/opt/elixir/bin` |
| `rbt.sesameware.com` | internal staging/unprotected | `openclaw@rbt.sesameware.com` | `simple-media-server` по умолчанию | `/opt/simple-dvr` | `/opt/simple-dvr/config.json` по умолчанию | unprotected override | `/var/dvr/tmp` | через `scripts/deploy-rbt-unprotected.sh` |

## `video-server.freedom1.ru`

Текущая специфика:

- это разложенная копия без `.git` в `/opt/simple-dvr`;
- `systemd` unit: `simple-dvr`;
- protected license включена через drop-in:

```ini
Environment=SIMPLE_DVR_LICENSE_REQUIRED=true
Environment=SIMPLE_DVR_LICENSE_PATH=/var/lib/simple-dvr/license.json
```

- env file: `/var/lib/simple-dvr/simple-dvr.env`;
- места в `/` мало, build/temp держать в `/var/dvr/tmp`;
- `mix` и `elixir` доступны как `/usr/local/bin/mix` и
  `/usr/local/bin/elixir`; `/opt/elixir/bin` на этом сервере отсутствует;
- Rust/Cargo: `/usr/bin/rustc` и `/usr/bin/cargo`;
- admin/browser token не коммитить. Для локальных smoke-check берите token из
  env file на сервере и передавайте header `X-Management-Token`.

### Deploy через rsync

Сначала локально убедиться, что нужный commit уже закоммичен и запушен.
На `video-server` нет `.git`, поэтому version file надо формировать с
локальными git metadata.

```bash
SERVER=root@video-server.freedom1.ru
REMOTE_DIR=/opt/simple-dvr

rsync -az --delete \
  --exclude '.git/' \
  --exclude '_build/' \
  --exclude 'deps/' \
  --exclude 'config.json' \
  --exclude 'license.json' \
  --exclude '.elixir_ls/' \
  --exclude 'native/ffmpeg_ingest_nif/target/' \
  --exclude 'native/ffmpeg_ingest_nif/tmp/' \
  --exclude 'priv/native/ffmpeg_ingest_nif.so' \
  --exclude 'erl_crash.dump' \
  --exclude '.DS_Store' \
  ./ "$SERVER:$REMOTE_DIR/"
```

Версионный файл:

```bash
commit_sha="$(git rev-parse HEAD)"
commit_short="$(git rev-parse --short=12 HEAD)"
commit_date="$(git show -s --format=%cI HEAD)"
branch="$(git branch --show-current)"
generated_at="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

ssh "$SERVER" "
  cd '$REMOTE_DIR' &&
  SIMPLE_DVR_VERSION_COMMIT_SHA='$commit_sha' \
  SIMPLE_DVR_VERSION_COMMIT='$commit_short' \
  SIMPLE_DVR_VERSION_COMMIT_DATE='$commit_date' \
  SIMPLE_DVR_VERSION_BRANCH='$branch' \
  SIMPLE_DVR_VERSION_GENERATED_AT='$generated_at' \
  scripts/write-version-info.sh
"
```

Сборка на сервере:

```bash
ssh "$SERVER" '
  cd /opt/simple-dvr
  export MIX_ENV=prod
  export TMPDIR=/var/dvr/tmp
  export RELEASE_TMP=/var/lib/simple-dvr/tmp
  export CARGO_HOME=/var/dvr/tmp/cargo
  export RUSTUP_HOME=/var/dvr/tmp/rustup
  export CARGO_TARGET_DIR=/var/dvr/tmp/ffmpeg_ingest_nif-target

  mkdir -p "$TMPDIR" "$RELEASE_TMP" "$CARGO_HOME" "$RUSTUP_HOME" "$CARGO_TARGET_DIR"
  mix deps.get --only prod
  mix compile
  mix release --overwrite
'
```

Restart и smoke-check:

```bash
ssh "$SERVER" '
  systemctl restart simple-dvr
  sleep 4
  systemctl is-active simple-dvr

  set -a
  . /var/lib/simple-dvr/simple-dvr.env 2>/dev/null || true
  set +a

  H=()
  if [ -n "${SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN:-}" ]; then
    H=(-H "X-Management-Token: ${SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN}")
  fi

  curl -fsS "${H[@]}" http://127.0.0.1:3000/api/system/version | jq .version
  curl -fsS "${H[@]}" "http://127.0.0.1:3000/api/system/history?range=1h" | jq "{range, samples:(.samples|length)}"
  curl -fsS "${H[@]}" "http://127.0.0.1:3000/api/onvif/devices?page=1&pageSize=1" | jq "{total,page,pageSize}"
'
```

Для браузера использовать:

```text
https://video-server.freedom1.ru/admin?token=<management-token>
```

`<management-token>` брать из secret-channel или server env, в git не писать.

## `rbt.sesameware.com`

Для `rbt` использовать готовый скрипт:

```bash
scripts/deploy-rbt-unprotected.sh
```

Если пути отличаются:

```bash
RBT_HOST=openclaw@rbt.sesameware.com \
REMOTE_DIR=/opt/simple-dvr \
REMOTE_CONFIG_PATH=/opt/simple-dvr/config.json \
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
- ставит override `SIMPLE_DVR_LICENSE_REQUIRED=false`;
- перезапускает `simple-media-server`.

Smoke-check:

```bash
RBT_HOST=openclaw@rbt.sesameware.com \
SERVICE=simple-media-server \
scripts/rbt-smoke-check.sh
```

## Если remote install является git checkout

Такой путь подходит только если `/opt/simple-dvr/.git` реально существует:

```bash
ssh <server> '
  cd /opt/simple-dvr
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

- Не проверил service name: `simple-dvr` и `simple-media-server` разные units.
- Предположил, что remote `/opt/simple-dvr` это git checkout. На
  `video-server.freedom1.ru` это не так.
- Скопировал локальный `native/ffmpeg_ingest_nif/target/`: это гигабайты и
  долгий `rsync`; всегда исключать.
- Скопировал `config.json` или `license.json`: можно затереть production
  config/license. Всегда исключать.
- Использовал `/opt/elixir/bin` на сервере, где такого пути нет. Сначала
  `command -v mix` и `command -v elixir`.
- Не задал `TMPDIR=/var/dvr/tmp` на сервере с маленьким `/`: сборка может
  упереться в место.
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
