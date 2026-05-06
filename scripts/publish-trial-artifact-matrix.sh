#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

LICENSE_REPO="${LICENSE_REPO:-"$ROOT_DIR/../SimpleDVR-License-Keys"}"
CLIENT="${CLIENT:-onvif.mlzone.ru}"
COMMIT="${COMMIT:-HEAD}"
CHANNEL="${CHANNEL:-trial}"
REMOTE="${REMOTE:-root@isdn.sesameware.com}"
REMOTE_ROOT="${REMOTE_ROOT:-/var/www/sesame-dvr-artifacts}"
PUBLIC_BASE_URL="${PUBLIC_BASE_URL:-https://isdn.sesameware.com/sesame-dvr-artifacts}"
SKIP_BUILD=0
SKIP_UPLOAD=0
KEEP_STAGE=0
REQUESTED_STAGE_DIR="${STAGE_DIR:-}"

DEFAULT_PROFILES=(
  ubuntu22-amd64
  ubuntu24-amd64
  debian12-amd64
  debian13-amd64
)
PROFILES=()

usage() {
  cat <<USAGE
Usage:
  $0 [options]

Options:
  --license-repo PATH       Default: $LICENSE_REPO
  --client NAME             License repo client used only as private build input. Default: $CLIENT
  --commit REV              Source commit/revision to package. Default: $COMMIT
  --channel NAME            Artifact channel. Default: $CHANNEL
  --profile NAME            Build/publish one target profile. Can be repeated.
  --profiles "A B C"        Build/publish the given space-separated profiles.
  --remote USER@HOST        Upload target. Default: $REMOTE
  --remote-root PATH        Static artifact root on remote. Default: $REMOTE_ROOT
  --public-base-url URL     Public URL for remote root. Default: $PUBLIC_BASE_URL
  --skip-build              Publish latest already-built matching artifacts.
  --skip-upload             Build and stage locally, but do not upload.
  --stage-dir PATH          Use this local staging directory instead of mktemp.
  --keep-stage              Keep local staged public tree for inspection.
  -h, --help                Show this help.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --license-repo)
      LICENSE_REPO="${2:?}"
      shift 2
      ;;
    --client)
      CLIENT="${2:?}"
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

LICENSE_REPO="$(cd "$LICENSE_REPO" && pwd)"
CLIENT_DIR="$LICENSE_REPO/clients/$CLIENT"
ARTIFACTS_ROOT="$CLIENT_DIR/artifacts"
mkdir -p "$ARTIFACTS_ROOT"

if [[ -n "$REQUESTED_STAGE_DIR" ]]; then
  STAGE_DIR="$REQUESTED_STAGE_DIR"
  rm -rf "$STAGE_DIR"
  mkdir -p "$STAGE_DIR"
else
  STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/sesame-dvr-trial-public.XXXXXX")"
fi
INDEX_ITEMS="$STAGE_DIR/.index-items.jsonl"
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
    ubuntu22-amd64|ubuntu22-arm64)
      printf '%s\t%s\t%s\n' "ubuntu" "22.04" "${profile##*-}"
      ;;
    ubuntu24-amd64|ubuntu24-arm64)
      printf '%s\t%s\t%s\n' "ubuntu" "24.04" "${profile##*-}"
      ;;
    debian12-amd64|debian12-arm64)
      printf '%s\t%s\t%s\n' "debian" "12" "${profile##*-}"
      ;;
    debian13-amd64|debian13-arm64)
      printf '%s\t%s\t%s\n' "debian" "13" "${profile##*-}"
      ;;
    *)
      echo "Unsupported trial profile: $profile" >&2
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

  "$ROOT_DIR/scripts/build-protected-artifact.sh" \
    --client "$CLIENT" \
    --license-repo "$LICENSE_REPO" \
    --commit "$COMMIT" \
    --channel "$CHANNEL" \
    --target-profile "$profile" \
    --build-nif >&2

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

  local public_rel="trial/${os_id}-${version_id}/${arch}/latest"
  local public_dir="$STAGE_DIR/$public_rel"
  local public_url="$PUBLIC_BASE_URL/$public_rel"
  mkdir -p "$public_dir"

  local artifact_name
  artifact_name="$(python3 - "$artifact_dir/artifact.json" <<'PY'
import json
import sys
from pathlib import Path

contract = json.loads(Path(sys.argv[1]).read_text())
print(((contract.get("files") or {}).get("artifact") or {}).get("path") or "")
PY
)"
  if [[ -z "$artifact_name" || ! -f "$artifact_dir/$artifact_name" ]]; then
    echo "Artifact tarball declared in $artifact_dir/artifact.json is missing" >&2
    exit 1
  fi

  install -m 0644 "$artifact_dir/$artifact_name" "$public_dir/$artifact_name"
  install -m 0644 "$artifact_dir/sha256.txt" "$public_dir/sha256.txt"

  python3 - \
    "$artifact_dir/artifact.json" \
    "$artifact_dir/manifest.json" \
    "$public_dir/artifact.json" \
    "$public_dir/manifest.json" \
    "$INDEX_ITEMS" \
    "$profile" \
    "$os_id" \
    "$version_id" \
    "$arch" \
    "$public_url/artifact.json" <<'PY'
import json
import sys
from pathlib import Path

contract_in, manifest_in, contract_out, manifest_out, index_items, profile, os_id, version_id, arch, artifact_json_url = sys.argv[1:11]

contract = json.loads(Path(contract_in).read_text())
manifest = json.loads(Path(manifest_in).read_text())
license_meta = contract.get("license") or {}
public_key = license_meta.get("publicKey")

contract["license"] = {
    "publicKey": public_key,
    "schema": license_meta.get("schema"),
    "activation": "trial-license-server",
}

manifest.pop("license", None)
manifest.pop("reusedNifArtifact", None)

builder = manifest.get("builder")
if isinstance(builder, dict):
    builder.pop("cacheVolumes", None)
    native = builder.get("native")
    if isinstance(native, dict):
        native.pop("cacheVolumes", None)
        native.pop("artifact", None)

Path(contract_out).write_text(json.dumps(contract, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
Path(manifest_out).write_text(json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n")

files = contract.get("files") or {}
artifact = files.get("artifact") or {}
target = contract.get("target") or {}
item = {
    "profile": profile,
    "os": os_id,
    "version": version_id,
    "arch": arch,
    "distribution": target.get("distribution"),
    "includeErts": target.get("includeErts"),
    "otp": target.get("otp"),
    "erts": target.get("erts"),
    "buildId": contract.get("buildId"),
    "channel": contract.get("channel"),
    "sourceCommit": ((contract.get("source") or {}).get("commit")),
    "sourceCommitDate": ((contract.get("source") or {}).get("commitDate")),
    "artifact": artifact.get("path"),
    "artifactSha256": artifact.get("sha256"),
    "artifactBytes": artifact.get("bytes"),
    "artifactJsonUrl": artifact_json_url,
}

with open(index_items, "a", encoding="utf-8") as handle:
    handle.write(json.dumps(item, ensure_ascii=False, sort_keys=True) + "\n")
PY

  cat > "$public_dir/README.md" <<EOF
# SesameDVR trial artifact

Profile: $profile
Artifact: $artifact_name
Contract: artifact.json
EOF

  if [[ "$profile" == "ubuntu24-amd64" ]]; then
    mkdir -p "$STAGE_DIR/trial/linux-amd64/latest"
    cp -a "$public_dir/." "$STAGE_DIR/trial/linux-amd64/latest/"
  fi
}

finalize_index() {
  install -m 0755 "$ROOT_DIR/scripts/bootstrap-trial-install.sh" "$STAGE_DIR/bootstrap-trial-install.sh"
  install -m 0755 "$ROOT_DIR/scripts/install-protected-artifact.sh" "$STAGE_DIR/install-protected-artifact.sh"
  install -m 0755 "$ROOT_DIR/scripts/sesame-dvr-update.sh" "$STAGE_DIR/sesame-dvr-update.sh"
  install -m 0755 "$ROOT_DIR/scripts/sesame-dvr-license.sh" "$STAGE_DIR/sesame-dvr-license.sh"
  install -m 0755 "$ROOT_DIR/scripts/sesame-dvr-support-diagnostics.sh" "$STAGE_DIR/sesame-dvr-support-diagnostics.sh"

  python3 - "$INDEX_ITEMS" "$STAGE_DIR/trial/index.json" "$PUBLIC_BASE_URL" <<'PY'
import datetime as dt
import json
import sys
from pathlib import Path

items_path, out_path, public_base_url = sys.argv[1:4]
items = []
if Path(items_path).exists():
    with open(items_path, encoding="utf-8") as handle:
        items = [json.loads(line) for line in handle if line.strip()]

items.sort(key=lambda item: (item["os"], item["version"], item["arch"]))
index = {
    "schema": "sesame-dvr-trial-artifact-index-v1",
    "generatedAt": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
    "installerUrl": f"{public_base_url}/install-protected-artifact.sh",
    "bootstrapUrl": f"{public_base_url}/bootstrap-trial-install.sh",
    "updaterUrl": f"{public_base_url}/sesame-dvr-update.sh",
    "licenseHelperUrl": f"{public_base_url}/sesame-dvr-license.sh",
    "supportDiagnosticsUrl": f"{public_base_url}/sesame-dvr-support-diagnostics.sh",
    "artifacts": items,
}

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
      if [ -d \"\$tmp/trial\" ]; then
        find \"\$tmp/trial\" -type d -name latest -print |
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
      chmod 0755 '$REMOTE_ROOT/bootstrap-trial-install.sh' '$REMOTE_ROOT/install-protected-artifact.sh' '$REMOTE_ROOT/sesame-dvr-update.sh'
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

echo "Published trial artifact matrix:"
for artifact_dir in "${BUILT_DIRS[@]}"; do
  echo "  $artifact_dir"
done
echo "Public index: $PUBLIC_BASE_URL/trial/index.json"
