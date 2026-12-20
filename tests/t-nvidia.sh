# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib-nvidia.sh: NVIDIA package versions, the DKMS setting that keeps Ubuntu's NVIDIA
# DKMS module to our kernels, and the persistenced override.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. scripts/lib-nvidia.sh

# --- which driver version a package belongs to --------------------------------------------------
eq "branch of nvidia-utils-620" 620 "$(nvidia_branch_of nvidia-utils-620)"
eq "branch of libnvidia-fbc1-620" 620 "$(nvidia_branch_of libnvidia-fbc1-620)"
eq "branch of the 580 server driver" 580 "$(nvidia_branch_of nvidia-driver-580-server-open)"
eq "branch of the 620 firmware" 620 "$(nvidia_branch_of nvidia-firmware-620-620.85.02)"
eq "branch of prebuilt modules" 620 "$(nvidia_branch_of linux-modules-nvidia-620-open-7.0.0-2027-nvidia-bos)"
eq "branch of the X driver" 620 "$(nvidia_branch_of xserver-xorg-video-nvidia-620)"
eq "branch of the DKMS package" 620 "$(nvidia_branch_of nvidia-dkms-620-open)"
fails "no branch for nvidia-settings" nvidia_branch_of nvidia-settings
fails "no branch for libnvidia-container1" nvidia_branch_of libnvidia-container1
fails "no branch for libnvidia-egl-wayland1" nvidia_branch_of libnvidia-egl-wayland1
fails "no branch for a 4-digit number" nvidia_branch_of nvidia-foo-1234

# --- the installed user space's version ---------------------------------------------------------
# rtx24 (Canonical's RTX Spark kernel and NVIDIA 620 from the PPA), as dpkg-query lists it.
cat >"$T/rtx24" <<'PKGS'
libnvidia-cfg1-620=620.85.02-0ubuntu0.26.04.1
libnvidia-common-620=620.85.02-0ubuntu0.26.04.1
libnvidia-compute-620=620.85.02-0ubuntu0.26.04.1
libnvidia-decode-620=620.85.02-0ubuntu0.26.04.1
libnvidia-egl-wayland1=1:1.1.21-1
libnvidia-encode-620=620.85.02-0ubuntu0.26.04.1
libnvidia-extra-620=620.85.02-0ubuntu0.26.04.1
libnvidia-fbc1-620=620.85.02-0ubuntu0.26.04.1
libnvidia-gl-620=620.85.02-0ubuntu0.26.04.1
linux-headers-7.0.0-2027-nvidia-bos=7.0.0-2027.28
linux-image-7.0.0-2027-nvidia-bos=7.0.0-2027.28
linux-modules-7.0.0-2027-nvidia-bos=7.0.0-2027.28
linux-modules-nvidia-620-open-7.0.0-2027-nvidia-bos=7.0.0-2027.28+1000
linux-modules-nvidia-620-open-nvidia-hwe-26.04=7.0.0-2027.28+1000
linux-nvidia-hwe-26.04=7.0.0-2027.28
nvidia-compute-utils-620=620.85.02-0ubuntu0.26.04.1
nvidia-driver-620-open=620.85.02-0ubuntu0.26.04.1
nvidia-firmware-620-620.85.02=620.85.02-0ubuntu0.26.04.1
nvidia-kernel-common-620=620.85.02-0ubuntu0.26.04.1
nvidia-kernel-source-620-open=620.85.02-0ubuntu0.26.04.1
nvidia-prime=0.8.17.2build1
nvidia-settings=510.47.03-0ubuntu7
nvidia-utils-620=620.85.02-0ubuntu0.26.04.1
PKGS
eq "user space: rtx24's" 620.85.02-0ubuntu0.26.04.1 "$(nvidia_userspace_version 620 <"$T/rtx24")"
eq "user space: with Ubuntu's DKMS package at the same version" 620.85.02-0ubuntu0.26.04.1 \
	"$({ cat "$T/rtx24"; echo nvidia-dkms-620-open=620.85.02-0ubuntu0.26.04.1; } | nvidia_userspace_version 620)"
eq "user space: the prebuilt modules' kernel versions don't count" 620.85.02-0ubuntu0.26.04.1 \
	"$({ cat "$T/rtx24"; echo linux-objects-nvidia-620-open-7.0.0-2027-nvidia-bos=7.0.0-2027.28+1000; } | nvidia_userspace_version 620)"
eq "user space: another branch's packages don't count" 620.85.02-0ubuntu0.26.04.1 \
	"$({ cat "$T/rtx24"; echo nvidia-utils-615=615.71.09-0ubuntu0.26.04.2; } | nvidia_userspace_version 620)"
eq "user space: any version, not a pinned one (an update)" 620.90.07-0ubuntu0.26.04.1 \
	"$(sed 's/=620\.85\.02-0ubuntu0\.26\.04\.1$/=620.90.07-0ubuntu0.26.04.1/' "$T/rtx24" | nvidia_userspace_version 620)"
eq "user space: a headless install" 620.85.02-0ubuntu0.26.04.1 \
	"$(printf '%s\n' nvidia-headless-no-dkms-620-open=620.85.02-0ubuntu0.26.04.1 nvidia-kernel-common-620=620.85.02-0ubuntu0.26.04.1 \
		nvidia-utils-620=620.85.02-0ubuntu0.26.04.1 | nvidia_userspace_version 620)"
grep -v '^nvidia-kernel-common-620=' "$T/rtx24" >"$T/nocommon"
fails "user space: none without nvidia-kernel-common-620" nvidia_userspace_version 620 <"$T/nocommon"
eq "user space: says none is installed and what to do" \
	"no NVIDIA 620 user space is installed (nvidia-kernel-common-620): install Canonical's NVIDIA 620 driver first (e.g. nvidia-driver-620-open), then run this again" \
	"$(nvidia_userspace_version 620 <"$T/nocommon" 2>&1)"
fails "user space: none at all" nvidia_userspace_version 620 </dev/null
fails "user space: a 615 install is not 620's" nvidia_userspace_version 620 < <(sed 's/-620\([-=]\)/-615\1/' "$T/rtx24")
fails "user space: a package one Ubuntu revision behind" nvidia_userspace_version 620 < <(sed 's/^nvidia-utils-620=.*/nvidia-utils-620=620.85.02-0ubuntu0.26.04.0/' "$T/rtx24")
eq "user space: names what disagrees" \
	"the NVIDIA 620 packages are not all at nvidia-kernel-common-620's version 620.85.02-0ubuntu0.26.04.1: nvidia-utils-620=620.73.04-0ubuntu0.26.04.1 nvidia-dkms-620-open=620.73.04-0ubuntu0.26.04.1. Bring them to one version (sudo apt full-upgrade), then run this again" \
	"$({ sed 's/^nvidia-utils-620=.*/nvidia-utils-620=620.73.04-0ubuntu0.26.04.1/' "$T/rtx24"; echo nvidia-dkms-620-open=620.73.04-0ubuntu0.26.04.1; } | nvidia_userspace_version 620 2>&1)"
eq "user space: prints nothing on stdout when it refuses" "" "$(nvidia_userspace_version 620 <"$T/nocommon" 2>/dev/null)"
# After an update the old version's firmware package (the version is in its name, and nothing
# replaces it) stays installed until apt autoremove; full-upgrade can't change it.
sed 's/620\.85\.02/620.85.03/g' "$T/rtx24" >"$T/bumped"
eq "user space: the old version's firmware left by an update doesn't count" 620.85.03-0ubuntu0.26.04.1 \
	"$({ cat "$T/bumped"; echo nvidia-firmware-620-620.85.02=620.85.02-0ubuntu0.26.04.1; } | nvidia_userspace_version 620)"
eq "user space: nor does another version's firmware of any age" 620.85.03-0ubuntu0.26.04.1 \
	"$({ cat "$T/bumped"; echo nvidia-firmware-620-620.90.07=620.90.07-0ubuntu0.26.04.1; } | nvidia_userspace_version 620)"
fails "user space: this version's firmware at another Ubuntu revision" nvidia_userspace_version 620 \
	< <(sed 's/^nvidia-firmware-620-620\.85\.03=.*/nvidia-firmware-620-620.85.03=620.85.03-0ubuntu0.26.04.0/' "$T/bumped")
fails "user space: an old version's firmware doesn't hide another package behind" nvidia_userspace_version 620 \
	< <({ sed 's/^nvidia-utils-620=.*/nvidia-utils-620=620.85.02-0ubuntu0.26.04.1/' "$T/bumped"; echo nvidia-firmware-620-620.85.02=620.85.02-0ubuntu0.26.04.1; })
eq "user space: names only what disagrees, not the old firmware" \
	"the NVIDIA 620 packages are not all at nvidia-kernel-common-620's version 620.85.03-0ubuntu0.26.04.1: nvidia-utils-620=620.85.02-0ubuntu0.26.04.1. Bring them to one version (sudo apt full-upgrade), then run this again" \
	"$({ sed 's/^nvidia-utils-620=.*/nvidia-utils-620=620.85.02-0ubuntu0.26.04.1/' "$T/bumped"; echo nvidia-firmware-620-620.85.02=620.85.02-0ubuntu0.26.04.1; } | nvidia_userspace_version 620 2>&1)"

# --- /etc/dkms/nvidia.conf: DKMS builds nvidia for our kernels only (its behaviour: t-nvidia-conf.sh)
nvidia_dkms_conf_text 620 >"$T/nvidia.conf"
eq "dkms conf: says what it is" "$NVIDIA_DKMS_MARK: DKMS builds Ubuntu's NVIDIA" "$(head -1 "$T/nvidia.conf")"
eq "dkms conf: names our package and its branch's user space" "2|1" \
	"$(grep -c 'n1x-nvidia-dkms-620-open' "$T/nvidia.conf")|$(grep -c ' nvidia-kernel-common-620 2>/dev/null' "$T/nvidia.conf")"
eq "dkms conf: valid bash, no placeholder left" "0|" "$(bash -n "$T/nvidia.conf"; echo "$?|$(grep -o '@[A-Z]*@' "$T/nvidia.conf")")"
eq "dkms conf: ours" 0 "$(nvidia_dkms_conf_is_ours "$T/nvidia.conf"; echo $?)"
printf 'BUILD_EXCLUSIVE_KERNEL="^6"\n' >"$T/own.conf"
eq "dkms conf: someone else's is not ours" 1 "$(nvidia_dkms_conf_is_ours "$T/own.conf"; echo $?)"
eq "dkms conf: a missing one is not ours" 1 "$(nvidia_dkms_conf_is_ours "$T/none.conf"; echo $?)"
# shellcheck disable=SC2016 # expanded by the inner bash
eq "dkms conf: the default paths are DKMS's for module nvidia, and /usr/src" "/etc/dkms/nvidia.conf /usr/src" \
	"$(env -u NVIDIA_DKMS_CONF -u NVIDIA_SRC_ROOT bash -c '. scripts/lib-nvidia.sh; echo "$NVIDIA_DKMS_CONF $NVIDIA_SRC_ROOT"')"
# shellcheck disable=SC2016 # the file's own text
eq "dkms conf: looks for our source under NVIDIA_SRC_ROOT" 1 \
	"$(NVIDIA_SRC_ROOT=/x/y nvidia_dkms_conf_text 620 | grep -cF '[ -e "/x/y/nvidia-$n1x_a/dkms.conf" ]')"
# shellcheck disable=SC2016 # the file's own text
eq "dkms conf: looks for the kernel's active build in DKMS's tree, NVIDIA_DKMS_TREE without one" "1|/var/lib/dkms" \
	"$(NVIDIA_DKMS_TREE=/t/d nvidia_dkms_conf_text 620 | grep -cF 'readlink "${dkms_tree:-/t/d}/nvidia/kernel-${kernelver-}-arm64"')|$(env -u NVIDIA_DKMS_TREE bash -c '. scripts/lib-nvidia.sh; echo "$NVIDIA_DKMS_TREE"')"
# The kernel pattern, as the file has it (sourced by bash, as DKMS does), against kernel releases.
# shellcheck disable=SC2016,SC1091 # expanded by the inner bash; a file made here
bek=$(env -i PATH=/nonexistent "$BASH" -c 'module_version=620.85.02; . "$1" 2>/dev/null; printf "%s" "$BUILD_EXCLUSIVE_KERNEL"' _ "$T/nvidia.conf")
eq "dkms conf: the kernel pattern is NVIDIA_DKMS_KERNELS" "$NVIDIA_DKMS_KERNELS" "$bek"
for k in 7.0.0-2027.28-n1x1 7.0.0-2027.28-n1x10 7.0.0-2028.29-n1x1 "$(kernel_release 7.0.0-2027.28 2)"; do
	eq "dkms conf: builds for $k" yes "$([[ $k =~ $bek ]] && echo yes || echo no)"
done
for k in 7.0.0-2027-nvidia-bos 7.0.0-2027-nvidia-bos-64k 7.0.0-2028-nvidia-bos 7.0.0-1026-nvidia \
	7.0.0-48-generic 7.3.6-n1x10 7.0.0-2027.28-n1x1-dbg x7.0.0-2027.28-n1x1; do
	eq "dkms conf: not for $k" no "$([[ $k =~ $bek ]] && echo yes || echo no)"
done
unset bek
# Every release kernel_release makes is one it builds for: the two patterns agree.
eq "dkms conf: our releases are is_n1x_release's (not the 7.3 ones)" "yes no" \
	"$([[ $(kernel_release 7.0.0-2027.28 3) =~ $NVIDIA_DKMS_KERNELS ]] && is_n1x_release "$(kernel_release 7.0.0-2027.28 3)" && echo yes) $([[ 7.3.6-n1x10 =~ $NVIDIA_DKMS_KERNELS ]] && echo yes || echo no)"
# Our package's dkms.conf and kernel hook carry the same pattern (they can't source lib-nvidia.sh).
for f in nvidia-dkms/dkms.conf nvidia-dkms/kernel-postinst nvidia-dkms/kernel-prerm nvidia-dkms/postrm; do
	eq "the n1x kernel pattern of $f is NVIDIA_DKMS_KERNELS" 1 "$(grep -cF -- "$NVIDIA_DKMS_KERNELS" "$f")"
done

# --- our NVIDIA package: its name, and check.sh's verdict on 0009 --------------------------------
eq "our package's name" n1x-nvidia-dkms-620-open "$(n1x_nvidia_pkg 620)"
eq "our package's name is of no NVIDIA branch (nvidia_branch_of, apt_sim_check skip it)" 1 \
	"$(nvidia_branch_of n1x-nvidia-dkms-620-open >/dev/null; echo $?)"
eq "our package doesn't count as the user space" 620.85.02-0ubuntu0.26.04.1 \
	"$({ cat "$T/rtx24"; echo n1x-nvidia-dkms-620-open=620.73.04-n1x9; } | nvidia_userspace_version 620)"
eq "unpatched note" "patches/nvidia/0009 is not applied: the NVIDIA user space is 620.85.03 and n1x-nvidia-dkms-620-open is for 620.85.02, so DKMS uses Ubuntu's unpatched driver (USB-C outputs show as Unknown-N). Rebuild it: docs/rebase.md" \
	"$(nvidia_unpatched_note 620 620.85.03 620.85.02-n1x1)"
# ps ARGS [BUILDS]: the verdict only; this checkout builds ours for BUILDS (620.85.02 without).
ps() { nvidia_patch_status 620 "${@:1:6}" "${7:-620.85.02}" | cut -d' ' -f1; }
eq "0009: ours active, nvidia_drm the installed one" OK "$(ps 620.85.02 620.85.02-n1x1 620.85.02-n1x1 K A A)"
eq "0009: ours active, nvidia_drm not loaded" OK "$(ps 620.85.02 620.85.02-n1x1 620.85.02-n1x1 K '' A)"
eq "0009: ours active, another nvidia_drm running" WARN "$(ps 620.85.02 620.85.02-n1x1 620.85.02-n1x1 K B A)"
eq "0009: ours not installed" WARN "$(ps 620.85.02 '' 620.85.02 K A A)"
eq "0009: ours not installed, this checkout's for the user space: install.sh installs it" \
	"WARN patches/nvidia/0009 is not applied: n1x-nvidia-dkms-620-open is not installed (sudo bash scripts/install.sh)" \
	"$(nvidia_patch_status 620 620.85.02 '' 620.85.02 K A A 620.85.02)"
# EGA-01: install.sh installs ours only for the user space it is for, so running it does nothing.
eq "0009: ours not installed, this checkout's for another user space: needs a rebuild" \
	"WARN patches/nvidia/0009 is not applied: n1x-nvidia-dkms-620-open is not installed, and this checkout builds it for 620.85.02, not for the NVIDIA user space 620.85.03, so DKMS uses Ubuntu's unpatched driver (USB-C outputs show as Unknown-N). Rebuild it: docs/rebase.md" \
	"$(nvidia_patch_status 620 620.85.03 '' 620.85.03 K A A 620.85.02)"
eq "0009: ... or an older one" yes "$(nvidia_patch_status 620 620.73.04 '' 620.73.04 K A A 620.85.02 | grep -q 'builds it for 620.85.02, not for the NVIDIA user space 620.73.04, .* Rebuild it: docs/rebase.md$' && echo yes)"
eq "0009: ours installed: the version installed counts, not this checkout's" "WARN OK" \
	"$(ps 620.85.03 620.85.02-n1x1 620.85.03 K A A 620.85.03) $(ps 620.85.02 620.85.02-n1x1 620.85.02-n1x1 K A A 620.85.03)"
eq "0009: user space moved on" WARN "$(ps 620.85.03 620.85.02-n1x1 620.85.03 K A A)"
eq "0009: user space moved back" WARN "$(ps 620.73.04 620.85.02-n1x1 620.73.04 K A A)"
eq "0009: ours matches, Ubuntu's active" FAIL "$(ps 620.85.02 620.85.02-n1x1 620.85.02 K A A)"
eq "0009: ours matches, nothing active" FAIL "$(ps 620.85.02 620.85.02-n1x1 '' K A A)"
eq "0009: ours matches, two active" FAIL "$(ps 620.85.02 620.85.02-n1x1 $'620.85.02\n620.85.02-n1x1' K A A)"
eq "0009: no user space, no line" "" "$(nvidia_patch_status 620 '' 620.85.02-n1x1 620.85.02-n1x1 K A A 620.85.02)$(nvidia_patch_status 620 '' '' '' K A A 620.85.02)"
unset -f ps

# --- what DKMS has the nvidia module for, besides our kernels ------------------------------------
cat >"$T/dkms-status" <<'ST'
nvidia/620.85.02, 7.0.0-2027.28-n1x1, aarch64: installed
nvidia/620.85.02, 7.0.0-2027-nvidia-bos, aarch64: built
nvidia/620.85.02, 7.0.0-2026-nvidia-bos, aarch64: installed (original_module exists)
nvidia/620.85.02: added
Warning: something
ST
eq "dkms foreign: Canonical's kernels, not ours, not an added-only line" "7.0.0-2027-nvidia-bos 7.0.0-2026-nvidia-bos" \
	"$(nvidia_dkms_foreign <"$T/dkms-status" | paste -sd' ')"
eq "dkms foreign: none" "" "$(grep n1x "$T/dkms-status" | nvidia_dkms_foreign)"
eq "dkms foreign: nothing" "" "$(nvidia_dkms_foreign </dev/null)"
# The real line DKMS 3.2.2 printed in the rehearsal (docs/rehearsal/2026-12-18-canonical-rc5.md).
eq "dkms foreign: DKMS 3.2.2's line for Canonical's kernel" 7.0.0-2027-nvidia-bos \
	"$(echo 'nvidia/620.85.02, 7.0.0-2027-nvidia-bos, arm64: installed (Differences between built and installed modules)' | nvidia_dkms_foreign)"
# The version DKMS knows the module by.
eq "dkms version: Ubuntu's package" 620.85.02 "$(nvidia_dkms_version 620.85.02-0ubuntu0.26.04.1)"
eq "dkms version: with an epoch" 620.85.02 "$(nvidia_dkms_version 1:620.85.02-0ubuntu1)"
eq "dkms version: no revision" 620.85.02 "$(nvidia_dkms_version 620.85.02)"
eq "dkms version: a hyphen in the upstream part" 620.85.02-1 "$(nvidia_dkms_version 620.85.02-1-0ubuntu1)"
# DKMS's builds of nvidia for one kernel.
cat >"$T/dkms-builds" <<'ST'
nvidia/620.85.02, 7.0.0-2027.28-n1x1, arm64: installed (Differences between built and installed modules)
nvidia/620.85.02, 7.0.0-2027.28-n1x1, aarch64: built
nvidia/620.73.04, 7.0.0-2027.28-n1x1, arm64: installed (original_module exists)
nvidia/620.85.02, 7.0.0-2027.28-n1x10, arm64: installed
nvidia/620.85.02, 7.0.0-2027-nvidia-bos, arm64: installed
nvidia/620.85.02: added
Warning: something, with, commas: here
ST
eq "dkms builds: version, arch and state, for that kernel only" \
	"620.85.02 arm64 installed|620.85.02 aarch64 built|620.73.04 arm64 installed" \
	"$(nvidia_dkms_builds 7.0.0-2027.28-n1x1 <"$T/dkms-builds" | paste -sd'|')"
eq "dkms builds: Canonical's kernel" "620.85.02 arm64 installed" "$(nvidia_dkms_builds 7.0.0-2027-nvidia-bos <"$T/dkms-builds")"
eq "dkms builds: none for that kernel" "|0" "$(nvidia_dkms_builds 7.0.0-2027.28-n1x2 <"$T/dkms-builds")|$(nvidia_dkms_builds 7.0.0-2027.28-n1x2 <"$T/dkms-builds" >/dev/null; echo $?)"
eq "dkms builds: nothing" "" "$(nvidia_dkms_builds 7.0.0-2027.28-n1x1 </dev/null)"
# nvidia_dkms_status: no dkms is not an error (rtx24 has none before install.sh installs it).
mkdir -p "$T/nodkms" "$T/withdkms"
eq "dkms status: no DKMS installed, nothing and no failure" "|0" \
	"$(PATH=$T/nodkms nvidia_dkms_status)|$(PATH=$T/nodkms nvidia_dkms_status >/dev/null; echo $?)"
eq "dkms status: under set -e and pipefail, as install.sh calls it" "|ok" \
	"$(set -eo pipefail; f=$(PATH=$T/nodkms nvidia_dkms_status | nvidia_dkms_foreign | sort -u | paste -sd' '); printf '%s|ok' "$f")"
printf '#!/bin/bash\necho "dkms $*"\n' >"$T/withdkms/dkms"
chmod +x "$T/withdkms/dkms"
eq "dkms status: DKMS's, for the nvidia module, with the arguments" "dkms status -m nvidia -k 7.0.0-2027.28-n1x1" \
	"$(PATH=$T/withdkms:$PATH nvidia_dkms_status -k 7.0.0-2027.28-n1x1)"
printf '#!/bin/bash\necho broken >&2\nexit 4\n' >"$T/withdkms/dkms"
eq "dkms status: a failing dkms fails" 4 "$(PATH=$T/withdkms:$PATH nvidia_dkms_status 2>/dev/null; echo $?)"
rm -rf "$T/nodkms" "$T/withdkms"

# --- nvidia-persistenced override (fixture: nvidia-compute-utils-620 620.73.04's unit) ----------
# nvidia-compute-utils-620 620.85.02-0ubuntu0.26.04.1's unit (on rtx24) is the same file: it still
# has the ordering cycle, so install.sh still writes the override.
U620=tests/fixtures/nvidia-persistenced-620.service
persistenced_override "$U620" >"$T/persistenced"
eq "override drops the Before= line" "" "$(grep -F 'Before=' "$T/persistenced" | grep -v '^#')"
eq "override is the unit otherwise" "$(grep -vxF "$PERSISTENCED_CYCLE" "$U620")" "$(grep -v '^#' "$T/persistenced")"
eq "override keeps the trailing blank line" "$(tail -c 2 "$U620" | od -An -c)" "$(tail -c 2 "$T/persistenced" | od -An -c)"
eq "override says what it is" "$PERSISTENCED_MARK (scripts/install.sh) from $U620:" "$(head -1 "$T/persistenced")"
eq "override says how to remove it" 1 "$(grep -c '^# Remove by hand: sudo rm /etc/systemd/system/nvidia-persistenced.service' "$T/persistenced")"
eq "override is ours" 0 "$(persistenced_is_ours "$T/persistenced"; echo $?)"
eq "the packaged unit is not ours" 1 "$(persistenced_is_ours "$U620"; echo $?)"
eq "a missing file is not ours" 1 "$(persistenced_is_ours "$T/none"; echo $?)"
grep -vxF "$PERSISTENCED_CYCLE" "$U620" >"$T/fixed.service"
fails "no override for a unit without the cycle" persistenced_override "$T/fixed.service"
eq "no output for a unit without the cycle" "" "$(persistenced_override "$T/fixed.service" 2>&1)"
fails "no override without the unit" persistenced_override "$T/none.service"
# check.sh's verdict ($T/persistenced is our override of U620; $T/fixed.service the unit fixed).
pst() { persistenced_status "$@" | cut -d' ' -f1; }
eq "status: our current override" OK "$(pst "$U620" "$T/persistenced")"
{ head -n -1 "$T/persistenced"; echo "# older"; } >"$T/older"
eq "status: our override of an older unit" WARN "$(pst "$U620" "$T/older")"
eq "status: the cycle and no override" WARN "$(pst "$U620" "$T/none")"
cp "$T/fixed.service" "$T/own.service"
eq "status: an override of your own without the cycle" OK "$(pst "$U620" "$T/own.service")"
eq "status: an override of your own with the cycle" WARN "$(pst "$U620" "$U620")"
eq "status: a fixed unit and no override" OK "$(pst "$T/fixed.service" "$T/none")"
eq "status: a fixed unit and your own override" OK "$(pst "$T/fixed.service" "$T/own.service")"
eq "status: a fixed unit shadowed by our stale override" \
	"WARN nvidia-persistenced: our stale override $T/persistenced still shadows the packaged unit, which no longer has the ordering cycle (sudo bash scripts/install.sh removes it)" \
	"$(persistenced_status "$T/fixed.service" "$T/persistenced")"
unset -f pst
sed "s/^$PERSISTENCED_CYCLE\$/Before=systemd-backlight@backlight:nvidia_0.service other.service/" "$U620" >"$T/two.service"
fails "no override when the line differs" persistenced_override "$T/two.service"
