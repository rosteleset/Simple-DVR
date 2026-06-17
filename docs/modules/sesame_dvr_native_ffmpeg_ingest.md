# `SesameDvr.Native.FFmpegIngest`

Файл: `lib/sesame_dvr/native/ffmpeg_ingest.ex`.

Модуль является Elixir/Rustler facade над native crate
`native/sesame_dvr_native`: загружает NIF, оборачивает FFmpeg ingest lifecycle,
NativeIoGateway, RawFileIO, license/anchor bridge, HLS helpers, SRT router,
MP4/JPEG/timelapse export, segment-index native helpers и WHEP/WebRTC runtime.

Основной принцип модуля: публичные функции нормализуют входные параметры,
преобразуют неожиданные native return values в `{:error, ...}` или безопасный
fallback, а приватные `nif_*` функции являются Rustler stubs, которые заменяются
реальными native implementations после `@on_load :load_nif`.

## Доступность и конфигурация native слоя

### `available?`

Параметры: нет.

Проверяет, загружен ли NIF: вызывает `version/0` и считает native слой
доступным, если версия является непустой строкой. Любая ошибка трактуется как
`false`.

### `version`

Параметры: нет.

Возвращает версию native NIF через `nif_version/0`.

### `configure_direct_archive`

Параметры: `config`.

Передаёт в native direct archive настройку
`:direct_archive_video_timeline_repair_mode`, нормализуя её через
`config_value/3` и `to_string/1`. Ошибки загрузки NIF не валят caller и
превращаются в `:ok`.

### `config_value`

Параметры: `config`, `key`, `default`.

Читает значение из map config по atom key или string key, возвращая `default`
при отсутствии.

### `int_value`

Параметры: `config`, `key`, `default`.

Читает non-negative integer из config: поддерживает integer и строковое
представление числа.

## NativeIoGateway

### `native_io_gateway_acquire`

Параметры: `class`, `volume_id`, `bytes`.

Запрашивает native permit для IO class/volume/bytes. `class` и `volume_id`
приводятся к строкам, `bytes` ограничивается минимумом `1`. Возвращает
`{:ok, permit}`, `:busy`, `:disabled` или `{:error, reason}`.

### `native_io_gateway_release`

Параметры: `permit`.

Освобождает previously acquired native permit. Ошибки/exit на release
подавляются и считаются `:ok`, чтобы cleanup path не падал повторно.

### `native_io_gateway_stats`

Параметры: нет.

Возвращает native gateway stats map. Если NIF недоступен или вернул неожиданный
результат, возвращает `%{status: "unavailable", ...}`.

### `configure_native_io_gateway`

Параметры: `config`.

Передаёт в NIF все runtime параметры gateway: global/volume active limits,
queue limits, queued/inflight byte limits и weights для
`archive_write`, `archive_commit`, `index_write`, `delete_file`,
`delete_dir`, `repair_background`.

## RawFileIO native wrappers

### `raw_file_write`

Параметры: `path`, `payload`, `append? \\ false`.

Пишет binary payload через native RawFileIO. `append?` выбирает append mode.
Возвращает `:ok`, `:missing`, `{:error, reason}` или `:unavailable`.

### `raw_file_pwrite`

Параметры: `path`, `writes`.

Выполняет batch positional writes. Сначала пробует async native path
`raw_file_pwrite_async/2`, при `:unavailable` откатывается на sync NIF.

### `raw_file_rename`

Параметры: `source`, `target`.

Переименовывает файл через native RawFileIO и нормализует результат.

### `raw_file_rm`

Параметры: `path`.

Удаляет один файл через native RawFileIO.

### `raw_file_rmdir`

Параметры: `path`.

Удаляет пустую директорию через native RawFileIO.

### `raw_file_rm_rf`

Параметры: `path`.

Рекурсивно удаляет path через native RawFileIO.

### `raw_file_rm_batch`

Параметры: `paths`, `recursive?`.

Передаёт batch путей в native удаление. `recursive?` выбирает file-only или
recursive removal semantics.

### `normalize_raw_file_result`

Параметры: `result`.

Приводит native RawFileIO result к общему Elixir контракту: `:ok`,
`:missing`, `{:error, reason}` или `{:error, {:unexpected_result, other}}`.

### `raw_file_pwrite_async`

Параметры: `path`, `writes`.

Запускает async pwrite NIF и ждёт сообщение
`{:sesame_dvr_raw_file_io_result, request_id, result}` до timeout
`120_000 ms`.

## License и anchor bridge

### `license_api_available?`

Параметры: нет.

Проверяет доступность native license API через `nif_license_status/0`.

### `anchor_api_available?`

Параметры: нет.

Проверяет доступность native anchor API через `nif_anchor_status/0`.

### `license_load`

Параметры: `status`, `opts \\ []`.

Загружает license state в native слой. Сначала пытается JSON-based native
context, затем fallback на simplified status fields.

### `license_load_from_status`

Параметры: `status`.

Преобразует decoded license status в compact state и загружает его через guard
или legacy `nif_license_load/4`.

### `license_load_json`

Параметры: `status`, `opts`.

Строит native license context и вызывает `nif_license_load_json/10` с license
JSON, lease JSON, fingerprint, public keyring, текущим временем и флагами
required/grace/anchor.

### `license_load_guard`

Параметры: `state`.

Передаёт compact license state в `nif_license_load_guard/5`, включая
`anchor_required`.

### `license_status`

Параметры: нет.

Читает native license status и декодирует его в публичный map с `loaded`,
`valid`, `reason`, `licenseId`, `features`, `anchorRequired`.

### `license_clear`

Параметры: нет.

Очищает native license state.

### `license_capabilities`

Параметры: нет.

Возвращает native license capabilities/features или `{:error, reason}`.

### `license_require_feature`

Параметры: `feature`.

Проверяет одну license feature через `license_require_any_feature/1` и
схлопывает ошибку `{:feature_disabled, [feature]}` к одному feature.

### `license_require_any_feature`

Параметры: `features`.

Проверяет, доступна ли любая feature из списка; перед вызовом NIF приводит
features к строкам.

### `license_require_limit_available`

Параметры: `name`, `used`.

Проверяет native license limit по имени и текущему used count.

### `license_error?`

Параметры: `reason`.

Классифицирует строки и tuples license errors: expired, fingerprint mismatch,
feature disabled, missing/invalid license и lease expiration.

### `anchor_load`

Параметры: `path`, `expected_sha256 \\ nil`,
`expected_anchor_key_sha256 \\ nil`.

Загружает protected license anchor library. Если задан
`expected_anchor_key_sha256`, использует NIF с проверкой key hash.

### `anchor_clear`

Параметры: нет.

Очищает native anchor state.

### `anchor_refresh_handshake`

Параметры: нет.

Перезапускает native anchor challenge/response handshake.

### `anchor_status`

Параметры: нет.

Читает и декодирует native anchor status.

### `license_state_from_status`

Параметры: `status`.

Строит simplified native license state из high-level status: valid/reason,
license id, features и anchor-required flag.

### `native_license_context`

Параметры: `status`, `opts`.

Собирает полный JSON context для native license verification: license/lease
files, fingerprint, version JSON, keyring JSON, timestamps и flags.

### `status_path`

Параметры: `status`, `opts`.

Возвращает path из status map или opts.

### `read_native_json`

Параметры: `path`.

Читает JSON-файл для native license context. `nil`, пустая строка и missing
file превращаются в `{:ok, ""}`.

### `native_now`

Параметры: `status`, `status_opts`.

Возвращает ISO8601 timestamp для native license context: `checkedAt`, явный
`:now` или текущее UTC время.

### `native_version_json`

Параметры: `status_opts`.

Кодирует `Version.info/0` или переданный `:version_info` в JSON для native
verification.

### `native_lease_grace_seconds`

Параметры: `lease_opts`.

Возвращает grace period lease в секундах из opts или
`LicenseLease.grace_period_seconds/0`, с fallback `86_400`.

### `license_features_from_status`

Параметры: `status`.

Выбирает features из active lease, если lease valid/grace, иначе из license.

### `lease_active_for_capabilities?`

Параметры: `status`.

Проверяет, можно ли брать capabilities из lease (`valid` и status
`"valid"`/`"grace"`).

### `normalize_license_features`

Параметры: `features`.

Нормализует features из `nil`, списка или map enabled flags в uniq список
непустых строк.

### `anchor_required_from_status`

Параметры: `status`.

Определяет, требуется ли anchor, из status/version/runtime paths или
`Version.info/0`.

### `decode_license_status`

Параметры: `status`.

Декодирует map native license status в публичный Elixir map.

### `decode_anchor_status`

Параметры: `status`.

Декодирует native anchor status: hashes, ABI, handshake, init data,
capabilities/metadata JSON и functions flags.

### `decode_anchor_functions`

Параметры: `functions`.

Декодирует map supported anchor-backed functions; при отсутствии возвращает
все flags как `false`.

## HLS и ingest lifecycle

### `hls_playlist_finalize`

Параметры: `playlist`.

Передаёт готовый playlist text в native finalizer. Если NIF недоступен,
возвращает исходный playlist как successful fallback.

### `hls_playlist_build_entries`

Параметры: `entries`, `mode`, `segment_duration`, `media_sequence`.

Собирает HLS playlist в native из entries, mode, target duration и media
sequence.

### `start`

Параметры: `opts`.

Стартует native FFmpeg ingest. Достаёт из opts camera/source/output paths,
segment duration, RTSP transport, audio flags/codecs, direct archive mode,
output mode, archive target plan JSON и pids для target/commit событий.

### `legacy_rtsp_transport`

Параметры: `opts`.

Compatibility helper: преобразует legacy `:rtsp_transport_tcp` в `"tcp"` или
`"udp"`.

### `stop`

Параметры: `ref`, `timeout_ms \\ 3_000`.

Синхронно останавливает native ingest resource через `nif_stop/2`.

### `request_stop`

Параметры: `ref`.

Асинхронно запрашивает остановку native ingest thread без ожидания полного
join.

### `alive?`

Параметры: `ref`.

Возвращает native alive status resource-а.

### `status`

Параметры: `ref`.

Возвращает native status resource-а.

### `stats`

Параметры: `ref`.

Читает native stats и пропускает через `decode_stats/1`.

### `ingest_threads`

Параметры: нет.

Возвращает список native ingest threads, декодируя tuples через
`decode_ingest_thread/1`.

### `stop_ingest_thread`

Параметры: `native_thread_id`.

Принудительно останавливает native ingest thread по native thread id.

### `resolve_archive_target`

Параметры: `request_id`, `{:ok, target}` или `{:error, reason}`.

Отвечает native ingest thread-у на запрос archive target. Success передаёт
volume/tmp/segment/relative/hour fields, error передаёт reason.

## SRT router

### `srt_router_start`

Параметры: `opts`.

Стартует native SRT router: bind host, port, latency, passphrase, pbkeylen,
local connect timeout и pid для событий.

### `srt_router_set_routes`

Параметры: `ref`, `routes`.

Обновляет route table native SRT router-а.

### `srt_router_stop`

Параметры: `ref`, `timeout_ms \\ 3_000`.

Останавливает SRT router resource.

### `srt_router_stats`

Параметры: `ref`.

Возвращает stats map SRT router-а или `%{error: ...}`.

## Export helpers

### `export_mp4`

Параметры: `input_url`, `output_path`.

Экспортирует input URL в MP4 файл через native FFmpeg.

### `export_mp4_preview`

Параметры: `input_url`, `output_path`, `duration_seconds`.

Экспортирует короткий MP4 preview, нормализуя duration к non-negative float.

### `export_fmp4_preview`

Параметры: `input_url`, `output_path`, `duration_seconds`.

Экспортирует fMP4 preview.

### `export_fmp4_concat`

Параметры: `input_paths`, `output_path`, `frame_duration_seconds`.

Склеивает список fMP4 inputs в output, фильтруя не-binary paths и нормализуя
duration.

### `export_fmp4_timelapse_transcode`

Параметры: `input_paths`, `output_path`, `frame_duration_seconds`,
`opts \\ []`.

Собирает timelapse fMP4 с transcode. `opts` поддерживает `:max_width`,
`:bit_rate`, `:crf`; значения приводятся к non-negative integers, `crf`
ограничен `0..51`.

### `export_jpeg`

Параметры: `input_url`, `output_path`, `target_width \\ 0`.

Извлекает JPEG из input URL; `target_width` ограничивается минимумом `0`.

## Segment index native helpers

### `segment_index_scan_hour`

Параметры: `camera_path`, `hour_key`, `hour_path`.

Сканирует hour directory и возвращает native segment-index entries.

### `segment_index_entry_from_path`

Параметры: `camera_path`, `full_path`.

Строит segment-index entry по полному пути сегмента с учётом camera path.

### `segment_index_core_entry_from_path`

Параметры: `camera_path`, `full_path`.

Core-вариант entry builder-а по полному пути.

### `segment_index_core_entry_from_relative`

Параметры: `relative`.

Строит core entry по relative segment path.

### `segment_index_core_parse_segment_filename`

Параметры: `filename`.

Парсит имя segment file и извлекает timestamp/metadata, понятные native core.

### `segment_index_ranges_from_entries`

Параметры: `entries`, `segment_duration`.

Строит ranges из segment entries, приводя duration к float.

### `segment_index_core_ranges_from_entries`

Параметры: `entries`, `segment_duration`.

Core-вариант построения ranges из entries.

### `segment_index_infer_entry_durations`

Параметры: `entries`, `segment_duration`.

Дополняет entries inferred durations на основе соседних сегментов и default
duration.

### `segment_index_core_infer_entry_durations`

Параметры: `entries`, `segment_duration`.

Core-вариант inference durations.

### `segment_index_resource_new`

Параметры: `camera_name`, `dvr_root`, `segment_duration`.

Создаёт native segment-index resource для камеры.

### `segment_index_resource_from_entries`

Параметры: `camera_name`, `dvr_root`, `segment_duration`, `entries`.

Создаёт native segment-index resource и сразу заполняет его entries.

### `segment_index_resource_apply_relative_paths`

Параметры: `resource`, `relative_paths`.

Применяет список relative paths к существующему native resource.

### `segment_index_resource_apply_entries`

Параметры: `resource`, `entries`.

Применяет готовые entries к native resource.

### `segment_index_resource_replace_hour`

Параметры: `resource`, `hour_key`, `relative_paths`.

Заменяет содержимое часа в native resource по list of relative paths.

### `segment_index_resource_replace_hour_entries`

Параметры: `resource`, `hour_key`, `entries`.

Заменяет час готовыми entries.

### `segment_index_resource_live_entries`

Параметры: `resource`, `window`.

Возвращает live entries из resource в пределах окна.

### `segment_index_resource_live_playlist`

Параметры: `resource`, `camera_name`, `init_ranges`, `window`,
`segment_duration`.

Строит live playlist из native segment-index resource.

### `segment_index_resource_entries_in_range`

Параметры: `resource`, `from_unix`, `to_unix`.

Возвращает entries resource-а в unix time range.

### `segment_index_resource_archive_playlist`

Параметры: `resource`, `camera_name`, `init_ranges`, `from_unix`,
`to_unix`, `segment_duration`.

Строит archive playlist из resource для заданного диапазона.

### `segment_index_resource_ranges`

Параметры: `resource`.

Возвращает ranges native segment-index resource-а.

### `segment_index_resource_latest`

Параметры: `resource`.

Возвращает latest segment entry/resource metadata.

### `segment_index_resource_snapshot`

Параметры: `resource`.

Возвращает snapshot native segment-index resource-а для диагностики/сериализации.

### `static_image_fmp4_segment`

Параметры: `camera_name`, `source`, `segment_duration`,
`base_decode_time_ms`, `fragment_sequence`.

Строит synthetic fMP4 segment из static image. Для тестов поддерживает
override fun в app env `:static_image_fmp4_segment_fun`.

## WebRTC/WHEP

### `webrtc_whep_offer`

Параметры: `camera_name`, `offer_sdp`, опционально `video_codec`,
`audio_codec`, `udp_port_range`.

Создаёт native WHEP session и возвращает `%{session_id, answer_sdp}`. Defaults:
video `"h264"`, audio `"none"`, port range disabled.

### `webrtc_static_image_whep_offer`

Параметры: `camera_name`, `source`, `offer_sdp`, `udp_port_range \\ nil`.

Создаёт WHEP session для static-image source.

### `webrtc_add_ice_candidate`

Параметры: `camera_name`, `session_id`, `candidate`, `opts \\ []`.

Передаёт ICE candidate в native WebRTC session. `opts` поддерживает
`:sdp_mid`, `:sdp_mline_index`, `:username_fragment`.

### `optional_string`

Параметры: `value`.

Преобразует optional binary к строке, остальные значения к `""`.

### `optional_mline_index`

Параметры: `value`.

Оставляет integer `0..65_535`, остальные значения превращает в `-1`.

### `udp_port_range_tuple`

Параметры: `range`.

Преобразует `nil` или invalid range в `{0, 0}`, а валидный `{min, max}` в
native tuple.

### `webrtc_close`

Параметры: `session_id`.

Закрывает native WebRTC session.

### `webrtc_sessions`

Параметры: нет.

Возвращает список native WebRTC sessions, декодируя tuples через
`decode_webrtc_session/1`.

### `decode_webrtc_session`

Параметры: `session_tuple`.

Декодирует native session tuple в map с id, stream, age, closed и sample-plan
metadata. Поддерживает старый tuple без sample-plan полей.

## NIF loading

### `load_nif`

Параметры: нет.

`@on_load` callback. Перебирает `nif_paths/0` и пытается загрузить первый
доступный native library.

### `load_nif_path`

Параметры: `path`.

Вызывает `:erlang.load_nif(path, 0)` и нормализует результат в `:ok`/`:error`.

### `nif_paths`

Параметры: нет.

Возвращает candidate paths native library: release priv path или fallback путь
из checkout.

## NIF stubs

Все функции ниже являются Rustler stubs. До успешной загрузки native library
они вызывают `:erlang.nif_error(:nif_not_loaded)`; после загрузки их заменяет
реализация из `native/sesame_dvr_native`.

### `nif_version`

Параметры: нет.

Native stub версии NIF.

### `nif_native_io_gateway_acquire`

Параметры: `_class`, `_volume_id`, `_bytes`.

Native stub acquire permit в NativeIoGateway.

### `nif_native_io_gateway_release`

Параметры: `_permit`.

Native stub release permit.

### `nif_native_io_gateway_stats`

Параметры: нет.

Native stub получения stats NativeIoGateway.

### `nif_native_io_gateway_configure`

Параметры: `_global_max_active`, `_volume_max_active`,
`_global_max_queued`, `_volume_max_queued`, `_global_max_queued_bytes`,
`_volume_max_queued_bytes`, `_global_max_inflight_bytes`,
`_volume_max_inflight_bytes`, `_archive_write_weight`,
`_archive_commit_weight`, `_index_write_weight`, `_delete_file_weight`,
`_delete_dir_weight`, `_repair_background_weight`.

Native stub конфигурации gateway limits/weights.

### `nif_direct_archive_configure`

Параметры: `_video_timeline_repair_mode`.

Native stub конфигурации direct archive.

### `nif_raw_file_write`

Параметры: `_path`, `_payload`, `_append?`.

Native stub RawFileIO write.

### `nif_raw_file_pwrite_async`

Параметры: `_path`, `_writes`.

Native stub async batch pwrite.

### `nif_raw_file_pwrite`

Параметры: `_path`, `_writes`.

Native stub sync batch pwrite.

### `nif_raw_file_rename`

Параметры: `_source`, `_target`.

Native stub rename.

### `nif_raw_file_rm`

Параметры: `_path`.

Native stub unlink.

### `nif_raw_file_rmdir`

Параметры: `_path`.

Native stub rmdir.

### `nif_raw_file_rm_rf`

Параметры: `_path`.

Native stub recursive remove.

### `nif_raw_file_rm_batch`

Параметры: `_paths`, `_recursive?`.

Native stub batch remove.

### `nif_license_load`

Параметры: `_valid`, `_reason`, `_license_id`, `_features`.

Native stub legacy license state load.

### `nif_license_load_guard`

Параметры: `_valid`, `_reason`, `_license_id`, `_features`,
`_anchor_required`.

Native stub guarded license state load.

### `nif_license_load_json`

Параметры: `_license_json`, `_lease_json`, `_fingerprint`, `_now`,
`_version_json`, `_public_keyring_json`, `_license_required`,
`_lease_required`, `_lease_grace_seconds`, `_anchor_required`.

Native stub full JSON license load.

### `nif_license_clear`

Параметры: нет.

Native stub license clear.

### `nif_license_status`

Параметры: нет.

Native stub license status.

### `nif_license_require_any_feature`

Параметры: `_features`.

Native stub feature check.

### `nif_license_require_limit_available`

Параметры: `_name`, `_used`.

Native stub license limit check.

### `nif_license_capabilities`

Параметры: нет.

Native stub capabilities/features.

### `nif_anchor_load`

Параметры: `_path`, `_expected_sha256`.

Native stub anchor load.

### `nif_anchor_load_with_key`

Параметры: `_path`, `_expected_sha256`, `_expected_anchor_key_sha256`.

Native stub anchor load с проверкой key hash.

### `nif_anchor_clear`

Параметры: нет.

Native stub anchor clear.

### `nif_anchor_refresh_handshake`

Параметры: нет.

Native stub anchor handshake refresh.

### `nif_anchor_status`

Параметры: нет.

Native stub anchor status.

### `nif_hls_playlist_finalize`

Параметры: `_playlist`.

Native stub HLS playlist finalizer.

### `nif_hls_playlist_build_entries`

Параметры: `_entries`, `_mode`, `_segment_duration`, `_media_sequence`.

Native stub HLS playlist builder.

### `nif_start`

Параметры: `_camera_name`, `_source`, `_playlist_path`,
`_segment_pattern`, `_init_filename`, `_duration`, `_rtsp`, `_audio`,
`_webrtc_fast_start`, `_audio_codec`,
`_direct_archive_video_timeline_repair_mode`, `_output_mode`,
`_archive_target_plan_json`, `_target_request_pid`, `_commit_event_pid`.

Native stub start FFmpeg ingest.

### `nif_srt_router_start`

Параметры: `_bind_host`, `_port`, `_latency_ms`, `_passphrase`,
`_pbkeylen`, `_local_connect_timeout_ms`, `_event_pid`.

Native stub SRT router start.

### `nif_srt_router_set_routes`

Параметры: `_ref`, `_routes`.

Native stub SRT route update.

### `nif_srt_router_stop`

Параметры: `_ref`, `_timeout_ms`.

Native stub SRT router stop.

### `nif_srt_router_stats`

Параметры: `_ref`.

Native stub SRT router stats.

### `nif_resolve_archive_target`

Параметры: `_request_id`, `_ok`, `_volume_id`, `_tmp_path`,
`_segment_path`, `_relative`, `_hour_key`, `_reason`.

Native stub ответа на archive target request.

### `nif_stop`

Параметры: `_ref`, `_timeout_ms`.

Native stub sync stop ingest resource.

### `nif_request_stop`

Параметры: `_ref`.

Native stub async stop request.

### `nif_ingest_threads`

Параметры: нет.

Native stub list ingest threads.

### `nif_stop_ingest_thread`

Параметры: `_native_thread_id`.

Native stub stop orphan/native ingest thread.

### `nif_alive`

Параметры: `_ref`.

Native stub alive status.

### `nif_status`

Параметры: `_ref`.

Native stub resource status.

### `nif_stats`

Параметры: `_ref`.

Native stub resource stats.

### `nif_export_mp4`

Параметры: `_input_url`, `_output_path`.

Native stub MP4 export.

### `nif_export_mp4_preview`

Параметры: `_input_url`, `_output_path`, `_duration_seconds`.

Native stub MP4 preview export.

### `nif_export_fmp4_preview`

Параметры: `_input_url`, `_output_path`, `_duration_seconds`.

Native stub fMP4 preview export.

### `nif_export_fmp4_concat`

Параметры: `_input_paths`, `_output_path`, `_frame_duration_seconds`.

Native stub fMP4 concat.

### `nif_export_fmp4_timelapse_transcode`

Параметры: `_input_paths`, `_output_path`, `_frame_duration_seconds`,
`_max_width`, `_bit_rate`, `_crf`.

Native stub timelapse transcode.

### `nif_export_jpeg`

Параметры: `_input_url`, `_output_path`, `_target_width`.

Native stub JPEG export.

### `nif_segment_index_scan_hour`

Параметры: `_camera_path`, `_hour_key`, `_hour_path`.

Native stub hour scan.

### `nif_segment_index_entry_from_path`

Параметры: `_camera_path`, `_full_path`.

Native stub entry from full path.

### `nif_segment_index_core_entry_from_path`

Параметры: `_camera_path`, `_full_path`.

Native stub core entry from full path.

### `nif_segment_index_core_entry_from_relative`

Параметры: `_relative`.

Native stub core entry from relative path.

### `nif_segment_index_core_parse_segment_filename`

Параметры: `_filename`.

Native stub parse segment filename.

### `nif_segment_index_ranges_from_entries`

Параметры: `_entries`, `_segment_duration`.

Native stub ranges from entries.

### `nif_segment_index_core_ranges_from_entries`

Параметры: `_entries`, `_segment_duration`.

Native stub core ranges from entries.

### `nif_segment_index_infer_entry_durations`

Параметры: `_entries`, `_segment_duration`.

Native stub infer durations.

### `nif_segment_index_core_infer_entry_durations`

Параметры: `_entries`, `_segment_duration`.

Native stub core infer durations.

### `nif_segment_index_resource_new`

Параметры: `_camera_name`, `_dvr_root`, `_segment_duration`.

Native stub new segment-index resource.

### `nif_segment_index_resource_from_entries`

Параметры: `_camera_name`, `_dvr_root`, `_segment_duration`, `_entries`.

Native stub resource from entries.

### `nif_segment_index_resource_apply_relative_paths`

Параметры: `_resource`, `_relative_paths`.

Native stub apply relative paths.

### `nif_segment_index_resource_apply_entries`

Параметры: `_resource`, `_entries`.

Native stub apply entries.

### `nif_segment_index_resource_replace_hour`

Параметры: `_resource`, `_hour_key`, `_relative_paths`.

Native stub replace hour by paths.

### `nif_segment_index_resource_replace_hour_entries`

Параметры: `_resource`, `_hour_key`, `_entries`.

Native stub replace hour by entries.

### `nif_segment_index_resource_live_entries`

Параметры: `_resource`, `_window`.

Native stub live entries.

### `nif_segment_index_resource_live_playlist`

Параметры: `_resource`, `_camera_name`, `_init_ranges`, `_window`,
`_segment_duration`.

Native stub live playlist.

### `nif_segment_index_resource_entries_in_range`

Параметры: `_resource`, `_from_unix`, `_to_unix`.

Native stub entries in range.

### `nif_segment_index_resource_archive_playlist`

Параметры: `_resource`, `_camera_name`, `_init_ranges`, `_from_unix`,
`_to_unix`, `_segment_duration`.

Native stub archive playlist.

### `nif_segment_index_resource_ranges`

Параметры: `_resource`.

Native stub resource ranges.

### `nif_segment_index_resource_latest`

Параметры: `_resource`.

Native stub latest entry.

### `nif_segment_index_resource_snapshot`

Параметры: `_resource`.

Native stub resource snapshot.

### `nif_static_image_fmp4_segment`

Параметры: `_camera_name`, `_source`, `_segment_duration`,
`_base_decode_time_ms`, `_fragment_sequence`.

Native stub static-image fMP4 segment.

### `nif_webrtc_whep_offer`

Параметры: `_camera_name`, `_offer_sdp`, `_video_codec`, `_audio_codec`,
`_udp_port_min`, `_udp_port_max`.

Native stub WHEP offer.

### `nif_webrtc_static_image_whep_offer`

Параметры: `_camera_name`, `_source`, `_offer_sdp`, `_udp_port_min`,
`_udp_port_max`.

Native stub static-image WHEP offer.

### `nif_webrtc_add_ice_candidate`

Параметры: `_camera_name`, `_session_id`, `_candidate`, `_sdp_mid`,
`_sdp_mline_index`, `_username_fragment`.

Native stub ICE candidate.

### `nif_webrtc_close`

Параметры: `_session_id`.

Native stub close WebRTC session.

### `nif_webrtc_sessions`

Параметры: нет.

Native stub list WebRTC sessions.

## Decode helpers

### `get_any_path`

Параметры: `value`, `keys`.

Безопасно проходит по вложенному map path, используя `get_any/2` на каждом
шаге.

### `get_any`

Параметры: `map`, `key`.

Достаёт значение из map по atom key или string key.

### `decode_stats`

Параметры: `stats`.

Декодирует native ingest stats map в публичный atom-key map: counters,
timings, direct archive/write/gateway metrics, modes, flags и metadata.

### `decode_string_map`

Параметры: `map`.

Фильтрует map до string-key/string-value entries.

### `string_key`

Параметры: `key`.

Приводит binary/atom key к непустой строке.

### `decode_int_map`

Параметры: `map`.

Фильтрует map до string-key/non-negative-integer entries.

### `decode_ingest_thread`

Параметры: `thread_tuple`.

Декодирует tuple native ingest thread-а в одноэлементный список map; invalid
tuple превращается в пустой список.

### `decode_metadata`

Параметры: `metadata`.

Декодирует native media metadata в `%{streams: [...], format: %{...}}`.

### `decode_streams`

Параметры: `streams`.

Декодирует список stream metadata и отбрасывает пустые maps.

### `decode_stream`

Параметры: `stream`.

Нормализует один media stream: index, codec type/name, profile, level,
resolution, frame rates, bitrate и sample rate.

### `decode_format`

Параметры: `format`.

Нормализует format metadata; сейчас сохраняет положительный `bit_rate`.

### `get_stat`

Параметры: `stats`, `key`.

Достаёт значение из map по string key или atom key.

### `first_stat`

Параметры: `stats`, `keys`.

Возвращает первое найденное значение из списка возможных ключей.

### `positive_int`

Параметры: `value`.

Оставляет только положительные integer значения, иначе `nil`.

### `non_negative_int`

Параметры: `value`.

Оставляет non-negative integer, иначе `0`.

### `zero_to_nil`

Параметры: `value`.

Положительный integer оставляет как есть, остальные значения превращает в
`nil`.

### `blank_to_nil`

Параметры: `value`.

Trim-ит binary и превращает пустую строку в `nil`; non-binary тоже `nil`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
