#!/usr/bin/env bash
set -euo pipefail

SERVICE_NAME="sesame-dvr-edge-agent"
USER_NAME="sesame-edge"
BIN_PATH="/usr/local/bin/${SERVICE_NAME}"
CONFIG_DIR="/etc/${SERVICE_NAME}"
CONFIG_PATH="${CONFIG_DIR}/config.json"
STATE_DIR="/var/lib/${SERVICE_NAME}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SOURCE_BINARY="${ROOT_DIR}/bin/${SERVICE_NAME}"
AGENT_NAME="nanopi-edge-agent"
LISTEN="0.0.0.0:8080"
SERVER_URL=""
MAX_CONCURRENT_MEDIA="2"

usage() {
  cat <<EOF
Usage: sudo $0 [--binary /path/to/sesame-dvr-edge-agent]
              [--agent-name NAME] [--listen HOST:PORT] [--server-url URL]
              [--max-concurrent-media N]

Installs SesameDVR Edge Agent on Debian/Armbian ARM64 systems.
Bootstrap options are used only when ${CONFIG_PATH} does not exist yet.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --binary)
      SOURCE_BINARY="${2:-}"
      shift 2
      ;;
    --agent-name)
      AGENT_NAME="${2:-}"
      shift 2
      ;;
    --listen)
      LISTEN="${2:-}"
      shift 2
      ;;
    --server-url)
      SERVER_URL="${2:-}"
      shift 2
      ;;
    --max-concurrent-media)
      MAX_CONCURRENT_MEDIA="${2:-}"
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

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run as root" >&2
  exit 1
fi

ARCH="$(uname -m)"
case "${ARCH}" in
  aarch64|arm64) ;;
  *)
    echo "Warning: expected ARM64 NanoPi target, got ${ARCH}" >&2
    ;;
esac

if [[ ! "${MAX_CONCURRENT_MEDIA}" =~ ^[0-9]+$ ]]; then
  echo "Invalid --max-concurrent-media: ${MAX_CONCURRENT_MEDIA}" >&2
  exit 2
fi

json_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

if [[ ! -x "${SOURCE_BINARY}" ]]; then
  echo "Binary not found or not executable: ${SOURCE_BINARY}" >&2
  echo "Build on a machine with Go first, for example:" >&2
  echo "  cd ${ROOT_DIR} && GOOS=linux GOARCH=arm64 go build -o bin/${SERVICE_NAME} ./cmd/${SERVICE_NAME}" >&2
  exit 1
fi

if ! id -u "${USER_NAME}" >/dev/null 2>&1; then
  useradd --system --home "${STATE_DIR}" --shell /usr/sbin/nologin "${USER_NAME}"
fi

install -d -m 0750 -o "${USER_NAME}" -g "${USER_NAME}" "${CONFIG_DIR}" "${STATE_DIR}"
install -m 0755 -o root -g root "${SOURCE_BINARY}" "${BIN_PATH}"
install -m 0644 -o root -g root "${SCRIPT_DIR}/${SERVICE_NAME}.service" "/etc/systemd/system/${SERVICE_NAME}.service"

if [[ ! -f "${CONFIG_PATH}" ]]; then
  AGENT_NAME_JSON="$(json_escape "${AGENT_NAME}")"
  LISTEN_JSON="$(json_escape "${LISTEN}")"
  SERVER_URL_JSON="$(json_escape "${SERVER_URL}")"
  tmp_config="$(mktemp)"
  cat > "${tmp_config}" <<JSON
{
  "agentName": "${AGENT_NAME_JSON}",
  "listen": "${LISTEN_JSON}",
  "serverUrl": "${SERVER_URL_JSON}",
  "controlUrl": "",
  "agentId": "",
  "agentSecret": "",
  "mediaRunner": "ffmpeg_process",
  "ffmpegPath": "ffmpeg",
  "snapshotFfmpegPath": "",
  "maxConcurrentMedia": ${MAX_CONCURRENT_MEDIA},
  "cameras": []
}
JSON
  install -m 0600 -o "${USER_NAME}" -g "${USER_NAME}" "${tmp_config}" "${CONFIG_PATH}"
  rm -f "${tmp_config}"
elif [[ "${AGENT_NAME}" != "nanopi-edge-agent" || "${LISTEN}" != "0.0.0.0:8080" || -n "${SERVER_URL}" || "${MAX_CONCURRENT_MEDIA}" != "2" ]]; then
  echo "Config already exists, bootstrap flags were not applied: ${CONFIG_PATH}" >&2
fi

systemctl daemon-reload
systemctl enable "${SERVICE_NAME}.service"
systemctl restart "${SERVICE_NAME}.service"
systemctl --no-pager --full status "${SERVICE_NAME}.service"

echo
echo "Local UI: http://<nanopi-lan-ip>:8080"
echo "Config: ${CONFIG_PATH}"
