#!/bin/bash
# Installs build dependencies inside an ubuntu:22.04 container (run as root).
# Runtime deps of the result (freetype, fribidi, harfbuzz, fontconfig, X11,
# libva, vdpau, ALSA, PulseAudio) come from the host system.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
	build-essential ca-certificates curl git pkg-config nasm cmake patchelf \
	python3 python3-pip xz-utils bzip2 file \
	libfreetype-dev libfribidi-dev libharfbuzz-dev libfontconfig-dev \
	libva-dev libvdpau-dev libegl-dev \
	libx11-dev libxext-dev libxss-dev libxpresent-dev libxrandr-dev \
	libasound2-dev libpulse-dev zlib1g-dev
pip3 install --no-cache-dir 'meson>=1.3,<2' ninja jinja2
