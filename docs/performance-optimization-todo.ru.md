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

## Следующие задачи

1. Runtime status polling:
   - вынести runtime status runner'ов в ETS/RuntimeState snapshot;
   - `Streams.list` должен читать snapshot, а не делать GenServer call по каждой камере;
   - не дублировать SRS polling между `SRS.StreamMonitor` и `/api/streams`.

2. Retention cleanup:
   - прекращать проход по sorted files после первого non-expired файла;
   - сначала парсить имя файла, `File.regular?` делать только для кандидатов на удаление;
   - выполнять cleanup батчами/курсором;
   - коалесить `SegmentIndex.archive_changed` после массового удаления.

3. Более глубокий SegmentIndex follow-up:
   - хранить historical entries отдельно от recent entries, если fast-path даст недостаточный эффект;
   - поддерживать ranges инкрементально для большего числа случаев;
   - полный rebuild оставлять только для reconcile/full refresh/replacement/cleanup.

4. Membrane storage follow-up:
   - рассмотреть custom storage/sink, который пишет EMS-lite segment прямо на диск;
   - `MembraneProducer` должен получать только `{segment_created, path, metadata}`, а не полный payload.

5. RTMP sink robustness:
   - разобрать однократные `rtmp_sink crashed: writing video frame failed with reason: "Invalid argument"` на `af.sof-nab7_cam1..5` после массового старта;
   - по возможности не перезапускать весь DVR pipeline из-за временной ошибки RTMP branch;
   - добавить backoff/classification для RTMP sink errors отдельно от RTSP/DVR errors.
