#!/bin/bash
# Prints the pinned source revisions for a release archive's BUILD_INFO.txt.
# Usage: scripts/write_build_info.sh <target>
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
echo "sentorr_media_libs build for $1"
echo "Build scripts: https://github.com/SenZmaKi/sentorr_media_libs/tree/$(git -C "$root" rev-parse HEAD 2>/dev/null || echo unknown)"
echo "License: GPL-3.0-or-later (mpv built with -Dgpl=true; FFmpeg with --enable-gpl --enable-version3)"
echo
grep -E '^[A-Z0-9_]+=' "$root/versions.env"
