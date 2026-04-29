# TODO: оптимизация CPU SimpleDVR

Дата: 2026-04-29.
Стенд для проверки: `video-server.freedom1.ru`.

Цель: снижать CPU без изменения EMS-lite файлового контракта и без возврата к legacy-архиву.

## Сделано в текущем цикле

- `SegmentIndex`: fast-path для обычного monotonic append recent-сегмента без полной пересборки индекса.
- `MP4SegmentInfo`: ETS-кэш parsed fMP4 byte ranges по `{path, size, mtime}`.
- `MembraneProducer`: запись self-initializing segment как iodata `[init, data]` без лишнего `IO.iodata_to_binary/1`.

## Следующие задачи

1. Измерить эффект текущего patch на `video-server.freedom1.ru`:
   - baseline BEAM profile до deploy;
   - profile после deploy и повторного runtime start;
   - сравнить `totalReductionsPerSecond`, `SegmentIndex`, `MP4SegmentInfo`, Membrane stages.

2. Preview generator:
   - throttle по `camera + minute_key`, а не по latest segment;
   - per-camera throttle, не чаще одного preview в N секунд;
   - config-флаг для полного отключения preview на больших инсталляциях;
   - закэшировать `System.find_executable("ffmpeg")`.

3. Dashboard/System metrics:
   - кэшировать `/api/system/status` snapshot на 5-10 секунд;
   - вынести дорогой `topStateSize` / `:sys.get_state` за debug query-флаг;
   - поднять default dashboard refresh до 10 секунд;
   - не отдавать полный `samples` список по умолчанию.

4. Runtime status polling:
   - вынести runtime status runner'ов в ETS/RuntimeState snapshot;
   - `Streams.list` должен читать snapshot, а не делать GenServer call по каждой камере;
   - не дублировать SRS polling между `SRS.StreamMonitor` и `/api/streams`.

5. Retention cleanup:
   - прекращать проход по sorted files после первого non-expired файла;
   - сначала парсить имя файла, `File.regular?` делать только для кандидатов на удаление;
   - выполнять cleanup батчами/курсором;
   - коалесить `SegmentIndex.archive_changed` после массового удаления.

6. Более глубокий SegmentIndex follow-up:
   - хранить historical entries отдельно от recent entries, если fast-path даст недостаточный эффект;
   - поддерживать ranges инкрементально для большего числа случаев;
   - полный rebuild оставлять только для reconcile/full refresh/replacement/cleanup.

7. Membrane storage follow-up:
   - рассмотреть custom storage/sink, который пишет EMS-lite segment прямо на диск;
   - `MembraneProducer` должен получать только `{segment_created, path, metadata}`, а не полный payload.

8. RTMP sink robustness:
   - разобрать однократные `rtmp_sink crashed: writing video frame failed with reason: "Invalid argument"` на `af.sof-nab7_cam1..5` после массового старта;
   - по возможности не перезапускать весь DVR pipeline из-за временной ошибки RTMP branch;
   - добавить backoff/classification для RTMP sink errors отдельно от RTSP/DVR errors.
