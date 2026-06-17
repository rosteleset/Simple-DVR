# `native/sesame_dvr_native/src/license_guard.rs`

Файл: `native/sesame_dvr_native/src/license_guard.rs`.

Native license guard хранит license/anchor state для NIF runtime, проверяет signed license и lease payloads, валидирует protected anchor dynamic library, применяет feature gates и отдаёт policy plans для segment index, HLS playlist, ingest timestamps, MP4 export и WebRTC sample path.

## Сводка по группам

- `JSON helpers`: 11 функций.
- `NIF entrypoints`: 14 функций.
- `anchor runtime/policy`: 29 функций.
- `feature gates`: 5 функций.
- `feature policy hooks`: 6 функций.
- `license state`: 10 функций.
- `other helpers`: 18 функций.
- `signed payload verification`: 18 функций.
- `tests`: 11 функций.
- Всего: 122 функций.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### line 53: `Default for NativeLicenseState::default`
Контекст: `Default for NativeLicenseState`.

Сигнатура: `fn default() -> Self`.

Параметры: `нет`.

Назначение: Default implementation for native license/anchor/plan state.

### line 99: `Default for NativeAnchorState::default`
Контекст: `Default for NativeAnchorState`.

Сигнатура: `fn default() -> Self`.

Параметры: `нет`.

Назначение: Default implementation for native license/anchor/plan state.

### line 171: `Default for IngestTimestampPlan::default`
Контекст: `Default for IngestTimestampPlan`.

Сигнатура: `fn default() -> Self`.

Параметры: `нет`.

Назначение: Default implementation for native license/anchor/plan state.

### line 193: `Default for WebrtcSamplePlan::default`
Контекст: `Default for WebrtcSamplePlan`.

Сигнатура: `fn default() -> Self`.

Параметры: `нет`.

Назначение: Default implementation for native license/anchor/plan state.

### line 306: `require_any`
Контекст: `free`.

Сигнатура: `pub fn require_any(features: &[&str]) -> Result<(), NativeLicenseError>`.

Параметры: `features: &[&str]`.

Назначение: Public license gate: проверяет loaded/valid license, feature flag, stream limit или required anchor перед native feature execution.

### line 315: `require_hls_playlist_if_loaded`
Контекст: `free`.

Сигнатура: `pub fn require_hls_playlist_if_loaded() -> Result<(), NativeLicenseError>`.

Параметры: `нет`.

Назначение: Public license gate: проверяет loaded/valid license, feature flag, stream limit или required anchor перед native feature execution.

### line 325: `require_limit_available`
Контекст: `free`.

Сигнатура: `pub fn require_limit_available(name: &str, used: usize) -> Result<(), NativeLicenseError>`.

Параметры: `name: &str, used: usize`.

Назначение: Public license gate: проверяет loaded/valid license, feature flag, stream limit или required anchor перед native feature execution.

### line 340: `segment_index_finalize_range_durations_us`
Контекст: `free`.

Сигнатура: `pub fn segment_index_finalize_range_durations_us( range_from_unix: &[i64], range_end_unix_us: &[i64], ) -> Result<Option<Vec<u64>>, NativeLicenseError>`.

Параметры: `range_from_unix: &[i64], range_end_unix_us: &[i64],`.

Назначение: Feature-specific policy hook: применяет license/anchor-backed plan к segment index, playlist, ingest timestamps, export или WebRTC samples.

### line 397: `segment_index_normalize_entry_durations_us`
Контекст: `free`.

Сигнатура: `pub fn segment_index_normalize_entry_durations_us( entry_unix: &[i64], entry_duration_us: &[i64], entry_exact: &[u8], segment_duration_us: u64, ) -> Result<Option<Vec<u64>>, NativeLicenseError>`.

Параметры: `entry_unix: &[i64], entry_duration_us: &[i64], entry_exact: &[u8], segment_duration_us: u64,`.

Назначение: Feature-specific policy hook: применяет license/anchor-backed plan к segment index, playlist, ingest timestamps, export или WebRTC samples.

### line 458: `hls_playlist_finalize`
Контекст: `free`.

Сигнатура: `pub fn hls_playlist_finalize(playlist: &str) -> Result<Option<String>, NativeLicenseError>`.

Параметры: `playlist: &str`.

Назначение: Feature-specific policy hook: применяет license/anchor-backed plan к segment index, playlist, ingest timestamps, export или WebRTC samples.

### line 522: `ingest_timestamp_plan`
Контекст: `free`.

Сигнатура: `pub fn ingest_timestamp_plan( camera_name: &str, source: &str, copy_audio: bool, ) -> Result<Option<IngestTimestampPlan>, NativeLicenseError>`.

Параметры: `camera_name: &str, source: &str, copy_audio: bool,`.

Назначение: Feature-specific policy hook: применяет license/anchor-backed plan к segment index, playlist, ingest timestamps, export или WebRTC samples.

### line 599: `mp4_export_timestamp_plan`
Контекст: `free`.

Сигнатура: `pub fn mp4_export_timestamp_plan( input_url: &str, ) -> Result<Option<IngestTimestampPlan>, NativeLicenseError>`.

Параметры: `input_url: &str,`.

Назначение: Feature-specific policy hook: применяет license/anchor-backed plan к segment index, playlist, ingest timestamps, export или WebRTC samples.

### line 605: `webrtc_codec_sample_plan`
Контекст: `free`.

Сигнатура: `pub fn webrtc_codec_sample_plan( camera_name: &str, video_codec: &str, audio_codec: Option<&str>, ) -> Result<Option<WebrtcSamplePlan>, NativeLicenseError>`.

Параметры: `camera_name: &str, video_codec: &str, audio_codec: Option<&str>,`.

Назначение: Feature-specific policy hook: применяет license/anchor-backed plan к segment index, playlist, ingest timestamps, export или WebRTC samples.

### line 685: `anchor_capabilities_json`
Контекст: `free`.

Сигнатура: `fn anchor_capabilities_json() -> Option<String>`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 708: `anchor_challenge_response`
Контекст: `free`.

Сигнатура: `fn anchor_challenge_response( response_fn: AnchorChallengeResponseWriteFn, challenge: &[u8], ) -> Result<String, String>`.

Параметры: `response_fn: AnchorChallengeResponseWriteFn, challenge: &[u8],`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 735: `anchor_handshake_state`
Контекст: `free`.

Сигнатура: `fn anchor_handshake_state( response_fn: AnchorChallengeResponseWriteFn, metadata: &AnchorMetadata, ) -> Result<AnchorHandshakeState, String>`.

Параметры: `response_fn: AnchorChallengeResponseWriteFn, metadata: &AnchorMetadata,`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 751: `anchor_handshake_state_from_anchor_state`
Контекст: `free`.

Сигнатура: `fn anchor_handshake_state_from_anchor_state( response_fn: AnchorChallengeResponseWriteFn, state: &NativeAnchorState, ) -> Result<AnchorHandshakeState, String>`.

Параметры: `response_fn: AnchorChallengeResponseWriteFn, state: &NativeAnchorState,`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 767: `validate_anchor_handshake_response`
Контекст: `free`.

Сигнатура: `fn validate_anchor_handshake_response( response_fn: AnchorChallengeResponseWriteFn, challenge: &[u8], ) -> Result<AnchorHandshakeState, String>`.

Параметры: `response_fn: AnchorChallengeResponseWriteFn, challenge: &[u8],`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 799: `anchor_handshake_challenge`
Контекст: `free`.

Сигнатура: `fn anchor_handshake_challenge( anchor_key_sha256: &str, fingerprint_sha256: &str, activation_id: &str, license_id: &str, build_id: &str, build_channel: &str, policy_id: &str, ) -> Vec<u8>`.

Параметры: `anchor_key_sha256: &str, fingerprint_sha256: &str, activation_id: &str, license_id: &str, build_id: &str, build_channel: &str, policy_id: &str,`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 847: `hex_sha256_text`
Контекст: `free`.

Сигнатура: `fn hex_sha256_text(value: &str) -> bool`.

Параметры: `value: &str`.

Назначение: Hash/hex helper: считает или валидирует SHA-256 hex строки для fingerprints/anchor keys/challenges.

### line 851: `anchor_init_state`
Контекст: `free`.

Сигнатура: `fn anchor_init_state(init_fn: AnchorInitJsonWriteFn) -> Result<AnchorInitState, String>`.

Параметры: `init_fn: AnchorInitJsonWriteFn`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 912: `decode_anchor_init_json`
Контекст: `free`.

Сигнатура: `fn decode_anchor_init_json(init_json: &str) -> Result<AnchorInitState, String>`.

Параметры: `init_json: &str`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 951: `decode_ingest_timestamp_plan_json`
Контекст: `free`.

Сигнатура: `fn decode_ingest_timestamp_plan_json( plan_json: &str, ) -> Result<IngestTimestampPlan, NativeLicenseError>`.

Параметры: `plan_json: &str,`.

Назначение: Внутренний helper native license guard модуля.

### line 1017: `decode_codec_sample_plan_json`
Контекст: `free`.

Сигнатура: `fn decode_codec_sample_plan_json(plan_json: &str) -> Result<WebrtcSamplePlan, NativeLicenseError>`.

Параметры: `plan_json: &str`.

Назначение: Внутренний helper native license guard модуля.

### line 1086: `required_bool_field`
Контекст: `free`.

Сигнатура: `fn required_bool_field(document: &Value, field: &str) -> Result<bool, NativeLicenseError>`.

Параметры: `document: &Value, field: &str`.

Назначение: Внутренний helper native license guard модуля.

### line 1092: `hex_64`
Контекст: `free`.

Сигнатура: `fn hex_64(value: &str) -> bool`.

Параметры: `value: &str`.

Назначение: Hash/hex helper: считает или валидирует SHA-256 hex строки для fingerprints/anchor keys/challenges.

### line 1096: `refresh_anchor_handshake`
Контекст: `free`.

Сигнатура: `fn refresh_anchor_handshake() -> Result<AnchorHandshakeState, String>`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1127: `store_anchor_handshake_result`
Контекст: `free`.

Сигнатура: `fn store_anchor_handshake_result(handshake: &AnchorHandshakeState) -> Result<(), String>`.

Параметры: `handshake: &AnchorHandshakeState`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1140: `store_anchor_handshake_failure`
Контекст: `free`.

Сигнатура: `fn store_anchor_handshake_failure(reason: &str) -> Result<(), String>`.

Параметры: `reason: &str`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1153: `require_any_owned`
Контекст: `free`.

Сигнатура: `fn require_any_owned(features: &[String]) -> Result<(), NativeLicenseError>`.

Параметры: `features: &[String]`.

Назначение: Public license gate: проверяет loaded/valid license, feature flag, stream limit или required anchor перед native feature execution.

### line 1173: `require_loaded_valid_anchor`
Контекст: `free`.

Сигнатура: `fn require_loaded_valid_anchor() -> Result<(), NativeLicenseError>`.

Параметры: `нет`.

Назначение: Public license gate: проверяет loaded/valid license, feature flag, stream limit или required anchor перед native feature execution.

### line 1203: `error_term`
Контекст: `free`.

Сигнатура: `pub fn error_term<'a>(env: Env<'a>, error: NativeLicenseError) -> Term<'a>`.

Параметры: `env: Env<'a>, error: NativeLicenseError`.

Назначение: Error codec helper: переводит `NativeLicenseError` и limit failures в Elixir term/string reason.

### line 1214: `error_string`
Контекст: `free`.

Сигнатура: `pub fn error_string(error: NativeLicenseError) -> String`.

Параметры: `error: NativeLicenseError`.

Назначение: Error codec helper: переводит `NativeLicenseError` и limit failures в Elixir term/string reason.

### line 1227: `limit_error_term`
Контекст: `free`.

Сигнатура: `fn limit_error_term<'a>(env: Env<'a>, name: &str) -> Term<'a>`.

Параметры: `env: Env<'a>, name: &str`.

Назначение: Error codec helper: переводит `NativeLicenseError` и limit failures в Elixir term/string reason.

### line 1235: `limit_error_string`
Контекст: `free`.

Сигнатура: `fn limit_error_string(name: &str) -> String`.

Параметры: `name: &str`.

Назначение: Error codec helper: переводит `NativeLicenseError` и limit failures в Elixir term/string reason.

### line 1243: `license_snapshot`
Контекст: `free`.

Сигнатура: `fn license_snapshot() -> NativeLicenseState`.

Параметры: `нет`.

Назначение: License state helper: строит, нормализует или читает native license state/features/limits из signed payload/lease.

### line 1262: `anchor_snapshot`
Контекст: `free`.

Сигнатура: `fn anchor_snapshot() -> NativeAnchorState`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1294: `anchor_has_challenge_response`
Контекст: `free`.

Сигнатура: `fn anchor_has_challenge_response() -> bool`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1306: `anchor_has_init`
Контекст: `free`.

Сигнатура: `fn anchor_has_init() -> bool`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1314: `anchor_has_segment_index_range_boundary`
Контекст: `free`.

Сигнатура: `fn anchor_has_segment_index_range_boundary() -> bool`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1326: `anchor_has_segment_index_range_batch_boundary`
Контекст: `free`.

Сигнатура: `fn anchor_has_segment_index_range_batch_boundary() -> bool`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1338: `anchor_has_segment_index_normalize_entries_boundary`
Контекст: `free`.

Сигнатура: `fn anchor_has_segment_index_normalize_entries_boundary() -> bool`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1350: `anchor_has_hls_playlist_finalize`
Контекст: `free`.

Сигнатура: `fn anchor_has_hls_playlist_finalize() -> bool`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1362: `anchor_has_ingest_timestamp_plan`
Контекст: `free`.

Сигнатура: `fn anchor_has_ingest_timestamp_plan() -> bool`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1374: `anchor_has_codec_sample_plan`
Контекст: `free`.

Сигнатура: `fn anchor_has_codec_sample_plan() -> bool`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1386: `anchor_has_capabilities`
Контекст: `free`.

Сигнатура: `fn anchor_has_capabilities() -> bool`.

Параметры: `нет`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1398: `append_playlist_tag`
Контекст: `free`.

Сигнатура: `fn append_playlist_tag(playlist: &str, tag: &str) -> String`.

Параметры: `playlist: &str, tag: &str`.

Назначение: Small normalization helper for playlist/license feature names.

### line 1427: `normalize_feature_names`
Контекст: `free`.

Сигнатура: `fn normalize_feature_names(features: Vec<String>) -> Vec<String>`.

Параметры: `features: Vec<String>`.

Назначение: Small normalization helper for playlist/license feature names.

### line 1441: `sha256_hex`
Контекст: `free`.

Сигнатура: `fn sha256_hex(bytes: &[u8]) -> String`.

Параметры: `bytes: &[u8]`.

Назначение: Hash/hex helper: считает или валидирует SHA-256 hex строки для fingerprints/anchor keys/challenges.

### line 1451: `anchor_error_state`
Контекст: `free`.

Сигнатура: `fn anchor_error_state( loaded: bool, path: String, sha256: String, reason: String, ) -> NativeAnchorState`.

Параметры: `loaded: bool, path: String, sha256: String, reason: String,`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1485: `load_anchor_runtime`
Контекст: `free`.

Сигнатура: `fn load_anchor_runtime( path: &str, expected_anchor_key_sha256: Option<&str>, ) -> Result< ( AnchorMetadata, NativeAnchorRuntime, Option<AnchorInitState>, Option<AnchorHandshakeState>, ), String, >`.

Параметры: `path: &str, expected_anchor_key_sha256: Option<&str>,`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1631: `decode_anchor_metadata_json`
Контекст: `free`.

Сигнатура: `fn decode_anchor_metadata_json( metadata_json: &str, abi_version: u32, expected_anchor_key_sha256: Option<&str>, ) -> Result<AnchorMetadata, String>`.

Параметры: `metadata_json: &str, abi_version: u32, expected_anchor_key_sha256: Option<&str>,`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1694: `validate_anchor_policy`
Контекст: `free`.

Сигнатура: `fn validate_anchor_policy(metadata: &AnchorMetadata) -> Result<(), String>`.

Параметры: `metadata: &AnchorMetadata`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1733: `validate_anchor_policy_field`
Контекст: `free`.

Сигнатура: `fn validate_anchor_policy_field( reason: &str, anchor_value: &str, expected_value: &str, case_insensitive: bool, ) -> Result<(), String>`.

Параметры: `reason: &str, anchor_value: &str, expected_value: &str, case_insensitive: bool,`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1759: `store_anchor_state`
Контекст: `free`.

Сигнатура: `fn store_anchor_state(state: NativeAnchorState) -> Result<(), &'static str>`.

Параметры: `state: NativeAnchorState`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1769: `store_anchor_runtime`
Контекст: `free`.

Сигнатура: `fn store_anchor_runtime(runtime: Option<NativeAnchorRuntime>) -> Result<(), &'static str>`.

Параметры: `runtime: Option<NativeAnchorRuntime>`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 1779: `store_license_state`
Контекст: `free`.

Сигнатура: `fn store_license_state(state: NativeLicenseState) -> Result<(), &'static str>`.

Параметры: `state: NativeLicenseState`.

Назначение: License state helper: строит, нормализует или читает native license state/features/limits из signed payload/lease.

### line 1789: `build_license_state`
Контекст: `free`.

Сигнатура: `fn build_license_state( valid: bool, reason: String, license_id: String, features: Vec<String>, limits: HashMap<String, i64>, anchor_required: bool, ) -> NativeLicenseState`.

Параметры: `valid: bool, reason: String, license_id: String, features: Vec<String>, limits: HashMap<String, i64>, anchor_required: bool,`.

Назначение: License state helper: строит, нормализует или читает native license state/features/limits из signed payload/lease.

### line 1808: `build_license_state_with_policy`
Контекст: `free`.

Сигнатура: `fn build_license_state_with_policy( valid: bool, reason: String, license_id: String, features: Vec<String>, limits: HashMap<String, i64>, anchor_required: bool, policy: NativeRuntimePolicy, ) -> NativeLicenseState`.

Параметры: `valid: bool, reason: String, license_id: String, features: Vec<String>, limits: HashMap<String, i64>, anchor_required: bool, policy: NativeRuntimePolicy,`.

Назначение: License state helper: строит, нормализует или читает native license state/features/limits из signed payload/lease.

### line 1838: `non_empty_value`
Контекст: `free`.

Сигнатура: `fn non_empty_value(value: &str) -> Option<String>`.

Параметры: `value: &str`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 1848: `evaluate_signed_license`
Контекст: `free`.

Сигнатура: `fn evaluate_signed_license( license_json: &str, lease_json: &str, fingerprint: &str, now_iso: &str, version_json: &str, public_keyring_json: &str, license_required: bool, lease_required: bool, lease_grace_seconds: i64, anchor_required: bool, ) -> NativeLicenseState`.

Параметры: `license_json: &str, lease_json: &str, fingerprint: &str, now_iso: &str, version_json: &str, public_keyring_json: &str, license_required: bool, lease_required: bool, lease_grace_seconds: i64, anchor_required: bool,`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2032: `evaluate_lease`
Контекст: `free`.

Сигнатура: `fn evaluate_lease( lease_json: &str, lease_required: bool, lease_grace_seconds: i64, license_payload: &Value, license_key_id: Option<&str>, fingerprint: &str, now: OffsetDateTime, version: &Value, keyring: &[NativePublicKeyEntry], ) -> Result<LeaseEvaluation, String>`.

Параметры: `lease_json: &str, lease_required: bool, lease_grace_seconds: i64, license_payload: &Value, license_key_id: Option<&str>, fingerprint: &str, now: OffsetDateTime, version: &Value, keyring: &[NativePublicKeyEntry],`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2069: `verify_license_payload`
Контекст: `free`.

Сигнатура: `fn verify_license_payload( payload: &Value, fingerprint: &str, now: OffsetDateTime, version: &Value, ) -> Result<(), String>`.

Параметры: `payload: &Value, fingerprint: &str, now: OffsetDateTime, version: &Value,`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2080: `verify_lease_payload`
Контекст: `free`.

Сигнатура: `fn verify_lease_payload( payload: &Value, license_payload: &Value, license_key_id: Option<&str>, fingerprint: &str, now: OffsetDateTime, version: &Value, lease_grace_seconds: i64, ) -> Result<LeaseEvaluation, String>`.

Параметры: `payload: &Value, license_payload: &Value, license_key_id: Option<&str>, fingerprint: &str, now: OffsetDateTime, version: &Value, lease_grace_seconds: i64,`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2150: `decode_signed_document`
Контекст: `free`.

Сигнатура: `fn decode_signed_document(raw: &str, kind: &str) -> Result<SignedPayload, String>`.

Параметры: `raw: &str, kind: &str`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2163: `decode_json_document`
Контекст: `free`.

Сигнатура: `fn decode_json_document(raw: &str, reason: &str) -> Result<Value, String>`.

Параметры: `raw: &str, reason: &str`.

Назначение: Внутренний helper native license guard модуля.

### line 2167: `verify_payload_signature`
Контекст: `free`.

Сигнатура: `fn verify_payload_signature( signed_payload: &SignedPayload, keyring: &[NativePublicKeyEntry], now: OffsetDateTime, ) -> Result<(), String>`.

Параметры: `signed_payload: &SignedPayload, keyring: &[NativePublicKeyEntry], now: OffsetDateTime,`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2188: `decode_signature`
Контекст: `free`.

Сигнатура: `fn decode_signature(signature: &str) -> Result<Vec<u8>, String>`.

Параметры: `signature: &str`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2195: `decode_keyring`
Контекст: `free`.

Сигнатура: `fn decode_keyring(raw: &str) -> Result<Vec<NativePublicKeyEntry>, String>`.

Параметры: `raw: &str`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2239: `parse_public_key_pem`
Контекст: `free`.

Сигнатура: `fn parse_public_key_pem(pem: &str) -> Result<RsaPublicKey, String>`.

Параметры: `pem: &str`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2245: `keyring_candidates`
Контекст: `free`.

Сигнатура: `fn keyring_candidates<'a>( keyring: &'a [NativePublicKeyEntry], key_id: Option<&str>, now: OffsetDateTime, ) -> Result<Vec<&'a NativePublicKeyEntry>, String>`.

Параметры: `keyring: &'a [NativePublicKeyEntry], key_id: Option<&str>, now: OffsetDateTime,`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2277: `keyring_entry_matches`
Контекст: `free`.

Сигнатура: `fn keyring_entry_matches(entry: &NativePublicKeyEntry, key_id: Option<&str>) -> bool`.

Параметры: `entry: &NativePublicKeyEntry, key_id: Option<&str>`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2288: `verify_time_window`
Контекст: `free`.

Сигнатура: `fn verify_time_window(payload: &Value, now: OffsetDateTime) -> Result<(), String>`.

Параметры: `payload: &Value, now: OffsetDateTime`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2308: `verify_fingerprint`
Контекст: `free`.

Сигнатура: `fn verify_fingerprint(payload: &Value, fingerprint: &str) -> Result<(), String>`.

Параметры: `payload: &Value, fingerprint: &str`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2325: `verify_artifact_constraints`
Контекст: `free`.

Сигнатура: `fn verify_artifact_constraints(payload: &Value, version: &Value) -> Result<(), String>`.

Параметры: `payload: &Value, version: &Value`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2368: `verify_lease_build_channel`
Контекст: `free`.

Сигнатура: `fn verify_lease_build_channel(payload: &Value, version: &Value) -> Result<(), String>`.

Параметры: `payload: &Value, version: &Value`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2380: `verify_allowed`
Контекст: `free`.

Сигнатура: `fn verify_allowed(field: &str, actual: Option<String>, allowed: Vec<String>) -> Result<(), String>`.

Параметры: `field: &str, actual: Option<String>, allowed: Vec<String>`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2392: `verify_commit_allowed`
Контекст: `free`.

Сигнатура: `fn verify_commit_allowed(actual: Option<String>, allowed: Vec<String>) -> Result<(), String>`.

Параметры: `actual: Option<String>, allowed: Vec<String>`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2410: `verify_expected`
Контекст: `free`.

Сигнатура: `fn verify_expected( field: &str, actual: Option<String>, expected: Option<String>, ) -> Result<(), String>`.

Параметры: `field: &str, actual: Option<String>, expected: Option<String>,`.

Назначение: Signed license verification helper: декодирует JSON/keyring/signature, проверяет RSA signature, lease constraints и validity window.

### line 2425: `parse_datetime`
Контекст: `free`.

Сигнатура: `fn parse_datetime(value: &str) -> Result<OffsetDateTime, String>`.

Параметры: `value: &str`.

Назначение: Внутренний helper native license guard модуля.

### line 2429: `canonical_json`
Контекст: `free`.

Сигнатура: `fn canonical_json(value: &Value) -> Result<Vec<u8>, String>`.

Параметры: `value: &Value`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 2435: `encode_canonical_json_value`
Контекст: `free`.

Сигнатура: `fn encode_canonical_json_value(value: &Value, output: &mut Vec<u8>) -> Result<(), String>`.

Параметры: `value: &Value, output: &mut Vec<u8>`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 2481: `value_field`
Контекст: `free`.

Сигнатура: `fn value_field<'a>(value: &'a Value, field: &str) -> Option<&'a Value>`.

Параметры: `value: &'a Value, field: &str`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 2485: `string_field`
Контекст: `free`.

Сигнатура: `fn string_field(value: &Value, field: &str) -> Option<String>`.

Параметры: `value: &Value, field: &str`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 2491: `string_object_field`
Контекст: `free`.

Сигнатура: `fn string_object_field(value: &Value, field: &str) -> Option<String>`.

Параметры: `value: &Value, field: &str`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 2495: `string_array_object_field`
Контекст: `free`.

Сигнатура: `fn string_array_object_field(value: &Value, field: &str) -> Vec<String>`.

Параметры: `value: &Value, field: &str`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 2508: `string_list_field`
Контекст: `free`.

Сигнатура: `fn string_list_field(value: &Value, plural_field: &str, singular_field: &str) -> Vec<String>`.

Параметры: `value: &Value, plural_field: &str, singular_field: &str`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 2520: `version_string`
Контекст: `free`.

Сигнатура: `fn version_string(version: &Value, path: &[&str]) -> Option<String>`.

Параметры: `version: &Value, path: &[&str]`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 2530: `license_id`
Контекст: `free`.

Сигнатура: `fn license_id(payload: &Value) -> String`.

Параметры: `payload: &Value`.

Назначение: License state helper: строит, нормализует или читает native license state/features/limits из signed payload/lease.

### line 2534: `license_fingerprints`
Контекст: `free`.

Сигнатура: `fn license_fingerprints(payload: &Value) -> Vec<String>`.

Параметры: `payload: &Value`.

Назначение: License state helper: строит, нормализует или читает native license state/features/limits из signed payload/lease.

### line 2546: `lease_features`
Контекст: `free`.

Сигнатура: `fn lease_features(payload: &Value) -> Option<Vec<String>>`.

Параметры: `payload: &Value`.

Назначение: License state helper: строит, нормализует или читает native license state/features/limits из signed payload/lease.

### line 2550: `lease_limits`
Контекст: `free`.

Сигнатура: `fn lease_limits(payload: &Value) -> Option<HashMap<String, i64>>`.

Параметры: `payload: &Value`.

Назначение: License state helper: строит, нормализует или читает native license state/features/limits из signed payload/lease.

### line 2554: `feature_names`
Контекст: `free`.

Сигнатура: `fn feature_names(value: Option<&Value>) -> Vec<String>`.

Параметры: `value: Option<&Value>`.

Назначение: License state helper: строит, нормализует или читает native license state/features/limits из signed payload/lease.

### line 2578: `limit_values`
Контекст: `free`.

Сигнатура: `fn limit_values(value: Option<&Value>) -> HashMap<String, i64>`.

Параметры: `value: Option<&Value>`.

Назначение: License state helper: строит, нормализует или читает native license state/features/limits из signed payload/lease.

### line 2592: `integer_value`
Контекст: `free`.

Сигнатура: `fn integer_value(value: &Value) -> Option<i64>`.

Параметры: `value: &Value`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 2600: `json_truthy`
Контекст: `free`.

Сигнатура: `fn json_truthy(value: &Value) -> bool`.

Параметры: `value: &Value`.

Назначение: JSON field/canonicalization helper: достаёт typed fields или строит canonical JSON bytes для signature verification.

### line 2610: `nif_license_load_json`
Контекст: `free`.

Сигнатура: `fn nif_license_load_json<'a>( env: Env<'a>, license_json: String, lease_json: String, fingerprint: String, now_iso: String, version_json: String, public_keyring_json: String, license_required: bool, lease_required: bool, lease_grace_seconds: i64, anchor_required: bool, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, license_json: String, lease_json: String, fingerprint: String, now_iso: String, version_json: String, public_keyring_json: String, license_required: bool, lease_required: bool, lease_grace_seconds: i64, anchor_required: bool,`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2643: `nif_license_load`
Контекст: `free`.

Сигнатура: `fn nif_license_load<'a>( env: Env<'a>, valid: bool, reason: String, license_id: String, features: Vec<String>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, valid: bool, reason: String, license_id: String, features: Vec<String>,`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2659: `nif_license_load_guard`
Контекст: `free`.

Сигнатура: `fn nif_license_load_guard<'a>( env: Env<'a>, valid: bool, reason: String, license_id: String, features: Vec<String>, anchor_required: bool, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, valid: bool, reason: String, license_id: String, features: Vec<String>, anchor_required: bool,`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2683: `nif_license_clear`
Контекст: `free`.

Сигнатура: `fn nif_license_clear<'a>(env: Env<'a>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2694: `nif_license_status`
Контекст: `free`.

Сигнатура: `fn nif_license_status<'a>(env: Env<'a>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2707: `nif_license_require_any_feature`
Контекст: `free`.

Сигнатура: `fn nif_license_require_any_feature<'a>(env: Env<'a>, features: Vec<String>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, features: Vec<String>`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2715: `nif_license_require_limit_available`
Контекст: `free`.

Сигнатура: `fn nif_license_require_limit_available<'a>( env: Env<'a>, name: String, used: u64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, name: String, used: u64,`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2727: `nif_license_capabilities`
Контекст: `free`.

Сигнатура: `fn nif_license_capabilities<'a>(env: Env<'a>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2735: `nif_anchor_load`
Контекст: `free`.

Сигнатура: `fn nif_anchor_load<'a>(env: Env<'a>, path: String, expected_sha256: String) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, path: String, expected_sha256: String`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2740: `nif_anchor_load_with_key`
Контекст: `free`.

Сигнатура: `fn nif_anchor_load_with_key<'a>( env: Env<'a>, path: String, expected_sha256: String, expected_anchor_key_sha256: String, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, path: String, expected_sha256: String, expected_anchor_key_sha256: String,`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2749: `anchor_load_impl`
Контекст: `free`.

Сигнатура: `fn anchor_load_impl<'a>( env: Env<'a>, path: String, expected_sha256: String, expected_anchor_key_sha256: String, require_metadata: bool, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, path: String, expected_sha256: String, expected_anchor_key_sha256: String, require_metadata: bool,`.

Назначение: Anchor runtime helper: загружает protected anchor, читает metadata/capabilities, выполняет handshake/init и сохраняет anchor state.

### line 2918: `nif_anchor_clear`
Контекст: `free`.

Сигнатура: `fn nif_anchor_clear<'a>(env: Env<'a>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2928: `nif_anchor_refresh_handshake`
Контекст: `free`.

Сигнатура: `fn nif_anchor_refresh_handshake<'a>(env: Env<'a>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2936: `nif_anchor_status`
Контекст: `free`.

Сигнатура: `fn nif_anchor_status<'a>(env: Env<'a>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 2989: `nif_hls_playlist_finalize`
Контекст: `free`.

Сигнатура: `fn nif_hls_playlist_finalize<'a>(env: Env<'a>, playlist: String) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, playlist: String`.

Назначение: Rustler NIF entrypoint: принимает license/anchor input из Elixir, обновляет native state или возвращает status/error term.

### line 3017: `tests::signed_license_load_accepts_valid_payload`
Контекст: `tests`.

Сигнатура: `fn signed_license_load_accepts_valid_payload()`.

Параметры: `нет`.

Назначение: Unit-тест native license/anchor policy: проверяет подпись, fingerprint, anchor metadata/init или HLS finalize behavior.

### line 3055: `tests::signed_license_load_rejects_tampered_payload`
Контекст: `tests`.

Сигнатура: `fn signed_license_load_rejects_tampered_payload()`.

Параметры: `нет`.

Назначение: Unit-тест native license/anchor policy: проверяет подпись, fingerprint, anchor metadata/init или HLS finalize behavior.

### line 3088: `tests::signed_license_load_rejects_expired_payload`
Контекст: `tests`.

Сигнатура: `fn signed_license_load_rejects_expired_payload()`.

Параметры: `нет`.

Назначение: Unit-тест native license/anchor policy: проверяет подпись, fingerprint, anchor metadata/init или HLS finalize behavior.

### line 3118: `tests::signed_license_load_rejects_fingerprint_mismatch`
Контекст: `tests`.

Сигнатура: `fn signed_license_load_rejects_fingerprint_mismatch()`.

Параметры: `нет`.

Назначение: Unit-тест native license/anchor policy: проверяет подпись, fingerprint, anchor metadata/init или HLS finalize behavior.

### line 3148: `tests::anchor_metadata_accepts_expected_key_sha256`
Контекст: `tests`.

Сигнатура: `fn anchor_metadata_accepts_expected_key_sha256()`.

Параметры: `нет`.

Назначение: Unit-тест native license/anchor policy: проверяет подпись, fingerprint, anchor metadata/init или HLS finalize behavior.

### line 3169: `tests::anchor_metadata_rejects_key_sha256_mismatch`
Контекст: `tests`.

Сигнатура: `fn anchor_metadata_rejects_key_sha256_mismatch()`.

Параметры: `нет`.

Назначение: Unit-тест native license/anchor policy: проверяет подпись, fingerprint, anchor metadata/init или HLS finalize behavior.

### line 3186: `tests::anchor_metadata_rejects_development_key_when_pinned`
Контекст: `tests`.

Сигнатура: `fn anchor_metadata_rejects_development_key_when_pinned()`.

Параметры: `нет`.

Назначение: Unit-тест native license/anchor policy: проверяет подпись, fingerprint, anchor metadata/init или HLS finalize behavior.

### line 3204: `tests::anchor_init_json_requires_ok_plan_key`
Контекст: `tests`.

Сигнатура: `fn anchor_init_json_requires_ok_plan_key()`.

Параметры: `нет`.

Назначение: Unit-тест native license/anchor policy: проверяет подпись, fingerprint, anchor metadata/init или HLS finalize behavior.

### line 3224: `tests::anchor_init_json_rejects_anchor_reason`
Контекст: `tests`.

Сигнатура: `fn anchor_init_json_rejects_anchor_reason()`.

Параметры: `нет`.

Назначение: Unit-тест native license/anchor policy: проверяет подпись, fingerprint, anchor metadata/init или HLS finalize behavior.

### line 3241: `tests::hls_playlist_anchor_tag_is_inserted_before_endlist`
Контекст: `tests`.

Сигнатура: `fn hls_playlist_anchor_tag_is_inserted_before_endlist()`.

Параметры: `нет`.

Назначение: Unit-тест native license/anchor policy: проверяет подпись, fingerprint, anchor metadata/init или HLS finalize behavior.

### line 3254: `tests::signed_license_fixture`
Контекст: `tests`.

Сигнатура: `fn signed_license_fixture(payload: Value) -> SignedLicenseFixture`.

Параметры: `payload: Value`.

Назначение: Вспомогательный test fixture builder для signed license payloads.
