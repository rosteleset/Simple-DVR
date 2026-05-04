#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_IMAGE="sesame-dvr-builder:ubuntu24-otp25-elixir1184"
DEFAULT_PLATFORM="linux/arm64"
ARTIFACT_KIND="protected_noerts_ubuntu2404_otp25328_linux_amd64_nif"

CLIENT="${CLIENT:-}"
LICENSE_REPO="${LICENSE_REPO:-"$ROOT_DIR/../SimpleDVR-License-Keys"}"
COMMIT="${COMMIT:-HEAD}"
IMAGE="${IMAGE:-$DEFAULT_IMAGE}"
PLATFORM="${PLATFORM:-$DEFAULT_PLATFORM}"
REBUILD_IMAGE=0
NIF_ARTIFACT="${NIF_ARTIFACT:-}"

usage() {
  cat <<USAGE
Usage:
  $0 --client <server-name> [options]

Options:
  --client <name>          Client directory under license repo, e.g. onvif.mlzone.ru.
  --license-repo <path>    Path to SesameDVR-License-Keys.
  --commit <rev>           Git commit/revision to package. Default: HEAD.
  --image <name:tag>       Builder image. Default: $DEFAULT_IMAGE.
  --platform <platform>    Docker platform for BEAM build. Default: $DEFAULT_PLATFORM.
  --rebuild-image          Rebuild the builder image before packaging.
  --nif-artifact <tar.gz>  Release artifact to reuse linux-amd64 NIF from.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --client)
      CLIENT="${2:?}"
      shift 2
      ;;
    --license-repo)
      LICENSE_REPO="${2:?}"
      shift 2
      ;;
    --commit)
      COMMIT="${2:?}"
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
    --rebuild-image)
      REBUILD_IMAGE=1
      shift
      ;;
    --nif-artifact)
      NIF_ARTIFACT="${2:?}"
      shift 2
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

if [[ -z "$CLIENT" ]]; then
  echo "--client is required" >&2
  usage >&2
  exit 2
fi

LICENSE_REPO="$(cd "$LICENSE_REPO" && pwd)"
CLIENT_DIR="$LICENSE_REPO/clients/$CLIENT"
LICENSE_PATH="$CLIENT_DIR/license.json"
FINGERPRINT_PATH="$CLIENT_DIR/fingerprint.txt"
ARTIFACTS_ROOT="$CLIENT_DIR/artifacts"

if [[ ! -f "$LICENSE_PATH" ]]; then
  echo "Missing license: $LICENSE_PATH" >&2
  exit 1
fi

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

latest_client_artifact() {
  find "$ARTIFACTS_ROOT" -mindepth 2 -maxdepth 2 -type f -name 'sesame-dvr-*.tar.gz' 2>/dev/null |
    sort |
    tail -n 1
}

if [[ -z "$NIF_ARTIFACT" ]]; then
  NIF_ARTIFACT="$(latest_client_artifact || true)"
fi

if [[ -z "$NIF_ARTIFACT" || ! -f "$NIF_ARTIFACT" ]]; then
  echo "Missing reusable linux-amd64 NIF artifact. Pass --nif-artifact <tar.gz>." >&2
  exit 1
fi

COMMIT_SHA="$(git -C "$ROOT_DIR" rev-parse "$COMMIT^{commit}")"
COMMIT_SHORT="$(git -C "$ROOT_DIR" rev-parse --short=12 "$COMMIT_SHA")"
COMMIT_DATE="$(git -C "$ROOT_DIR" show -s --format=%cI "$COMMIT_SHA")"
COMMIT_EPOCH="$(git -C "$ROOT_DIR" show -s --format=%ct "$COMMIT_SHA")"
SOURCE_REPO="$(git -C "$ROOT_DIR" config --get remote.origin.url || true)"
SOURCE_REPO="$(printf '%s' "$SOURCE_REPO" | sed -E 's#(https?://)[^/@]+@#\1#')"
SOURCE_BRANCH="$(git -C "$ROOT_DIR" branch --show-current || true)"
BUILT_AT="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
DIR_TS="$(date -u '+%Y-%m-%dT%H-%M-%SZ')"

ARTIFACT_DIR="$ARTIFACTS_ROOT/${DIR_TS}_${COMMIT_SHORT}_${ARTIFACT_KIND}"
ARTIFACT_NAME="sesame-dvr-noerts-ubuntu2404-otp25328-linux-amd64-nif-protected-${COMMIT_SHORT}.tar.gz"
ARTIFACT_PATH="$ARTIFACT_DIR/$ARTIFACT_NAME"
DOCKERFILE="$ROOT_DIR/docker/builder/ubuntu24-otp25-elixir1184/Dockerfile"

if [[ -e "$ARTIFACT_DIR" ]]; then
  echo "Artifact directory already exists: $ARTIFACT_DIR" >&2
  exit 1
fi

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

if [[ -f "$LICENSE_REPO/public/production/sesame-dvr-license-public.pem" ]]; then
  cmp -s \
    "$SRC_DIR/priv/license/sesame-dvr-license-public.pem" \
    "$LICENSE_REPO/public/production/sesame-dvr-license-public.pem"
fi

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

if ! file "$SRC_DIR/priv/native/sesame_dvr_native.so" | grep -q 'ELF 64-bit.*x86-64'; then
  echo "sesame_dvr_native.so is not a linux x86-64 NIF" >&2
  file "$SRC_DIR/priv/native/sesame_dvr_native.so" >&2 || true
  exit 1
fi

SESAME_DVR_VERSION_COMMIT_SHA="$COMMIT_SHA" \
SESAME_DVR_VERSION_COMMIT="$COMMIT_SHORT" \
SESAME_DVR_VERSION_COMMIT_DATE="$COMMIT_DATE" \
SESAME_DVR_VERSION_BRANCH="$SOURCE_BRANCH" \
SESAME_DVR_VERSION_GENERATED_AT="$BUILT_AT" \
  "$SRC_DIR/scripts/write-version-info.sh" "$SRC_DIR/priv/server-version.json"

if [[ "$REBUILD_IMAGE" -eq 1 ]] || ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  docker build --platform "$PLATFORM" -t "$IMAGE" -f "$DOCKERFILE" "$ROOT_DIR"
fi

docker run --rm \
  --platform "$PLATFORM" \
  -e MIX_ENV=prod \
  -e SESAME_DVR_RELEASE_INCLUDE_ERTS=false \
  -e SOURCE_DATE_EPOCH="$COMMIT_EPOCH" \
  -e ARTIFACT_NAME="$ARTIFACT_NAME" \
  -v "$SRC_DIR:/work/src" \
  -v "$ARTIFACT_DIR:/work/artifacts" \
  -v sesame-dvr-builder-mix:/root/.mix \
  -v sesame-dvr-builder-hex:/root/.hex \
  -v sesame-dvr-builder-deps:/work/src/deps \
  -v sesame-dvr-builder-build:/work/src/_build \
  "$IMAGE" \
  bash -lc '
    set -euo pipefail
    cd /work/src
    mix local.hex --force
    mix local.rebar --force
    mix deps.get --only prod
    mix compile --force
    rm -rf /work/release
    mix release sesame_dvr --overwrite --path /work/release/sesame_dvr
    test ! -d /work/release/sesame_dvr/erts-*
    file /work/release/sesame_dvr/lib/sesame_dvr-*/priv/native/sesame_dvr_native.so |
      grep -q "ELF 64-bit.*x86-64"
    cat /work/release/sesame_dvr/releases/start_erl.data > /work/artifacts/start_erl.data
    strings /work/release/sesame_dvr/releases/0.1.0/start.boot |
      awk "/\\\$ROOT\\/lib\\/(kernel|stdlib)-/ { print; if (++n >= 8) exit }" \
      > /work/artifacts/boot-paths.txt
    tar --sort=name --owner=0 --group=0 --numeric-owner --mtime="@${SOURCE_DATE_EPOCH}" \
      -czf "/work/artifacts/${ARTIFACT_NAME}" -C /work/release sesame_dvr
  '

if tar -tzf "$ARTIFACT_PATH" | grep -E '(^sesame_dvr/(mix\.exs|native|test|docs|\.git)|\.rs$|Cargo\.(toml|lock)$)' >/dev/null; then
  echo "Artifact contains source/build files" >&2
  tar -tzf "$ARTIFACT_PATH" | grep -E '(^sesame_dvr/(mix\.exs|native|test|docs|\.git)|\.rs$|Cargo\.(toml|lock)$)' >&2
  exit 1
fi

if tar -tzf "$ARTIFACT_PATH" | grep -E '(^__MACOSX/|(^|/)\._)' >/dev/null; then
  echo "Artifact contains macOS metadata files" >&2
  exit 1
fi

ARTIFACT_SHA="$(sha256_file "$ARTIFACT_PATH")"
ARTIFACT_BYTES="$(wc -c < "$ARTIFACT_PATH" | tr -d ' ')"
NIF_SHA="$(sha256_file "$SRC_DIR/priv/native/sesame_dvr_native.so")"
PREVIOUS_MANIFEST="$(dirname "$NIF_ARTIFACT")/manifest.json"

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
BUILT_AT="$BUILT_AT" \
CLIENT="$CLIENT" \
LICENSE_PATH="$LICENSE_PATH" \
NIF_ARTIFACT="$NIF_ARTIFACT" \
NIF_SHA="$NIF_SHA" \
PREVIOUS_MANIFEST="$PREVIOUS_MANIFEST" \
IMAGE="$IMAGE" \
PLATFORM="$PLATFORM" \
python3 - <<'PY'
import json
import os
from pathlib import Path

artifact_dir = Path(os.environ["ARTIFACT_DIR"])
license_doc = json.loads(Path(os.environ["LICENSE_PATH"]).read_text())
license_payload = license_doc.get("payload", {})

install = {}
previous_manifest = Path(os.environ["PREVIOUS_MANIFEST"])
if previous_manifest.exists():
    try:
        install = json.loads(previous_manifest.read_text()).get("install", {})
    except Exception:
        install = {}

manifest = {
    "artifact": os.environ["ARTIFACT_NAME"],
    "artifactSha256": os.environ["ARTIFACT_SHA"],
    "artifactBytes": int(os.environ["ARTIFACT_BYTES"]),
    "sourceRepo": os.environ["SOURCE_REPO"],
    "sourceBranch": os.environ["SOURCE_BRANCH"],
    "sourceCommit": os.environ["COMMIT_SHA"],
    "sourceCommitDate": os.environ["COMMIT_DATE"],
    "dirty": False,
    "target": {
        "os": "linux",
        "arch": "amd64",
        "distribution": "Ubuntu 24.04.4 LTS",
        "otp": "25.3.2.8+dfsg-1ubuntu4.6",
        "erts": "13.2.2.5",
        "kernel": "8.5.4.2",
        "stdlib": "4.3.1.3",
        "includeErts": False,
        "beamBuiltOn": f"{os.environ['IMAGE']} ({os.environ['PLATFORM']})",
        "nifBuiltOn": f"reused-from-{Path(os.environ['NIF_ARTIFACT']).name}",
    },
    "protected": True,
    "license": license_payload,
    "install": install,
    "builtAt": os.environ["BUILT_AT"],
    "builder": {
        "image": os.environ["IMAGE"],
        "platform": os.environ["PLATFORM"],
        "source": "clean git archive",
        "cacheVolumes": [
            "sesame-dvr-builder-mix",
            "sesame-dvr-builder-hex",
            "sesame-dvr-builder-deps",
            "sesame-dvr-builder-build",
        ],
    },
    "reusedNifArtifact": os.environ["NIF_ARTIFACT"],
    "ffmpegIngestNifSha256": os.environ["NIF_SHA"],
}

(artifact_dir / "manifest.json").write_text(
    json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
)

readme = f"""# SesameDVR artifact for {os.environ['CLIENT']}

Source: {os.environ['COMMIT_SHA']} {os.environ['COMMIT_SHORT']}
Artifact SHA256: {os.environ['ARTIFACT_SHA']}
Protected: true
Target: Ubuntu 24.04, no-ERTS, OTP 25.3.2.8, linux amd64 NIF
Builder: {os.environ['IMAGE']} ({os.environ['PLATFORM']})
NIF: reused from {os.environ['NIF_ARTIFACT']}
"""
(artifact_dir / "README.md").write_text(readme)
PY

BUILD_COMPLETE=1
echo "Built protected artifact:"
echo "  $ARTIFACT_PATH"
echo "  sha256=$ARTIFACT_SHA"
