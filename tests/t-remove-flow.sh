# SPDX-License-Identifier: GPL-2.0-only
# Tests of scripts/install.sh --remove as a whole, after an install, with the stand-ins of
# tests/lib-flow.sh on a fake machine; the call log shows what would have changed.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. tests/lib-flow.sh
if command -v dpkg-deb >/dev/null; then
	FLOW=$T/flow-remove
	R=$FLOW_REL NV=$FLOW_NV
	APTI="apt-get -y -q -o Dpkg::Options::=--force-confold"
	# Our packages: the kernel's two and our NVIDIA package, which --remove purges whenever dpkg has them.
	OURS="linux-image-$R linux-headers-$R $FLOW_PKG"
	installed() { # installed: install.sh has installed our kernel, our NVIDIA package and Ubuntu's
		flow_machine
		[[ $(flow_install --debs "$FLOW/debs") -eq 0 ]] || echo "installed: install.sh failed: $(cat "$FLOW/err")" >&2
		: >"$FLOW/log"
	}
	db() { cut -d' ' -f2 "$FLOW/dpkg-db" | cut -d= -f1 | paste -sd' '; } # db: the packages dpkg has

	installed
	# The kernel's removal hook and the DKMS packages' prerms take DKMS's builds off, so there is
	# nothing left to unbuild; our package's postrm finds no n1x kernel to hand back to Ubuntu's.
	eq "remove: simulates the purge, purges, refreshes, updates GRUB" \
		"0|apt-get -s -q purge $OURS nvidia-dkms-620-open|$APTI purge $OURS nvidia-dkms-620-open|update-initramfs -u -k all|update-grub" \
		"$(flow_install --remove)|$(flow_log)"
	eq "remove: DKMS has no build left, and our kernel's image is gone" "|none" \
		"$(cat "$FLOW/dkms-status")|$(flow_boot)"
	eq "remove: Canonical's kernel and the NVIDIA user space stay" \
		"nvidia-kernel-common-620 nvidia-utils-620 linux-image-7.0.0-2027-nvidia-bos" "$(db)"
	eq "remove: nothing of ours is left in DKMS, /boot or install.sh's files" "|none|none" "$(cat "$FLOW/dkms-status")|$(flow_boot)|$(flow_ours)"
	eq "remove: its record and the DKMS setting are gone" "none|no state" \
		"$(flow_ours)|$([[ -e $FLOW/state ]] && echo state || echo no state)"
	eq "remove: says GRUB boots Canonical's kernel" "Removed. GRUB boots the newest of Canonical's kernels again." "$(tail -1 "$FLOW/out")"
	: >"$FLOW/log"
	eq "remove again: nothing to purge, the rest is done again" "0|update-initramfs -u -k all|update-grub" "$(flow_install --remove)|$(flow_log)"

	# --- Ubuntu's DKMS package goes only if install.sh installed it, and dpkg still has it ----------
	installed && sed -i '/ nvidia-dkms-620-open=/d' "$FLOW/dpkg-db"
	eq "remove: the recorded DKMS package, purged already, is not asked for" "0|apt-get -s -q purge $OURS" \
		"$(flow_install --remove)|$(flow_log | cut -d'|' -f1)"
	installed && sed -i 's/^ii \(nvidia-dkms-620-open=\)/rc \1/' "$FLOW/dpkg-db"
	eq "remove: the recorded DKMS package with only its config left is purged" "0|apt-get -s -q purge $OURS nvidia-dkms-620-open" \
		"$(flow_install --remove)|$(flow_log | cut -d'|' -f1)"
	installed && rm "$FLOW/state/installed-by-install.sh"
	eq "remove: without the record, the DKMS package stays" "0|apt-get -s -q purge $OURS|1" \
		"$(flow_install --remove)|$(flow_log | cut -d'|' -f1)|$(grep -c ' nvidia-dkms-620-open=' "$FLOW/dpkg-db")"
	# With the DKMS package staying, a build under dpkg's arch (nvidia-dkms's postinst made it), which
	# the kernel's removal hook doesn't find, is unbuilt after the purge.
	installed && rm "$FLOW/state/installed-by-install.sh" && echo "nvidia/620.85.02, $R, arm64: installed" >>"$FLOW/dkms-status"
	eq "remove: purges, then unbuilds the build the kernel's hook left" \
		"0|apt-get -s -q purge $OURS|$APTI purge $OURS|dkms unbuild -m nvidia -v 620.85.02 -k $R -a arm64|update-initramfs -u -k all|update-grub|" \
		"$(flow_install --remove)|$(flow_log)|$(cat "$FLOW/dkms-status")"
	# A record that names something else is not taken for one: only nvidia-dkms-<branch>-open.
	for rec in nvidia-dkms-620 nvidia-dkms-620-open-x 'nvidia-dkms-620-open linux-image-7.0.0-2027-nvidia-bos' nvidia-driver-620-open; do
		installed && printf '%s\n' "$rec" >"$FLOW/state/installed-by-install.sh"
		printf 'ii %s=%s\n' "${rec%% *}" "$NV" >>"$FLOW/dpkg-db"
		eq "remove: a record of '$rec' purges nothing but ours" "0|apt-get -s -q purge $OURS" \
			"$(flow_install --remove)|$(flow_log | cut -d'|' -f1)"
	done

	# --- our NVIDIA package, with or without our kernels --------------------------------------------
	installed && sed -i "/ linux-\(image\|headers\)-$R=/d" "$FLOW/dpkg-db"
	eq "remove: our NVIDIA package, without our kernels, is purged" "0|apt-get -s -q purge $FLOW_PKG nvidia-dkms-620-open" \
		"$(flow_install --remove)|$(flow_log | cut -d'|' -f1)"
	installed && sed -i "s/^ii \($FLOW_PKG=\)/rc \1/" "$FLOW/dpkg-db"
	eq "remove: our NVIDIA package with only its config left is purged" "0|apt-get -s -q purge $OURS nvidia-dkms-620-open" \
		"$(flow_install --remove)|$(flow_log | cut -d'|' -f1)"
	installed && sed -i "/ $FLOW_PKG=/d" "$FLOW/dpkg-db"
	eq "remove: without our NVIDIA package, the kernels and Ubuntu's are purged" "0|apt-get -s -q purge linux-image-$R linux-headers-$R nvidia-dkms-620-open" \
		"$(flow_install --remove)|$(flow_log | cut -d'|' -f1)"
	# Ubuntu's DKMS package not ours to purge, and our kernel purged by hand before: our package's
	# postrm has no n1x kernel to hand back; DKMS keeps Ubuntu's module, with no build.
	installed && rm "$FLOW/state/installed-by-install.sh" && sed -i "/ linux-\(image\|headers\)-$R=/d" "$FLOW/dpkg-db" && rm "$FLOW/boot/vmlinuz-$R"
	sed -i "/, $R, /d" "$FLOW/dkms-status"
	eq "remove: only our NVIDIA package to purge; Ubuntu's stays, with no build" "0|apt-get -s -q purge $FLOW_PKG|$APTI purge $FLOW_PKG|update-initramfs -u -k all|update-grub||1" \
		"$(flow_install --remove)|$(flow_log)|$(cat "$FLOW/dkms-status")|$(grep -c " nvidia-dkms-620-open=" "$FLOW/dpkg-db")"

	# --- the running kernel ------------------------------------------------------------------------
	installed && echo "$R" >"$FLOW/uname-r"
	eq "remove the running kernel: warns, and says to reboot" "0|1|Removed. GRUB boots the newest of Canonical's kernels again; reboot." \
		"$(flow_install --remove)|$(grep -c "^WARNING: removing the running kernel $R: reboot afterwards" "$FLOW/err")|$(tail -1 "$FLOW/out")"

	# --- what stops it -----------------------------------------------------------------------------
	installed && printf 'Purg linux-image-7.0.0-2027-nvidia-bos [7.0.0-2027.28]\n' >"$FLOW/sim"
	eq "remove: stops, after simulating only, when Canonical's kernel would go" \
		"1|apt-get -s -q purge $OURS nvidia-dkms-620-open|record:nvidia-dkms-620-open nvidia.conf |1" \
		"$(flow_install --remove)|$(flow_log)|$(flow_ours)|$(flow_err | grep -c "^ERROR: apt would also remove linux-image-7.0.0-2027-nvidia-bos; stopping: nothing was changed$")"
	installed && touch "$FLOW/fail-apt-purge"
	eq "remove: a failed purge stops it, and the record stays" "1|apt-get -s -q purge $OURS nvidia-dkms-620-open|$APTI purge $OURS nvidia-dkms-620-open|record:nvidia-dkms-620-open nvidia.conf " \
		"$(flow_install --remove)|$(flow_log)|$(flow_ours)"
	eq "remove: a failed purge leaves our kernel its NVIDIA driver" "nvidia/$FLOW_OURS, $R, arm64: installed|ii" \
		"$(cat "$FLOW/dkms-status")|$(grep " linux-image-$R=" "$FLOW/dpkg-db" | cut -d' ' -f1)"
	eq "remove: says so, and nothing else" "ERROR: purging $OURS nvidia-dkms-620-open failed (see above); fix that and run --remove again" "$(sed "s|$FLOW|F|g" "$FLOW/err" | grep -e ^ERROR -e ^WARNING)"
	# apt may remove nvidia-dkms-620-open (its prerm takes every build) before it fails on ours.
	installed && touch "$FLOW/fail-apt-purge" && : >"$FLOW/dkms-status"
	eq "remove: a failed purge that left our kernel without a driver says not to boot it" "1|1" \
		"$(flow_install --remove)|$(grep -c "^WARNING: $R is still installed, and DKMS has no NVIDIA driver for it any more, so it boots without a display driver; GRUB boots it by default if it is the newest kernel. Until this succeeds, boot Canonical's kernel from GRUB's Advanced options$" "$FLOW/err")"
	installed && touch "$FLOW/fail-update-grub"
	eq "remove: a failed update-grub stops it before the record goes" "1|record:nvidia-dkms-620-open " "$(flow_install --remove)|$(flow_ours)"
	installed && touch "$FLOW/legacy-pin"
	eq "remove: refuses an install of the 7.3 kernels, before anything" "1||1" \
		"$(flow_install --remove)|$(flow_log)|$(flow_err | grep -c '^ERROR: this machine has an install of the 7.3 n1x kernels')"

	# --- a 7.3 kernel left over (its install.sh's state gone) is purged with ours -------------------
	installed && printf 'ii %s\n' linux-image-7.3.6-n1x10=7.3.6-n1x10 linux-headers-7.3.6-n1x10=7.3.6-n1x10 >>"$FLOW/dpkg-db"
	eq "remove: a 7.3 kernel package is ours too" "0|apt-get -s -q purge linux-image-$R linux-headers-$R linux-image-7.3.6-n1x10 linux-headers-7.3.6-n1x10 $FLOW_PKG nvidia-dkms-620-open" \
		"$(flow_install --remove)|$(flow_log | cut -d'|' -f1)"
	unset -f installed db
	unset FLOW R NV APTI OURS rec
else
	skip "install.sh --remove flow" "no dpkg-deb"
fi
