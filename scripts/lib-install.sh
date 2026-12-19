# SPDX-License-Identifier: GPL-2.0-only
# Helpers for scripts/install.sh that read the system through dpkg, apt and mokutil.
# Sourced, not run. tests/run.sh covers them with stand-ins for those tools and fake roots.
# shellcheck shell=bash

DPKG_INFO=${DPKG_INFO:-/var/lib/dpkg/info}
BOOT_ROOT=${BOOT_ROOT:-/boot}
PCI_ROOT=${PCI_ROOT:-/sys/bus/pci/devices}
# What install.sh of 7.3.6-n1x10 and before left on a machine (kernel.org 7.3 with our patched
# NVIDIA DKMS package and a pinned 620.73.04 user space).
LEGACY_STATE=${LEGACY_STATE:-/var/lib/n1x-kernel-ubuntu}
LEGACY_PIN=${LEGACY_PIN:-/etc/apt/preferences.d/n1x-kernel-ubuntu-nvidia}

# dpkg_installed: the installed packages as "name=version" lines.
dpkg_installed() {
	dpkg-query -W -f '${db:Status-Abbrev}${Package}=${Version}\n' 2>/dev/null | sed -n 's/^ii *//p'
}

# n1x_kernel_pkgs: reads "${db:Status-Abbrev}${Package}" lines (dpkg-query) and prints our
# kernel packages that are installed or half-installed: linux-image/headers-<release> for every
# release is_n1x_release takes (7.0.0-2027.28-n1x1, and a 7.3.6-n1x10 left from before).
n1x_kernel_pkgs() {
	sed -n 's/^[ir][iHUFWt] *//p' |
		grep -E '^linux-(image|headers)-[0-9]+\.[0-9]+\.[0-9]+(-[0-9]+\.[0-9]+)?-n1x[1-9][0-9]*$' || true
}

# legacy_kernels: the releases of our kernel.org kernels (is_legacy_n1x_release, 7.3.6-n1x10 and
# before) that still have a /boot/vmlinuz-<release>, one per line.
legacy_kernels() {
	local f k
	for f in "$BOOT_ROOT"/vmlinuz-*; do
		[[ -f $f ]] || continue
		k=${f##*/vmlinuz-}
		is_legacy_n1x_release "$k" && printf '%s\n' "$k"
	done
	return 0
}

# legacy_install: reads installed packages as "name=version" lines and prints what is left of an
# install by install.sh of 7.3.6-n1x10 or before, one item per line: its state in LEGACY_STATE,
# its NVIDIA DKMS package, its apt pin. Fails if there is none of it.
legacy_install() {
	local found=1 line
	for line in previous-kernel nvidia-before; do
		[[ ! -e $LEGACY_STATE/$line ]] || { echo "$LEGACY_STATE/$line"; found=0; }
	done
	while IFS= read -r line; do
		[[ ${line%%=*} == nvidia-n1x-dkms-* ]] && { echo "${line%%=*} (installed)"; found=0; }
	done
	[[ ! -e $LEGACY_PIN ]] || { echo "$LEGACY_PIN"; found=0; }
	return "$found"
}

# apt_sim_check MODE ALLOWED [BRANCH VERSION]: reads `apt-get -s` output and prints a line for
# each thing in it that the transaction must not do. MODE install: nothing is removed; an
# installed package changes version only if it is in the file ALLOWED (one name per line, our
# packages); new packages (dependencies) are fine, but one of driver BRANCH only at exactly
# VERSION. MODE remove: only the packages in ALLOWED are removed and nothing is installed.
# So Canonical's packages (their kernels, prebuilt NVIDIA modules and metapackages) are never
# removed or changed. Fails if it printed anything.
apt_sim_check() {
	local mode=$1 allowed=$2 branch=${3:-} version=${4:-} verb name rest v bad=0
	while read -r verb name rest; do
		name=${name%%:*}
		case $verb in
		Remv | Purg)
			[[ $mode == remove ]] && grep -qxF "$name" "$allowed" && continue
			echo "apt would also remove $name"
			bad=1
			;;
		Inst)
			if [[ $mode == remove ]]; then
				echo "apt would also install $name"
				bad=1
				continue
			fi
			if [[ $rest == \[* ]] && ! grep -qxF "$name" "$allowed"; then
				v=${rest#\[} v=${v%%]*}
				echo "apt would also change $name (installed: $v)"
				bad=1
				continue
			fi
			[[ -n $branch && $(nvidia_branch_of "$name") == "$branch" ]] || continue
			v=${rest#*(} v=${v%% *}
			[[ $v == "$version" ]] || { echo "apt would install $name $v, not $version"; bad=1; }
			;;
		esac
	done
	return "$bad"
}

# deb_md5sums DEB: the "md5  path" lines of DEB's files, as dpkg records them on install (from
# DEB's md5sums, or computed from its files if it has none), sorted.
deb_md5sums() {
	local tmp
	if dpkg-deb --ctrl-tarfile "$1" | tar -t 2>/dev/null | grep -qx './md5sums'; then
		dpkg-deb --ctrl-tarfile "$1" | tar -xO ./md5sums | sort
		return
	fi
	tmp=$(mktemp -d)
	dpkg-deb -x "$1" "$tmp"
	(cd "$tmp" && find . -type f -printf '%P\0' | LC_ALL=C sort -z | xargs -0r md5sum) | sort
	rm -rf "$tmp"
}

# deb_vs_installed DEB: 0 if DEB's package is installed at DEB's version with the same files,
# 1 if it is not installed at that version, 2 if it is but its files differ (a rebuild without
# a new revision, which apt would take for installed and skip).
deb_vs_installed() {
	local pkg ver md5
	pkg=$(dpkg-deb -f "$1" Package) && ver=$(dpkg-deb -f "$1" Version) || return 1
	[[ $(dpkg-query -W -f '${db:Status-Abbrev}${Version}' "$pkg" 2>/dev/null) == "ii $ver" ]] || return 1
	for md5 in "$DPKG_INFO/$pkg.md5sums" "$DPKG_INFO/$pkg:arm64.md5sums" "$DPKG_INFO/$pkg:all.md5sums" ""; do
		[[ -f $md5 ]] && break
	done
	[[ -n $md5 ]] && cmp -s <(deb_md5sums "$1") <(sort "$md5") && return 0
	return 2
}

# n1x_nvidia_deb DIR BRANCH: our NVIDIA DKMS package for BRANCH in DIR (scripts/build.sh puts it in
# out/ next to the kernel's), as DIR/n1x-nvidia-dkms-BRANCH-open_VERSION_arm64.deb. Fails, saying
# why on stderr, unless there is exactly one.
n1x_nvidia_deb() {
	local -a found=()
	local f
	for f in "$1/$(n1x_nvidia_pkg "$2")"_*_arm64.deb; do [[ ! -f $f ]] || found+=("$f"); done
	case ${#found[@]} in
	1) printf '%s\n' "${found[0]}" ;;
	0) echo "missing $1/$(n1x_nvidia_pkg "$2")_<version>_arm64.deb" >&2; return 1 ;;
	*) echo "more than one $(n1x_nvidia_pkg "$2") package in $1: ${found[*]##*/}" >&2; return 1 ;;
	esac
}

# sums_list SUMS NAME: true if the sha256sum file SUMS has a line for NAME (as ./NAME or NAME).
sums_list() {
	awk -v n="$2" '$2 == n || $2 == "./" n || $2 == "*" n || $2 == "*./" n { f = 1 } END { exit !f }' "$1"
}

# n1x_gpu: prints the N1x laptop GPU (RTX Spark N1X, 10de:2e03, 2e06 or 2e13) as vendor:device,
# or fails if there is none (a DGX Spark's GB10 is 10de:2e12).
n1x_gpu() {
	local d id
	for d in "$PCI_ROOT"/*; do
		[[ -r $d/vendor && -r $d/device ]] || continue
		id="$(<"$d/vendor"):$(<"$d/device")"
		case ${id,,} in
		0x10de:0x2e03 | 0x10de:0x2e06 | 0x10de:0x2e13)
			id=${id,,}
			printf '%s\n' "${id//0x/}"
			return 0
			;;
		esac
	done
	return 1
}

# secure_boot_enabled: true if UEFI Secure Boot is on (mokutil --sb-state, or the SecureBoot
# EFI variable without mokutil). Our kernel is signed with a throwaway key, so shim would
# refuse to boot it.
secure_boot_enabled() {
	local out var=${SB_EFIVAR:-/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-e8b5d0e0d2af}
	if command -v mokutil >/dev/null && out=$(mokutil --sb-state 2>/dev/null); then
		[[ $out == *"SecureBoot enabled"* ]]
		return
	fi
	[[ -r $var && $(od -An -tu1 -j4 -N1 "$var" | tr -d ' ') == 1 ]]
}
