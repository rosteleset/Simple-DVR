#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

CLIENT="${CLIENT:-}"
LICENSE_JSON="${LICENSE_JSON:-}"
LICENSE_PUBLIC_KEY="${LICENSE_PUBLIC_KEY:-}"
FINGERPRINT_PATH="${FINGERPRINT_PATH:-}"
ARTIFACT_ROOT="${ARTIFACT_ROOT:-"$ROOT_DIR/_build/protected-artifacts"}"
COMMIT="${COMMIT:-HEAD}"
CHANNEL="${CHANNEL:-bootstrap-customer-specific}"
UPDATE_CHANNEL="${UPDATE_CHANNEL:-release}"
BUILD_ID="${BUILD_ID:-}"
PROFILE="${PROFILE:-ubuntu24-otp25}"
INCLUDE_ERTS="${INCLUDE_ERTS:-}"

IMAGE="${IMAGE:-}"
PLATFORM="${PLATFORM:-}"
DOCKERFILE="${DOCKERFILE:-}"
REBUILD_IMAGE=0
CACHE_PREFIX="${CACHE_PREFIX:-}"
DRY_RUN=0

NIF_MODE="${NIF_MODE:-}"
NIF_ARTIFACT="${NIF_ARTIFACT:-}"
ALLOW_STALE_NIF_REUSE=0
NIF_IMAGE="${NIF_IMAGE:-}"
NIF_PLATFORM="${NIF_PLATFORM:-}"
NIF_DOCKERFILE="${NIF_DOCKERFILE:-}"
REBUILD_NIF_IMAGE=0
NIF_CACHE_PREFIX="${NIF_CACHE_PREFIX:-}"
NIF_TARGET_CACHE_KEY="${NIF_TARGET_CACHE_KEY:-}"

ALLOW_FFMPEG_CLI_SMOKE=0
REQUIRE_LICENSE_PUBLIC_KEY_ID="${REQUIRE_LICENSE_PUBLIC_KEY_ID:-}"
REQUIRE_LICENSE_PUBLIC_KEY_VERSION="${REQUIRE_LICENSE_PUBLIC_KEY_VERSION:-}"
ALLOW_MISSING_LICENSE_PUBLIC_KEY_POLICY=0

unsafe_artifact_policy_allowed() {
  case "${SESAME_DVR_ALLOW_UNSAFE_ARTIFACT_POLICY:-0}" in
    1|true|TRUE|yes|YES|on|ON) return 0 ;;
    *) return 1 ;;
  esac
}

require_unsafe_artifact_policy() {
  local flag="$1"
  if ! unsafe_artifact_policy_allowed; then
    echo "$flag is disabled for official protected artifacts; set SESAME_DVR_ALLOW_UNSAFE_ARTIFACT_POLICY=1 only for an explicit support/debug build" >&2
    exit 2
  fi
}

usage() {
  cat <<USAGE
Usage:
  $0 --license-json <path> --license-public-key <path> [options]

Options:
  --client <name>                    Optional customer/server label used in metadata.
  --license-json <path>              Signed license.json used as private build input.
  --license-public-key <path>        Public key PEM expected to match compiled release key.
  --fingerprint <path>               Optional fingerprint.txt copied into private artifact dir.
  --artifact-root <path>             Private artifact output root. Default: $ARTIFACT_ROOT.
  --commit <rev>                     Git commit/revision to package. Default: HEAD.
  --target-profile <name>            Target profile:
                                      ubuntu24-otp25 (default),
                                      ubuntu22-amd64,
                                      ubuntu24-amd64,
                                      ubuntu26-amd64,
                                      debian12-amd64,
                                      debian13-amd64,
                                      otp281-ffmpeg58,
                                      video-server.
  --channel <name>                   Artifact channel. Default: $CHANNEL.
  --update-channel <name>            Update track written to artifact metadata. Default: $UPDATE_CHANNEL.
  --build-id <id>                    Artifact build id. Default: <commit>-<built-at>.
  --include-erts                     Build self-contained release with ERTS.
  --no-include-erts                  Build no-ERTS release.
  --image <name:tag>                 BEAM builder image.
  --platform <platform>              Docker platform for BEAM build.
  --dockerfile <path>                Dockerfile for rebuilding BEAM builder image.
  --rebuild-image                    Rebuild the BEAM builder image.
  --cache-prefix <name>              Docker volume prefix for BEAM caches.
  --dry-run                          Validate inputs and print build plan JSON
                                      without Docker or artifact writes.

NIF options:
  --build-nif                        Build fresh target Linux NIF in Docker.
  --reuse-nif                        Reuse NIF from --nif-artifact/latest client artifact.
  --nif-artifact <tar.gz>            Release artifact to reuse target Linux NIF from.
  --allow-stale-nif-reuse            Allow NIF reuse even if native paths changed.
  --nif-image <name:tag>             Native builder image.
  --nif-platform <platform>          Docker platform for native builder.
  --nif-dockerfile <path>            Dockerfile for native builder.
  --rebuild-nif-image                Rebuild the native builder image.
  --nif-cache-prefix <name>          Docker volume prefix for Cargo caches.

Policy options:
  --allow-ffmpeg-cli-smoke           Mark artifact smoke policy as allowing
                                      existing ffmpeg CLI ingest processes.
                                      Requires SESAME_DVR_ALLOW_UNSAFE_ARTIFACT_POLICY=1.
  --require-license-public-key-id ID Require compiled public key id.
  --require-license-public-key-version VERSION
                                      Require compiled public key version.
  --allow-missing-license-public-key-policy
                                      Allow build without license repo production
                                      public key policy file. Dev/internal only.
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
    --artifact-root)
      ARTIFACT_ROOT="${2:?}"
      shift 2
      ;;
    --commit)
      COMMIT="${2:?}"
      shift 2
      ;;
    --target-profile|--profile)
      PROFILE="${2:?}"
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
    --build-id)
      BUILD_ID="${2:?}"
      shift 2
      ;;
    --include-erts)
      INCLUDE_ERTS=true
      shift
      ;;
    --no-include-erts)
      INCLUDE_ERTS=false
      shift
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
    --build-nif)
      NIF_MODE="build"
      shift
      ;;
    --reuse-nif)
      NIF_MODE="reuse"
      shift
      ;;
    --nif-artifact)
      NIF_ARTIFACT="${2:?}"
      shift 2
      ;;
    --allow-stale-nif-reuse)
      ALLOW_STALE_NIF_REUSE=1
      shift
      ;;
    --nif-image)
      NIF_IMAGE="${2:?}"
      shift 2
      ;;
    --nif-platform)
      NIF_PLATFORM="${2:?}"
      shift 2
      ;;
    --nif-dockerfile)
      NIF_DOCKERFILE="${2:?}"
      shift 2
      ;;
    --rebuild-nif-image)
      REBUILD_NIF_IMAGE=1
      shift
      ;;
    --nif-cache-prefix)
      NIF_CACHE_PREFIX="${2:?}"
      shift 2
      ;;
    --allow-ffmpeg-cli-smoke)
      require_unsafe_artifact_policy "$1"
      ALLOW_FFMPEG_CLI_SMOKE=1
      shift
      ;;
    --require-license-public-key-id)
      REQUIRE_LICENSE_PUBLIC_KEY_ID="${2:?}"
      shift 2
      ;;
    --require-license-public-key-version)
      REQUIRE_LICENSE_PUBLIC_KEY_VERSION="${2:?}"
      shift 2
      ;;
    --allow-missing-license-public-key-policy)
      ALLOW_MISSING_LICENSE_PUBLIC_KEY_POLICY=1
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

case "$PROFILE" in
  ubuntu24-otp25)
    : "${INCLUDE_ERTS:=false}"
    TARGET_ARCH="amd64"
    : "${IMAGE:=sesame-dvr-builder:ubuntu24-otp25-elixir1184-$TARGET_ARCH}"
    : "${PLATFORM:=linux/amd64}"
    : "${DOCKERFILE:=$ROOT_DIR/docker/builder/ubuntu24-otp25-elixir1184/Dockerfile}"
    : "${CACHE_PREFIX:=sesame-dvr-builder}"
    : "${NIF_MODE:=reuse}"
    : "${NIF_IMAGE:=sesame-dvr-native-builder:ubuntu24-ffmpeg6}"
    : "${NIF_PLATFORM:=linux/amd64}"
    : "${NIF_DOCKERFILE:=$ROOT_DIR/docker/builder/native-ubuntu24-ffmpeg6/Dockerfile}"
    : "${NIF_CACHE_PREFIX:=sesame-dvr-native-ubuntu24-ffmpeg6}"
    ARTIFACT_KIND="protected_noerts_ubuntu2404_otp25328_linux_amd64_nif"
    ARTIFACT_NAME_PREFIX="sesame-dvr-noerts-ubuntu2404-otp25328-linux-amd64-nif-protected"
    TARGET_DISTRIBUTION="Ubuntu 24.04.4 LTS"
    TARGET_OTP="25.3.2.8+dfsg-1ubuntu4.6"
    TARGET_ERTS="13.2.2.5"
    TARGET_KERNEL="8.5.4.2"
    TARGET_STDLIB="4.3.1.3"
    ;;
  ubuntu22-amd64)
    : "${INCLUDE_ERTS:=true}"
    TARGET_ARCH="${PROFILE##*-}"
    : "${IMAGE:=sesame-dvr-beam-builder:ubuntu22-otp25-elixir1184-$TARGET_ARCH}"
    : "${PLATFORM:=linux/$TARGET_ARCH}"
    : "${DOCKERFILE:=$ROOT_DIR/docker/builder/beam-ubuntu22-otp25-elixir1184/Dockerfile}"
    : "${CACHE_PREFIX:=sesame-dvr-builder-ubuntu22-$TARGET_ARCH}"
    : "${NIF_MODE:=build}"
    : "${NIF_IMAGE:=sesame-dvr-native-builder:ubuntu22-ffmpeg4-$TARGET_ARCH}"
    : "${NIF_PLATFORM:=linux/$TARGET_ARCH}"
    : "${NIF_DOCKERFILE:=$ROOT_DIR/docker/builder/native-ubuntu22-ffmpeg4/Dockerfile}"
    : "${NIF_CACHE_PREFIX:=sesame-dvr-native-ubuntu22-ffmpeg4-$TARGET_ARCH}"
    ARTIFACT_KIND="protected_includeerts_ubuntu2204_linux_${TARGET_ARCH}_nif"
    ARTIFACT_NAME_PREFIX="sesame-dvr-includeerts-ubuntu2204-linux-${TARGET_ARCH}-nif-protected"
    TARGET_DISTRIBUTION="Ubuntu 22.04 LTS"
    TARGET_OTP="auto"
    TARGET_ERTS="auto"
    TARGET_KERNEL="auto"
    TARGET_STDLIB="auto"
    ;;
  ubuntu24-amd64)
    : "${INCLUDE_ERTS:=true}"
    TARGET_ARCH="${PROFILE##*-}"
    : "${IMAGE:=sesame-dvr-beam-builder:ubuntu24-otp25-elixir1184-$TARGET_ARCH}"
    : "${PLATFORM:=linux/$TARGET_ARCH}"
    : "${DOCKERFILE:=$ROOT_DIR/docker/builder/beam-ubuntu24-otp25-elixir1184/Dockerfile}"
    : "${CACHE_PREFIX:=sesame-dvr-builder-ubuntu24-$TARGET_ARCH}"
    : "${NIF_MODE:=build}"
    : "${NIF_IMAGE:=sesame-dvr-native-builder:ubuntu24-ffmpeg6-$TARGET_ARCH}"
    : "${NIF_PLATFORM:=linux/$TARGET_ARCH}"
    : "${NIF_DOCKERFILE:=$ROOT_DIR/docker/builder/native-ubuntu24-ffmpeg6/Dockerfile}"
    : "${NIF_CACHE_PREFIX:=sesame-dvr-native-ubuntu24-ffmpeg6-$TARGET_ARCH}"
    ARTIFACT_KIND="protected_includeerts_ubuntu2404_linux_${TARGET_ARCH}_nif"
    ARTIFACT_NAME_PREFIX="sesame-dvr-includeerts-ubuntu2404-linux-${TARGET_ARCH}-nif-protected"
    TARGET_DISTRIBUTION="Ubuntu 24.04 LTS"
    TARGET_OTP="auto"
    TARGET_ERTS="auto"
    TARGET_KERNEL="auto"
    TARGET_STDLIB="auto"
    ;;
  ubuntu26-amd64)
    : "${INCLUDE_ERTS:=true}"
    TARGET_ARCH="${PROFILE##*-}"
    : "${IMAGE:=sesame-dvr-beam-builder:ubuntu26-otp27-elixir1184-$TARGET_ARCH}"
    : "${PLATFORM:=linux/$TARGET_ARCH}"
    : "${DOCKERFILE:=$ROOT_DIR/docker/builder/beam-ubuntu26-otp27-elixir1184/Dockerfile}"
    : "${CACHE_PREFIX:=sesame-dvr-builder-ubuntu26-$TARGET_ARCH}"
    : "${NIF_MODE:=build}"
    : "${NIF_IMAGE:=sesame-dvr-native-builder:ubuntu26-ffmpeg7-$TARGET_ARCH}"
    : "${NIF_PLATFORM:=linux/$TARGET_ARCH}"
    : "${NIF_DOCKERFILE:=$ROOT_DIR/docker/builder/native-ubuntu26-ffmpeg7/Dockerfile}"
    : "${NIF_CACHE_PREFIX:=sesame-dvr-native-ubuntu26-ffmpeg7-$TARGET_ARCH}"
    ARTIFACT_KIND="protected_includeerts_ubuntu2604_linux_${TARGET_ARCH}_nif"
    ARTIFACT_NAME_PREFIX="sesame-dvr-includeerts-ubuntu2604-linux-${TARGET_ARCH}-nif-protected"
    TARGET_DISTRIBUTION="Ubuntu 26.04 LTS"
    TARGET_OTP="auto"
    TARGET_ERTS="auto"
    TARGET_KERNEL="auto"
    TARGET_STDLIB="auto"
    ;;
  debian12-amd64)
    : "${INCLUDE_ERTS:=true}"
    TARGET_ARCH="${PROFILE##*-}"
    : "${IMAGE:=sesame-dvr-beam-builder:debian12-otp25-elixir1184-$TARGET_ARCH}"
    : "${PLATFORM:=linux/$TARGET_ARCH}"
    : "${DOCKERFILE:=$ROOT_DIR/docker/builder/beam-debian12-otp25-elixir1184/Dockerfile}"
    : "${CACHE_PREFIX:=sesame-dvr-builder-debian12-$TARGET_ARCH}"
    : "${NIF_MODE:=build}"
    : "${NIF_IMAGE:=sesame-dvr-native-builder:debian12-ffmpeg5-$TARGET_ARCH}"
    : "${NIF_PLATFORM:=linux/$TARGET_ARCH}"
    : "${NIF_DOCKERFILE:=$ROOT_DIR/docker/builder/native-debian12-ffmpeg5/Dockerfile}"
    : "${NIF_CACHE_PREFIX:=sesame-dvr-native-debian12-ffmpeg5-$TARGET_ARCH}"
    ARTIFACT_KIND="protected_includeerts_debian12_linux_${TARGET_ARCH}_nif"
    ARTIFACT_NAME_PREFIX="sesame-dvr-includeerts-debian12-linux-${TARGET_ARCH}-nif-protected"
    TARGET_DISTRIBUTION="Debian 12 bookworm"
    TARGET_OTP="auto"
    TARGET_ERTS="auto"
    TARGET_KERNEL="auto"
    TARGET_STDLIB="auto"
    ;;
  debian13-amd64)
    : "${INCLUDE_ERTS:=true}"
    TARGET_ARCH="${PROFILE##*-}"
    : "${IMAGE:=sesame-dvr-beam-builder:debian13-otp25-elixir1184-$TARGET_ARCH}"
    : "${PLATFORM:=linux/$TARGET_ARCH}"
    : "${DOCKERFILE:=$ROOT_DIR/docker/builder/beam-debian13-otp25-elixir1184/Dockerfile}"
    : "${CACHE_PREFIX:=sesame-dvr-builder-debian13-$TARGET_ARCH}"
    : "${NIF_MODE:=build}"
    : "${NIF_IMAGE:=sesame-dvr-native-builder:debian13-ffmpeg7-$TARGET_ARCH}"
    : "${NIF_PLATFORM:=linux/$TARGET_ARCH}"
    : "${NIF_DOCKERFILE:=$ROOT_DIR/docker/builder/native-debian13-ffmpeg7/Dockerfile}"
    : "${NIF_CACHE_PREFIX:=sesame-dvr-native-debian13-ffmpeg7-$TARGET_ARCH}"
    ARTIFACT_KIND="protected_includeerts_debian13_linux_${TARGET_ARCH}_nif"
    ARTIFACT_NAME_PREFIX="sesame-dvr-includeerts-debian13-linux-${TARGET_ARCH}-nif-protected"
    TARGET_DISTRIBUTION="Debian 13 trixie"
    TARGET_OTP="auto"
    TARGET_ERTS="auto"
    TARGET_KERNEL="auto"
    TARGET_STDLIB="auto"
    ;;
  otp281-ffmpeg58|video-server)
    : "${INCLUDE_ERTS:=false}"
    TARGET_ARCH="amd64"
    : "${IMAGE:=hexpm/elixir:1.19.5-erlang-28.1-ubuntu-jammy-20260410}"
    : "${PLATFORM:=linux/amd64}"
    : "${CACHE_PREFIX:=sesame-dvr-builder-otp281}"
    : "${NIF_MODE:=build}"
    : "${NIF_IMAGE:=sesame-dvr-native-builder:bullseye-ffmpeg58}"
    : "${NIF_PLATFORM:=linux/amd64}"
    : "${NIF_DOCKERFILE:=$ROOT_DIR/docker/builder/native-bullseye-ffmpeg58/Dockerfile}"
    : "${NIF_CACHE_PREFIX:=sesame-dvr-native-bullseye-ffmpeg58}"
    ARTIFACT_KIND="protected_noerts_otp281_linux_amd64"
    ARTIFACT_NAME_PREFIX="sesame-dvr-noerts-otp281-linux-amd64-nif-protected"
    TARGET_DISTRIBUTION="Ubuntu 22.04 runtime compatible"
    TARGET_OTP="28.1"
    TARGET_ERTS="16.1"
    TARGET_KERNEL="10.4"
    TARGET_STDLIB="7.1"
    if [[ "$PROFILE" == "video-server" ]]; then
      if unsafe_artifact_policy_allowed; then
        ALLOW_FFMPEG_CLI_SMOKE=1
      else
        echo "warning: video-server ffmpeg CLI smoke policy disabled without SESAME_DVR_ALLOW_UNSAFE_ARTIFACT_POLICY=1" >&2
      fi
    fi
    ;;
  *)
    echo "Unknown target profile: $PROFILE" >&2
    usage >&2
    exit 2
    ;;
esac

case "$TARGET_ARCH" in
  amd64)
    TARGET_PLATFORM_ARCH="x86-64"
    ;;
  *)
    echo "Unsupported target arch: $TARGET_ARCH" >&2
    exit 2
    ;;
esac
NIF_TARGET="linux-$TARGET_ARCH"

if ! command -v python3 >/dev/null 2>&1; then
  echo "Missing required command: python3" >&2
  exit 1
fi

abs_existing_file() {
  local path="$1"
  if [[ ! -f "$path" ]]; then
    echo "Missing file: $path" >&2
    exit 1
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

LICENSE_PATH="$(abs_existing_file "$LICENSE_JSON")"
LICENSE_PUBLIC_KEY_PATH="$(abs_existing_file "$LICENSE_PUBLIC_KEY")"
if [[ -n "$FINGERPRINT_PATH" ]]; then
  FINGERPRINT_PATH="$(abs_existing_file "$FINGERPRINT_PATH")"
fi
case "$ARTIFACT_ROOT" in
  /*) ;;
  *) ARTIFACT_ROOT="$ROOT_DIR/$ARTIFACT_ROOT" ;;
esac
ARTIFACTS_ROOT="$ARTIFACT_ROOT"

if [[ -z "$CLIENT" ]]; then
  CLIENT="$(
    python3 - "$LICENSE_PATH" <<'PY'
import json
import sys
from pathlib import Path

doc = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
payload = doc.get("payload") if isinstance(doc, dict) else {}
for key in ("customerId", "serverName", "licenseId"):
    value = payload.get(key)
    if isinstance(value, str) and value.strip():
        print(value.strip())
        break
else:
    print("unknown")
PY
  )"
fi

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

sha256_stdin() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | awk '{print $1}'
  else
    shasum -a 256 | awk '{print $1}'
  fi
}

compute_nif_source_cache_key() {
  local paths=(
    native/sesame_dvr_native
    scripts/build-sesame-dvr-native.sh
  )

  if [[ -n "${NIF_DOCKERFILE:-}" && "$NIF_DOCKERFILE" == "$ROOT_DIR/"* ]]; then
    paths+=("${NIF_DOCKERFILE#"$ROOT_DIR/"}")
  fi

  git -C "$ROOT_DIR" ls-tree -r "$COMMIT_SHA" -- "${paths[@]}" |
    sha256_stdin |
    cut -c1-16
}

compute_nif_target_cache_key() {
  local paths=(
    native/sesame_dvr_native/Cargo.toml
    native/sesame_dvr_native/Cargo.lock
    native/sesame_dvr_native/build.rs
    scripts/build-sesame-dvr-native.sh
  )

  if [[ -n "${NIF_DOCKERFILE:-}" && "$NIF_DOCKERFILE" == "$ROOT_DIR/"* ]]; then
    paths+=("${NIF_DOCKERFILE#"$ROOT_DIR/"}")
  fi

  git -C "$ROOT_DIR" ls-tree -r "$COMMIT_SHA" -- "${paths[@]}" |
    sha256_stdin |
    cut -c1-16
}

resolve_license_public_key_policy() {
  local actual_sha="$1"
  local actual_source="$2"
  local policy_path="$LICENSE_PUBLIC_KEY_PATH"
  local expected_sha=""

  LICENSE_PUBLIC_KEY_POLICY_PATH=""
  LICENSE_PUBLIC_KEY_POLICY_SHA=""

  if [[ -f "$policy_path" ]]; then
    expected_sha="$(sha256_file "$policy_path")"
    LICENSE_PUBLIC_KEY_POLICY_PATH="$policy_path"
    LICENSE_PUBLIC_KEY_POLICY_SHA="$expected_sha"

    if [[ "$actual_sha" != "$expected_sha" ]]; then
      echo "License public key policy mismatch:" >&2
      echo "  compiled: $actual_source" >&2
      echo "  compiled sha256: $actual_sha" >&2
      echo "  policy: $policy_path" >&2
      echo "  policy sha256: $expected_sha" >&2
      exit 1
    fi
  elif [[ "$ALLOW_MISSING_LICENSE_PUBLIC_KEY_POLICY" != "1" ]]; then
    echo "Missing license public key policy file: $policy_path" >&2
    echo "Pass --allow-missing-license-public-key-policy only for dev/internal builds." >&2
    exit 1
  fi

  LICENSE_PUBLIC_KEY_ID="${LICENSE_PUBLIC_KEY_ID:-sha256:${actual_sha:0:16}}"
  LICENSE_PUBLIC_KEY_VERSION="${LICENSE_PUBLIC_KEY_VERSION:-production}"

  if [[ -n "$REQUIRE_LICENSE_PUBLIC_KEY_ID" && "$LICENSE_PUBLIC_KEY_ID" != "$REQUIRE_LICENSE_PUBLIC_KEY_ID" ]]; then
    echo "License public key id mismatch: expected $REQUIRE_LICENSE_PUBLIC_KEY_ID, got $LICENSE_PUBLIC_KEY_ID" >&2
    exit 1
  fi
  if [[ -n "$REQUIRE_LICENSE_PUBLIC_KEY_VERSION" && "$LICENSE_PUBLIC_KEY_VERSION" != "$REQUIRE_LICENSE_PUBLIC_KEY_VERSION" ]]; then
    echo "License public key version mismatch: expected $REQUIRE_LICENSE_PUBLIC_KEY_VERSION, got $LICENSE_PUBLIC_KEY_VERSION" >&2
    exit 1
  fi
}

latest_client_artifact() {
  find "$ARTIFACTS_ROOT" -mindepth 2 -maxdepth 2 -type f -name 'sesame-dvr-*.tar.gz' 2>/dev/null |
    sort |
    tail -n 1
}

COMMIT_SHA="$(git -C "$ROOT_DIR" rev-parse "$COMMIT^{commit}")"
COMMIT_SHORT="$(git -C "$ROOT_DIR" rev-parse --short=12 "$COMMIT_SHA")"
COMMIT_DATE="$(git -C "$ROOT_DIR" show -s --format=%cI "$COMMIT_SHA")"
COMMIT_EPOCH="$(git -C "$ROOT_DIR" show -s --format=%ct "$COMMIT_SHA")"
SOURCE_REPO="$(git -C "$ROOT_DIR" config --get remote.origin.url || true)"
SOURCE_REPO="$(printf '%s' "$SOURCE_REPO" | sed -E 's#(https?://)[^/@]+@#\1#')"
SOURCE_BRANCH="$(git -C "$ROOT_DIR" branch --show-current || true)"
NIF_SOURCE_CACHE_KEY="$(compute_nif_source_cache_key)"
if [[ -z "$NIF_TARGET_CACHE_KEY" ]]; then
  NIF_TARGET_CACHE_KEY="$(compute_nif_target_cache_key)"
fi
BUILT_AT="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
DIR_TS="$(date -u '+%Y-%m-%dT%H-%M-%SZ')"
BUILT_AT_COMPACT="$(printf '%s' "$BUILT_AT" | tr -d ':-' | sed 's/T//')"
if [[ -z "$BUILD_ID" ]]; then
  BUILD_ID="$COMMIT_SHORT-$BUILT_AT_COMPACT"
fi

if [[ ! "$CHANNEL" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "Invalid channel: $CHANNEL" >&2
  exit 2
fi
if [[ ! "$UPDATE_CHANNEL" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "Invalid update channel: $UPDATE_CHANNEL" >&2
  exit 2
fi
if [[ ! "$BUILD_ID" =~ ^[A-Za-z0-9._:-]+$ ]]; then
  echo "Invalid build id: $BUILD_ID" >&2
  exit 2
fi

ARTIFACT_DIR="$ARTIFACTS_ROOT/${DIR_TS}_${COMMIT_SHORT}_${ARTIFACT_KIND}"
ARTIFACT_NAME="${ARTIFACT_NAME_PREFIX}-${COMMIT_SHORT}.tar.gz"
ARTIFACT_PATH="$ARTIFACT_DIR/$ARTIFACT_NAME"

if [[ "$DRY_RUN" == "1" ]]; then
  if ! LICENSE_PUBLIC_KEY_SHA="$(
    git -C "$ROOT_DIR" show "$COMMIT_SHA:priv/license/sesame-dvr-license-public.pem" |
      python3 -c 'import hashlib, sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())'
  )"; then
    echo "Missing priv/license/sesame-dvr-license-public.pem in $COMMIT_SHA" >&2
    exit 1
  fi
  resolve_license_public_key_policy \
    "$LICENSE_PUBLIC_KEY_SHA" \
    "$COMMIT_SHA:priv/license/sesame-dvr-license-public.pem"

  DRY_RUN_NIF_ARTIFACT="$NIF_ARTIFACT"
  if [[ "$NIF_MODE" == "reuse" ]]; then
    if [[ -z "$DRY_RUN_NIF_ARTIFACT" ]]; then
      DRY_RUN_NIF_ARTIFACT="$(latest_client_artifact || true)"
    fi
    if [[ -z "$DRY_RUN_NIF_ARTIFACT" || ! -f "$DRY_RUN_NIF_ARTIFACT" ]]; then
      echo "Missing reusable target NIF artifact. Pass --nif-artifact <tar.gz> or --build-nif." >&2
      exit 1
    fi
  fi

  CLIENT="$CLIENT" \
  LICENSE_PATH="$LICENSE_PATH" \
  LICENSE_PUBLIC_KEY_PATH="$LICENSE_PUBLIC_KEY_PATH" \
  FINGERPRINT_PATH="$FINGERPRINT_PATH" \
  ARTIFACTS_ROOT="$ARTIFACTS_ROOT" \
  ARTIFACT_DIR="$ARTIFACT_DIR" \
  ARTIFACT_NAME="$ARTIFACT_NAME" \
  ARTIFACT_PATH="$ARTIFACT_PATH" \
  SOURCE_REPO="$SOURCE_REPO" \
  SOURCE_BRANCH="$SOURCE_BRANCH" \
  COMMIT_SHA="$COMMIT_SHA" \
  COMMIT_SHORT="$COMMIT_SHORT" \
  COMMIT_DATE="$COMMIT_DATE" \
  BUILD_ID="$BUILD_ID" \
  CHANNEL="$CHANNEL" \
  BUILT_AT="$BUILT_AT" \
  PROFILE="$PROFILE" \
  IMAGE="$IMAGE" \
  PLATFORM="$PLATFORM" \
  DOCKERFILE="$DOCKERFILE" \
  CACHE_PREFIX="$CACHE_PREFIX" \
  REBUILD_IMAGE="$REBUILD_IMAGE" \
  NIF_MODE="$NIF_MODE" \
  NIF_ARTIFACT="$DRY_RUN_NIF_ARTIFACT" \
  NIF_IMAGE="$NIF_IMAGE" \
  NIF_PLATFORM="$NIF_PLATFORM" \
  NIF_DOCKERFILE="$NIF_DOCKERFILE" \
  NIF_CACHE_PREFIX="$NIF_CACHE_PREFIX" \
  NIF_SOURCE_CACHE_KEY="$NIF_SOURCE_CACHE_KEY" \
  NIF_TARGET_CACHE_KEY="$NIF_TARGET_CACHE_KEY" \
  REBUILD_NIF_IMAGE="$REBUILD_NIF_IMAGE" \
  ALLOW_STALE_NIF_REUSE="$ALLOW_STALE_NIF_REUSE" \
  ALLOW_FFMPEG_CLI_SMOKE="$ALLOW_FFMPEG_CLI_SMOKE" \
  TARGET_DISTRIBUTION="$TARGET_DISTRIBUTION" \
  TARGET_ARCH="$TARGET_ARCH" \
  TARGET_OTP="$TARGET_OTP" \
  TARGET_ERTS="$TARGET_ERTS" \
  TARGET_INCLUDE_ERTS="$INCLUDE_ERTS" \
  NIF_TARGET="$NIF_TARGET" \
  LICENSE_PUBLIC_KEY_ID="$LICENSE_PUBLIC_KEY_ID" \
  LICENSE_PUBLIC_KEY_VERSION="$LICENSE_PUBLIC_KEY_VERSION" \
  LICENSE_PUBLIC_KEY_SHA="$LICENSE_PUBLIC_KEY_SHA" \
  LICENSE_PUBLIC_KEY_POLICY_PATH="$LICENSE_PUBLIC_KEY_POLICY_PATH" \
  LICENSE_PUBLIC_KEY_POLICY_SHA="$LICENSE_PUBLIC_KEY_POLICY_SHA" \
  python3 - <<'PY'
import json
import os

def flag(name):
    return os.environ.get(name) in {"1", "true", "yes"}

plan = {
    "schema": "sesame-dvr-protected-artifact-build-plan-v1",
    "mode": "dry-run",
    "client": os.environ["CLIENT"],
    "licensePath": os.environ["LICENSE_PATH"],
    "licensePublicKeyPath": os.environ["LICENSE_PUBLIC_KEY_PATH"],
    "fingerprintPath": os.environ["FINGERPRINT_PATH"],
    "artifactRoot": os.environ["ARTIFACTS_ROOT"],
    "source": {
        "repo": os.environ["SOURCE_REPO"],
        "branch": os.environ["SOURCE_BRANCH"],
        "commit": os.environ["COMMIT_SHA"],
        "commitShort": os.environ["COMMIT_SHORT"],
        "commitDate": os.environ["COMMIT_DATE"],
    },
    "artifact": {
        "directory": os.environ["ARTIFACT_DIR"],
        "name": os.environ["ARTIFACT_NAME"],
        "path": os.environ["ARTIFACT_PATH"],
        "buildId": os.environ["BUILD_ID"],
        "channel": os.environ["CHANNEL"],
        "protected": True,
        "builtAt": os.environ["BUILT_AT"],
    },
    "target": {
        "profile": os.environ["PROFILE"],
        "distribution": os.environ["TARGET_DISTRIBUTION"],
        "arch": os.environ["TARGET_ARCH"],
        "includeErts": flag("TARGET_INCLUDE_ERTS"),
        "otp": os.environ["TARGET_OTP"],
        "erts": os.environ["TARGET_ERTS"],
    },
    "builder": {
        "image": os.environ["IMAGE"],
        "platform": os.environ["PLATFORM"],
        "dockerfile": os.environ["DOCKERFILE"],
        "rebuildImage": flag("REBUILD_IMAGE"),
        "cachePrefix": os.environ["CACHE_PREFIX"],
    },
    "native": {
        "mode": os.environ["NIF_MODE"],
        "target": os.environ["NIF_TARGET"],
        "artifact": os.environ["NIF_ARTIFACT"],
        "image": os.environ["NIF_IMAGE"],
        "platform": os.environ["NIF_PLATFORM"],
        "dockerfile": os.environ["NIF_DOCKERFILE"],
        "rebuildImage": flag("REBUILD_NIF_IMAGE"),
        "cachePrefix": os.environ["NIF_CACHE_PREFIX"],
        "sourceCacheKey": os.environ["NIF_SOURCE_CACHE_KEY"],
        "targetCacheKey": os.environ["NIF_TARGET_CACHE_KEY"],
        "allowStaleReuse": flag("ALLOW_STALE_NIF_REUSE"),
    },
    "policy": {
        "allowFfmpegCliSmoke": flag("ALLOW_FFMPEG_CLI_SMOKE"),
        "licensePublicKey": {
            "id": os.environ["LICENSE_PUBLIC_KEY_ID"],
            "version": os.environ["LICENSE_PUBLIC_KEY_VERSION"],
            "sha256": os.environ["LICENSE_PUBLIC_KEY_SHA"],
            "policyPath": os.environ["LICENSE_PUBLIC_KEY_POLICY_PATH"],
            "policySha256": os.environ["LICENSE_PUBLIC_KEY_POLICY_SHA"],
        },
    },
    "actions": [
        "validate license input",
        "create clean git archive",
        "build or reuse target NIF",
        "build protected release in Docker",
        "check protected artifact",
        "write artifact contract and manifest",
    ],
}
print(json.dumps(plan, ensure_ascii=False, indent=2, sort_keys=True))
PY
  exit 0
fi

if [[ -e "$ARTIFACT_DIR" ]]; then
  echo "Artifact directory already exists: $ARTIFACT_DIR" >&2
  exit 1
fi

validate_reusable_nif_artifact() {
  local nif_artifact="$1"
  local previous_manifest
  local previous_artifact_json
  local previous_nif_commit
  previous_manifest="$(dirname "$nif_artifact")/manifest.json"
  previous_artifact_json="$(dirname "$nif_artifact")/artifact.json"
  previous_nif_commit=""

  if [[ -f "$previous_manifest" || -f "$previous_artifact_json" ]]; then
    previous_nif_commit="$(
      python3 - "$previous_manifest" "$previous_artifact_json" <<'PY'
import json
import sys
from pathlib import Path

manifest_path = Path(sys.argv[1])
contract_path = Path(sys.argv[2])

if contract_path.exists():
    try:
        contract = json.loads(contract_path.read_text())
        commit = (contract.get("source") or {}).get("commit")
        if commit:
            print(commit)
            sys.exit(0)
    except Exception:
        pass

if manifest_path.exists():
    try:
        manifest = json.loads(manifest_path.read_text())
        commit = manifest.get("sourceCommit")
        if commit:
            print(commit)
            sys.exit(0)
    except Exception:
        pass
PY
    )"
  fi

  if [[ -z "$previous_nif_commit" ]]; then
    if [[ "$ALLOW_STALE_NIF_REUSE" != "1" ]]; then
      echo "Cannot verify NIF reuse: missing source commit metadata next to $nif_artifact" >&2
      echo "Pass --allow-stale-nif-reuse only after confirming native code compatibility." >&2
      exit 1
    fi
  elif [[ "$previous_nif_commit" != "$COMMIT_SHA" && "$ALLOW_STALE_NIF_REUSE" != "1" ]]; then
    if ! git -C "$ROOT_DIR" cat-file -e "$previous_nif_commit^{commit}" 2>/dev/null; then
      echo "Cannot verify NIF reuse: source commit not present locally: $previous_nif_commit" >&2
      echo "Pass --allow-stale-nif-reuse only after confirming native code compatibility." >&2
      exit 1
    fi

    changed_native_paths="$(
      git -C "$ROOT_DIR" diff --name-only "$previous_nif_commit" "$COMMIT_SHA" -- \
        native priv/native lib/sesame_dvr/native mix.exs mix.lock |
        sed -n '1,50p'
    )"
    if [[ -n "$changed_native_paths" ]]; then
      echo "Refusing to reuse target NIF from $previous_nif_commit; native paths changed:" >&2
      printf '%s\n' "$changed_native_paths" >&2
      echo "Build a fresh target NIF artifact or pass --allow-stale-nif-reuse explicitly." >&2
      exit 1
    fi
  fi
}

ensure_beam_builder_image() {
  : "${IMAGE:?IMAGE is required}"
  : "${PLATFORM:?PLATFORM is required}"

  local actual_platform=""
  if docker image inspect "$IMAGE" >/dev/null 2>&1; then
    actual_platform="$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$IMAGE")"
  fi

  if [[ "$REBUILD_IMAGE" -eq 1 ]]; then
    if [[ -z "$DOCKERFILE" ]]; then
      echo "Cannot rebuild image without --dockerfile for profile $PROFILE" >&2
      exit 1
    fi
    docker build --platform "$PLATFORM" -t "$IMAGE" -f "$DOCKERFILE" "$ROOT_DIR"
  elif [[ "$actual_platform" != "$PLATFORM" ]]; then
    if [[ -n "$DOCKERFILE" ]]; then
      docker build --platform "$PLATFORM" -t "$IMAGE" -f "$DOCKERFILE" "$ROOT_DIR"
    else
      docker pull --platform "$PLATFORM" "$IMAGE"
    fi
  fi
}

resolve_auto_beam_versions() {
  if [[ "$TARGET_OTP" != "auto" && "$TARGET_ERTS" != "auto" && "$TARGET_KERNEL" != "auto" && "$TARGET_STDLIB" != "auto" ]]; then
    return 0
  fi

  local metadata
  metadata="$(
    docker run --rm --platform "$PLATFORM" "$IMAGE" erl -noshell -eval '
      {ok, KernelVsn} = application:get_key(kernel, vsn),
      {ok, StdlibVsn} = application:get_key(stdlib, vsn),
      io:format("otp=~s~nerts=~s~nkernel=~s~nstdlib=~s~n", [
        erlang:system_info(otp_release),
        erlang:system_info(version),
        KernelVsn,
        StdlibVsn
      ]),
      halt().
    '
  )"

  local key value
  while IFS='=' read -r key value; do
    case "$key" in
      otp)
        [[ "$TARGET_OTP" == "auto" ]] && TARGET_OTP="$value"
        ;;
      erts)
        [[ "$TARGET_ERTS" == "auto" ]] && TARGET_ERTS="$value"
        ;;
      kernel)
        [[ "$TARGET_KERNEL" == "auto" ]] && TARGET_KERNEL="$value"
        ;;
      stdlib)
        [[ "$TARGET_STDLIB" == "auto" ]] && TARGET_STDLIB="$value"
        ;;
    esac
  done <<< "$metadata"
}

TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/sesame-dvr-artifact.XXXXXX")"
BUILD_COMPLETE=0
cleanup() {
  rm -rf "$TMP_ROOT"

  if [[ "$BUILD_COMPLETE" != "1" ]]; then
    rm -rf "$ARTIFACT_DIR"
  fi
}
trap cleanup EXIT

SRC_DIR="$TMP_ROOT/source"
NIF_TMP="$TMP_ROOT/nif"
mkdir -p "$SRC_DIR" "$NIF_TMP" "$ARTIFACT_DIR"

git -C "$ROOT_DIR" archive --format=tar "$COMMIT_SHA" | tar -xf - -C "$SRC_DIR"

LICENSE_PUBLIC_KEY_SHA="$(sha256_file "$SRC_DIR/priv/license/sesame-dvr-license-public.pem")"
resolve_license_public_key_policy \
  "$LICENSE_PUBLIC_KEY_SHA" \
  "$SRC_DIR/priv/license/sesame-dvr-license-public.pem"
NIF_ABI="${NIF_ABI:-sesame_dvr_native:v1}"
ANCHOR_REQUIRED="${ANCHOR_REQUIRED:-false}"
ANCHOR_REQUIRED_ID="${ANCHOR_REQUIRED_ID:-}"
ANCHOR_REQUIRED_ABI="${ANCHOR_REQUIRED_ABI:-}"
ANCHOR_MIN_VERSION="${ANCHOR_MIN_VERSION:-}"
ANCHOR_MAX_VERSION="${ANCHOR_MAX_VERSION:-}"
if [[ "$ANCHOR_REQUIRED" == "true" && -z "$ANCHOR_REQUIRED_ID" ]]; then
  ANCHOR_REQUIRED_ID="$BUILD_ID"
fi

NIF_BUILT_ON=""
REUSED_NIF_ARTIFACT=""

case "$NIF_MODE" in
  reuse)
    if [[ -z "$NIF_ARTIFACT" ]]; then
      NIF_ARTIFACT="$(latest_client_artifact || true)"
    fi
    if [[ -z "$NIF_ARTIFACT" || ! -f "$NIF_ARTIFACT" ]]; then
      echo "Missing reusable target NIF artifact. Pass --nif-artifact <tar.gz> or --build-nif." >&2
      exit 1
    fi
    NIF_ARTIFACT="$(cd "$(dirname "$NIF_ARTIFACT")" && pwd)/$(basename "$NIF_ARTIFACT")"
    validate_reusable_nif_artifact "$NIF_ARTIFACT"

    nif_members=()
    while IFS= read -r member; do
      nif_members+=("$member")
    done < <(tar -tzf "$NIF_ARTIFACT" | grep -E '/priv/native/[^/]+\.so$' || true)

    if [[ "${#nif_members[@]}" -eq 0 ]]; then
      echo "No native .so files found in $NIF_ARTIFACT" >&2
      exit 1
    fi

    for member in "${nif_members[@]}"; do
      tar -xzf "$NIF_ARTIFACT" -C "$NIF_TMP" "$member"
    done

    mkdir -p "$SRC_DIR/priv/native"
    find "$NIF_TMP" -type f -name '*.so' -exec cp -f {} "$SRC_DIR/priv/native/" \;
    REUSED_NIF_ARTIFACT="$NIF_ARTIFACT"
    NIF_BUILT_ON="reused-from-$(basename "$NIF_ARTIFACT")"
    ;;
  build)
    : "${NIF_IMAGE:?NIF_IMAGE is required for --build-nif}"
    : "${NIF_PLATFORM:=linux/$TARGET_ARCH}"
    : "${NIF_DOCKERFILE:?NIF_DOCKERFILE is required for --build-nif}"
    : "${NIF_CACHE_PREFIX:=sesame-dvr-native}"

    NIF_IMAGE_PLATFORM=""
    if docker image inspect "$NIF_IMAGE" >/dev/null 2>&1; then
      NIF_IMAGE_PLATFORM="$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$NIF_IMAGE")"
    fi

    if [[ "$REBUILD_NIF_IMAGE" -eq 1 || "$NIF_IMAGE_PLATFORM" != "$NIF_PLATFORM" ]]; then
      docker build --platform "$NIF_PLATFORM" -t "$NIF_IMAGE" -f "$NIF_DOCKERFILE" "$ROOT_DIR"
    fi

    docker run --rm \
      --platform "$NIF_PLATFORM" \
      -e CARGO_HOME=/work/cargo-home \
      -e CARGO_TARGET_DIR="/work/cargo-target/$NIF_TARGET_CACHE_KEY" \
      -e TMP_DIR=/work/tmp \
      -e TMPDIR=/work/tmp \
      -v "$SRC_DIR:/work/src" \
      -v "${NIF_CACHE_PREFIX}-cargo-home:/work/cargo-home" \
      -v "${NIF_CACHE_PREFIX}-cargo-target:/work/cargo-target" \
      "$NIF_IMAGE" \
      bash -lc '
        set -euo pipefail
        export PATH=/usr/local/cargo/bin:$PATH
        mkdir -p /work/tmp /work/cargo-home "$CARGO_TARGET_DIR"
        echo "native source cache key: '"$NIF_SOURCE_CACHE_KEY"'"
        echo "native target cache key: '"$NIF_TARGET_CACHE_KEY"'"
        echo "cargo target dir: $CARGO_TARGET_DIR"
        cd /work/src
        scripts/build-sesame-dvr-native.sh
        ldd priv/native/sesame_dvr_native.so |
          grep -E "libav(format|codec|util|filter|device|swscale)"
      '
    NIF_BUILT_ON="$NIF_IMAGE ($NIF_PLATFORM)"
    ;;
  *)
    echo "Invalid NIF mode: $NIF_MODE" >&2
    exit 2
    ;;
esac

if ! file "$SRC_DIR/priv/native/sesame_dvr_native.so" | grep -Eq "ELF 64-bit.*($TARGET_PLATFORM_ARCH)"; then
  echo "sesame_dvr_native.so is not a linux $TARGET_ARCH NIF" >&2
  file "$SRC_DIR/priv/native/sesame_dvr_native.so" >&2 || true
  exit 1
fi

NIF_SHA="$(sha256_file "$SRC_DIR/priv/native/sesame_dvr_native.so")"

ensure_beam_builder_image
resolve_auto_beam_versions

SESAME_DVR_VERSION_COMMIT_SHA="$COMMIT_SHA" \
SESAME_DVR_VERSION_COMMIT="$COMMIT_SHORT" \
SESAME_DVR_VERSION_COMMIT_DATE="$COMMIT_DATE" \
SESAME_DVR_VERSION_BRANCH="$SOURCE_BRANCH" \
SESAME_DVR_VERSION_GENERATED_AT="$BUILT_AT" \
SESAME_DVR_VERSION_BUILD_ID="$BUILD_ID" \
SESAME_DVR_VERSION_CHANNEL="$CHANNEL" \
SESAME_DVR_VERSION_UPDATE_CHANNEL="$UPDATE_CHANNEL" \
SESAME_DVR_VERSION_PROTECTED=true \
SESAME_DVR_VERSION_TARGET_OS=linux \
SESAME_DVR_VERSION_TARGET_ARCH="$TARGET_ARCH" \
SESAME_DVR_VERSION_TARGET_DISTRIBUTION="$TARGET_DISTRIBUTION" \
SESAME_DVR_VERSION_TARGET_OTP="$TARGET_OTP" \
SESAME_DVR_VERSION_TARGET_ERTS="$TARGET_ERTS" \
SESAME_DVR_VERSION_TARGET_INCLUDE_ERTS="$INCLUDE_ERTS" \
SESAME_DVR_VERSION_NIF_NAME=sesame_dvr_native.so \
SESAME_DVR_VERSION_NIF_SHA256="$NIF_SHA" \
SESAME_DVR_VERSION_NIF_TARGET="$NIF_TARGET" \
SESAME_DVR_VERSION_NIF_ABI="$NIF_ABI" \
SESAME_DVR_VERSION_ANCHOR_REQUIRED="$ANCHOR_REQUIRED" \
SESAME_DVR_VERSION_ANCHOR_REQUIRED_ID="$ANCHOR_REQUIRED_ID" \
SESAME_DVR_VERSION_ANCHOR_REQUIRED_ABI="$ANCHOR_REQUIRED_ABI" \
SESAME_DVR_VERSION_ANCHOR_MIN_VERSION="$ANCHOR_MIN_VERSION" \
SESAME_DVR_VERSION_ANCHOR_MAX_VERSION="$ANCHOR_MAX_VERSION" \
SESAME_DVR_VERSION_LICENSE_PUBLIC_KEY_ID="$LICENSE_PUBLIC_KEY_ID" \
SESAME_DVR_VERSION_LICENSE_PUBLIC_KEY_VERSION="$LICENSE_PUBLIC_KEY_VERSION" \
SESAME_DVR_VERSION_LICENSE_PUBLIC_KEY_SHA256="$LICENSE_PUBLIC_KEY_SHA" \
  "$SRC_DIR/scripts/write-version-info.sh" "$SRC_DIR/priv/server-version.json"

docker run --rm \
  --platform "$PLATFORM" \
  -e MIX_ENV=prod \
  -e SESAME_DVR_RELEASE_INCLUDE_ERTS="$INCLUDE_ERTS" \
  -e SOURCE_DATE_EPOCH="$COMMIT_EPOCH" \
  -e ARTIFACT_NAME="$ARTIFACT_NAME" \
  -e TARGET_ERTS="$TARGET_ERTS" \
  -e TARGET_PLATFORM_ARCH="$TARGET_PLATFORM_ARCH" \
  -v "$SRC_DIR:/work/src" \
  -v "$ARTIFACT_DIR:/work/artifacts" \
  -v "${CACHE_PREFIX}-mix:/root/.mix" \
  -v "${CACHE_PREFIX}-hex:/root/.hex" \
  -v "${CACHE_PREFIX}-deps:/work/src/deps" \
  -v "${CACHE_PREFIX}-build:/work/src/_build" \
  "$IMAGE" \
  bash -lc '
    set -euo pipefail
    export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
    export ERL_AFLAGS="${ERL_AFLAGS:-+S 1:1 +sbwt none +sbwtdcpu none +sbwtdio none}"
    if ! command -v file >/dev/null 2>&1 || ! command -v strings >/dev/null 2>&1 || [[ ! -f /etc/ssl/certs/ca-certificates.crt ]]; then
      apt-get update >/dev/null
      apt-get install -y --no-install-recommends ca-certificates file binutils git make gcc libc6-dev >/dev/null
    fi
    cd /work/src
    if ! find /root/.mix/archives -maxdepth 1 -name "hex-*.ez" -print -quit 2>/dev/null | grep -q .; then
      mix local.hex --force
    fi
    if ! find /root/.mix/elixir -path "*/rebar3" -type f -print -quit 2>/dev/null | grep -q .; then
      mix local.rebar --force
    fi
    mix deps.get --only prod
    if ! mix compile; then
      echo "mix compile failed; cleaning BEAM build cache and retrying" >&2
      find _build -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
      find deps -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
      mix deps.get --only prod
      mix deps.compile
      mix compile
    fi
    rm -rf /work/release
    mix release sesame_dvr --overwrite --path /work/release/sesame_dvr
    if [[ "${SESAME_DVR_RELEASE_INCLUDE_ERTS}" == "true" ]]; then
      test -d /work/release/sesame_dvr/erts-*
    else
      test ! -d /work/release/sesame_dvr/erts-*
    fi
    file /work/release/sesame_dvr/lib/sesame_dvr-*/priv/native/sesame_dvr_native.so |
      grep -Eq "ELF 64-bit.*(${TARGET_PLATFORM_ARCH})"
    cat /work/release/sesame_dvr/releases/start_erl.data | tee /work/artifacts/start_erl.data
    grep -q "^${TARGET_ERTS} " /work/artifacts/start_erl.data
    erl -noshell -eval '\''
      Files = filelib:wildcard("/work/release/sesame_dvr/lib/sesame_dvr-*/ebin/*.beam"),
      case Files of
        [] ->
          io:format(standard_error, "beam strip failed: no sesame_dvr app BEAM files found~n", []),
          halt(1);
        _ ->
          ok
      end,
      case beam_lib:strip_files(Files) of
        {ok, Stripped} ->
          io:format("stripped_app_beams=~p~n", [length(Stripped)]),
          halt(0);
        Error ->
          io:format(standard_error, "beam strip failed: ~p~n", [Error]),
          halt(1)
      end.
    '\''
    strings /work/release/sesame_dvr/releases/0.1.0/start.boot |
      grep -E '\''\$ROOT/lib/(kernel|stdlib)-'\'' |
      head -n 8 > /work/artifacts/boot-paths.txt || true
    tar --sort=name --owner=0 --group=0 --numeric-owner --mtime="@${SOURCE_DATE_EPOCH}" \
      -czf "/work/artifacts/${ARTIFACT_NAME}" -C /work/release sesame_dvr
  '

python3 "$ROOT_DIR/scripts/check-protected-artifact.py" "$ARTIFACT_PATH" --protected-app sesame_dvr

ARTIFACT_SHA="$(sha256_file "$ARTIFACT_PATH")"
ARTIFACT_BYTES="$(wc -c < "$ARTIFACT_PATH" | tr -d ' ')"

printf '%s  %s\n' "$ARTIFACT_SHA" "$ARTIFACT_NAME" > "$ARTIFACT_DIR/sha256.txt"
cp "$LICENSE_PATH" "$ARTIFACT_DIR/license.json"
if [[ -f "$FINGERPRINT_PATH" ]]; then
  cp "$FINGERPRINT_PATH" "$ARTIFACT_DIR/fingerprint.txt"
fi

ARTIFACT_DIR="$ARTIFACT_DIR" \
ARTIFACT_NAME="$ARTIFACT_NAME" \
ARTIFACT_SHA="$ARTIFACT_SHA" \
ARTIFACT_BYTES="$ARTIFACT_BYTES" \
SOURCE_REPO="$SOURCE_REPO" \
SOURCE_BRANCH="$SOURCE_BRANCH" \
COMMIT_SHA="$COMMIT_SHA" \
COMMIT_SHORT="$COMMIT_SHORT" \
COMMIT_DATE="$COMMIT_DATE" \
BUILD_ID="$BUILD_ID" \
CHANNEL="$CHANNEL" \
BUILT_AT="$BUILT_AT" \
CLIENT="$CLIENT" \
LICENSE_PATH="$LICENSE_PATH" \
NIF_SHA="$NIF_SHA" \
NIF_ABI="$NIF_ABI" \
ANCHOR_REQUIRED="$ANCHOR_REQUIRED" \
ANCHOR_REQUIRED_ID="$ANCHOR_REQUIRED_ID" \
ANCHOR_REQUIRED_ABI="$ANCHOR_REQUIRED_ABI" \
ANCHOR_MIN_VERSION="$ANCHOR_MIN_VERSION" \
ANCHOR_MAX_VERSION="$ANCHOR_MAX_VERSION" \
LICENSE_PUBLIC_KEY_ID="$LICENSE_PUBLIC_KEY_ID" \
LICENSE_PUBLIC_KEY_VERSION="$LICENSE_PUBLIC_KEY_VERSION" \
LICENSE_PUBLIC_KEY_SHA="$LICENSE_PUBLIC_KEY_SHA" \
PROFILE="$PROFILE" \
IMAGE="$IMAGE" \
PLATFORM="$PLATFORM" \
CACHE_PREFIX="$CACHE_PREFIX" \
NIF_MODE="$NIF_MODE" \
NIF_IMAGE="$NIF_IMAGE" \
NIF_PLATFORM="$NIF_PLATFORM" \
NIF_CACHE_PREFIX="$NIF_CACHE_PREFIX" \
NIF_SOURCE_CACHE_KEY="$NIF_SOURCE_CACHE_KEY" \
NIF_TARGET_CACHE_KEY="$NIF_TARGET_CACHE_KEY" \
NIF_BUILT_ON="$NIF_BUILT_ON" \
REUSED_NIF_ARTIFACT="$REUSED_NIF_ARTIFACT" \
ALLOW_FFMPEG_CLI_SMOKE="$ALLOW_FFMPEG_CLI_SMOKE" \
UPDATE_CHANNEL="$UPDATE_CHANNEL" \
TARGET_DISTRIBUTION="$TARGET_DISTRIBUTION" \
TARGET_ARCH="$TARGET_ARCH" \
TARGET_OTP="$TARGET_OTP" \
TARGET_ERTS="$TARGET_ERTS" \
TARGET_KERNEL="$TARGET_KERNEL" \
TARGET_STDLIB="$TARGET_STDLIB" \
TARGET_INCLUDE_ERTS="$INCLUDE_ERTS" \
NIF_TARGET="$NIF_TARGET" \
python3 - <<'PY'
import json
import os
from pathlib import Path

artifact_dir = Path(os.environ["ARTIFACT_DIR"])
license_doc = json.loads(Path(os.environ["LICENSE_PATH"]).read_text())
license_payload = license_doc.get("payload", {})
allow_ffmpeg_cli_smoke = os.environ["ALLOW_FFMPEG_CLI_SMOKE"] == "1"

target = {
    "os": "linux",
    "arch": os.environ["TARGET_ARCH"],
    "distribution": os.environ["TARGET_DISTRIBUTION"],
    "otp": os.environ["TARGET_OTP"],
    "erts": os.environ["TARGET_ERTS"],
    "kernel": os.environ["TARGET_KERNEL"],
    "stdlib": os.environ["TARGET_STDLIB"],
    "includeErts": os.environ["TARGET_INCLUDE_ERTS"] == "true",
}

builder = {
    "profile": os.environ["PROFILE"],
    "image": os.environ["IMAGE"],
    "platform": os.environ["PLATFORM"],
    "source": "clean git archive",
    "cacheVolumes": [
        f"{os.environ['CACHE_PREFIX']}-mix",
        f"{os.environ['CACHE_PREFIX']}-hex",
        f"{os.environ['CACHE_PREFIX']}-deps",
        f"{os.environ['CACHE_PREFIX']}-build",
    ],
}

if os.environ["NIF_MODE"] == "build":
    builder["native"] = {
        "mode": "build",
        "image": os.environ["NIF_IMAGE"],
        "platform": os.environ["NIF_PLATFORM"],
        "sourceCacheKey": os.environ["NIF_SOURCE_CACHE_KEY"],
        "targetCacheKey": os.environ["NIF_TARGET_CACHE_KEY"],
        "cacheVolumes": [
            f"{os.environ['NIF_CACHE_PREFIX']}-cargo-home",
            f"{os.environ['NIF_CACHE_PREFIX']}-cargo-target",
        ],
    }
else:
    builder["native"] = {
        "mode": "reuse",
        "artifact": os.environ["REUSED_NIF_ARTIFACT"],
    }

install = {
    "smoke": {
        "allowFfmpegCli": allow_ffmpeg_cli_smoke,
    }
}

anchor = {
    "required": os.environ["ANCHOR_REQUIRED"] == "true",
    "requiredId": os.environ["ANCHOR_REQUIRED_ID"] or None,
    "requiredAbi": os.environ["ANCHOR_REQUIRED_ABI"] or None,
    "minVersion": os.environ["ANCHOR_MIN_VERSION"] or None,
    "maxVersion": os.environ["ANCHOR_MAX_VERSION"] or None,
}
anchor = {key: value for key, value in anchor.items() if value is not None}

manifest = {
    "artifact": os.environ["ARTIFACT_NAME"],
    "artifactJson": "artifact.json",
    "buildId": os.environ["BUILD_ID"],
    "channel": os.environ["CHANNEL"],
    "updateChannel": os.environ["UPDATE_CHANNEL"],
    "artifactSha256": os.environ["ARTIFACT_SHA"],
    "artifactBytes": int(os.environ["ARTIFACT_BYTES"]),
    "sourceRepo": os.environ["SOURCE_REPO"],
    "sourceBranch": os.environ["SOURCE_BRANCH"],
    "sourceCommit": os.environ["COMMIT_SHA"],
    "sourceCommitDate": os.environ["COMMIT_DATE"],
    "dirty": False,
    "target": {
        **target,
        "beamBuiltOn": f"{os.environ['IMAGE']} ({os.environ['PLATFORM']})",
        "nifBuiltOn": os.environ["NIF_BUILT_ON"],
    },
    "protected": True,
    "licensePublicKey": {
        "id": os.environ["LICENSE_PUBLIC_KEY_ID"],
        "version": os.environ["LICENSE_PUBLIC_KEY_VERSION"],
        "sha256": os.environ["LICENSE_PUBLIC_KEY_SHA"],
    },
    "license": license_payload,
    "install": install,
    "builtAt": os.environ["BUILT_AT"],
    "builder": builder,
    "sesameDvrNativeSha256": os.environ["NIF_SHA"],
    "ffmpegIngestNifSha256": os.environ["NIF_SHA"],
    "nifAbi": os.environ["NIF_ABI"],
    "anchor": anchor,
}
if os.environ["REUSED_NIF_ARTIFACT"]:
    manifest["reusedNifArtifact"] = os.environ["REUSED_NIF_ARTIFACT"]

artifact_contract = {
    "schema": "sesame-dvr-artifact-v1",
    "contractVersion": 1,
    "product": "Sesame DVR",
    "release": "sesame_dvr",
    "mode": "protected",
    "buildId": os.environ["BUILD_ID"],
    "channel": os.environ["CHANNEL"],
    "updateChannel": os.environ["UPDATE_CHANNEL"],
    "protected": True,
    "builtAt": os.environ["BUILT_AT"],
    "files": {
        "artifact": {
            "path": os.environ["ARTIFACT_NAME"],
            "format": "tar.gz",
            "root": "sesame_dvr",
            "sha256": os.environ["ARTIFACT_SHA"],
            "bytes": int(os.environ["ARTIFACT_BYTES"]),
            "required": True,
        },
        "license": {
            "path": "license.json",
            "required": True,
        },
        "manifest": {
            "path": "manifest.json",
            "required": False,
        },
        "sha256": {
            "path": "sha256.txt",
            "required": True,
        },
        "fingerprint": {
            "path": "fingerprint.txt",
            "required": False,
        },
    },
    "source": {
        "repo": os.environ["SOURCE_REPO"],
        "branch": os.environ["SOURCE_BRANCH"],
        "commit": os.environ["COMMIT_SHA"],
        "commitShort": os.environ["COMMIT_SHORT"],
        "commitDate": os.environ["COMMIT_DATE"],
        "dirty": False,
    },
    "target": target,
    "runtime": {
        "requiredNifs": [
            {
                "name": "sesame_dvr_native.so",
                "sha256": os.environ["NIF_SHA"],
                "target": os.environ["NIF_TARGET"],
                "abi": os.environ["NIF_ABI"],
            }
        ],
        "anchor": anchor,
    },
    "license": {
        "publicKey": {
            "id": os.environ["LICENSE_PUBLIC_KEY_ID"],
            "version": os.environ["LICENSE_PUBLIC_KEY_VERSION"],
            "sha256": os.environ["LICENSE_PUBLIC_KEY_SHA"],
        },
        "licenseId": license_payload.get("licenseId"),
        "customerId": license_payload.get("customerId"),
        "serverName": license_payload.get("serverName"),
        "fingerprints": license_payload.get("fingerprints", []),
        "schema": license_payload.get("schema"),
        "notBefore": license_payload.get("notBefore"),
        "expiresAt": license_payload.get("expiresAt"),
        "keyId": license_payload.get("keyId"),
        "features": license_payload.get("features"),
        "limits": license_payload.get("limits"),
        "artifact": license_payload.get("artifact"),
    },
    "install": {
        "contractVersion": 1,
        "defaultInstallDir": "/opt/sesame-dvr",
        "defaultStateDir": "/var/lib/sesame-dvr",
        "defaultConfigPath": "/var/lib/sesame-dvr/config.json",
        "defaultTmpDir": "/var/dvr/tmp",
        "defaultServices": ["sesame-dvr"],
        "optionalServices": ["sesame-dvr-onvif"],
        "smoke": {
            "allowFfmpegCli": allow_ffmpeg_cli_smoke,
        },
        "checks": [
            "sha256",
            "source-leak",
            "macos-metadata",
            "license",
            "nif-version",
            "version-commit",
        ],
    },
    "builder": builder,
}

(artifact_dir / "artifact.json").write_text(
    json.dumps(artifact_contract, ensure_ascii=False, indent=2) + "\n"
)
(artifact_dir / "manifest.json").write_text(
    json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
)

nif_line = (
    f"NIF: built with {os.environ['NIF_BUILT_ON']}"
    if os.environ["NIF_MODE"] == "build"
    else f"NIF: reused from {os.environ['REUSED_NIF_ARTIFACT']}"
)
readme = f"""# Sesame DVR artifact for {os.environ['CLIENT']}

Source: {os.environ['COMMIT_SHA']} {os.environ['COMMIT_SHORT']}
Build ID: {os.environ['BUILD_ID']}
Channel: {os.environ['CHANNEL']}
Artifact SHA256: {os.environ['ARTIFACT_SHA']}
Protected: true
Target: {os.environ['TARGET_DISTRIBUTION']}, include ERTS: {os.environ['TARGET_INCLUDE_ERTS']}, OTP {os.environ['TARGET_OTP']}, {os.environ['NIF_TARGET']} NIF
Contract: artifact.json schema sesame-dvr-artifact-v1
Builder: {os.environ['IMAGE']} ({os.environ['PLATFORM']})
{nif_line}
Smoke allow ffmpeg CLI: {str(allow_ffmpeg_cli_smoke).lower()}
"""
(artifact_dir / "README.md").write_text(readme)
PY

BUILD_COMPLETE=1
echo "Built protected artifact:"
echo "  $ARTIFACT_PATH"
echo "  sha256=$ARTIFACT_SHA"
