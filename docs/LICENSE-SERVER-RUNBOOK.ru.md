# License server runbook

Документ описывает штатные operator-действия на
`isdn.sesameware.com` для SesameDVR trial/license server. Секреты, raw
activation keys и admin tokens в git не сохраняются.

## Production paths

```text
https://isdn.sesameware.com/sesame-dvr-license/
https://isdn.sesameware.com/sesame-dvr-license/admin
/opt/sesame-dvr-license-server/sesame_license_server.py
/etc/sesame-dvr-license-server/config.json
/var/lib/sesame-dvr-license-server/license-server.db
/var/lib/sesame-dvr-license-server/private/production/
/var/www/sesame-dvr-artifacts
```

Быстрая проверка:

```bash
curl -fsS https://isdn.sesameware.com/sesame-dvr-license/health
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

## Issue Trial Key

Предпочтительный путь: открыть portal
`/sesame-dvr-license/admin`, создать customer-specific trial key, скопировать
готовую install command и передать её клиенту. Raw key показывается один раз.

CLI fallback:

```bash
sudo /opt/sesame-dvr-license-server/sesame_license_server.py add-trial-key \
  --config /etc/sesame-dvr-license-server/config.json \
  --id trial-acme-20260506 \
  --customer-id acme \
  --trial-days 60 \
  --max-activations 1 \
  --raw-key-output /root/sesame-dvr-trial-acme.key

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
  --license-id lic-trial-... \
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
  --license-id lic-trial-... \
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
  --license-id lic-trial-... \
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
  --license-id lic-trial-... \
  --json
```

Для внешнего support lookup можно использовать:

```bash
curl -fsS \
  https://isdn.sesameware.com/sesame-dvr-license/v1/licenses/lic-trial-.../status
```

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
