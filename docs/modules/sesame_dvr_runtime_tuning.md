# `SesameDvr.RuntimeTuning`

Файл: `lib/sesame_dvr/runtime_tuning.ex`

Модуль описывает runtime tuning API для UI/API: собирает snapshot доступных
настроек, валидирует изменения, применяет их к env/app env/live GenServer state,
умеет откатывать runtime-изменения и сохранять отличающиеся значения в startup
env-файл.

## Основные области настроек

Модуль группирует fields в секции: diagnostics, stream runtime, Native IO
Gateway, direct archive, retention scheduler, DeleteQueue, ArchiveCatalogQueue,
Retention IndexMutationQueue, CameraIndexMaterializer, VolumeIndexMaterializer,
CameraIndexDirtyJournal, DiskIoScheduler lanes и несколько cache-секций.

## Публичные функции

### `snapshot()`

Параметры: нет.

Собирает runtime snapshot для UI/API. Возвращает map с:

- `persisted: false` - runtime tuning не является persisted state само по себе.
- `resetAvailable` - есть ли сохранённые originals для rollback.
- `sections` - секции с полями, значениями, source и hint-ами.
- `stats` - текущие stats зависимых процессов.

### `update(params)`

Параметры:

- `params` - map payload-а runtime tuning. Может быть map секций напрямую или
  map с ключом `"values"`/`:values`.

Нормализует изменения, валидирует field/value пары, применяет изменения и
post-apply hooks. При успехе пишет event log `runtime_tuning_changed` и
возвращает `{:ok, snapshot()}`. Для не-map payload возвращает
`{:error, :invalid_runtime_tuning_payload}`.

### `reset()`

Параметры: нет.

Откатывает все runtime changes, сохранённые в `@originals_key` persistent term:
env vars, app env и live state. После отката применяет live config для Native IO
Gateway/direct archive, очищает originals и пишет event log
`runtime_tuning_reset`. Возвращает `{:ok, snapshot()}`.

### `persist_startup(opts \\ [])`

Параметры:

- `opts` - keyword options.

Сохраняет текущие runtime настройки в startup env-файл. Поддерживаемые options:

- `:env_file` - явный путь env-файла. Если не задан, используется
  `SESAME_DVR_ENV_FILE` или `Path.join(SesameDvr.state_dir(), "sesame-dvr.env")`.

Функция строит startup plan из текущего snapshot, удаляет старые строки этих
env-переменных из файла, пишет только значения, которые надо сохранить, и
возвращает `{:ok, %{runtimeTuning: snapshot, startupConfig: result}}`.

## Snapshot helpers

### `section_snapshot(section, stats)`

Параметры:

- `section` - spec секции из `@sections`.
- `stats` - map stats зависимых процессов.

Преобразует section spec в UI/API representation: берёт `:id`, `:title`,
`:description`, добавляет field snapshots и помечает секцию unavailable, если
все поля unavailable.

### `field_snapshot(section_id, spec, stats)`

Параметры:

- `section_id` - строковый id секции.
- `spec` - field spec.
- `stats` - map stats.

Собирает описание одного поля: key/label/min/max/values, hint, startup env name,
тип и текущее значение/source.

### `maybe_put_startup_env_name(field, section_id, spec)`

Параметры:

- `field` - map field snapshot.
- `section_id` - строковый id секции.
- `spec` - field spec.

Если для поля есть startup env name, добавляет `:startupEnvName`; иначе
возвращает field без изменений.

### `field_hint(section_id, key)`

Параметры:

- `section_id` - строковый id секции.
- `key` - key поля.

Ищет hint в `@field_hints`. При наличии возвращает `:hint` и
`:hintI18nKey`; иначе `%{}`.

### `field_value(section_id, spec, stats)`

Параметры:

- `section_id` - строковый id секции; часть clauses его не использует.
- `spec` - field spec с `:apply`.
- `stats` - map stats.

Возвращает `%{value: ..., source: ...}` для поля. Есть четыре основных режима:

- `apply: :env` - читает env var, затем app env, затем default.
- `apply: :app_env` - читает app env, затем env var, затем default.
- `apply: {:state, server}` - читает значение из stats конкретного GenServer.
- `apply: {:disk_io_lane, lane}` - читает значение из stats lane DiskIoScheduler.

Unavailable stats превращаются в `source: "unavailable"` и optional error.

### `state_stats(stats, server)`

Параметры:

- `stats` - map stats snapshot.
- `server` - module atom зависимого GenServer.

Возвращает stats для известных servers: `DeleteQueue`, `Scheduler`,
`ArchiveCatalogQueue`, `IndexMutationQueue`, `CameraIndexMaterializer`,
`CameraIndexDirtyJournal`, `VolumeIndexMaterializer`, `DiskIoScheduler`.
Для неизвестных servers возвращает `nil`.

### `snapshot_field_value(spec, value)`

Параметры:

- `spec` - field spec.
- `value` - значение из stats.

Если поле имеет `limit_zero_unbounded: true`, преобразует `:infinity` и
`"unbounded"` в `0` для UI. Остальные значения возвращаются без изменений.

### `disk_io_lane_stats(stats, lane)`

Параметры:

- `stats` - map stats snapshot.
- `lane` - atom lane DiskIoScheduler.

Возвращает stats нужной lane из `stats.diskIoScheduler.lanes` или unavailable
map, если DiskIoScheduler unavailable.

### `maybe_put_section_unavailable(section, fields)`

Параметры:

- `section` - section map.
- `fields` - список field snapshots.

Если все поля секции имеют source `unavailable`, добавляет
`status: "unavailable"` и, при наличии, reason.

### `maybe_put_unavailable_reason(section, reason)`

Параметры:

- `section` - section map.
- `reason` - binary reason или другое значение.

Добавляет `:unavailableReason`, если reason является binary.

## Validation and normalization

### `normalize_changes(params)`

Параметры:

- `params` - map payload-а update.

Достаёт values из `"values"`/`:values` или использует весь payload, нормализует
section aliases и превращает nested map в список `{section_id, key, value}`.
Пустой список даёт `{:error, :empty_runtime_tuning_changes}`.

### `normalize_section_id(section_id)`

Параметры:

- `section_id` - atom/string id или alias секции.

Ищет section id в `@section_aliases`. Возвращает `{:ok, normalized_id}` или
`{:error, :unknown_runtime_tuning_section}`.

### `validate_changes(changes)`

Параметры:

- `changes` - список `{section_id, key, raw_value}`.

Для каждого изменения ищет field spec и нормализует value по типу. Возвращает
`{:ok, validated_changes}` или ошибку с неизвестным field/invalid value.

### `field_spec(section_id, key)`

Параметры:

- `section_id` - строковый id секции.
- `key` - key поля.

Ищет field spec в `@sections`. Возвращает spec или `nil`.

### `normalize_value(spec, value)`

Параметры:

- `spec` - field spec с типом.
- `value` - raw value из API.

Нормализует значение по `spec.type`:

- `:integer` - через `parse_integer/1`, с проверкой `min`/`max`.
- `:number` - через `parse_number/1`, с проверкой `min`/`max`.
- `:boolean` - через `normalize_bool/1`.
- `:enum` - строковое значение должно входить в `spec.values`.

При ошибке возвращает `{:error, :invalid_runtime_tuning_value}`.

## Applying runtime changes

### `apply_changes(changes)`

Параметры:

- `changes` - validated changes.

Группирует изменения по `spec.apply` и применяет их как env changes, app env
changes, DiskIoScheduler lane changes или GenServer state changes.

### `apply_post_changes(changes)`

Параметры:

- `changes` - validated changes.

Если менялась секция `nativeIoGateway`, вызывает live apply Native IO Gateway.
Если менялась секция `directArchive`, вызывает live apply direct archive.

### `apply_env_change(change)`

Параметры:

- `change` - map `%{spec: spec, value: value}`.

Сохраняет original env var, пишет новое значение в `System.put_env/2`, при
необходимости mirror-ит app env и применяет live change.

### `apply_app_env_change(change)`

Параметры:

- `change` - map `%{spec: spec, value: value}`.

Сохраняет original app env, пишет новое значение через `Application.put_env/3`
и применяет live change.

### `maybe_mirror_app_env_change(spec, value)`

Параметры:

- `spec` - field spec.
- `value` - новое значение.

Если `spec.mirror_app_env == true`, сохраняет original app env и пишет туда
то же значение. Иначе возвращает `:ok`.

### `maybe_apply_live_change(spec, value)`

Параметры:

- `spec` - field spec.
- `value` - новое значение.

Поддерживает два live apply режима:

- `{:state, server, state_key}` - сохраняет original state и вызывает
  `server.update_runtime/2`.
- `{module, function}` - вызывает `apply(module, function, [value])`.

Если live apply не задан, возвращает `:ok`.

### `apply_native_io_gateway_live_config()`

Параметры: нет.

Собирает текущие env-field значения из `@native_io_gateway_fields` и передаёт
их в `FFmpegIngest.configure_native_io_gateway/1`, чтобы runtime atomics в
native слое совпали с UI/env значениями.

### `apply_direct_archive_live_config()`

Параметры: нет.

Собирает текущие env-field значения из `@direct_archive_fields` и передаёт их в
`FFmpegIngest.configure_direct_archive/1`.

### `current_env_field_value(spec)`

Параметры:

- `spec` - env-backed field spec.

Читает env var поля или default, парсит значение как snapshot value и повторно
валидирует. При невалидном значении возвращает default.

### `remember_live_state_original(server, state_key)`

Параметры:

- `server` - GenServer module atom.
- `state_key` - key в state.

Если original для state key ещё не сохранён и процесс запущен, читает state
через `:sys.get_state/2` и сохраняет original в persistent term. Ошибки
игнорируются.

### `apply_disk_io_lane_changes(lane, changes)`

Параметры:

- `lane` - atom lane DiskIoScheduler.
- `changes` - validated changes для lane.

Читает state DiskIoScheduler, сохраняет originals lane limits и вызывает
`DiskIoScheduler.update_runtime/2` с `%{lane_limits: %{lane => updates}}`.

### `apply_state_changes(server, changes)`

Параметры:

- `server` - GenServer module atom.
- `changes` - validated state changes.

Специализированные clauses применяют изменения к разным runtime processes:

- `DiskIoScheduler` - через `DiskIoScheduler.update_runtime/2`.
- `ArchiveCatalogQueue` - через `ArchiveCatalogQueue.update_runtime/2`.
- `IndexMutationQueue` - берёт originals из stats и вызывает
  `IndexMutationQueue.update_runtime/2`.
- `DeleteQueue` - берёт originals из stats, отдельно сохраняет
  `:max_workers_source`, вызывает `DeleteQueue.update_runtime/2`.
- `CameraIndexMaterializer` и `VolumeIndexMaterializer` - берёт originals из
  stats и вызывает `update_runtime_async/1`.
- `Scheduler` - читает state и вызывает `Scheduler.update_runtime/2`.
- fallback - читает state и патчит его через `:sys.replace_state/2`.

Если процесс не запущен, возвращает
`{:error, {:runtime_tuning_process_not_running, server}}`.

### `apply_state_values(state, server, changes)`

Параметры:

- `state` - текущий GenServer state.
- `server` - GenServer module atom.
- `changes` - validated changes.

Кладёт каждое новое значение в state по `spec.state_key` и вызывает
`maybe_mark_runtime_source/3`.

### `maybe_mark_runtime_source(state, server, state_key)`

Параметры:

- `state` - текущий state.
- `server` - GenServer module atom.
- `state_key` - изменяемый key.

Для `DeleteQueue` и `:max_workers` дополнительно ставит
`:max_workers_source` в `:runtime`; для остальных случаев возвращает state без
изменений.

### `delete_queue_max_workers_source(stats)`

Параметры:

- `stats` - map stats DeleteQueue.

Достаёт `maxWorkersSource` из atom-key или string-key stats и превращает строку
в atom. Если source отсутствует, возвращает `nil`.

## Restore helpers

### `restore_env(env_name, value)`

Параметры:

- `env_name` - имя env var.
- `value` - original value или `nil`.

Если original value был `nil`, удаляет env var. Если binary - восстанавливает
через `System.put_env/2`.

### `restore_app_env(key, value)`

Параметры:

- `key` - app env key.
- `value` - `:error` или `{:ok, original_value}`.

Для `:error` удаляет app env key, для `{:ok, value}` восстанавливает значение.

### `restore_state(server, state_key, value)`

Параметры:

- `server` - GenServer module atom.
- `state_key` - state key или DiskIoScheduler lane tuple.
- `value` - original value.

Восстанавливает live state. Специализированные clauses используют native API
процессов: `ArchiveCatalogQueue.update_runtime/2`,
`IndexMutationQueue.update_runtime/2`, `update_runtime_async/1` у materializers,
`DeleteQueue`/`Scheduler.update_runtime/2`, `DiskIoScheduler.update_runtime/2`.
Fallback clause патчит state через `:sys.replace_state/2`, если процесс жив.

### `maybe_restore_scheduler_enabled_from_config(originals)`

Параметры:

- `originals` - map сохранённых originals.

Если менялся env/app env scheduler enabled, но state Scheduler не был сохранён,
переустанавливает `Scheduler.enabled` из текущего config/env.

### `scheduler_enabled_from_config()`

Параметры: нет.

Возвращает итоговое значение scheduler enabled из app env
`:retention_scheduler_enabled` и env var
`SESAME_DVR_RETENTION_SCHEDULER_ENABLED`.

### `env_enabled?(name)`

Параметры:

- `name` - имя env var.

Отсутствующая env var считается enabled. Значения `0`, `false`, `FALSE`, `no`,
`NO` считаются disabled.

## Startup persistence helpers

### `startup_env_plan(snapshot)`

Параметры:

- `snapshot` - map runtime tuning snapshot.

Проходит по всем section fields и строит `{env_names, entries, skipped}`:
список управляемых env names, entries для записи и skipped-поля.

### `startup_env_plan_field(section_id, field, stats, acc)`

Параметры:

- `section_id` - строковый id секции.
- `field` - field snapshot.
- `stats` - stats snapshot.
- `acc` - accumulator `{env_names, entries, skipped}`.

Решает, нужно ли включать field в startup env plan. Unavailable поля попадают
в skipped, persisted поля - в entries.

### `startup_field_persisted?(section_id, spec, field, stats)`

Параметры:

- `section_id` - строковый id секции.
- `spec` - field spec.
- `field` - field snapshot.
- `stats` - stats snapshot.

Определяет, надо ли сохранять поле в env-файл. Для
`deleteQueue.max_workers` учитывает `maxWorkersSource`; для остальных полей
сохраняет runtime/env/app_env источники или значения, отличающиеся от startup
default.

### `startup_default_value?(section_id, spec, value)`

Параметры:

- `section_id` - строковый id секции.
- `spec` - field spec.
- `value` - текущее значение.

Сравнивает значение с startup default, если default известен.

### `startup_default(section_id, spec)`

Параметры:

- `section_id` - строковый id секции.
- `spec` - field spec.

Возвращает `{:ok, default}` из `spec.default`, `@delete_queue_defaults` или
`@state_startup_defaults`. Если default не найден, возвращает `:error`.

### `values_equal?(spec, left, right)`

Параметры:

- `spec` - field spec.
- `left` - первое значение.
- `right` - второе значение.

Для number-полей сравнивает значения после `parse_number/1`; для остальных
использует `==`.

### `startup_env_name(section_id, spec)`

Параметры:

- `section_id` - строковый id секции.
- `spec` - field spec.

Возвращает env var name для startup persistence. Использует явный
`spec.env_name`, special cases для retention/delete/archive/materializer
секций, generic `env_name_for/1` для `apply: :env` и `RuntimeEnv.env_name/1`
для `apply: :app_env`. Если поле нельзя сохранить в env, возвращает `nil`.

### `startup_env_file_path(opts)`

Параметры:

- `opts` - keyword options.

Возвращает путь startup env-файла: `opts[:env_file]`,
`SESAME_DVR_ENV_FILE` или `<state_dir>/sesame-dvr.env`.

### `read_optional_file(path)`

Параметры:

- `path` - путь файла.

Читает файл. Если файла нет, возвращает `{:ok, ""}`. Другие ошибки
возвращаются как `{:error, {:read_startup_env_failed, path, reason}}`.

### `write_startup_env_file(path, current, env_names, entries)`

Параметры:

- `path` - путь env-файла.
- `current` - текущее содержимое файла.
- `env_names` - список env vars, которыми управляет runtime tuning.
- `entries` - entries для записи.

Удаляет старые строки управляемых env vars, добавляет новые entries, пишет
tmp-файл, ставит mode `0640` и атомарно rename-ит его в `path`.

### `filter_startup_env_lines(data, env_name_set)`

Параметры:

- `data` - содержимое текущего env-файла.
- `env_name_set` - `MapSet` env names, которые надо удалить/перезаписать.

Возвращает `{kept_lines, removed_keys}`.

### `startup_env_line_key(line)`

Параметры:

- `line` - строка env-файла.

Возвращает env key из строки вида `KEY=` или `export KEY=`.
Пустые строки и комментарии дают `nil`.

### `startup_env_line(entry)`

Параметры:

- `entry` - map `%{name: name, value: value}`.

Возвращает строку `NAME='quoted value'`.

### `trim_trailing_blank_lines(lines)`

Параметры:

- `lines` - список строк.

Удаляет пустые строки в конце списка.

### `env_quote(value)`

Параметры:

- `value` - значение env var.

Возвращает shell-safe single-quoted значение, экранируя одиночные кавычки.

## Stats and source helpers

### `stats_snapshot()`

Параметры: нет.

Собирает stats от Scheduler, DeleteQueue, ArchiveCatalogQueue,
IndexMutationQueue, CameraIndexMaterializer, CameraIndexDirtyJournal,
VolumeIndexMaterializer и DiskIoScheduler через `safe_call/1`.

### `safe_call(fun)`

Параметры:

- `fun` - zero-arity function.

Выполняет функцию и ловит exits/throws/errors, возвращая unavailable map с
reason вместо падения snapshot.

### `unavailable_reason(reason)`

Параметры:

- `reason` - exit/error reason.

Для `{:noproc, {GenServer, :call, _}}` возвращает `"process_not_running"`.
Остальные reasons форматирует через `inspect/1`.

### `env_name_for(key)`

Параметры:

- `key` - atom/string key.

Возвращает generic env var name `SESAME_DVR_<UPPERCASE_KEY>`.

### `env_source(env_name, value)`

Параметры:

- `env_name` - имя env var.
- `value` - текущее значение.

Если env var менялась в текущем runtime и отличается от original, возвращает
`"runtime_env"`, иначе `"env"`.

### `app_env_source(key, value)`

Параметры:

- `key` - app env key.
- `value` - текущее значение.

Если app env менялся в текущем runtime, возвращает `"runtime_app_env"`, иначе
`"app_env"`.

### `state_source(server, state_key)`

Параметры:

- `server` - GenServer module atom.
- `state_key` - key live state.

Если state key менялся runtime tuning-ом, возвращает `"runtime_state"`, иначе
`"state"`.

## Parsing helpers

### `parse_for_snapshot(spec, value)`

Параметры:

- `spec` - field spec.
- `value` - raw env/app env value.

Парсит значение для snapshot по типу поля. При ошибке integer/number parse
возвращает исходное значение; enum `nil` превращает в `"default"`.

### `normalize_snapshot_value(spec, value)`

Параметры:

- `spec` - field spec.
- `value` - parsed value.

Для enum `nil` возвращает `"default"`, остальные значения возвращает без
изменений.

### `parse_integer(value)`

Параметры:

- `value` - integer, binary или другое значение.

Integer возвращает как `{:ok, value}`. Binary парсится через
`Integer.parse/1`. Невалидные значения дают `:error`.

### `parse_number(value)`

Параметры:

- `value` - integer, float, binary или другое значение.

Integer превращается в float-like number, float возвращается как есть, binary
парсится через `Float.parse/1`. Невалидные значения дают `:error`.

### `normalize_bool(value)`

Параметры:

- `value` - boolean-like значение.

True-значения: `true`, `1`, `"1"`, `"true"`, `"TRUE"`, `"yes"`, `"YES"`,
`"on"`, `"ON"`. False-значения: `false`, `0`, `"0"`, `"false"`, `"FALSE"`,
`"no"`, `"NO"`, `"off"`, `"OFF"`. Остальные значения возвращаются как есть.

### `env_value(value)`

Параметры:

- `value` - значение для записи в env.

Boolean превращает в `"1"` или `"0"`, остальные значения - через
`to_string/1`.

## Original tracking and logging

### `remember_original(key, value)`

Параметры:

- `key` - tuple ключа original value.
- `value` - original value.

Если original для key ещё не сохранён, кладёт его в persistent term
`@originals_key`.

### `originals()`

Параметры: нет.

Возвращает map сохранённых originals из persistent term или `%{}`.

### `log_changes(event, changes)`

Параметры:

- `event` - имя события event log.
- `changes` - validated changes.

Пишет warning event `"Runtime tuning changed"` с source `"system"` и списком
изменённых section/key/value.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
