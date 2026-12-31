# sentorr_media_libs

Sentorr's own libmpv and FFmpeg builds for Windows, macOS, Linux and Android,
plus forks of media_kit's `media_kit_libs_*` Flutter packages that use them.

- One pinned version set on every platform, so Dart has one set of FFmpeg FFI
  bindings.
- FFmpeg ships as separate shared libraries (`avcodec`, `avformat`, `avutil`,
  `avfilter`, `swresample`, `swscale`), and libmpv links those exact copies, so
  Dart can load the same files libmpv uses.
- All decoders, parsers, demuxers and lavfi filters, plus platform hardware
  decoding, libass and libplacebo. No encoders, programs or avdevice,
  and no muxers except `spdif`, which mpv needs for `audio-spdif` passthrough.
- GPL builds: mpv `-Dgpl=true`, FFmpeg `--enable-gpl --enable-version3`, never
  nonfree.

## Versions

| Component | Version | Commit |
| --- | --- | --- |
| mpv | `v0.42.0` | `b0841e8c4d156b8403dc1876c4cbd9011eb583f3` |
| FFmpeg | `n9.1` | `74e4393595cf2b5857f0da925c4e0dd74ea306e5` |
| libplacebo | `v7.387.0` | `275f7dea27924cdd34ab2e6c20e448b6bc4fab65` |
| dav1d | `1.5.5` | `6c7bee685677fd997a431302be4fea8ea4017606` |
| libass | `0.17.5` | `4a05d8127f525943ebf45fdc6497c9e665947f0d` |
| nv-codec-headers | `n13.0.19.0` | `e844e5b26f46bb77479f063029595293aa8f812d` |
| mbedTLS (Linux, Android) | `3.6.8` | release tarball |
| FreeType / FriBidi / HarfBuzz (macOS, Windows, Android) | `2.15.0` / `1.0.18` / `15.2.0` | release tarballs |
| libiconv, zlib (Windows) | `1.19`, `1.3.1` | release tarballs |
| libdrm headers (Linux) | `2.4.124` | release tarball |
| llvm-mingw (Windows toolchain, UCRT) | `20261202` | release |
| Android NDK | `r30` (`30.0.16248370`) | |
| mpv-android buildscripts (forked) | | `2353421a51399e751780e90ef594dd72f781ef26` |
| media-kit-android-helper | | `42054e5d479f39ccbb0ae604862e2bcaf59b74c2` |

[`versions.env`](versions.env) is the source of truth; the build scripts fail if
a clone does not resolve to the pinned commit. Android's remaining dependencies
(fontconfig, libxml2, libunibreak) are pinned in
[`android/buildscripts/include/depinfo.sh`](android/buildscripts/include/depinfo.sh).

### Patches

[`patches/mpv/`](patches/mpv) holds source patches applied on top of the pinned
mpv tag (committed in the build tree with a fixed identity, so mpv reports a
deterministic `v0.42.0-<patch-count>-g<hash>` version):

- `0001-mac-build-view-without-vulkan.patch`: mpv 0.42.0's macOS view
  references the Vulkan-only `MetalLayer`; guard it so Cocoa/Swift builds
  without Vulkan.
- `0002-bulk-opengl-framebuffer-readback.patch`: read the full OpenGL
  framebuffer in one call when the destination layout permits it. This removes
  repeated GPU synchronization during screenshots and credits frame sampling.

[`patches/ffmpeg/`](patches/ffmpeg) is applied the same way, but only to
Android's FFmpeg; the desktop builds use the unmodified tag:

- `0001-mediacodec-stall-timeout.patch`: FFmpeg retries forever when a
  MediaCodec decoder neither takes input nor returns output, which blocks mpv's
  core thread and every API caller behind it. Return an error after 3 seconds
  without progress so mpv falls back to software decoding, and end the stream
  if the decoder stops while draining its last frames.

On macOS, Swift auto-links the SDK's `libhvf.dylib`; libmpv weak-links it so it
still loads on macOS 12.

## Release assets

Each `v*` tag publishes a GitHub release (`-pre` tags are prereleases) with
`SHA256SUMS.txt` and:

| Asset | Contents |
| --- | --- |
| `sentorr-media-libs-windows-x86_64.zip` | `libmpv-2.dll`, `libmpv.dll.a`, `av*-NN.dll`, `sw*-N.dll`, mpv headers flat in `include/` (as `media_kit_video` includes `<client.h>`), FFmpeg headers and import libraries |
| `sentorr-media-libs-macos-universal.tar.gz` | `xcframeworks/{Mpv,Avcodec,Avformat,Avutil,Avfilter,Swresample,Swscale}.xcframework`, arm64 + x86_64, macOS 12.0+, `@rpath/<Name>.framework/Versions/A/<Name>` install names, ad-hoc signed |
| `sentorr-media-libs-linux-{x86_64,aarch64}.tar.gz` | `sentorr-media-libs/` prefix: `lib/lib{mpv,av*,sw*}.so.N` with `$ORIGIN` RUNPATH, relocatable `lib/pkgconfig/*.pc`, headers |
| `sentorr-media-libs-android-{arm64-v8a,armeabi-v7a,x86_64}.jar` | `lib/<abi>/lib{mpv,avcodec,avformat,avutil,avfilter,swresample,swscale,mediakitandroidhelper}.so`, laid out like media_kit's `default-<abi>.jar` |

Every archive except the Android jars carries `LICENSE` and `BUILD_INFO.txt`
with the build-script commit and pinned versions.

Third-party libraries (dav1d, libass, libplacebo, FreeType, HarfBuzz, FriBidi,
mbedTLS, zlib, libiconv) are linked statically into the FFmpeg libraries and
libmpv, as are the compiler runtimes on Windows (libc++, libunwind,
winpthreads) and libc++ on Android (`c++_static`, matching libtorrent_dart).
Linux uses the host's FreeType, FriBidi, HarfBuzz, fontconfig, X11, libva,
VDPAU, ALSA and PulseAudio; GPU driver libraries are never bundled.

## Using from Sentorr

The forks in [`packages/`](packages) keep media_kit's package names, so the app
selects them with `dependency_overrides` (pin `ref` to a commit on `main` whose
packages point at the release you want):

```yaml
dependency_overrides:
  media_kit_libs_video:
    git:
      url: https://github.com/SenZmaKi/sentorr_media_libs.git
      path: packages/media_kit_libs_video
      ref: main
  media_kit_libs_windows_video:
    git:
      url: https://github.com/SenZmaKi/sentorr_media_libs.git
      path: packages/media_kit_libs_windows_video
      ref: main
  media_kit_libs_macos_video:
    git:
      url: https://github.com/SenZmaKi/sentorr_media_libs.git
      path: packages/media_kit_libs_macos_video
      ref: main
  media_kit_libs_android_video:
    git:
      url: https://github.com/SenZmaKi/sentorr_media_libs.git
      path: packages/media_kit_libs_android_video
      ref: main
  media_kit_libs_linux:
    git:
      url: https://github.com/SenZmaKi/sentorr_media_libs.git
      path: packages/media_kit_libs_linux
      ref: main
```

- **Windows:** the plugin downloads the zip into `${CMAKE_BINARY_DIR}/libmpv`
  (where `media_kit_video` links `libmpv.dll.a` and includes the headers) and
  bundles every DLL in it. ANGLE is unchanged from upstream.
- **macOS:** the podspec vendors the xcframeworks. Load FFmpeg from Dart through
  the bundled frameworks (`Avcodec.framework/Avcodec`, ...) so only one copy is
  loaded. Developer ID signing of the nested frameworks happens in Sentorr's
  release.
- **Android:** the plugin downloads the three ABI jars. libmpv uses the shared
  libavcodec, so media_kit initializes MediaCodec through
  `av_jni_set_java_vm`; no libmpv patch is needed.
- **Linux:** `media_kit_video` finds libmpv with `pkg-config mpv`. The forked
  `media_kit_libs_linux` downloads the prefix tarball during CMake configure,
  prepends its `lib/pkgconfig` to `PKG_CONFIG_PATH` for the rest of that
  configure run (it is configured before `media_kit_video`) and bundles the
  `.so` files into the app's `lib/`. To use a prefix you extracted yourself,
  set `SENTORR_MEDIA_LIBS_LINUX_PREFIX=/path/to/sentorr-media-libs` (or set
  `PKG_CONFIG_PATH=/path/to/sentorr-media-libs/lib/pkgconfig`) before
  `flutter build linux`. The AppImage step must make the media_kit_video plugin
  resolve `libmpv.so.2` from the bundle's `lib/` (for example
  `patchelf --set-rpath '$ORIGIN'` on the plugin library); the FFmpeg libraries
  already resolve each other through `$ORIGIN`.

After publishing a release, run `scripts/update_packages.sh <tag>` to point the
packages at its assets and checksums, then commit.

## Building

The [Build workflow](.github/workflows/build.yml) builds every target on
`workflow_dispatch` and on `v*` tags, runs the gates and, for tags, publishes
the release. Locally:

```shell
linux/install-deps.sh     # inside ubuntu:22.04, as root
linux/build.sh work dist/sentorr-media-libs-linux-$(uname -m).tar.gz

macos/build.sh work dist/sentorr-media-libs-macos-universal.tar.gz   # brew install meson ninja nasm pkgconf

windows/build.sh x86_64 work dist/sentorr-media-libs-windows-x86_64.zip  # on Linux; downloads llvm-mingw

android/build.sh arm64-v8a work dist/sentorr-media-libs-android-arm64-v8a.jar  # needs ANDROID_HOME
```

| Platform | Base | Approach |
| --- | --- | --- |
| Windows | mpv's own `ci/build-mingw64.sh` approach | Cross-build on Linux with prebuilt llvm-mingw (UCRT). The toolchain's runtime import libraries are removed so libc++, libunwind and winpthreads link statically. |
| macOS | Own scripts (dependency order modelled on IINA's deps-buildscripts, not copied) | Build arm64 natively and x86_64 cross on one runner, `lipo`, rewrite install names, xcframeworks. |
| Linux | Own script | `ubuntu:22.04` container (glibc 2.35 baseline) on native x86_64 and arm64 runners. |
| Android | Fork of [mpv-android](https://github.com/mpv-android/mpv-android)'s `buildscripts/` (MIT, see `android/buildscripts/LICENSE.mpv-android`) | Pinned sources, `--disable-avdevice`, no encoders, no muxers except `spdif`, libplacebo linked with `c++_static`, `--exclude-libs,ALL`. |

## Verification gates

CI fails when any of these fail:

- **Decoders and filters:** `truehd`, `mlp`, `pgssub`, `dca`, `eac3`,
  `libdav1d`, `hevc`; `scale`, `yadif`, `bwdif`, `loudnorm`, `blackdetect`,
  `silencedetect`. Checked at runtime through `av_codec_iterate`,
  `avcodec_find_decoder_by_name` and `avfilter_get_by_name`
  ([`verify/verify_libs.py`](verify/verify_libs.py), ctypes) on Linux, macOS
  (both slices when Rosetta is available) and Windows, and from FFmpeg's
  generated `codec_list.c`/`filter_list.c` on every platform
  ([`verify/check_static.sh`](verify/check_static.sh)).
- **Muxers:** `spdif` is present, and no other muxer is compiled in.
- **Exports and version:** `avformat_open_input`, `av_guess_format`, `avcodec_send_packet`,
  `swr_convert`, `sws_scale` (and others) are exported; FFmpeg reports the
  pinned version; libmpv initializes and reports the bundled FFmpeg.
- **Android:** every `.so` LOAD segment is 16 KB aligned, nothing needs
  `libc++_shared.so`, SONAMEs match file names, `av_jni_set_java_vm` is
  exported.
- **Windows:** no DLL imports `libc++`, `libunwind`, `libwinpthread`,
  `libgcc_s`, `libstdc++` or any other non-system DLL besides our own.
- **macOS:** universal binaries, `minos 12.0`, no build-host paths in load
  commands, valid ad-hoc signatures.

Run Sentorr's `tool/codec_lab` smoke check and `tool/player_native_smoke.dart`
on each platform before switching the app to a new release.

## Known limitations

- Linux: the glibc 2.35 baseline has no libdisplay-info and an old
  libwayland, so mpv is built without its DRM and Wayland backends. VAAPI and
  VDPAU decoding work, with zero-copy VAAPI interop through X11/EGL; under a
  Wayland session use the copy-back modes (`hwdec=vaapi-copy`, `auto-copy`).
- Windows arm64 is built best-effort and may be missing from a release.
- No iOS.

## License

GPL-3.0-or-later ([LICENSE](LICENSE)). The forked media_kit packages keep their
MIT license, and the forked mpv-android buildscripts keep theirs. A release's
corresponding source is this repository at the release tag plus the upstream
revisions listed above.
