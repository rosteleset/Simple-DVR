#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
BOOTSTRAP_VERSION="1"

LICENSE_SERVER_URL="${SESAME_DVR_LICENSE_SERVER_URL:-https://isdn.sesameware.com/sesame-dvr-license}"
ARTIFACT_INDEX_URL="${SESAME_DVR_ARTIFACT_INDEX_URL:-https://isdn.sesameware.com/sesame-dvr-artifacts/trial/index.json}"
ARTIFACT_JSON_URL="${SESAME_DVR_ARTIFACT_JSON_URL:-}"
INSTALLER_URL="${SESAME_DVR_INSTALLER_URL:-https://isdn.sesameware.com/sesame-dvr-artifacts/install-protected-artifact.sh}"
LICENSE_KEY="${SESAME_DVR_TRIAL_KEY:-}"
LICENSE_KEY_FILE=""
SERVER_NAME=""
TMP_DIR="/var/dvr/tmp"
KEEP_WORK_DIR=0
INSTALL_SYSTEM_DEPS=auto
ALLOW_UNSUPPORTED_OS=0
INSTALLER_ARGS=()

TS="$(date -u +%Y%m%dT%H%M%SZ)"
WORK_DIR=""
ARTIFACT_DIR=""
DOWNLOADED_INSTALLER=""
ACTIVATION_REQUEST=""
ACTIVATION_RESPONSE=""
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
  $SCRIPT_NAME --license-key <trial-key> [options]
  $SCRIPT_NAME --license-key-file <path> [options]

Options:
  --license-key KEY             Trial/activation key.
  --license-key-file PATH       Read trial/activation key from file.
  --server-name NAME            Optional label stored in the issued license.
  --license-server-url URL      Default: $LICENSE_SERVER_URL
  --artifact-index-url URL      Default: $ARTIFACT_INDEX_URL
  --artifact-json-url URL       Override automatic OS/arch artifact selection.
  --installer-url URL           Default: $INSTALLER_URL
  --tmp-dir PATH                Default: /var/dvr/tmp.
  --install-system-deps         Install required Debian/Ubuntu packages with apt-get.
  --no-install-system-deps      Do not install system packages.
  --allow-unsupported-os        Continue host precheck on unsupported OS.
  --keep-work-dir               Keep downloaded files for debugging.

Pass-through installer options:
  --install-dir PATH
  --state-dir PATH
  --config-path PATH
  --env-file PATH
  --dvr-root PATH
  --user NAME
  --group NAME
  --service NAME
  --with-onvif-service
  --no-onvif-service
  --onvif-service NAME
  --write-units
  --no-write-units
  --port PORT
  --onvif-port PORT
  --management-token TOKEN
  --wait-seconds SECONDS
  --skip-start
  --skip-smoke
  --allow-ffmpeg-cli
  --keep-backup
  --repair
  --skip-checksum
  -h, --help                    Show this help.

Example:
  curl -fsSL https://isdn.sesameware.com/sesame-dvr-artifacts/bootstrap-trial-install.sh \\
    | sudo bash -s -- --license-key SDVR-TRIAL-...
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

append_installer_arg() {
  INSTALLER_ARGS+=("$1")
  if [[ "$#" -gt 1 ]]; then
    INSTALLER_ARGS+=("$2")
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --license-key)
      require_arg "$1" "${2:-}"
      LICENSE_KEY="$2"
      shift 2
      ;;
    --license-key-file)
      require_arg "$1" "${2:-}"
      LICENSE_KEY_FILE="$2"
      shift 2
      ;;
    --server-name)
      require_arg "$1" "${2:-}"
      SERVER_NAME="$2"
      shift 2
      ;;
    --license-server-url)
      require_arg "$1" "${2:-}"
      LICENSE_SERVER_URL="${2%/}"
      shift 2
      ;;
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
    --tmp-dir)
      require_arg "$1" "${2:-}"
      TMP_DIR="$2"
      shift 2
      ;;
    --install-system-deps)
      INSTALL_SYSTEM_DEPS=yes
      shift
      ;;
    --no-install-system-deps)
      INSTALL_SYSTEM_DEPS=no
      shift
      ;;
    --allow-unsupported-os)
      ALLOW_UNSUPPORTED_OS=1
      shift
      ;;
    --keep-work-dir)
      KEEP_WORK_DIR=1
      shift
      ;;
    --install-dir|--state-dir|--config-path|--env-file|--dvr-root|--user|--group|--service|--onvif-service|--port|--onvif-port|--management-token|--wait-seconds)
      require_arg "$1" "${2:-}"
      append_installer_arg "$1" "$2"
      shift 2
      ;;
    --with-onvif-service|--no-onvif-service|--write-units|--no-write-units|--skip-start|--skip-smoke|--allow-ffmpeg-cli|--keep-backup|--repair|--skip-checksum)
      append_installer_arg "$1"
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

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

finish() {
  local exit_status=$?
  rm -f "${ACTIVATION_REQUEST:-}"

  if [[ "$exit_status" -eq 0 ]]; then
    STATUS="success"
  fi

  if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
    if [[ "$STATUS" == "success" && "$KEEP_WORK_DIR" != "1" ]]; then
      rm -rf "$WORK_DIR"
    else
      warn "kept bootstrap work dir: $WORK_DIR"
    fi
  fi

  exit "$exit_status"
}
trap finish EXIT

check_root() {
  if [[ "$(id -u)" != "0" ]]; then
    die "must run as root"
  fi
}

load_license_key() {
  if [[ -n "$LICENSE_KEY_FILE" ]]; then
    [[ -f "$LICENSE_KEY_FILE" ]] || die "license key file does not exist: $LICENSE_KEY_FILE"
    LICENSE_KEY="$(tr -d '\r\n\t ' < "$LICENSE_KEY_FILE")"
  fi

  if [[ -z "$LICENSE_KEY" ]]; then
    usage >&2
    die "--license-key or --license-key-file is required"
  fi
}

check_target_host() {
  local arch os_id version_id
  arch="$(host_arch)"
  case "$arch" in
    amd64|arm64) ;;
    *) die "unsupported architecture $arch; no public trial artifact is available" ;;
  esac

  read_os_release

  if [[ "$ALLOW_UNSUPPORTED_OS" == "1" ]]; then
    return 0
  fi

  case "$os_id:$version_id" in
    ubuntu:22.04|ubuntu:24.04|debian:12|debian:13) ;;
    *)
      if [[ -n "$ARTIFACT_JSON_URL" ]]; then
        warn "unsupported OS ${os_id:-unknown} ${version_id:-unknown}; continuing with explicit artifact"
      else
        die "unsupported OS ${os_id:-unknown} ${version_id:-unknown}; no public trial artifact is available. Pass --artifact-json-url for a custom artifact or --allow-unsupported-os to override host precheck."
      fi
      ;;
  esac
}

host_arch() {
  case "$(uname -m)" in
    x86_64|amd64) printf '%s\n' "amd64" ;;
    aarch64|arm64) printf '%s\n' "arm64" ;;
    *) uname -m ;;
  esac
}

read_os_release() {
  os_id=""
  version_id=""
  if [[ -r /etc/os-release ]]; then
    # shellcheck source=/dev/null
    . /etc/os-release
    os_id="${ID:-}"
    version_id="${VERSION_ID:-}"
  fi
}

install_system_deps() {
  if [[ "$INSTALL_SYSTEM_DEPS" == "no" ]]; then
    return 0
  fi

  local missing=()
  local cmd
  for cmd in curl python3 tar gzip sha256sum file awk ps; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done

  if ! command -v ffmpeg >/dev/null 2>&1; then
    missing+=("ffmpeg")
  fi

  if [[ "${#missing[@]}" -eq 0 ]]; then
    return 0
  fi

  if ! command -v apt-get >/dev/null 2>&1; then
    if [[ "$INSTALL_SYSTEM_DEPS" == "yes" ]]; then
      die "apt-get is not available; cannot install missing dependencies: ${missing[*]}"
    fi
    warn "missing dependencies and apt-get unavailable: ${missing[*]}"
    return 0
  fi

  log "installing system dependencies with apt-get"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y --no-install-recommends \
    ca-certificates curl python3 tar gzip coreutils findutils file gawk procps \
    ffmpeg
}

install_bootstrap_deps() {
  local missing=()
  local cmd
  for cmd in curl python3; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done

  if [[ "${#missing[@]}" -eq 0 ]]; then
    return 0
  fi

  if ! command -v apt-get >/dev/null 2>&1; then
    die "missing bootstrap dependencies and apt-get unavailable: ${missing[*]}"
  fi

  log "installing bootstrap dependencies with apt-get"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y --no-install-recommends ca-certificates curl python3
}

prepare_workspace() {
  install -d -m 0755 "$TMP_DIR"
  WORK_DIR="$TMP_DIR/sesame-dvr-bootstrap-$TS"
  ARTIFACT_DIR="$WORK_DIR/artifact"
  DOWNLOADED_INSTALLER="$WORK_DIR/install-protected-artifact.sh"
  ACTIVATION_REQUEST="$WORK_DIR/activation-request.json"
  ACTIVATION_RESPONSE="$WORK_DIR/activation-response.json"

  install -d -m 0700 "$WORK_DIR"
  install -d -m 0755 "$ARTIFACT_DIR"
}

download_file() {
  local url="$1"
  local out="$2"
  log "downloading $url"
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 600 "$url" -o "$out"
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
  ARTIFACT_JSON_URL="$(
    python3 - "$index_path" "${os_id:-}" "${version_id:-}" "$arch" <<'PY'
import json
import sys
from pathlib import Path

index_path, os_id, version_id, arch = sys.argv[1:5]
index = json.loads(Path(index_path).read_text())
artifacts = index.get("artifacts") or []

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
        print(item["artifactJsonUrl"])
        break
else:
    available = ", ".join(
        f"{item.get('os')} {item.get('version')} {item.get('arch')}"
        for item in artifacts
    )
    raise SystemExit(
        f"no artifact in index for {os_id} {version_id} {arch}; available: {available}"
    )
PY
  )"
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

collect_fingerprint() {
  log "collecting host fingerprint from artifact release"
  "$DOWNLOADED_INSTALLER" \
    --artifact-dir "$ARTIFACT_DIR" \
    --fingerprint-only \
    --fingerprint-output "$WORK_DIR/fingerprint-snapshot.json" \
    --fingerprint-format json \
    --tmp-dir "$TMP_DIR" \
    "${INSTALLER_ARGS[@]}" > "$WORK_DIR/fingerprint-output.log"

  python3 - "$WORK_DIR/fingerprint-snapshot.json" "$WORK_DIR/fingerprint.txt" <<'PY'
import json
import sys
from pathlib import Path

doc = json.loads(Path(sys.argv[1]).read_text())
fingerprint = doc.get("fingerprint") or (doc.get("snapshot") or {}).get("fingerprint")
if not isinstance(fingerprint, str) or not fingerprint.strip():
    raise SystemExit("fingerprint-only output does not contain fingerprint")
Path(sys.argv[2]).write_text(fingerprint.strip() + "\n")
PY
  log "collected host fingerprint"
}

activate_license() {
  local fingerprint
  fingerprint="$(cat "$WORK_DIR/fingerprint.txt")"

  LICENSE_KEY="$LICENSE_KEY" \
  FINGERPRINT="$fingerprint" \
  SERVER_NAME="$SERVER_NAME" \
  BOOTSTRAP_VERSION="$BOOTSTRAP_VERSION" \
  ARTIFACT_JSON_URL="$ARTIFACT_JSON_URL" \
  ARTIFACT_DIR="$ARTIFACT_DIR" \
  python3 - "$ACTIVATION_REQUEST" <<'PY'
import json
import os
import platform
import socket
import sys
from pathlib import Path

server_name = os.environ.get("SERVER_NAME") or socket.gethostname()
contract_path = Path(os.environ["ARTIFACT_DIR"]) / "artifact.json"
try:
    contract = json.loads(contract_path.read_text(encoding="utf-8"))
except Exception:
    contract = {}

request = {
    "licenseKey": os.environ["LICENSE_KEY"],
    "fingerprint": os.environ["FINGERPRINT"],
    "fingerprintSnapshot": json.load(open(os.path.join(os.path.dirname(sys.argv[1]), "fingerprint-snapshot.json"), encoding="utf-8")),
    "serverName": server_name,
    "installer": {
        "name": "sesame-dvr-bootstrap-trial-install",
        "version": int(os.environ["BOOTSTRAP_VERSION"]),
        "os": platform.platform(),
        "machine": platform.machine(),
    },
    "artifact": {
        "artifactJsonUrl": os.environ["ARTIFACT_JSON_URL"],
    },
}

if contract.get("channel"):
    request["buildChannel"] = contract["channel"]
if contract.get("buildId"):
    request["buildId"] = contract["buildId"]

with open(sys.argv[1], "w", encoding="utf-8") as handle:
    json.dump(request, handle, ensure_ascii=False)
PY

  log "activating trial license"
  local http_code
  http_code="$(
    curl -sS \
      -w '%{http_code}' \
      -o "$ACTIVATION_RESPONSE" \
      --connect-timeout 15 \
      --max-time 120 \
      --retry 2 \
      -H "Content-Type: application/json" \
      --data-binary @"$ACTIVATION_REQUEST" \
      "$LICENSE_SERVER_URL/v1/trials/activate" || true
  )"
  rm -f "$ACTIVATION_REQUEST"

  case "$http_code" in
    2??)
      ;;
    *)
      python3 - "$ACTIVATION_RESPONSE" "$http_code" <<'PY' >&2
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
http_code = sys.argv[2]
try:
    body = json.loads(path.read_text())
except Exception:
    body = {}

error = body.get("error") or "activation_failed"
message = body.get("message")
if not message and path.exists():
    message = path.read_text(errors="replace").strip()[:500]
message = message or ""
print(f"license activation failed: http={http_code} error={error} message={message}")
PY
      die "license activation failed; check the trial key, activation limit, and license server URL"
      ;;
  esac

  python3 - "$ACTIVATION_RESPONSE" "$ARTIFACT_DIR/license.json" "$ARTIFACT_DIR/license-lease.json" "$ARTIFACT_DIR/license-renewal.json" "$LICENSE_SERVER_URL" <<'PY'
import datetime as dt
import json
import sys
from pathlib import Path

response = json.loads(Path(sys.argv[1]).read_text())
if response.get("ok") is not True:
    raise SystemExit(f"activation failed: {response}")

license_doc = response.get("license")
if not isinstance(license_doc, dict):
    raise SystemExit("activation response does not contain license document")

Path(sys.argv[2]).write_text(json.dumps(license_doc, ensure_ascii=False, indent=2, sort_keys=True) + "\n")

lease_doc = response.get("lease") or response.get("licenseLease")
if isinstance(lease_doc, dict):
    Path(sys.argv[3]).write_text(json.dumps(lease_doc, ensure_ascii=False, indent=2, sort_keys=True) + "\n")

    payload = lease_doc.get("payload") or {}
    issued_at = response.get("serverTime") or payload.get("issuedAt")
    interval = response.get("renewalIntervalSeconds")
    state = {
        "schema": "sesame-dvr-license-renewal-state-v1",
        "status": "ok",
        "url": sys.argv[5].rstrip("/") + "/v1/lease/renew",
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

    Path(sys.argv[4]).write_text(json.dumps(state, ensure_ascii=False, indent=2, sort_keys=True) + "\n")

print(f"license_id={response.get('licenseId')}")
print(f"expires_at={response.get('expiresAt')}")
print(f"existing={response.get('existing')}")
PY
}

run_installer() {
  log "installing SesameDVR protected artifact"
  "$DOWNLOADED_INSTALLER" \
    --artifact-dir "$ARTIFACT_DIR" \
    --tmp-dir "$TMP_DIR" \
    --license-server-url "$LICENSE_SERVER_URL" \
    "${INSTALLER_ARGS[@]}"
}

main() {
  check_root
  load_license_key
  check_target_host
  install_bootstrap_deps
  install_system_deps
  prepare_workspace
  resolve_artifact_json_url
  download_installer
  download_artifact_package
  collect_fingerprint
  activate_license
  run_installer

  log "trial install completed successfully"
}

main "$@"
