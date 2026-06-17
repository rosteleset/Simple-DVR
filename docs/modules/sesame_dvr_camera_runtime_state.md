# `SesameDvr.Camera.RuntimeState`

Файл: `lib/sesame_dvr/camera/runtime_state.ex`

ETS-backed runtime state камер. Хранит две независимые таблицы: runtime override
(`:started`/`:stopped`) и compact status, который публикует runner. Agent нужен
для boot-time создания таблиц, а reads/writes идут напрямую через ETS.

## Публичные функции

### `start_link(opts)`

Параметры:

- `opts` - startup options, сейчас не используются.

Стартует Agent и создаёт ETS tables overrides/status, если их ещё нет.

### `get(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Возвращает runtime override `:started`/`:stopped` или `nil`.

### `overrides(camera_names)`

Параметры:

- `camera_names` - список technical camera names.

Возвращает map только для камер, у которых есть runtime override.

### `set(camera_name, override)`

Параметры:

- `camera_name` - technical camera name.
- `override` - `:started` или `:stopped`.

Пишет runtime override в ETS, если table существует.

### `clear(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Удаляет runtime override камеры.

### `runtime_enabled?(camera_name, config_enabled)`

Параметры:

- `camera_name` - technical camera name.
- `config_enabled` - значение `camera.enabled` из config.

Возвращает desired runtime state: override имеет приоритет над config, иначе
используется `config_enabled && camera_runtime_autostart?/0`.

### `put_status(camera_name, status)`

Параметры:

- `camera_name` - technical camera name.
- `status` - full status map от runner-а.

Пишет compact status в status ETS. В compact status добавляется `runner_pid`,
если его нет.

### `clear_status(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Удаляет runtime status камеры.

### `status(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Возвращает live status камеры. Если status содержит `runner_pid`, но process
уже умер, возвращает `nil`.

### `statuses(camera_names)`

Параметры:

- `camera_names` - список technical camera names.

Возвращает map `camera_name => status | nil` для всех переданных имён.

### `runtime_statuses(cameras)`

Параметры:

- `cameras` - список `%SesameDvr.Config.Camera{}`.

Batch helper: одним проходом читает statuses и overrides, затем строит
runtime-status map для каждой камеры.

### `runtime_status(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Строит runtime status одной камеры, читая её status/override из ETS.

### `runtime_status(camera, statuses, overrides)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `statuses` - map заранее прочитанных statuses.
- `overrides` - map заранее прочитанных overrides.

Объединяет runner status, config enabled и runtime override. Добавляет
`runtime_desired`, `runtime_override`, `supervisor_running`, uptime/stopping
flags и убирает внутренний `runner_pid`.

## Runtime desired helpers

### `runtime_enabled_from_override(override, config_enabled)`

Параметры:

- `override` - `:started`, `:stopped` или другое значение.
- `config_enabled` - config desired flag.

Преобразует override/config в desired runtime bool.

### `camera_runtime_autostart?()`

Параметры: нет.

Читает `SESAME_DVR_CAMERA_RUNTIME_AUTOSTART`. Если env не задан, использует
app env через `app_runtime_autostart?/0`.

### `app_runtime_autostart?()`

Параметры: нет.

Читает app env `:camera_runtime_autostart`, default true. False-like значения
выключают autostart.

### `falsey?(value)`

Параметры:

- `value` - binary или другое значение.

Для строк распознаёт `0`, `false`, `no`, `off` без учёта регистра/пробелов.

## Status helpers

### `ffmpeg_uptime_seconds(running, started_at_unix)`

Параметры:

- `running` - bool.
- `started_at_unix` - unix timestamp старта FFmpeg.

Возвращает non-negative uptime только если runner running и timestamp integer.

### `default_status()`

Параметры: нет.

Возвращает default status map для камеры без runner status.

### `compact_status(status)`

Параметры:

- `status` - full runner status map.

Оставляет только поля, нужные UI/API/runtime diagnostics, и добавляет
`runner_pid`.

### `live_status(status)`

Параметры:

- `status` - compact status map или другое значение.

Если status содержит `runner_pid`, проверяет `Process.alive?/1`. Dead runner
делает status недействительным.

## ETS helpers

### `ensure_status_table()`

Параметры: нет.

Создаёт named public ETS table для statuses с read/write concurrency, если её
ещё нет.

### `ensure_override_table()`

Параметры: нет.

Создаёт named public ETS table для overrides с read/write concurrency, если её
ещё нет.

### `override_table()`

Параметры: нет.

Возвращает ETS table id overrides или `nil`, если table ещё не создана.

### `status_table()`

Параметры: нет.

Возвращает ETS table id statuses или `nil`, если table ещё не создана.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
