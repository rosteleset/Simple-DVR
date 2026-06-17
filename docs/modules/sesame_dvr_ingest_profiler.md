# `SesameDvr.IngestProfiler`

Файл: `lib/sesame_dvr/ingest_profiler.ex`.

Модуль собирает профиль ingest runtime для Dashboard/API: читает текущий
config/runtime state камер, нормализует native FFmpeg counters, считает rates
между текущим и предыдущим срезом, раскладывает wall-time/CPU по стадиям
ingest pipeline и строит aggregate summary, breakdowns и per-stream rows.

Состояние предыдущих срезов хранится в `:persistent_term`, чтобы следующий
вызов мог считать delta/rate без отдельного GenServer. CPU можно собирать в
трёх режимах: без CPU, aggregate-only и per-stream; cached mode переиспользует
последний aggregate CPU summary, чтобы частые history polls не сканировали
каждый native thread через `/proc`.

## Публичный API

### `profile`

Параметры: `opts \\ []`.

Главная точка входа. `opts` поддерживает `:include_cpu`,
`:cpu_sample_interval_ms`, `:include_streams` и `:limit`. Возвращает map с
`collectedAt`, `intervalMs`, `logicalCores`, `summary` и, если включён
`:include_streams`, отсортированным списком `streams`.

### `native_thread_cpu_percent_for_test`

Параметры: `current_sample`, `previous_sample`, `current_total`,
`previous_total`, `cores`.

Тестовый wrapper вокруг расчёта CPU native thread-ов. Принимает два среза
thread/process CPU, два aggregate total значения и число logical cores.

### `native_thread_cpu_sample`

Параметры: нет.

Снимает текущий aggregate CPU sample для процесса BEAM: общий CPU из
`/proc/stat`, pid BEAM и набор thread samples из `/proc/<pid>/task/*/stat`.

## CPU mode и cache

### `usage_cache_key`

Параметры: `include_cpu`.

Выбирает ключ `:persistent_term` для предыдущего usage sample. Для режима без
per-stream CPU используется отдельный ключ, чтобы дешёвые summary polls не
портили per-stream delta.

### `cpu_mode`

Параметры: `include_cpu_opt`, `include_streams`, `now_ms`, `interval_ms`.

Преобразует UI/API режим CPU в одно из значений `:none`, `:cached`,
`:aggregate` или `:per_stream`. Учитывает наличие свежего cached summary и то,
нужны ли per-stream строки.

### `normalize_interval_ms`

Параметры: `value`.

Проверяет interval для cached CPU sampling. Положительное целое оставляет как
есть, остальные значения заменяет на default `30_000`.

### `maybe_apply_aggregate_cpu_summary`

Параметры: `profile`, `aggregate_summary`.

Если в профиле уже есть `summary` и aggregate summary рассчитан, merge-ит CPU
поля aggregate-среза в итоговый `profile.summary`.

### `maybe_remember_cpu_summary`

Параметры: `profile`, `mode`, `now_ms`.

Сохраняет свежий CPU summary в `:persistent_term`, если профиль содержит
`totalCpuPercent` и текущий режим действительно собирал CPU (`:per_stream` или
`:aggregate`).

### `maybe_apply_cached_cpu_summary`

Параметры: `profile`, `mode`.

Для режима `:cached` подмешивает последний сохранённый CPU summary в текущий
profile. Для остальных режимов возвращает profile без изменений.

### `aggregate_cpu_summary`

Параметры: `mode`, `now_ms`, `logical_cores`, `samples`.

В aggregate mode снимает общий native thread CPU sample, сравнивает его с
предыдущим sample и возвращает compact CPU summary без per-stream обхода.

### `aggregate_cpu_sample_too_recent?`

Параметры: `previous`, `now_ms`.

Проверяет, не был ли aggregate CPU sample снят слишком недавно. Защищает
history polling от слишком частого чтения `/proc`.

### `cached_cpu_summary`

Параметры: нет.

Читает сохранённый CPU summary из `:persistent_term`.

## Native thread CPU sampling

### `invalid_native_thread_sample?`

Параметры: `sample`, `previous`, `samples`.

Объединённая проверка aggregate native thread sample: отбрасывает пустые,
слишком свежие или нулевые delta-срезы.

### `invalid_zero_native_thread_delta?`

Параметры: `sample`, `previous`, `samples`.

Проверяет ситуацию, когда native thread samples есть, но общий CPU delta равен
нулю и такой срез нельзя использовать для процента CPU.

### `native_thread_samples?`

Параметры: `samples`.

Возвращает `true`, если список stream samples содержит хотя бы один sample с
`source_kind == "native_thread"`.

### `aggregate_cpu_summary_from_sample`

Параметры: `sample`, `cpu_percent`.

Преобразует aggregate native thread sample в поля summary: общий CPU,
native/process CPU, число sampled/native/process streams.

### `native_thread_cpu_percent`

Параметры: `current_sample`, `previous_sample`, `current_total`,
`previous_total`, `cores`.

Считает CPU percent native thread-ов по delta между двумя samples и общей
delta `/proc/stat`. Поддерживает both by-tid matching и fallback на aggregate
`cpu_time_jiffies`.

### `native_thread_cpu_delta`

Параметры: `current_sample`, `previous_sample`.

Возвращает delta CPU jiffies между текущим и предыдущим native-thread sample.
Сначала матчится по `by_tid`, затем использует aggregate `cpu_time_jiffies`.

### `beam_task_stats`

Параметры: `pid`.

Читает `/proc/<pid>/task`, парсит task stat files и возвращает aggregate thread
CPU, count и map `by_tid`.

### `invalid_empty_native_thread_sample?`

Параметры: `sample`, `previous`, `samples`.

Отбрасывает empty task sample, если ранее task sample был непустым и у running
streams есть native thread-источники CPU.

### `parse_task_stat_line`

Параметры: `line`.

Парсит одну строку `/proc/<pid>/task/<tid>/stat`, извлекает `tid` и CPU time
из `utime + stime`.

### `proc_cpu_total`

Параметры: нет.

Читает aggregate CPU jiffies из первой строки `/proc/stat`.

### `proc_stat_cpu_time`

Параметры: `path`.

Читает proc stat file процесса или thread-а и возвращает CPU time jiffies.

### `logical_core_count`

Параметры: нет.

Возвращает количество logical cores по `System.schedulers_online/0`, с fallback
на `System.schedulers/0`.

### `cpu_source`

Параметры: `native_thread_id`, `os_pid`.

Выбирает источник CPU для stream sample: native thread `{beam_pid, tid}` имеет
приоритет над process pid.

### `cpu_time_jiffies`

Параметры: `source`.

Читает jiffies для `{:native_thread, beam_pid, tid}` или `{:process, pid}`.

### `source_kind`

Параметры: `source`.

Преобразует CPU source tuple в строку `"native_thread"`, `"process"` или
`"unknown"`.

### `source_id`

Параметры: `source`.

Строит стабильный id источника CPU: `tid:<pid>:<tid>` или `pid:<pid>`.

## Stream samples и rows

### `stream_sample`

Параметры: `camera`, `runtime`, `config`, `include_cpu`.

Создаёт raw sample для running камеры: producer, source scheme, native thread
id/name, pid, CPU source, uptime и нормализованные ingest stats.

### `annotate_sample`

Параметры: `sample`, `previous`, `total_delta`, `logical_cores`,
`elapsed_seconds`, `now_unix_ms`.

Главная функция per-stream row. Берёт текущий sample и предыдущий sample того
же source, считает packet/byte rates, CPU percent, wall-time rates по стадиям,
avg/call/byte метрики, direct archive breakdown и итоговый map для Dashboard.

### `sort_key`

Параметры: `row`.

Возвращает sort key для строк streams. Приоритет отдаётся rows с высокой
нагрузкой/pressure, затем имени.

### `stage_pressure`

Параметры: `row`.

Оценивает pressure строки по сумме ключевых stage rates, чтобы сортировать
самые дорогие потоки выше.

### `maybe_limit`

Параметры: `rows`, `limit`.

Если `limit` положительный integer, возвращает первые `limit` строк, иначе
оставляет список без изменений.

## Summary и totals

### `summary_from_streams`

Параметры: `samples`, `streams`.

Строит summary на основе raw samples и уже аннотированных stream rows. Добавляет
`streamStats` для min/max/avg по stream metrics.

### `summary_from_samples`

Параметры: `samples`, `previous`, `total_delta`, `logical_cores`,
`elapsed_seconds`.

Строит aggregate-only summary без materialization per-stream rows. Используется
для дешёвых status/history calls.

### `summary_map`

Параметры: `totals`.

Преобразует внутренний accumulator totals в публичный summary map с totals,
ratios, avg values и breakdowns.

### `base_summary_totals`

Параметры: нет.

Создаёт начальный accumulator со всеми numeric/map fields, которые затем
заполняют `count_sample/2`, `add_total/3` и другие helpers.

### `count_sample`

Параметры: `totals`, `sample`.

Учитывает один stream sample в totals: running count, CPU source kind, uptime,
producer/output/direct mode/source breakdowns.

### `add_stream_totals`

Параметры: `totals`, `streams`.

Суммирует уже рассчитанные поля аннотированных stream rows в общий totals map.

### `add_ffmpeg_uptime`

Параметры: `totals`, `uptime_seconds`.

Обновляет min/max/sum/count uptime FFmpeg/native ingest процесса.

### `add_cpu_by_source_kind`

Параметры: `totals`, `source_kind`, `cpu_percent`.

Разносит CPU percent по bucket-ам `"native_thread"` и `"process"`.

### `increment`

Параметры: `totals`, `key`.

Увеличивает integer counter в accumulator.

### `maybe_increment`

Параметры: `totals`, `key`, `condition`.

Увеличивает counter только при истинном `condition`.

### `add_total`

Параметры: `totals`, `key`, `value`.

Добавляет numeric `value` к суммарному полю accumulator.

### `add_total_map`

Параметры: `totals`, `key`, `values`.

Складывает map counters/rates по ключам, например packet size buckets.

### `add_max`

Параметры: `totals`, `key`, `value`.

Обновляет максимум для numeric поля.

### `uptime_min`

Параметры: `totals`.

Возвращает минимальный uptime, если он был накоплен.

### `uptime_max`

Параметры: `totals`.

Возвращает максимальный uptime, если он был накоплен.

### `uptime_avg`

Параметры: `totals`.

Возвращает средний uptime по `ffmpegUptimeTotalSeconds /
ffmpegUptimeCount`.

## Stream stats и breakdowns

### `stream_stats_from_streams`

Параметры: `streams`.

Строит compact stats по списку stream rows: min/max/avg для выбранных metrics.

### `metric_stats`

Параметры: `streams`, `metric`.

Считает stats одного metric по списку streams.

### `metric_value`

Параметры: `stream`, `keys` или `key`.

Достаёт значение metric из stream map. Поддерживает список fallback keys.

### `add_direct_mux_mode`

Параметры: `totals`, `sample`.

Добавляет breakdown по `directMuxMode` из `sample.stats`.

### `add_direct_mp4_fragment_mode`

Параметры: `totals`, `sample`.

Добавляет breakdown по `directMp4FragmentMode`.

### `add_output_mode`

Параметры: `totals`, `sample`.

Добавляет breakdown по output mode из `sample.stats.outputMode` или legacy
`sample.outputMode`.

### `add_rtsp_transport`

Параметры: `totals`, `sample`.

Добавляет breakdown по RTSP transport.

### `add_source_scheme`

Параметры: `totals`, `sample`.

Добавляет breakdown по scheme источника (`rtsp`, `http`, `unknown` и т.п.).

### `add_stream_breakdowns`

Параметры: `totals`, `stream`.

Добавляет breakdown values из уже аннотированной stream row.

### `add_sample_breakdowns`

Параметры: `totals`, `sample`, `cpu_percent`, `stats`, `previous_stats`,
`elapsed_seconds`.

Добавляет breakdown metrics из raw sample и delta stats: CPU, packet/byte
rates, write/mux/read stages и counters.

### `breakdown_metrics_from_stream`

Параметры: `stream`.

Преобразует публичную stream row в metrics map, пригодную для breakdown
aggregation.

### `add_breakdown`

Параметры: `totals`, `key`, `group`, `metrics`.

Добавляет metrics к breakdown group внутри accumulator, создавая entry при
первом появлении group.

### `video_profile_key`

Параметры: `stream`.

Строит group key для video profile breakdown из codec, resolution и FPS.

### `video_profile_fps`

Параметры: `fps`.

Фильтрует FPS: допускает разумные значения `0 < fps <= 240`, остальные
заменяет на `nil`.

### `format_fps`

Параметры: `fps`.

Форматирует FPS для ключа breakdown: целые без дробной части, дробные с
округлением.

### `breakdown_entry`

Параметры: `metrics`.

Создаёт начальную структуру breakdown entry из одного metrics map.

### `merge_breakdown_entry`

Параметры: `entry`, `metrics`.

Суммирует очередной metrics map в существующую breakdown entry.

### `finalize_breakdown`

Параметры: `breakdown`.

Финализирует breakdown map: добавляет derived avg/ratio поля и приводит
entries к публичному виду.

## Delta/rate math

### `current_usage_sample`

Параметры: `now_ms`, `aggregate_total`, `samples`.

Собирает текущий usage sample для хранения в `:persistent_term`: timestamp,
aggregate CPU total и map samples by source id.

### `previous_sample`

Параметры: `previous`, `source_id`.

Достаёт прошлый sample конкретного stream/source из предыдущего usage sample.

### `interval_ms`

Параметры: `current`, `previous`.

Возвращает разницу `collected_at_ms` между текущим и предыдущим sample.

### `elapsed_seconds`

Параметры: `interval_ms`.

Переводит положительный interval в секунды. Невалидные значения дают `nil`.

### `total_delta`

Параметры: `current`, `previous`.

Возвращает delta aggregate CPU total между двумя samples.

### `cpu_percent`

Параметры: `current_cpu`, `previous`, `total_delta`, `cores`.

Считает CPU percent для одного stream/source из jiffies delta, total CPU delta
и числа cores.

### `counter_rate`

Параметры: `current`, `previous`, `elapsed_seconds`.

Считает rate/sec для monotonically increasing counters.

### `counter_map_rate`

Параметры: `current`, `previous`, `elapsed_seconds`.

Считает rate/sec по каждому ключу map counters.

### `counter_delta`

Параметры: `current`, `previous`.

Возвращает положительную delta counter-а.

### `ns_rate`

Параметры: `current`, `previous`, `elapsed_seconds`.

Считает rate в `ms/s` из nanosecond counters.

### `stage_rate`

Параметры: `stats`, `previous_stats`, `key`, `elapsed_seconds`.

Достаёт nanosecond counter stage-а из текущих/предыдущих stats и возвращает
`ms/s`.

### `stage_self_rate`

Параметры: `stats`, `previous_stats`, `total_key`, `nested_key`,
`elapsed_seconds`.

Считает self-time stage-а как `stage_rate(total_key) - stage_rate(nested_key)`.

### `subtract_rate`

Параметры: `total`, `nested`.

Вычитает nested rate из total rate, если оба значения числовые.

### `sum_rates`

Параметры: `rates`.

Суммирует список числовых rates, игнорируя `nil`.

### `avg_wait_ms`

Параметры: `current_wait_ns`, `previous_wait_ns`, `current_requests`,
`previous_requests`.

Считает среднее ожидание на request по delta wait ns и delta request count.

### `avg_delta`

Параметры: `current_total`, `previous_total`, `current_count`,
`previous_count`.

Считает среднее значение по двум monotonically increasing totals/counts.

### `avg_from_rates`

Параметры: `wait_ms_per_second`, `requests_per_second`.

Считает среднее `ms/request` из двух rates.

### `avg_ms_per_megabyte`

Параметры: `ms_per_second`, `bytes_per_second`.

Считает `ms/MB` из wall/CPU rate и byte rate.

### `ratio_from_rates`

Параметры: `part`, `total`.

Возвращает ratio `part / total`, если total положительный.

### `stage_sample_state`

Параметры: `rates_ready`, `packet_delta`.

Классифицирует качество stage sample: `warming`, `no_packet_delta`, `ready`
или `unknown`.

### `ns_to_ms`

Параметры: `value`.

Конвертирует nanoseconds в milliseconds.

### `us_to_ms`

Параметры: `value`.

Конвертирует microseconds в milliseconds.

## Нормализация stats и metadata

### `normalize_stats`

Параметры: `stats`.

Приводит raw native ingest stats map к единому atom-key map со всеми counters,
stage timers, modes, metadata и map fields с default values.

### `normalize_metadata`

Параметры: `metadata`.

Нормализует media metadata в `%{streams: [...], format: %{...}}`.

### `normalize_metadata_streams`

Параметры: `streams`.

Нормализует список stream metadata maps.

### `normalize_metadata_stream`

Параметры: `stream`.

Нормализует один media stream: codec type/name, width/height, frame rate,
sample rate и channel layout.

### `normalize_metadata_format`

Параметры: `format`.

Нормализует format metadata: duration, bit rate, format name и tags.

### `primary_video_metadata`

Параметры: `stats`.

Выбирает первый video stream из metadata и возвращает video profile поля
вместе с format-level metadata.

### `metadata_value`

Параметры: `map`, `keys` или `key`.

Достаёт значение metadata по atom/binary key с fallback list support.

### `stat_int`

Параметры: `stats`, `key`.

Достаёт значение stat и приводит его к integer.

### `stat_string`

Параметры: `stats`, `key`.

Достаёт значение stat и приводит его к normalized string/direct mux mode.

### `source_scheme`

Параметры: `source`.

Парсит scheme URI источника камеры. При отсутствии scheme возвращает
`"unknown"`.

### `input_idle_ms`

Параметры: `last_packet_unix_ms`, `now_unix_ms`.

Считает сколько миллисекунд поток не получал входных packet-ов.

### `normalize_direct_mux_mode`

Параметры: `value`.

Нормализует direct mux mode из `nil`, binary или atom в строку/`nil`.

### `get_stat`

Параметры: `stats`, `key`.

Достаёт поле stats как по atom key, так и по binary key.

### `normalize_string_map`

Параметры: `map`.

Фильтрует map до string-key/numeric-value вида.

### `normalize_int_map`

Параметры: `map`.

Фильтрует map до string-key/integer-value вида.

### `normalize_string_key`

Параметры: `key`.

Приводит binary/atom key к непустой строке.

### `positive_int`

Параметры: `value`.

Оставляет только положительные integer значения.

### `blank_to_nil`

Параметры: `value`.

Преобразует пустые/whitespace-only строки в `nil`.

### `parse_int`

Параметры: `value`.

Парсит integer из строки или возвращает integer как есть.

### `frame_rate`

Параметры: `value`.

Парсит FPS из строки вида `"25/1"`, числа или decimal string.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
