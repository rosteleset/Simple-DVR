# `SesameDvr.Config.Storage`

Файл: `lib/sesame_dvr/config.ex`

Struct storage topology DVR: режим single/multi volume, mountpoint policy,
набор volumes и write policy.

## Struct fields

- `mode` - storage mode, по умолчанию `"single_volume"`.
- `require_mountpoints` - требовать mountpoint для volume roots.
- `volumes` - список `%SesameDvr.Config.Storage.Volume{}`.
- `write_policy` - `%SesameDvr.Config.Storage.WritePolicy{}` или `nil`.

## Публичные функции

В модуле нет собственных public functions, кроме struct definition.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
