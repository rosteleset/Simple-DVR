# `SesameDvr.Names`

Файл: `lib/sesame_dvr/names.ex`

Единая точка формирования `{:via, Registry, ...}` имён для runtime-процессов,
которые адресуются по имени камеры или ONVIF device id.

## Публичные функции

### `camera_supervisor(camera_name)`

Параметры:

- `camera_name` - техническое имя камеры.

Возвращает registry name для per-camera supervisor:
`{:via, Registry, {SesameDvr.Registry, {:camera_supervisor, camera_name}}}`.

### `ffmpeg_runner(camera_name)`

Параметры:

- `camera_name` - техническое имя камеры.

Возвращает registry name для FFmpeg runner камеры:
`{:via, Registry, {SesameDvr.Registry, {:ffmpeg_runner, camera_name}}}`.

### `segment_index(camera_name)`

Параметры:

- `camera_name` - техническое имя камеры.

Возвращает registry name для per-camera segment index:
`{:via, Registry, {SesameDvr.Registry, {:segment_index, camera_name}}}`.

### `onvif_event_subscriber(device_id)`

Параметры:

- `device_id` - идентификатор ONVIF устройства.

Возвращает registry name для ONVIF event subscriber:
`{:via, Registry, {SesameDvr.Registry, {:onvif_event_subscriber, device_id}}}`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
