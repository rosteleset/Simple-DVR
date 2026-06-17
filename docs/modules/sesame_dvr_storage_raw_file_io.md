# `SesameDvr.Storage.RawFileIO`

Файл: `lib/sesame_dvr/storage/raw_file_io.ex`.

`RawFileIO` - единая обёртка для низкоуровневых файловых операций. Модуль
предпочитает native/raw fast paths (`FFmpegIngest.raw_file_*`, `:prim_file`,
`:file` с `:raw`), но имеет BEAM fallback для окружений без native support.

Операции могут быть выполнены напрямую или через `DiskIoScheduler`/`NativeIoGateway`,
если caller передал `opts[:io_lane]`. Параллельно модуль собирает ETS-метрики
по операциям, latency, bytes/items и breakdown ошибок по классу пути.

## Публичный API

### `tmp_path`

Параметры: `path`.

Строит уникальный временный путь рядом с целевым файлом: добавляет timestamp,
monotonic suffix и `.tmp`.

### `stats`

Параметры: нет.

Возвращает raw IO statistics: список операций, error breakdown и aggregate
totals. Читает две ETS таблицы: обычные operation stats и error stats.

### `reset_stats`

Параметры: нет.

Очищает обе ETS таблицы статистики.

### `read`

Параметры: `path`.

Читает файл целиком. Сначала пробует raw `:prim_file.read_file/1`, затем
fallback на `read_open/1`. Возвращает `{:ok, binary}` или `{:error, reason}`.

### `read_optional`

Параметры: `path`.

То же, что `read/1`, но `:enoent` нормализует в `:missing`.

### `read_tail`

Параметры: `path`, `max_bytes`.

Читает последние `max_bytes` файла через raw file handle: stat -> open ->
seek -> read.

### `write`

Параметры: `path`, `payload`, `opts \\ []`.

Записывает payload в файл с перезаписью. Если в opts задан `:io_lane`,
операция проходит через `schedule_raw_io/4`.

### `append`

Параметры: `path`, `payload`, `opts \\ []`.

Дозаписывает payload в конец файла.

### `pwrite`

Параметры: `path`, `writes`, `opts \\ []`.

Выполняет список positional writes `{offset, payload}`. В native path это один
вызов `raw_file_pwrite`; fallback открывает файл и делает `:file.pwrite/3`
последовательно.

### `stat`

Параметры: `path`.

Возвращает `File.Stat` через raw info path или `File.stat/1` fallback.

### `stat_optional`

Параметры: `path`.

То же, что `stat/1`, но `:enoent` возвращает как `:missing`.

### `exists?`

Параметры: `path`.

Проверяет существование пути через `do_stat/1`.

### `regular?`

Параметры: `path`.

Возвращает `true`, если путь существует и имеет `type: :regular`.

### `dir?`

Параметры: `path`.

Возвращает `true`, если путь существует и имеет `type: :directory`.

### `ls`

Параметры: `path`.

Возвращает entries директории через raw list dir или `File.ls/1`.

### `ls_optional`

Параметры: `path`.

То же, что `ls/1`, но отсутствующую директорию возвращает как `{:ok, []}`.

### `mkdir_p`

Параметры: `path`, `opts \\ []`.

Рекурсивно создаёт директорию. При `opts[:io_lane]` операция идёт через
scheduler/native gateway.

### `rename`

Параметры: `source`, `target`, `opts \\ []`.

Переименовывает файл/путь через native raw rename, `:prim_file.rename/2` или
`File.rename/2`.

### `rm`

Параметры: `path`, `opts \\ []`.

Удаляет файл через native raw rm или `File.rm/1`.

### `rmdir`

Параметры: `path`, `opts \\ []`.

Удаляет пустую директорию через native raw rmdir или `File.rmdir/1`.

### `rm_rf`

Параметры: `path`, `opts \\ []`.

Рекурсивно удаляет путь с защитой от опасных путей. Native path использует
`FFmpegIngest.raw_file_rm_rf/1`, fallback - shell `rm -rf` или `File.rm_rf/1`.

### `rm_batch`

Параметры: `paths`, `recursive? \\ false`, `opts \\ []`.

Удаляет batch путей через native `raw_file_rm_batch/2`. Перед вызовом expand-ит
пути и проверяет unsafe paths.

## Read/write fallback helpers

### `read_open`

Параметры: `path`.

Открывает файл в `[:read, :raw, :binary]`, читает chunks через `read_chunks/2`
и закрывает handle.

### `read_open_optional`

Параметры: `path`.

Wrapper вокруг `read_open/1`, превращающий `{:error, :enoent}` в `:missing`.

### `read_chunks`

Параметры: `file`, `acc`.

Рекурсивно читает raw file handle chunks по `@chunk_size` и возвращает binary.

### `write_and_close`

Параметры: `file`, `payload`.

Пишет payload в file handle, закрывает его и возвращает первую ошибку write или
close.

### `do_write`

Параметры: `path`, `payload`.

Пишет файл через `native_raw_file_write/3`; если native unavailable, открывает
raw file handle и вызывает `write_and_close/2`.

### `do_append`

Параметры: `path`, `payload`.

Append-вариант `do_write/2`.

### `do_pwrite`

Параметры: `path`, `writes`.

Пробует native pwrite, при unavailable вызывает `do_pwrite_beam/2`.

### `do_pwrite_beam`

Параметры: `path`, `writes`.

Fallback positional write через raw file handle и последовательный
`:file.pwrite/3`.

### `do_stat`

Параметры: `path`.

Читает stat через `raw_file_info/1` или `File.stat/1`.

### `do_ls`

Параметры: `path`.

Читает directory entries через raw list dir или `File.ls/1`.

### `do_mkdir_p`

Параметры: `path`.

Рекурсивная реализация `mkdir_p/2`. Для root/empty path возвращает `:ok`, для
остальных сначала создаёт parent.

### `do_rename`

Параметры: `source`, `target`.

Реализация rename с native/prim_file/File fallback.

### `do_rm`

Параметры: `path`.

Реализация удаления файла с native/File fallback.

### `do_rmdir`

Параметры: `path`.

Реализация удаления директории с native/File fallback.

### `do_rm_rf`

Параметры: `path`, `opts`.

Проверяет expanded path на безопасность, затем вызывает native rm_rf или
`do_rm_rf_beam/2`.

### `do_rm_rf_beam`

Параметры: `expanded`, `opts`.

BEAM/shell fallback для recursive delete: отсутствующий путь возвращает
`:missing`, иначе предпочитает executable `rm`.

## Native/raw backends

### `native_raw_file_write`

Параметры: `path`, `payload`, `append?`.

Вызывает `FFmpegIngest.raw_file_write/3`, если payload binary; иначе возвращает
`:unavailable`.

### `native_raw_file_pwrite`

Параметры: `path`, `writes`.

Вызывает `FFmpegIngest.raw_file_pwrite/2`.

### `native_raw_file_result`

Параметры: `function`, `args`.

Динамически вызывает raw-file NIF функцию в `FFmpegIngest`.

### `raw_read_file`

Параметры: `path`.

Использует `:prim_file.read_file/1`, если функция доступна.

### `raw_file_info`

Параметры: `path`.

Использует `:prim_file.read_file_info/2` и конвертирует record в `File.Stat`.

### `raw_list_dir`

Параметры: `path`.

Использует `:prim_file.list_dir/1`, если доступно.

### `raw_make_dir`

Параметры: `path`.

Использует `:prim_file.make_dir/1`, если доступно, иначе `File.mkdir/1`.

### `entry_to_string`

Параметры: `entry`.

Нормализует directory entry из binary/list/term в string.

## Safety и legacy helpers

### `legacy_exists?`

Параметры: `path`.

Проверяет существование через `do_stat/1`.

### `legacy_dir?`

Параметры: `path`.

Проверяет, что путь является директорией, через `do_stat/1`.

### `unsafe_rm_rf_path?`

Параметры: `path`.

Запрещает recursive delete для `/`, пустого пути, `.` и `..`.

## Scheduler и NativeIoGateway integration

### `schedule_raw_io`

Параметры: `path`, `opts`, `metric_spec`, `fun`.

Если `opts[:io_lane]` не задан, выполняет `fun.()` напрямую. Если задан,
вызывает `DiskIoScheduler.run/4` с `native_gateway: :raw`, volume из
`opts[:io_volume]` или path и metrics callback.

### `raw_io_native_gateway_bytes`

Параметры: `metric_spec`.

Достаёт bytes из metric spec для native gateway accounting.

### `raw_io_metrics`

Параметры: `result`, `metrics_or_fun`.

Возвращает metrics для scheduler release: вызывает function metric spec или
возвращает map при успешном результате.

### `rm_rf_metrics`

Параметры: `result`.

Для успешного recursive delete возвращает `%{dirs: 1, ops: 1}`, иначе пустые
metrics.

## Raw metrics

### `with_raw_metric`

Параметры: `operation`, `opts`, `fun`.

Измеряет время выполнения raw operation, вычисляет bytes/items, пишет operation
stats и error stats, затем возвращает исходный result.

### `record_raw_metric`

Параметры: `operation`, `started_us`, `result`, `bytes`, `items`.

Обновляет ETS counters: calls, ok/errors, bytes, total/max/last latency и item
count.

### `maybe_record_raw_error_metric`

Параметры: `operation`, `result`, `path`.

Если result ошибочный, увеличивает counter для `{operation, reason, pathClass}`.

### `ensure_stats_table`

Параметры: `table`.

Создаёт named ETS table для stats/error stats с read/write concurrency.

### `maybe_update_max_us`

Параметры: `table`, `operation`, `elapsed_us`.

Обновляет max latency operation-а, если новый elapsed больше текущего max.

### `stats_row`

Параметры: `ets_row`.

Преобразует ETS operation tuple в public map.

### `error_stats_row`

Параметры: `ets_row`.

Преобразует ETS error tuple в public map с operation/reason/pathClass/errors.

### `stats_totals`

Параметры: `rows`.

Суммирует operation rows в aggregate totals.

### `metric_bytes`

Параметры: `bytes`, `result`.

Использует явно переданные bytes или вычисляет bytes из результата.

### `result_bytes`

Параметры: `result`.

Возвращает размер payload из `{:ok, payload}` или `0`.

### `error_result?`

Параметры: `result`.

Проверяет, является ли result ошибкой.

### `error_reason`

Параметры: `result`.

Извлекает и нормализует reason из ошибочного result.

### `normalize_error_reason`

Параметры: `reason`.

Atom reason оставляет как есть; tuple с atom reason берёт по первому элементу;
прочее превращает в `:other`.

### `reason_to_string`

Параметры: `reason`.

Atom превращает в строку, остальные значения форматирует через `inspect/1`.

### `path_class`

Параметры: `path`.

Классифицирует путь для error breakdown: `:proc`, `:sysfs`, `:timelapse`,
`:hour_index`, `:camera_index`, `:volume_index`, `:archive`, `:other`,
`:unknown`.

### `us_to_ms`

Параметры: `value`.

Конвертирует microseconds в milliseconds float.

### `payload_bytes`

Параметры: `payload`.

Возвращает `IO.iodata_length/1`; при ошибке возвращает `0`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
