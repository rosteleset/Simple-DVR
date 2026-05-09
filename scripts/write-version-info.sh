#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_PATH="${1:-$ROOT_DIR/priv/server-version.json}"

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

git_value() {
  git -C "$ROOT_DIR" "$@" 2>/dev/null || true
}

commit_sha="${SESAME_DVR_VERSION_COMMIT_SHA:-$(git_value rev-parse HEAD)}"
commit_short="${SESAME_DVR_VERSION_COMMIT:-$(git_value rev-parse --short=12 HEAD)}"
commit_date="${SESAME_DVR_VERSION_COMMIT_DATE:-$(git_value show -s --format=%cI HEAD)}"
branch="${SESAME_DVR_VERSION_BRANCH:-$(git_value rev-parse --abbrev-ref HEAD)}"
generated_at="${SESAME_DVR_VERSION_GENERATED_AT:-$(date -u '+%Y-%m-%dT%H:%M:%SZ')}"
build_id="${SESAME_DVR_VERSION_BUILD_ID:-}"
channel="${SESAME_DVR_VERSION_CHANNEL:-}"
update_channel="${SESAME_DVR_VERSION_UPDATE_CHANNEL:-}"
protected="${SESAME_DVR_VERSION_PROTECTED:-false}"
target_os="${SESAME_DVR_VERSION_TARGET_OS:-}"
target_arch="${SESAME_DVR_VERSION_TARGET_ARCH:-}"
target_distribution="${SESAME_DVR_VERSION_TARGET_DISTRIBUTION:-}"
target_otp="${SESAME_DVR_VERSION_TARGET_OTP:-}"
target_erts="${SESAME_DVR_VERSION_TARGET_ERTS:-}"
target_include_erts="${SESAME_DVR_VERSION_TARGET_INCLUDE_ERTS:-false}"
nif_name="${SESAME_DVR_VERSION_NIF_NAME:-}"
nif_sha256="${SESAME_DVR_VERSION_NIF_SHA256:-}"
nif_target="${SESAME_DVR_VERSION_NIF_TARGET:-}"
nif_abi="${SESAME_DVR_VERSION_NIF_ABI:-}"
anchor_required="${SESAME_DVR_VERSION_ANCHOR_REQUIRED:-false}"
anchor_required_id="${SESAME_DVR_VERSION_ANCHOR_REQUIRED_ID:-}"
anchor_required_abi="${SESAME_DVR_VERSION_ANCHOR_REQUIRED_ABI:-}"
anchor_min_version="${SESAME_DVR_VERSION_ANCHOR_MIN_VERSION:-}"
anchor_max_version="${SESAME_DVR_VERSION_ANCHOR_MAX_VERSION:-}"
license_public_key_id="${SESAME_DVR_VERSION_LICENSE_PUBLIC_KEY_ID:-}"
license_public_key_version="${SESAME_DVR_VERSION_LICENSE_PUBLIC_KEY_VERSION:-}"
license_public_key_sha256="${SESAME_DVR_VERSION_LICENSE_PUBLIC_KEY_SHA256:-}"

dirty="false"
if git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if ! git -C "$ROOT_DIR" diff --quiet --ignore-submodules -- 2>/dev/null ||
    ! git -C "$ROOT_DIR" diff --cached --quiet --ignore-submodules -- 2>/dev/null ||
    [ -n "$(git -C "$ROOT_DIR" ls-files --others --exclude-standard 2>/dev/null)" ]; then
    dirty="true"
  fi
fi

mkdir -p "$(dirname "$OUT_PATH")"

{
  printf '{\n'
  printf '  "commit": "%s",\n' "$(json_escape "$commit_short")"
  printf '  "commitSha": "%s",\n' "$(json_escape "$commit_sha")"
  printf '  "commitDate": "%s",\n' "$(json_escape "$commit_date")"
  printf '  "branch": "%s",\n' "$(json_escape "$branch")"
  printf '  "dirty": %s,\n' "$dirty"
  printf '  "generatedAt": "%s",\n' "$(json_escape "$generated_at")"
  printf '  "buildId": "%s",\n' "$(json_escape "$build_id")"
  printf '  "channel": "%s",\n' "$(json_escape "$channel")"
  printf '  "updateChannel": "%s",\n' "$(json_escape "$update_channel")"
  printf '  "protected": %s,\n' "$protected"
  printf '  "target": {\n'
  printf '    "os": "%s",\n' "$(json_escape "$target_os")"
  printf '    "arch": "%s",\n' "$(json_escape "$target_arch")"
  printf '    "distribution": "%s",\n' "$(json_escape "$target_distribution")"
  printf '    "otp": "%s",\n' "$(json_escape "$target_otp")"
  printf '    "erts": "%s",\n' "$(json_escape "$target_erts")"
  printf '    "includeErts": %s\n' "$target_include_erts"
  printf '  },\n'
  printf '  "runtime": {\n'
  printf '    "nifName": "%s",\n' "$(json_escape "$nif_name")"
  printf '    "nifSha256": "%s",\n' "$(json_escape "$nif_sha256")"
  printf '    "nifTarget": "%s",\n' "$(json_escape "$nif_target")"
  printf '    "nifAbi": "%s"\n' "$(json_escape "$nif_abi")"
  printf '  },\n'
  printf '  "anchor": {\n'
  printf '    "required": %s,\n' "$anchor_required"
  printf '    "requiredId": "%s",\n' "$(json_escape "$anchor_required_id")"
  printf '    "requiredAbi": "%s",\n' "$(json_escape "$anchor_required_abi")"
  printf '    "minVersion": "%s",\n' "$(json_escape "$anchor_min_version")"
  printf '    "maxVersion": "%s"\n' "$(json_escape "$anchor_max_version")"
  printf '  },\n'
  printf '  "licensePublicKeyId": "%s",\n' "$(json_escape "$license_public_key_id")"
  printf '  "licensePublicKeyVersion": "%s",\n' "$(json_escape "$license_public_key_version")"
  printf '  "licensePublicKeySha256": "%s"\n' "$(json_escape "$license_public_key_sha256")"
  printf '}\n'
} > "$OUT_PATH"

echo "Wrote server version info to $OUT_PATH"
