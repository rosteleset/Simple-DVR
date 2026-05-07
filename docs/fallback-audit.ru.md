# Аудит fallback-механизмов

Дата обновления: 2026-05-07

Ветка: `elexir-webrtc`

Цель аудита: отделить полезные эксплуатационные fallback-механизмы от
устаревших совместимостей, мягких security bypass и fallback, которые мешают
protected-сборке работать fail-closed.

## Короткий вывод

Часть критичных fallback уже закрыта для protected-режима:

- `ffmpeg_nif` больше не уходит в CLI fallback при недоступном native ingest в
  protected runtime.
- MP4 export больше не уходит в CLI fallback при license/native error в
  protected runtime.
- HLS media playlist builder больше не уходит в Elixir fallback при
  license/native error в protected runtime.

Основные оставшиеся кандидаты на удаление:

- WHEP video codec fallback в `h264`, когда codec неизвестен.
- Неизвестный `authMode` fallback в `none` и catch-all allow в playback auth.
- Feature fallback в license guard: `nil`/`[]` features сейчас означают "feature
  разрешена".
- `Version.info()` fallback на git/runtime defaults для protected artifacts.
- Dev secret fallback в `license_anchor.so`, который нельзя допускать в
  protected release build.
- Мёртвый `FFmpegNifProducer.compatible?/2`, который всегда возвращает `true`,
  но всё ещё оставляет видимость совместимости с CLI fallback.

## Приоритеты

### P0: удалить или закрыть в protected

| Механизм | Где | Текущее поведение | Предложение |
| --- | --- | --- | --- |
| WHEP video codec fallback в `h264` | `lib/sesame_dvr/web/whep_controller.ex` | Если FFprobe metadata отсутствует или codec неизвестен, WHEP считает поток `h264`. | Вернуть ошибку `codec_metadata_unavailable` или `unsupported_video_codec`. Для video не guessing; audio `none` можно оставить, потому что audio optional. |
| Unknown `authMode -> none` | `lib/sesame_dvr/config/loader.ex`, `lib/sesame_dvr/web/playback_auth.ex` | Loader нормализует неизвестный `authMode` в `none`, а `PlaybackAuth.authorize/4` catch-all разрешает playback. | Сделать unknown `authMode` validation error. Catch-all в playback auth должен fail-closed. |
| License features `nil`/`[] -> :ok` | `lib/sesame_dvr/license_guard.ex` | Лицензия без поля `features` или с пустым списком фактически разрешает любой feature check. | После миграции license schema сделать отсутствие `features` ошибкой для protected/license-v2. |
| `Version.info()` fallback для protected | `lib/sesame_dvr/version.ex` | Если `server-version.json` потерян или не читается, runtime падает назад на git/fallback info, где `protected` и `anchor.required` не выставлены. | Для protected artifacts metadata должна быть обязательной. Если expected protected/anchor build потерял version info, нужно fail-fast, а не становиться unprotected по умолчанию. |
| `license_anchor.so` dev secret | `native/license_anchor/src/lib.rs` | Если secret не передан на build, anchor использует `development-anchor-secret`. | Для protected anchor build сделать build-time failure при пустом secret. Dev fallback оставить только для локальных тестов с явным dev profile. |
| `FFmpegNifProducer.compatible?/2` | `lib/sesame_dvr/ingest/ffmpeg_nif_producer.ex`, `lib/sesame_dvr/ingest/producer.ex` | `compatible?/2` всегда `true`, но `Producer.module/2` всё ещё выглядит так, будто может fallback-иться на CLI при несовместимости. | Удалить `compatible?/2` и ветку `else: FFmpegProducer`. Реальная проверка должна быть только native/license start check. |

### P1: удалить после миграции конфигов и installer

| Механизм | Где | Текущее поведение | Предложение |
| --- | --- | --- | --- |
| Undocumented ingest aliases | `lib/sesame_dvr/ingest/producer_selector.ex`, `lib/sesame_dvr/config/loader.ex` | `ffmpegcli`, `ffmpegnif`, а также unknown producer silently normalized to default. | Оставить только документированные `ffmpeg`/`ffmpeg_nif` и, если нужно, `ffmpeg_cli`. Unknown producer должен быть config validation error. |
| Protected silently maps `ingestProducer: "ffmpeg"` to NIF | `lib/sesame_dvr/ingest/producer.ex` | В protected runtime явный `ffmpeg` всё равно запускает `FFmpegNifProducer`. | Лучше сделать config warning/error при protected install: CLI ingest не поддерживается в protected. Это прозрачнее, чем молча менять semantics. |
| Legacy bundled `ffmpegInputArgs` migration | `lib/sesame_dvr/config/loader.ex` | Старый bundle `["-bsf:v", "dump_extra", ...]` переносится из input args в output args. | Удалить после одноразовой миграции всех production configs через writer. |
| `retensionDays` / `eventsRetensionDays` typo fallback | `lib/sesame_dvr/config/loader.ex`, `lib/sesame_dvr/streams.ex` | Старые typo keys читаются как `retentionDays` / `eventsRetentionDays`. | Удалить после подтверждения, что writer переписал все конфиги правильными ключами. |
| `eventsPollIntervalMs` fallback | `lib/sesame_dvr/config/loader.ex` | Старое имя читается как `eventsPullIntervalMs`. | Удалить вместе с остальными typo/legacy config keys после миграции. |
| `source || rtsp` | `lib/sesame_dvr/config/loader.ex` | Старое поле `rtsp` используется как fallback для `source`. | Удалить после миграции configs на `source`. |
| Ignored SRS/RTMP config keys | `lib/sesame_dvr/config/store.ex` | Legacy SRS keys принимаются и игнорируются при update. | Сейчас оставить, потому что это снижает риск при старых configs. Удалять только после полной миграции и документации rollback. |

### P1: protected/runtime hardening

| Механизм | Где | Текущее поведение | Предложение |
| --- | --- | --- | --- |
| Preview NIF -> CLI fallback | `lib/sesame_dvr/previews/generator.ex` | Если `export_jpeg` падает не по license error или native недоступен, preview уходит в CLI `ffmpeg`. | Если preview должен входить в protected surface, закрыть CLI fallback в protected. Если preview остаётся best-effort/debug, оставить. |
| SegmentIndex native -> Elixir fallback | `lib/sesame_dvr/native/segment_index.ex`, `lib/sesame_dvr/dvr/range_builder.ex` | Native core errors возвращают `:error`, caller строит ranges через Elixir. | Для текущей архитектуры оставить. После выноса SegmentIndex core в protected NIF сделать Elixir fallback только dev/unprotected. |
| HLS HEVC codec string guessing | `lib/sesame_dvr/web/hls_master_playlist.ex` | Если codec string не удалось извлечь из init segment, код строит guessed `hvc1...` из ffprobe fields. | Лучше вернуть `:error` для master playlist и позволить клиенту использовать media playlist fallback. Неправильный `hvc1` хуже отсутствующего master playlist. |
| Native license guard optional anchor paths | `native/sesame_dvr_native/src/license_guard.rs` | Для unprotected/dev `anchor_required=false` разрешает `Ok(None)` в batch-oriented anchor hooks. | Это правильный dev fallback. Для protected важно гарантировать, что `anchor_required` невозможно потерять через version metadata fallback. |

### P2: можно оставить

| Механизм | Где | Почему оставить |
| --- | --- | --- |
| Segment watcher polling/retry fallback | `lib/sesame_dvr/dvr/segment_watcher.ex`, `lib/sesame_dvr/dvr/segment_index.ex` | Это эксплуатационная защита от потери inotify events, restart watcher и несовпадений recent slice. Удаление снизит корректность архива. |
| Preview latest filesystem fallback | `lib/sesame_dvr/web/preview_controller.ex` | Если SegmentIndex ещё не готов или unavailable, latest preview можно найти по filesystem. Это не security boundary. |
| Timestamp preview nearest fallback | `lib/sesame_dvr/web/preview_controller.ex` | Для JPEG preview допустимо показать ближайший preview в небольшом окне. Можно оставить как UX fallback. |
| Browser HLS native -> hls.js | `priv/player/app.js` | Нормальная browser compatibility: Safari может играть HLS нативно, Chrome требует hls.js. |
| hls.js network/media recovery | `priv/player/app.js` | Нормальная live playback recovery, не legacy. |
| Fullscreen API fallback | `priv/player/app.js`, `priv/player/styles.css` | Нужен для разных браузеров и iOS/Safari поведения. |
| InitMap legacy `init.mp4` bootstrap | `lib/sesame_dvr/dvr/init_map.ex` | Нужен для старых архивов без `init_map.json`. Удалять только после aging-out старых archives или migration. |
| System metrics `/proc` fallback | `lib/sesame_dvr/system_metrics.ex` | Нужен для non-Linux/dev и degraded diagnostics. Не влияет на protected hot path. |
| Archive orphan size `du` fallback | `lib/sesame_dvr/archive/orphans.ex` | Диагностический fallback: `du -sb -> du -sk -> recursive_file_size`. Не требует удаления. |
| i18n fallback pack | `priv/i18n/i18n.js` | Нормальная локализационная совместимость. |

## Уже закрыто для protected

| Механизм | Где | Статус |
| --- | --- | --- |
| `ffmpeg_nif` unavailable -> CLI ingest | `lib/sesame_dvr/ingest/ffmpeg_nif_producer.ex` | Protected runtime возвращает `{:error, :ffmpeg_nif_unavailable}`. CLI fallback остаётся только для dev/unprotected. |
| MP4 export NIF error -> CLI export | `lib/sesame_dvr/archive/export.ex` | License error и любой NIF error в protected runtime fail-closed. CLI fallback остаётся только для dev/unprotected. |
| HLS media playlist NIF error -> Elixir builder | `lib/sesame_dvr/dvr/playlist_builder.ex` | License/native error в protected runtime возвращает ошибку. Elixir fallback остаётся только для dev/unprotected. |

## Отдельные cleanup-заметки

- `lib/sesame_dvr/version.ex` трижды проверяет один и тот же env
  `SESAME_DVR_VERSION_INFO_PATH`. Это не runtime fallback, но явный мусорный
  дубликат.
- `priv/player/app.js` всё ещё принимает `device_id`/`deviceName` variants при
  чтении motion devices. Если API schema уже зафиксирована в camelCase, это
  можно убрать отдельным мелким cleanup. Это не критично.
- Test hooks через `Application.get_env`, например `:archive_export_nif_fun` и
  `:webrtc_whep_offer_fun`, не стоит считать production fallback. Их можно
  оставить, если они используются в тестах.

## Рекомендуемый порядок удаления

1. Закрыть security-sensitive места: unknown `authMode`, playback catch-all,
   WHEP unknown video codec.
2. Усилить protected artifact detection: обязательный `server-version.json` для
   protected/anchor builds, запрет dev anchor secret в protected build.
3. После миграции license schema убрать `features nil/[] -> allow`.
4. Упростить ingest selector: убрать мёртвый `compatible?/2`, undocumented
   aliases и silent fallback на default для unknown producer.
5. Провести одноразовую config migration и удалить typo/legacy config keys.
6. Решить отдельно, входит ли preview generation в protected surface. Если да,
   закрыть preview CLI fallback в protected runtime.
7. SegmentIndex Elixir fallback удалять только после того, как protected NIF
   SegmentIndex core станет обязательным и будет покрыт тестами на corruption,
   watcher loss и rebuild/reconcile сценарии.

