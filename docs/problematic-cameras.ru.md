# Проблемные камеры для отдельного разбора

Дата фиксации: 2026-04-29.
Стенд: `video-server.freedom1.ru`.

Файл хранит только имена камер и наблюдаемые симптомы. URL источников, токены и пароли сюда не добавляем. В колонке `ffprobe` указан текущий `ffprobeSummary` из API, если он был доступен на момент snapshot; `-` означает, что summary в API не было.

## Snapshot 2026-04-29 full-start

После запуска 493 камер без уже исключённых bad-streams записан отдельный TSV snapshot:
[problematic-cameras-2026-04-29-full-start.tsv](./problematic-cameras-2026-04-29-full-start.tsv).

Итог snapshot: 160 проблемных строк, из них 36 `no_first_segment` и 124 `stale_after_threshold`.
В TSV сохранены `ffprobeSummary.videoCodec`, ошибка ffprobe при наличии, `latestUnix`, `lagSeconds` и `staleAfterSeconds`; source URL туда не включались.

## Snapshot 2026-04-29 ffmpeg_nif full-start

После ffprobe-аудита всех 510 потоков на `video-server.freedom1.ru` все камеры были переведены на `ingestProducer: "ffmpeg_nif"`. Raw audit без source URL сохранён здесь:
[stream-audit-2026-04-29-video-server.tsv](./stream-audit-2026-04-29-video-server.tsv).

Итог ffprobe: 510/510 `ok`, из них 148 H.264 и 362 HEVC. После массового runtime start все 510 стартовали без внешних OS-процессов `ffmpeg`; через 3 минуты архив писали 480 потоков. 30 потоков без первого сегмента были остановлены, чтобы убрать restart churn; snapshot сохранён здесь:
[problematic-cameras-2026-04-29-ffmpeg-nif-full-start.tsv](./problematic-cameras-2026-04-29-ffmpeg-nif-full-start.tsv).

После исходной остановки этих 30 проблемных потоков сервер был стабилен на `running=480`, `runtimeDesired=480`, `archiveStatus.writing=480`, `restarting=0`, `external ffmpeg=0`. Отдельно 13 H.264/RTMP потоков писали архив, но не были видны активными в SRS; список для отдельной проверки RTMP publish:
[rtmp-missing-2026-04-29-ffmpeg-nif-full-start.tsv](./rtmp-missing-2026-04-29-ffmpeg-nif-full-start.tsv).

Follow-up по 30 `no_first_segment`: 3 H.264/RTMP потока уже писали архив отдельно, а 27 HEVC падали в `ffmpeg_nif` до первого сегмента. Изолированный NIF-smoke показал `write_packet_failed:Invalid argument`: HLS/fMP4 muxer требовал HEVC sample entry `hvc1`, а у части входных RTSP packets не было PTS/DTS. Патч в `ffmpeg_ingest_nif` теперь выставляет HEVC `codec_tag=hvc1` и синтезирует монотонные input PTS/DTS/duration из FPS/time_base перед muxing. После deploy на `video-server.freedom1.ru` все 30 runtime-потоков держались в состоянии `writing=30`, `running=30`, `restarting=0` на срезах 15s, 60s и 120s; lag архива был около 4-7 секунд. Дополнительно `FFmpegRunner` теперь пишет конкретную native failure reason, а `FFmpegNifProducer` редактирует URL credentials в `Args:` логах.

## Разобрано / исправлено

| Камера | ffprobe | Симптом | Итог |
| --- | --- | --- | --- |
| `cam109` | h264, 1920x1080, 25fps | Membrane RTSP timeout при старте, хотя raw DESCRIBE/SETUP/PLAY и RTP по TCP работают | Исправлено патчем RTSP transport: пропускаем TCP-interleaved RTP frames, пришедшие до/рядом с RTSP response. После deploy камера пишет архив |
| `zn.gagar28-cam1` | h264, 1920x1080, 25fps | Membrane RTSP timeout при старте, хотя raw DESCRIBE/SETUP/PLAY и RTP по TCP работают | Исправлено патчем RTSP transport: после deploy камера пишет архив |
| `zn.gagar30-cam1` | h264, 1920x1080, 25fps | Membrane RTSP timeout при старте, хотя raw DESCRIBE/SETUP/PLAY и RTP по TCP работают | Исправлено патчем RTSP transport: после deploy камера пишет архив |
| `zn.gagar38-cam1` | h264, 1920x1080, 25fps | Membrane RTSP timeout при старте, хотя raw DESCRIBE/SETUP/PLAY и RTP по TCP работают | Исправлено патчем RTSP transport: после deploy камера пишет архив |

## Не пишут архив / не дают сегменты

Эти камеры исключены из массовых прогонов. Их нужно разбирать отдельно: источник, протокол, ffprobe, первый сегмент, поведение Membrane circuit breaker.

| Камера | ffprobe | Симптом | Следующая проверка |
| --- | --- | --- | --- |
| `abon--621` | - | Нет свежего архива, RTSP reconnect noise при старте | Проверить доступность источника и RTSP URL |
| `abon--622` | - | Нет свежего архива, RTSP reconnect noise при старте | Проверить доступность источника и RTSP URL |
| `abon-ilvpn4599-720` | - | H264, не появляется `latestUnix`, Membrane уходит в no-segment cooldown | Проверить source/SDP и первый keyframe |
| `abon-ilvpn7027-1203` | - | H264, не появляется `latestUnix`, Membrane уходит в no-segment cooldown | Проверить source/SDP и первый keyframe |
| `abon-cmvpn3957-969` | - | H264, не появляется `latestUnix`, Membrane уходит в no-segment cooldown | Проверить source/SDP и первый keyframe |
| `abon-kkvpn20-1297` | - | H264, не появляется `latestUnix` в 100-stream прогоне | Проверить source/SDP и первый keyframe |
| `abon-kkvpn20-1298` | - | H264, не появляется `latestUnix` в 100-stream прогоне | Проверить source/SDP и первый keyframe |
| `abon-sevpn3940-1221` | h264, audio=pcm_alaw, bitrate=128000 | H264, `latestUnix = nil`, архив не пишет в 202-stream прогоне | Проверить source/SDP и первый keyframe |
| `abon-sevpn6483-489` | h264 | H264, `latestUnix = nil`, архив не пишет в 202-stream прогоне | Проверить source/SDP и первый keyframe |
| `abon-sevpn7597-550` | h264 | H264, `latestUnix = nil`, архив не пишет в 202-stream прогоне | Проверить source/SDP и первый keyframe |
| `abon-sovpn5439-713` | h264 | H264, `latestUnix = nil`, архив не пишет в 202-stream прогоне | Проверить source/SDP и первый keyframe |
| `abon-sovpn5935-477` | h264 | H264, `latestUnix = nil`, архив не пишет в 202-stream прогоне | Проверить source/SDP и первый keyframe |
| `abon-znvpn9630-613` | h264 | H264, `latestUnix = nil`, архив не пишет в 350-stream прогоне | Проверить source/SDP и первый keyframe |
| `bel.bel20-cam2` | hevc | HEVC, `latestUnix = nil`, архив не пишет в 350-stream прогоне | Проверить source/SDP и появление первого keyframe |
| `bel.bel20-cam4` | hevc | HEVC, `latestUnix = nil`, архив не пишет в 350-stream прогоне | Проверить source/SDP и появление первого keyframe |
| `cam115` | ffprobe timed out after 60000ms | После deploy `09297ca` pipeline падает с `RTSP connection failed, reason: :timeout`; ручной restart повторяет timeout, архив не обновляется | Проверить доступность источника и RTSP timeout |
| `sev.sov52-podval1` | ffprobe timed out after 60000ms | После protected deploy pipeline падает с `RTSP connection failed, reason: :timeout`; свежий архив не появляется | Проверить доступность источника и RTSP timeout |

## RTMP/SRS publish

Эти камеры пишут архив, но SRS stream не сразу появляется в `/api/v1/streams`. SRS monitor делал restart ingest producer, после чего stream появлялся. Это не похоже на проблему архива; отдельно проверить RTMP sink, stream name и SRS publish handshake.

| Камера | ffprobe | Симптом | Следующая проверка |
| --- | --- | --- | --- |
| `abon-afvpn5205-1000` | h264, audio=pcm_alaw, bitrate=64000 | Архив свежий, SRS stream появился после restart | Проверить RTMP sink/SRS publish start |
| `abon-afvpn8158-1485` | h264, audio=pcm_alaw, bitrate=64000 | Архив свежий, SRS stream появился после restart | Проверить RTMP sink/SRS publish start |
| `abon-eliseev-1177` | h264, audio=pcm_alaw, bitrate=64000 | Архив свежий, SRS stream появился после restart | Проверить RTMP sink/SRS publish start |
| `abon-eliseev-1178` | h264, audio=pcm_alaw, bitrate=64000 | Архив свежий, SRS stream появился после restart | Проверить RTMP sink/SRS publish start |
| `abon-ilvpn7812-1452` | h264, audio=pcm_alaw, bitrate=64000 | SRS restart в 202-stream прогоне; после restart архив и SRS стали свежими | Проверить RTMP sink/SRS publish start |

## HEVC stale после 300 секунд

Эти HEVC-камеры сначала пишут архив, затем в коротких snapshot могут стать `archiveWriting=false` при `lagSeconds ~= 301`, а позже снова вернуться в `writing=true`. Это похоже на слишком агрессивную stale-эвристику, редкие сегменты/keyframe cadence или на то, что `SegmentIndex` перестаёт обновлять latest entry для части HEVC.

| Камера | ffprobe | Симптом | Следующая проверка |
| --- | --- | --- | --- |
| `abon-afvpn5459-821` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-afvpn7258-1176` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-azvpn3815-1142` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-azvpn4458-1345` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-azvpn4475-1050` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-azvpn4475-1051` | hevc, audio=pcm_mulaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-azvpn4475-1052` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-azvpn4556-1478` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-cmvpn4864-1462` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-cmvpn5343-1057` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-cmvpn5465-1526` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-cmvpn5981-1422` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-cmvpn5981-1423` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-druzb-cam11` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-drvpn23-1548` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-eliseev-1179` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn7872-1076` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn7872-1077` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn8546-1001` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn8546-1002` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn8546-1003` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn8548-994` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn9094-1512` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn9131-1541` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-levpn4559-1341` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-levpn4559-1487` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-levpn4559-1488` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 301` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-eliseev-1180` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-eliseev-1398` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-eliseev-1399` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-eliseev-1401` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-grvpn3140-1156` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-grvpn3140-1157` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-grvpn3140-1159` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn5283-1036` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn5283-1220` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn5300-1134` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn6582-1470` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn6738-1507` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn6792-1412` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |
| `abon-ilvpn6792-1413` | hevc, audio=pcm_alaw, bitrate=64000 | HEVC, `latestUnix` есть, наблюдался `lagSeconds ~= 307` в 202-stream прогоне | Проверить реальные `.m4s` на диске и обновление `SegmentIndex` |

## HEVC без первого сегмента в текущем прогоне

Эти камеры были запущены в массовом прогоне, но за короткое окно не получили `latestUnix`.

| Камера | ffprobe | Симптом | Следующая проверка |
| --- | --- | --- | --- |
| `abon-rpras-317` | hevc | HEVC, `latestUnix = nil`, архив не пишет | Проверить source/SDP и появление первого keyframe |
| `abon-rpras-318` | hevc | HEVC, `latestUnix = nil`, архив не пишет | Проверить source/SDP и появление первого keyframe |
