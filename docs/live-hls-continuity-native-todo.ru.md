# TODO: live fMP4 HLS continuity rewrite

## Цель

Убрать VLC/browser проблемы на live fMP4 HLS, когда каждый self-initializing сегмент
начинает собственную MP4 timeline (`mfhd=1`, `tfdt=0`) и клиент воспринимает
склейку соседних сегментов как timeline discontinuity.

Финальная production-цель: обычный live HLS должен оставаться быстрым nginx static
hot path, а continuity rewrite должен выполняться один раз в native writer при
закрытии сегмента.

## Временный diagnostic path

Этот этап нужен только чтобы подтвердить гипотезу на реальном сервере и проблемных
камерах.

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

Проверка diagnostic path:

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
  - убрать `base_us`/`frag_seq` query params из обычного live HLS;
  - оставить `#EXT-X-DISCONTINUITY` только для реального gap/timeline reset;
  - сохранить fallback для старых сегментов только если он реально нужен.
- Убрать diagnostic nginx exception/backend rewrite из production hot path после
  native-переноса.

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
  - live HLS через nginx static;
  - VLC на `Energ2_2_4` и `Pop_26_1`;
  - сравнение CPU/load до и после удаления diagnostic backend rewrite.

