#!/usr/bin/env sh
set -eu

FFMPEG_VERSION="${FFMPEG_VERSION:-6.1.4}"
BUILD_DIR="${BUILD_DIR:-/root/sesame-ffmpeg-edge-build}"
OUTPUT_PATH="${OUTPUT_PATH:-/usr/bin/ffmpeg-edge}"
JOBS="${JOBS:-2}"
KEEP_BUILD_DIR="${KEEP_BUILD_DIR:-0}"
KEEP_BUILD_DEPS="${KEEP_BUILD_DEPS:-0}"
TARBALL="ffmpeg-${FFMPEG_VERSION}.tar.xz"
SOURCE_DIR="ffmpeg-${FFMPEG_VERSION}"
URL="https://ffmpeg.org/releases/${TARBALL}"
BUILD_DEPS=".sesame-ffmpeg-edge-build-deps"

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
	apk add --virtual "${BUILD_DEPS}" gcc make binutils perl curl xz tar gzip srt-dev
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
	--enable-protocol=rtmp \
	--enable-libsrt \
	--enable-protocol=srt \
	--enable-demuxer=rtsp \
	--enable-demuxer=rtp \
	--enable-demuxer=sdp \
	--enable-demuxer=flv \
	--enable-muxer=flv \
	--enable-muxer=mpegts \
	--enable-muxer=image2 \
	--enable-muxer=image2pipe \
	--enable-parser=h264 \
	--enable-parser=hevc \
	--enable-parser=aac \
	--enable-parser=mpegaudio \
	--enable-decoder=h264 \
	--enable-decoder=hevc \
	--enable-encoder=mjpeg \
	--enable-bsf=h264_mp4toannexb \
	--enable-bsf=hevc_mp4toannexb \
	--enable-bsf=aac_adtstoasc \
	--enable-bsf=setts \
	--enable-filter=null \
	--enable-filter=scale \
	--enable-swscale

make -j"${JOBS}" ffmpeg
strip ffmpeg || true
cp ffmpeg "${OUTPUT_PATH}"
chmod 0755 "${OUTPUT_PATH}"

BUILDCONF="$("${OUTPUT_PATH}" -hide_banner -buildconf 2>&1)"
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-protocol=rtmp'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-protocol=srt'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-demuxer=rtsp'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-muxer=flv'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-muxer=mpegts'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-parser=h264'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-parser=hevc'
"${OUTPUT_PATH}" -hide_banner -bsfs 2>/dev/null | grep '^setts$'

cat <<EOF

Installed ${OUTPUT_PATH}
Set edge-agent config:
  "ffmpegPath": "${OUTPUT_PATH}",
  "snapshotFfmpegPath": "${OUTPUT_PATH}"
EOF
