#!/usr/bin/env bash
set -euo pipefail

CONFIG_PATH="${SESAME_DVR_LICENSE_SERVER_CONFIG:-/etc/sesame-dvr-license-server/config.json}"
AUTO_PROFILE="${SESAME_DVR_AUTO_BUILD_PROFILE:-ubuntu24-amd64}"
AUTO_CHANNEL="${SESAME_DVR_AUTO_BUILD_CHANNEL:-protected}"
AUTO_UPDATE_CHANNEL="${SESAME_DVR_AUTO_BUILD_UPDATE_CHANNEL:-devel}"
LOCK_DIR="${SESAME_DVR_AUTO_BUILD_LOCK_DIR:-/var/lib/sesame-dvr-license-server/auto-devel-build.lock}"
STATE_DIR="${SESAME_DVR_AUTO_BUILD_STATE_DIR:-/var/lib/sesame-dvr-license-server/auto-devel-build}"
SYNC_GIT=1
FORCE=0
DRY_RUN=0

usage() {
  cat <<USAGE
Usage:
  $0 [options]

Keep one protected artifact profile built for the latest configured Git commit.

Options:
  --config PATH          License server config. Default: $CONFIG_PATH
  --profile NAME         Builder profile. Default: $AUTO_PROFILE
  --channel NAME         Artifact channel. Default: $AUTO_CHANNEL
  --update-channel NAME  Artifact update channel. Default: $AUTO_UPDATE_CHANNEL
  --lock-dir PATH        Local single-run lock dir. Default: $LOCK_DIR
  --state-dir PATH       Local state dir. Default: $STATE_DIR
  --force                Build even if the index already contains the commit.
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
      AUTO_PROFILE="${2:?}"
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
  python3 - "$CONFIG_PATH" "$AUTO_PROFILE" "$AUTO_CHANNEL" "$AUTO_UPDATE_CHANNEL" <<'PY'
import json
import shlex
import sys
from pathlib import Path

config_path, profile, channel, update_channel = sys.argv[1:5]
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
    "AUTO_PROFILE": profile,
    "AUTO_CHANNEL": channel,
    "AUTO_UPDATE_CHANNEL": update_channel,
}

for key, value in values.items():
    print(f"{key}={shlex.quote(str(value))}")
PY
)"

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

if [[ "$FORCE" != "1" && -f "$INDEX_PATH" ]]; then
  if python3 - "$INDEX_PATH" "$AUTO_PROFILE" "$AUTO_UPDATE_CHANNEL" "$HEAD_SHA" <<'PY'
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
  then
    log "$AUTO_CHANNEL/$AUTO_UPDATE_CHANNEL $AUTO_PROFILE is already built for $HEAD_SHORT"
    exit 0
  fi
fi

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
  --profile "$AUTO_PROFILE"
  --job-root "$JOB_ROOT"
  --remote-root "$REGISTRY_ROOT"
  --public-base-url "$PUBLIC_BASE_URL"
)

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

log "missing $AUTO_CHANNEL/$AUTO_UPDATE_CHANNEL $AUTO_PROFILE for $HEAD_SHORT; starting build"
if [[ "$DRY_RUN" == "1" ]]; then
  printf 'dry_run=1\n'
  printf 'commit=%s\n' "$HEAD_SHA"
  printf 'profile=%s\n' "$AUTO_PROFILE"
  printf 'channel=%s\n' "$AUTO_CHANNEL"
  printf 'update_channel=%s\n' "$AUTO_UPDATE_CHANNEL"
  printf 'command='
  printf '%q ' "${command[@]}"
  printf '\n'
  exit 0
fi

exec "${command[@]}"
