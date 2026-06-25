#!/usr/bin/env bash
set -euo pipefail

CONFIG_PATH="${SESAME_DVR_LICENSE_SERVER_CONFIG:-/etc/sesame-dvr-license-server/config.json}"
AUTO_PROFILES_TEXT="${SESAME_DVR_AUTO_BUILD_PROFILES:-${SESAME_DVR_AUTO_BUILD_PROFILE:-}}"
AUTO_PROFILES_FALLBACK="ubuntu22-amd64 ubuntu24-amd64 ubuntu26-amd64"
AUTO_CHANNEL="${SESAME_DVR_AUTO_BUILD_CHANNEL:-protected}"
AUTO_UPDATE_CHANNEL="${SESAME_DVR_AUTO_BUILD_UPDATE_CHANNEL:-devel}"
LOCK_DIR="${SESAME_DVR_AUTO_BUILD_LOCK_DIR:-/var/lib/sesame-dvr-license-server/auto-devel-build.lock}"
STATE_DIR="${SESAME_DVR_AUTO_BUILD_STATE_DIR:-/var/lib/sesame-dvr-license-server/auto-devel-build}"
CHECK_ARTIFACT_CHANGES="${SESAME_DVR_AUTO_BUILD_CHECK_ARTIFACT_CHANGES:-1}"
AUTO_BEAM_HOT_PATCH="${SESAME_DVR_AUTO_BUILD_BEAM_HOT_PATCH:-1}"
AUTO_BEAM_HOT_PATCH_BEST_EFFORT="${SESAME_DVR_AUTO_BUILD_BEAM_HOT_PATCH_BEST_EFFORT:-1}"
DEFAULT_BEAM_HOT_PATCH_ALLOW_MODULES="SesameDvr.Retention.Scheduler SesameDvr.Retention.Cleaner SesameDvr.Failover.BackupCleanup SesameDvr.Storage.CameraIndexMaterializer SesameDvr.Storage.VolumeIndexMaterializer SesameDvr.Onvif.EventStore SesameDvr.Onvif.MotionEventRangeStore SesameDvr.IngestProfiler SesameDvr.BeamProfiler SesameDvr.SystemMetrics SesameDvr.SystemMetricsHistory SesameDvr.DiskFlowMetrics SesameDvr.Storage.RawFileIO SesameDvr.Storage.CameraIndexCache SesameDvr.Storage.VolumeIndexCache SesameDvr.Storage.HourIndexCache SesameDvr.Storage.PreviewIndexCache SesameDvr.Storage.RecordingStatusCache SesameDvr.Storage.TimelapseSegmentsCache SesameDvr.Web.PlayerController"
AUTO_BEAM_HOT_PATCH_ALLOW_MODULES_TEXT="${SESAME_DVR_AUTO_BUILD_BEAM_HOT_PATCH_ALLOW_MODULES:-$DEFAULT_BEAM_HOT_PATCH_ALLOW_MODULES}"
AUTO_BEAM_HOT_PATCH_QUIESCE_TEXT="${SESAME_DVR_AUTO_BUILD_BEAM_HOT_PATCH_QUIESCE:-}"
AUTO_PROFILES=()
PROFILE_ARGS=()
SYNC_GIT=1
FORCE=0
DRY_RUN=0

usage() {
  cat <<USAGE
Usage:
  $0 [options]

Keep requested protected artifact profiles built for the latest configured Git commit.

Options:
  --config PATH          License server config. Default: $CONFIG_PATH
  --profile NAME         Builder profile. Can be repeated.
  --profiles "A B"       Space-separated builder profiles. Default: config
                         artifactRegistry.builder.develProfiles or $AUTO_PROFILES_FALLBACK
  --channel NAME         Artifact channel. Default: $AUTO_CHANNEL
  --update-channel NAME  Artifact update channel. Default: $AUTO_UPDATE_CHANNEL
  --lock-dir PATH        Local single-run lock dir. Default: $LOCK_DIR
  --state-dir PATH       Local state dir. Default: $STATE_DIR
  --force                Build even if the index already contains the commit.
  --build-on-any-change  Build HEAD even when only non-artifact files changed
                         since the latest built commit.
  --beam-hot-patch       Try to publish compatible BEAM hot patches. Default.
  --no-beam-hot-patch    Publish only full artifacts.
  --no-git-sync          Do not fetch/fast-forward the configured Git checkout.
  --dry-run              Print the resolved action without starting a build.
  -h, --help             Show this help.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --config)
      CONFIG_PATH="${2:?}"
      shift 2
      ;;
    --profile)
      PROFILE_ARGS+=("${2:?}")
      shift 2
      ;;
    --profiles)
      # shellcheck disable=SC2206
      PROFILE_ARGS+=(${2:?})
      shift 2
      ;;
    --channel)
      AUTO_CHANNEL="${2:?}"
      shift 2
      ;;
    --update-channel)
      AUTO_UPDATE_CHANNEL="${2:?}"
      shift 2
      ;;
    --lock-dir)
      LOCK_DIR="${2:?}"
      shift 2
      ;;
    --state-dir)
      STATE_DIR="${2:?}"
      shift 2
      ;;
    --force)
      FORCE=1
      shift
      ;;
    --build-on-any-change)
      CHECK_ARTIFACT_CHANGES=0
      shift
      ;;
    --beam-hot-patch)
      AUTO_BEAM_HOT_PATCH=1
      shift
      ;;
    --no-beam-hot-patch)
      AUTO_BEAM_HOT_PATCH=0
      shift
      ;;
    --no-git-sync)
      SYNC_GIT=0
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

log() {
  printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

die() {
  echo "auto-build-devel-artifact: $*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

case "$LOCK_DIR" in
  /*) ;;
  *) die "--lock-dir must be absolute: $LOCK_DIR" ;;
esac
case "$STATE_DIR" in
  /*) ;;
  *) die "--state-dir must be absolute: $STATE_DIR" ;;
esac

need_cmd git
need_cmd python3
need_cmd openssl

artifact_path_affects_build() {
  local path="$1"
  case "$path" in
    config/*|lib/*|native/*|priv/*|docker/*)
      return 0
      ;;
    mix.exs|mix.lock|config.example.json|nginx_server.include)
      return 0
      ;;
    scripts/auto-build-devel-artifact.sh|scripts/deploy-*|scripts/rbt-smoke-check.sh|scripts/segment-index-*|scripts/sesame-dvr-memory-soak.py)
      return 1
      ;;
    scripts/*)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

print_path_sample() {
  local label="$1"
  shift
  local count=0
  local path=""
  for path in "$@"; do
    if [[ "$count" -ge 20 ]]; then
      log "$label: ... and $(($# - count)) more"
      return
    fi
    log "$label: $path"
    count=$((count + 1))
  done
}

latest_built_ancestor_commit() {
  local index_path="$1"
  local profile="$2"
  local update_channel="$3"
  local head_sha="$4"
  local candidate=""
  local best_commit=""
  local best_distance=""
  local distance=""

  while IFS= read -r candidate; do
    [[ -n "$candidate" ]] || continue
    if ! git "${safe_git[@]}" cat-file -e "$candidate^{commit}" 2>/dev/null; then
      continue
    fi
    if ! git "${safe_git[@]}" merge-base --is-ancestor "$candidate" "$head_sha" 2>/dev/null; then
      continue
    fi
    distance="$(git "${safe_git[@]}" rev-list --count "$candidate..$head_sha" 2>/dev/null || true)"
    [[ "$distance" =~ ^[0-9]+$ ]] || continue
    if [[ -z "$best_commit" || "$distance" -lt "$best_distance" ]]; then
      best_commit="$candidate"
      best_distance="$distance"
    fi
  done < <(
    python3 - "$index_path" "$profile" "$update_channel" <<'PY'
import json
import sys
from pathlib import Path

index_path, profile, update_channel = sys.argv[1:4]
try:
    doc = json.loads(Path(index_path).read_text(encoding="utf-8"))
except Exception:
    raise SystemExit(0)
seen = set()
for item in doc.get("artifacts") or []:
    if not isinstance(item, dict):
        continue
    if item.get("profile") != profile:
        continue
    if (item.get("updateChannel") or "release") != update_channel:
        continue
    commit = item.get("sourceCommit")
    if not isinstance(commit, str) or not commit or commit in seen:
        continue
    seen.add(commit)
    print(commit)
PY
  )

  [[ -n "$best_commit" ]] || return 1
  printf '%s\n' "$best_commit"
}

profile_built_for_commit() {
  local index_path="$1"
  local profile="$2"
  local update_channel="$3"
  local commit="$4"

  python3 - "$index_path" "$profile" "$update_channel" "$commit" <<'PY'
import json
import sys
from pathlib import Path

index_path, profile, update_channel, commit = sys.argv[1:5]
try:
    doc = json.loads(Path(index_path).read_text(encoding="utf-8"))
except Exception:
    raise SystemExit(1)
for item in doc.get("artifacts") or []:
    if not isinstance(item, dict):
        continue
    if (
        item.get("profile") == profile
        and (item.get("updateChannel") or "release") == update_channel
        and item.get("sourceCommit") == commit
    ):
        raise SystemExit(0)
raise SystemExit(1)
PY
}

if mkdir "$LOCK_DIR" 2>/dev/null; then
  printf '%s\n' "$$" > "$LOCK_DIR/pid"
else
  lock_pid="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
  if [[ "$lock_pid" =~ ^[0-9]+$ ]] && kill -0 "$lock_pid" 2>/dev/null; then
    log "auto-build already running: lock=$LOCK_DIR pid=$lock_pid"
    exit 0
  fi
  rm -rf "$LOCK_DIR"
  mkdir "$LOCK_DIR" 2>/dev/null || {
    log "auto-build lock is busy: $LOCK_DIR"
    exit 0
  }
  printf '%s\n' "$$" > "$LOCK_DIR/pid"
fi

cleanup() {
  rm -rf "$LOCK_DIR"
}
trap cleanup EXIT

install -d -m 0750 "$STATE_DIR"

eval "$(
  python3 - "$CONFIG_PATH" "$AUTO_CHANNEL" "$AUTO_UPDATE_CHANNEL" <<'PY'
import json
import shlex
import sys
from pathlib import Path

config_path, channel, update_channel = sys.argv[1:4]
config = json.loads(Path(config_path).read_text(encoding="utf-8"))
registry = config.get("artifactRegistry") if isinstance(config.get("artifactRegistry"), dict) else {}
builder = registry.get("builder") if isinstance(registry.get("builder"), dict) else {}
git = registry.get("git") if isinstance(registry.get("git"), dict) else {}

repo_path = git.get("repoPath") or ""
branch = git.get("branch") or "elexir-webrtc"
script_path = builder.get("scriptPath") or (str(Path(repo_path) / "scripts" / "run-protected-artifact-builder-job.sh") if repo_path else "")
job_root = builder.get("jobRoot") or "/var/lib/sesame-dvr-license-server/artifact-builder-jobs"
registry_root = registry.get("root") or "/var/www/sesame-dvr-artifacts"
public_base_url = registry.get("publicBaseUrl") or "https://license.sesameware.com/sesame-dvr-artifacts"
client = builder.get("client") or "artifact-builder"
license_json = builder.get("licenseJsonPath") or ""
fingerprint = builder.get("fingerprintPath") or ""
public_key = builder.get("licensePublicKeyPath") or config.get("licensePublicKeyPath") or config.get("publicKeyPath") or ""
private_key = config.get("privateKeyPath") or ""
raw_devel_profiles = builder.get("develProfiles")
if isinstance(raw_devel_profiles, list):
    devel_profiles = [str(item).strip() for item in raw_devel_profiles if str(item).strip()]
elif isinstance(raw_devel_profiles, str):
    devel_profiles = [item.strip() for item in raw_devel_profiles.replace(",", " ").split() if item.strip()]
else:
    devel_profiles = []

signing_keys = config.get("signingKeys") if isinstance(config.get("signingKeys"), list) else []
if not private_key and signing_keys:
    license_key_id = None
    if license_json and Path(license_json).exists():
        try:
            doc = json.loads(Path(license_json).read_text(encoding="utf-8"))
            payload = doc.get("payload") if isinstance(doc.get("payload"), dict) else {}
            license_key_id = payload.get("keyId")
        except Exception:
            license_key_id = None
    config_key_id = config.get("keyId")
    for item in signing_keys:
        if not isinstance(item, dict):
            continue
        if license_key_id and item.get("keyId") != license_key_id and item.get("id") != license_key_id:
            continue
        private_key = item.get("privateKeyPath") or ""
        if private_key:
            break
    if not private_key and config_key_id:
        for item in signing_keys:
            if isinstance(item, dict) and (item.get("keyId") == config_key_id or item.get("id") == config_key_id):
                private_key = item.get("privateKeyPath") or ""
                break

values = {
    "REPO_PATH": repo_path,
    "BRANCH": branch,
    "BUILDER_SCRIPT": script_path,
    "JOB_ROOT": job_root,
    "REGISTRY_ROOT": registry_root,
    "PUBLIC_BASE_URL": public_base_url,
    "CLIENT": client,
    "LICENSE_JSON": license_json,
    "FINGERPRINT_PATH": fingerprint,
    "LICENSE_PUBLIC_KEY": public_key,
    "PRIVATE_KEY_PATH": private_key,
    "CONFIG_DEVEL_PROFILES": " ".join(devel_profiles),
    "REMOTE": builder.get("remote") or "",
    "SSH_CONFIG": builder.get("sshConfigPath") or "",
    "REMOTE_WORK_DIR": builder.get("remoteWorkDir") or "",
    "REMOTE_LOG": builder.get("remoteLog") or "",
    "REQUIRE_DIGEST_LOCK": builder.get("requireDigestLockPath") or "",
    "ARTIFACT_SIGNING_KEY": builder.get("artifactSigningKey") or "",
    "ARTIFACT_SIGNING_PUBLIC_KEY": builder.get("artifactSigningPublicKey") or "",
    "SKIP_BUILDER_PREPARE": "1" if builder.get("skipBuilderPrepare") is True else "0",
    "REBUILD_NATIVE_IMAGES": "1" if builder.get("rebuildNativeImages") is True else "0",
    "SKIP_SELF_TESTS": "1" if builder.get("skipSelfTests") is True else "0",
    "ALLOW_DIRTY_SOURCE": "1" if builder.get("allowDirtySource") is True else "0",
    "AUTO_CHANNEL": channel,
    "AUTO_UPDATE_CHANNEL": update_channel,
}

for key, value in values.items():
    print(f"{key}={shlex.quote(str(value))}")
PY
)"

if [[ "${#PROFILE_ARGS[@]}" -gt 0 ]]; then
  AUTO_PROFILES=("${PROFILE_ARGS[@]}")
elif [[ -n "$AUTO_PROFILES_TEXT" ]]; then
  # shellcheck disable=SC2206
  AUTO_PROFILES=($AUTO_PROFILES_TEXT)
elif [[ -n "${CONFIG_DEVEL_PROFILES:-}" ]]; then
  # shellcheck disable=SC2206
  AUTO_PROFILES=($CONFIG_DEVEL_PROFILES)
else
  # shellcheck disable=SC2206
  AUTO_PROFILES=($AUTO_PROFILES_FALLBACK)
fi
if [[ "${#AUTO_PROFILES[@]}" -eq 0 ]]; then
  die "at least one auto-build profile is required"
fi

[[ -n "${REPO_PATH:-}" ]] || die "artifactRegistry.git.repoPath is missing in $CONFIG_PATH"
[[ -d "$REPO_PATH/.git" ]] || die "Git checkout is missing: $REPO_PATH"
[[ -n "${BUILDER_SCRIPT:-}" ]] || die "artifact builder script is not configured"
[[ -x "$BUILDER_SCRIPT" || -f "$BUILDER_SCRIPT" ]] || die "artifact builder script is missing: $BUILDER_SCRIPT"
[[ -f "$LICENSE_JSON" ]] || die "license input is missing: $LICENSE_JSON"

if [[ -z "${LICENSE_PUBLIC_KEY:-}" ]]; then
  [[ -f "${PRIVATE_KEY_PATH:-}" ]] || die "no license public key path and no readable private key to derive it"
  LICENSE_PUBLIC_KEY="$STATE_DIR/sesame-dvr-license-public.pem"
  tmp_public="$LICENSE_PUBLIC_KEY.tmp.$$"
  openssl pkey -in "$PRIVATE_KEY_PATH" -pubout > "$tmp_public"
  install -m 0640 "$tmp_public" "$LICENSE_PUBLIC_KEY"
  rm -f "$tmp_public"
elif [[ ! -f "$LICENSE_PUBLIC_KEY" ]]; then
  die "license public key is missing: $LICENSE_PUBLIC_KEY"
fi

safe_git=(-c "safe.directory=$REPO_PATH" -C "$REPO_PATH")

if [[ "$SYNC_GIT" == "1" ]]; then
  if ! git "${safe_git[@]}" diff --quiet --ignore-submodules -- ||
     ! git "${safe_git[@]}" diff --cached --quiet --ignore-submodules --; then
    die "refusing to auto-sync dirty checkout: $REPO_PATH"
  fi
  log "fetching origin/$BRANCH"
  git "${safe_git[@]}" fetch -q origin "$BRANCH"
  current_branch="$(git "${safe_git[@]}" branch --show-current || true)"
  if [[ "$current_branch" != "$BRANCH" ]]; then
    git "${safe_git[@]}" checkout -q "$BRANCH"
  fi
  git "${safe_git[@]}" merge --ff-only -q "origin/$BRANCH"
fi

HEAD_SHA="$(git "${safe_git[@]}" rev-parse HEAD)"
HEAD_SHORT="$(git "${safe_git[@]}" rev-parse --short=12 HEAD)"
INDEX_PATH="$REGISTRY_ROOT/$AUTO_CHANNEL/index.json"

profiles_to_build=()
if [[ "$FORCE" == "1" || ! -f "$INDEX_PATH" ]]; then
  profiles_to_build=("${AUTO_PROFILES[@]}")
else
  for profile in "${AUTO_PROFILES[@]}"; do
    if profile_built_for_commit "$INDEX_PATH" "$profile" "$AUTO_UPDATE_CHANNEL" "$HEAD_SHA"; then
      log "$AUTO_CHANNEL/$AUTO_UPDATE_CHANNEL $profile is already built for $HEAD_SHORT"
    else
      profiles_to_build+=("$profile")
    fi
  done
fi

if [[ "${#profiles_to_build[@]}" -eq 0 ]]; then
  log "$AUTO_CHANNEL/$AUTO_UPDATE_CHANNEL all requested profiles are already built for $HEAD_SHORT: ${AUTO_PROFILES[*]}"
  exit 0
fi

if [[ "$FORCE" != "1" && "$CHECK_ARTIFACT_CHANGES" != "0" && -f "$INDEX_PATH" ]]; then
  filtered_profiles=()
  for profile in "${profiles_to_build[@]}"; do
    if ! built_base="$(latest_built_ancestor_commit "$INDEX_PATH" "$profile" "$AUTO_UPDATE_CHANNEL" "$HEAD_SHA")"; then
      filtered_profiles+=("$profile")
      continue
    fi
    changed_paths=()
    relevant_paths=()
    ignored_paths=()
    while IFS= read -r changed_path; do
      [[ -n "$changed_path" ]] || continue
      changed_paths+=("$changed_path")
      if artifact_path_affects_build "$changed_path"; then
        relevant_paths+=("$changed_path")
      else
        ignored_paths+=("$changed_path")
      fi
    done < <(git "${safe_git[@]}" diff --name-only "$built_base" "$HEAD_SHA" --)

    if [[ "${#relevant_paths[@]}" -eq 0 ]]; then
      built_short="$(git "${safe_git[@]}" rev-parse --short=12 "$built_base")"
      log "$AUTO_CHANNEL/$AUTO_UPDATE_CHANNEL $profile is built at $built_short; $HEAD_SHORT has no artifact-relevant changes"
      print_path_sample "non-artifact change" "${ignored_paths[@]}"
      if [[ "$DRY_RUN" == "1" ]]; then
        printf 'skipped_non_artifact_profile=%s\n' "$profile"
      fi
      continue
    fi

    log "$AUTO_CHANNEL/$AUTO_UPDATE_CHANNEL $profile has artifact-relevant changes since latest built commit:"
    print_path_sample "artifact change" "${relevant_paths[@]}"
    filtered_profiles+=("$profile")
  done
  profiles_to_build=()
  if [[ "${#filtered_profiles[@]}" -gt 0 ]]; then
    profiles_to_build=("${filtered_profiles[@]}")
  fi
fi

if [[ "${#profiles_to_build[@]}" -eq 0 ]]; then
  if [[ "$DRY_RUN" == "1" ]]; then
    printf 'dry_run=1\n'
    printf 'skipped_non_artifact_changes=1\n'
    printf 'commit=%s\n' "$HEAD_SHA"
  fi
  exit 0
fi

trigger_profiles=("${profiles_to_build[@]}")
# The public index publish step is profile-set oriented for an update channel.
# Once any requested devel profile needs a rebuild, publish the full requested
# set so `devel` does not become a partial matrix.
profiles_to_build=("${AUTO_PROFILES[@]}")

builder_lock="$JOB_ROOT/.lock"
if [[ -d "$builder_lock" ]]; then
  builder_pid="$(cat "$builder_lock/pid" 2>/dev/null || true)"
  if [[ "$builder_pid" =~ ^[0-9]+$ ]] && kill -0 "$builder_pid" 2>/dev/null; then
    log "artifact builder is busy: lock=$builder_lock pid=$builder_pid"
    exit 0
  fi
fi

command=(
  "$BUILDER_SCRIPT"
  --client "$CLIENT"
  --license-json "$LICENSE_JSON"
  --license-public-key "$LICENSE_PUBLIC_KEY"
  --commit "$HEAD_SHA"
  --channel "$AUTO_CHANNEL"
  --update-channel "$AUTO_UPDATE_CHANNEL"
  --job-root "$JOB_ROOT"
  --remote-root "$REGISTRY_ROOT"
  --public-base-url "$PUBLIC_BASE_URL"
)
for profile in "${profiles_to_build[@]}"; do
  command+=(--profile "$profile")
done

if [[ -f "${FINGERPRINT_PATH:-}" ]]; then
  command+=(--fingerprint "$FINGERPRINT_PATH")
fi
if [[ -n "${REMOTE:-}" ]]; then
  command+=(--remote "$REMOTE")
fi
if [[ -n "${SSH_CONFIG:-}" ]]; then
  command+=(--ssh-config "$SSH_CONFIG")
fi
if [[ -n "${REMOTE_WORK_DIR:-}" ]]; then
  command+=(--remote-work-dir "$REMOTE_WORK_DIR")
fi
if [[ -n "${REMOTE_LOG:-}" ]]; then
  command+=(--remote-log "$REMOTE_LOG")
fi
if [[ -n "${REQUIRE_DIGEST_LOCK:-}" ]]; then
  command+=(--require-digest-lock "$REQUIRE_DIGEST_LOCK")
fi
if [[ -n "${ARTIFACT_SIGNING_KEY:-}" ]]; then
  command+=(--artifact-signing-key "$ARTIFACT_SIGNING_KEY")
fi
if [[ -n "${ARTIFACT_SIGNING_PUBLIC_KEY:-}" ]]; then
  command+=(--artifact-signing-public-key "$ARTIFACT_SIGNING_PUBLIC_KEY")
fi
if [[ "$AUTO_BEAM_HOT_PATCH" == "1" ]]; then
  command+=(--beam-hot-patch)
  if [[ "$AUTO_BEAM_HOT_PATCH_BEST_EFFORT" == "1" ]]; then
    command+=(--beam-hot-patch-best-effort)
  fi
  for module in $AUTO_BEAM_HOT_PATCH_ALLOW_MODULES_TEXT; do
    command+=(--beam-hot-patch-allow-module "$module")
  done
  for subsystem in $AUTO_BEAM_HOT_PATCH_QUIESCE_TEXT; do
    command+=(--beam-hot-patch-quiesce "$subsystem")
  done
fi
if [[ "$SKIP_BUILDER_PREPARE" == "1" ]]; then
  command+=(--skip-builder-prepare)
fi
if [[ "$REBUILD_NATIVE_IMAGES" == "1" ]]; then
  command+=(--rebuild-native-images)
fi
if [[ "$SKIP_SELF_TESTS" == "1" ]]; then
  command+=(--skip-self-tests)
fi
if [[ "$ALLOW_DIRTY_SOURCE" == "1" ]]; then
  command+=(--allow-dirty-source)
fi

log "$AUTO_CHANNEL/$AUTO_UPDATE_CHANNEL trigger profiles for $HEAD_SHORT: ${trigger_profiles[*]}; building requested profiles: ${profiles_to_build[*]}"
if [[ "$DRY_RUN" == "1" ]]; then
  printf 'dry_run=1\n'
  printf 'commit=%s\n' "$HEAD_SHA"
  printf 'trigger_profiles=%s\n' "${trigger_profiles[*]}"
  printf 'profiles=%s\n' "${profiles_to_build[*]}"
  printf 'channel=%s\n' "$AUTO_CHANNEL"
  printf 'update_channel=%s\n' "$AUTO_UPDATE_CHANNEL"
  printf 'command='
  printf '%q ' "${command[@]}"
  printf '\n'
  exit 0
fi

exec "${command[@]}"
