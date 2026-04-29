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
- `Membrane storage`: добавлен `EmsLiteStorage` для `Membrane.HTTPAdaptiveStream`, который пишет self-initializing EMS-lite segment прямо из storage callback и отправляет `MembraneProducer` только `{segment_created, path, metadata}` без полного payload; `MembraneProducer` больше не хранит init headers/track_kind и не пишет segment data сам.

## Следующие задачи

1. Более глубокий SegmentIndex follow-up:
   - полный rebuild оставлять только для reconcile/full refresh/replacement/cleanup.

2. RTMP sink robustness:
   - разобрать однократные `rtmp_sink crashed: writing video frame failed with reason: "Invalid argument"` на `af.sof-nab7_cam1..5` после массового старта;
   - по возможности не перезапускать весь DVR pipeline из-за временной ошибки RTMP branch;
   - добавить backoff/classification для RTMP sink errors отдельно от RTSP/DVR errors.
