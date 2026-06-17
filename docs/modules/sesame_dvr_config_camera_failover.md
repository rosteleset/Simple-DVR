# `SesameDvr.Config.Camera.Failover`

Файл: `lib/sesame_dvr/config.ex`

Struct failover/backup/repair настроек камеры.

## Struct fields

- `mode` - режим failover: `"none"`, `"master"`, `"backup"` и legacy values.
- `peer_url` - URL peer DVR/stream.
- `repair_enabled` - включён ли repair.
- `repair_poll_interval_sec` - interval repair poll.
- `repair_lookback_hours` - глубина repair lookback.
- `repair_max_bandwidth_bytes_per_sec` - bandwidth limit repair.
- `repair_delete_grace_sec` - grace перед удалением repaired backup.
- `max_repair_concurrency` - concurrency repair jobs.
- `repair_delete_on_backup` - удалять backup после repair.
- `poll_interval_sec` - failover polling interval.
- `failure_threshold` - количество failures до failover.
- `recovery_threshold` - количество successful checks до recovery.
- `stable_recovery_duration_sec` - минимальная стабильность до recovery.
- `master_fresh_segment_max_age_sec` - максимальный возраст свежего master segment.
- `failover_start_cooldown_sec` - cooldown start failover.
- `failover_stop_delay_sec` - задержка stop failover.
- `backup_retention_max_bytes` - byte-limit backup retention.
- `hot_buffer_enabled` - включён ли hot buffer backup.
- `hot_buffer_duration_sec` - длительность hot buffer.
- `hot_buffer_max_bytes` - byte-limit hot buffer.

## Публичные функции

В модуле нет собственных public functions, кроме struct definition.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
