#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

REMOTE="${REMOTE:-root@isdn.sesameware.com}"
REMOTE_WORK_DIR="${REMOTE_WORK_DIR:-/opt/sesame-dvr-protected-builders}"
DIGEST_LOCK_PATH="${DIGEST_LOCK_PATH:-}"
REQUIRE_DIGEST_LOCK_PATH="${REQUIRE_DIGEST_LOCK_PATH:-}"
SSH_CONFIG="${SSH_CONFIG:-}"
RESET_CACHE=0
INSTALL_BINFMT=auto
SKIP_PULL=0
SKIP_NATIVE_BUILD=0
REBUILD_BEAM_IMAGES=0
REBUILD_NATIVE_IMAGES=0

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

Options:
  --remote USER@HOST        Docker builder host. Default: $REMOTE
  --ssh-config PATH         Local SSH config passed to ssh with -F.
  --remote-work-dir PATH    Remote work dir. Default: $REMOTE_WORK_DIR
  --digest-lock PATH        Remote builder image audit JSON. Default: <remote-work-dir>/builder-images.lock.json
  --require-digest-lock PATH
                            Fail if prepared image identities differ from this remote lock JSON.
  --profile NAME            Prepare one protected artifact profile. Can be repeated.
  --profiles "A B C"        Prepare the given space-separated profiles.
  --reset-cache             Remove BEAM build/deps/cache volumes before warming.
  --install-binfmt          Install arm64 binfmt on the remote host when needed.
  --no-install-binfmt       Do not install binfmt; fail if arm64 cannot run.
  --skip-pull               Do not pull BEAM images.
  --skip-native-build       Do not build native builder images.
  --rebuild-beam-images     Rebuild BEAM builder images even when they validate.
  --rebuild-native-images   Rebuild native builder images even when they validate.
  -h, --help                Show this help.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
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
    --digest-lock)
      DIGEST_LOCK_PATH="${2:?}"
      shift 2
      ;;
    --require-digest-lock)
      REQUIRE_DIGEST_LOCK_PATH="${2:?}"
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
    --reset-cache)
      RESET_CACHE=1
      shift
      ;;
    --install-binfmt)
      INSTALL_BINFMT=yes
      shift
      ;;
    --no-install-binfmt)
      INSTALL_BINFMT=no
      shift
      ;;
    --skip-pull)
      SKIP_PULL=1
      shift
      ;;
    --skip-native-build)
      SKIP_NATIVE_BUILD=1
      shift
      ;;
    --rebuild-beam-images)
      REBUILD_BEAM_IMAGES=1
      shift
      ;;
    --rebuild-native-images)
      REBUILD_NATIVE_IMAGES=1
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

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "missing required command: $1" >&2
    exit 1
  }
}

need_cmd ssh
need_cmd tar

case "$REMOTE_WORK_DIR" in
  /*) ;;
  *)
    echo "--remote-work-dir must be absolute" >&2
    exit 2
    ;;
esac
if [[ -z "$DIGEST_LOCK_PATH" ]]; then
  DIGEST_LOCK_PATH="$REMOTE_WORK_DIR/builder-images.lock.json"
fi
case "$DIGEST_LOCK_PATH" in
  /*) ;;
  *)
    echo "--digest-lock must be absolute" >&2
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

PROFILE_LIST="${PROFILES[*]}"
SSH_OPTS=()
if [[ -n "$SSH_CONFIG" ]]; then
  SSH_OPTS+=(-F "$SSH_CONFIG")
fi
SSH_OPTS+=(-o ServerAliveInterval=30 -o ServerAliveCountMax=4)

echo "Preparing Docker builder context on $REMOTE:$REMOTE_WORK_DIR" >&2
ssh "${SSH_OPTS[@]}" "$REMOTE" "set -euo pipefail; rm -rf '$REMOTE_WORK_DIR/context'; install -d -m 0755 '$REMOTE_WORK_DIR/context'"
COPYFILE_DISABLE=1 tar --no-xattrs -C "$ROOT_DIR" -czf - docker/builder |
  ssh "${SSH_OPTS[@]}" "$REMOTE" "set -euo pipefail; tar -xzf - -C '$REMOTE_WORK_DIR/context'"

ssh "${SSH_OPTS[@]}" "$REMOTE" \
  "REMOTE_WORK_DIR='$REMOTE_WORK_DIR' DIGEST_LOCK_PATH='$DIGEST_LOCK_PATH' REQUIRE_DIGEST_LOCK_PATH='$REQUIRE_DIGEST_LOCK_PATH' PROFILE_LIST='$PROFILE_LIST' RESET_CACHE='$RESET_CACHE' INSTALL_BINFMT='$INSTALL_BINFMT' SKIP_PULL='$SKIP_PULL' SKIP_NATIVE_BUILD='$SKIP_NATIVE_BUILD' REBUILD_BEAM_IMAGES='$REBUILD_BEAM_IMAGES' REBUILD_NATIVE_IMAGES='$REBUILD_NATIVE_IMAGES' bash -s" <<'REMOTE_SCRIPT'
set -euo pipefail

CONTEXT="$REMOTE_WORK_DIR/context"

log() {
  printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

die() {
  echo "prepare-isdn-protected-builder-images: $*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

need_cmd docker
need_cmd python3
docker info >/dev/null

host_arch="$(uname -m)"
read -r -a profiles <<< "$PROFILE_LIST"
BUILDX_BUILDER_NAME="${BUILDX_BUILDER_NAME:-sesame-dvr-isdn-builder}"
IMAGE_LOCK_ITEMS="$REMOTE_WORK_DIR/.builder-images.lock.jsonl"

profile_config() {
  local profile="$1"
  case "$profile" in
    ubuntu22-amd64|ubuntu22-arm64)
      arch="${profile##*-}"
      beam_base_image="hexpm/elixir:1.18.4-erlang-25.3.2.8-ubuntu-jammy-20260410"
      beam_image="sesame-dvr-beam-builder:ubuntu22-otp25-elixir1184-$arch"
      beam_dockerfile="docker/builder/beam-ubuntu22-otp25-elixir1184/Dockerfile"
      native_image="sesame-dvr-native-builder:ubuntu22-ffmpeg4-$arch"
      native_dockerfile="docker/builder/native-ubuntu22-ffmpeg4/Dockerfile"
      cache_prefix="sesame-dvr-builder-ubuntu22-$arch"
      native_cache_prefix="sesame-dvr-native-ubuntu22-ffmpeg4-$arch"
      ;;
    ubuntu24-amd64|ubuntu24-arm64)
      arch="${profile##*-}"
      beam_base_image="hexpm/elixir:1.18.4-erlang-25.3.2.8-ubuntu-noble-20260410"
      beam_image="sesame-dvr-beam-builder:ubuntu24-otp25-elixir1184-$arch"
      beam_dockerfile="docker/builder/beam-ubuntu24-otp25-elixir1184/Dockerfile"
      native_image="sesame-dvr-native-builder:ubuntu24-ffmpeg6-$arch"
      native_dockerfile="docker/builder/native-ubuntu24-ffmpeg6/Dockerfile"
      cache_prefix="sesame-dvr-builder-ubuntu24-$arch"
      native_cache_prefix="sesame-dvr-native-ubuntu24-ffmpeg6-$arch"
      ;;
    ubuntu26-amd64)
      arch="${profile##*-}"
      beam_base_image="hexpm/elixir:1.18.4-erlang-27.3.4.6-ubuntu-resolute-20260421"
      beam_image="sesame-dvr-beam-builder:ubuntu26-otp27-elixir1184-$arch"
      beam_dockerfile="docker/builder/beam-ubuntu26-otp27-elixir1184/Dockerfile"
      native_image="sesame-dvr-native-builder:ubuntu26-ffmpeg7-$arch"
      native_dockerfile="docker/builder/native-ubuntu26-ffmpeg7/Dockerfile"
      cache_prefix="sesame-dvr-builder-ubuntu26-$arch"
      native_cache_prefix="sesame-dvr-native-ubuntu26-ffmpeg7-$arch"
      ;;
    debian12-amd64|debian12-arm64)
      arch="${profile##*-}"
      beam_base_image="hexpm/elixir:1.18.4-erlang-25.3.2.8-debian-bookworm-20260421"
      beam_image="sesame-dvr-beam-builder:debian12-otp25-elixir1184-$arch"
      beam_dockerfile="docker/builder/beam-debian12-otp25-elixir1184/Dockerfile"
      native_image="sesame-dvr-native-builder:debian12-ffmpeg5-$arch"
      native_dockerfile="docker/builder/native-debian12-ffmpeg5/Dockerfile"
      cache_prefix="sesame-dvr-builder-debian12-$arch"
      native_cache_prefix="sesame-dvr-native-debian12-ffmpeg5-$arch"
      ;;
    debian13-amd64|debian13-arm64)
      arch="${profile##*-}"
      beam_base_image="hexpm/elixir:1.18.4-erlang-25.3.2.8-debian-trixie-20260421"
      beam_image="sesame-dvr-beam-builder:debian13-otp25-elixir1184-$arch"
      beam_dockerfile="docker/builder/beam-debian13-otp25-elixir1184/Dockerfile"
      native_image="sesame-dvr-native-builder:debian13-ffmpeg7-$arch"
      native_dockerfile="docker/builder/native-debian13-ffmpeg7/Dockerfile"
      cache_prefix="sesame-dvr-builder-debian13-$arch"
      native_cache_prefix="sesame-dvr-native-debian13-ffmpeg7-$arch"
      ;;
    *)
      die "unsupported profile: $profile"
      ;;
  esac

  platform="linux/$arch"
}

ensure_arm64_binfmt() {
  local needs_arm64=0
  local profile
  for profile in "${profiles[@]}"; do
    case "$profile" in
      *-arm64) needs_arm64=1 ;;
    esac
  done

  [[ "$needs_arm64" == "1" ]] || return 0
  [[ "$host_arch" != "aarch64" && "$host_arch" != "arm64" ]] || return 0

  if docker run --rm --platform linux/arm64 alpine:3.20 uname -m >/dev/null 2>&1; then
    log "arm64 binfmt is already available"
    return 0
  fi

  case "$INSTALL_BINFMT" in
    auto|yes)
      log "installing arm64 binfmt through tonistiigi/binfmt"
      docker run --privileged --rm tonistiigi/binfmt --install arm64 >/dev/null
      docker run --rm --platform linux/arm64 alpine:3.20 uname -m >/dev/null
      ;;
    no)
      die "arm64 Docker platform is not available; rerun with --install-binfmt"
      ;;
    *)
      die "invalid INSTALL_BINFMT=$INSTALL_BINFMT"
      ;;
  esac
}

ensure_buildx() {
  [[ "$SKIP_NATIVE_BUILD" != "1" ]] || return 0

  if ! docker buildx version >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1; then
      log "installing docker buildx"
      export DEBIAN_FRONTEND=noninteractive
      apt-get update >/dev/null
      if ! apt-get install -y --no-install-recommends docker-buildx >/dev/null; then
        apt-get install -y --no-install-recommends docker-buildx-plugin >/dev/null
      fi
    fi
  fi

  docker buildx version >/dev/null 2>&1 || die "docker buildx is unavailable; install docker-buildx on $(hostname)"

  if docker buildx inspect "$BUILDX_BUILDER_NAME" >/dev/null 2>&1; then
    docker buildx use "$BUILDX_BUILDER_NAME" >/dev/null
  else
    log "creating buildx builder $BUILDX_BUILDER_NAME"
    docker buildx create --name "$BUILDX_BUILDER_NAME" --driver docker-container --use >/dev/null
  fi

  docker buildx inspect --bootstrap >/dev/null
}

reset_beam_cache() {
  local prefix="$1"
  docker volume rm \
    "$prefix-mix" \
    "$prefix-hex" \
    "$prefix-deps" \
    "$prefix-build" >/dev/null 2>&1 || true
}

ensure_volumes() {
  local prefix="$1"
  docker volume create "$prefix-mix" >/dev/null
  docker volume create "$prefix-hex" >/dev/null
  docker volume create "$prefix-deps" >/dev/null
  docker volume create "$prefix-build" >/dev/null
}

ensure_native_volumes() {
  local prefix="$1"
  docker volume create "$prefix-cargo-home" >/dev/null
  docker volume create "$prefix-cargo-target" >/dev/null
}

warm_beam_image() {
  local image="$1"
  local platform="$2"
  local prefix="$3"

  log "warming BEAM image $image ($platform)"
  docker run --rm \
    --platform "$platform" \
    -v "$prefix-mix:/root/.mix" \
    -v "$prefix-hex:/root/.hex" \
    "$image" \
    bash -lc '
      set -euo pipefail
      export ERL_AFLAGS="${ERL_AFLAGS:-+S 1:1 +sbwt none +sbwtdcpu none +sbwtdio none}"
      export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
      if ! command -v curl >/dev/null 2>&1 || [[ ! -f /etc/ssl/certs/ca-certificates.crt ]]; then
        apt-get update >/dev/null
        apt-get install -y --no-install-recommends ca-certificates curl >/dev/null
      fi
      mix local.hex --force >/dev/null
      mix local.rebar --force >/dev/null
      elixir --version
      erl -noshell -eval "io:format(\"otp=~s erts=~s~n\", [erlang:system_info(otp_release), erlang:system_info(version)]), halt()."
    '
}

beam_image_ready() {
  local image="$1"
  local platform="$2"
  local actual

  docker image inspect "$image" >/dev/null 2>&1 || return 1
  actual="$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$image")"
  [[ "$actual" == "$platform" ]] || return 1

  docker run --rm --platform "$platform" "$image" bash -lc '
    set -euo pipefail
    command -v elixir >/dev/null
    command -v mix >/dev/null
    command -v file >/dev/null
    command -v strings >/dev/null
    command -v git >/dev/null
    command -v make >/dev/null
    command -v gcc >/dev/null
    test -f /etc/ssl/certs/ca-certificates.crt
  '
}

build_beam_image() {
  local image="$1"
  local platform="$2"
  local dockerfile="$3"

  if [[ "$REBUILD_BEAM_IMAGES" != "1" ]] && beam_image_ready "$image" "$platform"; then
    log "BEAM image $image ($platform) is already ready"
    return 0
  fi

  log "building BEAM image $image ($platform)"
  docker build --platform "$platform" -t "$image" -f "$CONTEXT/$dockerfile" "$CONTEXT"
  beam_image_ready "$image" "$platform"
}

build_native_image() {
  local image="$1"
  local platform="$2"
  local dockerfile="$3"
  local cache_prefix="$4"

  [[ "$SKIP_NATIVE_BUILD" != "1" ]] || return 0

  log "building native image $image ($platform)"
  ensure_native_volumes "$cache_prefix"
  if [[ "$REBUILD_NATIVE_IMAGES" != "1" ]] && native_image_ready "$image" "$platform"; then
    log "native image $image ($platform) is already ready"
    return 0
  fi

  docker buildx build --load --platform "$platform" -t "$image" -f "$CONTEXT/$dockerfile" "$CONTEXT"
  validate_native_image_platform "$image" "$platform"
  smoke_native_image "$image" "$platform"
}

native_image_ready() {
  local image="$1"
  local platform="$2"

  docker image inspect "$image" >/dev/null 2>&1 || return 1
  validate_native_image_platform "$image" "$platform" || return 1
  smoke_native_image "$image" "$platform" || return 1
}

smoke_native_image() {
  local image="$1"
  local platform="$2"

  docker run --rm --platform "$platform" "$image" bash -lc '
    set -euo pipefail
    command -v cargo >/dev/null
    command -v pkg-config >/dev/null
    pkg-config --libs libavformat >/dev/null
    file --version >/dev/null
  '
}

validate_native_image_platform() {
  local image="$1"
  local platform="$2"
  local actual
  local machine

  actual="$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$image")"
  [[ "$actual" == "$platform" ]] || die "$image was built for $actual, expected $platform"

  machine="$(docker run --rm --platform "$platform" "$image" uname -m)"
  case "$platform:$machine" in
    linux/amd64:x86_64|linux/arm64:aarch64|linux/arm64:arm64) ;;
    *)
      die "$image runtime machine is $machine, expected $platform"
      ;;
  esac
}

append_image_lock_record() {
  local profile="$1"
  local role="$2"
  local image="$3"
  local expected_platform="$4"
  local dockerfile="${5:-}"
  local cache_prefix_value="${6:-}"
  local inspect_json

  inspect_json="$(docker image inspect "$image")"
  INSPECT_JSON="$inspect_json" \
    python3 - "$IMAGE_LOCK_ITEMS" "$profile" "$role" "$image" "$expected_platform" "$dockerfile" "$cache_prefix_value" <<'PY'
import json
import os
import sys
from pathlib import Path

items_path, profile, role, image, expected_platform, dockerfile, cache_prefix = sys.argv[1:8]
docs = json.loads(os.environ["INSPECT_JSON"])
if not docs:
    raise SystemExit(f"docker image inspect returned no records for {image}")
doc = docs[0]
record = {
    "profile": profile,
    "role": role,
    "image": image,
    "expectedPlatform": expected_platform,
    "imageId": doc.get("Id"),
    "repoDigests": doc.get("RepoDigests") or [],
    "created": doc.get("Created"),
    "os": doc.get("Os"),
    "architecture": doc.get("Architecture"),
    "dockerfile": dockerfile or None,
    "cachePrefix": cache_prefix or None,
}
with Path(items_path).open("a", encoding="utf-8") as handle:
    handle.write(json.dumps(record, ensure_ascii=False, sort_keys=True) + "\n")
PY
}

write_image_lock() {
  python3 - "$IMAGE_LOCK_ITEMS" "$DIGEST_LOCK_PATH" <<'PY'
import json
import os
import socket
import sys
from datetime import datetime, timezone
from pathlib import Path

items_path = Path(sys.argv[1])
lock_path = Path(sys.argv[2])
images = []
if items_path.exists():
    for line in items_path.read_text(encoding="utf-8").splitlines():
        if line.strip():
            images.append(json.loads(line))

profiles = sorted({image["profile"] for image in images})
lock = {
    "schema": "sesame-dvr-builder-images-lock-v1",
    "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "host": socket.gethostname(),
    "profiles": profiles,
    "images": images,
}
lock_path.parent.mkdir(parents=True, exist_ok=True)
lock_path.write_text(json.dumps(lock, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY
  log "wrote builder image lock: $DIGEST_LOCK_PATH"
}

verify_required_image_lock() {
  [[ -n "$REQUIRE_DIGEST_LOCK_PATH" ]] || return 0
  [[ -f "$REQUIRE_DIGEST_LOCK_PATH" ]] || die "required builder image lock is missing: $REQUIRE_DIGEST_LOCK_PATH"

  python3 - "$IMAGE_LOCK_ITEMS" "$REQUIRE_DIGEST_LOCK_PATH" <<'PY'
import json
import sys
from pathlib import Path

items_path = Path(sys.argv[1])
required_path = Path(sys.argv[2])

current = []
for line in items_path.read_text(encoding="utf-8").splitlines():
    if line.strip():
        current.append(json.loads(line))

required_doc = json.loads(required_path.read_text(encoding="utf-8"))
required_images = required_doc.get("images") or []

def key(record):
    return (
        record.get("profile"),
        record.get("role"),
        record.get("image"),
        record.get("expectedPlatform"),
    )

required_by_key = {key(record): record for record in required_images}
errors = []

for record in current:
    record_key = key(record)
    expected = required_by_key.get(record_key)
    label = "/".join(str(part) for part in record_key if part)
    if expected is None:
        errors.append(f"{label}: missing from required lock")
        continue

    if expected.get("imageId") != record.get("imageId"):
        errors.append(
            f"{label}: imageId mismatch expected={expected.get('imageId')} actual={record.get('imageId')}"
        )

    expected_digests = sorted(expected.get("repoDigests") or [])
    actual_digests = sorted(record.get("repoDigests") or [])
    if expected_digests and actual_digests and expected_digests != actual_digests:
        errors.append(
            f"{label}: repoDigests mismatch expected={expected_digests} actual={actual_digests}"
        )

if errors:
    raise SystemExit("builder image lock verification failed:\n" + "\n".join(errors))
PY
  log "verified builder image identities against $REQUIRE_DIGEST_LOCK_PATH"
}

ensure_arm64_binfmt
ensure_buildx
: > "$IMAGE_LOCK_ITEMS"

for profile in "${profiles[@]}"; do
  profile_config "$profile"
  log "preparing profile $profile"

  if [[ "$RESET_CACHE" == "1" ]]; then
    log "resetting BEAM cache volumes for $profile"
    reset_beam_cache "$cache_prefix"
  fi

  ensure_volumes "$cache_prefix"

  if [[ "$SKIP_PULL" != "1" ]]; then
    log "pulling $beam_base_image ($platform)"
    docker pull --platform "$platform" "$beam_base_image"
  fi

  build_beam_image "$beam_image" "$platform" "$beam_dockerfile"
  warm_beam_image "$beam_image" "$platform" "$cache_prefix"
  build_native_image "$native_image" "$platform" "$native_dockerfile" "$native_cache_prefix"
  append_image_lock_record "$profile" "beam" "$beam_image" "$platform" "$beam_dockerfile" "$cache_prefix"
  if [[ "$SKIP_NATIVE_BUILD" != "1" ]]; then
    append_image_lock_record "$profile" "native" "$native_image" "$platform" "$native_dockerfile" "$native_cache_prefix"
  fi
done

write_image_lock
verify_required_image_lock
log "prepared ${#profiles[@]} protected builder profile(s)"
REMOTE_SCRIPT

echo "Prepared protected builder images on $REMOTE" >&2
echo "Remote builder image lock: $REMOTE:$DIGEST_LOCK_PATH" >&2
