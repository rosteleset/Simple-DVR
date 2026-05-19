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
MEDIA_NO_PROGRESS_TIMEOUT_SEC="30"
OPEN_FIREWALL_LAN="no"

usage() {
	cat <<EOF
Usage: $0 [--binary /path/to/sesame-dvr-edge-agent] [--skip-ffmpeg]
          [--agent-name NAME] [--listen HOST:PORT] [--server-url URL]
          [--max-concurrent-media N]
          [--media-no-progress-timeout-sec N]
          [--open-firewall-lan]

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
		--media-no-progress-timeout-sec)
			MEDIA_NO_PROGRESS_TIMEOUT_SEC="${2:-}"
			shift 2
			;;
		--open-firewall-lan)
			OPEN_FIREWALL_LAN="yes"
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

case "${MEDIA_NO_PROGRESS_TIMEOUT_SEC}" in
	''|*[!0-9]*)
		echo "Invalid --media-no-progress-timeout-sec: ${MEDIA_NO_PROGRESS_TIMEOUT_SEC}" >&2
		exit 2
		;;
esac

json_escape() {
	printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

listen_port() {
	value="${1##*:}"
	value="${value%]}"
	case "${value}" in
		''|*[!0-9]*) return 1 ;;
		*) printf '%s\n' "${value}" ;;
	esac
}

open_firewall_lan() {
	port="$1"
	if ! command -v uci >/dev/null 2>&1 || [ ! -x /etc/init.d/firewall ]; then
		echo "Warning: --open-firewall-lan requested, but OpenWrt firewall tooling is unavailable" >&2
		return 0
	fi
	if uci show firewall 2>/dev/null | grep -q "name='Allow-SesameDVR-Edge-Agent'"; then
		return 0
	fi
	section="$(uci add firewall rule)"
	uci set "firewall.${section}.name=Allow-SesameDVR-Edge-Agent"
	uci set "firewall.${section}.src=lan"
	uci set "firewall.${section}.proto=tcp"
	uci set "firewall.${section}.dest_port=${port}"
	uci set "firewall.${section}.target=ACCEPT"
	uci commit firewall
	/etc/init.d/firewall reload || true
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
  "mediaNoProgressTimeoutSec": ${MEDIA_NO_PROGRESS_TIMEOUT_SEC},
  "cameras": []
}
JSON
	chmod 0600 "${CONFIG_PATH}"
elif [ "${AGENT_NAME}" != "nanopi-edge-agent" ] || [ "${LISTEN}" != "0.0.0.0:8080" ] || [ -n "${SERVER_URL}" ] || [ "${MAX_CONCURRENT_MEDIA}" != "2" ] || [ "${MEDIA_NO_PROGRESS_TIMEOUT_SEC}" != "30" ]; then
	echo "Config already exists, bootstrap flags were not applied: ${CONFIG_PATH}" >&2
fi

if [ "${OPEN_FIREWALL_LAN}" = "yes" ]; then
	if port="$(listen_port "${LISTEN}")"; then
		open_firewall_lan "${port}"
	else
		echo "Warning: could not derive TCP port from --listen ${LISTEN}; firewall rule not added" >&2
	fi
fi

"/etc/init.d/${SERVICE_NAME}" enable
"/etc/init.d/${SERVICE_NAME}" restart
"/etc/init.d/${SERVICE_NAME}" status || true

echo
echo "Local UI: http://<nanopi-lan-ip>:8080"
echo "Config: ${CONFIG_PATH}"
