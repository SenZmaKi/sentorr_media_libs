#!/bin/bash
# Turns the per-arch prefixes from macos/build.sh into universal, ad-hoc signed
# xcframeworks with @rpath framework install names. Developer ID signing
# happens in Sentorr's app release.
#
# Usage: macos/package.sh <work dir> <output tarball>
set -euo pipefail
. "$(dirname "$0")/../scripts/lib.sh"

WORK=$(cd "$1" && pwd)
OUT=$2
FRAMEWORKS=$WORK/frameworks
STAGE=$WORK/stage/xcframeworks
LIBS=(mpv avcodec avformat avutil avfilter swresample swscale)
rm -rf "$FRAMEWORKS" "$WORK/stage" && mkdir -p "$FRAMEWORKS" "$STAGE"

framework_name() { echo "$(tr '[:lower:]' '[:upper:]' <<<"${1:0:1}")${1:1}"; }

for lib in "${LIBS[@]}"; do
	name=$(framework_name "$lib")
	dir=$FRAMEWORKS/$name.framework
	bin=$dir/Versions/A/$name
	mkdir -p "$dir/Versions/A/Resources"
	lipo -create "$(realpath "$WORK/prefix-arm64/lib/lib$lib.dylib")" \
		"$(realpath "$WORK/prefix-x86_64/lib/lib$lib.dylib")" -output "$bin"
	install_name_tool -id "@rpath/$name.framework/Versions/A/$name" "$bin"
	otool -L "$bin" | awk '$0 !~ /:$/ {print $1}' | sort -u | while read -r dep; do
		dep_lib=$(basename "$dep" | sed -nE 's/^lib(mpv|avcodec|avformat|avutil|avfilter|swresample|swscale)\..*dylib$/\1/p')
		[ -n "$dep_lib" ] && [ "$dep_lib" != "$lib" ] || continue
		dep_name=$(framework_name "$dep_lib")
		install_name_tool -change "$dep" "@rpath/$dep_name.framework/Versions/A/$dep_name" "$bin"
	done
	# Drop build-host rpaths (mpv's Swift link adds the toolchain's library dir).
	otool -l "$bin" | awk '$1 == "path" {print $2}' | sort -u | while read -r rpath; do
		case "$rpath" in /usr/lib/* | @*) ;; *) install_name_tool -delete_rpath "$rpath" "$bin" ;; esac
	done
	install_name_tool -add_rpath "@loader_path/../../.." "$bin"
	strip -x "$bin"
	cat >"$dir/Versions/A/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key><string>en</string>
	<key>CFBundleExecutable</key><string>$name</string>
	<key>CFBundleIdentifier</key><string>com.senzmaki.sentorr-media-libs.$name</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleName</key><string>$name</string>
	<key>CFBundlePackageType</key><string>FMWK</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>LSMinimumSystemVersion</key><string>$MACOS_DEPLOYMENT_TARGET</string>
</dict>
</plist>
PLIST
	ln -s A "$dir/Versions/Current"
	ln -s "Versions/Current/$name" "$dir/$name"
	ln -s Versions/Current/Resources "$dir/Resources"
	codesign --force --sign - "$dir"
done

log "Checking frameworks"
for lib in "${LIBS[@]}"; do
	name=$(framework_name "$lib")
	bin=$FRAMEWORKS/$name.framework/Versions/A/$name
	archs=$(lipo -archs "$bin")
	[[ "$archs" == *arm64* && "$archs" == *x86_64* ]] || die "$name is not universal ($archs)"
	echo "$name [$archs]:"
	otool -L "$bin" | awk '$0 !~ /:$/ {print "  " $1}' | sort -u
	if otool -l "$bin" | grep -v ':$' | grep -E "$WORK|/opt/homebrew|/usr/local|/Applications/|/Library/Developer"; then
		die "$name references a build-host path"
	fi
	if otool -l "$bin" | grep -A2 'cmd LC_LOAD_DYLIB$' | grep -q 'name /usr/lib/libhvf'; then
		die "$name hard-links libhvf.dylib, which macOS $MACOS_DEPLOYMENT_TARGET lacks"
	fi
	codesign --verify --strict "$FRAMEWORKS/$name.framework"
	xcodebuild -create-xcframework -framework "$FRAMEWORKS/$name.framework" \
		-output "$STAGE/$name.xcframework" >/dev/null
done
cp "$REPO_ROOT/LICENSE" "$STAGE/"
"$REPO_ROOT/scripts/write_build_info.sh" "macos-universal" >"$STAGE/BUILD_INFO.txt"

mkdir -p "$(dirname "$OUT")"
OUT=$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")
tar -C "$WORK/stage" -czf "$OUT" xcframeworks
log "Wrote $OUT"
