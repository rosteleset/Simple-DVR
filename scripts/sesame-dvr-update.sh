#!/usr/bin/env bash
set -euo pipefail

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin${PATH:+:$PATH}"

SCRIPT_NAME="$(basename "$0")"
UPDATER_VERSION="1"

ARTIFACT_INDEX_URL="${SESAME_DVR_ARTIFACT_INDEX_URL:-https://license.sesameware.com/sesame-dvr-artifacts/protected/index.json}"
ARTIFACT_JSON_URL="${SESAME_DVR_ARTIFACT_JSON_URL:-}"
ARTIFACT_PACKAGE_FORMAT="${SESAME_DVR_ARTIFACT_PACKAGE_FORMAT:-}"
UPDATE_CHANNELS="${SESAME_DVR_UPDATE_CHANNELS:-}"
INSTALLER_URL="${SESAME_DVR_INSTALLER_URL:-https://license.sesameware.com/sesame-dvr-artifacts/install-protected-artifact.sh}"
SUPPORT_TOOLS_BASE_URL="${SESAME_DVR_SUPPORT_TOOLS_BASE_URL:-}"
LICENSE_SERVER_URL="${SESAME_DVR_LICENSE_SERVER_URL:-https://license.sesameware.com/sesame-dvr-license}"
LICENSE_SERVER_URLS="${SESAME_DVR_LICENSE_SERVER_URLS:-}"
if [[ -z "$LICENSE_SERVER_URLS" ]]; then
  if [[ -n "${SESAME_DVR_LICENSE_SERVER_URL:-}" ]]; then
    LICENSE_SERVER_URLS="$LICENSE_SERVER_URL"
  else
    LICENSE_SERVER_URLS="$LICENSE_SERVER_URL,https://license-2.sesameware.com/sesame-dvr-license"
  fi
fi
UPDATE_STATUS_PATH="${SESAME_DVR_UPDATE_STATUS_PATH:-}"
UPDATE_LOG_PATH="${SESAME_DVR_UPDATE_LOG_PATH:-}"
UPDATE_PLAN_PATH="${SESAME_DVR_UPDATE_PLAN_PATH:-}"
UPDATE_LOCK_PATH="${SESAME_DVR_UPDATE_LOCK_PATH:-}"
UPDATE_REQUEST_PATH="${SESAME_DVR_UPDATE_REQUEST_PATH:-}"
ROLLBACK_STATE_PATH="${SESAME_DVR_ROLLBACK_STATE_PATH:-}"

INSTALL_DIR="/opt/sesame-dvr"
STATE_DIR="/var/lib/sesame-dvr"
CONFIG_PATH=""
ENV_FILE=""
TMP_DIR="/var/dvr/tmp"
DVR_ROOT="/var/dvr"
SERVICE="sesame-dvr"
SERVICE_USER=""
SERVICE_GROUP=""
PORT="${PORT:-3000}"
ALLOW_UNSUPPORTED_OS=0
PREFLIGHT_ONLY=0
FORCE=0
REPAIR_CURRENT=0
ROLLBACK_PREVIOUS=0
KEEP_WORK_DIR=0
SKIP_LICENSE_PRECHECK=0
WAIT_SECONDS="180"
MANAGEMENT_TOKEN="${SESAME_DVR_MANAGEMENT_TOKEN:-}"
UPDATE_PRE_STOP_DRAIN="${SESAME_DVR_UPDATE_PRE_STOP_DRAIN:-1}"
UPDATE_PRE_STOP_DRAIN_REQUIRED="${SESAME_DVR_UPDATE_PRE_STOP_DRAIN_REQUIRED:-0}"
UPDATE_PRE_STOP_DRAIN_TIMEOUT_SECONDS="${SESAME_DVR_UPDATE_PRE_STOP_DRAIN_TIMEOUT_SECONDS:-3600}"
UPDATE_PRE_STOP_DRAIN_POLL_SECONDS="${SESAME_DVR_UPDATE_PRE_STOP_DRAIN_POLL_SECONDS:-2}"
UPDATE_PRE_STOP_DRAIN_FLUSH_TIMEOUT_SECONDS="${SESAME_DVR_UPDATE_PRE_STOP_DRAIN_FLUSH_TIMEOUT_SECONDS:-5}"
UPDATE_PRE_STOP_RUNTIME_STOP_CONCURRENCY="${SESAME_DVR_UPDATE_PRE_STOP_RUNTIME_STOP_CONCURRENCY:-32}"
UPDATE_SKIP_SMOKE="${SESAME_DVR_UPDATE_SKIP_SMOKE:-0}"
INSTALLER_ARGS=()
PUBLISH_SERVICE_MODE="auto"
PUBLISH_SERVICE_ARGS_APPENDED=0
RETENTION_PLANNER_SUSPENDED=0
RETENTION_PLANNER_WAS_ENABLED=0
RETENTION_PLANNER_SUSPEND_MODE=""
RUNTIME_RECONCILER_SUSPENDED=0
FAILOVER_BACKUP_TRIGGER_SUSPENDED=0

WORK_DIR=""
ARTIFACT_DIR=""
DOWNLOADED_INSTALLER=""
SELECTED_BUILD_ID=""
UPDATE_ACTION=""
ANCHOR_BUILD_REQUEST=""
ANCHOR_BUILD_RESPONSE=""
LEASE_RENEW_REQUEST=""
LEASE_RENEW_RESPONSE=""
STATUS="failed"

if [[ -z "${LANG:-}" || "${LANG:-}" == "C" || "${LANG:-}" == "POSIX" ]]; then
  export LANG=C.UTF-8
fi
if [[ -z "${LC_ALL:-}" || "${LC_ALL:-}" == "C" || "${LC_ALL:-}" == "POSIX" ]]; then
  export LC_ALL=C.UTF-8
fi

usage() {
  cat <<USAGE
Usage:
  $SCRIPT_NAME [options]

Download the latest matching Sesame DVR artifact from the public protected index and
run the protected artifact installer in repair/update mode.

Options:
  --artifact-index-url URL      Default: $ARTIFACT_INDEX_URL
  --artifact-json-url URL       Override automatic OS/arch artifact selection.
  --artifact-package-format FMT Prefer package format from index: tar.gz or tar.zst.
  --installer-url URL           Default: $INSTALLER_URL
  --support-tools-base-url URL  Base URL passed to the installer for support tool refresh.
  --license-server-url URL      Primary server for anchor/build checks. Default: $LICENSE_SERVER_URL
  --license-server-urls URLS    Runtime lease renewal servers. Default: $LICENSE_SERVER_URLS
  --update-plan-path PATH       Default: <state-dir>/update/plan.json.
  --install-profile NAME        Apply path/service defaults: standard, rbt, video-server, onvif.
  --install-dir PATH            Default: $INSTALL_DIR
  --state-dir PATH              Default: $STATE_DIR
  --config-path PATH            Default: <state-dir>/config.json.
  --env-file PATH               Default: <state-dir>/sesame-dvr.env.
  --tmp-dir PATH                Default: $TMP_DIR
  --dvr-root PATH               Default: $DVR_ROOT
  --service NAME                Default: $SERVICE
  --user NAME                   Runtime user passed to the installer.
  --group NAME                  Runtime group passed to the installer.
  --port PORT                   Local runtime HTTP port. Default: $PORT
  --management-token TOKEN      Token for current-license precheck and installer smoke.
  --publish-service             Refresh managed nginx publication during update.
                                If omitted, an existing installer-managed
                                /etc/nginx/sites-available/sesame-dvr.conf is
                                detected and preserved automatically.
  --no-publish-service          Do not auto-detect or refresh nginx publication.
  --publish-http-port PORT      Public nginx HTTP port passed to installer.
  --publish-server-name NAME    nginx server_name passed to installer.
  --publish-acme                Preserve/configure certbot HTTPS publication.
  --acme-email EMAIL            Email for new Let's Encrypt certificates.
  --acme-staging                Use Let's Encrypt staging ACME endpoint.
  --wait-seconds SECONDS        Default: $WAIT_SECONDS
  --skip-smoke                  Support/debug only: pass --skip-smoke to the
                                protected installer. Can also be set with
                                SESAME_DVR_UPDATE_SKIP_SMOKE=1.
  --no-pre-stop-drain           Do not pause writes/retention queues before restart.
  --pre-stop-drain-timeout SECS Max wait for write/delete/materializer queues before restart.
                                Default: $UPDATE_PRE_STOP_DRAIN_TIMEOUT_SECONDS
  --pre-stop-drain-poll SECS    Queue polling interval while draining.
                                Default: $UPDATE_PRE_STOP_DRAIN_POLL_SECONDS
  --pre-stop-drain-flush-timeout SECS
                                Per-flush RPC timeout while draining.
                                Default: $UPDATE_PRE_STOP_DRAIN_FLUSH_TIMEOUT_SECONDS
  --pre-stop-runtime-stop-concurrency N
                                Max camera runtimes stopped concurrently.
                                Default: $UPDATE_PRE_STOP_RUNTIME_STOP_CONCURRENCY
  --require-pre-stop-drain      Fail if runtime/retention planners cannot be paused.
  --keep-releases COUNT         Pass release pruning limit to installer.
                                Default is installer-controlled, usually 5.
  --preflight-only              Verify the selected artifact without switching.
  --force                       Reinstall even if the selected build is already installed.
  --repair-current              Select the currently installed build from the index.
  --rollback-previous           Switch back to the previous release saved by the last update.
  --allow-unsupported-os        Continue host precheck on unsupported OS.
  --skip-license-precheck       Do not query current runtime license before update.
  --keep-work-dir               Keep downloaded files for debugging.
  -h, --help                    Show this help.
USAGE
}

log() {
  printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

warn() {
  printf '[%s] warning: %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

write_update_stage() {
  local stage="$1"
  local detail="${2:-}"
  local exit_code="${3:-}"
  [[ -n "$UPDATE_STATUS_PATH" ]] || return 0
  command -v python3 >/dev/null 2>&1 || return 0

  local now
  now="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

  if ! python3 - "$UPDATE_STATUS_PATH" "$stage" "$detail" "$exit_code" "$now" "$UPDATE_LOG_PATH" "${SELECTED_BUILD_ID:-}" <<'PY'
import json
import os
import sys
from pathlib import Path

path = Path(sys.argv[1])
stage = sys.argv[2]
detail = sys.argv[3]
exit_code_raw = sys.argv[4]
now = sys.argv[5]
log_path = sys.argv[6]
build_id = sys.argv[7]

try:
    current = json.loads(path.read_text())
    if not isinstance(current, dict):
        current = {}
except Exception:
    current = {}

terminal_stages = {"success", "skipped", "failed"}
active_stages = {
    "resolving",
    "downloading",
    "preflight",
    "draining",
    "installing",
    "restarting",
    "rollback",
}

doc = dict(current)
doc["status"] = stage
doc["updatedAt"] = now

if stage == "resolving" or current.get("status") not in active_stages or not current.get("startedAt"):
    doc["startedAt"] = now
else:
    doc["startedAt"] = current.get("startedAt")

if stage in terminal_stages:
    doc["finishedAt"] = now
    try:
        doc["exitCode"] = int(exit_code_raw) if exit_code_raw != "" else (0 if stage in {"success", "skipped"} else None)
    except Exception:
        doc["exitCode"] = None
else:
    doc["finishedAt"] = None
    doc["exitCode"] = None

doc["pid"] = os.getpid()

if detail:
    doc["detail"] = detail
else:
    doc.pop("detail", None)
if log_path:
    doc["logPath"] = log_path
if build_id:
    doc["buildId"] = build_id

path.parent.mkdir(parents=True, exist_ok=True)
tmp = path.with_name(path.name + ".tmp")
tmp.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
os.replace(tmp, path)
PY
  then
    warn "failed to write update stage status: $stage"
  fi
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

apply_install_profile() {
  local profile="$1"
  case "$profile" in
    standard|protected|rbt|rosintek)
      INSTALL_DIR="/opt/sesame-dvr"
      STATE_DIR="/var/lib/sesame-dvr"
      TMP_DIR="/var/dvr/tmp"
      SERVICE="sesame-dvr"
      PORT="3000"
      ;;
    video-server|video-server.freedom1.ru)
      INSTALL_DIR="/opt/sesame-dvr"
      STATE_DIR="/var/lib/sesame-dvr"
      TMP_DIR="/var/dvr/tmp"
      SERVICE="sesame-dvr"
      PORT="3000"
      ;;
    onvif|onvif.mlzone.ru)
      INSTALL_DIR="/opt/sesame-dvr"
      STATE_DIR="/var/lib/sesame-dvr"
      TMP_DIR="/var/dvr/tmp"
      SERVICE="sesame-dvr"
      PORT="3000"
      ;;
    *)
      die "unsupported install profile: $profile"
      ;;
  esac
  INSTALLER_ARGS+=("--install-profile" "$profile")
}

append_publish_installer_arg() {
  PUBLISH_SERVICE_MODE="explicit"
  INSTALLER_ARGS+=("$@")
}

nginx_site_is_sesame_managed() {
  local site_path="$1"
  [[ -f "$site_path" ]] || return 1

  if grep -q "Managed by Sesame DVR installer" "$site_path"; then
    return 0
  fi

  grep -q "proxy_pass http://127\\.0\\.0\\.1:" "$site_path" &&
    grep -q "alias .*segments/" "$site_path"
}

detect_nginx_http_port() {
  local site_path="$1"
  awk '
    $1 == "listen" {
      value = $2
      gsub(/;.*/, "", value)
      gsub(/[^0-9].*/, "", value)
      if (value != "" && value != "443") {
        print value
        exit
      }
    }
  ' "$site_path"
}

detect_nginx_server_name() {
  local site_path="$1"
  awk '
    $1 == "server_name" {
      for (i = 2; i <= NF; i++) {
        value = $i
        gsub(/;/, "", value)
        if (value != "" && value != "_") {
          print value
          exit
        }
      }
    }
  ' "$site_path"
}

nginx_other_enabled_configs() {
  local enabled_dir="$1"
  local site_resolved="$2"
  local path resolved

  [[ -d "$enabled_dir" ]] || return 0

  for path in "$enabled_dir"/*; do
    [[ -e "$path" || -L "$path" ]] || continue
    resolved="$(readlink -f "$path" 2>/dev/null || true)"

    if [[ -n "$resolved" && "$resolved" == "$site_resolved" ]]; then
      continue
    fi

    printf '%s\n' "$path"
  done
}

detect_nginx_acme_email() {
  local server_name="$1"
  local renewal="/etc/letsencrypt/renewal/$server_name.conf"
  [[ -f "$renewal" ]] || return 0

  awk -F= '
    $1 ~ /^[[:space:]]*email[[:space:]]*$/ {
      value = $2
      sub(/^[[:space:]]+/, "", value)
      sub(/[[:space:]]+$/, "", value)
      if (value != "") {
        print value
        exit
      }
    }
  ' "$renewal"
}

maybe_append_detected_publish_service_args() {
  [[ "$PUBLISH_SERVICE_ARGS_APPENDED" == "0" ]] || return 0
  PUBLISH_SERVICE_ARGS_APPENDED=1

  [[ "$PUBLISH_SERVICE_MODE" == "auto" ]] || return 0

  local site_path="/etc/nginx/sites-available/sesame-dvr.conf"
  local enabled_path="/etc/nginx/sites-enabled/sesame-dvr.conf"
  [[ -f "$site_path" ]] || return 0
  [[ -e "$enabled_path" ]] || return 0
  nginx_site_is_sesame_managed "$site_path" || return 0

  local server_name http_port acme_email enabled_dir site_resolved other_configs
  server_name="$(detect_nginx_server_name "$site_path" || true)"
  http_port="$(detect_nginx_http_port "$site_path" || true)"
  acme_email=""
  enabled_dir="$(dirname "$enabled_path")"
  site_resolved="$(readlink -f "$site_path" 2>/dev/null || printf '%s\n' "$site_path")"
  other_configs="$(nginx_other_enabled_configs "$enabled_dir" "$site_resolved" || true)"

  if [[ -z "$server_name" && -n "$other_configs" ]]; then
    warn "detected Sesame DVR nginx publication without server_name alongside other enabled nginx configs; skipping nginx auto-refresh. Use --publish-server-name <domain> to refresh nginx explicitly or --no-publish-service to keep nginx unchanged."
    return 0
  fi

  INSTALLER_ARGS+=(--publish-service)
  if [[ -n "$http_port" && "$http_port" != "80" ]]; then
    INSTALLER_ARGS+=(--publish-http-port "$http_port")
  fi
  if [[ -n "$server_name" ]]; then
    INSTALLER_ARGS+=(--publish-server-name "$server_name")
  fi
  if grep -Eq 'ssl_certificate[[:space:]]+/etc/letsencrypt/live/' "$site_path"; then
    INSTALLER_ARGS+=(--publish-acme)
    if [[ -n "$server_name" ]]; then
      acme_email="$(detect_nginx_acme_email "$server_name" || true)"
      if [[ -n "$acme_email" ]]; then
        INSTALLER_ARGS+=(--acme-email "$acme_email")
      fi
    fi
  fi

  log "detected installer-managed nginx publication; update will refresh it"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-index-url)
      require_arg "$1" "${2:-}"
      ARTIFACT_INDEX_URL="$2"
      shift 2
      ;;
    --artifact-json-url)
      require_arg "$1" "${2:-}"
      ARTIFACT_JSON_URL="$2"
      shift 2
      ;;
    --artifact-package-format)
      require_arg "$1" "${2:-}"
      case "$2" in
        tar.gz|tar.zst) ARTIFACT_PACKAGE_FORMAT="$2" ;;
        *) die "--artifact-package-format must be tar.gz or tar.zst" ;;
      esac
      shift 2
      ;;
    --installer-url)
      require_arg "$1" "${2:-}"
      INSTALLER_URL="$2"
      shift 2
      ;;
    --support-tools-base-url)
      require_arg "$1" "${2:-}"
      SUPPORT_TOOLS_BASE_URL="${2%/}"
      shift 2
      ;;
    --license-server-url)
      require_arg "$1" "${2:-}"
      LICENSE_SERVER_URL="${2%/}"
      if [[ -z "${SESAME_DVR_LICENSE_SERVER_URLS:-}" ]]; then
        LICENSE_SERVER_URLS="$LICENSE_SERVER_URL"
      fi
      shift 2
      ;;
    --license-server-urls)
      require_arg "$1" "${2:-}"
      LICENSE_SERVER_URLS="$2"
      shift 2
      ;;
    --update-plan-path)
      require_arg "$1" "${2:-}"
      UPDATE_PLAN_PATH="$2"
      shift 2
      ;;
    --install-profile|--profile)
      require_arg "$1" "${2:-}"
      apply_install_profile "$2"
      shift 2
      ;;
    --install-dir)
      require_arg "$1" "${2:-}"
      INSTALL_DIR="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --state-dir)
      require_arg "$1" "${2:-}"
      STATE_DIR="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --config-path)
      require_arg "$1" "${2:-}"
      CONFIG_PATH="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --env-file)
      require_arg "$1" "${2:-}"
      ENV_FILE="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --tmp-dir)
      require_arg "$1" "${2:-}"
      TMP_DIR="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --dvr-root)
      require_arg "$1" "${2:-}"
      DVR_ROOT="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --service)
      require_arg "$1" "${2:-}"
      SERVICE="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --user)
      require_arg "$1" "${2:-}"
      SERVICE_USER="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --group)
      require_arg "$1" "${2:-}"
      SERVICE_GROUP="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --port)
      require_arg "$1" "${2:-}"
      PORT="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --management-token)
      require_arg "$1" "${2:-}"
      MANAGEMENT_TOKEN="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --publish-service)
      append_publish_installer_arg "$1"
      shift
      ;;
    --no-publish-service)
      PUBLISH_SERVICE_MODE="disabled"
      INSTALLER_ARGS+=("$1")
      shift
      ;;
    --publish-http-port)
      require_arg "$1" "${2:-}"
      append_publish_installer_arg "$1" "$2"
      shift 2
      ;;
    --publish-server-name)
      require_arg "$1" "${2:-}"
      append_publish_installer_arg "$1" "$2"
      shift 2
      ;;
    --publish-acme)
      append_publish_installer_arg "$1"
      shift
      ;;
    --acme-email)
      require_arg "$1" "${2:-}"
      append_publish_installer_arg "$1" "$2"
      shift 2
      ;;
    --acme-staging)
      append_publish_installer_arg "$1"
      shift
      ;;
    --wait-seconds)
      require_arg "$1" "${2:-}"
      WAIT_SECONDS="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --skip-smoke)
      UPDATE_SKIP_SMOKE=1
      shift
      ;;
    --no-pre-stop-drain)
      UPDATE_PRE_STOP_DRAIN=0
      shift
      ;;
    --pre-stop-drain-timeout)
      require_arg "$1" "${2:-}"
      UPDATE_PRE_STOP_DRAIN_TIMEOUT_SECONDS="$2"
      shift 2
      ;;
    --pre-stop-drain-poll)
      require_arg "$1" "${2:-}"
      UPDATE_PRE_STOP_DRAIN_POLL_SECONDS="$2"
      shift 2
      ;;
    --pre-stop-drain-flush-timeout)
      require_arg "$1" "${2:-}"
      UPDATE_PRE_STOP_DRAIN_FLUSH_TIMEOUT_SECONDS="$2"
      shift 2
      ;;
    --pre-stop-runtime-stop-concurrency)
      require_arg "$1" "${2:-}"
      UPDATE_PRE_STOP_RUNTIME_STOP_CONCURRENCY="$2"
      shift 2
      ;;
    --require-pre-stop-drain)
      UPDATE_PRE_STOP_DRAIN_REQUIRED=1
      shift
      ;;
    --keep-releases)
      require_arg "$1" "${2:-}"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --preflight-only)
      PREFLIGHT_ONLY=1
      shift
      ;;
    --force)
      FORCE=1
      shift
      ;;
    --repair-current)
      REPAIR_CURRENT=1
      FORCE=1
      shift
      ;;
    --rollback-previous)
      ROLLBACK_PREVIOUS=1
      shift
      ;;
    --allow-unsupported-os)
      ALLOW_UNSUPPORTED_OS=1
      shift
      ;;
    --skip-license-precheck)
      SKIP_LICENSE_PRECHECK=1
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
      die "unknown argument: $1"
      ;;
  esac
done

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

truthy() {
  case "${1:-}" in
    1|true|TRUE|yes|YES|on|ON) return 0 ;;
    *) return 1 ;;
  esac
}

check_root() {
  if [[ "$(id -u)" != "0" ]]; then
    die "must run as root"
  fi
}

resolve_update_state_paths() {
  [[ -n "$UPDATE_STATUS_PATH" ]] || UPDATE_STATUS_PATH="$STATE_DIR/update/status.json"
  [[ -n "$UPDATE_LOG_PATH" ]] || UPDATE_LOG_PATH="$STATE_DIR/update/update.log"
  [[ -n "$UPDATE_PLAN_PATH" ]] || UPDATE_PLAN_PATH="$STATE_DIR/update/plan.json"
  [[ -n "$ROLLBACK_STATE_PATH" ]] || ROLLBACK_STATE_PATH="$STATE_DIR/update/rollback.json"
  [[ -n "$UPDATE_REQUEST_PATH" ]] || UPDATE_REQUEST_PATH="$STATE_DIR/update/request.json"
}

apply_update_request_file() {
  [[ -n "$UPDATE_REQUEST_PATH" && -f "$UPDATE_REQUEST_PATH" ]] || return 0

  local parsed skip_pre_stop_drain
  skip_pre_stop_drain=0

  if parsed="$(python3 - "$UPDATE_REQUEST_PATH" 2>&1 <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])

try:
    doc = json.loads(path.read_text())
except Exception as exc:
    raise SystemExit(f"invalid update request {path}: {exc}")

if not isinstance(doc, dict):
    raise SystemExit(f"invalid update request {path}: expected object")

skip = doc.get("skipPreStopDrain") is True
print(f"skip_pre_stop_drain={1 if skip else 0}")
PY
  )"; then
    eval "$parsed"
  else
    warn "$parsed"
  fi

  rm -f "$UPDATE_REQUEST_PATH" || warn "failed to remove update request: $UPDATE_REQUEST_PATH"

  if [[ "$skip_pre_stop_drain" == "1" ]]; then
    UPDATE_PRE_STOP_DRAIN=0
    log "update request: pre-stop storage drain disabled for this run"
  fi
}

preserve_instance_publication_scope() {
  if [[ "$PUBLISH_SERVICE_MODE" != "auto" || "$SERVICE" == "sesame-dvr" ]]; then
    return 0
  fi

  PUBLISH_SERVICE_MODE="disabled"
  INSTALLER_ARGS+=(--no-publish-service)
  log "disabled nginx auto-refresh for non-default service $SERVICE"
}

acquire_update_lock() {
  local lock_dir
  if [[ -z "$UPDATE_LOCK_PATH" ]]; then
    UPDATE_LOCK_PATH="$STATE_DIR/update/update.lock"
  fi

  lock_dir="$(dirname "$UPDATE_LOCK_PATH")"
  install -d -m 0755 "$lock_dir"

  exec 9>"$UPDATE_LOCK_PATH"
  if ! flock -n 9; then
    die "another Sesame DVR update is already running (lock: $UPDATE_LOCK_PATH)"
  fi
}

cleanup() {
  local status="$?"
  if [[ "$status" == "0" ]]; then
    STATUS="ok"
  else
    if [[ "$RUNTIME_RECONCILER_SUSPENDED" == "1" ]]; then
      resume_runtime_reconciler || true
    fi
    if [[ "$FAILOVER_BACKUP_TRIGGER_SUSPENDED" == "1" ]]; then
      resume_failover_backup_trigger || true
    fi
    if [[ "$RETENTION_PLANNER_SUSPENDED" == "1" ]]; then
      resume_retention_planner || true
    fi
    write_update_stage "failed" "Updater exited with status $status" "$status" || true
  fi

  if [[ -n "$WORK_DIR" && "$KEEP_WORK_DIR" != "1" ]]; then
    rm -rf "$WORK_DIR"
  elif [[ -n "$WORK_DIR" ]]; then
    warn "kept update work dir: $WORK_DIR"
  fi
}
trap cleanup EXIT

host_arch() {
  local arch
  arch="$(uname -m)"
  case "$arch" in
    x86_64|amd64) printf '%s\n' "amd64" ;;
    *) die "unsupported architecture $arch; no public protected artifact is available" ;;
  esac
}

read_os_release() {
  os_id=""
  version_id=""
  pretty_name=""

  if [[ -f /etc/os-release ]]; then
    # shellcheck source=/dev/null
    . /etc/os-release
    os_id="${ID:-}"
    version_id="${VERSION_ID:-}"
    pretty_name="${PRETTY_NAME:-}"
  fi

  case "$os_id:$version_id" in
    ubuntu:22.04|ubuntu:24.04|ubuntu:26.04|debian:12|debian:13)
      ;;
    *)
      if [[ "$ALLOW_UNSUPPORTED_OS" == "1" ]]; then
        warn "unsupported OS ${os_id:-unknown} ${version_id:-unknown}; continuing because --allow-unsupported-os was passed"
      else
        die "unsupported OS ${os_id:-unknown} ${version_id:-unknown}; pass --artifact-json-url for a custom artifact or --allow-unsupported-os to override host precheck"
      fi
      ;;
  esac
}

download_file() {
  local url="$1"
  local out="$2"
  log "downloading $url"
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 600 "$url" -o "$out"
}

prepare_workspace() {
  install -d -m 0755 "$TMP_DIR"
  WORK_DIR="$(mktemp -d "$TMP_DIR/sesame-dvr-update.XXXXXX")"
  ARTIFACT_DIR="$WORK_DIR/artifact"
  DOWNLOADED_INSTALLER="$WORK_DIR/install-protected-artifact.sh"
  ANCHOR_BUILD_REQUEST="$WORK_DIR/anchor-build-request.json"
  ANCHOR_BUILD_RESPONSE="$WORK_DIR/anchor-build-response.json"
  LEASE_RENEW_REQUEST="$WORK_DIR/lease-renew-request.json"
  LEASE_RENEW_RESPONSE="$WORK_DIR/lease-renew-response.json"
  install -d -m 0700 "$WORK_DIR"
  install -d -m 0755 "$ARTIFACT_DIR"
}

resolve_artifact_json_url() {
  if [[ -n "$ARTIFACT_JSON_URL" ]]; then
    log "using explicit artifact: $ARTIFACT_JSON_URL"
    return 0
  fi

  local index_path="$WORK_DIR/artifact-index.json"
  local arch os_id version_id desired_build_id
  arch="$(host_arch)"
  read_os_release
  desired_build_id=""
  if [[ "$REPAIR_CURRENT" == "1" ]]; then
    desired_build_id="$(installed_build_id)"
    [[ -n "$desired_build_id" ]] || die "--repair-current requires $STATE_DIR/installed-artifact-contract.json with buildId"
  fi

  download_file "$ARTIFACT_INDEX_URL" "$index_path"
  local selected
  selected="$(
    python3 - "$index_path" "${os_id:-}" "${version_id:-}" "$arch" "$ARTIFACT_PACKAGE_FORMAT" "$desired_build_id" "$UPDATE_CHANNELS" "$STATE_DIR/license-lease.json" "$STATE_DIR/license.json" "$STATE_DIR/installed-artifact-contract.json" <<'PY'
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

index_path, os_id, version_id, arch, preferred_format, desired_build_id, env_update_channels, lease_path, license_path, current_contract_path = sys.argv[1:11]
try:
    index = json.loads(Path(index_path).read_text())
except Exception as exc:
    raise SystemExit(f"artifact index is not valid JSON: {exc}")

artifacts = index.get("artifacts") or []
if not isinstance(artifacts, list) or not artifacts:
    raise SystemExit("artifact index does not contain any artifacts")

def norm_version(value):
    return str(value or "").strip()

def package_url(item):
    if preferred_format:
        for package in item.get("packages") or []:
            if (
                isinstance(package, dict)
                and package.get("format") == preferred_format
                and package.get("artifactJsonUrl")
            ):
                return package["artifactJsonUrl"]
        if preferred_format == "tar.gz" and item.get("artifactJsonUrl"):
            return item["artifactJsonUrl"]
        return None
    return item.get("artifactJsonUrl")

def split_channels(value):
    if not isinstance(value, str):
        return []
    return [item.strip() for item in value.replace("\n", ",").replace("\t", ",").replace(" ", ",").split(",") if item.strip()]

def channels_from_document(path):
    try:
        doc = json.loads(Path(path).read_text(encoding="utf-8"))
    except Exception:
        return []
    payload = doc.get("payload") if isinstance(doc, dict) and isinstance(doc.get("payload"), dict) else doc
    if not isinstance(payload, dict):
        return []
    artifact = payload.get("artifact")
    if not isinstance(artifact, dict):
        return []
    values = artifact.get("updateChannels")
    if isinstance(values, list):
        return [str(item).strip() for item in values if str(item).strip()]
    value = artifact.get("updateChannel")
    if isinstance(value, str):
        return split_channels(value)
    return []

allowed_update_channels = (
    split_channels(env_update_channels)
    or channels_from_document(lease_path)
    or channels_from_document(license_path)
    or ["release"]
)
allowed_update_channels_set = set(allowed_update_channels)

def update_channel(item):
    value = item.get("updateChannel") or "release"
    return str(value).strip() or "release"

def update_channel_rank(item):
    channel = update_channel(item)
    try:
        return allowed_update_channels.index(channel)
    except ValueError:
        return len(allowed_update_channels)

def parse_datetime(value):
    if not isinstance(value, str) or not value.strip():
        return None
    value = value.strip()
    try:
        return int(datetime.fromisoformat(value.replace("Z", "+00:00")).timestamp())
    except Exception:
        return None

def build_id_timestamp(value):
    if not isinstance(value, str):
        return None
    marker = value.rsplit("-", 1)[-1]
    if len(marker) != 15 or not marker.endswith("Z") or not marker[:14].isdigit():
        return None
    try:
        return int(datetime.strptime(marker[:14], "%Y%m%d%H%M%S").replace(tzinfo=timezone.utc).timestamp())
    except Exception:
        return None

def artifact_sort_ts(item):
    return parse_datetime(item.get("sourceCommitDate")) or build_id_timestamp(item.get("buildId"))

def artifact_sort_key(item):
    return (
        update_channel_rank(item),
        -(artifact_sort_ts(item) or 0),
        str(item.get("buildId") or ""),
    )

def read_current_contract(path):
    try:
        doc = json.loads(Path(path).read_text(encoding="utf-8"))
    except Exception:
        return {}
    return doc if isinstance(doc, dict) else {}

current_contract = read_current_contract(current_contract_path)
current_source = current_contract.get("source") if isinstance(current_contract.get("source"), dict) else {}
current_sort_ts = (
    parse_datetime(current_contract.get("sourceCommitDate"))
    or parse_datetime(current_source.get("commitDate"))
    or build_id_timestamp(current_contract.get("buildId"))
)
current_build_id = str(current_contract.get("buildId") or "")

def match(item):
    return (
        item.get("os") == os_id
        and norm_version(item.get("version")) == norm_version(version_id)
        and item.get("arch") == arch
        and update_channel(item) in allowed_update_channels_set
        and (not desired_build_id or item.get("buildId") == desired_build_id)
        and package_url(item)
    )

matching = [item for item in artifacts if isinstance(item, dict) and match(item)]
if desired_build_id:
    eligible = matching
elif current_sort_ts:
    eligible = [
        item for item in matching
        if item.get("buildId") == current_build_id
        or artifact_sort_ts(item) is None
        or artifact_sort_ts(item) > current_sort_ts
    ]
else:
    eligible = matching

eligible.sort(key=artifact_sort_key)
if eligible:
    item = eligible[0]
    print(f"{package_url(item)}\t{item.get('buildId') or ''}")
else:
    available_items = sorted(
        {
            f"{item.get('os') or '?'} {item.get('version') or '?'} {item.get('arch') or '?'}"
            for item in artifacts
            if isinstance(item, dict)
            and update_channel(item) in allowed_update_channels_set
        }
    )
    available = ", ".join(available_items)
    package_hint = f" packageFormat={preferred_format}" if preferred_format else ""
    build_hint = f" buildId={desired_build_id}" if desired_build_id else ""
    if matching and current_sort_ts and not desired_build_id:
        raise SystemExit(
            f"no newer artifact in index for host os={os_id or 'unknown'} version={version_id or 'unknown'} arch={arch}{package_hint}; currentBuildId={current_build_id or 'unknown'}; allowedUpdateChannels={','.join(allowed_update_channels)}; matching candidates are not newer"
        )
    else:
        raise SystemExit(
            f"no artifact in index for host os={os_id or 'unknown'} version={version_id or 'unknown'} arch={arch}{package_hint}{build_hint}; allowedUpdateChannels={','.join(allowed_update_channels)}; available: {available}"
        )
PY
  )"
  ARTIFACT_JSON_URL="${selected%%$'\t'*}"
  if [[ "$selected" == *$'\t'* ]]; then
    SELECTED_BUILD_ID="${selected#*$'\t'}"
  fi
  log "selected artifact: $ARTIFACT_JSON_URL"
}

download_installer() {
  download_file "$INSTALLER_URL" "$DOWNLOADED_INSTALLER"
  chmod 0755 "$DOWNLOADED_INSTALLER"
}

download_artifact_contract() {
  download_file "$ARTIFACT_JSON_URL" "$ARTIFACT_DIR/artifact.json"
}

download_artifact_package() {
  local list_file="$WORK_DIR/artifact-downloads.tsv"
  if [[ ! -f "$ARTIFACT_DIR/artifact.json" ]]; then
    download_artifact_contract
  fi

  python3 - "$ARTIFACT_JSON_URL" "$ARTIFACT_DIR/artifact.json" > "$list_file" <<'PY'
import json
import sys
from pathlib import Path
from urllib.parse import urljoin

artifact_json_url = sys.argv[1]
contract_path = Path(sys.argv[2])
contract = json.loads(contract_path.read_text())
files = contract.get("files") or {}
base_url = artifact_json_url.rsplit("/", 1)[0] + "/"

def safe_path(name, required=True):
    entry = files.get(name) or {}
    path = entry.get("path")
    if not path:
        if required:
            raise SystemExit(f"artifact.json missing files.{name}.path")
        return None
    candidate = Path(path)
    if candidate.is_absolute() or ".." in candidate.parts or str(candidate) in {"", "."}:
        raise SystemExit(f"unsafe files.{name}.path: {path}")
    return candidate.as_posix()

for name, required in [("artifact", True), ("sha256", True), ("manifest", False)]:
    path = safe_path(name, required)
    if path is None:
        continue
    print(f"{name}\t{urljoin(base_url, path)}\t{path}")

artifact = files.get("artifact") or {}
signature = artifact.get("signature")
if not isinstance(signature, dict):
    signature = files.get("artifactSignature")
if isinstance(signature, dict):
    path = signature.get("path")
    if path:
        candidate = Path(path)
        if candidate.is_absolute() or ".." in candidate.parts or str(candidate) in {"", "."}:
            raise SystemExit(f"unsafe artifact signature path: {path}")
        print(f"artifactSignature\t{urljoin(base_url, candidate.as_posix())}\t{candidate.as_posix()}")

release_signing = contract.get("releaseSigning") if isinstance(contract.get("releaseSigning"), dict) else {}
public_key = release_signing.get("publicKey") if isinstance(release_signing.get("publicKey"), dict) else files.get("artifactSigningPublicKey")
if isinstance(public_key, dict):
    path = public_key.get("path")
    if path:
        candidate = Path(path)
        if candidate.is_absolute() or ".." in candidate.parts or str(candidate) in {"", "."}:
            raise SystemExit(f"unsafe release signing public key path: {path}")
        print(f"releaseSigningPublicKey\t{urljoin(base_url, candidate.as_posix())}\t{candidate.as_posix()}")
PY

  local name url path
  while IFS=$'\t' read -r name url path; do
    [[ -n "$name" ]] || continue
    case "$name" in
      artifact)
        download_file "$url" "$ARTIFACT_DIR/$(basename "$path")"
        ;;
      sha256)
        download_file "$url" "$ARTIFACT_DIR/sha256.txt"
        ;;
      manifest)
        if ! download_file "$url" "$ARTIFACT_DIR/$(basename "$path")"; then
          warn "optional manifest download failed"
        fi
        ;;
      artifactSignature)
        download_file "$url" "$ARTIFACT_DIR/$(basename "$path")"
        ;;
      releaseSigningPublicKey)
        download_file "$url" "$ARTIFACT_DIR/release-signing-public.pem"
        ;;
      *)
        die "unexpected artifact download entry: $name"
        ;;
    esac
  done < "$list_file"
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

check_current_license() {
  if [[ "$SKIP_LICENSE_PRECHECK" == "1" || "$PREFLIGHT_ONLY" == "1" ]]; then
    return 0
  fi

  local body="$WORK_DIR/current-license.json"
  local token="${MANAGEMENT_TOKEN:-${SESAME_DVR_MANAGEMENT_TOKEN:-}}"
  local env_file="${SESAME_DVR_ENV_FILE:-$STATE_DIR/sesame-dvr.env}"
  local curl_args=(-sS -o "$body" -w '%{http_code}' --max-time 8)

  if [[ -z "$token" ]]; then
    token="$(read_token_from_env_file "$env_file")"
  fi
  if [[ -n "$token" ]]; then
    curl_args+=(-H "X-Management-Token: $token" -H "Authorization: Bearer $token")
  fi
  curl_args+=("http://127.0.0.1:$PORT/api/system/license")

  local code rc
  set +e
  code="$(curl "${curl_args[@]}" 2>/dev/null)"
  rc=$?
  set -e

  if [[ "$rc" -ne 0 || -z "$code" || "$code" == "000" ]]; then
    warn "current license precheck skipped: runtime API is unavailable on 127.0.0.1:$PORT"
    return 0
  fi
  if [[ "$code" == "401" || "$code" == "403" ]]; then
    warn "current license precheck skipped: runtime API authorization failed"
    return 0
  fi
  if [[ "$code" != 2* ]]; then
    warn "current license precheck skipped: runtime API returned HTTP $code"
    return 0
  fi

  local result
  if ! result="$(python3 - "$body" <<'PY'
import json
import sys
from pathlib import Path

try:
    doc = json.loads(Path(sys.argv[1]).read_text())
except Exception as exc:
    print(f"unknown\tinvalid JSON: {exc}")
    sys.exit(0)

license_status = doc.get("license") or {}
effective = license_status.get("effective") or {}
status = license_status.get("status")
valid = license_status.get("valid")
effective_valid = effective.get("valid")
reason = (
    effective.get("reason")
    or license_status.get("reason")
    or effective.get("message")
    or license_status.get("message")
    or status
    or "license_invalid"
)

if valid is False or effective_valid is False or status in {"invalid", "expired", "missing"}:
    print(f"invalid\t{reason}")
elif valid is True and (effective_valid is True or effective_valid is None) and status in {None, "valid"}:
    print(f"valid\t{status or 'valid'}")
else:
    print(f"unknown\tstatus={status!r} valid={valid!r} effectiveValid={effective_valid!r}")
PY
  )"; then
    warn "current license precheck skipped: could not parse runtime response"
    return 0
  fi

  local state detail
  state="${result%%$'\t'*}"
  detail="$result"
  if [[ "$result" == *$'\t'* ]]; then
    detail="${result#*$'\t'}"
  fi

  case "$state" in
    valid)
      log "current license precheck passed: $detail"
      ;;
    invalid)
      die "current license is not valid: $detail"
      ;;
    *)
      warn "current license precheck inconclusive: $detail"
      ;;
  esac
}

truthy_setting() {
  local value="${1:-}"
  case "${value,,}" in
    ""|0|false|no|off|disabled) return 1 ;;
    *) return 0 ;;
  esac
}

nonnegative_integer_or_default() {
  local value="${1:-}"
  local default="$2"
  if [[ "$value" =~ ^[0-9]+$ ]]; then
    printf '%s\n' "$value"
  else
    printf '%s\n' "$default"
  fi
}

current_release_bin() {
  local candidate
  for candidate in "$INSTALL_DIR/current/bin/sesame_dvr" "$INSTALL_DIR/bin/sesame_dvr"; do
    if [[ -x "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done

  return 1
}

run_current_release_rpc() {
  local code="$1"
  local release_bin raw rc
  release_bin="$(current_release_bin)" || return 127
  raw="$WORK_DIR/release-rpc.$RANDOM.out"

  set +e
  RELEASE_NODE="${RELEASE_NODE:-sesame_dvr}" "$release_bin" rpc "$code" </dev/null >"$raw" 2>&1
  rc=$?
  set -e

  if [[ "$rc" -eq 0 ]]; then
    tail -n 1 "$raw"
  else
    LC_ALL=C tail -c 1000 "$raw" >&2 2>/dev/null || true
  fi

  rm -f "$raw"
  return "$rc"
}

suspend_runtime_reconciler() {
  local code result
  code=$(cat <<'ELIXIR'
case Process.whereis(SesameDvr.Camera.RuntimeReconciler) do
  nil ->
    IO.puts("not_running")

  pid when is_pid(pid) ->
    try do
      :sys.suspend(pid, 5_000)
      IO.puts("suspended")
    catch
      :exit, reason ->
        IO.puts("failed\t" <> inspect(reason))
    end
end
ELIXIR
)

  if ! result="$(run_current_release_rpc "$code")"; then
    return 1
  fi

  case "$result" in
    suspended)
      RUNTIME_RECONCILER_SUSPENDED=1
      log "runtime reconciler suspended before update restart"
      ;;
    not_running)
      log "runtime reconciler is not running; pre-stop drain will still stop active runtimes"
      ;;
    *)
      warn "unexpected runtime reconciler suspend result: $result"
      return 1
      ;;
  esac
}

resume_runtime_reconciler() {
  [[ "$RUNTIME_RECONCILER_SUSPENDED" == "1" ]] || return 0

  local code result
  code=$(cat <<'ELIXIR'
case Process.whereis(SesameDvr.Camera.RuntimeReconciler) do
  nil ->
    IO.puts("not_running")

  pid when is_pid(pid) ->
    try do
      :sys.resume(pid, 5_000)
      IO.puts("resumed")
    catch
      :exit, reason ->
        IO.puts("failed\t" <> inspect(reason))
    end
end
ELIXIR
)

  if result="$(run_current_release_rpc "$code")"; then
    log "runtime reconciler resume result: $result"
  else
    warn "runtime reconciler resume failed"
    return 1
  fi

  RUNTIME_RECONCILER_SUSPENDED=0
}

suspend_failover_backup_trigger() {
  local code result
  code=$(cat <<'ELIXIR'
case Process.whereis(SesameDvr.Failover.BackupTrigger) do
  nil ->
    IO.puts("not_running")

  pid when is_pid(pid) ->
    try do
      :sys.suspend(pid, 5_000)
      IO.puts("suspended")
    catch
      :exit, reason ->
        IO.puts("failed\t" <> inspect(reason))
    end
end
ELIXIR
)

  if ! result="$(run_current_release_rpc "$code")"; then
    return 1
  fi

  case "$result" in
    suspended)
      FAILOVER_BACKUP_TRIGGER_SUSPENDED=1
      log "failover backup trigger suspended before update restart"
      ;;
    not_running)
      log "failover backup trigger is not running; pre-stop drain will still stop active runtimes"
      ;;
    *)
      warn "unexpected failover backup trigger suspend result: $result"
      return 1
      ;;
  esac
}

resume_failover_backup_trigger() {
  [[ "$FAILOVER_BACKUP_TRIGGER_SUSPENDED" == "1" ]] || return 0

  local code result
  code=$(cat <<'ELIXIR'
case Process.whereis(SesameDvr.Failover.BackupTrigger) do
  nil ->
    IO.puts("not_running")

  pid when is_pid(pid) ->
    try do
      :sys.resume(pid, 5_000)
      IO.puts("resumed")
    catch
      :exit, reason ->
        IO.puts("failed\t" <> inspect(reason))
    end
end
ELIXIR
)

  if result="$(run_current_release_rpc "$code")"; then
    log "failover backup trigger resume result: $result"
  else
    warn "failover backup trigger resume failed"
    return 1
  fi

  FAILOVER_BACKUP_TRIGGER_SUSPENDED=0
}

stop_stream_runtimes_before_restart() {
  local concurrency poll code result stopped failed active mode
  local result_file error_file rc_file done_file rpc_pid rc now last_log
  concurrency="$(nonnegative_integer_or_default "$UPDATE_PRE_STOP_RUNTIME_STOP_CONCURRENCY" 32)"
  if [[ "$concurrency" -lt 1 ]]; then
    concurrency=1
  fi
  poll="$(nonnegative_integer_or_default "$UPDATE_PRE_STOP_DRAIN_POLL_SECONDS" 2)"
  if [[ "$poll" -lt 1 ]]; then
    poll=1
  fi

  code=$(cat <<ELIXIR
manager = SesameDvr.Camera.Manager
runtime_state = SesameDvr.Camera.RuntimeState
store = SesameDvr.Config.Store
concurrency = $concurrency

cond do
  not Code.ensure_loaded?(manager) or not Code.ensure_loaded?(store) ->
    IO.puts("legacy_missing_runtime_stop")

  not function_exported?(store, :get, 0) or
      not function_exported?(manager, :supervisor_running?, 1) or
      (not function_exported?(manager, :request_stop_runtime, 1) and
         not function_exported?(manager, :stop_runtime, 1)) ->
    IO.puts("legacy_missing_runtime_stop")

  true ->
    config = store.get()
    cameras = Map.get(config, :cameras, [])
    cameras = if is_list(cameras), do: cameras, else: []
    runtime_state_available? =
      Code.ensure_loaded?(runtime_state) and function_exported?(runtime_state, :set, 2)

    stop_fun =
      cond do
        function_exported?(manager, :request_stop_runtime, 1) ->
          {:request_stop_runtime, fn name -> manager.request_stop_runtime(name) end}

        function_exported?(manager, :stop_runtime, 1) ->
          {:stop_runtime, fn name -> manager.stop_runtime(name) end}
      end

    active =
      Enum.flat_map(cameras, fn camera ->
        name = Map.get(camera, :name)
        if is_binary(name) and manager.supervisor_running?(name), do: [name], else: []
      end)

    if runtime_state_available? do
      Enum.each(active, fn name -> runtime_state.set(name, :stopped) end)
    end

    results =
      active
      |> Task.async_stream(
        fn name ->
          {_mode, fun} = stop_fun
          {name, fun.(name)}
        end,
        max_concurrency: max(concurrency, 1),
        timeout: 300_000,
        on_timeout: :kill_task,
        ordered: false
      )
      |> Enum.to_list()

    failed =
      Enum.count(results, fn
        {:ok, {_name, :ok}} -> false
        _other -> true
      end)

    stopped = max(length(active) - failed, 0)
    {mode, _fun} = stop_fun
    IO.puts(Enum.join(["stopped", stopped, failed, length(active), mode], "\t"))
end
ELIXIR
)

  result_file="$WORK_DIR/runtime-stop.$RANDOM.out"
  error_file="$WORK_DIR/runtime-stop.$RANDOM.err"
  rc_file="$WORK_DIR/runtime-stop.$RANDOM.rc"
  done_file="$WORK_DIR/runtime-stop.$RANDOM.done"

  log "requesting stream runtime stops before update restart: concurrency=$concurrency"

  (
    set +e
    run_current_release_rpc "$code" >"$result_file" 2>"$error_file"
    printf '%s\n' "$?" >"$rc_file"
    : >"$done_file"
  ) &
  rpc_pid="$!"
  last_log=0

  while [[ ! -f "$done_file" ]]; do
    now="$(date +%s)"
    if [[ $((now - last_log)) -ge 5 ]]; then
      log_storage_pipeline_progress "stream runtime stop in progress before update restart" "stop_rpc=running" || true
      last_log="$now"
    fi

    sleep "$poll"
  done

  wait "$rpc_pid" || true
  rc="$(cat "$rc_file" 2>/dev/null || printf '1')"

  if [[ "$rc" != "0" ]]; then
    LC_ALL=C tail -c 1000 "$error_file" >&2 2>/dev/null || true
    rm -f "$result_file" "$error_file" "$rc_file" "$done_file"
    return 1
  fi

  result="$(tail -n 1 "$result_file" 2>/dev/null || true)"
  rm -f "$result_file" "$error_file" "$rc_file" "$done_file"

  if [[ "$result" == "legacy_missing_runtime_stop" ]]; then
    warn "pre-stop runtime stop skipped: current release does not expose runtime stop APIs"
    return 0
  fi

  IFS=$'\t' read -r _label stopped failed active mode <<<"$result"
  stopped="${stopped:-0}"
  failed="${failed:-0}"
  active="${active:-0}"
  mode="${mode:-stop_runtime}"

  log "stream runtime stops requested before update restart: requested=$stopped failed=$failed active_before=$active concurrency=$concurrency mode=$mode"
  log_storage_pipeline_progress "stream runtime stop RPC completed before queue drain" "stop_rpc=done" || true

  if [[ "$failed" =~ ^[0-9]+$ && "$failed" -gt 0 ]]; then
    return 1
  fi
}

suspend_retention_planner() {
  local code result
  code=$(cat <<'ELIXIR'
module = SesameDvr.Retention.Scheduler

case Process.whereis(module) do
  nil ->
    IO.puts("not_running")

  pid when is_pid(pid) ->
    cond do
      Code.ensure_loaded?(module) and function_exported?(module, :update_runtime, 2) ->
        enabled? =
          try do
            case module.metrics(5_000) do
              %{enabled: value} -> value == true
              _other -> true
            end
          catch
            :exit, _reason -> true
          end

        try do
          case module.update_runtime(%{enabled: false}, 5_000) do
            :ok -> IO.puts("disabled\t" <> to_string(enabled?))
            other -> IO.puts("failed\t" <> inspect(other))
          end
        catch
          :exit, reason ->
            IO.puts("failed\t" <> inspect(reason))
        end

      true ->
        try do
          :sys.suspend(pid, 5_000)
          IO.puts("suspended_legacy")
        catch
          :exit, reason ->
            IO.puts("failed\t" <> inspect(reason))
        end
    end
end
ELIXIR
)

  if ! result="$(run_current_release_rpc "$code")"; then
    return 1
  fi

  case "$result" in
    disabled$'\t'true)
      RETENTION_PLANNER_SUSPENDED=1
      RETENTION_PLANNER_WAS_ENABLED=1
      RETENTION_PLANNER_SUSPEND_MODE="runtime_disabled"
      log "retention planner disabled before update restart"
      ;;
    disabled$'\t'false)
      RETENTION_PLANNER_SUSPENDED=1
      RETENTION_PLANNER_WAS_ENABLED=0
      RETENTION_PLANNER_SUSPEND_MODE="runtime_disabled"
      log "retention planner already disabled before update restart"
      ;;
    suspended_legacy)
      RETENTION_PLANNER_SUSPENDED=1
      RETENTION_PLANNER_WAS_ENABLED=1
      RETENTION_PLANNER_SUSPEND_MODE="sys_suspend"
      log "retention planner suspended before update restart"
      ;;
    not_running)
      log "retention planner is not running; pre-stop drain will still check DeleteQueue"
      ;;
    *)
      warn "unexpected retention planner suspend result: $result"
      return 1
      ;;
  esac
}

resume_retention_planner() {
  [[ "$RETENTION_PLANNER_SUSPENDED" == "1" ]] || return 0

  if [[ "$RETENTION_PLANNER_SUSPEND_MODE" == "runtime_disabled" && "$RETENTION_PLANNER_WAS_ENABLED" != "1" ]]; then
    log "retention planner left disabled after update restart because it was disabled before drain"
    RETENTION_PLANNER_SUSPENDED=0
    RETENTION_PLANNER_SUSPEND_MODE=""
    RETENTION_PLANNER_WAS_ENABLED=0
    return 0
  fi

  local code result
  if [[ "$RETENTION_PLANNER_SUSPEND_MODE" == "runtime_disabled" ]]; then
    code=$(cat <<'ELIXIR'
module = SesameDvr.Retention.Scheduler

case Process.whereis(module) do
  nil ->
    IO.puts("not_running")

  _pid ->
    try do
      case module.update_runtime(%{enabled: true}, 5_000) do
        :ok -> IO.puts("resumed")
        other -> IO.puts("failed\t" <> inspect(other))
      end
    catch
      :exit, reason ->
        IO.puts("failed\t" <> inspect(reason))
    end
end
ELIXIR
)
  else
    code=$(cat <<'ELIXIR'
case Process.whereis(SesameDvr.Retention.Scheduler) do
  nil ->
    IO.puts("not_running")

  pid when is_pid(pid) ->
    try do
      :sys.resume(pid, 5_000)
      IO.puts("resumed")
    catch
      :exit, reason ->
        IO.puts("failed\t" <> inspect(reason))
    end
end
ELIXIR
)
  fi

  if result="$(run_current_release_rpc "$code")"; then
    log "retention planner resume result: $result"
  else
    warn "retention planner resume failed"
    return 1
  fi

  RETENTION_PLANNER_SUSPENDED=0
  RETENTION_PLANNER_SUSPEND_MODE=""
  RETENTION_PLANNER_WAS_ENABLED=0
}

retention_planner_running_line() {
  local code
  code=$(cat <<'ELIXIR'
module = SesameDvr.Retention.Scheduler

case Process.whereis(module) do
  nil ->
    IO.puts("0\tnot_running\tfalse\t0")

  pid when is_pid(pid) ->
    try do
      state = :sys.get_state(pid, 5_000)
      running_pid = Map.get(state, :running_pid)
      running? = is_pid(running_pid) and Process.alive?(running_pid)
      enabled? = Map.get(state, :enabled, false) == true
      metrics = Map.get(state, :last_metrics, %{})
      status = Map.get(metrics, :status, "unknown")
      started = Map.get(state, :running_started_mono)

      running_ms =
        if running? and is_integer(started) do
          System.convert_time_unit(System.monotonic_time() - started, :native, :millisecond)
        else
          0
        end

      IO.puts("#{if running?, do: 1, else: 0}\t#{status}\t#{enabled?}\t#{running_ms}")
    catch
      :exit, reason ->
        IO.puts("1\terror\tunknown\t0\t" <> inspect(reason))
    end
end
ELIXIR
)

  run_current_release_rpc "$code"
}

wait_retention_planner_idle_before_drain() {
  [[ "$RETENTION_PLANNER_SUSPEND_MODE" == "sys_suspend" ]] && return 0

  local timeout poll deadline now last_log line running status enabled running_ms rest
  timeout="$1"
  poll="$2"
  now="$(date +%s)"
  if [[ "$timeout" -gt 0 ]]; then
    deadline=$((now + timeout))
  else
    deadline=0
  fi
  last_log=0

  while true; do
    if ! line="$(retention_planner_running_line)"; then
      return 1
    fi

    IFS=$'\t' read -r running status enabled running_ms rest <<<"$line"
    running="${running:-1}"
    status="${status:-unknown}"
    enabled="${enabled:-unknown}"
    running_ms="${running_ms:-0}"

    if [[ "$running" == "0" ]]; then
      log "retention planner idle before storage drain: status=$status enabled=$enabled"
      return 0
    fi

    now="$(date +%s)"
    if [[ "$deadline" -gt 0 && "$now" -ge "$deadline" ]]; then
      warn "retention planner did not become idle before storage drain: status=$status enabled=$enabled running_ms=$running_ms"
      return 1
    fi

    if [[ $((now - last_log)) -ge 5 ]]; then
      log "waiting for retention planner task to finish before storage drain: status=$status enabled=$enabled running_ms=$running_ms"
      last_log="$now"
    fi

    sleep "$poll"
  done
}

retention_delete_queue_stats_line() {
  local code
  code=$(cat <<'ELIXIR'
delete_queue = SesameDvr.Retention.DeleteQueue

if Code.ensure_loaded?(delete_queue) and function_exported?(delete_queue, :stats, 1) do
  stats = apply(delete_queue, :stats, [5_000])

  value = fn key ->
    case Map.get(stats, key) do
      value when is_integer(value) -> value
      _other -> 0
    end
  end

  status =
    case Map.get(stats, :status) do
      value when is_binary(value) -> value
      value when is_atom(value) -> Atom.to_string(value)
      _other -> "ok"
    end

  planner_running =
    case Process.whereis(SesameDvr.Retention.Scheduler) do
      nil ->
        0

      pid when is_pid(pid) ->
        try do
          state = :sys.get_state(pid, 5_000)
          running_pid = Map.get(state, :running_pid)
          if is_pid(running_pid) and Process.alive?(running_pid), do: 1, else: 0
        catch
          :exit, _reason -> 1
        end
    end

  IO.puts(
    Enum.join(
      [
        value.(:pending),
        value.(:queuedDeletes),
        value.(:activeDeletes),
        value.(:activeDeleteTasks),
        value.(:activeDirDeletes),
        value.(:pendingVolumeCount),
        planner_running,
        status
      ],
      "\t"
    )
  )
else
  IO.puts("legacy_missing_delete_queue")
end
ELIXIR
)

  run_current_release_rpc "$code"
}

flush_storage_pipeline_once() {
  local timeout_ms code
  timeout_ms="$1"
  code=$(cat <<ELIXIR
timeout = $timeout_ms

call_stage = fn module, fun, args ->
  arity = length(args)

  cond do
    not Code.ensure_loaded?(module) ->
      :ok

    not function_exported?(module, fun, arity) ->
      :ok

    true ->
      try do
        case apply(module, fun, args) do
          :ok -> :ok
          {:ok, _value} -> :ok
          {:error, _reason} = error -> error
          other -> {:error, {module, fun, other}}
        end
      catch
        :exit, reason -> {:error, {module, fun, reason}}
      end
end
end

volume_materializer_stage =
  if Code.ensure_loaded?(SesameDvr.Storage.VolumeIndexMaterializer) and
       function_exported?(SesameDvr.Storage.VolumeIndexMaterializer, :drain_once, 1) do
    [{SesameDvr.Storage.VolumeIndexMaterializer, :drain_once, [timeout]}]
  else
    []
  end

actual_index_stage =
  if Code.ensure_loaded?(SesameDvr.Storage.ActualIndexState) and
       function_exported?(SesameDvr.Storage.ActualIndexState, :drain_materializers, 1) do
    [{SesameDvr.Storage.ActualIndexState, :drain_materializers, [timeout]}]
  else
    []
  end

preview_actual_stage =
  if Code.ensure_loaded?(SesameDvr.Storage.PreviewActualIndex) and
       function_exported?(SesameDvr.Storage.PreviewActualIndex, :flush, 1) do
    [{SesameDvr.Storage.PreviewActualIndex, :flush, [timeout]}]
  else
    []
  end

stages = [
  {SesameDvr.Retention.DeleteQueue, :flush, [timeout]}
] ++ actual_index_stage ++ preview_actual_stage ++ volume_materializer_stage

case Enum.find_value(stages, fn {module, fun, args} ->
       case call_stage.(module, fun, args) do
         :ok -> nil
         {:error, reason} -> {module, fun, reason}
       end
     end) do
  nil ->
    IO.puts("ok")

  {module, fun, reason} ->
    IO.puts("failed\t" <> inspect(module) <> "." <> Atom.to_string(fun) <> "\t" <> inspect(reason))
end
ELIXIR
)

  run_current_release_rpc "$code"
}

storage_pipeline_stats_line() {
  local code
  code=$(cat <<'ELIXIR'
safe_stats = fn module, fun, args ->
  arity = length(args)

  cond do
    not Code.ensure_loaded?(module) ->
      %{missing: true}

    not function_exported?(module, fun, arity) ->
      %{missing: true}

    true ->
      try do
        case apply(module, fun, args) do
          stats when is_map(stats) -> stats
          other -> %{error: other}
        end
      catch
        :exit, reason -> %{error: reason}
      end
  end
end

get = fn map, key ->
  cond do
    not is_map(map) ->
      nil

    is_atom(key) ->
      Map.get(map, key, Map.get(map, Atom.to_string(key)))

    is_binary(key) ->
      Map.get(map, key, Map.get(map, String.to_atom(key)))

    true ->
      Map.get(map, key, Map.get(map, to_string(key)))
  end
end

int = fn stats, key ->
  case get.(stats, key) do
    value when is_integer(value) -> value
    _other -> 0
  end
end

nested_int = fn stats, parent, key ->
  case get.(stats, parent) do
    %{} = nested -> int.(nested, key)
    _other -> 0
  end
end

error? = fn stats ->
  is_map(stats) and Map.has_key?(stats, :error)
end

runtime_active_names =
  cond do
    Code.ensure_loaded?(SesameDvr.Config.Store) and
        Code.ensure_loaded?(SesameDvr.Camera.Manager) and
        function_exported?(SesameDvr.Config.Store, :get, 0) and
        function_exported?(SesameDvr.Camera.Manager, :supervisor_running?, 1) ->
      config = SesameDvr.Config.Store.get()
      cameras = Map.get(config, :cameras, [])
      cameras = if is_list(cameras), do: cameras, else: []

      Enum.flat_map(cameras, fn camera ->
        name = Map.get(camera, :name)
        if is_binary(name) and SesameDvr.Camera.Manager.supervisor_running?(name), do: [name], else: []
      end)

    true ->
      []
  end

runtime_active = length(runtime_active_names)
runtime_active_sample = runtime_active_names |> Enum.take(5) |> Enum.join(",")

planner_running =
  case Process.whereis(SesameDvr.Retention.Scheduler) do
    nil ->
      0

    pid when is_pid(pid) ->
      try do
        state = :sys.get_state(pid, 5_000)
        running_pid = Map.get(state, :running_pid)
        if is_pid(running_pid) and Process.alive?(running_pid), do: 1, else: 0
      catch
        :exit, _reason -> 1
      end
  end

target = safe_stats.(SesameDvr.Ingest.ArchiveTargetBroker, :stats, [5_000])
commit = safe_stats.(SesameDvr.Ingest.ArchiveCommitQueue, :stats, [5_000])
delete_queue = safe_stats.(SesameDvr.Retention.DeleteQueue, :stats, [5_000])
volume = safe_stats.(SesameDvr.Storage.VolumeIndexMaterializer, :stats, [5_000])
actual_index = safe_stats.(SesameDvr.Storage.ActualIndexState, :stats, [])
preview_actual = safe_stats.(SesameDvr.Storage.PreviewActualIndex, :stats, [])
async_stop = safe_stats.(SesameDvr.Camera.AsyncStopper, :stats, [])

status =
  if Enum.any?([target, commit, delete_queue, volume, actual_index, preview_actual, async_stop], error?) do
    "error"
  else
    "ok"
  end

IO.puts(
  Enum.join(
    [
      runtime_active,
      int.(target, :mailboxPending),
      int.(commit, :pending),
      int.(delete_queue, :pending),
      int.(volume, :pending),
      nested_int.(actual_index, :hidxMaterializer, :pendingDirtyHours),
      nested_int.(actual_index, :cidxMaterializer, :pendingCameras),
      nested_int.(actual_index, :cidxMaterializer, :pendingHours),
      int.(preview_actual, :pendingJobs),
      planner_running,
      status,
      int.(async_stop, :pending),
      int.(async_stop, :active),
      int.(async_stop, :completed),
      int.(async_stop, :failures),
      int.(async_stop, :maxConcurrency),
      runtime_active_sample
    ],
    "\t"
  )
)
ELIXIR
)

  run_current_release_rpc "$code"
}

log_storage_pipeline_progress() {
  local prefix="${1:-storage pipeline progress}"
  local flush_status="${2:-n/a}"
  local stats_line runtime_active target_mailbox commit_pending delete_pending
  local volume_pending
  local actual_hidx_pending actual_cidx_pending actual_cidx_hours pidx_pending
  local planner_running status async_stop_pending async_stop_active
  local async_stop_completed async_stop_failures async_stop_max_concurrency runtime_active_sample

  if ! stats_line="$(storage_pipeline_stats_line)"; then
    warn "could not read storage pipeline stats for progress log: prefix=$prefix"
    return 1
  fi

  IFS=$'\t' read -r runtime_active target_mailbox commit_pending delete_pending volume_pending actual_hidx_pending actual_cidx_pending actual_cidx_hours pidx_pending planner_running status async_stop_pending async_stop_active async_stop_completed async_stop_failures async_stop_max_concurrency runtime_active_sample <<<"$stats_line"
  runtime_active="${runtime_active:-0}"
  target_mailbox="${target_mailbox:-0}"
  commit_pending="${commit_pending:-0}"
  delete_pending="${delete_pending:-0}"
  volume_pending="${volume_pending:-0}"
  actual_hidx_pending="${actual_hidx_pending:-0}"
  actual_cidx_pending="${actual_cidx_pending:-0}"
  actual_cidx_hours="${actual_cidx_hours:-0}"
  pidx_pending="${pidx_pending:-0}"
  planner_running="${planner_running:-0}"
  status="${status:-ok}"
  async_stop_pending="${async_stop_pending:-0}"
  async_stop_active="${async_stop_active:-0}"
  async_stop_completed="${async_stop_completed:-0}"
  async_stop_failures="${async_stop_failures:-0}"
  async_stop_max_concurrency="${async_stop_max_concurrency:-0}"
  runtime_active_sample="${runtime_active_sample:-none}"

  log "$prefix: runtime_active=$runtime_active runtime_active_sample=$runtime_active_sample target_mailbox=$target_mailbox commit_pending=$commit_pending delete_pending=$delete_pending volume_pending=$volume_pending actual_hidx_pending=$actual_hidx_pending actual_cidx_pending=$actual_cidx_pending actual_cidx_hours=$actual_cidx_hours pidx_pending=$pidx_pending planner_running=$planner_running async_stop_pending=$async_stop_pending async_stop_active=$async_stop_active async_stop_completed=$async_stop_completed async_stop_failures=$async_stop_failures async_stop_max_concurrency=$async_stop_max_concurrency status=$status flush_status=$flush_status"
}

drain_storage_pipeline_before_restart() {
  [[ "$PREFLIGHT_ONLY" != "1" ]] || return 0
  if ! truthy_setting "$UPDATE_PRE_STOP_DRAIN"; then
    log "pre-stop storage drain skipped"
    return 0
  fi

  if ! current_release_bin >/dev/null 2>&1; then
    warn "pre-stop storage drain skipped: current release command was not found"
    return 0
  fi

  local timeout poll flush_timeout deadline now last_log stats_line flush_timeout_ms flush_result flush_status
  local runtime_active target_mailbox commit_pending delete_pending
  local volume_pending
  local actual_hidx_pending actual_cidx_pending actual_cidx_hours pidx_pending
  local planner_running status async_stop_pending async_stop_active
  local async_stop_completed async_stop_failures async_stop_max_concurrency runtime_active_sample
  timeout="$(nonnegative_integer_or_default "$UPDATE_PRE_STOP_DRAIN_TIMEOUT_SECONDS" 3600)"
  poll="$(nonnegative_integer_or_default "$UPDATE_PRE_STOP_DRAIN_POLL_SECONDS" 2)"
  flush_timeout="$(nonnegative_integer_or_default "$UPDATE_PRE_STOP_DRAIN_FLUSH_TIMEOUT_SECONDS" 60)"
  if [[ "$poll" -lt 1 ]]; then
    poll=1
  fi
  if [[ "$flush_timeout" -lt 5 ]]; then
    flush_timeout=5
  fi
  flush_timeout_ms=$((flush_timeout * 1000))
  if [[ "$flush_timeout_ms" -lt 5000 ]]; then
    flush_timeout_ms=5000
  fi
  if [[ "$flush_timeout_ms" -gt 300000 ]]; then
    flush_timeout_ms=300000
  fi

  write_update_stage "draining" "Stopping stream writes and suspending planners before service restart"

  if ! suspend_runtime_reconciler; then
    if truthy_setting "$UPDATE_PRE_STOP_DRAIN_REQUIRED"; then
      die "could not suspend runtime reconciler before update restart"
    fi

    warn "pre-stop storage drain skipped: could not suspend runtime reconciler"
    return 0
  fi

  if ! suspend_failover_backup_trigger; then
    if truthy_setting "$UPDATE_PRE_STOP_DRAIN_REQUIRED"; then
      resume_runtime_reconciler || true
      die "could not suspend failover backup trigger before update restart"
    fi

    resume_runtime_reconciler || true
    warn "pre-stop storage drain skipped: could not suspend failover backup trigger"
    return 0
  fi

  if ! stop_stream_runtimes_before_restart; then
    if truthy_setting "$UPDATE_PRE_STOP_DRAIN_REQUIRED"; then
      resume_failover_backup_trigger || true
      resume_runtime_reconciler || true
      die "could not stop stream runtimes before update restart"
    fi

    resume_failover_backup_trigger || true
    warn "pre-stop storage drain skipped: could not stop stream runtimes"
    return 0
  fi

  if ! suspend_retention_planner; then
    if truthy_setting "$UPDATE_PRE_STOP_DRAIN_REQUIRED"; then
      resume_failover_backup_trigger || true
      resume_runtime_reconciler || true
      die "could not suspend retention planner before update restart"
    fi

    resume_failover_backup_trigger || true
    warn "pre-stop storage drain skipped: could not suspend retention planner"
    return 0
  fi

  if ! wait_retention_planner_idle_before_drain "$timeout" "$poll"; then
    if truthy_setting "$UPDATE_PRE_STOP_DRAIN_REQUIRED"; then
      resume_retention_planner || true
      resume_failover_backup_trigger || true
      resume_runtime_reconciler || true
      die "retention planner did not stop before update storage drain"
    fi

    resume_retention_planner || true
    resume_failover_backup_trigger || true
    resume_runtime_reconciler || true
    warn "pre-stop storage drain skipped: retention planner did not stop"
    return 0
  fi

  write_update_stage "draining" "Waiting for write/delete/materializer queues to drain"
  log "waiting for storage write/delete/materializer queues to drain before update restart"

  now="$(date +%s)"
  if [[ "$timeout" -gt 0 ]]; then
    deadline=$((now + timeout))
  else
    deadline=0
  fi
  last_log=0

  while true; do
    flush_status="ok"
    if ! flush_result="$(flush_storage_pipeline_once "$flush_timeout_ms")"; then
      resume_retention_planner || true
      resume_failover_backup_trigger || true
      resume_runtime_reconciler || true
      die "could not flush storage pipeline before update restart"
    fi

    if [[ "$flush_result" != "ok" ]]; then
      if [[ "$flush_result" == *$'\t:timeout' || "$flush_result" == *":timeout"* ]]; then
        flush_status="$flush_result"
      else
        resume_retention_planner || true
        resume_failover_backup_trigger || true
        resume_runtime_reconciler || true
        die "storage pipeline flush failed before update restart: $flush_result"
      fi
    fi

    if ! stats_line="$(storage_pipeline_stats_line)"; then
      resume_retention_planner || true
      resume_failover_backup_trigger || true
      resume_runtime_reconciler || true
      die "could not read storage pipeline stats before update restart"
    fi

    IFS=$'\t' read -r runtime_active target_mailbox commit_pending delete_pending volume_pending actual_hidx_pending actual_cidx_pending actual_cidx_hours pidx_pending planner_running status async_stop_pending async_stop_active async_stop_completed async_stop_failures async_stop_max_concurrency runtime_active_sample <<<"$stats_line"
    runtime_active="${runtime_active:-0}"
    target_mailbox="${target_mailbox:-0}"
    commit_pending="${commit_pending:-0}"
    delete_pending="${delete_pending:-0}"
    volume_pending="${volume_pending:-0}"
    actual_hidx_pending="${actual_hidx_pending:-0}"
    actual_cidx_pending="${actual_cidx_pending:-0}"
    actual_cidx_hours="${actual_cidx_hours:-0}"
    pidx_pending="${pidx_pending:-0}"
    planner_running="${planner_running:-0}"
    status="${status:-ok}"
    async_stop_pending="${async_stop_pending:-0}"
    async_stop_active="${async_stop_active:-0}"
    async_stop_completed="${async_stop_completed:-0}"
    async_stop_failures="${async_stop_failures:-0}"
    async_stop_max_concurrency="${async_stop_max_concurrency:-0}"
    runtime_active_sample="${runtime_active_sample:-none}"

    if [[ "$runtime_active" =~ ^[0-9]+$ && "$runtime_active" -eq 0 &&
          "$target_mailbox" =~ ^[0-9]+$ && "$target_mailbox" -eq 0 &&
          "$commit_pending" =~ ^[0-9]+$ && "$commit_pending" -eq 0 &&
          "$delete_pending" =~ ^[0-9]+$ && "$delete_pending" -eq 0 &&
          "$volume_pending" =~ ^[0-9]+$ && "$volume_pending" -eq 0 &&
          "$actual_hidx_pending" =~ ^[0-9]+$ && "$actual_hidx_pending" -eq 0 &&
          "$actual_cidx_pending" =~ ^[0-9]+$ && "$actual_cidx_pending" -eq 0 &&
          "$actual_cidx_hours" =~ ^[0-9]+$ && "$actual_cidx_hours" -eq 0 &&
          "$pidx_pending" =~ ^[0-9]+$ && "$pidx_pending" -eq 0 &&
          "$planner_running" == "0" &&
          "$status" == "ok" &&
          "$flush_status" == "ok" ]]; then
      log "stream writes stopped and storage write/delete/materializer queues drained before update restart"
      return 0
    fi

    now="$(date +%s)"
    if [[ "$deadline" -gt 0 && "$now" -ge "$deadline" ]]; then
      resume_retention_planner || true
      resume_failover_backup_trigger || true
      resume_runtime_reconciler || true
      die "storage pipeline did not drain before update restart: runtime_active=$runtime_active runtime_active_sample=$runtime_active_sample target_mailbox=$target_mailbox commit_pending=$commit_pending delete_pending=$delete_pending volume_pending=$volume_pending actual_hidx_pending=$actual_hidx_pending actual_cidx_pending=$actual_cidx_pending actual_cidx_hours=$actual_cidx_hours pidx_pending=$pidx_pending planner_running=$planner_running async_stop_pending=$async_stop_pending async_stop_active=$async_stop_active async_stop_completed=$async_stop_completed async_stop_failures=$async_stop_failures async_stop_max_concurrency=$async_stop_max_concurrency status=$status flush_status=$flush_status timeout_seconds=$timeout"
    fi

    if [[ $((now - last_log)) -ge 5 ]]; then
      log "storage pipeline draining before restart: runtime_active=$runtime_active runtime_active_sample=$runtime_active_sample target_mailbox=$target_mailbox commit_pending=$commit_pending delete_pending=$delete_pending volume_pending=$volume_pending actual_hidx_pending=$actual_hidx_pending actual_cidx_pending=$actual_cidx_pending actual_cidx_hours=$actual_cidx_hours pidx_pending=$pidx_pending planner_running=$planner_running async_stop_pending=$async_stop_pending async_stop_active=$async_stop_active async_stop_completed=$async_stop_completed async_stop_failures=$async_stop_failures async_stop_max_concurrency=$async_stop_max_concurrency status=$status flush_status=$flush_status"
      last_log="$now"
    fi

    sleep "$poll"
  done
}

drain_retention_delete_queue_before_restart() {
  drain_storage_pipeline_before_restart
}

selected_build_id() {
  if [[ -n "$SELECTED_BUILD_ID" ]]; then
    printf '%s\n' "$SELECTED_BUILD_ID"
    return 0
  fi

  python3 - "$ARTIFACT_DIR/artifact.json" <<'PY'
import json
import sys
from pathlib import Path
try:
    contract = json.loads(Path(sys.argv[1]).read_text())
except Exception:
    contract = {}
print(contract.get("buildId") or "")
PY
}

installed_build_id() {
  local contract="$STATE_DIR/installed-artifact-contract.json"
  [[ -f "$contract" ]] || return 0
  python3 - "$contract" <<'PY'
import json
import sys
from pathlib import Path
try:
    contract = json.loads(Path(sys.argv[1]).read_text())
except Exception:
    contract = {}
print(contract.get("buildId") or "")
PY
}

resolve_update_plan() {
  SELECTED_BUILD_ID="$(selected_build_id)"
  if [[ -z "$UPDATE_PLAN_PATH" ]]; then
    UPDATE_PLAN_PATH="$STATE_DIR/update/plan.json"
  fi

  local action
  action="$(
    python3 - \
      "$ARTIFACT_DIR/artifact.json" \
      "$STATE_DIR/installed-artifact-contract.json" \
      "$STATE_DIR/installed-artifact-manifest.json" \
      "$STATE_DIR/license-lease.json" \
      "$STATE_DIR/installed-anchor.json" \
      "$STATE_DIR/current-anchor.json" \
      "$STATE_DIR/anchors/current.json" \
      "$STATE_DIR/current_anchor.so" \
      "$STATE_DIR/license_anchor.so" \
      "$UPDATE_PLAN_PATH" \
      "$UPDATE_STATUS_PATH" \
      "$ARTIFACT_JSON_URL" \
      "$LICENSE_SERVER_URL" \
      "$FORCE" \
      "$PREFLIGHT_ONLY" \
      "$UPDATER_VERSION" <<'PY'
import hashlib
import json
import os
import re
import socket
import sys
from datetime import datetime, timezone
from pathlib import Path

(
    target_contract_path,
    current_contract_path,
    current_manifest_path,
    lease_path,
    installed_anchor_path,
    current_anchor_path,
    anchors_current_path,
    current_anchor_so_path,
    license_anchor_so_path,
    plan_path,
    status_path,
    artifact_json_url,
    license_server_url,
    force_raw,
    preflight_raw,
    updater_version,
) = sys.argv[1:17]


def read_json(path):
    candidate = Path(path)
    if not path or not candidate.exists():
        return None
    try:
        doc = json.loads(candidate.read_text())
        return doc if isinstance(doc, dict) else None
    except Exception:
        return None


def compact_dict(value):
    if not isinstance(value, dict):
        return {}
    return {key: item for key, item in value.items() if item not in (None, "", [], {})}


def source_summary(contract, manifest):
    source = contract.get("source") or {}
    return compact_dict(
        {
            "repo": source.get("repo") or manifest.get("sourceRepo"),
            "branch": source.get("branch") or manifest.get("sourceBranch"),
            "commit": source.get("commit") or manifest.get("sourceCommit"),
            "commitShort": source.get("commitShort"),
            "commitDate": source.get("commitDate") or manifest.get("sourceCommitDate"),
        }
    )


def runtime_anchor(contract, manifest):
    runtime = contract.get("runtime") or {}
    anchor = runtime.get("anchor")
    if not isinstance(anchor, dict):
        anchor = contract.get("anchor")
    if not isinstance(anchor, dict):
        anchor = manifest.get("anchor")
    return anchor if isinstance(anchor, dict) else {}


def contract_summary(contract, manifest=None):
    contract = contract or {}
    manifest = manifest or {}
    present = bool(contract or manifest)
    runtime = contract.get("runtime") or {}
    artifact_file = (contract.get("files") or {}).get("artifact") or {}
    return compact_dict(
        {
            "present": present,
            "buildId": contract.get("buildId") or manifest.get("buildId"),
            "channel": contract.get("channel") or manifest.get("channel"),
            "protected": contract.get("protected", manifest.get("protected")),
            "builtAt": contract.get("builtAt") or manifest.get("builtAt"),
            "source": source_summary(contract, manifest),
            "target": contract.get("target") or manifest.get("target"),
            "runtime": compact_dict(
                {
                    "requiredNifs": runtime.get("requiredNifs"),
                    "anchor": runtime_anchor(contract, manifest),
                    "nifAbi": manifest.get("nifAbi"),
                }
            ),
            "artifact": compact_dict(
                {
                    "path": artifact_file.get("path") or manifest.get("artifact"),
                    "format": artifact_file.get("format"),
                    "sha256": artifact_file.get("sha256") or manifest.get("artifactSha256"),
                    "bytes": artifact_file.get("bytes") or manifest.get("artifactBytes"),
                }
            ),
        }
    )


def parse_version(value):
    if not value:
        return None
    parts = [int(part) for part in re.findall(r"\d+", str(value))]
    return parts or None


def version_gte(actual, expected):
    actual_parts = parse_version(actual)
    expected_parts = parse_version(expected)
    if actual_parts is None or expected_parts is None:
        return None
    width = max(len(actual_parts), len(expected_parts))
    actual_parts += [0] * (width - len(actual_parts))
    expected_parts += [0] * (width - len(expected_parts))
    return actual_parts >= expected_parts


def version_lte(actual, expected):
    actual_parts = parse_version(actual)
    expected_parts = parse_version(expected)
    if actual_parts is None or expected_parts is None:
        return None
    width = max(len(actual_parts), len(expected_parts))
    actual_parts += [0] * (width - len(actual_parts))
    expected_parts += [0] * (width - len(expected_parts))
    return actual_parts <= expected_parts


def read_current_anchor(paths):
    for path in paths:
        doc = read_json(path)
        if doc:
            doc = dict(doc)
            doc["metadataPath"] = path
            return doc
    return None


def anchor_file_ready(anchor, paths):
    if not isinstance(anchor, dict):
        return False
    expected_sha = anchor_value(anchor, "sha256", "artifactSha256", "soSha256")
    for path in paths:
        if not path:
            continue
        candidate = Path(path)
        if not candidate.exists():
            continue
        if not expected_sha:
            return True
        try:
            actual_sha = hashlib.sha256(candidate.read_bytes()).hexdigest()
        except Exception:
            continue
        if actual_sha == expected_sha:
            return True
    return False


def anchor_value(anchor, *names):
    if not isinstance(anchor, dict):
        return None
    for name in names:
        value = anchor.get(name)
        if value not in (None, ""):
            return value
    return None


def anchor_plan(target_anchor, current_anchor, current_anchor_file_ready, target_build_id):
    target_anchor = target_anchor if isinstance(target_anchor, dict) else {}
    required = target_anchor.get("required") is True
    if not required:
        return {
            "required": False,
            "compatible": True,
            "action": "not_required",
            "reason": "target artifact does not require a per-instance anchor",
            "target": target_anchor,
            "current": current_anchor,
        }

    if not current_anchor:
        return {
            "required": True,
            "compatible": False,
            "action": "request_anchor",
            "reason": "target artifact requires an anchor and no current anchor metadata was found",
            "target": target_anchor,
            "current": None,
        }

    if not current_anchor_file_ready:
        current = dict(current_anchor)
        current["artifactReady"] = False
        return {
            "required": True,
            "compatible": False,
            "action": "request_anchor",
            "reason": "target artifact requires an anchor and current anchor binary is missing or has a checksum mismatch",
            "target": target_anchor,
            "current": current,
        }

    current_anchor = dict(current_anchor)
    current_anchor["artifactReady"] = True

    checks = []
    if target_build_id:
        current_build_id = anchor_value(current_anchor, "buildId", "anchorBuildId")
        checks.append(("buildId", current_build_id == target_build_id, current_build_id, target_build_id))

    required_id = target_anchor.get("requiredId")
    current_id = anchor_value(current_anchor, "anchorId", "id", "requiredId")
    if required_id:
        checks.append(("requiredId", current_id == required_id, current_id, required_id))

    required_abi = target_anchor.get("requiredAbi")
    current_abi = anchor_value(current_anchor, "abi", "anchorAbi", "abiVersion", "requiredAbi")
    if required_abi:
        checks.append(("requiredAbi", current_abi == required_abi, current_abi, required_abi))

    min_version = target_anchor.get("minVersion")
    current_version = anchor_value(current_anchor, "version", "anchorVersion")
    if min_version:
        checks.append(("minVersion", version_gte(current_version, min_version), current_version, min_version))

    max_version = target_anchor.get("maxVersion")
    if max_version:
        checks.append(("maxVersion", version_lte(current_version, max_version), current_version, max_version))

    failed = [check for check in checks if check[1] is not True]
    if failed:
        name, ok, actual, expected = failed[0]
        return {
            "required": True,
            "compatible": False,
            "action": "request_anchor",
            "reason": f"current anchor does not satisfy {name}: current={actual!r} expected={expected!r}",
            "target": target_anchor,
            "current": current_anchor,
            "checks": [
                {"name": name, "ok": ok, "current": actual, "expected": expected}
                for name, ok, actual, expected in checks
            ],
        }

    return {
        "required": True,
        "compatible": True,
        "action": "keep_current",
        "reason": "current anchor satisfies target constraints",
        "target": target_anchor,
        "current": current_anchor,
        "checks": [
            {"name": name, "ok": ok, "current": actual, "expected": expected}
            for name, ok, actual, expected in checks
        ],
    }


def anchor_update_class(anchor):
    target_anchor = anchor.get("target") if isinstance(anchor.get("target"), dict) else {}
    current_anchor = anchor.get("current") if isinstance(anchor.get("current"), dict) else None
    if not anchor.get("required"):
        return "customer-specific-full-build"
    if anchor.get("action") == "keep_current":
        return "keep-current-anchor"
    if current_anchor is None:
        return "initial-anchor"

    target_abi = anchor_value(target_anchor, "requiredAbi", "abi", "abiVersion")
    current_abi = anchor_value(current_anchor, "abi", "anchorAbi", "abiVersion", "requiredAbi")
    if target_abi not in (None, "") and current_abi not in (None, "") and str(target_abi) != str(current_abi):
        return "breaking-main-anchor-pair"

    current_version = anchor_value(current_anchor, "version", "anchorVersion")
    if target_anchor.get("minVersion") or target_anchor.get("maxVersion") or current_version:
        return "anchor-patch-same-abi"

    if target_abi not in (None, ""):
        return "backward-compatible-anchor-abi"

    return "anchor-refresh"


target_contract = read_json(target_contract_path) or {}
current_contract = read_json(current_contract_path) or {}
current_manifest = read_json(current_manifest_path) or {}
lease_doc = read_json(lease_path) or {}
current_anchor = read_current_anchor([installed_anchor_path, current_anchor_path, anchors_current_path])
current_anchor_file_ready = anchor_file_ready(
    current_anchor,
    [current_anchor_so_path, license_anchor_so_path],
)

current = contract_summary(current_contract, current_manifest)
target = contract_summary(target_contract, {})
target["artifactJsonUrl"] = artifact_json_url

target_anchor = ((target.get("runtime") or {}).get("anchor") or {})
anchor = anchor_plan(target_anchor, current_anchor, current_anchor_file_ready, target.get("buildId"))
anchor["updateClass"] = anchor_update_class(anchor)
package_mode = "common-artifact-plus-anchor" if anchor["required"] else "customer-specific-full-build"

current_build_id = current.get("buildId")
target_build_id = target.get("buildId")
same_build = bool(current_build_id and target_build_id and current_build_id == target_build_id)
force = force_raw == "1"
preflight = preflight_raw == "1"

if package_mode == "common-artifact-plus-anchor" and anchor.get("action") == "request_anchor":
    decision_action = "request_anchor_update"
    decision_reason = "target artifact requires a new per-instance anchor"
elif same_build and not force and not preflight:
    decision_action = "skip_same_build"
    decision_reason = "selected build is already installed"
elif preflight:
    decision_action = "preflight"
    decision_reason = "preflight-only mode"
elif package_mode == "common-artifact-plus-anchor":
    decision_action = "install_artifact_and_anchor"
    decision_reason = "target artifact and current anchor are compatible"
else:
    decision_action = "install_full_artifact"
    decision_reason = "target artifact can be installed by the static updater"

lease_payload = lease_doc.get("payload") if isinstance(lease_doc.get("payload"), dict) else lease_doc
lease_summary = compact_dict(
    {
        "present": bool(lease_doc),
        "leaseId": lease_payload.get("leaseId") if isinstance(lease_payload, dict) else None,
        "issuedAt": lease_payload.get("issuedAt") if isinstance(lease_payload, dict) else None,
        "validUntil": lease_payload.get("validUntil") if isinstance(lease_payload, dict) else None,
        "renewAfterSeconds": lease_payload.get("renewAfterSeconds") if isinstance(lease_payload, dict) else None,
        "refreshAfterSeconds": lease_payload.get("refreshAfterSeconds") if isinstance(lease_payload, dict) else None,
    }
)

plan = {
    "schema": "sesame-dvr-update-plan-v1",
    "generatedAt": datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
    "generatedBy": socket.gethostname(),
    "updater": {
        "script": "scripts/sesame-dvr-update.sh",
        "version": int(updater_version),
    },
    "packageMode": package_mode,
    "licenseServerUrl": license_server_url,
    "current": current,
    "target": target,
    "anchor": anchor,
    "lease": lease_summary,
    "decision": {
        "action": decision_action,
        "reason": decision_reason,
        "updateClass": anchor.get("updateClass"),
        "sameBuild": same_build,
        "force": force,
        "preflightOnly": preflight,
    },
}

if plan_path:
    path = Path(plan_path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(plan, ensure_ascii=False, indent=2) + "\n")
    os.replace(tmp, path)

if status_path:
    path = Path(status_path)
    try:
        status = json.loads(path.read_text())
        if not isinstance(status, dict):
            status = {}
    except Exception:
        status = {}
    status["plan"] = plan
    if target_build_id:
        status["buildId"] = target_build_id
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(status, ensure_ascii=False, indent=2) + "\n")
    os.replace(tmp, path)

print(decision_action)
PY
  )"

  UPDATE_ACTION="$action"
  log "resolved update plan: $action"
}

maybe_skip_same_build() {
  if [[ "$FORCE" == "1" || "$PREFLIGHT_ONLY" == "1" ]]; then
    return 0
  fi

  if [[ "$UPDATE_ACTION" != "skip_same_build" ]]; then
    return 0
  fi

  local selected installed
  selected="$(selected_build_id)"
  installed="$(installed_build_id)"

  if [[ -n "$selected" && -n "$installed" && "$selected" == "$installed" ]]; then
    log "selected build is already installed: $selected"
    log "use --force to reinstall the same build"
    write_update_stage "skipped" "Selected build is already installed: $selected" "0"
    exit 0
  fi
}

license_path() {
  printf '%s/license.json\n' "$STATE_DIR"
}

collect_fingerprint_for_anchor() {
  log "collecting host fingerprint for anchor request"
  "$DOWNLOADED_INSTALLER" \
    --artifact-dir "$ARTIFACT_DIR" \
    --fingerprint-only \
    --fingerprint-output "$WORK_DIR/fingerprint-snapshot.json" \
    --fingerprint-format json \
    --tmp-dir "$TMP_DIR" \
    "${INSTALLER_ARGS[@]}" > "$WORK_DIR/fingerprint-output.log"

  if extract_fingerprint_from_output "$WORK_DIR/fingerprint-snapshot.json" "$WORK_DIR/fingerprint-output.log" "$WORK_DIR/fingerprint.txt"; then
    return 0
  fi

  warn "fingerprint JSON output was invalid; retrying fingerprint collection in raw mode"
  "$DOWNLOADED_INSTALLER" \
    --artifact-dir "$ARTIFACT_DIR" \
    --fingerprint-only \
    --fingerprint-output "$WORK_DIR/fingerprint-raw-output.txt" \
    --fingerprint-format raw \
    --tmp-dir "$TMP_DIR" \
    "${INSTALLER_ARGS[@]}" > "$WORK_DIR/fingerprint-raw-stdout.log"

  extract_fingerprint_from_output "$WORK_DIR/fingerprint-raw-output.txt" "$WORK_DIR/fingerprint-raw-stdout.log" "$WORK_DIR/fingerprint.txt"
}

extract_fingerprint_from_output() {
  python3 - "$1" "$2" "$3" <<'PY'
import json
import re
import sys
from pathlib import Path

paths = [Path(sys.argv[1]), Path(sys.argv[2])]
out_path = Path(sys.argv[3])

def text_of(path):
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except Exception:
        return ""

def fingerprint_from_doc(doc):
    if not isinstance(doc, dict):
        return None
    candidates = [
        doc.get("fingerprint"),
        (doc.get("snapshot") or {}).get("fingerprint") if isinstance(doc.get("snapshot"), dict) else None,
    ]
    for value in candidates:
        if isinstance(value, str) and value.strip():
            return value.strip()
    return None

def fingerprint_from_text(text):
    stripped = text.strip()
    if not stripped:
        return None

    match = re.search(r'"fingerprint"\s*:\s*"([0-9a-fA-F]{64})"', stripped)
    if match:
        return match.group(1).lower()

    for candidate in [stripped, stripped[stripped.find("{"):stripped.rfind("}") + 1] if "{" in stripped and "}" in stripped else ""]:
        if not candidate:
            continue
        try:
            fingerprint = fingerprint_from_doc(json.loads(candidate))
        except Exception:
            fingerprint = None
        if fingerprint:
            return fingerprint

    match = re.search(r"(?m)^\\s*([0-9a-fA-F]{64})\\s*$", stripped)
    return match.group(1).lower() if match else None

samples = []
for path in paths:
    text = text_of(path)
    fingerprint = fingerprint_from_text(text)
    if fingerprint:
        out_path.write_text(fingerprint + "\n", encoding="utf-8")
        raise SystemExit(0)
    samples.append(f"{path}: {text[:300]!r}")

raise SystemExit("fingerprint-only output does not contain a fingerprint; " + "; ".join(samples))
PY
}

ensure_lease_for_target() {
  local renew_action
  renew_action="$(
    python3 - "$STATE_DIR/license-lease.json" "$ARTIFACT_DIR/artifact.json" <<'PY'
import sys
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path

path = Path(sys.argv[1])
contract_path = Path(sys.argv[2])
try:
    contract = json.loads(contract_path.read_text(encoding="utf-8"))
except Exception:
    contract = {}

target_channel = contract.get("channel") or "protected"

if not path.exists():
    print("renew")
    raise SystemExit(0)

try:
    doc = json.loads(path.read_text(encoding="utf-8"))
except Exception:
    print("renew")
    raise SystemExit(0)

payload = doc.get("payload") if isinstance(doc.get("payload"), dict) else doc
if not isinstance(payload, dict):
    print("renew")
    raise SystemExit(0)

if payload.get("buildChannel") != target_channel:
    print("renew")
    raise SystemExit(0)

valid_until = payload.get("validUntil") if isinstance(payload, dict) else None
try:
    expires = datetime.fromisoformat(str(valid_until).replace("Z", "+00:00"))
except Exception:
    print("renew")
    raise SystemExit(0)

now = datetime.now(timezone.utc).replace(microsecond=0)
if expires <= now + timedelta(hours=1):
    print("renew")
else:
    print("skip")
PY
  )"

  if [[ "$renew_action" == "skip" ]]; then
    log "current license lease matches target artifact and is fresh enough"
    return 0
  fi

  local license
  license="$(license_path)"
  [[ -f "$license" ]] || die "license file is missing: $license"
  if [[ ! -f "$WORK_DIR/fingerprint.txt" ]]; then
    collect_fingerprint_for_anchor
  fi

  FINGERPRINT="$(cat "$WORK_DIR/fingerprint.txt")" \
  ARTIFACT_JSON_URL="$ARTIFACT_JSON_URL" \
  python3 - "$license" "$ARTIFACT_DIR/artifact.json" "$LEASE_RENEW_REQUEST" <<'PY'
import json
import os
import sys
from pathlib import Path

license_doc = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
contract = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
request_path = Path(sys.argv[3])
payload = license_doc.get("payload") if isinstance(license_doc.get("payload"), dict) else license_doc

target = contract.get("target") if isinstance(contract.get("target"), dict) else {}
artifact = {
    "artifactJsonUrl": os.environ["ARTIFACT_JSON_URL"],
    "channel": contract.get("channel"),
    "updateChannel": contract.get("updateChannel"),
    "buildId": contract.get("buildId"),
    "release": contract.get("release"),
    "product": contract.get("product"),
    "protected": contract.get("protected"),
    "target": target,
}
artifact = {key: value for key, value in artifact.items() if value not in (None, "", {}, [])}

request = {
    "licenseId": payload.get("licenseId"),
    "fingerprint": os.environ["FINGERPRINT"],
    "buildChannel": contract.get("channel") or "protected",
    "buildId": contract.get("buildId"),
    "artifact": artifact,
}
request = {key: value for key, value in request.items() if value not in (None, "", {}, [])}
if not request.get("licenseId"):
    raise SystemExit("license.json does not contain licenseId")

request_path.write_text(json.dumps(request, ensure_ascii=False, sort_keys=True) + "\n", encoding="utf-8")
PY

  write_update_stage "resolving" "Renewing license lease for target artifact"
  log "renewing license lease for target artifact"
  local http_code
  http_code="$(
    curl -sS \
      -w '%{http_code}' \
      -o "$LEASE_RENEW_RESPONSE" \
      --connect-timeout 15 \
      --max-time 120 \
      --retry 1 \
      -H "Content-Type: application/json" \
      --data-binary @"$LEASE_RENEW_REQUEST" \
      "$LICENSE_SERVER_URL/v1/lease/renew" || true
  )"
  rm -f "$LEASE_RENEW_REQUEST"

  case "$http_code" in
    2??)
      ;;
    *)
      python3 - "$LEASE_RENEW_RESPONSE" "$http_code" <<'PY' >&2
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
http_code = sys.argv[2]
try:
    body = json.loads(path.read_text())
except Exception:
    body = {}

error = body.get("error") or "lease_renewal_failed"
message = body.get("message") or path.read_text(errors="replace").strip()[:500]
print(f"license lease renewal failed: http={http_code} error={error} message={message or ''}")
PY
      die "license lease renewal failed before anchor request"
      ;;
  esac

  python3 - "$LEASE_RENEW_RESPONSE" "$ARTIFACT_DIR/license-lease.json" "$ARTIFACT_DIR/license-renewal.json" "$LICENSE_SERVER_URL" "$LICENSE_SERVER_URLS" <<'PY'
import datetime as dt
import json
import re
import sys
from pathlib import Path

response = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
if response.get("ok") is not True:
    raise SystemExit(f"lease renewal failed: {response}")

lease_doc = response.get("lease") or response.get("licenseLease")
if not isinstance(lease_doc, dict):
    raise SystemExit("lease renewal response does not contain lease document")

Path(sys.argv[2]).write_text(json.dumps(lease_doc, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")

payload = lease_doc.get("payload") or {}
issued_at = response.get("serverTime") or payload.get("issuedAt")
interval = response.get("renewalIntervalSeconds")
urls = [url.rstrip("/") + "/v1/lease/renew" for url in re.split(r"[\s,;]+", sys.argv[5].strip()) if url.strip()]
if not urls:
    urls = [sys.argv[4].rstrip("/") + "/v1/lease/renew"]
state = {
    "schema": "sesame-dvr-license-renewal-state-v1",
    "status": "ok",
    "url": urls[0],
    "urls": urls,
    "lastAttemptAt": issued_at,
    "lastSuccessAt": issued_at,
    "leaseValidUntil": payload.get("validUntil"),
    "renewalIntervalSeconds": interval,
}

try:
    issued_dt = dt.datetime.fromisoformat(str(issued_at).replace("Z", "+00:00"))
    if isinstance(interval, int) and interval >= 60:
        state["nextAttemptAt"] = (
            issued_dt + dt.timedelta(seconds=interval)
        ).astimezone(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
except Exception:
    pass

Path(sys.argv[3]).write_text(json.dumps(state, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
print(f"lease_valid_until={payload.get('validUntil')}")
PY
}

request_anchor_if_needed() {
  local plan_path="$UPDATE_PLAN_PATH"
  if [[ -z "$plan_path" ]]; then
    plan_path="$STATE_DIR/update/plan.json"
  fi

  local action
  action="$(
    python3 - "$plan_path" "$ARTIFACT_DIR/artifact.json" <<'PY'
import json
import sys
from pathlib import Path

plan_path = Path(sys.argv[1])
contract_path = Path(sys.argv[2])

try:
    plan = json.loads(plan_path.read_text())
except Exception:
    plan = {}

try:
    contract = json.loads(contract_path.read_text())
except Exception:
    contract = {}

anchor = plan.get("anchor") if isinstance(plan.get("anchor"), dict) else {}
target_anchor = ((contract.get("runtime") or {}).get("anchor") or contract.get("anchor") or {})
required = anchor.get("required") is True or (
    isinstance(target_anchor, dict) and target_anchor.get("required") is True
)

if not required:
    print("skip")
elif anchor.get("action") in {"request_anchor", None, ""}:
    print("build")
else:
    print("skip")
PY
  )"

  if [[ "$action" == "skip" ]]; then
    return 0
  fi

  collect_fingerprint_for_anchor
  ensure_lease_for_target

  local license
  license="$(license_path)"
  [[ -f "$license" ]] || die "license file is missing: $license"

  FINGERPRINT="$(cat "$WORK_DIR/fingerprint.txt")" \
  ARTIFACT_JSON_URL="$ARTIFACT_JSON_URL" \
  python3 - "$license" "$ARTIFACT_DIR/artifact.json" "$ANCHOR_BUILD_REQUEST" <<'PY'
import json
import os
import sys
from pathlib import Path

license_doc = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
contract = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
request_path = Path(sys.argv[3])
payload = license_doc.get("payload") if isinstance(license_doc.get("payload"), dict) else license_doc

target = contract.get("target") if isinstance(contract.get("target"), dict) else {}
artifact = {
    "artifactJsonUrl": os.environ["ARTIFACT_JSON_URL"],
    "channel": contract.get("channel"),
    "updateChannel": contract.get("updateChannel"),
    "buildId": contract.get("buildId"),
    "release": contract.get("release"),
    "product": contract.get("product"),
    "protected": contract.get("protected"),
    "target": target,
}
artifact = {key: value for key, value in artifact.items() if value not in (None, "", {}, [])}

request = {
    "licenseId": payload.get("licenseId"),
    "fingerprint": os.environ["FINGERPRINT"],
    "buildChannel": contract.get("channel") or "protected",
    "buildId": contract.get("buildId"),
    "artifact": artifact,
}
request = {key: value for key, value in request.items() if value not in (None, "", {}, [])}
if not request.get("licenseId"):
    raise SystemExit("license.json does not contain licenseId")
if not request.get("buildId"):
    raise SystemExit("artifact contract does not contain buildId for anchor build")

request_path.write_text(json.dumps(request, ensure_ascii=False, sort_keys=True) + "\n", encoding="utf-8")
PY

  write_update_stage "downloading" "Requesting per-instance license anchor"
  log "requesting per-instance license anchor"
  local http_code
  http_code="$(
    curl -sS \
      -w '%{http_code}' \
      -o "$ANCHOR_BUILD_RESPONSE" \
      --connect-timeout 15 \
      --max-time 1800 \
      --retry 1 \
      -H "Content-Type: application/json" \
      --data-binary @"$ANCHOR_BUILD_REQUEST" \
      "$LICENSE_SERVER_URL/v1/anchor/build" || true
  )"
  rm -f "$ANCHOR_BUILD_REQUEST"

  case "$http_code" in
    2??)
      ;;
    *)
      python3 - "$ANCHOR_BUILD_RESPONSE" "$http_code" <<'PY' >&2
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
http_code = sys.argv[2]
try:
    body = json.loads(path.read_text())
except Exception:
    body = {}

error = body.get("error") or "anchor_build_failed"
message = body.get("message") or path.read_text(errors="replace").strip()[:500]
print(f"anchor build failed: http={http_code} error={error} message={message or ''}")
PY
      die "license anchor build failed"
      ;;
  esac

  local anchor_url
  anchor_url="$(
    python3 - "$ANCHOR_BUILD_RESPONSE" "$ARTIFACT_DIR/anchor.json" <<'PY'
import json
import sys
from pathlib import Path

response = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
if response.get("ok") is not True:
    raise SystemExit(f"anchor build failed: {response}")

anchor = response.get("anchor")
if not isinstance(anchor, dict):
    raise SystemExit("anchor build response does not contain anchor metadata")

download_url = anchor.get("downloadUrl")
if not isinstance(download_url, str) or not download_url.strip():
    raise SystemExit("anchor build response does not contain downloadUrl")

Path(sys.argv[2]).write_text(json.dumps(anchor, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
print(download_url)
PY
  )"

  download_file "$anchor_url" "$ARTIFACT_DIR/license_anchor.so"

  python3 - "$ARTIFACT_DIR/anchor.json" "$ARTIFACT_DIR/license_anchor.so" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

anchor = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
anchor_so = Path(sys.argv[2])
expected = anchor.get("sha256")
actual = hashlib.sha256(anchor_so.read_bytes()).hexdigest()
if expected and actual != expected:
    raise SystemExit(f"license_anchor.so sha256 mismatch expected={expected} actual={actual}")
print(f"anchor_id={anchor.get('anchorId')}")
PY
}

load_rollback_state_env() {
  [[ -f "$ROLLBACK_STATE_PATH" ]] || die "rollback state is missing: $ROLLBACK_STATE_PATH"

  INSTALL_DIR="$INSTALL_DIR" \
  FALLBACK_SERVICE="$SERVICE" \
  python3 - "$ROLLBACK_STATE_PATH" <<'PY'
import json
import os
import re
import shlex
import sys
from pathlib import Path

path = Path(sys.argv[1])
try:
    doc = json.loads(path.read_text(encoding="utf-8"))
except Exception as exc:
    raise SystemExit(f"invalid rollback state {path}: {exc}")

if not isinstance(doc, dict):
    raise SystemExit(f"invalid rollback state {path}: expected object")
if doc.get("available") is False:
    raise SystemExit("rollback target was already used or disabled")

install_dir = Path(os.environ["INSTALL_DIR"]).resolve()
releases_dir = (install_dir / "releases").resolve()
previous = doc.get("previous") if isinstance(doc.get("previous"), dict) else {}
release_id = previous.get("releaseId")
release_path_raw = previous.get("releasePath")
if not isinstance(release_path_raw, str) or not release_path_raw:
    raise SystemExit("rollback state does not contain previous.releasePath")

release_path = Path(release_path_raw).resolve()
if not release_path.is_dir():
    raise SystemExit(f"rollback release directory is missing: {release_path}")
try:
    release_path.relative_to(releases_dir)
except ValueError:
    raise SystemExit(f"rollback release is outside {releases_dir}: {release_path}")

if not isinstance(release_id, str) or not release_id:
    release_id = release_path.name
if release_id != release_path.name:
    raise SystemExit(
        f"rollback release id/path mismatch: {release_id!r} vs {release_path.name!r}"
    )
if not re.fullmatch(r"[A-Za-z0-9._:+-]+", release_id):
    raise SystemExit(f"unsafe rollback release id: {release_id!r}")

state_dir_raw = doc.get("stateDir") or str(path.parent / "rollback-state")
state_dir = Path(str(state_dir_raw)).resolve()
if not (state_dir / "state").is_dir():
    raise SystemExit(f"rollback state snapshot is missing: {state_dir / 'state'}")

services = doc.get("services")
if not isinstance(services, list) or not services:
    services = [os.environ.get("FALLBACK_SERVICE") or "sesame-dvr"]
safe_services = []
for service in services:
    if not isinstance(service, str) or not re.fullmatch(r"[A-Za-z0-9_.@-]+", service):
        raise SystemExit(f"unsafe rollback service name: {service!r}")
    safe_services.append(service)

print(f"ROLLBACK_TARGET_RELEASE_ID={shlex.quote(release_id)}")
print(f"ROLLBACK_TARGET_RELEASE_PATH={shlex.quote(str(release_path))}")
print(f"ROLLBACK_SAVED_STATE_DIR={shlex.quote(str(state_dir))}")
print("ROLLBACK_RESTART_SERVICES=(" + " ".join(shlex.quote(item) for item in safe_services) + ")")
PY
}

restore_rollback_state_file() {
  local name="$1"
  local target="$2"
  local source="$ROLLBACK_SAVED_STATE_DIR/state/$name"

  if [[ -e "$source" ]]; then
    install -d -m 0755 "$(dirname "$target")"
    rm -rf "$target"
    cp -a "$source" "$target"
  elif [[ -e "$source.missing" ]]; then
    rm -f "$target"
  fi
}

mark_rollback_state_used() {
  python3 - "$ROLLBACK_STATE_PATH" "$ROLLBACK_TARGET_RELEASE_ID" <<'PY'
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

path = Path(sys.argv[1])
target = sys.argv[2]
try:
    doc = json.loads(path.read_text(encoding="utf-8"))
except Exception:
    doc = {}
if not isinstance(doc, dict):
    doc = {}
doc["available"] = False
doc["usedAt"] = datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
doc["rolledBackTo"] = target
tmp = path.with_name(path.name + ".tmp")
tmp.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
os.replace(tmp, path)
PY
}

rollback_previous_release() {
  write_update_stage "rollback" "Rolling back to previous release"

  local rollback_env
  rollback_env="$(load_rollback_state_env)" || die "rollback state validation failed"
  eval "$rollback_env"

  log "rolling back Sesame DVR to $ROLLBACK_TARGET_RELEASE_ID"

  if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
    systemctl stop "${ROLLBACK_RESTART_SERVICES[@]}" >/dev/null 2>&1 || true
  fi

  if [[ -e "$INSTALL_DIR/current" && ! -L "$INSTALL_DIR/current" ]]; then
    rm -rf "$INSTALL_DIR/current"
  fi
  ln -sfn "releases/$ROLLBACK_TARGET_RELEASE_ID" "$INSTALL_DIR/current"
  rm -rf "$INSTALL_DIR/bin"
  ln -sfn "current/bin" "$INSTALL_DIR/bin"
  chown -h root:root "$INSTALL_DIR/current" "$INSTALL_DIR/bin" 2>/dev/null || true

  restore_rollback_state_file "installed-anchor.json" "$STATE_DIR/installed-anchor.json"
  restore_rollback_state_file "current-anchor.json" "$STATE_DIR/current-anchor.json"
  restore_rollback_state_file "current_anchor.so" "$STATE_DIR/current_anchor.so"
  restore_rollback_state_file "license_anchor.so" "$STATE_DIR/license_anchor.so"
  restore_rollback_state_file "anchors-current.json" "$STATE_DIR/anchors/current.json"
  restore_rollback_state_file "installed-artifact-manifest.json" "$STATE_DIR/installed-artifact-manifest.json"
  restore_rollback_state_file "installed-artifact-contract.json" "$STATE_DIR/installed-artifact-contract.json"

  if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
    systemctl daemon-reload || true
    systemctl restart "${ROLLBACK_RESTART_SERVICES[@]}"
  fi

  mark_rollback_state_used
  write_update_stage "success" "Rollback completed" "0"
  log "sesame-dvr rollback completed"
}

run_installer() {
  local action=(--repair)
  if [[ "$PREFLIGHT_ONLY" == "1" ]]; then
    action=(--preflight-only)
  fi

  local license
  license="$(license_path)"
  [[ -f "$license" ]] || die "license file is missing: $license"

  if [[ "$PREFLIGHT_ONLY" == "1" ]]; then
    write_update_stage "preflight" "Running protected artifact preflight"
  else
    write_update_stage "installing" "Running protected artifact installer"
  fi

  maybe_append_detected_publish_service_args

  log "running protected artifact ${action[0]}"
  local support_tool_args=()
  local installer_env=()
  if [[ -n "$SUPPORT_TOOLS_BASE_URL" ]]; then
    support_tool_args+=(--support-tools-base-url "$SUPPORT_TOOLS_BASE_URL")
  elif [[ "$INSTALLER_URL" == http://* || "$INSTALLER_URL" == https://* ]]; then
    support_tool_args+=(--support-tools-base-url "${INSTALLER_URL%/*}")
  fi

  if truthy "$UPDATE_SKIP_SMOKE"; then
    warn "installer smoke disabled for this explicit support/debug update"
    installer_env+=(SESAME_DVR_ALLOW_UNSAFE_INSTALLER_FLAGS=1)
    INSTALLER_ARGS+=(--skip-smoke)
  fi

  env "${installer_env[@]}" "$DOWNLOADED_INSTALLER" \
    "${action[@]}" \
    --artifact-dir "$ARTIFACT_DIR" \
    --license "$license" \
    --license-server-url "$LICENSE_SERVER_URL" \
    --license-server-urls "$LICENSE_SERVER_URLS" \
    "${support_tool_args[@]}" \
    "${INSTALLER_ARGS[@]}"
}

main() {
  check_root
  need_cmd python3
  need_cmd flock
  resolve_update_state_paths
  preserve_instance_publication_scope

  acquire_update_lock

  if [[ "$ROLLBACK_PREVIOUS" == "1" ]]; then
    rollback_previous_release
    return 0
  fi

  apply_update_request_file

  need_cmd curl
  need_cmd tar
  need_cmd gzip
  need_cmd sha256sum
  need_cmd file
  if [[ "$ARTIFACT_PACKAGE_FORMAT" == "tar.zst" ]]; then
    need_cmd zstd
  fi

  prepare_workspace
  write_update_stage "resolving" "Resolving matching artifact"
  resolve_artifact_json_url
  write_update_stage "downloading" "Downloading selected artifact metadata"
  download_artifact_contract
  resolve_update_plan
  maybe_skip_same_build
  write_update_stage "resolving" "Checking current license status"
  check_current_license
  write_update_stage "downloading" "Downloading updater installer"
  download_installer
  write_update_stage "downloading" "Downloading selected artifact"
  download_artifact_package
  maybe_skip_same_build
  if [[ "$PREFLIGHT_ONLY" != "1" ]]; then
    ensure_lease_for_target
  fi
  request_anchor_if_needed
  drain_storage_pipeline_before_restart
  run_installer
  write_update_stage "success" "Update completed" "0"

  log "sesame-dvr update completed"
}

main "$@"
