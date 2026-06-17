# `SesameDvr.Config.Agent`

Файл: `lib/sesame_dvr/config.ex`

Struct edge-agent entity в конфигурации DVR.

## Struct fields

- `id` - id agent.
- `name` - отображаемое имя agent.
- `enabled` - включён ли agent.
- `password_hash` - hash password.
- `secret_hash` - hash secret.
- `created_at` - timestamp создания.
- `last_seen_at` - timestamp последнего контакта.
- `version` - версия agent.
- `capabilities` - список capabilities.
- `status` - runtime/config status, по умолчанию `"offline"`.

## Публичные функции

В модуле нет собственных public functions, кроме struct definition.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
