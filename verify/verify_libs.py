#!/usr/bin/env python3
"""Runtime release gate: loads the built FFmpeg and libmpv with ctypes.

Checks that the required decoders and filters exist, that the FFI entry points
Sentorr needs are exported, that FFmpeg reports the pinned version, and that
libmpv initializes against the same FFmpeg copy.

Usage: verify_libs.py <platform: linux|macos|windows> <library dir> <ffmpeg tag>
  linux:   dir holds lib*.so.N files
  macos:   dir holds *.framework bundles side by side
  windows: dir holds *.dll files
"""

import ctypes
import glob
import os
import sys

REQUIRED_DECODERS = ["truehd", "mlp", "pgssub", "dca", "eac3", "libdav1d", "hevc"]
REQUIRED_FILTERS = ["scale", "yadif", "bwdif", "loudnorm", "blackdetect", "silencedetect"]
REQUIRED_EXPORTS = {
    "avformat": ["avformat_open_input", "avformat_find_stream_info", "av_read_frame", "av_guess_format"],
    "avcodec": ["avcodec_send_packet", "avcodec_receive_frame", "av_codec_iterate"],
    "swresample": ["swr_convert", "swr_alloc_set_opts2"],
    "swscale": ["sws_scale", "sws_getContext"],
    "avfilter": ["avfilter_graph_alloc", "av_filter_iterate"],
    "avutil": ["av_free", "av_frame_alloc", "av_version_info"],
}
LOAD_ORDER = ["avutil", "swresample", "swscale", "avcodec", "avformat", "avfilter", "mpv"]

failures = []


def fail(message):
    failures.append(message)
    print(f"FAIL: {message}")


def find_library(platform, directory, name):
    if platform == "linux":
        pattern = f"lib{name}.so.*"
    elif platform == "macos":
        framework = name.capitalize()
        path = os.path.join(directory, f"{framework}.framework", framework)
        return path if os.path.exists(path) else None
    else:
        pattern = "libmpv-2.dll" if name == "mpv" else f"{name}-*.dll"
    matches = sorted(glob.glob(os.path.join(directory, pattern)))
    return matches[0] if matches else None


def main():
    platform, directory, ffmpeg_tag = sys.argv[1], os.path.abspath(sys.argv[2]), sys.argv[3]
    if platform == "windows":
        os.add_dll_directory(directory)

    libs = {}
    for name in LOAD_ORDER:
        path = find_library(platform, directory, name)
        if not path:
            fail(f"lib{name} not found in {directory}")
            continue
        mode = getattr(ctypes, "RTLD_GLOBAL", 0)
        libs[name] = ctypes.CDLL(path, mode=mode)
        print(f"loaded {name}: {path}")
    if failures:
        return

    avutil, avcodec, avfilter = libs["avutil"], libs["avcodec"], libs["avfilter"]
    avutil.av_version_info.restype = ctypes.c_char_p
    version = avutil.av_version_info().decode()
    print(f"FFmpeg version: {version}")
    if version.lstrip("n") != ffmpeg_tag.lstrip("n"):
        fail(f"FFmpeg reports {version}, expected {ffmpeg_tag}")

    for lib, symbols in REQUIRED_EXPORTS.items():
        for symbol in symbols:
            if not hasattr(libs[lib], symbol):
                fail(f"{symbol} is not exported from lib{lib}")

    avcodec.av_codec_iterate.restype = ctypes.c_void_p
    avcodec.av_codec_is_decoder.argtypes = [ctypes.c_void_p]
    opaque = ctypes.c_void_p()
    decoders = 0
    while True:
        codec = avcodec.av_codec_iterate(ctypes.byref(opaque))
        if not codec:
            break
        decoders += avcodec.av_codec_is_decoder(codec) != 0
    avfilter.av_filter_iterate.restype = ctypes.c_void_p
    opaque = ctypes.c_void_p()
    filters = 0
    while avfilter.av_filter_iterate(ctypes.byref(opaque)):
        filters += 1
    print(f"{decoders} decoders, {filters} filters")

    avcodec.avcodec_find_decoder_by_name.restype = ctypes.c_void_p
    for name in REQUIRED_DECODERS:
        if not avcodec.avcodec_find_decoder_by_name(name.encode()):
            fail(f"decoder {name} missing")
    avfilter.avfilter_get_by_name.restype = ctypes.c_void_p
    for name in REQUIRED_FILTERS:
        if not avfilter.avfilter_get_by_name(name.encode()):
            fail(f"filter {name} missing")
    avcodec.avcodec_find_encoder_by_name.restype = ctypes.c_void_p
    if avcodec.avcodec_find_encoder_by_name(b"aac"):
        fail("encoders are enabled")
    # mpv's audio-spdif passthrough finds this muxer by name.
    avformat = libs["avformat"]
    avformat.av_guess_format.restype = ctypes.c_void_p
    avformat.av_guess_format.argtypes = [ctypes.c_char_p] * 3
    if not avformat.av_guess_format(b"spdif", None, None):
        fail("muxer spdif missing")

    mpv = libs["mpv"]
    mpv.mpv_client_api_version.restype = ctypes.c_ulong
    api = mpv.mpv_client_api_version()
    print(f"mpv client API {api >> 16}.{api & 0xFFFF}")
    mpv.mpv_create.restype = ctypes.c_void_p
    mpv.mpv_set_option_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
    mpv.mpv_initialize.argtypes = [ctypes.c_void_p]
    mpv.mpv_get_property_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    mpv.mpv_get_property_string.restype = ctypes.c_void_p
    mpv.mpv_free.argtypes = [ctypes.c_void_p]
    mpv.mpv_terminate_destroy.argtypes = [ctypes.c_void_p]
    handle = mpv.mpv_create()
    if not handle:
        fail("mpv_create failed")
        return
    for key in (b"vo", b"ao"):
        mpv.mpv_set_option_string(handle, key, b"null")
    if mpv.mpv_initialize(handle) < 0:
        fail("mpv_initialize failed")
    for prop in (b"mpv-version", b"ffmpeg-version"):
        value = mpv.mpv_get_property_string(handle, prop)
        text = ctypes.string_at(value).decode() if value else ""
        print(f"{prop.decode()}: {text}")
        if value:
            mpv.mpv_free(value)
        if prop == b"ffmpeg-version" and text != version:
            fail(f"libmpv runs against FFmpeg {text!r}, not the bundled {version!r}")
    mpv.mpv_terminate_destroy(handle)


if __name__ == "__main__":
    main()
    if failures:
        print(f"{len(failures)} check(s) failed")
        sys.exit(1)
    print("All runtime checks passed")
