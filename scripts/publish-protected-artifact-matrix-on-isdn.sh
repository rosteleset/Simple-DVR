#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

CLIENT="${CLIENT:-artifact-builder}"
LICENSE_JSON="${LICENSE_JSON:-}"
LICENSE_PUBLIC_KEY="${LICENSE_PUBLIC_KEY:-}"
FINGERPRINT_PATH="${FINGERPRINT_PATH:-}"
COMMIT="${COMMIT:-HEAD}"
CHANNEL="${CHANNEL:-protected}"
UPDATE_CHANNEL="${UPDATE_CHANNEL:-release}"
ANCHOR_REQUIRED="${ANCHOR_REQUIRED:-true}"
REMOTE="${REMOTE:-root@isdn.sesameware.com}"
REMOTE_WORK_DIR="${REMOTE_WORK_DIR:-/opt/sesame-dvr-protected-build}"
REMOTE_ROOT="${REMOTE_ROOT:-/var/www/sesame-dvr-artifacts}"
REMOTE_LOG="${REMOTE_LOG:-$REMOTE_WORK_DIR/build.log}"
PUBLIC_BASE_URL="${PUBLIC_BASE_URL:-https://license.sesameware.com/sesame-dvr-artifacts}"
REQUIRE_DIGEST_LOCK_PATH="${REQUIRE_DIGEST_LOCK_PATH:-}"
SSH_CONFIG="${SSH_CONFIG:-}"
ARTIFACT_SIGNING_KEY="${SESAME_DVR_ARTIFACT_SIGNING_KEY:-}"
ARTIFACT_SIGNING_PUBLIC_KEY="${SESAME_DVR_ARTIFACT_SIGNING_PUBLIC_KEY:-}"
BEAM_HOT_PATCH=0
BEAM_HOT_PATCH_BEST_EFFORT=0
BEAM_HOT_PATCH_ID=""
BEAM_HOT_PATCH_FROM_BUILD_ID=""
BEAM_HOT_PATCH_ALLOW_MODULES=()
BEAM_HOT_PATCH_QUIESCE=()
SKIP_BUILDER_PREPARE=0
SKIP_PUBLISH=0
KEEP_REMOTE_STAGE=0
REBUILD_NATIVE_IMAGES=0
REBUILD_BEAM_IMAGES=0

DEFAULT_PROFILES=(
  ubuntu22-amd64
  ubuntu24-amd64
  ubuntu26-amd64
  debian12-amd64
  debian13-amd64
)
PROFILES=()

usage() {
  cat <<USAGE
Usage:
  $0 [options]

Build the protected artifact matrix on ISDN and publish it from the same host.

Options:
  --client NAME             Customer/server label used in metadata. Default: $CLIENT
  --license-json PATH       Signed license.json used as private build input.
  --license-public-key PATH Public key PEM expected to match compiled release key.
  --fingerprint PATH        Optional fingerprint.txt copied into private artifact dir.
  --commit REV              Source commit/revision to package. Default: $COMMIT
  --channel NAME            Artifact channel. Default: $CHANNEL
  --update-channel NAME     Update track in public index. Default: $UPDATE_CHANNEL
  --profile NAME            Build/publish one target profile. Can be repeated.
  --profiles "A B C"        Build/publish the given space-separated profiles.
  --remote USER@HOST        Builder/static host. Default: $REMOTE
  --ssh-config PATH         Local SSH config passed to ssh with -F.
  --remote-work-dir PATH    Remote temporary work dir. Default: $REMOTE_WORK_DIR
  --remote-root PATH        Static artifact root on remote. Default: $REMOTE_ROOT
  --remote-log PATH         Remote build log path. Default: $REMOTE_LOG
  --public-base-url URL     Public URL for remote root. Default: $PUBLIC_BASE_URL
  --require-digest-lock PATH
                           Require prepared builder images to match this remote lock JSON.
  --artifact-signing-key PATH
                           Remote absolute path to release-signing private key.
  --artifact-signing-public-key PATH
                           Remote absolute path to matching public key PEM.
  --beam-hot-patch          Also publish a BEAM hot patch from the currently
                            published full release to the new full release.
                            Signed if --artifact-signing-key is provided.
  --beam-hot-patch-best-effort
                            Do not fail the full artifact publish if the BEAM
                            hot patch diff is not eligible.
  --beam-hot-patch-id ID    Patch id. Default: <fromBuildId>-to-<toBuildId>.
  --beam-hot-patch-from-build-id BUILD_ID
                           Previous build id to patch from. Default: published build.
  --beam-hot-patch-allow-module MODULE
                           Allowlisted BEAM module. Can be repeated.
  --beam-hot-patch-quiesce NAME
                           Runtime subsystem to quiesce before load. Can be repeated.
  --skip-builder-prepare    Do not warm/pull builder images before build.
  --rebuild-beam-images     Rebuild BEAM builder images during prepare.
  --rebuild-native-images   Rebuild native builder images during prepare.
  --skip-publish            Build and stage on ISDN, but do not update remote root.
  --keep-remote-stage       Keep the remote staged public tree for inspection.
  -h, --help                Show this help.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --client)
      CLIENT="${2:?}"
      shift 2
      ;;
    --license-json)
      LICENSE_JSON="${2:?}"
      shift 2
      ;;
    --license-public-key)
      LICENSE_PUBLIC_KEY="${2:?}"
      shift 2
      ;;
    --fingerprint)
      FINGERPRINT_PATH="${2:?}"
      shift 2
      ;;
    --commit)
      COMMIT="${2:?}"
      shift 2
      ;;
    --channel)
      CHANNEL="${2:?}"
      shift 2
      ;;
    --update-channel)
      UPDATE_CHANNEL="${2:?}"
      shift 2
      ;;
    --profile)
      PROFILES+=("${2:?}")
      shift 2
      ;;
    --profiles)
      # shellcheck disable=SC2206
      PROFILES+=(${2:?})
      shift 2
      ;;
    --remote)
      REMOTE="${2:?}"
      shift 2
      ;;
    --ssh-config)
      SSH_CONFIG="${2:?}"
      shift 2
      ;;
    --remote-work-dir)
      REMOTE_WORK_DIR="${2:?}"
      shift 2
      ;;
    --remote-root)
      REMOTE_ROOT="${2:?}"
      shift 2
      ;;
    --remote-log)
      REMOTE_LOG="${2:?}"
      shift 2
      ;;
    --public-base-url)
      PUBLIC_BASE_URL="${2%/}"
      shift 2
      ;;
    --require-digest-lock)
      REQUIRE_DIGEST_LOCK_PATH="${2:?}"
      shift 2
      ;;
    --artifact-signing-key)
      ARTIFACT_SIGNING_KEY="${2:?}"
      shift 2
      ;;
    --artifact-signing-public-key)
      ARTIFACT_SIGNING_PUBLIC_KEY="${2:?}"
      shift 2
      ;;
    --beam-hot-patch)
      BEAM_HOT_PATCH=1
      shift
      ;;
    --beam-hot-patch-best-effort)
      BEAM_HOT_PATCH_BEST_EFFORT=1
      shift
      ;;
    --beam-hot-patch-id)
      BEAM_HOT_PATCH_ID="${2:?}"
      shift 2
      ;;
    --beam-hot-patch-from-build-id)
      BEAM_HOT_PATCH_FROM_BUILD_ID="${2:?}"
      shift 2
      ;;
    --beam-hot-patch-allow-module)
      BEAM_HOT_PATCH_ALLOW_MODULES+=("${2:?}")
      shift 2
      ;;
    --beam-hot-patch-quiesce)
      BEAM_HOT_PATCH_QUIESCE+=("${2:?}")
      shift 2
      ;;
    --skip-builder-prepare)
      SKIP_BUILDER_PREPARE=1
      shift
      ;;
    --rebuild-native-images)
      REBUILD_NATIVE_IMAGES=1
      shift
      ;;
    --rebuild-beam-images)
      REBUILD_BEAM_IMAGES=1
      shift
      ;;
    --skip-publish)
      SKIP_PUBLISH=1
      shift
      ;;
    --keep-remote-stage)
      KEEP_REMOTE_STAGE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ "${#PROFILES[@]}" -eq 0 ]]; then
  PROFILES=("${DEFAULT_PROFILES[@]}")
fi
case "$ANCHOR_REQUIRED" in
  true|false) ;;
  *)
    echo "ANCHOR_REQUIRED must be true or false: $ANCHOR_REQUIRED" >&2
    exit 2
    ;;
esac
if [[ ! "$UPDATE_CHANNEL" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "Invalid update channel: $UPDATE_CHANNEL" >&2
  exit 2
fi

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "missing required command: $1" >&2
    exit 1
  }
}

shell_quote() {
  printf '%q' "$1"
}

need_cmd git
need_cmd ssh
need_cmd tar
need_cmd mktemp

case "$REMOTE_WORK_DIR" in
  /*) ;;
  *)
    echo "--remote-work-dir must be absolute" >&2
    exit 2
    ;;
esac

case "$REMOTE_ROOT" in
  /*) ;;
  *)
    echo "--remote-root must be absolute" >&2
    exit 2
    ;;
esac

case "$REMOTE_LOG" in
  /*) ;;
  *)
    echo "--remote-log must be absolute" >&2
    exit 2
    ;;
esac
if [[ -n "$REQUIRE_DIGEST_LOCK_PATH" ]]; then
  case "$REQUIRE_DIGEST_LOCK_PATH" in
    /*) ;;
    *)
      echo "--require-digest-lock must be absolute" >&2
      exit 2
      ;;
  esac
fi
if [[ -n "$SSH_CONFIG" ]]; then
  case "$SSH_CONFIG" in
    /*) ;;
    *)
      echo "--ssh-config must be absolute" >&2
      exit 2
      ;;
  esac
  if [[ ! -f "$SSH_CONFIG" ]]; then
    echo "--ssh-config file does not exist: $SSH_CONFIG" >&2
    exit 2
  fi
fi
if [[ -n "$ARTIFACT_SIGNING_KEY" ]]; then
  case "$ARTIFACT_SIGNING_KEY" in
    /*) ;;
    *)
      echo "--artifact-signing-key must be a remote absolute path" >&2
      exit 2
      ;;
  esac
fi
if [[ -n "$ARTIFACT_SIGNING_PUBLIC_KEY" ]]; then
  case "$ARTIFACT_SIGNING_PUBLIC_KEY" in
    /*) ;;
    *)
      echo "--artifact-signing-public-key must be a remote absolute path" >&2
      exit 2
      ;;
  esac
fi

abs_existing_file() {
  local path="$1"
  if [[ ! -f "$path" ]]; then
    echo "missing file: $path" >&2
    exit 2
  fi
  printf '%s/%s\n' "$(cd "$(dirname "$path")" && pwd)" "$(basename "$path")"
}

if [[ -z "$LICENSE_JSON" ]]; then
  echo "--license-json is required" >&2
  usage >&2
  exit 2
fi
if [[ -z "$LICENSE_PUBLIC_KEY" ]]; then
  echo "--license-public-key is required" >&2
  usage >&2
  exit 2
fi
LICENSE_JSON="$(abs_existing_file "$LICENSE_JSON")"
LICENSE_PUBLIC_KEY="$(abs_existing_file "$LICENSE_PUBLIC_KEY")"
if [[ -n "$FINGERPRINT_PATH" ]]; then
  FINGERPRINT_PATH="$(abs_existing_file "$FINGERPRINT_PATH")"
fi

COMMIT_SHA="$(git -C "$ROOT_DIR" rev-parse "$COMMIT^{commit}")"
COMMIT_SHORT="$(git -C "$ROOT_DIR" rev-parse --short=12 "$COMMIT_SHA")"
SOURCE_REPO="$(git -C "$ROOT_DIR" config --get remote.origin.url || true)"
SOURCE_REPO="$(printf '%s' "$SOURCE_REPO" | sed -E 's#(https?://)[^/@]+@#\1#')"
SOURCE_BRANCH="$(git -C "$ROOT_DIR" branch --show-current || true)"
PROFILE_LIST="${PROFILES[*]}"
BEAM_HOT_PATCH_ALLOW_MODULES_VALUE="${BEAM_HOT_PATCH_ALLOW_MODULES[*]}"
BEAM_HOT_PATCH_QUIESCE_VALUE="${BEAM_HOT_PATCH_QUIESCE[*]}"
SSH_OPTS=()
if [[ -n "$SSH_CONFIG" ]]; then
  SSH_OPTS+=(-F "$SSH_CONFIG")
fi
SSH_OPTS+=(-o ServerAliveInterval=30 -o ServerAliveCountMax=4)

TMP_DIR=""
BUNDLE_REF=""

cleanup() {
  if [[ -n "$BUNDLE_REF" ]]; then
    git -C "$ROOT_DIR" update-ref -d "$BUNDLE_REF" >/dev/null 2>&1 || true
  fi
  if [[ -n "$TMP_DIR" ]]; then
    rm -rf "$TMP_DIR"
  fi
}
trap cleanup EXIT

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/sesame-dvr-isdn-matrix.XXXXXX")"
SOURCE_BUNDLE="$TMP_DIR/sesame-dvr-source.bundle"
LICENSE_INPUT="$TMP_DIR/license-input.tar.gz"
BUNDLE_REF="refs/sesame-dvr-build/$COMMIT_SHORT-$(date -u '+%Y%m%dT%H%M%SZ')-$$"

echo "Creating source bundle for $COMMIT_SHA" >&2
git -C "$ROOT_DIR" update-ref "$BUNDLE_REF" "$COMMIT_SHA"
git -C "$ROOT_DIR" bundle create "$SOURCE_BUNDLE" "$BUNDLE_REF" >/dev/null

echo "Packing minimal license input for $CLIENT" >&2
cp "$LICENSE_JSON" "$TMP_DIR/license.json"
cp "$LICENSE_PUBLIC_KEY" "$TMP_DIR/sesame-dvr-license-public.pem"
if [[ -n "$FINGERPRINT_PATH" ]]; then
  cp "$FINGERPRINT_PATH" "$TMP_DIR/fingerprint.txt"
fi
license_files=(
  license.json
  sesame-dvr-license-public.pem
)
if [[ -f "$TMP_DIR/fingerprint.txt" ]]; then
  license_files+=(fingerprint.txt)
fi
COPYFILE_DISABLE=1 tar --no-xattrs -C "$TMP_DIR" -czf "$LICENSE_INPUT" "${license_files[@]}"

if [[ "$SKIP_BUILDER_PREPARE" != "1" ]]; then
  prepare_args=(
    --remote "$REMOTE"
    --remote-work-dir "$REMOTE_WORK_DIR/builders"
    --profiles "$PROFILE_LIST"
    --skip-pull
  )
  if [[ -n "$SSH_CONFIG" ]]; then
    prepare_args+=(--ssh-config "$SSH_CONFIG")
  fi
  if [[ -n "$REQUIRE_DIGEST_LOCK_PATH" ]]; then
    prepare_args+=(--require-digest-lock "$REQUIRE_DIGEST_LOCK_PATH")
  fi
  if [[ "$REBUILD_BEAM_IMAGES" == "1" ]]; then
    prepare_args+=(--rebuild-beam-images)
  fi
  if [[ "$REBUILD_NATIVE_IMAGES" == "1" ]]; then
    prepare_args+=(--rebuild-native-images)
  fi
  "$ROOT_DIR/scripts/prepare-isdn-protected-builder-images.sh" "${prepare_args[@]}"
fi

UPLOAD_DIR="$REMOTE_WORK_DIR/upload"
REMOTE_WORK_Q="$(shell_quote "$REMOTE_WORK_DIR")"
UPLOAD_Q="$(shell_quote "$UPLOAD_DIR")"

echo "Uploading build input to $REMOTE:$UPLOAD_DIR" >&2
ssh "${SSH_OPTS[@]}" "$REMOTE" "set -euo pipefail; rm -rf $UPLOAD_Q; install -d -m 0755 $UPLOAD_Q"
COPYFILE_DISABLE=1 tar --no-xattrs -C "$TMP_DIR" -czf - \
  "$(basename "$SOURCE_BUNDLE")" \
  "$(basename "$LICENSE_INPUT")" |
  ssh "${SSH_OPTS[@]}" "$REMOTE" "set -euo pipefail; tar -xzf - -C $UPLOAD_Q"

echo "Running protected artifact matrix build on $REMOTE" >&2
set +e
ssh "${SSH_OPTS[@]}" "$REMOTE" \
  "REMOTE_WORK_DIR=$REMOTE_WORK_Q UPLOAD_DIR=$UPLOAD_Q REMOTE_ROOT=$(shell_quote "$REMOTE_ROOT") REMOTE_LOG=$(shell_quote "$REMOTE_LOG") PUBLIC_BASE_URL=$(shell_quote "$PUBLIC_BASE_URL") CLIENT=$(shell_quote "$CLIENT") COMMIT_SHA=$(shell_quote "$COMMIT_SHA") SOURCE_REPO=$(shell_quote "$SOURCE_REPO") SOURCE_BRANCH=$(shell_quote "$SOURCE_BRANCH") BUNDLE_REF=$(shell_quote "$BUNDLE_REF") CHANNEL=$(shell_quote "$CHANNEL") UPDATE_CHANNEL=$(shell_quote "$UPDATE_CHANNEL") ANCHOR_REQUIRED=$(shell_quote "$ANCHOR_REQUIRED") PROFILE_LIST=$(shell_quote "$PROFILE_LIST") SKIP_PUBLISH=$(shell_quote "$SKIP_PUBLISH") KEEP_REMOTE_STAGE=$(shell_quote "$KEEP_REMOTE_STAGE") ARTIFACT_SIGNING_KEY=$(shell_quote "$ARTIFACT_SIGNING_KEY") ARTIFACT_SIGNING_PUBLIC_KEY=$(shell_quote "$ARTIFACT_SIGNING_PUBLIC_KEY") BEAM_HOT_PATCH=$(shell_quote "$BEAM_HOT_PATCH") BEAM_HOT_PATCH_BEST_EFFORT=$(shell_quote "$BEAM_HOT_PATCH_BEST_EFFORT") BEAM_HOT_PATCH_ID=$(shell_quote "$BEAM_HOT_PATCH_ID") BEAM_HOT_PATCH_FROM_BUILD_ID=$(shell_quote "$BEAM_HOT_PATCH_FROM_BUILD_ID") BEAM_HOT_PATCH_ALLOW_MODULES=$(shell_quote "$BEAM_HOT_PATCH_ALLOW_MODULES_VALUE") BEAM_HOT_PATCH_QUIESCE=$(shell_quote "$BEAM_HOT_PATCH_QUIESCE_VALUE") bash -s" <<'REMOTE_SCRIPT'
set -euo pipefail

install -d -m 0755 "$(dirname "$REMOTE_LOG")"
: > "$REMOTE_LOG"
exec > >(tee -a "$REMOTE_LOG") 2>&1

log() {
  printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

die() {
  echo "publish-protected-artifact-matrix-on-isdn: $*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

python_syntax_check() {
  local path="$1"
  python3 - "$path" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
compile(path.read_text(encoding="utf-8"), str(path), "exec")
PY
}

need_cmd git
need_cmd tar
need_cmd python3
need_cmd docker

SOURCE_DIR="$REMOTE_WORK_DIR/source"
LICENSE_DIR="$REMOTE_WORK_DIR/license-input"
STAGE_DIR="$REMOTE_WORK_DIR/public-stage"
SOURCE_BUNDLE="$UPLOAD_DIR/sesame-dvr-source.bundle"
LICENSE_INPUT="$UPLOAD_DIR/license-input.tar.gz"

log "remote build log: $REMOTE_LOG"

cleanup() {
  rm -rf "$UPLOAD_DIR" "$SOURCE_DIR" "$LICENSE_DIR"
  if [[ "$KEEP_REMOTE_STAGE" != "1" ]]; then
    rm -rf "$STAGE_DIR"
  fi
}
trap cleanup EXIT

[[ -f "$SOURCE_BUNDLE" ]] || die "uploaded source bundle is missing: $SOURCE_BUNDLE"
[[ -f "$LICENSE_INPUT" ]] || die "uploaded license input is missing: $LICENSE_INPUT"

rm -rf "$SOURCE_DIR" "$LICENSE_DIR" "$STAGE_DIR"
install -d -m 0755 "$SOURCE_DIR" "$LICENSE_DIR" "$STAGE_DIR"

log "checking out source $COMMIT_SHA"
git init -q "$SOURCE_DIR"
if [[ -n "$SOURCE_REPO" ]]; then
  git -C "$SOURCE_DIR" remote add origin "$SOURCE_REPO"
fi
git -C "$SOURCE_DIR" fetch -q "$SOURCE_BUNDLE" "$BUNDLE_REF"
if [[ -n "$SOURCE_BRANCH" ]]; then
  git -C "$SOURCE_DIR" checkout -q -B "$SOURCE_BRANCH" FETCH_HEAD
else
  git -C "$SOURCE_DIR" checkout -q --detach FETCH_HEAD
fi
checked_out="$(git -C "$SOURCE_DIR" rev-parse HEAD)"
[[ "$checked_out" == "$COMMIT_SHA" ]] || die "checked out $checked_out, expected $COMMIT_SHA"

log "unpacking license input"
tar -xzf "$LICENSE_INPUT" -C "$LICENSE_DIR"

bash -n "$SOURCE_DIR/scripts/build-protected-artifact.sh"
bash -n "$SOURCE_DIR/scripts/publish-protected-artifact-matrix.sh"
bash -n "$SOURCE_DIR/scripts/install-protected-artifact.sh"
bash -n "$SOURCE_DIR/scripts/bootstrap-protected-install.sh"
bash -n "$SOURCE_DIR/scripts/bootstrap-trial-install.sh"
bash -n "$SOURCE_DIR/scripts/sesame-dvr-update.sh"
bash -n "$SOURCE_DIR/scripts/sesame-dvr-repair.sh"
bash -n "$SOURCE_DIR/scripts/sesame-dvr-license.sh"
bash -n "$SOURCE_DIR/scripts/sesame-dvr-storage.sh"
bash -n "$SOURCE_DIR/scripts/sesame-dvr-clean-storage-garbage.sh"
if [[ -f "$SOURCE_DIR/scripts/sesame-dvr-offline-install.sh" ]]; then
  bash -n "$SOURCE_DIR/scripts/sesame-dvr-offline-install.sh"
fi
bash -n "$SOURCE_DIR/scripts/sesame-dvr-support-diagnostics.sh"
python_syntax_check "$SOURCE_DIR/scripts/build-protected-deb-package.py"
python_syntax_check "$SOURCE_DIR/scripts/build-beam-hot-patch.py"

log "building profiles: $PROFILE_LIST"
log "artifact update channel: $UPDATE_CHANNEL"
log "artifact anchor required: $ANCHOR_REQUIRED"
publish_args=(
  --client "$CLIENT" \
  --license-json "$LICENSE_DIR/license.json" \
  --license-public-key "$LICENSE_DIR/sesame-dvr-license-public.pem" \
  --artifact-root "$STAGE_DIR/.build-artifacts" \
  --commit "$COMMIT_SHA" \
  --channel "$CHANNEL" \
  --update-channel "$UPDATE_CHANNEL" \
  --profiles "$PROFILE_LIST" \
  --public-base-url "$PUBLIC_BASE_URL" \
  --skip-upload \
  --stage-dir "$STAGE_DIR" \
  --keep-stage
)
if [[ -f "$LICENSE_DIR/fingerprint.txt" ]]; then
  publish_args+=(--fingerprint "$LICENSE_DIR/fingerprint.txt")
fi
if [[ -n "${ARTIFACT_SIGNING_KEY:-}" ]]; then
  publish_args+=(--artifact-signing-key "$ARTIFACT_SIGNING_KEY")
fi
if [[ -n "${ARTIFACT_SIGNING_PUBLIC_KEY:-}" ]]; then
  publish_args+=(--artifact-signing-public-key "$ARTIFACT_SIGNING_PUBLIC_KEY")
fi
if [[ "${BEAM_HOT_PATCH:-0}" == "1" ]]; then
  publish_args+=(--beam-hot-patch)
fi
if [[ "${BEAM_HOT_PATCH_BEST_EFFORT:-0}" == "1" ]]; then
  publish_args+=(--beam-hot-patch-best-effort)
fi
if [[ -n "${BEAM_HOT_PATCH_ID:-}" ]]; then
  publish_args+=(--beam-hot-patch-id "$BEAM_HOT_PATCH_ID")
fi
if [[ -n "${BEAM_HOT_PATCH_FROM_BUILD_ID:-}" ]]; then
  publish_args+=(--beam-hot-patch-from-build-id "$BEAM_HOT_PATCH_FROM_BUILD_ID")
fi
for module in ${BEAM_HOT_PATCH_ALLOW_MODULES:-}; do
  publish_args+=(--beam-hot-patch-allow-module "$module")
done
for subsystem in ${BEAM_HOT_PATCH_QUIESCE:-}; do
  publish_args+=(--beam-hot-patch-quiesce "$subsystem")
done
ANCHOR_REQUIRED="$ANCHOR_REQUIRED" "$SOURCE_DIR/scripts/publish-protected-artifact-matrix.sh" "${publish_args[@]}"

if [[ "$SKIP_PUBLISH" == "1" ]]; then
  log "remote publish skipped; staged tree: $STAGE_DIR"
  exit 0
fi

log "publishing staged artifacts to $REMOTE_ROOT"
install -d -m 0755 "$REMOTE_ROOT"
if [[ -d "$STAGE_DIR/protected" ]]; then
  find "$STAGE_DIR/protected" -type d -name latest -print |
    while IFS= read -r latest_dir; do
      rel="${latest_dir#$STAGE_DIR/}"
      rm -rf "$REMOTE_ROOT/$rel"
    done
fi
cp -R "$STAGE_DIR"/. "$REMOTE_ROOT"/
if getent group sesame-license >/dev/null 2>&1; then
  chown -R root:sesame-license "$REMOTE_ROOT"
  find "$REMOTE_ROOT" -type d -exec chmod 0775 {} +
  find "$REMOTE_ROOT" -type f -exec chmod 0664 {} +
else
  chown -R root:root "$REMOTE_ROOT"
  find "$REMOTE_ROOT" -type d -exec chmod 0755 {} +
  find "$REMOTE_ROOT" -type f -exec chmod 0644 {} +
fi
if [[ -d "$REMOTE_ROOT/anchors" ]]; then
  chown -R sesame-license:sesame-license "$REMOTE_ROOT/anchors"
  chmod -R u+rwX,go+rX "$REMOTE_ROOT/anchors"
fi
chmod 0755 \
  "$REMOTE_ROOT/bootstrap-protected-install.sh" \
  "$REMOTE_ROOT/bootstrap-trial-install.sh" \
  "$REMOTE_ROOT/install-protected-artifact.sh" \
  "$REMOTE_ROOT/sesame-dvr-update.sh" \
  "$REMOTE_ROOT/sesame-dvr-repair.sh" \
  "$REMOTE_ROOT/sesame-dvr-license.sh" \
  "$REMOTE_ROOT/sesame-dvr-support-diagnostics.sh" \
  "$REMOTE_ROOT/sesame-dvr-storage.sh" \
  "$REMOTE_ROOT/sesame-dvr-clean-storage-garbage.sh"
if [[ -f "$REMOTE_ROOT/sesame-dvr-offline-install.sh" ]]; then
  chmod 0755 "$REMOTE_ROOT/sesame-dvr-offline-install.sh"
fi

log "published protected artifact index: $PUBLIC_BASE_URL/protected/index.json"
REMOTE_SCRIPT
remote_rc=$?
set -e

if [[ "$remote_rc" -ne 0 ]]; then
  echo "Remote matrix build failed with status $remote_rc" >&2
  echo "Remote log: $REMOTE:$REMOTE_LOG" >&2
  ssh "${SSH_OPTS[@]}" "$REMOTE" "set -euo pipefail; if [ -f $(shell_quote "$REMOTE_LOG") ]; then tail -n 200 $(shell_quote "$REMOTE_LOG"); fi" >&2 || true
  exit "$remote_rc"
fi

echo "Published protected artifact matrix from $REMOTE" >&2
echo "Public index: $PUBLIC_BASE_URL/protected/index.json"
