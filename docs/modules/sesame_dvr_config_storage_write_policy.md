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

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
