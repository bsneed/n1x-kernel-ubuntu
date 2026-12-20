# SPDX-License-Identifier: GPL-2.0-only
# Tests of scripts/check.sh as a whole, run with the stand-ins of tests/lib-flow.sh (uname,
# dpkg-query, modinfo, dkms, nvidia-smi) and fake /sys, /proc, /boot and /etc files.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. tests/lib-flow.sh
FLOW=$T/flow-check
R=$FLOW_REL
DKKO=$FLOW/lib/modules/$R/updates/dkms/nvidia.ko
# healthy: our kernel running on a P16 as install.sh leaves it (our NVIDIA package's build active),
# with ignore_wake on the command line.
healthy() {
	flow_stubs "$FLOW"
	echo "$R" >"$FLOW/uname-r"
	printf 'ii %s\n' "nvidia-kernel-common-620=$FLOW_NV" "nvidia-utils-620=$FLOW_NV" "nvidia-dkms-620-open=$FLOW_NV" \
		"$FLOW_PKG=$FLOW_OURS" >"$FLOW/dpkg-db"
	mkdir -p "$FLOW/sys/nvidia" "$FLOW/sys/nvidia_drm" "$FLOW/sys/i2c_hid" "${DKKO%/*}" "$FLOW/boot" "$FLOW/grub.d" "$FLOW/dkms" "$FLOW/drm/card1-eDP-1"
	echo 620.85.02 >"$FLOW/sys/nvidia/version" && echo NV1 >"$FLOW/sys/nvidia/srcversion" && echo IH1 >"$FLOW/sys/i2c_hid/srcversion"
	printf 'elf' >"$DKKO" && touch -d '2026-01-01' "$DKKO"
	echo "$DKKO" >"$FLOW/modinfo/nvidia.n" && echo NV1 >"$FLOW/modinfo/nvidia.srcversion"
	printf 'elf\0probe failed (%%d), retrying every %%u s for up to %%u s\n\0' >"$FLOW/i2c-hid.ko"
	echo "$FLOW/i2c-hid.ko" >"$FLOW/modinfo/i2c_hid.n" && echo IH1 >"$FLOW/modinfo/i2c_hid.srcversion"
	echo DRM9 >"$FLOW/sys/nvidia_drm/srcversion" && echo DRM9 >"$FLOW/modinfo/nvidia_drm.srcversion"
	echo "nvidia/$FLOW_OURS, $R, arm64: installed" >"$FLOW/dkms-status"
	touch "$FLOW/nvidia-smi"
	# shellcheck disable=SC2030 # the subshell's own settings
	(NVIDIA_SRC_ROOT=$FLOW/src NVIDIA_DKMS_CONF=$FLOW/dkms/nvidia.conf && . scripts/lib-nvidia.sh && nvidia_dkms_conf_text 620) >"$FLOW/dkms/nvidia.conf"
	printf 'btime 1790000000\n' >"$FLOW/stat"
	printf 'GRUB_DEFAULT=0\n' >"$FLOW/grub"
	printf "menuentry 'Ubuntu' {\n\tlinux\t/boot/vmlinuz-%s root=x ro\n}\n" "$R" >"$FLOW/grub.cfg"
	echo connected >"$FLOW/drm/card1-eDP-1/status" && echo 2560x1600 >"$FLOW/drm/card1-eDP-1/modes"
	printf 'ProArt P16 H7607BA\n' >"$FLOW/dmi"
	echo NVDA9221:00@20 >"$FLOW/ignore_wake"
}
# chk: check.sh's exit status, then its lines (colour removed), joined with |
chk() {
	local out rc
	out=$(env PATH="$(flow_path)" FLOW="$FLOW" BOOT_ROOT="$FLOW/boot" GRUB_FILE="$FLOW/grub" GRUB_DROPINS="$FLOW/grub.d" \
		GRUB_CFG="$FLOW/grub.cfg" SYS_MODULE="$FLOW/sys" DRM_ROOT="$FLOW/drm" PROC_STAT="$FLOW/stat" \
		NVIDIA_DKMS_CONF="$FLOW/dkms/nvidia.conf" NVIDIA_SRC_ROOT="$FLOW/src" PERSISTENCED_UNIT="$FLOW/unit" PERSISTENCED_OVERRIDE="$FLOW/override" \
		DMI_PRODUCT="$FLOW/dmi" IGNORE_WAKE_PARAM="$FLOW/ignore_wake" bash scripts/check.sh 2>&1)
	rc=$?
	printf '%s|' "$rc"
	no_ansi <<<"$out" | sed -e "s|$FLOW|F|g" -e 's/^  //' -e 's/^OK  /OK/' | paste -sd'|'
}
has() { [[ "|$1|" == *"|$2|"* ]] && echo yes || echo "no: $1"; } # has CHK LINE: CHK has LINE

healthy
OKL="OK gpiolib_acpi.ignore_wake=NVDA9221:00@20, kept for Canonical's kernel and for deep sleep; patches/ubuntu/0004 is inactive while it is set (docs/ec-s2idle-wake.md)"
WARNL="WARN no gpiolib_acpi.ignore_wake=NVDA9221:00@20: suspend on Canonical's kernel, which gets the same kernel command line from GRUB, and in deep sleep wakes within seconds (docs/ec-s2idle-wake.md)"
ALLWELL="0|== Kernel|OK running $R|OK GRUB's first entry (its default with GRUB_DEFAULT=0) boots $R|== NVIDIA|OK NVIDIA 620 user space $FLOW_NV|OK nvidia module 620.85.02 loaded|OK nvidia module from DKMS (F/lib/modules/$R/updates/dkms/nvidia.ko)|OK running nvidia module is the installed one (srcversion NV1)|OK nvidia-smi (NVIDIA RTX Spark, 620.85.02, P8)|OK DKMS builds the NVIDIA driver for n1x kernels only (F/dkms/nvidia.conf)|OK Canonical's kernels keep their prebuilt NVIDIA modules (no DKMS build for them)|OK NVIDIA 620.85.02 with patches/nvidia/0009 (DKMS nvidia/$FLOW_OURS)|== Keyboard and touchpad (ProArt P16, docs/i2c-hid-probe-retry.md)|OK i2c_hid retries a failed probe (patches/ubuntu/0002, F/i2c-hid.ko)|== Suspend (ProArt P16, docs/ec-s2idle-wake.md)|$OKL|== Displays|OK eDP-1 connected, 1 modes, first 2560x1600||Result: 13 OK, 0 WARN, 0 FAIL"
eq "check: all well on a P16, with ignore_wake" "$ALLWELL" "$(chk)"
# The packaged nvidia-persistenced unit (rtx24's, with the ordering cycle) and install.sh's override.
cp tests/fixtures/nvidia-persistenced-620.service "$FLOW/unit"
(PERSISTENCED_OVERRIDE=$FLOW/override && . scripts/lib-nvidia.sh && persistenced_override "$FLOW/unit") >"$FLOW/override"
eq "check: install.sh's nvidia-persistenced override is OK, after the DKMS lines" \
	"$(sed -e 's/|== Keyboard/|OK nvidia-persistenced override without the ordering cycle (F\/override)&/' -e 's/13 OK/14 OK/' <<<"$ALLWELL")" "$(chk)"
rm "$FLOW/unit" "$FLOW/override"
# --- ignore_wake on the P16, and elsewhere -------------------------------------------------------
echo '(null)' >"$FLOW/ignore_wake"
eq "check: a P16 without ignore_wake warns that suspend wakes within seconds" "0|yes|Result: 12 OK, 1 WARN, 0 FAIL" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "$WARNL")|${c##*|}")"
echo NVDA9221:00@20,INT33FC:02@12 >"$FLOW/ignore_wake"
eq "check: ... and with it among others, is OK" "0|Result: 13 OK, 0 WARN, 0 FAIL" "$(c=$(chk); echo "${c%%|*}|${c##*|}")"
for dmi in 'ProArt P16 H7606WI' none; do
	if [[ $dmi == none ]]; then rm -f "$FLOW/dmi"; else echo "$dmi" >"$FLOW/dmi"; fi
	for iw in NVDA9221:00@20 '(null)'; do
		echo "$iw" >"$FLOW/ignore_wake"
		eq "check: not a P16 ($dmi), ignore_wake $iw: no Suspend or keyboard section" "0|0|Result: 11 OK, 0 WARN, 0 FAIL" \
			"$(c=$(chk); echo "${c%%|*}|$(tr '|' '\n' <<<"$c" | grep -c -e ignore_wake -e '^== Suspend' -e '^== Keyboard')|${c##*|}")"
	done
done
# --- the NVIDIA driver -----------------------------------------------------------------------------
healthy && rm "$FLOW/dkms/nvidia.conf"
eq "check: no DKMS setting fails" "1|yes" "$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL no F/dkms/nvidia.conf from install.sh: DKMS may build the NVIDIA driver for Canonical's kernels too (sudo bash scripts/install.sh)")")"
healthy && printf 'BUILD_EXCLUSIVE_KERNEL="^6"\n' >"$FLOW/dkms/nvidia.conf"
eq "check: someone else's DKMS setting fails" "1|yes" "$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL no F/dkms/nvidia.conf from install.sh: DKMS may build the NVIDIA driver for Canonical's kernels too (sudo bash scripts/install.sh)")")"
healthy && mkdir -p "$FLOW/lib/modules/$R/kernel/nvidia-620-open" && echo "$FLOW/lib/modules/$R/kernel/nvidia-620-open/nvidia.ko" >"$FLOW/modinfo/nvidia.n"
eq "check: a module not under updates/dkms is not DKMS's, though DKMS has one" "1|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL nvidia module is not DKMS's for $R (F/lib/modules/$R/kernel/nvidia-620-open/nvidia.ko; sudo bash scripts/install.sh)")")"
healthy && echo "nvidia/$FLOW_OURS, $R, arm64: built" >"$FLOW/dkms-status"
eq "check: DKMS's module only built, not installed, fails, and so does 0009's line (B-04)" "1|yes|yes|0" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL nvidia module is not DKMS's for $R (F/lib/modules/$R/updates/dkms/nvidia.ko; sudo bash scripts/install.sh)")|$(has "$c" "FAIL $FLOW_PKG $FLOW_OURS matches the NVIDIA user space, but DKMS's nvidia for $R is none, not ours: patches/nvidia/0009 is not applied (sudo bash scripts/install.sh)")|$(grep -c '^OK NVIDIA 620.85.02 with' <<<"${c//|/$'\n'}")")"
# A-01: ours failed to build (left built, or not at all) and the hook gave the kernel Ubuntu's.
healthy && printf 'nvidia/%s, %s, arm64: %s\n' "$FLOW_OURS" "$R" built 620.85.02 "$R" installed >"$FLOW/dkms-status"
eq "check: ours built but Ubuntu's installed (ours failed to install): 0009's line fails" "1|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL $FLOW_PKG $FLOW_OURS matches the NVIDIA user space, but DKMS's nvidia for $R is 620.85.02, not ours: patches/nvidia/0009 is not applied (sudo bash scripts/install.sh)")")"
healthy && echo "nvidia/620.85.02, 7.0.0-2027-nvidia-bos, aarch64: installed" >>"$FLOW/dkms-status"
eq "check: DKMS's module for Canonical's kernel warns" "0|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "WARN DKMS has the NVIDIA driver for 7.0.0-2027-nvidia-bos too (sudo dkms unbuild nvidia/<version> -k <kernel> -a <arch>, as dkms status shows them)")")"
healthy && echo NV0 >"$FLOW/sys/nvidia/srcversion"
eq "check: another module running than the file, older than the boot, fails" "1|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL running nvidia module is not the installed one: an initramfs may hold another (sudo update-initramfs -u -k $R, reboot)")")"
touch "$DKKO"
eq "check: ... rebuilt after the boot, warns" "0|yes" "$(c=$(chk); echo "${c%%|*}|$(has "$c" "WARN nvidia module rebuilt after this boot: reboot to load it")")"
healthy && echo 620.73.04 >"$FLOW/sys/nvidia/version"
eq "check: a module of another version fails" "1|yes" "$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL nvidia module '620.73.04', want 620.85.02")")"
# --- our NVIDIA package (patches/nvidia/0009) -----------------------------------------------------
healthy && printf '# Generated by n1x-kernel-ubuntu (scripts/install.sh): x\nBUILD_EXCLUSIVE_KERNEL="^x"\n' >"$FLOW/dkms/nvidia.conf"
eq "check: install.sh's DKMS setting from before our package warns, and says to run install.sh" "0|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "WARN F/dkms/nvidia.conf is from an older install.sh: a reinstall of Ubuntu's NVIDIA DKMS package may build over $FLOW_PKG (sudo bash scripts/install.sh)")")"
healthy && sed -i "/ $FLOW_PKG=/d" "$FLOW/dpkg-db" && echo "nvidia/620.85.02, $R, arm64: installed" >"$FLOW/dkms-status"
eq "check: our NVIDIA package not installed warns that 0009 is not applied" "0|yes|Result: 12 OK, 1 WARN, 0 FAIL" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "WARN patches/nvidia/0009 is not applied: $FLOW_PKG is not installed (sudo bash scripts/install.sh)")|${c##*|}")"
# N3: Ubuntu moved the user space to 620.85.03; Ubuntu's DKMS module of that version took over.
BUMPL="WARN patches/nvidia/0009 is not applied: the NVIDIA user space is 620.85.03 and $FLOW_PKG is for 620.85.02, so DKMS uses Ubuntu's unpatched driver (USB-C outputs show as Unknown-N). Rebuild it: docs/rebase.md"
healthy && sed -i 's/=620\.85\.02-0ubuntu/=620.85.03-0ubuntu/' "$FLOW/dpkg-db" && echo 620.85.03 >"$FLOW/sys/nvidia/version"
printf 'nvidia/%s, %s, arm64: %s\n' "$FLOW_OURS" "$R" built 620.85.03 "$R" installed >"$FLOW/dkms-status" && echo DRM3 >"$FLOW/sys/nvidia_drm/srcversion"
c=$(chk)
eq "check: after a user space bump, the driver checks pass and 0009's line warns, naming the fix" "0|yes|yes|yes|Result: 12 OK, 1 WARN, 0 FAIL" \
	"${c%%|*}|$(has "$c" "OK NVIDIA 620 user space 620.85.03-0ubuntu0.26.04.1")|$(has "$c" "OK nvidia module 620.85.03 loaded")|$(has "$c" "$BUMPL")|${c##*|}"
# As Ubuntu leaves it: the old version's firmware package stays until apt autoremove.
echo "ii nvidia-firmware-620-620.85.02=620.85.02-0ubuntu0.26.04.1" >>"$FLOW/dpkg-db"
eq "check: ... with the old version's firmware package left by the update: the same" "$c" "$(chk)"
# EGA-01: Ubuntu moved the user space before install.sh first ran, so it installed Ubuntu's only.
sed -i "/ $FLOW_PKG=/d" "$FLOW/dpkg-db" && echo "nvidia/620.85.03, $R, arm64: installed" >"$FLOW/dkms-status"
eq "check: ... and our package never installed: 0009's line says to rebuild it, not to run install.sh" "0|yes|Result: 12 OK, 1 WARN, 0 FAIL" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "WARN patches/nvidia/0009 is not applied: $FLOW_PKG is not installed, and this checkout builds it for 620.85.02, not for the NVIDIA user space 620.85.03, so DKMS uses Ubuntu's unpatched driver (USB-C outputs show as Unknown-N). Rebuild it: docs/rebase.md")|${c##*|}")"
healthy && echo "nvidia/620.85.02, $R, arm64: installed" >"$FLOW/dkms-status"
eq "check: our package matches the user space but Ubuntu's build is active: fails" "1|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL $FLOW_PKG $FLOW_OURS matches the NVIDIA user space, but DKMS's nvidia for $R is 620.85.02, not ours: patches/nvidia/0009 is not applied (sudo bash scripts/install.sh)")")"
healthy && : >"$FLOW/dkms-status"
eq "check: ... or no build at all: fails" "1|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL $FLOW_PKG $FLOW_OURS matches the NVIDIA user space, but DKMS's nvidia for $R is none, not ours: patches/nvidia/0009 is not applied (sudo bash scripts/install.sh)")")"
healthy && echo "nvidia/620.85.02, $R, aarch64: installed" >>"$FLOW/dkms-status"
eq "check: ... or ours and another both installed: fails" "1|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL $FLOW_PKG $FLOW_OURS matches the NVIDIA user space, but DKMS's nvidia for $R is 620.85.02 $FLOW_OURS, not ours: patches/nvidia/0009 is not applied (sudo bash scripts/install.sh)")")"
healthy && echo DRM0 >"$FLOW/sys/nvidia_drm/srcversion"
eq "check: ours installed, but the running nvidia_drm is another build: warns to reboot" "0|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "WARN NVIDIA 620.85.02 with patches/nvidia/0009 is installed (DKMS nvidia/$FLOW_OURS), but the running nvidia_drm is another build (srcversion DRM0, not DRM9): reboot")")"
healthy && rm -r "$FLOW/sys/nvidia_drm"
eq "check: nvidia_drm not loaded: ours is OK" "0|yes" "$(c=$(chk); echo "${c%%|*}|$(has "$c" "OK NVIDIA 620.85.02 with patches/nvidia/0009 (DKMS nvidia/$FLOW_OURS)")")"
healthy && sed -i '/ nvidia-kernel-common-620=/d' "$FLOW/dpkg-db"
eq "check: no user space: fails on that, and says nothing about 0009" "1|0" "$(c=$(chk); echo "${c%%|*}|$(grep -c 0009 <<<"${c//|/$'\n'}")")"
# --- the kernel and GRUB -------------------------------------------------------------------------
healthy && echo 7.0.0-2027-nvidia-bos >"$FLOW/uname-r" && touch "$FLOW/boot/vmlinuz-7.3.6-n1x10"
eq "check: Canonical's kernel running fails; a 7.3 kernel left warns" "1|yes|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "FAIL running 7.0.0-2027-nvidia-bos, not $R")|$(has "$c" "WARN 7.3.6-n1x10 (a 7.3 n1x kernel) is still installed and sorts above $R in GRUB (sudo apt purge linux-image-7.3.6-n1x10 linux-headers-7.3.6-n1x10)")")"
healthy && rm "$FLOW/grub.cfg" && printf 'GRUB_DEFAULT=saved\n' >"$FLOW/grub.d/x.cfg"
eq "check: GRUB_DEFAULT=saved from grub.d, and no grub.cfg, warn" "0|yes|yes" \
	"$(c=$(chk); echo "${c%%|*}|$(has "$c" "WARN $(grub_default_note saved "$R")")|$(has "$c" "WARN cannot read F/grub.cfg, so GRUB's first entry is unchecked (sudo bash scripts/check.sh)")")"
unset -f healthy chk has
unset FLOW R DKKO OKL WARNL ALLWELL BUMPL c dmi iw
