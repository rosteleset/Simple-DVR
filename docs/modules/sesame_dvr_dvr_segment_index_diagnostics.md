# `SesameDvr.DVR.SegmentIndexDiagnostics`

Файл: `lib/sesame_dvr/dvr/segment_index_diagnostics.ex`.

`SegmentIndexDiagnostics` - on-demand profiler/validator для live
`SegmentIndex` процессов. Он берёт ограниченную выборку камер из текущего
`Config.Store`, проверяет наличие segment index process/shard, снимает лёгкий
process snapshot и несколько раз выполняет read operations (`live_entries`,
`ranges`, `latest_entry`, playlists и т.п.), чтобы получить timing/error summary.

Это диагностический инструмент, а не постоянный runtime sampler: параметры
`iterations`, `range_seconds` и `camera_limit` жёстко ограничиваются, чтобы
ручная проверка не превратилась в бесконечный обход всех камер.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `profile`
Параметры: `opts \\ []`.

Главная публичная функция. Нормализует options, берёт текущий config,
профилирует первые `camera_limit` камер и возвращает payload со schema,
timestamp, elapsed time, backend/native flags, options, summary и per-camera
результатами.

### `profile_opts`
Параметры: `opts`.

Нормализует входные options:

- `:iterations` - число повторов операции, default `20`, максимум `200`;
- `:range_seconds` - ширина archive range probe, default `3600`, максимум `86400`;
- `:include_playlists` - включать ли playlist operations;
- `:camera_limit` - максимум камер, default `200`, максимум `1000`.

### `camera_profile`
Параметры: `config, camera, opts`.

Проверяет, есть ли running segment index для камеры. Если есть, делегирует в
`live_camera_profile/4`; если нет, возвращает diagnostic record с
`running: false`, ошибкой `segment_index_not_running` и пустым operations map.

### `live_camera_profile`
Параметры: `config, camera, pid, opts`.

Снимает process snapshot до/после измерений, получает state snapshot камеры,
определяет наличие/ожидаемость native resource и измеряет набор operations.
Возвращает per-camera diagnostic record: pid, catalog/native flags, total/latest,
process delta, operation timings и errors.

### `maybe_drop_playlist_ops`
Параметры:

- `operations, %{include_playlists: true}`;
- `operations, _opts`.

Оставляет полный список операций при включённых playlists или удаляет
`:archive_playlist`/`:live_playlist`, если profiler запущен в более дешёвом
режиме.

### `lookup_segment_index`
Параметры: `camera_name`.

Находит process segment index камеры. В sharded backend использует
`SegmentIndex.pid/1`, в legacy/process backend - `Registry.lookup/2`. Ошибки
Registry/process lookup превращает в пустой список.

### `segment_index_state_snapshot`
Параметры: `camera_name, pid`.

Получает полный state через `segment_index_state/2` и сжимает его до
диагностического snapshot-а: `native_resource`, `catalog_storage_mode`,
`total_count`, `latest_unix`. Ошибки чтения state возвращают пустой map.

### `segment_index_state`
Параметры: `camera_name, _pid`.

Читает state камеры через `SegmentIndex.state_snapshot/2` с коротким timeout.
Поддерживает ответы `{:ok, state}` и прямой `state` map; всё остальное
нормализует в `%{}`.

### `latest_unix`
Параметры:

- `%{unix: unix} when is_integer(unix)`;
- `_entry`.

Достаёт timestamp latest entry в секундах или возвращает `nil`.

### `native_resource_expected?`
Параметры:

- `%{catalog_storage_mode: true}`;
- `_state_snapshot`.

В catalog storage mode native resource не ожидается. В остальных режимах
ожидаемость берётся из `SesameDvr.segment_index_native?/0`.

### `process_snapshot`
Параметры: `pid`.

Снимает `Process.info/2` по memory, heap, message queue и reductions. Если процесс
уже умер, возвращает `nil`; иначе возвращает map с численными полями.

### `process_delta`
Параметры:

- `nil, after_process`;
- `before_process, nil`;
- `before_process, after_process`.

Сравнивает process snapshots до/после измерений. Возвращает before/after, delta
reductions, delta memory bytes и delta message queue. Если один из snapshot-ов
отсутствует, delta-поля становятся `nil`.

### `reduction_delta`
Параметры:

- `before_value, after_value when is_integer(before_value) and is_integer(after_value)`;
- `_before_value, _after_value`.

Считает неотрицательную разницу reductions; некорректные значения превращает в
`nil`.

### `numeric_delta`
Параметры:

- `before_value, after_value when is_integer(before_value) and is_integer(after_value)`;
- `_before_value, _after_value`.

Считает обычную числовую разницу для memory/message queue; некорректные значения
возвращают `nil`.

### `measure_operation`
Параметры: `operation, config, camera, opts`.

Запускает `safe_operation_result/4` `opts.iterations` раз, измеряет каждый запуск
через `:timer.tc/1` и агрегирует samples в `summarize_samples/1`.

### `safe_operation_result`
Параметры: `operation, config, camera, opts`.

Защитная оболочка вокруг `operation_result/4`. Любые exceptions/exits/catches
превращает в `{:error, reason}`, чтобы один плохой stream не срывал весь profile.

### `operation_result`
Параметры:

- `:live_entries, config, camera, _opts`;
- `:entries_in_range, config, camera, opts`;
- `:ranges, _config, camera, _opts`;
- `:latest_entry, _config, camera, _opts`;
- `:archive_playlist, config, camera, opts`;
- `:live_playlist, config, camera, _opts`.

Выполняет конкретную проверяемую read operation и валидирует форму результата:
live entries должны вернуть entries/total_count, range entries должны попадать в
range, ranges должны быть списком, latest entry должен иметь `relative` и `unix`,
playlists должны пройти через `playlist_result/1`.

### `playlist_result`
Параметры:

- `{:ok, playlist} when is_binary(playlist)`;
- `{:error, reason}`;
- `:error`;
- `other`.

Проверяет playlist response. Успехом считается binary playlist, начинающийся с
`#EXTM3U\n`; error/invalid формы нормализуются в `{:error, reason}`.

### `range_window`
Параметры: `config, camera, opts`.

Строит archive probe window вокруг latest entry камеры: от
`latest_unix - opts.range_seconds` до `latest_unix + segment_duration`. Если
latest entry отсутствует, возвращает `nil`, и range/archive playlist операции
помечаются как skipped.

### `entry_overlaps_range?`
Параметры:

- `%{unix: unix} = entry, from_unix, to_unix, segment_duration when is_integer(unix)`;
- `_entry, _from_unix, _to_unix, _segment_duration`.

Проверяет, что segment entry действительно пересекает запрошенное окно с учётом
duration entry или default segment duration.

### `entry_duration`
Параметры:

- `%{duration: duration}, _default when is_number(duration) and duration > 0`;
- `_entry, default when is_number(default) and default > 0`;
- `_entry, _default`.

Возвращает duration entry, fallback duration из config или `0`.

### `summarize_samples`
Параметры: `samples`.

Разделяет результаты операции на ok/skipped/errors, агрегирует timings успешных
samples через `summarize_us/1` и добавляет counters: iterations, ok, skipped,
errorCount, errors frequency map.

### `summarize_us`
Параметры:

- `[]`;
- `samples`.

Для списка microsecond durations считает min, p50, p95, p99, max и avg. Для
пустого списка возвращает эти поля как `nil`.

### `percentile`
Параметры:

- `[], _ratio`;
- `sorted, ratio`.

Берёт percentile из уже отсортированного списка по индексу
`ceil((length - 1) * ratio)`.

### `operation_errors`
Параметры: `operations`.

Преобразует nested operation error frequency maps в flat list
`%{operation, reason, count}` для per-camera payload.

### `summary`
Параметры: `cameras`.

Строит общий summary профиля: число камер, running cameras, native resource
counts, число ошибок, флаг `allNativeResource` и агрегированные operation totals.

### `operation_totals`
Параметры: `cameras`.

Группирует operations всех камер по имени операции и суммирует ok/skipped/errors;
для p99 берёт максимум по камерам через `max_numeric/1`.

### `max_numeric`
Параметры: `values`.

Фильтрует только numeric значения и возвращает максимум. Если numeric значений
нет, возвращает `nil`.

### `clamp_int`
Параметры:

- `value, _default, min, max when is_integer(value)`;
- `_value, default, _min, _max`.

Ограничивает integer option диапазоном `[min, max]`; некорректное значение
заменяет на default.
