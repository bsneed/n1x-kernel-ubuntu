# SPDX-License-Identifier: GPL-2.0-only
# Helpers for scripts/build.sh and scripts/nvidia-dkms.sh: Canonical's source package and base
# config, the checkout's commit, and the NVIDIA DKMS package templates. Sourced, not run;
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
# which adds Canonical's debian/, debian.master/ and their changes to the kernel), then put
# right by Canonical's reconstruct script, as their debian/rules clean does before a build.
unpack_source() {
	[[ ! -e $2 ]] || { printf '%s exists\n' "$2" >&2; return 1; }
	dpkg-source --no-copy -x "$1" "$2" >/dev/null || { printf 'dpkg-source -x %s failed\n' "$1" >&2; return 1; }
	[[ -f $2/Makefile ]] || { printf '%s has no Makefile after dpkg-source -x\n' "$2" >&2; return 1; }
	reconstruct "$2"
}

# reconstruct TREE: runs $DEBIAN/reconstruct (DEBIAN from TREE/debian/debian.env) in TREE. A
# format 1.0 diff carries neither file modes, symlinks nor deletions; Canonical's script puts
# them back (it is what makes debian/scripts/sign-module executable: without that, the kernel's
# modules_install skips signing every module, silently). Fails if the tree has no such script.
reconstruct() {
	local env=$1/debian/debian.env dir
	dir=$(sed -n 's/^DEBIAN=//p' "$env" 2>/dev/null)
	[[ -n $dir && -f $1/$dir/reconstruct ]] ||
		{ printf '%s names no reconstruct script (%s)\n' "$env" "${dir:-no DEBIAN=}" >&2; return 1; }
	(cd "$1" && bash "$dir/reconstruct") || { printf '%s/%s/reconstruct failed\n' "$1" "$dir" >&2; return 1; }
}

# deb_has DEB PATH: true if the package DEB has the file PATH (/boot/vmlinuz-...). Reads the
# whole listing (grep -q would stop early, and dpkg-deb then dies of SIGPIPE under pipefail).
deb_has() {
	dpkg-deb -c "$1" | awk -v p=".$2" '$6 == p { found = 1 } END { exit !found }'
}

# module_tail FILE: the last 28 bytes of the module FILE (.ko, or .ko.zst, .ko.xz or .ko.gz
# decompressed, as modules_install signs before it compresses), NULs dropped (bash can't hold
# them, and the signature's marker has none). Fails if FILE can't be read or decompressed.
module_tail() {
	local -a st
	case $1 in
	*.zst) zstd -dcq -- "$1" ;;
	*.xz) xz -dc -- "$1" ;;
	*.gz) gzip -dc -- "$1" ;;
	*) cat -- "$1" ;;
	esac 2>/dev/null | tail -c 28 | tr -d '\0'
	st=("${PIPESTATUS[@]}")
	[[ ${st[0]} -eq 0 ]]
}

# unsigned_modules DIR: the modules (*.ko, *.ko.zst, *.ko.xz, *.ko.gz) under DIR without a
# module signature, one per line, except those in drivers/staging, which Canonical signs only
# when listed in its signature-inclusion file. Fails, saying why on stderr, if DIR has no other
# module (so nothing was checked) or a module can't be decompressed.
unsigned_modules() {
	local f t n=0 bad=0
	while IFS= read -r -d '' f; do
		n=$((n + 1))
		# The x keeps the marker's trailing newline through $(...).
		if ! t=$(module_tail "$f" && echo x); then
			printf 'cannot read or decompress %s\n' "$f" >&2
			bad=1
		elif [[ $t != $'~Module signature appended~\nx' ]]; then
			printf '%s\n' "$f"
		fi
	done < <(find "$1" \( -name '*.ko' -o -name '*.ko.zst' -o -name '*.ko.xz' -o -name '*.ko.gz' \) \
		! -path '*/drivers/staging/*' -print0)
	[[ $n -gt 0 ]] || { printf 'no modules (*.ko, *.ko.zst, *.ko.xz, *.ko.gz) outside drivers/staging under %s\n' "$1" >&2; return 1; }
	return "$bad"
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

# dkms_patches CONF KERNEL: the patches DKMS 3.2.2 applies, in order, when it builds dkms.conf
# CONF for KERNEL, one name (under the source's patches/) per line: each PATCH[i] whose
# PATCH_MATCH[i] is empty or matches KERNEL, i from 0 up to the number of PATCH entries, as
# DKMS's read_conf picks them. CONF is sourced in bash, as DKMS does. Fails if CONF is unreadable.
dkms_patches() {
	[[ -r $1 ]] || { echo "cannot read $1" >&2; return 1; }
	# shellcheck disable=SC2016 # expanded by the inner bash
	bash -c 'kernelver=$2 kernel_source_dir=/lib/modules/$2/build
		. "$1" >/dev/null 2>&1
		for ((i = 0; i < ${#PATCH[@]}; i++)); do
			if [[ ${PATCH[$i]} && (! ${PATCH_MATCH[$i]} || $kernelver =~ ${PATCH_MATCH[$i]}) ]]; then printf "%s\n" "${PATCH[$i]}"; fi
		done' _ "$1" "$2"
}
