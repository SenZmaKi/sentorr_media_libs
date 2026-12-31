#!/bin/bash
# Shared helpers for the platform build scripts. Source after `set -euo pipefail`.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
. "$REPO_ROOT/versions.env"

log() { printf '\033[1;34m==> %s\033[0m\n' "$*" >&2; }
die() { printf '\033[1;31merror: %s\033[0m\n' "$*" >&2; exit 1; }

# git_fetch <dir> <url> <tag> <commit> [extra clone args...]
# Shallow-clones <tag> and fails unless HEAD is the pinned <commit>.
git_fetch() {
	local dir=$1 url=$2 tag=$3 commit=$4
	shift 4
	if [ ! -d "$dir/.git" ]; then
		log "Cloning $url@$tag"
		git -c advice.detachedHead=false clone --depth 1 --branch "$tag" "$@" "$url" "$dir"
	fi
	local pinned
	pinned=$(git -C "$dir" rev-parse "refs/tags/$tag^{commit}")
	[ "$pinned" = "$commit" ] || die "$tag in $dir is $pinned, expected $commit"
}

# apply_patches <dir> <name>: applies patches/<name>/*.patch once.
apply_patches() {
	local dir=$1 name=$2 patch
	for patch in "$REPO_ROOT/patches/$name"/*.patch; do
		[ -e "$patch" ] || continue
		if git -C "$dir" apply --reverse --check "$patch" 2>/dev/null; then
			continue
		fi
		log "Applying $(basename "$patch")"
		git -C "$dir" apply "$patch"
		# Commit with a fixed identity and date so the version string is
		# deterministic (e.g. v0.42.0-1-g<hash>) rather than "-dirty".
		GIT_AUTHOR_DATE=2000-01-01T00:00:00Z GIT_COMMITTER_DATE=2000-01-01T00:00:00Z \
			git -C "$dir" -c user.name=sentorr_media_libs -c user.email=noreply@invalid \
			commit -qam "sentorr: $(basename "$patch" .patch)"
	done
}

# git_fetch_commit <dir> <url> <commit>: for sources without release tags.
git_fetch_commit() {
	local dir=$1 url=$2 commit=$3
	if [ ! -d "$dir/.git" ]; then
		log "Fetching $url@$commit"
		git init -q "$dir"
		git -C "$dir" fetch -q --depth 1 "$url" "$commit"
		git -C "$dir" -c advice.detachedHead=false checkout -q FETCH_HEAD
	fi
	[ "$(git -C "$dir" rev-parse HEAD)" = "$commit" ] || die "$dir is not at $commit"
}

# tar_fetch <dir> <url>: downloads and extracts a release tarball into <dir>.
tar_fetch() {
	local dir=$1 url=$2
	[ -d "$dir" ] && return 0
	log "Downloading $url"
	local archive="$dir.download"
	curl -fsSL --retry 5 --retry-all-errors -o "$archive" "$url"
	rm -rf "$dir.tmp" && mkdir -p "$dir.tmp"
	tar -xf "$archive" -C "$dir.tmp" --strip-components=1
	rm -f "$archive"
	mv "$dir.tmp" "$dir"
}

# Fetches the sources shared by the desktop builds into $1.
fetch_common_sources() {
	local src=$1
	mkdir -p "$src"
	git_fetch "$src/ffmpeg" https://github.com/FFmpeg/FFmpeg.git "$FFMPEG_TAG" "$FFMPEG_COMMIT"
	git_fetch "$src/mpv" https://github.com/mpv-player/mpv.git "$MPV_TAG" "$MPV_COMMIT"
	apply_patches "$src/mpv" mpv
	git_fetch "$src/libplacebo" https://code.videolan.org/videolan/libplacebo.git \
		"$LIBPLACEBO_TAG" "$LIBPLACEBO_COMMIT" --recursive --shallow-submodules
	git_fetch "$src/dav1d" https://code.videolan.org/videolan/dav1d.git "$DAV1D_TAG" "$DAV1D_COMMIT"
	git_fetch "$src/libass" https://github.com/libass/libass.git "$LIBASS_TAG" "$LIBASS_COMMIT"
}

fetch_font_sources() {
	local src=$1
	tar_fetch "$src/freetype" "https://download.savannah.gnu.org/releases/freetype/freetype-$FREETYPE_VERSION.tar.xz"
	tar_fetch "$src/fribidi" "https://github.com/fribidi/fribidi/releases/download/v$FRIBIDI_VERSION/fribidi-$FRIBIDI_VERSION.tar.xz"
	tar_fetch "$src/harfbuzz" "https://github.com/harfbuzz/harfbuzz/releases/download/$HARFBUZZ_VERSION/harfbuzz-$HARFBUZZ_VERSION.tar.xz"
}

# FFmpeg configure flags shared by every platform: GPL (never nonfree),
# shared libraries, every decoder/parser/demuxer/filter, no encoders,
# programs or avdevice. spdif is the only muxer: mpv's audio-spdif passthrough
# writes through it.
FFMPEG_COMMON_ARGS=(
	--enable-gpl --enable-version3
	--enable-shared --disable-static --enable-pic
	--disable-programs --disable-doc
	--disable-avdevice --disable-indevs --disable-outdevs
	--disable-encoders --disable-muxers --enable-muxer=spdif
	--enable-libdav1d
)

# mpv meson options shared by every platform: libmpv only, GPL.
MPV_COMMON_ARGS=(
	-Dlibmpv=true -Dcplayer=false -Dgpl=true
	-Dlua=disabled -Djavascript=disabled -Dlibcurl=disabled -Dlibavdevice=disabled
	-Dmanpage-build=disabled -Dhtml-build=disabled -Dpdf-build=disabled
	-Dtests=false
)

# meson_install <src> <build> [meson args...]: release build installed into $PREFIX.
meson_install() {
	local src=$1 build=$2
	shift 2
	meson setup "$build" "$src" --prefix="$PREFIX" --libdir=lib \
		--buildtype=release --wrap-mode=nodownload "$@"
	ninja -C "$build"
	ninja -C "$build" install
}

# pc_flatten <pc>: folds private requirements into the public ones so
# consumers of a static library get its transitive link flags without
# `pkg-config --static`. Extra flags in $2 are appended to Libs.
pc_flatten() {
	local pc=$1 extra=${2:-}
	python3 - "$pc" "$extra" <<'PY'
import re, sys
path, extra = sys.argv[1], sys.argv[2]
lines = open(path).read().splitlines()
fields = {}
for line in lines:
    m = re.match(r'^(Libs|Libs\.private|Requires|Requires\.private):\s*(.*)$', line)
    if m:
        fields[m.group(1)] = m.group(2).strip()
out = []
for line in lines:
    if re.match(r'^(Libs\.private|Requires\.private):', line):
        continue
    if line.startswith('Libs:'):
        line = 'Libs: ' + ' '.join(x for x in (fields.get('Libs', ''), fields.get('Libs.private', ''), extra) if x)
    elif line.startswith('Requires:'):
        line = 'Requires: ' + ', '.join(x for x in (fields.get('Requires', ''), fields.get('Requires.private', '')) if x)
    out.append(line)
if 'Requires' not in fields and fields.get('Requires.private'):
    out.append('Requires: ' + fields['Requires.private'])
open(path, 'w').write('\n'.join(out) + '\n')
PY
}

# pc_publish <pc>: makes a shipped .pc file relocatable and drops private
# fields that only matter for static linking.
pc_publish() {
	local pc=$1
	sed -i.bak -e 's|^prefix=.*|prefix=${pcfiledir}/../..|' \
		-e '/^Requires\.private:/d' -e '/^Libs\.private:/d' "$pc"
	rm -f "$pc.bak"
}
