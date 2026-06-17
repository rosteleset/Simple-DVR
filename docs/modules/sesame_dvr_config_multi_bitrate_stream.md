# `SesameDvr.Config.MultiBitrateStream`

Файл: `lib/sesame_dvr/config.ex`

Struct виртуального multi-bitrate stream, который объединяет несколько камер
или variant streams под одним playback namespace.

## Struct fields

- `name` - техническое имя multi-bitrate stream.
- `display_name` - отображаемое имя.
- `enabled` - включён ли stream.
- `auth_mode` - auth mode.
- `auth_token` - auth token.
- `variants` - список `%SesameDvr.Config.MultiBitrateStream.Variant{}`.

## Публичные функции

В модуле нет собственных public functions, кроме struct definition.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
