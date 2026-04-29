# TODO: оптимизация CPU SimpleDVR

Дата: 2026-04-29.
Стенд для проверки: `video-server.freedom1.ru`.

Цель: снижать CPU без изменения EMS-lite файлового контракта и без возврата к legacy-архиву.

Рабочее правило для runtime-тестов: перед массовыми запусками сверяться с
`docs/problematic-cameras.ru.md` и `docs/problematic-cameras-2026-04-29-full-start.tsv`.
Камеры из раздела "Не пишут архив / не дают сегменты" использовать только для отдельного
разбора, а из массовых CPU/throughput прогонов исключать. TSV использовать как
машинно-читаемый источник классов `no_first_segment` / `stale_after_threshold` и как
подсказку для подбора проблемных камер под конкретную гипотезу.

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
- `SegmentIndex recent reconciliation`: frequent `reconcile_check` отключён для камер с effective producer `membrane`; Membrane-сегменты индексируются через собственный `SegmentIndex.segment_created(...)` после успешного `File.rename`. Для `ffmpeg`/fallback producer проверка оставлена.
- Проверка после deploy `SegmentIndex recent reconciliation` на `video-server.freedom1.ru`: через 90 секунд после старта `455` desired-потоков было `447` writing; detailed BEAM profile на 5 секунд показал `Membrane.Core.Element.init/1` около `97%`, `SegmentIndex.init/1` около `0.5%`. Coarse OS CPU остался около `14-15` ядер, значит при активной записи основной потребитель теперь не индекс, а сами Membrane pipeline elements.
- `Membrane storage`: добавлен `EmsLiteStorage` для `Membrane.HTTPAdaptiveStream`, который пишет self-initializing EMS-lite segment прямо из storage callback и отправляет `MembraneProducer` только `{segment_created, path, metadata}` без полного payload; `MembraneProducer` больше не хранит init headers/track_kind и не пишет segment data сам.
- `RTMP sink robustness`: `MembraneProducer` отдельно классифицирует падения child `:rtmp_sink` и применяет отдельный reconnect backoff 30s -> 5min с reset после 10 минут без RTMP failures. Finite `max_attempts` внутри RTMP sink оставлен намеренно: `Membrane.Tee.Parallel` ограничивается самой медленной веткой, поэтому бесконечные попытки подключения к SRS внутри sink могут подвесить HLS/DVR ветку.
- `SegmentIndex combine/merge`: `combine_entries_and_ranges` и `merge_sorted_entries` больше не прогоняют уже канонические historical/recent списки через полный `canonical_entries` с map+sort. Теперь эти paths делают linear merge с дедупликацией по `unix`, а полный rebuild остаётся только там, где вход действительно неканонический.
- Deploy `a6da9d5` на `video-server.freedom1.ru`: на временной порции 50 runtime-потоков (`47` writing, `3` not writing из известных проблемных камер) detailed BEAM profile за 5 секунд показал `SegmentIndex.init/1` около `44.7k r/s` и `0.36%`. Основной CPU остался в Membrane elements: `Membrane.H265.Parser` около `38.1%`, `RTP.Demuxer` около `17.5%`, `MP4.Muxer.CMAF` около `9.7%`, `RTSP.TCP.Decapsulator` около `8.3%`, `H264.Parser` около `8.3%`. OS sample на этой порции: `beam.smp` около `0.9` CPU core.
- H265 A/B на `video-server.freedom1.ru`: на порции 50 HEVC runtime-потоков `membraneH265RepeatParameterSets=false` не снизил CPU. При `true` профиль был около `10.24M r/s`, `H265.Parser` около `62.1%`, `beam.smp` около `0.86` core; при `false` профиль вырос до `10.86M r/s`, `H265.Parser` около `60.3%`, `beam.smp` около `0.89` core. Вывод: default `true` оставляем, потому что дорогая часть находится до `repeat_parameter_sets` - в разборе каждого VCL slice.
- `Membrane.H265.NALuParser`: VCL slice path переведён на минимальный fast parse (`first_slice_segment_in_pic_flag`, `pic_parameter_set_id`, проверка PPS/SPS) вместо полного `Schemes.Slice` для каждого кадра. Это должно снизить долю `H265.Parser` без изменения HLS/DVR контракта; требуется runtime-проверка на HEVC-порции после deploy.
- Deploy `9f23aeb` на `video-server.freedom1.ru`: на HEVC-порции 50 runtime-потоков (`48` writing, `2` not writing: `abon-ilvpn7872-1076`, `abon-ilvpn6738-1507`) detailed BEAM profile показал total около `7.15M r/s`, `H265.Parser` около `3.48M r/s` (`48.7%`), `RTP.Demuxer` около `1.15M r/s`, `MP4.Muxer.CMAF` около `0.81M r/s`; OS sample `beam.smp` около `0.56` CPU core. По сравнению с baseline `repeat_parameter_sets=true`, normalized на writing-поток: total примерно `204.8k -> 148.9k r/s` (`-27%`), `H265.Parser` примерно `127.2k -> 72.5k r/s` (`-43%`), `beam.smp` примерно `0.0173 -> 0.0117` core/stream (`-32%`).
- H264-only vs HEVC-heavy comparison на `video-server.freedom1.ru`: равный размер ограничен `15` H264-камерами из TSV. Все 15 H264 cameras имеют `effectiveIngestProducer=membrane`, но при runtime start не дошли до записи: `writing=0`, логи Membrane RTSP показывали `:getting_rtsp_description_failed` или `:timeout`, хотя `ffprobe` для части источников видит `video h264 1920x1080`. Значит CPU A/B по H264 на текущем стенде заблокирован RTSP compatibility, а не производительностью.
- HEVC_15 reference после `9f23aeb`: `15/15` writing, detailed profile total около `2.48M r/s`, `H265.Parser` около `1.15M r/s` (`46.3%`), `RTP.Demuxer` около `0.42M r/s`, `MP4.Muxer.CMAF` около `0.29M r/s`; OS sample `beam.smp` около `0.178` CPU core. Нормализованно это около `165k r/s` и `0.0119` core на writing-поток, что близко к HEVC_50 после fast-path.
- `RTMP isolation`: RTMP publish вынесен из основной DVR/HLS Membrane pipeline в отдельные `RtspRtmpPublishPipeline` / `HttpMpegTsRtmpPublishPipeline`. Основная pipeline запускается без `rtmp_url` и отвечает только за архив; RTMP publisher стартует отдельно после обнаружения H264 video track и имеет собственный monitor/reconnect timer. Runtime-smoke после deploy `608f75e` на `video-server.freedom1.ru`: RTMP/H264 камера `vas.severnaya89` дошла до `writing=true`, stream logs показали `Membrane RTMP publisher pipeline started` и `Membrane RTMP publish enabled: [:video]`; после cleanup сервер вернулся в `desired=0 running=0 writing=0`.
- `H264 RTSP compatibility`: причина `:getting_rtsp_description_failed` у части H264 DVR-камер оказалась в SDP, где камера отдаёт некорректную строку `a=framerate:0S`, а затем корректную `a=framerate:25`; `ExSDP.parse/1` падал на первой строке. Добавлен локальный vendor `membrane_rtsp` и retry-парсинг SDP с удалением только нечисловых `a=framerate:` строк.
- Deploy `d6eac13` на `video-server.freedom1.ru`: direct `Membrane.RTSP.describe/2` для `vas.stavskogo63`, `sev.narod71-cam1`, `vi.proh133` теперь возвращает `status=200 media=1`. Runtime-smoke на прежней H264-группе: `11/15` writing вместо `0/15`; не пишут только timeout-камеры `cam109`, `zn.gagar28-cam1`, `zn.gagar30-cam1`, `zn.gagar38-cam1`.
- H264_11 profile после SDP-fix: `11/11` writing, detailed profile total около `6.49M r/s`, stage `element:parser` около `1.34M r/s` (`20.6%`), `rtp_demuxer` около `0.75M r/s`, `tcp_decapsulator` около `0.33M r/s`, `cmaf_muxer` около `0.29M r/s`; OS sample `beam.smp` около `0.463` CPU core. Нормализованно это около `590k r/s` и `0.042` core на writing-поток, но это не чистое сравнение с HEVC_15: все рабочие H264-камеры из этой группы имеют RTMP push, поэтому после RTMP isolation часть pipeline-работы выполняется отдельно для publisher.
- H264 archive-only A/B: среди `362` RTSP-камер без RTMP push нашлась только одна H264 (`abon-cmvpn3957-969`) с `ffprobe 0x0/0fps`, поэтому честный замер сделали временным `rtmpPushUrl: null` для 11 рабочих H264-камер с последующим восстановлением. Результат: `11/11` writing, total около `3.87M r/s`, `element:parser` около `1.43M r/s` (`36.9%`), `rtp_demuxer` около `0.78M r/s`, `tcp_decapsulator` около `0.35M r/s`, `cmaf_muxer` около `0.31M r/s`; OS sample `beam.smp` около `0.240` CPU core. Нормализованно это около `351k r/s` и `0.0218` core на writing-поток. Даже без RTMP видно `22` parser-процесса на `11` потоков, то есть следующая оптимизация для H264 - убрать двойной parser stage.
- `RTSP Source parser`: добавлен `parse_tracks?: false` для наших `RtspReadPipeline` и `RtspRtmpPublishPipeline`, чтобы не парсить H264/H265 дважды (`RTSP.Source` и затем `HTTPAdaptiveStream.SinkBin`/RTMP parser). Deploy `8de0d40`: H264 archive-only на тех же 11 камерах остался `11/11` writing, parser-процессов стало `11` вместо `22`, total снизился `3.87M -> 2.64M r/s`, parser stage `1.43M -> 0.70M r/s`, OS sample `0.240 -> 0.201` CPU core. RTMP-enabled smoke на `vas.severnaya89` после патча также прошёл: `writing=true`, `Membrane RTMP publisher pipeline started`, `Membrane RTMP publish enabled: [:video]`.
- `RTSP Transport interleaved response`: timeout-камеры `cam109`, `zn.gagar28-cam1`, `zn.gagar30-cam1`, `zn.gagar38-cam1` на raw RTSP handshake успешно отвечали на DESCRIBE/SETUP/PLAY и сразу начинали слать TCP-interleaved RTP. Причина timeout была в том, что `Membrane.RTSP.Transport` ждал RTSP response как цельный ответ и не пропускал `$ channel length payload` RTP frames, пришедшие до/рядом с PLAY response. Добавлен skip interleaved RTP при ожидании RTSP response и точное извлечение response без RTP-хвоста. Deploy на `video-server.freedom1.ru`: все 4 камеры дошли до `writing=true`, `Membrane RTSP tracks ready` и `Membrane media stream is playable`; после cleanup сервер вернулся в `desired=0 running=0 writing=0`.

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

1. Membrane/H265 parser follow-up:
   - проверить возможность вынести наиболее горячий H265/H264 parsing path в NIF, если после Elixir fast-path H265 parser всё ещё останется главным CPU bottleneck.
   - продолжить оптимизацию parser hot path после повторного профиля full/large порции.

2. RTMP isolation follow-up:
   - при следующем SRS/RTMP инциденте проверить, что падение isolated publisher больше не рестартует основную DVR/HLS pipeline.
   - найти HEVC+RTMP камеру для проверки skip-сценария; первые 60 RTMP-камер, проверенные `ffprobe`, оказались H264.
