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
- Неизвестный `authMode` теперь rejected config validation error, а
  `PlaybackAuth` fail-closed для неизвестного runtime mode.
- WHEP больше не угадывает `h264` при missing/unknown video codec metadata:
  missing metadata даёт 503, unsupported codec даёт 415.
- License feature checks больше не разрешают protected capabilities, если
  валидная required-лицензия не содержит `features` или содержит пустой список.
- Protected runtime больше не может молча потерять `server-version.json`: systemd
  и installer preflight выставляют обязательный protected version metadata mode,
  а artifact checker требует `priv/server-version.json` с `protected: true`.
- `license_anchor.so` protected build теперь fail-fast без
  `SESAME_DVR_ANCHOR_SECRET_HEX`/`SESAME_DVR_ANCHOR_SECRET`; dev secret остаётся
  только для прямых локальных dev/test cargo-сборок без protected flag.
- `FFmpegNifProducer.compatible?/2` удалён: явный `ffmpeg_nif` больше не имеет
  selector-level CLI fallback, а protected fail-closed остаётся в `start/3`.
- Undocumented ingest aliases `ffmpegcli`/`ffmpegnif` и unknown producer больше
  не нормализуются молча в default: loader/selector возвращают явную ошибку.
- Protected runtime больше не подменяет явный `ingestProducer: "ffmpeg"` на
  NIF: такой config rejected при startup/reload/update с понятной ошибкой.
- HLS master playlist больше не угадывает HEVC `hvc1...` из ffprobe: если
  `hvcC` нельзя прочитать из init segment, master playlist не строится, а
  controller отдаёт media playlist.

Основные оставшиеся кандидаты на удаление:

- Legacy config fallbacks после миграции конфигов.

## Приоритеты

### P1: удалить после миграции конфигов и installer

| Механизм | Где | Текущее поведение | Предложение |
| --- | --- | --- | --- |
| Legacy bundled `ffmpegInputArgs` migration | `lib/sesame_dvr/config/loader.ex`, `lib/sesame_dvr/config/migrator.ex` | Старый bundle `["-bsf:v", "dump_extra", ...]` переносится из input args в output args. | Прогнать `mix sesame_dvr.config migrate --check/--path ...` на production configs, затем удалить loader fallback. |
| `retensionDays` / `eventsRetensionDays` typo fallback | `lib/sesame_dvr/config/loader.ex`, `lib/sesame_dvr/streams.ex`, `lib/sesame_dvr/config/migrator.ex` | Старые typo keys читаются как `retentionDays` / `eventsRetentionDays`. | Прогнать config migration и удалить после подтверждения, что writer переписал все конфиги правильными ключами. |
| `eventsPollIntervalMs` fallback | `lib/sesame_dvr/config/loader.ex`, `lib/sesame_dvr/config/migrator.ex` | Старое имя читается как `eventsPullIntervalMs`. | Удалить вместе с остальными typo/legacy config keys после миграции. |
| `source || rtsp` | `lib/sesame_dvr/config/loader.ex`, `lib/sesame_dvr/config/migrator.ex` | Старое поле `rtsp` используется как fallback для `source`. | Удалить после миграции configs на `source`. |
| Ignored SRS/RTMP config keys | `lib/sesame_dvr/config/store.ex` | Legacy SRS keys принимаются и игнорируются при update. | Сейчас оставить, потому что это снижает риск при старых configs. Удалять только после полной миграции и документации rollback. |

### P1: protected/runtime hardening

| Механизм | Где | Текущее поведение | Предложение |
| --- | --- | --- | --- |
| Preview NIF -> CLI fallback | `lib/sesame_dvr/previews/generator.ex` | Если `export_jpeg` падает не по license error или native недоступен, preview уходит в CLI `ffmpeg`. | Если preview должен входить в protected surface, закрыть CLI fallback в protected. Если preview остаётся best-effort/debug, оставить. |
| SegmentIndex native -> Elixir fallback | `lib/sesame_dvr/native/segment_index.ex`, `lib/sesame_dvr/dvr/range_builder.ex` | Native core errors возвращают `:error`, caller строит ranges через Elixir. | Для текущей архитектуры оставить. После выноса SegmentIndex core в protected NIF сделать Elixir fallback только dev/unprotected. |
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
| Unknown `authMode -> none` / playback catch-all allow | `lib/sesame_dvr/config/loader.ex`, `lib/sesame_dvr/web/playback_auth.ex` | Unknown `authMode` теперь возвращает `:invalid_auth_mode`, а unknown runtime auth mode возвращает HTTP 403. |
| WHEP video codec fallback в `h264` | `lib/sesame_dvr/web/whep_controller.ex` | WHEP требует текущий ffprobe/runtime video codec: `h264`/`avc1` -> `h264`, `hevc`/`h265` -> `h265`, missing metadata -> 503, unsupported codec -> 415. |
| License features `nil`/`[] -> :ok` | `lib/sesame_dvr/license_guard.ex` | Required-лицензия без `features` или с пустым списком теперь получает `feature_disabled`; `not_required` сохранён только для dev/unprotected режима. |
| `Version.info()` fallback для protected | `lib/sesame_dvr/version.ex`, `scripts/check-protected-artifact.py`, `scripts/install-protected-artifact.sh`, `scripts/build-protected-deb-package.py` | `SESAME_DVR_PROTECTED_RUNTIME=true` требует readable protected `server-version.json`; protected artifacts без такого файла теперь rejected до публикации/установки. |
| `license_anchor.so` dev secret | `native/license_anchor/build.rs`, `scripts/build-license-anchor.sh` | Официальная release-сборка выставляет `SESAME_DVR_ANCHOR_PROTECTED_BUILD=true`; build script падает, если secret не передан. |
| `FFmpegNifProducer.compatible?/2` | `lib/sesame_dvr/ingest/ffmpeg_nif_producer.ex`, `lib/sesame_dvr/ingest/producer.ex` | Мёртвый `compatible?/2` удалён; `ffmpeg_nif` больше не выглядит как selector-level fallback на CLI. |
| Undocumented ingest aliases | `lib/sesame_dvr/ingest/producer_selector.ex`, `lib/sesame_dvr/config/loader.ex` | Оставлены `ffmpeg`, `ffmpeg_nif` и документированный `ffmpeg_cli` alias; `ffmpegcli`/`ffmpegnif`/unknown producer теперь invalid config/runtime selector error. |
| Protected `ingestProducer: "ffmpeg"` -> NIF | `lib/sesame_dvr/ingest/producer.ex`, `lib/sesame_dvr/config/store.ex` | Protected runtime больше не меняет semantics молча: explicit CLI ingest rejected при startup/reload/update, unprotected/dev режим сохраняет `ffmpeg`. |
| HLS HEVC codec string guessing | `lib/sesame_dvr/web/hls_master_playlist.ex` | HEVC master playlist строится только по настоящему `hvcC` из init segment; если metadata нет, request падает обратно на media playlist без guessed `CODECS`. |

## Отдельные cleanup-заметки

- `priv/player/app.js` всё ещё принимает `device_id`/`deviceName` variants при
  чтении motion devices. Если API schema уже зафиксирована в camelCase, это
  можно убрать отдельным мелким cleanup. Это не критично.
- Test hooks через `Application.get_env`, например `:archive_export_nif_fun` и
  `:webrtc_whep_offer_fun`, не стоит считать production fallback. Их можно
  оставить, если они используются в тестах.

## Рекомендуемый порядок удаления

1. Прогнать `mix sesame_dvr.config migrate --check`/`migrate` на production
   configs и удалить typo/legacy config keys.
2. Решить отдельно, входит ли preview generation в protected surface. Если да,
   закрыть preview CLI fallback в protected runtime.
3. SegmentIndex Elixir fallback удалять только после того, как protected NIF
   SegmentIndex core станет обязательным и будет покрыт тестами на corruption,
   watcher loss и rebuild/reconcile сценарии.
