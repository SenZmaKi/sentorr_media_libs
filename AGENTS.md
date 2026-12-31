# sentorr_media_libs

Builds Sentorr's libmpv + shared FFmpeg for every platform and forks media_kit's
`media_kit_libs_*` packages to consume them. See `README.md`.

- Pin everything. New upstream versions go in `versions.env` (tag and commit)
  and the README's version table in the same change; the scripts refuse clones
  that do not match the pinned commit.
- One FFmpeg major on every platform. Shared FFmpeg flags live in
  `FFMPEG_COMMON_ARGS` and mpv options in `MPV_COMMON_ARGS` (`scripts/lib.sh`);
  platform scripts add only platform-specific flags. Android's copy lives in the
  forked `android/buildscripts/scripts/*.sh`; keep it in step.
- GPL only: never `--enable-nonfree`. Keep decoders, parsers, demuxers and
  filters; no encoders, programs or avdevice, and no muxers except `spdif`
  (mpv's `audio-spdif` passthrough).
- Link third-party dependencies statically into the FFmpeg libraries and libmpv.
  Never bundle GPU driver libraries, libva or libdrm.
- Every release gate lives in `verify/` and runs in CI; add a gate with any new
  requirement.
- Forked packages keep upstream package names (for `dependency_overrides`) and
  their MIT license. After a release, run `scripts/update_packages.sh <tag>`.
- Iterate with `workflow_dispatch` runs; tag `vX.Y.Z` (or `vX.Y.Z-pre.N` for a
  prerelease) only after a green run.
- Keep scripts focused; shell is bash, formatted with tabs, checked with
  `shellcheck -S warning`.
- Commit messages are short and imperative (e.g. "Add Windows build"), with no
  co-author trailers.
