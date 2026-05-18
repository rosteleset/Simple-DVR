#!/usr/bin/env sh
set -eu

FFMPEG_VERSION="${FFMPEG_VERSION:-6.1.4}"
BUILD_DIR="${BUILD_DIR:-/root/sesame-ffmpeg-snapshot-build}"
OUTPUT_PATH="${OUTPUT_PATH:-/usr/bin/ffmpeg-snapshot}"
JOBS="${JOBS:-2}"
KEEP_BUILD_DIR="${KEEP_BUILD_DIR:-0}"
KEEP_BUILD_DEPS="${KEEP_BUILD_DEPS:-0}"
TARBALL="ffmpeg-${FFMPEG_VERSION}.tar.xz"
SOURCE_DIR="ffmpeg-${FFMPEG_VERSION}"
URL="https://ffmpeg.org/releases/${TARBALL}"
BUILD_DEPS=".sesame-ffmpeg-snapshot-build-deps"

if [ "$(id -u)" != "0" ]; then
	echo "Run as root" >&2
	exit 1
fi

case "${JOBS}" in
	''|*[!0-9]*)
		echo "Invalid JOBS: ${JOBS}" >&2
		exit 2
		;;
esac

cleanup() {
	if [ "${KEEP_BUILD_DIR}" != "1" ]; then
		rm -rf "${BUILD_DIR}"
	fi
	if [ "${KEEP_BUILD_DEPS}" != "1" ] && command -v apk >/dev/null 2>&1; then
		apk del "${BUILD_DEPS}" >/dev/null 2>&1 || true
	fi
}
trap cleanup EXIT

if command -v apk >/dev/null 2>&1; then
	apk add --virtual "${BUILD_DEPS}" gcc make binutils perl curl xz tar gzip
else
	echo "apk is required on OpenWrt/FriendlyWrt target" >&2
	exit 1
fi

rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}"
cd "${BUILD_DIR}"
curl -L --fail "${URL}" -o "${TARBALL}"
tar -xf "${TARBALL}"
cd "${SOURCE_DIR}"

./configure \
	--prefix="${BUILD_DIR}/out" \
	--disable-doc \
	--disable-debug \
	--disable-autodetect \
	--disable-everything \
	--enable-ffmpeg \
	--disable-ffplay \
	--disable-ffprobe \
	--disable-shared \
	--enable-static \
	--disable-asm \
	--enable-network \
	--enable-protocol=file \
	--enable-protocol=pipe \
	--enable-protocol=tcp \
	--enable-protocol=udp \
	--enable-protocol=rtp \
	--enable-demuxer=rtsp \
	--enable-demuxer=rtp \
	--enable-decoder=h264 \
	--enable-parser=h264 \
	--enable-encoder=mjpeg \
	--enable-muxer=image2 \
	--enable-muxer=image2pipe \
	--enable-filter=null \
	--enable-filter=scale \
	--enable-swscale

make -j"${JOBS}" ffmpeg
strip ffmpeg || true
cp ffmpeg "${OUTPUT_PATH}"
chmod 0755 "${OUTPUT_PATH}"

"${OUTPUT_PATH}" -hide_banner -decoders | grep h264
"${OUTPUT_PATH}" -hide_banner -encoders | grep mjpeg
"${OUTPUT_PATH}" -hide_banner -formats | grep image2pipe

cat <<EOF

Installed ${OUTPUT_PATH}
Set edge-agent config:
  "snapshotFfmpegPath": "${OUTPUT_PATH}"
EOF
