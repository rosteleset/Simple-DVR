# Алгоритм записи RTSP-потока в HLS/fMP4-сегменты

Документ описывает текущую серверную реализацию записи RTSP/direct source в
архивные сегменты на диске и дальнейшую индексацию этих сегментов для HLS,
архива и preview/playback endpoints.

## Общий путь

RTSP-поток сейчас пишет не внешний `ffmpeg`-процесс, а native ingest через Rust
NIF вокруг FFmpeg. Процесс `FFmpegRunner` остался управляющим Elixir-процессом,
но в штатном режиме он запускает `ffmpeg_nif`.

Основная цепочка:

```text
Camera.Manager
  -> Camera.Supervisor
  -> Camera.FFmpegRunner
  -> Ingest.FFmpegNifProducer
  -> Rust FFmpegIngest
  -> ArchiveTargetBroker
  -> .fmp4 file on disk
  -> ArchiveCommitQueue
  -> ArchiveIndexQueue / SegmentIndex
```

Ключевые файлы:

- `lib/sesame_dvr/camera/manager.ex`
- `lib/sesame_dvr/camera/ffmpeg_runner.ex`
- `lib/sesame_dvr/ingest/ffmpeg_nif_producer.ex`
- `native/ffmpeg_ingest/src/lib.rs`

## Запуск потока

При старте камеры `Camera.Manager.ensure_started/1` создаёт директории архива,
стартует `SegmentIndex` для камеры и поднимает runtime supervisor. Внутри
supervisor живёт один процесс - `Camera.FFmpegRunner`.

`FFmpegRunner` проверяет, должен ли поток работать, и вызывает producer. Для
RTSP по умолчанию выбирается `FFmpegNifProducer`. Он передаёт в native слой:

- `camera_name`;
- исходный `rtsp://...` URL;
- `segment_duration` из конфига;
- `rtsp_transport_tcp: true`;
- настройки звука: `copy`, `aac` или `none`;
- `output_mode: "archive_fmp4_direct"`;
- pid брокера выдачи путей для сегментов;
- pid очереди commit-событий.

То есть для RTSP FFmpeg открывает поток с `rtsp_transport=tcp` и timeout-
настройками. Если звук выключен, для RTSP дополнительно ставится
`allowed_media_types=video`.

## Выбор дорожек

Native ingest открывает RTSP через FFmpeg (`avformat_open_input`, затем
`avformat_find_stream_info`) и выбирает:

- первый video stream;
- первый audio stream, если звук не выключен и его можно использовать;
- если `audio_codec = "aac"`, аудио транскодируется в AAC;
- если `audio_codec = "copy"`, копируются только совместимые для HLS/fMP4
  аудиокодеки: AAC, AAC_LATM, MP3, AC3, EAC3;
- если аудиокодек другой и транскодинг не включён, audio stream фактически не
  попадёт в сегмент.

Важная практическая деталь: RTSP с G.711/PCM без AAC-транскодинга может
записываться без звука.

## Нарезка на сегменты

Native writer работает в режиме `archive_fmp4_direct`.

Он читает пакеты из RTSP, нормализует timestamps и начинает новый сегмент только
с video keyframe. До первого keyframe пакеты пропускаются. Также writer ждёт,
пока сможет собрать корректные headers/extradata для MP4, особенно для
H.264/HEVC/AAC.

Ротация сегмента происходит так:

1. Открыт текущий `.fmp4`.
2. Приходит video keyframe.
3. С момента открытия текущего сегмента прошло минимум `segmentDuration`.
4. Текущий сегмент закрывается.
5. Следующий сегмент открывается с этого keyframe.

Поэтому `segmentDuration` задаёт целевую длительность, но фактический сегмент
может быть длиннее, если keyframe приходит редко.

## Создание файла

Когда native writer готов открыть новый сегмент, он берёт текущий wall-clock
timestamp `unix_epoch_ms()` и отправляет в Elixir сообщение:

```elixir
{:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms}
```

Это сообщение обрабатывает `ArchiveTargetBroker`. Он выбирает volume и строит
путь.

Стандартная раскладка:

```text
<volume.root>/segments/<camera>/YYYY/MM/DD/HH/<unix_ms>.fmp4
```

Например:

```text
/var/dvr/segments/cam2/2026/05/28/10/1779962400123.fmp4
```

Рядом создаётся временный файл:

```text
.1779962400123.fmp4.<unique>.tmp
```

Timestamp в имени файла берётся по времени сервера при открытии сегмента, а не
из RTSP PTS.

## Выбор диска

Если `storage` в режиме `single_volume`, используется default write volume.

Если включён `multi_volume`, `ArchiveTargetBroker` через `VolumeManager`
выбирает writable volume по write policy:

- `single`;
- `round_robin`;
- `weighted_round_robin`;
- `least_used`.

Volume считается кандидатом только если он online/writable и проходит проверки
свободного места и лимитов. Курсоры round-robin периодически сохраняются, чтобы
после рестарта запись продолжалась предсказуемо.

## Запись и commit

Native writer открывает временный `.tmp` файл через FFmpeg output context `mp4`
с `movflags`:

```text
+frag_custom+empty_moov+default_base_moof+skip_trailer
```

Каждый сегмент получается self-initializing fMP4: внутри есть `ftyp`/`moov` и
один media fragment `moof`/`mdat` на HLS segment. Поэтому сегмент можно
отдавать как самостоятельный MP4/fMP4 файл. Direct archive writer уже
открывает и закрывает HLS segment по video keyframe boundary, поэтому
дополнительное `frag_keyframe` внутри одного segment не нужно для HLS-границы и
только увеличивает работу `movenc` при close/patch.

При закрытии сегмента writer:

1. Дописывает pending packets.
2. Пишет trailer.
3. Патчит `tfdt`, чтобы base decode time был корректным.
4. Атомарно переименовывает `.tmp` в финальный `.fmp4`.
5. Отправляет commit-событие обратно в Elixir.

Если ingest остановили или сработал watchdog до commit, временный файл удаляется
и в индекс не попадает.

## Индексация

Commit-событие попадает в `ArchiveCommitQueue`. Дальше вызывается
`ArchiveTargetBroker.register_committed_segment/8`.

После commit делаются две вещи:

1. Сегмент сразу сообщается в `SegmentIndex` как `writer_committed: true`, чтобы
   live/archive playback мог увидеть новый файл без сканирования файловой
   системы.
2. Метаданные сегмента ставятся в `ArchiveIndexQueue`.

`ArchiveIndexQueue` батчит обновления и пишет hour index в директории часа:

```text
.hour_index.<writer>.hidx
```

При записи индекса дополнительно читается MP4-структура через `MP4SegmentInfo`,
чтобы сохранить:

- filename;
- `unix` / `unix_ms`;
- duration;
- init byterange;
- media byterange;
- base decode time;
- layout `:archive_fmp4`.

После записи `HourIndex` summary передаётся дальше в каскад материализации:

```text
HourIndex (*.hidx)
  -> CameraIndexMaterializer -> CameraIndex (*.cidx)
  -> VolumeIndexMaterializer -> VolumeIndex
```

`ArchiveCatalogQueue` coalesce-ит handoff в materializer pipeline, чтобы не
патчить производные индексы на каждый мелкий ingest event. Legacy
`global_segment_catalog.term` может читаться/писаться compatibility paths, но
не является основной моделью поиска архива.

## ArchiveEnabled и live buffer

Даже если `archiveEnabled = false`, ingest всё равно пишет fMP4-сегменты, потому
что live/preview/playback path построен вокруг этих файлов. Но после commit
`ArchiveTargetBroker` сразу подрезает такой live buffer до `live_window`
сегментов, по умолчанию около 6.

Если `archiveEnabled = true`, обычные RTSP-сегменты не подрезаются сразу. Их
потом удаляет `Retention.Cleaner`, если у потока задан retention. Если retention
не задан, запись хранится без ограничения по времени, пока есть место и пока её
не удалят вручную или политикой диска.

## Итог

RTSP-запись сейчас устроена как direct fMP4 archive ingest: один native thread
читает RTSP через FFmpeg, ждёт keyframe, пишет self-initializing `.fmp4` во
временный файл на выбранном volume, атомарно переименовывает его, сообщает
commit в Elixir, а Elixir обновляет горячий `SegmentIndex`, hour indexes и global
catalog.

Файловый watcher в нормальном write path не является источником истины: новые
сегменты попадают в индекс через commit-события от writer.
