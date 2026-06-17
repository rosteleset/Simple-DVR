# `SesameDvr.Config.Camera.Push`

Файл: `lib/sesame_dvr/config.ex`

Struct настроек push ingest для камеры.

## Struct fields

- `transport` - transport push ingest, по умолчанию `"rtmp"`.
- `publisher_kind` - тип publisher: external/agent.
- `stream_name` - имя push stream.
- `token_hash` - hash push token.
- `agent_id` - id edge agent.
- `agent_camera_id` - id камеры на agent.
- `requested` - запрошена ли публикация.
- `onvif_events_requested` - запрошены ли ONVIF events от agent/source.

## Публичные функции

В модуле нет собственных public functions, кроме struct definition.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
