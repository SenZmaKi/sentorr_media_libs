#!/bin/bash
# Cross-builds libmpv + shared FFmpeg for Windows on Linux with llvm-mingw
# (UCRT). Third-party dependencies and the C++/unwind/pthread runtimes are
# linked statically, so the archive only contains libmpv-2.dll and the FFmpeg
# DLLs. Requires: curl git make cmake nasm pkg-config python3 meson ninja zip.
#
# Usage: windows/build.sh <x86_64|aarch64> <work dir> <output zip>
set -euo pipefail
. "$(dirname "$0")/../scripts/lib.sh"

ARCH=$1
WORK=$(mkdir -p "$2" && cd "$2" && pwd)
OUT=$3
TARGET=$ARCH-w64-mingw32
SRC=$WORK/src
BUILD=$WORK/build-$ARCH
PREFIX=$WORK/prefix-$ARCH
STAGE=$WORK/stage-$ARCH
TOOLCHAIN=$WORK/llvm-mingw
JOBS=$(nproc)

log "llvm-mingw $LLVM_MINGW_VERSION"
tar_fetch "$TOOLCHAIN" "https://github.com/mstorsjo/llvm-mingw/releases/download/$LLVM_MINGW_VERSION/llvm-mingw-$LLVM_MINGW_VERSION-ucrt-ubuntu-22.04-$(uname -m).tar.xz"
# Without the import libraries the linker can only pick the static runtimes,
# so no DLL ends up importing libc++/libunwind/libwinpthread.
rm -f "$TOOLCHAIN/$TARGET/lib/"{libc++,libunwind,libwinpthread,libpthread}.dll.a
export PATH="$TOOLCHAIN/bin:$PATH"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
unset PKG_CONFIG_PATH

fetch_common_sources "$SRC"
fetch_font_sources "$SRC"
git_fetch "$SRC/nv-codec-headers" https://github.com/FFmpeg/nv-codec-headers.git \
	"$NV_CODEC_HEADERS_TAG" "$NV_CODEC_HEADERS_COMMIT"
tar_fetch "$SRC/zlib" "https://github.com/madler/zlib/releases/download/v$ZLIB_VERSION/zlib-$ZLIB_VERSION.tar.xz"
tar_fetch "$SRC/libiconv" "https://ftp.gnu.org/pub/gnu/libiconv/libiconv-$LIBICONV_VERSION.tar.gz"

rm -rf "$BUILD" "$PREFIX" && mkdir -p "$BUILD" "$PREFIX/lib/pkgconfig" "$PREFIX/include"

CROSS=$BUILD/cross.txt
cat >"$CROSS" <<EOF
[binaries]
c = '$TARGET-clang'
cpp = '$TARGET-clang++'
ar = 'llvm-ar'
nm = 'llvm-nm'
strip = 'llvm-strip'
windres = '$TARGET-windres'
dlltool = 'llvm-dlltool'
pkg-config = 'pkg-config'
nasm = 'nasm'

[built-in options]
c_args = ['-I$PREFIX/include']
cpp_args = ['-I$PREFIX/include']
c_link_args = ['-L$PREFIX/lib']
cpp_link_args = ['-L$PREFIX/lib']

[host_machine]
system = 'windows'
cpu_family = '$ARCH'
cpu = '$ARCH'
endian = 'little'
EOF
STATIC=(--cross-file "$CROSS" --default-library=static)

log "ANGLE EGL headers"
for h in EGL/egl.h EGL/eglext.h EGL/eglext_angle.h EGL/eglplatform.h KHR/khrplatform.h; do
	mkdir -p "$PREFIX/include/$(dirname "$h")"
	curl -fsSL --retry 5 -o "$PREFIX/include/$h" \
		"https://raw.githubusercontent.com/google/angle/$ANGLE_COMMIT/include/$h"
done

log "zlib"
make -C "$SRC/zlib" -f win32/Makefile.gcc clean
make -C "$SRC/zlib" -f win32/Makefile.gcc -j"$JOBS" libz.a \
	CC="$TARGET-clang" AR=llvm-ar RC="$TARGET-windres" CFLAGS="-O2"
cp "$SRC/zlib/libz.a" "$PREFIX/lib/"
cp "$SRC/zlib/zlib.h" "$SRC/zlib/zconf.h" "$PREFIX/include/"
cat >"$PREFIX/lib/pkgconfig/zlib.pc" <<EOF
prefix=$PREFIX
Name: zlib
Description: zlib compression library
Version: $ZLIB_VERSION
Libs: -L\${prefix}/lib -lz
Cflags: -I\${prefix}/include
EOF

log "libiconv"
mkdir -p "$BUILD/libiconv"
(cd "$BUILD/libiconv" && "$SRC/libiconv/configure" --host="$TARGET" --prefix="$PREFIX" \
	--enable-static --disable-shared --disable-nls CC="$TARGET-clang" &&
	make -j"$JOBS" && make install)

log "dav1d"
meson_install "$SRC/dav1d" "$BUILD/dav1d" "${STATIC[@]}" -Denable_tools=false -Denable_tests=false
pc_flatten "$PREFIX/lib/pkgconfig/dav1d.pc"

log "freetype"
meson_install "$SRC/freetype" "$BUILD/freetype" "${STATIC[@]}" \
	-Dharfbuzz=disabled -Dpng=disabled -Dbrotli=disabled -Dbzip2=disabled
log "fribidi"
meson_install "$SRC/fribidi" "$BUILD/fribidi" "${STATIC[@]}" -Ddocs=false -Dtests=false -Dbin=false
log "harfbuzz"
meson_install "$SRC/harfbuzz" "$BUILD/harfbuzz" "${STATIC[@]}" \
	-Dtests=disabled -Ddocs=disabled -Draster=disabled -Dvector=disabled -Dgpu=disabled \
	-Dsubset=disabled -Dglib=disabled -Dgobject=disabled -Dcairo=disabled -Dicu=disabled \
	-Dfreetype=enabled
log "libass"
meson_install "$SRC/libass" "$BUILD/libass" "${STATIC[@]}" -Ddirectwrite=enabled -Dfontconfig=disabled
pc_flatten "$PREFIX/lib/pkgconfig/libass.pc" "-lc++ -lunwind"

log "nv-codec-headers"
make -C "$SRC/nv-codec-headers" PREFIX="$PREFIX" install

log "FFmpeg"
mkdir -p "$BUILD/ffmpeg"
(cd "$BUILD/ffmpeg" && "$SRC/ffmpeg/configure" --prefix="$PREFIX" \
	"${FFMPEG_COMMON_ARGS[@]}" \
	--target-os=mingw32 --arch="$ARCH" --enable-cross-compile --cross-prefix="$TARGET-" \
	--cc="$TARGET-clang" --cxx="$TARGET-clang++" --ar=llvm-ar --nm=llvm-nm \
	--ranlib=llvm-ranlib --strip=llvm-strip --pkg-config=pkg-config \
	--enable-schannel --enable-d3d11va --enable-dxva2 \
	--enable-ffnvcodec --enable-nvdec --enable-cuvid --disable-vulkan \
	--extra-cflags="-I$PREFIX/include" --extra-ldflags="-L$PREFIX/lib")
make -C "$BUILD/ffmpeg" -j"$JOBS"
make -C "$BUILD/ffmpeg" install
"$REPO_ROOT/verify/check_static.sh" config "$BUILD/ffmpeg"

log "libplacebo"
meson_install "$SRC/libplacebo" "$BUILD/libplacebo" "${STATIC[@]}" \
	-Dvulkan=disabled -Dopengl=enabled -Dd3d11=disabled -Dglslang=disabled \
	-Dshaderc=disabled -Dlcms=disabled -Dunwind=disabled -Dxxhash=disabled \
	-Ddemos=false -Dtests=false
pc_flatten "$PREFIX/lib/pkgconfig/libplacebo.pc" "-lc++ -lunwind"

log "mpv"
meson_install "$SRC/mpv" "$BUILD/mpv" --cross-file "$CROSS" --default-library=shared \
	"${MPV_COMMON_ARGS[@]}" \
	-Dgl=enabled -Degl-angle=enabled -Dd3d11=disabled -Dd3d-hwaccel=enabled \
	-Diconv=enabled -Dvulkan=disabled -Dshaderc=disabled -Dspirv-cross=disabled

log "Staging"
rm -rf "$STAGE" && mkdir -p "$STAGE/include" "$STAGE/lib"
cp "$PREFIX/bin/libmpv-2.dll" "$PREFIX"/bin/av*.dll "$PREFIX"/bin/sw*.dll "$STAGE/"
cp "$PREFIX/lib/libmpv.dll.a" "$STAGE/"
cp "$PREFIX"/lib/libav*.dll.a "$PREFIX"/lib/libsw*.dll.a "$STAGE/lib/"
llvm-strip --strip-unneeded "$STAGE"/*.dll
# media_kit_video includes <client.h>, so mpv's headers sit flat in include/.
cp "$PREFIX"/include/mpv/*.h "$STAGE/include/"
cp -r "$PREFIX"/include/libav* "$PREFIX"/include/libsw* "$STAGE/include/"
cp "$REPO_ROOT/LICENSE" "$STAGE/"
"$REPO_ROOT/scripts/write_build_info.sh" "windows-$ARCH" >"$STAGE/BUILD_INFO.txt"

"$REPO_ROOT/verify/check_static.sh" windows llvm-objdump "$STAGE"/*.dll

mkdir -p "$(dirname "$OUT")"
OUT=$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")
rm -f "$OUT"
(cd "$STAGE" && zip -qr9 "$OUT" .)
log "Wrote $OUT"
