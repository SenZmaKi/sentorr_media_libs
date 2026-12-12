#!/bin/bash -e

# Forked from mpv-android (see LICENSE.mpv-android). Library versions shared
# with the desktop builds come from the repository's versions.env.
. "$(dirname "${BASH_SOURCE[0]}")/../../../versions.env"

## Dependency versions
# Make sure to keep v_ndk and v_ndk_n in sync, both are listed on the NDK download page

v_sdk=11076708_latest
v_ndk=r30
v_ndk_n=30.0.16248370
v_sdk_platform=36
v_sdk_build_tools=36.0.0

v_unibreak=8.0.1
v_harfbuzz=15.2.0
v_fribidi=1.0.18
v_freetype=2.15.0
v_mbedtls=3.6.8
v_libxml2=2.15.4
v_fontconfig=2.18.4


## Dependency tree

dep_mbedtls=()
dep_dav1d=()
dep_libxml2=()
dep_ffmpeg=(mbedtls dav1d libxml2)
dep_freetype2=()
dep_fontconfig=(libxml2 freetype2)
dep_fribidi=()
dep_harfbuzz=()
dep_unibreak=()
dep_libass=(freetype2 fontconfig fribidi harfbuzz unibreak)
dep_libplacebo=()
dep_mpv=(ffmpeg libass libplacebo)


