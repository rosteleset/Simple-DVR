use once_cell::sync::Lazy;
use rustler::{Encoder, Env, NifResult, Term};
use sha2::{Digest, Sha256};
use std::fs;
use std::sync::Mutex;

mod atoms {
    rustler::atoms! {
        ok,
        error,
        feature_disabled
    }
}

#[derive(Clone)]
struct NativeLicenseState {
    loaded: bool,
    valid: bool,
    reason: String,
    license_id: String,
    features: Vec<String>,
    anchor_required: bool,
}

impl Default for NativeLicenseState {
    fn default() -> Self {
        Self {
            loaded: false,
            valid: false,
            reason: "license_not_loaded".to_string(),
            license_id: String::new(),
            features: Vec::new(),
            anchor_required: false,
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
}

impl Default for NativeAnchorState {
    fn default() -> Self {
        Self {
            loaded: false,
            valid: false,
            reason: "anchor_not_loaded".to_string(),
            path: String::new(),
            sha256: String::new(),
        }
    }
}

pub enum NativeLicenseError {
    NotLoaded,
    Invalid(String),
    FeatureDisabled(Vec<String>),
}

static NATIVE_LICENSE_STATE: Lazy<Mutex<NativeLicenseState>> =
    Lazy::new(|| Mutex::new(NativeLicenseState::default()));
static NATIVE_ANCHOR_STATE: Lazy<Mutex<NativeAnchorState>> =
    Lazy::new(|| Mutex::new(NativeAnchorState::default()));

pub fn require_any(features: &[&str]) -> Result<(), NativeLicenseError> {
    let owned = features
        .iter()
        .map(|feature| (*feature).to_string())
        .collect::<Vec<_>>();

    require_any_owned(&owned)
}

fn require_any_owned(features: &[String]) -> Result<(), NativeLicenseError> {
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

pub fn error_term<'a>(env: Env<'a>, error: NativeLicenseError) -> Term<'a> {
    match error {
        NativeLicenseError::NotLoaded => "license_not_loaded".encode(env),
        NativeLicenseError::Invalid(reason) => reason.encode(env),
        NativeLicenseError::FeatureDisabled(features) => {
            (atoms::feature_disabled(), features).encode(env)
        }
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
            anchor_required: false,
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
        })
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

fn store_anchor_state(state: NativeAnchorState) -> Result<(), &'static str> {
    match NATIVE_ANCHOR_STATE.lock() {
        Ok(mut guard) => {
            *guard = state;
            Ok(())
        }
        Err(_) => Err("anchor_state_lock_poisoned"),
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
    anchor_required: bool,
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
        anchor_required,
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

#[rustler::nif]
fn nif_license_load<'a>(
    env: Env<'a>,
    valid: bool,
    reason: String,
    license_id: String,
    features: Vec<String>,
) -> NifResult<Term<'a>> {
    let state = build_license_state(valid, reason, license_id, features, false);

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
    let state = build_license_state(valid, reason, license_id, features, anchor_required);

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
fn nif_license_capabilities<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    match require_any_owned(&[]) {
        Ok(()) => Ok(license_snapshot().features.encode(env)),
        Err(error) => Ok((atoms::error(), error_term(env, error)).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_anchor_load<'a>(env: Env<'a>, path: String, expected_sha256: String) -> NifResult<Term<'a>> {
    let path = match non_empty_value(&path) {
        Some(path) => path,
        None => {
            let _ = store_anchor_state(NativeAnchorState {
                loaded: false,
                valid: false,
                reason: "anchor_path_missing".to_string(),
                path: String::new(),
                sha256: String::new(),
            });
            return Ok((atoms::error(), "anchor_path_missing").encode(env));
        }
    };

    let bytes = match fs::read(&path) {
        Ok(bytes) => bytes,
        Err(error) => {
            let reason = format!("anchor_read_failed:{error}");
            let _ = store_anchor_state(NativeAnchorState {
                loaded: false,
                valid: false,
                reason: reason.clone(),
                path,
                sha256: String::new(),
            });
            return Ok((atoms::error(), reason).encode(env));
        }
    };

    let actual_sha256 = sha256_hex(&bytes);
    let expected_sha256 = non_empty_value(&expected_sha256);

    if let Some(expected_sha256) = expected_sha256 {
        if !actual_sha256.eq_ignore_ascii_case(&expected_sha256) {
            let reason = "anchor_sha256_mismatch".to_string();
            let _ = store_anchor_state(NativeAnchorState {
                loaded: true,
                valid: false,
                reason: reason.clone(),
                path,
                sha256: actual_sha256,
            });
            return Ok((atoms::error(), reason).encode(env));
        }
    }

    match store_anchor_state(NativeAnchorState {
        loaded: true,
        valid: true,
        reason: String::new(),
        path,
        sha256: actual_sha256,
    }) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif]
fn nif_anchor_clear<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    match store_anchor_state(NativeAnchorState::default()) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif]
fn nif_anchor_status<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let state = anchor_snapshot();

    Term::map_new(env)
        .map_put("loaded", state.loaded)?
        .map_put("valid", state.valid)?
        .map_put("reason", state.reason)?
        .map_put("path", state.path)?
        .map_put("sha256", state.sha256)
}
