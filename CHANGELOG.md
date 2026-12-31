# Changelog

## 0.1.0-pre.3

- Android: stop waiting for a MediaCodec decoder that has made no progress for
  3 seconds. This hung mpv, and any app thread calling it, permanently. mpv now
  falls back to software decoding.
- Android: finish playback when a decoder stops responding at the end of the
  stream.
- Include FFmpeg's `spdif` muxer so mpv's `audio-spdif` can pass surround audio
  through to a receiver.

## 0.1.0-pre.2

- Read OpenGL screenshots in one GPU operation for compatible frame layouts.
  This reduces playback stalls during screenshots and credits detection.
- Retain pixel-identical output, padded-row support and the per-row fallback
  for unsupported layouts.

## 0.1.0-pre.1

- First prerelease: mpv v0.42.0, FFmpeg n9.1 (shared), libplacebo v7.387.0,
  dav1d 1.5.5, libass 0.17.5, GPL.
- Windows x86_64 and arm64, macOS universal, Linux x86_64/aarch64,
  Android arm64-v8a/armeabi-v7a/x86_64.
- mpv carries one macOS build patch and reports `v0.42.0-1-g0c19abe42`.
- Forked `media_kit_libs_*` packages pointing at these releases.
