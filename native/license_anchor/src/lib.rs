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
const ANCHOR_SECRET_HEX: &str = match option_env!("SESAME_DVR_ANCHOR_SECRET_HEX") {
    Some(value) => value,
    None => "",
};
const ANCHOR_SECRET: &str = match option_env!("SESAME_DVR_ANCHOR_SECRET") {
    Some(value) => value,
    None => "",
};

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

fn finalize_range_duration_us(range_from_unix: i64, range_end_unix_us: i64) -> u64 {
    let start_us = i128::from(range_from_unix) * 1_000_000;
    let end_us = i128::from(range_end_unix_us);

    if end_us <= start_us {
        return 0;
    }

    let duration_us = end_us - start_us;
    duration_us.min(i128::from(u64::MAX)) as u64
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
    mac.update(playlist);

    format!(
        "# sesame-dvr-anchor:{}\n",
        hex_encode(&mac.finalize().into_bytes())
    )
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
         \"handshake\":\"{}\",\
         \"anchorKeySha256\":\"{}\",\
         \"developmentKey\":{}}}",
        SESAME_ANCHOR_ABI_VERSION,
        json_escape(FINGERPRINT_SHA256),
        json_escape(ACTIVATION_ID),
        json_escape(LICENSE_ID),
        json_escape(BUILD_ID),
        json_escape(BUILD_CHANNEL),
        SESAME_ANCHOR_HANDSHAKE,
        anchor_secret_sha256(),
        if uses_development_secret() {
            "true"
        } else {
            "false"
        }
    )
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
    if let Some(bytes) = hex_decode(ANCHOR_SECRET_HEX) {
        if !bytes.is_empty() {
            return bytes;
        }
    }

    if !ANCHOR_SECRET.is_empty() {
        return ANCHOR_SECRET.as_bytes().to_vec();
    }

    b"development-anchor-secret".to_vec()
}

fn uses_development_secret() -> bool {
    ANCHOR_SECRET_HEX.is_empty() && ANCHOR_SECRET.is_empty()
}

fn hex_decode(value: &str) -> Option<Vec<u8>> {
    let value = value.trim();

    if value.len() % 2 != 0 {
        return None;
    }

    (0..value.len())
        .step_by(2)
        .map(|index| u8::from_str_radix(&value[index..index + 2], 16).ok())
        .collect::<Option<Vec<_>>>()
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
