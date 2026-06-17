# `SesameDvr.DiskIoScheduler`

Файл: `lib/sesame_dvr/disk_io_scheduler.ex`.

`DiskIoScheduler` - GenServer-координатор BEAM-side IO permits. Он ограничивает
одновременные операции по lane и volume, поддерживает weighted fairness между
lane-ами, учитывает archive-write pressure, собирает статистику wait/run/rate и
выдаёт её Dashboard/API через cached ETS snapshot.

В текущей архитектуре модуль также является мостом к native storage-pressure
слою: для metadata/delete/background lane-ов он может брать permit в
`NativeIoGateway`, чтобы BEAM index/delete IO не обходил backpressure native
archive writes.

## Публичный API

### `start_link`

Параметры: `opts \\ []`.

Запускает GenServer. Из `opts` берёт имя процесса, глобальные лимиты, параметры
rate-window, период cached stats refresh и lane overrides.

### `run`

Параметры: `lane`, `volume`, `fun`, `opts \\ []`.

Выполняет `fun.()` под permit для `lane` и `volume`. Если scheduler не запущен
или отключён, выполняет функцию fail-open. `opts` поддерживает `:scheduler`,
`:timeout`, `:metrics`/`:metric`, `:native_gateway`,
`:native_gateway_bytes`.

### `stats`

Параметры: `_timeout \\ 5_000`.

Возвращает cached snapshot основного scheduler-а. Не делает blocking call в
GenServer hotpath: если scheduler не запущен, возвращает stopped stats, если
cache ещё не готов - compact `cache_miss` stats.

### `stats_for`

Параметры: `name`, `timeout \\ 5_000`.

Синхронно читает stats у scheduler-а с указанным registered atom name. Нужен для
тестов/нестандартных экземпляров.

### `record`

Параметры: `lane`, `volume`, `metrics`, `opts \\ []`.

Асинхронно добавляет внешнюю metric sample в scheduler stats без acquire/release
permit. Используется native ingest/archive write path, который сам управляет
своими permits, но должен попадать в общую Disk IO статистику.

### `update_runtime`

Параметры: `updates`, `timeout \\ 2_000`.

Применяет runtime-настройки к основному scheduler-у: enabled state, global
limits и per-lane limits. Возвращает `:ok` или `{:error, reason}`.

## GenServer lifecycle и callbacks

### `init`

Параметры: `opts`.

Инициализирует state: флаги enabled, global limits, lane configs, waiters,
active permits, grant counters, stats maps, rate buckets и archive pressure map.
Сразу пишет первый cached stats snapshot и планирует periodic refresh.

### `handle_call`

Параметры: `message`, `from`, `state`.

Обрабатывает синхронные вызовы:

- `{:acquire, request}` - выдаёт permit сразу или ставит waiter в очередь.
- `:stats` - строит свежий stats snapshot.
- `{:update_runtime, updates}` - применяет runtime tuning и пробует выдать
  ожидающие permits.

Если scheduler disabled, acquire отвечает `:disabled`.

### `handle_cast`

Параметры: `message`, `state`.

Обрабатывает async события: external metric `:record`, отмену waiter-а,
release permit-а после завершения операции. После release/cancel пытается
выдать queued permits.

### `handle_info`

Параметры: `message`, `state`.

Обрабатывает monitor `:DOWN` для процессов-владельцев permits/waiters и
периодический `:refresh_stats_cache`.

## Cached stats

### `stopped_stats`

Параметры: нет.

Возвращает public stats для ситуации, когда scheduler не запущен.

### `cache_miss_stats`

Параметры: нет.

Возвращает lightweight public stats для running scheduler-а, у которого ещё нет
ETS snapshot.

### `cached_stats`

Параметры: `name`, `pid`.

Читает ETS entry `{name, pid, stats}` и возвращает stats только если cached pid
совпадает с текущим процессом scheduler-а.

### `write_cached_stats`

Параметры: `state`, `stats \\ nil`.

Пишет stats snapshot в ETS. Если `stats` не передан, строит snapshot из текущего
state.

### `ensure_stats_table`

Параметры: нет.

Создаёт named public ETS table для cached stats, если её ещё нет.

### `schedule_stats_cache_refresh`

Параметры: `state`.

Планирует следующий `:refresh_stats_cache`, если задан положительный
`stats_cache_interval_ms`.

## Запуск операций и NativeIoGateway

### `do_run`

Параметры: `scheduler`, `lane`, `volume`, `fun`, `opts`.

Нормализует lane/volume, проверяет reentrant permit, вызывает acquire и
выполняет `fun` под token. При ошибке acquire выполняет fail-open.

### `acquire`

Параметры: `scheduler`, `request`, `timeout`.

Делает `GenServer.call({:acquire, request})`. При exit отправляет cancel cast и
возвращает `{:error, :acquire_failed}`.

### `run_with_token`

Параметры: `token`, `fun`, `metric_spec`, `opts`.

Выполняет функцию под выданным BEAM permit. Дополнительно берёт native gateway
permit, если он включён для lane, собирает metrics из результата, release-ит
native permit и BEAM permit, а ошибки пробрасывает наружу.

### `run_reentrant`

Параметры: `scheduler_pid`, `lane`, `volume_key`, `fun`, `metric_spec`, `opts`.

Выполняет nested операцию, когда текущий процесс уже держит permit для той же
`{scheduler, lane, volume}`. Это защищает от self-deadlock при `max_per_volume=1`.

### `acquire_native_gateway`

Параметры: `token_like`, `metric_spec`, `opts`.

Если `opts[:native_gateway]` включён и lane мапится в native class, вызывает
`FFmpegIngest.native_io_gateway_acquire/3` и возвращает permit плюс wait time.

### `native_gateway_enabled?`

Параметры: `opts`.

Проверяет, надо ли для этой операции брать native gateway permit. Принимает
`true` и `:raw`.

### `native_gateway_class`

Параметры: `lane`.

Мапит index lane-ы в `:index_write`, delete lane-ы в `:delete_file` /
`:delete_dir`, background lane-ы в `:repair_background`; для остальных lane-ов
возвращает `nil`.

### `lane_io_backend`

Параметры: `lane`.

Возвращает public имя backend-а: `native_ingest`, `native_io_gateway` или
`beam`.

### `public_native_gateway_class`

Параметры: `lane`.

Возвращает public string class native gateway для stats или `nil`.

### `native_gateway_volume_id`

Параметры: `volume_key`.

Преобразует внутренний volume key в строковый id для native gateway.

### `native_gateway_bytes`

Параметры: `metric_spec`, опционально `opts`.

Определяет размер операции для native gateway accounting. Сначала смотрит
`opts[:native_gateway_bytes]`, затем metrics bytes, иначе возвращает минимум
`1`.

### `release_native_gateway`

Параметры: `permit`.

Освобождает native gateway permit; `nil` игнорируется.

### `add_native_gateway_metrics`

Параметры: `metrics`, `wait_ms`.

Добавляет gateway wait time/count в normalized metrics, если wait был
положительным.

## Reentrant permits и release

### `reentrant_permit_held?`

Параметры: `scheduler_pid`, `lane`, `volume_key`.

Проверяет process dictionary counter для текущего permit key.

### `put_reentrant_permit`

Параметры: `key`.

Увеличивает reentrant counter в process dictionary.

### `drop_reentrant_permit`

Параметры: `key`.

Уменьшает reentrant counter или удаляет key, если counter стал нулевым.

### `permit_key`

Параметры: `scheduler_pid`, `lane`, `volume_key`.

Строит process dictionary key для reentrant permit tracking.

### `release`

Параметры: `token`, `started_ms`, `status`, `metrics`.

Отправляет scheduler-у cast `{:release, request_ref, run_ms, status, metrics}`.

### `result_status`

Параметры: `result`.

Преобразует результат операции в `:ok` или `:error`.

## Waiters, grants и fairness

### `new_waiter`

Параметры: `request`, `from`, `sequence`.

Создаёт waiter map, мониторит caller process и сохраняет lane, volume,
enqueue-time и sequence.

### `grant_waiters`

Параметры: `state`.

Повторно выбирает следующий grantable waiter, выдаёт reply и продолжает, пока
есть выдаваемые permits.

### `grant_waiter`

Параметры: `state`, `waiter`.

Создаёт active entry и token, считает wait time, записывает grant stats и
возвращает `{{:ok, token}, state}`.

### `record_lane_grant`

Параметры: `state`, `lane`.

Увеличивает счётчик выданных grants для lane-а. Этот счётчик используется
weighted fairness логикой.

### `pop_next_grantable_waiter`

Параметры: `state`.

Одним проходом по очереди выбирает лучший grantable waiter по weighted key, не
строя и не сортируя полный список.

### `weighted_waiter_sort_key`

Параметры: `state`, `waiter`.

Строит sort key: grant score, priority и original sequence. Priority работает
как tie-breaker, а не strict starvation source.

### `weighted_lane_grant_score`

Параметры: `state`, `lane`, `weight`.

Считает fairness score как `lane_grants / weight`.

### `grantable?`

Параметры: `state`, `waiter`.

Проверяет both base limits и archive-pressure limits.

### `base_grantable?`

Параметры: `state`, `waiter`.

Проверяет global active, global per-volume, lane active и lane per-volume
лимиты.

### `archive_pressure_grantable?`

Параметры: `state`, `waiter`.

Если на volume есть archive-write pressure и lane чувствителен к pressure,
применяет более строгие archive-pressure limits.

### `archive_pressure_limited?`

Параметры: `state`, `config`, `volume_key`.

Возвращает `true`, если volume сейчас под archive pressure и lane config
pressure-sensitive.

### `pressure_sensitive?`

Параметры: `config`.

Определяет, имеет ли lane отдельные archive-pressure limits.

### `archive_pressure_throttled?`

Параметры: `state`, `waiter`.

Проверяет, что waiter прошёл base limits, но заблокирован именно
archive-pressure лимитом.

### `below_limit?`

Параметры: `count`, `limit`.

Универсальная проверка лимита. `:infinity` всегда пропускает.

## Active/waiter cleanup

### `maybe_release_active`

Параметры: `state`, `request_ref`, `run_ms`, `status`, `metrics`.

Удаляет active permit по request ref, снимает monitor и записывает run stats.

### `release_active_by_monitor`

Параметры: `state`, `monitor_ref`.

Находит active permit по monitor ref и release-ит его как error.

### `remove_waiter`

Параметры: `state`, `request_ref`.

Удаляет ожидающий waiter по request ref и демонирует его process monitor.

### `remove_waiter_by_monitor`

Параметры: `state`, `monitor_ref`.

Удаляет waiters, связанные с упавшим/завершившимся process monitor.

### `pop_waiters`

Параметры: `waiters`, `fun`.

Разделяет список waiters на removed и remaining через `Enum.split_with/2`.

## Stats и counters

### `record_wait`

Параметры: `state`, `lane`, `volume_key`, `wait_ms`.

Пишет wait stats в lane и volume buckets.

### `record_run`

Параметры: `state`, `lane`, `volume_key`, `run_ms`, `status`, `metrics`.

Пишет run stats, metrics rate sample и archive pressure marker.

### `record_external`

Параметры: `state`, `lane`, `volume_key`, `metrics`.

Пишет stats для операции, которая была выполнена вне BEAM permit lifecycle.

### `update_lane_stats`

Параметры: `state`, `lane`, `fun`.

Обновляет stats map для lane, создавая empty stats при первом обращении.

### `update_volume_stats`

Параметры: `state`, `volume_key`, `fun`.

Обновляет stats map для volume, создавая empty stats при первом обращении.

### `record_wait_stat`

Параметры: `stats`, `wait_ms`.

Обновляет last/max/total wait и started count.

### `record_run_stat`

Параметры: `stats`, `run_ms`, `status`.

Обновляет last/max/total run, completed count и error count.

### `record_external_stat`

Параметры: `stats`.

Увеличивает started и completed для externally recorded operation.

### `record_metric_stat`

Параметры: `stats`, `metrics`.

Добавляет bytes/files/dirs/ops и gateway wait metrics.

### `maybe_record_gateway_wait`

Параметры: `stats`, `wait_ms`.

Обновляет last/max gateway wait, если wait положительный.

### `maybe_record_error`

Параметры: `stats`, `status`.

Увеличивает `errors`, если status не `:ok`.

### `empty_stats`

Параметры: нет.

Возвращает начальный stats map для lane/volume.

### `stats_snapshot`

Параметры: `state`.

Строит public stats snapshot: global counters, archive pressure, lane stats и
volume stats.

### `lane_stats_snapshot`

Параметры: `state`, `rates_by_lane`.

Строит public stats по lane-ам с лимитами, backend, native class, queued/active
и throttled counts.

### `volume_stats_snapshot`

Параметры: `state`, `rates_by_volume`.

Строит public stats по volume-ам с queued/active и archive-pressure state.

### `stats_to_public`

Параметры: `stats`, `rates`.

Преобразует internal counters в public camelCase map для API/Dashboard.

### `active_lane_count`

Параметры: `state`, `lane`.

Считает active permits для lane.

### `active_pressure_lane_count`

Параметры: `state`, `lane`.

Считает active permits lane-а на volumes, где сейчас есть archive pressure.

### `active_volume_count`

Параметры: `state`, `volume_key`.

Считает active permits на volume.

### `active_lane_volume_count`

Параметры: `state`, `lane`, `volume_key`.

Считает active permits для пары `{lane, volume}`.

### `queued_lane_count`

Параметры: `state`, `lane`.

Считает waiters в очереди для lane.

### `queued_volume_count`

Параметры: `state`, `volume_key`.

Считает waiters в очереди для volume.

### `archive_pressure_throttled_lane_count`

Параметры: `state`, `lane`.

Считает queued waiters lane-а, заблокированные archive-pressure лимитом.

### `archive_pressure_throttled_volume_count`

Параметры: `state`, `volume_key`.

Считает queued waiters volume-а, заблокированные archive-pressure лимитом.

## Runtime config и env

### `lane_config`

Параметры: `state`, `lane`.

Возвращает config lane-а или default unbounded fallback для unknown lane.

### `lane_configs`

Параметры: `opts`.

Собирает configs всех default lane-ов из defaults, ENV overrides и
`opts[:lane_limits]`.

### `apply_runtime_updates`

Параметры: `state`, `updates`.

Применяет runtime updates к scheduler и lane limits.

### `apply_scheduler_runtime_update`

Параметры: `state`, `updates`, `key`, `normalize_fun`.

Применяет одно поле global scheduler config, если оно присутствует в updates.

### `apply_lane_runtime_updates`

Параметры: `state`, `updates`.

Применяет `updates[:lane_limits]`, если это map.

### `apply_lane_limit_updates`

Параметры: `lanes`, `lane_limits`.

Merge-ит runtime updates в configs конкретных lane-ов и нормализует результат.

### `scheduler_limit`

Параметры: `opts`, `key`, `env_key`.

Берёт limit из opts, ENV или default `:infinity`.

### `scheduler_int`

Параметры: `opts`, `key`, `env_key`, `default`.

Берёт positive integer setting из opts/ENV/default.

### `normalize_lane_config`

Параметры: `config`.

Нормализует priority, weight, max_active, max_per_volume и archive-pressure
limits.

### `priority_weight`

Параметры: `priority`.

Конвертирует priority в default weight: чем меньше priority, тем выше weight.

### `env_lane_limits`

Параметры: `lane`.

Читает per-lane ENV overrides с prefix
`SESAME_DVR_DISK_IO_<LANE>_*`.

### `env_limit`

Параметры: `key`.

Читает limit из ENV и парсит его в integer или `nil`.

### `env_int`

Параметры: `key`, `default`.

Читает positive integer из ENV или возвращает default.

### `parse_limit`

Параметры: `value`.

Парсит binary limit в integer limit; invalid input возвращает `nil`.

### `normalize_limit`

Параметры: `value`.

Принимает положительное integer значение или `:infinity`; всё остальное
превращает в `:infinity`.

### `normalize_int`

Параметры: `value`, `default`.

Парсит integer из integer/binary input или возвращает default.

### `normalize_runtime_enabled`

Параметры: `value`.

Нормализует runtime enabled flag. Boolean возвращается как есть, строки
`0/false/FALSE/no/NO` выключают scheduler.

### `normalize_positive_int`

Параметры: `value`, `default`.

Принимает positive integer или positive integer string; иначе возвращает
default.

## Metrics normalization

### `metrics_from_result`

Параметры: `result`, `metric_spec`.

Преобразует результат операции и metric spec в normalized metrics. `metric_spec`
может быть `nil`, function arity 1, function arity 0 или готовыми metrics.

### `normalize_metrics`

Параметры: `metrics`.

Приводит nil/list/map/unknown metrics к map `%{bytes, files, dirs, ops,
gateway_wait_ms, gateway_waits}`.

### `empty_metrics`

Параметры: нет.

Возвращает нулевые metrics.

### `metric_int`

Параметры: `metrics`, `key`.

Берёт integer/float metric по atom или string key, отрицательные/пустые значения
заменяет на `0`.

### `inferred_ops`

Параметры: `ops`, `bytes`, `files`, `dirs`.

Если `ops > 0`, возвращает его. Иначе выводит `1`, если есть bytes/files/dirs,
и `0`, если metrics пустые.

## Rate samples и sliding window

### `add_rate_sample`

Параметры: `state`, `lane`, `volume_key`, `metrics`, `now_ms`.

Добавляет positive metrics в текущий time bucket и totals sliding window.

### `empty_rate_totals`

Параметры: нет.

Возвращает пустую структуру totals по lane и volume.

### `rate_bucket_ms`

Параметры: `now_ms`, `bucket_ms`.

Округляет timestamp вниз до начала rate bucket.

### `rate_bucket`

Параметры: `lane`, `volume_key`, `metrics`.

Создаёт один bucket с metrics по lane и volume.

### `add_rate_bucket_sample`

Параметры: `bucket`, `lane`, `volume_key`, `metrics`.

Добавляет metrics в bucket/totals по lane и volume.

### `maybe_record_archive_pressure`

Параметры: `state`, `lane`, `volume_key`, `metrics`, `now_ms`.

Для `:archive_write` с positive metrics отмечает volume как находящийся под
archive pressure.

### `positive_metrics?`

Параметры: `metrics`.

Возвращает `true`, если хотя бы один из bytes/files/dirs/ops положительный.

### `maybe_trim_rate_buckets`

Параметры: `state`, `now_ms`.

Запускает trim rate buckets только если прошёл sample trim interval.

### `force_trim_rate_buckets`

Параметры: `state`, `now_ms`.

Удаляет устаревшие rate buckets и archive-pressure entries независимо от
interval guard.

### `trim_rate_buckets`

Параметры: `state`, `min_sample_ms`.

Проходит по buckets, удаляет устаревшие и вычитает их metrics из totals.

### `trim_archive_pressure`

Параметры: `pressure_by_volume`, `min_sample_ms`.

Удаляет volumes, где archive-write pressure старше окна.

### `rate_snapshot`

Параметры: `state`.

Делит totals на window seconds и возвращает rates по lane/volume.

### `merge_rate`

Параметры: `map`, `key`, `metrics`.

Добавляет metrics к existing metrics по ключу.

### `divide_metrics_map`

Параметры: `map`, `seconds`.

Делит все metrics в map на число секунд.

### `subtract_rate_bucket`

Параметры: `totals`, `bucket`.

Вычитает bucket metrics из totals по lane и volume.

### `subtract_metrics_map`

Параметры: `left`, `right`.

Вычитает metrics из map и удаляет ключи, где metrics стали нулевыми.

### `sum_metrics`

Параметры: `left`, `right`.

Складывает bytes/files/dirs/ops.

### `subtract_metrics`

Параметры: `left`, `right`.

Вычитает bytes/files/dirs/ops с нижней границей `0`.

### `divide_metrics`

Параметры: `metrics`, `seconds`.

Делит bytes/files/dirs/ops на `seconds`.

### `rate_value`

Параметры: `value`.

Округляет float rate до 3 знаков; non-float возвращает как есть.

## Archive pressure snapshot

### `archive_write_pressure_snapshot`

Параметры: `state`.

Возвращает public состояние archive-write pressure: active flag, число volumes,
число throttled waiters и windowMs.

### `archive_pressure_throttled_count`

Параметры: `state`.

Считает все queued waiters, заблокированные archive-pressure лимитом.

### `archive_pressure_active?`

Параметры: `state`, `volume_key`.

Проверяет, есть ли свежий archive-write pressure marker для volume.

## Volume и public formatting

### `public_limit`

Параметры: `limit`.

Преобразует `:infinity` в `"unbounded"`, остальные значения возвращает как есть.

### `normalize_lane`

Параметры: `lane`.

Atom оставляет как есть, binary превращает в atom, invalid input заменяет на
`:unknown`.

### `volume_key`

Параметры: `volume`.

Нормализует `%Volume{}`, `{:volume, id}`, `{:volume, id, root}`, `{:path, path}`
или path string во внутренний volume key.

### `path_volume_key`

Параметры: `path`, опционально `volumes`.

Находит configured volume, чей root является самым длинным prefix для path.
Если volume не найден, возвращает `{:path, expanded_path}`.

### `volume_for_path`

Параметры: `path`, `volumes`.

Выбирает самый специфичный configured volume для path.

### `volumes_for_path`

Параметры: `path`, `volumes`.

Фильтрует volumes, whose root является prefix для path.

### `configured_storage_volumes`

Параметры: нет.

Читает текущую конфигурацию из `Config.Store` и возвращает storage volumes.
Если store не запущен или произошла ошибка, возвращает пустой список.

### `public_volume_key`

Параметры: `key`.

Преобразует internal volume key в строку для Dashboard/API.

## Enabled/time helpers

### `enabled?`

Параметры: `opts`.

Берёт `:enabled` из opts или ENV default.

### `env_enabled?`

Параметры: нет.

Читает `SESAME_DVR_DISK_IO_SCHEDULER_ENABLED`; значения `0/false/FALSE/no/NO`
выключают scheduler.

### `monotonic_ms`

Параметры: нет.

Возвращает monotonic time в миллисекундах.

## Test-only helpers

### `native_gateway_class_for_test`

Параметры: `lane`.

Тестовый wrapper вокруг `native_gateway_class/1`.

### `volume_key_for_test`

Параметры: `volume`.

Тестовый wrapper вокруг `volume_key/1`.

### `path_volume_key_for_test`

Параметры: `path`, `volumes`.

Тестовый wrapper вокруг `path_volume_key/2`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
