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
  systemctl list-units --type=service --all --no-pager | grep -Ei "sesame|dvr|media" || true
  systemctl cat <service>
  for d in /opt/sesame-dvr; do
    cd "$d" 2>/dev/null && { echo "install_dir=$d"; test -d .git && echo git=yes || echo git=no; }
  done
  command -v elixir || true
  command -v mix || true
  command -v cargo || true
  df -h / /var/dvr /var/dvr/tmp /var/lib/sesame-dvr 2>/dev/null || true
'
```

3. Перед `rsync --delete` всегда понять, что нельзя удалять на remote:

- `config.json` production/staging config;
- `license.json` и private/public license material;
- `_build/`, `deps/` можно не копировать;
- локальные `native/sesame_dvr_native/target/` и `native/.../tmp/` нельзя
  копировать: это гигабайты локального build cache и частая причина долгого
  deploy;
- `priv/native/sesame_dvr_native.so` не копировать между архитектурами без
  проверки `file`, иначе можно получить несовместимый NIF.

## Матрица серверов

| Сервер | Назначение | SSH | Unit | Install dir | Config/state | License | Temp/build dirs | Инструменты |
|---|---|---|---|---|---|---|---|---|
| `video-server.freedom1.ru` | production/protected | `root@video-server.freedom1.ru`, пароль только из secret-channel | `sesame-dvr` + `sesame-dvr-onvif` | `/opt/sesame-dvr` | `/var/lib/sesame-dvr/config.json`, `/var/lib/sesame-dvr/sesame-dvr.env` | protected, `/var/lib/sesame-dvr/license.json` | `/var/dvr/tmp`; сборка только на нашем builder host/CI | runtime: `/usr/local/bin/elixir` -> `/var/dvr/tmp/sesame-dvr-elixir`; на сервер не копировать исходники и build cache |
| `rbt.sesameware.com` | internal staging/protected | `openclaw@rbt.sesameware.com` | `sesame-dvr` | `/opt/sesame-dvr` | `/var/lib/sesame-dvr/config.json`, `/var/lib/sesame-dvr/license.json` | protected | `/var/dvr/tmp`; сборка только на нашем builder host/CI | artifact-only deploy; исходники и build cache на сервер не копировать |

## `video-server.freedom1.ru`

Текущая специфика production на 2026-05-05:

- это разложенная копия без `.git` в `/opt/sesame-dvr`;
- `systemd` units: `sesame-dvr` и `sesame-dvr-onvif`;
- config/env/license сейчас лежат в `/var/lib/sesame-dvr`;
- ONVIF event JSONL должны лежать на большом data-разделе:
  `/var/dvr/onvif-events`. Старый путь
  `/var/lib/sesame-dvr/onvif-events` допустим только как временный symlink для
  уже установленного release;
- для раздельного ONVIF runtime используется второй unit `sesame-dvr-onvif` с
  тем же release. В основном unit задано `SESAME_DVR_ROLE=dvr` и
  `SESAME_DVR_ONVIF_RUNTIME_URL=http://127.0.0.1:3001`; в ONVIF unit
  задано `SESAME_DVR_ROLE=onvif` и `SESAME_DVR_ONVIF_PORT=3001`.
  Это даёт отдельный `beam.smp` для PullPoint collectors и позволяет
  рестартовать ONVIF без остановки потоков;
- protected license включена через env file:

```bash
SESAME_DVR_LICENSE_REQUIRED=true
SESAME_DVR_LICENSE_PATH=/var/lib/sesame-dvr/license.json
```

- env file: `/var/lib/sesame-dvr/sesame-dvr.env`;
- места в `/` мало, build/temp держать в `/var/dvr/tmp`;
- `/tmp` на этом сервере может отсутствовать, быть слишком маленьким или
  выглядеть как существующий каталог, но падать на записи с `No such file or
  directory`. Перед build/deploy проверять его наличие и права, но все
  временные файлы, включая Mix lock/user-check files, направлять в
  `/var/dvr/tmp`;
- release запускается через серверный `/usr/local/bin/elixir`; `/opt/elixir/bin`
  на этом сервере отсутствует. Symlink должен вести в
  `/var/dvr/tmp/sesame-dvr-elixir`. Если runtime directory переименовывается,
  проверить wrapper scripts внутри OTP: `erl`/`start` содержат absolute prefix и
  требуют замены старого пути перед рестартом services;
- `/var/dvr` и архивы должны принадлежать `sesame-dvr:sesame-dvr`. При
  первичном переезде со старого имени лучше переименовать системные user/group,
  сохранив UID/GID, а не делать рекурсивный `chown` по сотням гигабайт архива;
- admin/browser token не коммитить. Для локальных smoke-check берите token из
  env file на сервере и передавайте header `X-Management-Token`.
- protected update smoke не должен видеть CLI ingest. Preview/export `ffmpeg`,
  которые читают `/var/dvr/segments` и пишут в `/var/dvr/previews`, не считаются
  ingest-процессами.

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

Собирать artifact нужно на нашем builder host/CI под target architecture.
Для `video-server.freedom1.ru` использовать профиль packer
`--target-profile video-server`: BEAM release собирается как no-ERTS под
серверный OTP/ERTS 28.1/16.1, а Linux `x86-64` `sesame_dvr_native.so`
собирается отдельным Docker builder на Debian bullseye с FFmpeg ABI
`libavformat58`. Любой artifact, установленный клиенту, должен быть сохранён в
приватном репозитории ключей:

```text
SesameDVR-License-Keys/clients/<server>/artifacts/<installed-at>_<commit>_<kind>/
  sesame_dvr-...tar.gz
  artifact.json
  license.json
  manifest.json
  sha256.txt
  README.md
```

`artifact.json` является contract для installer: build id/channel/protected
flag, target OS/arch/OTP, обязательные files/checksums, source commit,
license metadata и SHA256 `sesame_dvr_native.so`. `manifest.json` остается audit
файлом и дополнительно получает install/smoke result.

Для `video-server.freedom1.ru` последняя установленная копия хранится здесь:

```text
clients/video-server.freedom1.ru/artifacts/
  2026-05-05T04-20-03Z_1364be627c31_protected_noerts_otp281_linux_amd64/
```

Contract/audit metadata дают rollback без повторной сборки и без попадания
исходников на сервер клиента.

### Установка artifact на video-server

Общий порядок:

```bash
SERVER=root@video-server.freedom1.ru
CLIENT=video-server.freedom1.ru
ART_DIR=../SesameDVR-License-Keys/clients/$CLIENT/artifacts/<artifact-dir>
ARTIFACT=$ART_DIR/sesame_dvr-...tar.gz
LICENSE=$ART_DIR/license.json
REMOTE_TMP=/var/dvr/tmp/sesame-dvr-artifact-$(date -u +%Y%m%dT%H%M%SZ)

ssh "$SERVER" "install -d -m 0755 '$REMOTE_TMP'"
scp "$ARTIFACT" "$LICENSE" "$ART_DIR/artifact.json" "$ART_DIR/manifest.json" "$ART_DIR/sha256.txt" "$SERVER:$REMOTE_TMP/"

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
  "$TEST_DIR/sesame_dvr/bin/sesame_dvr" eval '\''
    path = SesameDvr.License.license_path()
    lic = SesameDvr.License.verify_file(path)
    nif = SesameDvr.Native.FFmpegIngest.version()
    IO.inspect(%{license: lic, nif: nif, version: SesameDvr.Version.info()})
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

После успешного eval остановить текущие units, сделать backup release/state,
положить `license.json` в state dir, поставить release в versioned layout
`/opt/sesame-dvr/releases/<build-id>` и переключить `/opt/sesame-dvr/current`,
после чего стартовать `sesame-dvr`/`sesame-dvr-onvif`:

```bash
ssh "$SERVER" '
  set -euo pipefail
  TS=$(date -u +%Y%m%dT%H%M%SZ)
  BACKUP=/var/dvr/tmp/sesame-dvr-migration-$TS
  install -d -m 0755 "$BACKUP"
  cp -a /etc/systemd/system/sesame-dvr.service* "$BACKUP/" 2>/dev/null || true
  cp -a /etc/systemd/system/sesame-dvr-onvif.service* "$BACKUP/" 2>/dev/null || true
  cp -a /opt/sesame-dvr "$BACKUP/opt-sesame-dvr" 2>/dev/null || true
  cp -a /var/lib/sesame-dvr "$BACKUP/var-lib-sesame-dvr" 2>/dev/null || true

  systemctl stop sesame-dvr-onvif sesame-dvr 2>/dev/null || true

  getent group sesame-dvr >/dev/null || groupadd --system sesame-dvr
  id -u sesame-dvr >/dev/null 2>&1 || \
    useradd --system --gid sesame-dvr --home-dir /var/lib/sesame-dvr --shell /usr/sbin/nologin sesame-dvr

  RELEASE_ID=$(python3 - "$REMOTE_TMP"/manifest.json <<'"'"'PY'"'"' 2>/dev/null || date -u +%Y%m%dT%H%M%SZ
import json
import re
import sys
from pathlib import Path

doc = json.loads(Path(sys.argv[1]).read_text())
raw = doc.get("buildId") or doc.get("sourceCommit") or ""
release_id = re.sub(r"[^A-Za-z0-9_.-]", "-", raw).strip("-")
print(release_id if release_id not in {"", ".", ".."} else "")
PY
)
  if [ -z "$RELEASE_ID" ]; then
    RELEASE_ID=$(date -u +%Y%m%dT%H%M%SZ)
  fi
  install -d -o root -g root -m 0755 /opt/sesame-dvr/releases
  rm -rf "/opt/sesame-dvr/releases/$RELEASE_ID"
  install -d -o root -g root -m 0755 "/opt/sesame-dvr/releases/$RELEASE_ID"
  tar -xzf "$REMOTE_TMP"/*.tar.gz -C "/opt/sesame-dvr/releases/$RELEASE_ID" --strip-components=1
  ln -sfn "releases/$RELEASE_ID" /opt/sesame-dvr/current
  rm -rf /opt/sesame-dvr/bin
  ln -sfn current/bin /opt/sesame-dvr/bin

  install -d -o sesame-dvr -g sesame-dvr -m 0750 /var/lib/sesame-dvr
  install -m 0640 -o sesame-dvr -g sesame-dvr "$REMOTE_TMP/license.json" /var/lib/sesame-dvr/license.json
  chown -R sesame-dvr:sesame-dvr /var/lib/sesame-dvr
'
```

Создать `sesame-dvr.service` и `sesame-dvr-onvif.service` с `ExecStart` на
`/opt/sesame-dvr/current/bin/sesame_dvr`. После запуска smoke-check должен проверить
license, version, NIF, API и отсутствие ingest CLI fallback.

После успешного smoke-check обязательно убрать временные deploy-каталоги,
которые больше не нужны для rollback:

```bash
ssh "$SERVER" '
  rm -rf "$REMOTE_TMP" \
    /var/dvr/tmp/sesame-dvr-release-test-* \
    /var/dvr/tmp/sesame-dvr-artifact-*
'
```

Backup-каталог `sesame-dvr-migration-*` держать только если он реально нужен
для ближайшего rollback; на чистой первичной установке пустой backup тоже
удалять. Саму директорию `/var/dvr/tmp` не удалять: её использует runtime.

### Постоянный protected artifact builder

Для protected customer deploy использовать один repeatable packer, а не ручную
подгонку Docker-контейнеров.

Сборка public protected matrix выполняется на trusted builder host
`license.sesameware.com` без исходников на серверах клиентов. Для ускорения
обычных сборок на builder host заранее готовятся BEAM images с системными
build-пакетами (`file`, `binutils`, `git`, `make`, `gcc`, `libc6-dev`) и
прогретыми Hex/Rebar volumes:

Штатные `protected/devel ubuntu22-amd64`, `protected/devel ubuntu24-amd64` и
`protected/devel ubuntu26-amd64`
больше не собираются вручную после каждого push. На `license.sesameware.com`
включён
`sesame-dvr-auto-devel-build.timer`: он примерно раз в пять минут fast-forward'ит
checkout `SesameDVR`, проверяет public protected index и сам собирает devel
artifacts для самого свежего commit, если хотя бы одного из них ещё нет. Ручные
builder команды ниже использовать для `release`, полной matrix, forced rebuild,
customer-specific или debug-сборок.

```bash
scripts/prepare-isdn-protected-builder-images.sh \
  --remote root@license.sesameware.com \
  --remote-work-dir /opt/sesame-dvr-protected-build/builders \
  --profiles "ubuntu22-amd64 ubuntu24-amd64 ubuntu26-amd64 debian12-amd64 debian13-amd64" \
  --skip-pull
```

Если Dockerfile builder image поменялся или надо принудительно переложить apt
слой в image, добавить `--rebuild-beam-images`. Native builder images обычно не
пересобирать; `--rebuild-native-images` нужен только после изменения
`docker/builder/native-*`.

Default include-ERTS profiles используют prewarmed images:

```text
sesame-dvr-beam-builder:ubuntu22-otp25-elixir1184-amd64
sesame-dvr-beam-builder:ubuntu24-otp25-elixir1184-amd64
sesame-dvr-beam-builder:ubuntu26-otp27-elixir1184-amd64
sesame-dvr-beam-builder:debian12-otp25-elixir1184-amd64
sesame-dvr-beam-builder:debian13-otp25-elixir1184-amd64
```

Профиль для ручной dry-run проверки Ubuntu include-ERTS artifact. Это не
штатный способ получить новый `devel`: обычные `devel ubuntu22-amd64`,
`devel ubuntu24-amd64` и `devel ubuntu26-amd64` собирает auto-builder на
license server.

```bash
scripts/build-protected-artifact.sh \
  --client onvif.mlzone.ru \
  --license-json ../SimpleDVR-License-Keys/clients/onvif.mlzone.ru/license.json \
  --license-public-key ../SimpleDVR-License-Keys/public/production/sesame-dvr-license-public.pem \
  --fingerprint ../SimpleDVR-License-Keys/clients/onvif.mlzone.ru/fingerprint.txt \
  --target-profile ubuntu24-amd64 \
  --dry-run
```

Legacy no-ERTS profile `ubuntu24-otp25` остаётся отдельным ручным профилем:

```bash
docker build --platform linux/amd64 \
  -t sesame-dvr-builder:ubuntu24-otp25-elixir1184-amd64 \
  -f docker/builder/ubuntu24-otp25-elixir1184/Dockerfile .

scripts/build-protected-artifact.sh \
  --client onvif.mlzone.ru \
  --license-json ../SimpleDVR-License-Keys/clients/onvif.mlzone.ru/license.json \
  --license-public-key ../SimpleDVR-License-Keys/public/production/sesame-dvr-license-public.pem \
  --fingerprint ../SimpleDVR-License-Keys/clients/onvif.mlzone.ru/fingerprint.txt \
  --target-profile ubuntu24-otp25 \
  --channel bootstrap-customer-specific
```

Профиль для `video-server.freedom1.ru`:

```bash
scripts/build-protected-artifact.sh \
  --client video-server.freedom1.ru \
  --license-json ../SimpleDVR-License-Keys/clients/video-server.freedom1.ru/license.json \
  --license-public-key ../SimpleDVR-License-Keys/public/production/sesame-dvr-license-public.pem \
  --fingerprint ../SimpleDVR-License-Keys/clients/video-server.freedom1.ru/fingerprint.txt \
  --target-profile video-server \
  --channel bootstrap-customer-specific
```

Профиль `video-server` сам собирает свежий Linux `x86-64`
`sesame_dvr_native.so` в builder image
`sesame-dvr-native-builder:bullseye-ffmpeg58`. Smoke-policy
`install.smoke.allowFfmpegCli=true` больше не включается в official flow; для
разового support/debug build она требует
`SESAME_DVR_ALLOW_UNSAFE_ARTIFACT_POLICY=1` и не должна использоваться для
обычных protected/customer installs.

Скрипт собирает artifact из clean `git archive` выбранного commit, пишет
`priv/server-version.json` с commit/build/channel/protected/target/NIF/license
public key metadata, собирает или переиспользует готовый Linux `x86-64` NIF в
зависимости от target profile, собирает no-ERTS release в постоянном builder
image, проверяет boot paths/NIF/source leaks/macOS metadata и сохраняет
`tar.gz`, `artifact.json`, `license.json`, `fingerprint.txt`, `manifest.json`,
`sha256.txt` и `README.md` в:

```text
SesameDVR-License-Keys/clients/<client>/artifacts/<ts>_<commit>_<artifact-kind>/
```

Кэши Hex/Rebar/deps/_build живут в Docker volumes:

```text
sesame-dvr-builder-ubuntu22-amd64-mix
sesame-dvr-builder-ubuntu22-amd64-hex
sesame-dvr-builder-ubuntu22-amd64-deps
sesame-dvr-builder-ubuntu22-amd64-build
sesame-dvr-builder-ubuntu24-amd64-mix
sesame-dvr-builder-ubuntu24-amd64-hex
sesame-dvr-builder-ubuntu24-amd64-deps
sesame-dvr-builder-ubuntu24-amd64-build
sesame-dvr-builder-ubuntu26-amd64-mix
sesame-dvr-builder-ubuntu26-amd64-hex
sesame-dvr-builder-ubuntu26-amd64-deps
sesame-dvr-builder-ubuntu26-amd64-build
sesame-dvr-native-ubuntu26-ffmpeg7-amd64-cargo-home
sesame-dvr-native-ubuntu26-ffmpeg7-amd64-cargo-target
sesame-dvr-builder-debian12-amd64-mix
sesame-dvr-builder-debian12-amd64-hex
sesame-dvr-builder-debian12-amd64-deps
sesame-dvr-builder-debian12-amd64-build
sesame-dvr-builder-debian13-amd64-mix
sesame-dvr-builder-debian13-amd64-hex
sesame-dvr-builder-debian13-amd64-deps
sesame-dvr-builder-debian13-amd64-build
sesame-dvr-builder-otp281-mix
sesame-dvr-builder-otp281-hex
sesame-dvr-builder-otp281-deps
sesame-dvr-builder-otp281-build
sesame-dvr-native-bullseye-ffmpeg58-cargo-home
sesame-dvr-native-bullseye-ffmpeg58-cargo-target
```

Packer использует `mix local.hex`/`mix local.rebar` только когда соответствующий
Docker cache volume пустой. На повторных сборках он должен сразу переходить к
`mix deps.get --only prod`.

Native Rust/NIF build использует отдельные Docker volumes `*-cargo-home` и
`*-cargo-target`. Внутри `cargo-target` target-dir выбирается не по полному hash
`native/sesame_dvr_native`, а по dependency/toolchain cache key: `Cargo.toml`,
`Cargo.lock`, `build.rs`, Dockerfile native builder и
`scripts/build-sesame-dvr-native.sh`. Поэтому обычные изменения `.rs` в
`native/sesame_dvr_native/src/` должны переиспользовать уже собранные
dependency crates (`webrtc`, `ffmpeg-next`, `rustler` и т.п.) и пересобирать
главным образом сам `sesame_dvr_native`. Если поменялся dependency graph,
builder image/FFmpeg profile или native build script, создается новый target
cache slot. Не удалять `sesame-dvr-native-*-cargo-target`, если нужно ускорять
повторные native сборки.

Если native-код менялся, использовать profile/option `--build-nif`. Для
профилей с `--reuse-nif` packer сам остановится, если source commit из artifact,
откуда берется NIF, отличается от нового commit и в diff менялись `native/`,
`priv/native`, `lib/sesame_dvr/native`, `mix.exs` или `mix.lock`. Обойти это
можно только явным `--allow-stale-nif-reuse` после ручной проверки ABI.

### Установка protected artifact через installer script

Для доставки artifact directory и запуска server-side installer использовать
локальный wrapper. Он передаёт файлы через tar-over-ssh, не требует `rsync` или
SFTP и не собирает проект на сервере клиента:

```bash
scripts/deploy-protected-artifact.sh \
  --server "$SERVER" \
  --artifact-dir "$ART_DIR" \
  --preflight-only \
  --with-onvif-service

scripts/deploy-protected-artifact.sh \
  --server "$SERVER" \
  --artifact-dir "$ART_DIR" \
  --install \
  --with-onvif-service
```

Для single-service hosts вместо `--with-onvif-service` ничего добавлять не
нужно. Если management API защищен token'ом и token не лежит в
`/var/lib/sesame-dvr/sesame-dvr.env`, передать его через secret-channel и
`--management-token`.

Если `artifact.json` содержит `install.smoke.allowFfmpegCli=true`, official
installer игнорирует этот bypass без
`SESAME_DVR_ALLOW_UNSAFE_INSTALLER_FLAGS=1`. Для обычного deploy наличие CLI
ffmpeg ingest processes по-прежнему считается smoke failure.

Скрипт валидирует `artifact.json`, выполняет checksum verification, preflight
`license/NIF/version/source commit` eval во временной директории, backup
текущего release/license, staging в
`/opt/sesame-dvr/releases/<build-id>`, переключение
`/opt/sesame-dvr/current`, restart services, smoke-check, запись результата в
`manifest.json`/`/var/lib/sesame-dvr/installed-artifact-manifest.json`,
сохранение `/var/lib/sesame-dvr/installed-artifact-contract.json` и cleanup
`sesame-dvr-artifact-*`, `sesame-dvr-release-test-*`,
`sesame-dvr-install-backup-*`. Local wrapper дополнительно удаляет загруженный
remote artifact directory после успешного action; для отладки можно передать
`--keep-remote-artifact`. Для ручного rollback окна можно добавить
`--keep-backup`; иначе backup удаляется после успешного smoke.

После успешного smoke official installer также чистит старые
`/opt/sesame-dvr/releases/<build-id>`, чтобы install volume не заполнялся
старыми artifacts. Всегда сохраняются active release и rollback release.
Количество дополнительно сохраняемых newest releases задаётся
`SESAME_DVR_RELEASES_KEEP` или `--keep-releases` в installer/updater; default
`5`, `0` отключает pruning.

Если `license.json` для нового сервера ещё не выпущен, тот же script можно
запустить в bootstrap mode. Он использует доставленный release artifact только
как runtime helper, не требует исходников/Mix/Cargo, не проверяет license и
ничего не устанавливает:

```bash
scripts/deploy-protected-artifact.sh \
  --server "$SERVER" \
  --artifact-dir "$ART_DIR" \
  --fingerprint-only
```

Для `mix sesame_dvr.license sign` нужен raw fingerprint:

```bash
scripts/deploy-protected-artifact.sh \
  --server "$SERVER" \
  --artifact-dir "$ART_DIR" \
  --fingerprint-only
```

Если artifact уже доставлен на сервер, можно вызвать server-side primitive
напрямую: `/usr/local/sbin/install-protected-artifact.sh --preflight-only
--artifact-dir /var/dvr/tmp/<artifact-dir>`.

### Evaluation self-service bootstrap

Для публичной 60-day evaluation можно выдать activation key и одну команду.
Bootstrap installer сам считает host fingerprint, активирует signed
`license.json` через license server, выбирает artifact из public index по
OS/arch и вызывает
`install-protected-artifact.sh`:

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-trial-install.sh \
  | sudo bash -s -- --license-key SDVR-...
```

Для customer-specific registry используйте protected bootstrap с policy discovery:

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-protected-install.sh \
  | sudo bash -s -- \
      --license-key SDVR-CUSTOMER-... \
      --require-bootstrap-policy
```

После установки bootstrap кладёт update wrapper:

```bash
sudo /usr/local/sbin/sesame-dvr-update
sudo /usr/local/sbin/sesame-dvr-update --preflight-only
```

Wrapper выбирает matching artifact из того же public
`protected/index.json`, пропускает уже установленный `buildId`, если не передан
`--force`, и вызывает `install-protected-artifact.sh --repair`, сохраняя
`config.json`, `license.json`, `license-lease.json` и renewal state.
Если на сервере включён installer-managed nginx site
`/etc/nginx/sites-available/sesame-dvr.conf`, wrapper автоматически сохраняет
этот режим публикации при update и заново прогоняет nginx config через installer.
Это нужно, чтобы новые DVR locations вроде `/dvr/v/...` попадали в публичный
nginx-конфиг без ручного патча.

Публичные endpoints:

```text
https://license.sesameware.com/sesame-dvr-license/
https://license.sesameware.com/sesame-dvr-artifacts/
```

Protected artifacts публикуются в
`https://license.sesameware.com/sesame-dvr-artifacts/protected/index.json`.
Штатная матрица: Ubuntu 22.04/24.04/26.04, Debian 12/13, только `amd64`.
`arm64` не является поддерживаемой архитектурой для публичных protected
artifacts.
Artifacts собираются как include-ERTS release, поэтому bootstrap ставит только
системные runtime dependencies вроде `ffmpeg` и базовых утилит, без
`erlang-nox`.

Для обычного devel rollout вручную ничего запускать не надо: после push
дождаться `sesame-dvr-auto-devel-build.timer` на `license.sesameware.com` или,
если artifact нужен прямо сейчас, разово запустить тот же oneshot service:

```bash
ssh root@license.sesameware.com \
  systemctl start sesame-dvr-auto-devel-build.service
```

Проверка:

```bash
ssh root@license.sesameware.com \
  systemctl status sesame-dvr-auto-devel-build.timer --no-pager
ssh root@license.sesameware.com \
  journalctl -u sesame-dvr-auto-devel-build.service -n 100 --no-pager
```

Матрицу для release/full publish собрать и опубликовать можно так:

```bash
scripts/publish-protected-artifact-matrix.sh --client onvif.mlzone.ru --commit HEAD
```

Для ручного private builder запуска использовать job wrapper:

```bash
scripts/run-protected-artifact-builder-job.sh \
  --client onvif.mlzone.ru \
  --commit origin/elexir-webrtc
```

Wrapper запускать только от dedicated builder-пользователя, например
`sesame-license`. Локальный запуск от `root` запрещён, чтобы не создавать
root-owned `job.log`, `summary.json`, git objects и временные файлы в рабочем
checkout; remote builder/static account при этом может оставаться `root`.

Wrapper проверяет tracked clean state исходного checkout и private license
repo, берёт lock от параллельного запуска, пишет локальный
`_build/private-builder-jobs/<job-id>/job.log` и `summary.json`, затем вызывает
ISDN publisher. Подготовка builder images дополнительно пишет remote audit
lock `.../builders/builder-images.lock.json` с image id/repo digest/platform
для каждого profile. Если нужно пересобрать prewarmed BEAM images, передать
`--rebuild-beam-images`; если менялись native Dockerfiles, передать
`--rebuild-native-images`. После утверждения lock можно включить strict mode:

```bash
scripts/run-protected-artifact-builder-job.sh \
  --commit origin/elexir-webrtc \
  --require-digest-lock /opt/sesame-dvr-protected-build/builders/builder-images.lock.json
```

Для rehearsal без публикации:

```bash
scripts/run-protected-artifact-builder-job.sh \
  --commit origin/elexir-webrtc \
  --skip-publish \
  --keep-remote-stage
```

### Legacy workaround: ручная no-ERTS сборка

Этот путь больше не является штатным для `video-server.freedom1.ru`: вместо
него использовать `scripts/build-protected-artifact.sh --target-profile
video-server`. Ниже оставлены ограничения для расследования старых artifacts
или emergency debug.

Проверенные ограничения:

- `video-server.freedom1.ru` работает на Linux `x86_64` и OTP/ERTS 28.1
  (`erts-16.1`);
- сборку production artifacts выполнять на Linux `amd64` builder host;
- локальная сборка production artifacts на Apple Silicon не является
  поддерживаемым путём;
- `sesame_dvr_native.so` должен быть Linux `x86-64`. Не копировать macOS/arm64
  NIF. Если Rust/NIF код менялся, Linux `.so` собирается в локальном Docker
  builder и попадает в release/artifact до доставки на сервер клиента. На
  клиентском сервере NIF не собирать. Переиспользовать старый `.so` допустимо
  только когда ABI/NIF hotpath не менялись и это явно проверено diff'ом;
- перед заменой release обязательно проверить artifact в `/var/dvr/tmp` через
  `bin/sesame_dvr eval`: license, version и
  `SesameDvr.Native.FFmpegIngest.version()`.

Минимальный smoke перед переключением:

```bash
/var/dvr/tmp/<unpacked-release>/bin/sesame_dvr eval '
  path = SesameDvr.License.license_path()
  lic = SesameDvr.License.verify_file(path)
  nif = SesameDvr.Native.FFmpegIngest.version()
  IO.inspect(%{license: lic, nif: nif, version: SesameDvr.Version.info()})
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
  systemctl restart sesame-dvr sesame-dvr-onvif
  sleep 4
  systemctl is-active sesame-dvr sesame-dvr-onvif

  set -a
  . /var/lib/sesame-dvr/sesame-dvr.env 2>/dev/null || true
  set +a

  H=()
  MANAGEMENT_TOKEN="${SESAME_DVR_MANAGEMENT_TOKEN:-}"
  if [ -n "$MANAGEMENT_TOKEN" ]; then
    H=(-H "X-Management-Token: $MANAGEMENT_TOKEN")
  fi

  curl -fsS "${H[@]}" http://127.0.0.1:3000/api/system/version | jq .version
  curl -fsS "${H[@]}" "http://127.0.0.1:3000/api/system/history?range=1h" | jq "{range, samples:(.samples|length)}"
  curl -fsS "${H[@]}" "http://127.0.0.1:3000/api/system/segment_index_profile?iterations=5&no_playlists=1" | jq "{backend:.segmentIndexProfile.backend, summary:.segmentIndexProfile.summary}"
  curl -fsS "${H[@]}" "http://127.0.0.1:3000/api/onvif/devices?page=1&pageSize=1" | jq "{total,page,pageSize}"
  curl -fsS "${H[@]}" "http://127.0.0.1:3000/api/onvif/events/subscriptions" | jq "{total,running,desired}"

  find /opt/sesame-dvr/_build/prod/rel/sesame_dvr \
    -path "*/priv/native/sesame_dvr_native.so" -type f -print -exec file {} \;
  ps -eo comm=,args= | awk '"'"'$1=="ffmpeg" && $0 ~ /\/var\/dvr\/segments\// {n++} END {print "ingest ffmpeg CLI processes:", n+0}'"'"'
'
```

Для браузера использовать:

```text
https://video-server.freedom1.ru/admin?token=<management-token>
```

`<management-token>` брать из secret-channel или server env, в git не писать.

## `rbt.sesameware.com`

Текущее состояние стенда на 2026-05-04:

- ветка runtime: `elexir-webrtc`;
- service unit: `sesame-dvr`;
- install dir: `/opt/sesame-dvr`, это распакованный release artifact без
  `.git`, `mix.exs`, `lib/`, `native/`, `test/`, `docs/`, `deps/` и `_build/`;
- config, state и license лежат в `/var/lib/sesame-dvr`;
- protected license включена в unit:

```ini
Environment=SESAME_DVR_LICENSE_REQUIRED=true
Environment=SESAME_DVR_LICENSE_PATH=/var/lib/sesame-dvr/license.json
```

- release запускается no-ERTS wrapper'ом через серверный `/usr/bin/erl`.
  На RBT установлен Ubuntu Erlang
  `1:25.3.2.8+dfsg-1ubuntu4.6`: `erts-13.2.2.5`,
  `kernel-8.5.4.2`, `stdlib-4.3.1.3`. No-ERTS artifact должен быть собран с
  такими же boot paths, иначе старт падает с `load_failed` по core modules;
- `sesame_dvr_native.so` должен быть Linux `x86-64`, собранный против Ubuntu
  24.04 FFmpeg 6.x ABI. На сервере NIF не собирать;
- build temp и release tmp: `/var/dvr/tmp`;
- service user/group: `openclaw:openclaw`;
- старые runtime names удалены из active install: не должно быть
  `/opt/simple-dvr`, `/var/lib/simple-dvr`,
  `/etc/systemd/system/simple-media-server.service*` и
  `/etc/nginx/sites-enabled/simple-dvr.conf`;
- SRS удалён с сервера. Порты `1935`, `1985`, `8000` не должны слушаться;
- nginx `/[camera]/whep/` должен проксировать native WHEP в Sesame DVR
  `http://127.0.0.1:3000`, а не старый SRS API `127.0.0.1:1985`;
- публичная панель открывается через nginx `https://rbt.sesameware.com:8443/admin`,
  management token передавать только из secret-channel.

### Protected artifact build для RBT

Для обычного deploy RBT больше не использовать `scripts/deploy-rbt-unprotected.sh`:
он копирует исходники и собирает на сервере. Этот путь допустим только как
явно согласованный временный throwaway-deploy и теперь выключен по умолчанию;
для lab-запуска нужно явно выставить
`SESAME_DVR_ENABLE_UNPROTECTED_RBT_DEPLOY=1`.

Рабочая схема protected deploy:

1. В чистом checkout записать version metadata и убедиться, что public key
   совпадает с production key repo:

```bash
scripts/write-version-info.sh
cmp -s priv/license/sesame-dvr-license-public.pem \
  ../SimpleDVR-License-Keys/public/production/sesame-dvr-license-public.pem
```

2. Собрать Linux `x86-64` NIF за пределами RBT. Builder должен быть Ubuntu
   24.04 с `libavformat-dev`, `libavcodec-dev`, `libavutil-dev`,
   `libswscale-dev`, `libavfilter-dev`, `libavdevice-dev`, `libclang-dev` и
   актуальным Rust через rustup. Проверка результата:

```bash
file priv/native/sesame_dvr_native.so
# ожидаемо: ELF 64-bit LSB shared object, x86-64
```

3. Собрать no-ERTS release за пределами RBT на Linux `amd64` builder host, но с
   exact Ubuntu Erlang package versions RBT. На Apple Silicon production
   artifacts не собирать: QEMU может падать ошибкой вида
   `could not call Module.put_attribute/3 because the module MIME.Mixfile is already compiled`.
   Перед упаковкой проверить boot paths:

```bash
cat _build/prod/rel/sesame_dvr/releases/start_erl.data
strings _build/prod/rel/sesame_dvr/releases/0.1.0/start.boot |
  grep -E '\$ROOT/lib/(kernel|stdlib)-' | head -4
```

Ожидаемо для RBT:

```text
13.2.2.5 0.1.0
$ROOT/lib/kernel-8.5.4.2/ebin
$ROOT/lib/stdlib-4.3.1.3/ebin
```

4. Упаковать только release root, license, artifact contract и manifest в
   private key repo:

```bash
SesameDVR-License-Keys/clients/rbt.sesameware.com/artifacts/<ts>_<commit>_protected_noerts_ubuntu2404_otp25328_linux_amd64_nif/
  sesame-dvr-noerts-ubuntu2404-otp25328-linux-amd64-nif-protected-<commit>.tar.gz
  artifact.json
  license.json
  fingerprint.txt
  manifest.json
  sha256.txt
```

Artifact не должен содержать исходники:

```bash
tar -tzf "$ARTIFACT" |
  grep -E '(^sesame_dvr/(mix\.exs|native|test|docs|\.git)|\.rs$|Cargo\.toml)' &&
  echo "bad artifact"
```

5. Перед переключением на RBT выполнить install script preflight с
   license/NIF/version. Private key на RBT не копировать. Если fingerprint не
   совпал или license ещё не выпущен, снять новый через bootstrap mode:

```bash
/usr/local/sbin/install-protected-artifact.sh \
  --fingerprint-only \
  --fingerprint-format raw \
  --artifact-dir /var/dvr/tmp/<artifact-dir>
```

На RBT installer обычно запускается через `sudo`, а runtime работает как
`openclaw`. Эти два fingerprint могут отличаться: root читает DMI-поля в
`/sys/class/dmi/id/*`, а service user может их не читать. Поэтому для RBT
проверять и service-user fingerprint тоже:

```bash
sudo -n -u openclaw env SESAME_DVR_LICENSE_REQUIRED=false \
  /opt/sesame-dvr/current/bin/sesame_dvr eval \
  'IO.puts(SesameDvr.HostFingerprint.fingerprint())'
```

Если root/bootstrap fingerprint и service-user fingerprint отличаются, в
`license.json` включать оба значения повторным `--fingerprint`. Иначе preflight
может пройти под root, но новый release упадёт на startup license check под
`openclaw`, после чего installer откатит `/opt/sesame-dvr`.

Новый `license.json` подписывать только локально:

```bash
mix sesame_dvr.license sign \
  --fingerprint <rbt-root-or-bootstrap-fingerprint> \
  --fingerprint <rbt-openclaw-runtime-fingerprint> \
  --private-key ../SimpleDVR-License-Keys/private/production/sesame-dvr-license-private.pem \
  --server-name rbt.sesameware.com \
  --out ../SimpleDVR-License-Keys/clients/rbt.sesameware.com/license.json
```

### Установка artifact на RBT

При переключении:

- сделать backup в `/var/dvr/tmp/sesame-dvr-rbt-migration-<ts>`;
- остановить `simple-media-server`, но удалять старые unit/path только после
  успешного старта `sesame-dvr`;
- перенести config в `/var/lib/sesame-dvr/config.json`;
- перенести state из `/var/lib/simple-dvr` в `/var/lib/sesame-dvr`;
- положить license в `/var/lib/sesame-dvr/license.json`;
- поставить release в `/opt/sesame-dvr/releases/<build-id>` и переключить
  `/opt/sesame-dvr/current`;
- создать `/etc/systemd/system/sesame-dvr.service`;
- переименовать nginx site file `simple-dvr.conf` в `sesame-dvr.conf`,
  проверить `nginx -t` и reload;
- убедиться, что nginx worker может читать публичный media root:
  `sudo chmod 755 /var/dvr /var/dvr/segments`. Иначе playlist будет
  открываться, но `/dvr/.../*.fmp4` через HTTPS вернут `403`, а browser player
  покажет `The element has no supported sources`.

Минимальные service env для RBT:

```ini
Environment=PATH=/usr/local/bin:/usr/bin:/bin
Environment=PORT=3000
Environment=TMPDIR=/var/dvr/tmp
Environment=RELEASE_TMP=/var/dvr/tmp/sesame-dvr-release-tmp
Environment=SESAME_DVR_CONFIG_PATH=/var/lib/sesame-dvr/config.json
Environment=SESAME_DVR_STATE_DIR=/var/lib/sesame-dvr
Environment=SESAME_DVR_LICENSE_REQUIRED=true
Environment=SESAME_DVR_LICENSE_PATH=/var/lib/sesame-dvr/license.json
Environment=ERL_CRASH_DUMP=/var/lib/sesame-dvr/crash/erl_crash.dump
Environment=ERL_CRASH_DUMP_SECONDS=30
Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"
Environment=RUST_BACKTRACE=full
EnvironmentFile=-/var/lib/sesame-dvr/sesame-dvr.env
ExecStart=/opt/sesame-dvr/current/bin/sesame_dvr start
ExecStop=/opt/sesame-dvr/current/bin/sesame_dvr stop
LimitCORE=infinity
```

RBT-specific remote-management settings и site-specific tuning держать в
`/var/lib/sesame-dvr/sesame-dvr.env`, а не в unit-файле, чтобы protected
installer/update мог безопасно переписывать managed systemd unit:

```bash
SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=true
SESAME_DVR_MANAGEMENT_TOKEN=<secret-channel>
SESAME_DVR_SEGMENT_INDEX_RECONCILE_CHECK_MS=60000
SESAME_DVR_STREAM_BULK_CONCURRENCY=20
SESAME_DVR_CATALOG_REBUILD_CONCURRENCY=18
SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS=600000
SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS=1200000
SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH=128
```

`SESAME_DVR_STREAM_BULK_CONCURRENCY` ограничивает параллельность массового
runtime start/stop/enable/disable через API/UI. Default в runtime тоже `20`;
задавать её в env нужно только если конкретный сервер надо ускорить/замедлить
без пересборки. Bulk enable/disable пишут persistent config один раз на пачку,
а затем перезапускают затронутые runtime с этим лимитом параллельности. Delete
остаётся последовательным.

`SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS` и
`SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS` управляют тем, как часто
`ArchiveIndexQueue`/`ArchiveCatalogQueue` coalesce-ят накопленные HourIndex
summary updates и передают их в materializer pipeline
`HourIndex -> CameraIndex -> VolumeIndex`. Primary `*.hidx` hour indexes
пишутся отдельно при регистрации сегмента; catalog flush управляет не
durability сегмента, а задержкой обновления производных индексов. При
постоянном ingest force flush ограничивает максимальную задержку handoff.
`SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH` ограничивает размер одного
batch регистрации сегментов.

`SESAME_DVR_CATALOG_REBUILD_CONCURRENCY` ограничивает параллельность фоновой
операции `Пересобрать каталог` по камерам. Если переменная не задана, сервер
берёт консервативный auto default: `1` на инстансах до двух scheduler'ов, дальше
примерно четверть scheduler'ов, но не больше `32`. На больших серверах значение
можно поднять вручную, например до `35`, если storage выдерживает параллельное
чтение старых fMP4.

`ffmpeg_nif` по умолчанию пишет self-initializing `.fmp4` сразу в archive через
native direct writer. Это важно для больших инсталляций: старый HLS-fragment
bridge и BEAM `.fmp4` committer fallback через `/var/dvr/tmp/ingest` больше не
являются runtime path, потому что они могут накопить сотни гигабайт
staging-файлов, если committer не успевает.

ONVIF event JSONL по умолчанию хранится в `dvrRoot/onvif-events`, то есть на
RBT в `/var/dvr/onvif-events`. `SESAME_DVR_ONVIF_EVENTS_DIR` обычно не нужен;
если его задавать явно, он должен указывать на большой data-раздел, а не на
`/var/lib/sesame-dvr` на маленьком `/`.

Эта папка не является частью archive volume indexes: `HourIndex`, `CameraIndex`
и `VolumeIndex` индексируют только `segments/<camera>/...`. Для backup/restore
events надо копировать отдельно от segment volumes. Потеря archive volume не
должна удалять event JSONL; обратная ситуация тоже допустима: timeline может
показывать event markers за интервалы, где видео временно offline или уже
очищено retention.

`SESAME_DVR_MANAGEMENT_TOKEN` на RBT держать как bootstrap/fallback secret.
Если оператор сгенерировал новый token в Settings, runtime записывает в
`/var/lib/sesame-dvr/config.json` только `managementTokenHash`; этот hash
становится effective source и старый environment-token больше не проходит
management auth. Новый token показывается в UI один раз. При потере rotated
token удалить `managementTokenHash` из config вне приложения и перезапустить
`sesame-dvr`, чтобы вернуться к environment-token.

Smoke-check:

```bash
RBT_HOST=openclaw@rbt.sesameware.com \
SERVICE=sesame-dvr \
CONFIG_PATH=/var/lib/sesame-dvr/config.json \
TMP_DIR=/var/dvr/tmp \
PUBLIC_BASE_URL=https://rbt.sesameware.com:8443 \
MANAGEMENT_TOKEN=<management-token-from-secret-channel> \
scripts/rbt-smoke-check.sh
```

`scripts/rbt-smoke-check.sh` проверяет и внутренний Elixir endpoint
`127.0.0.1:3000`, и публичный nginx media path: live playlist и первый
archive segment URL (`.mp4`/`.m4s` alias или прямой `.fmp4`). В выводе по
каждой камере должно быть `public_media=ok`; это ловит ошибку, когда nginx
alias отсутствует или права на `/var/dvr/segments` дают внешний `403`.

Для live SegmentIndex A/B evidence после deploy рекомендуемый путь - собрать
единый evidence bundle:

```bash
SESAME_DVR_BASE_URL=https://rbt.sesameware.com:8443 \
SESAME_DVR_MANAGEMENT_TOKEN=<management-token> \
scripts/segment-index-production-evidence.sh \
  --baseline /tmp/rbt-segment-index-live-ab-before.json \
  --out-dir /tmp/rbt-segment-index-evidence-after \
  --soak-duration-seconds 86400 \
  --soak-interval-seconds 300
```

В `out-dir` будут `manifest.json`, `live-sample.json`, optional
`live-soak/summary.json`, optional `anchor-overhead.json` и
`live-acceptance.json`, если передан `--baseline`. Если одновременно задан
`--baseline` и `--soak-duration-seconds`, bundle дополнительно пишет
`live-soak-acceptance.json` по soak summary, а не только по single sample.
Этот soak acceptance требует, чтобы `observedDurationSeconds` был не меньше
заданного `--soak-duration-seconds`, `completedRequestedWindow` был `true`,
sample count был не меньше ожидаемого `ceil(duration/interval)`, а
`versionValues` содержал ровно один build/version value без rollback/drift.
Live API запросы внутри bundle имеют bounded curl timeout
(`--curl-connect-timeout`, `--curl-max-time`), чтобы 24h soak не зависал
бесконечно на одном сетевом запросе и корректно писал failed sample/summary.
Anchor overhead по умолчанию пропущен, потому что его надо снимать на
production-like CPU, который сертифицируется; для такого host-а с toolchain
запускать с `--with-anchor-overhead`. Этот режим также требует
`withinNoise.ok == true` и возвращает ненулевой exit code, если guarded
boundary виден поверх noise.

Низкоуровневый live sample можно собрать отдельно:

```bash
SESAME_DVR_BASE_URL=https://rbt.sesameware.com:8443 \
SESAME_DVR_MANAGEMENT_TOKEN=<management-token> \
scripts/segment-index-live-ab-sample.sh \
  --iterations 40 \
  --range-seconds 3600 \
  --beam-duration-ms 5000 \
  --out /tmp/rbt-segment-index-live-ab.json
```

В отчёте смотреть `segmentIndexProfile.summary.nativeResourceMissing`,
`segmentIndexProfile.summary.operationTotals.entries_in_range.p99Us`,
`segmentIndexProfile.summary.operationTotals.archive_playlist`,
`beamProfile.byComponentModule` и `system.memory`.

Для формальной A/B acceptance проверки baseline/candidate reports:

```bash
scripts/segment-index-live-ab-acceptance.py \
  --baseline /tmp/rbt-segment-index-live-ab-before.json \
  --candidate /tmp/rbt-segment-index-live-ab-after.json \
  --out /tmp/rbt-segment-index-live-ab-acceptance.json
```

По умолчанию checker требует:

- `nativeResourceMissing == 0`;
- no failures / no operation errors;
- candidate `entries_in_range.p99Us` не хуже baseline;
- SegmentIndex reductions меньше baseline минимум на 50%.

Для production-like проверки anchor overhead на том же классе CPU:

```bash
scripts/segment-index-anchor-overhead.sh \
  --entries 10000 \
  --iterations 200 \
  --require-within-noise \
  --json-out /tmp/rbt-segment-index-anchor-overhead.json
```

В отчёте `withinNoise.ok` должен быть `true`. С `--require-within-noise` скрипт
возвращает exit code `2`, если guarded anchor boundary виден поверх core/core
шума этого host-а.

Для длительного production-like soak на RBT можно запускать тот же live
endpoint циклом отдельно, чтобы получить отдельные samples и summary:

```bash
SESAME_DVR_BASE_URL=https://rbt.sesameware.com:8443 \
SESAME_DVR_MANAGEMENT_TOKEN=<management-token> \
scripts/segment-index-live-soak.sh \
  --duration-seconds 86400 \
  --interval-seconds 300 \
  --iterations 20 \
  --range-seconds 3600 \
  --beam-duration-ms 5000 \
  --out-dir /tmp/rbt-segment-index-live-soak
```

`summary.json` должен иметь `failures: 0`, `nativeResourceMissingMax: 0`,
`observedDurationSeconds >= 86400`, `completedRequestedWindow: true`, примерно
`samples >= 288` при interval `300` и один стабильный `versionValues` entry.
Любой ненулевой exit code считать blocker для закрытия SegmentIndex
production soak.

Перед закрытием чекбоксов по уже собранному bundle можно прогнать offline
verifier:

```bash
scripts/segment-index-production-evidence-verify.py \
  --bundle /tmp/rbt-segment-index-evidence-after \
  --require-soak \
  --min-duration-seconds 86400 \
  --min-samples 288 \
  --require-single-version \
  --require-anchor-overhead \
  --out /tmp/rbt-segment-index-evidence-after/verify.json
```

`verify.json` должен иметь `status: "ok"`. Ненулевой exit code означает, что
bundle неполный или один из acceptance reports/anchor/soak checks не проходит.

После deploy дополнительно проверить server-specific invariants:

```bash
ssh openclaw@rbt.sesameware.com '
  systemctl is-active sesame-dvr
  test ! -e /opt/simple-dvr
  test ! -e /var/lib/simple-dvr
  test ! -e /etc/systemd/system/simple-media-server.service
  test ! -e /etc/nginx/sites-enabled/simple-dvr.conf
  ss -ltnup | grep -E ":(1935|1985|8000)\b" || true
  sudo nginx -T 2>/dev/null | grep -nE "whep|1985|127\.0\.0\.1:3000" | sed -n "1,120p"
  test "$(stat -c "%a" /var/dvr)" = 755
  test "$(stat -c "%a" /var/dvr/segments)" = 755
  find /opt/sesame-dvr \
    -path "*/priv/native/sesame_dvr_native.so" -type f -print -exec file {} \;
'
```

Ожидаемо: `sesame-dvr` active, старые `simple-*` active paths отсутствуют,
старые SRS-порты не слушаются, WHEP proxy идёт в `127.0.0.1:3000`, native NIF
является Linux `x86-64` ELF, `/var/dvr/segments` доступен nginx на traverse/read.

Отдельно проверить внешний media path через публичный nginx:

```bash
base=https://rbt.sesameware.com:8443
media=$(mktemp)
curl -k -fsS "$base/cam1/live.m3u8?media=1" -o "$media"
init_url=$(sed -n 's/^#EXT-X-MAP:URI="\([^"]*\)"/\1/p' "$media" | head -n 1)
seg_url=$(grep -E '^/dvr/.+\.(mp4|m4s|fmp4)$' "$media" | head -n 1)
curl -k -fsSI "$base$init_url"
curl -k -fsSI "$base$seg_url"
rm -f "$media"
```

Оба запроса должны вернуть `200`, а не `403`.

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

Не применять этот путь к `video-server.freedom1.ru` и `rbt.sesameware.com`,
пока там нет `.git`; для protected installs предпочтителен artifact-only deploy.

## Частые ошибки и как их не повторять

- Не проверил service name: на `video-server.freedom1.ru` используются
  `sesame-dvr`/`sesame-dvr-onvif`, на `rbt` используется `sesame-dvr`.
- Предположил, что remote `/opt/sesame-dvr` это git checkout. На
  `video-server.freedom1.ru` это не так.
- Скопировал локальный `native/sesame_dvr_native/target/`: это гигабайты и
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
- Собрал `sesame_dvr_native.so` после `mix release` или не проверил его наличие
  внутри release: protected runtime с `ffmpeg_nif` fail-closed на старте
  потоков, а dev/unprotected runtime может уйти в CLI `ffmpeg` и резко поднять
  расход памяти.
- Не записал `priv/server-version.json` с правильным commit на rsync-сервере
  без `.git`: UI покажет старую/пустую версию.
- Не подставил management token в smoke-check: `/api/system/*` может вернуть
  `401`, хотя сервис исправен.
- Запустил protected service без актуального public key/license: сервис упадёт
  на startup license check.
- Переписал `sesame-dvr-onvif.service` без
  `RELEASE_NODE=sesame_dvr_onvif`: второй BEAM-процесс будет падать с
  `the name sesame_dvr@... seems to be in use`.
- Потерял `LimitNOFILE=65535` в systemd unit: при массовом старте потоков
  появятся `:emfile` и `Too many open files`.
- После failed install/rollback сервис падает с `status=203/EXEC` на
  `/opt/sesame-dvr/current/bin/sesame_dvr`: unit остался от versioned layout,
  а install dir откатился в legacy layout. Восстановить systemd unit backup или
  создать корректный `current` только как временную аварийную меру.
- Оставил на сервере временные deploy-каталоги после успешного smoke-check:
  `sesame-dvr-artifact-*`, `sesame-dvr-release-test-*`, пустые
  `sesame-dvr-install-backup-*`/`sesame-dvr-migration-*`. После установки или
  обновления чистить их, оставляя только сам runtime temp root `/var/dvr/tmp`.

## Минимальный финальный отчёт после deploy

Всегда фиксировать в ответе:

- server и unit;
- branch/commit, который собран;
- protected или unprotected;
- `systemctl is-active`;
- `/api/system/version` commit;
- какие smoke endpoints проверены;
- что временные deploy/test каталоги очищены или какой backup сознательно
  оставлен для rollback;
- деплоились ли только backend/assets или менялись runtime config/license.
