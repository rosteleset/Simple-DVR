#!/usr/bin/env bash
set -euo pipefail

RBT_HOST="${RBT_HOST:-openclaw@rbt.sesameware.com}"
REMOTE_DIR="${REMOTE_DIR:-/opt/sesame-dvr}"
REMOTE_CONFIG_PATH="${REMOTE_CONFIG_PATH:-$REMOTE_DIR/config.json}"
SERVICE="${SERVICE:-sesame-dvr}"
PORT="${PORT:-3000}"
LICENSE_PATH="${LICENSE_PATH:-$REMOTE_DIR/unprotected-license-disabled.json}"
BUILD_TMP_DIR="${BUILD_TMP_DIR:-/var/dvr/tmp}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ "${SESAME_DVR_ENABLE_UNPROTECTED_RBT_DEPLOY:-0}" != "1" ]]; then
  cat >&2 <<'EOF'
deploy-rbt-unprotected.sh is an internal legacy source-build helper.
It is disabled by default so it cannot be used as a protected production deploy path.
Set SESAME_DVR_ENABLE_UNPROTECTED_RBT_DEPLOY=1 only for an explicitly approved lab run.
EOF
  exit 2
fi

echo "Deploying unprotected test build to ${RBT_HOST}:${REMOTE_DIR}"

"$ROOT_DIR/scripts/write-version-info.sh"

rsync -az --delete \
  --exclude ".git/" \
  --exclude "_build/" \
  --exclude "deps/" \
  --exclude "native/sesame_dvr_native/target*/" \
  --exclude "native/ffmpeg_ingest_nif/target*/" \
  --exclude "priv/native/sesame_dvr_native.so" \
  --exclude "priv/native/ffmpeg_ingest_nif.so" \
  --exclude "cover/" \
  --exclude "doc/" \
  --exclude "config.json" \
  --exclude "license.json" \
  --exclude "*.tar" \
  --exclude "**/.segment_index.term" \
  --exclude "**/.segment_index.term.tmp" \
  "$ROOT_DIR/" \
  "$RBT_HOST:$REMOTE_DIR/"

ssh "$RBT_HOST" \
  "REMOTE_DIR=$(printf '%q' "$REMOTE_DIR") REMOTE_CONFIG_PATH=$(printf '%q' "$REMOTE_CONFIG_PATH") SERVICE=$(printf '%q' "$SERVICE") PORT=$(printf '%q' "$PORT") LICENSE_PATH=$(printf '%q' "$LICENSE_PATH") BUILD_TMP_DIR=$(printf '%q' "$BUILD_TMP_DIR") bash -s" <<'REMOTE'
set -euo pipefail

cd "$REMOTE_DIR"

if [ ! -f "$REMOTE_CONFIG_PATH" ]; then
  echo "Missing remote config: $REMOTE_CONFIG_PATH" >&2
  echo "Create it on rbt first, or set REMOTE_CONFIG_PATH to the existing config file." >&2
  exit 2
fi

if ! sudo -n true 2>/dev/null; then
  echo "Remote sudo requires a password. Run the systemd override/restart manually on rbt." >&2
  exit 3
fi

export MIX_ENV=prod
export TMPDIR="${BUILD_TMP_DIR}"
if [ -d "${HOME:-}/.cargo/bin" ]; then
  PATH="${HOME}/.cargo/bin:$PATH"
  export PATH
fi
mkdir -p "$TMPDIR"

if ! [ -w "$TMPDIR" ]; then
  echo "Build temp dir is not writable: $TMPDIR" >&2
  exit 4
fi

compatible_native_nif() {
  local file_path="$1"
  local description

  if [ ! -f "$file_path" ]; then
    return 1
  fi

  description="$(file -b "$file_path" 2>/dev/null || true)"

  case "$(uname -s):$(uname -m)" in
    Linux:x86_64)
      [[ "$description" == *"ELF 64-bit"* && "$description" == *"x86-64"* && "$description" == *"shared object"* ]]
      ;;
    Linux:aarch64|Linux:arm64)
      [[ "$description" == *"ELF 64-bit"* && "$description" == *"ARM aarch64"* && "$description" == *"shared object"* ]]
      ;;
    Linux:*)
      [[ "$description" == *"ELF"* && "$description" == *"shared object"* ]]
      ;;
    *)
      [ -f "$file_path" ]
      ;;
  esac
}

if [ -f priv/native/sesame_dvr_native.so ] && ! compatible_native_nif priv/native/sesame_dvr_native.so; then
  echo "Removing incompatible priv/native/sesame_dvr_native.so: $(file -b priv/native/sesame_dvr_native.so || true)"
  rm -f priv/native/sesame_dvr_native.so
fi

if [ -f priv/native/ffmpeg_ingest_nif.so ] && ! compatible_native_nif priv/native/ffmpeg_ingest_nif.so; then
  echo "Removing incompatible legacy priv/native/ffmpeg_ingest_nif.so: $(file -b priv/native/ffmpeg_ingest_nif.so || true)"
  rm -f priv/native/ffmpeg_ingest_nif.so
fi

if [ ! -f priv/native/sesame_dvr_native.so ] && command -v cargo >/dev/null 2>&1; then
  TMP_DIR="$BUILD_TMP_DIR" scripts/build-sesame-dvr-native.sh
fi

if [ ! -f priv/native/sesame_dvr_native.so ]; then
  nif_candidate=""
  if [ -d "$REMOTE_DIR/_build/prod/rel" ]; then
    while IFS= read -r candidate; do
      if compatible_native_nif "$candidate"; then
        nif_candidate="$candidate"
        break
      fi
    done < <(find "$REMOTE_DIR/_build/prod/rel" \
      \( -path "*/lib/sesame_dvr-*/priv/native/sesame_dvr_native.so" \
      -o -path "*/lib/sesame_dvr-*/priv/native/ffmpeg_ingest_nif.so" \) \
      -type f -printf '%T@ %p\n' 2>/dev/null | sort -nr | cut -d' ' -f2- || true)
  fi

  if [ -n "$nif_candidate" ] && [ -f "$nif_candidate" ]; then
    mkdir -p priv/native
    cp "$nif_candidate" priv/native/sesame_dvr_native.so
    echo "Reused existing Linux sesame_dvr_native.so from $nif_candidate"
  fi
fi

if [ -f priv/native/sesame_dvr_native.so ]; then
  file priv/native/sesame_dvr_native.so || true
else
  echo "WARNING: priv/native/sesame_dvr_native.so is missing; ffmpeg_nif will fall back to ffmpeg CLI." >&2
fi

mix deps.get --only prod </dev/null
mix compile </dev/null
mix release --overwrite </dev/null

sudo -n mkdir -p "/etc/systemd/system/${SERVICE}.service.d"
sudo -n rm -f \
  "/etc/systemd/system/${SERVICE}.service.d/10-unprotected-rbt.conf" \
  "/etc/systemd/system/${SERVICE}.service.d/99-unprotected-rbt.conf"
override="$(mktemp)"
{
  printf '%s\n' "[Service]"
  printf 'Environment=PORT=%s\n' "$PORT"
  printf 'Environment=SESAME_DVR_CONFIG_PATH=%s\n' "$REMOTE_CONFIG_PATH"
  printf '%s\n' 'Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"'
  printf 'Environment=SESAME_DVR_LICENSE_REQUIRED=false\n'
  printf 'Environment=SESAME_DVR_LICENSE_PATH=%s\n' "$LICENSE_PATH"
} > "$override"

sudo -n install -m 0644 "$override" "/etc/systemd/system/${SERVICE}.service.d/zz-unprotected-rbt.conf"
rm -f "$override"
sudo -n rm -f "$LICENSE_PATH"

sudo -n systemctl daemon-reload
sudo -n systemctl restart "$SERVICE"
sudo -n systemctl status "$SERVICE" --no-pager --lines=30
REMOTE
