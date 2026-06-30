#!/usr/bin/env bash
set -euo pipefail

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin${PATH:+:$PATH}"

SCRIPT_NAME="$(basename "$0")"
INSTALLER_VERSION="1"

ARTIFACT_DIR=""
ARTIFACT_PATH=""
LICENSE_PATH=""
LICENSE_LEASE_PATH=""
LICENSE_RENEWAL_STATE_PATH=""
ANCHOR_METADATA_PATH=""
ANCHOR_SO_PATH=""
ARTIFACT_JSON_PATH=""
MANIFEST_PATH=""
SHA256_PATH=""
ARTIFACT_SIGNATURE_PATH=""
ARTIFACT_SIGNING_PUBLIC_KEY_PATH=""
REQUIRE_ARTIFACT_SIGNATURE=0
FINGERPRINT_ONLY=0
FINGERPRINT_OUTPUT=""
FINGERPRINT_FORMAT="json"
PREFLIGHT_ONLY=0
REPAIR_MODE=0
UNINSTALL_MODE=0
PURGE_STATE=0
PURGE_ARCHIVES=0

INSTALL_DIR="/opt/sesame-dvr"
STATE_DIR="/var/lib/sesame-dvr"
CONFIG_PATH=""
ENV_FILE=""
TMP_DIR="/var/dvr/tmp"
DVR_ROOT="/var/dvr"
INSTALL_LOCALE="${SESAME_DVR_INSTALL_LOCALE:-${SESAME_DVR_LOCALE:-}}"
SERVICE_USER="sesame-dvr"
SERVICE_GROUP="sesame-dvr"
SERVICE_USER_EXPLICIT=0
SERVICE_GROUP_EXPLICIT=0
PRIMARY_SERVICE="sesame-dvr"
ONVIF_SERVICE="sesame-dvr-onvif"
UPDATE_SERVICE=""
ROLLBACK_SERVICE=""
ONVIF_MODE="auto"
WRITE_UNITS="auto"
PORT="3000"
ONVIF_PORT="3001"
WAIT_SECONDS="180"
SMOKE_STREAMS_MAX_TIME="${SESAME_DVR_SMOKE_STREAMS_MAX_TIME:-30}"
SMOKE_MAX_FFMPEG_CLI_PROCESSES="${SESAME_DVR_SMOKE_MAX_FFMPEG_CLI_PROCESSES:-0}"
RELEASES_KEEP="${SESAME_DVR_RELEASES_KEEP:-5}"
MANAGEMENT_TOKEN=""
PUBLISH_SERVICE=0
PUBLISH_SERVICE_AUTO_DETECT=1
PUBLISH_HTTP_PORT="80"
PUBLISH_SERVER_NAME="_"
PUBLISH_SERVER_NAME_EXPLICIT=0
PUBLISH_NGINX_DEFAULT_SERVER=0
PUBLISH_ACME=0
ACME_EMAIL=""
ACME_STAGING=0
ACME_WEBROOT="/var/www/sesame-dvr-acme"
PUBLIC_MANAGEMENT_TOKEN=""
LICENSE_SERVER_URL=""
LICENSE_SERVER_URLS=""
UPDATER_PATH="/usr/local/sbin/sesame-dvr-update"
UPDATE_RUNNER_PATH="/usr/local/sbin/sesame-dvr-update-systemd-run"
ROLLBACK_STATE_PATH="${SESAME_DVR_ROLLBACK_STATE_PATH:-}"
SUPPORT_TOOLS_BASE_URL="${SESAME_DVR_SUPPORT_TOOLS_BASE_URL:-https://license.sesameware.com/sesame-dvr-artifacts}"
UPDATER_URL="${SESAME_DVR_UPDATER_URL:-}"
REPAIR_URL="${SESAME_DVR_REPAIR_URL:-}"
LICENSE_HELPER_URL="${SESAME_DVR_LICENSE_HELPER_URL:-}"
SUPPORT_DIAGNOSTICS_URL="${SESAME_DVR_SUPPORT_DIAGNOSTICS_URL:-}"
STORAGE_HELPER_URL="${SESAME_DVR_STORAGE_HELPER_URL:-}"
STORAGE_GARBAGE_CLEANER_URL="${SESAME_DVR_STORAGE_GARBAGE_CLEANER_URL:-}"
OFFLINE_INSTALLER_URL="${SESAME_DVR_OFFLINE_INSTALLER_URL:-}"
REPAIR_PATH="/usr/local/sbin/sesame-dvr-repair"
LICENSE_HELPER_PATH="/usr/local/sbin/sesame-dvr-license"
SUPPORT_DIAGNOSTICS_PATH="/usr/local/sbin/sesame-dvr-support-diagnostics"
STORAGE_HELPER_PATH="/usr/local/sbin/sesame-dvr-storage"
STORAGE_GARBAGE_CLEANER_PATH="/usr/local/sbin/sesame-dvr-clean-storage-garbage"
OFFLINE_INSTALLER_PATH="/usr/local/sbin/sesame-dvr-offline-install"
INSTALL_SUPPORT_TOOLS="${SESAME_DVR_INSTALL_SUPPORT_TOOLS:-1}"

SKIP_CHECKSUM=0
SKIP_SMOKE=0
SKIP_START=0
ALLOW_FFMPEG_CLI=0
KEEP_BACKUP=0
ROLLBACK_LICENSE_STATE=0

TS="$(date -u +%Y%m%dT%H%M%SZ)"
WORK_DIR=""
STAGE_DIR=""
BACKUP_DIR=""
NEW_INSTALL_DIR=""
OLD_INSTALL_DIR=""
WORK_ARTIFACT=""
WORK_LICENSE=""
WORK_LICENSE_LEASE=""
WORK_LICENSE_RENEWAL_STATE=""
WORK_ANCHOR_METADATA=""
WORK_ANCHOR_SO=""
WORK_ARTIFACT_JSON=""
WORK_MANIFEST=""
WORK_ARTIFACT_SIGNATURE=""
WORK_ARTIFACT_SIGNING_PUBLIC_KEY=""
INSTALLED_RELEASE_ID=""
INSTALLED_RELEASE_DIR=""
PREVIOUS_RELEASE_ID=""
PREVIOUS_RELEASE_DIR=""
INSTALLED_ANCHOR_ID=""
INSTALLED_ANCHOR_SO=""
INSTALLED_ANCHOR_METADATA=""
NEW_ANCHOR_SO=""
NEW_ANCHOR_METADATA=""
EXPECTED_BUILD_ID=""
EXPECTED_SOURCE_COMMIT=""
EXPECTED_NIF_SHA=""
EXPECTED_TARGET_ARCH=""
EXPECTED_ANCHOR_REQUIRED=0
EXPECTED_ANCHOR_ID=""
EXPECTED_ANCHOR_SHA=""
EXPECTED_ANCHOR_KEY_SHA=""
EXPECTED_ANCHOR_ABI=""
EXPECTED_ARTIFACT_SIGNATURE_REQUIRED=0
SMOKE_LOG=""
SMOKE_JOURNAL_SINCE=""
SWITCH_STARTED=0
MANIFEST_UPDATED=0
SERVICES=()

usage() {
  cat <<USAGE
Usage:
  $SCRIPT_NAME --artifact-dir <dir> [options]
  $SCRIPT_NAME --artifact <tar.gz> --license <license.json> [options]
  $SCRIPT_NAME --preflight-only --artifact-dir <dir> [options]
  $SCRIPT_NAME --fingerprint-only --artifact-dir <dir> [options]
  $SCRIPT_NAME --uninstall [options]

Options:
  --artifact-dir <dir>       Directory with artifact tar.gz, license.json, sha256.txt.
  --artifact <tar.gz>        Artifact tarball. sha256.txt/manifest.json are read from the same dir unless passed.
  --license <path>           License file. Required with --artifact if not next to tarball.
  --license-lease <path>     Optional signed online license lease file.
  --license-renewal-state <path>
                            Optional lease renewal state file.
  --anchor-metadata <path>   Optional per-instance anchor metadata JSON.
  --anchor-so <path>         Optional per-instance license_anchor.so.
  --artifact-json <path>     Artifact contract. Default: artifact.json next to artifact.
  --manifest <path>          Manifest file. Default: manifest.json next to artifact.
  --sha256 <path>            sha256.txt file. Default: sha256.txt next to artifact.
  --artifact-signature <path>
                            Optional detached signature for the artifact package.
                            Default: <artifact>.sig or artifact.sig next to artifact.
  --artifact-signing-public-key <path>
                            Public key PEM used to verify artifact signature.
                            Default: release-signing-public.pem next to artifact.
  --require-artifact-signature
                            Fail if artifact package signature/public key is missing.
  --skip-checksum            Support-only unsafe flag. Requires
                             SESAME_DVR_ALLOW_UNSAFE_INSTALLER_FLAGS=1.

  --fingerprint-only         Bootstrap mode: print host fingerprint from the artifact release and exit.
  --fingerprint-output PATH  Write fingerprint output to PATH.
  --fingerprint-format FMT   json or raw. Default: json.
  --preflight-only           Verify checksum, unpack, run license/NIF/version eval, and exit.
  --repair                   Reinstall/repair while preserving existing config/env/license state.
  --uninstall                Stop/disable services and remove install/update glue.
                             Preserves state, config, license, and archives by default.
  --purge-state              With --uninstall: remove <state-dir>.
  --purge-archives           With --uninstall: remove <dvr-root>/segments.

	  --install-dir <path>       Default: /opt/sesame-dvr.
	  --install-profile <name>   Apply path/service defaults: standard, rbt, video-server, onvif.
	  --state-dir <path>         Default: /var/lib/sesame-dvr.
  --config-path <path>       Default: <state-dir>/config.json.
  --env-file <path>          Default: <state-dir>/sesame-dvr.env.
  --tmp-dir <path>           Default: /var/dvr/tmp.
  --dvr-root <path>          Default: /var/dvr.
  --locale LOCALE            Set initial web UI language in config.json.
                             Supported: ru, en, de, fr, es, it, pt, bg,
                             pl, zh, ja, ko, ar, hy.
  --user <name>              Service user. Default: sesame-dvr.
  --group <name>             Service group. Default: sesame-dvr.

  --service <name>           Primary systemd service. Default: sesame-dvr.
  --with-onvif-service       Install/start the ONVIF service too.
  --no-onvif-service         Ignore ONVIF service.
  --onvif-service <name>     Default: sesame-dvr-onvif.
  --write-units              Create missing systemd units.
  --no-write-units           Do not create missing systemd units.
  --port <port>              Primary HTTP port. Default: 3000.
  --onvif-port <port>        Local ONVIF runtime port. Default: 3001.

  --management-token <token> Token for smoke API calls.
  --publish-service          Publish the service through nginx: /dvr/ is served
                             from disk and all other paths proxy to 127.0.0.1:<port>.
                             Also enables remote management with a generated or
                             supplied management token.
  --no-publish-service       Do not auto-detect or refresh an existing
                             installer-managed nginx publication.
  --publish-http-port <port> Public nginx HTTP port for --publish-service.
                             Default: 80.
  --publish-server-name NAME nginx server_name for --publish-service. Default: _.
  --publish-acme             Issue and configure a Let's Encrypt certificate
                             for --publish-server-name using certbot webroot.
                             Requires HTTP port 80.
  --acme-email EMAIL         Email passed to Let's Encrypt/certbot.
                             Required only when no existing certificate exists.
  --acme-staging             Use Let's Encrypt staging ACME endpoint.
  --license-server-url <url> Primary license server base URL.
  --license-server-urls <urls>
                            License server base URLs for online lease renewal.
  --updater-path <path>      Default: /usr/local/sbin/sesame-dvr-update.
  --support-tools-base-url URL
                            Base URL for updater/support helper refresh.
  --updater-url URL          Override support tool URL for sesame-dvr-update.
  --repair-url URL           Override support tool URL for sesame-dvr-repair.
  --license-helper-url URL   Override support tool URL for sesame-dvr-license.
  --support-diagnostics-url URL
                            Override support tool URL for diagnostics helper.
  --storage-helper-url URL  Override support tool URL for storage helper.
  --storage-garbage-cleaner-url URL
                            Override support tool URL for storage garbage cleanup helper.
  --offline-installer-url URL
                            Override support tool URL for offline installer.
  --no-install-support-tools Do not refresh /usr/local/sbin support tools.
  --wait-seconds <seconds>   Max wait for service/API readiness before smoke. Default: 180.
  --smoke-streams-max-time <seconds>
                            Max time for /api/streams smoke call. Default: 30.
                            Can also be set by SESAME_DVR_SMOKE_STREAMS_MAX_TIME.
  --smoke-max-ffmpeg-cli-processes <count>
                            Max allowed ffmpeg CLI ingest processes during smoke.
                            Default: 0. Can also be set by
                            SESAME_DVR_SMOKE_MAX_FFMPEG_CLI_PROCESSES.
  --keep-releases <count>   Keep this many newest release directories after a
                             successful install. Current and rollback releases
                             are always preserved. Default: 5. Set 0 to disable.
                             Can also be set by SESAME_DVR_RELEASES_KEEP.
  --skip-start               Install files but do not start services.
  --skip-smoke               Support-only unsafe flag. Requires
                             SESAME_DVR_ALLOW_UNSAFE_INSTALLER_FLAGS=1.
  --allow-ffmpeg-cli         Support-only unsafe flag. Requires
                             SESAME_DVR_ALLOW_UNSAFE_INSTALLER_FLAGS=1.
  --keep-backup              Keep current install backup after successful smoke.
  --rollback-license-state   On failed install, also restore previous license/lease files.
  -h, --help                 Show this help.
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
  [[ -n "${SESAME_DVR_UPDATE_STATUS_PATH:-}" ]] || return 0
  command -v python3 >/dev/null 2>&1 || return 0

  local now
  now="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

  if ! python3 - "${SESAME_DVR_UPDATE_STATUS_PATH:-}" "$stage" "$detail" "$now" "${SESAME_DVR_UPDATE_LOG_PATH:-}" <<'PY'
import json
import os
import sys
from pathlib import Path

path = Path(sys.argv[1])
stage = sys.argv[2]
detail = sys.argv[3]
now = sys.argv[4]
log_path = sys.argv[5]

try:
    current = json.loads(path.read_text())
    if not isinstance(current, dict):
        current = {}
except Exception:
    current = {}

doc = dict(current)
doc["status"] = stage
doc["updatedAt"] = now
doc["startedAt"] = current.get("startedAt") or now
doc["finishedAt"] = None
doc["exitCode"] = None
doc["pid"] = os.getpid()

if detail:
    doc["detail"] = detail
else:
    doc.pop("detail", None)
if log_path:
    doc["logPath"] = log_path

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

require_nonnegative_integer_setting() {
  local name="$1"
  local value="$2"
  if [[ -z "$value" || "$value" == *[!0-9]* ]]; then
    die "$name must be a non-negative integer, got: ${value:-<empty>}"
  fi
}

unsafe_installer_flags_allowed() {
  case "${SESAME_DVR_ALLOW_UNSAFE_INSTALLER_FLAGS:-0}" in
    1|true|TRUE|yes|YES|on|ON) return 0 ;;
    *) return 1 ;;
  esac
}

require_unsafe_installer_flag() {
  local flag="$1"
  if ! unsafe_installer_flags_allowed; then
    die "$flag is disabled for official protected installs; set SESAME_DVR_ALLOW_UNSAFE_INSTALLER_FLAGS=1 only for an explicit support/debug run"
  fi
}

apply_install_profile() {
  local profile="$1"
  case "$profile" in
    standard|protected|rbt|rosintek)
      INSTALL_DIR="/opt/sesame-dvr"
      STATE_DIR="/var/lib/sesame-dvr"
      TMP_DIR="/var/dvr/tmp"
      DVR_ROOT="/var/dvr"
      PRIMARY_SERVICE="sesame-dvr"
      ONVIF_SERVICE="sesame-dvr-onvif"
      ONVIF_MODE="auto"
      ;;
    video-server|video-server.freedom1.ru)
      INSTALL_DIR="/opt/sesame-dvr"
      STATE_DIR="/var/lib/sesame-dvr"
      TMP_DIR="/var/dvr/tmp"
      DVR_ROOT="/var/dvr"
      PRIMARY_SERVICE="sesame-dvr"
      ONVIF_SERVICE="sesame-dvr-onvif"
      ONVIF_MODE="no"
      ;;
    onvif|onvif.mlzone.ru)
      INSTALL_DIR="/opt/sesame-dvr"
      STATE_DIR="/var/lib/sesame-dvr"
      TMP_DIR="/var/dvr/tmp"
      DVR_ROOT="/var/dvr"
      PRIMARY_SERVICE="sesame-dvr"
      ONVIF_SERVICE="sesame-dvr-onvif"
      ONVIF_MODE="yes"
      ;;
    *)
      die "unsupported install profile: $profile"
      ;;
  esac
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      require_arg "$1" "${2:-}"
      ARTIFACT_DIR="$2"
      shift 2
      ;;
    --artifact)
      require_arg "$1" "${2:-}"
      ARTIFACT_PATH="$2"
      shift 2
      ;;
    --license)
      require_arg "$1" "${2:-}"
      LICENSE_PATH="$2"
      shift 2
      ;;
    --license-lease|--lease)
      require_arg "$1" "${2:-}"
      LICENSE_LEASE_PATH="$2"
      shift 2
      ;;
    --license-renewal-state)
      require_arg "$1" "${2:-}"
      LICENSE_RENEWAL_STATE_PATH="$2"
      shift 2
      ;;
    --anchor-metadata)
      require_arg "$1" "${2:-}"
      ANCHOR_METADATA_PATH="$2"
      shift 2
      ;;
    --anchor-so)
      require_arg "$1" "${2:-}"
      ANCHOR_SO_PATH="$2"
      shift 2
      ;;
    --artifact-json)
      require_arg "$1" "${2:-}"
      ARTIFACT_JSON_PATH="$2"
      shift 2
      ;;
    --manifest)
      require_arg "$1" "${2:-}"
      MANIFEST_PATH="$2"
      shift 2
      ;;
    --sha256)
      require_arg "$1" "${2:-}"
      SHA256_PATH="$2"
      shift 2
      ;;
    --artifact-signature)
      require_arg "$1" "${2:-}"
      ARTIFACT_SIGNATURE_PATH="$2"
      shift 2
      ;;
    --artifact-signing-public-key|--release-signing-public-key)
      require_arg "$1" "${2:-}"
      ARTIFACT_SIGNING_PUBLIC_KEY_PATH="$2"
      shift 2
      ;;
    --require-artifact-signature)
      REQUIRE_ARTIFACT_SIGNATURE=1
      shift
      ;;
    --skip-checksum)
      require_unsafe_installer_flag "$1"
      SKIP_CHECKSUM=1
      shift
      ;;
    --fingerprint-only)
      FINGERPRINT_ONLY=1
      shift
      ;;
    --fingerprint-output)
      require_arg "$1" "${2:-}"
      FINGERPRINT_OUTPUT="$2"
      shift 2
      ;;
    --fingerprint-format)
      require_arg "$1" "${2:-}"
      FINGERPRINT_FORMAT="$2"
      shift 2
      ;;
    --preflight-only)
      PREFLIGHT_ONLY=1
      shift
      ;;
    --repair)
      REPAIR_MODE=1
      shift
      ;;
    --uninstall)
      UNINSTALL_MODE=1
      shift
      ;;
    --purge-state)
      PURGE_STATE=1
      shift
      ;;
    --purge-archives)
      PURGE_ARCHIVES=1
      shift
      ;;
    --install-dir)
      require_arg "$1" "${2:-}"
      INSTALL_DIR="$2"
      shift 2
      ;;
    --install-profile|--profile)
      require_arg "$1" "${2:-}"
      apply_install_profile "$2"
      shift 2
      ;;
    --state-dir)
      require_arg "$1" "${2:-}"
      STATE_DIR="$2"
      shift 2
      ;;
    --config-path)
      require_arg "$1" "${2:-}"
      CONFIG_PATH="$2"
      shift 2
      ;;
    --env-file)
      require_arg "$1" "${2:-}"
      ENV_FILE="$2"
      shift 2
      ;;
    --tmp-dir)
      require_arg "$1" "${2:-}"
      TMP_DIR="$2"
      shift 2
      ;;
    --dvr-root)
      require_arg "$1" "${2:-}"
      DVR_ROOT="$2"
      shift 2
      ;;
    --locale|--language)
      require_arg "$1" "${2:-}"
      INSTALL_LOCALE="$(normalize_locale "$2")"
      shift 2
      ;;
    --user)
      require_arg "$1" "${2:-}"
      SERVICE_USER="$2"
      SERVICE_USER_EXPLICIT=1
      shift 2
      ;;
    --group)
      require_arg "$1" "${2:-}"
      SERVICE_GROUP="$2"
      SERVICE_GROUP_EXPLICIT=1
      shift 2
      ;;
    --service)
      require_arg "$1" "${2:-}"
      PRIMARY_SERVICE="$2"
      shift 2
      ;;
    --with-onvif-service)
      ONVIF_MODE="yes"
      shift
      ;;
    --no-onvif-service)
      ONVIF_MODE="no"
      shift
      ;;
    --onvif-service)
      require_arg "$1" "${2:-}"
      ONVIF_SERVICE="$2"
      shift 2
      ;;
    --write-units)
      WRITE_UNITS="yes"
      shift
      ;;
    --no-write-units)
      WRITE_UNITS="no"
      shift
      ;;
    --port)
      require_arg "$1" "${2:-}"
      PORT="$2"
      shift 2
      ;;
    --onvif-port)
      require_arg "$1" "${2:-}"
      ONVIF_PORT="$2"
      shift 2
      ;;
    --management-token)
      require_arg "$1" "${2:-}"
      MANAGEMENT_TOKEN="$2"
      shift 2
      ;;
    --publish-service)
      PUBLISH_SERVICE=1
      shift
      ;;
    --no-publish-service)
      PUBLISH_SERVICE=0
      PUBLISH_SERVICE_AUTO_DETECT=0
      shift
      ;;
    --publish-http-port)
      require_arg "$1" "${2:-}"
      PUBLISH_HTTP_PORT="$2"
      shift 2
      ;;
    --publish-server-name)
      require_arg "$1" "${2:-}"
      PUBLISH_SERVER_NAME="$2"
      PUBLISH_SERVER_NAME_EXPLICIT=1
      shift 2
      ;;
    --publish-acme)
      PUBLISH_SERVICE=1
      PUBLISH_ACME=1
      shift
      ;;
    --acme-email)
      require_arg "$1" "${2:-}"
      ACME_EMAIL="$2"
      shift 2
      ;;
    --acme-staging)
      PUBLISH_SERVICE=1
      PUBLISH_ACME=1
      ACME_STAGING=1
      shift
      ;;
    --license-server-url)
      require_arg "$1" "${2:-}"
      LICENSE_SERVER_URL="${2%/}"
      shift 2
      ;;
    --license-server-urls)
      require_arg "$1" "${2:-}"
      LICENSE_SERVER_URLS="$2"
      shift 2
      ;;
    --updater-path)
      require_arg "$1" "${2:-}"
      UPDATER_PATH="$2"
      shift 2
      ;;
    --support-tools-base-url)
      require_arg "$1" "${2:-}"
      SUPPORT_TOOLS_BASE_URL="$2"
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
    --no-install-support-tools)
      INSTALL_SUPPORT_TOOLS=0
      shift
      ;;
    --wait-seconds)
      require_arg "$1" "${2:-}"
      WAIT_SECONDS="$2"
      shift 2
      ;;
    --smoke-streams-max-time)
      require_arg "$1" "${2:-}"
      SMOKE_STREAMS_MAX_TIME="$2"
      shift 2
      ;;
    --smoke-max-ffmpeg-cli-processes)
      require_arg "$1" "${2:-}"
      SMOKE_MAX_FFMPEG_CLI_PROCESSES="$2"
      shift 2
      ;;
    --keep-releases)
      require_arg "$1" "${2:-}"
      RELEASES_KEEP="$2"
      shift 2
      ;;
    --skip-start)
      SKIP_START=1
      shift
      ;;
    --skip-smoke)
      require_unsafe_installer_flag "$1"
      SKIP_SMOKE=1
      shift
      ;;
    --allow-ffmpeg-cli)
      require_unsafe_installer_flag "$1"
      ALLOW_FFMPEG_CLI=1
      shift
      ;;
    --keep-backup)
      KEEP_BACKUP=1
      shift
      ;;
    --rollback-license-state)
      ROLLBACK_LICENSE_STATE=1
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

abs_existing_file() {
  local path="$1"
  [[ -f "$path" ]] || die "file does not exist: $path"
  local dir
  dir="$(cd "$(dirname "$path")" && pwd)"
  printf '%s/%s\n' "$dir" "$(basename "$path")"
}

abs_existing_dir() {
  local path="$1"
  [[ -d "$path" ]] || die "directory does not exist: $path"
  (cd "$path" && pwd)
}

maybe_abs_path() {
  local path="$1"
  if [[ "$path" = /* ]]; then
    printf '%s\n' "$path"
  else
    printf '%s/%s\n' "$(pwd)" "$path"
  fi
}

is_public_temp_dir() {
  case "$1" in
    /tmp|/var/tmp|/dev/shm) return 0 ;;
    *) return 1 ;;
  esac
}

write_env_setting() {
  local key="$1"
  local value="$2"

  need_cmd python3
  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$(dirname "$ENV_FILE")"
  python3 - "$ENV_FILE" "$key" "$value" <<'PY'
import shlex
import sys
from pathlib import Path

path = Path(sys.argv[1])
key = sys.argv[2]
value = sys.argv[3]

lines = []
if path.exists():
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()

prefix = key + "="
lines = [line for line in lines if not line.lstrip().startswith(prefix)]
if value:
    lines.append(f"{key}={shlex.quote(value)}")

path.write_text("\n".join(lines).rstrip() + "\n", encoding="utf-8")
PY
}

generate_management_token() {
  need_cmd openssl
  openssl rand -base64 48 | tr '+/' '-_' | tr -d '=\n'
}

configure_public_service_env() {
  [[ "$PUBLISH_SERVICE" == "1" ]] || return 0

  write_env_setting "SESAME_DVR_MANAGEMENT_ALLOW_REMOTE" "true"

  if [[ -n "$MANAGEMENT_TOKEN" ]]; then
    PUBLIC_MANAGEMENT_TOKEN="$MANAGEMENT_TOKEN"
  else
    PUBLIC_MANAGEMENT_TOKEN="$(read_token_from_env_file "$ENV_FILE")"
  fi

  if [[ -z "$PUBLIC_MANAGEMENT_TOKEN" ]]; then
    PUBLIC_MANAGEMENT_TOKEN="$(generate_management_token)"
  fi

  MANAGEMENT_TOKEN="$PUBLIC_MANAGEMENT_TOKEN"
  write_env_setting "SESAME_DVR_MANAGEMENT_TOKEN" "$PUBLIC_MANAGEMENT_TOKEN"
}

validate_public_service_settings() {
  [[ "$PUBLISH_SERVICE" == "1" ]] || return 0

  if [[ "$PUBLISH_ACME" != "1" ]]; then
    return 0
  fi

  if [[ "$PUBLISH_SERVER_NAME_EXPLICIT" != "1" || "$PUBLISH_SERVER_NAME" == "_" ]]; then
    die "--publish-acme requires --publish-server-name with a real DNS name"
  fi
  if [[ "$PUBLISH_HTTP_PORT" != "80" ]]; then
    die "--publish-acme requires --publish-http-port 80 for HTTP-01 validation"
  fi
  if [[ ! "$PUBLISH_SERVER_NAME" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*[A-Za-z0-9]$ || "$PUBLISH_SERVER_NAME" != *.* ]]; then
    die "--publish-server-name must be a single DNS hostname for --publish-acme"
  fi
  if [[ "$PUBLISH_SERVER_NAME" == "localhost" || "$PUBLISH_SERVER_NAME" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    die "--publish-server-name must not be localhost or an IP address for --publish-acme"
  fi
  if [[ -z "$ACME_EMAIL" && "$ACME_STAGING" != "1" ]] && existing_acme_certificate_available; then
    return 0
  fi
  if [[ -z "$ACME_EMAIL" ]]; then
    die "--publish-acme requires --acme-email unless an existing certificate is already installed"
  fi
}

existing_acme_certificate_available() {
  [[ "$PUBLISH_SERVER_NAME" != "_" && -n "$PUBLISH_SERVER_NAME" ]] || return 1

  local cert_dir="/etc/letsencrypt/live/$PUBLISH_SERVER_NAME"
  [[ -f "$cert_dir/fullchain.pem" && -f "$cert_dir/privkey.pem" ]]
}

maybe_open_public_firewall() {
  [[ "$PUBLISH_SERVICE" == "1" ]] || return 0
  command -v ufw >/dev/null 2>&1 || return 0

  if ! ufw status 2>/dev/null | grep -qi '^Status: active'; then
    return 0
  fi

  if ufw allow "$PUBLISH_HTTP_PORT/tcp" comment "Sesame DVR" >/dev/null 2>&1; then
    log "opened local ufw firewall for TCP $PUBLISH_HTTP_PORT"
  else
    warn "failed to open local ufw firewall for TCP $PUBLISH_HTTP_PORT; check firewall rules manually"
  fi

  if [[ "$PUBLISH_ACME" == "1" ]]; then
    if ufw allow 443/tcp comment "Sesame DVR HTTPS" >/dev/null 2>&1; then
      log "opened local ufw firewall for TCP 443"
    else
      warn "failed to open local ufw firewall for TCP 443; check firewall rules manually"
    fi
  fi
}

write_nginx_public_site() {
  local site_path="$1"
  local segments_dir="$DVR_ROOT/segments"
  local listen_line="listen $PUBLISH_HTTP_PORT;"
  local cert_dir="/etc/letsencrypt/live/$PUBLISH_SERVER_NAME"
  local cert_file="$cert_dir/fullchain.pem"
  local key_file="$cert_dir/privkey.pem"
  local have_acme_cert=0

  if [[ "$PUBLISH_NGINX_DEFAULT_SERVER" == "1" ]]; then
    listen_line="listen $PUBLISH_HTTP_PORT default_server;"
  fi
  if [[ "$PUBLISH_ACME" == "1" && -f "$cert_file" && -f "$key_file" ]]; then
    have_acme_cert=1
    PUBLISH_NGINX_DEFAULT_SERVER=0
  fi

  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0755 "$DVR_ROOT" "$segments_dir"
  if [[ "$PUBLISH_ACME" == "1" ]]; then
    install -d -m 0755 "$ACME_WEBROOT"
  fi
  chmod 0755 "$DVR_ROOT" "$segments_dir" 2>/dev/null || true

  cat > "$site_path" <<EOF
# Managed by Sesame DVR installer. Local edits may be overwritten by installer/update.
server {
    $listen_line
    server_name $PUBLISH_SERVER_NAME;

    client_max_body_size 20m;

    location ^~ /.well-known/acme-challenge/ {
        root $ACME_WEBROOT;
        default_type text/plain;
        try_files \$uri =404;
    }

EOF

  if [[ "$have_acme_cert" == "1" ]]; then
    cat >> "$site_path" <<'EOF'
    location / {
        return 301 https://$host$request_uri;
    }
}

EOF
    write_nginx_proxy_server_block "$site_path" "$segments_dir" "$cert_file" "$key_file"
  else
    write_nginx_proxy_locations "$site_path" "$segments_dir"
    cat >> "$site_path" <<'EOF'
}
EOF
  fi
}

write_nginx_proxy_locations() {
  local site_path="$1"
  local segments_dir="$2"

  cat >> "$site_path" <<EOF
    error_page 502 503 504 =503 @sesame_dvr_restart_wait;
    error_page 418 = @sesame_dvr_rewrite_proxy;

    location ~ ^/dvr/v/default/([^/]+/[0-9][0-9][0-9][0-9]/[0-9][0-9]/[0-9][0-9]/[0-9][0-9]/[0-9]+)\\.(mp4|m4s)$ {
        alias $segments_dir/\$1.fmp4;
        types {
            video/mp4 mp4 m4s fmp4;
        }
        access_log off;
        add_header Cache-Control no-cache always;
        add_header Access-Control-Allow-Origin "*" always;
        add_header Access-Control-Allow-Methods "GET, HEAD, OPTIONS" always;
        add_header Access-Control-Allow-Headers "accept, content-type, origin, range" always;
        add_header Access-Control-Expose-Headers "accept-ranges, cache-control, content-length, content-range, content-type" always;
        if (\$arg_base_us != "") { return 418; }
        if (\$arg_frag_seq != "") { return 418; }
        if (\$request_method = OPTIONS) { return 204; }
    }

    location /dvr/v/default/ {
        alias $segments_dir/;
        types {
            application/vnd.apple.mpegurl m3u8;
            video/mp4 mp4 m4s fmp4;
        }
        access_log off;
        add_header Cache-Control no-cache always;
        add_header Access-Control-Allow-Origin "*" always;
        add_header Access-Control-Allow-Methods "GET, HEAD, OPTIONS" always;
        add_header Access-Control-Allow-Headers "accept, content-type, origin, range" always;
        add_header Access-Control-Expose-Headers "accept-ranges, cache-control, content-length, content-range, content-type" always;
        if (\$arg_base_us != "") { return 418; }
        if (\$arg_frag_seq != "") { return 418; }
        if (\$request_method = OPTIONS) { return 204; }
    }

    location @sesame_dvr_rewrite_proxy {
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-Host \$host;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Connection "";
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_pass http://127.0.0.1:$PORT;
    }

    location /dvr/v/ {
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-Host \$host;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Connection "";
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_pass http://127.0.0.1:$PORT;
    }

    location /dvr/t/default/ {
        alias $DVR_ROOT/timelapse/;
        types {
            application/vnd.apple.mpegurl m3u8;
            video/mp4 mp4 m4s fmp4;
        }
        access_log off;
        add_header Cache-Control no-cache always;
        add_header Access-Control-Allow-Origin "*" always;
        add_header Access-Control-Allow-Methods "GET, HEAD, OPTIONS" always;
        add_header Access-Control-Allow-Headers "accept, content-type, origin, range" always;
        add_header Access-Control-Expose-Headers "accept-ranges, cache-control, content-length, content-range, content-type" always;
        if (\$request_method = OPTIONS) { return 204; }
    }

    location /dvr/t/ {
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-Host \$host;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Connection "";
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_pass http://127.0.0.1:$PORT;
    }

    location ~ ^/dvr/([^/]+/[0-9][0-9][0-9][0-9]/[0-9][0-9]/[0-9][0-9]/[0-9][0-9]/[0-9]+)\\.(mp4|m4s)$ {
        alias $segments_dir/\$1.fmp4;
        types {
            video/mp4 mp4 m4s fmp4;
        }
        access_log off;
        add_header Cache-Control no-cache always;
        add_header Access-Control-Allow-Origin "*" always;
        add_header Access-Control-Allow-Methods "GET, HEAD, OPTIONS" always;
        add_header Access-Control-Allow-Headers "accept, content-type, origin, range" always;
        add_header Access-Control-Expose-Headers "accept-ranges, cache-control, content-length, content-range, content-type" always;
        if (\$request_method = OPTIONS) { return 204; }
    }

    location /dvr/ {
        alias $segments_dir/;
        types {
            application/vnd.apple.mpegurl m3u8;
            video/mp4 mp4 m4s fmp4;
        }
        access_log off;
        add_header Cache-Control no-cache always;
        add_header Access-Control-Allow-Origin "*" always;
        add_header Access-Control-Allow-Methods "GET, HEAD, OPTIONS" always;
        add_header Access-Control-Allow-Headers "accept, content-type, origin, range" always;
        add_header Access-Control-Expose-Headers "accept-ranges, cache-control, content-length, content-range, content-type" always;
        if (\$request_method = OPTIONS) { return 204; }
    }

    location = /agent/v1/connect {
        proxy_pass http://127.0.0.1:$PORT;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-Host \$host;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_buffering off;
    }

    location @sesame_dvr_restart_wait {
        internal;
        default_type text/html;
        add_header Cache-Control "no-store" always;
        add_header Retry-After "3" always;
        return 503 '<!doctype html>
<html lang="ru">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta http-equiv="refresh" content="3">
    <title>Sesame DVR restart</title>
    <style>
      :root { color-scheme: light dark; }
      body {
        margin: 0;
        min-height: 100vh;
        display: grid;
        place-items: center;
        font: 16px/1.5 system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
        background: #f6f4ef;
        color: #191816;
      }
      main {
        max-width: 520px;
        padding: 40px;
        text-align: center;
      }
      h1 {
        margin: 0 0 12px;
        font-size: 28px;
        line-height: 1.2;
      }
      p {
        margin: 0;
        color: #5f5b53;
      }
      @media (prefers-color-scheme: dark) {
        body { background: #151619; color: #f6f4ef; }
        p { color: #b8b2a8; }
      }
    </style>
  </head>
  <body>
    <main>
      <h1>Ожидание после перезапуска</h1>
      <p>Sesame DVR применяет обновление. Страница обновится автоматически.</p>
    </main>
  </body>
</html>';
    }

    location / {
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-Host \$host;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Connection "";
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_pass http://127.0.0.1:$PORT;
    }
EOF
}

write_nginx_proxy_server_block() {
  local site_path="$1"
  local segments_dir="$2"
  local cert_file="$3"
  local key_file="$4"

  cat >> "$site_path" <<EOF
server {
    listen 443 ssl;
    server_name $PUBLISH_SERVER_NAME;

    ssl_certificate $cert_file;
    ssl_certificate_key $key_file;

    client_max_body_size 20m;

EOF
  write_nginx_proxy_locations "$site_path" "$segments_dir"
  cat >> "$site_path" <<'EOF'
}
EOF
}

nginx_custom_enabled_configs() {
  local sites_enabled="$1"
  local path name

  if [[ -d "$sites_enabled" ]]; then
    for path in "$sites_enabled"/*; do
      [[ -e "$path" ]] || continue
      name="$(basename "$path")"
      case "$name" in
        default|sesame-dvr.conf) continue ;;
      esac
      printf '%s\n' "$path"
    done
  fi

  if [[ -d /etc/nginx/conf.d ]]; then
    for path in /etc/nginx/conf.d/*.conf; do
      [[ -e "$path" ]] || continue
      printf '%s\n' "$path"
    done
  fi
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

maybe_detect_existing_nginx_publication() {
  [[ "$PUBLISH_SERVICE_AUTO_DETECT" == "1" ]] || return 0
  [[ "$PUBLISH_SERVICE" == "0" ]] || return 0
  [[ "$FINGERPRINT_ONLY" == "0" ]] || return 0
  [[ "$PREFLIGHT_ONLY" == "0" ]] || return 0
  [[ "$UNINSTALL_MODE" == "0" ]] || return 0

  local site_path="/etc/nginx/sites-available/sesame-dvr.conf"
  local enabled_path="/etc/nginx/sites-enabled/sesame-dvr.conf"
  [[ -f "$site_path" ]] || return 0
  [[ -e "$enabled_path" ]] || return 0
  nginx_site_is_sesame_managed "$site_path" || return 0

  local http_port server_name custom_configs custom_summary
  http_port="$(detect_nginx_http_port "$site_path" || true)"
  server_name="$(detect_nginx_server_name "$site_path" || true)"
  custom_configs="$(nginx_custom_enabled_configs "/etc/nginx/sites-enabled" || true)"

  if [[ -z "$server_name" && -n "$custom_configs" ]]; then
    custom_summary="$(printf '%s' "$custom_configs" | tr '\n' ' ')"
    warn "detected existing Sesame DVR nginx publication without server_name alongside custom nginx configs; skipping nginx auto-refresh. Use --publish-server-name <domain> to refresh nginx explicitly or keep nginx configured manually. Existing config: $custom_summary"
    return 0
  fi

  PUBLISH_SERVICE=1
  if [[ -n "$http_port" ]]; then
    PUBLISH_HTTP_PORT="$http_port"
  fi
  if [[ -n "$server_name" ]]; then
    PUBLISH_SERVER_NAME="$server_name"
    PUBLISH_SERVER_NAME_EXPLICIT=1
  fi
  if grep -Eq 'ssl_certificate[[:space:]]+/etc/letsencrypt/live/' "$site_path"; then
    PUBLISH_ACME=1
  fi

  log "detected existing installer-managed nginx publication; installer will refresh it"
}

restore_nginx_public_site() {
  local site_path="$1"
  local enabled_path="$2"
  local site_backup="$3"
  local had_site="$4"
  local enabled_target="$5"
  local had_enabled="$6"
  local default_path="$7"
  local default_target="$8"
  local disabled_default="$9"

  if [[ "$had_site" == "1" ]]; then
    cp -a "$site_backup" "$site_path"
  else
    rm -f "$site_path"
  fi

  if [[ "$had_enabled" == "1" ]]; then
    ln -sfn "$enabled_target" "$enabled_path"
  else
    rm -f "$enabled_path"
  fi

  if [[ "$disabled_default" == "1" ]]; then
    ln -sfn "$default_target" "$default_path"
  fi
}

configure_nginx_public_service() {
  [[ "$PUBLISH_SERVICE" == "1" ]] || return 0

  need_cmd nginx
  need_cmd systemctl

  local sites_available="/etc/nginx/sites-available"
  local sites_enabled="/etc/nginx/sites-enabled"
  local site_path="$sites_available/sesame-dvr.conf"
  local enabled_path="$sites_enabled/sesame-dvr.conf"
  local custom_configs custom_summary

  custom_configs="$(nginx_custom_enabled_configs "$sites_enabled" || true)"
  if [[ -n "$custom_configs" && "$PUBLISH_SERVER_NAME_EXPLICIT" != "1" ]]; then
    custom_summary="$(printf '%s' "$custom_configs" | tr '\n' ' ')"
    die "nginx already has enabled custom config; refusing to install a catch-all Sesame DVR site. Pass --publish-server-name <domain> or configure nginx manually. Existing config: $custom_summary"
  fi

  if [[ -z "$custom_configs" && "$PUBLISH_SERVER_NAME_EXPLICIT" != "1" ]]; then
    PUBLISH_NGINX_DEFAULT_SERVER=1
  fi

  log "configuring nginx public Sesame DVR site on HTTP port $PUBLISH_HTTP_PORT"
  install -d -m 0755 "$sites_available" "$sites_enabled"

  if [[ -e "$site_path" ]] && ! nginx_site_is_sesame_managed "$site_path"; then
    die "nginx site already exists and is not installer-managed: $site_path"
  fi
  if [[ -e "$enabled_path" && ! -L "$enabled_path" ]]; then
    die "nginx enabled site path exists and is not a symlink: $enabled_path"
  fi
  if [[ -L "$enabled_path" ]]; then
    local enabled_resolved site_resolved
    enabled_resolved="$(readlink -f "$enabled_path" 2>/dev/null || true)"
    site_resolved="$(readlink -f "$site_path" 2>/dev/null || printf '%s\n' "$site_path")"
    if [[ -z "$enabled_resolved" ]]; then
      die "nginx enabled site symlink is broken: $enabled_path -> $(readlink "$enabled_path")"
    fi
    if [[ "$enabled_resolved" != "$site_resolved" ]]; then
      die "nginx enabled site points elsewhere: $enabled_path -> $(readlink "$enabled_path")"
    fi
  fi

  local site_backup=""
  local had_site=0
  local had_enabled=0
  local enabled_target=""
  local default_path="$sites_enabled/default"
  local default_target=""
  local disabled_default=0

  if [[ -e "$site_path" ]]; then
    had_site=1
    site_backup="$(mktemp "${TMPDIR:-/tmp}/sesame-dvr-nginx-site.XXXXXX")"
    cp -a "$site_path" "$site_backup"
  fi
  if [[ -L "$enabled_path" ]]; then
    had_enabled=1
    enabled_target="$(readlink "$enabled_path")"
  fi

  write_nginx_public_site "$site_path"
  ln -sfn "$site_path" "$enabled_path"

  if [[ "$PUBLISH_NGINX_DEFAULT_SERVER" == "1" && -L "$default_path" ]]; then
    default_target="$(readlink "$default_path" || true)"
    if [[ "$default_target" == "$sites_available/default" || "$default_target" == "../sites-available/default" ]]; then
      rm -f "$default_path"
      disabled_default=1
      log "disabled default nginx site"
    fi
  fi

  if ! nginx -t; then
    restore_nginx_public_site \
      "$site_path" \
      "$enabled_path" \
      "$site_backup" \
      "$had_site" \
      "$enabled_target" \
      "$had_enabled" \
      "$default_path" \
      "$default_target" \
      "$disabled_default"
    die "nginx config test failed; restored previous nginx Sesame DVR state"
  fi

  if systemctl is-active --quiet nginx; then
    systemctl reload nginx
  else
    systemctl enable --now nginx
  fi
}

install_acme_renewal_hook() {
  local hook_dir="/etc/letsencrypt/renewal-hooks/deploy"
  local hook_path="$hook_dir/sesame-dvr-reload-nginx.sh"

  install -d -m 0755 "$hook_dir"
  cat > "$hook_path" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet nginx; then
  systemctl reload nginx
else
  nginx -s reload
fi
EOF
  chmod 0755 "$hook_path"
}

configure_acme_certificate() {
  [[ "$PUBLISH_ACME" == "1" ]] || return 0

  need_cmd nginx
  need_cmd systemctl

  install -d -m 0755 "$ACME_WEBROOT"
  install_acme_renewal_hook

  if [[ "$ACME_STAGING" != "1" ]] && existing_acme_certificate_available; then
    log "using existing Let's Encrypt certificate for $PUBLISH_SERVER_NAME"
    return 0
  fi

  need_cmd certbot
  [[ -n "$ACME_EMAIL" ]] || die "--publish-acme requires --acme-email unless an existing certificate is already installed"

  local certbot_args=(
    certonly
    --webroot
    -w "$ACME_WEBROOT"
    -d "$PUBLISH_SERVER_NAME"
    --email "$ACME_EMAIL"
    --agree-tos
    --non-interactive
    --keep-until-expiring
  )
  if [[ "$ACME_STAGING" == "1" ]]; then
    certbot_args+=(--staging)
  fi

  log "requesting Let's Encrypt certificate for $PUBLISH_SERVER_NAME"
  certbot "${certbot_args[@]}"

  local site_path="/etc/nginx/sites-available/sesame-dvr.conf"
  local backup
  backup="$(mktemp "${TMPDIR:-/tmp}/sesame-dvr-nginx-acme.XXXXXX")"
  cp -a "$site_path" "$backup"

  write_nginx_public_site "$site_path"
  if ! nginx -t; then
    cp -a "$backup" "$site_path"
    nginx -t >/dev/null 2>&1 || true
    die "nginx HTTPS config test failed after ACME certificate issuance; restored HTTP config"
  fi
  systemctl reload nginx
}

public_url_host() {
  local host=""

  if command -v hostname >/dev/null 2>&1; then
    host="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
    if [[ -z "$host" ]]; then
      host="$(hostname -f 2>/dev/null || true)"
    fi
  fi

  if [[ -n "$host" ]]; then
    printf '%s\n' "$host"
  else
    printf '<server-ip>\n'
  fi
}

print_public_service_info() {
  [[ "$PUBLISH_SERVICE" == "1" ]] || return 0

  local host
  local origin
  if [[ "$PUBLISH_ACME" == "1" ]]; then
    host="$PUBLISH_SERVER_NAME"
    origin="https://$host"
  else
    host="$(public_url_host)"
    if [[ "$PUBLISH_HTTP_PORT" == "80" ]]; then
      origin="http://$host"
    else
      origin="http://$host:$PUBLISH_HTTP_PORT"
    fi
  fi
  log "published Sesame DVR admin UI: $origin/admin?token=$PUBLIC_MANAGEMENT_TOKEN"
  log "published Sesame DVR management token is stored in $ENV_FILE"
  if [[ "$PUBLISH_ACME" == "1" ]]; then
    warn "cloud/provider firewall or NAT must also allow inbound TCP 80 and 443"
  else
    warn "cloud/provider firewall or NAT must also allow inbound TCP $PUBLISH_HTTP_PORT"
  fi
}

migrate_unit_env_to_env_file() {
  local unit_path="$1"
  [[ -f "$unit_path" ]] || return 0

  need_cmd python3
  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$(dirname "$ENV_FILE")"

  local migrated
  migrated="$(
    python3 - "$unit_path" "$ENV_FILE" <<'PY'
import shlex
import sys
from pathlib import Path

unit_path = Path(sys.argv[1])
env_path = Path(sys.argv[2])
wanted = {
    "SESAME_DVR_MANAGEMENT_ALLOW_REMOTE",
    "SESAME_DVR_MANAGEMENT_TOKEN",
}
wanted_prefixes = (
    "SESAME_DVR_SEGMENT_INDEX_",
)

env_lines = []
if env_path.exists():
    env_lines = env_path.read_text(encoding="utf-8", errors="replace").splitlines()

existing = set()
for line in env_lines:
    stripped = line.strip()
    if not stripped or stripped.startswith("#") or "=" not in stripped:
        continue
    existing.add(stripped.split("=", 1)[0])

migrated = []
for raw in unit_path.read_text(encoding="utf-8", errors="replace").splitlines():
    stripped = raw.strip()
    if not stripped.startswith("Environment="):
        continue
    payload = stripped.split("=", 1)[1].strip()
    try:
        assignments = shlex.split(payload, posix=True)
    except ValueError:
        assignments = payload.split()

    for assignment in assignments:
        if "=" not in assignment:
            continue
        key, value = assignment.split("=", 1)
        if key not in wanted and not any(key.startswith(prefix) for prefix in wanted_prefixes):
            continue
        if key in existing:
            continue
        env_lines.append(f"{key}={shlex.quote(value)}")
        existing.add(key)
        migrated.append(key)

if migrated:
    env_path.write_text("\n".join(env_lines).rstrip() + "\n", encoding="utf-8")
    print("\n".join(migrated))
PY
  )"

  if [[ -n "$migrated" ]]; then
    log "migrated unit environment keys to $ENV_FILE: $(printf '%s' "$migrated" | tr '\n' ' ')"
    chown "$SERVICE_USER:$SERVICE_GROUP" "$ENV_FILE" 2>/dev/null || true
    chmod 0640 "$ENV_FILE"
  fi
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

host_arch() {
  case "$(uname -m)" in
    x86_64|amd64) printf '%s\n' "amd64" ;;
    *) uname -m ;;
  esac
}

nif_file_pattern() {
  case "${EXPECTED_TARGET_ARCH:-$(host_arch)}" in
    amd64|x86_64) printf '%s\n' 'ELF 64-bit.*x86-64' ;;
    *) printf '%s\n' 'ELF 64-bit' ;;
  esac
}

systemd_available() {
  command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]
}

service_exists() {
  local service="$1"
  systemctl cat "$service" >/dev/null 2>&1
}

systemd_unit_property() {
  local service="$1"
  local property="$2"
  systemctl show "$service" -p "$property" --value 2>/dev/null | head -n 1 || true
}

systemd_unit_needs_repair() {
  local service="$1"
  local path="$2"
  local fragment_path

  if [[ "$WRITE_UNITS" == "yes" ]]; then
    return 0
  fi

  fragment_path="$(systemd_unit_property "$service" "FragmentPath")"
  [[ "$fragment_path" == "$path" && -f "$path" ]] || return 1
  grep -Eq 'ExecStart=.*sesame_dvr start' "$path" || return 1

  local required_lines=(
    "Type=simple"
    "WorkingDirectory=$(runtime_install_dir)"
    "Environment=SESAME_DVR_CONFIG_PATH=$CONFIG_PATH"
    "Environment=SESAME_DVR_STATE_DIR=$STATE_DIR"
    "Environment=SESAME_DVR_LICENSE_REQUIRED=true"
    "Environment=SESAME_DVR_PROTECTED_RUNTIME=true"
    "Environment=SESAME_DVR_VERSION_INFO_REQUIRED=true"
    "Environment=SESAME_DVR_LICENSE_PATH=$STATE_DIR/license.json"
    "Environment=SESAME_DVR_UPDATE_UNIT=$UPDATE_SERVICE.service"
    "Environment=SESAME_DVR_ROLLBACK_UNIT=$ROLLBACK_SERVICE.service"
    "Environment=ERL_CRASH_DUMP=$STATE_DIR/crash/erl_crash.dump"
    "Environment=ERL_CRASH_DUMP_SECONDS=30"
    "Environment=RUST_BACKTRACE=full"
    "Environment=MALLOC_ARENA_MAX=64"
    "EnvironmentFile=-$ENV_FILE"
    "ExecStart=$(runtime_install_dir)/bin/sesame_dvr start"
    "ExecStop=$(runtime_install_dir)/bin/sesame_dvr stop"
    "LimitNOFILE=65535"
    "LimitCORE=infinity"
  )

  if [[ "$service" == "$ONVIF_SERVICE" ]]; then
    required_lines+=(
      "Environment=RELEASE_NODE=sesame_dvr_onvif"
      "Environment=RELEASE_TMP=$TMP_DIR/sesame-dvr-release-tmp-onvif"
    )
  else
    required_lines+=(
      "Environment=RELEASE_NODE=sesame_dvr"
      "Environment=RELEASE_TMP=$TMP_DIR/sesame-dvr-release-tmp"
    )
  fi

  local line
  for line in "${required_lines[@]}"; do
    if ! grep -Fxq "$line" "$path"; then
      return 0
    fi
  done

  return 1
}

write_default_config_if_missing() {
  if [[ -e "$CONFIG_PATH" ]]; then
    return 0
  fi

  local config_dir tmp_config
  config_dir="$(dirname "$CONFIG_PATH")"
  tmp_config="$config_dir/.config.json.new-$TS-$$"

  log "writing default config $CONFIG_PATH"
  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$config_dir"
  cat > "$tmp_config" <<EOF
{
  "dvrRoot": "$DVR_ROOT",
  "ingestProducer": "ffmpeg_nif",
  "cameras": [],
  "onvifDevices": [],
  "agents": [],
  "agentCameras": []
}
EOF
  install -m 0640 -o "$SERVICE_USER" -g "$SERVICE_GROUP" "$tmp_config" "$CONFIG_PATH"
  rm -f "$tmp_config"
}

apply_config_locale() {
  [[ -n "$INSTALL_LOCALE" ]] || return 0
  [[ -e "$CONFIG_PATH" ]] || return 0

  local config_dir tmp_config
  config_dir="$(dirname "$CONFIG_PATH")"
  tmp_config="$config_dir/.config.json.locale-$TS-$$"

  INSTALL_LOCALE="$INSTALL_LOCALE" python3 - "$CONFIG_PATH" "$tmp_config" <<'PY'
import json
import os
import sys
from pathlib import Path

source = Path(sys.argv[1])
target = Path(sys.argv[2])
locale = os.environ["INSTALL_LOCALE"]

with source.open("r", encoding="utf-8") as handle:
    config = json.load(handle)

if not isinstance(config, dict):
    raise SystemExit("config.json must contain a JSON object")

config["interfaceLanguage"] = locale
target.write_text(json.dumps(config, ensure_ascii=False, indent=2, sort_keys=False) + "\n", encoding="utf-8")
PY

  install -m 0640 -o "$SERVICE_USER" -g "$SERVICE_GROUP" "$tmp_config" "$CONFIG_PATH"
  rm -f "$tmp_config"
}

adopt_existing_service_identity() {
  systemd_available || return 0
  service_exists "$PRIMARY_SERVICE" || return 0

  local existing_user existing_group inferred_group
  existing_user="$(systemd_unit_property "$PRIMARY_SERVICE" "User")"
  existing_group="$(systemd_unit_property "$PRIMARY_SERVICE" "Group")"

  if [[ "$SERVICE_USER_EXPLICIT" != "1" && -n "$existing_user" ]]; then
    SERVICE_USER="$existing_user"
  fi

  if [[ "$SERVICE_GROUP_EXPLICIT" != "1" ]]; then
    if [[ -n "$existing_group" ]]; then
      SERVICE_GROUP="$existing_group"
    elif inferred_group="$(id -gn "$SERVICE_USER" 2>/dev/null)" && [[ -n "$inferred_group" ]]; then
      SERVICE_GROUP="$inferred_group"
    fi
  fi

  log "using service identity user=$SERVICE_USER group=$SERVICE_GROUP"
}

find_artifact_in_dir() {
  local dir="$1"
  local contract_file="$dir/artifact.json"
  local sha_file="$dir/sha256.txt"
  local from_contract=""
  local from_sha=""

  if [[ -f "$contract_file" ]]; then
    command -v python3 >/dev/null 2>&1 || die "python3 is required to read $contract_file"
    if ! from_contract="$(python3 - "$contract_file" <<'PY'
import json
import sys
from pathlib import Path

contract_path = Path(sys.argv[1])
try:
    contract = json.loads(contract_path.read_text())
except Exception as exc:
    print(f"invalid artifact.json: {exc}", file=sys.stderr)
    sys.exit(1)

artifact = (contract.get("files") or {}).get("artifact") or {}
path = artifact.get("path")
if not path and isinstance(contract.get("artifact"), dict):
    path = contract["artifact"].get("path")

if not path:
    print("artifact.json does not declare files.artifact.path", file=sys.stderr)
    sys.exit(1)

candidate = Path(path)
if candidate.is_absolute() or ".." in candidate.parts or str(candidate) in {"", "."}:
    print(f"unsafe artifact path in artifact.json: {path}", file=sys.stderr)
    sys.exit(1)

print(candidate.as_posix())
PY
    )"; then
      die "could not read artifact path from $contract_file"
    fi
    if [[ ! -f "$dir/$from_contract" ]]; then
      die "artifact.json points to missing artifact: $from_contract"
    fi
    printf '%s/%s\n' "$dir" "$from_contract"
    return 0
  fi

  if [[ -f "$sha_file" ]]; then
    from_sha="$(awk 'NF >= 2 { print $2; exit }' "$sha_file")"
    if [[ -n "$from_sha" && -f "$dir/$from_sha" ]]; then
      printf '%s/%s\n' "$dir" "$from_sha"
      return 0
    fi
  fi

  mapfile -t matches < <(
    find "$dir" -maxdepth 1 -type f \( \
      -name 'sesame-dvr-*.tar.gz' -o \
      -name 'sesame-dvr-*.tar.zst' -o \
      -name '*.tar.gz' -o \
      -name '*.tar.zst' -o \
      -name '*.tgz' -o \
      -name '*.tzst' \
    \) |
      sort
  )

  if [[ "${#matches[@]}" -eq 0 ]]; then
    die "no supported tar.gz/tar.zst artifact found in $dir"
  fi
  if [[ "${#matches[@]}" -gt 1 ]]; then
    printf '%s\n' "${matches[@]}" >&2
    die "multiple artifacts found in $dir; pass --artifact explicitly"
  fi

  printf '%s\n' "${matches[0]}"
}

detect_artifact_signature_inputs() {
  local dir="$1"
  local artifact_basename
  artifact_basename="$(basename "$ARTIFACT_PATH")"

  if [[ -z "$ARTIFACT_SIGNATURE_PATH" ]]; then
    local candidate
    for candidate in \
      "$dir/$artifact_basename.sig" \
      "$dir/$artifact_basename.signature" \
      "$dir/artifact.sig" \
      "$dir/package.sig"; do
      if [[ -f "$candidate" ]]; then
        ARTIFACT_SIGNATURE_PATH="$candidate"
        break
      fi
    done
  fi

  if [[ -z "$ARTIFACT_SIGNING_PUBLIC_KEY_PATH" ]]; then
    local candidate
    for candidate in \
      "$dir/release-signing-public.pem" \
      "$dir/artifact-signing-public.pem" \
      "$dir/artifact-public.pem"; do
      if [[ -f "$candidate" ]]; then
        ARTIFACT_SIGNING_PUBLIC_KEY_PATH="$candidate"
        break
      fi
    done
  fi
}

resolve_inputs() {
  require_nonnegative_integer_setting "SESAME_DVR_RELEASES_KEEP/--keep-releases" "$RELEASES_KEEP"

  if [[ -z "$CONFIG_PATH" ]]; then
    CONFIG_PATH="$STATE_DIR/config.json"
  fi
  if [[ -z "$ENV_FILE" ]]; then
    ENV_FILE="$STATE_DIR/sesame-dvr.env"
  fi

  INSTALL_DIR="$(maybe_abs_path "$INSTALL_DIR")"
  STATE_DIR="$(maybe_abs_path "$STATE_DIR")"
  CONFIG_PATH="$(maybe_abs_path "$CONFIG_PATH")"
  ENV_FILE="$(maybe_abs_path "$ENV_FILE")"
  if [[ -z "$ROLLBACK_STATE_PATH" ]]; then
    ROLLBACK_STATE_PATH="$STATE_DIR/update/rollback.json"
  fi
  ROLLBACK_STATE_PATH="$(maybe_abs_path "$ROLLBACK_STATE_PATH")"
  TMP_DIR="$(maybe_abs_path "$TMP_DIR")"
  DVR_ROOT="$(maybe_abs_path "$DVR_ROOT")"
  UPDATER_PATH="$(maybe_abs_path "$UPDATER_PATH")"
  UPDATE_RUNNER_PATH="$(maybe_abs_path "$UPDATE_RUNNER_PATH")"
  REPAIR_PATH="$(maybe_abs_path "$REPAIR_PATH")"
  LICENSE_HELPER_PATH="$(maybe_abs_path "$LICENSE_HELPER_PATH")"
  SUPPORT_DIAGNOSTICS_PATH="$(maybe_abs_path "$SUPPORT_DIAGNOSTICS_PATH")"
  STORAGE_HELPER_PATH="$(maybe_abs_path "$STORAGE_HELPER_PATH")"
  STORAGE_GARBAGE_CLEANER_PATH="$(maybe_abs_path "$STORAGE_GARBAGE_CLEANER_PATH")"
  OFFLINE_INSTALLER_PATH="$(maybe_abs_path "$OFFLINE_INSTALLER_PATH")"
  SUPPORT_TOOLS_BASE_URL="${SUPPORT_TOOLS_BASE_URL%/}"
  if [[ -n "$SUPPORT_TOOLS_BASE_URL" ]]; then
    UPDATER_URL="${UPDATER_URL:-$SUPPORT_TOOLS_BASE_URL/sesame-dvr-update.sh}"
    REPAIR_URL="${REPAIR_URL:-$SUPPORT_TOOLS_BASE_URL/sesame-dvr-repair.sh}"
    LICENSE_HELPER_URL="${LICENSE_HELPER_URL:-$SUPPORT_TOOLS_BASE_URL/sesame-dvr-license.sh}"
    SUPPORT_DIAGNOSTICS_URL="${SUPPORT_DIAGNOSTICS_URL:-$SUPPORT_TOOLS_BASE_URL/sesame-dvr-support-diagnostics.sh}"
    STORAGE_HELPER_URL="${STORAGE_HELPER_URL:-$SUPPORT_TOOLS_BASE_URL/sesame-dvr-storage.sh}"
    STORAGE_GARBAGE_CLEANER_URL="${STORAGE_GARBAGE_CLEANER_URL:-$SUPPORT_TOOLS_BASE_URL/sesame-dvr-clean-storage-garbage.sh}"
    OFFLINE_INSTALLER_URL="${OFFLINE_INSTALLER_URL:-$SUPPORT_TOOLS_BASE_URL/sesame-dvr-offline-install.sh}"
  fi
  if [[ -z "$UPDATE_SERVICE" ]]; then
    UPDATE_SERVICE="$PRIMARY_SERVICE-update"
  fi
  if [[ -z "$ROLLBACK_SERVICE" ]]; then
    ROLLBACK_SERVICE="$PRIMARY_SERVICE-rollback"
  fi
  if [[ -n "$FINGERPRINT_OUTPUT" ]]; then
    FINGERPRINT_OUTPUT="$(maybe_abs_path "$FINGERPRINT_OUTPUT")"
  fi

  case "$FINGERPRINT_FORMAT" in
    json|raw) ;;
    *) die "--fingerprint-format must be json or raw" ;;
  esac

  if [[ "$FINGERPRINT_ONLY" == "1" && "$PREFLIGHT_ONLY" == "1" ]]; then
    die "--fingerprint-only and --preflight-only cannot be used together"
  fi

  if [[ "$UNINSTALL_MODE" != "1" ]]; then
    if [[ "$PURGE_STATE" == "1" || "$PURGE_ARCHIVES" == "1" ]]; then
      die "--purge-state and --purge-archives require --uninstall"
    fi
  else
    if [[ "$FINGERPRINT_ONLY" == "1" || "$PREFLIGHT_ONLY" == "1" || "$REPAIR_MODE" == "1" ]]; then
      die "--uninstall cannot be combined with --fingerprint-only, --preflight-only, or --repair"
    fi
    if [[ -n "$ARTIFACT_DIR" || -n "$ARTIFACT_PATH" || -n "$LICENSE_PATH" || -n "$LICENSE_LEASE_PATH" || -n "$LICENSE_RENEWAL_STATE_PATH" || -n "$ANCHOR_METADATA_PATH" || -n "$ANCHOR_SO_PATH" || -n "$ARTIFACT_JSON_PATH" || -n "$MANIFEST_PATH" || -n "$SHA256_PATH" || -n "$ARTIFACT_SIGNATURE_PATH" || -n "$ARTIFACT_SIGNING_PUBLIC_KEY_PATH" ]]; then
      die "--uninstall does not accept artifact, license, manifest, or checksum inputs"
    fi
    return 0
  fi

  if [[ -n "$ARTIFACT_DIR" && -n "$ARTIFACT_PATH" ]]; then
    die "use either --artifact-dir or --artifact, not both"
  fi
  if [[ -z "$ARTIFACT_DIR" && -z "$ARTIFACT_PATH" ]]; then
    usage >&2
    die "--artifact-dir or --artifact is required"
  fi

  if [[ -n "$ARTIFACT_DIR" ]]; then
    ARTIFACT_DIR="$(abs_existing_dir "$ARTIFACT_DIR")"
    ARTIFACT_PATH="$(find_artifact_in_dir "$ARTIFACT_DIR")"
    if [[ -z "$LICENSE_PATH" && -f "$ARTIFACT_DIR/license.json" ]]; then
      LICENSE_PATH="$ARTIFACT_DIR/license.json"
    fi
    if [[ -z "$LICENSE_LEASE_PATH" && -f "$ARTIFACT_DIR/license-lease.json" ]]; then
      LICENSE_LEASE_PATH="$ARTIFACT_DIR/license-lease.json"
    fi
    if [[ -z "$LICENSE_RENEWAL_STATE_PATH" && -f "$ARTIFACT_DIR/license-renewal.json" ]]; then
      LICENSE_RENEWAL_STATE_PATH="$ARTIFACT_DIR/license-renewal.json"
    fi
    if [[ -z "$ANCHOR_METADATA_PATH" && -f "$ARTIFACT_DIR/anchor.json" ]]; then
      ANCHOR_METADATA_PATH="$ARTIFACT_DIR/anchor.json"
    fi
    if [[ -z "$ANCHOR_SO_PATH" && -f "$ARTIFACT_DIR/license_anchor.so" ]]; then
      ANCHOR_SO_PATH="$ARTIFACT_DIR/license_anchor.so"
    fi
    if [[ -z "$ARTIFACT_JSON_PATH" && -f "$ARTIFACT_DIR/artifact.json" ]]; then
      ARTIFACT_JSON_PATH="$ARTIFACT_DIR/artifact.json"
    fi
    if [[ -z "$MANIFEST_PATH" && -f "$ARTIFACT_DIR/manifest.json" ]]; then
      MANIFEST_PATH="$ARTIFACT_DIR/manifest.json"
    fi
    if [[ -z "$SHA256_PATH" && -f "$ARTIFACT_DIR/sha256.txt" ]]; then
      SHA256_PATH="$ARTIFACT_DIR/sha256.txt"
    fi
    detect_artifact_signature_inputs "$ARTIFACT_DIR"
  else
    ARTIFACT_PATH="$(abs_existing_file "$ARTIFACT_PATH")"
    local artifact_dirname
    artifact_dirname="$(dirname "$ARTIFACT_PATH")"
    if [[ -z "$LICENSE_PATH" && -f "$artifact_dirname/license.json" ]]; then
      LICENSE_PATH="$artifact_dirname/license.json"
    fi
    if [[ -z "$LICENSE_LEASE_PATH" && -f "$artifact_dirname/license-lease.json" ]]; then
      LICENSE_LEASE_PATH="$artifact_dirname/license-lease.json"
    fi
    if [[ -z "$LICENSE_RENEWAL_STATE_PATH" && -f "$artifact_dirname/license-renewal.json" ]]; then
      LICENSE_RENEWAL_STATE_PATH="$artifact_dirname/license-renewal.json"
    fi
    if [[ -z "$ANCHOR_METADATA_PATH" && -f "$artifact_dirname/anchor.json" ]]; then
      ANCHOR_METADATA_PATH="$artifact_dirname/anchor.json"
    fi
    if [[ -z "$ANCHOR_SO_PATH" && -f "$artifact_dirname/license_anchor.so" ]]; then
      ANCHOR_SO_PATH="$artifact_dirname/license_anchor.so"
    fi
    if [[ -z "$ARTIFACT_JSON_PATH" && -f "$artifact_dirname/artifact.json" ]]; then
      ARTIFACT_JSON_PATH="$artifact_dirname/artifact.json"
    fi
    if [[ -z "$MANIFEST_PATH" && -f "$artifact_dirname/manifest.json" ]]; then
      MANIFEST_PATH="$artifact_dirname/manifest.json"
    fi
    if [[ -z "$SHA256_PATH" && -f "$artifact_dirname/sha256.txt" ]]; then
      SHA256_PATH="$artifact_dirname/sha256.txt"
    fi
    detect_artifact_signature_inputs "$artifact_dirname"
  fi

  ARTIFACT_PATH="$(abs_existing_file "$ARTIFACT_PATH")"
  if [[ -n "$LICENSE_PATH" ]]; then
    LICENSE_PATH="$(abs_existing_file "$LICENSE_PATH")"
  elif [[ "$REPAIR_MODE" == "1" && -f "$STATE_DIR/license.json" ]]; then
    LICENSE_PATH="$(abs_existing_file "$STATE_DIR/license.json")"
  elif [[ "$FINGERPRINT_ONLY" != "1" ]]; then
    die "license.json is required"
  fi
  if [[ -n "$LICENSE_LEASE_PATH" ]]; then
    LICENSE_LEASE_PATH="$(abs_existing_file "$LICENSE_LEASE_PATH")"
  elif [[ "$REPAIR_MODE" == "1" && -f "$STATE_DIR/license-lease.json" ]]; then
    LICENSE_LEASE_PATH="$(abs_existing_file "$STATE_DIR/license-lease.json")"
  fi
  if [[ -n "$LICENSE_RENEWAL_STATE_PATH" ]]; then
    LICENSE_RENEWAL_STATE_PATH="$(abs_existing_file "$LICENSE_RENEWAL_STATE_PATH")"
  elif [[ "$REPAIR_MODE" == "1" && -f "$STATE_DIR/license-renewal.json" ]]; then
    LICENSE_RENEWAL_STATE_PATH="$(abs_existing_file "$STATE_DIR/license-renewal.json")"
  fi
  if [[ -n "$ANCHOR_METADATA_PATH" ]]; then
    ANCHOR_METADATA_PATH="$(abs_existing_file "$ANCHOR_METADATA_PATH")"
  elif [[ "$REPAIR_MODE" == "1" && -f "$STATE_DIR/installed-anchor.json" ]]; then
    ANCHOR_METADATA_PATH="$(abs_existing_file "$STATE_DIR/installed-anchor.json")"
  elif [[ "$REPAIR_MODE" == "1" && -f "$STATE_DIR/current-anchor.json" ]]; then
    ANCHOR_METADATA_PATH="$(abs_existing_file "$STATE_DIR/current-anchor.json")"
  fi
  if [[ -n "$ANCHOR_SO_PATH" ]]; then
    ANCHOR_SO_PATH="$(abs_existing_file "$ANCHOR_SO_PATH")"
  elif [[ "$REPAIR_MODE" == "1" && -e "$STATE_DIR/current_anchor.so" ]]; then
    ANCHOR_SO_PATH="$(abs_existing_file "$STATE_DIR/current_anchor.so")"
  elif [[ "$REPAIR_MODE" == "1" && -e "$STATE_DIR/license_anchor.so" ]]; then
    ANCHOR_SO_PATH="$(abs_existing_file "$STATE_DIR/license_anchor.so")"
  fi
  if [[ -n "$ANCHOR_METADATA_PATH" && -z "$ANCHOR_SO_PATH" ]]; then
    die "--anchor-so is required when --anchor-metadata is provided"
  fi
  if [[ -z "$ANCHOR_METADATA_PATH" && -n "$ANCHOR_SO_PATH" ]]; then
    die "--anchor-metadata is required when --anchor-so is provided"
  fi
  if [[ -n "$ARTIFACT_JSON_PATH" ]]; then
    ARTIFACT_JSON_PATH="$(abs_existing_file "$ARTIFACT_JSON_PATH")"
  fi
  if [[ -n "$MANIFEST_PATH" ]]; then
    MANIFEST_PATH="$(abs_existing_file "$MANIFEST_PATH")"
  fi
  if [[ -n "$SHA256_PATH" ]]; then
    SHA256_PATH="$(abs_existing_file "$SHA256_PATH")"
  elif [[ "$SKIP_CHECKSUM" != "1" ]]; then
    die "sha256.txt is required unless --skip-checksum is passed"
  fi
  if [[ -n "$ARTIFACT_SIGNATURE_PATH" ]]; then
    ARTIFACT_SIGNATURE_PATH="$(abs_existing_file "$ARTIFACT_SIGNATURE_PATH")"
  fi
  if [[ -n "$ARTIFACT_SIGNING_PUBLIC_KEY_PATH" ]]; then
    ARTIFACT_SIGNING_PUBLIC_KEY_PATH="$(abs_existing_file "$ARTIFACT_SIGNING_PUBLIC_KEY_PATH")"
  fi
}

select_services() {
  SERVICES=("$PRIMARY_SERVICE")

  case "$ONVIF_MODE" in
    yes)
      SERVICES+=("$ONVIF_SERVICE")
      ;;
    auto)
      if systemd_available && service_exists "$ONVIF_SERVICE"; then
        SERVICES+=("$ONVIF_SERVICE")
      elif [[ "$UNINSTALL_MODE" == "1" && ( -e "/etc/systemd/system/$ONVIF_SERVICE.service" || -L "/etc/systemd/system/$ONVIF_SERVICE.service" ) ]]; then
        SERVICES+=("$ONVIF_SERVICE")
      fi
      ;;
    no)
      ;;
    *)
      die "invalid ONVIF_MODE: $ONVIF_MODE"
      ;;
  esac
}

prepare_workspace() {
  if is_public_temp_dir "$TMP_DIR"; then
    [[ -d "$TMP_DIR" ]] || install -d -m 1777 "$TMP_DIR"
  else
    install -d -m 0755 "$TMP_DIR"
  fi

  WORK_DIR="$TMP_DIR/sesame-dvr-artifact-$TS"
  STAGE_DIR="$TMP_DIR/sesame-dvr-release-test-$TS"
  BACKUP_DIR="$TMP_DIR/sesame-dvr-install-backup-$TS"
  SMOKE_LOG="$WORK_DIR/smoke.log"

  install -d -m 0755 "$WORK_DIR" "$STAGE_DIR" "$BACKUP_DIR"
  cp "$ARTIFACT_PATH" "$WORK_DIR/"
  if [[ -n "$LICENSE_PATH" ]]; then
    cp "$LICENSE_PATH" "$WORK_DIR/license.json"
  fi
  if [[ -n "$LICENSE_LEASE_PATH" ]]; then
    cp "$LICENSE_LEASE_PATH" "$WORK_DIR/license-lease.json"
  fi
  if [[ -n "$LICENSE_RENEWAL_STATE_PATH" ]]; then
    cp "$LICENSE_RENEWAL_STATE_PATH" "$WORK_DIR/license-renewal.json"
  fi
  if [[ -n "$ANCHOR_METADATA_PATH" ]]; then
    cp "$ANCHOR_METADATA_PATH" "$WORK_DIR/anchor.json"
  fi
  if [[ -n "$ANCHOR_SO_PATH" ]]; then
    cp "$ANCHOR_SO_PATH" "$WORK_DIR/license_anchor.so"
  fi
  if [[ -n "$SHA256_PATH" ]]; then
    cp "$SHA256_PATH" "$WORK_DIR/sha256.txt"
  fi
  if [[ -n "$ARTIFACT_SIGNATURE_PATH" ]]; then
    cp "$ARTIFACT_SIGNATURE_PATH" "$WORK_DIR/$(basename "$ARTIFACT_SIGNATURE_PATH")"
  fi
  if [[ -n "$ARTIFACT_SIGNING_PUBLIC_KEY_PATH" ]]; then
    cp "$ARTIFACT_SIGNING_PUBLIC_KEY_PATH" "$WORK_DIR/release-signing-public.pem"
  fi
  if [[ -n "$ARTIFACT_JSON_PATH" ]]; then
    cp "$ARTIFACT_JSON_PATH" "$WORK_DIR/artifact.json"
  fi
  if [[ -n "$MANIFEST_PATH" ]]; then
    cp "$MANIFEST_PATH" "$WORK_DIR/manifest.json"
  else
    printf '{}\n' > "$WORK_DIR/manifest.json"
  fi

  WORK_ARTIFACT="$WORK_DIR/$(basename "$ARTIFACT_PATH")"
  if [[ -n "$LICENSE_PATH" ]]; then
    WORK_LICENSE="$WORK_DIR/license.json"
  fi
  if [[ -n "$LICENSE_LEASE_PATH" ]]; then
    WORK_LICENSE_LEASE="$WORK_DIR/license-lease.json"
  fi
  if [[ -n "$LICENSE_RENEWAL_STATE_PATH" ]]; then
    WORK_LICENSE_RENEWAL_STATE="$WORK_DIR/license-renewal.json"
  fi
  if [[ -n "$ANCHOR_METADATA_PATH" ]]; then
    WORK_ANCHOR_METADATA="$WORK_DIR/anchor.json"
  fi
  if [[ -n "$ANCHOR_SO_PATH" ]]; then
    WORK_ANCHOR_SO="$WORK_DIR/license_anchor.so"
  fi
  if [[ -n "$ARTIFACT_JSON_PATH" ]]; then
    WORK_ARTIFACT_JSON="$WORK_DIR/artifact.json"
  fi
  if [[ -n "$ARTIFACT_SIGNATURE_PATH" ]]; then
    WORK_ARTIFACT_SIGNATURE="$WORK_DIR/$(basename "$ARTIFACT_SIGNATURE_PATH")"
  fi
  if [[ -n "$ARTIFACT_SIGNING_PUBLIC_KEY_PATH" ]]; then
    WORK_ARTIFACT_SIGNING_PUBLIC_KEY="$WORK_DIR/release-signing-public.pem"
  fi
  WORK_MANIFEST="$WORK_DIR/manifest.json"
  : > "$SMOKE_LOG"
}

prepare_service_tmp_dir() {
  local dir="$1"
  local label="$2"

  if [[ -z "$dir" || "$dir" != /* || "$dir" == "/" ]]; then
    die "refusing to prepare unsafe $label path: ${dir:-<empty>}"
  fi

  if is_public_temp_dir "$dir"; then
    [[ -d "$dir" ]] || install -d -m 1777 "$dir"
    return 0
  fi

  if [[ -e "$dir" && ! -d "$dir" ]]; then
    die "$label path exists but is not a directory: $dir"
  fi

  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$dir"
}

prepare_runtime_tmp_dirs() {
  local archive_tmp_dir="$DVR_ROOT/tmp"

  prepare_service_tmp_dir "$archive_tmp_dir" "archive tmp dir"

  if [[ "$TMP_DIR" != "$archive_tmp_dir" ]]; then
    prepare_service_tmp_dir "$TMP_DIR" "service TMPDIR"
  fi
}

prepare_workspace_permissions() {
  if [[ -n "$WORK_LICENSE" && -f "$WORK_LICENSE" ]]; then
    chown "root:$SERVICE_GROUP" "$WORK_LICENSE" 2>/dev/null || true
    chmod 0640 "$WORK_LICENSE"
  fi
  if [[ -n "$WORK_LICENSE_LEASE" && -f "$WORK_LICENSE_LEASE" ]]; then
    chown "root:$SERVICE_GROUP" "$WORK_LICENSE_LEASE" 2>/dev/null || true
    chmod 0640 "$WORK_LICENSE_LEASE"
  fi
  if [[ -n "$WORK_LICENSE_RENEWAL_STATE" && -f "$WORK_LICENSE_RENEWAL_STATE" ]]; then
    chown "root:$SERVICE_GROUP" "$WORK_LICENSE_RENEWAL_STATE" 2>/dev/null || true
    chmod 0640 "$WORK_LICENSE_RENEWAL_STATE"
  fi
  if [[ -n "$WORK_ANCHOR_METADATA" && -f "$WORK_ANCHOR_METADATA" ]]; then
    chown "root:$SERVICE_GROUP" "$WORK_ANCHOR_METADATA" 2>/dev/null || true
    chmod 0640 "$WORK_ANCHOR_METADATA"
  fi
  if [[ -n "$WORK_ANCHOR_SO" && -f "$WORK_ANCHOR_SO" ]]; then
    chown "root:$SERVICE_GROUP" "$WORK_ANCHOR_SO" 2>/dev/null || true
    chmod 0750 "$WORK_ANCHOR_SO"
  fi
}

load_artifact_contract() {
  EXPECTED_BUILD_ID=""
  EXPECTED_SOURCE_COMMIT=""
  EXPECTED_NIF_SHA=""

  local output=""

  if [[ -n "$WORK_ARTIFACT_JSON" && -f "$WORK_ARTIFACT_JSON" ]]; then
    need_cmd python3
    log "checking artifact contract"
    if ! output="$(
      WORK_ARTIFACT="$WORK_ARTIFACT" \
      WORK_LICENSE="${WORK_LICENSE:-}" \
      FINGERPRINT_ONLY="$FINGERPRINT_ONLY" \
      python3 - "$WORK_ARTIFACT_JSON" <<'PY'
import hashlib
import json
import os
import sys
from pathlib import Path

contract_path = Path(sys.argv[1])
contract = json.loads(contract_path.read_text())
artifact_path = Path(os.environ["WORK_ARTIFACT"])
license_path = Path(os.environ["WORK_LICENSE"]) if os.environ.get("WORK_LICENSE") else None
fingerprint_only = os.environ.get("FINGERPRINT_ONLY") == "1"

def fail(message):
    print(f"artifact contract error: {message}", file=sys.stderr)
    sys.exit(1)

if contract.get("schema") != "sesame-dvr-artifact-v1":
    fail(f"unsupported schema {contract.get('schema')!r}")
if contract.get("contractVersion") != 1:
    fail(f"unsupported contractVersion {contract.get('contractVersion')!r}")
if contract.get("mode") != "protected" or contract.get("protected") is not True:
    fail("contract is not a protected artifact")

files = contract.get("files") or {}
artifact = files.get("artifact") or {}
declared_artifact = artifact.get("path")
if not declared_artifact:
    fail("files.artifact.path is missing")
declared_artifact_path = Path(declared_artifact)
if declared_artifact_path.is_absolute() or ".." in declared_artifact_path.parts:
    fail(f"unsafe files.artifact.path {declared_artifact!r}")
if declared_artifact_path.name != artifact_path.name:
    fail(f"artifact filename mismatch expected={declared_artifact_path.name} actual={artifact_path.name}")

expected_sha = artifact.get("sha256")
if expected_sha:
    actual_sha = hashlib.sha256(artifact_path.read_bytes()).hexdigest()
    if actual_sha != expected_sha:
        fail(f"artifact sha256 mismatch expected={expected_sha} actual={actual_sha}")

expected_bytes = artifact.get("bytes")
if expected_bytes is not None and int(expected_bytes) != artifact_path.stat().st_size:
    fail(f"artifact size mismatch expected={expected_bytes} actual={artifact_path.stat().st_size}")

signature = artifact.get("signature")
if not isinstance(signature, dict):
    signature = files.get("artifactSignature")
if isinstance(signature, dict) and signature.get("required") is True:
    print("signature_required=1")

target = contract.get("target") or {}
target_os = target.get("os")
target_arch = target.get("arch")
if target_os and target_os != "linux":
    fail(f"unsupported target os {target_os!r}")
if target_arch and target_arch not in {"amd64", "x86_64"}:
    fail(f"unsupported target arch {target_arch!r}")

license_file = files.get("license") or {}
if license_file.get("required", True) and not fingerprint_only:
    if license_path is None or not license_path.exists():
        fail("required license file is missing")

source = contract.get("source") or {}
source_commit = source.get("commit") or ""
build_id = contract.get("buildId") or ""

nif_sha = ""
for nif in ((contract.get("runtime") or {}).get("requiredNifs") or []):
    if nif.get("name") == "sesame_dvr_native.so":
        nif_sha = nif.get("sha256") or ""
        break

install = contract.get("install") or {}
smoke = install.get("smoke") or {}
smoke_allow_ffmpeg_cli = smoke.get("allowFfmpegCli")
if smoke_allow_ffmpeg_cli is None:
    smoke_allow_ffmpeg_cli = smoke.get("allowFfmpegCliProcesses")

print(f"build_id={build_id}")
print(f"source_commit={source_commit}")
print(f"nif_sha={nif_sha}")
print(f"target_arch={target_arch or ''}")
if smoke_allow_ffmpeg_cli is True:
    print("smoke_allow_ffmpeg_cli=1")

anchor = ((contract.get("runtime") or {}).get("anchor") or contract.get("anchor") or {})
if isinstance(anchor, dict) and anchor.get("required") is True:
    print("anchor_required=1")
PY
    )"; then
      die "artifact.json validation failed"
    fi
  elif [[ -s "$WORK_MANIFEST" ]] && command -v python3 >/dev/null 2>&1; then
    if ! output="$(python3 - "$WORK_MANIFEST" <<'PY'
import json
import sys
from pathlib import Path

try:
    manifest = json.loads(Path(sys.argv[1]).read_text())
except Exception:
    manifest = {}

print(f"build_id={manifest.get('buildId') or ''}")
print(f"source_commit={manifest.get('sourceCommit') or ''}")
print(f"nif_sha={manifest.get('sesameDvrNativeSha256') or manifest.get('ffmpegIngestNifSha256') or ''}")
PY
    )"; then
      output=""
    fi
  fi

  if [[ -n "$output" ]]; then
    local key value
    while IFS='=' read -r key value; do
      case "$key" in
        build_id)
          EXPECTED_BUILD_ID="$value"
          ;;
        source_commit)
          EXPECTED_SOURCE_COMMIT="$value"
          ;;
        nif_sha)
          EXPECTED_NIF_SHA="$value"
          ;;
        target_arch)
          case "$value" in
            x86_64) EXPECTED_TARGET_ARCH="amd64" ;;
            *) EXPECTED_TARGET_ARCH="$value" ;;
          esac
          ;;
        smoke_allow_ffmpeg_cli)
          if [[ "$value" == "1" ]]; then
            if unsafe_installer_flags_allowed; then
              ALLOW_FFMPEG_CLI=1
            else
              warn "ignoring artifact smoke allowFfmpegCli policy without SESAME_DVR_ALLOW_UNSAFE_INSTALLER_FLAGS=1"
            fi
          fi
          ;;
        signature_required)
          if [[ "$value" == "1" ]]; then
            EXPECTED_ARTIFACT_SIGNATURE_REQUIRED=1
            REQUIRE_ARTIFACT_SIGNATURE=1
          fi
          ;;
        anchor_required)
          if [[ "$value" == "1" ]]; then
            EXPECTED_ANCHOR_REQUIRED=1
          fi
          ;;
      esac
    done <<< "$output"
  fi

  if [[ -n "$EXPECTED_BUILD_ID" ]]; then
    log "expected build id: $EXPECTED_BUILD_ID"
  fi
  if [[ -n "$EXPECTED_SOURCE_COMMIT" ]]; then
    log "expected source commit: $EXPECTED_SOURCE_COMMIT"
  fi
  if [[ -n "$EXPECTED_NIF_SHA" ]]; then
    log "expected native NIF sha256: $EXPECTED_NIF_SHA"
  fi
  if [[ -n "$EXPECTED_TARGET_ARCH" ]]; then
    log "expected target arch: $EXPECTED_TARGET_ARCH"
    if [[ "$EXPECTED_TARGET_ARCH" != "$(host_arch)" ]]; then
      die "artifact target arch $EXPECTED_TARGET_ARCH does not match host arch $(host_arch)"
    fi
  fi
  if [[ "$EXPECTED_ARTIFACT_SIGNATURE_REQUIRED" == "1" ]]; then
    log "artifact contract requires detached package signature verification"
  fi
}

validate_anchor_inputs() {
  EXPECTED_ANCHOR_ID=""
  EXPECTED_ANCHOR_SHA=""
  EXPECTED_ANCHOR_KEY_SHA=""
  EXPECTED_ANCHOR_ABI=""

  if [[ "$FINGERPRINT_ONLY" == "1" ]]; then
    return 0
  fi

  if [[ "$EXPECTED_ANCHOR_REQUIRED" == "1" && ( -z "$WORK_ANCHOR_METADATA" || -z "$WORK_ANCHOR_SO" ) ]]; then
    die "artifact requires per-instance license anchor, but anchor metadata or license_anchor.so is missing"
  fi

  if [[ -z "$WORK_ANCHOR_METADATA" && -z "$WORK_ANCHOR_SO" ]]; then
    return 0
  fi

  need_cmd python3
  local output=""
  if ! output="$(EXPECTED_ANCHOR_REQUIRED="$EXPECTED_ANCHOR_REQUIRED" python3 - "$WORK_ANCHOR_METADATA" "$WORK_ANCHOR_SO" <<'PY'
import hashlib
import json
import os
import re
import sys
from pathlib import Path

metadata_path = Path(sys.argv[1])
anchor_path = Path(sys.argv[2])
anchor_required = os.environ.get("EXPECTED_ANCHOR_REQUIRED") == "1"

def fail(message):
    raise SystemExit(f"anchor validation failed: {message}")

try:
    metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
except Exception as exc:
    fail(f"metadata is not valid JSON: {exc}")

if not isinstance(metadata, dict):
    fail("metadata must be a JSON object")

anchor_id = metadata.get("anchorId") or metadata.get("id")
if not isinstance(anchor_id, str) or not re.fullmatch(r"[A-Za-z0-9_.-]{3,160}", anchor_id):
    fail(f"invalid anchorId: {anchor_id!r}")

if not anchor_path.is_file():
    fail(f"license_anchor.so is missing: {anchor_path}")

expected_sha = metadata.get("sha256")
actual_sha = hashlib.sha256(anchor_path.read_bytes()).hexdigest()
if isinstance(expected_sha, str) and expected_sha and expected_sha.lower() != actual_sha:
    fail(f"sha256 mismatch expected={expected_sha} actual={actual_sha}")
if expected_sha in (None, ""):
    expected_sha = actual_sha
if not isinstance(expected_sha, str) or not re.fullmatch(r"[0-9a-fA-F]{64}", expected_sha):
    fail(f"invalid sha256: {expected_sha!r}")

anchor_key_sha256 = metadata.get("anchorKeySha256")
if anchor_key_sha256 in (None, ""):
    anchor_key_sha256 = ""
elif not isinstance(anchor_key_sha256, str) or not re.fullmatch(r"[0-9a-fA-F]{64}", anchor_key_sha256):
    fail(f"invalid anchorKeySha256: {anchor_key_sha256!r}")
if anchor_required and not anchor_key_sha256:
    fail("anchorKeySha256 is required when artifact requires anchor")

abi_version = metadata.get("abiVersion") or metadata.get("anchorAbi") or metadata.get("abi")
if abi_version in (None, ""):
    abi_version = ""
else:
    try:
        abi_version = str(int(abi_version))
    except Exception:
        fail(f"invalid abiVersion: {abi_version!r}")
    if int(abi_version) <= 0:
        fail(f"invalid abiVersion: {abi_version!r}")
if anchor_required and not abi_version:
    fail("abiVersion is required when artifact requires anchor")

status = metadata.get("artifactStatus")
if status not in (None, "", "ready"):
    fail(f"artifactStatus is {status!r}, expected 'ready'")

print(f"anchor_id={anchor_id}")
print(f"anchor_sha={expected_sha.lower()}")
print(f"anchor_key_sha={anchor_key_sha256.lower()}")
print(f"anchor_abi={abi_version}")
PY
  )"; then
    die "anchor validation failed"
  fi

  local key value
  while IFS='=' read -r key value; do
    case "$key" in
      anchor_id)
        EXPECTED_ANCHOR_ID="$value"
        ;;
      anchor_sha)
        EXPECTED_ANCHOR_SHA="$value"
        ;;
      anchor_key_sha)
        EXPECTED_ANCHOR_KEY_SHA="$value"
        ;;
      anchor_abi)
        EXPECTED_ANCHOR_ABI="$value"
        ;;
    esac
  done <<< "$output"

  if command -v file >/dev/null 2>&1; then
    file "$WORK_ANCHOR_SO" | grep -Eq "$(nif_file_pattern)" ||
      die "license_anchor.so target architecture does not match expected target"
  fi

  log "expected license anchor: id=${EXPECTED_ANCHOR_ID:-unknown} abi=${EXPECTED_ANCHOR_ABI:-unknown} sha256=${EXPECTED_ANCHOR_SHA:-unknown}"
}

verify_checksum() {
  if [[ "$SKIP_CHECKSUM" == "1" ]]; then
    warn "checksum verification skipped"
    return 0
  fi

  log "checking artifact checksum"
  (cd "$WORK_DIR" && sha256sum -c sha256.txt >&2)
}

public_key_is_ed25519() {
  local key="$1"
  openssl pkey -pubin -in "$key" -text -noout 2>/dev/null |
    grep -Eiq 'ED25519|ED25519 Public-Key'
}

verify_artifact_signature() {
  if [[ -z "$WORK_ARTIFACT_SIGNATURE" && -z "$WORK_ARTIFACT_SIGNING_PUBLIC_KEY" ]]; then
    if [[ "$REQUIRE_ARTIFACT_SIGNATURE" == "1" ]]; then
      die "artifact signature is required but signature/public key files are missing"
    fi
    return 0
  fi

  if [[ -z "$WORK_ARTIFACT_SIGNATURE" || ! -f "$WORK_ARTIFACT_SIGNATURE" ]]; then
    die "artifact signature public key is configured but signature file is missing"
  fi
  if [[ -z "$WORK_ARTIFACT_SIGNING_PUBLIC_KEY" || ! -f "$WORK_ARTIFACT_SIGNING_PUBLIC_KEY" ]]; then
    die "artifact signature is present but release-signing public key is missing"
  fi

  need_cmd openssl
  log "checking artifact detached signature"

  if public_key_is_ed25519 "$WORK_ARTIFACT_SIGNING_PUBLIC_KEY"; then
    openssl pkeyutl \
      -verify \
      -rawin \
      -pubin \
      -inkey "$WORK_ARTIFACT_SIGNING_PUBLIC_KEY" \
      -sigfile "$WORK_ARTIFACT_SIGNATURE" \
      -in "$WORK_ARTIFACT" >/dev/null
  else
    openssl dgst \
      -sha256 \
      -verify "$WORK_ARTIFACT_SIGNING_PUBLIC_KEY" \
      -signature "$WORK_ARTIFACT_SIGNATURE" \
      "$WORK_ARTIFACT" >/dev/null
  fi
}

artifact_archive_format() {
  case "$WORK_ARTIFACT" in
    *.tar.zst|*.tzst)
      printf '%s\n' "tar.zst"
      ;;
    *.tar.gz|*.tgz)
      printf '%s\n' "tar.gz"
      ;;
    *)
      python3 - "$WORK_ARTIFACT_JSON" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
try:
    contract = json.loads(path.read_text())
except Exception:
    contract = {}
artifact = (contract.get("files") or {}).get("artifact") or {}
print(artifact.get("format") or "")
PY
      ;;
  esac
}

need_artifact_decompressor() {
  case "$(artifact_archive_format)" in
    tar.gz)
      need_cmd gzip
      ;;
    tar.zst)
      need_cmd zstd
      ;;
    *)
      die "unsupported artifact archive format for $(basename "$WORK_ARTIFACT")"
      ;;
  esac
}

artifact_tar_list() {
  case "$(artifact_archive_format)" in
    tar.gz)
      tar -tzf "$WORK_ARTIFACT"
      ;;
    tar.zst)
      zstd -dc "$WORK_ARTIFACT" | tar -tf -
      ;;
    *)
      die "unsupported artifact archive format for $(basename "$WORK_ARTIFACT")"
      ;;
  esac
}

artifact_tar_extract() {
  local dest="$1"
  case "$(artifact_archive_format)" in
    tar.gz)
      tar -xzf "$WORK_ARTIFACT" -C "$dest"
      ;;
    tar.zst)
      zstd -dc "$WORK_ARTIFACT" | tar -xf - -C "$dest"
      ;;
    *)
      die "unsupported artifact archive format for $(basename "$WORK_ARTIFACT")"
      ;;
  esac
}

check_archive_contents() {
  log "checking artifact contents"
  local listing="$WORK_DIR/archive-members.txt"
  artifact_tar_list > "$listing"

  if grep -E '(^sesame_dvr/(mix\.exs|native|test|docs|\.git)|\.(ex|exs|rs)$|Cargo\.(toml|lock)$)' "$listing" >/dev/null; then
    grep -E '(^sesame_dvr/(mix\.exs|native|test|docs|\.git)|\.(ex|exs|rs)$|Cargo\.(toml|lock)$)' "$listing" >&2
    die "artifact contains source/build files"
  fi

  if grep -E '(^__MACOSX/|(^|/)\._)' "$listing" >/dev/null; then
    die "artifact contains macOS metadata files"
  fi
}

release_root() {
  if [[ -x "$STAGE_DIR/sesame_dvr/bin/sesame_dvr" ]]; then
    printf '%s\n' "$STAGE_DIR/sesame_dvr"
    return 0
  fi

  mapfile -t roots < <(find "$STAGE_DIR" -mindepth 1 -maxdepth 4 -type f -path '*/bin/sesame_dvr' -perm -111 -print | sort)
  if [[ "${#roots[@]}" -eq 1 ]]; then
    dirname "$(dirname "${roots[0]}")"
    return 0
  fi

  die "could not find release root with bin/sesame_dvr in $STAGE_DIR"
}

unpack_artifact() {
  log "unpacking artifact"
  artifact_tar_extract "$STAGE_DIR"
}

as_service_user() {
  local service_uid current_uid
  service_uid="$(id -u "$SERVICE_USER")"
  current_uid="$(id -u)"

  if [[ "$current_uid" == "$service_uid" ]]; then
    "$@"
    return $?
  fi

  if command -v runuser >/dev/null 2>&1; then
    runuser -u "$SERVICE_USER" -- "$@"
    return $?
  fi

  die "runuser is required to run release eval as $SERVICE_USER"
}

run_fingerprint_eval() {
  local root="$1"
  local format="$2"
  local output_file="$3"

  (
    cd "$root"
    as_service_user env \
      SESAME_DVR_LICENSE_REQUIRED=false \
      SESAME_DVR_PROTECTED_RUNTIME=true \
      SESAME_DVR_VERSION_INFO_REQUIRED=true \
      SESAME_DVR_FINGERPRINT_FORMAT="$format" \
      SESAME_DVR_CONFIG_PATH="$CONFIG_PATH" \
      SESAME_DVR_STATE_DIR="$STATE_DIR" \
      TMPDIR="$TMP_DIR" \
      RELEASE_TMP="$TMP_DIR/sesame-dvr-release-tmp-fingerprint-$TS-$format" \
      ERL_CRASH_DUMP=/dev/null \
      ERL_AFLAGS="+sbwt none +sbwtdcpu none +sbwtdio none" \
      "$root/bin/sesame_dvr" eval "
        snapshot = SesameDvr.HostFingerprint.snapshot()
        output =
          case System.fetch_env!(\"SESAME_DVR_FINGERPRINT_FORMAT\") do
            \"raw\" ->
              snapshot[\"fingerprint\"] <> \"\\n\"

            \"json\" ->
              Jason.encode!(
                %{
                  \"mode\" => \"fingerprint-only\",
                  \"generatedAt\" => DateTime.utc_now() |> DateTime.to_iso8601(),
                  \"version\" => SesameDvr.Version.info(),
                  \"fingerprint\" => snapshot[\"fingerprint\"],
                  \"snapshot\" => snapshot
                },
                pretty: true
              ) <> \"\\n\"
          end

        IO.write(output)
      "
  ) > "$output_file"
}

normalize_fingerprint_output() {
  python3 - "$1" "$2" "$3" <<'PY'
import json
import re
import sys
from pathlib import Path

input_path = Path(sys.argv[1])
output_path = Path(sys.argv[2])
output_format = sys.argv[3]

text = input_path.read_text(encoding="utf-8", errors="replace")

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

def json_candidates(value):
    stripped = value.strip()
    if not stripped:
        return
    yield stripped
    start = stripped.find("{")
    end = stripped.rfind("}")
    if start >= 0 and end > start:
        yield stripped[start : end + 1]

def fingerprint_from_text(value):
    for candidate in json_candidates(value) or []:
        try:
            doc = json.loads(candidate)
        except Exception:
            continue
        fingerprint = fingerprint_from_doc(doc)
        if fingerprint:
            return doc, fingerprint

    match = re.search(r'"fingerprint"\s*:\s*"([0-9a-fA-F]{64})"', value)
    if match:
        return None, match.group(1).lower()

    match = re.search(r"(?m)^\s*([0-9a-fA-F]{64})\s*$", value)
    if match:
        return None, match.group(1).lower()

    return None, None

doc, fingerprint = fingerprint_from_text(text)
if not fingerprint:
    raise SystemExit(
        f"fingerprint-only output does not contain a fingerprint; first bytes={text[:300]!r}"
    )

output_path.parent.mkdir(parents=True, exist_ok=True)

if output_format == "raw":
    output_path.write_text(fingerprint + "\n", encoding="utf-8")
elif output_format == "json":
    if not isinstance(doc, dict):
        doc = {
            "mode": "fingerprint-only",
            "fingerprint": fingerprint,
            "snapshot": {"fingerprint": fingerprint},
        }
    elif not isinstance(doc.get("fingerprint"), str) or not doc.get("fingerprint", "").strip():
        doc = dict(doc)
        doc["fingerprint"] = fingerprint

    output_path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
else:
    raise SystemExit(f"unsupported fingerprint format: {output_format}")
PY
}

fingerprint_only() {
  local root
  root="$(release_root)"

  local output_file="$WORK_DIR/fingerprint-output"
  local normalized_file="$WORK_DIR/fingerprint-normalized-output"

  log "collecting host fingerprint"
  run_fingerprint_eval "$root" "$FINGERPRINT_FORMAT" "$output_file"

  if ! normalize_fingerprint_output "$output_file" "$normalized_file" "$FINGERPRINT_FORMAT"; then
    if [[ "$FINGERPRINT_FORMAT" == "json" ]]; then
      local raw_output_file="$WORK_DIR/fingerprint-raw-output"
      warn "fingerprint JSON output was invalid; retrying fingerprint collection in raw mode"
      run_fingerprint_eval "$root" "raw" "$raw_output_file"
      normalize_fingerprint_output "$raw_output_file" "$normalized_file" "$FINGERPRINT_FORMAT"
    else
      die "fingerprint-only output was invalid"
    fi
  fi

  cat "$normalized_file"

  if [[ -n "$FINGERPRINT_OUTPUT" ]]; then
    install -D -m 0644 "$normalized_file" "$FINGERPRINT_OUTPUT"
    log "wrote fingerprint output to $FINGERPRINT_OUTPUT"
  fi
}

unpack_and_preflight() {
  unpack_artifact

  local root
  root="$(release_root)"

  mapfile -t nifs < <(find "$root" -path '*/priv/native/sesame_dvr_native.so' -type f -print | sort)
  if [[ "${#nifs[@]}" -eq 0 ]]; then
    die "sesame_dvr_native.so is missing from release"
  fi

  if ! file "${nifs[0]}" | grep -Eq "$(nif_file_pattern)"; then
    file "${nifs[0]}" >&2 || true
    die "sesame_dvr_native.so is not a linux ${EXPECTED_TARGET_ARCH:-$(host_arch)} NIF"
  fi

  if [[ -n "$EXPECTED_NIF_SHA" ]]; then
    local actual_nif_sha
    actual_nif_sha="$(sha256sum "${nifs[0]}" | awk '{print $1}')"
    if [[ "$actual_nif_sha" != "$EXPECTED_NIF_SHA" ]]; then
      die "sesame_dvr_native.so sha256 mismatch expected=$EXPECTED_NIF_SHA actual=$actual_nif_sha"
    fi
  fi

  log "running release preflight eval"
  (
    cd "$root"
    as_service_user env \
      SESAME_DVR_LICENSE_REQUIRED=true \
      SESAME_DVR_PROTECTED_RUNTIME=true \
      SESAME_DVR_VERSION_INFO_REQUIRED=true \
      SESAME_DVR_LICENSE_PATH="$WORK_LICENSE" \
      SESAME_DVR_EXPECTED_SOURCE_COMMIT="$EXPECTED_SOURCE_COMMIT" \
      SESAME_DVR_ANCHOR_PATH="${WORK_ANCHOR_SO:-}" \
      SESAME_DVR_EXPECTED_ANCHOR_SHA="$EXPECTED_ANCHOR_SHA" \
      SESAME_DVR_EXPECTED_ANCHOR_KEY_SHA="$EXPECTED_ANCHOR_KEY_SHA" \
      SESAME_DVR_EXPECTED_ANCHOR_ABI="$EXPECTED_ANCHOR_ABI" \
      SESAME_DVR_EXPECTED_ANCHOR_ID="$EXPECTED_ANCHOR_ID" \
      SESAME_DVR_CONFIG_PATH="$CONFIG_PATH" \
      SESAME_DVR_STATE_DIR="$STATE_DIR" \
      TMPDIR="$TMP_DIR" \
      RELEASE_TMP="$TMP_DIR/sesame-dvr-release-tmp-preflight-$TS" \
      ERL_CRASH_DUMP=/dev/null \
      ERL_AFLAGS="+sbwt none +sbwtdcpu none +sbwtdio none" \
      "$root/bin/sesame_dvr" eval '
        license_path = System.fetch_env!("SESAME_DVR_LICENSE_PATH")
        license = SesameDvr.License.verify_file(license_path)
        nif = SesameDvr.Native.FFmpegIngest.version()
        version = SesameDvr.Version.info()
        anchor_path = System.get_env("SESAME_DVR_ANCHOR_PATH", "")
        expected_anchor_sha = System.get_env("SESAME_DVR_EXPECTED_ANCHOR_SHA", "")
        expected_anchor_key_sha = System.get_env("SESAME_DVR_EXPECTED_ANCHOR_KEY_SHA", "")
        expected_anchor_abi = System.get_env("SESAME_DVR_EXPECTED_ANCHOR_ABI", "")
        expected_anchor_id = System.get_env("SESAME_DVR_EXPECTED_ANCHOR_ID", "")
        expected_commit = System.get_env("SESAME_DVR_EXPECTED_SOURCE_COMMIT", "")
        actual_commit =
          version[:commitSha] ||
            version["commitSha"] ||
            version[:commit_sha] ||
            version["commit_sha"] ||
            version[:commit] ||
            version["commit"]

        anchor =
          if anchor_path != "" do
            case SesameDvr.Native.FFmpegIngest.anchor_load(
                   anchor_path,
                   expected_anchor_sha,
                   expected_anchor_key_sha
                 ) do
              :ok -> :ok
              {:error, reason} -> raise "license anchor load failed: #{inspect(reason)}"
            end

            status = SesameDvr.Native.FFmpegIngest.anchor_status()

            unless status[:loaded] == true and status[:valid] == true do
              raise "license anchor status is not valid: #{inspect(status)}"
            end

            if expected_anchor_abi != "" and to_string(status[:abiVersion]) != expected_anchor_abi do
              raise "license anchor ABI mismatch for #{expected_anchor_id}: expected #{expected_anchor_abi}, got #{inspect(status[:abiVersion])}"
            end

            status
          else
            :not_configured
          end

        IO.inspect(%{license: license, nif: nif, version: version, anchor: anchor}, label: "sesame_dvr_preflight")

        case license do
          {:ok, _} -> :ok
          {:error, reason} -> raise "license verification failed: #{inspect(reason)}"
        end

        unless is_binary(nif) and byte_size(nif) > 0 do
          raise "NIF version is empty: #{inspect(nif)}"
        end

        if expected_commit != "" and actual_commit != expected_commit do
          raise "version commit mismatch: expected #{expected_commit}, got #{inspect(actual_commit)}"
        end
      '
  )
}

ensure_user_group() {
  if ! getent group "$SERVICE_GROUP" >/dev/null; then
    groupadd --system "$SERVICE_GROUP"
  fi

  if ! id -u "$SERVICE_USER" >/dev/null 2>&1; then
    useradd --system \
      --gid "$SERVICE_GROUP" \
      --home-dir "$STATE_DIR" \
      --shell /usr/sbin/nologin \
      "$SERVICE_USER"
  fi
}

backup_state_file() {
  local source="$1"
  local name="$2"
  local dest="$BACKUP_DIR/state/$name"

  rm -f "$dest" "$dest.missing"
  if [[ -e "$source" ]]; then
    install -d -m 0755 "$(dirname "$dest")"
    # License anchors are stored as relative symlinks into $STATE_DIR/anchors.
    # Backups must contain the target contents, otherwise rollback sees a
    # broken symlink and leaves the failed build anchor active.
    cp -aL "$source" "$dest"
  else
    install -d -m 0755 "$(dirname "$dest")"
    : > "$dest.missing"
  fi
}

restore_state_file() {
  local name="$1"
  local target="$2"
  local source="$BACKUP_DIR/state/$name"

  if [[ -e "$source" ]]; then
    install -d -m 0755 "$(dirname "$target")"
    rm -rf "$target"
    cp -a "$source" "$target"
  elif [[ -e "$source.missing" ]]; then
    rm -f "$target"
  fi
}

backup_systemd_unit() {
  local service="$1"
  local dest="$BACKUP_DIR/systemd/$service.service"
  local source

  install -d -m 0755 "$BACKUP_DIR/systemd"
  rm -f "$dest" "$dest.missing"

  source="$(systemd_unit_property "$service" "FragmentPath")"
  if [[ -n "$source" && -f "$source" ]]; then
    cp -a "$source" "$dest"
  else
    : > "$dest.missing"
  fi
}

restore_systemd_unit() {
  local service="$1"
  local target="/etc/systemd/system/$service.service"
  local source="$BACKUP_DIR/systemd/$service.service"

  if [[ -e "$source" ]]; then
    cp -a "$source" "$target"
  elif [[ -e "$source.missing" ]]; then
    rm -f "$target"
  fi
}

capture_previous_release() {
  PREVIOUS_RELEASE_ID=""
  PREVIOUS_RELEASE_DIR=""

  local current_link="$INSTALL_DIR/current"
  [[ -L "$current_link" ]] || return 0

  local resolved
  resolved="$(readlink -f "$current_link" 2>/dev/null || true)"
  [[ -n "$resolved" && -d "$resolved" ]] || return 0

  case "$resolved" in
    "$INSTALL_DIR/releases/"*)
      PREVIOUS_RELEASE_DIR="$resolved"
      PREVIOUS_RELEASE_ID="$(basename "$resolved")"
      ;;
  esac
}

backup_current_install() {
  log "creating backup at $BACKUP_DIR"
  capture_previous_release
  if [[ -e "$INSTALL_DIR" ]]; then
    cp -a "$INSTALL_DIR" "$BACKUP_DIR/opt-sesame-dvr"
  fi

  install -d -m 0755 "$BACKUP_DIR/state"
  if systemd_available; then
    local service
    for service in "${SERVICES[@]}"; do
      backup_systemd_unit "$service"
    done
  fi

  backup_state_file "$STATE_DIR/license.json" "license.json"
  backup_state_file "$STATE_DIR/license-lease.json" "license-lease.json"
  backup_state_file "$STATE_DIR/license-renewal.json" "license-renewal.json"
  backup_state_file "$STATE_DIR/installed-anchor.json" "installed-anchor.json"
  backup_state_file "$STATE_DIR/current-anchor.json" "current-anchor.json"
  backup_state_file "$STATE_DIR/current_anchor.so" "current_anchor.so"
  backup_state_file "$STATE_DIR/license_anchor.so" "license_anchor.so"
  backup_state_file "$STATE_DIR/anchors/current.json" "anchors-current.json"
  backup_state_file "$CONFIG_PATH" "config.json"
  backup_state_file "$ENV_FILE" "sesame-dvr.env"
  backup_state_file "$STATE_DIR/installed-artifact-manifest.json" "installed-artifact-manifest.json"
  backup_state_file "$STATE_DIR/installed-artifact-contract.json" "installed-artifact-contract.json"
}

stop_services() {
  if [[ "$SKIP_START" == "1" ]]; then
    return 0
  fi

  systemd_available || die "systemd is not available; pass --skip-start to install files only"

  local service
  for ((idx=${#SERVICES[@]}-1; idx>=0; idx--)); do
    service="${SERVICES[$idx]}"
    if service_exists "$service"; then
      log "stopping $service"
      systemctl stop "$service" 2>/dev/null || true
    fi
  done
}

runtime_install_dir() {
  printf '%s/current\n' "$INSTALL_DIR"
}

release_install_id() {
  local raw="${EXPECTED_BUILD_ID:-${EXPECTED_SOURCE_COMMIT:-$TS}}"
  local id

  id="$(printf '%s' "$raw" | tr -c 'A-Za-z0-9_.-' '-')"
  while [[ "$id" == -* ]]; do
    id="${id#-}"
  done
  while [[ "$id" == *- ]]; do
    id="${id%-}"
  done

  if [[ -z "$id" || "$id" == "." || "$id" == ".." ]]; then
    id="$TS"
  fi

  printf '%s\n' "$id"
}

legacy_install_layout() {
  [[ -e "$INSTALL_DIR" ]] || return 1

  if [[ -L "$INSTALL_DIR" || ! -d "$INSTALL_DIR" ]]; then
    return 0
  fi

  if [[ -e "$INSTALL_DIR/current" ]]; then
    return 1
  fi

  [[ -x "$INSTALL_DIR/bin/sesame_dvr" ]]
}

install_release_files() {
  local root
  root="$(release_root)"

  local parent basename releases_dir release_id target_release_dir release_base
  parent="$(dirname "$INSTALL_DIR")"
  basename="$(basename "$INSTALL_DIR")"
  release_id="$(release_install_id)"
  releases_dir="$INSTALL_DIR/releases"
  target_release_dir="$releases_dir/$release_id"

  if [[ -e "$target_release_dir" || -L "$target_release_dir" ]]; then
    log "release $release_id already exists; installing a timestamped copy"
    release_base="$release_id"
    release_id="$release_base-$TS"
    target_release_dir="$releases_dir/$release_id"
    if [[ -e "$target_release_dir" || -L "$target_release_dir" ]]; then
      release_id="$release_base-$TS-$$"
      target_release_dir="$releases_dir/$release_id"
    fi
  fi

  NEW_INSTALL_DIR="$releases_dir/.${release_id}.new-$TS"
  OLD_INSTALL_DIR="$parent/.${basename}.old-$TS"
  INSTALLED_RELEASE_ID="$release_id"
  INSTALLED_RELEASE_DIR="$target_release_dir"

  install -d -m 0755 "$parent"
  rm -rf "$NEW_INSTALL_DIR" "$OLD_INSTALL_DIR"

  if legacy_install_layout; then
    log "migrating legacy install layout at $INSTALL_DIR to versioned releases"
    mv "$INSTALL_DIR" "$OLD_INSTALL_DIR"
  fi

  install -d -o root -g root -m 0755 "$INSTALL_DIR"
  install -d -o root -g root -m 0755 "$releases_dir"
  install -d -o root -g root -m 0755 "$NEW_INSTALL_DIR"
  cp -a "$root/." "$NEW_INSTALL_DIR/"

  SWITCH_STARTED=1

  if [[ -e "$target_release_dir" || -L "$target_release_dir" ]]; then
    die "target release already exists after collision handling: $target_release_dir"
  fi

  mv "$NEW_INSTALL_DIR" "$target_release_dir"

  if [[ -e "$INSTALL_DIR/current" && ! -L "$INSTALL_DIR/current" ]]; then
    rm -rf "$INSTALL_DIR/current"
  fi

  ln -sfn "releases/$release_id" "$INSTALL_DIR/current"
  rm -rf "$INSTALL_DIR/bin"
  ln -sfn "current/bin" "$INSTALL_DIR/bin"
  chown -h root:root "$INSTALL_DIR/current" "$INSTALL_DIR/bin" 2>/dev/null || true

  log "installed release $release_id at $target_release_dir"
}

install_anchor_files() {
  if [[ -z "$WORK_ANCHOR_METADATA" || -z "$WORK_ANCHOR_SO" ]]; then
    return 0
  fi

  local anchor_id anchors_dir anchor_so_dest anchor_metadata_dest existing_sha
  anchor_id="${EXPECTED_ANCHOR_ID:-}"
  if [[ -z "$anchor_id" ]]; then
    anchor_id="$(
    python3 - "$WORK_ANCHOR_METADATA" <<'PY'
import json
import re
import sys
from pathlib import Path

doc = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
anchor_id = doc.get("anchorId") or doc.get("id")
if not isinstance(anchor_id, str) or not re.fullmatch(r"[A-Za-z0-9_.-]{3,160}", anchor_id):
    raise SystemExit("invalid anchorId")
print(anchor_id)
PY
    )"
  fi

  anchors_dir="$STATE_DIR/anchors"
  anchor_so_dest="$anchors_dir/$anchor_id.so"
  anchor_metadata_dest="$anchors_dir/$anchor_id.json"
  NEW_ANCHOR_SO="$anchors_dir/.$anchor_id.so.new-$TS"
  NEW_ANCHOR_METADATA="$anchors_dir/.$anchor_id.json.new-$TS"
  INSTALLED_ANCHOR_ID="$anchor_id"
  INSTALLED_ANCHOR_SO="$anchor_so_dest"
  INSTALLED_ANCHOR_METADATA="$anchor_metadata_dest"

  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$anchors_dir"
  rm -f "$NEW_ANCHOR_SO" "$NEW_ANCHOR_METADATA"
  install -m 0750 -o "$SERVICE_USER" -g "$SERVICE_GROUP" "$WORK_ANCHOR_SO" "$NEW_ANCHOR_SO"
  install -m 0640 -o "$SERVICE_USER" -g "$SERVICE_GROUP" "$WORK_ANCHOR_METADATA" "$NEW_ANCHOR_METADATA"

  if [[ -e "$anchor_so_dest" ]]; then
    existing_sha="$(sha256sum "$anchor_so_dest" | awk '{print $1}')"
    if [[ -n "$EXPECTED_ANCHOR_SHA" && "$existing_sha" != "$EXPECTED_ANCHOR_SHA" ]]; then
      die "existing license anchor sha256 mismatch for $anchor_so_dest: expected $EXPECTED_ANCHOR_SHA actual $existing_sha"
    fi
    rm -f "$NEW_ANCHOR_SO"
  else
    mv "$NEW_ANCHOR_SO" "$anchor_so_dest"
  fi

  mv -f "$NEW_ANCHOR_METADATA" "$anchor_metadata_dest"
  NEW_ANCHOR_SO=""
  NEW_ANCHOR_METADATA=""
  chown "$SERVICE_USER:$SERVICE_GROUP" "$anchor_so_dest" "$anchor_metadata_dest" 2>/dev/null || true
  chmod 0750 "$anchor_so_dest" 2>/dev/null || true
  chmod 0640 "$anchor_metadata_dest" 2>/dev/null || true

  ln -sfn "anchors/$anchor_id.so" "$STATE_DIR/current_anchor.so"
  ln -sfn "anchors/$anchor_id.so" "$STATE_DIR/license_anchor.so"
  ln -sfn "anchors/$anchor_id.json" "$STATE_DIR/installed-anchor.json"
  ln -sfn "anchors/$anchor_id.json" "$STATE_DIR/current-anchor.json"
  ln -sfn "$anchor_id.json" "$anchors_dir/current.json"

  chown -h "$SERVICE_USER:$SERVICE_GROUP" \
    "$STATE_DIR/current_anchor.so" \
    "$STATE_DIR/license_anchor.so" \
    "$STATE_DIR/installed-anchor.json" \
    "$STATE_DIR/current-anchor.json" \
    "$anchors_dir/current.json" 2>/dev/null || true
}

install_state_files() {
  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$STATE_DIR"
  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$STATE_DIR/crash"
  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0755 "$DVR_ROOT" "$DVR_ROOT/segments"
  write_default_config_if_missing
  apply_config_locale
  install -m 0640 -o "$SERVICE_USER" -g "$SERVICE_GROUP" "$WORK_LICENSE" "$STATE_DIR/license.json"

  if [[ -n "$WORK_LICENSE_LEASE" && -f "$WORK_LICENSE_LEASE" ]]; then
    install -m 0640 -o "$SERVICE_USER" -g "$SERVICE_GROUP" "$WORK_LICENSE_LEASE" "$STATE_DIR/license-lease.json"
  fi

  if [[ -n "$WORK_LICENSE_RENEWAL_STATE" && -f "$WORK_LICENSE_RENEWAL_STATE" ]]; then
    install -m 0640 -o "$SERVICE_USER" -g "$SERVICE_GROUP" "$WORK_LICENSE_RENEWAL_STATE" "$STATE_DIR/license-renewal.json"
  fi

  install_anchor_files

  if [[ -n "$LICENSE_SERVER_URL" ]]; then
    write_env_setting "SESAME_DVR_LICENSE_SERVER_URL" "$LICENSE_SERVER_URL"
  fi

  if [[ -n "$LICENSE_SERVER_URLS" ]]; then
    write_env_setting "SESAME_DVR_LICENSE_SERVER_URLS" "$LICENSE_SERVER_URLS"
  fi

  write_env_setting "SESAME_DVR_RETENTION_STARTUP_EXPIRED_HOUR_SCAN_ENABLED" "0"

  configure_public_service_env

  if [[ -e "$CONFIG_PATH" ]]; then
    chown "$SERVICE_USER:$SERVICE_GROUP" "$CONFIG_PATH" 2>/dev/null || true
  fi

  if [[ -e "$ENV_FILE" ]]; then
    chown "$SERVICE_USER:$SERVICE_GROUP" "$ENV_FILE" 2>/dev/null || true
    chmod 0640 "$ENV_FILE"
  fi
}

write_unit_file() {
  local path="$1"
  local role="$2"
  local description="$3"
  local runtime_dir
  local runtime_url=""
  local onvif_port_line=""
  local port_line="Environment=PORT=$PORT"
  local release_node="sesame_dvr"
  local release_tmp="$TMP_DIR/sesame-dvr-release-tmp"
  runtime_dir="$(runtime_install_dir)"

  if [[ "$role" == "dvr" ]]; then
    runtime_url="Environment=SESAME_DVR_ONVIF_RUNTIME_URL=http://127.0.0.1:$ONVIF_PORT"
  fi
  if [[ "$role" == "onvif" ]]; then
    port_line="# PORT is unused by the ONVIF-only runtime"
    onvif_port_line="Environment=SESAME_DVR_ONVIF_PORT=$ONVIF_PORT"
    release_node="sesame_dvr_onvif"
    release_tmp="$TMP_DIR/sesame-dvr-release-tmp-onvif"
  fi

  cat > "$path" <<UNIT
[Unit]
Description=$description
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$SERVICE_USER
Group=$SERVICE_GROUP
WorkingDirectory=$runtime_dir
Environment=PATH=/usr/local/bin:/usr/bin:/bin
$port_line
Environment=TMPDIR=$TMP_DIR
Environment=RELEASE_NODE=$release_node
Environment=RELEASE_TMP=$release_tmp
Environment=SESAME_DVR_ROLE=$role
$runtime_url
$onvif_port_line
Environment=SESAME_DVR_CONFIG_PATH=$CONFIG_PATH
Environment=SESAME_DVR_STATE_DIR=$STATE_DIR
Environment=SESAME_DVR_LICENSE_REQUIRED=true
Environment=SESAME_DVR_PROTECTED_RUNTIME=true
Environment=SESAME_DVR_VERSION_INFO_REQUIRED=true
Environment=SESAME_DVR_LICENSE_PATH=$STATE_DIR/license.json
Environment=SESAME_DVR_UPDATE_UNIT=$UPDATE_SERVICE.service
Environment=SESAME_DVR_ROLLBACK_UNIT=$ROLLBACK_SERVICE.service
Environment=SESAME_DVR_UPDATE_STATUS_PATH=$STATE_DIR/update/status.json
Environment=SESAME_DVR_UPDATE_LOG_PATH=$STATE_DIR/update/update.log
Environment=ERL_CRASH_DUMP=$STATE_DIR/crash/erl_crash.dump
Environment=ERL_CRASH_DUMP_SECONDS=30
Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"
Environment=RUST_BACKTRACE=full
Environment=MALLOC_ARENA_MAX=64
EnvironmentFile=-$ENV_FILE
ExecStart=$runtime_dir/bin/sesame_dvr start
ExecStop=$runtime_dir/bin/sesame_dvr stop
Restart=always
RestartSec=3
TimeoutStopSec=30
KillSignal=SIGTERM
SuccessExitStatus=143
LimitNOFILE=65535
LimitCORE=infinity

[Install]
WantedBy=multi-user.target
UNIT
}

write_update_runner_file() {
  cat > "$UPDATE_RUNNER_PATH" <<'RUNNER'
#!/usr/bin/env bash
set -euo pipefail

STATE_DIR="${SESAME_DVR_STATE_DIR:-/var/lib/sesame-dvr}"
INSTALL_DIR="${SESAME_DVR_INSTALL_DIR:-/opt/sesame-dvr}"
CONFIG_PATH="${SESAME_DVR_CONFIG_PATH:-$STATE_DIR/config.json}"
ENV_FILE="${SESAME_DVR_ENV_FILE:-$STATE_DIR/sesame-dvr.env}"
TMP_DIR="${SESAME_DVR_TMP_DIR:-/var/dvr/tmp}"
DVR_ROOT="${SESAME_DVR_DVR_ROOT:-/var/dvr}"
PRIMARY_SERVICE="${SESAME_DVR_PRIMARY_SERVICE:-sesame-dvr}"
PORT="${SESAME_DVR_PORT:-${PORT:-3000}}"
UPDATE_STATE_DIR="${SESAME_DVR_UPDATE_STATE_DIR:-$STATE_DIR/update}"
UPDATE_STATUS_PATH="${SESAME_DVR_UPDATE_STATUS_PATH:-$UPDATE_STATE_DIR/status.json}"
UPDATE_LOG_PATH="${SESAME_DVR_UPDATE_LOG_PATH:-$UPDATE_STATE_DIR/update.log}"
SERVICE_USER="${SESAME_DVR_UPDATE_SERVICE_USER:-sesame-dvr}"
SERVICE_GROUP="${SESAME_DVR_UPDATE_SERVICE_GROUP:-sesame-dvr}"
INSTALL_SERVICE_USER="${SESAME_DVR_SERVICE_USER:-$SERVICE_USER}"
INSTALL_SERVICE_GROUP="${SESAME_DVR_SERVICE_GROUP:-$SERVICE_GROUP}"
UPDATER="${SESAME_DVR_UPDATER:-/usr/local/sbin/sesame-dvr-update}"
ACTION="${SESAME_DVR_UPDATE_ACTION:-update}"

timestamp() {
  date -u '+%Y-%m-%dT%H:%M:%SZ'
}

prepare_state_dir() {
  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$UPDATE_STATE_DIR"
  if [[ ! -e "$UPDATE_LOG_PATH" ]]; then
    install -m 0640 -o "$SERVICE_USER" -g "$SERVICE_GROUP" /dev/null "$UPDATE_LOG_PATH"
  else
    chown "$SERVICE_USER:$SERVICE_GROUP" "$UPDATE_LOG_PATH" 2>/dev/null || true
    chmod 0640 "$UPDATE_LOG_PATH" 2>/dev/null || true
  fi
}

write_status() {
  local status="$1"
  local exit_code="${2:-}"
  local now
  now="$(timestamp)"

  python3 - "$UPDATE_STATUS_PATH" "$status" "$exit_code" "$now" "$UPDATE_LOG_PATH" <<'PY'
import json
import os
import sys
from pathlib import Path

path = Path(sys.argv[1])
status = sys.argv[2]
exit_code_raw = sys.argv[3]
now = sys.argv[4]
log_path = sys.argv[5]

try:
    current = json.loads(path.read_text())
    if not isinstance(current, dict):
        current = {}
except Exception:
    current = {}

doc = {
    "status": status,
    "updatedAt": now,
    "pid": os.getpid(),
    "logPath": log_path,
}

if status == "running":
    doc["startedAt"] = now
    doc["finishedAt"] = None
    doc["exitCode"] = None
else:
    doc["startedAt"] = current.get("startedAt") or now
    doc["finishedAt"] = now
    try:
        doc["exitCode"] = int(exit_code_raw)
    except Exception:
        doc["exitCode"] = None

path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
PY
  chown "$SERVICE_USER:$SERVICE_GROUP" "$UPDATE_STATUS_PATH" 2>/dev/null || true
  chmod 0640 "$UPDATE_STATUS_PATH" 2>/dev/null || true
}

finish_status() {
  local fallback_status="$1"
  local exit_code="${2:-}"
  local now
  now="$(timestamp)"

  python3 - "$UPDATE_STATUS_PATH" "$fallback_status" "$exit_code" "$now" "$UPDATE_LOG_PATH" <<'PY'
import json
import os
import sys
from pathlib import Path

path = Path(sys.argv[1])
fallback_status = sys.argv[2]
exit_code_raw = sys.argv[3]
now = sys.argv[4]
log_path = sys.argv[5]

try:
    exit_code = int(exit_code_raw)
except Exception:
    exit_code = None

try:
    current = json.loads(path.read_text())
    if not isinstance(current, dict):
        current = {}
except Exception:
    current = {}

current_status = current.get("status")

if current_status in {"success", "skipped", "failed"}:
    doc = dict(current)
    doc["updatedAt"] = now
    doc["pid"] = os.getpid()
    doc["logPath"] = log_path
    doc["startedAt"] = doc.get("startedAt") or now
    doc["finishedAt"] = doc.get("finishedAt") or now
    if doc.get("exitCode") is None:
        doc["exitCode"] = exit_code
else:
    doc = {
        "status": fallback_status,
        "updatedAt": now,
        "startedAt": current.get("startedAt") or now,
        "finishedAt": now,
        "exitCode": exit_code,
        "pid": os.getpid(),
        "logPath": log_path,
    }

path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
PY
  chown "$SERVICE_USER:$SERVICE_GROUP" "$UPDATE_STATUS_PATH" 2>/dev/null || true
  chmod 0640 "$UPDATE_STATUS_PATH" 2>/dev/null || true
}

truthy() {
  case "${1:-}" in
    1|true|TRUE|yes|YES|on|ON) return 0 ;;
    *) return 1 ;;
  esac
}

main() {
  prepare_state_dir
  write_status running

  if [[ ! -x "$UPDATER" ]]; then
    {
      printf '[%s] updater is missing or not executable: %s\n' "$(timestamp)" "$UPDATER"
    } >> "$UPDATE_LOG_PATH" 2>&1
    write_status failed 127
    exit 127
  fi

  local args=()
  if [[ "$ACTION" == "rollback" ]]; then
    args+=(--rollback-previous)
  elif [[ "$ACTION" != "update" ]]; then
    {
      printf '[%s] unsupported update action: %s\n' "$(timestamp)" "$ACTION"
    } >> "$UPDATE_LOG_PATH" 2>&1
    write_status failed 64
    exit 64
  fi

  if [[ -n "${SESAME_DVR_UPDATE_WAIT_SECONDS:-}" ]]; then
    args+=(--wait-seconds "$SESAME_DVR_UPDATE_WAIT_SECONDS")
  fi

  if truthy "${SESAME_DVR_UPDATE_SKIP_SMOKE:-0}"; then
    args+=(--skip-smoke)
  fi

  args+=(
    --install-dir "$INSTALL_DIR"
    --state-dir "$STATE_DIR"
    --config-path "$CONFIG_PATH"
    --env-file "$ENV_FILE"
    --tmp-dir "$TMP_DIR"
    --dvr-root "$DVR_ROOT"
    --service "$PRIMARY_SERVICE"
    --user "$INSTALL_SERVICE_USER"
    --group "$INSTALL_SERVICE_GROUP"
    --port "$PORT"
  )

  local rc
  set +e
  {
    printf '\n[%s] starting Sesame DVR %s\n' "$(timestamp)" "$ACTION"
    "$UPDATER" "${args[@]}"
    rc=$?
    printf '[%s] Sesame DVR %s exited rc=%s\n' "$(timestamp)" "$ACTION" "$rc"
  } >> "$UPDATE_LOG_PATH" 2>&1
  set -e

  if [[ "$rc" == "0" ]]; then
    finish_status success "$rc"
  else
    finish_status failed "$rc"
  fi
  exit "$rc"
}

main "$@"
RUNNER

  chmod 0755 "$UPDATE_RUNNER_PATH"
  chown root:root "$UPDATE_RUNNER_PATH" 2>/dev/null || true
}

write_update_unit_file() {
  local path="/etc/systemd/system/$UPDATE_SERVICE.service"
  local update_state_dir="$STATE_DIR/update"

  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$update_state_dir"
  if [[ ! -e "$update_state_dir/update.log" ]]; then
    install -m 0640 -o "$SERVICE_USER" -g "$SERVICE_GROUP" /dev/null "$update_state_dir/update.log"
  fi

  cat > "$path" <<UNIT
[Unit]
Description=Sesame DVR Update
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
User=root
Group=root
Environment=PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/bin
Environment=SESAME_DVR_INSTALL_DIR=$INSTALL_DIR
Environment=SESAME_DVR_STATE_DIR=$STATE_DIR
Environment=SESAME_DVR_CONFIG_PATH=$CONFIG_PATH
Environment=SESAME_DVR_ENV_FILE=$ENV_FILE
Environment=SESAME_DVR_TMP_DIR=$TMP_DIR
Environment=SESAME_DVR_DVR_ROOT=$DVR_ROOT
Environment=SESAME_DVR_PRIMARY_SERVICE=$PRIMARY_SERVICE
Environment=SESAME_DVR_PORT=$PORT
Environment=SESAME_DVR_SERVICE_USER=$SERVICE_USER
Environment=SESAME_DVR_SERVICE_GROUP=$SERVICE_GROUP
Environment=SESAME_DVR_UPDATE_STATE_DIR=$update_state_dir
Environment=SESAME_DVR_UPDATE_STATUS_PATH=$update_state_dir/status.json
Environment=SESAME_DVR_UPDATE_LOG_PATH=$update_state_dir/update.log
Environment=SESAME_DVR_UPDATE_SERVICE_USER=$SERVICE_USER
Environment=SESAME_DVR_UPDATE_SERVICE_GROUP=$SERVICE_GROUP
Environment=SESAME_DVR_UPDATER=$UPDATER_PATH
EnvironmentFile=-$ENV_FILE
ExecStart=$UPDATE_RUNNER_PATH
Nice=5
IOSchedulingClass=best-effort
IOSchedulingPriority=6

[Install]
WantedBy=multi-user.target
UNIT
}

write_rollback_unit_file() {
  local path="/etc/systemd/system/$ROLLBACK_SERVICE.service"
  local update_state_dir="$STATE_DIR/update"

  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$update_state_dir"
  if [[ ! -e "$update_state_dir/update.log" ]]; then
    install -m 0640 -o "$SERVICE_USER" -g "$SERVICE_GROUP" /dev/null "$update_state_dir/update.log"
  fi

  cat > "$path" <<UNIT
[Unit]
Description=Sesame DVR Rollback
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
User=root
Group=root
Environment=PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/bin
Environment=SESAME_DVR_UPDATE_ACTION=rollback
Environment=SESAME_DVR_INSTALL_DIR=$INSTALL_DIR
Environment=SESAME_DVR_STATE_DIR=$STATE_DIR
Environment=SESAME_DVR_CONFIG_PATH=$CONFIG_PATH
Environment=SESAME_DVR_ENV_FILE=$ENV_FILE
Environment=SESAME_DVR_TMP_DIR=$TMP_DIR
Environment=SESAME_DVR_DVR_ROOT=$DVR_ROOT
Environment=SESAME_DVR_PRIMARY_SERVICE=$PRIMARY_SERVICE
Environment=SESAME_DVR_PORT=$PORT
Environment=SESAME_DVR_SERVICE_USER=$SERVICE_USER
Environment=SESAME_DVR_SERVICE_GROUP=$SERVICE_GROUP
Environment=SESAME_DVR_UPDATE_STATE_DIR=$update_state_dir
Environment=SESAME_DVR_UPDATE_STATUS_PATH=$update_state_dir/status.json
Environment=SESAME_DVR_UPDATE_LOG_PATH=$update_state_dir/update.log
Environment=SESAME_DVR_ROLLBACK_STATE_PATH=$ROLLBACK_STATE_PATH
Environment=SESAME_DVR_UPDATE_SERVICE_USER=$SERVICE_USER
Environment=SESAME_DVR_UPDATE_SERVICE_GROUP=$SERVICE_GROUP
Environment=SESAME_DVR_UPDATER=$UPDATER_PATH
EnvironmentFile=-$ENV_FILE
ExecStart=$UPDATE_RUNNER_PATH
Nice=5
IOSchedulingClass=best-effort
IOSchedulingPriority=6

[Install]
WantedBy=multi-user.target
UNIT
}

write_update_sudoers_file() {
  local sudo systemctl sudoers_tmp sudoers_path sudoers_install_tmp
  sudo="$(command -v sudo || true)"
  systemctl="$(command -v systemctl || true)"

  if [[ -z "$sudo" || -z "$systemctl" ]]; then
    warn "sudo or systemctl is missing; update API will not be able to start $UPDATE_SERVICE.service"
    return 0
  fi

  install -d -m 0755 /etc/sudoers.d
  sudoers_tmp="$WORK_DIR/sudoers-$UPDATE_SERVICE"
  sudoers_path="/etc/sudoers.d/$UPDATE_SERVICE"

  cat > "$sudoers_tmp" <<SUDOERS
# Managed by Sesame DVR installer.
# Allows the Sesame DVR runtime user to start only update/rollback one-shot units.
$SERVICE_USER ALL=(root) NOPASSWD: $systemctl --no-block start $UPDATE_SERVICE.service
$SERVICE_USER ALL=(root) NOPASSWD: $systemctl --no-block start $ROLLBACK_SERVICE.service
SUDOERS

  chmod 0440 "$sudoers_tmp"
  if command -v visudo >/dev/null 2>&1; then
    visudo -cf "$sudoers_tmp" >/dev/null
  fi

  sudoers_install_tmp="/etc/sudoers.d/.$UPDATE_SERVICE.$$"
  rm -f "$sudoers_install_tmp"
  if ! install -m 0440 -o root -g root "$sudoers_tmp" "$sudoers_install_tmp"; then
    rm -f "$sudoers_install_tmp"
    return 1
  fi
  if command -v visudo >/dev/null 2>&1; then
    if ! visudo -cf "$sudoers_install_tmp" >/dev/null; then
      rm -f "$sudoers_install_tmp"
      return 1
    fi
  fi
  if ! mv -f "$sudoers_install_tmp" "$sudoers_path"; then
    rm -f "$sudoers_install_tmp"
    return 1
  fi
}

write_update_launcher() {
  if [[ "$SKIP_START" == "1" || "$WRITE_UNITS" == "no" ]]; then
    return 0
  fi

  systemd_available || return 0

  log "writing update launcher $UPDATE_SERVICE.service"
  write_update_runner_file
  write_update_unit_file
  write_rollback_unit_file
  write_update_sudoers_file
}

support_tools_enabled() {
  case "$INSTALL_SUPPORT_TOOLS" in
    0|false|FALSE|no|NO|off|OFF) return 1 ;;
    *) return 0 ;;
  esac
}

download_support_tool() {
  local url="$1"
  local out="$2"

  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 120 "$url" -o "$out"
}

install_support_tool_from_url() {
  local label="$1"
  local url="$2"
  local target="$3"

  [[ -n "$url" && -n "$target" ]] || return 0
  if [[ "$target" != /* ]]; then
    warn "support tool $label skipped: target is not absolute: $target"
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then
    warn "support tool $label skipped: curl is not available"
    return 0
  fi

  local downloaded
  downloaded="$WORK_DIR/support-$label"
  if ! download_support_tool "$url" "$downloaded"; then
    warn "support tool $label download failed from $url; keeping existing $target"
    return 0
  fi
  if [[ ! -s "$downloaded" ]]; then
    warn "support tool $label download is empty; keeping existing $target"
    return 0
  fi
  if ! bash -n "$downloaded"; then
    warn "support tool $label failed shell syntax check; keeping existing $target"
    return 0
  fi

  local new_sha existing_sha parent tmp_target backup_path
  new_sha="$(sha256sum "$downloaded" | awk '{print $1}')"
  if [[ -f "$target" ]]; then
    existing_sha="$(sha256sum "$target" | awk '{print $1}')"
    if [[ "$existing_sha" == "$new_sha" ]]; then
      log "support tool up to date: $target"
      return 0
    fi
    backup_path="$target.backup-$TS"
    cp -a "$target" "$backup_path" 2>/dev/null || warn "could not back up existing support tool: $target"
  fi

  parent="$(dirname "$target")"
  install -d -m 0755 "$parent"
  tmp_target="$parent/.$(basename "$target").new-$TS-$$"
  install -o root -g root -m 0755 "$downloaded" "$tmp_target"
  mv -f "$tmp_target" "$target"
  log "installed support tool $target sha256=$new_sha"
}

install_support_tools() {
  support_tools_enabled || return 0

  log "refreshing update/support tools"
  install_support_tool_from_url "sesame-dvr-update" "$UPDATER_URL" "$UPDATER_PATH"
  install_support_tool_from_url "sesame-dvr-repair" "$REPAIR_URL" "$REPAIR_PATH"
  install_support_tool_from_url "sesame-dvr-license" "$LICENSE_HELPER_URL" "$LICENSE_HELPER_PATH"
  install_support_tool_from_url \
    "sesame-dvr-support-diagnostics" \
    "$SUPPORT_DIAGNOSTICS_URL" \
    "$SUPPORT_DIAGNOSTICS_PATH"
  install_support_tool_from_url "sesame-dvr-storage" "$STORAGE_HELPER_URL" "$STORAGE_HELPER_PATH"
  install_support_tool_from_url \
    "sesame-dvr-clean-storage-garbage" \
    "$STORAGE_GARBAGE_CLEANER_URL" \
    "$STORAGE_GARBAGE_CLEANER_PATH"
  install_support_tool_from_url \
    "sesame-dvr-offline-install" \
    "$OFFLINE_INSTALLER_URL" \
    "$OFFLINE_INSTALLER_PATH"
}

install_needrestart_policy() {
  local conf_dir="/etc/needrestart/conf.d"
  local conf_path="$conf_dir/99-sesame-dvr-no-auto-restart.conf"

  install -d -m 0755 "$conf_dir"
  cat > "$conf_path" <<'CONF'
# SesameDVR must be restarted only by the controlled updater/drain path.
# unattended-upgrades/needrestart may update libraries such as systemd/nginx,
# but must not restart the DVR service behind the updater.
$nrconf{override_rc}{qr(^sesame-dvr\.service$)} = 0;
$nrconf{override_rc}{qr(^sesame-dvr$)} = 0;
CONF
  chmod 0644 "$conf_path"
}

install_coredump_policy() {
  local conf_dir="/etc/systemd/coredump.conf.d"
  local conf_path="$conf_dir/50-sesame-dvr.conf"

  systemd_available || return 0

  install -d -m 0755 "$conf_dir"
  cat > "$conf_path" <<'CONF'
# Keep native/BEAM abort diagnostics available without allowing unbounded
# coredump growth on DVR hosts. SesameDVR can legitimately reach tens of GB RSS
# under full ingest load; too-small ProcessSizeMax/ExternalSizeMax makes
# systemd-coredump record only metadata, leaving coredumpctl without a core.
[Coredump]
Storage=external
Compress=yes
ProcessSizeMax=64G
ExternalSizeMax=64G
MaxUse=48G
KeepFree=64G
CONF
  chmod 0644 "$conf_path"
}

install_apport_policy() {
  local conf_dir="/etc/default"
  local conf_path="$conf_dir/apport"

  install -d -m 0755 "$conf_dir"
  if [[ -f "$conf_path" && ! -f "$conf_path.sesame-dvr.bak" ]]; then
    cp -a "$conf_path" "$conf_path.sesame-dvr.bak" || true
  fi

  cat > "$conf_path" <<'CONF'
# SesameDVR uses ERL_CRASH_DUMP/native logs plus systemd-coredump best-effort.
# Do not let apport attach as a second coredump consumer on production DVR hosts.
enabled=0
CONF
  chmod 0644 "$conf_path"

  if systemd_available; then
    systemctl disable --now apport.service >/dev/null 2>&1 || true
  fi
}

maybe_write_systemd_units() {
  if [[ "$SKIP_START" == "1" || "$WRITE_UNITS" == "no" ]]; then
    return 0
  fi

  systemd_available || die "systemd is not available; pass --skip-start to install files only"

  local wrote=0
  local primary_role="all"
  local unit_path
  if [[ "${#SERVICES[@]}" -gt 1 ]]; then
    primary_role="dvr"
  fi

  unit_path="/etc/systemd/system/$PRIMARY_SERVICE.service"
  if ! service_exists "$PRIMARY_SERVICE"; then
    if [[ "$WRITE_UNITS" == "yes" || "$WRITE_UNITS" == "auto" ]]; then
      log "writing $unit_path"
      write_unit_file "$unit_path" "$primary_role" "Sesame DVR"
      wrote=1
    else
      die "missing systemd unit: $PRIMARY_SERVICE"
    fi
  elif systemd_unit_needs_repair "$PRIMARY_SERVICE" "$unit_path"; then
    log "repairing $unit_path"
    if [[ -f "$unit_path" ]]; then
      migrate_unit_env_to_env_file "$unit_path"
      cp "$unit_path" "$unit_path.bak-$TS"
    fi
    write_unit_file "$unit_path" "$primary_role" "Sesame DVR"
    wrote=1
  fi

  unit_path="/etc/systemd/system/$ONVIF_SERVICE.service"
  if [[ "${#SERVICES[@]}" -gt 1 ]] && ! service_exists "$ONVIF_SERVICE"; then
    if [[ "$WRITE_UNITS" == "yes" || "$WRITE_UNITS" == "auto" ]]; then
      log "writing $unit_path"
      write_unit_file "$unit_path" "onvif" "Sesame DVR ONVIF runtime"
      wrote=1
    else
      die "missing systemd unit: $ONVIF_SERVICE"
    fi
  elif [[ "${#SERVICES[@]}" -gt 1 ]] && systemd_unit_needs_repair "$ONVIF_SERVICE" "$unit_path"; then
    log "repairing $unit_path"
    if [[ -f "$unit_path" ]]; then
      migrate_unit_env_to_env_file "$unit_path"
      cp "$unit_path" "$unit_path.bak-$TS"
    fi
    write_unit_file "$unit_path" "onvif" "Sesame DVR ONVIF runtime"
    wrote=1
  fi

  if [[ "$wrote" == "1" ]]; then
    systemctl daemon-reload
  fi

  write_update_launcher
  install_coredump_policy
  systemctl daemon-reload
}

start_services() {
  if [[ "$SKIP_START" == "1" ]]; then
    log "service start skipped"
    return 0
  fi

  log "starting services: ${SERVICES[*]}"
  SMOKE_JOURNAL_SINCE="$(date -u '+%Y-%m-%d %H:%M:%S UTC')"
  systemctl enable "${SERVICES[@]}" >/dev/null 2>&1 || true
  systemctl restart "${SERVICES[@]}"
}

read_token_from_env_file() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  (
    set -a
    # shellcheck source=/dev/null
    . "$file" >/dev/null 2>&1 || exit 0
    printf '%s' "${SESAME_DVR_MANAGEMENT_TOKEN:-}"
  )
}

positive_seconds_or_default() {
  local value="${1:-}"
  local default="${2:-8}"

  case "$value" in
    ''|*[!0-9]*|0)
      printf '%s' "$default"
      ;;
    *)
      printf '%s' "$value"
      ;;
  esac
}

nonnegative_integer_or_default() {
  local value="${1:-}"
  local default="${2:-0}"

  case "$value" in
    ''|*[!0-9]*)
      printf '%s' "$default"
      ;;
    *)
      printf '%s' "$value"
      ;;
  esac
}

smoke_inner() {
  set +e
  local failures=0
  local api_base="http://127.0.0.1:$PORT"
  local token="$MANAGEMENT_TOKEN"
  local env_token=""
  local version_body="$WORK_DIR/system-version.json"
  local license_body="$WORK_DIR/system-license.json"
  local status_body="$WORK_DIR/system-status.json"
  local streams_body="$WORK_DIR/streams.json"
  local history_body="$WORK_DIR/system-history.json"
  local subscriptions_body="$WORK_DIR/onvif-subscriptions.json"
  local streams_max_time
  streams_max_time="$(positive_seconds_or_default "$SMOKE_STREAMS_MAX_TIME" 30)"
  local ffmpeg_cli_max
  ffmpeg_cli_max="$(nonnegative_integer_or_default "$SMOKE_MAX_FFMPEG_CLI_PROCESSES" 0)"
  local curl_headers=()

  if [[ -z "$token" ]]; then
    env_token="$(read_token_from_env_file "$ENV_FILE")"
    token="$env_token"
  fi
  if [[ -n "$token" ]]; then
    curl_headers=(-H "X-Management-Token: $token" -H "Authorization: Bearer $token")
  fi

  echo "smoke_started_at=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  echo "api_base=$api_base"
  echo "services=${SERVICES[*]}"

  local service
  for service in "${SERVICES[@]}"; do
    local state
    state="$(systemctl is-active "$service" 2>/dev/null || true)"
    echo "service[$service]=$state"
    if [[ "$state" != "active" ]]; then
      failures=$((failures + 1))
    fi
  done

  local current_release_dir=""
  if [[ -n "${INSTALLED_RELEASE_DIR:-}" && -d "$INSTALLED_RELEASE_DIR" ]]; then
    current_release_dir="$INSTALLED_RELEASE_DIR"
  else
    current_release_dir="$(readlink -f "$INSTALL_DIR/current" 2>/dev/null || true)"
  fi
  if [[ -z "$current_release_dir" || ! -d "$current_release_dir" ]]; then
    current_release_dir="$INSTALL_DIR/current"
  fi

  echo "release_dir=$current_release_dir"
  mapfile -t installed_nifs < <(find "$current_release_dir" -path '*/priv/native/sesame_dvr_native.so' -type f -print 2>/dev/null | sort)
  if [[ "${#installed_nifs[@]}" -eq 0 ]]; then
    echo "nif=missing"
    failures=$((failures + 1))
  else
    file "${installed_nifs[0]}"
    if ! file "${installed_nifs[0]}" | grep -Eq "$(nif_file_pattern)"; then
      failures=$((failures + 1))
    fi
  fi

  local anchor_metadata_path=""
  local anchor_so_path=""
  local candidate
  for candidate in \
    "$STATE_DIR/installed-anchor.json" \
    "$STATE_DIR/current-anchor.json" \
    "$STATE_DIR/anchors/current.json"; do
    if [[ -s "$candidate" ]]; then
      anchor_metadata_path="$candidate"
      break
    fi
  done
  for candidate in "$STATE_DIR/current_anchor.so" "$STATE_DIR/license_anchor.so"; do
    if [[ -e "$candidate" || -L "$candidate" ]]; then
      anchor_so_path="$candidate"
      break
    fi
  done

  if [[ -n "$anchor_metadata_path" ]]; then
    echo "anchor_metadata=$anchor_metadata_path"
    if command -v python3 >/dev/null 2>&1; then
      python3 - "$anchor_metadata_path" <<'PY'
import json
import sys
from pathlib import Path

doc = json.loads(Path(sys.argv[1]).read_text())
anchor_id = doc.get("anchorId") or doc.get("id") or "unknown"
abi = doc.get("abi") or doc.get("anchorAbi") or doc.get("abiVersion") or "unknown"
version = doc.get("version") or doc.get("anchorVersion") or "unknown"
build_id = doc.get("buildId") or doc.get("anchorBuildId") or "unknown"
print(f"anchor_id={anchor_id}")
print(f"anchor_abi={abi}")
print(f"anchor_version={version}")
print(f"anchor_build_id={build_id}")
PY
      if [[ "$?" -ne 0 ]]; then
        failures=$((failures + 1))
      fi
    fi
    if [[ -n "$anchor_so_path" ]]; then
      echo "license_anchor_so=$anchor_so_path"
      file "$anchor_so_path" || failures=$((failures + 1))
    else
      echo "license_anchor_so=missing"
      failures=$((failures + 1))
    fi
  else
    echo "anchor_metadata=not_configured"
    echo "license_anchor_so=not_configured"
  fi

  if curl -fsS --max-time 8 "${curl_headers[@]}" "$api_base/api/system/version" > "$version_body"; then
    echo "system_version=ok"
    cat "$version_body"
    echo
  else
    echo "system_version=failed"
    failures=$((failures + 1))
  fi

  if curl -fsS --max-time 8 "${curl_headers[@]}" "$api_base/api/system/license" > "$license_body"; then
    echo "system_license=ok"
    if command -v python3 >/dev/null 2>&1; then
      ANCHOR_EXPECTED="$([[ -n "$anchor_metadata_path" ]] && printf '1' || printf '0')" \
        python3 - "$license_body" <<'PY'
import json
import os
import sys
from pathlib import Path

doc = json.loads(Path(sys.argv[1]).read_text())
root = doc.get("license") or {}
license_doc = root.get("license") or {}
effective = root.get("effective") or {}
anchor = root.get("anchor") or {}
native = root.get("native") or {}
native_license = native.get("license") or {}
native_capabilities = native.get("capabilities") or {}
status = root.get("status")
valid = root.get("valid")
effective_valid = effective.get("valid")
license_id = license_doc.get("licenseId") or "unknown"
expires_at = license_doc.get("expiresAt") or "unknown"
anchor_expected = os.environ.get("ANCHOR_EXPECTED") == "1"
native_present = isinstance(native, dict) and bool(native)
required_anchor_functions = [
    "anchorCapabilities",
    "anchorChallengeResponse",
    "anchorInit",
    "codecSamplePlan",
    "hlsPlaylistFinalize",
    "ingestTimestampPlan",
    "segmentIndexNormalizeEntriesBatch",
    "segmentIndexRangeBatchBoundary",
    "segmentIndexRangeBoundary",
]
anchor_functions = anchor.get("functions") if isinstance(anchor.get("functions"), dict) else {}
missing_anchor_functions = [
    name for name in required_anchor_functions if anchor_functions.get(name) is not True
]
print(f"license_status={status}")
print(f"license_valid={valid}")
print(f"license_effective_valid={effective_valid}")
print(f"license_id={license_id}")
print(f"license_expires_at={expires_at}")
print(f"license_anchor_configured={anchor.get('configured')}")
print(f"license_anchor_loaded={anchor.get('loaded')}")
print(f"license_anchor_valid={anchor.get('valid')}")
print(f"license_anchor_reason={anchor.get('reason')}")
if anchor_expected:
    print(
        "license_anchor_required_functions="
        + ("ok" if not missing_anchor_functions else ",".join(missing_anchor_functions))
    )
print(f"native_license_loaded={native_license.get('loaded')}")
print(f"native_license_valid={native_license.get('valid')}")
print(f"native_license_reason={native_license.get('reason')}")
print(f"native_capabilities_ok={native_capabilities.get('ok')}")
print(f"native_capabilities_reason={native_capabilities.get('reason')}")
if status != "valid" or valid is not True or effective_valid is not True:
    raise SystemExit(1)
if anchor_expected and (anchor.get("loaded") is not True or anchor.get("valid") is not True):
    raise SystemExit(1)
if anchor_expected and missing_anchor_functions:
    raise SystemExit(1)
if native_present and (
    native_license.get("loaded") is not True
    or native_license.get("valid") is not True
    or native_capabilities.get("ok") is not True
):
    raise SystemExit(1)
PY
      if [[ "$?" -ne 0 ]]; then
        failures=$((failures + 1))
      fi
    fi
  else
    echo "system_license=failed"
    failures=$((failures + 1))
  fi

  if [[ -s "$version_body" && -s "$WORK_MANIFEST" ]] && command -v python3 >/dev/null 2>&1; then
    EXPECTED_SOURCE_COMMIT="$EXPECTED_SOURCE_COMMIT" python3 - "$WORK_MANIFEST" "$version_body" <<'PY'
import json
import os
import sys
from pathlib import Path

manifest = json.loads(Path(sys.argv[1]).read_text())
version_body = json.loads(Path(sys.argv[2]).read_text())
expected = os.environ.get("EXPECTED_SOURCE_COMMIT") or manifest.get("sourceCommit")
actual = (version_body.get("version") or {}).get("commitSha")
if expected and actual and expected != actual:
    print(f"version_commit=mismatch expected={expected} actual={actual}")
    sys.exit(1)
print(f"version_commit={actual or 'unknown'}")
PY
    if [[ "$?" -ne 0 ]]; then
      failures=$((failures + 1))
    fi
  fi

  if curl -fsS --max-time 8 "${curl_headers[@]}" "$api_base/api/system/status" > "$status_body"; then
    echo "system_status=ok"
  else
    echo "system_status=failed"
    failures=$((failures + 1))
  fi

  if curl -fsS --max-time "$streams_max_time" "${curl_headers[@]}" "$api_base/api/streams" > "$streams_body"; then
    echo "streams=ok max_time=${streams_max_time}s"
  else
    echo "streams=warning_failed max_time=${streams_max_time}s"
  fi

  if [[ "$PUBLISH_SERVICE" == "1" && -s "$streams_body" ]] && command -v python3 >/dev/null 2>&1; then
    local public_origin public_stream public_playlist public_segment public_variant public_variant_url
    public_stream="$(
      python3 - "$streams_body" <<'PY'
import json
import sys
from pathlib import Path
from urllib.parse import quote

try:
    doc = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
except Exception:
    raise SystemExit(0)

items = doc.get("streams") if isinstance(doc, dict) else doc
if not isinstance(items, list):
    raise SystemExit(0)

def truthy(value):
    if value is True:
        return True
    if isinstance(value, str):
        return value.lower() in {"true", "ok", "running", "started", "active", "writing"}
    return False

def score(item):
    if not isinstance(item, dict):
        return -1
    value = 0
    archive = item.get("archiveStatus") if isinstance(item.get("archiveStatus"), dict) else {}
    runtime = item.get("runtime") if isinstance(item.get("runtime"), dict) else {}
    ingest = item.get("ingest") if isinstance(item.get("ingest"), dict) else {}
    status = item.get("status") if isinstance(item.get("status"), dict) else {}
    for candidate in (
        archive.get("writing"),
        item.get("archiveWriting"),
        runtime.get("enabled"),
        runtime.get("running"),
        status.get("running"),
        item.get("runtimeEnabled"),
    ):
        if truthy(candidate):
            value += 2
    for candidate in (
        ingest.get("status"),
        status.get("ingest"),
        item.get("ingestStatus"),
    ):
        if truthy(candidate):
            value += 1
    return value

best = None
best_score = -1
for item in items:
    if not isinstance(item, dict):
        continue
    name = item.get("name") or item.get("id")
    if not isinstance(name, str) or not name:
        continue
    item_score = score(item)
    if item_score > best_score:
        best = name
        best_score = item_score

if best:
    print(quote(best, safe=""))
PY
    )"
    if [[ -n "$public_stream" ]]; then
      if [[ "$PUBLISH_ACME" == "1" && "$PUBLISH_SERVER_NAME" != "_" ]]; then
        public_origin="https://$PUBLISH_SERVER_NAME"
      elif [[ "$PUBLISH_HTTP_PORT" == "80" ]]; then
        public_origin="http://127.0.0.1"
      else
        public_origin="http://127.0.0.1:$PUBLISH_HTTP_PORT"
      fi
      public_playlist="$WORK_DIR/public-live.m3u8"
      if curl -kfsS --max-time 12 "$public_origin/$public_stream/live.m3u8" > "$public_playlist"; then
        public_segment="$(awk 'NF && $0 !~ /^#/ && $0 ~ /^\/dvr\// { print; exit }' "$public_playlist")"
        if [[ -z "$public_segment" ]]; then
          public_variant="$(awk 'NF && $0 !~ /^#/ && $0 !~ /^\/dvr\// { print; exit }' "$public_playlist")"
          if [[ -n "$public_variant" ]]; then
            case "$public_variant" in
              http://*|https://*) public_variant_url="$public_variant" ;;
              /*) public_variant_url="$public_origin$public_variant" ;;
              *) public_variant_url="$public_origin/$public_stream/$public_variant" ;;
            esac
            if curl -kfsS --max-time 12 "$public_variant_url" > "$public_playlist.media"; then
              public_segment="$(awk 'NF && $0 !~ /^#/ && $0 ~ /^\/dvr\// { print; exit }' "$public_playlist.media")"
            fi
          fi
        fi
        if [[ -z "$public_segment" ]]; then
          echo "public_media=warning_no_dvr_segment origin=$public_origin stream=$public_stream"
        else
          case "$public_segment" in
            http://*|https://*) ;;
            *) public_segment="$public_origin$public_segment" ;;
          esac
          if curl -kfsS --max-time 12 -r 0-1023 "$public_segment" >/dev/null; then
            echo "public_media=ok origin=$public_origin stream=$public_stream"
          else
            echo "public_media=segment_failed origin=$public_origin stream=$public_stream segment=$public_segment"
            failures=$((failures + 1))
          fi
        fi
      else
        echo "public_media=warning_playlist_failed origin=$public_origin stream=$public_stream"
      fi
    else
      echo "public_media=warning_no_stream_candidate"
    fi
  fi

  if curl -fsS --max-time 8 "${curl_headers[@]}" "$api_base/api/system/history?range=1h" > "$history_body"; then
    echo "system_history=ok"
  else
    echo "system_history=warning_failed"
  fi

  if [[ "${#SERVICES[@]}" -gt 1 ]]; then
    if curl -fsS --max-time 8 "${curl_headers[@]}" "$api_base/api/onvif/events/subscriptions" > "$subscriptions_body"; then
      echo "onvif_subscriptions=ok"
    else
      echo "onvif_subscriptions=warning_failed"
    fi
  fi

  local ffmpeg_cli_count
  ffmpeg_cli_count="$(
    ps -eo comm=,args= |
      awk -v root="$DVR_ROOT/segments/" '
        $1 == "ffmpeg" &&
        index($0, " -f hls ") > 0 &&
        index($0, " -hls_segment_filename ") > 0 &&
        index($0, root) > 0 { n++ }
        END { print n + 0 }
      '
  )"
  echo "ingest_ffmpeg_cli_processes=$ffmpeg_cli_count max_allowed=$ffmpeg_cli_max"
  if [[ "$ALLOW_FFMPEG_CLI" != "1" && "$ffmpeg_cli_count" -gt "$ffmpeg_cli_max" ]]; then
    failures=$((failures + 1))
  fi

  if systemd_available && [[ -n "$SMOKE_JOURNAL_SINCE" ]]; then
    local journal_license_errors
    journal_license_errors="$(
      journalctl -u "$PRIMARY_SERVICE" --since "$SMOKE_JOURNAL_SINCE" --no-pager 2>/dev/null |
        grep -Eci 'fingerprint does not match|license verification failed|license_required|license_expired|license_lease_expired|invalid license' || true
    )"
    echo "journal_license_errors=$journal_license_errors"
    if [[ "$journal_license_errors" -gt 0 ]]; then
      failures=$((failures + 1))
    fi
  fi

  echo "smoke_failures=$failures"
  [[ "$failures" -eq 0 ]]
}

wait_for_runtime_ready() {
  local deadline=$((SECONDS + WAIT_SECONDS))
  local service state code

  log "waiting up to $WAIT_SECONDS seconds for service/API readiness before smoke"

  while true; do
    local services_ready=1
    for service in "${SERVICES[@]}"; do
      state="$(systemctl is-active "$service" 2>/dev/null || true)"
      if [[ "$state" != "active" ]]; then
        services_ready=0
        break
      fi
    done

    if [[ "$services_ready" == "1" ]]; then
      code="$(
        curl -sS -o /dev/null -w '%{http_code}' --max-time 2 \
          "http://127.0.0.1:$PORT/api/system/version" 2>/dev/null || true
      )"
      if [[ -n "$code" && "$code" != "000" ]]; then
        log "service/API ready for smoke"
        return 0
      fi
    fi

    if ((SECONDS >= deadline)); then
      warn "service/API not ready after $WAIT_SECONDS seconds; running smoke anyway"
      return 0
    fi

    sleep 1
  done
}

run_smoke() {
  if [[ "$SKIP_START" == "1" || "$SKIP_SMOKE" == "1" ]]; then
    log "smoke skipped"
    printf 'smoke_skipped=true\n' >> "$SMOKE_LOG"
    return 0
  fi

  need_cmd curl
  wait_for_runtime_ready

  set +e
  smoke_inner > >(tee -a "$SMOKE_LOG") 2>&1
  local status=$?
  set -e
  return "$status"
}

copy_manifest_to_state() {
  if [[ -f "$WORK_MANIFEST" && -d "$STATE_DIR" ]]; then
    install -m 0644 "$WORK_MANIFEST" "$STATE_DIR/installed-artifact-manifest.json"
  fi
}

copy_artifact_contract_to_state() {
  if [[ -f "$WORK_ARTIFACT_JSON" && -d "$STATE_DIR" ]]; then
    install -m 0644 "$WORK_ARTIFACT_JSON" "$STATE_DIR/installed-artifact-contract.json"
  fi
}

clear_hot_patch_runtime_state() {
  local update_dir="$STATE_DIR/update"

  [[ -d "$update_dir" ]] || return 0
  rm -f -- "$update_dir/hot_patch_status.json" "$update_dir/hot-patches/journal.json" 2>/dev/null || true
}

copy_manifest_to_source() {
  if [[ -n "$MANIFEST_PATH" && -f "$WORK_MANIFEST" ]]; then
    cp "$WORK_MANIFEST" "$MANIFEST_PATH"
  fi
}

update_manifest() {
  local status="$1"
  local rollback_status="${2:-not_needed}"

  if [[ -z "$WORK_MANIFEST" || ! -f "$WORK_MANIFEST" ]]; then
    return 0
  fi

  if ! command -v python3 >/dev/null 2>&1; then
    warn "python3 is missing; manifest update skipped"
    return 0
  fi

  INSTALL_STATUS="$status" \
  ROLLBACK_STATUS="$rollback_status" \
  INSTALLED_AT="$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
  INSTALLER_VERSION="$INSTALLER_VERSION" \
  INSTALL_DIR="$INSTALL_DIR" \
  RUNTIME_INSTALL_DIR="$(runtime_install_dir)" \
  INSTALLED_RELEASE_ID="$INSTALLED_RELEASE_ID" \
  INSTALLED_RELEASE_DIR="$INSTALLED_RELEASE_DIR" \
  INSTALLED_ANCHOR_ID="$INSTALLED_ANCHOR_ID" \
  INSTALLED_ANCHOR_SO="$INSTALLED_ANCHOR_SO" \
  INSTALLED_ANCHOR_METADATA="$INSTALLED_ANCHOR_METADATA" \
  STATE_DIR="$STATE_DIR" \
  CONFIG_PATH="$CONFIG_PATH" \
  TMP_DIR="$TMP_DIR" \
  BACKUP_DIR="$BACKUP_DIR" \
  KEEP_BACKUP="$KEEP_BACKUP" \
  ROLLBACK_LICENSE_STATE="$ROLLBACK_LICENSE_STATE" \
  REPAIR_MODE="$REPAIR_MODE" \
  SERVICE_LIST="${SERVICES[*]}" \
  ARTIFACT_PATH="$ARTIFACT_PATH" \
  ARTIFACT_JSON_PATH="$ARTIFACT_JSON_PATH" \
  WORK_ARTIFACT="$WORK_ARTIFACT" \
  WORK_ARTIFACT_JSON="$WORK_ARTIFACT_JSON" \
  SMOKE_LOG="$SMOKE_LOG" \
  python3 - "$WORK_MANIFEST" <<'PY'
import json
import os
import socket
import sys
from pathlib import Path

manifest_path = Path(sys.argv[1])
try:
    manifest = json.loads(manifest_path.read_text())
except Exception:
    manifest = {}

smoke_path = Path(os.environ["SMOKE_LOG"])
if smoke_path.exists():
    smoke_lines = smoke_path.read_text(errors="replace").splitlines()
else:
    smoke_lines = []

services = [service for service in os.environ["SERVICE_LIST"].split(" ") if service]

install = dict(manifest.get("install") or {})
install.update(
    {
        "status": os.environ["INSTALL_STATUS"],
        "rollbackStatus": os.environ["ROLLBACK_STATUS"],
        "installedAt": os.environ["INSTALLED_AT"],
        "installedBy": socket.gethostname(),
        "layout": "versioned",
        "releaseId": os.environ["INSTALLED_RELEASE_ID"] or None,
        "releaseRoot": os.environ["RUNTIME_INSTALL_DIR"],
        "releasePath": os.environ["INSTALLED_RELEASE_DIR"] or None,
        "anchor": (
            {
                "id": os.environ["INSTALLED_ANCHOR_ID"],
                "path": os.environ["INSTALLED_ANCHOR_SO"] or None,
                "metadataPath": os.environ["INSTALLED_ANCHOR_METADATA"] or None,
            }
            if os.environ["INSTALLED_ANCHOR_ID"]
            else None
        ),
        "installDir": os.environ["INSTALL_DIR"],
        "stateDir": os.environ["STATE_DIR"],
        "configPath": os.environ["CONFIG_PATH"],
        "tmpDir": os.environ["TMP_DIR"],
        "services": services,
        "repairMode": os.environ["REPAIR_MODE"] == "1",
        "sourceArtifactPath": os.environ["ARTIFACT_PATH"],
        "sourceArtifactJsonPath": os.environ["ARTIFACT_JSON_PATH"] or None,
        "stagedArtifactPath": os.environ["WORK_ARTIFACT"],
        "stagedArtifactJsonPath": os.environ["WORK_ARTIFACT_JSON"] or None,
        "backupDir": os.environ["BACKUP_DIR"] if os.environ["KEEP_BACKUP"] == "1" else None,
        "installer": {
            "script": "scripts/install-protected-artifact.sh",
            "version": int(os.environ["INSTALLER_VERSION"]),
        },
        "smokeResult": {
            "status": os.environ["INSTALL_STATUS"],
            "logTail": smoke_lines[-200:],
        },
        "rollbackLicenseState": os.environ["ROLLBACK_LICENSE_STATE"] == "1",
    }
)

manifest["install"] = install
manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
PY

  MANIFEST_UPDATED=1
  copy_manifest_to_state || true
  copy_artifact_contract_to_state || true
  clear_hot_patch_runtime_state || true
  copy_manifest_to_source || true
}

persist_rollback_state() {
  [[ -n "$PREVIOUS_RELEASE_ID" && -n "$PREVIOUS_RELEASE_DIR" ]] || return 0
  [[ -d "$PREVIOUS_RELEASE_DIR" ]] || return 0
  [[ -n "$INSTALLED_RELEASE_ID" && -n "$INSTALLED_RELEASE_DIR" ]] || return 0

  local rollback_dir rollback_state_dir tmp_state_dir state_source name target_tmp
  rollback_dir="$(dirname "$ROLLBACK_STATE_PATH")"
  rollback_state_dir="$rollback_dir/rollback-state"
  tmp_state_dir="$rollback_dir/.rollback-state.new-$TS-$$"
  target_tmp="$ROLLBACK_STATE_PATH.tmp-$TS-$$"

  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$rollback_dir"
  rm -rf "$tmp_state_dir" "$target_tmp"
  install -d -m 0750 "$tmp_state_dir/state"

  for name in \
    installed-anchor.json \
    current-anchor.json \
    current_anchor.so \
    license_anchor.so \
    anchors-current.json \
    installed-artifact-manifest.json \
    installed-artifact-contract.json; do
    state_source="$BACKUP_DIR/state/$name"
    if [[ -e "$state_source" ]]; then
      cp -a "$state_source" "$tmp_state_dir/state/$name"
    elif [[ -e "$state_source.missing" ]]; then
      : > "$tmp_state_dir/state/$name.missing"
    fi
  done

  ROLLBACK_STATE_DIR="$rollback_state_dir" \
  PREVIOUS_RELEASE_ID="$PREVIOUS_RELEASE_ID" \
  PREVIOUS_RELEASE_DIR="$PREVIOUS_RELEASE_DIR" \
  CURRENT_RELEASE_ID="$INSTALLED_RELEASE_ID" \
  CURRENT_RELEASE_DIR="$INSTALLED_RELEASE_DIR" \
  SERVICE_LIST="${SERVICES[*]}" \
  python3 - "$target_tmp" <<'PY'
import json
import os
import socket
import sys
from datetime import datetime, timezone
from pathlib import Path

path = Path(sys.argv[1])
services = [item for item in os.environ["SERVICE_LIST"].split(" ") if item]
doc = {
    "schema": "sesame-dvr-rollback-state-v1",
    "available": True,
    "createdAt": datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
    "createdBy": socket.gethostname(),
    "stateDir": os.environ["ROLLBACK_STATE_DIR"],
    "previous": {
        "releaseId": os.environ["PREVIOUS_RELEASE_ID"],
        "releasePath": os.environ["PREVIOUS_RELEASE_DIR"],
    },
    "current": {
        "releaseId": os.environ["CURRENT_RELEASE_ID"],
        "releasePath": os.environ["CURRENT_RELEASE_DIR"],
    },
    "services": services,
}
path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
PY

  rm -rf "$rollback_state_dir"
  mv "$tmp_state_dir" "$rollback_state_dir"
  mv "$target_tmp" "$ROLLBACK_STATE_PATH"
  chown -R "$SERVICE_USER:$SERVICE_GROUP" "$rollback_dir" 2>/dev/null || true
  chmod 0640 "$ROLLBACK_STATE_PATH" 2>/dev/null || true
  log "saved rollback target $PREVIOUS_RELEASE_ID at $ROLLBACK_STATE_PATH"
}

rollback_install() {
  log "rolling back install"
  set +e

  if systemd_available; then
    local service
    for ((idx=${#SERVICES[@]}-1; idx>=0; idx--)); do
      service="${SERVICES[$idx]}"
      systemctl stop "$service" 2>/dev/null || true
    done
  fi

  rm -rf "$NEW_INSTALL_DIR" "$NEW_ANCHOR_SO" "$NEW_ANCHOR_METADATA"
  if [[ -e "$BACKUP_DIR/opt-sesame-dvr" ]]; then
    rm -rf "$INSTALL_DIR"
    cp -a "$BACKUP_DIR/opt-sesame-dvr" "$INSTALL_DIR"
  elif [[ -e "$OLD_INSTALL_DIR" ]]; then
    rm -rf "$INSTALL_DIR"
    mv "$OLD_INSTALL_DIR" "$INSTALL_DIR"
  else
    rm -rf "$INSTALL_DIR"
  fi

  if [[ "$ROLLBACK_LICENSE_STATE" == "1" ]]; then
    restore_state_file "license.json" "$STATE_DIR/license.json"
    restore_state_file "license-lease.json" "$STATE_DIR/license-lease.json"
    restore_state_file "license-renewal.json" "$STATE_DIR/license-renewal.json"
  else
    log "leaving current license/lease state in place during artifact rollback"
  fi
  restore_state_file "installed-anchor.json" "$STATE_DIR/installed-anchor.json"
  restore_state_file "current-anchor.json" "$STATE_DIR/current-anchor.json"
  restore_state_file "current_anchor.so" "$STATE_DIR/current_anchor.so"
  restore_state_file "license_anchor.so" "$STATE_DIR/license_anchor.so"
  restore_state_file "anchors-current.json" "$STATE_DIR/anchors/current.json"
  restore_state_file "config.json" "$CONFIG_PATH"
  restore_state_file "sesame-dvr.env" "$ENV_FILE"
  restore_state_file "installed-artifact-manifest.json" "$STATE_DIR/installed-artifact-manifest.json"
  restore_state_file "installed-artifact-contract.json" "$STATE_DIR/installed-artifact-contract.json"

  if [[ "$SKIP_START" != "1" && systemd_available ]]; then
    local service
    for service in "${SERVICES[@]}"; do
      restore_systemd_unit "$service"
    done
    systemctl daemon-reload 2>/dev/null || true
    systemctl restart "${SERVICES[@]}" 2>/dev/null || true
  fi

  set -e
}

cleanup_temp_dirs() {
  local path

  while IFS= read -r -d '' path; do
    if [[ "$path" == "$WORK_DIR" || "$path" == "$STAGE_DIR" || "$path" == "$BACKUP_DIR" ]]; then
      continue
    fi

    rm_rf_best_effort "$path" "old temp dir"
  done < <(
    find "$TMP_DIR" -maxdepth 1 -mmin +1440 \
      \( \
      -name 'sesame-dvr-artifact-*' -o \
      -name 'sesame-dvr-release-test-*' -o \
      -name 'sesame-dvr-install-backup-*' -o \
      -name 'sesame-dvr-update.*' -o \
      -name 'sesame-dvr-release-tmp-preflight-*' -o \
      -name 'sesame-dvr-release-tmp-fingerprint-*' \
      \) -print0 2>/dev/null || true
  )
}

cleanup_current_temp_dirs() {
  rm_rf_best_effort "$WORK_DIR" "work dir"
  rm_rf_best_effort "$STAGE_DIR" "staged release dir"
  rm_rf_best_effort "$BACKUP_DIR" "backup dir"
  rm_rf_best_effort "$TMP_DIR/sesame-dvr-release-tmp-preflight-$TS" "preflight release tmp"
  rm_rf_best_effort "$TMP_DIR/sesame-dvr-release-tmp-fingerprint-$TS" "fingerprint release tmp"
}

rm_rf_best_effort() {
  local path="$1"
  local label="${2:-temp path}"

  [[ -n "$path" ]] || return 0
  [[ -e "$path" || -L "$path" ]] || return 0

  if ! rm -rf -- "$path"; then
    warn "could not remove $label: $path"
  fi
}

cleanup_old_release_dirs() {
  if [[ "$RELEASES_KEEP" == "0" ]]; then
    log "release cleanup disabled by SESAME_DVR_RELEASES_KEEP=0"
    return 0
  fi

  local releases_dir="$INSTALL_DIR/releases"
  [[ -d "$releases_dir" ]] || return 0

  local releases_resolved
  releases_resolved="$(readlink -f "$releases_dir" 2>/dev/null || true)"
  [[ -n "$releases_resolved" ]] || return 0

  local keep_paths=()
  local path resolved

  for path in "$INSTALLED_RELEASE_DIR" "$PREVIOUS_RELEASE_DIR" "$INSTALL_DIR/current"; do
    [[ -n "$path" ]] || continue
    resolved="$(readlink -f "$path" 2>/dev/null || true)"
    [[ -n "$resolved" && -d "$resolved" ]] || continue
    case "$resolved" in
      "$releases_resolved/"*) keep_paths+=("$resolved") ;;
    esac
  done

  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    resolved="$(readlink -f "$path" 2>/dev/null || true)"
    [[ -n "$resolved" && -d "$resolved" ]] || continue
    case "$resolved" in
      "$releases_resolved/"*) keep_paths+=("$resolved") ;;
    esac
  done < <(
    find "$releases_resolved" -mindepth 1 -maxdepth 1 -type d ! -name '.*' \
      -printf '%T@ %p\n' 2>/dev/null | sort -rn |
      awk -v limit="$RELEASES_KEEP" 'NR <= limit { $1 = ""; sub(/^ /, ""); print }'
  )

  local release_dir release_resolved keep_path kept removed=0
  while IFS= read -r -d '' release_dir; do
    release_resolved="$(readlink -f "$release_dir" 2>/dev/null || true)"
    [[ -n "$release_resolved" && -d "$release_resolved" ]] || continue
    case "$release_resolved" in
      "$releases_resolved/"*) ;;
      *)
        warn "skipping release cleanup outside releases dir: $release_dir"
        continue
        ;;
    esac

    kept=0
    for keep_path in "${keep_paths[@]}"; do
      if [[ "$release_resolved" == "$keep_path" ]]; then
        kept=1
        break
      fi
    done
    [[ "$kept" == "1" ]] && continue

    log "removing old release dir: $release_dir"
    rm_rf_best_effort "$release_dir" "old release dir"
    removed=$((removed + 1))
  done < <(find "$releases_resolved" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -print0 2>/dev/null)

  if [[ "$removed" -gt 0 ]]; then
    log "release cleanup removed $removed old release dir(s); kept newest=$RELEASES_KEEP plus current/rollback"
  fi
}

safe_rm_rf() {
  local path="$1"
  local label="$2"

  while [[ "$path" != "/" && "$path" == */ ]]; do
    path="${path%/}"
  done

  if [[ -z "$path" || "$path" != /* || "$path" == "/" ]]; then
    die "refusing to remove unsafe $label path: ${path:-<empty>}"
  fi

  if [[ -e "$path" || -L "$path" ]]; then
    log "removing $label: $path"
    rm -rf -- "$path"
  fi
}

safe_rm_file() {
  local path="$1"
  local label="$2"

  while [[ "$path" != "/" && "$path" == */ ]]; do
    path="${path%/}"
  done

  if [[ -z "$path" || "$path" != /* || "$path" == "/" ]]; then
    die "refusing to remove unsafe $label path: ${path:-<empty>}"
  fi

  if [[ -e "$path" || -L "$path" ]]; then
    log "removing $label: $path"
    rm -f -- "$path"
  fi
}

disable_service_if_present() {
  local service="$1"
  [[ -n "$service" ]] || return 0

  if service_exists "$service"; then
    log "disabling and stopping $service"
    systemctl disable --now "$service" >/dev/null 2>&1 || true
  fi
}

remove_systemd_unit_file() {
  local service="$1"
  [[ -n "$service" ]] || return 0

  safe_rm_file "/etc/systemd/system/$service.service" "systemd unit"
}

uninstall_systemd_glue() {
  local service

  if systemd_available && [[ "$SKIP_START" != "1" ]]; then
    disable_service_if_present "$ROLLBACK_SERVICE"
    disable_service_if_present "$UPDATE_SERVICE"
    for ((idx=${#SERVICES[@]}-1; idx>=0; idx--)); do
      service="${SERVICES[$idx]}"
      disable_service_if_present "$service"
    done
  elif [[ "$SKIP_START" == "1" ]]; then
    warn "service stop/disable skipped by --skip-start"
  else
    warn "systemd is not available; removing unit files only"
  fi

  remove_systemd_unit_file "$UPDATE_SERVICE"
  remove_systemd_unit_file "$ROLLBACK_SERVICE"
  for service in "${SERVICES[@]}"; do
    remove_systemd_unit_file "$service"
  done

  safe_rm_file "/etc/sudoers.d/$UPDATE_SERVICE" "update sudoers rule"
  safe_rm_file "$UPDATE_RUNNER_PATH" "update root runner"
  safe_rm_file "$UPDATER_PATH" "update command"

  if systemd_available; then
    systemctl daemon-reload || true
    systemctl reset-failed "$UPDATE_SERVICE" "$ROLLBACK_SERVICE" "${SERVICES[@]}" >/dev/null 2>&1 || true
  fi
}

run_uninstall() {
  log "uninstalling Sesame DVR runtime"

  uninstall_systemd_glue
  safe_rm_rf "$INSTALL_DIR" "install dir"

  if [[ "$PURGE_STATE" == "1" ]]; then
    safe_rm_rf "$STATE_DIR" "state dir"
  else
    log "preserving state dir: $STATE_DIR"
  fi

  if [[ "$PURGE_ARCHIVES" == "1" ]]; then
    safe_rm_rf "$DVR_ROOT/segments" "archive segments"
  else
    log "preserving archive segments: $DVR_ROOT/segments"
  fi

  cleanup_temp_dirs
  log "uninstall completed"
}

finish() {
  local status=$?

  if [[ "$UNINSTALL_MODE" == "1" ]]; then
    if [[ "$status" -ne 0 ]]; then
      warn "uninstall failed with status $status"
    fi
    exit "$status"
  fi

  if [[ "$status" -ne 0 ]]; then
    if [[ "$FINGERPRINT_ONLY" == "1" ]]; then
      warn "fingerprint bootstrap failed with status $status"
    elif [[ "$PREFLIGHT_ONLY" == "1" ]]; then
      warn "preflight failed with status $status"
    else
      warn "install failed with status $status"
    fi

    if [[ "$FINGERPRINT_ONLY" == "1" || "$PREFLIGHT_ONLY" == "1" ]]; then
      if [[ -n "$WORK_DIR" ]]; then
        warn "kept work dir for debugging: $WORK_DIR"
      fi
      if [[ -n "$STAGE_DIR" ]]; then
        warn "kept staged release dir for debugging: $STAGE_DIR"
      fi
      exit "$status"
    fi

    local rollback_status="not_needed"
    if [[ "$SWITCH_STARTED" == "1" ]]; then
      write_update_stage "rollback" "Rolling back failed install" || true
      if rollback_install; then
        rollback_status="success"
      else
        rollback_status="failed"
      fi
    fi
    update_manifest "failed" "$rollback_status" || true
    if [[ -n "$WORK_DIR" ]]; then
      warn "kept work dir for debugging: $WORK_DIR"
    fi
    if [[ -n "$STAGE_DIR" ]]; then
      warn "kept staged release dir for debugging: $STAGE_DIR"
    fi
    if [[ -n "$BACKUP_DIR" ]]; then
      warn "kept backup dir: $BACKUP_DIR"
    fi
    exit "$status"
  fi

  if [[ "$FINGERPRINT_ONLY" == "1" || "$PREFLIGHT_ONLY" == "1" ]]; then
    cleanup_current_temp_dirs
    exit 0
  fi

  if [[ "$MANIFEST_UPDATED" != "1" ]]; then
    update_manifest "success" "not_needed" || true
  fi

  rm_rf_best_effort "$NEW_INSTALL_DIR" "new install staging dir"
  rm_rf_best_effort "$OLD_INSTALL_DIR" "old install staging dir"
  if [[ "$KEEP_BACKUP" != "1" ]]; then
    rm_rf_best_effort "$BACKUP_DIR" "backup dir"
  fi
  cleanup_temp_dirs
  exit 0
}
trap finish EXIT

main() {
  if [[ "$(id -u)" != "0" ]]; then
    die "must run as root"
  fi

  need_cmd find
  need_cmd awk

  resolve_inputs
  select_services
  adopt_existing_service_identity
  maybe_detect_existing_nginx_publication
  validate_public_service_settings

  if [[ "$UNINSTALL_MODE" == "1" ]]; then
    run_uninstall
    return 0
  fi

  need_cmd file
  need_cmd grep
  need_cmd install
  need_cmd ps
  need_cmd sha256sum
  need_cmd tar

  prepare_workspace
  load_artifact_contract
  validate_anchor_inputs
  verify_checksum
  verify_artifact_signature
  need_artifact_decompressor
  check_archive_contents
  ensure_user_group
  prepare_runtime_tmp_dirs
  prepare_workspace_permissions

  if [[ "$FINGERPRINT_ONLY" == "1" ]]; then
    unpack_artifact
    fingerprint_only
    return 0
  fi

  write_update_stage "preflight" "Running protected artifact preflight"
  unpack_and_preflight

  if [[ "$PREFLIGHT_ONLY" == "1" ]]; then
    log "preflight completed successfully"
    return 0
  fi

  write_update_stage "installing" "Installing protected artifact"
  backup_current_install
  stop_services
  install_release_files
  install_state_files
  maybe_write_systemd_units
  install_needrestart_policy
  install_apport_policy
  install_support_tools
  write_update_stage "restarting" "Restarting Sesame DVR services"
  start_services
  configure_nginx_public_service
  maybe_open_public_firewall
  configure_acme_certificate
  run_smoke
  update_manifest "success" "not_needed"
  persist_rollback_state
  cleanup_old_release_dirs

  log "installed Sesame DVR artifact successfully"
  print_public_service_info
}

main "$@"
