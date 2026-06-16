# BEAM hot patch manifest

`beam_hot_patch` - это дополнительный protected artifact для обновления
строго ограниченного набора BEAM-модулей без restart `sesame-dvr.service`.
Обычная сборка full release на `license` остаётся основной и не меняется:
hot patch строится только как побочный артефакт между двумя уже собранными
release build-ами.

## Когда можно делать hot patch

Hot patch допустим только если diff между `fromBuildId` и `toBuildId`
содержит `.beam` файлы из allowlist и/или безопасные static assets из
явного allowlist. Diff не должен содержать:

- NIF/native `.so`;
- `erts/`;
- `priv/` вне разрешённых frontend/static путей;
- `sys.config`, `vm.args`, `COOKIE`;
- dependency app beams вне явного allowlist;
- migrations/persistent-state schema changes;
- изменения supervision tree или boot-only config.

Разрешённые static assets лежат только в release-путях:
`lib/sesame_dvr-*/priv/{admin,dashboard,player,i18n}/...`.
Удаление static-файлов через hot patch не поддерживается: такой diff остаётся
классическим full update.

Первый safe scope:

- `SesameDvr.Retention.Scheduler`;
- `SesameDvr.Retention.Cleaner`;
- `SesameDvr.Failover.BackupCleanup`;
- `SesameDvr.Storage.CameraIndexMaterializer`;
- `SesameDvr.Storage.VolumeIndexMaterializer`.

## Manifest

Минимальный manifest:

```json
{
  "schema": "sesame-dvr-beam-hot-patch-v1",
  "artifactType": "beam_hot_patch",
  "patchId": "20260615-camera-materializer-fix",
  "fromBuildId": "old-build-id",
  "toBuildId": "new-build-id",
  "commitSha": "0123456789abcdef",
  "moduleAllowlist": [
    "SesameDvr.Storage.CameraIndexMaterializer"
  ],
  "requiresQuiesce": [
    "camera_index_materializer"
  ],
  "beamFiles": [
    {
      "module": "SesameDvr.Storage.CameraIndexMaterializer",
      "path": "beams/Elixir.SesameDvr.Storage.CameraIndexMaterializer.beam",
      "sha256": "hex-sha256",
      "bytes": 123456
    }
  ],
  "staticFiles": [
    {
      "path": "lib/sesame_dvr-0.1.0/priv/dashboard/app.js",
      "patchPath": "static/lib/sesame_dvr-0.1.0/priv/dashboard/app.js",
      "sha256": "hex-sha256",
      "bytes": 123456
    }
  ],
  "deniesRestart": true,
  "createdAt": "2026-06-15T00:00:00Z"
}
```

Для `beamFiles[].path` путь всегда относительный к директории staged artifact
или абсолютный путь при ручном локальном применении. Для `staticFiles[]`
`path` - это целевой release-путь, а `patchPath` - путь payload-файла внутри
staged artifact. Runtime проверяет `bytes`, `sha256`, `fromBuildId`,
allowlist/denylist, обязательные exports для quiesce adapters и что static
target остаётся внутри текущего release root.

## License index

`protected/index.json` может содержать дополнительный массив:

```json
{
  "hotPatches": [
    {
      "artifactType": "beam_hot_patch",
      "patchId": "20260615-camera-materializer-fix",
      "fromBuildId": "old-build-id",
      "toBuildId": "new-build-id",
      "os": "ubuntu",
      "version": "24.04",
      "arch": "amd64",
      "updateChannel": "release",
      "manifestJsonUrl": "https://license.sesameware.com/.../manifest.json",
      "manifestSha256": "hex-sha256",
      "manifestBytes": 1234,
      "manifestSignatureUrl": "https://license.sesameware.com/.../manifest.json.sig",
      "manifestSignatureSha256": "hex-sha256",
      "manifestSignatureBytes": 96,
      "signatureRequired": true,
      "signatureAlgorithm": "ed25519-raw",
      "releaseSigningPublicKeyUrl": "https://license.sesameware.com/.../release-signing-public.pem",
      "releaseSigningPublicKeySha256": "hex-sha256",
      "modules": [
        "SesameDvr.Storage.CameraIndexMaterializer"
      ],
      "staticFiles": [
        "lib/sesame_dvr-0.1.0/priv/dashboard/app.js"
      ],
      "staticFileCount": 1,
      "requiresQuiesce": [
        "camera_index_materializer"
      ]
    }
  ]
}
```

Клиент выбирает hot patch только если `installed.buildId == fromBuildId`.
Full release selection продолжает работать через `artifacts[]`.
После успешного применения patch runtime считает effective build равным
`toBuildId` последнего applied patch. Поэтому цепочки patch-ей работают так:
если сервер физически установлен на `A`, применил `A -> B`, а в index потом
появился совместимый patch `B -> C`, `UpdateChecker` предложит следующий
hot patch без restart. Если очередной build не hot-patchable, `hotPatches[]`
для него не публикуется и UI остаётся на обычном full update.
В status при этом `hotPatch` остаётся первым следующим шагом для совместимости,
а `hotPatchChain` содержит всю найденную цепочку. `source=available` применяет
эту цепочку последовательно и останавливается на последнем успешно применённом
patch-е; если следующий patch упал, effective build остаётся на предыдущем
успешном шаге.

Runtime хранит применённую цепочку локально:
`/var/lib/sesame-dvr/update/hot-patches/journal.json` плюс staged
`manifest.json`/`.beam` для каждого `patchId`. После рестарта сервис до запуска
runtime children replay-ит journal по порядку `A -> B -> C`, чтобы effective
build соответствовал реально загруженному BEAM-коду. Если физически
установленный full artifact уже не совпадает с `installedBuildId` в journal,
replay пропускается: full update считается новой базой, а старая цепочка
patch-ей больше не применяется.

Перед передачей manifest в runtime updater проверяет `manifestBytes` /
`manifestSha256`. Если в index есть `manifestSignatureUrl` или
`signatureRequired=true`, дополнительно скачивается detached signature и
`releaseSigningPublicKeyUrl`, после чего manifest проверяется тем же
release-signing ключом, что и full protected package.

## License publish

Обычный full release publish не меняется. Hot patch публикуется как побочный
artifact, если включён `--beam-hot-patch` в matrix publisher или builder job.
Publisher берёт предыдущий опубликованный `tar.gz` artifact из текущего
`protected/index.json` для того же `profile`/`updateChannel`, сравнивает его с
новым release artifact, вызывает `scripts/build-beam-hot-patch.py` и добавляет
запись в `hotPatches[]`.

Для автоматических сборок license используется best-effort режим:
`scripts/auto-build-devel-artifact.sh` по умолчанию передаёт
`--beam-hot-patch --beam-hot-patch-best-effort`. Если diff подходит под
allowlist, клиенты видят `Hot patch` и кнопку `Обновить без перезапуска`. Если
diff содержит native/NIF, boot config, denylisted или неallowlisted `.beam`,
либо `priv/` вне разрешённых static-путей, patch не публикуется, а обычный full
artifact всё равно остаётся доступен как классическое обновление с restart.
JS/CSS/static assets из `admin`, `dashboard`, `player`, `i18n` публикуются в
`staticFiles[]` и могут обновляться без restart.

Если передан `--artifact-signing-key`, `manifest.json` подписывается тем же
release-signing ключом, что и full protected package. Если signing key не
настроен, patch публикуется без detached signature, но runtime всё равно
проверяет `manifestBytes`/`manifestSha256`, `beamFiles[].sha256` и
`staticFiles[].sha256`.

Пример:

```bash
scripts/run-protected-artifact-builder-job.sh \
  --commit HEAD \
  --artifact-signing-key /var/lib/sesame-dvr-artifact-signing/release-signing.pem \
  --artifact-signing-public-key /var/lib/sesame-dvr-artifact-signing/release-signing-public.pem \
  --beam-hot-patch \
  --beam-hot-patch-best-effort \
  --beam-hot-patch-allow-module SesameDvr.Storage.CameraIndexMaterializer \
  --beam-hot-patch-quiesce camera_index_materializer
```

Если нужно зафиксировать источник, можно передать
`--beam-hot-patch-from-build-id <buildId>`. Без
`--beam-hot-patch-best-effort`, если build diff содержит что-либо кроме
allowlisted `.beam`, разрешённых static assets и release metadata, publish
падает и full `protected/index.json` не обновляется. В best-effort режиме patch
просто пропускается.

## Runtime flow

1. `plan` читает manifest или берёт compatible patch из `UpdateChecker`;
   remote-flow скачивает manifest, `.beam` и static payload в локальный staged
   dir.
2. Runtime проверяет target build, sha256/bytes и allowlist/denylist.
3. `prepare` quiesce-ит только заявленные подсистемы:
   retention scheduler, camera materializer, volume materializer.
4. Static files применяются атомарной заменой файла в текущем release root,
   предварительно сохраняя backup для rollback.
5. Runtime делает `:code.soft_purge/1` и `:code.load_binary/3` для BEAM.
6. Выполняется smoke: module-specific `hot_patch_smoke/0` или stats call.
7. После успешного smoke runtime пишет staged artifact и append-ит patch в
   durable journal. Если journal write не прошёл, загруженный код откатывается,
   а static files восстанавливаются из backup, чтобы patch не потерялся после
   restart.
8. `resume` восстанавливает прежнее состояние runtime enabled flags.
9. При ошибке уже загруженные modules откатываются из staged backup старых
   `.beam`, static files восстанавливаются из backup, затем подсистемы
   resume-ятся.

UI показывает два разных действия: full release `Обновить` через systemd и
hot patch `Обновить без перезапуска`, который вызывает
`POST /api/system/update/hot-patch/start` с `source=available`.

Статус последней попытки хранится в
`/var/lib/sesame-dvr/update/hot_patch_status.json`.
Durable chain хранится отдельно в
`/var/lib/sesame-dvr/update/hot-patches/journal.json`.
