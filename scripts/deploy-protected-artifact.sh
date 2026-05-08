#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCAL_INSTALLER="$ROOT_DIR/scripts/install-protected-artifact.sh"

SERVER=""
ARTIFACT_DIR=""
REMOTE_TMP_DIR="/var/dvr/tmp"
REMOTE_ARTIFACT_DIR=""
REMOTE_INSTALLER="/usr/local/sbin/install-protected-artifact.sh"
ACTION=""
ONVIF_MODE=""
MANAGEMENT_TOKEN=""
PUBLISH_SERVICE=0
PUBLISH_HTTP_PORT=""
PUBLISH_SERVER_NAME=""
PUBLISH_ACME=0
ACME_EMAIL=""
ACME_STAGING=0
PORT=""
ONVIF_PORT=""
WAIT_SECONDS=""
KEEP_BACKUP=0
SKIP_START=0
KEEP_REMOTE_ARTIFACT=0
EXTRA_REMOTE_ARGS=()
LOCAL_TAR_CREATE_FLAGS=()

usage() {
  cat <<USAGE
Usage:
  $SCRIPT_NAME --server <ssh-target> --artifact-dir <dir> (--fingerprint-only | --preflight-only | --install) [options]

Options:
  --server <target>          SSH target, e.g. root@onvif.mlzone.ru.
  --artifact-dir <dir>       Local protected artifact directory.
  --remote-tmp-dir <path>    Remote tmp root. Default: /var/dvr/tmp.
  --remote-artifact-dir PATH Remote artifact dir. Default: <remote-tmp-dir>/<artifact basename>.
  --remote-installer PATH    Remote installer path. Default: /usr/local/sbin/install-protected-artifact.sh.

Actions:
  --fingerprint-only         Run remote installer in fingerprint-only mode.
  --preflight-only           Run remote installer in preflight-only mode.
  --install                  Run full remote install/update.

Remote installer options:
  --with-onvif-service       Pass through to remote installer.
  --no-onvif-service         Pass through to remote installer.
  --management-token TOKEN   Pass through to remote installer.
  --publish-service          Pass through to remote installer.
  --publish-http-port PORT   Pass through to remote installer.
  --publish-server-name NAME Pass through to remote installer.
  --publish-acme             Pass through to remote installer.
  --acme-email EMAIL         Pass through to remote installer.
  --acme-staging             Pass through to remote installer.
  --port PORT                Pass through to remote installer.
  --onvif-port PORT          Pass through to remote installer.
  --wait-seconds SECONDS     Pass through to remote installer.
  --keep-backup              Pass through to remote installer.
  --skip-start               Pass through to remote installer.
  --keep-remote-artifact     Keep uploaded remote artifact dir after success.
  --remote-arg ARG           Extra raw argument for remote installer. Can be repeated.
  -h, --help                 Show this help.

The wrapper uploads via tar-over-ssh instead of scp/rsync, then executes the
server-side installer. It never builds Sesame DVR on the target host.
USAGE
}

die() {
  printf '%s: %s\n' "$SCRIPT_NAME" "$*" >&2
  exit 1
}

log() {
  printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

require_arg() {
  local name="$1"
  local value="${2:-}"
  if [[ -z "$value" ]]; then
    die "$name requires a value"
  fi
}

quote() {
  printf '%q' "$1"
}

detect_local_tar_create_flags() {
  local tmp flag
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/sesame-dvr-tar-probe.XXXXXX")"
  printf probe > "$tmp/probe"

  for flag in --no-xattrs --no-mac-metadata --disable-copyfile; do
    if COPYFILE_DISABLE=1 tar "$flag" -C "$tmp" -cf "$tmp/probe.tar" probe >/dev/null 2>&1; then
      LOCAL_TAR_CREATE_FLAGS+=("$flag")
    fi
    rm -f "$tmp/probe.tar"
  done

  rm -rf "$tmp"
}

tar_stream() {
  local base_dir="$1"
  shift
  COPYFILE_DISABLE=1 tar "${LOCAL_TAR_CREATE_FLAGS[@]}" -C "$base_dir" -cf - "$@"
}

set_action() {
  local action="$1"
  if [[ -n "$ACTION" && "$ACTION" != "$action" ]]; then
    die "choose exactly one action"
  fi
  ACTION="$action"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --server)
      require_arg "$1" "${2:-}"
      SERVER="$2"
      shift 2
      ;;
    --artifact-dir)
      require_arg "$1" "${2:-}"
      ARTIFACT_DIR="$2"
      shift 2
      ;;
    --remote-tmp-dir)
      require_arg "$1" "${2:-}"
      REMOTE_TMP_DIR="$2"
      shift 2
      ;;
    --remote-artifact-dir)
      require_arg "$1" "${2:-}"
      REMOTE_ARTIFACT_DIR="$2"
      shift 2
      ;;
    --remote-installer)
      require_arg "$1" "${2:-}"
      REMOTE_INSTALLER="$2"
      shift 2
      ;;
    --fingerprint-only)
      set_action "fingerprint-only"
      shift
      ;;
    --preflight-only)
      set_action "preflight-only"
      shift
      ;;
    --install)
      set_action "install"
      shift
      ;;
    --with-onvif-service)
      ONVIF_MODE="with"
      shift
      ;;
    --no-onvif-service)
      ONVIF_MODE="no"
      shift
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
    --publish-http-port)
      require_arg "$1" "${2:-}"
      PUBLISH_HTTP_PORT="$2"
      shift 2
      ;;
    --publish-server-name)
      require_arg "$1" "${2:-}"
      PUBLISH_SERVER_NAME="$2"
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
      PUBLISH_ACME=1
      ACME_STAGING=1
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
    --wait-seconds)
      require_arg "$1" "${2:-}"
      WAIT_SECONDS="$2"
      shift 2
      ;;
    --keep-backup)
      KEEP_BACKUP=1
      shift
      ;;
    --skip-start)
      SKIP_START=1
      shift
      ;;
    --keep-remote-artifact)
      KEEP_REMOTE_ARTIFACT=1
      shift
      ;;
    --remote-arg)
      require_arg "$1" "${2:-}"
      EXTRA_REMOTE_ARGS+=("$2")
      shift 2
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

if [[ -z "$SERVER" ]]; then
  usage >&2
  die "--server is required"
fi

if [[ -z "$ARTIFACT_DIR" ]]; then
  usage >&2
  die "--artifact-dir is required"
fi

if [[ -z "$ACTION" ]]; then
  usage >&2
  die "choose --fingerprint-only, --preflight-only, or --install"
fi

if [[ ! -d "$ARTIFACT_DIR" ]]; then
  die "artifact directory does not exist: $ARTIFACT_DIR"
fi

if [[ ! -x "$LOCAL_INSTALLER" ]]; then
  die "local installer is missing or not executable: $LOCAL_INSTALLER"
fi

ARTIFACT_DIR="$(cd "$ARTIFACT_DIR" && pwd)"

if [[ -z "$REMOTE_ARTIFACT_DIR" ]]; then
  REMOTE_ARTIFACT_DIR="$REMOTE_TMP_DIR/$(basename "$ARTIFACT_DIR")"
fi

remote_installer_args=(--artifact-dir "$REMOTE_ARTIFACT_DIR")
case "$ACTION" in
  fingerprint-only) remote_installer_args=(--fingerprint-only --fingerprint-format raw "${remote_installer_args[@]}") ;;
  preflight-only) remote_installer_args=(--preflight-only "${remote_installer_args[@]}") ;;
  install) ;;
  *) die "invalid action: $ACTION" ;;
esac

case "$ONVIF_MODE" in
  with) remote_installer_args+=(--with-onvif-service) ;;
  no) remote_installer_args+=(--no-onvif-service) ;;
  "") ;;
  *) die "invalid ONVIF mode: $ONVIF_MODE" ;;
esac

if [[ -n "$MANAGEMENT_TOKEN" ]]; then
  remote_installer_args+=(--management-token "$MANAGEMENT_TOKEN")
fi
if [[ "$PUBLISH_SERVICE" == "1" ]]; then
  remote_installer_args+=(--publish-service)
fi
if [[ -n "$PUBLISH_HTTP_PORT" ]]; then
  remote_installer_args+=(--publish-http-port "$PUBLISH_HTTP_PORT")
fi
if [[ -n "$PUBLISH_SERVER_NAME" ]]; then
  remote_installer_args+=(--publish-server-name "$PUBLISH_SERVER_NAME")
fi
if [[ "$PUBLISH_ACME" == "1" ]]; then
  remote_installer_args+=(--publish-acme)
fi
if [[ -n "$ACME_EMAIL" ]]; then
  remote_installer_args+=(--acme-email "$ACME_EMAIL")
fi
if [[ "$ACME_STAGING" == "1" ]]; then
  remote_installer_args+=(--acme-staging)
fi
if [[ -n "$PORT" ]]; then
  remote_installer_args+=(--port "$PORT")
fi
if [[ -n "$ONVIF_PORT" ]]; then
  remote_installer_args+=(--onvif-port "$ONVIF_PORT")
fi
if [[ -n "$WAIT_SECONDS" ]]; then
  remote_installer_args+=(--wait-seconds "$WAIT_SECONDS")
fi
if [[ "$KEEP_BACKUP" == "1" ]]; then
  remote_installer_args+=(--keep-backup)
fi
if [[ "$SKIP_START" == "1" ]]; then
  remote_installer_args+=(--skip-start)
fi
if [[ "${#EXTRA_REMOTE_ARGS[@]}" -gt 0 ]]; then
  remote_installer_args+=("${EXTRA_REMOTE_ARGS[@]}")
fi

remote_installer_args_quoted=()
for arg in "${remote_installer_args[@]}"; do
  remote_installer_args_quoted+=("$(quote "$arg")")
done

remote_script_dir="$(dirname "$REMOTE_INSTALLER")"
detect_local_tar_create_flags

log "uploading installer to $SERVER:$REMOTE_INSTALLER"
tar_stream "$ROOT_DIR" scripts/install-protected-artifact.sh |
  ssh -o BatchMode=yes "$SERVER" \
    "install -d -m 0755 $(quote "$remote_script_dir") && tar --strip-components=1 -C $(quote "$remote_script_dir") -xf - && chmod 0755 $(quote "$REMOTE_INSTALLER")"

log "uploading artifact to $SERVER:$REMOTE_ARTIFACT_DIR"
tar_stream "$ARTIFACT_DIR" . |
  ssh -o BatchMode=yes "$SERVER" \
    "rm -rf $(quote "$REMOTE_ARTIFACT_DIR") && install -d -m 0755 $(quote "$REMOTE_ARTIFACT_DIR") && tar -C $(quote "$REMOTE_ARTIFACT_DIR") -xf -"

log "running remote installer action: $ACTION"
ssh -o BatchMode=yes "$SERVER" \
  "$(quote "$REMOTE_INSTALLER") ${remote_installer_args_quoted[*]}"

if [[ "$KEEP_REMOTE_ARTIFACT" != "1" ]]; then
  log "cleaning remote artifact dir: $REMOTE_ARTIFACT_DIR"
  ssh -o BatchMode=yes "$SERVER" \
    "rm -rf $(quote "$REMOTE_ARTIFACT_DIR")"
fi
