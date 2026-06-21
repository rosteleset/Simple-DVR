# SesameDVR protected install

Документ описывает текущий protected production flow без исходников на сервере
клиента. Сервер клиента получает только protected release artifact, signed
`license.json`, online `license-lease.json`, systemd units и support helpers.

## One-line customer install

Оператор на сервере клиента запускает одну команду с выданным activation key:

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-protected-install.sh \
  | sudo bash -s -- --license-key '<customer-activation-key>' --server-name "$(hostname -f)"
```

Для типового клиента можно добавить профиль установки:

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-protected-install.sh \
  | sudo bash -s -- --license-key '<customer-activation-key>' --install-profile rbt
```

По умолчанию bootstrap берёт публичный `protected/index.json`, требует
`artifact.channel=protected` и активирует ключ через `/v1/activate`.

Для публичного evaluation-offer можно использовать evaluation wrapper. Он
использует тот же protected artifact index и те же правила активации, но задаёт
evaluation defaults для artifact channel/license activation, если policy
discovery не включён. URL wrapper'а исторически содержит `trial`, но отдельный
`trial` artifact registry больше не используется: установка выбирает
`protected/release` artifact из `protected/index.json`.

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-trial-install.sh \
  | sudo bash -s -- --license-key '<activation-key>' --server-name "$(hostname -f)" --locale ru
```

`--locale <code>` задаёт начальный язык web-интерфейса в `config.json`
(`interfaceLanguage`). Для русской trial-страницы передавайте `--locale ru`,
для английской - `--locale en`. Если параметр не передан, используется default
Sesame DVR. Поддерживаются: `ru`, `en`, `de`, `fr`, `es`, `it`, `pt`, `bg`,
`pl`, `zh`, `ja`, `ko`, `ar`, `hy`.

Если установщик должен сразу опубликовать сервис наружу, добавьте
`--publish-service`. В этом режиме bootstrap ставит `nginx`, direct runtime
остаётся за `127.0.0.1:3000`, а публичный HTTP endpoint обслуживает nginx:
legacy `/dvr/` отдаётся alias'ом из default volume `/var/dvr/segments/`,
MultiVolume segments отдаются через `/dvr/v/<volume_id>/...`, остальные пути
проксируются в Sesame DVR с `X-Forwarded-For` и `X-Real-IP`.
Установщик также включает remote management, генерирует
`SESAME_DVR_MANAGEMENT_TOKEN` и печатает ссылку `/admin?token=...` для первого
входа. Если сервер находится за cloud firewall/NAT, входящий TCP-порт nginx
нужно открыть там отдельно.

На чистом Debian/Ubuntu с пакетным default site установщик берёт nginx default
server на себя. Если nginx уже содержит пользовательские enabled-конфиги,
установщик не ставит catch-all vhost и не перезаписывает чужие site-файлы:
передайте явный `--publish-server-name <domain>` или настройте nginx вручную.
Файл `/etc/nginx/sites-available/sesame-dvr.conf` перезаписывается только если
он был создан Sesame DVR installer'ом.

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-trial-install.sh \
  | sudo bash -s -- --license-key '<activation-key>' --publish-service
```

Для автоматической настройки HTTPS через Let's Encrypt добавьте
`--publish-acme`, DNS-имя и email. DNS A/AAAA запись уже должна указывать на
сервер, а входящие TCP `80` и `443` должны быть открыты на firewall/NAT. ACME
работает только с реальным доменом, не с `_`, `localhost` или IP-адресом.
При повторном запуске на сервере с уже выпущенным certbot-сертификатом email
можно не передавать: installer переиспользует существующие файлы
`/etc/letsencrypt/live/<domain>/fullchain.pem` и `privkey.pem`.

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-trial-install.sh \
  | sudo bash -s -- \
      --license-key '<activation-key>' \
      --locale ru \
      --publish-service \
      --publish-server-name dvr.example.com \
      --publish-acme \
      --acme-email admin@example.com
```

Для customer-specific ключа и отдельного artifact registry используйте
policy discovery:

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-protected-install.sh \
  | sudo bash -s -- \
      --license-key '<customer-activation-key>' \
      --require-bootstrap-policy \
      --server-name "$(hostname -f)"
```

В этом режиме bootstrap сначала вызывает `/v1/bootstrap/policy`, получает
artifact index, expected channel и license activation из policy на license
server, а затем активирует лицензию. Для операторского теста можно явно
передать `--artifact-index-url`, `--artifact-channel` и
`--license-activation`.

Поддержанные профили: `standard`/`protected`, `rbt`/`rosintek`,
`video-server`, `onvif`.

Bootstrap installer:

- определяет OS/arch;
- ставит runtime dependencies для Debian/Ubuntu;
- скачивает matching protected artifact из public protected index;
- собирает host fingerprint через protected release eval, без Mix/Cargo;
- активирует license key на license server;
- сохраняет `/var/lib/sesame-dvr/license.json`;
- сохраняет online lease в `/var/lib/sesame-dvr/license-lease.json`, если
  license server его выдал;
- настраивает runtime lease renewal через primary
  `license.sesameware.com` и reserve `license-2.sesameware.com`;
- если artifact/license response требует per-instance anchor, запрашивает
  `/v1/anchor/build`, скачивает `license_anchor.so`, проверяет SHA256 и
  сохраняет anchor metadata;
- ставит release в `/opt/sesame-dvr/releases/<build-id>` и переключает
  `/opt/sesame-dvr/current`;
- после успешного smoke удаляет старые
  `/opt/sesame-dvr/releases/<build-id>`, оставляя текущий release, rollback
  release и последние `SESAME_DVR_RELEASES_KEEP` версий; default `5`;
- создает/обновляет systemd units;
- устанавливает helpers:
  `/usr/local/sbin/sesame-dvr-update`,
  `/usr/local/sbin/sesame-dvr-repair`,
  `/usr/local/sbin/sesame-dvr-license`,
  `/usr/local/sbin/sesame-dvr-support-diagnostics`,
  `/usr/local/sbin/sesame-dvr-storage`,
  `/usr/local/sbin/sesame-dvr-offline-install`.

Публичный artifact index:

```text
https://license.sesameware.com/sesame-dvr-artifacts/protected/index.json
```

Evaluation wrapper `bootstrap-trial-install.sh` тоже использует этот index.
Каталог `/sesame-dvr-artifacts/trial/` не требуется для текущей one-line
установки.

По умолчанию bootstrap/updater берут backward-compatible `tar.gz` package из
`latest`. Для проверки нового compressed package можно явно выбрать `tar.zst`:

```bash
sudo sesame-dvr-update --artifact-package-format tar.zst --preflight-only
```

Versioned registry также публикует `.deb` packages. Это package format для
операторских/CI сценариев, где license уже доставляется отдельно; one-line
one-line install по-прежнему должен идти через bootstrap installer.
В `protected/index.json` у каждого package есть `packageUrl`, `checksumUrl`,
`sha256` и `bytes`; старые поля `artifactJsonUrl`/`artifactSha256` сохранены
для совместимости bootstrap/updater flow.

Если artifact matrix опубликована с release-signing key, рядом с package
публикуются detached signature `<package>.sig` и `release-signing-public.pem`.
Bootstrap/updater скачивают их вместе с package, а `install-protected-artifact`
проверяет подпись до распаковки. Для ручной строгой проверки используйте:

```bash
sudo bash install-protected-artifact.sh \
  --artifact-dir /path/to/artifact-dir \
  --require-artifact-signature
```

Публикация signed matrix на ISDN ожидает, что release-signing private key уже
лежит на trusted builder host, и принимает remote absolute path:

```bash
scripts/run-protected-artifact-builder-job.sh \
  --artifact-signing-key /var/lib/sesame-dvr-artifact-signing/release-signing.pem
```

Сейчас штатная публичная матрица собирается для Debian/Ubuntu `amd64`,
включая `ubuntu22-amd64`, `ubuntu24-amd64`, `ubuntu26-amd64`,
`debian12-amd64` и `debian13-amd64`.
`arm64` не является поддерживаемой архитектурой для публичных protected
artifacts.
Обычные `protected/devel ubuntu22-amd64`, `protected/devel ubuntu24-amd64` и
`protected/devel ubuntu26-amd64` не требуют ручной сборки: на
`license.sesameware.com` их поддерживает актуальными
`sesame-dvr-auto-devel-build.timer`. Ручные builder-команды нужны для release,
полной matrix, forced rebuild и support/debug случаев.

Операторские действия на license server: выдача activation key, revoke/suspend,
продление срока, перенос activation на новый host и signing key rotation
описаны в [LICENSE-SERVER-RUNBOOK.ru.md](LICENSE-SERVER-RUNBOOK.ru.md).

## License commands

Проверить effective license status:

```bash
sudo sesame-dvr-license status
sudo sesame-dvr-license status --json
```

Принудительно обновить online lease:

```bash
sudo sesame-dvr-license renew
sudo sesame-dvr-license renew --json
```

Получить fingerprint без исходников:

```bash
sudo sesame-dvr-license fingerprint
sudo sesame-dvr-license fingerprint --raw
```

`status` и `renew` сначала используют локальный runtime API. Если API
недоступен, helper fallback-ится на installed release eval. `fingerprint`
всегда использует installed release eval, чтобы алгоритм совпадал с runtime.

## Update

Проверить и применить последнюю подходящую protected сборку:

```bash
sudo sesame-dvr-update
```

Если сервис опубликован installer-managed nginx site
`/etc/nginx/sites-available/sesame-dvr.conf`, updater автоматически
распознаёт это и при update снова передаёт installer'у `--publish-service`.
Так nginx-конфиг штатно обновляется вместе с runtime, включая новые `/dvr/v/...`
location'ы для application-volume архива. Для явного управления можно передать
`--publish-service`, `--publish-server-name`, `--publish-acme` или отключить
автообнаружение через `--no-publish-service`.

Smoke после update дополнительно проверяет публичный HLS playlist и первый DVR
segment, если playlist доступен без дополнительной stream-авторизации. Ошибка
скачивания segment считается проблемой публикации nginx.

Только preflight без переключения release:

```bash
sudo sesame-dvr-update --preflight-only
```

Переустановить тот же build из artifact index и заново получить совместимый
anchor, если он требуется:

```bash
sudo sesame-dvr-repair
```

Updater:

- выбирает artifact по `/etc/os-release` и `uname -m`;
- сравнивает target `buildId` с установленным
  `/var/lib/sesame-dvr/installed-artifact-contract.json`;
- runtime update check в Web UI считает новой версией только artifact с другим
  `sourceCommit`; повторная сборка того же commit с новым `buildId` не должна
  показывать баннер обновления;
- пишет план в `/var/lib/sesame-dvr/update/plan.json`;
- пишет статус в `/var/lib/sesame-dvr/update/status.json`;
- сохраняет `config.json`, `license.json`, `license-lease.json` и
  `license-renewal.json`;
- если target требует новый per-instance anchor, запрашивает его у license
  server, предварительно обновляет lease при отсутствии/скором истечении,
  проверяет SHA256 и устанавливает вместе с artifact.
- при rollback не откатывает `license.json`, `license-lease.json` и
  `license-renewal.json`; для ручной support-процедуры есть installer flag
  `--rollback-license-state`.

## Manual artifact install

Если artifact уже доставлен локально, installer можно запустить напрямую:

```bash
sudo bash install-protected-artifact.sh \
  --artifact-dir /path/to/artifact-dir \
  --license /path/to/license.json \
  --anchor-metadata /path/to/anchor.json \
  --anchor-so /path/to/license_anchor.so \
  --license-server-url https://license.sesameware.com/sesame-dvr-license
```

Если в `artifact.json` `runtime.anchor.required=true`, installer не продолжит
установку без пары `anchor.json` + `license_anchor.so`. На preflight installer
загружает staged anchor через NIF из target release и проверяет SHA256,
`anchorKeySha256` и ABI до переключения `/opt/sesame-dvr/current`; для required anchor
metadata без `anchorKeySha256`/`abiVersion` отклоняется. После старта service
`LicenseGuard` повторно загружает installed anchor в runtime NIF state, а smoke
проверяет это через `/api/system/license`. Anchor сохраняется в:

```text
/var/lib/sesame-dvr/anchors/<anchor-id>.json
/var/lib/sesame-dvr/anchors/<anchor-id>.so
/var/lib/sesame-dvr/current-anchor.json -> anchors/<anchor-id>.json
/var/lib/sesame-dvr/installed-anchor.json -> anchors/<anchor-id>.json
/var/lib/sesame-dvr/current_anchor.so -> anchors/<anchor-id>.so
/var/lib/sesame-dvr/license_anchor.so -> anchors/<anchor-id>.so
```

Repair/reinstall с сохранением state:

```bash
sudo bash install-protected-artifact.sh \
  --repair \
  --artifact-dir /path/to/artifact-dir
```

Preflight:

```bash
sudo bash install-protected-artifact.sh \
  --preflight-only \
  --artifact-dir /path/to/artifact-dir
```

## Offline Install

Для закрытой сети подготовьте локальный bundle directory или tarball с
`artifact.json`, package, `sha256.txt`, `license.json`, опциональным
`license-lease.json`, опциональным `anchor.json` + `license_anchor.so` и, если
release-signing включен, `<package>.sig` + `release-signing-public.pem`.

Установка из каталога:

```bash
sudo sesame-dvr-offline-install \
  --bundle-dir /mnt/sesame-dvr-offline/ubuntu24-amd64 \
  --require-artifact-signature
```

Установка из архива:

```bash
sudo sesame-dvr-offline-install \
  --bundle /mnt/sesame-dvr-offline/sesame-dvr-rbt-ubuntu24-amd64.tar.zst \
  --require-artifact-signature
```

Offline wrapper не обращается к artifact/license server. Все остальные
installer flags можно передать после `--bundle-dir`/`--bundle`, например
`--preflight-only`, `--repair`, `--force`, `--skip-start` или локальный
`--license-server-url` для будущего renewal после выхода сервера в сеть.

Fingerprint-only bootstrap mode:

```bash
sudo bash install-protected-artifact.sh \
  --fingerprint-only \
  --artifact-dir /path/to/artifact-dir \
  --fingerprint-format raw
```

## Uninstall

Безопасный uninstall не удаляет state и архив:

```bash
sudo bash install-protected-artifact.sh --uninstall
```

Явное удаление state:

```bash
sudo bash install-protected-artifact.sh --uninstall --purge-state
```

Явное удаление archive segments:

```bash
sudo bash install-protected-artifact.sh --uninstall --purge-archives
```

`--purge-archives` удаляет только default `/var/dvr/segments`, не весь DVR root
и не дополнительные MultiVolume roots.

## Migration From Source Deploy

Перед миграцией с source deploy:

```bash
sudo systemctl stop sesame-dvr sesame-dvr-onvif 2>/dev/null || true
sudo tar -C / -czf /root/sesame-dvr-state-backup-$(date -u +%Y%m%dT%H%M%SZ).tar.gz \
  var/lib/sesame-dvr \
  etc/systemd/system/sesame-dvr.service \
  etc/systemd/system/sesame-dvr-onvif.service 2>/dev/null || true
```

Дальше запускается protected install/update. Целевые paths для protected flow:

```text
/opt/sesame-dvr                         install root
/opt/sesame-dvr/current                 active release symlink
/opt/sesame-dvr/releases/<build-id>     installed release
/var/lib/sesame-dvr/config.json         config
/var/lib/sesame-dvr/license.json        offline license
/var/lib/sesame-dvr/license-lease.json  online lease
/var/dvr/segments                       default archive volume
/var/dvr/onvif-events                   centralized ONVIF events
/var/dvr/tmp                            installer/update temp
```

Старые installed releases не копятся бесконечно: official installer запускает
cleanup после успешного smoke. По умолчанию он сохраняет 5 newest release
directories, плюс active `/opt/sesame-dvr/current` и release для rollback.
Настройка: `SESAME_DVR_RELEASES_KEEP=<count>` или option
`--keep-releases <count>` в `install-protected-artifact.sh`/`sesame-dvr-update`.
Значение `0` отключает pruning.

Systemd units для split runtime должны сохранять разные Erlang node names:
`RELEASE_NODE=sesame_dvr` для `sesame-dvr` и
`RELEASE_NODE=sesame_dvr_onvif` для `sesame-dvr-onvif`. Также обязателен
`LimitNOFILE=65535` или выше. Если после rollback видно
`status=203/EXEC` на `/opt/sesame-dvr/current/bin/sesame_dvr`, значит
откат восстановил legacy install layout, но не вернул старый unit. Нужно
восстановить unit backup или повторить install уже с исправленным installer.

После успешного smoke source checkout, Mix/Cargo caches и временные install
директории на сервере клиента не нужны.

## Diagnostics

Собрать safe support bundle:

```bash
sudo sesame-dvr-support-diagnostics \
  --output /var/dvr/tmp/sesame-dvr-support-$(date -u +%Y%m%dT%H%M%SZ).tar.gz
```

Bundle не включает raw `license.json`, `license-lease.json`, `config.json`,
private keys и archive media. RTSP/HTTP credentials и bearer tokens в логах
редактируются best-effort.

Полезные проверки вручную:

```bash
sudo systemctl status sesame-dvr --no-pager
sudo journalctl -u sesame-dvr -n 200 --no-pager
curl -fsS http://127.0.0.1:3000/api/system/version
sudo sesame-dvr-license status
sudo sesame-dvr-update --preflight-only
```

## Troubleshooting

`unsupported OS`:
сервер не попал в public protected matrix. Нужен отдельный artifact profile или
явный `--artifact-json-url`.

`license file is missing`:
проверить `/var/lib/sesame-dvr/license.json` и результат
`sudo sesame-dvr-license status --json`.

`license lease expired`:
запустить `sudo sesame-dvr-license renew`; если не помогает, проверить доступ
к `https://license.sesameware.com/sesame-dvr-license`.

`artifact target arch does not match host arch`:
artifact выбран не под этот `uname -m`; проверить public index и updater plan.

`license anchor build failed`:
проверить доступ к license server, статус license/activation и наличие builder
config на `license.sesameware.com`.

`systemd is not available`:
для chroot/container install использовать `--skip-start`, затем создать service
units вручную или запускать installer на реальном systemd host.

`smoke failed`:
смотреть `/var/dvr/tmp/sesame-dvr-artifact-*/smoke.log`, update log в
`/var/lib/sesame-dvr/update/update.log`, journal primary service и license
status. `/api/streams` на больших инстансах может отвечать дольше коротких
system endpoints, поэтому этот smoke-запрос диагностический: installer по
умолчанию ждёт его до 30 секунд и при timeout пишет
`streams=warning_failed`, но не откатывает установку только из-за этого.
При необходимости лимит диагностики можно изменить флагом
`--smoke-streams-max-time <seconds>` или env
`SESAME_DVR_SMOKE_STREAMS_MAX_TIME=<seconds>`. Если на конкретном инстансе
временно допустимы отдельные CLI `ffmpeg` ingest-процессы, используйте
точечный лимит `--smoke-max-ffmpeg-cli-processes <count>` или
`SESAME_DVR_SMOKE_MAX_FFMPEG_CLI_PROCESSES=<count>`. Это не отключает smoke
полностью: rollback будет только если фактическое число CLI процессов превысит
указанный лимит. Preview/export `ffmpeg`, которые читают архивные segments и
пишут в `/var/dvr/previews`, не считаются CLI ingest.
