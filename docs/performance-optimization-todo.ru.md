# TODO: оптимизация CPU SimpleDVR

Дата: 2026-04-29.
Стенд для проверки: `video-server.freedom1.ru`.

Цель: снижать CPU без изменения EMS-lite файлового контракта и без возврата к legacy-архиву.

## Сделано в текущем цикле

- `SegmentIndex`: fast-path для обычного monotonic append recent-сегмента без полной пересборки индекса.
- `MP4SegmentInfo`: ETS-кэш parsed fMP4 byte ranges по `{path, size, mtime}`.
- `MembraneProducer`: запись self-initializing segment как iodata `[init, data]` без лишнего `IO.iodata_to_binary/1`.
- Измерение на `video-server.freedom1.ru`: `SegmentIndex.init/1` снизился примерно с `4.36M r/s` до `1.1M r/s`, общая BEAM-нагрузка снизилась примерно на `2.5%`.
- `Preview generator`: minute-key дедупликация, per-camera throttle через `previewMinIntervalMs`, config-флаг `previewEnabled`, кэш `System.find_executable("ffmpeg")`.
- `Dashboard/System metrics`: кэш snapshot `/api/system/status`, debug-only `topStateSize` и `samples`, default refresh Dashboard 10 секунд.
- `Runtime status polling`: runner status публикуется в ETS snapshot через `RuntimeState`, `Streams.list` больше не делает GenServer call в каждый runner; `/api/streams` переиспользует fresh SRS lookup из `SRS.StreamMonitor`.
- `Retention cleanup`: частичные часы/preview-директории обходятся в sorted-порядке с остановом на первом non-expired файле; имя файла парсится до `File.regular?`; добавлен per-camera deletion budget (`:retention_max_expired_dirs_per_camera`, `:retention_max_expired_files_per_camera`); рекурсивный prune пустых директорий запускается только после реального удаления; `SegmentIndex.archive_changed` остается одним событием на камеру после пачки удалений.
- `SegmentIndex follow-up`: historical entries теперь хранятся отдельно в state и поддерживаются при full/incremental refresh, recent-hour rotation, reconciliation и historical replacement; обычные операции больше не восстанавливают historical часть через полный `entries_array`.
- `SegmentIndex ranges`: monotonic append после реального gap теперь обслуживается fast-path и добавляет новый range инкрементально, без fallback rebuild recent части.
- `SegmentIndex deeper follow-up`: initial event-driven reconciliation сначала актуализирует recent-hour окно, чтобы свежие часы не попадали в historical bucket после старта без snapshot; out-of-order recent insert теперь заменяет только slice соответствующего часа в `entries_array` и пересчитывает ranges только по recent окну; late historical segment event переводится в targeted reconciliation по часу вместо синхронной перестройки индекса в cast обработчике.
- `SegmentIndex idle mode`: при остановленном runtime индекс камеры больше не планирует `refresh/reconcile_check`; stopped/disabled камеры остаются доступными для чтения snapshot и просыпаются на `:runtime_start`, `segment_created` и явные archive events. Это убирает основной CPU burn пустого `beam.smp` с `running=0`.
- `BEAM diagnostics`: у `/api/system/beam_profile` добавлен lightweight-режим `?light=true`, который не читает process dictionary у каждого процесса и не будит hibernated `GenServer`'ы во время idle-замеров.
- `video-server.freedom1.ru`: добавлен systemd drop-in `ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none`; на пустом сервисе это снизило OS CPU `beam.smp` примерно с `13.4%` до `2.65%` одного ядра на 20-секундном `/proc`-сэмпле.
- `Membrane storage`: добавлен `EmsLiteStorage` для `Membrane.HTTPAdaptiveStream`, который пишет self-initializing EMS-lite segment прямо из storage callback и отправляет `MembraneProducer` только `{segment_created, path, metadata}` без полного payload; `MembraneProducer` больше не хранит init headers/track_kind и не пишет segment data сам.
- `RTMP sink robustness`: `MembraneProducer` отдельно классифицирует падения child `:rtmp_sink` и применяет отдельный reconnect backoff 30s -> 5min с reset после 10 минут без RTMP failures. Finite `max_attempts` внутри RTMP sink оставлен намеренно: `Membrane.Tee.Parallel` ограничивается самой медленной веткой, поэтому бесконечные попытки подключения к SRS внутри sink могут подвесить HLS/DVR ветку.

## Следующие задачи

1. Более глубокий SegmentIndex follow-up:
   - проверить на live-профиле, остались ли заметные `combine_entries_and_ranges`/`RangeBuilder.from_entries` вне reconciliation/full refresh/replacement/cleanup.

2. RTMP isolation follow-up:
   - текущий патч снижает restart storm, но RTMP branch всё ещё находится внутри общего Membrane pipeline;
   - если RTMP failures останутся заметными, вынести RTMP publish в отдельный publisher/branch, чтобы временная ошибка RTMP не перезапускала DVR/HLS часть.
