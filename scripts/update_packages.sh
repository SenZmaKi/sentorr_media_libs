#!/bin/bash
# Points the forked media_kit_libs_* packages at a published release: rewrites
# the release tag and SHA-256 checksums from the release's SHA256SUMS.txt.
# Usage: scripts/update_packages.sh <tag>
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tag=$1
sums=$(gh release download "$tag" --repo SenZmaKi/sentorr_media_libs --pattern SHA256SUMS.txt --output -)
python3 - "$root/packages" "$tag" "$sums" <<'PY'
import re, sys
pkgs, tag, sums = sys.argv[1], sys.argv[2], sys.argv[3]
sha = {name: digest for digest, name in (line.split() for line in sums.strip().splitlines())}

def asset(name):
    if name not in sha:
        sys.exit(f"{name} missing from SHA256SUMS.txt")
    return sha[name]

def rewrite(path, subs):
    text = open(path).read()
    for pattern, value in subs:
        text, n = re.subn(pattern, lambda m: m.group(1) + value + m.group(2), text)
        if n != 1:
            sys.exit(f"{path}: expected one match for {pattern}, got {n}")
    open(path, "w").write(text)

rewrite(f"{pkgs}/media_kit_libs_windows_video/windows/CMakeLists.txt", [
    (r'(set\(SENTORR_MEDIA_LIBS_TAG ")[^"]*("\))', tag),
    (r'(set\(LIBMPV_SHA256 ")[^"]*("\))', asset("sentorr-media-libs-windows-x86_64.zip")),
])
rewrite(f"{pkgs}/media_kit_libs_linux/linux/CMakeLists.txt", [
    (r'(set\(SENTORR_MEDIA_LIBS_TAG ")[^"]*("\))', tag),
    (r'(set\(SENTORR_MEDIA_LIBS_SHA256_x86_64 ")[^"]*("\))', asset("sentorr-media-libs-linux-x86_64.tar.gz")),
    (r'(set\(SENTORR_MEDIA_LIBS_SHA256_aarch64 ")[^"]*("\))', asset("sentorr-media-libs-linux-aarch64.tar.gz")),
])
rewrite(f"{pkgs}/media_kit_libs_macos_video/macos/Makefile", [
    (r'(MPV_XCFRAMEWORKS_VERSION=)\S*()', tag),
    (r'(MPV_XCFRAMEWORKS_SHA256SUM=)\S*()', asset("sentorr-media-libs-macos-universal.tar.gz")),
])
rewrite(f"{pkgs}/media_kit_libs_android_video/android/build.gradle", [
    (r'(def sentorrMediaLibsTag = ")[^"]*(")', tag),
] + [
    (rf'("{abi}": ")[^"]*(")', asset(f"sentorr-media-libs-android-{abi}.jar"))
    for abi in ("arm64-v8a", "armeabi-v7a", "x86_64")
])
print(f"Packages now point at {tag}")
PY
