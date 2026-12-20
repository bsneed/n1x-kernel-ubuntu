#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# n1x-kernel-ubuntu - install the n1x kernel next to Canonical's RTX Spark kernel (Ubuntu 26.04)
#
# Why: this repository's kernel is Canonical's linux-nvidia-bos with patches/ubuntu. This
# installs the packages scripts/build.sh made, next to Canonical's kernel, which stays as it is:
#  1. linux-image/linux-headers-<release> (e.g. 7.0.0-2027.28-n1x1);
#  2. the NVIDIA driver for it: our n1x-nvidia-dkms-<branch>-open (scripts/nvidia-dkms.sh, NVIDIA's
#     driver with patches/nvidia), which DKMS builds for our kernels, and Ubuntu's
#     nvidia-dkms-<branch>-open at exactly the version of the NVIDIA user space that is
#     installed, unless it is installed already. /etc/dkms/nvidia.conf restricts Ubuntu's DKMS
#     module to our kernels, and there to times when ours can't build: ours builds only for the
#     user space version it was made for. When Ubuntu moves the user space to a new version,
#     Ubuntu's module takes over until ours is rebuilt for it (docs/rebase.md); install.sh
#     then installs Ubuntu's only, and says so. Canonical's kernels keep their prebuilt
#     linux-modules-nvidia-* modules. Nothing is pinned or held;
#  3. an nvidia-persistenced unit without Ubuntu's boot-time ordering cycle, when needed
#     (/etc/systemd/system/nvidia-persistenced.service).
# On the ProArt P16 it deletes the early i2c-hid load that install.sh of the unreleased n1x3 and
# n1x4 wrote (/etc/dracut.conf.d/50-i2c-hid-early.conf); patches/ubuntu/0002 replaces it.
# GRUB's settings stay as they are. With Ubuntu's GRUB_DEFAULT=0 GRUB boots the newest kernel,
# which is ours until Canonical's next kernel (7.0.0-2028-...), then theirs until ours is
# rebuilt on it; it says so when that is not what GRUB will do.
# The apt transaction is simulated first; the install stops before changing anything if apt
# can't do it, would remove or change any other installed package, or would install NVIDIA
# packages of another version. If a kernel this run installs ends up without the NVIDIA driver
# chosen for it (ours, or Ubuntu's when ours is not for the user space), it is taken off again,
# even when our package's hook gave it Ubuntu's instead (when ours fails); one that was installed
# before stays, with the driver the hook left it, and install.sh says which. It refuses a machine
# with an install of the 7.3 kernels (7.3.6-n1x10 and before).
# Remove: sudo bash scripts/install.sh --remove   (purges our kernel and NVIDIA packages,
#         Ubuntu's nvidia-dkms-<branch>-open if install.sh installed it, and what it wrote)
# Run with: sudo bash scripts/install.sh [--debs DIR] | --remove
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
. "$(dirname "${BASH_SOURCE[0]}")/grub.sh"
. "$(dirname "${BASH_SOURCE[0]}")/lib-nvidia.sh"
. "$(dirname "${BASH_SOURCE[0]}")/lib-install.sh"
. "$(dirname "${BASH_SOURCE[0]}")/lib-i2c-hid.sh"
. "$(dirname "${BASH_SOURCE[0]}")/lib-steps.sh"

# What --remove takes away besides our packages: the DKMS package, if install.sh installed it.
STATE=/var/lib/n1x-kernel-ubuntu
GRUB_FILE=/etc/default/grub GRUB_DROPINS=/etc/default/grub.d GRUB_CFG=/boot/grub/grub.cfg
OS_RELEASE=/etc/os-release
APT=(apt-get -y -q -o Dpkg::Options::=--force-confold)

# The 7.3 kernels' install.sh pinned NVIDIA to 620.73.04 and replaced Ubuntu's DKMS package with
# its own; its --remove puts that back, which this one doesn't know how to.
refuse_legacy() {
	local left
	left=$(dpkg_installed | legacy_install) || return 0
	die "this machine has an install of the 7.3 n1x kernels (7.3.6-n1x10 or before): $(paste -sd' ' <<<"$left"). Run sudo bash scripts/install.sh --remove from that checkout first (git checkout of that release), then run this again. Nothing was changed"
}

do_install() {
	[[ $(dpkg --print-architecture) == arm64 ]] || die "arm64 only"
	# shellcheck source=/dev/null
	[[ $(. "$OS_RELEASE" && echo "$VERSION_ID") == 26.04 ]] || die "Ubuntu 26.04 only"
	n1x_gpu >/dev/null || die "no RTX Spark N1X GPU (10de:2e03, 2e06 or 2e13): this is for N1x laptops only"
	is_proart_p16 ||
		warn "tested on the ASUS ProArt P16 H7607BA only; this is $(cat "$DMI_PRODUCT" 2>/dev/null || echo "a machine without $DMI_PRODUCT")"
	! secure_boot_enabled || die "Secure Boot is on. This kernel is signed with a throwaway build" \
		"key that the firmware and shim don't trust, so it would not boot. Turn Secure Boot off" \
		"in the firmware setup (or sign the kernel and modules with a key of your own, enrolled" \
		"with mokutil) and run this again."
	refuse_legacy

	local img=$DEBS/linux-image-${RELEASE}_${RELEASE}_arm64.deb
	local hdr=$DEBS/linux-headers-${RELEASE}_${RELEASE}_arm64.deb d ndeb
	local -a debs=("$img" "$hdr")
	for d in "${debs[@]}"; do [[ -f $d ]] || die "missing $d (run scripts/build.sh)"; done
	ndeb=$(n1x_nvidia_deb "$DEBS" "$BRANCH") || die "see above (run scripts/build.sh)"
	[[ -f $DEBS/SHA256SUMS ]] || die "missing $DEBS/SHA256SUMS"
	(cd "$DEBS" && sha256sum --quiet -c SHA256SUMS) || die "package checksums do not match $DEBS/SHA256SUMS"
	for d in "${debs[@]}" "$ndeb"; do
		sums_list "$DEBS/SHA256SUMS" "${d##*/}" || die "$DEBS/SHA256SUMS does not list ${d##*/}"
	done

	# NVIDIA: ours, if it is for the installed user space's version, and Ubuntu's DKMS package at
	# that version, which takes over from ours when Ubuntu moves the user space on.
	local installed nvver dkver have nver target
	installed=$(dpkg_installed)
	nvver=$(nvidia_userspace_version "$BRANCH" <<<"$installed") || die "see above; nothing was changed"
	dkver=$(nvidia_dkms_version "$nvver")
	nver=$(dpkg-deb -f "$ndeb" Version)
	if [[ ${nver%-n1x*} == "$dkver" ]]; then
		debs+=("$ndeb")
		target=$nver
	else
		warn "$(nvidia_unpatched_note "$BRANCH" "$dkver" "$nver"). install.sh installs Ubuntu's $NV_DKMS $dkver for $RELEASE instead, as before"
		target=$dkver
	fi
	# apt takes a .deb whose version is installed for installed, even if it was rebuilt.
	for d in "${debs[@]}"; do
		deb_vs_installed "$d" || [[ $? -eq 1 ]] ||
			die "${d##*/} is installed with other files under the same version: raise $([[ $d == "$ndeb" ]] && echo NVIDIA_N1X_REVISION || echo N1X_REVISION) in sources and rebuild"
	done
	local fresh=1
	deb_vs_installed "$img" && fresh=0
	have=$(sed -n "s/^$NV_DKMS=//p" <<<"$installed")
	local -a nvpkgs=()
	[[ -n $have ]] || nvpkgs=("$NV_DKMS=$nvver")
	local foreign
	foreign=$(nvidia_dkms_status | nvidia_dkms_foreign | sort -u | paste -sd' ') ||
		die "dkms status -m nvidia failed (see above); nothing was changed"
	[[ -z $foreign ]] ||
		warn "DKMS already has the NVIDIA driver for $foreign (from before install.sh); install.sh leaves that alone. sudo dkms unbuild nvidia/$dkver -k <kernel> -a <its arch in dkms status> takes it off, so the kernel uses Canonical's prebuilt modules again"
	local k
	for k in $(legacy_kernels); do
		warn "$k, a 7.3 n1x kernel, is still installed. GRUB sorts it above every 7.0 kernel, so with GRUB_DEFAULT=0 it, not $RELEASE, boots by default, and it has no NVIDIA driver any more. Purge it: sudo apt purge linux-image-$k linux-headers-$k"
	done
	local note
	note=$(grub_default_note "$(grub_setting GRUB_DEFAULT "$GRUB_FILE" "$GRUB_DROPINS")" "$RELEASE")
	[[ -z $note ]] || warn "$note"

	for d in "${debs[@]}"; do dpkg-deb -f "$d" Package; done >"$TMP/ours"
	msg "Checking the apt transaction (apt-get -s)"
	apt_simulate install "$TMP/ours" "$BRANCH" "$nvver" install "${debs[@]}" "${nvpkgs[@]}"

	mkdir -p "$STATE"
	if [[ -z $have ]]; then echo "$NV_DKMS" >"$STATE/installed-by-install.sh"; fi
	nvidia_dkms_conf_apply
	msg "Installing $RELEASE$([[ $target != "$dkver" ]] && echo " with $(n1x_nvidia_pkg "$BRANCH") $nver")${nvpkgs[*]:+ and $NV_DKMS $nvver}"
	if ! "${APT[@]}" install "${debs[@]}" "${nvpkgs[@]}"; then
		[[ $fresh -eq 1 ]] || die "the apt transaction failed (see above). $(nvidia_left_note). Fix that and run install.sh again"
		install_rollback "linux-image-$RELEASE" "linux-headers-$RELEASE"
		die "the apt transaction failed (see above); fix that and run install.sh again"
	fi
	if ! nvidia_for_release "$target"; then
		local why="the NVIDIA $target driver did not build for $RELEASE (see above; /var/lib/dkms/nvidia/$target/build/make.log)"
		[[ $fresh -eq 1 ]] || die "$why. $(nvidia_left_note). Fix that and run install.sh again; sudo bash scripts/install.sh --remove takes away the rest"
		# A new kernel without the driver chosen for it goes, even with another one (Ubuntu's,
		# which the hook gives it when ours fails): this install was for that driver.
		local other
		other=$(nvidia_installed_version "$RELEASE")
		[[ $other != "$target" ]] || other=
		install_rollback "linux-image-$RELEASE" "linux-headers-$RELEASE"
		[[ -z $other ]] || die "$why. install.sh took $RELEASE off again rather than leave it on DKMS's nvidia/$other, which is not the driver this install is for$([[ $other == *-n1x* ]] || echo " (Ubuntu's, without $NVIDIA_N1X_PATCHES)"). Fix that and run install.sh again; sudo bash scripts/install.sh --remove takes away the rest"
		die "$why, and the N1x has no other display driver. Fix that and run install.sh again; sudo bash scripts/install.sh --remove takes away the rest"
	fi
	early_load_drop
	# 26.04's update-initramfs is dracut's. Its initramfs leaves the NVIDIA modules out (on
	# rtx24 they load from /lib/modules after the switch to the root file system;
	# nvidia-kernel-common's framebuffer-nvidia hook is initramfs-tools', which 26.04 doesn't
	# run). The refresh drops what early_load_drop took away, in every kernel's initramfs.
	msg "Refreshing every initramfs"
	update-initramfs -u -k all ||
		die "update-initramfs failed (see above; is /boot full?); fix that and run install.sh again, or go back with --remove"
	persistenced_apply
	update-grub || die "update-grub failed (see above); fix that and run install.sh again, or go back with --remove"
	grub_report
	echo
	echo "Done. Reboot into $RELEASE and check it with bash scripts/check.sh. Canonical's kernel"
	echo "stays installed; GRUB's Advanced options boot it."
}

do_remove() {
	refuse_legacy
	local -a kpkgs=() purge=()
	local running=0
	mapfile -t kpkgs < <(dpkg-query -W -f '${db:Status-Abbrev}${Package}\n' 2>/dev/null | n1x_kernel_pkgs)
	purge=("${kpkgs[@]}")
	local nvdkms='' ours
	ours=$(n1x_nvidia_pkg "$BRANCH")
	dpkg-query -W -f '${db:Status-Abbrev}' "$ours" 2>/dev/null | grep -q '^[ir]' && purge+=("$ours")
	if [[ -f $STATE/installed-by-install.sh ]]; then
		nvdkms=$(grep -x "nvidia-dkms-[0-9]*-open" "$STATE/installed-by-install.sh" || true)
		[[ -n $nvdkms ]] && dpkg-query -W -f '${db:Status-Abbrev}' "$nvdkms" 2>/dev/null | grep -q '^[ir]' && purge+=("$nvdkms")
	fi
	if [[ ${#purge[@]} -gt 0 ]]; then
		printf '%s\n' "${purge[@]}" >"$TMP/allowed"
		msg "Checking the apt transaction (apt-get -s)"
		apt_simulate remove "$TMP/allowed" "" "" purge "${purge[@]}"
		if [[ " ${kpkgs[*]} " == *" linux-image-$(uname -r) "* ]]; then
			running=1
			warn "removing the running kernel $(uname -r): reboot afterwards"
		fi
		msg "Purging ${purge[*]}"
		# shellcheck disable=SC2046 # release names have no spaces
		purge_kernels $(printf '%s\n' "${kpkgs[@]}" | sed -n 's/^linux-image-//p') -- "${purge[@]}" ||
			die "purging ${purge[*]} failed (see above); fix that and run --remove again"
	fi
	nvidia_dkms_conf_drop
	early_load_drop
	update-initramfs -u -k all ||
		die "update-initramfs failed (see above; is /boot full?); fix that and run --remove again"
	persistenced_drop
	update-grub || die "update-grub failed (see above); fix that and run --remove again"
	rm -rf "$STATE"
	echo
	echo "Removed. GRUB boots the newest of Canonical's kernels again$([[ $running -eq 0 ]] || echo "; reboot")."
}

main() {
	DEBS=$REPO/out MODE=install
	while [[ $# -gt 0 ]]; do
		case $1 in
		--debs) need_arg $# "$1"; DEBS=$2; shift 2 ;;
		--remove) MODE=remove; shift ;;
		*) die "unknown option $1 (see the header of $0)" ;;
		esac
	done
	require_root
	load_sources
	RELEASE=$(kernel_release "$CANONICAL_VERSION" "$N1X_REVISION")
	BRANCH=$NVIDIA_BRANCH
	NV_DKMS=nvidia-dkms-$BRANCH-open
	export DEBIAN_FRONTEND=noninteractive
	TMP=$(mktemp -d)
	trap 'rm -rf "$TMP"' EXIT
	"do_$MODE"
}

# Run, unless sourced: tests/t-install-flow*.sh source this to run main as a user, with
# stand-ins for apt, dpkg and DKMS and fake paths.
[[ ${BASH_SOURCE[0]} != "$0" ]] || main "$@"
