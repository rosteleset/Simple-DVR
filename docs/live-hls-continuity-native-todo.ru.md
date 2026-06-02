# TODO: live fMP4 HLS continuity rewrite

## Цель

Убрать VLC/browser проблемы на live fMP4 HLS, когда каждый self-initializing сегмент
начинает собственную MP4 timeline (`mfhd=1`, `tfdt=0`) и клиент воспринимает
склейку соседних сегментов как timeline discontinuity.

Первоначальная production-гипотеза была такой: обычный live HLS должен оставаться
быстрым nginx static hot path, а continuity rewrite должен выполняться один раз в
native writer при закрытии сегмента. Проверка на долго работающих потоках
показала, что этой гипотезы недостаточно для VLC live sliding window: committed
writer-global `tfdt` растёт вместе с uptime ingest, поэтому live playlist всё равно
нуждается в window-relative rewrite для видимого окна.

## Статус проверки

2026-06-02 diagnostic path проверен на `dvr.udomlya.ru`, build
`e35129d1087e-20260602092110Z`.

- `Energ2_2_4`:
  - playlist содержит `base_us`/`frag_seq`;
  - segment request с query проходит через backend rewrite;
  - один и тот же byte range с query и без query отличается;
  - `mfhd` внутри текущего live window непрерывен: `0..74`, gaps нет.
- `Pop_26_1`:
  - playlist содержит `base_us`/`frag_seq`;
  - segment request с query проходит через backend rewrite;
  - один и тот же byte range с query и без query отличается;
  - `mfhd` внутри текущего live window непрерывен: `0..29`, gaps нет.

Вывод diagnostic этапа: runtime/backend rewrite лечит live fMP4 continuity.
Следующая проверенная поправка — перенести часть rewrite в native writer для
качества файлов на диске. Отдельная проверка позже показала, что live sliding
window всё равно должен иметь window-relative rewrite при выдаче playlist.

2026-06-02 production path:

- direct archive writer получил `DirectArchiveTimelineState`;
- при закрытии segment native writer теперь патчит `mfhd` и `tfdt` один раз до
  atomic rename;
- проверка на долго работающих `Energ2_2_4` и `Pop_26_1` показала, что
  writer-global native timeline сама по себе не закрывает VLC live sliding case:
  когда writer работает много минут, первый сегмент текущего live window содержит
  большой `tfdt`, и VLC начинает считать свежие audio/video packets поздними;
- поэтому обычный live HLS снова добавляет `base_us`/`frag_seq` query params и
  использует `/dvr` backend rewrite как live compatibility path;
- native writer patch остаётся нужен для archive HLS, MP4 export, preview через
  сегменты и общего качества self-initializing файлов, но он не заменяет
  window-relative live rewrite;
- отдельно исправлен AAC copy path: для AAC generated duration и max sample
  duration теперь равны 1024 samples, чтобы sparse RTSP AAC packets не превращались
  в 30-секундные MP4 audio samples. Это критично для `Pop_26_1`, где iOS не
  воспроизводил звук, а VLC иногда декодировал одиночные packets.

2026-06-03 live session path:

- master playlist теперь добавляет в child media playlist `hls_session`;
- `hls_session` нужен не для авторизации, а для stateful live HLS timeline внутри
  `SegmentIndex` и `/dvr` rewrite path;
- новая HLS-сессия стартует видимое live window с `base_us=0&frag_seq=0`;
- reload того же media playlist с тем же `hls_session` сохраняет `base_us/frag_seq`
  для пересекающихся сегментов, поэтому sliding window остаётся непрерывным;
- дополнительная проверка VLC показала, что этого недостаточно: VLC начинает
  live playback не с первого видимого сегмента, а ближе к live edge, обычно с
  третьего сегмента окна;
- поэтому segment requests с `hls_session` теперь дополнительно rebased по первому
  реально запрошенному media segment этой сессии: первый скачанный segment
  получает `mfhd/tfdt = 0`, а следующие считаются относительно него;
- direct media playlist без `hls_session` сохраняет прежнюю media-sequence based
  семантику.

2026-06-03 production smoke на `dvr.udomlya.ru`, build
`73b69b3277a3-20260602220750Z`:

- `Energ2_2_1`: VLC `Fragment sequence discontinuity = 0`, критичных ошибок нет;
- `Energ2_2_4`: VLC `Fragment sequence discontinuity = 0`, критичных ошибок нет;
- `Pop_26_1`: VLC `Fragment sequence discontinuity = 0`, критичных ошибок нет.

2026-06-03 production smoke на `dvr.udomlya.ru`, build
`5370b7a93a9f-20260602232540Z`:

- причина дополнительного native fix: на `Pop_26_1` статические `.mp4` на диске
  имели video sample duration около `1` tick в timescale `90000`, то есть
  примерно `0.000011s`, при нормальной audio duration `0.128s`; VLC/iOS из-за
  этого получали корректный непрерывный `mfhd/tfdt`, но плохую длительность video
  samples;
- reorder-buffer перед muxer не закрывал этот случай, потому что он может
  вывести duration только из соседних DTS того же stream, а здесь входной или
  нормализованный DTS delta уже был микроскопическим;
- direct archive writer теперь после закрытия MP4 делает read-only pass по
  `moof/traf/trun`: если суммарная длительность samples конкретного track явно
  меньше реальной длительности сегмента, writer ремонтирует слишком маленькие
  sample durations как `segment_duration / sample_count` перед atomic rename;
- это repair применяется к файлу на диске и поэтому помогает ordinary static
  archive/HLS/MP4 export; live sliding window всё равно использует
  `base_us`/`frag_seq` backend rewrite, потому что VLC может начать воспроизведение
  не с первого видимого сегмента окна;
- проверка свежих сегментов после обновления:
  - ordinary `/dvr/v/default/...mp4` без query отдаётся nginx static с
    `ETag`/`Last-Modified`;
  - live segment URI с `base_us`/`frag_seq` проходит через backend rewrite, и
    byte range отличается от статического диапазона;
  - у `Pop_26_1` video packet duration стал `0.033s`, audio packet duration
    остался `0.128s`;
  - VLC smoke для `Energ2_2_1`, `Energ2_2_4`, `Pop_26_1`: `Fragment sequence
    discontinuity = 0`, H264 decode errors `0`, `main error = 0`, late
    picture/buffer warnings `0`. В каждом прогоне остаётся одиночный стартовый
    `faad decoded zero sample` warning.

## Live compatibility path

Этот path появился как diagnostic, но после проверки native writer стал
осознанной live-совместимостью. Он нужен только для live sliding window; archive
HLS, MP4 export и preview через сегменты используют committed native timeline.

- Live playlist для self-initializing fMP4 генерирует continuous timeline:
  - без искусственного `#EXT-X-DISCONTINUITY` между соседними сегментами;
  - с `base_us` и `frag_seq` query-параметрами на media segment URI;
  - с сохранением стабильных `base_us`/`frag_seq` для сегментов, которые остаются в
    sliding live window между обновлениями playlist.
- Backend `/dvr/v/...` при наличии `base_us` или `frag_seq` патчит media byte range:
  - `mfhd.sequence_number`;
  - `tfdt.baseMediaDecodeTime` по timescale каждого track.
- Managed nginx должен проксировать только segment requests с `base_us` или
  `frag_seq` в backend, а обычные `/dvr/v/default/...` продолжать отдавать напрямую
  с диска.

Проверка live compatibility path:

- На `dvr.udomlya.ru` обновить SesameDVR до build с nginx exception.
- Проверить, что media playlist проблемных камер содержит `base_us`/`frag_seq`:
  - `Energ2_2_4`;
  - `Pop_26_1`.
- Проверить, что request вида
  `/dvr/v/default/<camera>/YYYY/MM/DD/HH/<unix>.mp4?base_us=...&frag_seq=...`
  действительно проходит через backend, а не отдаётся nginx static как исходный файл.
- Проверить VLC dummy/full playback:
  - больше нет повторяющихся `Fragment sequence discontinuity detected 1 != ...`
    на каждом сегменте;
  - нет отрицательного/залипающего `rap pl/demux`;
  - воспроизведение не стоит на первом кадре и не сбрасывается на каждом segment update.

## Финальная native-реализация

После подтверждения diagnostic path перенести rewrite в native ingest/writer.

- Расширить writer state для direct archive fMP4:
  - per-camera/per-writer next media base time;
  - per-camera/per-writer next `mfhd.sequence_number`;
  - reset state только при реальном source/timeline reset или после restart writer.
- Расширить существующую native patch-логику:
  - `patch_direct_archive_mfhd_sequence(...)` вернуть в use path или заменить
    новой общей функцией;
  - патчить не только `mfhd`, но и все `tfdt`;
  - вычислять `tfdt` по track timescale из MP4 metadata;
  - учитывать audio/video tracks с разными timescale.
- На закрытии сегмента:
  - определить фактическую duration закрываемого segment;
  - назначить continuous `mfhd`/`tfdt`;
  - атомарно commit-ить уже пропатченный `.fmp4`;
  - обновить writer state на следующий segment.
- HLS playlist после native rewrite:
  - обычный live HLS добавляет `base_us`/`frag_seq` для media byte ranges, чтобы
    `/dvr` мог отдать VLC window-relative `mfhd/tfdt`;
  - master playlist выдаёт session-specific media playlist URI, чтобы первая
    media-сессия имела стабильные `base_us/frag_seq`, а `/dvr` мог rebase-ить её
    по первому реально запрошенному segment;
  - оставить `#EXT-X-DISCONTINUITY` только для реального gap/timeline reset;
  - archive HLS и MP4 export используют committed native timeline без live
    window rewrite.
- Live HLS использует nginx exception/backend rewrite для текущего sliding window.
  Это осознанный compatibility path: без него VLC плохо стартует на долго
  работающих потоках даже если файлы на диске уже имеют native continuous timeline.
  Если в будущем понадобится убрать per-viewer rewrite cost, нужен другой native
  дизайн, который не отдаёт VLC большой writer-global `tfdt` при подключении к
  live window.

## Тесты

- Unit tests для `FMP4TimelineRewriter`/native patch helper:
  - `mfhd` sequence rewrite;
  - `tfdt` rewrite для одного track;
  - `tfdt` rewrite для video+audio с разными timescale;
  - отсутствие rewrite для init range.
- Writer/integration tests:
  - несколько последовательных RTSP/direct archive segments получают монотонные
    `mfhd` и `tfdt`;
  - после writer restart или source reset появляется реальный HLS discontinuity;
  - archive HLS и MP4 export читают те же пропатченные сегменты без отдельного
    runtime rewrite.
- Production checks:
  - ordinary `/dvr/v/default/...` segment requests без rewrite query отдаются
    nginx static;
  - live HLS segment requests с `base_us`/`frag_seq` проходят через backend
    rewrite; это ожидаемое поведение, потому что VLC может начать playback с
    любого видимого segment и должен увидеть `mfhd/tfdt = 0` именно на первом
    реально скачанном segment этой media-сессии;
  - VLC на `Energ2_2_4` и `Pop_26_1`;
  - сравнение CPU/load с учётом того, что backend rewrite остаётся только для
    live query-сегментов, а не для обычной archive/static выдачи.
