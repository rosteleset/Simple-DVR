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
JOB_ROOT="${JOB_ROOT:-"$ROOT_DIR/_build/private-builder-jobs"}"
LOCK_DIR="${LOCK_DIR:-}"
SKIP_BUILDER_PREPARE=0
SKIP_PUBLISH=0
KEEP_REMOTE_STAGE=0
REBUILD_NATIVE_IMAGES=0
REBUILD_BEAM_IMAGES=0
SKIP_SELF_TESTS=0
RUN_MIX_TEST=0
ALLOW_DIRTY_SOURCE=0
DRY_RUN=0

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

Run the private protected artifact builder job. This wrapper is intended for a
trusted CI/cron host: it takes a clean source commit, locks concurrent runs,
captures a local job log/summary, and delegates the build/publish work to ISDN.
Run it as a dedicated non-root builder user. The remote builder account may
still be root if that host is configured that way.

Options:
  --client NAME                Customer/server label used in metadata. Default: $CLIENT
  --license-json PATH          Signed license.json used as private build input.
  --license-public-key PATH    Public key PEM expected to match compiled release key.
  --fingerprint PATH           Optional fingerprint.txt copied into private artifact dir.
  --commit REV                 Source commit/revision to package. Default: $COMMIT
  --channel NAME               Artifact channel. Default: $CHANNEL
  --update-channel NAME        Update track in public index. Default: $UPDATE_CHANNEL
  --profile NAME               Build/publish one target profile. Can be repeated.
  --profiles "A B C"           Build/publish space-separated profiles.
  --remote USER@HOST           Builder/static host. Default: $REMOTE
  --ssh-config PATH            Local SSH config passed to ssh with -F.
  --remote-work-dir PATH       Remote temporary work dir. Default: $REMOTE_WORK_DIR
  --remote-root PATH           Static artifact root on remote. Default: $REMOTE_ROOT
  --remote-log PATH            Remote build log path. Default: $REMOTE_LOG
  --public-base-url URL        Public URL for remote root. Default: $PUBLIC_BASE_URL
  --require-digest-lock PATH   Require prepared builder images to match this remote lock JSON.
  --artifact-signing-key PATH  Remote absolute path to release-signing private key.
  --artifact-signing-public-key PATH
                               Remote absolute path to matching public key PEM.
  --beam-hot-patch             Also publish a BEAM hot patch from the currently
                               published full release to the new full release.
                               Signed if --artifact-signing-key is provided.
  --beam-hot-patch-best-effort Do not fail the full artifact publish if the
                               BEAM hot patch diff is not eligible.
  --beam-hot-patch-id ID       Patch id. Default: <fromBuildId>-to-<toBuildId>.
  --beam-hot-patch-from-build-id BUILD_ID
                               Previous build id to patch from. Default: published build.
  --beam-hot-patch-allow-module MODULE
                               Allowlisted BEAM module. Can be repeated.
  --beam-hot-patch-quiesce NAME
                               Runtime subsystem to quiesce before load. Can be repeated.
  --job-root PATH              Local job log/summary root. Default: $JOB_ROOT
  --lock-dir PATH              Local lock directory. Default: ${LOCK_DIR:-$JOB_ROOT/.lock}
  --skip-builder-prepare       Do not warm/pull builder images before build.
  --rebuild-beam-images        Rebuild BEAM builder images during prepare.
  --rebuild-native-images      Rebuild native builder images during prepare.
  --skip-publish               Build and stage on ISDN, but do not publish.
  --keep-remote-stage          Keep the remote staged public tree for inspection.
  --skip-self-tests            Skip local syntax checks before remote build.
  --run-mix-test               Run local mix test before remote build.
  --allow-dirty-source         Allow tracked changes in this source checkout.
  --dry-run                    Print the resolved job plan and exit.
  -h, --help                   Show this help.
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
    --job-root)
      JOB_ROOT="${2:?}"
      shift 2
      ;;
    --lock-dir)
      LOCK_DIR="${2:?}"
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
    --skip-self-tests)
      SKIP_SELF_TESTS=1
      shift
      ;;
    --run-mix-test)
      RUN_MIX_TEST=1
      shift
      ;;
    --allow-dirty-source)
      ALLOW_DIRTY_SOURCE=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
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

die() {
  echo "run-protected-artifact-builder-job: $*" >&2
  exit 1
}

stdout_points_to_path() {
  local path="$1"
  local stdout_target
  local path_target

  [[ -e "/proc/$$/fd/1" ]] || return 1
  stdout_target="$(readlink -f "/proc/$$/fd/1" 2>/dev/null || true)"
  path_target="$(readlink -f "$path" 2>/dev/null || true)"

  [[ -n "$stdout_target" && -n "$path_target" && "$stdout_target" == "$path_target" ]]
}

refuse_root_user() {
  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    die "refusing to run as root; run this wrapper as a dedicated builder user, for example sesame-license"
  fi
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

require_absolute_path() {
  local name="$1"
  local path="$2"
  case "$path" in
    /*) ;;
    *) die "$name must be absolute: $path" ;;
  esac
}

repo_has_tracked_changes() {
  local repo="$1"
  ! git -C "$repo" diff --quiet --ignore-submodules -- ||
    ! git -C "$repo" diff --cached --quiet --ignore-submodules --
}

write_summary() {
  local status="$1"
  local exit_code="$2"
  local ended_at="$3"

  STATUS="$status" \
  EXIT_CODE="$exit_code" \
  STARTED_AT="$STARTED_AT" \
  ENDED_AT="$ended_at" \
  JOB_ID="$JOB_ID" \
  JOB_DIR="$JOB_DIR" \
  JOB_LOG="$JOB_LOG" \
  REMOTE_LOG="$REMOTE_LOG" \
  SOURCE_REPO="$SOURCE_REPO" \
  SOURCE_BRANCH="$SOURCE_BRANCH" \
  COMMIT_SHA="$COMMIT_SHA" \
  COMMIT_SHORT="$COMMIT_SHORT" \
  CHANNEL="$CHANNEL" \
  UPDATE_CHANNEL="$UPDATE_CHANNEL" \
  ANCHOR_REQUIRED="$ANCHOR_REQUIRED" \
  CLIENT="$CLIENT" \
  PROFILE_LIST="${PROFILES[*]}" \
  PUBLIC_BASE_URL="$PUBLIC_BASE_URL" \
  REQUIRE_DIGEST_LOCK_PATH="$REQUIRE_DIGEST_LOCK_PATH" \
  SSH_CONFIG="$SSH_CONFIG" \
  SKIP_PUBLISH="$SKIP_PUBLISH" \
  python3 - "$SUMMARY_JSON" <<'PY'
import json
import os
import sys
from pathlib import Path

profiles = [item for item in os.environ["PROFILE_LIST"].split(" ") if item]
summary = {
    "schema": "sesame-dvr-private-builder-job-v1",
    "jobId": os.environ["JOB_ID"],
    "status": os.environ["STATUS"],
    "exitCode": int(os.environ["EXIT_CODE"]),
    "startedAt": os.environ["STARTED_AT"],
    "endedAt": os.environ["ENDED_AT"],
    "source": {
        "repo": os.environ["SOURCE_REPO"],
        "branch": os.environ["SOURCE_BRANCH"] or None,
        "commit": os.environ["COMMIT_SHA"],
        "commitShort": os.environ["COMMIT_SHORT"],
    },
    "client": os.environ["CLIENT"],
    "channel": os.environ["CHANNEL"],
    "updateChannel": os.environ["UPDATE_CHANNEL"],
    "anchorRequired": os.environ["ANCHOR_REQUIRED"] == "true",
    "profiles": profiles,
    "publish": {
        "skipped": os.environ["SKIP_PUBLISH"] == "1",
        "publicBaseUrl": os.environ["PUBLIC_BASE_URL"],
        "indexUrl": f"{os.environ['PUBLIC_BASE_URL'].rstrip('/')}/protected/index.json",
    },
    "builderImages": {
        "requiredLockPath": os.environ["REQUIRE_DIGEST_LOCK_PATH"] or None,
    },
    "ssh": {
        "configPath": os.environ["SSH_CONFIG"] or None,
    },
    "logs": {
        "local": os.environ["JOB_LOG"],
        "remote": os.environ["REMOTE_LOG"],
    },
    "jobDir": os.environ["JOB_DIR"],
}
Path(sys.argv[1]).write_text(json.dumps(summary, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
PY
}

release_lock() {
  if [[ ! -d "$LOCK_DIR" ]]; then
    return
  fi
  local lock_pid=""
  local stale_lock=0
  lock_pid="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
  if [[ -n "$lock_pid" ]] && ! lock_pid_running "$lock_pid"; then
    stale_lock=1
  fi
  if [[ -n "${LOCK_HELD:-}" || "$lock_pid" == "$$" || "$stale_lock" == "1" ]]; then
    rm -rf "$LOCK_DIR" || echo "warning: failed to remove builder lock: $LOCK_DIR" >&2
  fi
}

try_acquire_lock() {
  if mkdir "$LOCK_DIR" 2>/dev/null; then
    LOCK_HELD=1
    printf '%s\n' "$$" > "$LOCK_DIR/pid"
    return 0
  fi
  return 1
}

lock_pid_running() {
  local pid="$1"
  [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

finish() {
  local rc=$?
  local ended_at
  trap - EXIT
  trap - TERM INT HUP
  set +e
  ended_at="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  if [[ -n "${SUMMARY_JSON:-}" ]]; then
    if [[ "$rc" -eq 0 ]]; then
      write_summary "success" "$rc" "$ended_at"
    else
      write_summary "failed" "$rc" "$ended_at"
    fi
    echo "Job summary: $SUMMARY_JSON" >&2
  fi
  release_lock
  exit "$rc"
}

need_cmd git
need_cmd python3
need_cmd bash
need_cmd tee
need_cmd ssh
need_cmd tar

refuse_root_user

abs_existing_file() {
  local path="$1"
  if [[ ! -f "$path" ]]; then
    die "missing file: $path"
  fi
  printf '%s/%s\n' "$(cd "$(dirname "$path")" && pwd)" "$(basename "$path")"
}

if [[ -z "$LICENSE_JSON" ]]; then
  die "--license-json is required"
fi
if [[ -z "$LICENSE_PUBLIC_KEY" ]]; then
  die "--license-public-key is required"
fi
LICENSE_JSON="$(abs_existing_file "$LICENSE_JSON")"
LICENSE_PUBLIC_KEY="$(abs_existing_file "$LICENSE_PUBLIC_KEY")"
if [[ -n "$FINGERPRINT_PATH" ]]; then
  FINGERPRINT_PATH="$(abs_existing_file "$FINGERPRINT_PATH")"
fi

require_absolute_path "--remote-work-dir" "$REMOTE_WORK_DIR"
require_absolute_path "--remote-root" "$REMOTE_ROOT"
require_absolute_path "--remote-log" "$REMOTE_LOG"
if [[ -n "$REQUIRE_DIGEST_LOCK_PATH" ]]; then
  require_absolute_path "--require-digest-lock" "$REQUIRE_DIGEST_LOCK_PATH"
fi
if [[ -n "$SSH_CONFIG" ]]; then
  require_absolute_path "--ssh-config" "$SSH_CONFIG"
  if [[ ! -f "$SSH_CONFIG" ]]; then
    die "--ssh-config file does not exist: $SSH_CONFIG"
  fi
fi
case "$JOB_ROOT" in
  /*) ;;
  *) JOB_ROOT="$ROOT_DIR/$JOB_ROOT" ;;
esac
if [[ -z "$LOCK_DIR" ]]; then
  LOCK_DIR="$JOB_ROOT/.lock"
fi
case "$LOCK_DIR" in
  /*) ;;
  *) LOCK_DIR="$ROOT_DIR/$LOCK_DIR" ;;
esac

COMMIT_SHA="$(git -C "$ROOT_DIR" rev-parse "$COMMIT^{commit}")"
COMMIT_SHORT="$(git -C "$ROOT_DIR" rev-parse --short=12 "$COMMIT_SHA")"
SOURCE_REPO="$(git -C "$ROOT_DIR" config --get remote.origin.url || true)"
SOURCE_REPO="$(printf '%s' "$SOURCE_REPO" | sed -E 's#(https?://)[^/@]+@#\1#')"
SOURCE_BRANCH="$(git -C "$ROOT_DIR" branch --show-current || true)"
STARTED_AT="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
JOB_ID="${JOB_ID:-$(date -u '+%Y%m%dT%H%M%SZ')-$COMMIT_SHORT-$CHANNEL}"
JOB_DIR="$JOB_ROOT/$JOB_ID"
JOB_LOG="$JOB_DIR/job.log"
SUMMARY_JSON="$JOB_DIR/summary.json"

if [[ "$ALLOW_DIRTY_SOURCE" != "1" ]] && repo_has_tracked_changes "$ROOT_DIR"; then
  die "source checkout has tracked changes; commit/stash them or pass --allow-dirty-source"
fi

if [[ "$DRY_RUN" == "1" ]]; then
  JOB_DIR="$JOB_ROOT/$JOB_ID" \
  JOB_LOG="$JOB_LOG" \
  SUMMARY_JSON="$SUMMARY_JSON" \
  STATUS="dry_run" \
  EXIT_CODE="0" \
  STARTED_AT="$STARTED_AT" \
  ENDED_AT="$STARTED_AT" \
  JOB_ID="$JOB_ID" \
  REMOTE_LOG="$REMOTE_LOG" \
  SOURCE_REPO="$SOURCE_REPO" \
  SOURCE_BRANCH="$SOURCE_BRANCH" \
  COMMIT_SHA="$COMMIT_SHA" \
  COMMIT_SHORT="$COMMIT_SHORT" \
  CHANNEL="$CHANNEL" \
  ANCHOR_REQUIRED="$ANCHOR_REQUIRED" \
  UPDATE_CHANNEL="$UPDATE_CHANNEL" \
  CLIENT="$CLIENT" \
  LICENSE_JSON="$LICENSE_JSON" \
  LICENSE_PUBLIC_KEY="$LICENSE_PUBLIC_KEY" \
  FINGERPRINT_PATH="$FINGERPRINT_PATH" \
  PROFILE_LIST="${PROFILES[*]}" \
  PUBLIC_BASE_URL="$PUBLIC_BASE_URL" \
  REQUIRE_DIGEST_LOCK_PATH="$REQUIRE_DIGEST_LOCK_PATH" \
  SSH_CONFIG="$SSH_CONFIG" \
  SKIP_PUBLISH="$SKIP_PUBLISH" \
  python3 - <<'PY'
import json
import os

profiles = [item for item in os.environ["PROFILE_LIST"].split(" ") if item]
print(json.dumps({
    "schema": "sesame-dvr-private-builder-job-plan-v1",
    "jobId": os.environ["JOB_ID"],
    "source": {
        "repo": os.environ["SOURCE_REPO"],
        "branch": os.environ["SOURCE_BRANCH"] or None,
        "commit": os.environ["COMMIT_SHA"],
        "commitShort": os.environ["COMMIT_SHORT"],
    },
    "client": os.environ["CLIENT"],
    "licenseInput": {
        "licenseJson": os.environ["LICENSE_JSON"],
        "licensePublicKey": os.environ["LICENSE_PUBLIC_KEY"],
        "fingerprint": os.environ["FINGERPRINT_PATH"] or None,
    },
    "channel": os.environ["CHANNEL"],
    "updateChannel": os.environ["UPDATE_CHANNEL"],
    "anchorRequired": os.environ["ANCHOR_REQUIRED"] == "true",
    "profiles": profiles,
    "publish": {
        "skipped": os.environ["SKIP_PUBLISH"] == "1",
        "publicBaseUrl": os.environ["PUBLIC_BASE_URL"],
        "indexUrl": f"{os.environ['PUBLIC_BASE_URL'].rstrip('/')}/protected/index.json",
    },
    "builderImages": {
        "requiredLockPath": os.environ["REQUIRE_DIGEST_LOCK_PATH"] or None,
    },
    "ssh": {
        "configPath": os.environ["SSH_CONFIG"] or None,
    },
    "logs": {
        "local": os.environ["JOB_LOG"],
        "remote": os.environ["REMOTE_LOG"],
    },
    "jobDir": os.environ["JOB_DIR"],
    "summaryPath": os.environ["SUMMARY_JSON"],
}, ensure_ascii=False, indent=2, sort_keys=True))
PY
  exit 0
fi

mkdir -p "$JOB_ROOT"
if ! try_acquire_lock; then
  if [[ -f "$LOCK_DIR/pid" ]]; then
    existing_pid="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
    if [[ -n "$existing_pid" ]] && ! lock_pid_running "$existing_pid"; then
      echo "Removing stale builder lock: lock=$LOCK_DIR pid=$existing_pid" >&2
      rm -rf "$LOCK_DIR"
      try_acquire_lock || die "another builder job is running: lock=$LOCK_DIR"
    else
      die "another builder job is running: lock=$LOCK_DIR pid=$existing_pid"
    fi
  else
    die "another builder job is running: lock=$LOCK_DIR"
  fi
fi

mkdir -p "$JOB_DIR"
: > "$JOB_LOG"
trap finish EXIT
trap 'echo "Received SIGTERM, stopping builder job" >&2; exit 143' TERM
trap 'echo "Received SIGINT, stopping builder job" >&2; exit 130' INT
trap 'echo "Received SIGHUP, stopping builder job" >&2; exit 129' HUP
if stdout_points_to_path "$JOB_LOG"; then
  exec 2>&1
else
  exec > >(tee -a "$JOB_LOG") 2>&1
fi

echo "Sesame DVR private builder job"
echo "job_id=$JOB_ID"
echo "commit=$COMMIT_SHA"
echo "channel=$CHANNEL"
echo "update_channel=$UPDATE_CHANNEL"
echo "anchor_required=$ANCHOR_REQUIRED"
echo "client=$CLIENT"
echo "license_json=$LICENSE_JSON"
echo "license_public_key=$LICENSE_PUBLIC_KEY"
if [[ -n "$FINGERPRINT_PATH" ]]; then
  echo "fingerprint=$FINGERPRINT_PATH"
fi
echo "profiles=${PROFILES[*]}"
echo "job_log=$JOB_LOG"
echo "remote=$REMOTE"
if [[ -n "$SSH_CONFIG" ]]; then
  echo "ssh_config=$SSH_CONFIG"
fi
echo "remote_log=$REMOTE_LOG"

if [[ "$SKIP_SELF_TESTS" != "1" ]]; then
  echo "Running local script syntax checks"
  bash -n "$ROOT_DIR/scripts/build-protected-artifact.sh"
  bash -n "$ROOT_DIR/scripts/publish-protected-artifact-matrix.sh"
  bash -n "$ROOT_DIR/scripts/publish-protected-artifact-matrix-on-isdn.sh"
  bash -n "$ROOT_DIR/scripts/prepare-isdn-protected-builder-images.sh"
  bash -n "$ROOT_DIR/scripts/install-protected-artifact.sh"
  bash -n "$ROOT_DIR/scripts/bootstrap-protected-install.sh"
  bash -n "$ROOT_DIR/scripts/bootstrap-trial-install.sh"
  bash -n "$ROOT_DIR/scripts/sesame-dvr-update.sh"
  bash -n "$ROOT_DIR/scripts/sesame-dvr-repair.sh"
  bash -n "$ROOT_DIR/scripts/sesame-dvr-license.sh"
  bash -n "$ROOT_DIR/scripts/sesame-dvr-storage.sh"
  bash -n "$ROOT_DIR/scripts/sesame-dvr-support-diagnostics.sh"
  if [[ -f "$ROOT_DIR/scripts/sesame-dvr-offline-install.sh" ]]; then
    bash -n "$ROOT_DIR/scripts/sesame-dvr-offline-install.sh"
  fi
  python_syntax_check "$ROOT_DIR/scripts/build-protected-deb-package.py"
fi

if [[ "$RUN_MIX_TEST" == "1" ]]; then
  echo "Running mix test"
  (cd "$ROOT_DIR" && mix test)
fi

publish_args=(
  --client "$CLIENT"
  --license-json "$LICENSE_JSON"
  --license-public-key "$LICENSE_PUBLIC_KEY"
  --commit "$COMMIT_SHA"
  --channel "$CHANNEL"
  --update-channel "$UPDATE_CHANNEL"
  --remote "$REMOTE"
  --remote-work-dir "$REMOTE_WORK_DIR"
  --remote-root "$REMOTE_ROOT"
  --remote-log "$REMOTE_LOG"
  --public-base-url "$PUBLIC_BASE_URL"
)
if [[ -n "$FINGERPRINT_PATH" ]]; then
  publish_args+=(--fingerprint "$FINGERPRINT_PATH")
fi
if [[ -n "$SSH_CONFIG" ]]; then
  publish_args+=(--ssh-config "$SSH_CONFIG")
fi

for profile in "${PROFILES[@]}"; do
  publish_args+=(--profile "$profile")
done

if [[ "$SKIP_BUILDER_PREPARE" == "1" ]]; then
  publish_args+=(--skip-builder-prepare)
fi
if [[ "$REBUILD_NATIVE_IMAGES" == "1" ]]; then
  publish_args+=(--rebuild-native-images)
fi
if [[ "$REBUILD_BEAM_IMAGES" == "1" ]]; then
  publish_args+=(--rebuild-beam-images)
fi
if [[ "$SKIP_PUBLISH" == "1" ]]; then
  publish_args+=(--skip-publish)
fi
if [[ "$KEEP_REMOTE_STAGE" == "1" ]]; then
  publish_args+=(--keep-remote-stage)
fi
if [[ -n "$REQUIRE_DIGEST_LOCK_PATH" ]]; then
  publish_args+=(--require-digest-lock "$REQUIRE_DIGEST_LOCK_PATH")
fi
if [[ -n "$ARTIFACT_SIGNING_KEY" ]]; then
  publish_args+=(--artifact-signing-key "$ARTIFACT_SIGNING_KEY")
fi
if [[ -n "$ARTIFACT_SIGNING_PUBLIC_KEY" ]]; then
  publish_args+=(--artifact-signing-public-key "$ARTIFACT_SIGNING_PUBLIC_KEY")
fi
if [[ "$BEAM_HOT_PATCH" == "1" ]]; then
  publish_args+=(--beam-hot-patch)
fi
if [[ "$BEAM_HOT_PATCH_BEST_EFFORT" == "1" ]]; then
  publish_args+=(--beam-hot-patch-best-effort)
fi
if [[ -n "$BEAM_HOT_PATCH_ID" ]]; then
  publish_args+=(--beam-hot-patch-id "$BEAM_HOT_PATCH_ID")
fi
if [[ -n "$BEAM_HOT_PATCH_FROM_BUILD_ID" ]]; then
  publish_args+=(--beam-hot-patch-from-build-id "$BEAM_HOT_PATCH_FROM_BUILD_ID")
fi
for module in "${BEAM_HOT_PATCH_ALLOW_MODULES[@]}"; do
  publish_args+=(--beam-hot-patch-allow-module "$module")
done
for subsystem in "${BEAM_HOT_PATCH_QUIESCE[@]}"; do
  publish_args+=(--beam-hot-patch-quiesce "$subsystem")
done

echo "Starting ISDN matrix publisher"
ANCHOR_REQUIRED="$ANCHOR_REQUIRED" "$ROOT_DIR/scripts/publish-protected-artifact-matrix-on-isdn.sh" "${publish_args[@]}"

echo "Private builder job completed"
