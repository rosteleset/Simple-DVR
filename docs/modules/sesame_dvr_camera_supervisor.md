# `SesameDvr.Camera.Supervisor`

Файл: `lib/sesame_dvr/camera/supervisor.ex`

Per-camera supervisor для classic runtime model. Запускает один дочерний
процесс `SesameDvr.Camera.FFmpegRunner` и регистрирует supervisor под именем,
построенным через `SesameDvr.Names`.

## Публичные функции

### `child_spec(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает child spec для dynamic supervisor. `id` включает имя камеры,
`restart` выставлен в `:transient`, `type` - `:supervisor`.

### `start_link(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Стартует supervisor под именем `Names.camera_supervisor(camera.name)`.

## Supervisor callbacks

### `init(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Создаёт supervision tree из одного child:
`{SesameDvr.Camera.FFmpegRunner, camera}`. Strategy - `:one_for_one`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
