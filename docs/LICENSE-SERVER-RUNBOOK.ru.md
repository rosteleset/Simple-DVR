# License server runbook

Документ описывает штатные operator-действия на primary license server
`license.sesameware.com` и reserve lease server `license-2.sesameware.com`.
Секреты, raw activation keys и admin tokens в git не сохраняются.

## Production paths

```text
https://license.sesameware.com/sesame-dvr-license/
https://license.sesameware.com/sesame-dvr-license/admin
/opt/sesame-dvr-license-server/sesame_license_server.py
/etc/sesame-dvr-license-server/config.json
/var/lib/sesame-dvr-license-server/license-server.db
/var/lib/sesame-dvr-license-server/private/production/
/var/www/sesame-dvr-artifacts
```

Reserve server:

```text
https://license-2.sesameware.com/sesame-dvr-license/
/home/openclaw/sesame-dvr-license-replica/config.json
mode=lease-replica
```

`license-2` должен обслуживать только `GET /health` и `POST /v1/lease/renew`.
Activation/bootstrap/admin/artifact/anchor endpoints остаются только на primary.
После конвертации trial activation в customer license на primary синхронизация
на `license-2` должна переносить обновлённый `license_json`: lease renewal на
реплике отдаёт `license` / `replacementLicense`, но сама реплика conversion не
выполняет.

Быстрая проверка:

```bash
curl -fsS https://license.sesameware.com/sesame-dvr-license/health
curl -fsS https://license-2.sesameware.com/sesame-dvr-license/health
sudo systemctl is-active sesame-dvr-license-server
sudo journalctl -u sesame-dvr-license-server -n 80 --no-pager
```

## Before Mutations

Перед изменениями, которые трогают `config.json` или SQLite, сохранить backup:

```bash
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
sudo install -d -m 0700 /root/sesame-dvr-license-backups
sudo cp -a /etc/sesame-dvr-license-server/config.json \
  "/root/sesame-dvr-license-backups/config-${stamp}.json"
sudo sqlite3 /var/lib/sesame-dvr-license-server/license-server.db \
  ".backup '/root/sesame-dvr-license-backups/license-server-${stamp}.db'"
```

Не править таблицы SQLite вручную: operator-команды пересоздают signed
`license.json` и пишут audit.

## Issue Activation Key

Предпочтительный путь: открыть portal
`/sesame-dvr-license/admin`, создать customer-specific activation key, скопировать
готовую install command и передать её клиенту. Raw key показывается один раз.

CLI fallback:

```bash
sudo /opt/sesame-dvr-license-server/sesame_license_server.py add-trial-key \
  --config /etc/sesame-dvr-license-server/config.json \
  --id eval-acme-20260506 \
  --customer-id acme \
  --trial-days 60 \
  --max-activations 1 \
  --raw-key-output /root/sesame-dvr-activation-acme.key

sudo systemctl restart sesame-dvr-license-server
sudo systemctl is-active sesame-dvr-license-server
```

После CLI-выпуска передать клиенту только printed install command или raw key.
Файл с raw key должен оставаться root-only и вне git.

## Revoke, Suspend, Reactivate

Для уже активированной лицензии:

```bash
sudo /opt/sesame-dvr-license-server/sesame_license_server.py \
  set-activation-status \
  --config /etc/sesame-dvr-license-server/config.json \
  --license-id lic-... \
  --status revoked \
  --reason 'customer requested stop' \
  --actor sbca
```

Статусы: `active`, `suspended`, `revoked`. `suspended` и `revoked` больше не
получают fresh lease, включая repeated activation с тем же key/fingerprint.

Unused activation key отключать из portal. После первой activation отключать
уже не key, а саму activation/license через `set-activation-status`.

## Extend Expiration

Продление меняет server-side activation record и пересоздаёт signed
`license.json` в базе license server:

```bash
sudo /opt/sesame-dvr-license-server/sesame_license_server.py \
  set-license-expiration \
  --config /etc/sesame-dvr-license-server/config.json \
  --license-id lic-... \
  --expires-at 2026-09-01T00:00:00Z \
  --reason 'commercial extension' \
  --actor sbca
```

Альтернатива: `--add-days 30`, чтобы продлить от текущего stored `expiresAt`.
Все timestamps в CLI считать UTC.

Важно: клиентский сервер должен получить обновлённый offline `license.json`,
иначе после старого `expiresAt` локальная offline-проверка всё равно начнёт
падать. Для текущего MVP самый простой способ - дать клиенту заново запустить
ту же bootstrap install command с тем же activation key; server вернёт existing
activation и новый signed `license.json`, installer сохранит config/state.

## Move Activation To New Host

Сначала получить fingerprint нового сервера:

```bash
sudo /usr/local/sbin/sesame-dvr-license fingerprint --raw
```

Если SesameDVR ещё не установлен, fingerprint можно получить через
`install-protected-artifact.sh --fingerprint-only` на подходящем protected
artifact без Git/Mix/Cargo на сервере клиента.

Затем перенести существующую activation:

```bash
sudo /opt/sesame-dvr-license-server/sesame_license_server.py \
  move-activation-host \
  --config /etc/sesame-dvr-license-server/config.json \
  --license-id lic-... \
  --fingerprint '<new host fingerprint>' \
  --server-name customer-new-host \
  --reason 'hardware replacement' \
  --actor sbca
```

Команда сохраняет license id, пересоздаёт signed `license.json` под новый
fingerprint, очищает старые last-seen/lease telemetry поля и пишет audit.
После этого клиент заново запускает bootstrap install command с тем же
activation key, чтобы скачать license для нового host. Старый host больше не
сможет обновлять lease, потому что fingerprint не совпадает.

## Audit

```bash
/opt/sesame-dvr-license-server/sesame_license_server.py list-activations \
  --config /etc/sesame-dvr-license-server/config.json \
  --limit 100

/opt/sesame-dvr-license-server/sesame_license_server.py activation-audit \
  --config /etc/sesame-dvr-license-server/config.json \
  --license-id lic-... \
  --json
```

Для внешнего support lookup можно использовать:

```bash
curl -fsS \
  https://license.sesameware.com/sesame-dvr-license/v1/licenses/lic-.../status
```

## Artifact Versions

Use the primary admin portal `Versions` tab to control installer/update targets.

Protected artifact `channel` and update track are separate concepts:

- `channel` is the license/artifact security channel, for example `protected`
  or a customer-specific channel. It is still used by license policy and anchor
  matching.
- `updateChannel` is the operator-facing rollout track inside that artifact
  channel. Default is `release`; test builds should use `devel`.
- Public artifact indexes may contain both `release` and `devel` entries. A
  normal instance sees only `release`. A selected test instance must have
  `artifact.updateChannels` in its signed license/lease, for example
  `["devel", "release"]`. Order matters: the updater chooses the first allowed
  track that has a matching artifact.

1. Keep `/var/lib/sesame-dvr-license-server/repos/SesameDVR` synchronized from
   Gitap.
2. Configure `artifactRegistry.builder.licenseRepoPath` on the primary before
   using `Build Artifacts`; without it the portal shows builder `Ready: no` and
   blocks builds.
3. Keep protected builder images warm on `license.sesameware.com`:

   ```bash
   scripts/prepare-isdn-protected-builder-images.sh \
     --remote root@license.sesameware.com \
     --remote-work-dir /opt/sesame-dvr-protected-build/builders \
     --profiles "ubuntu22-amd64 ubuntu24-amd64 ubuntu26-amd64 debian12-amd64 debian13-amd64" \
     --skip-pull
   ```

   Add `--rebuild-beam-images` after BEAM Dockerfile changes. Add
   `--rebuild-native-images` only after native builder Dockerfile changes.
4. For `release` builds, or for non-default profiles, select `Update channel`
   and click `Build` for a commit or use `Build Artifacts` with `Source commit`.
   Do not manually build the normal `devel` Ubuntu 24 amd64 artifact after each
   push: `sesame-dvr-auto-devel-build.timer` keeps it current automatically.
5. Watch `Build Jobs`; each job writes `summary.json` and `job.log` under
   `/var/lib/sesame-dvr-license-server/artifact-builder-jobs`.
6. Promote only after the commit shows `artifacts complete`. Promotion updates
   only the selected `updateChannel`; promoting `devel` does not move
   `release`.
7. To allow a selected instance to see `devel`, convert/update its license in
   the admin portal with `Update channels = devel,release`. Leave ordinary
   customer licenses empty or `release`.
8. Roll back by promoting a previously built commit on the same update track.
   Delete bad artifacts only after they are no longer current for any
   `updateChannel`.

Do not run artifact builds or target promotion on `license-2`; it is lease-only.

## Devel Auto Build

Primary `license.sesameware.com` runs a systemd timer that keeps the latest
configured Git commit available as `protected/devel` for `ubuntu22-amd64`,
`ubuntu24-amd64`, and `ubuntu26-amd64`.
This is the normal path for devel artifacts: after pushing to the configured
branch, wait for the timer instead of starting `run-protected-artifact-builder-job.sh`
or `Build Artifacts` manually.

The timer runs two minutes after boot and then every five minutes, with up to
30 seconds of randomized delay. Each run fetches/fast-forwards the configured
checkout, checks the public protected index, and builds only when the latest
commit has no matching `protected/devel` artifact yet for at least one requested
profile and the diff since that profile's latest already built devel commit
contains artifact-relevant paths. Pure docs/README/test/CI/runbook commits are
skipped. Use `--force` or `--build-on-any-change` only when a rebuild is
intentionally needed despite that filter.

Install or refresh the timer from the synced SesameDVR checkout:

```bash
install -m 0644 \
  /var/lib/sesame-dvr-license-server/repos/SesameDVR/ops/systemd/sesame-dvr-auto-devel-build.service \
  /etc/systemd/system/sesame-dvr-auto-devel-build.service
install -m 0644 \
  /var/lib/sesame-dvr-license-server/repos/SesameDVR/ops/systemd/sesame-dvr-auto-devel-build.timer \
  /etc/systemd/system/sesame-dvr-auto-devel-build.timer
systemctl daemon-reload
systemctl enable --now sesame-dvr-auto-devel-build.timer
```

Operational checks:

```bash
systemctl status sesame-dvr-auto-devel-build.timer
journalctl -u sesame-dvr-auto-devel-build.service -n 100 --no-pager
```

If a devel artifact is needed immediately and waiting for the next timer tick is
not acceptable, start the same oneshot service instead of running the builder
script directly:

```bash
systemctl start sesame-dvr-auto-devel-build.service
```

The script is idempotent: it fetches and fast-forwards the configured Git
checkout, reads `/var/www/sesame-dvr-artifacts/protected/index.json`, and exits
without a build when all requested profiles already have `devel` artifacts for
HEAD. It also skips a profile when HEAD differs from that profile's latest built
devel commit only by non-artifact files, or exits when another artifact builder
job holds the shared builder lock.

Use manual `Build Artifacts`, `scripts/run-protected-artifact-builder-job.sh`,
or `scripts/publish-protected-artifact-matrix.sh` for `release`, full matrix,
customer-specific, forced rebuild, or emergency/debug cases only.

### Если коммиты не видны в UI или auto-builder не стартует

Web UI license server читает не Gitap напрямую, а synced checkout:
`/var/lib/sesame-dvr-license-server/repos/SesameDVR`. Если после push новый
commit не появился в списке или `protected/devel` не начал собираться:

```bash
cd /var/lib/sesame-dvr-license-server/repos/SesameDVR
git status --short
git log --oneline -5
git fetch --dry-run origin elexir-webrtc
systemctl status sesame-dvr-auto-devel-build.timer
journalctl -u sesame-dvr-auto-devel-build.service -n 120 --no-pager
```

Если в UI виден `Builder lock active` или в логах есть `auto-build lock is
busy`, проверьте текущий job и lock:

```bash
ls -lt /var/lib/sesame-dvr-license-server/artifact-builder-jobs | head
find /var/lib/sesame-dvr-license-server/artifact-builder-jobs -maxdepth 2 \
  -name job.log -o -name summary.json | sort | tail -20
```

Отдельно проверяйте место на root volume и artifact volume. Полный `/` ломает
SQLite и UI может отвечать `sqlite3.OperationalError: disk I/O error`, а новые
коммиты/задачи сборки не будут отображаться корректно:

```bash
df -h / /var/lib/sesame-dvr-license-server /var/www/sesame-dvr-artifacts
du -xhd1 /var/log /var/lib/sesame-dvr-license-server 2>/dev/null | sort -h
```

Инцидентный паттерн: после заполнения диска ClickHouse может начать быстро
раздувать `/var/log/syslog` сообщениями вида `OwnAsyncSplitChannel` /
`File access error`. Для аварийного восстановления сначала освободите место и
перезапустите ClickHouse, затем запустите auto-build service:

```bash
: > /var/log/syslog
journalctl --vacuum-size=200M
systemctl restart clickhouse-server
systemctl start sesame-dvr-auto-devel-build.service
```

Это emergency cleanup для license host. Перед удалением других каталогов
сборок/артефактов сначала проверьте, что они не используются активным job.

## Rotate Signing Key

Signing key rotation делать отдельно от activation key rotation.

1. Сгенерировать новый private/public key pair на trusted host и сохранить
   private key в `/var/lib/sesame-dvr-license-server/private/production/` с
   правами `0600`.
2. Добавить новый key в `signingKeys` в
   `/etc/sesame-dvr-license-server/config.json`, но старый key оставить.
3. Добавить public key в private license repo и в runtime keyring основного
   SesameDVR repo (`priv/license/sesame-dvr-license-public-keys.json`).
4. Собрать и опубликовать protected artifacts, которые уже знают новый public
   key.
5. Переключить активный `keyId` или `activeSigningKeyId` в config и
   перезапустить `sesame-dvr-license-server`.
6. Старые private keys держать настроенными, пока старые offline licenses
   должны получать lease: lease renewal подписывается тем `keyId`, который
   записан в offline license.

Удалять старый signing key можно только после expiry/reissue всех лицензий,
которые на него ссылаются, иначе эти серверы перестанут получать lease.
