# `SesameDvr.Camera.RuntimeReconciler`

Файл: `lib/sesame_dvr/camera/runtime_reconciler.ex`

GenServer, который периодически сверяет желаемое состояние камер из config/runtime
overrides с фактическими supervisor/runtime процессами. Он восстанавливает
потерянные runtime supervisors, останавливает лишние, обеспечивает запуск
`SegmentIndex` для включенных камер и ограниченно перезапускает камеры, у которых
архив перестал продвигаться.

## Публичные функции

### `start_link(_opts)`

Параметры:

- `_opts` - supervisor start options, сейчас не используются.

Стартует singleton GenServer под именем модуля.

### `archive_stale_restart_applicable?(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает `true`, если для камеры включена запись архива и к ней можно применять
автоматический restart при stale archive.

### `archive_stale_for_restart?(runtime, latest_unix, threshold, now_unix_ms \\ System.system_time(:millisecond))`

Параметры:

- `runtime` - runtime status map/struct камеры.
- `latest_unix` - unix seconds последнего известного archive segment или `nil`.
- `threshold` - порог stale lag в секундах.
- `now_unix_ms` - текущее wall-clock время в миллисекундах.

Определяет, надо ли считать archive stale. Сначала ждёт, пока uptime достигнет
threshold. Если недавно были входящие packets, применяет более длинный grace для
live input. Если latest segment известен, сравнивает lag с threshold; если
latest segment неизвестен, после threshold считает камеру stale.

## GenServer callbacks

### `init(state)`

Параметры:

- `state` - initial state map.

Инициализирует random seed, планирует первый reconcile через initial delay и
кладёт в state время старта, jitter map и cooldown map.

### `handle_info(:reconcile, state)`

Параметры:

- `:reconcile` - periodic reconcile tick.
- `state` - current GenServer state.

Берёт текущий config, проверяет license, выбирает lookup-источник последнего
archive timestamp и проходит все камеры. После цикла планирует следующий tick,
сохраняет stale restart counters/jitter/cooldowns и hibernate-ит процесс.

## Reconcile flow

### `noreply_after_reconcile(state)`

Параметры:

- `state` - next GenServer state после reconcile.

При необходимости запускает garbage collection текущего GenServer process и
возвращает `{:noreply, state, :hibernate}`.

### `reconcile_camera(camera, config, cycle, license, latest_archive_unix_lookup)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `config` - current `%SesameDvr.Config{}`.
- `cycle` - accumulator текущего reconcile pass.
- `license` - `:ok` или `{:error, reason}` от `LicenseGuard.require_valid/0`.
- `latest_archive_unix_lookup` - стратегия получения latest archive timestamp.

Для одной камеры вычисляет desired runtime state и факт существования supervisor.
При invalid license останавливает running supervisor. При missing desired
supervisor запускает runtime. При лишнем running supervisor останавливает его.
Для desired running камеры проверяет stale archive restart.

### `maybe_ensure_index(camera, desired?)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `desired?` - нужно ли камере быть running.

Для desired камеры вызывает `ensure_index/1`; для stopped камеры ничего не делает.

### `maybe_restart_stale_archive(camera, config, cycle, latest_unix)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `config` - current config.
- `cycle` - restart limit/jitter/cooldown accumulator.
- `latest_unix` - unix seconds последнего archive segment или `nil`.

Проверяет все guards stale restart: включённость функции, running/restarting
runtime, cooldown, threshold, per-cycle restart limit. Если restart нужен,
логирует и вызывает `FFmpegRunner.restart/2`, затем увеличивает counter и ставит
cooldown для камеры.

## Stale archive checks

### `stale_with_live_input?(uptime, latest_unix, now_unix_ms, threshold)`

Параметры:

- `uptime` - uptime ffmpeg/runtime в секундах.
- `latest_unix` - unix seconds последнего archive segment или `nil`.
- `now_unix_ms` - текущее wall-clock время в миллисекундах.
- `threshold` - базовый stale threshold.

Применяет расширенный grace для камер, у которых входящие packets продолжают
идти. Если latest segment есть, сравнивает lag с grace; если его нет, сравнивает
uptime с grace.

### `archive_lag_seconds(latest_unix, now_unix_ms)`

Параметры:

- `latest_unix` - unix seconds последнего archive segment.
- `now_unix_ms` - текущее wall-clock время в миллисекундах.

Возвращает неотрицательный lag архива в секундах.

### `recent_ingest_activity?(runtime, now_unix_ms, threshold)`

Параметры:

- `runtime` - runtime status map/struct.
- `now_unix_ms` - текущее wall-clock время в миллисекундах.
- `threshold` - stale threshold.

Проверяет, были ли недавно входящие packets и есть ли признаки фактически
обработанного ingest.

### `ingest_processed_packets?(stats)`

Параметры:

- `stats` - ingest stats map.

Возвращает true, если в stats есть ненулевые packets/bytes/write counters.

### `stat_int(stats, key)`

Параметры:

- `stats` - map ingest/runtime stats.
- `key` - atom key.

Читает integer counter по atom или string key. Float усекает до integer,
отсутствующее/нечисловое значение считает нулём.

### `restart_stale_archive(camera_name, runtime, threshold, jitter_seconds, latest_unix)`

Параметры:

- `camera_name` - technical camera name.
- `runtime` - runtime status камеры.
- `threshold` - итоговый stale threshold.
- `jitter_seconds` - jitter, добавленный к threshold.
- `latest_unix` - unix seconds последнего archive segment или `nil`.

Пишет warning event `archive_stale_restart` с диагностикой lag/threshold/cooldown
и вызывает `FFmpegRunner.restart/2`.

### `archive_stale_restart_after_seconds(config)`

Параметры:

- `config` - current config.

Возвращает базовый restart threshold: явную настройку config, но не меньше
минимального значения и не меньше threshold, производного от segment duration.

### `archive_stale_restart_threshold(config, camera_name, latest_unix, cycle)`

Параметры:

- `config` - current config.
- `camera_name` - technical camera name.
- `latest_unix` - unix seconds последнего archive segment или `nil`.
- `cycle` - current cycle accumulator.

Считает итоговый threshold: базовый threshold, возможное HEVC-расширение и
per-camera jitter. Возвращает `{threshold, jitter_seconds, updated_cycle}`.

### `maybe_extend_hevc_stale_threshold(base_threshold, camera_name, latest_unix)`

Параметры:

- `base_threshold` - базовый threshold.
- `camera_name` - technical camera name.
- `latest_unix` - unix seconds последнего archive segment или `nil`.

Если latest archive уже есть и probe summary показывает HEVC/H.265, поднимает
threshold до HEVC-specific значения. При ошибке GenServer call оставляет base.

### `hevc?(summary)`

Параметры:

- `summary` - ffprobe summary map или другое значение.

Возвращает true для `videoCodec` `"hevc"` или `"h265"` без учёта регистра и
пробелов.

### `archive_stale_after_seconds(segment_duration)`

Параметры:

- `segment_duration` - duration сегмента из config.

Для числового duration возвращает минимум 60 секунд и не меньше четырёх
segment durations. Для неизвестного значения возвращает 60.

## Latest archive timestamp helpers

### `latest_archive_unix_lookup(config)`

Параметры:

- `config` - current config или похожая map.

Выбирает lookup strategy. Для multi-volume storage использует runtime hot path,
для legacy/default config - `SegmentIndex`.

### `latest_archive_unix(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Читает latest entry из `SegmentIndex.latest_entry/1` и возвращает unix seconds
или `nil`. Exit от segment index process подавляет.

### `latest_archive_unix(camera_name, strategy)`

Параметры:

- `camera_name` - technical camera name.
- `strategy` - `:segment_index` или `:runtime_hot`.

Для `:segment_index` делегирует в `latest_archive_unix/1`. Для `:runtime_hot`
сначала берёт latest commit timestamp из `DiskFlowMetrics`, затем fallback в
hot segment index.

### `latest_hot_archive_unix(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Берёт последний hot entry из `SegmentIndex.hot_latest_entry/2` с небольшим
limit. Exit подавляет и возвращает `nil`.

## Cycle state helpers

### `new_cycle(state)`

Параметры:

- `state` - GenServer state.

Создаёт accumulator одного reconcile pass: количество stale restarts, лимит,
jitter map и cooldown map.

### `stale_restart_limit(state)`

Параметры:

- `state` - GenServer state.

Возвращает повышенный лимит stale restarts во время startup recovery window и
обычный лимит после него.

### `archive_stale_restart_jitter(camera_name, cycle)`

Параметры:

- `camera_name` - technical camera name.
- `cycle` - current cycle accumulator.

Возвращает сохранённый jitter для камеры или генерирует новый и кладёт его в
cycle.

### `prune_restart_jitter(jitter, config)`

Параметры:

- `jitter` - map `camera_name => jitter_seconds`.
- `config` - current config.

Оставляет jitter только для камер, которые всё ещё есть в config.

### `prune_restart_cooldowns(cooldowns, config)`

Параметры:

- `cooldowns` - map `camera_name => cooldown_until_ms`.
- `config` - current config.

Оставляет cooldowns только для камер из config и удаляет уже истёкшие entries.

### `archive_stale_restart_in_cooldown?(camera_name, cycle, now_ms)`

Параметры:

- `camera_name` - technical camera name.
- `cycle` - current cycle accumulator.
- `now_ms` - current monotonic time ms.

Возвращает true, если для камеры ещё действует restart cooldown.

### `put_archive_stale_restart_cooldown(cycle, camera_name, now_ms)`

Параметры:

- `cycle` - current cycle accumulator.
- `camera_name` - technical camera name.
- `now_ms` - current monotonic time ms.

Кладёт в cycle cooldown до `now_ms + @archive_stale_restart_cooldown_ms`.

## Utility helpers

### `seed_rand()`

Параметры: нет.

Инициализирует `:rand` seed уникальными значениями node/process/time.

### `ensure_index(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Просит `Camera.Manager` поднять segment index для камеры. При ошибке пишет
warning event `segment_index_reconcile_failed` и возвращает `{:error, reason}`.

### `log_result(camera_name, result)`

Параметры:

- `camera_name` - technical camera name.
- `result` - `:ok` или `{:error, reason}` от start/stop/restart операции.

Успешный результат игнорирует. Ошибку пишет в event log как
`runtime_reconcile_failed`.

### `schedule_reconcile(delay_ms)`

Параметры:

- `delay_ms` - задержка до следующего tick.

Планирует `:reconcile` сообщением в текущий GenServer process.

### `maybe_shrink_heap()`

Параметры: нет.

Если memory текущего процесса превысила threshold, явно вызывает garbage
collection; иначе ничего не делает.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
