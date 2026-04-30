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

Актуальные follow-up:

- повторить large-runtime profile после каждого изменения `ffmpeg_nif`;
- держать problematic cameras в отдельном списке и исключать их из CPU A/B;
- проверять memory plateau только на clean window без start/stop churn;
- при новом росте RSS сравнить allocator tunables или изоляцию ingest в worker
  process.
