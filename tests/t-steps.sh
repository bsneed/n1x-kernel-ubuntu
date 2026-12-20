# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib-steps.sh's steps, with stand-ins for apt-get, dkms and modinfo that log their
# calls, a fake /etc/dkms/nvidia.conf, /etc/default/grub and grub.cfg.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
# shellcheck disable=SC2016 # literal install.sh and apt text in single quotes
# lib-steps.sh uses lib-nvidia.sh's and lib-install.sh's helpers, as install.sh sources them.
. scripts/lib-nvidia.sh
. scripts/lib-install.sh
. scripts/lib-steps.sh
RELEASE=7.0.0-2027.28-n1x1 TMP=$T/steps-tmp APT=(apt-get -y) BOOT_ROOT=$T/steps-boot
mkdir -p "$TMP" "$BOOT_ROOT"
: >"$T/steps-log"
steps() { : >"$T/steps-log"; ("$@") >"$T/steps-out" 2>"$T/steps-err"; echo "$?|$(paste -sd'|' "$T/steps-log")"; }

# --- apt_simulate: apt-get -s, then apt_sim_check ----------------------------------------------
# shellcheck disable=SC2317,SC2329 # called by apt_simulate and "${APT[@]}"
apt-get() {
	echo "apt-get $*" >>"$T/steps-log"
	[[ ! -f $T/steps-apt-fails ]] || { echo "E: Unable to locate package x"; return 100; }
	[[ ! -f $T/steps-apt-out ]] || cat "$T/steps-apt-out"
}
printf 'linux-image-%s\n' "$RELEASE" >"$T/steps-ours"
printf 'Inst linux-image-%s (%s local-deb [arm64])\nInst dkms (3.2.2-1ubuntu1 x [all])\n' "$RELEASE" "$RELEASE" >"$T/steps-apt-out"
eq "simulate: runs apt-get -s and passes" "0|apt-get -s -q install ./a.deb" "$(steps apt_simulate install "$T/steps-ours" 620 1 install ./a.deb)"
printf 'Remv linux-image-7.0.0-2027-nvidia-bos [7.0.0-2027.28]\n' >"$T/steps-apt-out"
eq "simulate: stops when Canonical's kernel would go" "1|apt-get -s -q install ./a.deb" "$(steps apt_simulate install "$T/steps-ours" 620 1 install ./a.deb)"
eq "simulate: says so, and that nothing changed" "ERROR: apt would also remove linux-image-7.0.0-2027-nvidia-bos; stopping: nothing was changed" "$(cat "$T/steps-err")"
touch "$T/steps-apt-fails"
eq "simulate: stops when apt can't" "1|apt-get -s -q install x" "$(steps apt_simulate install "$T/steps-ours" 620 1 install x)"
eq "simulate: shows apt's error" "E: Unable to locate package x|ERROR: apt cannot do this (see above): nothing was changed" "$(paste -sd'|' "$T/steps-err")"
rm -f "$T/steps-apt-fails" "$T/steps-apt-out"

# --- /etc/dkms/nvidia.conf ---------------------------------------------------------------------
NVIDIA_DKMS_CONF=$T/etc-dkms/nvidia.conf BRANCH=620
eq "dkms conf: written (and its directory)" "0|" "$(steps nvidia_dkms_conf_apply)"
eq "dkms conf: what nvidia_dkms_conf_text says" "$(nvidia_dkms_conf_text 620)" "$(cat "$NVIDIA_DKMS_CONF")"
eq "dkms conf: readable by all" 644 "$(stat -c %a "$NVIDIA_DKMS_CONF")"
eq "dkms conf: says so" "==> Wrote $NVIDIA_DKMS_CONF: DKMS builds Ubuntu's NVIDIA driver for n1x kernels only, and there only when n1x-nvidia-dkms-620-open can't" "$(cat "$T/steps-out")"
eq "dkms conf: a second time changes nothing and says nothing" "0||" "$(steps nvidia_dkms_conf_apply)|$(cat "$T/steps-out")"
printf '%s (old text)\n' "$NVIDIA_DKMS_MARK" >"$NVIDIA_DKMS_CONF"
eq "dkms conf: an older one of ours is rewritten" "0|$(nvidia_dkms_conf_text 620)" "$(steps nvidia_dkms_conf_apply | cut -d'|' -f1)|$(cat "$NVIDIA_DKMS_CONF")"
printf 'BUILD_EXCLUSIVE_KERNEL="^6"\n' >"$NVIDIA_DKMS_CONF"
eq "dkms conf: someone else's stops the install" "1|" "$(steps nvidia_dkms_conf_apply)"
eq "dkms conf: ... and stays" 'BUILD_EXCLUSIVE_KERNEL="^6"' "$(cat "$NVIDIA_DKMS_CONF")"
eq "dkms conf: says why" 1 "$(grep -c "^ERROR: $NVIDIA_DKMS_CONF was not written by install.sh. install.sh needs to write it" "$T/steps-err")"
eq "dkms conf: --remove leaves someone else's" "0||yes" "$(steps nvidia_dkms_conf_drop)|$([[ -f $NVIDIA_DKMS_CONF ]] && echo yes)"
rm "$NVIDIA_DKMS_CONF" && steps nvidia_dkms_conf_apply >/dev/null
eq "dkms conf: --remove deletes ours" "0||no" "$(steps nvidia_dkms_conf_drop)|$([[ -f $NVIDIA_DKMS_CONF ]] && echo yes || echo no)"
eq "dkms conf: --remove without one" "0|" "$(steps nvidia_dkms_conf_drop)"

# --- the NVIDIA driver for our kernel (dkms, modinfo stand-ins) ---------------------------------
# dkms keeps its builds in $T/steps-dkms, one `dkms status` line each, under dpkg's arch (arm64).
# shellcheck disable=SC2317,SC2329 # called by nvidia_for_release and nvidia_dkms_unbuild
dkms() {
	echo "dkms $*" >>"$T/steps-log"
	case $1 in
	status) cat "$T/steps-dkms" ;;
	install)
		[[ ! -f $T/steps-dkms-broken ]] || return 10
		echo "nvidia/$5, $7, ${9:-aarch64}: installed" >>"$T/steps-dkms"
		;;
	unbuild)
		[[ ! -f $T/steps-dkms-broken ]] || return 10
		grep -vxF "nvidia/$5, $7, $9: installed" "$T/steps-dkms" >"$T/steps-dkms.n"
		mv "$T/steps-dkms.n" "$T/steps-dkms"
		;;
	esac
}
# shellcheck disable=SC2317,SC2329
modinfo() { grep -q "^nvidia/[^,]*, $2, .*: installed" "$T/steps-dkms" && echo "/lib/modules/$2/${MODPATH:-updates/dkms}/nvidia.ko.zst"; }
V=620.85.02
CAN="nvidia/$V, 7.0.0-2027-nvidia-bos, arm64: built"
printf '%s\n' "$CAN" >"$T/steps-dkms"
eq "nvidia: DKMS builds Ubuntu's when the hooks didn't, under dpkg's arch (arm64)" "0|dkms status -m nvidia|dkms install -m nvidia -v $V -k $RELEASE -a arm64|dkms status -m nvidia" \
	"$(steps nvidia_for_release "$V")"
eq "nvidia: already there (nvidia-dkms's postinst built it)" "0|dkms status -m nvidia" "$(steps nvidia_for_release "$V")"
printf '%s\nnvidia/%s, %s, aarch64: installed (Differences between built and installed modules)\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms"
eq "nvidia: already there under uname's arch (the kernel's hook built it)" "0|dkms status -m nvidia" "$(steps nvidia_for_release "$V")"
printf '%s\nnvidia/620.73.04, %s, arm64: installed\nnvidia/%s, %s, arm64: built\n' "$CAN" "$RELEASE" "$V" "$RELEASE" >"$T/steps-dkms"
touch "$T/steps-dkms-broken"
eq "nvidia: another version installed, or this one only built, is not enough" "1|dkms status -m nvidia|dkms install -m nvidia -v $V -k $RELEASE -a arm64" \
	"$(steps nvidia_for_release "$V")"
printf '%s\n' "$CAN" >"$T/steps-dkms"
eq "nvidia: a failed build fails" "1|dkms status -m nvidia|dkms install -m nvidia -v $V -k $RELEASE -a arm64" "$(steps nvidia_for_release "$V")"
rm -f "$T/steps-dkms-broken"
printf 'nvidia/%s, %s, arm64: installed\n' "$V" "$RELEASE" >"$T/steps-dkms"
eq "nvidia: a module modprobe wouldn't take from DKMS fails" "1" "$(MODPATH=kernel/nvidia-620-open steps nvidia_for_release "$V" | cut -d'|' -f1)"
eq "nvidia: ... and says which" "WARNING: modinfo -k $RELEASE nvidia finds /lib/modules/$RELEASE/kernel/nvidia-620-open/nvidia.ko.zst, not DKMS's module" "$(cat "$T/steps-err")"
# Ours (*-n1x*): its kernel hook builds it and hands the kernel over (N1X_NVIDIA_HOOK).
O=620.85.02-n1x1
printf '#!/bin/bash\necho "hook $*" >>"%s/steps-log"\n[[ -f "%s/steps-hook-skips" ]] || echo "nvidia/%s, $1, arm64: installed" >>"%s/steps-dkms"\n' "$T" "$T" "$O" "$T" >"$T/steps-hook"
chmod +x "$T/steps-hook"
printf '%s\nnvidia/%s, %s, arm64: installed\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms"
eq "nvidia: ours is built by its hook, which hands the kernel over" "0|dkms status -m nvidia|hook $RELEASE|dkms status -m nvidia" \
	"$(N1X_NVIDIA_HOOK=$T/steps-hook steps nvidia_for_release "$O")"
eq "nvidia: ours there already: no hook" "0|dkms status -m nvidia" "$(N1X_NVIDIA_HOOK=$T/steps-hook steps nvidia_for_release "$O")"
printf '%s\nnvidia/%s, %s, arm64: installed\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms" && touch "$T/steps-hook-skips"
eq "nvidia: the hook leaves Ubuntu's (ours didn't build): fails, and says so" "1|dkms status -m nvidia|hook $RELEASE|dkms status -m nvidia|WARNING: DKMS has no nvidia $O installed for $RELEASE" \
	"$(N1X_NVIDIA_HOOK=$T/steps-hook steps nvidia_for_release "$O")|$(cat "$T/steps-err")"
printf '#!/bin/bash\necho "hook $*" >>"%s/steps-log"\nexit 4\n' "$T" >"$T/steps-hook"
eq "nvidia: a hook that fails fails" "1|dkms status -m nvidia|hook $RELEASE" "$(N1X_NVIDIA_HOOK=$T/steps-hook steps nvidia_for_release "$O")"
rm -f "$T/steps-hook-skips"

# --- what DKMS has installed for a kernel -------------------------------------------------------
printf '%s\nnvidia/%s, %s, arm64: built\nnvidia/620.73.04, 7.0.0-2027.28-n1x2, aarch64: installed\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms"
eq "installed: only built is not installed" 1 "$(nvidia_dkms_installed "$RELEASE"; echo $?)"
eq "installed: any version" 0 "$(nvidia_dkms_installed 7.0.0-2027.28-n1x2; echo $?)"
eq "installed: that version" 0 "$(nvidia_dkms_installed 7.0.0-2027.28-n1x2 620.73.04; echo $?)"
eq "installed: another version" 1 "$(nvidia_dkms_installed 7.0.0-2027.28-n1x2 "$V"; echo $?)"
eq "installed: a kernel DKMS doesn't know" 1 "$(nvidia_dkms_installed 7.0.0-2027.28-n1x3; echo $?)"

# --- DKMS's builds for our kernels, after they are purged ---------------------------------------
printf '%s\nnvidia/%s, %s, arm64: installed\nnvidia/%s, %s, aarch64: installed\nnvidia/%s, 7.0.0-2027.28-n1x2, arm64: installed\n' \
	"$CAN" "$V" "$RELEASE" "$V" "$RELEASE" "$V" >"$T/steps-dkms"
eq "unbuild: every build for the kernel, with its own arch" "0|dkms status -m nvidia|dkms unbuild -m nvidia -v $V -k $RELEASE -a arm64|dkms unbuild -m nvidia -v $V -k $RELEASE -a aarch64" \
	"$(steps nvidia_dkms_unbuild "$RELEASE")"
eq "unbuild: Canonical's kernel's and another n1x kernel's builds stay" "$CAN|nvidia/$V, 7.0.0-2027.28-n1x2, arm64: installed" "$(paste -sd'|' "$T/steps-dkms")"
eq "unbuild: several kernels" "0|dkms status -m nvidia|dkms unbuild -m nvidia -v $V -k 7.0.0-2027.28-n1x2 -a arm64|dkms status -m nvidia" \
	"$(steps nvidia_dkms_unbuild 7.0.0-2027.28-n1x2 "$RELEASE")"
eq "unbuild: none, nothing to do" "0|dkms status -m nvidia" "$(steps nvidia_dkms_unbuild "$RELEASE")"
eq "unbuild: no kernels, nothing to ask" "0|" "$(steps nvidia_dkms_unbuild)"
printf 'nvidia/%s, %s, arm64: installed\n' "$V" "$RELEASE" >"$T/steps-dkms"
touch "$T/steps-dkms-broken"
eq "unbuild: a failure warns and goes on" "0|WARNING: dkms unbuild -m nvidia -v $V -k $RELEASE -a arm64 failed; /lib/modules/$RELEASE may stay behind" \
	"$(steps nvidia_dkms_unbuild "$RELEASE" | cut -d'|' -f1)|$(cat "$T/steps-err")"
rm -f "$T/steps-dkms-broken"

# --- purging our kernels, then their builds; taking our kernel off again -----------------------
printf '%s\nnvidia/%s, %s, arm64: installed\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms"
eq "purge: purges what it is given, then unbuilds DKMS's nvidia for the kernels" \
	"0|apt-get -y purge linux-image-$RELEASE nvidia-dkms-620-open|dkms status -m nvidia|dkms unbuild -m nvidia -v $V -k $RELEASE -a arm64" \
	"$(steps purge_kernels "$RELEASE" -- "linux-image-$RELEASE" nvidia-dkms-620-open)"
eq "purge: no kernels, only packages" "0|apt-get -y purge nvidia-dkms-620-open" "$(steps purge_kernels -- nvidia-dkms-620-open)"
printf '%s\nnvidia/%s, %s, arm64: installed\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms"
touch "$T/steps-apt-fails" "$BOOT_ROOT/vmlinuz-$RELEASE"
eq "purge fails: fails, and leaves the build (the kernel still has its driver)" "1|apt-get -y purge linux-image-$RELEASE|dkms status -m nvidia||nvidia/$V, $RELEASE, arm64: installed" \
	"$(steps purge_kernels "$RELEASE" -- "linux-image-$RELEASE")|$(cat "$T/steps-err")|$(grep -F "$RELEASE" "$T/steps-dkms")"
MISSING="WARNING: $RELEASE is still installed, and DKMS has no NVIDIA driver for it any more, so it boots without a display driver; GRUB boots it by default if it is the newest kernel. Until this succeeds, boot Canonical's kernel from GRUB's Advanced options"
printf '%s\nnvidia/%s, %s, arm64: built\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms"
eq "purge fails, the kernel's still there without a driver: says not to boot it" "1|$MISSING" \
	"$(steps purge_kernels "$RELEASE" 7.0.0-2027.28-n1x2 -- "linux-image-$RELEASE" | cut -d'|' -f1)|$(cat "$T/steps-err")"
rm "$BOOT_ROOT/vmlinuz-$RELEASE"
eq "purge fails, the kernel's gone: nothing to warn of" "1|" "$(steps purge_kernels "$RELEASE" -- "linux-image-$RELEASE" | cut -d'|' -f1)|$(cat "$T/steps-err")"
rm -f "$T/steps-apt-fails"
printf '%s\nnvidia/%s, %s, arm64: installed\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms"
eq "rollback: purges what it is given, then unbuilds DKMS's nvidia for it" \
	"0|apt-get -y purge linux-image-$RELEASE linux-headers-$RELEASE|dkms status -m nvidia|dkms unbuild -m nvidia -v $V -k $RELEASE -a arm64" \
	"$(steps install_rollback "linux-image-$RELEASE" "linux-headers-$RELEASE")"
eq "rollback: warns" "WARNING: taking linux-image-$RELEASE linux-headers-$RELEASE off again, so GRUB boots the kernel it booted before" "$(cat "$T/steps-err")"
eq "rollback: Canonical's kernel's build stays" "$CAN" "$(cat "$T/steps-dkms")"
printf '%s\nnvidia/%s, %s, arm64: installed\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms"
touch "$T/steps-apt-fails"
eq "rollback: a failed purge says what to do, and leaves the build" "1|1|nvidia/$V, $RELEASE, arm64: installed" \
	"$(steps install_rollback "linux-image-$RELEASE" | cut -d'|' -f1)|$(grep -c "^ERROR: purging linux-image-$RELEASE failed too (see above), so GRUB may boot $RELEASE without an NVIDIA driver; boot another kernel from GRUB's Advanced options and run sudo bash scripts/install.sh --remove" "$T/steps-err")|$(grep -F "$RELEASE" "$T/steps-dkms")"
rm -f "$T/steps-apt-fails"
unset -f apt-get dkms modinfo
unset V CAN MISSING

# --- what GRUB boots, after update-grub ---------------------------------------------------------
GRUB_FILE=$T/steps-grub GRUB_DROPINS=$T/steps-grub.d GRUB_CFG=$T/steps-grub.cfg
mkdir -p "$GRUB_DROPINS"
cfg() { printf "menuentry 'Ubuntu' {\n\tlinux\t/boot/vmlinuz-%s root=x ro\n}\n" "$1" >"$GRUB_CFG"; }
printf 'GRUB_DEFAULT=0\n' >"$GRUB_FILE"
cfg "$RELEASE"
eq "report: ours first with GRUB_DEFAULT=0" "0|==> GRUB boots $RELEASE by default (its first entry; GRUB_DEFAULT=0)" "$(steps grub_report | cut -d'|' -f1)|$(cat "$T/steps-out")"
cfg 7.0.0-2028-nvidia-bos
printf 'GRUB_FLAVOUR_ORDER=nvidia-bos\n' >"$GRUB_DROPINS/x.cfg"
eq "report: another kernel first, and the settings that may be why" \
	"WARNING: GRUB's first entry, which it boots by default, is 7.0.0-2028-nvidia-bos, not $RELEASE: a newer kernel, or GRUB_FLAVOUR_ORDER (\"nvidia-bos\") or GRUB_TOP_LEVEL (\"\") in /etc/default/grub(.d) put it first. Boot $RELEASE from GRUB's Advanced options." \
	"$(steps grub_report >/dev/null; cat "$T/steps-err")"
printf 'GRUB_DEFAULT=saved\n' >"$GRUB_FILE"
eq "report: GRUB_DEFAULT=saved, what that means" "$(printf 'WARNING: %s' "$(grub_default_note saved "$RELEASE")")" "$(steps grub_report >/dev/null; cat "$T/steps-err")"
rm -f "$GRUB_CFG"
eq "report: no grub.cfg only warns" "0|WARNING: cannot tell which kernel $GRUB_CFG boots first" "$(steps grub_report | cut -d'|' -f1)|$(grep WARNING "$T/steps-err")"
unset -f cfg
unset GRUB_FILE GRUB_DROPINS GRUB_CFG

# --- what install.sh never does -------------------------------------------------------------------
# install.sh's flows run in tests/t-install-flow.sh and t-remove-flow.sh. That it never changes
# GRUB's default or the kernel command line is checked in its text as well, for the paths the
# flows don't take (there a call to one of these is a logged stand-in, never the host's tool).
eq "install: never sets GRUB_DEFAULT or a default entry" 0 "$(cat scripts/install.sh scripts/lib-steps.sh | grep -c -e 'grub-set-default' -e 'grub-reboot "' -e 'GRUB_DEFAULT=saved' -e 'pci=')"
unset -f steps
unset RELEASE TMP APT
