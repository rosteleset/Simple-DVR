# `SesameDvr.Config.MultiBitrateStream.Variant`

Файл: `lib/sesame_dvr/config.ex`

Struct одной variant-записи внутри multi-bitrate stream.

## Struct fields

- `name` - имя variant.
- `stream_name` - имя source stream/camera.
- `bandwidth` - BANDWIDTH для HLS variant.
- `average_bandwidth` - AVERAGE-BANDWIDTH для HLS variant.
- `resolution` - resolution string.
- `frame_rate` - frame rate.
- `codecs` - codecs string.

## Публичные функции

В модуле нет собственных public functions, кроме struct definition.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
