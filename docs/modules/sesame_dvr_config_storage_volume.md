# `SesameDvr.Config.Storage.Volume`

Файл: `lib/sesame_dvr/config.ex`

Struct одного storage volume.

## Struct fields

- `id` - stable id volume.
- `root` - root path volume.
- `enabled` - участвует ли volume в runtime.
- `writable` - можно ли писать новые сегменты.
- `weight` - вес для weighted write policy.
- `min_free_bytes` - минимальный free-space threshold.
- `max_usage_percent` - максимальный usage threshold.
- `role` - роль volume, например `"primary"`.

## Публичные функции

В модуле нет собственных public functions, кроме struct definition.
