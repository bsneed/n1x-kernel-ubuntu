# SPDX-License-Identifier: GPL-2.0-only
# Tests of what DKMS decides from our two settings for module "nvidia": our package's dkms.conf
# (nvidia-dkms/dkms.conf) and install.sh's /etc/dkms/nvidia.conf (nvidia_dkms_conf_text). DKMS
# 3.2.2 sources the module's dkms.conf, then /etc/dkms/<module>.conf, in bash with $kernelver
# and $module_version set (read_conf), and skips the build (exit 77) unless the kernel matches
# BUILD_EXCLUSIVE_KERNEL and the architecture BUILD_EXCLUSIVE_ARCH. This does the same, with a
# stand-in dpkg-query and a fake DKMS tree (its kernel-<kernel>-arm64 links: the active build),
# for every user space state and failure.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. scripts/lib-nvidia.sh
C=$T/nvconf N1X=7.0.0-2027.28-n1x1 CAN=7.0.0-2027-nvidia-bos
rm -rf "$C" && mkdir -p "$C/bin" "$C/src" "$C/dkms/nvidia"
(NVIDIA_VERSION=620.85.02 BRANCH=620 DEB_VERSION=620.85.02-n1x1 && . scripts/lib-build.sh && dkms_subst nvidia-dkms/dkms.conf) >"$C/ours.conf"
printf 'PACKAGE_NAME="nvidia"\nPACKAGE_VERSION="%s"\nAUTOINSTALL="yes"\n' 620.85.02 >"$C/stock.conf"
printf 'PACKAGE_NAME="nvidia"\nPACKAGE_VERSION="%s"\nAUTOINSTALL="yes"\n' 620.85.03 >"$C/stock3.conf"
(NVIDIA_SRC_ROOT=$C/src NVIDIA_DKMS_TREE=$C/dkms && nvidia_dkms_conf_text 620) >"$C/fence.conf"
# dpkg-query prints $C/dpkg (nvidia-kernel-common-620's "${db:Status-Abbrev}${Version}") and exits
# with $C/dpkg-rc; it logs what it was asked.
# shellcheck disable=SC2016 # expanded by the stand-in
printf '#!/bin/bash\necho "$*" >>"%s/dpkg.log"\ncat "%s/dpkg" 2>/dev/null\nexit "$(cat "%s/dpkg-rc" 2>/dev/null || echo 0)"\n' "$C" "$C" "$C" >"$C/bin/dpkg-query"
chmod +x "$C/bin/dpkg-query"
# dk MODVER KERNEL ARCH CONF...: "build" or "skip", as DKMS decides after sourcing CONF... in order.
dk() {
	local v=$1 k=$2 a=$3
	shift 3
	# shellcheck disable=SC2016 # expanded by the inner bash
	env -i PATH="${DKPATH:-$C/bin:/usr/bin:/bin}" "$BASH" -c 'module_version=$1 kernelver=$2 arch=$3; shift 3
		for f; do . "$f"; done
		if [[ -n ${BUILD_EXCLUSIVE_KERNEL-} && ! $kernelver =~ $BUILD_EXCLUSIVE_KERNEL ]] ||
			[[ -n ${BUILD_EXCLUSIVE_ARCH-} && ! $arch =~ $BUILD_EXCLUSIVE_ARCH ]]; then echo skip; else echo build; fi' _ "$v" "$k" "$a" "$@" 2>&1
}
us() { printf '%s' "$1" >"$C/dpkg" && echo "${2:-0}" >"$C/dpkg-rc"; } # us STATUS-VERSION [RC]
# active KERNEL [VERSION]: DKMS's active build for KERNEL under arm64 is VERSION's (none without).
active() { rm -f "$C/dkms/nvidia/kernel-$1-arm64" && if [[ -n ${2-} ]]; then ln -s "$2/$1/arm64" "$C/dkms/nvidia/kernel-$1-arm64"; fi; }

# --- our dkms.conf: n1x kernels, arm64, and the user space at 620.85.02 only -----------------------
us 'ii 620.85.02-0ubuntu0.26.04.1'
eq "ours: builds for an n1x kernel under arm64 with the 620.85.02 user space" build "$(dk 620.85.02-n1x1 "$N1X" arm64 "$C/ours.conf")"
eq "ours: asks dpkg-query about nvidia-kernel-common-620 only" "-W -f=\${db:Status-Abbrev}\${Version} nvidia-kernel-common-620" "$(cat "$C/dpkg.log")"
for k in "$CAN" 7.0.0-2028-nvidia-bos 7.3.6-n1x10 7.0.0-2027.28-n1x1-dbg; do
	eq "ours: not for $k" skip "$(dk 620.85.02-n1x1 "$k" arm64 "$C/ours.conf")"
done
eq "ours: not under aarch64 (the kernel's DKMS hook)" skip "$(dk 620.85.02-n1x1 "$N1X" aarch64 "$C/ours.conf")"
# nvidia-kernel-common-620's states in which ours builds, and those in which it skips.
US_BUILDS=('ii 620.85.02-0ubuntu0.26.04.7' 'iU 620.85.02-0ubuntu0.26.04.1' 'iF 620.85.02-0ubuntu1'
	'hi 620.85.02-0ubuntu0.26.04.1' 'ii 1:620.85.02-0ubuntu1' 'ii 620.85.02' 'iiR620.85.02-0ubuntu1')
US_SKIPS=('ii 620.85.03-0ubuntu0.26.04.1' 'iU 620.85.03-0ubuntu0.26.04.1' 'ii 620.73.04-0ubuntu0.26.04.1'
	'ii 620.85.021-0ubuntu1' 'ii 620.85.0' 'rc 620.85.02-0ubuntu0.26.04.1' 'un ' 'pn '
	'iH 620.85.02-0ubuntu1' 'in 620.85.02-0ubuntu1' 'garbage' '')
for st in "${US_BUILDS[@]}"; do
	us "$st"
	eq "ours: builds with nvidia-kernel-common-620 '$st'" build "$(dk 620.85.02-n1x1 "$N1X" arm64 "$C/ours.conf")"
done
for st in "${US_SKIPS[@]}"; do
	us "$st"
	eq "ours: skips with nvidia-kernel-common-620 '$st'" skip "$(dk 620.85.02-n1x1 "$N1X" arm64 "$C/ours.conf")"
done
us 'ii 620.85.02-0ubuntu0.26.04.1' 1
eq "ours: skips when dpkg-query fails, whatever it printed" skip "$(dk 620.85.02-n1x1 "$N1X" arm64 "$C/ours.conf")"
us '' 1
eq "ours: skips when dpkg-query knows no such package" skip "$(dk 620.85.02-n1x1 "$N1X" arm64 "$C/ours.conf")"
# A PATH with nproc (ours.conf runs it) and no dpkg-query.
mkdir -p "$C/nodq" && ln -sf "$(type -P nproc)" "$C/nodq/nproc"
eq "ours: skips without dpkg-query, and says nothing" skip "$(DKPATH=$C/nodq dk 620.85.02-n1x1 "$N1X" arm64 "$C/ours.conf")"

# --- /etc/dkms/nvidia.conf with Ubuntu's module ------------------------------------------------------
mkdir -p "$C/src/nvidia-620.85.02-n1x1" && touch "$C/src/nvidia-620.85.02-n1x1/dkms.conf"
us 'ii 620.85.02-0ubuntu0.26.04.1'
active "$N1X" 620.85.02-n1x1
for a in arm64 aarch64; do
	eq "fence: Ubuntu's 620.85.02 steps aside on an n1x kernel ($a) whose active build is ours of the same version" skip "$(dk 620.85.02 "$N1X" $a "$C/stock.conf" "$C/fence.conf")"
done
# EGB-02: the fence reads the user space as ours does. In each state, with ours active, Ubuntu's
# 620.85.02 steps aside exactly where ours builds, so one of the two always builds.
# fenced STATE RC: "OURS UBUNTU'S", as DKMS decides for 620.85.02-n1x1 and 620.85.02.
fenced() {
	us "$1" "$2"
	echo "$(dk 620.85.02-n1x1 "$N1X" arm64 "$C/ours.conf" "$C/fence.conf") $(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" "$C/fence.conf")"
}
for st in "${US_BUILDS[@]}"; do
	eq "fence: nvidia-kernel-common-620 '$st', ours active: ours builds, Ubuntu's steps aside" "build skip" "$(fenced "$st" 0)"
done
for st in "${US_SKIPS[@]}"; do
	eq "fence: nvidia-kernel-common-620 '$st', ours active: ours skips, Ubuntu's builds" "skip build" "$(fenced "$st" 0)"
done
for st in 'ii 620.85.02-0ubuntu0.26.04.1' ''; do
	eq "fence: dpkg-query fails, printing '$st', ours active: ours skips, Ubuntu's builds" "skip build" "$(fenced "$st" 1)"
done
us 'ii 620.85.02-0ubuntu0.26.04.1'
# A-01: ours failed to build, or an upgrade of ours took its build off: Ubuntu's may take over.
active "$N1X"
eq "fence: Ubuntu's 620.85.02 builds on an n1x kernel ours is not installed on, our source there" build "$(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" "$C/fence.conf")"
active "$N1X" 620.85.02
eq "fence: ... nor when Ubuntu's own build is the active one (a reinstall of Ubuntu's)" build "$(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" "$C/fence.conf")"
active "$N1X" && active 7.0.0-2027.28-n1x2 620.85.02-n1x1
eq "fence: ... nor when ours is active on another n1x kernel only" build "$(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" "$C/fence.conf")"
active 7.0.0-2027.28-n1x2 && active "$N1X" 620.85.02-n1x1
# shellcheck disable=SC2016 # expanded by the inner bash
eq "fence: DKMS's own \$dkms_tree is where it looks" "build skip" \
	"$(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" <(echo "dkms_tree=$C/none") "$C/fence.conf") $(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" <(echo "dkms_tree=$C/dkms") "$C/fence.conf")"
eq "fence: Ubuntu's never builds for Canonical's kernel" skip "$(dk 620.85.02 "$CAN" arm64 "$C/stock.conf" "$C/fence.conf")"
us 'iU 620.85.03-0ubuntu0.26.04.1'
for a in arm64 aarch64; do
	eq "fence: after a bump, Ubuntu's 620.85.03 builds for an n1x kernel ($a), ours being 620.85.02" build "$(dk 620.85.03 "$N1X" $a "$C/stock3.conf" "$C/fence.conf")"
done
eq "fence: ... and not for Canonical's kernel" skip "$(dk 620.85.03 "$CAN" arm64 "$C/stock3.conf" "$C/fence.conf")"
eq "fence: ... while ours skips" skip "$(dk 620.85.02-n1x1 "$N1X" arm64 "$C/ours.conf" "$C/fence.conf")"
us 'ii 620.85.03-0ubuntu0.26.04.1'
eq "fence: Ubuntu's 620.85.02 builds while the user space is not 620.85.02 (ours can't)" build "$(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" "$C/fence.conf")"
for bad in '|1' 'garbage|0' 'rc 620.85.02-0ubuntu1|0'; do
	us "${bad%|*}" "${bad#*|}"
	eq "fence: dpkg-query '${bad%|*}' (exit ${bad#*|}): ours skips, Ubuntu's builds on n1x kernels" "skip build skip" \
		"$(dk 620.85.02-n1x1 "$N1X" arm64 "$C/ours.conf" "$C/fence.conf") $(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" "$C/fence.conf") $(dk 620.85.02 "$CAN" arm64 "$C/stock.conf" "$C/fence.conf")"
done
us 'ii 620.85.02-0ubuntu0.26.04.1'
rm -r "$C/src/nvidia-620.85.02-n1x1"
eq "fence: without our source, Ubuntu's builds for n1x kernels (our package removed)" build "$(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" "$C/fence.conf")"
mkdir -p "$C/src/nvidia-620.85.02-n1x2" && active "$N1X" 620.85.02-n1x2
eq "fence: a source dir without dkms.conf is not ours" build "$(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" "$C/fence.conf")"
touch "$C/src/nvidia-620.85.02-n1x2/dkms.conf"
eq "fence: any revision of ours makes Ubuntu's step aside" skip "$(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" "$C/fence.conf")"
mkdir -p "$C/src/nvidia-620.85.0-n1x1" && touch "$C/src/nvidia-620.85.0-n1x1/dkms.conf" && rm -r "$C/src/nvidia-620.85.02-n1x2"
active "$N1X" 620.85.0-n1x1
eq "fence: ours of another version doesn't (no prefix match)" build "$(dk 620.85.02 "$N1X" arm64 "$C/stock.conf" "$C/fence.conf")"
active "$N1X" 620.85.02-n1x1
# --- /etc/dkms/nvidia.conf leaves ours to its own dkms.conf -----------------------------------------
mkdir -p "$C/src/nvidia-620.85.02-n1x1" && touch "$C/src/nvidia-620.85.02-n1x1/dkms.conf"
eq "fence: ours still builds for an n1x kernel under arm64" build "$(dk 620.85.02-n1x1 "$N1X" arm64 "$C/ours.conf" "$C/fence.conf")"
eq "fence: ours still skips aarch64 and Canonical's kernel" "skip skip" \
	"$(dk 620.85.02-n1x1 "$N1X" aarch64 "$C/ours.conf" "$C/fence.conf") $(dk 620.85.02-n1x1 "$CAN" arm64 "$C/ours.conf" "$C/fence.conf")"
eq "fence: unset module_version is taken for Ubuntu's, without an error" skip "$(dk '' "$CAN" arm64 "$C/fence.conf")"
# shellcheck disable=SC2016 # expanded by the inner bash
eq "fence and ours: sourcing them prints nothing" "" "$(us 'ii 620.85.02-0ubuntu1'; env -i PATH="$C/bin:/usr/bin:/bin" bash -uc 'module_version=620.85.02 kernelver=x arch=arm64 kernel_source_dir=/x; . "$1"; . "$2"' _ "$C/ours.conf" "$C/fence.conf" 2>&1)"
unset -f dk us active fenced
unset C N1X CAN a k st bad US_BUILDS US_SKIPS
