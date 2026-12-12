#!/bin/bash
# Builds libmpv + shared FFmpeg for Linux (x86_64 or aarch64, native) into a
# relocatable prefix. Run inside ubuntu:22.04 (glibc 2.35 baseline) after
# linux/install-deps.sh.
#
# Usage: linux/build.sh <work dir> <output tarball>
set -euo pipefail
. "$(dirname "$0")/../scripts/lib.sh"

WORK=$(mkdir -p "$1" && cd "$1" && pwd)
OUT=$2
SRC=$WORK/src
BUILD=$WORK/build
PREFIX=$WORK/prefix
STAGE=$WORK/stage/sentorr-media-libs
JOBS=$(nproc)
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export CFLAGS="-O2 -fPIC" CXXFLAGS="-O2 -fPIC"

fetch_common_sources "$SRC"
git_fetch "$SRC/nv-codec-headers" https://github.com/FFmpeg/nv-codec-headers.git \
	"$NV_CODEC_HEADERS_TAG" "$NV_CODEC_HEADERS_COMMIT"
tar_fetch "$SRC/mbedtls" \
	"https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-$MBEDTLS_VERSION/mbedtls-$MBEDTLS_VERSION.tar.bz2"
tar_fetch "$SRC/libdrm" "https://dri.freedesktop.org/libdrm/libdrm-$LIBDRM_VERSION.tar.xz"
rm -rf "$BUILD" "$PREFIX" && mkdir -p "$BUILD" "$PREFIX"

log "dav1d"
meson_install "$SRC/dav1d" "$BUILD/dav1d" --default-library=static \
	-Denable_tools=false -Denable_tests=false
pc_flatten "$PREFIX/lib/pkgconfig/dav1d.pc"

log "mbedtls"
(cd "$SRC/mbedtls" &&
	python3 scripts/config.py set MBEDTLS_THREADING_C &&
	python3 scripts/config.py set MBEDTLS_THREADING_PTHREAD)
cmake -S "$SRC/mbedtls" -B "$BUILD/mbedtls" -G Ninja -DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_INSTALL_LIBDIR=lib \
	-DCMAKE_POSITION_INDEPENDENT_CODE=ON -DENABLE_PROGRAMS=OFF -DENABLE_TESTING=OFF \
	-DMBEDTLS_FATAL_WARNINGS=OFF
cmake --build "$BUILD/mbedtls" && cmake --install "$BUILD/mbedtls"

log "libdrm (headers for mpv's dmabuf GL interop; not linked)"
meson_install "$SRC/libdrm" "$BUILD/libdrm" -Dintel=disabled -Dradeon=disabled \
	-Damdgpu=disabled -Dnouveau=disabled -Dvmwgfx=disabled -Dtests=false \
	-Dman-pages=disabled -Dvalgrind=disabled -Dcairo-tests=disabled

log "nv-codec-headers"
make -C "$SRC/nv-codec-headers" PREFIX="$PREFIX" install

log "libass"
meson_install "$SRC/libass" "$BUILD/libass" --default-library=static -Dfontconfig=enabled
pc_flatten "$PREFIX/lib/pkgconfig/libass.pc"

log "FFmpeg"
mkdir -p "$BUILD/ffmpeg"
(cd "$BUILD/ffmpeg" && "$SRC/ffmpeg/configure" --prefix="$PREFIX" \
	"${FFMPEG_COMMON_ARGS[@]}" \
	--enable-mbedtls \
	--enable-vaapi --enable-vdpau --enable-ffnvcodec --enable-nvdec --enable-cuvid \
	--disable-vulkan \
	--extra-cflags="-I$PREFIX/include" --extra-ldflags="-L$PREFIX/lib")
make -C "$BUILD/ffmpeg" -j"$JOBS"
make -C "$BUILD/ffmpeg" install

log "libplacebo"
meson_install "$SRC/libplacebo" "$BUILD/libplacebo" --default-library=static \
	-Dvulkan=disabled -Dopengl=enabled -Dd3d11=disabled -Dglslang=disabled \
	-Dshaderc=disabled -Dlcms=disabled -Dunwind=disabled -Dxxhash=disabled \
	-Ddemos=false -Dtests=false
pc_flatten "$PREFIX/lib/pkgconfig/libplacebo.pc" "-lstdc++ -lm -ldl"

log "mpv"
meson_install "$SRC/mpv" "$BUILD/mpv" --default-library=shared \
	"${MPV_COMMON_ARGS[@]}" \
	-Dgl=enabled -Degl=enabled -Dx11=enabled -Dgl-x11=disabled \
	-Dvaapi=enabled -Dvaapi-x11=enabled -Dvdpau=enabled \
	-Dalsa=enabled -Dpulse=enabled -Dwayland=disabled -Dvulkan=disabled \
	-Dc_link_args="-Wl,--exclude-libs,ALL"

log "Staging"
rm -rf "$STAGE" && mkdir -p "$STAGE/lib/pkgconfig" "$STAGE/include"
for lib in mpv avcodec avformat avutil avfilter swresample swscale; do
	real=$(readlink -f "$PREFIX/lib/lib$lib.so")
	soname=$(readelf -d "$real" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p')
	cp "$real" "$STAGE/lib/$soname"
	ln -s "$soname" "$STAGE/lib/lib$lib.so"
	patchelf --set-rpath '$ORIGIN' "$STAGE/lib/$soname"
	strip --strip-unneeded "$STAGE/lib/$soname"
	pcname=$([ "$lib" = mpv ] && echo mpv || echo "lib$lib")
	cp "$PREFIX/lib/pkgconfig/$pcname.pc" "$STAGE/lib/pkgconfig/"
	pc_publish "$STAGE/lib/pkgconfig/$pcname.pc"
done
cp -r "$PREFIX/include/mpv" "$PREFIX"/include/libav* "$PREFIX"/include/libsw* "$STAGE/include/"
cp "$REPO_ROOT/LICENSE" "$STAGE/"
"$REPO_ROOT/scripts/write_build_info.sh" "linux-$(uname -m)" >"$STAGE/BUILD_INFO.txt"

log "Linked libraries"
for f in "$STAGE"/lib/*.so.*; do
	echo "$(basename "$f"): $(readelf -d "$f" | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | tr '\n' ' ')"
done

mkdir -p "$(dirname "$OUT")"
tar -C "$(dirname "$STAGE")" -czf "$OUT" "$(basename "$STAGE")"
log "Wrote $OUT"
