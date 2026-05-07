#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
PROTECTED_BOOTSTRAP_URL="${SESAME_DVR_PROTECTED_BOOTSTRAP_URL:-https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-protected-install.sh}"

die() {
  printf '%s: %s\n' "$SCRIPT_NAME" "$*" >&2
  exit 1
}

PASS_ARGS=()
idx=1
while [[ "$idx" -le "$#" ]]; do
  arg="${!idx}"
  case "$arg" in
    --activation-mode)
      next_idx=$((idx + 1))
      [[ "$next_idx" -le "$#" ]] || die "--activation-mode requires a value"
      value="${!next_idx}"
      [[ "$value" == "trial" ]] || die "trial bootstrap only supports --activation-mode trial"
      idx=$((idx + 2))
      ;;
    --activation-mode=trial)
      idx=$((idx + 1))
      ;;
    --activation-mode=*)
      die "trial bootstrap only supports --activation-mode trial"
      ;;
    *)
      PASS_ARGS+=("$arg")
      idx=$((idx + 1))
      ;;
  esac
done

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
if [[ -n "$script_dir" && -x "$script_dir/bootstrap-protected-install.sh" ]]; then
  SESAME_DVR_ACTIVATION_MODE=trial \
    SESAME_DVR_ARTIFACT_CHANNEL="${SESAME_DVR_ARTIFACT_CHANNEL:-protected}" \
    SESAME_DVR_LICENSE_ACTIVATION="${SESAME_DVR_LICENSE_ACTIVATION:-license-server}" \
    exec "$script_dir/bootstrap-protected-install.sh" --activation-mode trial "${PASS_ARGS[@]}"
fi

command -v curl >/dev/null 2>&1 || die "missing required command: curl"
curl -fsSL "$PROTECTED_BOOTSTRAP_URL" |
  SESAME_DVR_ACTIVATION_MODE=trial \
    SESAME_DVR_ARTIFACT_CHANNEL="${SESAME_DVR_ARTIFACT_CHANNEL:-protected}" \
    SESAME_DVR_LICENSE_ACTIVATION="${SESAME_DVR_LICENSE_ACTIVATION:-license-server}" \
    bash -s -- --activation-mode trial "${PASS_ARGS[@]}"
