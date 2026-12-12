#!/bin/bash
# Builds libmpv + shared FFmpeg for one Android ABI with the forked mpv-android
# buildscripts, adds media_kit's JNI helper and packages lib/<abi>/*.so into a
# jar laid out like media_kit's default-<abi>.jar.
# Requires ANDROID_HOME (for the NDK), meson, ninja, nasm, autotools, gperf.
#
# Usage: android/build.sh <arm64-v8a|armeabi-v7a|x86_64> <work dir> <output jar>
set -euo pipefail
. "$(dirname "$0")/../scripts/lib.sh"

ABI=$1
WORK=$(mkdir -p "$2" && cd "$2" && pwd)
OUT=$3
case "$ABI" in
arm64-v8a) ARCH=arm64 ;;
armeabi-v7a) ARCH=armv7l ;;
x86_64) ARCH=x86_64 ;;
*) die "unsupported ABI $ABI" ;;
esac
BS=$REPO_ROOT/android/buildscripts
. "$BS/include/depinfo.sh"

NDK=$BS/sdk/android-ndk-$v_ndk
if [ ! -e "$NDK" ]; then
	sdk_ndk=${ANDROID_HOME:?ANDROID_HOME must point to an Android SDK}/ndk/$v_ndk_n
	if [ ! -d "$sdk_ndk" ]; then
		log "Installing NDK $v_ndk_n"
		yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" "ndk;$v_ndk_n" >/dev/null
	fi
	mkdir -p "$BS/sdk"
	ln -s "$sdk_ndk" "$NDK"
fi
grep -qF "$v_ndk_n" "$NDK/source.properties" || die "NDK at $NDK is not $v_ndk_n"
LLVM=$(echo "$NDK"/toolchains/llvm/prebuilt/*/bin)

log "Fetching sources"
(cd "$BS" && WGET="wget -q" ./include/download-deps.sh)
log "Building mpv for $ABI"
(cd "$BS" && ./buildall.sh --arch "$ARCH" mpv)
PREFIX=$BS/prefix/$ARCH
"$REPO_ROOT/verify/check_static.sh" config "$BS/deps/ffmpeg/_build_$ARCH"

log "Building libmediakitandroidhelper"
HELPER=$WORK/media-kit-android-helper
git_fetch_commit "$HELPER" https://github.com/media-kit/media-kit-android-helper.git \
	"$MEDIA_KIT_ANDROID_HELPER_COMMIT"
cmake -S "$HELPER/app/src/main/cpp" -B "$WORK/helper-$ABI" -G Ninja \
	-DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
	-DANDROID_ABI="$ABI" -DANDROID_PLATFORM=android-23 -DANDROID_STL=c++_static \
	-DCMAKE_BUILD_TYPE=Release
cmake --build "$WORK/helper-$ABI"

log "Staging"
STAGE=$WORK/stage-$ABI
LIBDIR=$STAGE/lib/$ABI
rm -rf "$STAGE" && mkdir -p "$LIBDIR"
for lib in mpv avcodec avformat avutil avfilter swresample swscale; do
	cp "$(readlink -f "$PREFIX/lib/lib$lib.so")" "$LIBDIR/lib$lib.so"
done
cp "$WORK/helper-$ABI/libmediakitandroidhelper.so" "$LIBDIR/"
"$LLVM/llvm-strip" --strip-unneeded "$LIBDIR"/*.so

for so in "$LIBDIR"/*.so; do
	soname=$("$LLVM/llvm-readelf" -dW "$so" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p')
	[ "$soname" = "$(basename "$so")" ] || die "$(basename "$so") has SONAME '$soname'"
done
"$REPO_ROOT/verify/check_static.sh" android "$LLVM/llvm-readelf" "$LIBDIR"/*.so
"$REPO_ROOT/verify/check_static.sh" exports "$LLVM/llvm-nm" \
	"$LIBDIR"/lib{mpv,avcodec,avformat,avutil,avfilter,swresample,swscale}.so
"$LLVM/llvm-nm" -D --defined-only "$LIBDIR/libavcodec.so" | grep -qE ' av_jni_set_java_vm(@|$)' ||
	die "libavcodec.so does not export av_jni_set_java_vm"

mkdir -p "$(dirname "$OUT")"
OUT=$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")
rm -f "$OUT"
(cd "$STAGE" && zip -qr9 "$OUT" lib)
log "Wrote $OUT"
