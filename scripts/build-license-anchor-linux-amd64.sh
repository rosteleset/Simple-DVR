#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

IMAGE="${IMAGE:-sesame-dvr-native-builder:ubuntu24-ffmpeg6-amd64}"
PLATFORM="${PLATFORM:-linux/amd64}"
DOCKERFILE="${DOCKERFILE:-"$ROOT_DIR/docker/builder/native-ubuntu24-ffmpeg6/Dockerfile"}"
CACHE_PREFIX="${CACHE_PREFIX:-sesame-dvr-license-anchor-linux-amd64}"
OUT_DIR="${OUT_DIR:-"$ROOT_DIR/_build/license-anchor-linux-amd64"}"
REBUILD_IMAGE=0
DRY_RUN=0
ANCHOR_ARGS=()

usage() {
  cat <<USAGE
Usage: $0 [wrapper options] --fingerprint-sha256 HEX --activation-id ID --license-id ID --build-id ID --build-channel CHANNEL [--secret-hex HEX]

Build the per-instance license anchor for Linux amd64 inside Docker.

Wrapper options:
  --out-dir DIR         Host output directory. Default: $OUT_DIR
  --image NAME:TAG      Docker builder image. Default: $IMAGE
  --platform PLATFORM   Docker platform. Default: $PLATFORM
  --dockerfile PATH     Dockerfile used when image must be built.
  --rebuild-image       Rebuild builder image before compiling.
  --cache-prefix NAME   Docker volume prefix for Cargo caches.
  --dry-run             Validate wrapper options and print selected plan.
  -h, --help            Show this help.

All other arguments are passed to scripts/build-license-anchor.sh.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out-dir)
      OUT_DIR="${2:?}"
      shift 2
      ;;
    --image)
      IMAGE="${2:?}"
      shift 2
      ;;
    --platform)
      PLATFORM="${2:?}"
      shift 2
      ;;
    --dockerfile)
      DOCKERFILE="${2:?}"
      shift 2
      ;;
    --rebuild-image)
      REBUILD_IMAGE=1
      shift
      ;;
    --cache-prefix)
      CACHE_PREFIX="${2:?}"
      shift 2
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
      ANCHOR_ARGS+=("$1")
      shift
      ;;
  esac
done

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "missing required command: $1" >&2
    exit 1
  }
}

case "$PLATFORM" in
  linux/amd64) ;;
  *)
    echo "--platform must be linux/amd64 for this wrapper" >&2
    exit 2
    ;;
esac

if [[ "$OUT_DIR" != /* ]]; then
  OUT_DIR="$(cd "$(dirname "$OUT_DIR")" && pwd)/$(basename "$OUT_DIR")"
fi

if [[ "$DOCKERFILE" != /* ]]; then
  DOCKERFILE="$ROOT_DIR/$DOCKERFILE"
fi

if [[ "$DRY_RUN" == "1" ]]; then
  cat <<PLAN
image=$IMAGE
platform=$PLATFORM
dockerfile=$DOCKERFILE
cache_prefix=$CACHE_PREFIX
out_dir=$OUT_DIR
anchor_args=${ANCHOR_ARGS[*]}
PLAN
  exit 0
fi

need_cmd docker
docker info >/dev/null

docker_env=(
  -e CARGO_HOME=/work/cargo-home
  -e CARGO_TARGET_DIR=/work/cargo-target
  -e CARGO_INCREMENTAL=0
  -e SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1}"
  -e TMPDIR=/work/tmp
)
if [[ -n "${SESAME_DVR_ANCHOR_SECRET_HEX:-}" ]]; then
  docker_env+=(-e SESAME_DVR_ANCHOR_SECRET_HEX)
fi

image_platform=""
if docker image inspect "$IMAGE" >/dev/null 2>&1; then
  image_platform="$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$IMAGE")"
fi

if [[ "$REBUILD_IMAGE" == "1" || "$image_platform" != "$PLATFORM" ]]; then
  docker build --platform "$PLATFORM" -t "$IMAGE" -f "$DOCKERFILE" "$ROOT_DIR"
fi

mkdir -p "$OUT_DIR"

docker run --rm \
  --platform "$PLATFORM" \
  "${docker_env[@]}" \
  -v "$ROOT_DIR:/work/src" \
  -v "$OUT_DIR:/work/out" \
  -v "${CACHE_PREFIX}-cargo-home:/work/cargo-home" \
  -v "${CACHE_PREFIX}-cargo-target:/work/cargo-target" \
  "$IMAGE" \
  bash -lc '
    set -euo pipefail
    export PATH=/usr/local/cargo/bin:$PATH
    mkdir -p /work/cargo-home /work/cargo-target /work/tmp /work/out
    cd /work/src
    scripts/build-license-anchor.sh "$@" --out-dir /work/out
    file /work/out/license_anchor.so | grep -Eq "ELF 64-bit.*x86-64"
  ' bash "${ANCHOR_ARGS[@]}"

echo "$OUT_DIR/license_anchor.so"
