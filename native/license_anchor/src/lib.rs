use hmac::{Hmac, Mac};
use sha2::{Digest, Sha256};
use std::ffi::c_uchar;
use std::ptr;
use std::slice;

pub const SESAME_ANCHOR_ABI_VERSION: u32 = 1;
pub const SESAME_ANCHOR_HANDSHAKE: &str = "hmac-sha256-v1";

const FINGERPRINT_SHA256: &str = match option_env!("SESAME_DVR_ANCHOR_FINGERPRINT_SHA256") {
    Some(value) => value,
    None => "",
};
const ACTIVATION_ID: &str = match option_env!("SESAME_DVR_ANCHOR_ACTIVATION_ID") {
    Some(value) => value,
    None => "",
};
const LICENSE_ID: &str = match option_env!("SESAME_DVR_ANCHOR_LICENSE_ID") {
    Some(value) => value,
    None => "",
};
const BUILD_ID: &str = match option_env!("SESAME_DVR_ANCHOR_BUILD_ID") {
    Some(value) => value,
    None => "",
};
const BUILD_CHANNEL: &str = match option_env!("SESAME_DVR_ANCHOR_BUILD_CHANNEL") {
    Some(value) => value,
    None => "",
};
const POLICY_ID: &str = match option_env!("SESAME_DVR_ANCHOR_POLICY_ID") {
    Some(value) => value,
    None => "",
};
include!(concat!(env!("OUT_DIR"), "/anchor_secret_obfuscated.rs"));

#[no_mangle]
pub extern "C" fn sesame_anchor_abi_version() -> u32 {
    SESAME_ANCHOR_ABI_VERSION
}

#[no_mangle]
pub unsafe extern "C" fn sesame_anchor_metadata_json_write(
    out_ptr: *mut c_uchar,
    out_len: usize,
) -> usize {
    write_buffer(metadata_json().as_bytes(), out_ptr, out_len)
}

#[no_mangle]
pub unsafe extern "C" fn sesame_anchor_challenge_response_write(
    challenge_ptr: *const c_uchar,
    challenge_len: usize,
    out_ptr: *mut c_uchar,
    out_len: usize,
) -> usize {
    let challenge = if challenge_ptr.is_null() || challenge_len == 0 {
        &[]
    } else {
        slice::from_raw_parts(challenge_ptr, challenge_len)
    };

    let response = anchor_challenge_response(challenge);
    write_buffer(response.as_bytes(), out_ptr, out_len)
}

#[no_mangle]
pub unsafe extern "C" fn sesame_anchor_capabilities_json_write(
    out_ptr: *mut c_uchar,
    out_len: usize,
) -> usize {
    write_buffer(capabilities_json().as_bytes(), out_ptr, out_len)
}

#[no_mangle]
pub unsafe extern "C" fn sesame_anchor_init_json_write(
    fingerprint_sha256_ptr: *const c_uchar,
    fingerprint_sha256_len: usize,
    activation_id_ptr: *const c_uchar,
    activation_id_len: usize,
    license_id_ptr: *const c_uchar,
    license_id_len: usize,
    build_id_ptr: *const c_uchar,
    build_id_len: usize,
    build_channel_ptr: *const c_uchar,
    build_channel_len: usize,
    out_ptr: *mut c_uchar,
    out_len: usize,
) -> usize {
    let fingerprint_sha256 = read_string(fingerprint_sha256_ptr, fingerprint_sha256_len);
    let activation_id = read_string(activation_id_ptr, activation_id_len);
    let license_id = read_string(license_id_ptr, license_id_len);
    let build_id = read_string(build_id_ptr, build_id_len);
    let build_channel = read_string(build_channel_ptr, build_channel_len);

    let init = init_json(
        &fingerprint_sha256,
        &activation_id,
        &license_id,
        &build_id,
        &build_channel,
    );

    write_buffer(init.as_bytes(), out_ptr, out_len)
}

#[no_mangle]
pub extern "C" fn sesame_anchor_segment_index_finalize_range_duration_us(
    range_from_unix: i64,
    range_end_unix_us: i64,
) -> u64 {
    finalize_range_duration_us(range_from_unix, range_end_unix_us)
}

#[no_mangle]
pub unsafe extern "C" fn sesame_anchor_segment_index_finalize_range_durations_us(
    range_from_unix_ptr: *const i64,
    range_end_unix_us_ptr: *const i64,
    out_duration_us_ptr: *mut u64,
    count: usize,
) -> usize {
    if count == 0 {
        return 0;
    }

    if range_from_unix_ptr.is_null()
        || range_end_unix_us_ptr.is_null()
        || out_duration_us_ptr.is_null()
    {
        return 0;
    }

    let range_from_unix = slice::from_raw_parts(range_from_unix_ptr, count);
    let range_end_unix_us = slice::from_raw_parts(range_end_unix_us_ptr, count);
    let out_duration_us = slice::from_raw_parts_mut(out_duration_us_ptr, count);

    for index in 0..count {
        out_duration_us[index] =
            finalize_range_duration_us(range_from_unix[index], range_end_unix_us[index]);
    }

    count
}

#[no_mangle]
pub unsafe extern "C" fn sesame_anchor_segment_index_normalize_entry_durations_us(
    entry_unix_ptr: *const i64,
    entry_duration_us_ptr: *const i64,
    entry_exact_ptr: *const u8,
    out_duration_us_ptr: *mut u64,
    count: usize,
    segment_duration_us: u64,
) -> usize {
    if count == 0 {
        return 0;
    }

    if entry_unix_ptr.is_null()
        || entry_duration_us_ptr.is_null()
        || entry_exact_ptr.is_null()
        || out_duration_us_ptr.is_null()
    {
        return 0;
    }

    let entry_unix = slice::from_raw_parts(entry_unix_ptr, count);
    let entry_duration_us = slice::from_raw_parts(entry_duration_us_ptr, count);
    let entry_exact = slice::from_raw_parts(entry_exact_ptr, count);
    let out_duration_us = slice::from_raw_parts_mut(out_duration_us_ptr, count);
    let durations = normalize_entry_durations_us(
        entry_unix,
        entry_duration_us,
        entry_exact,
        segment_duration_us,
    );

    out_duration_us.copy_from_slice(&durations);
    count
}

#[no_mangle]
pub unsafe extern "C" fn sesame_anchor_hls_playlist_tag_write(
    playlist_ptr: *const c_uchar,
    playlist_len: usize,
    out_ptr: *mut c_uchar,
    out_len: usize,
) -> usize {
    let playlist = if playlist_ptr.is_null() || playlist_len == 0 {
        &[]
    } else {
        slice::from_raw_parts(playlist_ptr, playlist_len)
    };

    let tag = hls_playlist_anchor_tag(playlist);
    write_buffer(tag.as_bytes(), out_ptr, out_len)
}

#[no_mangle]
pub unsafe extern "C" fn sesame_anchor_ingest_timestamp_plan_json_write(
    camera_name_ptr: *const c_uchar,
    camera_name_len: usize,
    source_ptr: *const c_uchar,
    source_len: usize,
    copy_audio: u8,
    out_ptr: *mut c_uchar,
    out_len: usize,
) -> usize {
    let camera_name = read_string(camera_name_ptr, camera_name_len);
    let source = read_string(source_ptr, source_len);
    let plan = ingest_timestamp_plan_json(&camera_name, &source, copy_audio != 0);

    write_buffer(plan.as_bytes(), out_ptr, out_len)
}

#[no_mangle]
pub unsafe extern "C" fn sesame_anchor_codec_sample_plan_json_write(
    camera_name_ptr: *const c_uchar,
    camera_name_len: usize,
    video_codec_ptr: *const c_uchar,
    video_codec_len: usize,
    audio_codec_ptr: *const c_uchar,
    audio_codec_len: usize,
    out_ptr: *mut c_uchar,
    out_len: usize,
) -> usize {
    let camera_name = read_string(camera_name_ptr, camera_name_len);
    let video_codec = read_string(video_codec_ptr, video_codec_len);
    let audio_codec = read_string(audio_codec_ptr, audio_codec_len);
    let plan = codec_sample_plan_json(&camera_name, &video_codec, &audio_codec);

    write_buffer(plan.as_bytes(), out_ptr, out_len)
}

fn finalize_range_duration_us(range_from_unix: i64, range_end_unix_us: i64) -> u64 {
    let start_us = i128::from(range_from_unix) * 1_000_000;
    let end_us = i128::from(range_end_unix_us);

    if end_us <= start_us {
        return 0;
    }

    let duration_us = end_us - start_us;
    duration_us.min(i128::from(u64::MAX)) as u64
}

fn normalize_entry_durations_us(
    entry_unix: &[i64],
    entry_duration_us: &[i64],
    entry_exact: &[u8],
    segment_duration_us: u64,
) -> Vec<u64> {
    let expected = expected_entry_duration_us(entry_unix, segment_duration_us);

    entry_unix
        .iter()
        .enumerate()
        .map(|(index, unix)| {
            let provided = positive_duration_us(entry_duration_us[index]);

            if entry_exact[index] != 0 {
                return provided.unwrap_or(expected);
            }

            if let Some(next_unix) = entry_unix.get(index + 1) {
                let delta_us = i128::from(*next_unix - *unix) * 1_000_000;

                if delta_us > 0 && delta_us <= i128::from(expected) * 3 / 2 {
                    return delta_us.min(i128::from(u64::MAX)) as u64;
                }
            }

            provided.unwrap_or(expected)
        })
        .collect()
}

fn expected_entry_duration_us(entry_unix: &[i64], segment_duration_us: u64) -> u64 {
    let fallback = segment_duration_us.max(1_000_000);
    let max_candidate = (fallback * 6).max(30_000_000);
    let mut candidates = entry_unix
        .windows(2)
        .filter_map(|window| {
            let delta_us = i128::from(window[1] - window[0]) * 1_000_000;

            if delta_us > 0 && delta_us <= i128::from(max_candidate) {
                Some(delta_us as u64)
            } else {
                None
            }
        })
        .collect::<Vec<_>>();

    candidates.sort_unstable();

    match candidates.len() {
        0 | 1 => fallback,
        len => fallback.max(candidates[(len - 1) / 4]),
    }
}

fn positive_duration_us(duration_us: i64) -> Option<u64> {
    u64::try_from(duration_us).ok().filter(|value| *value > 0)
}

fn hls_playlist_anchor_tag(playlist: &[u8]) -> String {
    let secret = anchor_secret_bytes();
    let mut mac = Hmac::<Sha256>::new_from_slice(&secret).expect("HMAC accepts any key length");

    mac.update(b"hls-playlist-finalize-v1");
    mac.update(&[0]);
    mac.update(FINGERPRINT_SHA256.as_bytes());
    mac.update(&[0]);
    mac.update(ACTIVATION_ID.as_bytes());
    mac.update(&[0]);
    mac.update(LICENSE_ID.as_bytes());
    mac.update(&[0]);
    mac.update(BUILD_ID.as_bytes());
    mac.update(&[0]);
    mac.update(BUILD_CHANNEL.as_bytes());
    mac.update(&[0]);
    mac.update(POLICY_ID.as_bytes());
    mac.update(&[0]);
    mac.update(playlist);

    format!(
        "# sesame-dvr-anchor:{}\n",
        hex_encode(&mac.finalize().into_bytes())
    )
}

fn ingest_timestamp_plan_json(camera_name: &str, source: &str, copy_audio: bool) -> String {
    format!(
        "{{\"schema\":\"sesame-dvr-anchor-ingest-timestamp-plan-v1\",\
         \"abiVersion\":{},\
         \"ok\":true,\
         \"planKey\":\"{}\",\
         \"timestampNormalize\":true,\
         \"rtpWrap\":true,\
         \"monotonicDts\":true,\
         \"ptsClamp\":true}}",
        SESAME_ANCHOR_ABI_VERSION,
        ingest_timestamp_plan_key(camera_name, source, copy_audio)
    )
}

fn ingest_timestamp_plan_key(camera_name: &str, source: &str, copy_audio: bool) -> String {
    let secret = anchor_secret_bytes();
    let mut mac = Hmac::<Sha256>::new_from_slice(&secret).expect("HMAC accepts any key length");

    mac.update(b"ingest-timestamp-plan-v1");
    mac.update(&[0]);
    mac.update(FINGERPRINT_SHA256.as_bytes());
    mac.update(&[0]);
    mac.update(ACTIVATION_ID.as_bytes());
    mac.update(&[0]);
    mac.update(LICENSE_ID.as_bytes());
    mac.update(&[0]);
    mac.update(BUILD_ID.as_bytes());
    mac.update(&[0]);
    mac.update(BUILD_CHANNEL.as_bytes());
    mac.update(&[0]);
    mac.update(POLICY_ID.as_bytes());
    mac.update(&[0]);
    mac.update(camera_name.as_bytes());
    mac.update(&[0]);
    mac.update(source.as_bytes());
    mac.update(&[0]);
    mac.update(if copy_audio {
        b"copy-audio"
    } else {
        b"no-audio"
    });

    hex_encode(&mac.finalize().into_bytes())
}

fn codec_sample_plan_json(camera_name: &str, video_codec: &str, audio_codec: &str) -> String {
    format!(
        "{{\"schema\":\"sesame-dvr-anchor-codec-sample-plan-v1\",\
         \"abiVersion\":{},\
         \"ok\":true,\
         \"planKey\":\"{}\",\
         \"writeVideoSamples\":true,\
         \"writeAudioSamples\":true,\
         \"fallbackDurationMs\":33}}",
        SESAME_ANCHOR_ABI_VERSION,
        codec_sample_plan_key(camera_name, video_codec, audio_codec)
    )
}

fn codec_sample_plan_key(camera_name: &str, video_codec: &str, audio_codec: &str) -> String {
    let secret = anchor_secret_bytes();
    let mut mac = Hmac::<Sha256>::new_from_slice(&secret).expect("HMAC accepts any key length");

    mac.update(b"codec-sample-plan-v1");
    mac.update(&[0]);
    mac.update(FINGERPRINT_SHA256.as_bytes());
    mac.update(&[0]);
    mac.update(ACTIVATION_ID.as_bytes());
    mac.update(&[0]);
    mac.update(LICENSE_ID.as_bytes());
    mac.update(&[0]);
    mac.update(BUILD_ID.as_bytes());
    mac.update(&[0]);
    mac.update(BUILD_CHANNEL.as_bytes());
    mac.update(&[0]);
    mac.update(POLICY_ID.as_bytes());
    mac.update(&[0]);
    mac.update(camera_name.as_bytes());
    mac.update(&[0]);
    mac.update(video_codec.as_bytes());
    mac.update(&[0]);
    mac.update(audio_codec.as_bytes());

    hex_encode(&mac.finalize().into_bytes())
}

fn anchor_challenge_response(challenge: &[u8]) -> String {
    let secret = anchor_secret_bytes();
    let mut mac = Hmac::<Sha256>::new_from_slice(&secret).expect("HMAC accepts any key length");

    mac.update(&challenge_message(challenge));

    hex_encode(&mac.finalize().into_bytes())
}

unsafe fn write_buffer(bytes: &[u8], out_ptr: *mut c_uchar, out_len: usize) -> usize {
    if out_ptr.is_null() || out_len < bytes.len() {
        return bytes.len();
    }

    ptr::copy_nonoverlapping(bytes.as_ptr(), out_ptr, bytes.len());
    bytes.len()
}

fn metadata_json() -> String {
    format!(
        "{{\"schema\":\"sesame-dvr-license-anchor-v1\",\
         \"abiVersion\":{},\
         \"fingerprintSha256\":\"{}\",\
         \"activationId\":\"{}\",\
         \"licenseId\":\"{}\",\
         \"buildId\":\"{}\",\
         \"buildChannel\":\"{}\",\
         \"policyId\":\"{}\",\
         \"handshake\":\"{}\",\
         \"anchorKeySha256\":\"{}\",\
         \"developmentKey\":{}}}",
        SESAME_ANCHOR_ABI_VERSION,
        json_escape(FINGERPRINT_SHA256),
        json_escape(ACTIVATION_ID),
        json_escape(LICENSE_ID),
        json_escape(BUILD_ID),
        json_escape(BUILD_CHANNEL),
        json_escape(POLICY_ID),
        SESAME_ANCHOR_HANDSHAKE,
        anchor_secret_sha256(),
        if uses_development_secret() {
            "true"
        } else {
            "false"
        }
    )
}

fn capabilities_json() -> String {
    format!(
        "{{\"schema\":\"sesame-dvr-license-anchor-capabilities-v1\",\
         \"abiVersion\":{},\
         \"functions\":{{\
         \"challengeResponse\":\"{}\",\
         \"anchorInit\":true,\
         \"metadata\":true,\
         \"ingestTimestampPlan\":true,\
         \"codecSamplePlan\":true,\
         \"segmentIndexNormalizeEntriesBatch\":true,\
         \"segmentIndexFinalizeRangeDuration\":true,\
         \"segmentIndexFinalizeRangesBatch\":true,\
         \"hlsPlaylistFinalize\":true}}}}",
        SESAME_ANCHOR_ABI_VERSION, SESAME_ANCHOR_HANDSHAKE
    )
}

fn init_json(
    fingerprint_sha256: &str,
    activation_id: &str,
    license_id: &str,
    build_id: &str,
    build_channel: &str,
) -> String {
    let reason = init_mismatch_reason(
        fingerprint_sha256,
        activation_id,
        license_id,
        build_id,
        build_channel,
    );
    let plan_key = anchor_init_plan_key(
        fingerprint_sha256,
        activation_id,
        license_id,
        build_id,
        build_channel,
    );

    match reason {
        Some(reason) => format!(
            "{{\"schema\":\"sesame-dvr-license-anchor-init-v1\",\
             \"abiVersion\":{},\
             \"ok\":false,\
             \"reason\":\"{}\",\
             \"policyId\":\"{}\",\
             \"planKey\":\"{}\"}}",
            SESAME_ANCHOR_ABI_VERSION,
            reason,
            json_escape(POLICY_ID),
            plan_key
        ),
        None => format!(
            "{{\"schema\":\"sesame-dvr-license-anchor-init-v1\",\
             \"abiVersion\":{},\
             \"ok\":true,\
             \"reason\":null,\
             \"policyId\":\"{}\",\
             \"planKey\":\"{}\"}}",
            SESAME_ANCHOR_ABI_VERSION,
            json_escape(POLICY_ID),
            plan_key
        ),
    }
}

fn init_mismatch_reason(
    fingerprint_sha256: &str,
    activation_id: &str,
    license_id: &str,
    build_id: &str,
    build_channel: &str,
) -> Option<&'static str> {
    if !matches_policy(FINGERPRINT_SHA256, fingerprint_sha256, true) {
        return Some("anchor_fingerprint_mismatch");
    }
    if !matches_policy(ACTIVATION_ID, activation_id, false) {
        return Some("anchor_activation_id_mismatch");
    }
    if !matches_policy(LICENSE_ID, license_id, false) {
        return Some("anchor_license_id_mismatch");
    }
    if !matches_policy(BUILD_ID, build_id, false) {
        return Some("anchor_build_id_mismatch");
    }
    if !matches_policy(BUILD_CHANNEL, build_channel, false) {
        return Some("anchor_build_channel_mismatch");
    }

    None
}

fn matches_policy(anchor_value: &str, runtime_value: &str, case_insensitive: bool) -> bool {
    if anchor_value.trim().is_empty() || runtime_value.trim().is_empty() {
        return true;
    }

    if case_insensitive {
        anchor_value.eq_ignore_ascii_case(runtime_value)
    } else {
        anchor_value == runtime_value
    }
}

fn anchor_init_plan_key(
    fingerprint_sha256: &str,
    activation_id: &str,
    license_id: &str,
    build_id: &str,
    build_channel: &str,
) -> String {
    let secret = anchor_secret_bytes();
    let mut mac = Hmac::<Sha256>::new_from_slice(&secret).expect("HMAC accepts any key length");

    mac.update(b"anchor-init-v1");
    mac.update(&[0]);
    mac.update(FINGERPRINT_SHA256.as_bytes());
    mac.update(&[0]);
    mac.update(ACTIVATION_ID.as_bytes());
    mac.update(&[0]);
    mac.update(LICENSE_ID.as_bytes());
    mac.update(&[0]);
    mac.update(BUILD_ID.as_bytes());
    mac.update(&[0]);
    mac.update(BUILD_CHANNEL.as_bytes());
    mac.update(&[0]);
    mac.update(POLICY_ID.as_bytes());
    mac.update(&[0]);
    mac.update(fingerprint_sha256.as_bytes());
    mac.update(&[0]);
    mac.update(activation_id.as_bytes());
    mac.update(&[0]);
    mac.update(license_id.as_bytes());
    mac.update(&[0]);
    mac.update(build_id.as_bytes());
    mac.update(&[0]);
    mac.update(build_channel.as_bytes());

    hex_encode(&mac.finalize().into_bytes())
}

fn anchor_secret_sha256() -> String {
    hex_encode(&Sha256::digest(anchor_secret_bytes()))
}

fn json_escape(value: &str) -> String {
    value
        .chars()
        .flat_map(|character| match character {
            '"' => "\\\"".chars().collect::<Vec<_>>(),
            '\\' => "\\\\".chars().collect::<Vec<_>>(),
            '\n' => "\\n".chars().collect::<Vec<_>>(),
            '\r' => "\\r".chars().collect::<Vec<_>>(),
            '\t' => "\\t".chars().collect::<Vec<_>>(),
            character if character.is_control() => {
                format!("\\u{:04x}", character as u32).chars().collect()
            }
            character => vec![character],
        })
        .collect()
}

fn anchor_secret_bytes() -> Vec<u8> {
    ANCHOR_SECRET_OBFUSCATED
        .iter()
        .zip(ANCHOR_SECRET_XOR_KEY.iter())
        .map(|(byte, key)| byte ^ key)
        .collect()
}

fn uses_development_secret() -> bool {
    !ANCHOR_SECRET_PROVIDED
}

unsafe fn read_string(ptr: *const c_uchar, len: usize) -> String {
    if ptr.is_null() || len == 0 {
        return String::new();
    }

    String::from_utf8_lossy(slice::from_raw_parts(ptr, len)).into_owned()
}

fn hex_encode(bytes: &[u8]) -> String {
    let mut encoded = String::with_capacity(bytes.len() * 2);

    for byte in bytes {
        use std::fmt::Write;
        let _ = write!(encoded, "{byte:02x}");
    }

    encoded
}

fn challenge_message(challenge: &[u8]) -> Vec<u8> {
    [
        SESAME_ANCHOR_HANDSHAKE.as_bytes(),
        &[0],
        FINGERPRINT_SHA256.as_bytes(),
        &[0],
        ACTIVATION_ID.as_bytes(),
        &[0],
        LICENSE_ID.as_bytes(),
        &[0],
        BUILD_ID.as_bytes(),
        &[0],
        BUILD_CHANNEL.as_bytes(),
        &[0],
        POLICY_ID.as_bytes(),
        &[0],
        challenge,
    ]
    .concat()
}

#[cfg(test)]
fn test_hmac_sha256(secret: &[u8], message: &[u8]) -> String {
    let mut mac = Hmac::<Sha256>::new_from_slice(secret).expect("HMAC accepts any key length");
    mac.update(message);
    hex_encode(&mac.finalize().into_bytes())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn metadata_uses_stable_abi_schema() {
        let metadata = metadata_json();

        assert!(metadata.contains("\"schema\":\"sesame-dvr-license-anchor-v1\""));
        assert!(metadata.contains("\"abiVersion\":1"));
        assert!(metadata.contains("\"handshake\":\"hmac-sha256-v1\""));
        assert!(metadata.contains("\"anchorKeySha256\":\""));
    }

    #[test]
    fn metadata_write_reports_required_length_for_small_buffer() {
        let mut buffer = [0_u8; 4];
        let required =
            unsafe { sesame_anchor_metadata_json_write(buffer.as_mut_ptr(), buffer.len()) };

        assert!(required > buffer.len());
    }

    #[test]
    fn metadata_write_copies_json_when_buffer_is_large_enough() {
        let required = unsafe { sesame_anchor_metadata_json_write(ptr::null_mut(), 0) };
        let mut buffer = vec![0_u8; required];
        let written =
            unsafe { sesame_anchor_metadata_json_write(buffer.as_mut_ptr(), buffer.len()) };

        assert_eq!(written, required);
        assert_eq!(String::from_utf8(buffer).unwrap(), metadata_json());
    }

    #[test]
    fn challenge_response_changes_with_challenge() {
        let left = challenge_response_for(b"one");
        let right = challenge_response_for(b"two");

        assert_eq!(left.len(), 64);
        assert_eq!(right.len(), 64);
        assert_ne!(left, right);
    }

    #[test]
    fn challenge_response_is_hmac_sha256_over_domain_separated_message() {
        let challenge = b"test-challenge";
        let expected = test_hmac_sha256(&anchor_secret_bytes(), &challenge_message(challenge));

        assert_eq!(challenge_response_for(challenge), expected);
    }

    #[test]
    fn capabilities_json_reports_functional_boundaries() {
        let required = unsafe { sesame_anchor_capabilities_json_write(ptr::null_mut(), 0) };
        let mut buffer = vec![0_u8; required];
        let written =
            unsafe { sesame_anchor_capabilities_json_write(buffer.as_mut_ptr(), buffer.len()) };

        assert_eq!(written, required);
        let capabilities = String::from_utf8(buffer).unwrap();
        assert!(capabilities.contains("\"schema\":\"sesame-dvr-license-anchor-capabilities-v1\""));
        assert!(capabilities.contains("\"anchorInit\":true"));
        assert!(capabilities.contains("\"ingestTimestampPlan\":true"));
        assert!(capabilities.contains("\"codecSamplePlan\":true"));
        assert!(capabilities.contains("\"segmentIndexNormalizeEntriesBatch\":true"));
        assert!(capabilities.contains("\"segmentIndexFinalizeRangesBatch\":true"));
        assert!(capabilities.contains("\"hlsPlaylistFinalize\":true"));
    }

    #[test]
    fn init_json_reports_startup_plan_key() {
        let required = unsafe {
            sesame_anchor_init_json_write(
                b"fingerprint".as_ptr(),
                b"fingerprint".len(),
                b"activation".as_ptr(),
                b"activation".len(),
                b"license".as_ptr(),
                b"license".len(),
                b"build".as_ptr(),
                b"build".len(),
                b"channel".as_ptr(),
                b"channel".len(),
                ptr::null_mut(),
                0,
            )
        };
        let mut buffer = vec![0_u8; required];
        let written = unsafe {
            sesame_anchor_init_json_write(
                b"fingerprint".as_ptr(),
                b"fingerprint".len(),
                b"activation".as_ptr(),
                b"activation".len(),
                b"license".as_ptr(),
                b"license".len(),
                b"build".as_ptr(),
                b"build".len(),
                b"channel".as_ptr(),
                b"channel".len(),
                buffer.as_mut_ptr(),
                buffer.len(),
            )
        };

        assert_eq!(written, required);
        let init = String::from_utf8(buffer).unwrap();
        assert!(init.contains("\"schema\":\"sesame-dvr-license-anchor-init-v1\""));
        assert!(init.contains("\"ok\":true"));
        assert!(init.contains("\"planKey\":\""));
    }

    #[test]
    fn policy_matching_rejects_non_empty_mismatch() {
        assert!(matches_policy("abcdef", "ABCDEF", true));
        assert!(!matches_policy("abcdef", "ABCDEF", false));
        assert!(!matches_policy("abcdef", "123456", true));
    }

    #[test]
    fn segment_index_range_duration_is_finalized_in_anchor() {
        let from = 1_777_896_000;
        let end_us = 1_777_896_034_250_000;

        assert_eq!(
            sesame_anchor_segment_index_finalize_range_duration_us(from, end_us),
            34_250_000
        );
        assert_eq!(
            sesame_anchor_segment_index_finalize_range_duration_us(from, from * 1_000_000 - 1),
            0
        );
    }

    #[test]
    fn segment_index_range_durations_are_finalized_in_one_batch() {
        let starts = [100_i64, 200_i64];
        let ends = [104_500_000_i64, 212_250_000_i64];
        let mut durations = [0_u64; 2];

        let written = unsafe {
            sesame_anchor_segment_index_finalize_range_durations_us(
                starts.as_ptr(),
                ends.as_ptr(),
                durations.as_mut_ptr(),
                durations.len(),
            )
        };

        assert_eq!(written, 2);
        assert_eq!(durations, [4_500_000, 12_250_000]);
    }

    #[test]
    fn segment_index_entry_durations_are_normalized_in_one_batch() {
        let unix = [100_i64, 104_i64, 130_i64];
        let input_durations = [-1_i64, 3_500_000_i64, -1_i64];
        let exact = [0_u8, 1_u8, 0_u8];
        let mut durations = [0_u64; 3];

        let written = unsafe {
            sesame_anchor_segment_index_normalize_entry_durations_us(
                unix.as_ptr(),
                input_durations.as_ptr(),
                exact.as_ptr(),
                durations.as_mut_ptr(),
                durations.len(),
                4_000_000,
            )
        };

        assert_eq!(written, 3);
        assert_eq!(durations, [4_000_000, 3_500_000, 4_000_000]);
    }

    #[test]
    fn hls_playlist_tag_is_written_in_one_call() {
        let playlist = b"#EXTM3U\n#EXT-X-VERSION:7\n";
        let required = unsafe {
            sesame_anchor_hls_playlist_tag_write(
                playlist.as_ptr(),
                playlist.len(),
                ptr::null_mut(),
                0,
            )
        };

        let mut buffer = vec![0_u8; required];
        let written = unsafe {
            sesame_anchor_hls_playlist_tag_write(
                playlist.as_ptr(),
                playlist.len(),
                buffer.as_mut_ptr(),
                buffer.len(),
            )
        };

        assert_eq!(written, required);
        let tag = String::from_utf8(buffer).unwrap();
        assert!(tag.starts_with("# sesame-dvr-anchor:"));
        assert!(tag.ends_with('\n'));
    }

    #[test]
    fn ingest_timestamp_plan_is_session_scoped() {
        let required = unsafe {
            sesame_anchor_ingest_timestamp_plan_json_write(
                b"cam1".as_ptr(),
                b"cam1".len(),
                b"rtsp://example/cam1".as_ptr(),
                b"rtsp://example/cam1".len(),
                1,
                ptr::null_mut(),
                0,
            )
        };
        let mut buffer = vec![0_u8; required];
        let written = unsafe {
            sesame_anchor_ingest_timestamp_plan_json_write(
                b"cam1".as_ptr(),
                b"cam1".len(),
                b"rtsp://example/cam1".as_ptr(),
                b"rtsp://example/cam1".len(),
                1,
                buffer.as_mut_ptr(),
                buffer.len(),
            )
        };

        assert_eq!(written, required);
        let plan = String::from_utf8(buffer).unwrap();
        assert!(plan.contains("\"schema\":\"sesame-dvr-anchor-ingest-timestamp-plan-v1\""));
        assert!(plan.contains("\"ok\":true"));
        assert!(plan.contains("\"timestampNormalize\":true"));
        assert!(plan.contains("\"planKey\":\""));

        assert_ne!(
            ingest_timestamp_plan_key("cam1", "rtsp://example/cam1", true),
            ingest_timestamp_plan_key("cam2", "rtsp://example/cam1", true)
        );
    }

    #[test]
    fn codec_sample_plan_is_session_scoped() {
        let required = unsafe {
            sesame_anchor_codec_sample_plan_json_write(
                b"cam1".as_ptr(),
                b"cam1".len(),
                b"h264".as_ptr(),
                b"h264".len(),
                b"pcma".as_ptr(),
                b"pcma".len(),
                ptr::null_mut(),
                0,
            )
        };
        let mut buffer = vec![0_u8; required];
        let written = unsafe {
            sesame_anchor_codec_sample_plan_json_write(
                b"cam1".as_ptr(),
                b"cam1".len(),
                b"h264".as_ptr(),
                b"h264".len(),
                b"pcma".as_ptr(),
                b"pcma".len(),
                buffer.as_mut_ptr(),
                buffer.len(),
            )
        };

        assert_eq!(written, required);
        let plan = String::from_utf8(buffer).unwrap();
        assert!(plan.contains("\"schema\":\"sesame-dvr-anchor-codec-sample-plan-v1\""));
        assert!(plan.contains("\"writeVideoSamples\":true"));
        assert!(plan.contains("\"fallbackDurationMs\":33"));
        assert!(plan.contains("\"planKey\":\""));

        assert_ne!(
            codec_sample_plan_key("cam1", "h264", "pcma"),
            codec_sample_plan_key("cam1", "h265", "pcma")
        );
    }

    fn challenge_response_for(challenge: &[u8]) -> String {
        let required = unsafe {
            sesame_anchor_challenge_response_write(
                challenge.as_ptr(),
                challenge.len(),
                ptr::null_mut(),
                0,
            )
        };
        let mut buffer = vec![0_u8; required];
        let written = unsafe {
            sesame_anchor_challenge_response_write(
                challenge.as_ptr(),
                challenge.len(),
                buffer.as_mut_ptr(),
                buffer.len(),
            )
        };

        assert_eq!(written, required);
        String::from_utf8(buffer).unwrap()
    }
}
