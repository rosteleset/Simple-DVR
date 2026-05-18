#!/usr/bin/env sh
set -eu

SERVICE_NAME="sesame-dvr-edge-agent"
BIN_PATH="/usr/bin/${SERVICE_NAME}"
CONFIG_DIR="/etc/${SERVICE_NAME}"
CONFIG_PATH="${CONFIG_DIR}/config.json"
STATE_DIR="/var/lib/${SERVICE_NAME}"
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
ROOT_DIR="$(CDPATH= cd -- "${SCRIPT_DIR}/.." && pwd)"
SOURCE_BINARY="${ROOT_DIR}/bin/${SERVICE_NAME}"
INSTALL_FFMPEG="yes"
AGENT_NAME="nanopi-edge-agent"
LISTEN="0.0.0.0:8080"
SERVER_URL=""
MAX_CONCURRENT_MEDIA="2"

usage() {
	cat <<EOF
Usage: $0 [--binary /path/to/sesame-dvr-edge-agent] [--skip-ffmpeg]
          [--agent-name NAME] [--listen HOST:PORT] [--server-url URL]
          [--max-concurrent-media N]

Installs SesameDVR Edge Agent on OpenWrt/FriendlyWrt using procd.
Bootstrap options are used only when ${CONFIG_PATH} does not exist yet.
EOF
}

while [ "$#" -gt 0 ]; do
	case "$1" in
		--binary)
			SOURCE_BINARY="${2:-}"
			shift 2
			;;
		--skip-ffmpeg)
			INSTALL_FFMPEG="no"
			shift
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

if [ "$(id -u)" != "0" ]; then
	echo "Run as root" >&2
	exit 1
fi

ARCH="$(uname -m)"
case "${ARCH}" in
	aarch64|arm64) ;;
	*) echo "Warning: expected ARM64 NanoPi target, got ${ARCH}" >&2 ;;
esac

case "${MAX_CONCURRENT_MEDIA}" in
	''|*[!0-9]*)
		echo "Invalid --max-concurrent-media: ${MAX_CONCURRENT_MEDIA}" >&2
		exit 2
		;;
esac

json_escape() {
	printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

agent_pids() {
	ps w | awk -v bin="${BIN_PATH}" '$0 ~ bin && $0 !~ /awk/ {print $1}'
}

wait_until_stopped() {
	i=0
	while [ "${i}" -lt 20 ]; do
		if [ -z "$(agent_pids)" ]; then
			return 0
		fi
		sleep 1
		i=$((i + 1))
	done

	echo "Service did not stop cleanly, terminating remaining agent process" >&2
	# shellcheck disable=SC2046
	kill $(agent_pids) 2>/dev/null || true
	sleep 1
	if [ -n "$(agent_pids)" ]; then
		# shellcheck disable=SC2046
		kill -9 $(agent_pids) 2>/dev/null || true
	fi
}

if [ ! -x "${SOURCE_BINARY}" ]; then
	echo "Binary not found or not executable: ${SOURCE_BINARY}" >&2
	exit 1
fi

if [ "${INSTALL_FFMPEG}" = "yes" ] && ! command -v ffmpeg >/dev/null 2>&1; then
	if command -v apk >/dev/null 2>&1; then
		apk add ffmpeg
	else
		echo "Warning: ffmpeg is not installed and apk is not available" >&2
	fi
fi

mkdir -p "${CONFIG_DIR}" "${STATE_DIR}"
chmod 0700 "${CONFIG_DIR}" "${STATE_DIR}"
if [ -x "/etc/init.d/${SERVICE_NAME}" ]; then
	"/etc/init.d/${SERVICE_NAME}" stop || true
	wait_until_stopped
fi
cp "${SOURCE_BINARY}" "${BIN_PATH}"
chmod 0755 "${BIN_PATH}"
cp "${SCRIPT_DIR}/${SERVICE_NAME}.openwrt.init" "/etc/init.d/${SERVICE_NAME}"
chmod 0755 "/etc/init.d/${SERVICE_NAME}"

if [ ! -f "${CONFIG_PATH}" ]; then
	AGENT_NAME_JSON="$(json_escape "${AGENT_NAME}")"
	LISTEN_JSON="$(json_escape "${LISTEN}")"
	SERVER_URL_JSON="$(json_escape "${SERVER_URL}")"
	cat > "${CONFIG_PATH}" <<JSON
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
	chmod 0600 "${CONFIG_PATH}"
elif [ "${AGENT_NAME}" != "nanopi-edge-agent" ] || [ "${LISTEN}" != "0.0.0.0:8080" ] || [ -n "${SERVER_URL}" ] || [ "${MAX_CONCURRENT_MEDIA}" != "2" ]; then
	echo "Config already exists, bootstrap flags were not applied: ${CONFIG_PATH}" >&2
fi

"/etc/init.d/${SERVICE_NAME}" enable
"/etc/init.d/${SERVICE_NAME}" restart
"/etc/init.d/${SERVICE_NAME}" status || true

echo
echo "Local UI: http://<nanopi-lan-ip>:8080"
echo "Config: ${CONFIG_PATH}"
