# SPDX-License-Identifier: GPL-2.0-only
# Tests of scripts/install.sh as a whole: an install, a re-run, and the refusals, run with
# stand-ins for apt-get, dpkg, dkms, modinfo, mokutil, update-initramfs and update-grub
# (tests/lib-flow.sh) on a fake machine; the call log shows what would have changed.
# tests/t-remove-flow.sh does the same for --remove.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. tests/lib-flow.sh
if command -v dpkg-deb >/dev/null; then
	FLOW=$T/flow-install
	R=$FLOW_REL NV=$FLOW_NV
	IMG=F/debs/linux-image-${R}_${R}_arm64.deb HDR=F/debs/linux-headers-${R}_${R}_arm64.deb
	NDEB=F/debs/${FLOW_PKG}_${FLOW_OURS}_arm64.deb
	APTI="apt-get -y -q -o Dpkg::Options::=--force-confold"
	SIM="apt-get -s -q install $IMG $HDR $NDEB"

	# --- a first install -------------------------------------------------------------------------
	# rtx24 has no dkms until nvidia-dkms-620-open brings it, and grub.cfg boots Canonical's kernel
	# until update-grub runs.
	flow_machine
	eq "install: simulates, installs with ours and Ubuntu's DKMS package, builds ours, refreshes, updates GRUB" \
		"0|$SIM nvidia-dkms-620-open=$NV|$APTI install $IMG $HDR $NDEB nvidia-dkms-620-open=$NV|dkms-n1x-nvidia $R|update-initramfs -u -k all|update-grub" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	eq "install: DKMS has ours for our kernel, under arm64, and nothing else" "nvidia/$FLOW_OURS, $R, arm64: installed" "$(cat "$FLOW/dkms-status")"
	eq "install: says what it installs, and doesn't warn" "1|" \
		"$(grep -c "^==> Installing $R with $FLOW_PKG $FLOW_OURS and nvidia-dkms-620-open $NV$" "$FLOW/out")|$(grep '^WARNING' "$FLOW/err")"
	eq "install: records that it installed nvidia-dkms-620-open, and keeps DKMS off Canonical's kernels" \
		"record:nvidia-dkms-620-open nvidia.conf " "$(flow_ours)"
	eq "install: /etc/dkms/nvidia.conf is there before nvidia-dkms-620-open's postinst builds" "fence:yes" "$(cat "$FLOW/fence")"
	eq "install: our packages and the DKMS package are installed, Canonical's kernel stays" \
		"linux-image-7.0.0-2027-nvidia-bos=7.0.0-2027.28 linux-image-$R=$R linux-headers-$R=$R $FLOW_PKG=$FLOW_OURS nvidia-dkms-620-open=$NV" \
		"$(grep -v -e nvidia-utils -e nvidia-kernel-common "$FLOW/dpkg-db" | cut -d' ' -f2 | paste -sd' ')"
	eq "install: says it is done, and, after update-grub, that GRUB boots ours" "1 1" \
		"$(grep -c "^==> GRUB boots $R by default" "$FLOW/out") $(grep -c "^Done. Reboot into $R" "$FLOW/out")"

	# --- a re-run: everything is installed already -------------------------------------------------
	: >"$FLOW/log"
	eq "re-run: no DKMS package to add (it is installed), no build (DKMS has it)" \
		"0|$SIM|$APTI install $IMG $HDR $NDEB|update-initramfs -u -k all|update-grub" "$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	eq "re-run: the record stays" "record:nvidia-dkms-620-open nvidia.conf " "$(flow_ours)"
	: >"$FLOW/log" && touch "$FLOW/fail-apt-install"
	eq "re-run, apt fails: stops, and leaves the working kernel installed" "1|$SIM|$APTI install $IMG $HDR $NDEB" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	eq "re-run, apt fails: says so, and that the kernel keeps ours" "ERROR: the apt transaction failed (see above). $R stays installed and keeps DKMS's nvidia/$FLOW_OURS. Fix that and run install.sh again" "$(flow_err)"
	rm "$FLOW/fail-apt-install"
	: >"$FLOW/log" && : >"$FLOW/dkms-status" && touch "$FLOW/fail-hook"
	eq "re-run, NVIDIA doesn't build: stops, and leaves the kernel installed" "1|$SIM|$APTI install $IMG $HDR $NDEB|dkms-n1x-nvidia $R" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	eq "re-run, NVIDIA doesn't build: says the kernel has no driver now, and how to get one back" \
		"ERROR: the NVIDIA $FLOW_OURS driver did not build for $R (see above; /var/lib/dkms/nvidia/$FLOW_OURS/build/make.log). $R stays installed and has no NVIDIA driver now, so it boots without a display driver; GRUB boots it by default if it is the newest kernel. Boot Canonical's kernel from GRUB's Advanced options until this is fixed. sudo apt purge $FLOW_PKG hands $R back to Ubuntu's nvidia-dkms-620-open. Fix that and run install.sh again; sudo bash scripts/install.sh --remove takes away the rest" \
		"$(flow_err)"
	# A-01: ours fails, and our hook gives the kernel Ubuntu's instead (it warns and succeeds).
	: >"$FLOW/log" && : >"$FLOW/dkms-status" && rm "$FLOW/fail-hook" && touch "$FLOW/fail-ours"
	eq "re-run, ours fails and the hook gives the kernel Ubuntu's: stops, keeps the kernel, says what it runs" \
		"1|dkms-n1x-nvidia $R|vmlinuz-7.0.0-2027.28-n1x1|ERROR: the NVIDIA $FLOW_OURS driver did not build for $R (see above; /var/lib/dkms/nvidia/$FLOW_OURS/build/make.log). $R stays installed with Ubuntu's NVIDIA driver nvidia/620.85.02, without patches/nvidia/0009 (USB-C outputs show as Unknown-N; bash scripts/check.sh says so). Fix that and run install.sh again; sudo bash scripts/install.sh --remove takes away the rest" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log | cut -d'|' -f3)|$(flow_boot)|$(flow_err)"
	rm "$FLOW/fail-ours" && echo "nvidia/$FLOW_OURS, $R, arm64: installed" >"$FLOW/dkms-status"
	# The same version rebuilt with other files: apt would take it for installed and skip it.
	flow_deb "$FLOW/debs" "linux-image-$R" "$R" "/boot/vmlinuz-$R" rebuilt
	(cd "$FLOW/debs" && sha256sum ./*.deb >SHA256SUMS)
	: >"$FLOW/log"
	eq "rebuilt under the same version: stops before apt" "1|" "$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	eq "rebuilt under the same version: says to raise N1X_REVISION" \
		"ERROR: linux-image-${R}_${R}_arm64.deb is installed with other files under the same version: raise N1X_REVISION in sources and rebuild" "$(flow_err)"
	flow_deb "$FLOW/debs" "linux-image-$R" "$R" "/boot/vmlinuz-$R"
	flow_deb "$FLOW/debs" "$FLOW_PKG" "$FLOW_OURS" "/usr/src/nvidia-$FLOW_OURS/dkms.conf" rebuilt
	(cd "$FLOW/debs" && sha256sum ./*.deb >SHA256SUMS)
	: >"$FLOW/log"
	eq "our NVIDIA package rebuilt under the same version: stops before apt, says to raise NVIDIA_N1X_REVISION" \
		"1||ERROR: ${FLOW_PKG}_${FLOW_OURS}_arm64.deb is installed with other files under the same version: raise NVIDIA_N1X_REVISION in sources and rebuild" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)|$(flow_err)"

	# --- a first install that fails: our kernel is taken off again ---------------------------------
	flow_machine && touch "$FLOW/fail-apt-install"
	eq "fresh, apt fails: purges our kernel again" \
		"1|$SIM nvidia-dkms-620-open=$NV|$APTI install $IMG $HDR $NDEB nvidia-dkms-620-open=$NV|$APTI purge linux-image-$R linux-headers-$R" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	flow_machine && touch "$FLOW/fail-hook"
	eq "fresh, NVIDIA doesn't build: purges our kernel again, before the initramfs and GRUB" \
		"1|$SIM nvidia-dkms-620-open=$NV|$APTI install $IMG $HDR $NDEB nvidia-dkms-620-open=$NV|dkms-n1x-nvidia $R|$APTI purge linux-image-$R linux-headers-$R" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	eq "fresh, NVIDIA doesn't build: says where DKMS's log is, and that the N1x has no other driver" 1 \
		"$(flow_err | grep -cxF "ERROR: the NVIDIA $FLOW_OURS driver did not build for $R (see above; /var/lib/dkms/nvidia/$FLOW_OURS/build/make.log), and the N1x has no other display driver. Fix that and run install.sh again; sudo bash scripts/install.sh --remove takes away the rest")"
	# The hook ran, but DKMS has another version installed (ours didn't build: dpkg-query failed,
	# and the hook installed Ubuntu's): that is not ours, so it fails too.
	# shellcheck disable=SC2016 # expanded by the stand-in
	flow_machine && printf '#!/bin/bash\necho "dkms-n1x-nvidia $*" >>"$FLOW/log"\necho "nvidia/620.85.02, $1, arm64: installed" >>"$FLOW/dkms-status"\n' >"$FLOW/bin/dkms-n1x-nvidia"
	eq "fresh, the hook installs Ubuntu's, not ours: fails, purges our kernel again, and that build" \
		"1|dkms-n1x-nvidia $R|$APTI purge linux-image-$R linux-headers-$R|dkms unbuild -m nvidia -v 620.85.02 -k $R -a arm64|1" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log | cut -d'|' -f3-)|$(grep -c "^WARNING: DKMS has no nvidia $FLOW_OURS installed for $R$" "$FLOW/err")"
	# EGA-03: what it says is true: the kernel had a driver, Ubuntu's, but not the one it was for.
	eq "fresh, the hook installs Ubuntu's, not ours: says it took the kernel off rather than leave it on Ubuntu's" \
		"ERROR: the NVIDIA $FLOW_OURS driver did not build for $R (see above; /var/lib/dkms/nvidia/$FLOW_OURS/build/make.log). install.sh took $R off again rather than leave it on DKMS's nvidia/620.85.02, which is not the driver this install is for (Ubuntu's, without patches/nvidia/0009). Fix that and run install.sh again; sudo bash scripts/install.sh --remove takes away the rest" \
		"$(flow_err)"
	# shellcheck disable=SC2016 # expanded by the stand-in
	flow_machine && printf '#!/bin/bash\necho "nvidia/620.85.02-n1x0, $1, arm64: installed" >>"$FLOW/dkms-status"\n' >"$FLOW/bin/dkms-n1x-nvidia"
	eq "fresh, the hook leaves another build of ours: names it, not as Ubuntu's" \
		"1|ERROR: the NVIDIA $FLOW_OURS driver did not build for $R (see above; /var/lib/dkms/nvidia/$FLOW_OURS/build/make.log). install.sh took $R off again rather than leave it on DKMS's nvidia/620.85.02-n1x0, which is not the driver this install is for. Fix that and run install.sh again; sudo bash scripts/install.sh --remove takes away the rest" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_err)"
	# The early i2c-hid load of n1x3/n1x4 goes before the refresh (so the refresh drops it), on a P16.
	flow_machine && touch "$FLOW/fail-update-initramfs" && mkdir -p "$FLOW/dracut"
	printf '# Generated by n1x-kernel-ubuntu (scripts/install.sh)\n' >"$FLOW/dracut/50-i2c-hid-early.conf"
	eq "update-initramfs fails: stops before GRUB, our early-load drop-in already gone" "1|update-initramfs -u -k all|gone" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log | cut -d'|' -f4-)|$([[ -e $FLOW/dracut/50-i2c-hid-early.conf ]] && echo there || echo gone)"
	eq "update-initramfs fails: says so" "ERROR: update-initramfs failed (see above; is /boot full?); fix that and run install.sh again, or go back with --remove" "$(flow_err)"
	flow_machine && touch "$FLOW/fail-update-grub"
	eq "update-grub fails: says so" "1|update-grub|ERROR: update-grub failed (see above); fix that and run install.sh again, or go back with --remove" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log | cut -d'|' -f5-)|$(flow_err)"

	# --- Ubuntu's DKMS package installed already: install.sh doesn't own it ------------------------
	flow_machine && echo "ii nvidia-dkms-620-open=$NV" >>"$FLOW/dpkg-db" && mv "$FLOW/bin/dkms.off" "$FLOW/bin/dkms"
	eq "DKMS package already there: not asked for, not recorded" "0|$SIM|$APTI install $IMG $HDR $NDEB|nvidia.conf " \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log | cut -d'|' -f1-2)|$(flow_ours)"

	# --- a user space our NVIDIA package is not for (N3): Ubuntu's driver, unpatched ---------------
	# As Ubuntu leaves it after an update: the old version's firmware package stays (autoremove).
	NV3=620.85.03-0ubuntu0.26.04.1
	flow_machine && sed -i "s/=$NV$/=$NV3/" "$FLOW/dpkg-db" && echo "ii nvidia-firmware-620-620.85.02=$NV" >>"$FLOW/dpkg-db"
	eq "another user space: installs the kernel and Ubuntu's DKMS package, not ours, and builds Ubuntu's" \
		"0|apt-get -s -q install $IMG $HDR nvidia-dkms-620-open=$NV3|$APTI install $IMG $HDR nvidia-dkms-620-open=$NV3|dkms install -m nvidia -v 620.85.03 -k $R -a arm64|update-initramfs -u -k all|update-grub" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	eq "another user space: warns that 0009 is not applied, how to fix it, and what it does instead" 1 \
		"$(grep -c "^WARNING: patches/nvidia/0009 is not applied: the NVIDIA user space is 620.85.03 and $FLOW_PKG is for 620.85.02, so DKMS uses Ubuntu's unpatched driver (USB-C outputs show as Unknown-N). Rebuild it: docs/rebase.md. install.sh installs Ubuntu's nvidia-dkms-620-open 620.85.03 for $R instead, as before$" "$FLOW/err")"
	eq "another user space: DKMS has Ubuntu's for our kernel, our package is not installed" "nvidia/620.85.03, $R, arm64: installed|0" \
		"$(cat "$FLOW/dkms-status")|$(grep -c " $FLOW_PKG=" "$FLOW/dpkg-db")"
	unset NV3

	# --- refusals: nothing is changed ---------------------------------------------------------------
	refused() { # refused NAME ERROR-PATTERN: install.sh failed, changed nothing and said why
		local rc
		rc=$(flow_install --debs "$FLOW/debs")
		eq "$1" "1|$3|none|1" "$rc|$(flow_log)|$(flow_ours)|$(flow_err | grep -c -- "$2")"
	}
	flow_machine && echo 'SecureBoot enabled' >"$FLOW/sb"
	refused "refuses with Secure Boot on" '^ERROR: Secure Boot is on. This kernel is signed with a throwaway build key' ""
	flow_machine && printf 'VERSION_ID="24.04"\n' >"$FLOW/os-release"
	refused "refuses another Ubuntu" '^ERROR: Ubuntu 26.04 only$' ""
	flow_machine && echo amd64 >"$FLOW/arch"
	refused "refuses another architecture" '^ERROR: arm64 only$' ""
	flow_machine && rm -r "$FLOW/pci/000f:01:00.0"
	refused "refuses a machine without an N1x GPU" '^ERROR: no RTX Spark N1X GPU' ""
	flow_machine && printf 'x' >>"$FLOW/debs/linux-headers-${R}_${R}_arm64.deb"
	refused "refuses a package that doesn't match SHA256SUMS" '^ERROR: package checksums do not match F/debs/SHA256SUMS$' ""
	flow_machine && rm "$FLOW/debs/SHA256SUMS"
	refused "refuses without SHA256SUMS" '^ERROR: missing F/debs/SHA256SUMS$' ""
	flow_machine && rm "$FLOW/debs/linux-headers-${R}_${R}_arm64.deb"
	refused "refuses without a package" "^ERROR: missing $HDR (run scripts/build.sh)$" ""
	flow_machine && rm "$FLOW/debs/${FLOW_PKG}_${FLOW_OURS}_arm64.deb"
	refused "refuses without our NVIDIA package" "^ERROR: see above (run scripts/build.sh)$" ""
	eq "... and names it" 1 "$(grep -c "^missing $FLOW/debs/${FLOW_PKG}_<version>_arm64.deb$" "$FLOW/err")"
	flow_machine && flow_deb "$FLOW/debs" "$FLOW_PKG" 620.85.02-n1x2 && (cd "$FLOW/debs" && sha256sum ./*.deb >SHA256SUMS)
	refused "refuses two of our NVIDIA packages" "^ERROR: see above (run scripts/build.sh)$" ""
	eq "... and names them" 1 "$(grep -c "^more than one $FLOW_PKG package in $FLOW/debs: ${FLOW_PKG}_620.85.02-n1x1_arm64.deb ${FLOW_PKG}_620.85.02-n1x2_arm64.deb$" "$FLOW/err")"
	flow_machine && sed -i "/$FLOW_PKG/d" "$FLOW/debs/SHA256SUMS"
	refused "refuses a package SHA256SUMS doesn't list" "^ERROR: F/debs/SHA256SUMS does not list ${FLOW_PKG}_${FLOW_OURS}_arm64.deb$" ""
	flow_machine && sed -i "/linux-image/d" "$FLOW/debs/SHA256SUMS"
	refused "refuses a kernel package SHA256SUMS doesn't list" "^ERROR: F/debs/SHA256SUMS does not list linux-image-${R}_${R}_arm64.deb$" ""
	flow_machine && touch "$FLOW/legacy-pin"
	refused "refuses an install of the 7.3 kernels" '^ERROR: this machine has an install of the 7.3 n1x kernels' ""
	flow_machine && sed -i "s/^ii nvidia-utils-620=.*/ii nvidia-utils-620=620.73.04-0ubuntu0.26.04.1/" "$FLOW/dpkg-db"
	refused "refuses NVIDIA packages of two versions" '^ERROR: see above; nothing was changed$' ""
	# What apt would do is checked before anything changes.
	flow_machine && printf 'Remv linux-image-7.0.0-2027-nvidia-bos [7.0.0-2027.28]\n' >"$FLOW/sim"
	refused "refuses a transaction that removes Canonical's kernel, after simulating it only" \
		"^ERROR: apt would also remove linux-image-7.0.0-2027-nvidia-bos; stopping: nothing was changed$" "$SIM nvidia-dkms-620-open=$NV"
	flow_machine && printf 'Inst nvidia-utils-620 [%s] (620.90.07-0ubuntu1 x [arm64])\n' "$NV" >"$FLOW/sim"
	refused "refuses a transaction that changes the NVIDIA user space" "^ERROR: apt would also change nvidia-utils-620" "$SIM nvidia-dkms-620-open=$NV"
	flow_machine && touch "$FLOW/fail-sim"
	refused "refuses what apt can't do" '^ERROR: apt cannot do this (see above): nothing was changed$' "$SIM nvidia-dkms-620-open=$NV"
	flow_machine && printf 'BUILD_EXCLUSIVE_KERNEL="^6"\n' >"$FLOW/x" && mkdir -p "$FLOW/dkms" && mv "$FLOW/x" "$FLOW/dkms/nvidia.conf"
	eq "refuses someone else's /etc/dkms/nvidia.conf, before apt installs" "1|$SIM nvidia-dkms-620-open=$NV|1" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)|$(flow_err | grep -c '^ERROR: F/dkms/nvidia.conf was not written by install.sh')"
	flow_machine
	eq "refuses an unknown option" "1||ERROR: unknown option --bogus (see the header of _)" "$(flow_install --bogus)|$(flow_log)|$(flow_err)"

	# --- warnings that don't stop it ---------------------------------------------------------------
	flow_machine && touch "$FLOW/boot/vmlinuz-7.3.6-n1x10" && rm "$FLOW/dmi"
	eq "a 7.3 kernel left, and not a P16: warns, installs" "0|1|1" "$(flow_install --debs "$FLOW/debs")|$(grep -c '^WARNING: 7.3.6-n1x10, a 7.3 n1x kernel, is still installed' "$FLOW/err")|$(grep -c "^WARNING: tested on the ASUS ProArt P16 H7607BA only; this is a machine without $FLOW/dmi" "$FLOW/err")"
	flow_machine && printf 'GRUB_DEFAULT=saved\n' >"$FLOW/grub"
	eq "GRUB_DEFAULT=saved: warns before and after, installs" "0|2" "$(flow_install --debs "$FLOW/debs")|$(grep -c '^WARNING: GRUB_DEFAULT=saved: GRUB boots the entry saved last' "$FLOW/err")"
	unset -f refused
	unset FLOW R NV IMG HDR NDEB APTI SIM
else
	skip "install.sh flow" "no dpkg-deb"
fi
