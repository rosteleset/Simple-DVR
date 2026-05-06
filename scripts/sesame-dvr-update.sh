#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
UPDATER_VERSION="1"

ARTIFACT_INDEX_URL="${SESAME_DVR_ARTIFACT_INDEX_URL:-https://isdn.sesameware.com/sesame-dvr-artifacts/trial/index.json}"
ARTIFACT_JSON_URL="${SESAME_DVR_ARTIFACT_JSON_URL:-}"
INSTALLER_URL="${SESAME_DVR_INSTALLER_URL:-https://isdn.sesameware.com/sesame-dvr-artifacts/install-protected-artifact.sh}"
LICENSE_SERVER_URL="${SESAME_DVR_LICENSE_SERVER_URL:-https://isdn.sesameware.com/sesame-dvr-license}"
UPDATE_STATUS_PATH="${SESAME_DVR_UPDATE_STATUS_PATH:-}"
UPDATE_LOG_PATH="${SESAME_DVR_UPDATE_LOG_PATH:-}"

INSTALL_DIR="/opt/sesame-dvr"
STATE_DIR="/var/lib/sesame-dvr"
TMP_DIR="/var/dvr/tmp"
SERVICE="sesame-dvr"
ALLOW_UNSUPPORTED_OS=0
PREFLIGHT_ONLY=0
FORCE=0
KEEP_WORK_DIR=0
SKIP_SMOKE=0
ALLOW_FFMPEG_CLI=0
WAIT_SECONDS="60"
INSTALLER_ARGS=()

WORK_DIR=""
ARTIFACT_DIR=""
DOWNLOADED_INSTALLER=""
SELECTED_BUILD_ID=""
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

Download the latest matching Sesame DVR artifact from the public trial index and
run the protected artifact installer in repair/update mode.

Options:
  --artifact-index-url URL      Default: $ARTIFACT_INDEX_URL
  --artifact-json-url URL       Override automatic OS/arch artifact selection.
  --installer-url URL           Default: $INSTALLER_URL
  --license-server-url URL      Default: $LICENSE_SERVER_URL
  --install-dir PATH            Default: $INSTALL_DIR
  --state-dir PATH              Default: $STATE_DIR
  --tmp-dir PATH                Default: $TMP_DIR
  --service NAME                Default: $SERVICE
  --wait-seconds SECONDS        Default: $WAIT_SECONDS
  --preflight-only              Verify the selected artifact without switching.
  --force                       Reinstall even if the selected build is already installed.
  --allow-unsupported-os        Continue host precheck on unsupported OS.
  --skip-smoke                  Pass through to install-protected-artifact.sh.
  --allow-ffmpeg-cli            Pass through to install-protected-artifact.sh.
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
    --installer-url)
      require_arg "$1" "${2:-}"
      INSTALLER_URL="$2"
      shift 2
      ;;
    --license-server-url)
      require_arg "$1" "${2:-}"
      LICENSE_SERVER_URL="${2%/}"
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
    --tmp-dir)
      require_arg "$1" "${2:-}"
      TMP_DIR="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --service)
      require_arg "$1" "${2:-}"
      SERVICE="$2"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --wait-seconds)
      require_arg "$1" "${2:-}"
      WAIT_SECONDS="$2"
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
    --allow-unsupported-os)
      ALLOW_UNSUPPORTED_OS=1
      shift
      ;;
    --skip-smoke)
      SKIP_SMOKE=1
      INSTALLER_ARGS+=("$1")
      shift
      ;;
    --allow-ffmpeg-cli)
      ALLOW_FFMPEG_CLI=1
      INSTALLER_ARGS+=("$1")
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

check_root() {
  if [[ "$(id -u)" != "0" ]]; then
    die "must run as root"
  fi
}

cleanup() {
  local status="$?"
  if [[ "$status" == "0" ]]; then
    STATUS="ok"
  else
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
    aarch64|arm64) printf '%s\n' "arm64" ;;
    *) die "unsupported architecture $arch; no public trial artifact is available" ;;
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
    ubuntu:22.04|ubuntu:24.04|debian:12|debian:13)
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
  install -d -m 0700 "$WORK_DIR"
  install -d -m 0755 "$ARTIFACT_DIR"
}

resolve_artifact_json_url() {
  if [[ -n "$ARTIFACT_JSON_URL" ]]; then
    log "using explicit artifact: $ARTIFACT_JSON_URL"
    return 0
  fi

  local index_path="$WORK_DIR/artifact-index.json"
  local arch os_id version_id
  arch="$(host_arch)"
  read_os_release

  download_file "$ARTIFACT_INDEX_URL" "$index_path"
  local selected
  selected="$(
    python3 - "$index_path" "${os_id:-}" "${version_id:-}" "$arch" <<'PY'
import json
import sys
from pathlib import Path

index_path, os_id, version_id, arch = sys.argv[1:5]
try:
    index = json.loads(Path(index_path).read_text())
except Exception as exc:
    raise SystemExit(f"artifact index is not valid JSON: {exc}")

artifacts = index.get("artifacts") or []
if not isinstance(artifacts, list) or not artifacts:
    raise SystemExit("artifact index does not contain any artifacts")

def norm_version(value):
    return str(value or "").strip()

def match(item):
    return (
        item.get("os") == os_id
        and norm_version(item.get("version")) == norm_version(version_id)
        and item.get("arch") == arch
        and item.get("artifactJsonUrl")
    )

for item in artifacts:
    if match(item):
        print(f"{item['artifactJsonUrl']}\t{item.get('buildId') or ''}")
        break
else:
    available_items = sorted(
        {
            f"{item.get('os') or '?'} {item.get('version') or '?'} {item.get('arch') or '?'}"
            for item in artifacts
            if isinstance(item, dict)
        }
    )
    available = ", ".join(available_items)
    raise SystemExit(
        f"no artifact in index for host os={os_id or 'unknown'} version={version_id or 'unknown'} arch={arch}; available: {available}"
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

download_artifact_package() {
  local list_file="$WORK_DIR/artifact-downloads.tsv"
  download_file "$ARTIFACT_JSON_URL" "$ARTIFACT_DIR/artifact.json"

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
PY

  local name url path
  while IFS=$'\t' read -r name url path; do
    [[ -n "$name" ]] || continue
    case "$name" in
      artifact|sha256)
        download_file "$url" "$ARTIFACT_DIR/$(basename "$path")"
        ;;
      manifest)
        if ! download_file "$url" "$ARTIFACT_DIR/$(basename "$path")"; then
          warn "optional manifest download failed"
        fi
        ;;
      *)
        die "unexpected artifact download entry: $name"
        ;;
    esac
  done < "$list_file"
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

maybe_skip_same_build() {
  if [[ "$FORCE" == "1" || "$PREFLIGHT_ONLY" == "1" ]]; then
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

  log "running protected artifact ${action[0]}"
  "$DOWNLOADED_INSTALLER" \
    "${action[@]}" \
    --artifact-dir "$ARTIFACT_DIR" \
    --license "$license" \
    --license-server-url "$LICENSE_SERVER_URL" \
    "${INSTALLER_ARGS[@]}"
}

main() {
  check_root
  need_cmd curl
  need_cmd python3
  need_cmd tar
  need_cmd gzip
  need_cmd sha256sum
  need_cmd file

  prepare_workspace
  write_update_stage "resolving" "Resolving matching artifact"
  resolve_artifact_json_url
  maybe_skip_same_build
  write_update_stage "downloading" "Downloading updater installer"
  download_installer
  write_update_stage "downloading" "Downloading selected artifact"
  download_artifact_package
  maybe_skip_same_build
  run_installer
  write_update_stage "success" "Update completed" "0"

  log "sesame-dvr update completed"
}

main "$@"
