# `SesameDvr.Camera.Manager`

Файл: `lib/sesame_dvr/camera/manager.ex`

Высокоуровневый lifecycle manager камеры. Отвечает за подготовку директорий,
проверку license, запуск/остановку runtime ingest процесса, запуск/остановку
`DVR.SegmentIndex`, фиксацию runtime state и event log entries.

## Публичные функции

### `ensure_started(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Создаёт директории камеры, проверяет runtime desired state через
`RuntimeState.runtime_enabled?/2`, требует валидную license, запускает segment
index, помечает archive changed и запускает runtime процесс камеры.

### `start_runtime(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Принудительно запускает runtime для камеры: license check, camera dirs, segment
index, `SegmentIndex.archive_changed/2` и `ensure_runtime_started/1`.

### `restart(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Останавливает камеру по имени через `stop/1`, затем снова вызывает
`ensure_started/1`.

### `stop(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Синхронно останавливает runtime process, затем segment index.

### `stop_runtime(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Ищет runtime process через registry. Если найден supervisor/runner, останавливает
его соответствующим способом и вызывает `mark_runtime_stopped/2`. Если процесса
нет, только чистит runtime status без log event.

### `request_stop_runtime(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Быстрый stop-request path: сразу ставит `RuntimeState` в stopped, просит
`FFmpegRunner` остановиться для direct runner model и ставит async stop task в
`Camera.AsyncStopper`.

### `ensure_segment_index_started(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Запускает segment index. В sharded режиме делегирует в
`SegmentIndex.ensure_started/1`, иначе стартует child в
`SegmentIndexDynamicSupervisor`.

### `supervisor_running?(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Возвращает true, если registry lookup нашёл runtime supervisor или direct
runner.

### `runtime_status(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Берёт status из `RuntimeState.runtime_status/1` и дополняет
`supervisor_running` фактической registry-проверкой.

## Runtime process helpers

### `ensure_runtime_started(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Запускает runtime с default retry budget для `:already_present`.

### `ensure_runtime_started(camera, retries_left)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `retries_left` - сколько раз повторять старт при `:already_present`.

Стартует child в `CameraDynamicSupervisor`. При успехе пишет event log
`camera_supervisor_started`. `:already_started` считается успехом,
`:already_present` ретраится с короткой паузой.

### `runtime_child_spec(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Выбирает child spec: direct `FFmpegRunner` при
`SesameDvr.camera_runtime_direct?/0`, иначе per-camera supervisor.

### `runtime_pid(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Ищет сначала `{:camera_supervisor, camera_name}`, затем
`{:ffmpeg_runner, camera_name}` в `SesameDvr.Registry`. Возвращает
`{:ok, pid, :supervisor | :runner}` или `[]`.

### `stop_runtime_process(pid, type)`

Параметры:

- `pid` - pid runtime process.
- `type` - `:supervisor` или `:runner`.

Делегирует в `stop_runtime_supervisor/1` или `stop_runtime_runner/1`.

### `stop_runtime_supervisor(pid)`

Параметры:

- `pid` - pid per-camera supervisor.

Останавливает supervisor через `Supervisor.stop/3` с timeout 15s. `:noproc` и
shutdown exits считаются успешной остановкой.

### `stop_runtime_runner(pid)`

Параметры:

- `pid` - pid direct `FFmpegRunner`.

Пытается terminate child в `CameraDynamicSupervisor`. Если child не найден, но
process жив, останавливает его как unowned runner.

### `stop_unowned_runtime_runner(pid)`

Параметры:

- `pid` - pid direct runner, которого нет в dynamic supervisor.

Если process alive, вызывает `GenServer.stop/3`; иначе возвращает `:ok`.

### `enqueue_async_stop(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Ставит camera в `AsyncStopper.request/1`. Если AsyncStopper не запущен,
fallback-ит на синхронный `stop_runtime/1`.

### `mark_runtime_stopped(camera_name, opts \\ [])`

Параметры:

- `camera_name` - technical camera name.
- `opts` - options, сейчас используется `:log_event?`.

Чистит `RuntimeState`, сообщает `SegmentIndex.runtime_stopped/1` и пишет event
log `camera_supervisor_stopped`, если `log_event?` не false.

## Segment index helpers

### `log_segment_index_start_result(result, camera_name)`

Параметры:

- `result` - результат старта segment index.
- `camera_name` - technical camera name.

Нормализует результаты старта: success логируется debug-событием,
`already_started`/`already_present` считаются ok, остальные ошибки возвращаются.

### `log_segment_index_started(camera_name)`

Параметры:

- `camera_name` - technical camera name.

При включённом debug пишет event log `segment_index_started`.

### `stop_segment_index(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Останавливает segment index. В sharded режиме делегирует `SegmentIndex.stop/1`,
иначе ищет per-camera process в registry и terminate-ит child.

### `log_segment_index_stop_result(result, camera_name)`

Параметры:

- `result` - результат остановки segment index.
- `camera_name` - technical camera name.

Нормализует результат stop: `:ok` логируется, `:not_found` считается ok,
остальные ошибки возвращаются.

### `log_segment_index_stopped(camera_name)`

Параметры:

- `camera_name` - technical camera name.

При включённом debug пишет event log `segment_index_stopped`.

## Storage helper

### `ensure_camera_dir(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Берёт текущий config из `Config.Store.get/0` и создаёт директории камеры через
`ArchiveStorage.ensure_camera_dirs/2`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
