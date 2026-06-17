#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"

INSTALL_DIR="/opt/sesame-dvr"
STATE_DIR="/var/lib/sesame-dvr"
TMP_DIR="/var/dvr/tmp"
PORT="${PORT:-3000}"
PRIMARY_SERVICE="sesame-dvr"
ONVIF_SERVICE="sesame-dvr-onvif"
INCLUDE_ONVIF=0
OUTPUT_PATH=""
KEEP_WORK_DIR=0
SKIP_API=0
JOURNAL_LINES="300"

WORK_DIR=""
BUNDLE_DIR=""

usage() {
  cat <<USAGE
Usage:
  $SCRIPT_NAME [options]

Create a sanitized Sesame DVR support diagnostics bundle. The bundle excludes
raw license.json, license-lease.json, config.json, private keys, and archive data.

Options:
  --output PATH            Bundle path. Default: <tmp-dir>/sesame-dvr-support-<ts>.tar.gz.
  --install-dir PATH       Default: $INSTALL_DIR.
  --state-dir PATH         Default: $STATE_DIR.
  --tmp-dir PATH           Default: $TMP_DIR.
  --port PORT              Local runtime HTTP port. Default: $PORT.
  --service NAME           Primary systemd service. Default: $PRIMARY_SERVICE.
  --with-onvif-service     Include $ONVIF_SERVICE systemd status/journal.
  --onvif-service NAME     Default: $ONVIF_SERVICE.
  --journal-lines N        Journal tail per service. Default: $JOURNAL_LINES.
  --skip-api               Do not query local runtime API.
  --keep-work-dir          Keep temporary collection directory.
  -h, --help               Show this help.
USAGE
}

log() {
  printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

warn() {
  printf '[%s] warning: %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

die() {
  printf '%s: %s\n' "$SCRIPT_NAME" "$*" >&2
  exit 1
}

require_arg() {
  local name="$1"
  local value="${2:-}"
  if [[ -z "$value" ]]; then
    die "$name requires a value"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output)
      require_arg "$1" "${2:-}"
      OUTPUT_PATH="$2"
      shift 2
      ;;
    --install-dir)
      require_arg "$1" "${2:-}"
      INSTALL_DIR="$2"
      shift 2
      ;;
    --state-dir)
      require_arg "$1" "${2:-}"
      STATE_DIR="$2"
      shift 2
      ;;
    --tmp-dir)
      require_arg "$1" "${2:-}"
      TMP_DIR="$2"
      shift 2
      ;;
    --port)
      require_arg "$1" "${2:-}"
      PORT="$2"
      shift 2
      ;;
    --service)
      require_arg "$1" "${2:-}"
      PRIMARY_SERVICE="$2"
      shift 2
      ;;
    --with-onvif-service)
      INCLUDE_ONVIF=1
      shift
      ;;
    --onvif-service)
      require_arg "$1" "${2:-}"
      ONVIF_SERVICE="$2"
      shift 2
      ;;
    --journal-lines)
      require_arg "$1" "${2:-}"
      JOURNAL_LINES="$2"
      shift 2
      ;;
    --skip-api)
      SKIP_API=1
      shift
      ;;
    --keep-work-dir)
      KEEP_WORK_DIR=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      die "unknown argument: $1"
      ;;
  esac
done

abs_path() {
  local path="$1"
  if [[ "$path" = /* ]]; then
    printf '%s\n' "$path"
  else
    printf '%s/%s\n' "$(pwd)" "$path"
  fi
}

safe_name() {
  printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_'
}

redact_stream() {
  sed -E \
    -e 's#((rtsp|rtsps|http|https)://)([^/@[:space:]]+):([^/@[:space:]]+)@#\1<redacted>@#g' \
    -e 's#([?&](token|auth|password|passwd|secret|key)=)[^&[:space:]]+#\1<redacted>#Ig' \
    -e 's#(Authorization: Bearer )[A-Za-z0-9._~+/=-]+#\1<redacted>#Ig' \
    -e 's#(X-Management-Token: )[A-Za-z0-9._~+/=-]+#\1<redacted>#Ig'
}

run_capture() {
  local output="$1"
  shift
  {
    printf '$'
    printf ' %q' "$@"
    printf '\n'
    "$@" 2>&1
  } | redact_stream > "$output" || true
}

copy_if_safe() {
  local source="$1"
  local dest="$2"
  [[ -f "$source" ]] || return 0
  install -D -m 0644 "$source" "$dest"
}

read_token_from_env_file() {
  local file="${1:-}"
  [[ -n "$file" && -f "$file" ]] || return 0
  (
    set -a
    # shellcheck source=/dev/null
    . "$file" >/dev/null 2>&1 || exit 0
    printf '%s' "${SESAME_DVR_MANAGEMENT_TOKEN:-}"
  )
}

api_get() {
  local path="$1"
  local output="$2"
  local token="${SESAME_DVR_MANAGEMENT_TOKEN:-}"
  local env_file="${SESAME_DVR_ENV_FILE:-$STATE_DIR/sesame-dvr.env}"
  local curl_args=(-fsS --max-time 8)

  if [[ -z "$token" ]]; then
    token="$(read_token_from_env_file "$env_file")"
  fi
  if [[ -n "$token" ]]; then
    curl_args+=(-H "X-Management-Token: $token" -H "Authorization: Bearer $token")
  fi
  curl_args+=("http://127.0.0.1:$PORT$path")

  if ! curl "${curl_args[@]}" 2>"$output.err" | redact_stream > "$output"; then
    {
      printf 'api_request_failed=%s\n' "$path"
      redact_stream < "$output.err"
    } > "$output"
  fi
  rm -f "$output.err"
}

prepare_workspace() {
  install -d -m 0755 "$TMP_DIR"
  WORK_DIR="$(mktemp -d "$TMP_DIR/sesame-dvr-support.XXXXXX")"
  BUNDLE_DIR="$WORK_DIR/bundle"
  install -d -m 0750 "$BUNDLE_DIR"
}

collect_meta() {
  install -d -m 0750 "$BUNDLE_DIR/meta"
  {
    printf 'generated_at=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    printf 'hostname=%s\n' "$(hostname 2>/dev/null || true)"
    printf 'user_id=%s\n' "$(id -u 2>/dev/null || true)"
    printf 'install_dir=%s\n' "$INSTALL_DIR"
    printf 'state_dir=%s\n' "$STATE_DIR"
    printf 'tmp_dir=%s\n' "$TMP_DIR"
    printf 'port=%s\n' "$PORT"
    printf 'primary_service=%s\n' "$PRIMARY_SERVICE"
    printf 'include_onvif=%s\n' "$INCLUDE_ONVIF"
  } > "$BUNDLE_DIR/meta/summary.env"

  run_capture "$BUNDLE_DIR/meta/uname.txt" uname -a
  if [[ -f /etc/os-release ]]; then
    copy_if_safe /etc/os-release "$BUNDLE_DIR/meta/os-release"
  fi
}

collect_commands() {
  install -d -m 0750 "$BUNDLE_DIR/commands"
  run_capture "$BUNDLE_DIR/commands/df-h.txt" df -h
  run_capture "$BUNDLE_DIR/commands/df-i.txt" df -i
  run_capture "$BUNDLE_DIR/commands/uptime.txt" uptime
  if command -v free >/dev/null 2>&1; then
    run_capture "$BUNDLE_DIR/commands/free-m.txt" free -m
  fi
  if command -v ps >/dev/null 2>&1; then
    run_capture "$BUNDLE_DIR/commands/processes.txt" ps -eo pid,ppid,user,comm,args
  fi
}

collect_systemd() {
  command -v systemctl >/dev/null 2>&1 || return 0

  local service
  local services=("$PRIMARY_SERVICE")
  if [[ "$INCLUDE_ONVIF" == "1" ]]; then
    services+=("$ONVIF_SERVICE")
  fi

  install -d -m 0750 "$BUNDLE_DIR/systemd"
  for service in "${services[@]}"; do
    local safe
    safe="$(safe_name "$service")"
    run_capture "$BUNDLE_DIR/systemd/$safe.status.txt" systemctl status "$service" --no-pager
    run_capture "$BUNDLE_DIR/systemd/$safe.show.txt" systemctl show "$service"
    if command -v journalctl >/dev/null 2>&1; then
      run_capture "$BUNDLE_DIR/systemd/$safe.journal.txt" journalctl -u "$service" -n "$JOURNAL_LINES" --no-pager
    fi
  done

  if command -v coredumpctl >/dev/null 2>&1; then
    run_capture "$BUNDLE_DIR/systemd/coredump-list.txt" coredumpctl list --no-pager
    run_capture "$BUNDLE_DIR/systemd/coredump-info.txt" coredumpctl info --no-pager
  fi

  if [[ -d /var/lib/systemd/coredump ]]; then
    run_capture "$BUNDLE_DIR/systemd/coredump-dir.txt" find /var/lib/systemd/coredump -maxdepth 1 -type f -printf '%TY-%Tm-%Td %TH:%TM %s %p\n'
  fi
}

collect_api() {
  [[ "$SKIP_API" == "1" ]] && return 0

  install -d -m 0750 "$BUNDLE_DIR/api"
  api_get "/api/system/version" "$BUNDLE_DIR/api/system-version.json"
  api_get "/api/system/status" "$BUNDLE_DIR/api/system-status.json"
  api_get "/api/system/license" "$BUNDLE_DIR/api/system-license.json"
  api_get "/api/system/update/status" "$BUNDLE_DIR/api/system-update-status.json"
}

collect_state_metadata() {
  install -d -m 0750 "$BUNDLE_DIR/state"
  copy_if_safe "$STATE_DIR/installed-artifact-contract.json" "$BUNDLE_DIR/state/installed-artifact-contract.json"
  copy_if_safe "$STATE_DIR/installed-artifact-manifest.json" "$BUNDLE_DIR/state/installed-artifact-manifest.json"
  copy_if_safe "$STATE_DIR/installed-anchor.json" "$BUNDLE_DIR/state/installed-anchor.json"
  copy_if_safe "$STATE_DIR/current-anchor.json" "$BUNDLE_DIR/state/current-anchor.json"
  copy_if_safe "$STATE_DIR/anchors/current.json" "$BUNDLE_DIR/state/anchors-current.json"
  copy_if_safe "$STATE_DIR/update/status.json" "$BUNDLE_DIR/state/update-status.json"
  copy_if_safe "$STATE_DIR/update/plan.json" "$BUNDLE_DIR/state/update-plan.json"
  if [[ -d "$STATE_DIR/crash" ]]; then
    run_capture "$BUNDLE_DIR/state/crash-files.txt" find "$STATE_DIR/crash" -maxdepth 1 -type f -printf '%TY-%Tm-%Td %TH:%TM %s %p\n'
  fi
  collect_anchor_file_summary
  if [[ -f "$STATE_DIR/update/update.log" ]]; then
    tail -n "$JOURNAL_LINES" "$STATE_DIR/update/update.log" | redact_stream > "$BUNDLE_DIR/state/update-log-tail.txt" || true
  fi
}

collect_anchor_file_summary() {
  local output="$BUNDLE_DIR/state/anchor-files.txt"
  {
    local path
    for path in "$STATE_DIR/current_anchor.so" "$STATE_DIR/license_anchor.so"; do
      printf 'path=%s\n' "$path"
      if [[ -e "$path" || -L "$path" ]]; then
        ls -l "$path" || true
        readlink "$path" 2>/dev/null || true
        readlink -f "$path" 2>/dev/null || true
        file "$path" 2>/dev/null || true
        sha256sum "$path" 2>/dev/null || true
      else
        printf 'missing\n'
      fi
      printf '\n'
    done
  } | redact_stream > "$output"
}

write_readme() {
  cat > "$BUNDLE_DIR/README.txt" <<'README'
Sesame DVR support diagnostics bundle.

This bundle is intended to be safe for support transfer. It intentionally does
not include raw license.json, license-lease.json, config.json, private keys, or
archive media. Log output is best-effort redacted for URL credentials and bearer
tokens. Review before sending outside your organization if local policy requires
manual approval.
README
}

finish() {
  local status=$?
  if [[ "$status" -ne 0 ]]; then
    warn "diagnostics failed with status $status"
  fi
  if [[ -n "$WORK_DIR" && "$KEEP_WORK_DIR" != "1" ]]; then
    rm -rf "$WORK_DIR"
  elif [[ -n "$WORK_DIR" ]]; then
    warn "kept work dir: $WORK_DIR"
  fi
  exit "$status"
}
trap finish EXIT

main() {
  INSTALL_DIR="$(abs_path "$INSTALL_DIR")"
  STATE_DIR="$(abs_path "$STATE_DIR")"
  TMP_DIR="$(abs_path "$TMP_DIR")"
  if [[ -z "$OUTPUT_PATH" ]]; then
    OUTPUT_PATH="$TMP_DIR/sesame-dvr-support-$(date -u '+%Y%m%dT%H%M%SZ').tar.gz"
  fi
  OUTPUT_PATH="$(abs_path "$OUTPUT_PATH")"

  prepare_workspace
  collect_meta
  collect_commands
  collect_systemd
  collect_api
  collect_state_metadata
  write_readme

  local output_dir
  output_dir="$(dirname "$OUTPUT_PATH")"
  if [[ ! -d "$output_dir" ]]; then
    install -d -m 0755 "$output_dir"
  fi
  tar -czf "$OUTPUT_PATH" -C "$BUNDLE_DIR" .
  chmod 0640 "$OUTPUT_PATH" 2>/dev/null || true
  log "wrote diagnostics bundle: $OUTPUT_PATH"
}

main "$@"
