#!/bin/bash
# Builds libmpv + shared FFmpeg for macOS arm64 and x86_64 (cross-compiled on
# the same host), then packages universal xcframeworks named as media_kit
# expects (Mpv, Avcodec, Avformat, Avutil, Avfilter, Swresample, Swscale).
# Third-party dependencies are linked statically. Requires Xcode command line
# tools and Homebrew meson, ninja, nasm and pkg-config.
#
# Usage: macos/build.sh <work dir> <output tarball>
set -euo pipefail
. "$(dirname "$0")/../scripts/lib.sh"

WORK=$(mkdir -p "$1" && cd "$1" && pwd)
OUT=$2
SRC=$WORK/src
JOBS=$(sysctl -n hw.ncpu)
export MACOSX_DEPLOYMENT_TARGET=$MACOS_DEPLOYMENT_TARGET

fetch_common_sources "$SRC"
fetch_font_sources "$SRC"

build_arch() {
	local arch=$1 family=$1
	[ "$arch" = arm64 ] && family=aarch64
	BUILD=$WORK/build-$arch
	PREFIX=$WORK/prefix-$arch
	rm -rf "$BUILD" "$PREFIX" && mkdir -p "$BUILD" "$PREFIX"
	export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
	unset PKG_CONFIG_PATH

	local flags="'-arch', '$arch', '-mmacosx-version-min=$MACOS_DEPLOYMENT_TARGET'"
	local cross=$BUILD/cross.txt
	cat >"$cross" <<EOF
[binaries]
c = ['clang', $flags]
cpp = ['clang++', $flags]
objc = ['clang', $flags]
objcpp = ['clang++', $flags]
ar = 'ar'
strip = 'strip'
pkg-config = 'pkg-config'
nasm = 'nasm'

[built-in options]
c_link_args = ['-Wl,-headerpad_max_install_names', '-Wl,-dead_strip_dylibs']
cpp_link_args = ['-Wl,-headerpad_max_install_names', '-Wl,-dead_strip_dylibs']
objc_link_args = ['-Wl,-headerpad_max_install_names', '-Wl,-dead_strip_dylibs']

[host_machine]
system = 'darwin'
cpu_family = '$family'
cpu = '$arch'
endian = 'little'
EOF
	local static=(--cross-file "$cross" --default-library=static)

	log "[$arch] dav1d"
	meson_install "$SRC/dav1d" "$BUILD/dav1d" "${static[@]}" -Denable_tools=false -Denable_tests=false
	pc_flatten "$PREFIX/lib/pkgconfig/dav1d.pc"
	log "[$arch] freetype"
	meson_install "$SRC/freetype" "$BUILD/freetype" "${static[@]}" \
		-Dharfbuzz=disabled -Dpng=disabled -Dbrotli=disabled -Dbzip2=disabled
	log "[$arch] fribidi"
	meson_install "$SRC/fribidi" "$BUILD/fribidi" "${static[@]}" -Ddocs=false -Dtests=false -Dbin=false
	log "[$arch] harfbuzz"
	meson_install "$SRC/harfbuzz" "$BUILD/harfbuzz" "${static[@]}" \
		-Dtests=disabled -Ddocs=disabled -Draster=disabled -Dvector=disabled -Dgpu=disabled \
		-Dsubset=disabled -Dglib=disabled -Dgobject=disabled -Dcairo=disabled -Dicu=disabled \
		-Dcoretext=disabled -Dfreetype=enabled
	log "[$arch] libass"
	meson_install "$SRC/libass" "$BUILD/libass" "${static[@]}" -Dcoretext=enabled -Dfontconfig=disabled
	pc_flatten "$PREFIX/lib/pkgconfig/libass.pc" "-lc++"

	log "[$arch] FFmpeg"
	local ffarch=$arch
	[ "$arch" = arm64 ] && ffarch=aarch64
	mkdir -p "$BUILD/ffmpeg"
	(cd "$BUILD/ffmpeg" && "$SRC/ffmpeg/configure" --prefix="$PREFIX" \
		"${FFMPEG_COMMON_ARGS[@]}" \
		--enable-cross-compile --target-os=darwin --arch="$ffarch" \
		--cc="clang -arch $arch" --cxx="clang++ -arch $arch" --pkg-config=pkg-config \
		--install-name-dir=@rpath \
		--enable-videotoolbox --enable-audiotoolbox --enable-securetransport --disable-vulkan \
		--extra-cflags="-mmacosx-version-min=$MACOS_DEPLOYMENT_TARGET -I$PREFIX/include" \
		--extra-ldflags="-mmacosx-version-min=$MACOS_DEPLOYMENT_TARGET -L$PREFIX/lib -Wl,-headerpad_max_install_names")
	make -C "$BUILD/ffmpeg" -j"$JOBS"
	make -C "$BUILD/ffmpeg" install
	"$REPO_ROOT/verify/check_static.sh" config "$BUILD/ffmpeg"

	log "[$arch] libplacebo"
	meson_install "$SRC/libplacebo" "$BUILD/libplacebo" "${static[@]}" \
		-Dvulkan=disabled -Dopengl=enabled -Dd3d11=disabled -Dglslang=disabled \
		-Dshaderc=disabled -Dlcms=disabled -Dunwind=disabled -Dxxhash=disabled \
		-Ddemos=false -Dtests=false
	pc_flatten "$PREFIX/lib/pkgconfig/libplacebo.pc" "-lc++"

	# mpv 0.42's Cocoa layer (needed for gl-cocoa and VideoToolbox GL interop)
	# is bridged through Swift; -target makes the Swift part match the arch.
	# Swift auto-links SDK libraries newer than the deployment target
	# (libhvf); weak-link it so libmpv still loads on macOS 12.
	local mpv_link="-Wl,-headerpad_max_install_names -Wl,-dead_strip_dylibs -Wl,-weak-lhvf"
	log "[$arch] mpv"
	meson_install "$SRC/mpv" "$BUILD/mpv" --cross-file "$cross" --default-library=shared \
		"${MPV_COMMON_ARGS[@]}" \
		-Dcocoa=enabled -Dgl=enabled -Dgl-cocoa=enabled -Dvideotoolbox-gl=enabled \
		-Dcoreaudio=enabled -Dvulkan=disabled -Dvideotoolbox-pl=disabled \
		-Dswift-build=enabled -Dswift-flags="-target $arch-apple-macos$MACOS_DEPLOYMENT_TARGET" \
		-Dmacos-cocoa-cb=disabled -Dmacos-media-player=disabled -Dmacos-touchbar=disabled \
		-Dc_link_args="$mpv_link" -Dobjc_link_args="$mpv_link"
}

build_arch arm64
build_arch x86_64

log "Packaging xcframeworks"
"$(dirname "$0")/package.sh" "$WORK" "$OUT"
