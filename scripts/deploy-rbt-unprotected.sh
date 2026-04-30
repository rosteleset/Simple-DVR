#!/usr/bin/env bash
set -euo pipefail

RBT_HOST="${RBT_HOST:-rbt}"
REMOTE_DIR="${REMOTE_DIR:-/opt/simple-dvr}"
REMOTE_CONFIG_PATH="${REMOTE_CONFIG_PATH:-$REMOTE_DIR/config.json}"
SERVICE="${SERVICE:-simple-dvr}"
PORT="${PORT:-3000}"
LICENSE_PATH="${LICENSE_PATH:-/var/lib/simple-dvr/unprotected-license-disabled.json}"
BUILD_TMP_DIR="${BUILD_TMP_DIR:-/var/dvr/tmp}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Deploying unprotected test build to ${RBT_HOST}:${REMOTE_DIR}"

rsync -az --delete \
  --exclude ".git/" \
  --exclude "_build/" \
  --exclude "deps/" \
  --exclude "cover/" \
  --exclude "doc/" \
  --exclude "config.json" \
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
mkdir -p "$TMPDIR"

if ! [ -w "$TMPDIR" ]; then
  echo "Build temp dir is not writable: $TMPDIR" >&2
  exit 4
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
  printf 'Environment=SIMPLE_MEDIA_SERVER_CONFIG_PATH=%s\n' "$REMOTE_CONFIG_PATH"
  printf 'Environment=SIMPLE_DVR_LICENSE_REQUIRED=false\n'
  printf 'Environment=SIMPLE_DVR_LICENSE_PATH=%s\n' "$LICENSE_PATH"
} > "$override"

sudo -n install -m 0644 "$override" "/etc/systemd/system/${SERVICE}.service.d/zz-unprotected-rbt.conf"
rm -f "$override"
sudo -n rm -f "$LICENSE_PATH"

sudo -n systemctl daemon-reload
sudo -n systemctl restart "$SERVICE"
sudo -n systemctl status "$SERVICE" --no-pager --lines=30
REMOTE
