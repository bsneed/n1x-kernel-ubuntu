# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib.sh: release names, ./sources, checksums and downloads.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash

# --- release names ---------------------------------------------------------------------------
eq "release" 7.0.0-2027.28-n1x1 "$(kernel_release 7.0.0-2027.28 1)"
eq "release two digits" 7.0.0-2027.28-n1x12 "$(kernel_release 7.0.0-2027.28 12)"
eq "release of the next ABI" 7.0.0-2028.29-n1x1 "$(kernel_release 7.0.0-2028.29 1)"
eq "release of another kernel version" 7.1.0-1.1-n1x3 "$(kernel_release 7.1.0-1.1 3)"
for v in 7.3.6 7.3 7.0.0-2027 7.0.0-2027.28~26.04.1 7.0.0-2027.28+1 7.0.0-2027-nvidia-bos 7.0.0.1-2027.28 ""; do
	fails "release rejects Canonical version [$v]" kernel_release "$v" 1
done
eq "release says what it wants" "ERROR: unsupported Canonical version '7.3.6' (want X.Y.Z-ABI.UPLOAD, e.g. 7.0.0-2027.28)" \
	"$(kernel_release 7.3.6 1 2>&1)"
for r in 0 01 x -1 ""; do
	fails "release rejects revision [$r]" kernel_release 7.0.0-2027.28 "$r"
done
for k in 7.0.0-2027.28-n1x1 7.0.0-2027.28-n1x10 7.1.0-1.1-n1x2 7.3.6-n1x10 7.3.0-n1x1; do
	eq "$k is ours" 0 "$(is_n1x_release "$k"; echo $?)"
done
for k in 7.0.0-2027-nvidia-bos 7.0.0-2027-nvidia-bos-64k 7.0.0-1026-nvidia 7.0.0-44-generic \
	7.0.0-2027.28-n1x1-foo 7.0.0-2027.28-n1x0 7.0.0-2027-n1x1 n1x1 ""; do
	eq "$k is not ours" 1 "$(is_n1x_release "$k"; echo $?)"
done
for k in 7.3.6-n1x10 7.3.6-n1x9 7.3.0-n1x1; do
	eq "$k is a 7.3 one" 0 "$(is_legacy_n1x_release "$k"; echo $?)"
done
for k in 7.0.0-2027.28-n1x1 7.0.0-2027-nvidia-bos 7.3.6-n1x0; do
	eq "$k is not a 7.3 one" 1 "$(is_legacy_n1x_release "$k"; echo $?)"
done

# --- sources ---------------------------------------------------------------------------------
load_sources
eq "pinned release" "7.0.0-2027.28-n1x$N1X_REVISION" "$(kernel_release "$CANONICAL_VERSION" "$N1X_REVISION")"
eq "pinned release, revision 1 on 2027.28" 7.0.0-2027.28-n1x1 "$(kernel_release "$CANONICAL_VERSION" "$N1X_REVISION")"
eq "the pinned files are those of the pinned version" \
	"linux-nvidia-bos_7.0.0-2027.28.dsc linux-nvidia-bos_7.0.0-2027.28.diff.gz" "$CANONICAL_DSC $CANONICAL_DIFF"
eq "the base config is the pinned version's" 1 \
	"$([[ $BASE_CONFIG_URL == */linux-headers-7.0.0-2027-nvidia-bos_${CANONICAL_VERSION}_arm64.deb ]] && echo 1)"
for key in CANONICAL_DSC_SHA256 CANONICAL_ORIG_SHA256 CANONICAL_DIFF_SHA256 BASE_CONFIG_SHA256 BASE_CONFIG_FILE_SHA256 NVIDIA_SHA256; do
	eq "sources pins $key as a SHA-256" 1 "$([[ ${!key} =~ ^[0-9a-f]{64}$ ]] && echo 1)"
done
eq "the NVIDIA branch" 620 "$NVIDIA_BRANCH"
for key in CANONICAL_POOL CANONICAL_VERSION CANONICAL_DSC CANONICAL_DSC_SHA256 CANONICAL_ORIG \
	CANONICAL_ORIG_SHA256 CANONICAL_DIFF CANONICAL_DIFF_SHA256 BASE_CONFIG_URL BASE_CONFIG_SHA256 \
	BASE_CONFIG_PATH BASE_CONFIG_FILE_SHA256 N1X_REVISION NVIDIA_BRANCH NVIDIA_VERSION NVIDIA_URL \
	NVIDIA_SHA256 NVIDIA_N1X_REVISION; do
	grep -v "^$key=" sources >"$T/sources"
	# shellcheck disable=SC2016 # expanded by the inner bash
	eq "load_sources needs $key" "ERROR: $T/sources does not set $key" \
		"$(bash -c '. scripts/lib.sh; load_sources "$1"' _ "$T/sources" 2>&1)"
done
# Our NVIDIA package is built for the NVIDIA version of its branch, and its revision counts from 1.
eq "sources: NVIDIA_VERSION is of NVIDIA_BRANCH, NVIDIA_URL is its tarball" "$NVIDIA_BRANCH|NVIDIA-kernel-module-source-$NVIDIA_VERSION.tar.xz" \
	"${NVIDIA_VERSION%%.*}|${NVIDIA_URL##*/}"
eq "sources: NVIDIA_N1X_REVISION is a positive integer" yes "$([[ $NVIDIA_N1X_REVISION =~ ^[1-9][0-9]*$ ]] && echo yes)"
eq "sources has no Omarchy keys left" 0 "$(grep -c '^OMARCHY_\|^KERNEL_' sources)"
fails "load_sources needs the file" load_sources "$T/missing"

# --- checksums and downloads -----------------------------------------------------------------
printf 'x' >"$T/f"
X=2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881
fails "verify_sha256 mismatch" verify_sha256 "$T/f" 0000
eq "verify_sha256 match" ok "$(verify_sha256 "$T/f" "$X" && echo ok)"
fails "verify_sha256 of a missing file" verify_sha256 "$T/none" "$X"
# fetch with curl standing in: it logs its calls and writes "x" (or fails, or writes "y").
# shellcheck disable=SC2317,SC2329 # called by fetch (SC2317 for shellcheck before 0.10)
curl() { # curl ... -o DEST URL
	echo "curl $*" >>"$T/curl-log"
	[[ ! -f $T/curl-fails ]] || return 22
	local o
	while [[ $# -gt 1 ]]; do [[ $1 == -o ]] && o=$2; shift; done
	printf '%s' "$(cat "$T/curl-body")" >"$o"
}
mkdir -p "$T/dl"
: >"$T/curl-log"
printf x >"$T/curl-body"
eq "fetch downloads, verifies and keeps the file" "ok|x|1" \
	"$(fetch https://example.org/a/f "$X" "$T/dl/f" >/dev/null && echo ok)|$(cat "$T/dl/f")|$(grep -c 'https://example.org/a/f' "$T/curl-log")"
eq "fetch downloads with --proto =https only" 1 "$(grep -c -- "--proto =https -o $T/dl/f.part https://example.org/a/f" "$T/curl-log")"
eq "fetch downloads once" "ok|1" "$(fetch https://example.org/a/f "$X" "$T/dl/f" >/dev/null && echo ok)|$(grep -c . "$T/curl-log")"
printf y >"$T/dl/f"
fails "fetch verifies a file it has every time" fetch https://example.org/a/f "$X" "$T/dl/f"
eq "fetch names the file and both sums" 1 "$(fetch https://example.org/a/f "$X" "$T/dl/f" 2>&1 | grep -c "^ERROR: checksum mismatch for $T/dl/f: expected $X, got ")"
printf y >"$T/curl-body"
fails "fetch refuses a download with another sum" fetch https://example.org/a/g "$X" "$T/dl/g"
touch "$T/curl-fails"
fails "fetch fails when the download does" fetch https://example.org/a/h "$X" "$T/dl/h"
eq "a failed download leaves no file" "" "$(find "$T/dl" -name 'h*')"
rm -f "$T/curl-fails"
unset -f curl
unset X
