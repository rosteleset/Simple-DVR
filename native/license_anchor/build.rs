use std::env;
use std::fs;
use std::path::PathBuf;

fn main() {
    println!("cargo:rerun-if-env-changed=SESAME_DVR_ANCHOR_PROTECTED_BUILD");
    println!("cargo:rerun-if-env-changed=SESAME_DVR_ANCHOR_SECRET_HEX");
    println!("cargo:rerun-if-env-changed=SESAME_DVR_ANCHOR_SECRET");

    if protected_build() && anchor_secret_missing() {
        panic!(
            "SESAME_DVR_ANCHOR_PROTECTED_BUILD requires SESAME_DVR_ANCHOR_SECRET_HEX or SESAME_DVR_ANCHOR_SECRET"
        );
    }

    write_obfuscated_secret();
}

fn protected_build() -> bool {
    match env::var("SESAME_DVR_ANCHOR_PROTECTED_BUILD") {
        Ok(value) => matches!(
            value.trim(),
            "1" | "true" | "TRUE" | "yes" | "YES" | "on" | "ON"
        ),
        Err(_) => false,
    }
}

fn anchor_secret_missing() -> bool {
    env::var("SESAME_DVR_ANCHOR_SECRET_HEX")
        .map(|value| value.trim().is_empty())
        .unwrap_or(true)
        && env::var("SESAME_DVR_ANCHOR_SECRET")
            .map(|value| value.trim().is_empty())
            .unwrap_or(true)
}

fn write_obfuscated_secret() {
    let (secret, provided) = anchor_secret_bytes();
    let key = xor_key(secret.len());
    let obfuscated = secret
        .iter()
        .zip(key.iter())
        .map(|(byte, key)| byte ^ key)
        .collect::<Vec<_>>();
    let out_dir = PathBuf::from(env::var("OUT_DIR").expect("OUT_DIR is set by Cargo"));
    let path = out_dir.join("anchor_secret_obfuscated.rs");
    let source = format!(
        "const ANCHOR_SECRET_OBFUSCATED: &[u8] = &{:?};\n\
         const ANCHOR_SECRET_XOR_KEY: &[u8] = &{:?};\n\
         const ANCHOR_SECRET_PROVIDED: bool = {};\n",
        obfuscated, key, provided
    );

    fs::write(path, source).expect("write generated anchor secret");
}

fn anchor_secret_bytes() -> (Vec<u8>, bool) {
    if let Ok(value) = env::var("SESAME_DVR_ANCHOR_SECRET_HEX") {
        if let Some(bytes) = hex_decode(&value).filter(|bytes| !bytes.is_empty()) {
            return (bytes, true);
        }
    }

    if let Ok(value) = env::var("SESAME_DVR_ANCHOR_SECRET") {
        if !value.is_empty() {
            return (value.into_bytes(), true);
        }
    }

    (b"development-anchor-secret".to_vec(), false)
}

fn xor_key(len: usize) -> Vec<u8> {
    (0..len)
        .map(|index| (0xA5_u8).wrapping_add((index as u8).wrapping_mul(31)))
        .collect()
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
