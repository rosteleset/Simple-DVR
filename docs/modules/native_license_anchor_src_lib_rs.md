# `native/license_anchor/src/lib.rs`

Файл: `native/license_anchor/src/lib.rs`.

Protected license anchor dynamic library. Экспортирует C ABI для license metadata, HMAC challenge-response, capabilities/init JSON, segment-index duration normalization, HLS playlist anchor tag и ingest/WebRTC policy plans. Загружается runtime-модулем `native/sesame_dvr_native/src/license_guard.rs`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### line 37: `sesame_anchor_abi_version`
Контекст: `free`.

Сигнатура: `pub extern "C" fn sesame_anchor_abi_version() -> u32`.

Параметры: `нет`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 42: `sesame_anchor_metadata_json_write`
Контекст: `free`.

Сигнатура: `pub unsafe extern "C" fn sesame_anchor_metadata_json_write( out_ptr: *mut c_uchar, out_len: usize, ) -> usize`.

Параметры: `out_ptr: *mut c_uchar, out_len: usize,`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 50: `sesame_anchor_challenge_response_write`
Контекст: `free`.

Сигнатура: `pub unsafe extern "C" fn sesame_anchor_challenge_response_write( challenge_ptr: *const c_uchar, challenge_len: usize, out_ptr: *mut c_uchar, out_len: usize, ) -> usize`.

Параметры: `challenge_ptr: *const c_uchar, challenge_len: usize, out_ptr: *mut c_uchar, out_len: usize,`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 67: `sesame_anchor_capabilities_json_write`
Контекст: `free`.

Сигнатура: `pub unsafe extern "C" fn sesame_anchor_capabilities_json_write( out_ptr: *mut c_uchar, out_len: usize, ) -> usize`.

Параметры: `out_ptr: *mut c_uchar, out_len: usize,`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 75: `sesame_anchor_init_json_write`
Контекст: `free`.

Сигнатура: `pub unsafe extern "C" fn sesame_anchor_init_json_write( fingerprint_sha256_ptr: *const c_uchar, fingerprint_sha256_len: usize, activation_id_ptr: *const c_uchar, activation_id_len: usize, license_id_ptr: *const c_uchar, license_id_len: usize, build_id_ptr: *const c_uchar, build_id_len: usize, build_channel_ptr: *const c_uchar, build_channel_len: usize, out_ptr: *mut c_uchar, out_len: usize, ) -> usize`.

Параметры: `fingerprint_sha256_ptr: *const c_uchar, fingerprint_sha256_len: usize, activation_id_ptr: *const c_uchar, activation_id_len: usize, license_id_ptr: *const c_uchar, license_id_len: usize, build_id_ptr: *const c_uchar, build_id_len: usize, build_channel_ptr: *const c_uchar, build_channel_len: usize, out_ptr: *mut c_uchar, out_len: usize,`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 107: `sesame_anchor_segment_index_finalize_range_duration_us`
Контекст: `free`.

Сигнатура: `pub extern "C" fn sesame_anchor_segment_index_finalize_range_duration_us( range_from_unix: i64, range_end_unix_us: i64, ) -> u64`.

Параметры: `range_from_unix: i64, range_end_unix_us: i64,`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 115: `sesame_anchor_segment_index_finalize_range_durations_us`
Контекст: `free`.

Сигнатура: `pub unsafe extern "C" fn sesame_anchor_segment_index_finalize_range_durations_us( range_from_unix_ptr: *const i64, range_end_unix_us_ptr: *const i64, out_duration_us_ptr: *mut u64, count: usize, ) -> usize`.

Параметры: `range_from_unix_ptr: *const i64, range_end_unix_us_ptr: *const i64, out_duration_us_ptr: *mut u64, count: usize,`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 145: `sesame_anchor_segment_index_normalize_entry_durations_us`
Контекст: `free`.

Сигнатура: `pub unsafe extern "C" fn sesame_anchor_segment_index_normalize_entry_durations_us( entry_unix_ptr: *const i64, entry_duration_us_ptr: *const i64, entry_exact_ptr: *const u8, out_duration_us_ptr: *mut u64, count: usize, segment_duration_us: u64, ) -> usize`.

Параметры: `entry_unix_ptr: *const i64, entry_duration_us_ptr: *const i64, entry_exact_ptr: *const u8, out_duration_us_ptr: *mut u64, count: usize, segment_duration_us: u64,`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 181: `sesame_anchor_hls_playlist_tag_write`
Контекст: `free`.

Сигнатура: `pub unsafe extern "C" fn sesame_anchor_hls_playlist_tag_write( playlist_ptr: *const c_uchar, playlist_len: usize, out_ptr: *mut c_uchar, out_len: usize, ) -> usize`.

Параметры: `playlist_ptr: *const c_uchar, playlist_len: usize, out_ptr: *mut c_uchar, out_len: usize,`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 198: `sesame_anchor_ingest_timestamp_plan_json_write`
Контекст: `free`.

Сигнатура: `pub unsafe extern "C" fn sesame_anchor_ingest_timestamp_plan_json_write( camera_name_ptr: *const c_uchar, camera_name_len: usize, source_ptr: *const c_uchar, source_len: usize, copy_audio: u8, out_ptr: *mut c_uchar, out_len: usize, ) -> usize`.

Параметры: `camera_name_ptr: *const c_uchar, camera_name_len: usize, source_ptr: *const c_uchar, source_len: usize, copy_audio: u8, out_ptr: *mut c_uchar, out_len: usize,`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 215: `sesame_anchor_codec_sample_plan_json_write`
Контекст: `free`.

Сигнатура: `pub unsafe extern "C" fn sesame_anchor_codec_sample_plan_json_write( camera_name_ptr: *const c_uchar, camera_name_len: usize, video_codec_ptr: *const c_uchar, video_codec_len: usize, audio_codec_ptr: *const c_uchar, audio_codec_len: usize, out_ptr: *mut c_uchar, out_len: usize, ) -> usize`.

Параметры: `camera_name_ptr: *const c_uchar, camera_name_len: usize, video_codec_ptr: *const c_uchar, video_codec_len: usize, audio_codec_ptr: *const c_uchar, audio_codec_len: usize, out_ptr: *mut c_uchar, out_len: usize,`.

Назначение: Exported C ABI function: вызывается `license_guard` через `libloading` для metadata, challenge-response, capabilities, init, segment-index, HLS или policy plan операции.

### line 233: `finalize_range_duration_us`
Контекст: `free`.

Сигнатура: `fn finalize_range_duration_us(range_from_unix: i64, range_end_unix_us: i64) -> u64`.

Параметры: `range_from_unix: i64, range_end_unix_us: i64`.

Назначение: Segment-index duration helper: финализирует/нормализует duration в микросекундах для protected range/entry calculations.

### line 245: `normalize_entry_durations_us`
Контекст: `free`.

Сигнатура: `fn normalize_entry_durations_us( entry_unix: &[i64], entry_duration_us: &[i64], entry_exact: &[u8], segment_duration_us: u64, ) -> Vec<u64>`.

Параметры: `entry_unix: &[i64], entry_duration_us: &[i64], entry_exact: &[u8], segment_duration_us: u64,`.

Назначение: Segment-index duration helper: финализирует/нормализует duration в микросекундах для protected range/entry calculations.

### line 276: `expected_entry_duration_us`
Контекст: `free`.

Сигнатура: `fn expected_entry_duration_us(entry_unix: &[i64], segment_duration_us: u64) -> u64`.

Параметры: `entry_unix: &[i64], segment_duration_us: u64`.

Назначение: Segment-index duration helper: финализирует/нормализует duration в микросекундах для protected range/entry calculations.

### line 300: `positive_duration_us`
Контекст: `free`.

Сигнатура: `fn positive_duration_us(duration_us: i64) -> Option<u64>`.

Параметры: `duration_us: i64`.

Назначение: Segment-index duration helper: финализирует/нормализует duration в микросекундах для protected range/entry calculations.

### line 304: `hls_playlist_anchor_tag`
Контекст: `free`.

Сигнатура: `fn hls_playlist_anchor_tag(playlist: &[u8]) -> String`.

Параметры: `playlist: &[u8]`.

Назначение: HLS playlist helper: формирует anchor tag для вставки в playlist.

### line 330: `ingest_timestamp_plan_json`
Контекст: `free`.

Сигнатура: `fn ingest_timestamp_plan_json(camera_name: &str, source: &str, copy_audio: bool) -> String`.

Параметры: `camera_name: &str, source: &str, copy_audio: bool`.

Назначение: Policy/init helper: строит JSON plan key и проверяет runtime metadata против anchor policy.

### line 345: `ingest_timestamp_plan_key`
Контекст: `free`.

Сигнатура: `fn ingest_timestamp_plan_key(camera_name: &str, source: &str, copy_audio: bool) -> String`.

Параметры: `camera_name: &str, source: &str, copy_audio: bool`.

Назначение: Policy/init helper: строит JSON plan key и проверяет runtime metadata против anchor policy.

### line 376: `codec_sample_plan_json`
Контекст: `free`.

Сигнатура: `fn codec_sample_plan_json(camera_name: &str, video_codec: &str, audio_codec: &str) -> String`.

Параметры: `camera_name: &str, video_codec: &str, audio_codec: &str`.

Назначение: Policy/init helper: строит JSON plan key и проверяет runtime metadata против anchor policy.

### line 390: `codec_sample_plan_key`
Контекст: `free`.

Сигнатура: `fn codec_sample_plan_key(camera_name: &str, video_codec: &str, audio_codec: &str) -> String`.

Параметры: `camera_name: &str, video_codec: &str, audio_codec: &str`.

Назначение: Policy/init helper: строит JSON plan key и проверяет runtime metadata против anchor policy.

### line 417: `anchor_challenge_response`
Контекст: `free`.

Сигнатура: `fn anchor_challenge_response(challenge: &[u8]) -> String`.

Параметры: `challenge: &[u8]`.

Назначение: Anchor secret/handshake helper: восстанавливает secret, строит domain-separated challenge message и HMAC-SHA256 response.

### line 426: `write_buffer`
Контекст: `free`.

Сигнатура: `unsafe fn write_buffer(bytes: &[u8], out_ptr: *mut c_uchar, out_len: usize) -> usize`.

Параметры: `bytes: &[u8], out_ptr: *mut c_uchar, out_len: usize`.

Назначение: C ABI buffer helper: безопасно читает input pointer или пишет JSON/tag bytes в caller-provided buffer с required length semantics.

### line 435: `metadata_json`
Контекст: `free`.

Сигнатура: `fn metadata_json() -> String`.

Параметры: `нет`.

Назначение: JSON serialization helper для anchor metadata/capabilities/init/policy payloads.

### line 465: `capabilities_json`
Контекст: `free`.

Сигнатура: `fn capabilities_json() -> String`.

Параметры: `нет`.

Назначение: JSON serialization helper для anchor metadata/capabilities/init/policy payloads.

### line 483: `init_json`
Контекст: `free`.

Сигнатура: `fn init_json( fingerprint_sha256: &str, activation_id: &str, license_id: &str, build_id: &str, build_channel: &str, ) -> String`.

Параметры: `fingerprint_sha256: &str, activation_id: &str, license_id: &str, build_id: &str, build_channel: &str,`.

Назначение: Policy/init helper: строит JSON plan key и проверяет runtime metadata против anchor policy.

### line 532: `init_mismatch_reason`
Контекст: `free`.

Сигнатура: `fn init_mismatch_reason( fingerprint_sha256: &str, activation_id: &str, license_id: &str, build_id: &str, build_channel: &str, ) -> Option<&'static str>`.

Параметры: `fingerprint_sha256: &str, activation_id: &str, license_id: &str, build_id: &str, build_channel: &str,`.

Назначение: Policy/init helper: строит JSON plan key и проверяет runtime metadata против anchor policy.

### line 558: `matches_policy`
Контекст: `free`.

Сигнатура: `fn matches_policy(anchor_value: &str, runtime_value: &str, case_insensitive: bool) -> bool`.

Параметры: `anchor_value: &str, runtime_value: &str, case_insensitive: bool`.

Назначение: Policy/init helper: строит JSON plan key и проверяет runtime metadata против anchor policy.

### line 570: `anchor_init_plan_key`
Контекст: `free`.

Сигнатура: `fn anchor_init_plan_key( fingerprint_sha256: &str, activation_id: &str, license_id: &str, build_id: &str, build_channel: &str, ) -> String`.

Параметры: `fingerprint_sha256: &str, activation_id: &str, license_id: &str, build_id: &str, build_channel: &str,`.

Назначение: Policy/init helper: строит JSON plan key и проверяет runtime metadata против anchor policy.

### line 607: `anchor_secret_sha256`
Контекст: `free`.

Сигнатура: `fn anchor_secret_sha256() -> String`.

Параметры: `нет`.

Назначение: Anchor secret/handshake helper: восстанавливает secret, строит domain-separated challenge message и HMAC-SHA256 response.

### line 611: `json_escape`
Контекст: `free`.

Сигнатура: `fn json_escape(value: &str) -> String`.

Параметры: `value: &str`.

Назначение: JSON serialization helper для anchor metadata/capabilities/init/policy payloads.

### line 628: `anchor_secret_bytes`
Контекст: `free`.

Сигнатура: `fn anchor_secret_bytes() -> Vec<u8>`.

Параметры: `нет`.

Назначение: Anchor secret/handshake helper: восстанавливает secret, строит domain-separated challenge message и HMAC-SHA256 response.

### line 636: `uses_development_secret`
Контекст: `free`.

Сигнатура: `fn uses_development_secret() -> bool`.

Параметры: `нет`.

Назначение: Anchor secret/handshake helper: восстанавливает secret, строит domain-separated challenge message и HMAC-SHA256 response.

### line 640: `read_string`
Контекст: `free`.

Сигнатура: `unsafe fn read_string(ptr: *const c_uchar, len: usize) -> String`.

Параметры: `ptr: *const c_uchar, len: usize`.

Назначение: C ABI buffer helper: безопасно читает input pointer или пишет JSON/tag bytes в caller-provided buffer с required length semantics.

### line 648: `hex_encode`
Контекст: `free`.

Сигнатура: `fn hex_encode(bytes: &[u8]) -> String`.

Параметры: `bytes: &[u8]`.

Назначение: Utility helper для hex output или development-secret flag.

### line 659: `challenge_message`
Контекст: `free`.

Сигнатура: `fn challenge_message(challenge: &[u8]) -> Vec<u8>`.

Параметры: `challenge: &[u8]`.

Назначение: Anchor secret/handshake helper: восстанавливает secret, строит domain-separated challenge message и HMAC-SHA256 response.

### line 681: `test_hmac_sha256`
Контекст: `free`.

Сигнатура: `fn test_hmac_sha256(secret: &[u8], message: &[u8]) -> String`.

Параметры: `secret: &[u8], message: &[u8]`.

Назначение: Anchor secret/handshake helper: восстанавливает secret, строит domain-separated challenge message и HMAC-SHA256 response.

### line 692: `tests::metadata_uses_stable_abi_schema`
Контекст: `tests`.

Сигнатура: `fn metadata_uses_stable_abi_schema()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 702: `tests::metadata_write_reports_required_length_for_small_buffer`
Контекст: `tests`.

Сигнатура: `fn metadata_write_reports_required_length_for_small_buffer()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 711: `tests::metadata_write_copies_json_when_buffer_is_large_enough`
Контекст: `tests`.

Сигнатура: `fn metadata_write_copies_json_when_buffer_is_large_enough()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 722: `tests::challenge_response_changes_with_challenge`
Контекст: `tests`.

Сигнатура: `fn challenge_response_changes_with_challenge()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 732: `tests::challenge_response_is_hmac_sha256_over_domain_separated_message`
Контекст: `tests`.

Сигнатура: `fn challenge_response_is_hmac_sha256_over_domain_separated_message()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 740: `tests::capabilities_json_reports_functional_boundaries`
Контекст: `tests`.

Сигнатура: `fn capabilities_json_reports_functional_boundaries()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 758: `tests::init_json_reports_startup_plan_key`
Контекст: `tests`.

Сигнатура: `fn init_json_reports_startup_plan_key()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 801: `tests::policy_matching_rejects_non_empty_mismatch`
Контекст: `tests`.

Сигнатура: `fn policy_matching_rejects_non_empty_mismatch()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 808: `tests::segment_index_range_duration_is_finalized_in_anchor`
Контекст: `tests`.

Сигнатура: `fn segment_index_range_duration_is_finalized_in_anchor()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 823: `tests::segment_index_range_durations_are_finalized_in_one_batch`
Контекст: `tests`.

Сигнатура: `fn segment_index_range_durations_are_finalized_in_one_batch()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 842: `tests::segment_index_entry_durations_are_normalized_in_one_batch`
Контекст: `tests`.

Сигнатура: `fn segment_index_entry_durations_are_normalized_in_one_batch()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 864: `tests::hls_playlist_tag_is_written_in_one_call`
Контекст: `tests`.

Сигнатура: `fn hls_playlist_tag_is_written_in_one_call()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 892: `tests::ingest_timestamp_plan_is_session_scoped`
Контекст: `tests`.

Сигнатура: `fn ingest_timestamp_plan_is_session_scoped()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 931: `tests::codec_sample_plan_is_session_scoped`
Контекст: `tests`.

Сигнатура: `fn codec_sample_plan_is_session_scoped()`.

Параметры: `нет`.

Назначение: Unit-тест license anchor/build logic: проверяет metadata, buffer ABI, HMAC, policy plans или segment duration helpers.

### line 971: `tests::challenge_response_for`
Контекст: `tests`.

Сигнатура: `fn challenge_response_for(challenge: &[u8]) -> String`.

Параметры: `challenge: &[u8]`.

Назначение: Вспомогательный test helper для license anchor checks.
