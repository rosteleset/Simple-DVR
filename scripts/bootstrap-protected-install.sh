#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
BOOTSTRAP_VERSION="3"

LICENSE_SERVER_URL="${SESAME_DVR_LICENSE_SERVER_URL:-https://license.sesameware.com/sesame-dvr-license}"
LICENSE_SERVER_URLS="${SESAME_DVR_LICENSE_SERVER_URLS:-}"
if [[ -z "$LICENSE_SERVER_URLS" ]]; then
  if [[ -n "${SESAME_DVR_LICENSE_SERVER_URL:-}" ]]; then
    LICENSE_SERVER_URLS="$LICENSE_SERVER_URL"
  else
    LICENSE_SERVER_URLS="$LICENSE_SERVER_URL,https://license-2.sesameware.com/sesame-dvr-license"
  fi
fi
ARTIFACT_INDEX_URL="${SESAME_DVR_ARTIFACT_INDEX_URL:-https://license.sesameware.com/sesame-dvr-artifacts/protected/index.json}"
ARTIFACT_JSON_URL="${SESAME_DVR_ARTIFACT_JSON_URL:-}"
ARTIFACT_PACKAGE_FORMAT="${SESAME_DVR_ARTIFACT_PACKAGE_FORMAT:-}"
UPDATE_CHANNELS="${SESAME_DVR_UPDATE_CHANNELS:-release}"
INSTALLER_URL="${SESAME_DVR_INSTALLER_URL:-https://license.sesameware.com/sesame-dvr-artifacts/install-protected-artifact.sh}"
UPDATER_URL="${SESAME_DVR_UPDATER_URL:-https://license.sesameware.com/sesame-dvr-artifacts/sesame-dvr-update.sh}"
REPAIR_URL="${SESAME_DVR_REPAIR_URL:-https://license.sesameware.com/sesame-dvr-artifacts/sesame-dvr-repair.sh}"
LICENSE_HELPER_URL="${SESAME_DVR_LICENSE_HELPER_URL:-https://license.sesameware.com/sesame-dvr-artifacts/sesame-dvr-license.sh}"
SUPPORT_DIAGNOSTICS_URL="${SESAME_DVR_SUPPORT_DIAGNOSTICS_URL:-https://license.sesameware.com/sesame-dvr-artifacts/sesame-dvr-support-diagnostics.sh}"
STORAGE_HELPER_URL="${SESAME_DVR_STORAGE_HELPER_URL:-https://license.sesameware.com/sesame-dvr-artifacts/sesame-dvr-storage.sh}"
STORAGE_GARBAGE_CLEANER_URL="${SESAME_DVR_STORAGE_GARBAGE_CLEANER_URL:-https://license.sesameware.com/sesame-dvr-artifacts/sesame-dvr-clean-storage-garbage.sh}"
OFFLINE_INSTALLER_URL="${SESAME_DVR_OFFLINE_INSTALLER_URL:-https://license.sesameware.com/sesame-dvr-artifacts/sesame-dvr-offline-install.sh}"
EXPECTED_ARTIFACT_CHANNEL="${SESAME_DVR_ARTIFACT_CHANNEL:-}"
EXPECTED_LICENSE_ACTIVATION="${SESAME_DVR_LICENSE_ACTIVATION:-}"
BOOTSTRAP_POLICY_URL="${SESAME_DVR_BOOTSTRAP_POLICY_URL:-}"
LICENSE_KEY="${SESAME_DVR_LICENSE_KEY:-${SESAME_DVR_ACTIVATION_KEY:-${SESAME_DVR_TRIAL_KEY:-}}}"
LICENSE_KEY_FILE=""
SERVER_NAME=""
TMP_DIR="/var/dvr/tmp"
KEEP_WORK_DIR=0
INSTALL_SYSTEM_DEPS=auto
ALLOW_UNSUPPORTED_OS=0
INSTALL_UPDATER=1
INSTALL_SUPPORT_TOOLS=1
PUBLISH_SERVICE=0
PUBLISH_ACME=0
BOOTSTRAP_POLICY_REQUIRED=0
BOOTSTRAP_POLICY_DISABLED=0
INSTALL_LOCALE="${SESAME_DVR_INSTALL_LOCALE:-${SESAME_DVR_LOCALE:-}}"
INSTALLER_ARGS=()

ARTIFACT_INDEX_URL_EXPLICIT=0
EXPECTED_ARTIFACT_CHANNEL_EXPLICIT=0
EXPECTED_LICENSE_ACTIVATION_EXPLICIT=0
UPDATE_CHANNELS_EXPLICIT=0
[[ -n "${SESAME_DVR_ARTIFACT_INDEX_URL:-}" ]] && ARTIFACT_INDEX_URL_EXPLICIT=1
[[ -n "${SESAME_DVR_ARTIFACT_CHANNEL:-}" ]] && EXPECTED_ARTIFACT_CHANNEL_EXPLICIT=1
[[ -n "${SESAME_DVR_LICENSE_ACTIVATION:-}" ]] && EXPECTED_LICENSE_ACTIVATION_EXPLICIT=1
[[ -n "${SESAME_DVR_UPDATE_CHANNELS:-}" ]] && UPDATE_CHANNELS_EXPLICIT=1

TS="$(date -u +%Y%m%dT%H%M%SZ)"
WORK_DIR=""
ARTIFACT_DIR=""
DOWNLOADED_INSTALLER=""
ACTIVATION_REQUEST=""
ACTIVATION_RESPONSE=""
ANCHOR_BUILD_REQUEST=""
ANCHOR_BUILD_RESPONSE=""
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
  $SCRIPT_NAME --license-key <activation-key> [options]
  $SCRIPT_NAME --license-key-file <path> [options]

Options:
  --license-key KEY             Activation key.
  --license-key-file PATH       Read activation key from file.
  --require-bootstrap-policy    Fail if license server policy discovery fails.
  --no-bootstrap-policy         Skip license server policy discovery.
  --bootstrap-policy-url URL    Default: <license-server-url>/v1/bootstrap/policy
  --server-name NAME            Optional label stored in the issued license.
  --license-server-url URL      Primary server for activation/anchor. Default: $LICENSE_SERVER_URL
  --license-server-urls URLS    Runtime lease renewal servers. Default: $LICENSE_SERVER_URLS
  --artifact-index-url URL      Default: $ARTIFACT_INDEX_URL
  --artifact-json-url URL       Override automatic OS/arch artifact selection.
  --artifact-channel CHANNEL    Require artifact channel.
  --license-activation NAME     Require artifact license.activation.
  --artifact-package-format FMT Prefer package format from index: tar.gz or tar.zst.
  --installer-url URL           Default: $INSTALLER_URL
  --updater-url URL             Default: $UPDATER_URL
  --repair-url URL              Default: $REPAIR_URL
  --license-helper-url URL      Default: $LICENSE_HELPER_URL
  --support-diagnostics-url URL Default: $SUPPORT_DIAGNOSTICS_URL
  --storage-helper-url URL      Default: $STORAGE_HELPER_URL
  --storage-garbage-cleaner-url URL
                                Default: $STORAGE_GARBAGE_CLEANER_URL
  --offline-installer-url URL   Default: $OFFLINE_INSTALLER_URL
  --no-install-updater          Do not install update/repair helpers.
  --no-install-support-tools    Do not install /usr/local/sbin/sesame-dvr-license
                                sesame-dvr-support-diagnostics,
                                sesame-dvr-storage,
                                sesame-dvr-clean-storage-garbage, and
                                sesame-dvr-offline-install.
  --tmp-dir PATH                Default: /var/dvr/tmp.
  --locale LOCALE               Set initial web UI language in config.json.
                                Supported: ru, en, de, fr, es, it, pt, bg,
                                pl, zh, ja, ko, ar, hy.
  --install-profile NAME        Apply installer defaults: standard, rbt, video-server, onvif.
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
  --publish-service
  --publish-http-port PORT
  --publish-server-name NAME
  --publish-acme
  --acme-email EMAIL
  --acme-staging
  --wait-seconds SECONDS
  --skip-start
  --keep-backup
  --repair
  -h, --help                    Show this help.

Example:
  curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-protected-install.sh \\
    | sudo bash -s -- --license-key SDVR-CUSTOMER-... --require-bootstrap-policy

  curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-trial-install.sh \\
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

normalize_locale() {
  local value="$1"
  value="${value,,}"
  case "$value" in
    ru|en|de|fr|es|it|pt|bg|pl|zh|ja|ko|ar|hy)
      printf '%s\n' "$value"
      ;;
    *)
      die "unsupported locale: ${1:-<empty>}; supported: ru, en, de, fr, es, it, pt, bg, pl, zh, ja, ko, ar, hy"
      ;;
  esac
}

append_installer_arg() {
  INSTALLER_ARGS+=("$1")
  if [[ "$#" -gt 1 ]]; then
    INSTALLER_ARGS+=("$2")
  fi
}

apply_install_profile() {
  local profile="$1"
  case "$profile" in
    standard|protected|rbt|rosintek|video-server|video-server.freedom1.ru|onvif|onvif.mlzone.ru)
      TMP_DIR="/var/dvr/tmp"
      append_installer_arg "--install-profile" "$profile"
      ;;
    *)
      die "unsupported install profile: $profile"
      ;;
  esac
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
    --require-bootstrap-policy)
      BOOTSTRAP_POLICY_REQUIRED=1
      shift
      ;;
    --no-bootstrap-policy)
      BOOTSTRAP_POLICY_DISABLED=1
      shift
      ;;
    --bootstrap-policy-url)
      require_arg "$1" "${2:-}"
      BOOTSTRAP_POLICY_URL="$2"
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
    --artifact-index-url)
      require_arg "$1" "${2:-}"
      ARTIFACT_INDEX_URL="$2"
      ARTIFACT_INDEX_URL_EXPLICIT=1
      shift 2
      ;;
    --artifact-json-url)
      require_arg "$1" "${2:-}"
      ARTIFACT_JSON_URL="$2"
      shift 2
      ;;
    --artifact-channel)
      require_arg "$1" "${2:-}"
      EXPECTED_ARTIFACT_CHANNEL="$2"
      EXPECTED_ARTIFACT_CHANNEL_EXPLICIT=1
      shift 2
      ;;
    --license-activation)
      require_arg "$1" "${2:-}"
      EXPECTED_LICENSE_ACTIVATION="$2"
      EXPECTED_LICENSE_ACTIVATION_EXPLICIT=1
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
    --updater-url)
      require_arg "$1" "${2:-}"
      UPDATER_URL="$2"
      shift 2
      ;;
    --repair-url)
      require_arg "$1" "${2:-}"
      REPAIR_URL="$2"
      shift 2
      ;;
    --license-helper-url)
      require_arg "$1" "${2:-}"
      LICENSE_HELPER_URL="$2"
      shift 2
      ;;
    --support-diagnostics-url)
      require_arg "$1" "${2:-}"
      SUPPORT_DIAGNOSTICS_URL="$2"
      shift 2
      ;;
    --storage-helper-url)
      require_arg "$1" "${2:-}"
      STORAGE_HELPER_URL="$2"
      shift 2
      ;;
    --storage-garbage-cleaner-url)
      require_arg "$1" "${2:-}"
      STORAGE_GARBAGE_CLEANER_URL="$2"
      shift 2
      ;;
    --offline-installer-url)
      require_arg "$1" "${2:-}"
      OFFLINE_INSTALLER_URL="$2"
      shift 2
      ;;
    --no-install-updater)
      INSTALL_UPDATER=0
      shift
      ;;
    --no-install-support-tools)
      INSTALL_SUPPORT_TOOLS=0
      shift
      ;;
    --tmp-dir)
      require_arg "$1" "${2:-}"
      TMP_DIR="$2"
      shift 2
      ;;
    --locale|--language)
      require_arg "$1" "${2:-}"
      INSTALL_LOCALE="$(normalize_locale "$2")"
      append_installer_arg "--locale" "$INSTALL_LOCALE"
      shift 2
      ;;
    --install-profile|--profile)
      require_arg "$1" "${2:-}"
      apply_install_profile "$2"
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
    --install-dir|--state-dir|--config-path|--env-file|--dvr-root|--user|--group|--service|--onvif-service|--port|--onvif-port|--management-token|--publish-http-port|--publish-server-name|--acme-email|--wait-seconds)
      require_arg "$1" "${2:-}"
      append_installer_arg "$1" "$2"
      shift 2
      ;;
    --with-onvif-service|--no-onvif-service|--write-units|--no-write-units|--publish-service|--publish-acme|--acme-staging|--skip-start|--keep-backup|--repair)
      if [[ "$1" == "--publish-service" ]]; then
        PUBLISH_SERVICE=1
      fi
      if [[ "$1" == "--publish-acme" || "$1" == "--acme-staging" ]]; then
        PUBLISH_SERVICE=1
        PUBLISH_ACME=1
      fi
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

if [[ -n "$INSTALL_LOCALE" ]]; then
  INSTALL_LOCALE="$(normalize_locale "$INSTALL_LOCALE")"
fi

normalize_activation_defaults() {
  EXPECTED_ARTIFACT_CHANNEL="${EXPECTED_ARTIFACT_CHANNEL:-protected}"
  EXPECTED_LICENSE_ACTIVATION="${EXPECTED_LICENSE_ACTIVATION:-license-server}"
}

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
    amd64) ;;
    *) die "unsupported architecture $arch; no public artifact is available" ;;
  esac

  read_os_release

  if [[ "$ALLOW_UNSUPPORTED_OS" == "1" ]]; then
    return 0
  fi

  case "$os_id:$version_id" in
    ubuntu:22.04|ubuntu:24.04|ubuntu:26.04|debian:12|debian:13) ;;
    *)
      if [[ -n "$ARTIFACT_JSON_URL" ]]; then
        warn "unsupported OS ${os_id:-unknown} ${version_id:-unknown}; continuing with explicit artifact"
      else
        die "unsupported OS ${os_id:-unknown} ${version_id:-unknown}; no public artifact is available. Pass --artifact-json-url for a custom artifact or --allow-unsupported-os to override host precheck."
      fi
      ;;
  esac
}

host_arch() {
  case "$(uname -m)" in
    x86_64|amd64) printf '%s\n' "amd64" ;;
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

  if [[ "$ARTIFACT_PACKAGE_FORMAT" == "tar.zst" ]] && ! command -v zstd >/dev/null 2>&1; then
    missing+=("zstd")
  fi

  if ! command -v ffmpeg >/dev/null 2>&1; then
    missing+=("ffmpeg")
  fi
  if [[ "$PUBLISH_SERVICE" == "1" ]] && ! command -v nginx >/dev/null 2>&1; then
    missing+=("nginx")
  fi
  if [[ "$PUBLISH_ACME" == "1" ]] && ! command -v certbot >/dev/null 2>&1; then
    missing+=("certbot")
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
  local packages=(
    ca-certificates curl python3 tar gzip coreutils findutils file gawk procps
    ffmpeg
  )
  if [[ "$PUBLISH_SERVICE" == "1" ]]; then
    packages+=(nginx)
  fi
  if [[ "$PUBLISH_ACME" == "1" ]]; then
    packages+=(certbot)
  fi
  if [[ "$ARTIFACT_PACKAGE_FORMAT" == "tar.zst" ]]; then
    packages+=(zstd)
  fi
  apt-get update
  apt-get install -y --no-install-recommends "${packages[@]}"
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
  ANCHOR_BUILD_REQUEST="$WORK_DIR/anchor-build-request.json"
  ANCHOR_BUILD_RESPONSE="$WORK_DIR/anchor-build-response.json"

  install -d -m 0700 "$WORK_DIR"
  install -d -m 0755 "$ARTIFACT_DIR"
}

discover_bootstrap_policy() {
  if [[ "$BOOTSTRAP_POLICY_DISABLED" == "1" ]]; then
    return 0
  fi
  if [[ "$BOOTSTRAP_POLICY_REQUIRED" != "1" && -z "$BOOTSTRAP_POLICY_URL" ]]; then
    return 0
  fi

  local policy_url="${BOOTSTRAP_POLICY_URL:-$LICENSE_SERVER_URL/v1/bootstrap/policy}"
  local policy_request="$WORK_DIR/bootstrap-policy-request.json"
  local policy_response="$WORK_DIR/bootstrap-policy-response.json"

  LICENSE_KEY="$LICENSE_KEY" \
  BOOTSTRAP_VERSION="$BOOTSTRAP_VERSION" \
  python3 - "$policy_request" <<'PY'
import json
import os
import platform
import socket
import sys
from pathlib import Path

request = {
    "licenseKey": os.environ["LICENSE_KEY"],
    "serverName": socket.gethostname(),
    "installer": {
        "name": "sesame-dvr-bootstrap-install",
        "version": int(os.environ["BOOTSTRAP_VERSION"]),
        "os": platform.platform(),
        "machine": platform.machine(),
    },
}
Path(sys.argv[1]).write_text(json.dumps(request, ensure_ascii=False), encoding="utf-8")
PY

  local http_code
  http_code="$(
    curl -sS \
      -w '%{http_code}' \
      -o "$policy_response" \
      --connect-timeout 10 \
      --max-time 60 \
      --retry 1 \
      -H "Content-Type: application/json" \
      --data-binary @"$policy_request" \
      "$policy_url" || true
  )"
  rm -f "$policy_request"

  case "$http_code" in
    2??)
      ;;
    *)
      if [[ "$BOOTSTRAP_POLICY_REQUIRED" == "1" ]]; then
        python3 - "$policy_response" "$http_code" <<'PY' >&2
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
http_code = sys.argv[2]
try:
    body = json.loads(path.read_text(encoding="utf-8"))
except Exception:
    body = {}
message = body.get("message") or path.read_text(errors="replace").strip()[:500] if path.exists() else ""
print(f"bootstrap policy discovery failed: http={http_code} error={body.get('error') or 'request_failed'} message={message or ''}")
PY
        die "bootstrap policy discovery failed"
      fi
      warn "bootstrap policy discovery failed; continuing with command/default artifact settings"
      return 0
      ;;
  esac

  local key value
  while IFS=$'\t' read -r key value; do
    [[ -n "$key" ]] || continue
    case "$key" in
      artifactIndexUrl)
        if [[ "$ARTIFACT_INDEX_URL_EXPLICIT" != "1" ]]; then
          ARTIFACT_INDEX_URL="$value"
        fi
        ;;
      artifactChannel)
        if [[ "$EXPECTED_ARTIFACT_CHANNEL_EXPLICIT" != "1" ]]; then
          EXPECTED_ARTIFACT_CHANNEL="$value"
        fi
        ;;
      artifactUpdateChannels)
        if [[ "$UPDATE_CHANNELS_EXPLICIT" != "1" ]]; then
          UPDATE_CHANNELS="$value"
        fi
        ;;
      licenseActivation)
        if [[ "$EXPECTED_LICENSE_ACTIVATION_EXPLICIT" != "1" ]]; then
          EXPECTED_LICENSE_ACTIVATION="$value"
        fi
        ;;
    esac
  done < <(
    python3 - "$policy_response" <<'PY'
import json
import sys
from pathlib import Path

response = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
if response.get("ok") is not True:
    raise SystemExit(f"bootstrap policy response is not ok: {response}")
for key in ["artifactIndexUrl", "artifactChannel", "licenseActivation"]:
    value = response.get(key)
    if isinstance(value, str) and value.strip():
        print(f"{key}\t{value.strip()}")
update_channels = response.get("artifactUpdateChannels")
if isinstance(update_channels, list):
    value = ",".join(str(item).strip() for item in update_channels if str(item).strip())
    if value:
        print(f"artifactUpdateChannels\t{value}")
elif isinstance(update_channels, str) and update_channels.strip():
    print(f"artifactUpdateChannels\t{update_channels.strip()}")
PY
  )

  log "loaded bootstrap policy channel=${EXPECTED_ARTIFACT_CHANNEL:-default}"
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
    python3 - "$index_path" "${os_id:-}" "${version_id:-}" "$arch" "$ARTIFACT_PACKAGE_FORMAT" "$UPDATE_CHANNELS" <<'PY'
import json
import sys
from pathlib import Path

index_path, os_id, version_id, arch, preferred_format, update_channels_arg = sys.argv[1:7]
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
    return [item.strip() for item in str(value or "").replace("\n", ",").replace("\t", ",").replace(" ", ",").split(",") if item.strip()]

allowed_update_channels = split_channels(update_channels_arg) or ["release"]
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

def match(item):
    return (
        item.get("os") == os_id
        and norm_version(item.get("version")) == norm_version(version_id)
        and item.get("arch") == arch
        and update_channel(item) in allowed_update_channels_set
        and package_url(item)
    )

matching = [item for item in artifacts if isinstance(item, dict) and match(item)]
matching.sort(key=update_channel_rank)
if matching:
    print(package_url(matching[0]))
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
    raise SystemExit(
        f"no artifact in index for host os={os_id or 'unknown'} version={version_id or 'unknown'} arch={arch}{package_hint}; allowedUpdateChannels={','.join(allowed_update_channels)}; available: {available}"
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

validate_artifact_contract() {
  local arch os_id version_id
  arch="$(host_arch)"
  read_os_release

  EXPECTED_ARTIFACT_CHANNEL="$EXPECTED_ARTIFACT_CHANNEL" \
  EXPECTED_LICENSE_ACTIVATION="$EXPECTED_LICENSE_ACTIVATION" \
  python3 - "$ARTIFACT_DIR/artifact.json" "$ARTIFACT_DIR" "$arch" "${os_id:-}" "${version_id:-}" "$ALLOW_UNSUPPORTED_OS" <<'PY'
import hashlib
import json
import os
import sys
from pathlib import Path

contract_path = Path(sys.argv[1])
artifact_dir = Path(sys.argv[2])
host_arch = sys.argv[3]
host_os = sys.argv[4]
host_version = sys.argv[5]
allow_unsupported_os = sys.argv[6] == "1"

def fail(message):
    raise SystemExit(f"artifact validation failed: {message}")

def safe_relative_path(value, label):
    if not isinstance(value, str) or not value.strip():
        fail(f"{label} is missing")
    candidate = Path(value)
    if candidate.is_absolute() or ".." in candidate.parts or str(candidate) in {"", "."}:
        fail(f"{label} is unsafe: {value}")
    return candidate

def normalize_arch(value):
    value = str(value or "").strip()
    return {
        "x86_64": "amd64",
        "amd64": "amd64",
    }.get(value, value)

def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

try:
    contract = json.loads(contract_path.read_text())
except Exception as exc:
    fail(f"artifact.json is not valid JSON: {exc}")

if contract.get("schema") != "sesame-dvr-artifact-v1":
    fail(f"unsupported artifact schema {contract.get('schema')!r}")
if contract.get("protected") is not True or contract.get("mode") != "protected":
    fail("artifact is not a protected build")

expected_channel = os.environ.get("EXPECTED_ARTIFACT_CHANNEL") or ""
if expected_channel and contract.get("channel") != expected_channel:
    fail(f"artifact channel is {contract.get('channel')!r}, expected {expected_channel!r}")

license_meta = contract.get("license") or {}
activation = license_meta.get("activation")
expected_activation = os.environ.get("EXPECTED_LICENSE_ACTIVATION") or ""
if expected_activation and activation and activation != expected_activation:
    fail(f"artifact license activation is {activation!r}, expected {expected_activation!r}")

target = contract.get("target") or {}
target_os = target.get("os")
if target_os and target_os != "linux":
    fail(f"artifact target os is {target_os!r}, expected 'linux'")

target_arch = normalize_arch(target.get("arch"))
if target_arch and target_arch != normalize_arch(host_arch):
    fail(f"artifact target arch is {target_arch}, host arch is {host_arch}")

builder = contract.get("builder") or {}
profile = builder.get("profile")
profile_targets = {
    "ubuntu22": ("ubuntu", "22.04"),
    "ubuntu24": ("ubuntu", "24.04"),
    "ubuntu26": ("ubuntu", "26.04"),
    "debian12": ("debian", "12"),
    "debian13": ("debian", "13"),
}
if isinstance(profile, str):
    parts = profile.split("-")
    if len(parts) >= 2:
        expected = profile_targets.get(parts[0])
        profile_arch = normalize_arch(parts[-1])
        if profile_arch and profile_arch != normalize_arch(host_arch):
            fail(f"artifact profile {profile!r} targets arch {profile_arch}, host arch is {host_arch}")
        if expected and not allow_unsupported_os:
            expected_os, expected_version = expected
            if (host_os, host_version) != (expected_os, expected_version):
                fail(
                    f"artifact profile {profile!r} targets {expected_os} {expected_version}, "
                    f"host is {host_os or 'unknown'} {host_version or 'unknown'}"
                )

files = contract.get("files") or {}
artifact_entry = files.get("artifact") or {}
artifact_rel = safe_relative_path(artifact_entry.get("path"), "files.artifact.path")
artifact_path = artifact_dir / artifact_rel
if not artifact_path.is_file():
    fail(f"artifact tarball is missing: {artifact_rel.as_posix()}")

declared_bytes = artifact_entry.get("bytes")
if isinstance(declared_bytes, int) and declared_bytes >= 0:
    actual_bytes = artifact_path.stat().st_size
    if actual_bytes != declared_bytes:
        fail(f"artifact size mismatch for {artifact_rel.as_posix()}: expected {declared_bytes}, got {actual_bytes}")

declared_sha = artifact_entry.get("sha256")
if isinstance(declared_sha, str) and declared_sha:
    actual_sha = sha256_file(artifact_path)
    if actual_sha != declared_sha:
        fail(f"artifact sha256 mismatch for {artifact_rel.as_posix()}: expected {declared_sha}, got {actual_sha}")

sha_entry = files.get("sha256") or {}
sha_rel_value = sha_entry.get("path")
if sha_rel_value:
    sha_rel = safe_relative_path(sha_rel_value, "files.sha256.path")
    sha_path = artifact_dir / sha_rel
    if not sha_path.is_file():
        fail(f"sha256 file is missing: {sha_rel.as_posix()}")
    sha_lines = sha_path.read_text(errors="replace").splitlines()
    first_line = sha_lines[0].strip() if sha_lines else ""
    if declared_sha and declared_sha not in first_line:
        fail("sha256.txt does not contain artifact.json declared sha256")

required_nifs = ((contract.get("runtime") or {}).get("requiredNifs") or [])
expected_nif_target = f"linux-{normalize_arch(host_arch)}"
for nif in required_nifs:
    if not isinstance(nif, dict):
        continue
    target_value = nif.get("target")
    if target_value and target_value != expected_nif_target:
        fail(f"required NIF {nif.get('name') or '?'} targets {target_value}, expected {expected_nif_target}")

print(
    f"artifact_contract=ok channel={contract.get('channel')} "
    f"profile={profile or ''} arch={target_arch or host_arch}",
    file=sys.stderr,
)
PY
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

  local activation_endpoint
  activation_endpoint="$LICENSE_SERVER_URL/v1/activate"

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
        "name": "sesame-dvr-bootstrap-install",
        "version": int(os.environ["BOOTSTRAP_VERSION"]),
        "os": platform.platform(),
        "machine": platform.machine(),
    },
}

def short_string(value, max_len=240):
    if not isinstance(value, str):
        return None
    value = " ".join(value.strip().split())
    return value[:max_len] if value else None

def compact_dict(value, keys):
    if not isinstance(value, dict):
        return {}
    result = {}
    for key in keys:
        item = value.get(key)
        if isinstance(item, (str, int, bool)) or item is None:
            if isinstance(item, str):
                item = short_string(item)
            if item is not None:
                result[key] = item
    return result

source = contract.get("source") if isinstance(contract.get("source"), dict) else {}
target = contract.get("target") if isinstance(contract.get("target"), dict) else {}
builder = contract.get("builder") if isinstance(contract.get("builder"), dict) else {}
runtime = contract.get("runtime") if isinstance(contract.get("runtime"), dict) else {}

artifact = {
    "artifactJsonUrl": os.environ["ARTIFACT_JSON_URL"],
}
artifact.update(compact_dict(contract, [
    "schema",
    "contractVersion",
    "product",
    "release",
    "channel",
    "updateChannel",
    "buildId",
    "builtAt",
    "mode",
    "protected",
]))

source_snapshot = compact_dict(source, ["repo", "branch", "commit", "commitShort", "commitDate", "dirty"])
if source_snapshot:
    artifact["source"] = source_snapshot

target_snapshot = compact_dict(target, [
    "os",
    "arch",
    "distribution",
    "otp",
    "erts",
    "kernel",
    "stdlib",
    "includeErts",
])
if target_snapshot:
    artifact["target"] = target_snapshot

builder_snapshot = compact_dict(builder, ["profile", "image", "platform", "source"])
if builder_snapshot:
    artifact["builder"] = builder_snapshot

required_nifs = []
for nif in runtime.get("requiredNifs") or []:
    if not isinstance(nif, dict):
        continue
    item = compact_dict(nif, ["name", "target", "sha256"])
    if item:
        required_nifs.append(item)
if required_nifs:
    artifact["runtime"] = {"requiredNifs": required_nifs[:8]}

request["artifact"] = artifact

sesame_dvr = {
    "release": artifact.get("release"),
    "product": artifact.get("product"),
    "buildId": artifact.get("buildId"),
    "channel": artifact.get("channel"),
    "updateChannel": artifact.get("updateChannel"),
    "builtAt": artifact.get("builtAt"),
}
if source_snapshot.get("commit"):
    sesame_dvr["sourceCommit"] = source_snapshot["commit"]
if source_snapshot.get("commitShort"):
    sesame_dvr["sourceCommitShort"] = source_snapshot["commitShort"]
request["sesameDvr"] = {key: value for key, value in sesame_dvr.items() if value is not None}

if contract.get("channel"):
    request["buildChannel"] = contract["channel"]
if contract.get("buildId"):
    request["buildId"] = contract["buildId"]

with open(sys.argv[1], "w", encoding="utf-8") as handle:
    json.dump(request, handle, ensure_ascii=False)
PY

  log "activating license"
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
      "$activation_endpoint" || true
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
      die "license activation failed; check the activation key, activation limit, and license server URL"
      ;;
  esac

  python3 - "$ACTIVATION_RESPONSE" "$ARTIFACT_DIR/license.json" "$ARTIFACT_DIR/license-lease.json" "$ARTIFACT_DIR/license-renewal.json" "$LICENSE_SERVER_URL" "$LICENSE_SERVER_URLS" <<'PY'
import datetime as dt
import json
import re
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
    urls = [url.rstrip("/") + "/v1/lease/renew" for url in re.split(r"[\s,;]+", sys.argv[6].strip()) if url.strip()]
    if not urls:
        urls = [sys.argv[5].rstrip("/") + "/v1/lease/renew"]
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

    Path(sys.argv[4]).write_text(json.dumps(state, ensure_ascii=False, indent=2, sort_keys=True) + "\n")

print(f"license_id={response.get('licenseId')}")
print(f"expires_at={response.get('expiresAt')}")
print(f"existing={response.get('existing')}")
PY
}

request_anchor_if_needed() {
  local fingerprint
  fingerprint="$(cat "$WORK_DIR/fingerprint.txt")"

  local action
  action="$(
    FINGERPRINT="$fingerprint" \
    ARTIFACT_JSON_URL="$ARTIFACT_JSON_URL" \
    python3 - "$ACTIVATION_RESPONSE" "$ARTIFACT_DIR/artifact.json" "$ANCHOR_BUILD_REQUEST" <<'PY'
import json
import os
import sys
from pathlib import Path

activation = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
contract = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
request_path = Path(sys.argv[3])

response_anchor = activation.get("anchor") if isinstance(activation.get("anchor"), dict) else {}
target_anchor = ((contract.get("runtime") or {}).get("anchor") or contract.get("anchor") or {})
required = response_anchor.get("required") is True or (
    isinstance(target_anchor, dict) and target_anchor.get("required") is True
)

if not required:
    print("skip")
    raise SystemExit(0)

if response_anchor.get("status") != "metadata_ready":
    raise SystemExit(f"license response does not provide anchor metadata: {response_anchor}")

target = contract.get("target") if isinstance(contract.get("target"), dict) else {}
artifact = {
    "artifactJsonUrl": os.environ["ARTIFACT_JSON_URL"],
    "channel": contract.get("channel"),
    "buildId": contract.get("buildId"),
    "release": contract.get("release"),
    "product": contract.get("product"),
    "protected": contract.get("protected"),
    "target": target,
}
artifact = {key: value for key, value in artifact.items() if value not in (None, "", {}, [])}

request = {
    "licenseId": activation.get("licenseId"),
    "activationId": activation.get("activationId"),
    "fingerprint": os.environ["FINGERPRINT"],
    "buildChannel": contract.get("channel") or response_anchor.get("buildChannel") or "protected",
    "buildId": contract.get("buildId") or response_anchor.get("buildId"),
    "artifact": artifact,
}
request = {key: value for key, value in request.items() if value not in (None, "", {}, [])}
if not request.get("licenseId") and not request.get("activationId"):
    raise SystemExit("activation response does not contain licenseId or activationId")
if not request.get("buildId"):
    raise SystemExit("artifact contract does not contain buildId for anchor build")

request_path.write_text(json.dumps(request, ensure_ascii=False, sort_keys=True) + "\n", encoding="utf-8")
print("build")
PY
  )"

  if [[ "$action" == "skip" ]]; then
    return 0
  fi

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

run_installer() {
  log "installing SesameDVR protected artifact"
  SESAME_DVR_INSTALL_LOCALE="$INSTALL_LOCALE" "$DOWNLOADED_INSTALLER" \
    --artifact-dir "$ARTIFACT_DIR" \
    --tmp-dir "$TMP_DIR" \
    --license-server-url "$LICENSE_SERVER_URL" \
    --license-server-urls "$LICENSE_SERVER_URLS" \
    "${INSTALLER_ARGS[@]}"
}

install_updater() {
  if [[ "$INSTALL_UPDATER" != "1" ]]; then
    return 0
  fi

  local updater_path="$WORK_DIR/sesame-dvr-update.sh"
  if ! download_file "$UPDATER_URL" "$updater_path"; then
    warn "updater download failed; skipping /usr/local/sbin/sesame-dvr-update"
    return 0
  fi
  if ! install -m 0755 "$updater_path" /usr/local/sbin/sesame-dvr-update; then
    warn "updater install failed; skipping /usr/local/sbin/sesame-dvr-update"
    return 0
  fi
  log "installed /usr/local/sbin/sesame-dvr-update"

  local repair_path="$WORK_DIR/sesame-dvr-repair.sh"
  if ! download_file "$REPAIR_URL" "$repair_path"; then
    warn "repair helper download failed; skipping /usr/local/sbin/sesame-dvr-repair"
    return 0
  fi
  if ! install -m 0755 "$repair_path" /usr/local/sbin/sesame-dvr-repair; then
    warn "repair helper install failed; skipping /usr/local/sbin/sesame-dvr-repair"
    return 0
  fi
  log "installed /usr/local/sbin/sesame-dvr-repair"
}

install_support_tool() {
  local url="$1"
  local command_path="$2"
  local name="$3"
  local downloaded="$WORK_DIR/$name"

  if ! download_file "$url" "$downloaded"; then
    warn "$name download failed; skipping $command_path"
    return 0
  fi
  if ! install -m 0755 "$downloaded" "$command_path"; then
    warn "$name install failed; skipping $command_path"
    return 0
  fi
  log "installed $command_path"
}

install_support_tools() {
  if [[ "$INSTALL_SUPPORT_TOOLS" != "1" ]]; then
    return 0
  fi

  install_support_tool "$LICENSE_HELPER_URL" /usr/local/sbin/sesame-dvr-license "sesame-dvr-license.sh"
  install_support_tool \
    "$SUPPORT_DIAGNOSTICS_URL" \
    /usr/local/sbin/sesame-dvr-support-diagnostics \
    "sesame-dvr-support-diagnostics.sh"
  install_support_tool \
    "$STORAGE_HELPER_URL" \
    /usr/local/sbin/sesame-dvr-storage \
    "sesame-dvr-storage.sh"
  install_support_tool \
    "$STORAGE_GARBAGE_CLEANER_URL" \
    /usr/local/sbin/sesame-dvr-clean-storage-garbage \
    "sesame-dvr-clean-storage-garbage.sh"
  install_support_tool \
    "$OFFLINE_INSTALLER_URL" \
    /usr/local/sbin/sesame-dvr-offline-install \
    "sesame-dvr-offline-install.sh"
}

main() {
  check_root
  load_license_key
  install_bootstrap_deps
  prepare_workspace
  discover_bootstrap_policy
  normalize_activation_defaults
  check_target_host
  install_system_deps
  resolve_artifact_json_url
  download_installer
  download_artifact_package
  validate_artifact_contract
  collect_fingerprint
  activate_license
  request_anchor_if_needed
  run_installer
  install_updater
  install_support_tools

  log "install completed successfully"
}

main "$@"
