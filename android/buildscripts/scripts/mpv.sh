#!/bin/bash -e

. ../../include/path.sh

build=_build$ndk_suffix

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf $build
	exit 0
else
	exit 255
fi

unset CC CXX # meson wants these unset

# Sentorr: libmpv only, no scripting or libcurl; keep the statically linked
# dependencies (libc++, libass, libplacebo) out of libmpv's exported symbols.
meson setup $build --cross-file "$prefix_dir"/crossfile.txt \
	--default-library shared \
	-Diconv=disabled -D{lua,javascript,libcurl,libavdevice}=disabled \
	-Dlibmpv=true -Dcplayer=false -Dgpl=true \
	-Dmanpage-build=disabled -Dc_link_args="$LDFLAGS -Wl,--exclude-libs,ALL"

ninja -C $build -j$cores
if [ -f $build/libmpv.a ]; then
	echo >&2 "Meson fucked up, forcing rebuild."
	$0 clean
	exec $0 build
fi
DESTDIR="$prefix_dir" ninja -C $build install
