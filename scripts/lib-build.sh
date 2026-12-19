# SPDX-License-Identifier: GPL-2.0-only
# Helpers for scripts/build.sh and scripts/nvidia-dkms.sh: Canonical's source package and base
# config, the checkout's commit, and the (parked) DKMS package templates. Sourced, not run;
# tests/run.sh covers them.
# shellcheck shell=bash

# dsc_check DSC NAME SHA256 [NAME SHA256...]: fail, saying why, unless the Checksums-Sha256
# field of the Debian source control file DSC lists exactly these files with these SHA-256 sums
# (in any order). The pins in ./sources and the .dsc must agree; dpkg-source -x checks the files
# against the .dsc again.
dsc_check() {
	local dsc=$1 want got
	shift
	[[ -r $dsc ]] || { printf 'cannot read %s\n' "$dsc" >&2; return 1; }
	got=$(awk '/^Checksums-Sha256:/ { on = 1; next } on && /^ / { print $1, $3; next } { on = 0 }' "$dsc" | LC_ALL=C sort)
	want=$(while [[ $# -ge 2 ]]; do printf '%s %s\n' "$2" "$1"; shift 2; done | LC_ALL=C sort)
	[[ -n $got && $got == "$want" ]] || {
		printf '%s does not list the files sources pins.\n  it lists: %s\n  sources:  %s\n' "$dsc" \
			"$(paste -sd' ' <<<"${got:-(no Checksums-Sha256)}")" "$(paste -sd' ' <<<"$want")" >&2
		return 1
	}
}

# unpack_source DSC DEST: the source package DSC (with its files next to it) unpacked into DEST,
# which must not exist, as dpkg-source -x does it (format 1.0: the orig tarball, then the diff,
# which adds Canonical's debian/, debian.master/ and their changes to the kernel).
unpack_source() {
	[[ ! -e $2 ]] || { printf '%s exists\n' "$2" >&2; return 1; }
	dpkg-source --no-copy -x "$1" "$2" >/dev/null || { printf 'dpkg-source -x %s failed\n' "$1" >&2; return 1; }
	[[ -f $2/Makefile ]] || { printf '%s has no Makefile after dpkg-source -x\n' "$2" >&2; return 1; }
}

# base_config DEB PATH SHA256 OUT: the file PATH (e.g. the kernel config in a linux-headers
# .deb) copied out of DEB to OUT. Fails if it is not there or OUT does not have SHA256.
base_config() {
	dpkg-deb --fsys-tarfile "$1" | tar -xO "./$2" >"$4" 2>/dev/null ||
		{ printf '%s has no %s\n' "$1" "$2" >&2; return 1; }
	local actual
	actual=$(sha256_of "$4")
	[[ $actual == "$3" ]] || { printf 'checksum mismatch for %s in %s: expected %s, got %s\n' "$2" "$1" "$3" "$actual" >&2; return 1; }
}

# release_config RELEASE: the config line build.sh adds for RELEASE: /proc/version_signature
# names this build, not Canonical's (Canonical's own build sets it the same way, to
# "Ubuntu <version>-<flavour> <kernel version>").
release_config() {
	printf 'CONFIG_VERSION_SIGNATURE="n1x-kernel-ubuntu %s"\n' "$1"
}

# source_commit: the commit of this checkout, with "-dirty" if it has changes or untracked
# files. Fails outside a git checkout.
source_commit() {
	local head
	head=$(git -C "$REPO" rev-parse HEAD 2>/dev/null) || { echo "$REPO is not a git checkout" >&2; return 1; }
	if [[ -n $(git -C "$REPO" status --porcelain 2>/dev/null) ]]; then
		printf '%s-dirty\n' "$head"
	else
		printf '%s\n' "$head"
	fi
}

# dkms_subst FILE: FILE (nvidia-dkms/*) with @NVIDIA_VERSION@, @NVIDIA_BRANCH@, @DEB_VERSION@
# and @INSTALLED_SIZE@ filled in from NVIDIA_VERSION, BRANCH, DEB_VERSION and SIZE.
dkms_subst() {
	sed -e "s/@NVIDIA_VERSION@/$NVIDIA_VERSION/g" -e "s/@NVIDIA_BRANCH@/$BRANCH/g" \
		-e "s/@DEB_VERSION@/$DEB_VERSION/g" -e "s/@INSTALLED_SIZE@/${SIZE:-0}/g" "$1"
}
