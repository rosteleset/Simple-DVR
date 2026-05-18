use base64::{engine::general_purpose, Engine as _};
use libloading::{Library, Symbol};
use once_cell::sync::Lazy;
use rsa::pkcs1::DecodeRsaPublicKey;
use rsa::pkcs1v15::{Signature as RsaPkcs1v15Signature, VerifyingKey};
use rsa::pkcs8::DecodePublicKey;
use rsa::signature::Verifier;
use rsa::RsaPublicKey;
use rustler::{Encoder, Env, NifResult, Term};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::ffi::c_uchar;
use std::fs;
use std::ptr;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};
use time::format_description::well_known::Rfc3339;
use time::{Duration, OffsetDateTime};

mod atoms {
    rustler::atoms! {
        ok,
        error,
        feature_disabled,
        max_streams_exceeded
    }
}

const ANCHOR_ABI_VERSION: u32 = 1;
const ANCHOR_SCHEMA: &str = "sesame-dvr-license-anchor-v1";
const ANCHOR_INIT_SCHEMA: &str = "sesame-dvr-license-anchor-init-v1";
const ANCHOR_INGEST_TIMESTAMP_PLAN_SCHEMA: &str = "sesame-dvr-anchor-ingest-timestamp-plan-v1";
const ANCHOR_CODEC_SAMPLE_PLAN_SCHEMA: &str = "sesame-dvr-anchor-codec-sample-plan-v1";
const MAX_ANCHOR_METADATA_BYTES: usize = 64 * 1024;

#[derive(Clone)]
struct NativeLicenseState {
    loaded: bool,
    valid: bool,
    reason: String,
    license_id: String,
    features: Vec<String>,
    limits: HashMap<String, i64>,
    anchor_required: bool,
    fingerprint_sha256: String,
    activation_id: String,
    build_id: String,
    build_channel: String,
}

impl Default for NativeLicenseState {
    fn default() -> Self {
        Self {
            loaded: false,
            valid: false,
            reason: "license_not_loaded".to_string(),
            license_id: String::new(),
            features: Vec::new(),
            limits: HashMap::new(),
            anchor_required: false,
            fingerprint_sha256: String::new(),
            activation_id: String::new(),
            build_id: String::new(),
            build_channel: String::new(),
        }
    }
}

#[derive(Clone)]
struct NativeAnchorState {
    loaded: bool,
    valid: bool,
    reason: String,
    path: String,
    sha256: String,
    abi_version: Option<u32>,
    handshake: String,
    anchor_key_sha256: String,
    fingerprint_sha256: String,
    activation_id: String,
    license_id: String,
    build_id: String,
    build_channel: String,
    policy_id: String,
    development_key: bool,
    init_ok: bool,
    init_reason: String,
    init_plan_key: String,
    init_json: String,
    handshake_ok: bool,
    handshake_reason: String,
    handshake_challenge_sha256: String,
    handshake_response_sha256: String,
    metadata_json: String,
}

impl Default for NativeAnchorState {
    fn default() -> Self {
        Self {
            loaded: false,
            valid: false,
            reason: "anchor_not_loaded".to_string(),
            path: String::new(),
            sha256: String::new(),
            abi_version: None,
            handshake: String::new(),
            anchor_key_sha256: String::new(),
            fingerprint_sha256: String::new(),
            activation_id: String::new(),
            license_id: String::new(),
            build_id: String::new(),
            build_channel: String::new(),
            policy_id: String::new(),
            development_key: false,
            init_ok: false,
            init_reason: String::new(),
            init_plan_key: String::new(),
            init_json: String::new(),
            handshake_ok: false,
            handshake_reason: String::new(),
            handshake_challenge_sha256: String::new(),
            handshake_response_sha256: String::new(),
            metadata_json: String::new(),
        }
    }
}

#[derive(Debug)]
struct AnchorMetadata {
    abi_version: u32,
    handshake: String,
    anchor_key_sha256: String,
    fingerprint_sha256: String,
    activation_id: String,
    license_id: String,
    build_id: String,
    build_channel: String,
    policy_id: String,
    development_key: bool,
    raw_json: String,
}

#[derive(Debug, Clone, Default)]
struct AnchorInitState {
    ok: bool,
    reason: String,
    plan_key: String,
    raw_json: String,
}

#[derive(Debug, Clone, Default)]
struct AnchorHandshakeState {
    ok: bool,
    reason: String,
    challenge_sha256: String,
    response_sha256: String,
}

#[derive(Debug, Clone)]
pub struct IngestTimestampPlan {
    pub plan_key: String,
    pub anchor_backed: bool,
    pub timestamp_normalize: bool,
    pub rtp_wrap: bool,
    pub monotonic_dts: bool,
    pub pts_clamp: bool,
}

impl Default for IngestTimestampPlan {
    fn default() -> Self {
        Self {
            plan_key: "default".to_string(),
            anchor_backed: false,
            timestamp_normalize: true,
            rtp_wrap: true,
            monotonic_dts: true,
            pts_clamp: true,
        }
    }
}

#[derive(Debug, Clone)]
pub struct WebrtcSamplePlan {
    pub plan_key: String,
    pub anchor_backed: bool,
    pub write_video_samples: bool,
    pub write_audio_samples: bool,
    pub fallback_duration_ms: u64,
}

impl Default for WebrtcSamplePlan {
    fn default() -> Self {
        Self {
            plan_key: "default".to_string(),
            anchor_backed: false,
            write_video_samples: true,
            write_audio_samples: true,
            fallback_duration_ms: 33,
        }
    }
}

#[derive(Clone, Default)]
struct NativeRuntimePolicy {
    fingerprint_sha256: String,
    activation_id: String,
    build_id: String,
    build_channel: String,
}

type AnchorAbiVersionFn = unsafe extern "C" fn() -> u32;
type AnchorMetadataJsonWriteFn = unsafe extern "C" fn(*mut c_uchar, usize) -> usize;
type AnchorCapabilitiesJsonWriteFn = unsafe extern "C" fn(*mut c_uchar, usize) -> usize;
type AnchorChallengeResponseWriteFn =
    unsafe extern "C" fn(*const c_uchar, usize, *mut c_uchar, usize) -> usize;
type AnchorInitJsonWriteFn = unsafe extern "C" fn(
    *const c_uchar,
    usize,
    *const c_uchar,
    usize,
    *const c_uchar,
    usize,
    *const c_uchar,
    usize,
    *const c_uchar,
    usize,
    *mut c_uchar,
    usize,
) -> usize;
type AnchorSegmentIndexFinalizeRangeDurationUsFn = unsafe extern "C" fn(i64, i64) -> u64;
type AnchorSegmentIndexFinalizeRangeDurationsUsFn =
    unsafe extern "C" fn(*const i64, *const i64, *mut u64, usize) -> usize;
type AnchorSegmentIndexNormalizeEntryDurationsUsFn =
    unsafe extern "C" fn(*const i64, *const i64, *const u8, *mut u64, usize, u64) -> usize;
type AnchorHlsPlaylistTagWriteFn =
    unsafe extern "C" fn(*const c_uchar, usize, *mut c_uchar, usize) -> usize;
type AnchorIngestTimestampPlanJsonWriteFn = unsafe extern "C" fn(
    *const c_uchar,
    usize,
    *const c_uchar,
    usize,
    u8,
    *mut c_uchar,
    usize,
) -> usize;
type AnchorCodecSamplePlanJsonWriteFn = unsafe extern "C" fn(
    *const c_uchar,
    usize,
    *const c_uchar,
    usize,
    *const c_uchar,
    usize,
    *mut c_uchar,
    usize,
) -> usize;

struct NativeAnchorRuntime {
    _library: Library,
    challenge_response_write: Option<AnchorChallengeResponseWriteFn>,
    init_json_write: Option<AnchorInitJsonWriteFn>,
    capabilities_json_write: Option<AnchorCapabilitiesJsonWriteFn>,
    segment_index_finalize_range_duration_us: Option<AnchorSegmentIndexFinalizeRangeDurationUsFn>,
    segment_index_finalize_range_durations_us: Option<AnchorSegmentIndexFinalizeRangeDurationsUsFn>,
    segment_index_normalize_entry_durations_us:
        Option<AnchorSegmentIndexNormalizeEntryDurationsUsFn>,
    hls_playlist_tag_write: Option<AnchorHlsPlaylistTagWriteFn>,
    ingest_timestamp_plan_json_write: Option<AnchorIngestTimestampPlanJsonWriteFn>,
    codec_sample_plan_json_write: Option<AnchorCodecSamplePlanJsonWriteFn>,
}

#[derive(Clone)]
struct NativePublicKeyEntry {
    id: Option<String>,
    aliases: Vec<String>,
    revoked_at: Option<OffsetDateTime>,
    public_key: RsaPublicKey,
}

struct SignedPayload {
    payload: Value,
    signature: Vec<u8>,
}

struct LeaseEvaluation {
    valid: bool,
    reason: String,
    features: Option<Vec<String>>,
    limits: Option<HashMap<String, i64>>,
}

pub enum NativeLicenseError {
    NotLoaded,
    Invalid(String),
    FeatureDisabled(Vec<String>),
    LimitExceeded(String),
}

static NATIVE_LICENSE_STATE: Lazy<Mutex<NativeLicenseState>> =
    Lazy::new(|| Mutex::new(NativeLicenseState::default()));
static NATIVE_ANCHOR_STATE: Lazy<Mutex<NativeAnchorState>> =
    Lazy::new(|| Mutex::new(NativeAnchorState::default()));
static NATIVE_ANCHOR_RUNTIME: Lazy<Mutex<Option<NativeAnchorRuntime>>> =
    Lazy::new(|| Mutex::new(None));

pub fn require_any(features: &[&str]) -> Result<(), NativeLicenseError> {
    let owned = features
        .iter()
        .map(|feature| (*feature).to_string())
        .collect::<Vec<_>>();

    require_any_owned(&owned)
}

pub fn require_hls_playlist_if_loaded() -> Result<(), NativeLicenseError> {
    let state = license_snapshot();

    if state.loaded || state.anchor_required {
        require_any(&["hls_playlist", "archive", "protected"])
    } else {
        Ok(())
    }
}

pub fn require_limit_available(name: &str, used: usize) -> Result<(), NativeLicenseError> {
    require_loaded_valid_anchor()?;

    let state = license_snapshot();
    let Some(limit) = state.limits.get(name).copied() else {
        return Ok(());
    };

    if limit >= 0 && used as i64 >= limit {
        Err(NativeLicenseError::LimitExceeded(name.to_string()))
    } else {
        Ok(())
    }
}

pub fn segment_index_finalize_range_durations_us(
    range_from_unix: &[i64],
    range_end_unix_us: &[i64],
) -> Result<Option<Vec<u64>>, NativeLicenseError> {
    if !license_snapshot().anchor_required {
        return Ok(None);
    }

    require_loaded_valid_anchor()?;

    if range_from_unix.len() != range_end_unix_us.len() {
        return Err(NativeLicenseError::Invalid(
            "segment_index_range_batch_size_mismatch".to_string(),
        ));
    }

    if range_from_unix.is_empty() {
        return Ok(Some(Vec::new()));
    }

    let finalize_fn = match NATIVE_ANCHOR_RUNTIME.lock() {
        Ok(runtime) => runtime
            .as_ref()
            .and_then(|runtime| runtime.segment_index_finalize_range_durations_us),
        Err(_) => {
            return Err(NativeLicenseError::Invalid(
                "anchor_runtime_lock_poisoned".to_string(),
            ))
        }
    };

    let Some(finalize_fn) = finalize_fn else {
        return Err(NativeLicenseError::Invalid(
            "anchor_missing_symbol:sesame_anchor_segment_index_finalize_range_durations_us"
                .to_string(),
        ));
    };

    let mut durations = vec![0_u64; range_from_unix.len()];
    let written = unsafe {
        finalize_fn(
            range_from_unix.as_ptr(),
            range_end_unix_us.as_ptr(),
            durations.as_mut_ptr(),
            durations.len(),
        )
    };

    if written == durations.len() {
        Ok(Some(durations))
    } else {
        Err(NativeLicenseError::Invalid(
            "anchor_segment_index_range_batch_failed".to_string(),
        ))
    }
}

pub fn segment_index_normalize_entry_durations_us(
    entry_unix: &[i64],
    entry_duration_us: &[i64],
    entry_exact: &[u8],
    segment_duration_us: u64,
) -> Result<Option<Vec<u64>>, NativeLicenseError> {
    if !license_snapshot().anchor_required {
        return Ok(None);
    }

    require_loaded_valid_anchor()?;

    if entry_unix.len() != entry_duration_us.len() || entry_unix.len() != entry_exact.len() {
        return Err(NativeLicenseError::Invalid(
            "segment_index_normalize_batch_size_mismatch".to_string(),
        ));
    }

    if entry_unix.is_empty() {
        return Ok(Some(Vec::new()));
    }

    let normalize_fn = match NATIVE_ANCHOR_RUNTIME.lock() {
        Ok(runtime) => runtime
            .as_ref()
            .and_then(|runtime| runtime.segment_index_normalize_entry_durations_us),
        Err(_) => {
            return Err(NativeLicenseError::Invalid(
                "anchor_runtime_lock_poisoned".to_string(),
            ))
        }
    };

    let Some(normalize_fn) = normalize_fn else {
        return Err(NativeLicenseError::Invalid(
            "anchor_missing_symbol:sesame_anchor_segment_index_normalize_entry_durations_us"
                .to_string(),
        ));
    };

    let mut durations = vec![0_u64; entry_unix.len()];
    let written = unsafe {
        normalize_fn(
            entry_unix.as_ptr(),
            entry_duration_us.as_ptr(),
            entry_exact.as_ptr(),
            durations.as_mut_ptr(),
            durations.len(),
            segment_duration_us,
        )
    };

    if written == durations.len() {
        Ok(Some(durations))
    } else {
        Err(NativeLicenseError::Invalid(
            "anchor_segment_index_normalize_batch_failed".to_string(),
        ))
    }
}

pub fn hls_playlist_finalize(playlist: &str) -> Result<Option<String>, NativeLicenseError> {
    let state = license_snapshot();

    require_hls_playlist_if_loaded()?;

    if !state.anchor_required {
        return Ok(None);
    }

    let tag_fn = match NATIVE_ANCHOR_RUNTIME.lock() {
        Ok(runtime) => runtime
            .as_ref()
            .and_then(|runtime| runtime.hls_playlist_tag_write),
        Err(_) => {
            return Err(NativeLicenseError::Invalid(
                "anchor_runtime_lock_poisoned".to_string(),
            ))
        }
    };

    let Some(tag_fn) = tag_fn else {
        return Err(NativeLicenseError::Invalid(
            "anchor_missing_symbol:sesame_anchor_hls_playlist_tag_write".to_string(),
        ));
    };

    let playlist_bytes = playlist.as_bytes();
    let required = unsafe {
        tag_fn(
            playlist_bytes.as_ptr(),
            playlist_bytes.len(),
            ptr::null_mut(),
            0,
        )
    };

    if required == 0 || required > MAX_ANCHOR_METADATA_BYTES {
        return Err(NativeLicenseError::Invalid(
            "anchor_hls_playlist_tag_size_invalid".to_string(),
        ));
    }

    let mut tag = vec![0_u8; required];
    let written = unsafe {
        tag_fn(
            playlist_bytes.as_ptr(),
            playlist_bytes.len(),
            tag.as_mut_ptr(),
            tag.len(),
        )
    };

    if written != required {
        return Err(NativeLicenseError::Invalid(
            "anchor_hls_playlist_tag_write_failed".to_string(),
        ));
    }

    let tag = String::from_utf8(tag)
        .map_err(|_| NativeLicenseError::Invalid("anchor_hls_playlist_tag_not_utf8".to_string()))?;

    Ok(Some(append_playlist_tag(playlist, &tag)))
}

pub fn ingest_timestamp_plan(
    camera_name: &str,
    source: &str,
    copy_audio: bool,
) -> Result<Option<IngestTimestampPlan>, NativeLicenseError> {
    let state = license_snapshot();

    if !state.anchor_required {
        return Ok(None);
    }

    require_loaded_valid_anchor()?;

    let plan_fn = match NATIVE_ANCHOR_RUNTIME.lock() {
        Ok(runtime) => runtime
            .as_ref()
            .and_then(|runtime| runtime.ingest_timestamp_plan_json_write),
        Err(_) => {
            return Err(NativeLicenseError::Invalid(
                "anchor_runtime_lock_poisoned".to_string(),
            ))
        }
    };

    let Some(plan_fn) = plan_fn else {
        return Err(NativeLicenseError::Invalid(
            "anchor_missing_symbol:sesame_anchor_ingest_timestamp_plan_json_write".to_string(),
        ));
    };

    let camera_name_bytes = camera_name.as_bytes();
    let source_bytes = source.as_bytes();
    let copy_audio_flag = if copy_audio { 1 } else { 0 };
    let required = unsafe {
        plan_fn(
            camera_name_bytes.as_ptr(),
            camera_name_bytes.len(),
            source_bytes.as_ptr(),
            source_bytes.len(),
            copy_audio_flag,
            ptr::null_mut(),
            0,
        )
    };

    if required == 0 || required > MAX_ANCHOR_METADATA_BYTES {
        return Err(NativeLicenseError::Invalid(
            "anchor_ingest_timestamp_plan_size_invalid".to_string(),
        ));
    }

    let mut plan = vec![0_u8; required];
    let written = unsafe {
        plan_fn(
            camera_name_bytes.as_ptr(),
            camera_name_bytes.len(),
            source_bytes.as_ptr(),
            source_bytes.len(),
            copy_audio_flag,
            plan.as_mut_ptr(),
            plan.len(),
        )
    };

    if written != required {
        return Err(NativeLicenseError::Invalid(
            "anchor_ingest_timestamp_plan_write_failed".to_string(),
        ));
    }

    let plan_json = String::from_utf8(plan).map_err(|_| {
        NativeLicenseError::Invalid("anchor_ingest_timestamp_plan_not_utf8".to_string())
    })?;

    decode_ingest_timestamp_plan_json(&plan_json).map(Some)
}

pub fn mp4_export_timestamp_plan(
    input_url: &str,
) -> Result<Option<IngestTimestampPlan>, NativeLicenseError> {
    ingest_timestamp_plan("mp4_export", input_url, true)
}

pub fn webrtc_codec_sample_plan(
    camera_name: &str,
    video_codec: &str,
    audio_codec: Option<&str>,
) -> Result<Option<WebrtcSamplePlan>, NativeLicenseError> {
    let state = license_snapshot();

    if !state.anchor_required {
        return Ok(None);
    }

    require_loaded_valid_anchor()?;

    let plan_fn = match NATIVE_ANCHOR_RUNTIME.lock() {
        Ok(runtime) => runtime
            .as_ref()
            .and_then(|runtime| runtime.codec_sample_plan_json_write),
        Err(_) => {
            return Err(NativeLicenseError::Invalid(
                "anchor_runtime_lock_poisoned".to_string(),
            ))
        }
    };

    let Some(plan_fn) = plan_fn else {
        return Err(NativeLicenseError::Invalid(
            "anchor_missing_symbol:sesame_anchor_codec_sample_plan_json_write".to_string(),
        ));
    };

    let camera_name_bytes = camera_name.as_bytes();
    let video_codec_bytes = video_codec.as_bytes();
    let audio_codec = audio_codec.unwrap_or("");
    let audio_codec_bytes = audio_codec.as_bytes();
    let required = unsafe {
        plan_fn(
            camera_name_bytes.as_ptr(),
            camera_name_bytes.len(),
            video_codec_bytes.as_ptr(),
            video_codec_bytes.len(),
            audio_codec_bytes.as_ptr(),
            audio_codec_bytes.len(),
            ptr::null_mut(),
            0,
        )
    };

    if required == 0 || required > MAX_ANCHOR_METADATA_BYTES {
        return Err(NativeLicenseError::Invalid(
            "anchor_codec_sample_plan_size_invalid".to_string(),
        ));
    }

    let mut plan = vec![0_u8; required];
    let written = unsafe {
        plan_fn(
            camera_name_bytes.as_ptr(),
            camera_name_bytes.len(),
            video_codec_bytes.as_ptr(),
            video_codec_bytes.len(),
            audio_codec_bytes.as_ptr(),
            audio_codec_bytes.len(),
            plan.as_mut_ptr(),
            plan.len(),
        )
    };

    if written != required {
        return Err(NativeLicenseError::Invalid(
            "anchor_codec_sample_plan_write_failed".to_string(),
        ));
    }

    let plan_json = String::from_utf8(plan).map_err(|_| {
        NativeLicenseError::Invalid("anchor_codec_sample_plan_not_utf8".to_string())
    })?;

    decode_codec_sample_plan_json(&plan_json).map(Some)
}

fn anchor_capabilities_json() -> Option<String> {
    let capabilities_fn = NATIVE_ANCHOR_RUNTIME.lock().ok().and_then(|runtime| {
        runtime
            .as_ref()
            .and_then(|runtime| runtime.capabilities_json_write)
    })?;

    let required = unsafe { capabilities_fn(ptr::null_mut(), 0) };

    if required == 0 || required > MAX_ANCHOR_METADATA_BYTES {
        return None;
    }

    let mut buffer = vec![0_u8; required];
    let written = unsafe { capabilities_fn(buffer.as_mut_ptr(), buffer.len()) };

    if written != required {
        return None;
    }

    String::from_utf8(buffer).ok()
}

fn anchor_challenge_response(
    response_fn: AnchorChallengeResponseWriteFn,
    challenge: &[u8],
) -> Result<String, String> {
    let required = unsafe { response_fn(challenge.as_ptr(), challenge.len(), ptr::null_mut(), 0) };

    if required == 0 || required > 1024 {
        return Err("anchor_handshake_response_size_invalid".to_string());
    }

    let mut buffer = vec![0_u8; required];
    let written = unsafe {
        response_fn(
            challenge.as_ptr(),
            challenge.len(),
            buffer.as_mut_ptr(),
            buffer.len(),
        )
    };

    if written != required {
        return Err("anchor_handshake_response_write_failed".to_string());
    }

    String::from_utf8(buffer).map_err(|_| "anchor_handshake_response_not_utf8".to_string())
}

fn anchor_handshake_state(
    response_fn: AnchorChallengeResponseWriteFn,
    metadata: &AnchorMetadata,
) -> Result<AnchorHandshakeState, String> {
    let challenge = anchor_handshake_challenge(
        &metadata.anchor_key_sha256,
        &metadata.fingerprint_sha256,
        &metadata.activation_id,
        &metadata.license_id,
        &metadata.build_id,
        &metadata.build_channel,
        &metadata.policy_id,
    );
    validate_anchor_handshake_response(response_fn, &challenge)
}

fn anchor_handshake_state_from_anchor_state(
    response_fn: AnchorChallengeResponseWriteFn,
    state: &NativeAnchorState,
) -> Result<AnchorHandshakeState, String> {
    let challenge = anchor_handshake_challenge(
        &state.anchor_key_sha256,
        &state.fingerprint_sha256,
        &state.activation_id,
        &state.license_id,
        &state.build_id,
        &state.build_channel,
        &state.policy_id,
    );
    validate_anchor_handshake_response(response_fn, &challenge)
}

fn validate_anchor_handshake_response(
    response_fn: AnchorChallengeResponseWriteFn,
    challenge: &[u8],
) -> Result<AnchorHandshakeState, String> {
    let mut other_challenge = challenge.to_vec();
    other_challenge.push(1);

    let response = anchor_challenge_response(response_fn, challenge)?;
    let repeated = anchor_challenge_response(response_fn, challenge)?;

    if response != repeated {
        return Err("anchor_handshake_response_not_stable".to_string());
    }

    if !hex_sha256_text(&response) {
        return Err("anchor_handshake_response_invalid".to_string());
    }

    let other_response = anchor_challenge_response(response_fn, &other_challenge)?;

    if response == other_response {
        return Err("anchor_handshake_challenge_ignored".to_string());
    }

    Ok(AnchorHandshakeState {
        ok: true,
        reason: String::new(),
        challenge_sha256: sha256_hex(challenge),
        response_sha256: sha256_hex(response.as_bytes()),
    })
}

fn anchor_handshake_challenge(
    anchor_key_sha256: &str,
    fingerprint_sha256: &str,
    activation_id: &str,
    license_id: &str,
    build_id: &str,
    build_channel: &str,
    policy_id: &str,
) -> Vec<u8> {
    let state = license_snapshot();
    let now_nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_nanos())
        .unwrap_or_default()
        .to_le_bytes();
    let mut digest = Sha256::new();

    digest.update(b"anchor-handshake-v1");
    digest.update([0]);
    digest.update(anchor_key_sha256.as_bytes());
    digest.update([0]);
    digest.update(fingerprint_sha256.as_bytes());
    digest.update([0]);
    digest.update(activation_id.as_bytes());
    digest.update([0]);
    digest.update(license_id.as_bytes());
    digest.update([0]);
    digest.update(build_id.as_bytes());
    digest.update([0]);
    digest.update(build_channel.as_bytes());
    digest.update([0]);
    digest.update(policy_id.as_bytes());
    digest.update([0]);
    digest.update(state.fingerprint_sha256.as_bytes());
    digest.update([0]);
    digest.update(state.activation_id.as_bytes());
    digest.update([0]);
    digest.update(state.license_id.as_bytes());
    digest.update([0]);
    digest.update(state.build_id.as_bytes());
    digest.update([0]);
    digest.update(state.build_channel.as_bytes());
    digest.update([0]);
    digest.update(now_nanos);

    digest.finalize().to_vec()
}

fn hex_sha256_text(value: &str) -> bool {
    value.len() == 64 && value.as_bytes().iter().all(u8::is_ascii_hexdigit)
}

fn anchor_init_state(init_fn: AnchorInitJsonWriteFn) -> Result<AnchorInitState, String> {
    let state = license_snapshot();
    let fingerprint_sha256 = state.fingerprint_sha256;
    let activation_id = state.activation_id;
    let license_id = state.license_id;
    let build_id = state.build_id;
    let build_channel = state.build_channel;

    let fingerprint_sha256 = fingerprint_sha256.as_bytes();
    let activation_id = activation_id.as_bytes();
    let license_id = license_id.as_bytes();
    let build_id = build_id.as_bytes();
    let build_channel = build_channel.as_bytes();

    let required = unsafe {
        init_fn(
            fingerprint_sha256.as_ptr(),
            fingerprint_sha256.len(),
            activation_id.as_ptr(),
            activation_id.len(),
            license_id.as_ptr(),
            license_id.len(),
            build_id.as_ptr(),
            build_id.len(),
            build_channel.as_ptr(),
            build_channel.len(),
            ptr::null_mut(),
            0,
        )
    };

    if required == 0 || required > MAX_ANCHOR_METADATA_BYTES {
        return Err("anchor_init_size_invalid".to_string());
    }

    let mut buffer = vec![0_u8; required];
    let written = unsafe {
        init_fn(
            fingerprint_sha256.as_ptr(),
            fingerprint_sha256.len(),
            activation_id.as_ptr(),
            activation_id.len(),
            license_id.as_ptr(),
            license_id.len(),
            build_id.as_ptr(),
            build_id.len(),
            build_channel.as_ptr(),
            build_channel.len(),
            buffer.as_mut_ptr(),
            buffer.len(),
        )
    };

    if written != required {
        return Err("anchor_init_write_failed".to_string());
    }

    let init_json = String::from_utf8(buffer).map_err(|_| "anchor_init_not_utf8".to_string())?;
    decode_anchor_init_json(&init_json)
}

fn decode_anchor_init_json(init_json: &str) -> Result<AnchorInitState, String> {
    let init = decode_json_document(init_json, "invalid_anchor_init_json")?;

    match string_field(&init, "schema").as_deref() {
        Some(ANCHOR_INIT_SCHEMA) => {}
        _other => return Err("invalid_anchor_init_schema".to_string()),
    }

    let init_abi_version = value_field(&init, "abiVersion")
        .and_then(integer_value)
        .and_then(|value| u32::try_from(value).ok())
        .ok_or_else(|| "missing_anchor_init_abi_version".to_string())?;

    if init_abi_version != ANCHOR_ABI_VERSION {
        return Err("anchor_init_abi_mismatch".to_string());
    }

    let ok = value_field(&init, "ok")
        .and_then(Value::as_bool)
        .ok_or_else(|| "missing_anchor_init_ok".to_string())?;
    let reason = string_field(&init, "reason").unwrap_or_default();
    let plan_key = string_field(&init, "planKey").unwrap_or_default();

    if !ok {
        return Err(non_empty_value(&reason).unwrap_or_else(|| "anchor_init_failed".to_string()));
    }

    if non_empty_value(&plan_key).is_none() {
        return Err("anchor_init_plan_key_missing".to_string());
    }

    Ok(AnchorInitState {
        ok,
        reason,
        plan_key,
        raw_json: init_json.to_string(),
    })
}

fn decode_ingest_timestamp_plan_json(
    plan_json: &str,
) -> Result<IngestTimestampPlan, NativeLicenseError> {
    let plan = decode_json_document(plan_json, "invalid_anchor_ingest_timestamp_plan_json")
        .map_err(NativeLicenseError::Invalid)?;

    match string_field(&plan, "schema").as_deref() {
        Some(ANCHOR_INGEST_TIMESTAMP_PLAN_SCHEMA) => {}
        _other => {
            return Err(NativeLicenseError::Invalid(
                "invalid_anchor_ingest_timestamp_plan_schema".to_string(),
            ))
        }
    }

    let plan_abi_version = value_field(&plan, "abiVersion")
        .and_then(integer_value)
        .and_then(|value| u32::try_from(value).ok())
        .ok_or_else(|| {
            NativeLicenseError::Invalid(
                "missing_anchor_ingest_timestamp_plan_abi_version".to_string(),
            )
        })?;

    if plan_abi_version != ANCHOR_ABI_VERSION {
        return Err(NativeLicenseError::Invalid(
            "anchor_ingest_timestamp_plan_abi_mismatch".to_string(),
        ));
    }

    let ok = value_field(&plan, "ok")
        .and_then(Value::as_bool)
        .ok_or_else(|| {
            NativeLicenseError::Invalid("missing_anchor_ingest_timestamp_plan_ok".to_string())
        })?;
    let reason = string_field(&plan, "reason").unwrap_or_default();

    if !ok {
        return Err(NativeLicenseError::Invalid(
            non_empty_value(&reason)
                .unwrap_or_else(|| "anchor_ingest_timestamp_plan_failed".to_string()),
        ));
    }

    let plan_key = string_field(&plan, "planKey")
        .and_then(|value| non_empty_value(&value))
        .ok_or_else(|| {
            NativeLicenseError::Invalid("anchor_ingest_timestamp_plan_key_missing".to_string())
        })?;

    if !hex_64(&plan_key) {
        return Err(NativeLicenseError::Invalid(
            "anchor_ingest_timestamp_plan_key_invalid".to_string(),
        ));
    }

    Ok(IngestTimestampPlan {
        plan_key,
        anchor_backed: true,
        timestamp_normalize: required_bool_field(&plan, "timestampNormalize")?,
        rtp_wrap: required_bool_field(&plan, "rtpWrap")?,
        monotonic_dts: required_bool_field(&plan, "monotonicDts")?,
        pts_clamp: required_bool_field(&plan, "ptsClamp")?,
    })
}

fn decode_codec_sample_plan_json(plan_json: &str) -> Result<WebrtcSamplePlan, NativeLicenseError> {
    let plan = decode_json_document(plan_json, "invalid_anchor_codec_sample_plan_json")
        .map_err(NativeLicenseError::Invalid)?;

    match string_field(&plan, "schema").as_deref() {
        Some(ANCHOR_CODEC_SAMPLE_PLAN_SCHEMA) => {}
        _other => {
            return Err(NativeLicenseError::Invalid(
                "invalid_anchor_codec_sample_plan_schema".to_string(),
            ))
        }
    }

    let plan_abi_version = value_field(&plan, "abiVersion")
        .and_then(integer_value)
        .and_then(|value| u32::try_from(value).ok())
        .ok_or_else(|| {
            NativeLicenseError::Invalid("missing_anchor_codec_sample_plan_abi_version".to_string())
        })?;

    if plan_abi_version != ANCHOR_ABI_VERSION {
        return Err(NativeLicenseError::Invalid(
            "anchor_codec_sample_plan_abi_mismatch".to_string(),
        ));
    }

    let ok = value_field(&plan, "ok")
        .and_then(Value::as_bool)
        .ok_or_else(|| {
            NativeLicenseError::Invalid("missing_anchor_codec_sample_plan_ok".to_string())
        })?;
    let reason = string_field(&plan, "reason").unwrap_or_default();

    if !ok {
        return Err(NativeLicenseError::Invalid(
            non_empty_value(&reason)
                .unwrap_or_else(|| "anchor_codec_sample_plan_failed".to_string()),
        ));
    }

    let plan_key = string_field(&plan, "planKey")
        .and_then(|value| non_empty_value(&value))
        .ok_or_else(|| {
            NativeLicenseError::Invalid("anchor_codec_sample_plan_key_missing".to_string())
        })?;

    if !hex_64(&plan_key) {
        return Err(NativeLicenseError::Invalid(
            "anchor_codec_sample_plan_key_invalid".to_string(),
        ));
    }

    let fallback_duration_ms = value_field(&plan, "fallbackDurationMs")
        .and_then(integer_value)
        .and_then(|value| u64::try_from(value).ok())
        .filter(|value| (1..=1_000).contains(value))
        .ok_or_else(|| {
            NativeLicenseError::Invalid("anchor_codec_sample_plan_duration_invalid".to_string())
        })?;

    Ok(WebrtcSamplePlan {
        plan_key,
        anchor_backed: true,
        write_video_samples: required_bool_field(&plan, "writeVideoSamples")?,
        write_audio_samples: required_bool_field(&plan, "writeAudioSamples")?,
        fallback_duration_ms,
    })
}

fn required_bool_field(document: &Value, field: &str) -> Result<bool, NativeLicenseError> {
    value_field(document, field)
        .and_then(Value::as_bool)
        .ok_or_else(|| NativeLicenseError::Invalid(format!("missing_anchor_{field}")))
}

fn hex_64(value: &str) -> bool {
    value.len() == 64 && value.as_bytes().iter().all(u8::is_ascii_hexdigit)
}

fn refresh_anchor_handshake() -> Result<AnchorHandshakeState, String> {
    let response_fn = NATIVE_ANCHOR_RUNTIME
        .lock()
        .map_err(|_| "anchor_runtime_lock_poisoned".to_string())?
        .as_ref()
        .and_then(|runtime| runtime.challenge_response_write)
        .ok_or_else(|| {
            "anchor_missing_symbol:sesame_anchor_challenge_response_write".to_string()
        })?;
    let state = anchor_snapshot();

    if !state.loaded {
        return Err("anchor_not_loaded".to_string());
    }

    if !state.valid {
        return Err(non_empty_value(&state.reason).unwrap_or_else(|| "anchor_invalid".to_string()));
    }

    match anchor_handshake_state_from_anchor_state(response_fn, &state) {
        Ok(handshake) => {
            store_anchor_handshake_result(&handshake)?;
            Ok(handshake)
        }
        Err(reason) => {
            store_anchor_handshake_failure(&reason)?;
            Err(reason)
        }
    }
}

fn store_anchor_handshake_result(handshake: &AnchorHandshakeState) -> Result<(), String> {
    let mut guard = NATIVE_ANCHOR_STATE
        .lock()
        .map_err(|_| "anchor_state_lock_poisoned".to_string())?;

    guard.handshake_ok = handshake.ok;
    guard.handshake_reason = handshake.reason.clone();
    guard.handshake_challenge_sha256 = handshake.challenge_sha256.clone();
    guard.handshake_response_sha256 = handshake.response_sha256.clone();

    Ok(())
}

fn store_anchor_handshake_failure(reason: &str) -> Result<(), String> {
    let mut guard = NATIVE_ANCHOR_STATE
        .lock()
        .map_err(|_| "anchor_state_lock_poisoned".to_string())?;

    guard.valid = false;
    guard.reason = non_empty_value(reason).unwrap_or_else(|| "anchor_handshake_failed".to_string());
    guard.handshake_ok = false;
    guard.handshake_reason = guard.reason.clone();

    Ok(())
}

fn require_any_owned(features: &[String]) -> Result<(), NativeLicenseError> {
    require_loaded_valid_anchor()?;
    let state = license_snapshot();

    let requested = normalize_feature_names(features.to_vec());

    if requested.is_empty() || state.features.is_empty() {
        return Ok(());
    }

    if requested
        .iter()
        .any(|feature| state.features.iter().any(|enabled| enabled == feature))
    {
        Ok(())
    } else {
        Err(NativeLicenseError::FeatureDisabled(requested))
    }
}

fn require_loaded_valid_anchor() -> Result<(), NativeLicenseError> {
    let state = license_snapshot();

    if !state.loaded {
        return Err(NativeLicenseError::NotLoaded);
    }

    if !state.valid {
        return Err(NativeLicenseError::Invalid(
            non_empty_value(&state.reason).unwrap_or_else(|| "license_invalid".to_string()),
        ));
    }

    if state.anchor_required {
        let anchor = anchor_snapshot();

        if !anchor.loaded {
            return Err(NativeLicenseError::Invalid("anchor_required".to_string()));
        }

        if !anchor.valid {
            return Err(NativeLicenseError::Invalid(
                non_empty_value(&anchor.reason).unwrap_or_else(|| "anchor_invalid".to_string()),
            ));
        }
    }

    Ok(())
}

pub fn error_term<'a>(env: Env<'a>, error: NativeLicenseError) -> Term<'a> {
    match error {
        NativeLicenseError::NotLoaded => "license_not_loaded".encode(env),
        NativeLicenseError::Invalid(reason) => reason.encode(env),
        NativeLicenseError::FeatureDisabled(features) => {
            (atoms::feature_disabled(), features).encode(env)
        }
        NativeLicenseError::LimitExceeded(name) => limit_error_term(env, &name),
    }
}

pub fn error_string(error: NativeLicenseError) -> String {
    match error {
        NativeLicenseError::NotLoaded => "license_not_loaded".to_string(),
        NativeLicenseError::Invalid(reason) => {
            non_empty_value(&reason).unwrap_or_else(|| "license_invalid".to_string())
        }
        NativeLicenseError::FeatureDisabled(features) => {
            format!("feature_disabled:{}", features.join(","))
        }
        NativeLicenseError::LimitExceeded(name) => limit_error_string(&name),
    }
}

fn limit_error_term<'a>(env: Env<'a>, name: &str) -> Term<'a> {
    if name == "maxStreams" {
        atoms::max_streams_exceeded().encode(env)
    } else {
        limit_error_string(name).encode(env)
    }
}

fn limit_error_string(name: &str) -> String {
    if name == "maxStreams" {
        "max_streams_exceeded".to_string()
    } else {
        format!("limit_exceeded:{name}")
    }
}

fn license_snapshot() -> NativeLicenseState {
    NATIVE_LICENSE_STATE
        .lock()
        .map(|state| state.clone())
        .unwrap_or_else(|_| NativeLicenseState {
            loaded: false,
            valid: false,
            reason: "license_state_lock_poisoned".to_string(),
            license_id: String::new(),
            features: Vec::new(),
            limits: HashMap::new(),
            anchor_required: false,
            fingerprint_sha256: String::new(),
            activation_id: String::new(),
            build_id: String::new(),
            build_channel: String::new(),
        })
}

fn anchor_snapshot() -> NativeAnchorState {
    NATIVE_ANCHOR_STATE
        .lock()
        .map(|state| state.clone())
        .unwrap_or_else(|_| NativeAnchorState {
            loaded: false,
            valid: false,
            reason: "anchor_state_lock_poisoned".to_string(),
            path: String::new(),
            sha256: String::new(),
            abi_version: None,
            handshake: String::new(),
            anchor_key_sha256: String::new(),
            fingerprint_sha256: String::new(),
            activation_id: String::new(),
            license_id: String::new(),
            build_id: String::new(),
            build_channel: String::new(),
            policy_id: String::new(),
            development_key: false,
            init_ok: false,
            init_reason: String::new(),
            init_plan_key: String::new(),
            init_json: String::new(),
            handshake_ok: false,
            handshake_reason: String::new(),
            handshake_challenge_sha256: String::new(),
            handshake_response_sha256: String::new(),
            metadata_json: String::new(),
        })
}

fn anchor_has_challenge_response() -> bool {
    NATIVE_ANCHOR_RUNTIME
        .lock()
        .ok()
        .and_then(|runtime| {
            runtime
                .as_ref()
                .and_then(|runtime| runtime.challenge_response_write)
        })
        .is_some()
}

fn anchor_has_init() -> bool {
    NATIVE_ANCHOR_RUNTIME
        .lock()
        .ok()
        .and_then(|runtime| runtime.as_ref().and_then(|runtime| runtime.init_json_write))
        .is_some()
}

fn anchor_has_segment_index_range_boundary() -> bool {
    NATIVE_ANCHOR_RUNTIME
        .lock()
        .ok()
        .and_then(|runtime| {
            runtime
                .as_ref()
                .and_then(|runtime| runtime.segment_index_finalize_range_duration_us)
        })
        .is_some()
}

fn anchor_has_segment_index_range_batch_boundary() -> bool {
    NATIVE_ANCHOR_RUNTIME
        .lock()
        .ok()
        .and_then(|runtime| {
            runtime
                .as_ref()
                .and_then(|runtime| runtime.segment_index_finalize_range_durations_us)
        })
        .is_some()
}

fn anchor_has_segment_index_normalize_entries_boundary() -> bool {
    NATIVE_ANCHOR_RUNTIME
        .lock()
        .ok()
        .and_then(|runtime| {
            runtime
                .as_ref()
                .and_then(|runtime| runtime.segment_index_normalize_entry_durations_us)
        })
        .is_some()
}

fn anchor_has_hls_playlist_finalize() -> bool {
    NATIVE_ANCHOR_RUNTIME
        .lock()
        .ok()
        .and_then(|runtime| {
            runtime
                .as_ref()
                .and_then(|runtime| runtime.hls_playlist_tag_write)
        })
        .is_some()
}

fn anchor_has_ingest_timestamp_plan() -> bool {
    NATIVE_ANCHOR_RUNTIME
        .lock()
        .ok()
        .and_then(|runtime| {
            runtime
                .as_ref()
                .and_then(|runtime| runtime.ingest_timestamp_plan_json_write)
        })
        .is_some()
}

fn anchor_has_codec_sample_plan() -> bool {
    NATIVE_ANCHOR_RUNTIME
        .lock()
        .ok()
        .and_then(|runtime| {
            runtime
                .as_ref()
                .and_then(|runtime| runtime.codec_sample_plan_json_write)
        })
        .is_some()
}

fn anchor_has_capabilities() -> bool {
    NATIVE_ANCHOR_RUNTIME
        .lock()
        .ok()
        .and_then(|runtime| {
            runtime
                .as_ref()
                .and_then(|runtime| runtime.capabilities_json_write)
        })
        .is_some()
}

fn append_playlist_tag(playlist: &str, tag: &str) -> String {
    const ENDLIST_TAG: &str = "#EXT-X-ENDLIST";

    if let Some(endlist_at) = playlist.rfind(ENDLIST_TAG) {
        let (prefix, suffix) = playlist.split_at(endlist_at);
        let mut finalized = String::with_capacity(playlist.len() + tag.len() + 1);

        finalized.push_str(prefix);

        if !finalized.ends_with('\n') {
            finalized.push('\n');
        }

        finalized.push_str(tag);
        finalized.push_str(suffix);
        return finalized;
    }

    let mut finalized = String::with_capacity(playlist.len() + tag.len() + 1);
    finalized.push_str(playlist);

    if !finalized.ends_with('\n') {
        finalized.push('\n');
    }

    finalized.push_str(tag);
    finalized
}

fn normalize_feature_names(features: Vec<String>) -> Vec<String> {
    let mut normalized = Vec::new();

    for feature in features {
        if let Some(feature) = non_empty_value(&feature) {
            if !normalized.iter().any(|existing| existing == &feature) {
                normalized.push(feature);
            }
        }
    }

    normalized
}

fn sha256_hex(bytes: &[u8]) -> String {
    let mut digest = Sha256::new();
    digest.update(bytes);
    digest
        .finalize()
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect::<String>()
}

fn anchor_error_state(
    loaded: bool,
    path: String,
    sha256: String,
    reason: String,
) -> NativeAnchorState {
    NativeAnchorState {
        loaded,
        valid: false,
        reason,
        path,
        sha256,
        abi_version: None,
        handshake: String::new(),
        anchor_key_sha256: String::new(),
        fingerprint_sha256: String::new(),
        activation_id: String::new(),
        license_id: String::new(),
        build_id: String::new(),
        build_channel: String::new(),
        policy_id: String::new(),
        development_key: false,
        init_ok: false,
        init_reason: String::new(),
        init_plan_key: String::new(),
        init_json: String::new(),
        handshake_ok: false,
        handshake_reason: String::new(),
        handshake_challenge_sha256: String::new(),
        handshake_response_sha256: String::new(),
        metadata_json: String::new(),
    }
}

fn load_anchor_runtime(
    path: &str,
    expected_anchor_key_sha256: Option<&str>,
) -> Result<
    (
        AnchorMetadata,
        NativeAnchorRuntime,
        Option<AnchorInitState>,
        Option<AnchorHandshakeState>,
    ),
    String,
> {
    let library =
        unsafe { Library::new(path) }.map_err(|error| format!("anchor_open_failed:{error}"))?;

    let abi_version = unsafe {
        let abi_version_fn: Symbol<AnchorAbiVersionFn> = library
            .get(b"sesame_anchor_abi_version\0")
            .map_err(|_| "anchor_missing_symbol:sesame_anchor_abi_version".to_string())?;

        abi_version_fn()
    };

    if abi_version != ANCHOR_ABI_VERSION {
        return Err("anchor_abi_mismatch".to_string());
    }

    let metadata_json = unsafe {
        let metadata_write_fn: Symbol<AnchorMetadataJsonWriteFn> = library
            .get(b"sesame_anchor_metadata_json_write\0")
            .map_err(|_| "anchor_missing_symbol:sesame_anchor_metadata_json_write".to_string())?;

        let required = metadata_write_fn(ptr::null_mut(), 0);

        if required == 0 || required > MAX_ANCHOR_METADATA_BYTES {
            return Err("anchor_metadata_size_invalid".to_string());
        }

        let mut buffer = vec![0_u8; required];
        let written = metadata_write_fn(buffer.as_mut_ptr(), buffer.len());

        if written != required {
            return Err("anchor_metadata_write_failed".to_string());
        }

        String::from_utf8(buffer).map_err(|_| "anchor_metadata_not_utf8".to_string())?
    };

    let segment_index_finalize_range_duration_us = unsafe {
        library
            .get::<AnchorSegmentIndexFinalizeRangeDurationUsFn>(
                b"sesame_anchor_segment_index_finalize_range_duration_us\0",
            )
            .ok()
            .map(|symbol| *symbol)
    };

    let segment_index_finalize_range_durations_us = unsafe {
        library
            .get::<AnchorSegmentIndexFinalizeRangeDurationsUsFn>(
                b"sesame_anchor_segment_index_finalize_range_durations_us\0",
            )
            .ok()
            .map(|symbol| *symbol)
    };

    let segment_index_normalize_entry_durations_us = unsafe {
        library
            .get::<AnchorSegmentIndexNormalizeEntryDurationsUsFn>(
                b"sesame_anchor_segment_index_normalize_entry_durations_us\0",
            )
            .ok()
            .map(|symbol| *symbol)
    };

    let hls_playlist_tag_write = unsafe {
        library
            .get::<AnchorHlsPlaylistTagWriteFn>(b"sesame_anchor_hls_playlist_tag_write\0")
            .ok()
            .map(|symbol| *symbol)
    };

    let ingest_timestamp_plan_json_write = unsafe {
        library
            .get::<AnchorIngestTimestampPlanJsonWriteFn>(
                b"sesame_anchor_ingest_timestamp_plan_json_write\0",
            )
            .ok()
            .map(|symbol| *symbol)
    };

    let codec_sample_plan_json_write = unsafe {
        library
            .get::<AnchorCodecSamplePlanJsonWriteFn>(
                b"sesame_anchor_codec_sample_plan_json_write\0",
            )
            .ok()
            .map(|symbol| *symbol)
    };

    let init_json_write = unsafe {
        library
            .get::<AnchorInitJsonWriteFn>(b"sesame_anchor_init_json_write\0")
            .ok()
            .map(|symbol| *symbol)
    };

    let challenge_response_write = unsafe {
        library
            .get::<AnchorChallengeResponseWriteFn>(b"sesame_anchor_challenge_response_write\0")
            .map_err(|_| "anchor_missing_symbol:sesame_anchor_challenge_response_write".to_string())
            .map(|symbol| *symbol)?
    };

    let metadata =
        decode_anchor_metadata_json(&metadata_json, abi_version, expected_anchor_key_sha256)?;
    validate_anchor_policy(&metadata)?;
    let init_state = init_json_write.map(anchor_init_state).transpose()?;
    let handshake_state = Some(anchor_handshake_state(challenge_response_write, &metadata)?);

    let capabilities_json_write = unsafe {
        library
            .get::<AnchorCapabilitiesJsonWriteFn>(b"sesame_anchor_capabilities_json_write\0")
            .ok()
            .map(|symbol| *symbol)
    };

    Ok((
        metadata,
        NativeAnchorRuntime {
            _library: library,
            challenge_response_write: Some(challenge_response_write),
            init_json_write,
            capabilities_json_write,
            segment_index_finalize_range_duration_us,
            segment_index_finalize_range_durations_us,
            segment_index_normalize_entry_durations_us,
            hls_playlist_tag_write,
            ingest_timestamp_plan_json_write,
            codec_sample_plan_json_write,
        },
        init_state,
        handshake_state,
    ))
}

fn decode_anchor_metadata_json(
    metadata_json: &str,
    abi_version: u32,
    expected_anchor_key_sha256: Option<&str>,
) -> Result<AnchorMetadata, String> {
    let metadata = decode_json_document(metadata_json, "invalid_anchor_metadata_json")?;

    match string_field(&metadata, "schema").as_deref() {
        Some(ANCHOR_SCHEMA) => {}
        _other => return Err("invalid_anchor_schema".to_string()),
    }

    let metadata_abi_version = value_field(&metadata, "abiVersion")
        .and_then(integer_value)
        .and_then(|value| u32::try_from(value).ok())
        .ok_or_else(|| "missing_anchor_abi_version".to_string())?;

    if metadata_abi_version != abi_version || metadata_abi_version != ANCHOR_ABI_VERSION {
        return Err("anchor_abi_mismatch".to_string());
    }

    let handshake = string_field(&metadata, "handshake")
        .ok_or_else(|| "missing_anchor_handshake".to_string())?;

    let anchor_key_sha256 = string_field(&metadata, "anchorKeySha256")
        .ok_or_else(|| "missing_anchor_key_sha256".to_string())?;
    let fingerprint_sha256 = string_field(&metadata, "fingerprintSha256").unwrap_or_default();
    let activation_id = string_field(&metadata, "activationId").unwrap_or_default();
    let license_id = string_field(&metadata, "licenseId").unwrap_or_default();
    let build_id = string_field(&metadata, "buildId").unwrap_or_default();
    let build_channel = string_field(&metadata, "buildChannel").unwrap_or_default();
    let policy_id = string_field(&metadata, "policyId").unwrap_or_default();

    if let Some(expected) = expected_anchor_key_sha256.and_then(non_empty_value) {
        if !anchor_key_sha256.eq_ignore_ascii_case(&expected) {
            return Err("anchor_key_sha256_mismatch".to_string());
        }

        if value_field(&metadata, "developmentKey")
            .map(json_truthy)
            .unwrap_or(false)
        {
            return Err("anchor_development_key".to_string());
        }
    }

    Ok(AnchorMetadata {
        abi_version: metadata_abi_version,
        handshake,
        anchor_key_sha256,
        fingerprint_sha256,
        activation_id,
        license_id,
        build_id,
        build_channel,
        policy_id,
        development_key: value_field(&metadata, "developmentKey")
            .map(json_truthy)
            .unwrap_or(false),
        raw_json: metadata_json.to_string(),
    })
}

fn validate_anchor_policy(metadata: &AnchorMetadata) -> Result<(), String> {
    let state = license_snapshot();

    if !state.loaded || !state.valid {
        return Ok(());
    }

    validate_anchor_policy_field(
        "anchor_fingerprint_mismatch",
        &metadata.fingerprint_sha256,
        &state.fingerprint_sha256,
        true,
    )?;
    validate_anchor_policy_field(
        "anchor_activation_id_mismatch",
        &metadata.activation_id,
        &state.activation_id,
        false,
    )?;
    validate_anchor_policy_field(
        "anchor_license_id_mismatch",
        &metadata.license_id,
        &state.license_id,
        false,
    )?;
    validate_anchor_policy_field(
        "anchor_build_id_mismatch",
        &metadata.build_id,
        &state.build_id,
        false,
    )?;
    validate_anchor_policy_field(
        "anchor_build_channel_mismatch",
        &metadata.build_channel,
        &state.build_channel,
        false,
    )
}

fn validate_anchor_policy_field(
    reason: &str,
    anchor_value: &str,
    expected_value: &str,
    case_insensitive: bool,
) -> Result<(), String> {
    let Some(anchor_value) = non_empty_value(anchor_value) else {
        return Ok(());
    };
    let Some(expected_value) = non_empty_value(expected_value) else {
        return Ok(());
    };

    let matches = if case_insensitive {
        anchor_value.eq_ignore_ascii_case(&expected_value)
    } else {
        anchor_value == expected_value
    };

    if matches {
        Ok(())
    } else {
        Err(reason.to_string())
    }
}

fn store_anchor_state(state: NativeAnchorState) -> Result<(), &'static str> {
    match NATIVE_ANCHOR_STATE.lock() {
        Ok(mut guard) => {
            *guard = state;
            Ok(())
        }
        Err(_) => Err("anchor_state_lock_poisoned"),
    }
}

fn store_anchor_runtime(runtime: Option<NativeAnchorRuntime>) -> Result<(), &'static str> {
    match NATIVE_ANCHOR_RUNTIME.lock() {
        Ok(mut guard) => {
            *guard = runtime;
            Ok(())
        }
        Err(_) => Err("anchor_runtime_lock_poisoned"),
    }
}

fn store_license_state(state: NativeLicenseState) -> Result<(), &'static str> {
    match NATIVE_LICENSE_STATE.lock() {
        Ok(mut guard) => {
            *guard = state;
            Ok(())
        }
        Err(_) => Err("license_state_lock_poisoned"),
    }
}

fn build_license_state(
    valid: bool,
    reason: String,
    license_id: String,
    features: Vec<String>,
    limits: HashMap<String, i64>,
    anchor_required: bool,
) -> NativeLicenseState {
    build_license_state_with_policy(
        valid,
        reason,
        license_id,
        features,
        limits,
        anchor_required,
        NativeRuntimePolicy::default(),
    )
}

fn build_license_state_with_policy(
    valid: bool,
    reason: String,
    license_id: String,
    features: Vec<String>,
    limits: HashMap<String, i64>,
    anchor_required: bool,
    policy: NativeRuntimePolicy,
) -> NativeLicenseState {
    NativeLicenseState {
        loaded: true,
        valid,
        reason: non_empty_value(&reason).unwrap_or_else(|| {
            if valid {
                String::new()
            } else {
                "license_invalid".to_string()
            }
        }),
        license_id: non_empty_value(&license_id).unwrap_or_default(),
        features: normalize_feature_names(features),
        limits,
        anchor_required,
        fingerprint_sha256: policy.fingerprint_sha256,
        activation_id: policy.activation_id,
        build_id: policy.build_id,
        build_channel: policy.build_channel,
    }
}

fn non_empty_value(value: &str) -> Option<String> {
    let trimmed = value.trim();

    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

fn evaluate_signed_license(
    license_json: &str,
    lease_json: &str,
    fingerprint: &str,
    now_iso: &str,
    version_json: &str,
    public_keyring_json: &str,
    license_required: bool,
    lease_required: bool,
    lease_grace_seconds: i64,
    anchor_required: bool,
) -> NativeLicenseState {
    let fingerprint = match non_empty_value(fingerprint) {
        Some(fingerprint) => fingerprint,
        None => {
            return build_license_state(
                false,
                "missing_fingerprint".to_string(),
                String::new(),
                Vec::new(),
                HashMap::new(),
                anchor_required,
            );
        }
    };

    if non_empty_value(license_json).is_none() {
        return build_license_state(
            !license_required,
            if license_required {
                "missing_license".to_string()
            } else {
                String::new()
            },
            String::new(),
            Vec::new(),
            HashMap::new(),
            anchor_required,
        );
    }

    let now = match parse_datetime(now_iso) {
        Ok(now) => now,
        Err(reason) => {
            return build_license_state(
                false,
                reason,
                String::new(),
                Vec::new(),
                HashMap::new(),
                anchor_required,
            );
        }
    };

    let keyring = match decode_keyring(public_keyring_json) {
        Ok(keyring) => keyring,
        Err(reason) => {
            return build_license_state(
                false,
                reason,
                String::new(),
                Vec::new(),
                HashMap::new(),
                anchor_required,
            );
        }
    };

    let version = match decode_json_document(version_json, "invalid_version_json") {
        Ok(version) => version,
        Err(reason) => {
            return build_license_state(
                false,
                reason,
                String::new(),
                Vec::new(),
                HashMap::new(),
                anchor_required,
            );
        }
    };

    let signed_license = match decode_signed_document(license_json, "license") {
        Ok(signed_license) => signed_license,
        Err(reason) => {
            return build_license_state(
                false,
                reason,
                String::new(),
                Vec::new(),
                HashMap::new(),
                anchor_required,
            );
        }
    };

    if let Err(reason) = verify_payload_signature(&signed_license, &keyring, now) {
        return build_license_state(
            false,
            reason,
            license_id(&signed_license.payload),
            Vec::new(),
            HashMap::new(),
            anchor_required,
        );
    }

    if let Err(reason) =
        verify_license_payload(&signed_license.payload, &fingerprint, now, &version)
    {
        return build_license_state(
            false,
            reason,
            license_id(&signed_license.payload),
            Vec::new(),
            HashMap::new(),
            anchor_required,
        );
    }

    let license_id = license_id(&signed_license.payload);
    let key_id = string_field(&signed_license.payload, "keyId");
    let offline_features = feature_names(value_field(&signed_license.payload, "features"));
    let offline_limits = limit_values(value_field(&signed_license.payload, "limits"));
    let runtime_policy = NativeRuntimePolicy {
        fingerprint_sha256: sha256_hex(fingerprint.as_bytes()),
        activation_id: string_field(&signed_license.payload, "activationId").unwrap_or_default(),
        build_id: version_string(&version, &["buildId"]).unwrap_or_default(),
        build_channel: version_string(&version, &["channel"]).unwrap_or_default(),
    };

    let lease = evaluate_lease(
        lease_json,
        lease_required,
        lease_grace_seconds,
        &signed_license.payload,
        key_id.as_deref(),
        &fingerprint,
        now,
        &version,
        &keyring,
    );

    match lease {
        Ok(LeaseEvaluation {
            valid: true,
            features,
            limits,
            ..
        }) => build_license_state_with_policy(
            true,
            String::new(),
            license_id,
            features.unwrap_or(offline_features),
            limits.unwrap_or(offline_limits),
            anchor_required,
            runtime_policy,
        ),
        Ok(LeaseEvaluation {
            valid: false,
            reason,
            ..
        }) => build_license_state_with_policy(
            false,
            reason,
            license_id,
            Vec::new(),
            HashMap::new(),
            anchor_required,
            runtime_policy,
        ),
        Err(reason) => build_license_state_with_policy(
            false,
            reason,
            license_id,
            Vec::new(),
            HashMap::new(),
            anchor_required,
            runtime_policy,
        ),
    }
}

fn evaluate_lease(
    lease_json: &str,
    lease_required: bool,
    lease_grace_seconds: i64,
    license_payload: &Value,
    license_key_id: Option<&str>,
    fingerprint: &str,
    now: OffsetDateTime,
    version: &Value,
    keyring: &[NativePublicKeyEntry],
) -> Result<LeaseEvaluation, String> {
    if non_empty_value(lease_json).is_none() {
        return Ok(LeaseEvaluation {
            valid: !lease_required,
            reason: if lease_required {
                "missing_lease".to_string()
            } else {
                String::new()
            },
            features: None,
            limits: None,
        });
    }

    let signed_lease = decode_signed_document(lease_json, "lease")?;
    verify_payload_signature(&signed_lease, keyring, now)?;
    verify_lease_payload(
        &signed_lease.payload,
        license_payload,
        license_key_id,
        fingerprint,
        now,
        version,
        lease_grace_seconds,
    )
}

fn verify_license_payload(
    payload: &Value,
    fingerprint: &str,
    now: OffsetDateTime,
    version: &Value,
) -> Result<(), String> {
    verify_time_window(payload, now)?;
    verify_fingerprint(payload, fingerprint)?;
    verify_artifact_constraints(payload, version)
}

fn verify_lease_payload(
    payload: &Value,
    license_payload: &Value,
    license_key_id: Option<&str>,
    fingerprint: &str,
    now: OffsetDateTime,
    version: &Value,
    lease_grace_seconds: i64,
) -> Result<LeaseEvaluation, String> {
    match string_field(payload, "schema").as_deref() {
        Some("sesame-dvr-license-lease-v1") => {}
        _other => return Err("invalid_lease_schema".to_string()),
    }

    let expected_license_id = license_id(license_payload);
    let lease_license_id = string_field(payload, "licenseId");

    if lease_license_id.as_deref() != Some(expected_license_id.as_str()) {
        return Err("license_id_mismatch".to_string());
    }

    match (string_field(payload, "keyId"), license_key_id) {
        (Some(lease_key_id), Some(expected_key_id)) if lease_key_id != expected_key_id => {
            return Err("key_id_mismatch".to_string());
        }
        (None, Some(_expected_key_id)) => return Err("missing_key_id".to_string()),
        _other => {}
    }

    match string_field(payload, "fingerprint") {
        Some(lease_fingerprint) if lease_fingerprint == fingerprint => {}
        Some(_other) => return Err("fingerprint_mismatch".to_string()),
        None => return Err("missing_fingerprint".to_string()),
    }

    verify_lease_build_channel(payload, version)?;

    let valid_until = match string_field(payload, "validUntil") {
        Some(valid_until) => parse_datetime(&valid_until).map_err(|_| "invalid_valid_until")?,
        None => return Err("missing_valid_until".to_string()),
    };

    if now <= valid_until {
        return Ok(LeaseEvaluation {
            valid: true,
            reason: String::new(),
            features: lease_features(payload),
            limits: lease_limits(payload),
        });
    }

    let grace_until = valid_until + Duration::seconds(lease_grace_seconds.max(0));

    if now <= grace_until {
        Ok(LeaseEvaluation {
            valid: true,
            reason: "lease_grace".to_string(),
            features: lease_features(payload),
            limits: lease_limits(payload),
        })
    } else {
        Ok(LeaseEvaluation {
            valid: false,
            reason: "lease_expired".to_string(),
            features: None,
            limits: None,
        })
    }
}

fn decode_signed_document(raw: &str, kind: &str) -> Result<SignedPayload, String> {
    let document = decode_json_document(raw, &format!("invalid_{kind}_json"))?;
    let payload = value_field(&document, "payload")
        .filter(|payload| payload.is_object())
        .cloned()
        .ok_or_else(|| format!("invalid_{kind}_document"))?;
    let signature = string_field(&document, "signature")
        .ok_or_else(|| format!("invalid_{kind}_document"))
        .and_then(|signature| decode_signature(&signature))?;

    Ok(SignedPayload { payload, signature })
}

fn decode_json_document(raw: &str, reason: &str) -> Result<Value, String> {
    serde_json::from_str(raw).map_err(|_| reason.to_string())
}

fn verify_payload_signature(
    signed_payload: &SignedPayload,
    keyring: &[NativePublicKeyEntry],
    now: OffsetDateTime,
) -> Result<(), String> {
    let canonical = canonical_json(&signed_payload.payload)?;
    let key_id = string_field(&signed_payload.payload, "keyId");
    let candidates = keyring_candidates(keyring, key_id.as_deref(), now)?;
    let signature = RsaPkcs1v15Signature::try_from(signed_payload.signature.as_slice())
        .map_err(|_| "invalid_signature_encoding".to_string())?;

    if candidates.iter().any(|entry| {
        let verifier = VerifyingKey::<Sha256>::new(entry.public_key.clone());
        verifier.verify(&canonical, &signature).is_ok()
    }) {
        Ok(())
    } else {
        Err("invalid_signature".to_string())
    }
}

fn decode_signature(signature: &str) -> Result<Vec<u8>, String> {
    general_purpose::URL_SAFE_NO_PAD
        .decode(signature)
        .or_else(|_| general_purpose::STANDARD.decode(signature))
        .map_err(|_| "invalid_signature_encoding".to_string())
}

fn decode_keyring(raw: &str) -> Result<Vec<NativePublicKeyEntry>, String> {
    let decoded = decode_json_document(raw, "invalid_public_keyring")?;
    let keys = if let Some(keys) = decoded.get("keys").and_then(Value::as_array) {
        keys
    } else {
        decoded
            .as_array()
            .ok_or_else(|| "invalid_public_keyring".to_string())?
    };

    let mut entries = Vec::new();

    for entry in keys {
        let object = entry
            .as_object()
            .ok_or_else(|| "invalid_public_keyring".to_string())?;
        let pem = object
            .get("publicKeyPem")
            .and_then(Value::as_str)
            .and_then(non_empty_value)
            .ok_or_else(|| "invalid_public_keyring".to_string())?;
        let public_key = parse_public_key_pem(&pem)?;
        let revoked_at = match object.get("revokedAt").and_then(Value::as_str) {
            Some(value) if !value.trim().is_empty() => {
                Some(parse_datetime(value).map_err(|_| "invalid_public_keyring".to_string())?)
            }
            _other => None,
        };

        entries.push(NativePublicKeyEntry {
            id: string_object_field(entry, "id"),
            aliases: string_array_object_field(entry, "aliases"),
            revoked_at,
            public_key,
        });
    }

    if entries.is_empty() {
        Err("empty_public_keyring".to_string())
    } else {
        Ok(entries)
    }
}

fn parse_public_key_pem(pem: &str) -> Result<RsaPublicKey, String> {
    RsaPublicKey::from_pkcs1_pem(pem)
        .or_else(|_| RsaPublicKey::from_public_key_pem(pem))
        .map_err(|_| "invalid_public_keyring".to_string())
}

fn keyring_candidates<'a>(
    keyring: &'a [NativePublicKeyEntry],
    key_id: Option<&str>,
    now: OffsetDateTime,
) -> Result<Vec<&'a NativePublicKeyEntry>, String> {
    let matching = keyring
        .iter()
        .filter(|entry| keyring_entry_matches(entry, key_id))
        .collect::<Vec<_>>();

    if matching.is_empty() {
        return match key_id {
            Some(key_id) => Err(format!("unknown_license_key_id:{key_id}")),
            None => Err("empty_public_keyring".to_string()),
        };
    }

    let active = matching
        .into_iter()
        .filter(|entry| !entry.revoked_at.is_some_and(|revoked_at| now >= revoked_at))
        .collect::<Vec<_>>();

    if active.is_empty() {
        Err(format!(
            "license_key_revoked:{}",
            key_id.unwrap_or("unknown")
        ))
    } else {
        Ok(active)
    }
}

fn keyring_entry_matches(entry: &NativePublicKeyEntry, key_id: Option<&str>) -> bool {
    match key_id {
        None => true,
        Some(key_id) => {
            (entry.id.is_none() && entry.aliases.is_empty())
                || entry.id.as_deref() == Some(key_id)
                || entry.aliases.iter().any(|alias| alias == key_id)
        }
    }
}

fn verify_time_window(payload: &Value, now: OffsetDateTime) -> Result<(), String> {
    if let Some(not_before) = string_field(payload, "notBefore") {
        let not_before = parse_datetime(&not_before).map_err(|_| "invalid_not_before")?;

        if now < not_before {
            return Err("not_yet_valid".to_string());
        }
    }

    if let Some(expires_at) = string_field(payload, "expiresAt") {
        let expires_at = parse_datetime(&expires_at).map_err(|_| "invalid_expires_at")?;

        if now > expires_at {
            return Err("expired".to_string());
        }
    }

    Ok(())
}

fn verify_fingerprint(payload: &Value, fingerprint: &str) -> Result<(), String> {
    let fingerprints = license_fingerprints(payload);

    if fingerprints.is_empty() {
        return Err("missing_fingerprint".to_string());
    }

    if fingerprints
        .iter()
        .any(|candidate| candidate == fingerprint)
    {
        Ok(())
    } else {
        Err("fingerprint_mismatch".to_string())
    }
}

fn verify_artifact_constraints(payload: &Value, version: &Value) -> Result<(), String> {
    let Some(artifact) = value_field(payload, "artifact").filter(|value| value.is_object()) else {
        return Ok(());
    };

    verify_allowed(
        "channel",
        version_string(version, &["channel"]),
        string_list_field(artifact, "channels", "channel"),
    )?;
    verify_allowed(
        "build id",
        version_string(version, &["buildId"]),
        string_list_field(artifact, "buildIds", "buildId"),
    )?;
    verify_commit_allowed(
        version_string(version, &["commitSha"]),
        string_list_field(artifact, "commitShas", "commitSha"),
    )?;

    if let Some(expected) = value_field(artifact, "protected").and_then(Value::as_bool) {
        match value_field(version, "protected").and_then(Value::as_bool) {
            Some(actual) if actual == expected => {}
            _other => return Err("artifact_constraint_mismatch:protected flag".to_string()),
        }
    }

    if let Some(target) = value_field(artifact, "target").filter(|value| value.is_object()) {
        verify_expected(
            "target os",
            version_string(version, &["target", "os"]),
            string_field(target, "os"),
        )?;
        verify_expected(
            "target arch",
            version_string(version, &["target", "arch"]),
            string_field(target, "arch"),
        )?;
    }

    Ok(())
}

fn verify_lease_build_channel(payload: &Value, version: &Value) -> Result<(), String> {
    let Some(build_channel) = string_field(payload, "buildChannel") else {
        return Ok(());
    };

    match version_string(version, &["channel"]) {
        Some(actual) if actual == build_channel => Ok(()),
        Some(_actual) => Err("lease_constraint_mismatch:build channel".to_string()),
        None => Err("missing_runtime_metadata:channel".to_string()),
    }
}

fn verify_allowed(field: &str, actual: Option<String>, allowed: Vec<String>) -> Result<(), String> {
    if allowed.is_empty() {
        return Ok(());
    }

    match actual {
        Some(actual) if allowed.iter().any(|allowed| allowed == &actual) => Ok(()),
        Some(_actual) => Err(format!("artifact_constraint_mismatch:{field}")),
        None => Err(format!("missing_runtime_metadata:{field}")),
    }
}

fn verify_commit_allowed(actual: Option<String>, allowed: Vec<String>) -> Result<(), String> {
    if allowed.is_empty() {
        return Ok(());
    }

    match actual {
        Some(actual)
            if allowed.iter().any(|allowed| {
                actual == *allowed || actual.starts_with(allowed) || allowed.starts_with(&actual)
            }) =>
        {
            Ok(())
        }
        Some(_actual) => Err("artifact_constraint_mismatch:commit sha".to_string()),
        None => Err("missing_runtime_metadata:commit sha".to_string()),
    }
}

fn verify_expected(
    field: &str,
    actual: Option<String>,
    expected: Option<String>,
) -> Result<(), String> {
    match expected {
        None => Ok(()),
        Some(expected) => match actual {
            Some(actual) if actual == expected => Ok(()),
            Some(_actual) => Err(format!("artifact_constraint_mismatch:{field}")),
            None => Err(format!("missing_runtime_metadata:{field}")),
        },
    }
}

fn parse_datetime(value: &str) -> Result<OffsetDateTime, String> {
    OffsetDateTime::parse(value, &Rfc3339).map_err(|_| "invalid_datetime".to_string())
}

fn canonical_json(value: &Value) -> Result<Vec<u8>, String> {
    let mut output = Vec::new();
    encode_canonical_json_value(value, &mut output)?;
    Ok(output)
}

fn encode_canonical_json_value(value: &Value, output: &mut Vec<u8>) -> Result<(), String> {
    match value {
        Value::Object(map) => {
            output.push(b'{');
            let mut keys = map.keys().collect::<Vec<_>>();
            keys.sort();

            for (index, key) in keys.iter().enumerate() {
                if index > 0 {
                    output.push(b',');
                }

                let encoded_key = serde_json::to_vec(key).map_err(|_| "canonical_json_failed")?;
                output.extend_from_slice(&encoded_key);
                output.push(b':');

                if let Some(value) = map.get(*key) {
                    encode_canonical_json_value(value, output)?;
                }
            }

            output.push(b'}');
            Ok(())
        }
        Value::Array(values) => {
            output.push(b'[');

            for (index, value) in values.iter().enumerate() {
                if index > 0 {
                    output.push(b',');
                }

                encode_canonical_json_value(value, output)?;
            }

            output.push(b']');
            Ok(())
        }
        _other => {
            let encoded = serde_json::to_vec(value).map_err(|_| "canonical_json_failed")?;
            output.extend_from_slice(&encoded);
            Ok(())
        }
    }
}

fn value_field<'a>(value: &'a Value, field: &str) -> Option<&'a Value> {
    value.as_object()?.get(field)
}

fn string_field(value: &Value, field: &str) -> Option<String> {
    value_field(value, field)
        .and_then(Value::as_str)
        .and_then(non_empty_value)
}

fn string_object_field(value: &Value, field: &str) -> Option<String> {
    string_field(value, field)
}

fn string_array_object_field(value: &Value, field: &str) -> Vec<String> {
    value_field(value, field)
        .and_then(Value::as_array)
        .map(|values| {
            values
                .iter()
                .filter_map(Value::as_str)
                .filter_map(non_empty_value)
                .collect::<Vec<_>>()
        })
        .unwrap_or_default()
}

fn string_list_field(value: &Value, plural_field: &str, singular_field: &str) -> Vec<String> {
    let plural = string_array_object_field(value, plural_field);

    if !plural.is_empty() {
        plural
    } else {
        string_field(value, singular_field)
            .map(|value| vec![value])
            .unwrap_or_default()
    }
}

fn version_string(version: &Value, path: &[&str]) -> Option<String> {
    let mut current = version;

    for key in path {
        current = value_field(current, key)?;
    }

    current.as_str().and_then(non_empty_value)
}

fn license_id(payload: &Value) -> String {
    string_field(payload, "licenseId").unwrap_or_default()
}

fn license_fingerprints(payload: &Value) -> Vec<String> {
    let plural = string_array_object_field(payload, "fingerprints");

    if !plural.is_empty() {
        plural
    } else {
        string_field(payload, "fingerprint")
            .map(|fingerprint| vec![fingerprint])
            .unwrap_or_default()
    }
}

fn lease_features(payload: &Value) -> Option<Vec<String>> {
    value_field(payload, "features").map(|features| feature_names(Some(features)))
}

fn lease_limits(payload: &Value) -> Option<HashMap<String, i64>> {
    value_field(payload, "limits").map(|limits| limit_values(Some(limits)))
}

fn feature_names(value: Option<&Value>) -> Vec<String> {
    match value {
        Some(Value::Array(values)) => normalize_feature_names(
            values
                .iter()
                .filter_map(Value::as_str)
                .map(ToString::to_string)
                .collect::<Vec<_>>(),
        ),
        Some(Value::Object(map)) => normalize_feature_names(
            map.iter()
                .filter_map(|(feature, enabled)| {
                    if json_truthy(enabled) {
                        Some(feature.clone())
                    } else {
                        None
                    }
                })
                .collect::<Vec<_>>(),
        ),
        _other => Vec::new(),
    }
}

fn limit_values(value: Option<&Value>) -> HashMap<String, i64> {
    let Some(Value::Object(map)) = value else {
        return HashMap::new();
    };

    map.iter()
        .filter_map(|(name, value)| {
            let name = non_empty_value(name)?;
            let limit = integer_value(value)?;
            Some((name, limit))
        })
        .collect::<HashMap<_, _>>()
}

fn integer_value(value: &Value) -> Option<i64> {
    match value {
        Value::Number(number) => number.as_i64(),
        Value::String(value) => value.trim().parse::<i64>().ok(),
        _other => None,
    }
}

fn json_truthy(value: &Value) -> bool {
    match value {
        Value::Bool(value) => *value,
        Value::Number(value) => value.as_i64() == Some(1) || value.as_u64() == Some(1),
        Value::String(value) => matches!(value.trim().to_lowercase().as_str(), "1" | "true"),
        _other => false,
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_license_load_json<'a>(
    env: Env<'a>,
    license_json: String,
    lease_json: String,
    fingerprint: String,
    now_iso: String,
    version_json: String,
    public_keyring_json: String,
    license_required: bool,
    lease_required: bool,
    lease_grace_seconds: i64,
    anchor_required: bool,
) -> NifResult<Term<'a>> {
    let state = evaluate_signed_license(
        &license_json,
        &lease_json,
        &fingerprint,
        &now_iso,
        &version_json,
        &public_keyring_json,
        license_required,
        lease_required,
        lease_grace_seconds,
        anchor_required,
    );

    match store_license_state(state) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif]
fn nif_license_load<'a>(
    env: Env<'a>,
    valid: bool,
    reason: String,
    license_id: String,
    features: Vec<String>,
) -> NifResult<Term<'a>> {
    let state = build_license_state(valid, reason, license_id, features, HashMap::new(), false);

    match store_license_state(state) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif]
fn nif_license_load_guard<'a>(
    env: Env<'a>,
    valid: bool,
    reason: String,
    license_id: String,
    features: Vec<String>,
    anchor_required: bool,
) -> NifResult<Term<'a>> {
    let state = build_license_state(
        valid,
        reason,
        license_id,
        features,
        HashMap::new(),
        anchor_required,
    );

    match store_license_state(state) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif]
fn nif_license_clear<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    match NATIVE_LICENSE_STATE.lock() {
        Ok(mut guard) => {
            *guard = NativeLicenseState::default();
            Ok(atoms::ok().encode(env))
        }
        Err(_) => Ok((atoms::error(), "license_state_lock_poisoned").encode(env)),
    }
}

#[rustler::nif]
fn nif_license_status<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let state = license_snapshot();

    Term::map_new(env)
        .map_put("loaded", state.loaded)?
        .map_put("valid", state.valid)?
        .map_put("reason", state.reason)?
        .map_put("licenseId", state.license_id)?
        .map_put("features", state.features)?
        .map_put("anchorRequired", state.anchor_required)
}

#[rustler::nif]
fn nif_license_require_any_feature<'a>(env: Env<'a>, features: Vec<String>) -> NifResult<Term<'a>> {
    match require_any_owned(&features) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(error) => Ok((atoms::error(), error_term(env, error)).encode(env)),
    }
}

#[rustler::nif]
fn nif_license_require_limit_available<'a>(
    env: Env<'a>,
    name: String,
    used: u64,
) -> NifResult<Term<'a>> {
    match require_limit_available(&name, used as usize) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(error) => Ok((atoms::error(), error_term(env, error)).encode(env)),
    }
}

#[rustler::nif]
fn nif_license_capabilities<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    match require_any_owned(&[]) {
        Ok(()) => Ok(license_snapshot().features.encode(env)),
        Err(error) => Ok((atoms::error(), error_term(env, error)).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_anchor_load<'a>(env: Env<'a>, path: String, expected_sha256: String) -> NifResult<Term<'a>> {
    anchor_load_impl(env, path, expected_sha256, String::new(), false)
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_anchor_load_with_key<'a>(
    env: Env<'a>,
    path: String,
    expected_sha256: String,
    expected_anchor_key_sha256: String,
) -> NifResult<Term<'a>> {
    anchor_load_impl(env, path, expected_sha256, expected_anchor_key_sha256, true)
}

fn anchor_load_impl<'a>(
    env: Env<'a>,
    path: String,
    expected_sha256: String,
    expected_anchor_key_sha256: String,
    require_metadata: bool,
) -> NifResult<Term<'a>> {
    let path = match non_empty_value(&path) {
        Some(path) => path,
        None => {
            let _ = store_anchor_runtime(None);
            let _ = store_anchor_state(anchor_error_state(
                false,
                String::new(),
                String::new(),
                "anchor_path_missing".to_string(),
            ));
            return Ok((atoms::error(), "anchor_path_missing").encode(env));
        }
    };

    let bytes = match fs::read(&path) {
        Ok(bytes) => bytes,
        Err(error) => {
            let reason = format!("anchor_read_failed:{error}");
            let _ = store_anchor_runtime(None);
            let _ = store_anchor_state(anchor_error_state(
                false,
                path,
                String::new(),
                reason.clone(),
            ));
            return Ok((atoms::error(), reason).encode(env));
        }
    };

    let actual_sha256 = sha256_hex(&bytes);
    let expected_sha256 = non_empty_value(&expected_sha256);

    if let Some(expected_sha256) = expected_sha256 {
        if !actual_sha256.eq_ignore_ascii_case(&expected_sha256) {
            let reason = "anchor_sha256_mismatch".to_string();
            let _ = store_anchor_runtime(None);
            let _ = store_anchor_state(anchor_error_state(
                true,
                path,
                actual_sha256,
                reason.clone(),
            ));
            return Ok((atoms::error(), reason).encode(env));
        }
    }

    let (metadata, runtime, init_state, handshake_state) = if require_metadata {
        match load_anchor_runtime(
            &path,
            non_empty_value(&expected_anchor_key_sha256).as_deref(),
        ) {
            Ok((metadata, runtime, init_state, handshake_state)) => {
                (Some(metadata), Some(runtime), init_state, handshake_state)
            }
            Err(reason) => {
                let _ = store_anchor_runtime(None);
                let _ = store_anchor_state(anchor_error_state(
                    true,
                    path,
                    actual_sha256,
                    reason.clone(),
                ));
                return Ok((atoms::error(), reason).encode(env));
            }
        }
    } else {
        (None, None, None, None)
    };

    if let Err(reason) = store_anchor_runtime(runtime) {
        let _ = store_anchor_state(anchor_error_state(
            true,
            path,
            actual_sha256,
            reason.to_string(),
        ));
        return Ok((atoms::error(), reason).encode(env));
    }

    match store_anchor_state(NativeAnchorState {
        loaded: true,
        valid: true,
        reason: String::new(),
        path,
        sha256: actual_sha256,
        abi_version: metadata.as_ref().map(|metadata| metadata.abi_version),
        handshake: metadata
            .as_ref()
            .map(|metadata| metadata.handshake.clone())
            .unwrap_or_default(),
        anchor_key_sha256: metadata
            .as_ref()
            .map(|metadata| metadata.anchor_key_sha256.clone())
            .unwrap_or_default(),
        fingerprint_sha256: metadata
            .as_ref()
            .map(|metadata| metadata.fingerprint_sha256.clone())
            .unwrap_or_default(),
        activation_id: metadata
            .as_ref()
            .map(|metadata| metadata.activation_id.clone())
            .unwrap_or_default(),
        license_id: metadata
            .as_ref()
            .map(|metadata| metadata.license_id.clone())
            .unwrap_or_default(),
        build_id: metadata
            .as_ref()
            .map(|metadata| metadata.build_id.clone())
            .unwrap_or_default(),
        build_channel: metadata
            .as_ref()
            .map(|metadata| metadata.build_channel.clone())
            .unwrap_or_default(),
        policy_id: metadata
            .as_ref()
            .map(|metadata| metadata.policy_id.clone())
            .unwrap_or_default(),
        development_key: metadata
            .as_ref()
            .map(|metadata| metadata.development_key)
            .unwrap_or(false),
        init_ok: init_state.as_ref().map(|init| init.ok).unwrap_or(false),
        init_reason: init_state
            .as_ref()
            .map(|init| init.reason.clone())
            .unwrap_or_default(),
        init_plan_key: init_state
            .as_ref()
            .map(|init| init.plan_key.clone())
            .unwrap_or_default(),
        init_json: init_state
            .as_ref()
            .map(|init| init.raw_json.clone())
            .unwrap_or_default(),
        handshake_ok: handshake_state
            .as_ref()
            .map(|handshake| handshake.ok)
            .unwrap_or(false),
        handshake_reason: handshake_state
            .as_ref()
            .map(|handshake| handshake.reason.clone())
            .unwrap_or_default(),
        handshake_challenge_sha256: handshake_state
            .as_ref()
            .map(|handshake| handshake.challenge_sha256.clone())
            .unwrap_or_default(),
        handshake_response_sha256: handshake_state
            .as_ref()
            .map(|handshake| handshake.response_sha256.clone())
            .unwrap_or_default(),
        metadata_json: metadata
            .as_ref()
            .map(|metadata| metadata.raw_json.clone())
            .unwrap_or_default(),
    }) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif]
fn nif_anchor_clear<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let _ = store_anchor_runtime(None);

    match store_anchor_state(NativeAnchorState::default()) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif]
fn nif_anchor_refresh_handshake<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    match refresh_anchor_handshake() {
        Ok(_) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif]
fn nif_anchor_status<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let state = anchor_snapshot();
    let functions = Term::map_new(env).map_put(
        "segmentIndexRangeBoundary",
        anchor_has_segment_index_range_boundary(),
    )?;
    let functions = functions.map_put(
        "segmentIndexRangeBatchBoundary",
        anchor_has_segment_index_range_batch_boundary(),
    )?;
    let functions = functions.map_put(
        "segmentIndexNormalizeEntriesBatch",
        anchor_has_segment_index_normalize_entries_boundary(),
    )?;
    let functions = functions.map_put("hlsPlaylistFinalize", anchor_has_hls_playlist_finalize())?;
    let functions = functions.map_put("ingestTimestampPlan", anchor_has_ingest_timestamp_plan())?;
    let functions = functions.map_put("codecSamplePlan", anchor_has_codec_sample_plan())?;
    let functions =
        functions.map_put("anchorChallengeResponse", anchor_has_challenge_response())?;
    let functions = functions.map_put("anchorInit", anchor_has_init())?;
    let functions = functions.map_put("anchorCapabilities", anchor_has_capabilities())?;
    let capabilities_json = anchor_capabilities_json();

    Term::map_new(env)
        .map_put("loaded", state.loaded)?
        .map_put("valid", state.valid)?
        .map_put("reason", state.reason)?
        .map_put("path", state.path)?
        .map_put("sha256", state.sha256)?
        .map_put("abiVersion", state.abi_version)?
        .map_put("handshake", state.handshake)?
        .map_put("anchorKeySha256", state.anchor_key_sha256)?
        .map_put("fingerprintSha256", state.fingerprint_sha256)?
        .map_put("activationId", state.activation_id)?
        .map_put("licenseId", state.license_id)?
        .map_put("buildId", state.build_id)?
        .map_put("buildChannel", state.build_channel)?
        .map_put("policyId", state.policy_id)?
        .map_put("developmentKey", state.development_key)?
        .map_put("initOk", state.init_ok)?
        .map_put("initReason", state.init_reason)?
        .map_put("initPlanKey", state.init_plan_key)?
        .map_put("initJson", state.init_json)?
        .map_put("handshakeOk", state.handshake_ok)?
        .map_put("handshakeReason", state.handshake_reason)?
        .map_put("handshakeChallengeSha256", state.handshake_challenge_sha256)?
        .map_put("handshakeResponseSha256", state.handshake_response_sha256)?
        .map_put("functions", functions)?
        .map_put("capabilitiesJson", capabilities_json)?
        .map_put("metadataJson", state.metadata_json)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_hls_playlist_finalize<'a>(env: Env<'a>, playlist: String) -> NifResult<Term<'a>> {
    match hls_playlist_finalize(&playlist) {
        Ok(Some(finalized)) => Ok((atoms::ok(), finalized).encode(env)),
        Ok(None) => Ok((atoms::ok(), playlist).encode(env)),
        Err(error) => Ok((atoms::error(), error_term(env, error)).encode(env)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use rand::rngs::OsRng;
    use rsa::pkcs1::{EncodeRsaPublicKey, LineEnding};
    use rsa::pkcs1v15::SigningKey;
    use rsa::signature::{SignatureEncoding, Signer};
    use rsa::RsaPrivateKey;
    use serde_json::json;

    const NOW: &str = "2026-04-28T12:00:00Z";
    const VERSION_JSON: &str = r#"{
      "buildId":"build-20260428",
      "channel":"bootstrap-customer-specific",
      "commitSha":"abcdef1234567890",
      "protected":true,
      "target":{"os":"linux","arch":"amd64"}
    }"#;

    #[test]
    fn signed_license_load_accepts_valid_payload() {
        let fixture = signed_license_fixture(json!({
            "schema": "sesame-dvr-license-v2",
            "licenseId": "lic-rust-test",
            "fingerprints": ["host-fp"],
            "issuedAt": "2026-04-28T00:00:00Z",
            "expiresAt": "2026-04-29T00:00:00Z",
            "keyId": "test-key",
            "features": ["protected", "webrtc_whep"],
            "limits": {"maxStreams": 4},
            "artifact": {
                "channels": ["bootstrap-customer-specific"],
                "protected": true,
                "target": {"os": "linux", "arch": "amd64"}
            }
        }));

        let state = evaluate_signed_license(
            &fixture.document_json,
            "",
            "host-fp",
            NOW,
            VERSION_JSON,
            &fixture.keyring_json,
            true,
            false,
            86_400,
            false,
        );

        assert!(state.loaded);
        assert!(state.valid);
        assert_eq!(state.license_id, "lic-rust-test");
        assert_eq!(state.features, vec!["protected", "webrtc_whep"]);
        assert_eq!(state.limits.get("maxStreams"), Some(&4));
    }

    #[test]
    fn signed_license_load_rejects_tampered_payload() {
        let mut fixture = signed_license_fixture(json!({
            "schema": "sesame-dvr-license-v2",
            "licenseId": "lic-rust-test",
            "fingerprints": ["host-fp"],
            "issuedAt": "2026-04-28T00:00:00Z",
            "expiresAt": "2026-04-29T00:00:00Z",
            "keyId": "test-key",
            "features": ["protected"]
        }));

        fixture.document["payload"]["features"] = json!(["protected", "ptz"]);
        fixture.document_json = serde_json::to_string(&fixture.document).unwrap();

        let state = evaluate_signed_license(
            &fixture.document_json,
            "",
            "host-fp",
            NOW,
            VERSION_JSON,
            &fixture.keyring_json,
            true,
            false,
            86_400,
            false,
        );

        assert!(state.loaded);
        assert!(!state.valid);
        assert_eq!(state.reason, "invalid_signature");
    }

    #[test]
    fn signed_license_load_rejects_expired_payload() {
        let fixture = signed_license_fixture(json!({
            "schema": "sesame-dvr-license-v2",
            "licenseId": "lic-rust-test",
            "fingerprints": ["host-fp"],
            "issuedAt": "2026-04-27T00:00:00Z",
            "expiresAt": "2026-04-28T00:00:00Z",
            "keyId": "test-key",
            "features": ["protected"]
        }));

        let state = evaluate_signed_license(
            &fixture.document_json,
            "",
            "host-fp",
            NOW,
            VERSION_JSON,
            &fixture.keyring_json,
            true,
            false,
            86_400,
            false,
        );

        assert!(state.loaded);
        assert!(!state.valid);
        assert_eq!(state.reason, "expired");
    }

    #[test]
    fn signed_license_load_rejects_fingerprint_mismatch() {
        let fixture = signed_license_fixture(json!({
            "schema": "sesame-dvr-license-v2",
            "licenseId": "lic-rust-test",
            "fingerprints": ["other-fp"],
            "issuedAt": "2026-04-28T00:00:00Z",
            "expiresAt": "2026-04-29T00:00:00Z",
            "keyId": "test-key",
            "features": ["protected"]
        }));

        let state = evaluate_signed_license(
            &fixture.document_json,
            "",
            "host-fp",
            NOW,
            VERSION_JSON,
            &fixture.keyring_json,
            true,
            false,
            86_400,
            false,
        );

        assert!(state.loaded);
        assert!(!state.valid);
        assert_eq!(state.reason, "fingerprint_mismatch");
    }

    #[test]
    fn anchor_metadata_accepts_expected_key_sha256() {
        let anchor_key = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
        let raw = json!({
            "schema": ANCHOR_SCHEMA,
            "abiVersion": ANCHOR_ABI_VERSION,
            "handshake": "hmac-sha256-v1",
            "anchorKeySha256": anchor_key,
            "developmentKey": false
        })
        .to_string();

        let metadata =
            decode_anchor_metadata_json(&raw, ANCHOR_ABI_VERSION, Some(anchor_key)).unwrap();

        assert_eq!(metadata.abi_version, ANCHOR_ABI_VERSION);
        assert_eq!(metadata.handshake, "hmac-sha256-v1");
        assert_eq!(metadata.anchor_key_sha256, anchor_key);
        assert!(!metadata.development_key);
    }

    #[test]
    fn anchor_metadata_rejects_key_sha256_mismatch() {
        let raw = json!({
            "schema": ANCHOR_SCHEMA,
            "abiVersion": ANCHOR_ABI_VERSION,
            "handshake": "hmac-sha256-v1",
            "anchorKeySha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
            "developmentKey": false
        })
        .to_string();

        assert_eq!(
            decode_anchor_metadata_json(&raw, ANCHOR_ABI_VERSION, Some("other")).unwrap_err(),
            "anchor_key_sha256_mismatch"
        );
    }

    #[test]
    fn anchor_metadata_rejects_development_key_when_pinned() {
        let anchor_key = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
        let raw = json!({
            "schema": ANCHOR_SCHEMA,
            "abiVersion": ANCHOR_ABI_VERSION,
            "handshake": "hmac-sha256-v1",
            "anchorKeySha256": anchor_key,
            "developmentKey": true
        })
        .to_string();

        assert_eq!(
            decode_anchor_metadata_json(&raw, ANCHOR_ABI_VERSION, Some(anchor_key)).unwrap_err(),
            "anchor_development_key"
        );
    }

    #[test]
    fn anchor_init_json_requires_ok_plan_key() {
        let plan_key = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
        let raw = json!({
            "schema": ANCHOR_INIT_SCHEMA,
            "abiVersion": ANCHOR_ABI_VERSION,
            "ok": true,
            "reason": null,
            "planKey": plan_key
        })
        .to_string();

        let init = decode_anchor_init_json(&raw).unwrap();

        assert!(init.ok);
        assert_eq!(init.plan_key, plan_key);
        assert_eq!(init.reason, "");
        assert_eq!(init.raw_json, raw);
    }

    #[test]
    fn anchor_init_json_rejects_anchor_reason() {
        let raw = json!({
            "schema": ANCHOR_INIT_SCHEMA,
            "abiVersion": ANCHOR_ABI_VERSION,
            "ok": false,
            "reason": "anchor_build_id_mismatch",
            "planKey": "ignored"
        })
        .to_string();

        assert_eq!(
            decode_anchor_init_json(&raw).unwrap_err(),
            "anchor_build_id_mismatch"
        );
    }

    #[test]
    fn hls_playlist_anchor_tag_is_inserted_before_endlist() {
        let playlist = "#EXTM3U\n#EXTINF:4.000,\nsegment.fmp4\n#EXT-X-ENDLIST";
        let finalized = append_playlist_tag(playlist, "# sesame-dvr-anchor:test\n");

        assert!(finalized.contains("segment.fmp4\n# sesame-dvr-anchor:test\n#EXT-X-ENDLIST"));
    }

    struct SignedLicenseFixture {
        document: Value,
        document_json: String,
        keyring_json: String,
    }

    fn signed_license_fixture(payload: Value) -> SignedLicenseFixture {
        let mut rng = OsRng;
        let private_key = RsaPrivateKey::new(&mut rng, 1024).unwrap();
        let public_key = RsaPublicKey::from(&private_key);
        let signing_key = SigningKey::<Sha256>::new(private_key);
        let signature = signing_key.sign(&canonical_json(&payload).unwrap());
        let signature = general_purpose::URL_SAFE_NO_PAD.encode(signature.to_bytes());
        let public_key_pem = public_key.to_pkcs1_pem(LineEnding::LF).unwrap();
        let document = json!({"payload": payload, "signature": signature});
        let keyring =
            json!({"keys": [{"id": "test-key", "aliases": [], "publicKeyPem": public_key_pem}]});

        SignedLicenseFixture {
            document_json: serde_json::to_string(&document).unwrap(),
            document,
            keyring_json: serde_json::to_string(&keyring).unwrap(),
        }
    }
}
