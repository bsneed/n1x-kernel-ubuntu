# SPDX-License-Identifier: GPL-2.0-only
# Tests of an upgrade with scripts/install.sh as a whole: n1x1 installed, then n1x2 (N1X_REVISION
# raised) installed next to it, then --remove, which purges both. With the stand-ins of
# tests/lib-flow.sh on a fake machine; the call log shows what would have changed.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. tests/lib-flow.sh
if command -v dpkg-deb >/dev/null; then
	FLOW=$T/flow-upgrade
	R1=$FLOW_REL R2=${FLOW_REL%1}2 NV=$FLOW_NV
	IMG2=F/debs2/linux-image-${R2}_${R2}_arm64.deb HDR2=F/debs2/linux-headers-${R2}_${R2}_arm64.deb
	NDEB2=F/debs2/${FLOW_PKG}_${FLOW_OURS}_arm64.deb
	APTI="apt-get -y -q -o Dpkg::Options::=--force-confold"
	BOTH="linux-image-$R1 linux-headers-$R1 linux-image-$R2 linux-headers-$R2"
	# n1x1 installed (by install.sh, with Ubuntu's DKMS package), n1x2 built in debs2, and a
	# checkout whose sources say N1X_REVISION=2.
	upgradable() {
		flow_machine
		[[ $(flow_install --debs "$FLOW/debs") -eq 0 ]] || echo "upgradable: install.sh failed: $(cat "$FLOW/err")" >&2
		mkdir -p "$FLOW/debs2" "$FLOW/repo"
		flow_deb "$FLOW/debs2" "linux-image-$R2" "$R2" "/boot/vmlinuz-$R2"
		flow_deb "$FLOW/debs2" "linux-headers-$R2" "$R2"
		flow_deb "$FLOW/debs2" "$FLOW_PKG" "$FLOW_OURS"
		(cd "$FLOW/debs2" && sha256sum ./*.deb >SHA256SUMS)
		sed 's/^N1X_REVISION=.*/N1X_REVISION=2/' sources >"$FLOW/repo/sources"
		flow_grub_cfg "$R2" >"$FLOW/grub.cfg-next"
		: >"$FLOW/log"
	}
	up_install() { FLOW_REPO=$FLOW/repo flow_install --debs "$FLOW/debs2"; }
	pkgs() { cut -d' ' -f2 "$FLOW/dpkg-db" | paste -sd' '; } # pkgs: what dpkg has, name=version

	upgradable
	eq "upgrade: n1x2 installs next to n1x1, without Ubuntu's DKMS package (there), and ours builds for it" \
		"0|apt-get -s -q install $IMG2 $HDR2 $NDEB2|$APTI install $IMG2 $HDR2 $NDEB2|dkms-n1x-nvidia $R2|update-initramfs -u -k all|update-grub" \
		"$(up_install)|$(flow_log)"
	eq "upgrade: Canonical's kernel, n1x1 and n1x2 are installed" \
		"nvidia-kernel-common-620=$NV nvidia-utils-620=$NV linux-image-7.0.0-2027-nvidia-bos=7.0.0-2027.28 linux-image-$R1=$R1 linux-headers-$R1=$R1 nvidia-dkms-620-open=$NV linux-image-$R2=$R2 linux-headers-$R2=$R2 $FLOW_PKG=$FLOW_OURS" \
		"$(pkgs)"
	eq "upgrade: DKMS has ours for both, not for Canonical's" \
		"nvidia/$FLOW_OURS, $R1, arm64: installed|nvidia/$FLOW_OURS, $R2, arm64: installed" "$(paste -sd'|' "$FLOW/dkms-status")"
	eq "upgrade: the record of the DKMS package stays, and GRUB boots n1x2" "record:nvidia-dkms-620-open nvidia.conf |1" \
		"$(flow_ours)|$(grep -c "^==> GRUB boots $R2 by default" "$FLOW/out")"
	: >"$FLOW/log"
	eq "upgrade, then remove: purges both of ours and the DKMS package, in one transaction" \
		"0|apt-get -s -q purge $BOTH $FLOW_PKG nvidia-dkms-620-open|$APTI purge $BOTH $FLOW_PKG nvidia-dkms-620-open|update-initramfs -u -k all|update-grub" \
		"$(flow_install --remove)|$(flow_log)"
	eq "upgrade, then remove: Canonical's kernel and the user space stay; nothing of ours is left" \
		"nvidia-kernel-common-620=$NV nvidia-utils-620=$NV linux-image-7.0.0-2027-nvidia-bos=7.0.0-2027.28||none|none" \
		"$(pkgs)|$(cat "$FLOW/dkms-status")|$(flow_boot)|$(flow_ours)"

	# NVIDIA doesn't build for n1x2: only n1x2 goes again; n1x1 keeps its driver.
	upgradable && cp "$FLOW/dkms-status" "$FLOW/dkms-status.n1x1" && touch "$FLOW/fail-hook"
	eq "upgrade, NVIDIA doesn't build for n1x2: purges n1x2 only" \
		"1|apt-get -s -q install $IMG2 $HDR2 $NDEB2|$APTI install $IMG2 $HDR2 $NDEB2|dkms-n1x-nvidia $R2|$APTI purge linux-image-$R2 linux-headers-$R2" \
		"$(up_install)|$(flow_log)"
	eq "upgrade, NVIDIA doesn't build for n1x2: n1x1 and its build stay" "linux-image-$R1=$R1|linux-headers-$R1=$R1|$(cat "$FLOW/dkms-status.n1x1")|vmlinuz-$R1" \
		"$(pkgs | tr ' ' '\n' | grep -e "-$R1=" -e "-$R2=" | paste -sd'|')|$(cat "$FLOW/dkms-status")|$(flow_boot)"

	# The DKMS package not ours to purge: the builds the kernel's hook leaves (dpkg's arch, from
	# nvidia-dkms's postinst) come off for both kernels, after the purge.
	upgradable && [[ $(up_install) -eq 0 ]] && rm "$FLOW/state/installed-by-install.sh"
	printf 'nvidia/620.85.02, %s, arm64: installed\n' "$R1" "$R2" >>"$FLOW/dkms-status"
	: >"$FLOW/log"
	eq "upgrade, then remove without the record: purges both, then unbuilds what is left of each" \
		"0|apt-get -s -q purge $BOTH $FLOW_PKG|$APTI purge $BOTH $FLOW_PKG|dkms unbuild -m nvidia -v 620.85.02 -k $R1 -a arm64|dkms unbuild -m nvidia -v 620.85.02 -k $R2 -a arm64|update-initramfs -u -k all|update-grub|" \
		"$(flow_install --remove)|$(flow_log)|$(cat "$FLOW/dkms-status")"
	unset -f upgradable up_install pkgs
	unset FLOW R1 R2 NV IMG2 HDR2 NDEB2 APTI BOTH
else
	skip "install.sh upgrade flow" "no dpkg-deb"
fi
