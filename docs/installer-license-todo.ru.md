# TODO: installer, license server и protected NIF-core

Дата создания: 2026-05-03.
Дата актуализации: 2026-05-07, после license status API/UI, license v2
artifact constraints, runtime `LicenseGuard`, signed lease verifier, blocked
runtime state, deploy `onvif.mlzone.ru`, protected deploy
`video-server.freedom1.ru` через artifact-only installer, public trial license
server, protected artifact matrix на `isdn.sesameware.com` и runtime/admin update
flow MVP.

Цель: перейти к модели, где production-инсталляция получает уже собранный
protected artifact, не содержит исходников и не требует локальной сборки на
сервере клиента. Ключевые runtime-функции должны зависеть от валидной лицензии,
короткоживущего online lease и персонального native anchor. Самые ценные части
логики постепенно переносятся в NIF, а небольшой, но значимый кусок runtime
алгоритмов выносится в per-instance `license_anchor.so`, собранный под
fingerprint конкретного сервера.

Важно: абсолютной DRM-защиты от администратора с root-доступом не существует.
Цель этой работы — убрать простые обходы: правку `license.json`, отключение
env-переменной, перенос release на другой сервер, запуск unprotected сборки
через официальный installer, патч одного Elixir controller или включение CLI
fallback вместо protected NIF path.

## Принятые решения

- Production installer ставит только precompiled protected build.
- На сервер клиента не ставятся Git checkout, исходники проекта, Rust/Elixir
  build toolchain и private license keys.
- Официальный installer не умеет собирать release на целевом сервере.
- Offline `license.json` остается базой: signed payload, host fingerprint,
  `notBefore` и `expiresAt`. Схема `sesame-dvr-license-v2` добавляет
  `customerId`, `features`, `limits`, `keyId` и optional artifact constraints:
  channel/build id/source commit/protected flag/target OS/arch.
- Public trial MVP использует общий include-ERTS protected artifact matrix в
  channel `protected`; license server привязывает trial license к host fingerprint
  на этапе установки. Общий artifact не пересобирается под каждый trial host.
- Online license server выдает короткоживущий signed `license-lease.json`.
  Базовая политика lease: `validUntil = issuedAt + 72h`; default renewal
  interval 6 часов, но клиент переключается на `renewalIntervalSeconds`,
  который вернул server. Явная ручная команда support/admin обходит throttle.
- Protected NIF functions должны сами проверять native license state, anchor
  state и capabilities.
- Общий protected artifact в целевой схеме не пересобирается под каждый сервер;
  персонально под instance собирается маленький `license_anchor.so`.
- `license_anchor.so` должен быть не только challenge-response проверкой. Он
  должен содержать обязательную часть runtime-логики для критических NIF paths.
- На начальном этапе, до готовности общего protected artifact + per-instance
  anchor pipeline, допустима временная схема: мы собираем у себя весь protected
  server под fingerprint заказчика и деплоим ему уже собранные пакеты/модули,
  которые проверяют валидность license. Сервер клиента всё равно не получает
  исходники и не собирает проект локально.
- Работу нужно вести двумя независимыми треками:
  - packaging/license трек: source-less protected artifact, license status,
    installer и update flow;
  - native трек: SegmentIndex/NIF оптимизация, затем functional anchor boundary
    и native license guard для protected runtime-функций.
- Для текущего bootstrap-deploy принят repeatable artifact builder
  `scripts/build-protected-artifact.sh`. Он собирает release из clean
  `git archive`, не знает private license key и только упаковывает уже
  выданный `license.json`.
- Packer поддерживает target profiles:
  - `ubuntu24-otp25`: Ubuntu 24/OTP 25 no-ERTS release, Linux amd64 NIF
    переиспользуется из предыдущего compatible artifact;
  - `video-server`/`otp281-ffmpeg58`: no-ERTS release под серверный
    OTP/ERTS 28.1/16.1 и свежий Linux `x86-64` NIF, собранный в отдельном
    Debian bullseye/FFmpeg `libavformat58` Docker builder.
  - protected matrix default profiles: Ubuntu 22.04, Ubuntu 24.04, Debian 12,
    Debian 13 для `amd64`; эти artifacts собираются как include-ERTS releases,
    чтобы клиентскому серверу не требовался установленный Erlang/OTP;
    `arm64` поддерживается profile-ами, но собирается только по явному
    `--profile/--profiles`, потому что QEMU/cross-build заметно тормозит
    штатный publish.
- При изменении native-кода старый NIF переиспользовать нельзя; для таких
  сборок использовать `--build-nif` или профиль, где fresh NIF build включён
  по умолчанию.
- Artifact signing не является обязательным для текущего MVP. Текущий installer
  обязан проверять checksum/SHA256 и устанавливать только protected artifact;
  detached signatures можно добавить позже как hardening для внешнего
  публичного канала поставки.

## Текущий статус

Реализовано в текущем коде:

- приложение, release, Mix tasks и env уже переименованы в `SesameDvr`,
  `sesame_dvr`, `sesame-dvr` и `SESAME_DVR_*`;
- есть базовая host-bound offline license:
  - compiled public key `priv/license/sesame-dvr-license-public.pem`;
  - default path `/var/lib/sesame-dvr/license.json`;
  - `SESAME_DVR_LICENSE_REQUIRED`;
  - `SESAME_DVR_LICENSE_PATH`;
  - проверка подписи, fingerprint, `notBefore`, `expiresAt` при startup;
  - для v2 также проверка artifact constraints против runtime
    `priv/server-version.json`;
- есть Mix task `mix sesame_dvr.license`:
  - `fingerprint`;
  - `public-key`;
  - `sign`;
  - `verify`;
  - `sign` выпускает v2 payload с `customerId`, `features`, `limits`,
    `keyId` и artifact constraints;
  - `verify` проверяет artifact constraints по runtime metadata, либо может
    пропустить их через explicit `--ignore-artifact-constraints`;
- есть license status API/UI без online lease:
  - `/api/system/license`;
  - status `valid`/`invalid`/`missing`/`not_required`;
  - текущий host fingerprint;
  - trusted license metadata только после валидной подписи;
  - error reason/message для expiry/fingerprint/artifact constraints;
  - блок `Лицензия` в admin settings;
- есть `SesameDvr.LicenseGuard` как runtime GenServer:
  - держит cached status и периодически перечитывает license state;
  - проверяет offline `license.json`;
  - читает signed `license-lease.json`, если lease включен;
  - проверяет подписи через runtime public-key keyring по `keyId`;
  - поддерживает lease status `valid`/`grace`/`invalid`/`missing`/
    `not_configured`;
  - применяет configurable grace period после `validUntil`;
  - считает effective license status поверх offline license + lease;
  - умеет `require_valid/1`, `require_feature/2` и `limit/3`;
  - valid lease может runtime-override `features` и `limits`;
  - загружает установленный `/var/lib/sesame-dvr/current_anchor.so` через
    native anchor API, проверяя SHA256/`anchorKeySha256`/ABI по
    `/var/lib/sesame-dvr/installed-anchor.json`;
  - `/api/system/license` возвращает runtime `anchor` status и native guard
    status/capabilities;
  - при переходе effective license в invalid запускает blocked-runtime hook;
  - штатный hook останавливает camera ingest runtime через `Manager.stop_runtime`
    без изменения config/runtime override;
  - `Camera.Manager` и `Camera.RuntimeReconciler` не стартуют ingest при
    invalid effective license;
  - protected artifact metadata (`protected=true`) принудительно делает license
    required, даже если env/config пытается выключить проверку;
- есть `scripts/write-version-info.sh`, который пишет commit/branch/date в
  `priv/server-version.json`;
- `mix release` поддерживает no-ERTS artifact через
  `SESAME_DVR_RELEASE_INCLUDE_ERTS=false`;
- есть постоянный Docker builder image:
  `docker/builder/ubuntu24-otp25-elixir1184/Dockerfile`, включающий Ubuntu
  24.04, Erlang `25.3.2.8+dfsg-1ubuntu4.6`, Elixir 1.18.4, Hex/Rebar, tar,
  file, strings/binutils и jq;
- есть repeatable protected artifact packer
  `scripts/build-protected-artifact.sh`:
  - вход: client directory в license repo, commit/rev, builder image/platform,
    channel/build id, optional NIF artifact;
  - source tree создается через clean `git archive`, а не из dirty checkout;
  - пишет `priv/server-version.json`;
  - runtime version metadata включает `buildId`, `channel`, `protected`, target
    OS/arch/OTP/ERTS, `sesame_dvr_native.so` SHA256/target и compiled license
    public key id/version/SHA256;
  - собирает no-ERTS release в Docker;
  - использует Docker volumes для кэшей Hex/Rebar/deps/_build и не дергает
    `mix local.hex`/`mix local.rebar`, если cache volume уже заполнен;
  - проверяет Linux `x86-64` NIF;
  - проверяет boot paths для Ubuntu OTP 25.3.2.8;
  - strip-ит BEAM-файлы protected app и проверяет отсутствие source leaks,
    macOS metadata и `Abst`/`Dbgi` debug chunks в `sesame_dvr` BEAM;
  - отказывается автоматически переиспользовать Linux `x86-64` NIF, если между
    artifact-источником NIF и текущим commit менялись `native/`,
    `priv/native`, `lib/sesame_dvr/native`, `mix.exs` или `mix.lock`;
  - поддерживает target profile `video-server`, который собирает Linux
    `x86-64` NIF в `sesame-dvr-native-builder:bullseye-ffmpeg58`, чтобы
    runtime link совпадал с серверными `libavformat.so.58`/`libavcodec.so.58`;
  - создает `artifact.json`, `manifest.json`, `sha256.txt`, `README.md`;
  - копирует `license.json` и `fingerprint.txt`;
  - сохраняет результат в private license repo;
- для `video-server.freedom1.ru`, `rbt.sesameware.com` и `onvif.mlzone.ru` уже
  применяется
  protected artifact-only deploy:
  - release ставится в `/opt/sesame-dvr/releases/<build-id>`, active runtime
    переключается через `/opt/sesame-dvr/current`;
  - config/license/state остаются в `/var/lib/sesame-dvr`;
  - исходники, `.git`, Mix/Cargo cache и private keys на сервер не копируются;
  - artifacts сохраняются в приватном license repo в
    `clients/<host>/artifacts/<timestamp>_<commit>_protected_*/`;
  - рядом с artifact сохраняются `artifact.json`, `manifest.json`,
    `sha256.txt`, `license.json` и краткий `README.md`;
  - `artifact.json` является machine-readable contract для installer:
    build id/channel/protected flag, source commit, target OS/arch/OTP,
    обязательные files/checksums, license metadata, SHA256 native NIF и install
    contract version;
  - `manifest.json` остается audit-файлом и фиксирует source commit/date,
    dirty flag, target
    OS/arch/OTP/ERTS, includeErts, protected flag, license id/fingerprint,
    builder image/cache volumes, install paths, services и smoke-result после
    deploy;
- `onvif.mlzone.ru` поставлен через новый packer:
  - source commit: `619725e42e4f395e627c78dc7d259edf1a5ff7ea`;
  - artifact directory:
    `clients/onvif.mlzone.ru/artifacts/2026-05-04T17-58-16Z_619725e42e4f_protected_noerts_ubuntu2404_otp25328_linux_amd64_nif/`;
  - license repo commit: `3057c9c`;
  - post-deploy smoke: 4/4 streams running/writing, 4/4 ONVIF collectors
    running, source files absent, deploy temp cleaned;
- `video-server.freedom1.ru` поставлен через artifact-only deploy:
  - source commit: `1364be627c31e3a62f3e0c37f67af3c1aee7703d`;
  - artifact directory:
    `clients/video-server.freedom1.ru/artifacts/2026-05-05T04-20-03Z_1364be627c31_protected_noerts_otp281_linux_amd64/`;
  - target: no-ERTS OTP/ERTS 28.1/16.1, Linux amd64 NIF built against
    FFmpeg ABI `libavformat58`;
  - post-deploy smoke: `sesame-dvr` и `sesame-dvr-onvif` active,
    system version/streams/history/ONVIF subscriptions ok, license valid,
    `sesame_dvr_native.so` loaded;
  - artifact contract больше не включает `install.smoke.allowFfmpegCli=true`
    в official flow; такой smoke bypass теперь требует явный support/debug env;
- `scripts/deploy-rbt-unprotected.sh` оставлен только как явно согласованный
  throwaway-path для внутреннего стенда. Обычный deploy RBT и customer/protected
  servers должен идти через artifact-only схему.
- есть первый server-side install/update script:
  `scripts/install-protected-artifact.sh`. Он принимает artifact directory или
  tarball, читает `artifact.json` если он есть, проверяет `sha256.txt`,
  artifact SHA/size, source commit и `sesame_dvr_native.so` SHA256, выполняет
  preflight eval license/NIF/version, поддерживает `--preflight-only` без
  backup/systemd/switch, делает backup release/license, переключает
  `/opt/sesame-dvr`, стартует systemd services, выполняет smoke-check,
  записывает install/smoke result в `manifest.json`, сохраняет installed
  artifact contract в `/var/lib/sesame-dvr/installed-artifact-contract.json` и
  чистит временные deploy/test/backup directories после успешного smoke;
- тот же script поддерживает bootstrap mode `--fingerprint-only`: он
  распаковывает artifact во временную директорию, запускает release eval,
  выводит `SesameDvr.HostFingerprint.snapshot()` в JSON или raw format и ничего
  не устанавливает. Для нового сервера это даёт fingerprint без Git/source,
  Mix и Cargo.
- есть local remote wrapper `scripts/deploy-protected-artifact.sh`: он
  доставляет server-side installer и artifact directory через tar-over-ssh и
  запускает удалённый `--fingerprint-only`, `--preflight-only` или full
  `--install` action, после успешного action удаляет загруженный remote
  artifact directory, если не передан `--keep-remote-artifact`.
- есть public trial license server в private license repo и deployment на
  `isdn.sesameware.com`:
  - production placement:
    `https://isdn.sesameware.com/sesame-dvr-license/`;
  - backend слушает `127.0.0.1:18180` за nginx;
  - `POST /v1/activate` и `POST /v1/trials/activate` выпускают signed
    host-bound `license.json`;
  - `GET /v1/licenses/<license-id>/status` дает support/status lookup;
  - raw activation key не хранится в nginx/systemd, в config лежит только hash;
  - текущий trial policy: 60 дней, `customerId=trial`, artifact target
    `{"os":"linux"}` без привязки к одной архитектуре;
  - signing key rotation foundation: config поддерживает `signingKeys`, новые
    license подписываются активным `keyId`, lease renewal подписывается тем же
    `keyId`, который лежит в offline license;
  - есть admin lifecycle foundation:
    `GET /v1/admin/activations`,
    `GET /v1/admin/licenses/<license-id>/audit`,
    `POST /v1/admin/activations/status`;
  - admin HTTP endpoints требуют bearer token, в config хранится только hash;
  - local operator CLI умеет `list-activations`,
    `set-activation-status`, `set-license-expiration`,
    `move-activation-host` и `activation-audit`;
  - `suspended`/`revoked` activation больше не получает lease ни через renew,
    ни через повторный activate для того же key/fingerprint;
  - status changes пишутся в audit log с actor/reason/old/new status;
  - MVP browser portal доступен на `/admin`: password/token login с
    подписанной HttpOnly session cookie, таблица activations/licenses, detail
    panel, audit panel, actions
    active/suspended/revoked;
- опубликован первый static protected artifact bucket:
  - `https://isdn.sesameware.com/sesame-dvr-artifacts/`;
  - `protected/index.json` штатно содержит 4 artifacts: Ubuntu 22.04/24.04 и
    Debian 12/13 для `amd64`; `arm64` artifacts собираются и публикуются
    отдельно по явному запросу;
  - protected index schema сохраняет backward-compatible `artifactJsonUrl` на
    `latest/artifact.json`, но дополнительно публикует versioned registry path
    `protected/<os>-<version>/<arch>/<build-id>/`;
  - public package names приведены к release-style формату
    `sesame-dvr_<build>_<target>_<arch>_protected.tar.gz`;
  - если на builder host есть `zstd`, рядом публикуется optional
    `tar.zst` package; bootstrap/updater умеют выбрать его через
    `--artifact-package-format tar.zst`;
  - versioned registry также публикует experimental `.deb` package
    `sesame-dvr_<build>_<target>_<arch>_protected.deb` с checksum и metadata;
  - все entries в `packages[]` имеют uniform metadata:
    `packageUrl`, `checksumUrl`, `sha256`, `bytes`;
  - текущая матрица собрана от source commit
    `ab34df8bbe9854cd3fec58043d739e1eaeb4436f`;
  - рядом опубликованы `bootstrap-protected-install.sh`,
    `bootstrap-trial-install.sh` и `install-protected-artifact.sh`;
  - public artifacts sanitized: без customer `license.json`, fingerprint,
    AppleDouble/macOS metadata и private keys;
- есть `scripts/publish-protected-artifact-matrix.sh`:
  - собирает matrix artifacts через `scripts/build-protected-artifact.sh`;
  - staging tree формирует под layout
    `protected/<os>-<version>/<arch>/latest/` и versioned
    `protected/<os>-<version>/<arch>/<build-id>/`;
  - генерирует public `protected/index.json`;
  - добавляет package metadata для `tar.gz` и optional `tar.zst`;
  - поддерживает публикацию bootstrap/server-side installer scripts вместе с
    artifacts.
- public trial bootstrap проверен на `rbt.rosintek.net` как customer-like flow:
  - доступ к клиентскому серверу выполнялся напрямую с рабочей машины, без SSH
    jump через `isdn`;
  - текущий server был забэкаплен перед установкой;
  - protected artifact `ubuntu24-amd64` был скачан публичным bootstrap installer;
  - существующий `config.json`/stream settings сохранены;
  - smoke прошёл: service active, protected build, valid trial license,
    API/streams доступны, архив пишет новые segments;
  - временные bootstrap dirs и trial key очищены после установки.
- fingerprint hardening:
  - bootstrap больше не дублирует fingerprint algorithm на Python, а вызывает
    artifact release в режиме `--fingerprint-only`;
  - server-side installer запускает fingerprint/preflight eval от имени
    service user, а не root;
  - runtime algorithm учитывает только host identifier files, которые доступны
    всем на чтение, чтобы fingerprint не зависел от пользователя процесса.
- operator flow для trial keys добавлен в license server:
  - `add-trial-key` генерирует raw activation key, добавляет в config только
    hash/policy и опционально пишет raw key в root-only `0600` файл;
  - `list-activation-keys` показывает policies без raw keys и hashes;
  - `set-license-expiration` пересоздаёт signed offline `license.json` в
    server-side activation record без ручного SQLite;
  - `move-activation-host` переносит существующую activation/license на новый
    host fingerprint, пересоздаёт signed `license.json`, очищает старые
    last-seen/lease telemetry поля и пишет audit;
  - admin portal/API умеет создать customer-specific trial key, показать raw
    key/install command один раз, применить policy без restart service и
    отключить unused activation key;
  - runbook описывает выдачу customer-specific 60-day trial key с
    `maxActivations=1`, revoke/suspend/reactivate, продление срока, перенос
    activation на новый host и signing key rotation;
  - обновлённый script развернут на `isdn.sesameware.com`, service health OK.
- trial activation передаёт в license server install metadata:
  - bootstrap installer name/version;
  - artifact channel/build id;
  - source commit;
  - target OS/arch/distribution;
  - builder profile;
  - artifact URL;
  - license server сохраняет эти поля в SQLite и отдаёт их в support/status
    lookup.
- license renewal передаёт sanitized runtime telemetry:
  - версия/build/channel/target SesameDVR;
  - hostname, uptime, CPU/load, memory;
  - storage summary по DVR/root disks;
  - агрегаты потоков: total/enabled/running/restarting, ingest producer counts,
    ONVIF counts, archive writing/problem counts;
  - RTSP URL, имена потоков, auth token и другие secrets не отправляются;
  - license server сохраняет последний telemetry snapshot и показывает его в
    admin portal.
- runtime/admin update flow MVP:
  - `GET /api/system/update/status` и `POST /api/system/update/check`
    выбирают latest artifact из public protected index под host OS/version/arch;
  - `POST /api/system/update/start` запускает update через минимальный
    privileged systemd one-shot launcher без shell interpolation;
  - `/usr/local/sbin/sesame-dvr-repair` выбирает установленный `buildId` из
    artifact index и переустанавливает его через updater `--repair-current`;
  - installer ставит `/usr/local/sbin/sesame-dvr-update`, root runner,
    one-shot unit, sudoers policy и status/log paths;
  - admin UI показывает dismissible banner при доступной версии, кнопки
    `Проверить`/`Обновить` в `Настройках`, current/target build, host, last
    check, launcher state, exit code, ошибку и tail update log;
  - UI защищён от повторного старта во время running state, а скрытие banner
    сохраняется локально до следующего build id.
  - updater/installer пишут stage status в общий status JSON:
    `resolving`, `downloading`, `preflight`, `installing`, `restarting`,
    `rollback`, `skipped`, `success`, `failed`.
  - public update path проверен на `rbt.rosintek.net`: старый build
    `2764bb9ddf5c-20260506100838Z` обновился до
    `a4cb5971893d-20260506121351Z`, сервис остался `active`, временные
    update/install dirs очищены;
  - systemd one-shot path проверен на уже актуальном build: updater возвращает
    `skipped` с `buildId/detail/exitCode/finishedAt`, а root runner больше не
    перезаписывает этот детальный terminal status общим `success`.
- добавлена config migration command `mix sesame_dvr.config migrate`:
  - читает текущий/указанный config существующим loader-ом;
  - переписывает JSON через canonical `Config.Writer`;
  - поддерживает `--dry-run`, `--check`, `--path` и `--out`;
  - мигрирует старые `rtsp`, `retensionDays`/`eventsRetensionDays`,
    `eventsPollIntervalMs` и legacy bundled `ffmpegInputArgs`, а также
    вычищает уже неиспользуемые SRS/RTMP/membrane keys через writer schema.
- protected runtime больше не подменяет `ingestProducer: "ffmpeg"` на NIF:
  explicit CLI ingest rejected при config startup/reload/update, а
  unprotected/dev режим продолжает поддерживать `ffmpeg`.
- HLS master playlist больше не строит guessed HEVC `hvc1...` из ffprobe
  metadata: для HEVC нужен `hvcC` из init segment, иначе live/archive request
  падает обратно на media playlist без потенциально неверного `CODECS`.
- native license/anchor guard foundation:
  - NIF держит internal license state и capability checks для protected native
    paths в отдельном Rust-модуле `license_guard`;
  - runtime передаёт в NIF raw signed `license.json`, optional
    `license-lease.json`, fingerprint, runtime metadata и compiled public-key
    keyring; новый NIF path сам проверяет canonical JSON подпись, `keyId`,
    срок offline license, lease `validUntil`, fingerprint и artifact
    constraints перед публикацией native capability state;
  - NIF хранит effective license limits и применяет `maxStreams` через
    native active-ingest session counter в `nif_start`, так что protected
    ingest не зависит только от Elixir-side precheck;
  - существующие SegmentIndex NIF functions, HLS media playlist builder и
    finalizer теперь тоже проходят через native capability check
    (`segment_index`/`hls_playlist`, compatibility `archive`/`protected`);
  - добавлены NIF API `license_capabilities`, `anchor_load`, `anchor_status`,
    `anchor_clear`;
  - `anchor_load` проверяет SHA256 файла до перевода anchor state в valid;
  - если runtime metadata содержит `anchor.required=true`, native capability
    checks fail-closed с `anchor_required`, пока anchor не загружен и не
    прошёл checksum check;
  - текущие protected/customer artifacts имеют `anchor.required=false`, поэтому
    поведение действующих установок не меняется.

Ближайший практический долг:

- Документный долг: поддерживать этот TODO как live roadmap после каждого
  installer/license milestone.

Не реализовано:

- CI job/remote builder для protected artifact packer;
- CI job/remote builder для Linux `x86-64` NIF builder;
- full customer self-service download wrapper поверх trial MVP;
- release-grade artifact registry format (`.tar.zst`, `.deb`, versioned names);
- optional signature verification для artifacts;
- per-instance `license_anchor.so`;
- runtime plan/anchor-owned logic для `ffmpeg_nif`, WHEP и MP4 export;
- `.deb`, anchor-aware `sesame-dvr-update`, `sesame-dvr repair` и
  production-grade transactional update для common artifact + anchor.

## Threat model и границы защиты

- Защищаемся от копирования artifacts/config/license между серверами.
- Защищаемся от продления срока лицензии редактированием JSON.
- Защищаемся от отключения проверки через env/config в protected build.
- Защищаемся от простого patch/fallback в Elixir-коде для штатных функций:
  ingest, WebRTC, MP4 export и HLS playlist.
- Повышаем порог обхода native path: без instance-bound `license_anchor.so`
  общий NIF не должен иметь всего алгоритма для нормальной работы
  `SegmentIndex`/HLS/ingest-related paths.
- Не обещаем защиту от полноценного reverse engineering release/NIF, патча
  машинного кода или замены всего приложения сторонней сборкой.

## Phase 0: baseline и packaging-дисциплина

- [x] Зафиксировать naming:
  - runtime app/release: `sesame_dvr`;
  - public product/service name: `Sesame DVR`;
  - install path: `/opt/sesame-dvr`;
  - state path: `/var/lib/sesame-dvr`;
  - systemd units: `sesame-dvr`, `sesame-dvr-onvif`;
  - env prefix: `SESAME_DVR_*`;
  - `protected` build — license required, no source delivery, no unprotected
    fallbacks для защищённых функций;
  - `unprotected` build — только внутренние стенды, отдельный artifact channel.
- [x] Добавить базовую build metadata:
  - branch;
  - commit;
  - commit date;
  - generatedAt;
  - dirty flag.
- [x] Сохранять artifact manifest для ручного protected artifact-only deploy:
  - source repo/branch/commit/commit date/dirty flag;
  - target OS/arch/OTP/ERTS/includeErts;
  - protected flag;
  - license id/fingerprint;
  - install path/state path/services;
  - artifact SHA256/size;
  - `sesame_dvr_native.so` SHA256;
  - smoke-result после deploy.
- [x] Расширить runtime build metadata в `priv/server-version.json`:
  - protected/unprotected flag;
  - license public key id;
  - native NIF SHA/target;
  - target OS/arch.
- [x] Добавить runtime metadata для будущего anchor:
  - anchor ABI/version constraints;
  - required anchor id/version range;
  - explicit NIF ABI/version constraints;
- [x] P0 до registry/installer: сделать локальный protected artifact packer:
  - вход: clean commit, target host, license repo path, target OTP/ERTS,
    includeErts flag, путь к Linux `sesame_dvr_native.so` или предыдущий
    artifact с NIF;
  - сборка идет из `git archive HEAD`, а не из dirty checkout;
  - packer принимает explicit `--channel` и `--build-id`;
  - `scripts/write-version-info.sh` запускается внутри build tree;
  - artifact проходит source-leak check:
    `.git`, `mix.exs`, `lib/**/*.ex`, `test/`, `native/src`, `Cargo.toml`,
    `.rs` не попадают в archive;
  - упаковка идет Linux `tar` внутри Docker без macOS xattrs;
  - packer создает `artifact.json`, `manifest.json`, `sha256.txt`,
    `README.md`, копирует `license.json`/`fingerprint.txt` и сохраняет всё в
    `../SimpleDVR-License-Keys/clients/<host>/artifacts/...`;
  - packer не знает private license key и не подписывает `license.json`;
  - packer блокирует автоматический NIF reuse при изменении native paths, если
    явно не передан `--allow-stale-nif-reuse`;
  - manifest sanitizes source repo URL и не сохраняет credentials/userinfo.
- [ ] Harden packer до CI/production-grade:
  - pin builder image digest или публиковать image в private registry;
  - добавить `--protected/--unprotected` explicit flags, если этот script
    перестанет быть strictly protected-only;
  - [x] добавить dry-run mode: `build-protected-artifact.sh --dry-run`
    печатает JSON build plan без Docker/artifact writes;
  - [x] public license key policy check применяется и в real build, и в
    `--dry-run`: packer по умолчанию сверяет compiled
    `priv/license/sesame-dvr-license-public.pem` с
    `$LICENSE_REPO/public/production/sesame-dvr-license-public.pem`, а
    `--require-license-public-key-id`/`--require-license-public-key-version`
    остаются дополнительными explicit constraints;
  - [x] private builder job wrapper:
    `scripts/run-protected-artifact-builder-job.sh` делает clean guards, lock,
    local job log/summary и вызывает ISDN matrix publisher;
  - [x] builder image identity audit:
    `scripts/prepare-isdn-protected-builder-images.sh` пишет
    `builder-images.lock.json` с image id/repo digest/platform для каждого
    profile;
  - [x] strict builder image identity enforcement через
    `--require-digest-lock`;
  - добавить опциональный upload в registry/bucket.
- [x] Добавить target profile для `video-server.freedom1.ru`:
  - no-ERTS OTP/ERTS 28.1/16.1;
  - отдельный Linux amd64 NIF builder под FFmpeg ABI `libavformat58`;
  - artifact smoke policy `allowFfmpegCli` оставлен только как gated
    support/debug policy через `SESAME_DVR_ALLOW_UNSAFE_ARTIFACT_POLICY=1`;
  - deploy без ручной сборки на сервере клиента.
- [x] Проверить production artifact глубже на наличие source/debug leaks:
  - в artifact не должно быть `.git`, `lib/**/*.ex`, `test/`, `native/src`;
  - для BEAM-файлов проверить, нет ли лишнего debug info/abstract code там, где
    это не нужно для runtime;
- [x] Убрать credential leaks из runtime support logs:
  - `ffmpeg`/`ffmpeg_nif` args, runtime `last_args`, ffmpeg output lines и
    ingest event messages редактируют URL userinfo в виде
    `rtsp://<redacted>@host/...`;
- [x] Отключить BEAM crash dumps в production/protected default:
  - installer-created systemd units ставят `ERL_CRASH_DUMP=/dev/null`;
  - fingerprint/preflight release eval также запускается с
    `ERL_CRASH_DUMP=/dev/null`;
  - diagnostic dump остаётся только explicit operator override во временный
    закрытый путь.
- [x] Ввести первый static download bucket для protected artifacts:
  - `https://isdn.sesameware.com/sesame-dvr-artifacts/`;
  - public `protected/index.json` для выбора artifact по OS/version/arch;
  - sanitized `artifact.json`/`manifest.json` без customer license/fingerprint;
  - bootstrap и server-side installer публикуются рядом с artifacts.
- [x] Собрать и опубликовать первую protected artifact matrix:
  - Ubuntu 22.04 LTS `amd64`;
  - Ubuntu 24.04 LTS `amd64`;
  - Debian 12 bookworm `amd64`;
  - Debian 13 trixie `amd64`;
  - `arm64` profiles есть, но временно не входят в default matrix до появления
    реальных клиентов на этой архитектуре;
  - все artifacts include-ERTS, protected, channel `protected`;
  - public index verified: tarball SHA/size checks match.
- [x] Добавить public `sesame-dvr-update` MVP для protected/static artifacts:
  - wrapper скачивает matching artifact из `protected/index.json`;
  - скачивает свежий `install-protected-artifact.sh`;
  - сравнивает selected `buildId` с установленным
    `/var/lib/sesame-dvr/installed-artifact-contract.json`;
  - по умолчанию запускает installer в `--repair` mode и сохраняет
    config/license/lease/state;
  - поддерживает `--preflight-only`, `--force`, `--keep-work-dir`;
  - bootstrap installer ставит wrapper в `/usr/local/sbin/sesame-dvr-update`;
  - public index содержит `updaterUrl`.
- [x] Довести artifact registry до release-grade формата:
  - [x] versioned registry path рядом с backward-compatible `latest`;
  - [x] release-style package names для public tarball;
  - [x] optional `sesame-dvr_<version>_<target>_<arch>_protected.tar.zst`;
  - [x] installer умеет ставить `tar.gz` и `tar.zst`;
  - [x] bootstrap/updater умеют выбрать package format из index;
  - [x] experimental `sesame-dvr_<version>_<target>_<arch>_protected.deb`;
  - [x] checksum file per package;
  - [x] uniform package metadata: `packageUrl`, `checksumUrl`, `sha256`,
    `bytes`;
  - optional detached signature оставлена как future hardening, не blocker.
- [ ] Optional hardening: подписывать artifacts release-signing key, отдельным
  от license-signing key.
- [x] Installer проверяет checksum до установки.
- [ ] Installer проверяет signature до установки, когда artifact signing будет
  включен для public/external channel.

## Phase 0.5: bootstrap protected build под fingerprint заказчика

Временная схема для первых production/customer install до полноценной
инфраструктуры общего artifact + per-instance `license_anchor.so`.

- [x] Получить host fingerprint через текущий код:
  - `mix sesame_dvr.license fingerprint`;
  - release eval с `SesameDvr.HostFingerprint.snapshot()`.
- [x] Добавить source-less способ получить host fingerprint:
  - bootstrap installer в режиме `fingerprint-only`;
  - artifact распаковывается только во временную директорию;
  - release eval выводит JSON snapshot или raw fingerprint;
  - Git/source, Mix и Cargo на целевом сервере не нужны.
- [x] На нашей trusted build-машине собрать protected server под fingerprint
  первых hosts: `video-server.freedom1.ru`, `rbt.sesameware.com`,
  `onvif.mlzone.ru`.
- [x] Обобщить bootstrap-сборку в repeatable local protected artifact packer:
  - проверка consistency production public license key;
  - existing customer/server `license.json` и `fingerprint.txt` из private
    license repo;
  - source commit/version metadata;
  - protected no-ERTS artifact metadata;
  - startup offline license verification code уже скомпилирован в release.
- [x] Перенести packer в CI/private builder job:
  `scripts/run-protected-artifact-builder-job.sh` можно запускать из cron/CI на
  доверенной машине; сам build/publish остаётся на ISDN builder host.
- [x] Вручную сформировать customer-specific package для текущих первых
  protected hosts:
  - precompiled release;
  - `sesame_dvr_native.so`;
  - signed `license.json`;
  - installer metadata в `artifact.json` и audit metadata в `manifest.json`.
- [x] Сформировать bootstrap customer-specific package автоматически для
  текущей схемы:
  - precompiled release;
  - `sesame_dvr_native.so`;
  - signed `license.json`;
  - installer metadata.
- [ ] Расширить автоматический package после license server:
  - optional initial `license-lease.json`;
  - signed anchor metadata;
  - `license_anchor.so`.
- [x] Пакет не содержит:
  - `.git`;
  - `lib/**/*.ex`;
  - `test/`;
  - `native/src`;
  - Rust/Elixir build scripts, если они не нужны runtime;
  - private keys.
- [x] Вручную выполнить artifact-only deploy на первые protected hosts без
  исходников и локальной сборки проекта.
- [x] Добавить server-side install/update script для готового artifact:
  - принимает artifact directory или tarball;
  - читает и валидирует `artifact.json`, если он есть;
  - проверяет checksum;
  - выполняет preflight license/NIF/version/source commit;
  - поддерживает `--preflight-only` без остановки сервисов и замены release;
  - делает backup;
  - атомарно переключает release directory;
  - запускает service и smoke-check;
  - записывает результат в manifest и сохраняет installed artifact contract;
  - убирает временные directories.
- [x] Добавить local remote wrapper вокруг server-side installer:
  - доставляет artifact directory через tar-over-ssh;
  - доставляет `install-protected-artifact.sh`;
  - требует явного action: `--fingerprint-only`, `--preflight-only` или
    `--install`;
  - удаляет загруженный remote artifact directory после успешного action;
  - не запускает сборку на целевом сервере.
- [x] Добавить public 60-day trial bootstrap wrapper для первого
  self-service потока:
  - `scripts/bootstrap-trial-install.sh` поверх общего
    `scripts/bootstrap-protected-install.sh`;
  - считает fingerprint без исходников/Mix/Cargo;
  - активирует signed trial `license.json` через
    `https://isdn.sesameware.com/sesame-dvr-license/`;
  - скачивает installer + artifact metadata/tarball из
    `https://isdn.sesameware.com/sesame-dvr-artifacts/`;
  - выбирает artifact по `protected/index.json` для Ubuntu/Debian `amd64`
    default matrix; `arm64` можно добавить публикацией явных profiles;
  - штатные protected artifacts собираются как include-ERTS release;
  - вызывает server-side install/update primitive без сборки.
- [x] Прогнать public trial bootstrap на `rbt.rosintek.net` как первый
  clean-machine acceptance test:
  - сделать backup текущего установленного server и systemd/env;
  - отдельно сохранить текущий `config.json` и stream settings;
  - установить через публичный bootstrap installer и trial key;
  - перенести stream settings из backup config;
  - проверить health/license/NIF/streams/archive;
  - откатиться на backup при сбое;
  - очистить временные bootstrap dirs и raw trial key после успешной установки.
- [ ] Обобщить это в full customer self-service download wrapper:
  - проверять optional signature;
  - сохранять `config.json` отдельно от package;
  - запускать health checks;
  - [x] bootstrap поддерживает `--activation-mode customer`, выбор
    `/v1/activate`, `--artifact-channel` и `--license-activation`;
  - [x] license server хранит customer artifact policy в activation key,
    генерирует готовую install-команду и отклоняет активацию с чужим artifact
    channel;
  - [x] добавить bootstrap policy discovery endpoint, чтобы install-команда не
    раскрывала service URL registry/index.
- [ ] Обновления в bootstrap-схеме:
  - при изменении protected code пересобирать весь protected package под тот же
    fingerprint;
  - деплоить новый signed package целиком;
  - rollback откатывает весь package целиком;
  - переход на общий artifact + per-instance anchor оформить как отдельную
    migration.
- [ ] Acceptance criteria:
  - customer server не имеет исходников и toolchain для сборки проекта;
  - package не переносится на сервер с другим fingerprint;
  - license expiry/revocation проверяется runtime-кодом;
  - installer не умеет переключить этот package в unprotected mode.

## Phase 1: installer без сборки на сервере клиента

- [x] Сделать public trial bootstrap wrapper для MVP:

```bash
curl -fsSL https://isdn.sesameware.com/sesame-dvr-artifacts/bootstrap-trial-install.sh | sudo bash -s -- \
  --license-key SDVR-XXXX-XXXX \
  --dvr-root /var/dvr \
  --tmp-dir /var/dvr/tmp
```

- [x] MVP installer responsibilities:
  - определить OS/arch;
  - поставить только runtime-зависимости (`ffmpeg`, `openssl`, `ca-certificates`,
    system libs для NIF);
  - создать user/group `sesame-dvr`;
  - создать `/opt/sesame-dvr`, `/var/lib/sesame-dvr`, `/var/dvr/tmp`;
  - скачать precompiled protected artifact;
  - проверить artifact checksum;
  - распаковать/установить artifact без исходников;
  - поставить systemd units;
  - собрать host fingerprint через release eval/helper;
  - активировать license key на license server;
  - сохранить `/var/lib/sesame-dvr/license.json`;
  - включить service;
  - проверить health endpoint, license status, загрузку `sesame_dvr_native.so`,
    отсутствие fresh license/fingerprint errors в journal;
  - очищать временные build/install/test directories после успешной установки
    или rollback.
- [x] Installer не должен:
  - делать `git clone`;
  - запускать `mix deps.get`, `mix compile`, `cargo build`;
  - хранить private keys;
  - ставить unprotected artifact по protected URL.
- [ ] Production installer responsibilities после MVP:
  - проверить artifact signature, если signing включен;
  - [x] сохранить `/var/lib/sesame-dvr/license-lease.json`, если server выдал
    lease;
  - [x] скачать и проверить персональный `license_anchor.so`, если artifact
    требует anchor;
  - проверить anchor health/status;
  - [x] поддержать customer-specific activation endpoint и artifact contract
    pins в bootstrap;
  - [x] закрыть artifact channel policy на стороне license server;
  - [x] закрыть artifact URL/policy discovery без передачи registry URL в
    install command.
- [x] Добавить repair mode для artifact installer:
  - repair переустанавливает artifact и сохраняет `config.json`,
    `license.json`, `license-lease.json`;
- [x] Добавить uninstall mode:
  - `install-protected-artifact.sh --uninstall` останавливает/disable systemd
    units, удаляет `/opt/sesame-dvr`, update one-shot unit, sudoers rule,
    root runner и `/usr/local/sbin/sesame-dvr-update`;
  - по умолчанию сохраняет `/var/lib/sesame-dvr`, `config.json`,
    `license.json`, online lease state и `/var/dvr/segments`;
  - `--purge-state` явно удаляет state dir;
  - `--purge-archives` явно удаляет только `/var/dvr/segments`, а не весь
    DVR root.
- [ ] Добавить offline install mode для закрытых сетей:
  - local `.deb`/`.tar.zst`;
  - local signed `license.json`;
  - первый lease можно выдать заранее с ограниченным сроком.

## Phase 2: license server и online lease

- [x] Реализовать draft trial license server API:
  - `POST /v1/activate`;
  - `GET /v1/licenses/:id/status` для admin/support.
- [x] Current activation request:
  - license key;
  - fingerprint snapshot;
  - hostname/server label;
  - optional customer/server label.
- [x] Current activation response:
  - signed `license.json`;
  - `licenseId`;
  - `expiresAt`;
  - `existing`, если этот key уже активирован на тот же fingerprint.
- [x] Реализовать базовый online lease renewal API:
  - `POST /v1/lease/renew` выдает signed lease и проверяет fingerprint/status;
  - `POST /v1/deactivate`;
  - revocation/admin endpoints.
- [x] Расширить activation request:
  - build id;
  - Sesame DVR release/build/source metadata;
  - artifact channel/build id;
  - installer version.
- [x] Current activation response:
  - signed short-lived `license-lease.json` с TTL 72 часа;
  - `activationId`;
  - server time;
  - `renewalIntervalSeconds`, сейчас 21600, может меняться server-side.
- [x] Activation/anchor response:
  - [x] activation/lease/status responses license server отдают deterministic
    `anchor.anchorKeySha256`, `anchorId`, ABI/handshake и target metadata,
    когда настроен `anchor.masterSecretHex`;
  - [x] installer/updater запрашивают сборку персонального `license_anchor.so`
    через `/v1/anchor/build`, получают `downloadUrl`/`metadataUrl` и проверяют
    checksum/pin перед установкой.
- [x] Добавить anchor build endpoint:
  - `POST /v1/anchor/build`;
  - вход: activation id, fingerprint, artifact build id, target OS/arch;
  - выход: anchor artifact metadata + `downloadUrl`/`metadataUrl`;
  - artifact signing оставлен как optional future hardening, не MVP-блокер.
- [x] Anchor artifact metadata:
  - `anchorId`;
  - `activationId`;
  - `licenseId`;
  - fingerprint hash;
  - artifact build id/channel;
  - ABI version;
  - target OS/arch;
  - checksum;
  - size/download/metadata URLs;
  - raw master/derived secrets не сохраняются и не отдаются клиенту.
- [x] License payload v1 fields:
  - `schema`;
  - `licenseId`;
  - `serverName`;
  - `fingerprints`;
  - `issuedAt`;
  - `notBefore`;
  - `expiresAt`.
- [x] License payload v2 fields:
  - `customerId`;
  - `features`;
  - `limits`;
  - `keyId`;
  - artifact/channel constraints.
- [x] Lease payload fields implemented in runtime verifier:
  - `schema`;
  - `licenseId`;
  - `fingerprint`;
  - `features`;
  - `limits`;
  - `issuedAt`;
  - `validUntil`;
  - `buildChannel`;
  - `keyId`.
- [x] Future lease server fields:
  - `activationId`;
  - `serverTime`;
  - `minVersion`;
  - `revocationCounter`.
- [x] License server DB/admin lifecycle foundation:
  - raw activation/license key не хранится, только hash;
  - license status: active, suspended, revoked, expired;
  - max activations;
  - activation history;
  - last seen;
  - lease issue history;
  - admin audit log;
  - закрытые admin endpoints и local operator CLI для list/revoke/suspend/
    reactivate/audit.
- [x] Закрытый admin portal MVP:
  - HTTPS, отдельный URL под nginx, доступ только по паролю; на MVP допустим
    nginx basic auth + application session, дальше можно добавить TOTP;
  - не показывать private signing key, raw activation keys и полный
    fingerprint; raw trial key показывается только в момент генерации, как в
    CLI-flow;
  - список всех инстансов/активаций с фильтрами по customer, activation key id,
    license id, статусу, build channel, artifact build id, OS/arch и last seen;
  - карточка инстанса: server name, customer, activation id, license id,
    текущий статус active/suspended/revoked/expired, `issuedAt`, `expiresAt`,
    `lastSeenAt`, `lastLeaseIssuedAt`, `lastLeaseValidUntil`,
    `renewalIntervalSeconds`, lease TTL, fingerprint hash prefix;
  - показывать installer/artifact metadata: bootstrap version, artifact URL,
    channel/build id, source commit, target OS/arch/distribution, builder
    profile, protected flag;
  - показывать доступную runtime/statistics телеметрию из lease renewal:
    версия SesameDVR, hostname, uptime, CPU/load, memory, количество камер,
    storage summary, ingest/ONVIF/archive aggregates;
  - operator actions: создать customer-specific trial key, скопировать install
    command, suspend/revoke/reactivate activation/license, отключить ещё не
    использованный activation key;
  - все operator actions пишут audit log с actor, timestamp, old/new status,
    reason и request metadata;
  - portal должен работать поверх SQLite/API license server, без доступа к
    исходникам SesameDVR и без shell-доступа к клиентским серверам.
- [x] Admin portal follow-up: operator key actions:
  - создать customer-specific trial key из UI;
  - скопировать install command из UI;
  - отключать ещё не использованный activation key из UI;
- [x] Admin portal follow-up: runtime/statistics telemetry:
  - `POST /v1/lease/renew` принимает sanitized telemetry snapshot;
  - SQLite хранит последний telemetry snapshot и время получения;
  - portal показывает hostname, uptime, cameras, archive, load, memory,
    storage summary;
- [x] Admin portal follow-up: auth hardening:
  - browser portal меняет admin token/password на подписанную HttpOnly session
    cookie через `/v1/admin/session`;
  - bearer/header auth сохранён для CLI/support scripts;
  - deployed на `isdn.sesameware.com`, `/v1/admin/session` health OK.
- [x] Поддержать revocation:
  - revoked license больше не получает lease;
  - revoked activation больше не получает lease;
  - protected runtime переходит в blocked state после grace period.
- [x] Поддержать key rotation foundation:
  - `keyId` в license/lease уже используется;
  - runtime содержит public-key keyring
    `priv/license/sesame-dvr-license-public-keys.json`;
  - verifier выбирает public key по `payload.keyId`;
  - keyring поддерживает aliases и `revokedAt` для старых ключей;
  - license server config поддерживает `signingKeys` и подписывает lease тем же
    `keyId`, что offline license.

## Phase 3: LicenseGuard в Elixir runtime

- [x] Базовая startup-проверка offline license:
  - читает `license.json`;
  - проверяет подпись;
  - проверяет expiry/notBefore;
  - проверяет host fingerprint;
  - падает при invalid license, если файл есть или license required.
- [x] Добавить `SesameDvr.LicenseGuard` GenServer.
- [x] Responsibilities:
  - читать `license.json` и `license-lease.json`;
  - проверять offline license подпись/expiry/fingerprint;
  - держать current license status в memory;
  - отдавать status для admin UI/API.
- [x] Online renewal responsibilities:
  - renew lease по расписанию, используя server-provided
    `renewalIntervalSeconds` после первого ответа;
  - сохранять последний successful renewal/server time и next attempt;
  - детектить rollback локального времени;
  - пушить status в native license state.
- [x] Local lease grace policy:
  - `lease.validUntil` + configurable grace, например 24-72 часа;
  - после grace: blocked state.
- [x] Online renewal grace policy:
  - короткая network ошибка не останавливает DVR;
  - после последнего successful lease renewal применяется тот же grace window.
- [x] Blocked state:
  - остановить ingest;
  - запретить WebRTC WHEP;
  - запретить MP4 export;
  - запретить HLS playlist generation;
  - оставить admin license screen, logs и limited status.
- [x] Protected build должен игнорировать попытку отключить обязательную
  лицензию через env/config.
- [x] Admin UI:
  - license status;
  - expiresAt;
  - lease validUntil;
  - last successful renewal;
  - activationId;
  - кнопка renew now;
  - понятные ошибки invalid/expired/revoked/network.

## Phase 4: native license guard в NIF

- [x] Добавить Rust-модуль `license_guard`.
- [x] NIF API:
  - [x] `license_load(license_json, lease_json, fingerprint_json)` с native
    signature verification для raw signed license/lease JSON;
  - [x] `license_status()`;
  - [x] `license_capabilities()`;
  - [x] `anchor_load(path_or_bytes)` MVP с file path + SHA256 check;
  - [x] `anchor_status()`;
  - [x] protected internal `require_capability(capability)`.
- [x] NIF сам проверяет:
  - canonical JSON signature;
  - `keyId`;
  - license expiry/notBefore;
  - lease `validUntil` + grace;
  - fingerprint match;
  - artifact channel/build/target constraints;
  - feature capability;
  - `maxStreams` limit для native ingest session reservation.
- [x] Protected NIF functions не доверяют строке `"ok"` или bool для нового
  runtime path: после загрузки raw signed JSON они проверяют internal native
  state. Старый `license_load_guard(valid, ...)` оставлен как compatibility
  fallback для старых NIF/dev context без raw files.
- [x] Native state должен быть invalid by default до успешного `license_load`.
- [x] Native protected capabilities должны быть inactive до успешной загрузки
  compatible anchor, если runtime metadata требует anchor; ABI/SHA/key
  compatibility anchor проверяется до install switch и в runtime guard.
- [ ] Добавить/нормализовать capability names:
  - [x] `ffmpeg_ingest` с compatibility alias `ffmpeg_nif`;
  - [x] `webrtc_whep` с compatibility alias `webrtc`;
  - [x] `mp4_export`;
  - [x] `segment_index` с compatibility aliases `archive`/`protected`;
  - [x] `hls_playlist`;
  - [x] `jpeg_preview`.
- [x] Добавить tests для подписи/expiry/fingerprint/features на Rust side:
  - valid signed payload accepted;
  - tampered signed payload rejected;
  - expired payload rejected;
  - fingerprint mismatch rejected.
- [x] Обновить Elixir tests с fake signed license/lease fixtures:
  - valid license/lease публикует capabilities в NIF;
  - native guard применяет offline и lease-override `maxStreams`;
  - tampered signed payload отвергается native guard с `invalid_signature`;
  - invalid fingerprint/expired lease остаются blocked через effective status.

## Phase 4.5: per-instance functional `license_anchor.so`

Цель: сделать anchor не только проверкой лицензии, а обязательной частью
runtime-алгоритма. Общий NIF без anchor должен уметь стартовать и отдавать
диагностику, но critical paths должны либо отказываться работать, либо работать
некорректно без функционального вклада anchor.

- [x] Создать отдельный crate/library для anchor foundation:
  - `native/license_anchor`;
  - маленький codebase без runtime dependencies;
  - `cdylib` со стабильным C ABI foundation;
  - metadata JSON write API;
  - challenge-response write API;
  - per-instance constants вшиваются через compile-time env.
- [ ] Довести anchor foundation до production ABI:
  - [x] заменить placeholder FNV challenge-response на HMAC-SHA256
    challenge-response foundation;
  - [x] metadata содержит `handshake` и `anchorKeySha256`, без публикации
    compile-time secret;
  - [x] добавить local `scripts/build-license-anchor.sh` для repeatable
    per-instance build с compile-time constants;
  - [x] общий NIF/license server должен pin-ить expected `anchorKeySha256`:
    - [x] common NIF strict `anchor_load` path читает anchor metadata через
      exported ABI и проверяет expected `anchorKeySha256`;
    - [x] license server activation/anchor response должен отдавать expected
      `anchorKeySha256`;
  - [x] добавить explicit exported symbol names/ABI version export checks в
    local builder;
  - [x] добавить Linux amd64 builder path через
    `scripts/build-license-anchor-linux-amd64.sh`;
  - [x] зафиксировать deterministic build flags для выбранного target:
    `CARGO_INCREMENTAL=0`, fixed fallback `SOURCE_DATE_EPOCH`, release
    codegen-units=1, strip symbols, panic=abort, path remap и stable
    install-name/SONAME;
  - [x] добавить optional reproducibility checker:
    `scripts/check-license-anchor-reproducible.sh` строит anchor дважды из
    чистых Cargo target dirs и сравнивает SHA256 outputs.
- [ ] Anchor вшивает:
  - allowed fingerprint hash;
  - activation id;
  - license id;
  - build id/channel constraints;
  - ABI version;
  - notBefore/expiresAt или policy id;
  - obfuscated constants/tables для runtime algorithms.
- [x] Общий protected NIF загружает anchor через `dlopen`/platform equivalent.
- [ ] Anchor ABI должен быть не `is_valid()`, а functional vtable:
  - `anchor_metadata()`;
  - `anchor_init(build_id, fingerprint, license, lease)`;
  - `anchor_capabilities()`;
  - `segment_index_normalize_entries_batch(...)`;
  - [x] `segment_index_finalize_ranges_batch(...)`;
  - [x] `hls_playlist_finalize_batch(...)`;
  - `ingest_timestamp_plan(...)`;
  - `codec_sample_plan(...)`.
- [ ] Handshake:
  - общий NIF генерирует challenge;
  - anchor использует instance constants и license/lease payload;
  - общий NIF проверяет response;
  - handshake повторяется периодически, а не только на старте.
- [ ] Functional dependency rules:
  - результат anchor должен реально использоваться в critical path;
  - нельзя свести anchor к bool, который легко заменить stub'ом;
  - anchor вызывается на границах plan/batch, а не на каждый packet/frame;
  - общий NIF должен кэшировать plan/result и использовать его в hot loop без
    повторного перехода в anchor;
  - fallback на Elixir implementation разрешён только dev/unprotected builds.
- [ ] Performance guard:
  - не делать тяжелую crypto-проверку на каждый packet;
  - не делать `dlopen`/symbol lookup/lock allocation в hot path;
  - не дергать anchor из per-packet/per-frame ingest loop;
  - не дергать anchor из per-sample WebRTC broadcast loop;
  - per-segment anchor calls допустимы только после benchmark и только для
    дешевого byte parser / pack operation;
  - предпочтительны batched APIs: один вызов на batch segment paths, range set,
    playlist или stream/session plan;
  - для hot ingest лучше получать session plan и использовать его локально.
- [ ] Hot path budget:
  - `derive_runtime_plan_key`: per stream/session/export start, low risk;
  - [x] `hls_playlist_finalize_batch`: per playlist response, low/medium risk;
  - `segment_index_normalize_entries_batch`: per segment batch, medium risk;
  - [x] `segment_index_finalize_ranges_batch`: per range request/hour batch,
    medium risk;
  - RTP timestamp unwrap или codec adaptation per packet/sample не переносить в
    anchor на первом этапе.
- [x] Installer сохраняет anchor:
  - поддержаны входы `--anchor-metadata` и `--anchor-so`;
  - anchor сохраняется в `/var/lib/sesame-dvr/anchors/<anchor-id>.json/.so`;
  - current symlink-и:
    `/var/lib/sesame-dvr/current_anchor.so`,
    `/var/lib/sesame-dvr/license_anchor.so`,
    `/var/lib/sesame-dvr/current-anchor.json`,
    `/var/lib/sesame-dvr/installed-anchor.json`;
  - owner `sesame-dvr`, mode `0640`/`0750`;
  - SHA256 из `anchor.json` проверяется до установки;
  - rollback installer'а откатывает current anchor symlink-и и metadata.
- [ ] Update flow:
  - [x] при preflight common artifact загружать staged `license_anchor.so`
    через NIF из target release и проверять SHA256, `anchorKeySha256` и ABI до
    переключения release;
  - [x] при missing/incompatible anchor updater автоматически запрашивает новый
    anchor у license server;
  - [x] rollback installer'а откатывает common artifact и current anchor
    symlink-и согласованно;
  - [x] перейти от swap `/opt/sesame-dvr` к versioned atomic layout
    `/opt/sesame-dvr/releases/<build-id>` + `current` symlink.
- [ ] Acceptance criteria:
  - protected NIF без anchor не запускает critical capabilities;
  - anchor от другого fingerprint/build id rejected;
  - замена anchor на stub без functional algorithms ломает compatibility tests;
  - overhead anchor path не виден на production CPU в пределах noise.

## Phase 5: SegmentIndex core в NIF

Цель первой NIF-миграции: получить CPU/RSS benefit без изменения внешнего API
и без полного переписывания OTP orchestration.

- [ ] Снять baseline на production:
  - BEAM reductions/sec;
  - `SegmentIndex` reductions/sec;
  - `beam.smp` OS CPU;
  - p95/p99 latency `live_entries` и `entries_in_range`;
  - RSS before/after;
  - размер snapshot и время save/load.
- [x] Добавить synthetic fixtures + benchmark harness:
  - `scripts/segment-index-benchmark.exs`;
  - генерирует tmp archive fixture без production данных;
  - меряет initial refresh, `live_entries`, `entries_in_range`, `ranges`,
    process reductions и memory;
  - запускается через `mix run --no-start scripts/segment-index-benchmark.exs`.
- [ ] Выделить pure core boundary:
  - timestamp parsing;
  - storage layout recognition;
  - segment entry normalize;
  - range building;
  - live window selection;
  - archive range selection;
  - apply segment path batch;
  - apply hour replacement;
  - snapshot encode/decode candidate.
- [ ] Разделить SegmentIndex native core на common NIF и functional anchor part:
  - common NIF держит resource/state, bulk data structures и public NIF API;
  - anchor отвечает за небольшой, но значимый кусок normalization/range glue;
  - без anchor native core не должен проходить compatibility tests;
  - [x] первый functional boundary добавлен: guarded `SegmentIndex` range path
    финализирует duration через anchor export
    `sesame_anchor_segment_index_finalize_range_durations_us`, common
    `*_core_*` path остается unguarded для dev/benchmark fallback;
  - [x] range boundary переведён на batch ABI: один anchor call на пачку
    ranges, не per-entry и не per-range.
- [x] Сначала перенести pure functions:
  - [x] `DVR.Timestamps.parse_segment_filename/1` через common NIF без
    license guard;
  - [x] `DVR.StorageLayout.segment_entry_from_relative/1` через common NIF без
    license guard;
  - [x] `DVR.RangeBuilder.from_entries/2` через common NIF без license guard;
  - [x] hot path `apply_segment_path`: `segment_entry_from_path` через common
    NIF без license guard, guarded API оставлен для capability tests.
- [x] Выбрать первый anchor-owned boundary для SegmentIndex:
  - segment path normalization policy;
  - compact entry pack/unpack salt/version;
  - duration inference edge rules;
  - [x] final range boundary normalization для guarded range API.
- [ ] SegmentIndex anchor вызовы делать batch-oriented:
  - не вызывать anchor отдельно на каждый entry при массовом архивном запросе;
  - batch normalize для `pending_segment_paths`;
  - [x] batch finalize для guarded `ranges`;
  - [ ] batch finalize для `entries_in_range`/playlist boundaries после переноса
    этих paths в native resource;
  - измерить overhead batch boundary отдельно от основного native core.
- [ ] Ввести Rust compact entry representation:
  - start unix;
  - duration;
  - layout enum;
  - relative path intern/id;
  - init id;
  - flags.
- [ ] Спроектировать native resource per camera:
  - `segment_index_new(camera_name, dvr_root, segment_duration)`;
  - `segment_index_apply_paths(resource, relative_paths)`;
  - `segment_index_replace_hour(resource, hour_key, entries)`;
  - `segment_index_live_entries(resource, window)`;
  - `segment_index_entries_in_range(resource, from, to)`;
  - `segment_index_ranges(resource)`;
  - `segment_index_latest(resource)`;
  - `segment_index_snapshot(resource)`.
- [ ] На первом этапе оставить GenServer в Elixir:
  - timers;
  - watcher events;
  - reconciliation scheduling;
  - logging/profiling;
  - process supervision.
- [ ] NIF calls:
  - CPU-heavy pure compute — DirtyCpu;
  - filesystem scanning/snapshot IO, если переносим позже — DirtyIo.
- [ ] Сохранить fallback на Elixir implementation только для dev/unprotected.
  Protected build должен использовать NIF path.
- [ ] Сделать compatibility tests:
  - одна и та же fixture camera archive;
  - Elixir core vs NIF core output byte-for-byte или structurally equal;
  - live HLS playlist equal;
  - archive playlist equal;
  - gaps/ranges equal;
  - deletion/replacement scenarios.
- [x] Сделать production A/B flag:
  - `SESAME_DVR_SEGMENT_INDEX_BACKEND=elixir|native`;
  - для protected target default `native`;
  - legacy `SESAME_DVR_SEGMENT_INDEX_NATIVE=0|1` сохранён как fallback;
  - убрать/закрыть fallback после стабилизации.
- [ ] Acceptance criteria:
  - `SegmentIndex` reductions/sec падает минимум на 50%;
  - p99 `entries_in_range` не хуже текущего;
  - no archive gaps/regressions на known fixtures;
  - native path fails closed без compatible anchor в protected mode;
  - no NIF crash за 24h soak на production-like сервере.

## Phase 6: protected runtime functions через NIF license check

- [ ] `ffmpeg_nif producer`:
  - [x] `nif_start` требует capability `ffmpeg_ingest`;
  - ingest session plan частично получается из anchor;
  - candidates для anchor-owned logic: timestamp normalization plan,
    codec/sample adaptation policy, HEVC parameter-set repair policy;
  - anchor не вызывается из per-packet `av_read_frame`/write loop; hot loop
    использует заранее вычисленный plan;
  - [x] protected build не fallback'ится на CLI `ffmpeg` при license/native
    unavailable error и игнорирует config override `ingestProducer=ffmpeg`;
  - errors должны быть понятными: `license_required`, `license_expired`,
    `license_lease_expired`, `feature_disabled`, `max_streams_exceeded`.
- [ ] `WebRTC WHEP`:
  - [x] `nif_webrtc_whep_offer` требует capability `webrtc_whep`
    или compatibility alias `webrtc`;
  - [x] native license/capability refusal мапится в HTTP 403 `License blocked`,
    а не в generic WHEP 503;
  - codec sample adaptation для WebRTC должен зависеть от anchor plan;
  - anchor plan создаётся при session/track setup или keyframe boundary, а не
    на каждый broadcast sample;
  - [x] session creation refused без valid native license state;
  - close/list sessions можно оставить доступными для cleanup/status.
- [ ] `MP4 export`:
  - [x] `nif_export_mp4` требует capability `mp4_export`;
  - [x] protected build не использует CLI fallback при license/capability/native error;
  - dev/unprotected runtime сохраняет CLI fallback для отладки и локальных
    окружений без native export.
- [ ] `HLS playlist core`:
  - [x] live/archive media playlist generation использует native checked core;
  - [x] native finalizer требует capability `hls_playlist`/`archive`, когда
    native license state загружен;
  - [x] playlist finalization использует anchor при `anchorRequired=true`;
  - [x] gap/discontinuity line emission использует native core;
  - gap/discontinuity duration normalization использует native core/anchor;
  - anchor вызывается batch на весь playlist/range, а не отдельно на каждую
    строку playlist;
  - [x] protected build не имеет простого Elixir-only fallback при missing/error
    native HLS builder; fallback остаётся только для dev/unprotected runtime.
- [ ] `JPEG preview`:
  - опционально защищать capability `jpeg_preview`;
  - низкий priority, потому что preview не основная ценность продукта.

## Phase 7: installer/update integration

- [x] `.deb` package MVP:
  - `sesame-dvr-protected`;
  - systemd units;
  - tmpfiles.d;
  - default env;
  - postinst health checks: release binary exists, systemd daemon-reload,
    enable primary service, restart/check active when license already exists;
  - package includes update/license/support helpers under `/usr/sbin`;
  - package intentionally does not embed customer license or activation key.
- [x] `sesame-dvr-update` MVP для текущего static protected flow:
  - выбирает artifact из public index по OS/version/arch;
  - скачивает artifact contract/tarball/checksum/manifest и installer;
  - пропускает уже установленный `buildId`, если не передан `--force`;
  - запускает `install-protected-artifact.sh --repair`;
  - поддерживает `--preflight-only`.
- [x] `sesame-dvr-update` anchor-aware production command:
  - [x] static updater перед скачиванием тяжелого artifact проверяет текущий
    runtime `/api/system/license` и fail-closed, если API явно сообщает
    invalid/expired/missing license;
  - [x] production anchor-aware updater перед запросом anchor проверяет lease:
    если `license-lease.json` отсутствует или истекает меньше чем через час,
    делает `POST /v1/lease/renew` и staging-сохраняет новый
    `license-lease.json`/`license-renewal.json` для installer'а;
  - [x] определить, нужен ли новый `license_anchor.so`;
  - [x] запросить у license server новый anchor при missing/incompatible
    current anchor;
  - [x] скачать и проверить новый anchor по SHA256;
  - [x] `--preflight-only` также запрашивает staged anchor, чтобы проверить ту
    же пару main artifact + anchor без переключения сервиса;
  - [x] скачать artifact contract/tarball/sha256/manifest из registry;
  - [x] проверить artifact checksum через protected installer;
  - [x] artifact signature оставлен как optional future hardening;
  - [x] switch current release, switch current anchor, restart service и rollback
    on failed health check выполняет `install-protected-artifact.sh`.
- [x] Runtime update check/status API:
  - `GET /api/system/update/status`;
  - `POST /api/system/update/check`;
  - читает artifact index, выбирает artifact по host OS/version/arch;
  - сравнивает latest `buildId` с текущим `Version.info().buildId`;
  - возвращает `current`, `available`, `unsupported_host`,
    `unknown_current` или `error`;
  - не запускает shell update из runtime process.
- [x] SesameDVR Admin UI для обновлений:
  - использовать runtime update check/status API;
  - если доступна новая версия, сверху в admin UI показывается dismissible
    banner с кратким описанием версии и кнопкой `Обновить`;
  - скрытие banner по крестику сохраняется локально, но новая версия или новый
    update state снова может показать banner;
  - в разделе `Настройки` есть действия `Проверить обновления` и `Обновить`;
  - UI показывает last check time, current build id, target build id, channel,
    краткую ошибку и ссылку на последние строки update log;
  - запуск update требует admin session/management token и защищён от двойного
    старта;
  - frontend не выполняет shell-команды напрямую, а вызывает runtime API,
    который уже управляет `sesame-dvr-update`/production updater.
- [x] Детализировать update stage statuses:
  - updater runner должен писать в status JSON этапы `resolving`,
    `downloading`, `preflight`, `installing`, `restarting`, `rollback`,
    `skipped`, `success`, `failed`;
  - admin UI читает `launcher.state`/`launcher.logTail` и показывает stage,
    даже пока systemd unit активен.
- [x] Privileged update launcher для runtime API:
  - systemd one-shot unit или отдельный root helper для
    `/usr/local/sbin/sesame-dvr-update`;
  - минимальная sudoers/polkit policy только на этот unit/helper;
  - runtime API запускает update job без shell interpolation;
  - status/log читается из root-owned state/log path с безопасными правами.
- [x] Admin UI update launch controls:
  - `POST /api/system/update/start` уже есть, подключить его к кнопке
    `Обновить`;
  - во время running state блокировать повторный запуск;
  - показывать `launcher.status`, `launcher.systemd`, `launcher.state` и
    `launcher.logTail` в настройках.
- [x] Update plan resolution:
  - [x] static updater строит `sesame-dvr-update-plan-v1` после загрузки
    target `artifact.json` и пишет его в
    `/var/lib/sesame-dvr/update/plan.json` и общий update status JSON;
  - [x] plan читает current `installed-artifact-contract.json`,
    `installed-artifact-manifest.json`, target main metadata,
    текущий `license-lease.json` и optional current anchor metadata;
  - [x] plan определяет `packageMode`:
    `customer-specific-full-build` для текущего full artifact flow или
    `common-artifact-plus-anchor`, если target artifact требует anchor;
  - [x] updater больше не fail-closed на missing/incompatible anchor: он
    запрашивает `/v1/anchor/build`, скачивает `license_anchor.so` и передаёт
    его installer'у;
  - [x] installer выполняет offline ABI compatibility check main artifact <->
    anchor: staged anchor загружается через NIF из target release до
    переключения release.
- [x] Anchor update classes:
  - updater пишет `anchor.updateClass`/`decision.updateClass` в
    `/var/lib/sesame-dvr/update/plan.json`;
  - `customer-specific-full-build`: обновлять весь package под fingerprint
    заказчика, без отдельного anchor lifecycle;
  - `anchor-patch-same-abi`: можно заменить только anchor;
  - `backward-compatible-anchor-abi`: новый main artifact может работать со
    старым anchor, но использует новые функции при наличии;
  - `breaking-main-anchor-pair`: обновлять только pair
    `main artifact + per-instance anchor`.
- [x] Atomic layout:

```text
/opt/sesame-dvr/releases/<build-id>/
/opt/sesame-dvr/current -> /opt/sesame-dvr/releases/<build-id>/
/var/lib/sesame-dvr/anchors/<anchor-id>.so
/var/lib/sesame-dvr/current_anchor.so -> /var/lib/sesame-dvr/anchors/<anchor-id>.so
```

  - [x] installer ставит release в `/opt/sesame-dvr/releases/<build-id>` и
    переключает `/opt/sesame-dvr/current`;
  - [x] installer оставляет compatibility symlink `/opt/sesame-dvr/bin` для
    старых unit-файлов, а новые unit-файлы пишутся на `current/bin`;
  - [x] rollback восстанавливает предыдущий install root из backup, включая
    legacy pre-versioned layout.

- [ ] Transactional update flow:
  - [x] stage target main artifact в новый release dir;
  - [x] stage target anchor в anchors dir;
  - [x] проверить checksum main artifact и anchor
    (`sha256.txt` + `anchor.sha256`);
  - [ ] optional signature verification для artifacts, если позже вернём
    signing hardening;
  - [x] выполнить offline compatibility check main<->anchor в installer
    preflight;
  - [x] переключить main release symlink `/opt/sesame-dvr/current`;
  - [x] переключить оба symlink;
  - [x] рестартовать service;
  - [x] выполнить health checks;
  - [x] commit: оставить новые symlink;
  - [x] rollback: вернуть старый main symlink и старый anchor symlink.
- [x] License server для обновлений:
  - по `activationId/licenseId + buildId + arch + anchorAbi` выдаёт
    совместимый anchor;
  - хранит историю выданных anchor builds в activation audit как
    `anchor_build`/`anchor_reuse`;
  - умеет повторно выдать тот же anchor для repair из filesystem cache;
  - не выдаёт anchor для revoked/expired/suspended license;
  - возвращает понятную ошибку, если artifact требует новый license plan или
    unsupported target.
- [x] `sesame-dvr repair`:
  - отдельный helper `scripts/sesame-dvr-repair.sh`;
  - updater поддерживает `--repair-current`: выбирает установленный `buildId` из
    artifact index и не превращает repair в upgrade на latest;
  - переустанавливает current main artifact через `--force`;
  - повторно скачивает compatible anchor, если target artifact его требует;
  - сохраняет `config.json`, `license.json`, `license-lease.json`;
  - не трогает архив.
- [x] Rollback constraints:
  - rollback installer'а возвращает old main artifact и old compatible anchor
    symlink-и;
  - lease/license не откатываются по умолчанию;
  - для explicit support procedure есть `--rollback-license-state`;
  - если rollback main требует старый anchor ABI, используется предыдущий
    staged/current anchor symlink из backup.
- [x] Support multiple servers:
  - installer/update/bootstrap поддерживают `--install-profile`:
    `standard`/`protected`, `rbt`/`rosintek`, `video-server`, `onvif`;
  - profile задаёт per-server defaults для `/var/dvr/tmp`, state dir, dvr root,
    install dir и service names;
  - ручные CLI overrides остаются доступными и применяются в порядке аргументов.
- [x] Health checks после install/update:
  - [x] `/api/system/version`;
  - [x] `/api/system/status`;
  - [x] license status;
  - [x] NIF loaded;
  - [x] `sesame_dvr_native.so` ABI/version;
  - [x] optional anchor metadata and `license_anchor.so` file check, если
    anchor уже установлен;
  - [x] native/runtime `anchor loaded` API через `anchor_status`;
  - [x] native/runtime `license_anchor.so` ABI/SHA/key через `anchor_status`;
  - [x] installer smoke проверяет `/api/system/license.license.anchor`, если
    anchor установлен;
  - [x] installer smoke проверяет native `license_capabilities()` через
    `/api/system/license.license.native.capabilities`.

## Phase 8: documentation и operational playbooks

- [x] `INSTALL-PROTECTED.ru.md`:
  - one-line trial install;
  - current local artifact install/preflight/fingerprint-only modes;
  - activation через bootstrap/license server;
  - online lease renewal через support helper;
  - migration from source deploy;
  - uninstall;
  - support diagnostics;
  - troubleshooting.
- [x] License server runbook:
  - issue key;
  - revoke key;
  - extend expiration;
  - move activation to new host;
  - rotate signing key.
- [x] Support diagnostics:
  - [x] `sesame-dvr license status` через
    `scripts/sesame-dvr-license.sh status`;
  - [x] `sesame-dvr license renew` через
    `scripts/sesame-dvr-license.sh renew`;
  - [x] `sesame-dvr license fingerprint` через
    `scripts/sesame-dvr-license.sh fingerprint`;
  - [x] bootstrap trial install ставит helper как
    `/usr/local/sbin/sesame-dvr-license`;
  - [x] protected artifact registry публикует helper/support scripts рядом с
    bootstrap, installer, updater и repair helper;
  - [x] standalone safe support bundle script:
    `scripts/sesame-dvr-support-diagnostics.sh`;
  - [x] bootstrap trial install ставит bundle helper как
    `/usr/local/sbin/sesame-dvr-support-diagnostics`;
  - [x] bundle excludes raw `license.json`, `license-lease.json`,
    `config.json`, private keys and archive media;
  - [x] bundle includes sanitized runtime API snapshots, systemd status,
    journal tail, update plan/status, installed artifact metadata, installed
    anchor metadata and anchor `.so` file/sha256 summary;
  - [x] best-effort redaction for RTSP/HTTP URL credentials and bearer tokens.
- [ ] Update existing docs:
  - [x] `README.ru.md`;
  - [x] `INSTALL-ELIXIR.ru.md`;
  - [x] `docs/deploy-runbook.ru.md`;
  - [ ] `docs/performance-optimization-todo.ru.md` после старта
    `SegmentIndex` NIF work.

## Suggested implementation order

- [x] 1. Зафиксировать rename/naming `SesameDvr` / `sesame-dvr` /
  `SESAME_DVR_*`.
- [x] 2. Реализовать базовую offline host-bound license и Mix task
  `sesame_dvr.license`.
- [x] 3. Сделать repeatable source-less protected artifact packer:
  - clean `git archive HEAD`;
  - release;
  - `sesame_dvr_native.so`;
  - public key;
  - no `.git`, `mix.exs`, `lib/**/*.ex`, `test/`, `native/src`;
  - strip/check protected app BEAM without `Abst`/`Dbgi` debug chunks;
  - manifest/checksum/license copy;
  - xattrs stripped/disabled.
- [x] 4. Сделать bootstrap protected full-build package под fingerprint первых
  заказчиков, чтобы первые install не требовали локальной сборки и исходников.
- [x] 5. Сделать server-side install/update CLI поверх готового artifact:
  - принять artifact directory или tarball;
  - проверить checksum;
  - выполнить preflight license/NIF/version/source commit;
  - поддержать `--preflight-only`;
  - сделать backup;
  - атомарно переключить release;
  - запустить service и smoke-check;
  - записать результат в manifest;
  - убрать временные directories.
- [x] 6. Добавить local remote wrapper для доставки и запуска installer:
  - tar-over-ssh upload artifact и server-side installer;
  - explicit action `--fingerprint-only`, `--preflight-only` или `--install`;
  - cleanup uploaded remote artifact directory после success;
  - без сборки на целевом сервере.
- [x] 7. Добавить строгий `artifact.json` contract:
  - build id/channel/protected flag;
  - target OS/arch/OTP/includeErts;
  - обязательные files/checksums;
  - NIF ABI/version;
  - install contract version.
- [x] 8. Расширить runtime build metadata:
  - `buildId`, `channel`, `protected`;
  - target OS/arch/OTP/ERTS;
  - native NIF SHA/target;
  - license public key id/version/SHA256.
- [ ] 9. Harden packer до production-grade:
  - protected/unprotected mode flags, если нужен общий packer для обоих
    channels;
  - [x] public license key id/version/public key policy check;
  - [x] dry-run build plan для проверки expensive build inputs;
  - [x] CI/private builder job;
  - [x] private builder image digest audit;
  - [x] strict private builder image digest enforcement.
- [x] 10. Добавить bootstrap installer mode `fingerprint-only`.
- [x] 11. Добавить checksum verification для artifacts.
- [ ] 11a. Добавить optional signature verification для artifacts, если
  включаем release-signing hardening.
- [x] 12. Добавить license status API/UI без online lease: status, fingerprint,
  licenseId, expiresAt, error reason.
- [x] 13. Расширить license payload до v2: `customerId`, `features`, `limits`,
  `keyId`, artifact/channel constraints.
- [x] 14. Сделать installer, который ставит precompiled artifact и не запускает
  `mix`/`cargo` на сервере клиента.
- [x] 15. Реализовать Elixir `LicenseGuard` с online lease-ready статусом.
- [x] 16. Реализовать license server draft/trial activation.
  - draft trial activation server поднят на `isdn.sesameware.com`;
  - raw activation key хранится вне git, в config лежит hash.
- [x] 16a. Добавить signed lease renewal.
- [x] 16e. Добавить revocation/admin activation lifecycle поверх lease renewal.
- [x] 16f. Добавить закрытый admin portal MVP на `isdn.sesameware.com` для
  инстансов, лицензий, lease status/statistics и operator-действий.
- [x] 16g. Расширить admin portal: trial key generation, install command copy,
  disabled activation keys.
- [x] 16h. Добавить runtime/statistics telemetry ingest и отображение в portal.
- [x] 16b. Собрать и опубликовать public protected artifact matrix на `isdn`.
- [x] 16c. Прогнать clean-machine public trial install на `rbt.rosintek.net` с
  backup текущего server и переносом stream settings.
- [x] 16d. Сделать operator flow/runbook для trial keys.
- [x] 16e. Harden public installer до production-grade health/repair/error flow.
  - bootstrap печатает понятные activation errors с HTTP/error/message;
  - server-side installer поддерживает `--repair`;
  - rollback восстанавливает config/env/installed-artifact metadata, а
    license/lease откатывает только через explicit `--rollback-license-state`;
  - smoke проверяет `/api/system/license` и fresh license/fingerprint journal
    errors.
- [x] 17. Реализовать Rust `license_guard`, anchor loader и native capability
  checks.
  - Rust `license_guard` и signed raw license/lease load реализованы;
  - anchor loader проверяет SHA256, exported ABI metadata и
    `anchorKeySha256`;
  - native capability checks подключены к FFmpeg ingest, WHEP, MP4/JPEG,
    SegmentIndex, HLS playlist builder/finalizer и native limits;
  - HLS media playlist core подключён к native checked builder для live/archive
    HTTP path; public Elixir builder оставлен как dev/internal fallback;
  - HLS finalizer проходит через native capability/anchor boundary.
- [x] 18. Реализовать anchor build service/API.
  - на license server добавлен `POST /v1/anchor/build`: проверяет активную
    license/fingerprint/build target, деривит per-instance anchor secret,
    запускает configured builder и публикует `license_anchor.so` + `anchor.json`;
  - derived secret передаётся builder'у через `SESAME_DVR_ANCHOR_SECRET_HEX`, а
    не через argv, и не попадает в `anchor.json`/API response;
  - текущий production target endpoint-а: Linux amd64;
  - bootstrap/updater подключены к endpoint-у: скачивают anchor рядом с common
    artifact, проверяют SHA256 и передают installer'у;
  - installer сохраняет anchor в state/runtime path и откатывает symlink-и при
    rollback.
- [x] 19. Создать fixtures и benchmark harness для `SegmentIndex`.
- [x] 20. Перенести pure `SegmentIndex` hot functions в Rust без license guard.
- [x] 21. Подключить native backend под feature flag и сравнить с Elixir output.
- [ ] 22. Провести production A/B SegmentIndex native vs Elixir.
  - [x] Добавить repeatable runner `scripts/segment-index-backend-compare.sh`
    для synthetic A/B и compatibility summary.
  - [x] Запустить synthetic runner на production-like сервере:
    `rbt.rosintek.net`, Ubuntu 24.04 x86_64, 10000 segments, 200 iterations.
    Compatibility совпала (`totalCount`, `ranges`, `entriesArray`).
    Initial refresh: `4402 ms` Elixir -> `497 ms` native. `ranges` p99:
    `15968 us` -> `11653 us`. Process memory after benchmark:
    `4.7 MB` -> `2.1 MB`. `live_entries`/`entries_in_range` в этом synthetic
    steady-state не ускорились, поэтому pure native core полезен для bulk
    refresh/range/memory, но не закрывает основной per-segment runtime CPU.
  - [ ] Снять live-service CPU/RSS baseline на production workload:
    BEAM reductions/sec, `SegmentIndex` reductions/sec, `beam.smp` OS CPU,
    RSS, archive latency p95/p99, no NIF crash/rollback за soak window.
- [ ] 23. Разделить SegmentIndex native core на common NIF + functional anchor
  boundary, пока с dev/test anchor.
  - [x] Первый boundary: protected guarded range API требует загруженный anchor
    при `anchorRequired=true` и вызывает anchor-функцию final duration
    normalization; common core остается без license guard.
  - [x] Range boundary переведён на batch ABI через
    `sesame_anchor_segment_index_finalize_range_durations_us`.
  - [x] HLS playlist boundary добавлен: common NIF вызывает anchor export
    `sesame_anchor_hls_playlist_tag_write` и добавляет per-instance HMAC comment
    к live/archive master/media playlist только при `anchorRequired=true`.
  - [ ] Следующий шаг: batch ABI для list finalization и затем перенос
    `entries_in_range`/playlist boundary в native resource.
- [x] 24. Закрыть `ffmpeg_nif producer`, `WHEP`, `MP4 export`,
  `HLS playlist core` native capability checks.
  - [x] protected ingest path принудительно выбирает `ffmpeg_nif` и fail-closed
    при missing native ingest вместо CLI fallback;
  - [x] native WHEP offer закрыт native capability check
    `webrtc_whep`/`webrtc`;
  - [x] protected MP4 export fail-closed при license/capability/native error
    вместо CLI `ffmpeg` fallback;
  - [x] HLS media playlist builder/finalizer закрыты native capability check;
  - [x] protected HLS web path fail-closed при missing/error native builder.
- [x] 25. Убрать protected CLI/source-build bypass paths из официального
  production channel.
  - [x] public bootstrap trial installer больше не прокидывает
    `--skip-smoke`, `--skip-checksum`, `--allow-ffmpeg-cli`;
  - [x] updater больше не принимает/прокидывает smoke/CLI bypass flags;
  - [x] direct protected installer принимает unsafe bypass flags только при
    `SESAME_DVR_ALLOW_UNSAFE_INSTALLER_FLAGS=1`;
  - [x] artifact smoke policy `allowFfmpegCli` игнорируется installer'ом без
    явного support/debug env;
  - [x] legacy source-build `deploy-rbt-unprotected.sh` выключен по умолчанию
    и требует `SESAME_DVR_ENABLE_UNPROTECTED_RBT_DEPLOY=1`.
- [x] 26. Добавить одноразовую config migration command перед удалением
  legacy config fallbacks.
  - [x] `mix sesame_dvr.config migrate --path ...` переписывает config через
    canonical writer schema;
  - [x] `--check` подходит для audit/CI перед удалением fallback keys;
  - [x] `--dry-run` показывает итоговый JSON без записи.
- [x] 27. Убрать silent protected mapping `ingestProducer: "ffmpeg"` -> NIF.
  - [x] protected startup/reload/update rejected explicit CLI ingest;
  - [x] direct selector call в protected runtime тоже fail-closed с ошибкой;
  - [x] unprotected/dev `ffmpeg` path сохранён.
- [x] 28. Убрать guessed HEVC codec string из HLS master playlist.
  - [x] `hvc1...` берётся только из `hvcC` init segment metadata;
  - [x] при missing/invalid `hvcC` master playlist не строится;
  - [x] live/archive controllers сохраняют media playlist fallback.
