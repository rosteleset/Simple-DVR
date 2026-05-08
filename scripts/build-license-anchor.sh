#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ANCHOR_DIR="$ROOT_DIR/native/license_anchor"
OUT_DIR="$ROOT_DIR/_build/license-anchor"

if [[ -z "${CARGO:-}" && "$(uname -s)" == "Darwin" && "$(uname -m)" == "arm64" && -x /opt/homebrew/bin/cargo ]]; then
  CARGO=/opt/homebrew/bin/cargo
fi

if [[ -z "${RUSTC:-}" && "$(uname -s)" == "Darwin" && "$(uname -m)" == "arm64" && -x /opt/homebrew/bin/rustc ]]; then
  RUSTC=/opt/homebrew/bin/rustc
  export RUSTC
fi

if [[ -z "${CARGO:-}" && -x "${HOME:-}/.cargo/bin/cargo" ]]; then
  CARGO="${HOME}/.cargo/bin/cargo"
fi

if [[ -z "${RUSTC:-}" && -x "${HOME:-}/.cargo/bin/rustc" ]]; then
  RUSTC="${HOME}/.cargo/bin/rustc"
  export RUSTC
fi

TARGET_DIR="${CARGO_TARGET_DIR:-"$ANCHOR_DIR/target-$(uname -s)-$(uname -m)"}"
export CARGO_TARGET_DIR="$TARGET_DIR"

fingerprint_sha256=""
activation_id=""
license_id=""
build_id=""
build_channel=""
policy_id="${SESAME_DVR_ANCHOR_POLICY_ID:-}"
secret_hex="${SESAME_DVR_ANCHOR_SECRET_HEX:-}"
release=1

required_symbols=(
  sesame_anchor_abi_version
  sesame_anchor_metadata_json_write
  sesame_anchor_challenge_response_write
  sesame_anchor_capabilities_json_write
  sesame_anchor_init_json_write
  sesame_anchor_ingest_timestamp_plan_json_write
  sesame_anchor_codec_sample_plan_json_write
  sesame_anchor_segment_index_normalize_entry_durations_us
  sesame_anchor_segment_index_finalize_range_duration_us
  sesame_anchor_segment_index_finalize_range_durations_us
  sesame_anchor_hls_playlist_tag_write
)

usage() {
  cat <<USAGE
Usage: $0 --fingerprint-sha256 HEX --activation-id ID --license-id ID --build-id ID --build-channel CHANNEL [--policy-id ID] [--secret-hex HEX] [--out-dir DIR] [--debug]

Build the per-instance Sesame DVR license anchor cdylib with compile-time
instance constants. The secret is not written to logs or metadata; metadata
contains only anchorKeySha256. Prefer passing the secret via
SESAME_DVR_ANCHOR_SECRET_HEX so it is not exposed in process argv.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --fingerprint-sha256)
      fingerprint_sha256="${2:-}"
      shift 2
      ;;
    --activation-id)
      activation_id="${2:-}"
      shift 2
      ;;
    --license-id)
      license_id="${2:-}"
      shift 2
      ;;
    --build-id)
      build_id="${2:-}"
      shift 2
      ;;
    --build-channel)
      build_channel="${2:-}"
      shift 2
      ;;
    --policy-id)
      policy_id="${2:-}"
      shift 2
      ;;
    --secret-hex)
      secret_hex="${2:-}"
      shift 2
      ;;
    --out-dir)
      OUT_DIR="${2:-}"
      shift 2
      ;;
    --debug)
      release=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

require_value() {
  local name="$1"
  local value="$2"

  if [[ -z "$value" ]]; then
    echo "missing required $name" >&2
    usage >&2
    exit 2
  fi
}

require_hex() {
  local name="$1"
  local value="$2"

  if [[ ! "$value" =~ ^[0-9a-fA-F]+$ ]] || (( ${#value} % 2 != 0 )); then
    echo "$name must be even-length hex" >&2
    exit 2
  fi
}

exported_symbols() {
  local lib_path="$1"

  if ! command -v nm >/dev/null 2>&1; then
    echo "nm is required to verify anchor ABI exports" >&2
    return 1
  fi

  if [[ "$(uname -s)" == "Darwin" ]]; then
    nm -gU "$lib_path" 2>/dev/null
  else
    nm -D --defined-only "$lib_path" 2>/dev/null || nm -g --defined-only "$lib_path" 2>/dev/null
  fi |
    awk '{print $NF}' |
    sed -E 's/^_//' |
    sort -u
}

require_exported_symbols() {
  local lib_path="$1"
  local symbols

  symbols="$(exported_symbols "$lib_path")"

  for symbol in "${required_symbols[@]}"; do
    if ! grep -qx "$symbol" <<<"$symbols"; then
      echo "anchor ABI export is missing: $symbol" >&2
      return 1
    fi
  done
}

append_rustflag() {
  local flag="$1"

  case " ${RUSTFLAGS:-} " in
    *" $flag "*) ;;
    *) RUSTFLAGS="${RUSTFLAGS:+$RUSTFLAGS }$flag" ;;
  esac
}

require_value "--fingerprint-sha256" "$fingerprint_sha256"
require_value "--activation-id" "$activation_id"
require_value "--license-id" "$license_id"
require_value "--build-id" "$build_id"
require_value "--build-channel" "$build_channel"
require_value "--secret-hex" "$secret_hex"
require_hex "--fingerprint-sha256" "$fingerprint_sha256"
require_hex "--secret-hex" "$secret_hex"

if [[ -z "$policy_id" ]]; then
  policy_id="$license_id:$activation_id:$build_id:$build_channel"
fi

mkdir -p "$OUT_DIR"

args=(build --manifest-path "$ANCHOR_DIR/Cargo.toml")
profile_dir="debug"

if [[ "$release" == "1" ]]; then
  args+=(--release)
  profile_dir="release"
fi

export SESAME_DVR_ANCHOR_FINGERPRINT_SHA256="$fingerprint_sha256"
export SESAME_DVR_ANCHOR_ACTIVATION_ID="$activation_id"
export SESAME_DVR_ANCHOR_LICENSE_ID="$license_id"
export SESAME_DVR_ANCHOR_BUILD_ID="$build_id"
export SESAME_DVR_ANCHOR_BUILD_CHANNEL="$build_channel"
export SESAME_DVR_ANCHOR_POLICY_ID="$policy_id"
export SESAME_DVR_ANCHOR_SECRET_HEX="$secret_hex"
if [[ "$release" == "1" ]]; then
  export SESAME_DVR_ANCHOR_PROTECTED_BUILD=true
else
  export SESAME_DVR_ANCHOR_PROTECTED_BUILD=false
fi
export CARGO_INCREMENTAL="${CARGO_INCREMENTAL:-0}"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1}"
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS="${CARGO_PROFILE_RELEASE_CODEGEN_UNITS:-1}"
export CARGO_PROFILE_RELEASE_DEBUG="${CARGO_PROFILE_RELEASE_DEBUG:-false}"
export CARGO_PROFILE_RELEASE_INCREMENTAL="${CARGO_PROFILE_RELEASE_INCREMENTAL:-false}"
export CARGO_PROFILE_RELEASE_LTO="${CARGO_PROFILE_RELEASE_LTO:-fat}"
export CARGO_PROFILE_RELEASE_PANIC="${CARGO_PROFILE_RELEASE_PANIC:-abort}"
export CARGO_PROFILE_RELEASE_STRIP="${CARGO_PROFILE_RELEASE_STRIP:-symbols}"

append_rustflag "--remap-path-prefix=$ROOT_DIR=/sesame-dvr"
append_rustflag "--remap-path-prefix=$ANCHOR_DIR=/sesame-dvr/native/license_anchor"
append_rustflag "--remap-path-prefix=$TARGET_DIR=/sesame-dvr/target"
case "$(uname -s)" in
  Darwin)
    append_rustflag "-Clink-arg=-Wl,-install_name,@rpath/license_anchor.dylib"
    ;;
  Linux)
    append_rustflag "-Clink-arg=-Wl,-soname,license_anchor.so"
    ;;
esac
export RUSTFLAGS

"${CARGO:-cargo}" "${args[@]}"

lib_name="$(find "$TARGET_DIR/$profile_dir" -maxdepth 1 -type f \( -name 'libsesame_dvr_license_anchor.so' -o -name 'libsesame_dvr_license_anchor.dylib' \) | head -n 1)"

if [[ -z "$lib_name" ]]; then
  echo "built anchor library not found under $TARGET_DIR/$profile_dir" >&2
  exit 1
fi

require_exported_symbols "$lib_name"

target_path="$OUT_DIR/license_anchor$(basename "$lib_name" | sed -E 's/^libsesame_dvr_license_anchor//')"
cp "$lib_name" "$target_path"
shasum -a 256 "$target_path" > "$target_path.sha256"

echo "$target_path"
