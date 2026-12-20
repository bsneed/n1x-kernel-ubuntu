# SPDX-License-Identifier: GPL-2.0-only
# Tests of our NVIDIA DKMS package's templates (nvidia-dkms/): the control file and dkms.conf,
# and the postinst, prerm and postrm run as sh against tests/lib-nvidia-pkg.sh's stand-ins,
# alone and in the sequences dpkg runs them in. The kernel hooks: tests/t-nvidia-hook.sh. What
# DKMS decides from dkms.conf: tests/t-nvidia-conf.sh. The real thing: docs/rehearsal.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
# shellcheck disable=SC2016 # stand-in bodies in single quotes
. tests/lib-nvidia-pkg.sh
NVIDIA_VERSION=620.85.02 BRANCH=620 DEB_VERSION=$O SIZE=12345 O2=620.85.02-n1x2

# --- control --------------------------------------------------------------------------------------
dkms_subst nvidia-dkms/control >"$T/control"
eq "control: no placeholder left" "" "$(grep -o '@[A-Z_]*@' "$T/control")"
eq "control: name and version" "Package: n1x-nvidia-dkms-620-open|Version: 620.85.02-n1x1" "$(grep -e '^Package:' -e '^Version:' "$T/control" | paste -sd'|')"
# The full source tree has C++ (the DisplayPort library, src/common/displayport); dkms pulls in
# gcc only, so without g++ the build fails on a system without build-essential.
eq "control: depends on dkms and g++ only, unversioned" "Depends: dkms, g++" "$(grep '^Depends:' "$T/control")"
eq "control: no relation that could hold back, remove or replace a package (N3)" "" \
	"$(grep -iE '^(Pre-Depends|Provides|Conflicts|Replaces|Breaks|Recommends|Enhances):' "$T/control")"
eq "control: size" "Installed-Size: 12345" "$(grep '^Installed-Size:' "$T/control")"

# --- dkms.conf ------------------------------------------------------------------------------------
dkms_subst nvidia-dkms/dkms.conf >"$T/dkms.conf"
eq "dkms.conf: module nvidia at our version" 'PACKAGE_NAME="nvidia"|PACKAGE_VERSION="620.85.02-n1x1"' \
	"$(grep -e '^PACKAGE_NAME=' -e '^PACKAGE_VERSION=' "$T/dkms.conf" | paste -sd'|')"
eq "dkms.conf: the user space version it wants, no placeholder left" '1|' \
	"$(grep -c '^\[ "$n1x_us" = "620.85.02" \] || BUILD_EXCLUSIVE_KERNEL=' "$T/dkms.conf")|$(grep -o '@[A-Z_]*@' "$T/dkms.conf")"
# How DKMS builds it, against Ubuntu's nvidia-dkms-620-open 620.85.02-0ubuntu0.26.04.1
# (/usr/src/nvidia-620.85.02/dkms.conf, as packaged): each file sourced in bash as DKMS does.
mkdir -p "$T/dkbin" && printf '#!/bin/sh\necho 32\n' >"$T/dkbin/nproc" && printf '#!/bin/sh\necho "ii 620.85.02-0ubuntu1"\n' >"$T/dkbin/dpkg-query"
chmod +x "$T/dkbin/nproc" "$T/dkbin/dpkg-query"
# dkconf FILE: its build directives, one per line, and each patch DKMS applies for our kernel
# (EGB-01: a new one of Ubuntu's fails the comparison below) as "PATCH NAME MATCH", NAME
# without Ubuntu's buildfix_kernel_ or our ubuntu- prefix (nvidia-dkms/patches).
dkconf() {
	env -i PATH="$T/dkbin:/usr/bin:/bin" bash -c 'kernelver=7.0.0-2027.28-n1x1 kernel_source_dir=/lib/modules/7.0.0-2027.28-n1x1/build
		. "$1"
		printf "MAKE %s\nCLEAN %s\nAUTOINSTALL %s\n" "${MAKE[0]}" "$CLEAN" "$AUTOINSTALL"
		for i in 0 1 2 3 4 5; do printf "MODULE %s %s %s\n" "$i" "${BUILT_MODULE_NAME[$i]-}" "${DEST_MODULE_LOCATION[$i]-}"; done
		for ((i = 0; i < ${#PATCH[@]}; i++)); do
			[[ ${PATCH[$i]} && (! ${PATCH_MATCH[$i]} || $kernelver =~ ${PATCH_MATCH[$i]}) ]] || continue
			n=${PATCH[$i]%.patch} && n=${n#buildfix_kernel_} && n=${n#ubuntu-}
			printf "PATCH %s %s\n" "${n//_/-}" "${PATCH_MATCH[$i]}"
		done' _ "$1"
}
eq "dkms.conf: make line, modules, destination, and the patches for our kernel (the 7.0 build fix) are Ubuntu's" \
	"$(dkconf tests/fixtures/nvidia-dkms-620-open-620.85.02.dkms.conf)" \
	"$(dkconf "$T/dkms.conf")"
eq "dkms.conf: ... which builds 32 jobs as 16, with our kernel's headers" "1" \
	"$(dkconf "$T/dkms.conf" | grep -c "^MAKE .*'make' -j16 .* KERNEL_UNAME=7.0.0-2027.28-n1x1 .* SYSSRC=/lib/modules/7.0.0-2027.28-n1x1/build ")"
eq "dkms.conf: Ubuntu's 7.0 build fix is ours (nvidia-dkms/patches) and matches our kernels" "ubuntu-7.0-dma-buf-invalidate-mappings.patch|yes|yes" \
	"$(env -i bash -c '. "$1"; echo "${PATCH[0]}|$([[ 7.0.0-2027.28-n1x1 =~ ${PATCH_MATCH[0]} ]] && echo yes)|$([[ -f nvidia-dkms/patches/${PATCH[0]} ]] && echo yes)"' _ <(grep '^PATCH' "$T/dkms.conf"))"
# shellcheck disable=SC1091 # the fixture
eq "dkms.conf: Ubuntu's other patch, which ours doesn't carry, is for kernels before 5.13 only" "disable_fstack-clash-protection_fcf-protection.patch|no" \
	"$(env -i bash -c '. "$1"; echo "${PATCH[0]}|$([[ 7.0.0-2027.28-n1x1 =~ ${PATCH_MATCH[0]} ]] && echo yes || echo no)"' _ <(grep '^PATCH' tests/fixtures/nvidia-dkms-620-open-620.85.02.dkms.conf))"
# Ubuntu's tree is kernel-open's contents; ours is NVIDIA's whole tarball, which has it as kernel-open/.
eq "dkms.conf: the modules are built in kernel-open/" "kernel-open kernel-open kernel-open kernel-open kernel-open" \
	"$(env -i bash -c 'nproc() { echo 1; }; dpkg-query() { :; }; . "$1"; echo "${BUILT_MODULE_LOCATION[*]}"' _ "$T/dkms.conf")"
unset -f dkconf

# --- the scripts: placeholders, sh, shellcheck ---------------------------------------------------------
for s in $PK_SCRIPTS; do
	eq "$s: no placeholder left" "" "$(grep -o '@[A-Z_]*@' "$T/nvs/$s")"
	eq "$s: sh -n" 0 "$(sh -n "$T/nvs/$s" 2>&1; echo $?)"
	if command -v shellcheck >/dev/null; then
		eq "$s: shellcheck" "" "$(shellcheck -s sh "$T/nvs/$s" 2>&1)"
	else
		skip "$s: shellcheck" "no shellcheck"
	fi
done

# --- postinst, prerm, postrm -------------------------------------------------------------------------
hookstub() { printf '#!/bin/sh\necho "hook $1" >>"%s/log"\n' "$P" >"$P/hook"; }
pk_setup "$N1" "$N2" "$CAN" && mkdir -p "$P/modules/7.0.0-2026.27-n1x1" && rm -r "$P/dkms/nvidia/$O" && hookstub
eq "postinst: adds ours, runs the hook for each kernel with headers" "0|add $O|hook $CAN|hook $N1|hook $N2|nvidia/$O: added" "$(pk postinst configure)"
pk_setup "$N1" && hookstub && st "$O" "$N1" arm64 built
eq "postinst: a version left from a failed run is removed first" "0|remove $O --all|add $O|hook $N1|nvidia/$O: added" "$(pk postinst configure)"
pk_setup "$N1" && rmdir "$P/dkms/nvidia/$O/source" && printf '#!/bin/sh\nexit 3\n' >"$P/hook"
eq "postinst: a hook that fails fails it" 3 "$(pk postinst configure | cut -d'|' -f1)"
# dpkg backs out of an upgrade or removal of ours after our prerm took our version out (an unpack
# that fails, a failing preinst): our kernels get ours back.
for a in abort-upgrade abort-remove abort-deconfigure; do
	pk_setup "$N1" && rm -r "$P/dkms/nvidia/$O" && hookstub
	eq "postinst: $a: adds ours back and runs the hook" "0|add $O|hook $N1|nvidia/$O: added" "$(pk postinst "$a" "$O2")"
done
pk_setup "$N1" && hookstub
eq "postinst: nothing on triggered or anything else" "0|||0||" "$(pk postinst triggered /usr/src)|$(pk postinst foo)"
pk_setup "$N1" && st "$O" "$N1" arm64 installed && st 620.85.02 "$CAN" arm64 installed
eq "prerm: removes our version, every build of it (--all)" "0|remove $O --all|nvidia/620.85.02, $CAN, arm64: installed" "$(pk prerm remove)"
# B-05: without --all, dkms acts on the running kernel only, so the stand-in leaves the builds.
pk_setup "$N1" && st "$O" "$N1" arm64 installed && sed -i 's/ --all$//' "$P/prerm"
eq "prerm: (the stand-in: a remove without --all or -k takes no build of an n1x kernel off)" "0|remove $O|nvidia/$O, $N1, arm64: installed" "$(pk prerm remove)"
pk_setup "$N1" && st 620.85.02 "$N1" arm64 installed
eq "prerm: nothing when DKMS has no build of ours" "0||nvidia/620.85.02, $N1, arm64: installed" "$(pk prerm upgrade)"
pk_setup "$N1" && st "$O" "$N1" arm64 installed
eq "prerm: not on failed-upgrade" "0||nvidia/$O, $N1, arm64: installed" "$(pk prerm failed-upgrade)"
# postrm: our builds are gone (prerm); n1x kernels with headers and no driver get Ubuntu's back.
pk_setup "$N1" "$N2" "$CAN" && mkdir -p "$P/dkms/nvidia/620.85.02/source" && echo 'ii 620.85.02-0ubuntu0.26.04.1' >"$P/dq"
sed -i 's|^cat .*|echo "620.85.02-0ubuntu0.26.04.1"|' "$P/bin/dpkg-query" && st 620.85.02 "$N2" arm64 installed
eq "postrm: hands n1x kernels without a driver back to Ubuntu's, under arm64" \
	"0|install 620.85.02 $N1 arm64|nvidia/620.85.02, $N1, arm64: installed|nvidia/620.85.02, $N2, arm64: installed" "$(pk postrm remove)"
: >"$P/log" && : >"$P/status" && echo 10 >"$P/rc-build-620.85.02"
# EGA-02: each n1x kernel it leaves with no driver gets the hook's no-driver warning (nodriver).
nodrv() { echo "n1x-nvidia-dkms-620-open: WARNING: $1: no NVIDIA driver for $2, so it boots without a display driver; GRUB boots it by default if it is the newest kernel. Boot Canonical's kernel from GRUB's Advanced options until this is fixed. $3"; }
nwarns() { grep -c '^n1x-nvidia-dkms-620-open: WARNING: ' "$P/err"; }
eq "postrm: Ubuntu's fails to build: warns for each kernel, what that means and the way out; succeeds" "0|install 620.85.02 $N1 arm64|install 620.85.02 $N2 arm64||1|1|2" \
	"$(pk postrm remove)|$(for k in "$N1" "$N2"; do grep -cxF "$(nodrv "nvidia/620.85.02 did not install for $k (exit 10)" "$k" "See $P/dkms/nvidia/620.85.02/build/make.log; once that is fixed: sudo dkms install -m nvidia -v 620.85.02 -k $k -a arm64")" "$P/err"; done | paste -sd'|')|$(nwarns)"
: >"$P/log" && rm "$P/rc-build-620.85.02"
eq "postrm: not on purge or upgrade" "0|||0||" "$(pk postrm purge)|$(pk postrm upgrade)"
st 620.85.02 "$N1" arm64 installed
eq "postrm: Ubuntu's installed already on one kernel: hands back the other only, no warning" "0|install 620.85.02 $N2 arm64|0" "$(pk postrm remove | cut -d'|' -f1)|$(paste -sd'|' "$P/log")|$(nwarns)"
: >"$P/log" && : >"$P/status" && rm -r "$P/dkms/nvidia/620.85.02"
eq "postrm: Ubuntu's DKMS module not there: no install; warns for each n1x kernel, not Canonical's; succeeds" "0|||1|1|2" \
	"$(pk postrm remove)|$(for k in "$N1" "$N2"; do grep -cxF "$(nodrv "DKMS has no Ubuntu nvidia 620.85.02 to hand $k back to" "$k" "Ubuntu's driver: sudo apt install nvidia-dkms-620-open")" "$P/err"; done | paste -sd'|')|$(nwarns)"
rm -r "$P/modules/$N2/build"
eq "postrm: ... and a kernel without headers: says to install them too" "0|||1|1|2" \
	"$(pk postrm remove)|$(grep -cxF "$(nodrv "DKMS has no Ubuntu nvidia 620.85.02 to hand $N1 back to" "$N1" "Ubuntu's driver: sudo apt install nvidia-dkms-620-open")" "$P/err")|$(grep -cxF "$(nodrv "no headers for $N2, and DKMS has no Ubuntu nvidia 620.85.02 to hand it back to" "$N2" "Ubuntu's driver: sudo apt install linux-headers-$N2 nvidia-dkms-620-open")" "$P/err")|$(nwarns)"
mkdir -p "$P/dkms/nvidia/620.85.02/source"
eq "postrm: Ubuntu's there, a kernel without headers: hands back the other; warns for that one, with the way out" "0|install 620.85.02 $N1 arm64|1|1" \
	"$(pk postrm remove | cut -d'|' -f1)|$(paste -sd'|' "$P/log")|$(grep -cxF "$(nodrv "no headers for $N2" "$N2" "Install them, then Ubuntu's driver: sudo apt install linux-headers-$N2, then sudo dkms install -m nvidia -v 620.85.02 -k $N2 -a arm64")" "$P/err")|$(nwarns)"
rm -r "$P/modules/$N2/kernel" && mkdir -p "$P/modules/$N2/build/include"
: >"$P/log" && : >"$P/status"
eq "postrm: headers left of a removed kernel (no kernel/): not a kernel" "0|install 620.85.02 $N1 arm64|0" "$(pk postrm remove | cut -d'|' -f1)|$(paste -sd'|' "$P/log")|$(nwarns)"
: >"$P/log" && : >"$P/status"
sed -i 's|^echo .*|exit 1|' "$P/bin/dpkg-query"
eq "postrm: no user space: no install; warns, succeeds" "0|||1|1" \
	"$(pk postrm remove)|$(grep -cxF "$(nodrv "DKMS has no Ubuntu nvidia to hand $N1 back to" "$N1" "Ubuntu's driver: sudo apt install nvidia-dkms-620-open")" "$P/err")|$(nwarns)"
rm "$P/bin/dkms"
eq "postrm: no dkms: nothing" "0|||0" "$(pk postrm remove)|$(nwarns)"
# The package scripts run without the repository, so each has its own copy of the text.
nodriver_of() { sed -n '/^nodriver() {$/,/^}$/p' "$T/nvs/$1"; } # nodriver_of SCRIPT: its nodriver()
eq "postrm's no-driver warning is kernel-postinst's" "$(nodriver_of kernel-postinst)" "$(nodriver_of postrm)"
eq "... which both have" "3 3" "$(nodriver_of kernel-postinst | wc -l) $(nodriver_of postrm | wc -l)"
unset -f nodrv nwarns nodriver_of

# --- A-01: an upgrade of ours (620.85.02-n1x1 to -n1x2) whose build fails ---------------------------
# dpkg runs the old prerm (upgrade), unpacks, then the new postinst (configure). Ours was the
# kernel's driver; Ubuntu's 620.85.02 had stepped aside (added, no build).
pk_fill "$T/nvs2" "$O2"
pk_setup "$N1" && st "$O" "$N1" arm64 installed && added 620.85.02
eq "upgrade: the old prerm takes ours off the kernel" "0|remove $O --all|nvidia/620.85.02: added" "$(pk prerm upgrade "$O2")"
pk_install "$T/nvs2" && echo 10 >"$P/rc-build-$O2"
eq "upgrade: the new one fails to build: the postinst succeeds, the kernel gets Ubuntu's 620.85.02" \
	"0|remove $O --all|add $O2|build $O2 $N1 arm64|install 620.85.02 $N1 arm64|nvidia/620.85.02, $N1, arm64: installed|nvidia/$O2: added|nvidia/620.85.02: added" \
	"$(pk postinst configure "$O")"
eq "upgrade: ... and says why, where the log is, how to retry, and what the kernel runs instead" "1|1|1" \
	"$(grep -c "^dkms-n1x-nvidia: WARNING: nvidia/$O2, with n1x-kernel-ubuntu's patches/nvidia, failed on $N1 (exit 10; $P/dkms/nvidia/$O2/build/make.log). Once that is fixed: sudo $P/hook $N1$" "$P/err")|$(grep -c "^dkms-n1x-nvidia: nvidia/$O2 is not installed for $N1; installing Ubuntu's nvidia/620.85.02, without patches/nvidia$" "$P/out")|$(warns)"
: >"$P/log" && rm "$P/rc-build-$O2"
eq "upgrade: once the build is fixed, the hook run again hands the kernel to ours" \
	"0|build $O2 $N1 arm64|unbuild 620.85.02 $N1 arm64|install $O2 $N1 arm64|nvidia/$O2, $N1, arm64: installed|nvidia/$O2: added|nvidia/620.85.02: added" "$(pk hook "$N1")"
# The unpack of the new one fails (or its preinst): dpkg runs the old postinst with abort-upgrade.
pk_setup "$N1" && st "$O" "$N1" arm64 installed && added 620.85.02
pk prerm upgrade "$O2" >/dev/null && : >"$P/log"
eq "upgrade aborted: the old postinst gives the kernel ours back" \
	"0|add $O|build $O $N1 arm64|install $O $N1 arm64|nvidia/$O, $N1, arm64: installed|nvidia/$O: added|nvidia/620.85.02: added" "$(pk postinst abort-upgrade "$O2")"
unset -f hookstub pk_fill pk_install pk_setup pk st added warns
unset NVIDIA_VERSION BRANCH DEB_VERSION SIZE O2 s a P O N1 N2 CAN PK_SCRIPTS
