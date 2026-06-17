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
