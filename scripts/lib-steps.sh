# SPDX-License-Identifier: GPL-2.0-only
# The steps of scripts/install.sh that change the system: checked apt transactions, the DKMS
# setting for Ubuntu's NVIDIA module, the NVIDIA modules of our kernel, GRUB's report and the
# nvidia-persistenced override. Sourced by install.sh, whose settings (RELEASE, BRANCH, TMP, APT,
# GRUB_CFG, GRUB_FILE, GRUB_DROPINS) they use.
# shellcheck shell=bash

# apt_simulate MODE ALLOWED BRANCH VERSION APT-ARGS...: runs apt-get -s APT-ARGS and stops,
# before anything is changed, unless apt can do it and does nothing apt_sim_check objects to.
apt_simulate() {
	local mode=$1 allowed=$2 branch=$3 version=$4 out problems
	shift 4
	if ! out=$(apt-get -s -q "$@" 2>&1); then
		printf '%s\n' "$out" >&2
		die "apt cannot do this (see above): nothing was changed"
	fi
	problems=$(apt_sim_check "$mode" "$allowed" "$branch" "$version" <<<"$out") ||
		die "$(printf '%s; ' "$problems")stopping: nothing was changed"
}

# nvidia_dkms_conf_apply: writes NVIDIA_DKMS_CONF (nvidia_dkms_conf_text), before
# nvidia-dkms-*-open is installed, so its postinst builds nothing for Canonical's kernels.
# One that someone else wrote stops the install: it may let DKMS build for them.
nvidia_dkms_conf_apply() {
	if [[ -e $NVIDIA_DKMS_CONF ]] && ! nvidia_dkms_conf_is_ours "$NVIDIA_DKMS_CONF"; then
		die "$NVIDIA_DKMS_CONF was not written by install.sh. install.sh needs to write it, so that DKMS builds the NVIDIA driver only for n1x kernels and Canonical's kernels keep their prebuilt modules; move it away (it is read after the module's dkms.conf) and run this again. Nothing was changed"
	fi
	# shellcheck disable=SC2153 # install.sh's
	nvidia_dkms_conf_text "$BRANCH" >"$TMP/nvidia-dkms.conf"
	cmp -s "$TMP/nvidia-dkms.conf" "$NVIDIA_DKMS_CONF" && return 0
	mkdir -p "${NVIDIA_DKMS_CONF%/*}"
	cp "$TMP/nvidia-dkms.conf" "$NVIDIA_DKMS_CONF.n1x"
	chmod 644 "$NVIDIA_DKMS_CONF.n1x"
	mv "$NVIDIA_DKMS_CONF.n1x" "$NVIDIA_DKMS_CONF"
	msg "Wrote $NVIDIA_DKMS_CONF: DKMS builds Ubuntu's NVIDIA driver for n1x kernels only, and there only when $(n1x_nvidia_pkg "$BRANCH") can't"
}

nvidia_dkms_conf_drop() {
	nvidia_dkms_conf_is_ours "$NVIDIA_DKMS_CONF" || return 0
	rm -f "$NVIDIA_DKMS_CONF"
	msg "Removed $NVIDIA_DKMS_CONF"
}

# nvidia_for_release VERSION: DKMS's nvidia VERSION built and installed for RELEASE (the DKMS
# packages' postinsts or the kernel postinst's hooks normally did that already), and modprobe
# would load it from updates/dkms. Fails, with DKMS's output, if not. VERSION is ours
# (*-n1x*, n1x-nvidia-dkms-*-open), which its own hook (N1X_NVIDIA_HOOK) builds and hands the
# kernel over to, or Ubuntu's. Both build under dpkg's architecture name (arm64), as Ubuntu's
# nvidia-dkms postinst does, so DKMS keeps one active version for the kernel.
nvidia_for_release() {
	local path
	if ! nvidia_dkms_installed "$RELEASE" "$1"; then
		msg "Building NVIDIA $1 for $RELEASE (DKMS, several minutes)"
		if [[ $1 == *-n1x* ]]; then
			"$N1X_NVIDIA_HOOK" "$RELEASE" || return 1
		else
			dkms install -m nvidia -v "$1" -k "$RELEASE" -a arm64 || return 1
		fi
		nvidia_dkms_installed "$RELEASE" "$1" || { warn "DKMS has no nvidia $1 installed for $RELEASE"; return 1; }
	fi
	path=$(modinfo -k "$RELEASE" -n nvidia 2>/dev/null) || return 1
	[[ $path == */updates/dkms/* ]] || { warn "modinfo -k $RELEASE nvidia finds $path, not DKMS's module"; return 1; }
}

# nvidia_dkms_installed KERNEL [VERSION]: true if DKMS has nvidia (VERSION, or any) built and
# installed for KERNEL.
nvidia_dkms_installed() {
	nvidia_dkms_status 2>/dev/null | nvidia_dkms_builds "$1" |
		awk -v v="${2-}" '(v == "" || $1 == v) && $3 == "installed" { f = 1 } END { exit !f }'
}

# nvidia_dkms_unbuild KERNEL...: DKMS's nvidia builds for KERNEL (ours, just purged) taken off.
# It runs after the purge, so that a purge that fails leaves the kernel with its NVIDIA driver.
# DKMS 3.2.2 unbuilds from its own tree (/var/lib/dkms, dkms.conf included), so it needs neither
# the kernel nor its headers. The kernel's removal hook (dkms kernel_prerm) has taken off the
# builds under uname's architecture (aarch64), where the kernel's own DKMS hook builds;
# nvidia-dkms's postinst builds under dpkg's (arm64), and the hook leaves those in
# /lib/modules/KERNEL and in dkms status. nvidia-dkms-*-open's own removal (dkms remove --all)
# takes every build. The nvidia module stays added, for the other kernels.
nvidia_dkms_unbuild() {
	local k v a
	for k; do
		while read -r v a _; do
			dkms unbuild -m nvidia -v "$v" -k "$k" -a "$a" >/dev/null ||
				warn "dkms unbuild -m nvidia -v $v -k $k -a $a failed; /lib/modules/$k may stay behind"
		done < <(nvidia_dkms_status 2>/dev/null | nvidia_dkms_builds "$k")
	done
}

# purge_kernels KERNEL... -- PKG...: purges PKG (our kernel packages of releases KERNEL, and
# maybe nvidia-dkms-*-open), then takes DKMS's nvidia builds for KERNEL off. If the purge
# fails, it says which KERNEL GRUB may still boot without an NVIDIA driver (apt may have
# removed nvidia-dkms-*-open, and with it every build, before it failed), and fails.
purge_kernels() {
	local -a ks=()
	while [[ $1 != -- ]]; do ks+=("$1"); shift; done
	shift
	if ! "${APT[@]}" purge "$@"; then
		local k
		for k in "${ks[@]}"; do
			[[ ! -e $BOOT_ROOT/vmlinuz-$k ]] || nvidia_dkms_installed "$k" ||
				warn "$k is still installed, and DKMS has no NVIDIA driver for it any more, so it boots without a display driver; GRUB boots it by default if it is the newest kernel. Until this succeeds, boot Canonical's kernel from GRUB's Advanced options"
		done
		return 1
	fi
	nvidia_dkms_unbuild "${ks[@]}"
}

# nvidia_installed_version KERNEL: the version of DKMS's nvidia installed for KERNEL (the first
# one, should there be more), or nothing.
nvidia_installed_version() {
	nvidia_dkms_status 2>/dev/null | nvidia_dkms_builds "$1" | awk '$3 == "installed" { print $1; exit }'
}

# nvidia_left_note: after a failed install over an installed RELEASE (not taken off again), the
# NVIDIA driver DKMS has installed for RELEASE now, and how to get a working one back.
nvidia_left_note() {
	local v
	v=$(nvidia_installed_version "$RELEASE")
	if [[ -z $v ]]; then
		echo "$RELEASE stays installed and has no NVIDIA driver now, so it boots without a display driver; GRUB boots it by default if it is the newest kernel. Boot Canonical's kernel from GRUB's Advanced options until this is fixed. sudo apt purge $(n1x_nvidia_pkg "$BRANCH") hands $RELEASE back to Ubuntu's $NV_DKMS"
	elif [[ $v == *-n1x* ]]; then
		echo "$RELEASE stays installed and keeps DKMS's nvidia/$v"
	else
		echo "$RELEASE stays installed with Ubuntu's NVIDIA driver nvidia/$v, without $NVIDIA_N1X_PATCHES (USB-C outputs show as Unknown-N; bash scripts/check.sh says so)"
	fi
}

# install_rollback PKG...: after a failed install, purges our kernel packages PKG (of RELEASE)
# again, so that GRUB, whose default is the newest kernel, doesn't boot one without an NVIDIA
# driver. Prints what to do if even that fails.
install_rollback() {
	warn "taking $* off again, so GRUB boots the kernel it booted before"
	purge_kernels "$RELEASE" -- "$@" ||
		die "purging $* failed too (see above), so GRUB may boot $RELEASE without an NVIDIA driver; boot another kernel from GRUB's Advanced options and run sudo bash scripts/install.sh --remove"
}

# grub_report: after update-grub, says what GRUB boots by default and warns when that is not
# RELEASE although GRUB_DEFAULT=0 (a newer kernel, GRUB_FLAVOUR_ORDER or GRUB_TOP_LEVEL).
grub_report() {
	local def first note
	def=$(grub_setting GRUB_DEFAULT "$GRUB_FILE" "$GRUB_DROPINS")
	note=$(grub_default_note "$def" "$RELEASE")
	first=$(grub_first_kernel "$GRUB_CFG") || { warn "cannot tell which kernel $GRUB_CFG boots first"; return 0; }
	if [[ -n $note ]]; then
		warn "$note"
	elif [[ $first == "$RELEASE" ]]; then
		msg "GRUB boots $RELEASE by default (its first entry; GRUB_DEFAULT=0)"
	else
		warn "GRUB's first entry, which it boots by default, is $first, not $RELEASE: a newer kernel, or GRUB_FLAVOUR_ORDER (\"$(grub_setting GRUB_FLAVOUR_ORDER "$GRUB_FILE" "$GRUB_DROPINS")\") or GRUB_TOP_LEVEL (\"$(grub_setting GRUB_TOP_LEVEL "$GRUB_FILE" "$GRUB_DROPINS")\") in /etc/default/grub(.d) put it first. Boot $RELEASE from GRUB's Advanced options."
	fi
}

# Writes (or refreshes) the nvidia-persistenced override when the packaged unit has the
# ordering cycle, and drops ours when it no longer does. An override someone else wrote stays.
# A failed daemon-reload (systemd not PID 1, as in a container, or its bus down) only warns:
# systemd reads the unit files again at the next boot, and install.sh and --remove still run
# update-grub.
persistenced_apply() {
	if ! persistenced_override "$PERSISTENCED_UNIT" >"$TMP/persistenced"; then
		persistenced_drop
		return 0
	fi
	if [[ -e $PERSISTENCED_OVERRIDE ]] && ! persistenced_is_ours "$PERSISTENCED_OVERRIDE"; then
		warn "$PERSISTENCED_OVERRIDE was not written by install.sh, so it stays as it is. If it is the packaged unit without $PERSISTENCED_CYCLE, delete it and run install.sh again, which then keeps it in step with the package."
		return 0
	fi
	cmp -s "$TMP/persistenced" "$PERSISTENCED_OVERRIDE" && return 0
	cp "$TMP/persistenced" "$PERSISTENCED_OVERRIDE.n1x"
	chmod 644 "$PERSISTENCED_OVERRIDE.n1x"
	mv "$PERSISTENCED_OVERRIDE.n1x" "$PERSISTENCED_OVERRIDE"
	systemctl daemon-reload || warn "systemctl daemon-reload failed (see above); systemd reads the nvidia-persistenced override at the next boot"
	msg "Wrote $PERSISTENCED_OVERRIDE: $PERSISTENCED_UNIT without its ordering cycle ($PERSISTENCED_CYCLE)"
}

persistenced_drop() {
	persistenced_is_ours "$PERSISTENCED_OVERRIDE" || return 0
	rm -f "$PERSISTENCED_OVERRIDE"
	systemctl daemon-reload || warn "systemctl daemon-reload failed (see above); systemd goes back to the packaged nvidia-persistenced unit at the next boot"
	msg "Removed $PERSISTENCED_OVERRIDE"
}
