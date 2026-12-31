#!/bin/bash
# Static release gates for binaries that cannot run on the build host.
#
#   check_static.sh config <ffmpeg build dir>
#       Required decoders/filters are compiled in (codec_list.c, filter_list.c)
#       and spdif is the only muxer (muxer_list.c).
#   check_static.sh exports <nm> <library>...
#       Required FFI entry points are exported (one library set at a time).
#   check_static.sh android <readelf> <library>...
#       Every LOAD segment is 16 KB aligned and nothing needs libc++_shared.so.
#   check_static.sh windows <objdump> <dll>...
#       No compiler-runtime or stray third-party DLL imports.
set -euo pipefail

decoders=(truehd mlp pgssub dca eac3 libdav1d hevc)
vfilters=(scale yadif bwdif blackdetect)
afilters=(loudnorm silencedetect)
exports=(avformat_open_input av_guess_format avcodec_send_packet swr_convert sws_scale av_codec_iterate
	av_filter_iterate av_version_info mpv_create mpv_render_context_create)

status=0
mode=$1
fail() { echo "FAIL: $*"; status=1; }

case "$1" in
config)
	dir=$2
	for d in "${decoders[@]}"; do
		grep -q "&ff_${d}_decoder\b" "$dir/libavcodec/codec_list.c" || fail "decoder $d not enabled"
	done
	for f in "${vfilters[@]}"; do
		grep -q "&ff_vf_${f}\b" "$dir/libavfilter/filter_list.c" || fail "filter $f not enabled"
	done
	for f in "${afilters[@]}"; do
		grep -q "&ff_af_${f}\b" "$dir/libavfilter/filter_list.c" || fail "filter $f not enabled"
	done
	grep -q "_encoder" "$dir/libavcodec/codec_list.c" && fail "encoders are enabled"
	muxers=$(grep -o 'ff_[a-z0-9_]*_muxer' "$dir/libavformat/muxer_list.c" | tr '\n' ' ' || true)
	[ "$muxers" = "ff_spdif_muxer " ] || fail "expected only the spdif muxer, got: ${muxers:-none}"
	echo "$(grep -c '_decoder' "$dir/libavcodec/codec_list.c") decoders," \
		"$(grep -c '&ff_[av][fv]*_' "$dir/libavfilter/filter_list.c") filters," \
		"$(grep -c '_demuxer' "$dir/libavformat/demuxer_list.c") demuxers enabled"
	;;
exports)
	nm=$2
	shift 2
	# Versioned ELF exports print as name@@LIBAVFORMAT_NN.
	symbols=$("$nm" -D --defined-only "$@" | awk '{print $NF}' | sed 's/@.*//')
	for s in "${exports[@]}"; do
		grep -qx "$s" <<<"$symbols" || fail "$s not exported"
	done
	;;
android)
	readelf=$2
	shift 2
	for so in "$@"; do
		while read -r align; do
			[ $((16#${align#0x})) -ge 16384 ] || fail "$(basename "$so") has a LOAD segment aligned to $align"
		done < <("$readelf" -lW "$so" | awk '$1 == "LOAD" {print $NF}')
		"$readelf" -dW "$so" | grep -q 'NEEDED.*libc++_shared' && fail "$(basename "$so") needs libc++_shared.so"
		echo "$(basename "$so"): $("$readelf" -dW "$so" | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | tr '\n' ' ')"
	done
	;;
windows)
	objdump=$2
	shift 2
	for dll in "$@"; do
		imports=$("$objdump" -p "$dll" | sed -n 's/^ *DLL Name: *//p')
		echo "$(basename "$dll"): $(tr '\n' ' ' <<<"$imports")"
		while read -r imp; do
			lower=$(tr '[:upper:]' '[:lower:]' <<<"$imp")
			case "$lower" in
			libc++* | libunwind* | libwinpthread* | libgcc_s* | libstdc++* | libssp* | zlib1.dll)
				fail "$(basename "$dll") imports $imp" ;;
			libmpv-2.dll | av*.dll | sw*.dll) ;;
			lib*) fail "$(basename "$dll") imports unexpected $imp" ;;
			esac
		done <<<"$imports"
	done
	;;
*)
	echo "unknown check $1" >&2
	exit 2
	;;
esac

[ $status -eq 0 ] && echo "$mode checks passed"
exit $status
