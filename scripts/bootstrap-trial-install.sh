#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
PROTECTED_BOOTSTRAP_URL="${SESAME_DVR_PROTECTED_BOOTSTRAP_URL:-https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-protected-install.sh}"

die() {
  printf '%s: %s\n' "$SCRIPT_NAME" "$*" >&2
  exit 1
}

PASS_ARGS=()
policy_requested=0
explicit_activation_mode=""
idx=1
while [[ "$idx" -le "$#" ]]; do
  arg="${!idx}"
  case "$arg" in
    --activation-mode)
      next_idx=$((idx + 1))
      [[ "$next_idx" -le "$#" ]] || die "--activation-mode requires a value"
      value="${!next_idx}"
      case "$value" in
        trial|customer) ;;
        *) die "--activation-mode must be trial or customer" ;;
      esac
      explicit_activation_mode="$value"
      PASS_ARGS+=("$arg" "$value")
      idx=$((idx + 2))
      ;;
    --activation-mode=*)
      value="${arg#--activation-mode=}"
      case "$value" in
        trial|customer) ;;
        *) die "--activation-mode must be trial or customer" ;;
      esac
      explicit_activation_mode="$value"
      PASS_ARGS+=("$arg")
      idx=$((idx + 1))
      ;;
    --require-bootstrap-policy)
      policy_requested=1
      PASS_ARGS+=("$arg")
      idx=$((idx + 1))
      ;;
    --bootstrap-policy-url)
      next_idx=$((idx + 1))
      [[ "$next_idx" -le "$#" ]] || die "--bootstrap-policy-url requires a value"
      policy_requested=1
      value="${!next_idx}"
      PASS_ARGS+=("$arg" "$value")
      idx=$((idx + 2))
      ;;
    --bootstrap-policy-url=*)
      policy_requested=1
      PASS_ARGS+=("$arg")
      idx=$((idx + 1))
      ;;
    *)
      PASS_ARGS+=("$arg")
      idx=$((idx + 1))
      ;;
  esac
done

USE_TRIAL_DEFAULTS=1
if [[ "$policy_requested" == "1" || "$explicit_activation_mode" == "customer" ]]; then
  USE_TRIAL_DEFAULTS=0
fi

PROTECTED_ARGS=("${PASS_ARGS[@]}")
if [[ "$USE_TRIAL_DEFAULTS" == "1" && -z "$explicit_activation_mode" ]]; then
  PROTECTED_ARGS=(--activation-mode trial "${PROTECTED_ARGS[@]}")
fi

script_source="${BASH_SOURCE[0]:-}"
script_dir=""
if [[ -n "$script_source" ]]; then
  script_dir="$(cd "$(dirname "$script_source")" 2>/dev/null && pwd || true)"
fi
if [[ -n "$script_dir" && -x "$script_dir/bootstrap-protected-install.sh" ]]; then
  if [[ "$USE_TRIAL_DEFAULTS" == "1" ]]; then
    SESAME_DVR_ARTIFACT_CHANNEL="${SESAME_DVR_ARTIFACT_CHANNEL:-protected}" \
      SESAME_DVR_LICENSE_ACTIVATION="${SESAME_DVR_LICENSE_ACTIVATION:-license-server}" \
      exec "$script_dir/bootstrap-protected-install.sh" "${PROTECTED_ARGS[@]}"
  fi
  exec "$script_dir/bootstrap-protected-install.sh" "${PROTECTED_ARGS[@]}"
fi

command -v curl >/dev/null 2>&1 || die "missing required command: curl"
if [[ "$USE_TRIAL_DEFAULTS" == "1" ]]; then
  curl -fsSL "$PROTECTED_BOOTSTRAP_URL" |
    SESAME_DVR_ARTIFACT_CHANNEL="${SESAME_DVR_ARTIFACT_CHANNEL:-protected}" \
      SESAME_DVR_LICENSE_ACTIVATION="${SESAME_DVR_LICENSE_ACTIVATION:-license-server}" \
      bash -s -- "${PROTECTED_ARGS[@]}"
else
  curl -fsSL "$PROTECTED_BOOTSTRAP_URL" | bash -s -- "${PROTECTED_ARGS[@]}"
fi
