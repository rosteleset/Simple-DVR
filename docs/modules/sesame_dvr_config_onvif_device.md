# `SesameDvr.Config.OnvifDevice`

Файл: `lib/sesame_dvr/config.ex`

Struct ONVIF устройства, его capability/status state и настройки event pull.

## Struct fields

- `id` - id устройства.
- `name` - отображаемое имя.
- `host` - host/IP ONVIF device.
- `port` - ONVIF port, по умолчанию `80`.
- `path` - service path, по умолчанию `"/onvif/device_service"`.
- `username`, `password` - credentials.
- `enabled` - включено ли устройство.
- `manufacturer`, `model`, `firmware_version`, `serial_number`,
  `hardware_id` - device metadata.
- `last_status`, `last_error`, `last_checked_at` - last check state.
- `capabilities`, `capabilities_status`, `capabilities_error`,
  `capabilities_checked_at` - capability discovery state.
- `events_enabled` - включён ли ONVIF event pull.
- `events_retention_days` - срок хранения ONVIF events.
- `events_pull_interval_ms` - per-device pull interval.
- `source_streams` - связанные source streams.

## Публичные функции

В модуле нет собственных public functions, кроме struct definition.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
