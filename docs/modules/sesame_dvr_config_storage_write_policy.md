# `SesameDvr.Config.Storage.WritePolicy`

Файл: `lib/sesame_dvr/config.ex`

Struct политики выбора volume для записи archive segments.

## Struct fields

- `type` - тип политики, по умолчанию `"single"`.
- `scope` - область распределения, по умолчанию `"camera"`.
- `volume_id` - основной volume id.
- `fallback` - fallback mode/policy.

## Публичные функции

В модуле нет собственных public functions, кроме struct definition.
