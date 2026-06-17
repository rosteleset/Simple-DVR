# `SesameDvr.Camera.FFprobe`

Файл: `lib/sesame_dvr/camera/ffprobe.ex`

Асинхронный запуск внешнего `ffprobe` для камеры. Модуль резервирует probe run
в `FFprobeStore`, ограничивает частоту и параллельность, запускает task,
преобразует JSON output в normalized result, сохраняет результат и пишет
diagnostic events/logs.

## Публичные функции

### `start_async(camera, opts \\ [])`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `opts` - options probe run.

Запускает probe task через `start_task/2` и нормализует успешный старт в `:ok`.
Если probe пропущен, возвращает `{:skip, reason}`.

### `start_task(camera, opts \\ [])`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `opts` - options: `:min_interval_ms`, `:max_concurrency`, `:timeout_ms`.

Резервирует probe в `FFprobeStore.reserve/4`. При успехе стартует task в
`SesameDvr.FFprobeTaskSupervisor`. Если task стартовать не удалось, отменяет
reservation, пишет warning в logs/events и возвращает `{:skip, :start_failed}`.

### `run(camera, opts \\ [])`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `opts` - options, сейчас используется `:timeout_ms`.

Ищет executable `ffprobe`. Если не найден, строит error result. Если найден,
строит args, запускает command, преобразует output через `result_from_command/4`
и вызывает `persist_and_log/2`.

## Option helpers

### `ffprobe_max_concurrency(opts)`

Параметры:

- `opts` - keyword options probe run.

Берёт `:max_concurrency` из opts или `Store.get().ffprobe_max_concurrency`,
затем нормализует значение.

### `normalize_max_concurrency(value)`

Параметры:

- `value` - raw max concurrency.

Возвращает положительное integer значение или default `3`.

## Command execution

### `build_args(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Собирает аргументы ffprobe: quiet error output, format/streams/programs/chapter
JSON и source URL. Для RTSP/R TSP добавляет TCP transport.

### `maybe_add_rtsp_transport(args, source)`

Параметры:

- `args` - текущий список args.
- `source` - camera source URL.

Если source начинается с `rtsp://` или `rtsps://`, добавляет
`-rtsp_transport tcp`.

### `run_command(ffprobe, args, timeout_ms)`

Параметры:

- `ffprobe` - путь к executable.
- `args` - аргументы запуска.
- `timeout_ms` - timeout task-а.

Запускает command в Task, ждёт `timeout_ms`, при timeout делает brutal kill и
возвращает `{:timeout, timeout_ms}`. Ошибки command wrapper-а возвращаются как
`{:error, reason}`.

### `run_with_stderr_capture(ffprobe, args)`

Параметры:

- `ffprobe` - путь к executable.
- `args` - аргументы запуска.

Запускает ffprobe через shell wrapper, stdout возвращает как output, stderr
пишет во временный файл и затем читает отдельно. Временный файл удаляется в
`after`.

## Result builders

### `result_from_command(result, camera, args, timeout_ms)`

Параметры:

- `result` - результат `run_command/3`.
- `camera` - `%SesameDvr.Config.Camera{}`.
- `args` - аргументы ffprobe.
- `timeout_ms` - timeout probe run.

Обрабатывает все формы результата: success с/без stderr, non-zero exit,
wrapper error и timeout. Success JSON декодируется через `Jason.decode/1`;
ошибка декодирования превращается в error result.

### `ok_result(camera, args, decoded, stderr, timeout_ms)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `args` - аргументы ffprobe.
- `decoded` - decoded JSON map.
- `stderr` - captured stderr.
- `timeout_ms` - timeout probe run.

Собирает normalized success map: status, timestamp, source, args, exit status,
timeout, streams/programs/chapters/format. Непустой stderr добавляет в result.

### `error_result(camera, args, fields)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `args` - аргументы ffprobe.
- `fields` - error-specific fields.

Собирает normalized error map со status, timestamp, source и args.

### `persist_and_log(camera, result)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `result` - success/error result map.

Если камера с тем же source всё ещё есть в config, завершает reservation через
`FFprobeStore.complete/3`, пишет log в `FFmpegLogStore` и event в
`EventLogStore`. Если камера изменилась или удалена, отменяет reservation.

### `current_camera?(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Проверяет, что камера ещё есть в `Config.Store` и её source не изменился.

## Summary helpers

### `probe_summary(result)`

Параметры:

- `result` - ffprobe result map.

Строит короткую строку summary по streams. Если streams нет, возвращает
`"no streams"`.

### `stream_summary(stream)`

Параметры:

- `stream` - ffprobe stream map.

Собирает краткое описание stream: codec type/name, resolution, avg frame rate.

### `resolution(stream)`

Параметры:

- `stream` - ffprobe stream map.

Для integer `width`/`height` возвращает строку `WIDTHxHEIGHT`, иначе `nil`.

### `blank?(value)`

Параметры:

- `value` - значение части summary.

Считает пустыми `nil`, `""` и `"0/0"`.

### `truncate_output(output)`

Параметры:

- `output` - stdout/stderr string.

Ограничивает output `@max_output_bytes`, добавляя marker truncation.

### `timestamp()`

Параметры: нет.

Возвращает текущий UTC timestamp в ISO8601.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
