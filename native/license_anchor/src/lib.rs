use std::ffi::c_uchar;
use std::ptr;
use std::slice;

pub const SESAME_ANCHOR_ABI_VERSION: u32 = 1;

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

    let mut hasher = Fnv1a64::new();
    hasher.update(FINGERPRINT_SHA256.as_bytes());
    hasher.update(ACTIVATION_ID.as_bytes());
    hasher.update(LICENSE_ID.as_bytes());
    hasher.update(BUILD_ID.as_bytes());
    hasher.update(BUILD_CHANNEL.as_bytes());
    hasher.update(challenge);

    let response = format!("{:016x}", hasher.finish());
    write_buffer(response.as_bytes(), out_ptr, out_len)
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
         \"buildChannel\":\"{}\"}}",
        SESAME_ANCHOR_ABI_VERSION,
        json_escape(FINGERPRINT_SHA256),
        json_escape(ACTIVATION_ID),
        json_escape(LICENSE_ID),
        json_escape(BUILD_ID),
        json_escape(BUILD_CHANNEL)
    )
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

struct Fnv1a64(u64);

impl Fnv1a64 {
    fn new() -> Self {
        Self(0xcbf29ce484222325)
    }

    fn update(&mut self, bytes: &[u8]) {
        for byte in bytes {
            self.0 ^= u64::from(*byte);
            self.0 = self.0.wrapping_mul(0x100000001b3);
        }
    }

    fn finish(self) -> u64 {
        self.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn metadata_uses_stable_abi_schema() {
        let metadata = metadata_json();

        assert!(metadata.contains("\"schema\":\"sesame-dvr-license-anchor-v1\""));
        assert!(metadata.contains("\"abiVersion\":1"));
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

        assert_eq!(left.len(), 16);
        assert_eq!(right.len(), 16);
        assert_ne!(left, right);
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
