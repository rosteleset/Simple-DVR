# `SesameDvr.Boot`

Файл: `lib/sesame_dvr/boot.ex`

GenServer, который выполняет начальную DVR boot-подготовку после старта
supervision tree: создаёт storage directories, запускает storage audit/migration,
ставит startup cleanup, стартует камеры и пишет событие boot completion.

## Публичные функции

### `start_link(opts)`

Параметры:

- `opts` - параметры child spec; в текущей реализации не используются.

Запускает GenServer под именем `SesameDvr.Boot` с пустым state.

## Callback-функции

### `init(state)`

Параметры:

- `state` - initial state, переданный из `start_link/1`.

Сразу отправляет себе сообщение `:boot` и возвращает `{:ok, state}`.

### `handle_info(:boot, state)`

Параметры:

- `:boot` - внутренний сигнал запуска boot-процедуры.
- `state` - текущий state GenServer.

Читает config из `Config.Store`, вычисляет writable roots, чистит benchmark
директории, проверяет базовое storage, запускает catalog audit и startup scan
expired hours. Затем для каждой камеры создаёт camera directories и вызывает
`Camera.Manager.ensure_started/1`. В конце пишет info-log и event log о
завершении boot.

## Внутренние функции

### `log_start_result(camera_name, result)`

Параметры:

- `camera_name` - техническое имя камеры.
- `result` - `:ok` или `{:error, reason}` от `Manager.ensure_started/1`.

Для `:ok` ничего не делает. Для ошибки пишет warning в `EventLogStore` с
причиной, что runtime камеры не был запущен во время boot.

### `ensure_boot_storage!(scope, config, result)`

Параметры:

- `scope` - `:base` или `{:camera, camera_name}`.
- `config` - `%SesameDvr.Config{}`.
- `result` - `:ok` или `{:error, reason}` от storage ensure-функции.

Для `:ok` возвращает `:ok`. Для ошибки строит человекочитаемое сообщение,
логирует его как error и поднимает `RuntimeError`, останавливая boot.

### `storage_boot_failure_message(scope, config, reason)`

Параметры:

- `scope` - область ошибки: base или camera.
- `config` - `%SesameDvr.Config{}`.
- `reason` - storage error reason.

Для `{:mkdir_failed, path, reason}` формирует подробное сообщение с path,
scope и volume context. Для остальных причин формирует generic boot failure.

### `scope_context(scope)`

Параметры:

- `scope` - `:base` или `{:camera, camera_name}`.

Возвращает пустую строку для base scope или `camera=<name>` для camera scope.

### `volume_context(config, path)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `path` - путь, для которого ищется volume.

Находит storage volume, root которого содержит `path`, и возвращает
`volume=<id> root=<root>` для diagnostic message. Если volume не найден,
возвращает пустую строку.

### `start_storage_catalog_audit(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Находит enabled volumes с legacy global catalog и запускает миграцию каждого
volume через `migrate_legacy_storage_catalog/1`.

### `enqueue_startup_expired_hour_deletes(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Вызывает `StartupExpiredHourScan.enqueue_expired_hour_deletes/1`. Любые
исключения и throws ловятся и превращаются в warning event, чтобы boot мог
продолжиться.

### `cleanup_ingest_archive_benchmark_dirs(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Вызывает `ArchiveStorage.cleanup_ingest_archive_benchmark_dirs/1`. Ошибка
логируется warning-ом, но не останавливает boot.

### `migrate_legacy_storage_catalog(volume)`

Параметры:

- `volume` - storage volume struct/config.

Запускает `LegacyGlobalCatalogMigration.migrate_volume/2` с
`compression_level: 0`. Ошибки и исключения пишутся в `EventLogStore` как
warning с volume id/root.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
