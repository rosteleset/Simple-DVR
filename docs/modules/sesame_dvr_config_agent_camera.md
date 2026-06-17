# `SesameDvr.Config.AgentCamera`

Файл: `lib/sesame_dvr/config.ex`

Struct камеры, опубликованной edge-agent-ом.

## Struct fields

- `agent_id` - id agent.
- `agent_camera_id` - id камеры на стороне agent.
- `name` - имя/label камеры.
- `source_kind` - тип источника.
- `rtsp_url_redacted` - redacted RTSP URL.
- `snapshot_url_redacted` - redacted snapshot URL.
- `rtmp_timestamp_rewrite_fps` - FPS для timestamp rewrite RTMP.
- `onvif_status` - ONVIF status agent camera.
- `media_status` - media status.
- `last_seen_at` - timestamp последнего контакта.

## Публичные функции

В модуле нет собственных public functions, кроме struct definition.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
