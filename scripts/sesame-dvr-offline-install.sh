#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"

BUNDLE_DIR=""
BUNDLE_PATH=""
INSTALLER_PATH=""
TMP_DIR="/var/dvr/tmp"
KEEP_WORK_DIR=0
REQUIRE_ARTIFACT_SIGNATURE=0
INSTALLER_ARGS=()
WORK_DIR=""

usage() {
  cat <<USAGE
Usage:
  $SCRIPT_NAME --bundle-dir <dir> [installer options]
  $SCRIPT_NAME --bundle <tar.gz|tar.zst> [installer options]

Offline Sesame DVR install/update wrapper. It does not contact artifact or
license servers. The bundle directory must contain an artifact package,
artifact.json, sha256.txt, signed license.json, optional license-lease.json,
optional anchor.json/license_anchor.so, and optional detached artifact signature
plus release-signing-public.pem.

Options:
  --bundle-dir DIR             Local offline bundle directory.
  --bundle FILE                Local tar.gz/tar.zst bundle containing the files.
  --installer PATH             Local install-protected-artifact.sh.
  --tmp-dir DIR                Default: /var/dvr/tmp.
  --require-artifact-signature Require detached artifact signature verification.
  --keep-work-dir              Keep extracted bundle directory for debugging.
  -h, --help                   Show this help.

All other options are passed through to install-protected-artifact.sh.
USAGE
}

log() {
  printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

die() {
  printf '%s: %s\n' "$SCRIPT_NAME" "$*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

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

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bundle-dir)
      BUNDLE_DIR="${2:?}"
      shift 2
      ;;
    --bundle)
      BUNDLE_PATH="${2:?}"
      shift 2
      ;;
    --installer)
      INSTALLER_PATH="${2:?}"
      shift 2
      ;;
    --tmp-dir)
      TMP_DIR="${2:?}"
      INSTALLER_ARGS+=("$1" "$2")
      shift 2
      ;;
    --require-artifact-signature)
      REQUIRE_ARTIFACT_SIGNATURE=1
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
      INSTALLER_ARGS+=("$1")
      shift
      ;;
  esac
done

if [[ "$(id -u)" != "0" ]]; then
  die "must run as root"
fi
if [[ -n "$BUNDLE_DIR" && -n "$BUNDLE_PATH" ]]; then
  die "use either --bundle-dir or --bundle, not both"
fi
if [[ -z "$BUNDLE_DIR" && -z "$BUNDLE_PATH" ]]; then
  usage >&2
  die "--bundle-dir or --bundle is required"
fi

cleanup() {
  if [[ -n "$WORK_DIR" && "$KEEP_WORK_DIR" != "1" ]]; then
    rm -rf "$WORK_DIR"
  elif [[ -n "$WORK_DIR" ]]; then
    log "kept work dir: $WORK_DIR"
  fi
}
trap cleanup EXIT

extract_bundle() {
  local bundle="$1"
  need_cmd tar
  install -d -m 0755 "$TMP_DIR"
  WORK_DIR="$(mktemp -d "$TMP_DIR/sesame-dvr-offline.XXXXXX")"
  case "$bundle" in
    *.tar.gz|*.tgz)
      tar -xzf "$bundle" -C "$WORK_DIR"
      ;;
    *.tar.zst|*.tzst)
      need_cmd zstd
      zstd -dc "$bundle" | tar -xf - -C "$WORK_DIR"
      ;;
    *)
      die "unsupported offline bundle format: $bundle"
      ;;
  esac
  printf '%s\n' "$WORK_DIR"
}

find_artifact_dir() {
  local root="$1"
  if [[ -f "$root/artifact.json" ]]; then
    printf '%s\n' "$root"
    return 0
  fi

  mapfile -t matches < <(find "$root" -maxdepth 3 -type f -name artifact.json -print | sort)
  if [[ "${#matches[@]}" -eq 0 ]]; then
    die "offline bundle does not contain artifact.json"
  fi
  if [[ "${#matches[@]}" -gt 1 ]]; then
    printf '%s\n' "${matches[@]}" >&2
    die "offline bundle contains multiple artifact.json files; pass --bundle-dir for the exact artifact directory"
  fi
  dirname "${matches[0]}"
}

resolve_installer() {
  local artifact_dir="$1"
  local script_dir
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

  if [[ -n "$INSTALLER_PATH" ]]; then
    abs_existing_file "$INSTALLER_PATH"
    return 0
  fi
  if [[ -x "$artifact_dir/install-protected-artifact.sh" ]]; then
    printf '%s\n' "$artifact_dir/install-protected-artifact.sh"
    return 0
  fi
  if [[ -x "$script_dir/install-protected-artifact.sh" ]]; then
    printf '%s\n' "$script_dir/install-protected-artifact.sh"
    return 0
  fi
  if [[ -x /usr/local/sbin/install-protected-artifact.sh ]]; then
    printf '%s\n' /usr/local/sbin/install-protected-artifact.sh
    return 0
  fi

  die "install-protected-artifact.sh was not found; pass --installer"
}

if [[ -n "$BUNDLE_PATH" ]]; then
  BUNDLE_PATH="$(abs_existing_file "$BUNDLE_PATH")"
  BUNDLE_DIR="$(extract_bundle "$BUNDLE_PATH")"
else
  BUNDLE_DIR="$(abs_existing_dir "$BUNDLE_DIR")"
fi

ARTIFACT_DIR="$(find_artifact_dir "$BUNDLE_DIR")"
INSTALLER_PATH="$(resolve_installer "$ARTIFACT_DIR")"
chmod 0755 "$INSTALLER_PATH" 2>/dev/null || true

cmd=("$INSTALLER_PATH" --artifact-dir "$ARTIFACT_DIR")
if [[ "$REQUIRE_ARTIFACT_SIGNATURE" == "1" ]]; then
  cmd+=(--require-artifact-signature)
fi
cmd+=("${INSTALLER_ARGS[@]}")

log "running offline install from $ARTIFACT_DIR"
exec "${cmd[@]}"
