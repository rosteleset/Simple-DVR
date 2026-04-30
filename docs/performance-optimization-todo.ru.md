# TODO: оптимизация CPU SimpleDVR

Дата актуализации: 2026-04-30.

Этот документ оставлен как текущий список CPU follow-up после очистки
production runtime. Исторические заметки по удаленным ingest/backend
экспериментам вынесены из активной документации, чтобы не смешивать их с
поддерживаемой сборкой.

Текущее состояние:

- активные ingest producers: `ffmpeg_nif` и `ffmpeg`/`ffmpeg_cli`;
- Membrane backend сохранен только в `experimental/membrane_ingest/`;
- archive mirror/backfill/prune compatibility layer удален из build, runtime,
  API и admin UI;
- durable archive пишется и индексируется из
  `dvrRoot/segments/<camera>/...`;
- новые CPU-задачи нужно вести вокруг `ffmpeg_nif`, `FFmpegRunner`,
  `SegmentIndex`, SRS watchdog и preview/retention schedulers.

Проверено 2026-04-30 на `video-server.freedom1.ru`:

- `ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none` уже включен и остается
  обязательным production-tuning для отключения BEAM scheduler busy-wait;
- `SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_RECONCILE_CHECK_MS=60000` применен через
  systemd override вместо default `10000`;
- после restart все `791` enabled streams снова `running`, `restarting=0`;
- BEAM profile снизился примерно с `9.5-9.8M reductions/sec` до
  `4.3-4.6M reductions/sec`; общий OS CPU `beam.smp` изменился слабо
  (`~711%` -> `~702%` на 20-секундном `/proc` sample), потому что основная
  нагрузка процесса сейчас находится в native FFmpeg threads внутри
  `ffmpeg_nif`.

Актуальные follow-up:

- повторить large-runtime profile после каждого изменения `ffmpeg_nif`;
- держать problematic cameras в отдельном списке и исключать их из CPU A/B;
- проверять memory plateau только на clean window без start/stop churn;
- при новом росте RSS сравнить allocator tunables или изоляцию ingest в worker
  process.
- следующий быстрый BEAM-side кандидат: убрать `Config.Store.fetch_camera/1` из
  hot path `SegmentWatcher` per-segment events через cached camera-name set или
  индекс `%{name => camera}` в `Config.Store`;
- следующий NIF-side кандидат: отдельно профилировать native FFmpeg threads,
  потому что именно они доминируют в OS CPU после снижения Elixir reductions.
