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

## Выводы idle CPU эксперимента

Дата проверки: 2026-04-29.

Сценарий: на `video-server.freedom1.ru` остановлены все потоки через API, состояние сервиса `running=0 desired=0 writing=0`.

- До исправлений "пустой" `beam.smp` не был пустым: оставались 510 процессов `SimpleMediaServer.DVR.SegmentIndex`, и каждый продолжал частый recent reconciliation loop.
- BEAM-профиль до исправления показывал примерно `282k reductions/s`, из них `SegmentIndex.init/1` около `222k reductions/s` (`~78.6%`).
- OS-сэмпл до исправления показывал заметный idle CPU у `beam.smp`; после idle-mode для stopped/disabled индексов CPU снизился, но оставалась стоимость scheduler busy-wait.
- После systemd drop-in `ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none` idle CPU пустого `beam.smp` снизился примерно до `2.5-2.9%` одного ядра на 20-секундном `/proc`-сэмпле.
- Обычный `/api/system/beam_profile` сам может искажать idle-картину: он читает process dictionary/state у большого числа процессов и будит hibernated GenServer'ы. Для idle-проверок использовать `?light=true`, который мерит только общий `:erlang.statistics(:reductions)`.

Итог: основная причина idle CPU была в активных `SegmentIndex` для остановленных камер плюс BEAM scheduler busy-wait на сервере с большим числом scheduler threads. Для production-инстансов с сотнями потоков idle-mode индексов и отключение busy-wait обязательны.

## Следующие задачи

1. Более глубокий SegmentIndex follow-up:
   - проверить на live-профиле, остались ли заметные `combine_entries_and_ranges`/`RangeBuilder.from_entries` вне reconciliation/full refresh/replacement/cleanup.

2. Отключить recent reconciliation check для Membrane-потоков:
   - для `MembraneProducer` сегмент пишет наш `EmsLiteStorage`, после успешного `File.rename` он сам отправляет `SegmentIndex.segment_created(...)`;
   - внешнего writer'а в этом контракте нет, поэтому проверка recent metadata каждые 10 секунд дублирует собственные события записи;
   - оставить reconciliation на `:runtime_start`, retention/archive events, manual/debug refresh и для `ffmpeg`/fallback producer;
   - риск: если процесс упадёт между `File.rename` и `segment_created`, файл будет на диске, но индекс увидит его только на следующем runtime/manual reconciliation. Для рабочей Membrane-записи это приемлемая цена за снижение фонового CPU.

3. RTMP isolation follow-up:
   - текущий патч снижает restart storm, но RTMP branch всё ещё находится внутри общего Membrane pipeline;
   - если RTMP failures останутся заметными, вынести RTMP publish в отдельный publisher/branch, чтобы временная ошибка RTMP не перезапускала DVR/HLS часть.
