#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

CLIENT="${CLIENT:-artifact-builder}"
LICENSE_JSON="${LICENSE_JSON:-}"
LICENSE_PUBLIC_KEY="${LICENSE_PUBLIC_KEY:-}"
FINGERPRINT_PATH="${FINGERPRINT_PATH:-}"
ARTIFACT_ROOT="${ARTIFACT_ROOT:-"$ROOT_DIR/_build/protected-artifacts"}"
COMMIT="${COMMIT:-HEAD}"
CHANNEL="${CHANNEL:-protected}"
UPDATE_CHANNEL="${UPDATE_CHANNEL:-release}"
ANCHOR_REQUIRED="${ANCHOR_REQUIRED:-true}"
REMOTE="${REMOTE:-root@isdn.sesameware.com}"
REMOTE_ROOT="${REMOTE_ROOT:-/var/www/sesame-dvr-artifacts}"
PUBLIC_BASE_URL="${PUBLIC_BASE_URL:-https://license.sesameware.com/sesame-dvr-artifacts}"
ARTIFACT_SIGNING_KEY="${SESAME_DVR_ARTIFACT_SIGNING_KEY:-}"
ARTIFACT_SIGNING_PUBLIC_KEY="${SESAME_DVR_ARTIFACT_SIGNING_PUBLIC_KEY:-}"
BEAM_HOT_PATCH=0
BEAM_HOT_PATCH_BEST_EFFORT=0
BEAM_HOT_PATCH_ID=""
BEAM_HOT_PATCH_FROM_BUILD_ID=""
BEAM_HOT_PATCH_ALLOW_MODULES=()
BEAM_HOT_PATCH_QUIESCE=()
SKIP_BUILD=0
SKIP_UPLOAD=0
KEEP_STAGE=0
REQUESTED_STAGE_DIR="${STAGE_DIR:-}"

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
  --client NAME             Customer/server label used in metadata. Default: $CLIENT
  --license-json PATH       Signed license.json used as private build input.
  --license-public-key PATH Public key PEM expected to match compiled release key.
  --fingerprint PATH        Optional fingerprint.txt copied into private artifact dir.
  --artifact-root PATH      Private artifact output root. Default: $ARTIFACT_ROOT
  --commit REV              Source commit/revision to package. Default: $COMMIT
  --channel NAME            Artifact channel. Default: $CHANNEL
  --update-channel NAME     Update track in public index. Default: $UPDATE_CHANNEL
  --profile NAME            Build/publish one target profile. Can be repeated.
  --profiles "A B C"        Build/publish the given space-separated profiles.
  --remote USER@HOST        Upload target. Default: $REMOTE
  --remote-root PATH        Static artifact root on remote. Default: $REMOTE_ROOT
  --public-base-url URL     Public URL for remote root. Default: $PUBLIC_BASE_URL
  --artifact-signing-key PATH
                            Optional release-signing private key used to write
                            detached package signatures.
  --artifact-signing-public-key PATH
                            Optional public key PEM published next to signed packages.
                            If omitted with --artifact-signing-key, it is derived.
  --beam-hot-patch          Also publish a hot patch from the currently
                            published full release to the new full release.
                            BEAM changes require --beam-hot-patch-allow-module;
                            safe static asset changes do not.
                            Signed if --artifact-signing-key is provided.
  --beam-hot-patch-best-effort
                            Do not fail the full artifact publish if the BEAM
                            hot patch diff is not eligible.
  --beam-hot-patch-id ID    Patch id. Default: <fromBuildId>-to-<toBuildId>.
  --beam-hot-patch-from-build-id BUILD_ID
                            Previous build id to patch from. Default: the
                            currently published build for the same profile.
  --beam-hot-patch-allow-module MODULE
                            Allowlisted BEAM module. Can be repeated.
  --beam-hot-patch-quiesce NAME
                            Runtime subsystem to quiesce before load. Can be repeated.
  --skip-build              Publish latest already-built matching artifacts.
  --skip-upload             Build and stage locally, but do not upload.
  --stage-dir PATH          Use this local staging directory instead of mktemp.
  --keep-stage              Keep local staged public tree for inspection.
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
    --artifact-root)
      ARTIFACT_ROOT="${2:?}"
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
    --remote-root)
      REMOTE_ROOT="${2:?}"
      shift 2
      ;;
    --public-base-url)
      PUBLIC_BASE_URL="${2%/}"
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
    --skip-build)
      SKIP_BUILD=1
      shift
      ;;
    --skip-upload)
      SKIP_UPLOAD=1
      shift
      ;;
    --stage-dir)
      REQUESTED_STAGE_DIR="${2:?}"
      shift 2
      ;;
    --keep-stage)
      KEEP_STAGE=1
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
case "$ARTIFACT_ROOT" in
  /*) ;;
  *) ARTIFACT_ROOT="$ROOT_DIR/$ARTIFACT_ROOT" ;;
esac
ARTIFACTS_ROOT="$ARTIFACT_ROOT"

if [[ -n "$ARTIFACT_SIGNING_KEY" ]]; then
  ARTIFACT_SIGNING_KEY="$(cd "$(dirname "$ARTIFACT_SIGNING_KEY")" && pwd)/$(basename "$ARTIFACT_SIGNING_KEY")"
  [[ -f "$ARTIFACT_SIGNING_KEY" ]] || { echo "artifact signing key not found: $ARTIFACT_SIGNING_KEY" >&2; exit 2; }
fi
if [[ -n "$ARTIFACT_SIGNING_PUBLIC_KEY" ]]; then
  ARTIFACT_SIGNING_PUBLIC_KEY="$(cd "$(dirname "$ARTIFACT_SIGNING_PUBLIC_KEY")" && pwd)/$(basename "$ARTIFACT_SIGNING_PUBLIC_KEY")"
  [[ -f "$ARTIFACT_SIGNING_PUBLIC_KEY" ]] || { echo "artifact signing public key not found: $ARTIFACT_SIGNING_PUBLIC_KEY" >&2; exit 2; }
fi
if [[ "$BEAM_HOT_PATCH" == "1" ]]; then
  if [[ "${#BEAM_HOT_PATCH_ALLOW_MODULES[@]}" -eq 0 ]]; then
    echo "--beam-hot-patch requires at least one --beam-hot-patch-allow-module" >&2
    exit 2
  fi
fi
mkdir -p "$ARTIFACTS_ROOT"

if [[ -n "$REQUESTED_STAGE_DIR" ]]; then
  STAGE_DIR="$REQUESTED_STAGE_DIR"
  rm -rf "$STAGE_DIR"
  mkdir -p "$STAGE_DIR"
else
  STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/sesame-dvr-protected-public.XXXXXX")"
fi
INDEX_ITEMS="$STAGE_DIR/.index-items.jsonl"
HOT_PATCH_ITEMS="$STAGE_DIR/.hot-patch-items.jsonl"
HOT_PATCH_ALLOW_MODULES_FILE="$STAGE_DIR/.beam-hot-patch-allow-modules.txt"
HOT_PATCH_QUIESCE_FILE="$STAGE_DIR/.beam-hot-patch-quiesce.txt"
printf '%s\n' "${BEAM_HOT_PATCH_ALLOW_MODULES[@]}" > "$HOT_PATCH_ALLOW_MODULES_FILE"
printf '%s\n' "${BEAM_HOT_PATCH_QUIESCE[@]}" > "$HOT_PATCH_QUIESCE_FILE"
BUILT_DIRS=()

cleanup() {
  if [[ "$KEEP_STAGE" != "1" ]]; then
    rm -rf "$STAGE_DIR"
  else
    echo "Kept staged public artifact tree: $STAGE_DIR" >&2
  fi
}
trap cleanup EXIT

profile_target() {
  local profile="$1"
  case "$profile" in
    ubuntu22-amd64)
      printf '%s\t%s\t%s\n' "ubuntu" "22.04" "${profile##*-}"
      ;;
    ubuntu24-amd64)
      printf '%s\t%s\t%s\n' "ubuntu" "24.04" "${profile##*-}"
      ;;
    ubuntu26-amd64)
      printf '%s\t%s\t%s\n' "ubuntu" "26.04" "${profile##*-}"
      ;;
    debian12-amd64)
      printf '%s\t%s\t%s\n' "debian" "12" "${profile##*-}"
      ;;
    debian13-amd64)
      printf '%s\t%s\t%s\n' "debian" "13" "${profile##*-}"
      ;;
    *)
      echo "Unsupported protected artifact profile: $profile" >&2
      exit 2
      ;;
  esac
}

latest_artifact_for_profile() {
  local profile="$1"
  python3 - "$ARTIFACTS_ROOT" "$profile" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
profile = sys.argv[2]
matches = []
for manifest_path in root.glob("*/manifest.json"):
    try:
        manifest = json.loads(manifest_path.read_text())
    except Exception:
        continue
    builder = manifest.get("builder") or {}
    if builder.get("profile") == profile:
        matches.append(manifest_path.parent)

if not matches:
    raise SystemExit(f"no existing artifact found for profile {profile}")

print(sorted(matches)[-1])
PY
}

build_profile() {
  local profile="$1"
  if [[ "$SKIP_BUILD" == "1" ]]; then
    latest_artifact_for_profile "$profile"
    return 0
  fi

  local marker
  marker="$(mktemp "${TMPDIR:-/tmp}/sesame-dvr-artifact-marker.XXXXXX")"
  touch "$marker"

  local build_args=(
    --client "$CLIENT" \
    --license-json "$LICENSE_JSON" \
    --license-public-key "$LICENSE_PUBLIC_KEY" \
    --artifact-root "$ARTIFACTS_ROOT" \
    --commit "$COMMIT" \
    --channel "$CHANNEL" \
    --update-channel "$UPDATE_CHANNEL" \
    --target-profile "$profile" \
    --build-nif
  )
  if [[ -n "$FINGERPRINT_PATH" ]]; then
    build_args+=(--fingerprint "$FINGERPRINT_PATH")
  fi
  ANCHOR_REQUIRED="$ANCHOR_REQUIRED" "$ROOT_DIR/scripts/build-protected-artifact.sh" "${build_args[@]}" >&2

  local artifact_dir
  artifact_dir="$(
    find "$ARTIFACTS_ROOT" -mindepth 1 -maxdepth 1 -type d -newer "$marker" -print |
      sort |
      tail -n 1
  )"
  rm -f "$marker"

  if [[ -z "$artifact_dir" ]]; then
    echo "Could not find artifact directory for profile $profile" >&2
    exit 1
  fi
  printf '%s\n' "$artifact_dir"
}

stage_artifact() {
  local profile="$1"
  local artifact_dir="$2"
  local os_id version_id arch
  IFS=$'\t' read -r os_id version_id arch < <(profile_target "$profile")

  python3 - \
    "$artifact_dir" \
    "$STAGE_DIR" \
    "$INDEX_ITEMS" \
    "$profile" \
    "$os_id" \
    "$version_id" \
    "$arch" \
    "$PUBLIC_BASE_URL" \
    "$ROOT_DIR" \
    "$ARTIFACT_SIGNING_KEY" \
    "$ARTIFACT_SIGNING_PUBLIC_KEY" \
    "$UPDATE_CHANNEL" \
    "$BEAM_HOT_PATCH" \
    "$BEAM_HOT_PATCH_BEST_EFFORT" \
    "$BEAM_HOT_PATCH_ID" \
    "$BEAM_HOT_PATCH_FROM_BUILD_ID" \
    "$HOT_PATCH_ITEMS" \
    "$HOT_PATCH_ALLOW_MODULES_FILE" \
    "$HOT_PATCH_QUIESCE_FILE" <<'PY'
import copy
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.error import URLError
from urllib.request import urlopen

(
    artifact_dir,
    stage_dir,
    index_items,
    profile,
    os_id,
    version_id,
    arch,
    public_base_url,
    root_dir,
    signing_key_arg,
    signing_public_key_arg,
    update_channel,
    beam_hot_patch,
    beam_hot_patch_best_effort,
    beam_hot_patch_id,
    beam_hot_patch_from_build_id,
    hot_patch_items,
    hot_patch_allow_modules_file,
    hot_patch_quiesce_file,
) = sys.argv[1:20]
artifact_dir = Path(artifact_dir)
stage_dir = Path(stage_dir)
index_items = Path(index_items)
root_dir = Path(root_dir)
signing_key = Path(signing_key_arg) if signing_key_arg else None
signing_public_key = Path(signing_public_key_arg) if signing_public_key_arg else None
hot_patch_items = Path(hot_patch_items)
hot_patch_allow_modules_file = Path(hot_patch_allow_modules_file)
hot_patch_quiesce_file = Path(hot_patch_quiesce_file)
beam_hot_patch_enabled = beam_hot_patch == "1"
beam_hot_patch_best_effort_enabled = beam_hot_patch_best_effort == "1"


def read_lines(path):
    if not path.is_file():
        return []
    return [line.strip() for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]

def skip_beam_hot_patch(reason):
    if beam_hot_patch_best_effort_enabled:
        print(f"warning: BEAM hot patch skipped: {reason}", file=sys.stderr)
        return None
    fail(reason)

contract = json.loads((artifact_dir / "artifact.json").read_text())
manifest = json.loads((artifact_dir / "manifest.json").read_text())

source = contract.get("source") or {}
target = contract.get("target") or {}
files = contract.get("files") or {}
artifact = files.get("artifact") or {}
source_commit = source.get("commit") or ""
build_id = contract.get("buildId") or source.get("commitShort") or source_commit[:12]

def fail(message):
    raise SystemExit(message)

def safe_part(value):
    value = re.sub(r"[^A-Za-z0-9_.+-]+", "-", str(value or "").strip())
    value = value.strip(".-")
    return value or "unknown"

def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n")

def openssl_pkey_text(path, public=False):
    command = ["openssl", "pkey"]
    if public:
        command.append("-pubin")
    command += ["-in", str(path), "-text", "-noout"]
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, check=False)
    return (result.stdout or "") + (result.stderr or "")

def key_is_ed25519(path, public=False):
    return "ED25519" in openssl_pkey_text(path, public=public).upper()

signing_enabled = signing_key is not None
release_public_key_bytes = None
release_public_key_sha = None
signature_algorithm = None

if signing_enabled:
    if not shutil.which("openssl"):
        fail("openssl is required for artifact signing")
    if not signing_key.is_file():
        fail(f"artifact signing key is missing: {signing_key}")
    if signing_public_key is not None and not signing_public_key.is_file():
        fail(f"artifact signing public key is missing: {signing_public_key}")

    if signing_public_key is None:
        result = subprocess.run(
            ["openssl", "pkey", "-in", str(signing_key), "-pubout"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
        )
        if result.returncode != 0:
            fail("could not derive artifact signing public key: " + result.stderr.decode("utf-8", errors="replace").strip())
        release_public_key_bytes = result.stdout
    else:
        release_public_key_bytes = signing_public_key.read_bytes()

    release_public_key_sha = hashlib.sha256(release_public_key_bytes).hexdigest()
    signature_algorithm = "ed25519-raw" if key_is_ed25519(signing_key, public=False) else "rsa-ecdsa-sha256"

def sign_package(package_path):
    if not signing_enabled:
        return None

    signature_path = package_path.with_name(package_path.name + ".sig")
    if signature_algorithm == "ed25519-raw":
        command = [
            "openssl",
            "pkeyutl",
            "-sign",
            "-rawin",
            "-inkey",
            str(signing_key),
            "-in",
            str(package_path),
            "-out",
            str(signature_path),
        ]
    else:
        command = [
            "openssl",
            "dgst",
            "-sha256",
            "-sign",
            str(signing_key),
            "-out",
            str(signature_path),
            str(package_path),
        ]

    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, check=False)
    if result.returncode != 0:
        fail("artifact signing failed: " + (result.stderr or result.stdout).strip())

    return {
        "path": signature_path.name,
        "format": "openssl-detached",
        "algorithm": signature_algorithm,
        "sha256": sha256_file(signature_path),
        "bytes": signature_path.stat().st_size,
        "required": True,
    }

def write_release_public_key(directory):
    if not signing_enabled:
        return None
    key_path = directory / "release-signing-public.pem"
    key_path.write_bytes(release_public_key_bytes)
    return {
        "path": key_path.name,
        "format": "pem",
        "sha256": release_public_key_sha,
        "bytes": key_path.stat().st_size,
        "required": True,
    }

def read_existing_index():
    try:
        with urlopen(f"{public_base_url}/protected/index.json", timeout=10) as response:
            return json.loads(response.read().decode("utf-8"))
    except (OSError, URLError, TimeoutError, json.JSONDecodeError):
        return {}

def normalized_update_channel(item):
    if not isinstance(item, dict):
        return "release"
    return item.get("updateChannel") or "release"

def existing_artifact_for_hot_patch():
    if not beam_hot_patch_enabled:
        return None

    index = read_existing_index()
    artifacts = index.get("artifacts") if isinstance(index, dict) else []
    if not isinstance(artifacts, list):
        artifacts = []

    candidates = []
    for item in artifacts:
        if not isinstance(item, dict):
            continue
        if normalized_update_channel(item) != update_channel:
            continue
        if item.get("os") != os_id or item.get("arch") != arch or item.get("profile") != profile:
            continue
        if str(item.get("version")) != str(version_id):
            continue
        if beam_hot_patch_from_build_id and item.get("buildId") != beam_hot_patch_from_build_id:
            continue
        if item.get("buildId") == build_id:
            continue
        candidates.append(item)

    if not candidates:
        detail = f"fromBuildId={beam_hot_patch_from_build_id}" if beam_hot_patch_from_build_id else "currently published build"
        return skip_beam_hot_patch(f"could not find hot patch source artifact for {profile} ({detail})")

    return candidates[-1]

def tar_gz_package_url(item):
    packages = item.get("packages") if isinstance(item, dict) else []
    if isinstance(packages, list):
        for package in packages:
            if isinstance(package, dict) and package.get("format") == "tar.gz" and package.get("packageUrl"):
                return package["packageUrl"]
    return item.get("packageUrl")

def download_url(url, destination):
    with urlopen(url, timeout=60) as response:
        with destination.open("wb") as handle:
            shutil.copyfileobj(response, handle)

def extract_release_root(package_path, destination):
    result = subprocess.run(
        ["tar", "-xzf", str(package_path), "-C", str(destination)],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        fail(f"failed to extract {package_path}: {(result.stderr or result.stdout).strip()}")

    direct = destination / "sesame_dvr"
    if (direct / "bin" / "sesame_dvr").is_file():
        return direct

    roots = sorted(destination.glob("**/bin/sesame_dvr"))
    if not roots:
        fail(f"could not find sesame_dvr release root in {package_path}")
    return roots[0].parents[1]

def publish_beam_hot_patch():
    if not beam_hot_patch_enabled:
        return None

    allow_modules = read_lines(hot_patch_allow_modules_file)
    quiesce = read_lines(hot_patch_quiesce_file)
    previous = existing_artifact_for_hot_patch()
    if not previous:
        return None
    previous_build_id = previous.get("buildId")
    previous_package_url = tar_gz_package_url(previous)
    if not previous_package_url:
        return skip_beam_hot_patch(f"hot patch source artifact has no tar.gz package URL: {previous_build_id}")

    patch_id = safe_part(beam_hot_patch_id or f"{previous_build_id}-to-{build_id}")
    patch_rel = f"{versioned_rel}/hot-patches/{patch_id}"
    patch_url = f"{versioned_url}/hot-patches/{patch_id}"
    patch_dir = stage_dir / patch_rel

    if patch_dir.exists():
        shutil.rmtree(patch_dir)
    patch_dir.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="sesame-dvr-beam-hot-patch-") as temp_root:
        temp_root = Path(temp_root)
        previous_tar = temp_root / "from.tar.gz"
        download_url(previous_package_url, previous_tar)
        from_extract = temp_root / "from"
        to_extract = temp_root / "to"
        from_extract.mkdir()
        to_extract.mkdir()
        from_release = extract_release_root(previous_tar, from_extract)
        to_release = extract_release_root(artifact_path, to_extract)

        command = [
            sys.executable,
            str(root_dir / "scripts" / "build-beam-hot-patch.py"),
            "--from-release",
            str(from_release),
            "--to-release",
            str(to_release),
            "--out-dir",
            str(patch_dir),
            "--patch-id",
            patch_id,
            "--from-build-id",
            previous_build_id,
            "--to-build-id",
            build_id,
            "--commit-sha",
            source_commit,
            "--update-channel",
            update_channel,
        ]
        for module in allow_modules:
            command.extend(["--allow-module", module])
        for subsystem in quiesce:
            command.extend(["--quiesce", subsystem])

        result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, check=False)
        if result.returncode != 0:
            shutil.rmtree(patch_dir, ignore_errors=True)
            return skip_beam_hot_patch("beam hot patch build failed: " + (result.stderr or result.stdout).strip())

    manifest_path = patch_dir / "manifest.json"
    if not manifest_path.is_file():
        shutil.rmtree(patch_dir, ignore_errors=True)
        return skip_beam_hot_patch(f"beam hot patch manifest was not created: {manifest_path}")

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    beam_files = manifest.get("beamFiles") if isinstance(manifest.get("beamFiles"), list) else []
    static_files = manifest.get("staticFiles") if isinstance(manifest.get("staticFiles"), list) else []
    if not beam_files and not static_files:
        shutil.rmtree(patch_dir, ignore_errors=True)
        print(f"warning: no changed hot patch files for {previous_build_id} -> {build_id}; skipping", file=sys.stderr)
        return None

    manifest_sha = sha256_file(manifest_path)
    manifest_bytes = manifest_path.stat().st_size
    manifest_signature = sign_package(manifest_path)
    manifest_public_key = write_release_public_key(patch_dir)

    entry = {
        "artifactType": "beam_hot_patch",
        "patchId": manifest.get("patchId") or patch_id,
        "fromBuildId": manifest.get("fromBuildId") or previous_build_id,
        "toBuildId": manifest.get("toBuildId") or build_id,
        "os": os_id,
        "version": version_id,
        "arch": arch,
        "profile": profile,
        "updateChannel": update_channel,
        "sourceCommit": source_commit,
        "sourceCommitDate": source.get("commitDate"),
        "manifestJsonUrl": f"{patch_url}/manifest.json",
        "manifestSha256": manifest_sha,
        "manifestBytes": int(manifest_bytes),
        "registryPath": f"{patch_rel}/manifest.json",
        "modules": [beam.get("module") for beam in beam_files if isinstance(beam, dict) and beam.get("module")],
        "moduleAllowlist": manifest.get("moduleAllowlist") or allow_modules,
        "staticFiles": [item.get("path") for item in static_files if isinstance(item, dict) and item.get("path")],
        "staticFileCount": len(static_files),
        "requiresQuiesce": manifest.get("requiresQuiesce") or quiesce,
        "createdAt": manifest.get("createdAt"),
    }
    if manifest_signature:
        entry.update(
            {
                "manifestSignatureUrl": f"{patch_url}/{manifest_signature['path']}",
                "manifestSignatureSha256": manifest_signature["sha256"],
                "manifestSignatureBytes": int(manifest_signature["bytes"]),
                "signatureRequired": True,
                "signatureAlgorithm": manifest_signature.get("algorithm"),
            }
        )
    if manifest_public_key:
        entry.update(
            {
                "releaseSigningPublicKeyUrl": f"{patch_url}/{manifest_public_key['path']}",
                "releaseSigningPublicKeySha256": manifest_public_key["sha256"],
                "releaseSigningPublicKeyBytes": int(manifest_public_key["bytes"]),
            }
        )
    return {key: value for key, value in entry.items() if value is not None}

artifact_name = artifact.get("path")
if not artifact_name:
    fail(f"artifact path is missing in {artifact_dir}/artifact.json")
artifact_path = artifact_dir / artifact_name
if not artifact_path.is_file():
    fail(f"artifact tarball declared in {artifact_dir}/artifact.json is missing: {artifact_name}")

artifact_sha = artifact.get("sha256") or sha256_file(artifact_path)
artifact_bytes = artifact.get("bytes") or artifact_path.stat().st_size
package_version = safe_part(build_id)
os_version_slug = safe_part(version_id)
target_slug = f"{safe_part(os_id)}-{os_version_slug}"
package_base = f"sesame-dvr_{package_version}_{safe_part(os_id)}{os_version_slug}_{safe_part(arch)}_protected"
tar_gz_name = package_base + ".tar.gz"

latest_rel = f"protected/{target_slug}/{arch}/latest"
versioned_rel = f"protected/{target_slug}/{arch}/{package_version}"
latest_dir = stage_dir / latest_rel
versioned_dir = stage_dir / versioned_rel
latest_url = f"{public_base_url}/{latest_rel}"
versioned_url = f"{public_base_url}/{versioned_rel}"
latest_dir.mkdir(parents=True, exist_ok=True)
versioned_dir.mkdir(parents=True, exist_ok=True)

license_meta = contract.get("license") or {}
public_key = license_meta.get("publicKey")

def sanitized_contract(format_name, package_name, sha256, bytes_count, signature_meta=None, public_key_meta=None):
    result = copy.deepcopy(contract)
    result["license"] = {
        "publicKey": public_key,
        "schema": license_meta.get("schema"),
        "activation": "license-server",
    }
    result_files = result.setdefault("files", {})
    artifact_file = {
        **(result_files.get("artifact") or {}),
        "path": package_name,
        "format": format_name,
        "root": "sesame_dvr",
        "sha256": sha256,
        "bytes": int(bytes_count),
        "required": True,
    }
    if signature_meta:
        artifact_file["signature"] = signature_meta
    result_files["artifact"] = artifact_file
    result_files["sha256"] = {
        "path": "sha256.txt",
        "required": True,
    }
    if public_key_meta:
        result["releaseSigning"] = {
            "schema": "sesame-dvr-artifact-release-signing-v1",
            "publicKey": public_key_meta,
            "signature": {
                "format": "openssl-detached",
                "algorithm": signature_meta.get("algorithm") if signature_meta else None,
            },
        }
    return result

def sanitized_manifest(package_name, sha256, bytes_count):
    result = copy.deepcopy(manifest)
    result["artifact"] = package_name
    result["artifactSha256"] = sha256
    result["artifactBytes"] = int(bytes_count)
    result.pop("license", None)
    result.pop("reusedNifArtifact", None)
    builder = result.get("builder")
    if isinstance(builder, dict):
        builder.pop("cacheVolumes", None)
        native = builder.get("native")
        if isinstance(native, dict):
            native.pop("cacheVolumes", None)
            native.pop("artifact", None)
    return result

def write_package(directory, package_name, package_path, format_name, sha256, bytes_count):
    directory.mkdir(parents=True, exist_ok=True)
    destination = directory / package_name
    if package_path.resolve() != destination.resolve():
        shutil.copy2(package_path, destination)
    signature_meta = sign_package(destination)
    public_key_meta = write_release_public_key(directory)
    (directory / "sha256.txt").write_text(f"{sha256}  {package_name}\n")
    write_json(
        directory / "artifact.json",
        sanitized_contract(format_name, package_name, sha256, bytes_count, signature_meta, public_key_meta),
    )
    write_json(directory / "manifest.json", sanitized_manifest(package_name, sha256, bytes_count))
    (directory / "README.md").write_text(
        "\n".join(
            [
                "# SesameDVR protected artifact",
                "",
                f"Profile: {profile}",
                f"Build ID: {build_id}",
                f"Package: {package_name}",
                f"Format: {format_name}",
                "Contract: artifact.json",
                "",
            ]
        )
    )
    return signature_meta, public_key_meta

write_package(latest_dir, tar_gz_name, artifact_path, "tar.gz", artifact_sha, artifact_bytes)
tar_gz_signature, tar_gz_public_key = write_package(versioned_dir, tar_gz_name, artifact_path, "tar.gz", artifact_sha, artifact_bytes)

def package_index_entry(format_name, package_name, sha256, bytes_count, package_url, checksum_url, artifact_json_url=None, versioned_artifact_json_url=None, registry_path=None, signature_meta=None, public_key_meta=None):
    item = {
        "format": format_name,
        "artifact": package_name,
        "artifactSha256": sha256,
        "artifactBytes": int(bytes_count),
        "sha256": sha256,
        "bytes": int(bytes_count),
        "packageUrl": package_url,
        "checksumUrl": checksum_url,
        "artifactJsonUrl": artifact_json_url,
        "versionedArtifactJsonUrl": versioned_artifact_json_url,
        "registryPath": registry_path,
    }
    if signature_meta:
        item.update(
            {
                "signatureUrl": f"{package_url}.sig",
                "signatureSha256": signature_meta["sha256"],
                "signatureBytes": int(signature_meta["bytes"]),
                "signatureRequired": True,
                "signatureAlgorithm": signature_meta.get("algorithm"),
            }
        )
    if public_key_meta:
        base_url = package_url.rsplit("/", 1)[0]
        item.update(
            {
                "releaseSigningPublicKeyUrl": f"{base_url}/{public_key_meta['path']}",
                "releaseSigningPublicKeySha256": public_key_meta["sha256"],
            }
        )
    return {key: value for key, value in item.items() if value is not None}

packages = [
    package_index_entry(
        "tar.gz",
        tar_gz_name,
        artifact_sha,
        artifact_bytes,
        f"{versioned_url}/{tar_gz_name}",
        f"{versioned_url}/sha256.txt",
        f"{versioned_url}/artifact.json",
        f"{versioned_url}/artifact.json",
        f"{versioned_rel}/artifact.json",
        tar_gz_signature,
        tar_gz_public_key,
    )
]

gzip_path = shutil.which("gzip")
tar_path = shutil.which("tar")
zstd_path = shutil.which("zstd")

def create_tar_zst_package(source_tar_gz, destination_tar_zst):
    gzip_proc = subprocess.Popen(
        [gzip_path, "-dc", str(source_tar_gz)],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    zstd_proc = subprocess.Popen(
        [zstd_path, "-T0", "-3", "-q", "-f", "-o", str(destination_tar_zst)],
        stdin=gzip_proc.stdout,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if gzip_proc.stdout is not None:
        gzip_proc.stdout.close()

    _zstd_stdout, zstd_stderr = zstd_proc.communicate()
    gzip_stderr = gzip_proc.stderr.read() if gzip_proc.stderr is not None else b""
    gzip_rc = gzip_proc.wait()

    if gzip_rc != 0:
        detail = gzip_stderr.decode("utf-8", errors="replace").strip()
        return False, f"gzip failed with status {gzip_rc}: {detail}"
    if zstd_proc.returncode != 0:
        detail = zstd_stderr.decode("utf-8", errors="replace").strip()
        return False, f"zstd failed with status {zstd_proc.returncode}: {detail}"

    list_proc = subprocess.run(
        [zstd_path, "-dc", str(destination_tar_zst)],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if list_proc.returncode != 0:
        detail = list_proc.stderr.decode("utf-8", errors="replace").strip()
        return False, f"zstd validation failed: {detail}"

    tar_proc = subprocess.run(
        [tar_path, "-tf", "-"],
        input=list_proc.stdout,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        check=False,
    )
    if tar_proc.returncode != 0:
        detail = tar_proc.stderr.decode("utf-8", errors="replace").strip()
        return False, f"tar.zst validation failed: {detail}"

    return True, ""

if gzip_path and tar_path and zstd_path and str(artifact_path).endswith(".tar.gz"):
    zst_dir = versioned_dir / "tar.zst"
    zst_name = package_base + ".tar.zst"
    zst_path = zst_dir / zst_name
    zst_dir.mkdir(parents=True, exist_ok=True)
    ok, detail = create_tar_zst_package(artifact_path, zst_path)
    if not ok:
        print(f"warning: zstd package creation failed: {detail}", file=sys.stderr)
        shutil.rmtree(zst_dir, ignore_errors=True)
    else:
        zst_sha = sha256_file(zst_path)
        zst_bytes = zst_path.stat().st_size
        zst_signature, zst_public_key = write_package(zst_dir, zst_name, zst_path, "tar.zst", zst_sha, zst_bytes)
        packages.append(
            package_index_entry(
                "tar.zst",
                zst_name,
                zst_sha,
                zst_bytes,
                f"{versioned_url}/tar.zst/{zst_name}",
                f"{versioned_url}/tar.zst/sha256.txt",
                f"{versioned_url}/tar.zst/artifact.json",
                f"{versioned_url}/tar.zst/artifact.json",
                f"{versioned_rel}/tar.zst/artifact.json",
                zst_signature,
                zst_public_key,
            )
        )

deb_builder = root_dir / "scripts" / "build-protected-deb-package.py"
if deb_builder.is_file() and str(artifact_path).endswith(".tar.gz"):
    deb_name = package_base + ".deb"
    deb_path = versioned_dir / deb_name
    deb_command = [
        sys.executable,
        str(deb_builder),
        "--artifact-dir",
        str(artifact_dir),
        "--out",
        str(deb_path),
        "--package-version",
        package_version,
        "--target-label",
        target.get("distribution") or f"{os_id} {version_id} {arch}",
        "--updater",
        str(root_dir / "scripts" / "sesame-dvr-update.sh"),
        "--repair-helper",
        str(root_dir / "scripts" / "sesame-dvr-repair.sh"),
        "--license-helper",
        str(root_dir / "scripts" / "sesame-dvr-license.sh"),
        "--support-diagnostics",
        str(root_dir / "scripts" / "sesame-dvr-support-diagnostics.sh"),
        "--storage-helper",
        str(root_dir / "scripts" / "sesame-dvr-storage.sh"),
        "--storage-garbage-cleaner",
        str(root_dir / "scripts" / "sesame-dvr-clean-storage-garbage.sh"),
    ]
    offline_installer = root_dir / "scripts" / "sesame-dvr-offline-install.sh"
    if offline_installer.is_file():
        deb_command.extend(["--offline-installer", str(offline_installer)])
    deb_result = subprocess.run(
        deb_command,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )
    if deb_result.returncode != 0:
        detail = deb_result.stderr.strip() or deb_result.stdout.strip()
        raise SystemExit(f"deb package creation failed: {detail}")
    deb_info = json.loads(deb_result.stdout)
    deb_sha_path = deb_path.with_suffix(deb_path.suffix + ".sha256")
    deb_signature = sign_package(deb_path)
    deb_public_key = write_release_public_key(versioned_dir)
    deb_entry = {
        "format": "deb",
        "package": deb_name,
        "packageSha256": deb_info["sha256"],
        "packageBytes": int(deb_info["bytes"]),
        "sha256": deb_info["sha256"],
        "bytes": int(deb_info["bytes"]),
        "packageUrl": f"{versioned_url}/{deb_name}",
        "checksumUrl": f"{versioned_url}/{deb_sha_path.name}",
        "registryPath": f"{versioned_rel}/{deb_name}",
    }
    if deb_signature:
        deb_entry.update(
            {
                "signatureUrl": f"{versioned_url}/{deb_signature['path']}",
                "signatureSha256": deb_signature["sha256"],
                "signatureBytes": int(deb_signature["bytes"]),
                "signatureRequired": True,
                "signatureAlgorithm": deb_signature.get("algorithm"),
            }
        )
    if deb_public_key:
        deb_entry.update(
            {
                "releaseSigningPublicKeyUrl": f"{versioned_url}/{deb_public_key['path']}",
                "releaseSigningPublicKeySha256": deb_public_key["sha256"],
            }
        )
    packages.append(
        deb_entry
    )

item = {
    "profile": profile,
    "os": os_id,
    "version": version_id,
    "arch": arch,
    "packageVersion": package_version,
    "distribution": target.get("distribution"),
    "includeErts": target.get("includeErts"),
    "otp": target.get("otp"),
    "erts": target.get("erts"),
    "buildId": build_id,
    "channel": contract.get("channel"),
    "updateChannel": update_channel,
    "sourceCommit": source_commit,
    "sourceCommitDate": source.get("commitDate"),
    "artifact": tar_gz_name,
    "artifactSha256": artifact_sha,
    "artifactBytes": int(artifact_bytes),
    "artifactFormat": "tar.gz",
    "artifactJsonUrl": f"{versioned_url}/artifact.json",
    "versionedArtifactJsonUrl": f"{versioned_url}/artifact.json",
    "registryPath": f"{versioned_rel}/artifact.json",
    "packages": packages,
}

with open(index_items, "a", encoding="utf-8") as handle:
    handle.write(json.dumps(item, ensure_ascii=False, sort_keys=True) + "\n")

hot_patch_item = publish_beam_hot_patch()
if hot_patch_item:
    with open(hot_patch_items, "a", encoding="utf-8") as handle:
        handle.write(json.dumps(hot_patch_item, ensure_ascii=False, sort_keys=True) + "\n")
PY

  if [[ "$profile" == "ubuntu24-amd64" ]]; then
    linux_alias_source="$STAGE_DIR/protected/${os_id}-${version_id}/${arch}/latest"

    if [[ ! -d "$linux_alias_source" ]]; then
      linux_alias_source="$(find "$STAGE_DIR/protected" -path "*/${arch}/latest" -type d -print -quit 2>/dev/null || true)"
    fi

    mkdir -p "$STAGE_DIR/protected/linux-amd64/latest"

    if [[ -n "$linux_alias_source" && -d "$linux_alias_source" ]]; then
      cp -a "$linux_alias_source/." "$STAGE_DIR/protected/linux-amd64/latest/"
    else
      echo "warning: no ${arch}/latest staged artifact found for linux-amd64 compatibility alias" >&2
    fi
  fi
}

finalize_index() {
  install -m 0755 "$ROOT_DIR/scripts/bootstrap-protected-install.sh" "$STAGE_DIR/bootstrap-protected-install.sh"
  install -m 0755 "$ROOT_DIR/scripts/bootstrap-trial-install.sh" "$STAGE_DIR/bootstrap-trial-install.sh"
  install -m 0755 "$ROOT_DIR/scripts/install-protected-artifact.sh" "$STAGE_DIR/install-protected-artifact.sh"
  install -m 0755 "$ROOT_DIR/scripts/sesame-dvr-update.sh" "$STAGE_DIR/sesame-dvr-update.sh"
  install -m 0755 "$ROOT_DIR/scripts/sesame-dvr-repair.sh" "$STAGE_DIR/sesame-dvr-repair.sh"
  install -m 0755 "$ROOT_DIR/scripts/sesame-dvr-license.sh" "$STAGE_DIR/sesame-dvr-license.sh"
  install -m 0755 "$ROOT_DIR/scripts/sesame-dvr-support-diagnostics.sh" "$STAGE_DIR/sesame-dvr-support-diagnostics.sh"
  install -m 0755 "$ROOT_DIR/scripts/sesame-dvr-storage.sh" "$STAGE_DIR/sesame-dvr-storage.sh"
  install -m 0755 "$ROOT_DIR/scripts/sesame-dvr-clean-storage-garbage.sh" "$STAGE_DIR/sesame-dvr-clean-storage-garbage.sh"
  if [[ -f "$ROOT_DIR/scripts/sesame-dvr-offline-install.sh" ]]; then
    install -m 0755 "$ROOT_DIR/scripts/sesame-dvr-offline-install.sh" "$STAGE_DIR/sesame-dvr-offline-install.sh"
  fi

  python3 - "$INDEX_ITEMS" "$HOT_PATCH_ITEMS" "$STAGE_DIR/protected/index.json" "$PUBLIC_BASE_URL" "$STAGE_DIR/sesame-dvr-offline-install.sh" "$UPDATE_CHANNEL" <<'PY'
import datetime as dt
import json
import sys
from pathlib import Path
from urllib.request import urlopen
from urllib.error import URLError

items_path, hot_patches_path, out_path, public_base_url, offline_installer_path, update_channel = sys.argv[1:7]
items = []
if Path(items_path).exists():
    with open(items_path, encoding="utf-8") as handle:
        items = [json.loads(line) for line in handle if line.strip()]
hot_patches = []
if Path(hot_patches_path).exists():
    with open(hot_patches_path, encoding="utf-8") as handle:
        hot_patches = [json.loads(line) for line in handle if line.strip()]

def normalized_update_channel(item):
    return item.get("updateChannel") or "release"

existing_items = []
existing_hot_patches = []
published_hot_patch_keys = {
    (
        normalized_update_channel(patch),
        patch.get("os"),
        str(patch.get("version")),
        patch.get("arch"),
        patch.get("profile"),
        patch.get("fromBuildId"),
    )
    for patch in hot_patches
    if isinstance(patch, dict)
}
try:
    with urlopen(f"{public_base_url}/protected/index.json", timeout=10) as response:
        existing_index = json.loads(response.read().decode("utf-8"))
    raw_existing_items = existing_index.get("artifacts") or []
    if isinstance(raw_existing_items, list):
        published_keys = {
            (
                item.get("updateChannel") or update_channel,
                item.get("os"),
                item.get("version"),
                item.get("arch"),
                item.get("profile"),
            )
            for item in items
            if isinstance(item, dict)
        }
        for item in raw_existing_items:
            if not isinstance(item, dict):
                continue
            item_channel = normalized_update_channel(item)
            key = (
                item_channel,
                item.get("os"),
                item.get("version"),
                item.get("arch"),
                item.get("profile"),
            )
            if item_channel != update_channel and key not in published_keys:
                existing_items.append(item)
    raw_existing_hot_patches = existing_index.get("hotPatches") or existing_index.get("hot_patches") or []
    if isinstance(raw_existing_hot_patches, list):
        for patch in raw_existing_hot_patches:
            if not isinstance(patch, dict):
                continue
            key = (
                normalized_update_channel(patch),
                patch.get("os"),
                str(patch.get("version")),
                patch.get("arch"),
                patch.get("profile"),
                patch.get("fromBuildId"),
            )
            if key not in published_hot_patch_keys:
                existing_hot_patches.append(patch)
except (OSError, URLError, TimeoutError, json.JSONDecodeError):
    existing_items = []
    existing_hot_patches = []

items = existing_items + items
items.sort(key=lambda item: (item.get("updateChannel") != "release", item.get("updateChannel") or "release", item["os"], item["version"], item["arch"]))
hot_patches = existing_hot_patches + hot_patches
hot_patches.sort(key=lambda item: (item.get("updateChannel") != "release", item.get("updateChannel") or "release", item.get("os") or "", str(item.get("version") or ""), item.get("arch") or "", item.get("patchId") or ""))
index = {
    "schema": "sesame-dvr-protected-artifact-index-v1",
    "generatedAt": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
    "installerUrl": f"{public_base_url}/install-protected-artifact.sh",
    "bootstrapUrl": f"{public_base_url}/bootstrap-protected-install.sh",
    "trialBootstrapUrl": f"{public_base_url}/bootstrap-trial-install.sh",
    "updaterUrl": f"{public_base_url}/sesame-dvr-update.sh",
    "repairUrl": f"{public_base_url}/sesame-dvr-repair.sh",
    "licenseHelperUrl": f"{public_base_url}/sesame-dvr-license.sh",
    "supportDiagnosticsUrl": f"{public_base_url}/sesame-dvr-support-diagnostics.sh",
    "storageHelperUrl": f"{public_base_url}/sesame-dvr-storage.sh",
    "storageGarbageCleanerUrl": f"{public_base_url}/sesame-dvr-clean-storage-garbage.sh",
    "artifacts": items,
}
if hot_patches:
    index["hotPatches"] = hot_patches
if Path(offline_installer_path).is_file():
    index["offlineInstallerUrl"] = f"{public_base_url}/sesame-dvr-offline-install.sh"

Path(out_path).parent.mkdir(parents=True, exist_ok=True)
Path(out_path).write_text(json.dumps(index, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
PY
}

upload_stage() {
  if [[ "$SKIP_UPLOAD" == "1" ]]; then
    return 0
  fi

  COPYFILE_DISABLE=1 tar --no-xattrs -C "$STAGE_DIR" -czf - . |
    ssh "$REMOTE" "set -euo pipefail
      install -d -m 0755 '$REMOTE_ROOT'
      tmp=\$(mktemp -d /tmp/sesame-dvr-artifacts.XXXXXX)
      tar -xzf - -C \"\$tmp\"
      if [ -d \"\$tmp/protected\" ]; then
        find \"\$tmp/protected\" -type d -name latest -print |
          while IFS= read -r latest_dir; do
            rel=\${latest_dir#\"\$tmp\"/}
            rm -rf '$REMOTE_ROOT'/\"\$rel\"
          done
      fi
      cp -R \"\$tmp\"/. '$REMOTE_ROOT'/
      rm -rf \"\$tmp\"
      chown -R root:root '$REMOTE_ROOT'
      find '$REMOTE_ROOT' -type d -exec chmod 0755 {} +
      find '$REMOTE_ROOT' -type f -exec chmod 0644 {} +
      if [ -d '$REMOTE_ROOT/anchors' ]; then
        chown -R sesame-license:sesame-license '$REMOTE_ROOT/anchors'
        chmod -R u+rwX,go+rX '$REMOTE_ROOT/anchors'
      fi
      chmod 0755 \
        '$REMOTE_ROOT/bootstrap-protected-install.sh' \
        '$REMOTE_ROOT/bootstrap-trial-install.sh' \
        '$REMOTE_ROOT/install-protected-artifact.sh' \
        '$REMOTE_ROOT/sesame-dvr-update.sh' \
        '$REMOTE_ROOT/sesame-dvr-repair.sh' \
        '$REMOTE_ROOT/sesame-dvr-license.sh' \
        '$REMOTE_ROOT/sesame-dvr-support-diagnostics.sh' \
        '$REMOTE_ROOT/sesame-dvr-storage.sh' \
        '$REMOTE_ROOT/sesame-dvr-clean-storage-garbage.sh'
      if [ -f '$REMOTE_ROOT/sesame-dvr-offline-install.sh' ]; then
        chmod 0755 '$REMOTE_ROOT/sesame-dvr-offline-install.sh'
      fi
    "
}

for profile in "${PROFILES[@]}"; do
  echo "Building profile: $profile" >&2
  artifact_dir="$(build_profile "$profile")"
  BUILT_DIRS+=("$artifact_dir")
  echo "Staging profile: $profile from $artifact_dir" >&2
  stage_artifact "$profile" "$artifact_dir"
done

finalize_index
upload_stage

echo "Published protected artifact matrix:"
for artifact_dir in "${BUILT_DIRS[@]}"; do
  echo "  $artifact_dir"
done
echo "Public index: $PUBLIC_BASE_URL/protected/index.json"
