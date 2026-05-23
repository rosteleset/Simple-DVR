#!/usr/bin/env sh
set -eu

FFMPEG_VERSION="${FFMPEG_VERSION:-6.1.4}"
SRT_VERSION="${SRT_VERSION:-1.5.4}"
BUILD_DIR="${BUILD_DIR:-/root/sesame-ffmpeg-edge-build}"
OUTPUT_PATH="${OUTPUT_PATH:-/usr/bin/ffmpeg-edge}"
JOBS="${JOBS:-2}"
KEEP_BUILD_DIR="${KEEP_BUILD_DIR:-0}"
KEEP_BUILD_DEPS="${KEEP_BUILD_DEPS:-0}"
TARBALL="ffmpeg-${FFMPEG_VERSION}.tar.xz"
SOURCE_DIR="ffmpeg-${FFMPEG_VERSION}"
URL="https://ffmpeg.org/releases/${TARBALL}"
SRT_TARBALL="srt-${SRT_VERSION}.tar.gz"
SRT_URL="https://github.com/Haivision/srt/archive/refs/tags/v${SRT_VERSION}.tar.gz"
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
	apk add srt
	apk add --virtual "${BUILD_DEPS}" gcc make binutils perl curl xz tar gzip pkgconf
	if ! command -v pkg-config >/dev/null 2>&1 && command -v pkgconf >/dev/null 2>&1; then
		ln -sf "$(command -v pkgconf)" /usr/bin/pkg-config
	fi
else
	echo "apk is required on OpenWrt/FriendlyWrt target" >&2
	exit 1
fi

rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}"
cd "${BUILD_DIR}"

if [ ! -f /usr/include/srt/srt.h ] || [ ! -f /usr/include/srt/version.h ] || [ ! -f /usr/lib/pkgconfig/srt.pc ] || [ ! -e /usr/lib/libsrt.so ]; then
	curl -L --fail "${SRT_URL}" -o "${SRT_TARBALL}"
	tar -xf "${SRT_TARBALL}"
	mkdir -p /usr/include/srt /usr/lib/pkgconfig
	cp "srt-${SRT_VERSION}"/srtcore/*.h /usr/include/srt/
	srt_major="${SRT_VERSION%%.*}"
	srt_rest="${SRT_VERSION#*.}"
	srt_minor="${srt_rest%%.*}"
	srt_patch="${srt_rest#*.}"
	srt_patch="${srt_patch%%[-+]*}"
	sed \
		-e "s/@SRT_VERSION_MAJOR@/${srt_major}/g" \
		-e "s/@SRT_VERSION_MINOR@/${srt_minor}/g" \
		-e "s/@SRT_VERSION_PATCH@/${srt_patch}/g" \
		-e "s/@SRT_VERSION@/${SRT_VERSION}/g" \
		-e '/#cmakedefine SRT_VERSION_BUILD/d' \
		"srt-${SRT_VERSION}/srtcore/version.h.in" >/usr/include/srt/version.h
	if [ ! -e /usr/lib/libsrt.so ]; then
		ln -sf libsrt.so.1.5 /usr/lib/libsrt.so
	fi
	cat >/usr/lib/pkgconfig/srt.pc <<SRTPC
prefix=/usr
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: srt
Description: Secure Reliable Transport
Version: ${SRT_VERSION}
Libs: -L\${libdir} -lsrt
Cflags: -I\${includedir}
SRTPC
fi

if [ -f /opt/sesame-srt/lib/pkgconfig/srt.pc ]; then
	export PKG_CONFIG_PATH="/opt/sesame-srt/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
fi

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
	--extra-ldflags="-Wl,-rpath,/opt/sesame-srt/lib" \
	--enable-avfilter \
	--enable-swresample \
	--enable-network \
	--enable-protocol=file \
	--enable-protocol=pipe \
	--enable-protocol=tcp \
	--enable-protocol=udp \
	--enable-protocol=rtp \
	--enable-protocol=rtmp \
	--enable-libsrt \
	--enable-protocol=libsrt \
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
	--enable-decoder=aac \
	--enable-decoder=pcm_alaw \
	--enable-decoder=pcm_mulaw \
	--enable-decoder=h264 \
	--enable-decoder=hevc \
	--enable-encoder=aac \
	--enable-encoder=mjpeg \
	--enable-bsf=h264_mp4toannexb \
	--enable-bsf=hevc_mp4toannexb \
	--enable-bsf=aac_adtstoasc \
	--enable-bsf=setts \
	--enable-filter=aformat \
	--enable-filter=anull \
	--enable-filter=aresample \
	--enable-filter=null \
	--enable-filter=scale \
	--enable-swscale

make -j"${JOBS}" ffmpeg
strip ffmpeg || true
cp ffmpeg "${OUTPUT_PATH}"
chmod 0755 "${OUTPUT_PATH}"

BUILDCONF="$("${OUTPUT_PATH}" -hide_banner -buildconf 2>&1)"
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-protocol=rtmp'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-protocol=libsrt'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-demuxer=rtsp'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-muxer=flv'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-muxer=mpegts'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-parser=h264'
printf '%s\n' "${BUILDCONF}" | grep -- '--enable-parser=hevc'
"${OUTPUT_PATH}" -hide_banner -encoders 2>/dev/null | grep ' aac'
"${OUTPUT_PATH}" -hide_banner -bsfs 2>/dev/null | grep '^setts$'

cat <<EOF

Installed ${OUTPUT_PATH}
Set edge-agent config:
  "ffmpegPath": "${OUTPUT_PATH}",
  "snapshotFfmpegPath": "${OUTPUT_PATH}"
EOF
