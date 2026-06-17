# `SesameDvr.Config.Camera`

Файл: `lib/sesame_dvr/config.ex`

Struct одной камеры DVR. Хранит источник ingest, flags live/archive,
retention/timelapse/event archive настройки, auth и failover.

## Struct fields

- `name` - техническое имя камеры.
- `display_name` - отображаемое имя.
- `source` - URL или иной источник ingest.
- `source_type` - тип источника, по умолчанию `"direct"`.
- `push` - `%SesameDvr.Config.Camera.Push{}` или `nil`.
- `enabled` - runtime/config enabled flag.
- `archive_enabled` - писать архив.
- `retention_days` - срок хранения архива.
- `event_archive_retention_enabled` - включён ли event-retained archive.
- `event_archive_max_bytes`, `event_archive_max_duration`,
  `event_archive_max_age` - лимиты event archive.
- `timelapse_enabled`, `timelapse_frames_per_hour`,
  `timelapse_retention_days`, `timelapse_playback_fps` - timelapse настройки.
- `disable_audio`, `audio_codec` - audio настройки.
- `direct_archive_video_timeline_repair_mode` - режим repair timeline.
- `ingest_producer` - override ingest producer.
- `failover` - `%SesameDvr.Config.Camera.Failover{}`.
- `auth_mode`, `auth_token` - playback/auth настройки камеры.

## Публичные функции

### `static_image?(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Проверяет, является ли камера static image source. Делегирует в
`static_image?/2` с `camera.source`.

### `static_image?(camera, source)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}` или другое значение.
- `source` - source URL/string.

Возвращает `true`, если `camera.source_type == "image"` или source выглядит
как JPEG source. Для не-camera значения проверяет только source.

### `static_image_source?(source)`

Параметры:

- `source` - binary source URL/path или другое значение.

Для binary удаляет query/fragment, lower-case-ит путь и возвращает `true`, если
source начинается с `jpeg://` или заканчивается на `.jpg`/`.jpeg`. Для
не-binary возвращает `false`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
