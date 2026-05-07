#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
UPDATE_BIN="${SESAME_DVR_UPDATE_BIN:-}"
PASSTHROUGH=()

usage() {
  cat <<USAGE
Usage:
  $SCRIPT_NAME [options]

Reinstall the currently installed Sesame DVR build from the artifact index and
refresh the matching per-instance license anchor when required.

Options:
  --update-bin PATH        sesame-dvr-update executable to run.
  -h, --help               Show this help.

All other options are passed through to sesame-dvr-update. Useful examples:
  $SCRIPT_NAME --preflight-only
  $SCRIPT_NAME --install-profile rbt
  $SCRIPT_NAME --artifact-package-format tar.zst
  $SCRIPT_NAME --artifact-json-url URL
USAGE
}

die() {
  printf '%s: %s\n' "$SCRIPT_NAME" "$*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --update-bin)
      [[ -n "${2:-}" ]] || die "--update-bin requires a value"
      UPDATE_BIN="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      PASSTHROUGH+=("$1")
      shift
      ;;
  esac
done

if [[ -z "$UPDATE_BIN" ]]; then
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if [[ -x "$script_dir/sesame-dvr-update.sh" ]]; then
    UPDATE_BIN="$script_dir/sesame-dvr-update.sh"
  elif [[ -x /usr/local/sbin/sesame-dvr-update ]]; then
    UPDATE_BIN="/usr/local/sbin/sesame-dvr-update"
  elif command -v sesame-dvr-update >/dev/null 2>&1; then
    UPDATE_BIN="$(command -v sesame-dvr-update)"
  else
    die "sesame-dvr-update was not found"
  fi
fi

exec "$UPDATE_BIN" --repair-current --force "${PASSTHROUGH[@]}"
