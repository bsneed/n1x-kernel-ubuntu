# SPDX-License-Identifier: GPL-2.0-only
# Shared helpers for scripts/*.sh. Sourced, not run.
# shellcheck shell=bash

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

msg() { printf '==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die() {
	printf 'ERROR: %s\n' "$*" >&2
	exit 1
}

# need_arg $# OPTION: for option parsing, fail unless OPTION has a value after it.
need_arg() {
	[[ $1 -ge 2 ]] || die "$2 needs a value"
}

require_root() {
	[[ $EUID -eq 0 ]] || die "run as root (sudo bash $0)"
}

# Load the pinned inputs (KEY=value lines) from $1, default $REPO/sources. The keys of the
# parked NVIDIA DKMS package are checked by scripts/nvidia-dkms.sh, which alone uses them.
load_sources() {
	local file=${1:-$REPO/sources}
	[[ -r $file ]] || die "missing $file"
	# shellcheck source=/dev/null
	. "$file"
	local key
	for key in CANONICAL_POOL CANONICAL_VERSION CANONICAL_DSC CANONICAL_DSC_SHA256 \
		CANONICAL_ORIG CANONICAL_ORIG_SHA256 CANONICAL_DIFF CANONICAL_DIFF_SHA256 \
		BASE_CONFIG_URL BASE_CONFIG_SHA256 BASE_CONFIG_PATH BASE_CONFIG_FILE_SHA256 \
		N1X_REVISION NVIDIA_BRANCH; do
		[[ -n ${!key:-} ]] || die "$file does not set $key"
	done
}

# uname -r of our kernel: Canonical's package version and our revision,
# kernel_release 7.0.0-2027.28 1 -> 7.0.0-2027.28-n1x1. Canonical's own kernel of that upload is
# 7.0.0-2027-<flavour>; ours sorts above it in GRUB and below Canonical's next ABI (2028), see
# tests/t-grub-order.sh. Only X.Y.Z-ABI.UPLOAD versions are taken: a backport's "~" or a
# "+" suffix would need that order checked again.
kernel_release() {
	[[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+\.[0-9]+$ ]] ||
		die "unsupported Canonical version '$1' (want X.Y.Z-ABI.UPLOAD, e.g. 7.0.0-2027.28)"
	[[ $2 =~ ^[1-9][0-9]*$ ]] || die "unsupported N1X revision '$2' (want a positive integer)"
	printf '%s-n1x%s\n' "$1" "$2"
}

# True if $1 is one of our kernel releases: X.Y.Z-ABI.UPLOAD-n1xN on Canonical's kernel, or a
# kernel.org one of before (X.Y.Z-n1xN, up to 7.3.6-n1x10; is_legacy_n1x_release).
is_n1x_release() {
	[[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9]+\.[0-9]+)?-n1x[1-9][0-9]*$ ]]
}

# True if $1 is one of our kernel.org-based releases (7.3.6-n1x10 and before). GRUB sorts those
# above every 7.0 kernel, so one left installed would be GRUB's default.
is_legacy_n1x_release() {
	[[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+-n1x[1-9][0-9]*$ ]]
}

sha256_of() {
	if command -v sha256sum >/dev/null; then
		sha256sum "$1" | cut -d' ' -f1
	else
		shasum -a 256 "$1" | cut -d' ' -f1
	fi
}

# verify_sha256 FILE EXPECTED: fail unless FILE has that SHA-256.
verify_sha256() {
	local actual
	actual=$(sha256_of "$1")
	[[ $actual == "$2" ]] || die "checksum mismatch for $1: expected $2, got $actual"
}

# fetch URL SHA256 DEST: download once into DEST and verify it every time.
fetch() {
	local url=$1 sum=$2 dest=$3
	if [[ ! -f $dest ]]; then
		msg "Downloading $url"
		curl -fsSL --retry 3 --proto '=https' -o "$dest.part" "$url"
		mv "$dest.part" "$dest"
	fi
	verify_sha256 "$dest" "$sum"
}

# apply_patch TREE PATCH: apply PATCH (-p1) to TREE exactly as written: no fuzz, never a
# question, and a patch that is already applied fails. GNU patch's --batch alone assumes such
# a patch is reversed and reverts it with exit status 0, which would silently undo a fix that
# upstream has merged.
apply_patch() {
	patch -d "$1" -p1 --forward --batch --fuzz=0 --quiet <"$2"
}

# apply_patch_dir TREE DIR: apply_patch every DIR/*.patch to TREE in name order, printing
# "applied NAME" for each. A DIR without patches is fine. Fails at the first patch that does
# not apply, naming it on stderr, and on a missing DIR.
apply_patch_dir() {
	local p
	[[ -d $2 ]] || { printf 'no patch directory %s\n' "$2" >&2; return 1; }
	for p in "$2"/*.patch; do
		[[ -f $p ]] || continue
		apply_patch "$1" "$p" ||
			{ printf '%s does not apply (already applied upstream, or no longer fits)\n' "${p##*/}" >&2; return 1; }
		printf 'applied %s\n' "${p##*/}"
	done
}
