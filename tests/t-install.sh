# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib-install.sh with stand-ins for dpkg-query and mokutil, and fake roots.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. scripts/lib-nvidia.sh
. scripts/lib-install.sh

# --- our kernel packages ----------------------------------------------------------------------
eq "n1x kernel packages" "linux-image-7.0.0-2027.28-n1x1 linux-headers-7.0.0-2027.28-n1x1 linux-image-7.0.0-2027.28-n1x2" \
	"$(printf '%s\n' 'ii linux-image-7.0.0-2027.28-n1x1' 'ii linux-headers-7.0.0-2027.28-n1x1' 'iU linux-image-7.0.0-2027.28-n1x2' \
		'rc linux-image-7.0.0-2027.28-n1x0' 'un linux-image-7.0.0-2027.28-n1x3' 'ii linux-libc-dev' \
		'ii linux-image-7.0.0-2027.28-n1x1-dbg' 'ii linux-headers-7.0-2027.28-n1x1' | n1x_kernel_pkgs | paste -sd' ')"
# Canonical's packages of the kernel ours sits next to, as rtx24 has them: never ours.
CANONICAL=(linux-image-7.0.0-2027-nvidia-bos linux-image-unsigned-7.0.0-2027-nvidia-bos linux-modules-7.0.0-2027-nvidia-bos
	linux-headers-7.0.0-2027-nvidia-bos linux-nvidia-bos-headers-7.0.0-2027 linux-modules-nvidia-620-open-7.0.0-2027-nvidia-bos
	linux-modules-nvidia-620-open-nvidia-hwe-26.04 linux-main-modules-zfs-7.0.0-2027-nvidia-bos linux-nvidia-hwe-26.04
	linux-image-nvidia-hwe-26.04 linux-headers-nvidia-hwe-26.04 linux-tools-7.0.0-2027-nvidia-bos
	linux-image-7.0.0-2027-nvidia-bos-64k linux-headers-7.0.0-2028-nvidia-bos)
eq "n1x kernel packages: none of Canonical's" "" "$(printf 'ii %s\n' "${CANONICAL[@]}" | n1x_kernel_pkgs)"
eq "n1x kernel packages: a 7.3 kernel left from before is ours too" "linux-image-7.3.6-n1x10 linux-headers-7.3.6-n1x10 linux-image-7.0.0-2027.28-n1x1" \
	"$(printf '%s\n' 'ii linux-image-7.3.6-n1x10' 'ii linux-headers-7.3.6-n1x10' 'ii linux-image-7.0.0-2027.28-n1x1' | n1x_kernel_pkgs | paste -sd' ')"
eq "n1x kernel packages, n1x9 and n1x10" "linux-image-7.0.0-2027.28-n1x9 linux-image-7.0.0-2027.28-n1x10" \
	"$(printf '%s\n' 'ii linux-image-7.0.0-2027.28-n1x9' 'ii linux-image-7.0.0-2027.28-n1x10' | n1x_kernel_pkgs | paste -sd' ')"
eq "n1x kernel packages of none" "" "$(printf 'ii bash\n' | n1x_kernel_pkgs)"

# --- what an install of the 7.3 kernels left -------------------------------------------------------
LEGACY_STATE=$T/legacy-state LEGACY_PIN=$T/legacy-pin BOOT_ROOT=$T/legacy-boot
mkdir -p "$LEGACY_STATE" "$BOOT_ROOT"
eq "legacy: nothing" "1|" "$(printf 'nvidia-utils-620=620.85.02-0ubuntu0.26.04.1\nnvidia-dkms-620-open=620.85.02-0ubuntu0.26.04.1\n' | legacy_install >"$T/out"; echo "$?|$(cat "$T/out")")"
eq "legacy: our own state directory is not the old one's" "1|" \
	"$(touch "$LEGACY_STATE/installed-by-install.sh"; legacy_install </dev/null >"$T/out"; echo "$?|$(cat "$T/out")")"
touch "$LEGACY_STATE/previous-kernel"
eq "legacy: its previous-kernel" "0|$LEGACY_STATE/previous-kernel" "$(legacy_install </dev/null >"$T/out"; echo "$?|$(paste -sd' ' "$T/out")")"
rm "$LEGACY_STATE/previous-kernel" && touch "$LEGACY_STATE/nvidia-before"
eq "legacy: its nvidia-before" "0|$LEGACY_STATE/nvidia-before" "$(legacy_install </dev/null >"$T/out"; echo "$?|$(paste -sd' ' "$T/out")")"
rm "$LEGACY_STATE/nvidia-before"
eq "legacy: its NVIDIA DKMS package" "0|nvidia-n1x-dkms-620-open (installed)" \
	"$(printf 'nvidia-n1x-dkms-620-open=620.73.04-n1x11\nnvidia-utils-620=620.73.04-0ubuntu0.26.04.1\n' | legacy_install >"$T/out"; echo "$?|$(paste -sd' ' "$T/out")")"
touch "$LEGACY_PIN" "$LEGACY_STATE/previous-kernel"
eq "legacy: everything, its pin too" "0|$LEGACY_STATE/previous-kernel nvidia-n1x-dkms-620-open (installed) $LEGACY_PIN" \
	"$(printf 'nvidia-n1x-dkms-620-open=620.73.04-n1x11\n' | legacy_install >"$T/out"; echo "$?|$(paste -sd' ' "$T/out")")"
eq "legacy kernels: none" "" "$(legacy_kernels)"
touch "$BOOT_ROOT/vmlinuz-7.3.6-n1x10" "$BOOT_ROOT/vmlinuz-7.3.6-n1x9" "$BOOT_ROOT/vmlinuz-7.0.0-2027.28-n1x1" \
	"$BOOT_ROOT/vmlinuz-7.0.0-2027-nvidia-bos" "$BOOT_ROOT/vmlinuz-7.3.6-n1x10.old"
eq "legacy kernels: the 7.3 ones with an image" "7.3.6-n1x10 7.3.6-n1x9" "$(legacy_kernels | sort -rV | paste -sd' ')"
unset LEGACY_STATE LEGACY_PIN
BOOT_ROOT=/boot

# --- apt-get -s output -------------------------------------------------------------------------
# What install.sh asks for on rtx24: our packages and Ubuntu's DKMS package, which brings dkms and
# its build tools (new packages).
cat >"$T/sim" <<'SIM'
NOTE: This is only a simulation!
Inst dkms (3.2.2-1ubuntu1 Ubuntu:26.04/resolute [all])
Inst gcc-15 (15.2.0-16ubuntu1 Ubuntu:26.04/resolute [arm64])
Inst nvidia-dkms-620-open (620.85.02-0ubuntu0.26.04.1 LP-PPA-canonical-nvidia-rtx-spark:26.04/resolute [arm64])
Inst linux-image-7.0.0-2027.28-n1x1 (7.0.0-2027.28-n1x1 local-deb [arm64])
Inst linux-headers-7.0.0-2027.28-n1x1 (7.0.0-2027.28-n1x1 local-deb [arm64])
Conf dkms (3.2.2-1ubuntu1 Ubuntu:26.04/resolute [all])
Conf linux-image-7.0.0-2027.28-n1x1 (7.0.0-2027.28-n1x1 local-deb [arm64])
SIM
printf '%s\n' linux-image-7.0.0-2027.28-n1x1 linux-headers-7.0.0-2027.28-n1x1 >"$T/ours"
NV=620.85.02-0ubuntu0.26.04.1
eq "sim install: what was asked for" 0 "$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim"; echo $?)"
eq "sim install: nothing to do" 0 "$(apt_sim_check install "$T/ours" 620 "$NV" </dev/null; echo $?)"
# One of ours reinstalled over itself (apt -s says so for a .deb it reinstalls) is fine.
printf 'Inst linux-headers-7.0.0-2027.28-n1x1 [7.0.0-2027.28-n1x1] (7.0.0-2027.28-n1x1 local-deb [arm64])\n' >"$T/sim-up"
eq "sim install: one of ours changes version" 0 "$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim-up"; echo $?)"
# Canonical's packages are never removed or changed, and nothing else is either.
for c in "${CANONICAL[@]}" nvidia-driver-620-open nvidia-settings; do
	printf 'Remv %s [7.0.0-2027.28]\n' "$c" >"$T/sim-rm"
	eq "sim install: refuses to remove $c" "apt would also remove $c|1" \
		"$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim-rm")|$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim-rm" >/dev/null; echo $?)" 
	printf 'Inst %s [7.0.0-2027.28] (7.0.0-2028.29 LP-PPA-canonical-nvidia-rtx-spark:26.04/resolute [arm64])\n' "$c" >"$T/sim-ch"
	eq "sim install: refuses to change $c" "apt would also change $c (installed: 7.0.0-2027.28)|1" \
		"$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim-ch")|$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim-ch" >/dev/null; echo $?)"
done
printf 'Remv linux-image-7.0.0-2027.28-n1x1 [7.0.0-2027.28-n1x1]\n' >"$T/sim-rm"
eq "sim install: refuses to remove even ours" "apt would also remove linux-image-7.0.0-2027.28-n1x1" "$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim-rm")"
printf 'Remv nvidia-dkms-620 [620.85.02-0ubuntu0.26.04.1]\n' >"$T/sim-rm"
eq "sim install: refuses to replace another DKMS package" "apt would also remove nvidia-dkms-620" "$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim-rm")"
printf 'Inst nvidia-kernel-source-620-open (620.85.02-0ubuntu0.26.04.2 Ubuntu:26.04/resolute-updates [arm64])\nInst libpciaccess0 (0.18.1-1ubuntu4.1 Ubuntu:26.04/resolute-updates [arm64])\n' >"$T/sim-v"
eq "sim install: a 620 package of another Ubuntu revision" "apt would install nvidia-kernel-source-620-open 620.85.02-0ubuntu0.26.04.2, not $NV" \
	"$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim-v")"
printf 'Inst nvidia-dkms-620-open (620.90.07-0ubuntu0.26.04.1 x [arm64])\nInst nvidia-utils-615 (615.71.09-0ubuntu0.26.04.2 x [arm64])\n' >"$T/sim-v"
eq "sim install: another upstream version; another branch's package is not checked" "apt would install nvidia-dkms-620-open 620.90.07-0ubuntu0.26.04.1, not $NV" \
	"$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim-v")"
printf 'Inst nvidia-dkms-620-open:arm64 (620.85.02-0ubuntu0.26.04.1 x [arm64])\nRemv libfoo:arm64 [1]\n' >"$T/sim-arch"
eq "sim install: architecture qualifiers" "apt would also remove libfoo" "$(apt_sim_check install "$T/ours" 620 "$NV" <"$T/sim-arch")"
# --remove: our packages go, and nothing else, Canonical's above all; nothing is installed.
cat >"$T/sim-remove" <<'SIM'
NOTE: This is only a simulation!
Purg linux-image-7.0.0-2027.28-n1x1 [7.0.0-2027.28-n1x1]
Purg linux-headers-7.0.0-2027.28-n1x1 [7.0.0-2027.28-n1x1]
Purg nvidia-dkms-620-open [620.85.02-0ubuntu0.26.04.1]
SIM
printf '%s\n' linux-image-7.0.0-2027.28-n1x1 linux-headers-7.0.0-2027.28-n1x1 nvidia-dkms-620-open >"$T/purge"
eq "sim remove: what was asked for" 0 "$(apt_sim_check remove "$T/purge" <"$T/sim-remove"; echo $?)"
for c in "${CANONICAL[@]}" nvidia-driver-620-open dkms; do
	printf 'Remv %s [7.0.0-2027.28]\n' "$c" >"$T/sim-rm"
	eq "sim remove: refuses to remove $c" "apt would also remove $c" "$(apt_sim_check remove "$T/purge" <"$T/sim-rm")"
done
printf 'Inst nvidia-dkms-620 (620.85.02-0ubuntu0.26.04.1 x [arm64])\n' >"$T/sim-in"
eq "sim remove: refuses to install anything (another DKMS package in place of Ubuntu's)" "apt would also install nvidia-dkms-620|1" \
	"$(apt_sim_check remove "$T/purge" <"$T/sim-in")|$(apt_sim_check remove "$T/purge" <"$T/sim-in" >/dev/null; echo $?)"
eq "sim remove: an empty list allows nothing" "apt would also remove linux-image-7.0.0-2027.28-n1x1" \
	"$(head -2 "$T/sim-remove" | apt_sim_check remove /dev/null)"
unset NV

# --- a rebuilt .deb with the same version ------------------------------------------------------
if command -v dpkg-deb >/dev/null; then
	mkdeb() { # mkdeb DIR CONTENT [md5sums]
		mkdir -p "$T/$1/DEBIAN" "$T/$1/usr/share/n1x"
		printf 'Package: n1x-test\nVersion: 1.0-n1x1\nArchitecture: all\nMaintainer: t <t@t>\nDescription: t\n' >"$T/$1/DEBIAN/control"
		printf '%s\n' "$2" >"$T/$1/usr/share/n1x/file"
		ln -sf file "$T/$1/usr/share/n1x/link"
		[[ -z ${3:-} ]] || (cd "$T/$1" && md5sum usr/share/n1x/file >DEBIAN/md5sums)
		dpkg-deb --root-owner-group --build "$T/$1" "$T/$1.deb" >/dev/null
	}
	mkdeb deb-a one md5sums
	mkdeb deb-b two
	mkdeb deb-c one
	eq "md5sums from the package" "$(cd "$T/deb-a" && md5sum usr/share/n1x/file)" "$(deb_md5sums "$T/deb-a.deb")"
	eq "md5sums computed without them" "$(deb_md5sums "$T/deb-a.deb")" "$(deb_md5sums "$T/deb-c.deb")"
	DPKG_INFO=$T/info
	mkdir -p "$DPKG_INFO"
	(cd "$T/deb-a" && md5sum usr/share/n1x/file) >"$DPKG_INFO/n1x-test.md5sums"
	dpkg_status="ii 1.0-n1x1"
	dpkg-query() { printf '%s' "$dpkg_status"; }
	eq "deb installed with the same files" 0 "$(deb_vs_installed "$T/deb-a.deb"; echo $?)"
	eq "deb without md5sums, same files" 0 "$(deb_vs_installed "$T/deb-c.deb"; echo $?)"
	eq "deb rebuilt with other files, same version" 2 "$(deb_vs_installed "$T/deb-b.deb"; echo $?)"
	dpkg_status="ii 1.0-n1x0"
	eq "deb of another version" 1 "$(deb_vs_installed "$T/deb-b.deb"; echo $?)"
	dpkg_status=""
	eq "deb not installed" 1 "$(deb_vs_installed "$T/deb-b.deb"; echo $?)"
	dpkg_status="ii 1.0-n1x1"
	rm "$DPKG_INFO/n1x-test.md5sums"
	eq "deb installed without a record of its files" 2 "$(deb_vs_installed "$T/deb-a.deb"; echo $?)"
	unset -f dpkg-query mkdeb
	DPKG_INFO=/var/lib/dpkg/info
else
	skip "deb_vs_installed" "no dpkg-deb"
fi

# --- the N1x GPU ------------------------------------------------------------------------------
mkpci() { mkdir -p "$T/pci-$1/$2" && printf '%s\n' "$3" >"$T/pci-$1/$2/vendor" && printf '%s\n' "$4" >"$T/pci-$1/$2/device"; }
mkpci p16 0000:00:00.0 0x10de 0x22ce
mkpci p16 000f:01:00.0 0x10de 0x2e06
mkpci spark 000f:01:00.0 0x10de 0x2e12
mkpci other 0000:01:00.0 0x8086 0x2e06
mkpci upper 0000:01:00.0 0x10DE 0x2E13
eq "N1x GPU of a ProArt P16" 10de:2e06 "$(PCI_ROOT=$T/pci-p16 n1x_gpu)"
eq "N1x GPU in upper case" 10de:2e13 "$(PCI_ROOT=$T/pci-upper n1x_gpu)"
fails "no N1x GPU on a DGX Spark (GB10)" env PCI_ROOT="$T/pci-spark" bash -c '. scripts/lib-install.sh; n1x_gpu'
fails "no N1x GPU from another vendor" env PCI_ROOT="$T/pci-other" bash -c '. scripts/lib-install.sh; n1x_gpu'
fails "no N1x GPU without PCI devices" env PCI_ROOT="$T/pci-none" bash -c '. scripts/lib-install.sh; n1x_gpu'
unset -f mkpci

# --- Secure Boot -------------------------------------------------------------------------------
mokutil() { printf '%s\n' "$sb_out"; }
sb_out="SecureBoot enabled"
eq "secure boot enabled" 0 "$(secure_boot_enabled; echo $?)"
sb_out="SecureBoot disabled"
eq "secure boot disabled" 1 "$(secure_boot_enabled; echo $?)"
sb_out=$'SecureBoot disabled\nPlatform is in Setup Mode'
eq "secure boot in setup mode" 1 "$(secure_boot_enabled; echo $?)"
# mokutil fails off EFI or without efivarfs; then the SecureBoot variable decides.
mokutil() { return 1; }
printf '\006\000\000\000\001' >"$T/sb1"
printf '\006\000\000\000\000' >"$T/sb0"
eq "secure boot from the EFI variable, enabled" 0 "$(SB_EFIVAR=$T/sb1 secure_boot_enabled; echo $?)"
eq "secure boot from the EFI variable, disabled" 1 "$(SB_EFIVAR=$T/sb0 secure_boot_enabled; echo $?)"
eq "secure boot without mokutil or the variable" 1 "$(SB_EFIVAR=$T/none secure_boot_enabled; echo $?)"
unset -f mokutil
BOOT_ROOT=/boot
