use std::env;

fn main() {
    println!("cargo:rerun-if-env-changed=SESAME_DVR_ANCHOR_PROTECTED_BUILD");
    println!("cargo:rerun-if-env-changed=SESAME_DVR_ANCHOR_SECRET_HEX");
    println!("cargo:rerun-if-env-changed=SESAME_DVR_ANCHOR_SECRET");

    if protected_build() && anchor_secret_missing() {
        panic!(
            "SESAME_DVR_ANCHOR_PROTECTED_BUILD requires SESAME_DVR_ANCHOR_SECRET_HEX or SESAME_DVR_ANCHOR_SECRET"
        );
    }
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
