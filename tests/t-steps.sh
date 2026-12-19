# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib-steps.sh's steps, with stand-ins for apt-get, dkms and modinfo that log their
# calls, a fake /etc/dkms/nvidia.conf, /etc/default/grub and grub.cfg; and the order of the steps
# in install.sh.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
# shellcheck disable=SC2016 # literal install.sh and apt text in single quotes
. scripts/lib-steps.sh
RELEASE=7.0.0-2027.28-n1x1 TMP=$T/steps-tmp APT=(apt-get -y)
mkdir -p "$TMP"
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
NVIDIA_DKMS_CONF=$T/etc-dkms/nvidia.conf
eq "dkms conf: written (and its directory)" "0|" "$(steps nvidia_dkms_conf_apply)"
eq "dkms conf: what nvidia_dkms_conf_text says" "$(nvidia_dkms_conf_text)" "$(cat "$NVIDIA_DKMS_CONF")"
eq "dkms conf: readable by all" 644 "$(stat -c %a "$NVIDIA_DKMS_CONF")"
eq "dkms conf: says so" "==> Wrote $NVIDIA_DKMS_CONF: DKMS builds the NVIDIA driver for n1x kernels only" "$(cat "$T/steps-out")"
eq "dkms conf: a second time changes nothing and says nothing" "0||" "$(steps nvidia_dkms_conf_apply)|$(cat "$T/steps-out")"
printf '%s (old text)\n' "$NVIDIA_DKMS_MARK" >"$NVIDIA_DKMS_CONF"
eq "dkms conf: an older one of ours is rewritten" "0|$(nvidia_dkms_conf_text)" "$(steps nvidia_dkms_conf_apply | cut -d'|' -f1)|$(cat "$NVIDIA_DKMS_CONF")"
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
		echo "nvidia/$5, $7, $9: installed" >>"$T/steps-dkms"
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
V=620.85.02 A=$(dpkg --print-architecture)
CAN="nvidia/$V, 7.0.0-2027-nvidia-bos, arm64: built"
printf '%s\n' "$CAN" >"$T/steps-dkms"
eq "nvidia: DKMS builds it when the hooks didn't, for dpkg's arch" "0|dkms status -m nvidia|dkms install -m nvidia -v $V -k $RELEASE -a $A" \
	"$(steps nvidia_for_release "$V")"
eq "nvidia: already there (nvidia-dkms's postinst built it)" "0|dkms status -m nvidia" "$(steps nvidia_for_release "$V")"
printf '%s\nnvidia/%s, %s, aarch64: installed (Differences between built and installed modules)\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms"
eq "nvidia: already there under uname's arch (the kernel's hook built it)" "0|dkms status -m nvidia" "$(steps nvidia_for_release "$V")"
printf '%s\nnvidia/620.73.04, %s, arm64: installed\nnvidia/%s, %s, arm64: built\n' "$CAN" "$RELEASE" "$V" "$RELEASE" >"$T/steps-dkms"
touch "$T/steps-dkms-broken"
eq "nvidia: another version installed, or this one only built, is not enough" "1|dkms status -m nvidia|dkms install -m nvidia -v $V -k $RELEASE -a $A" \
	"$(steps nvidia_for_release "$V")"
printf '%s\n' "$CAN" >"$T/steps-dkms"
eq "nvidia: a failed build fails" "1|dkms status -m nvidia|dkms install -m nvidia -v $V -k $RELEASE -a $A" "$(steps nvidia_for_release "$V")"
rm -f "$T/steps-dkms-broken"
printf 'nvidia/%s, %s, arm64: installed\n' "$V" "$RELEASE" >"$T/steps-dkms"
eq "nvidia: a module modprobe wouldn't take from DKMS fails" "1" "$(MODPATH=kernel/nvidia-620-open steps nvidia_for_release "$V" | cut -d'|' -f1)"
eq "nvidia: ... and says which" "WARNING: modinfo -k $RELEASE nvidia finds /lib/modules/$RELEASE/kernel/nvidia-620-open/nvidia.ko.zst, not DKMS's module" "$(cat "$T/steps-err")"

# --- DKMS's builds for our kernels, before they are purged --------------------------------------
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

# --- taking our kernel off again ----------------------------------------------------------------
printf '%s\nnvidia/%s, %s, arm64: installed\n' "$CAN" "$V" "$RELEASE" >"$T/steps-dkms"
eq "rollback: unbuilds DKMS's nvidia for it, then purges what it is given" \
	"0|dkms status -m nvidia|dkms unbuild -m nvidia -v $V -k $RELEASE -a arm64|apt-get -y purge linux-image-$RELEASE linux-headers-$RELEASE" \
	"$(steps install_rollback "linux-image-$RELEASE" "linux-headers-$RELEASE")"
eq "rollback: warns" "WARNING: taking linux-image-$RELEASE linux-headers-$RELEASE off again, so GRUB boots the kernel it booted before" "$(cat "$T/steps-err")"
eq "rollback: Canonical's kernel's build stays" "$CAN" "$(cat "$T/steps-dkms")"
touch "$T/steps-apt-fails"
eq "rollback: a failed purge says what to do" "1|1" \
	"$(steps install_rollback "linux-image-$RELEASE" | cut -d'|' -f1)|$(grep -c "^ERROR: purging linux-image-$RELEASE failed too (see above), so GRUB may boot $RELEASE without an NVIDIA driver; boot another kernel from GRUB's Advanced options and run sudo bash scripts/install.sh --remove" "$T/steps-err")"
rm -f "$T/steps-apt-fails"
unset -f apt-get dkms modinfo
unset V A CAN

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

# --- the order of install.sh's steps -------------------------------------------------------------
# body MODE: do_MODE's lines in install.sh, trimmed
body() { sed -n "/^do_$1() {/,/^}/p" scripts/install.sh | sed 's/^[[:space:]]*//'; }
line_of() { body "$1" | grep -nF -- "$2" | head -1 | cut -d: -f1; }
before() { # before MODE A B: A's first line comes before B's
	local a b
	a=$(line_of "$1" "$2") b=$(line_of "$1" "$3")
	[[ -n $a && -n $b && $a -lt $b ]] && echo yes || echo "no ($2: ${a:-none}, $3: ${b:-none})"
}
eq "install: refuses a 7.3 install before anything" yes "$(before install refuse_legacy 'apt_simulate install')"
eq "install: the NVIDIA version comes from dpkg" yes "$(before install 'nvidia_userspace_version "$BRANCH"' 'apt_simulate install')"
eq "install: simulates before it changes anything" yes "$(before install 'apt_simulate install' 'mkdir -p "$STATE"')"
eq "install: keeps DKMS off Canonical's kernels before nvidia-dkms installs" yes "$(before install nvidia_dkms_conf_apply 'if ! "${APT[@]}" install')"
eq "install: checks the NVIDIA driver of our kernel before the initramfs" yes "$(before install 'if ! nvidia_for_release' 'update-initramfs -u -k all')"
eq "install: takes a new kernel off when apt fails" 1 "$(body install | grep -A1 -F 'if ! "${APT[@]}" install' | grep -c 'install_rollback "linux-image-$RELEASE" "linux-headers-$RELEASE"')"
eq "install: ... and when it has no NVIDIA driver" 1 "$(body install | grep -A1 -F 'if ! nvidia_for_release' | grep -c 'install_rollback "linux-image-$RELEASE" "linux-headers-$RELEASE"')"
eq "install: never sets GRUB_DEFAULT or a default entry" 0 "$(cat scripts/install.sh scripts/lib-steps.sh | grep -c -e 'grub-set-default' -e 'grub-reboot "' -e 'GRUB_DEFAULT=saved' -e 'pci=')"
eq "install: reports what GRUB boots after update-grub" yes "$(before install 'update-grub ||' grub_report)"
eq "remove: refuses a 7.3 install" yes "$(before remove refuse_legacy 'apt_simulate remove')"
eq "remove: simulates the purge first" yes "$(before remove 'apt_simulate remove' '"${APT[@]}" purge')"
eq "remove: the DKMS setting goes after the purge" yes "$(before remove '"${APT[@]}" purge' nvidia_dkms_conf_drop)"
eq "remove: Ubuntu's DKMS package only when install.sh installed it" 1 "$(body remove | grep -c 'if \[\[ -f $STATE/installed-by-install.sh \]\]; then')"
eq "install: records that it installed it" 1 "$(body install | grep -c 'if \[\[ -z $have \]\]; then echo "$NV_DKMS" >"$STATE/installed-by-install.sh"; fi')"
# The machine check reads the file is_proart_p16 reads, and names something when it can't.
eq "install: names the machine from DMI_PRODUCT" "ok|ProArt P16 H7607BA|a machine without $T/no-dmi" \
	"$(body install | grep -c '^warn "tested on the ASUS ProArt P16 H7607BA only; this is $(cat "$DMI_PRODUCT" 2>/dev/null' | sed 's/^1$/ok/')|$(printf 'ProArt P16 H7607BA\n' >"$T/dmi"; DMI_PRODUCT=$T/dmi; cat "$DMI_PRODUCT" 2>/dev/null || echo "a machine without $DMI_PRODUCT")|$(DMI_PRODUCT=$T/no-dmi; cat "$DMI_PRODUCT" 2>/dev/null || echo "a machine without $DMI_PRODUCT")"
eq "install: reads no DMI file itself" 0 "$(grep -c /sys/class/dmi scripts/install.sh)"
eq "install: asks DKMS only through nvidia_dkms_status before it installs DKMS" "0 1" \
	"$(body install | grep -cE '(^|[(|;&] *)dkms status') $(body install | grep -c 'foreign=$(nvidia_dkms_status | nvidia_dkms_foreign')"
eq "install: DKMS gets the upstream version, not the package's" "1 1" \
	"$(body install | grep -c '^dkver=$(nvidia_dkms_version "$nvver")$') $(body install | grep -c '^if ! nvidia_for_release "$dkver"; then$')"
eq "remove: unbuilds DKMS's nvidia for our kernels before the purge" yes "$(before remove nvidia_dkms_unbuild '"${APT[@]}" purge')"
eq "remove: ... after the simulation" yes "$(before remove 'apt_simulate remove' nvidia_dkms_unbuild)"
eq "remove: says it removes the running kernel only when it is in the purge" "1 1 0" \
	"$(body remove | grep -c '^if \[\[ " ${kpkgs\[\*\]} " == \*" linux-image-$(uname -r) "\* \]\]; then$') $(body remove | grep -c '^running=1$') $(grep -c 'is_n1x_release "$(uname -r)"' scripts/install.sh)"
unset -f body line_of before steps
unset RELEASE TMP APT
