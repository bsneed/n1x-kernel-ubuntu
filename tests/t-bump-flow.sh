# SPDX-License-Identifier: GPL-2.0-only
# Tests of scripts/install.sh as a whole after Ubuntu moved the NVIDIA user space on (N3): our
# kernel and our NVIDIA package 620.85.02-n1x1 installed, then the user space and Ubuntu's DKMS
# package at 620.85.03, whose build took our kernel over (ours left built). Then install.sh run
# again as it is, and with our package rebuilt for 620.85.03 (docs/rebase.md). With the stand-ins
# of tests/lib-flow.sh on a fake machine; the call log shows what would have changed.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. tests/lib-flow.sh
if command -v dpkg-deb >/dev/null; then
	FLOW=$T/flow-bump
	R=$FLOW_REL NV=$FLOW_NV NV3=620.85.03-0ubuntu0.26.04.1 O3=620.85.03-n1x1
	IMG=F/debs/linux-image-${R}_${R}_arm64.deb HDR=F/debs/linux-headers-${R}_${R}_arm64.deb
	APTI="apt-get -y -q -o Dpkg::Options::=--force-confold"
	# bumped: installed with ours, then apt full-upgrade to 620.85.03, as the rehearsal saw it.
	bumped() {
		flow_machine
		[[ $(flow_install --debs "$FLOW/debs") -eq 0 ]] || echo "bumped: install.sh failed: $(cat "$FLOW/err")" >&2
		sed -i -e "s/^ii nvidia-kernel-common-620=.*/ii nvidia-kernel-common-620=$NV3/" -e "s/^ii nvidia-utils-620=.*/ii nvidia-utils-620=$NV3/" \
			-e "s/^ii nvidia-dkms-620-open=.*/ii nvidia-dkms-620-open=$NV3/" "$FLOW/dpkg-db"
		echo "ii nvidia-firmware-620-620.85.02=$NV" >>"$FLOW/dpkg-db"
		printf 'nvidia/%s, %s, arm64: %s\n' "$FLOW_OURS" "$R" built 620.85.03 "$R" installed >"$FLOW/dkms-status"
		: >"$FLOW/log"
	}
	pkgs() { grep -e nvidia-dkms -e "$FLOW_PKG" "$FLOW/dpkg-db" | cut -d' ' -f2 | paste -sd' '; }

	# (i) install.sh again, with the 620.85.02-n1x1 it installed: it installs neither NVIDIA package.
	bumped && cp "$FLOW/dkms-status" "$FLOW/dkms-status.0"
	eq "bumped, install.sh again: installs only the kernel's packages, builds nothing" \
		"0|apt-get -s -q install $IMG $HDR|$APTI install $IMG $HDR|update-initramfs -u -k all|update-grub" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	eq "bumped, install.sh again: DKMS as it was, both NVIDIA packages at their versions" \
		"$(paste -sd'|' "$FLOW/dkms-status.0")|$FLOW_PKG=$FLOW_OURS nvidia-dkms-620-open=$NV3" "$(paste -sd'|' "$FLOW/dkms-status")|$(pkgs)"
	eq "bumped, install.sh again: warns that 0009 is not applied and names the fix" 1 \
		"$(grep -c "^WARNING: patches/nvidia/0009 is not applied: the NVIDIA user space is 620.85.03 and $FLOW_PKG is for 620.85.02, .* Rebuild it: docs/rebase.md. install.sh installs Ubuntu's nvidia-dkms-620-open 620.85.03 for $R instead, as before$" "$FLOW/err")"

	# (ii) our package rebuilt for 620.85.03 (rebase.md), installed over 620.85.02-n1x1.
	bumped && rm "$FLOW/debs/${FLOW_PKG}_${FLOW_OURS}_arm64.deb"
	flow_deb "$FLOW/debs" "$FLOW_PKG" "$O3" && (cd "$FLOW/debs" && sha256sum ./*.deb >SHA256SUMS)
	eq "rebuilt for 620.85.03: a new version, installed over the old; its hook hands the kernel over" \
		"0|apt-get -s -q install $IMG $HDR F/debs/${FLOW_PKG}_${O3}_arm64.deb|$APTI install $IMG $HDR F/debs/${FLOW_PKG}_${O3}_arm64.deb|dkms-n1x-nvidia $R|update-initramfs -u -k all|update-grub" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	eq "rebuilt for 620.85.03: DKMS has ours only for our kernel; Ubuntu's package stays installed" \
		"nvidia/$O3, $R, arm64: installed|nvidia-dkms-620-open=$NV3 $FLOW_PKG=$O3" "$(paste -sd'|' "$FLOW/dkms-status")|$(pkgs)"
	eq "rebuilt for 620.85.03: says what it installs, and doesn't warn" "1|" \
		"$(grep -c "^==> Installing $R with $FLOW_PKG $O3$" "$FLOW/out")|$(grep '^WARNING' "$FLOW/err")"
	: >"$FLOW/log"
	eq "rebuilt for 620.85.03: a re-run builds nothing" "0|apt-get -s -q install $IMG $HDR F/debs/${FLOW_PKG}_${O3}_arm64.deb|$APTI install $IMG $HDR F/debs/${FLOW_PKG}_${O3}_arm64.deb|update-initramfs -u -k all|update-grub" \
		"$(flow_install --debs "$FLOW/debs")|$(flow_log)"
	unset -f bumped pkgs
	unset FLOW R NV NV3 O3 IMG HDR APTI
else
	skip "install.sh bump flow" "no dpkg-deb"
fi
