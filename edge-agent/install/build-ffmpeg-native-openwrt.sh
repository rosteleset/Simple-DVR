#!/usr/bin/env sh
set -eu

FFMPEG_VERSION="${FFMPEG_VERSION:-6.1.4}"
BUILD_DIR="${BUILD_DIR:-/root/sesame-ffmpeg-native-build}"
PREFIX="${PREFIX:-/opt/sesame-ffmpeg-native}"
JOBS="${JOBS:-2}"
KEEP_BUILD_DIR="${KEEP_BUILD_DIR:-0}"
KEEP_BUILD_DEPS="${KEEP_BUILD_DEPS:-0}"
TARBALL="ffmpeg-${FFMPEG_VERSION}.tar.xz"
SOURCE_DIR="ffmpeg-${FFMPEG_VERSION}"
URL="https://ffmpeg.org/releases/${TARBALL}"
BUILD_DEPS=".sesame-ffmpeg-native-build-deps"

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
	apk add --virtual "${BUILD_DEPS}" gcc make binutils perl curl xz tar gzip coreutils-install srt-dev
else
	echo "apk is required on OpenWrt/FriendlyWrt target" >&2
	exit 1
fi

rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}" "${PREFIX}"
cd "${BUILD_DIR}"
curl -L --fail "${URL}" -o "${TARBALL}"
tar -xf "${TARBALL}"
cd "${SOURCE_DIR}"

./configure \
	--prefix="${PREFIX}" \
	--disable-doc \
	--disable-debug \
	--disable-autodetect \
	--disable-everything \
	--disable-programs \
	--disable-static \
	--enable-shared \
	--disable-avdevice \
	--disable-avfilter \
	--disable-swresample \
	--disable-swscale \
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
	--enable-parser=h264 \
	--enable-parser=hevc \
	--enable-parser=aac \
	--enable-parser=mpegaudio \
	--enable-bsf=h264_mp4toannexb \
	--enable-bsf=hevc_mp4toannexb \
	--enable-bsf=aac_adtstoasc \
	--enable-bsf=setts

make -j"${JOBS}"
make install

SHIM_DIR="${PREFIX}/lib/cgo-shims"
mkdir -p "${SHIM_DIR}"
printf 'INPUT(-lc)\n' >"${SHIM_DIR}/libpthread.so"
printf 'INPUT(-lc)\n' >"${SHIM_DIR}/libresolv.so"

cat <<EOF

Installed native FFmpeg headers/libs into ${PREFIX}

Build SesameDVR Edge Agent native runner with:
  export CGO_ENABLED=1
  export CGO_CFLAGS="-I${PREFIX}/include"
  export CGO_LDFLAGS="-L${PREFIX}/lib/cgo-shims -L${PREFIX}/lib -Wl,-rpath,${PREFIX}/lib"
  go build -tags ffmpeg_native -o bin/sesame-dvr-edge-agent ./cmd/sesame-dvr-edge-agent

Runtime requires the same shared libs:
  export LD_LIBRARY_PATH="${PREFIX}/lib:\${LD_LIBRARY_PATH:-}"
EOF
