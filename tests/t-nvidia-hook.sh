# SPDX-License-Identifier: GPL-2.0-only
# Tests of our NVIDIA DKMS package's kernel hooks (nvidia-dkms/kernel-postinst, kernel-prerm),
# run as sh against tests/lib-nvidia-pkg.sh's stand-ins. The package's other scripts:
# tests/t-nvidia-pkg.sh. The real thing: docs/rehearsal.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. tests/lib-nvidia-pkg.sh

# --- the kernel hook: ours where it builds -----------------------------------------------------------
pk_setup "$N1"
eq "hook: an n1x kernel gets ours, built and installed under arm64" "0|build $O $N1 arm64|install $O $N1 arm64|nvidia/$O, $N1, arm64: installed" "$(pk hook "$N1")"
eq "hook: ... with no warning" "0" "$(warns)"
: >"$P/log"
eq "hook: ours installed already: nothing to do" "0||nvidia/$O, $N1, arm64: installed" "$(pk hook "$N1")"
pk_setup "$N1" && st 620.85.02 "$N1" arm64 installed && st 620.85.02 "$N1" aarch64 installed
eq "hook: Ubuntu's builds of the same NVIDIA version, any architecture, step aside after ours built" \
	"0|build $O $N1 arm64|unbuild 620.85.02 $N1 arm64|unbuild 620.85.02 $N1 aarch64|install $O $N1 arm64|nvidia/$O, $N1, arm64: installed" "$(pk hook "$N1")"
eq "hook: ... and says so" 2 "$(grep -c "^dkms-n1x-nvidia: nvidia/620.85.02 (a.*) steps aside for $O on $N1$" "$P/out")"
pk_setup "$N1" "$CAN" && st 620.85.02 "$CAN" arm64 installed
eq "hook: Canonical's kernel is not touched" "0||nvidia/620.85.02, $CAN, arm64: installed" "$(pk hook "$CAN")"
# EGB-03: each with headers, so that only the kernel pattern keeps the hook off them.
pk_setup "$N1" 7.3.6-n1x10 "$N1-dbg"
eq "hook: nor a 7.3 n1x kernel, nor a debug flavour" "0|||0||" "$(pk hook 7.3.6-n1x10)|$(pk hook "$N1-dbg")"
pk_setup && mkdir -p "$P/modules/$N1"
eq "hook: an n1x kernel without headers: nothing, and says so" "0||1" "$(pk hook "$N1" | cut -d'|' -f1-2)|$(grep -c "^dkms-n1x-nvidia: no headers for $N1, so no NVIDIA driver for it; install linux-headers-$N1, then run sudo $P/hook $N1$" "$P/err")"
pk_setup "$N1" && rm -r "$P/dkms/nvidia/$O"
eq "hook: our version not added to DKMS: nothing" "0||" "$(pk hook "$N1")"
pk_setup "$N1" && rm "$P/bin/dkms"
eq "hook: no dkms: nothing" "0||" "$(pk hook "$N1")"

# --- ours not for this user space (77): the kernel keeps or gets Ubuntu's (N3) ----------------------
# R2-01: each "no NVIDIA driver" warning says what that means for the next boot, and the way out.
nodrv="no NVIDIA driver for $N1, so it boots without a display driver; GRUB boots it by default if it is the newest kernel. Boot Canonical's kernel from GRUB's Advanced options until this is fixed."
# After a bump, Ubuntu's 620.85.03 was installed over ours (left built); ours no longer builds.
pk_setup "$N1" && st "$O" "$N1" arm64 built && st 620.85.03 "$N1" arm64 installed && echo 77 >"$P/rc-build-$O"
eq "hook: ours built but no longer for this user space: rebuilt (77), Ubuntu's stays, no warning" \
	"0|unbuild $O $N1 arm64|build $O $N1 arm64|nvidia/620.85.03, $N1, arm64: installed|0" "$(pk hook "$N1")|$(warns)"
pk_setup "$N1" && added 620.85.02 620.85.03 "$O" && echo 77 >"$P/rc-build-$O"
eq "hook: ours skipped, no build: Ubuntu's newest version, under arm64" \
	"0|build $O $N1 arm64|install 620.85.03 $N1 arm64|nvidia/$O: added|nvidia/620.85.02: added|nvidia/620.85.03, $N1, arm64: installed|nvidia/620.85.03: added" "$(pk hook "$N1")"
# B-03: ours (620.85.02-n1x1) sorts above Ubuntu's of the same NVIDIA version (620.85.02).
pk_setup "$N1" && added 620.85.02 "$O" && echo 77 >"$P/rc-build-$O"
eq "hook: ours skipped, Ubuntu's of the same version below it: Ubuntu's, not ours again" \
	"0|build $O $N1 arm64|install 620.85.02 $N1 arm64|nvidia/620.85.02, $N1, arm64: installed|nvidia/$O: added|nvidia/620.85.02: added|0" "$(pk hook "$N1")|$(warns)"
# EGB-04: the fence can't do that (it keeps Ubuntu's off only where ours is installed), but
# Ubuntu's own dkms.conf could; the kernel then has no driver, and the hook says so.
pk_setup "$N1" && added 620.85.02 && echo 77 >"$P/rc-build-$O" && echo 77 >"$P/rc-build-620.85.02"
eq "hook: ... which skips too: success, and warns that the kernel has no driver, what that means, and the way out" \
	"0|build $O $N1 arm64|install 620.85.02 $N1 arm64|nvidia/620.85.02: added|1|1|0" \
	"$(pk hook "$N1")|$(grep -cxF "dkms-n1x-nvidia: WARNING: nvidia/$O is not for $N1 (the NVIDIA user space is not 620.85.02), and nvidia/620.85.02 does not build for $N1 either (exit 77): $nodrv A BUILD_EXCLUSIVE_* setting of /usr/src/nvidia-620.85.02/dkms.conf or /etc/dkms/nvidia.conf keeps it off; once that is fixed: sudo $P/hook $N1" "$P/err")|$(warns)|$(grep -c 'older install.sh' "$P/err")"
pk_setup "$N1" && added 620.85.02 && echo 77 >"$P/rc-build-$O" && echo 10 >"$P/rc-build-620.85.02"
eq "hook: ... which fails: succeeds, and warns that the kernel has no driver, what that means, and the way out" "0|1" \
	"$(pk hook "$N1" | cut -d'|' -f1)|$(grep -cxF "dkms-n1x-nvidia: WARNING: nvidia/620.85.02 did not install for $N1 either (exit 10): $nodrv See $P/dkms/nvidia/620.85.02/build/make.log; once that is fixed: sudo $P/hook $N1" "$P/err")"
pk_setup "$N1" && echo 77 >"$P/rc-build-$O"
eq "hook: ours skipped and no other version: nothing, success, says so, what that means, and the way out" "0|build $O $N1 arm64||1" \
	"$(pk hook "$N1")|$(grep -cxF "dkms-n1x-nvidia: WARNING: nvidia/$O is not for $N1 (the NVIDIA user space is not 620.85.02), and DKMS has no other nvidia version: $nodrv Ubuntu's driver: sudo apt install nvidia-dkms-620-open, then sudo $P/hook $N1" "$P/err")"

# --- A-01: ours fails (not 77): the kernel keeps or gets Ubuntu's, the hook succeeds and warns ------
fail_warn="^dkms-n1x-nvidia: WARNING: nvidia/$O, with n1x-kernel-ubuntu's patches/nvidia, failed on $N1 (exit 10; $P/dkms/nvidia/$O/build/make.log). Once that is fixed: sudo $P/hook $N1$"
pk_setup "$N1" && st 620.85.02 "$N1" arm64 installed && echo 10 >"$P/rc-build-$O"
eq "hook: ours fails to build: succeeds, and Ubuntu's build stays installed" "0|build $O $N1 arm64|nvidia/620.85.02, $N1, arm64: installed" "$(pk hook "$N1")"
eq "hook: ... and warns: the failure, where its log is, how to retry, what the kernel keeps" "1|1|2" \
	"$(grep -c "$fail_warn" "$P/err")|$(grep -c "^dkms-n1x-nvidia: WARNING: $N1 keeps nvidia/620.85.02, without patches/nvidia$" "$P/err")|$(warns)"
pk_setup "$N1" && added 620.85.02 && echo 10 >"$P/rc-build-$O"
eq "hook: ours fails to build on a kernel with no driver (ours taken off by an upgrade): Ubuntu's, under arm64" \
	"0|build $O $N1 arm64|install 620.85.02 $N1 arm64|nvidia/620.85.02, $N1, arm64: installed|nvidia/620.85.02: added|1|1" \
	"$(pk hook "$N1")|$(grep -c "$fail_warn" "$P/err")|$(grep -c "^dkms-n1x-nvidia: nvidia/$O is not installed for $N1; installing Ubuntu's nvidia/620.85.02, without patches/nvidia$" "$P/out")"
pk_setup "$N1" && added 620.85.02 && echo 10 >"$P/rc-build-$O" && echo 77 >"$P/rc-build-620.85.02"
eq "hook: ... with an older /etc/dkms/nvidia.conf that keeps Ubuntu's off: succeeds, warns: no driver, what that means, the way out" "0|1" \
	"$(pk hook "$N1" | cut -d'|' -f1)|$(grep -cxF "dkms-n1x-nvidia: WARNING: /etc/dkms/nvidia.conf keeps nvidia/620.85.02 off $N1: $nodrv It is from an older install.sh: sudo bash scripts/install.sh, in the checkout, writes the current one; then sudo $P/hook $N1" "$P/err")"
pk_setup "$N1" && added 620.85.02 && echo 10 >"$P/rc-build-$O" && echo 11 >"$P/rc-build-620.85.02"
eq "hook: ... Ubuntu's fails too: succeeds, warns: no driver, what that means, the way out" "0|1|2" \
	"$(pk hook "$N1" | cut -d'|' -f1)|$(grep -cxF "dkms-n1x-nvidia: WARNING: nvidia/620.85.02 did not install for $N1 either (exit 11): $nodrv See $P/dkms/nvidia/620.85.02/build/make.log; once that is fixed: sudo $P/hook $N1" "$P/err")|$(warns)"
pk_setup "$N1" && echo 10 >"$P/rc-build-$O"
eq "hook: ... no other version: succeeds, warns: no driver, what that means, the way out" "0|build $O $N1 arm64||1" \
	"$(pk hook "$N1")|$(grep -cxF "dkms-n1x-nvidia: WARNING: nvidia/$O is not installed for $N1, and DKMS has no other nvidia version: $nodrv Ubuntu's driver: sudo apt install nvidia-dkms-620-open, then sudo $P/hook $N1" "$P/err")"
pk_setup "$N1" && st 620.85.02 "$N1" arm64 installed && added 620.85.02 && echo 6 >"$P/rc-install-$O"
eq "hook: ours fails to install after Ubuntu's stepped aside: Ubuntu's is installed again" \
	"0|build $O $N1 arm64|unbuild 620.85.02 $N1 arm64|install $O $N1 arm64|install 620.85.02 $N1 arm64|nvidia/620.85.02, $N1, arm64: installed|nvidia/$O, $N1, arm64: built|nvidia/620.85.02: added|1" \
	"$(pk hook "$N1")|$(grep -c "failed on $N1 (exit 6; " "$P/err")"
pk_setup "$N1" && st 620.85.02 "$N1" arm64 installed && echo 5 >"$P/rc-unbuild-620.85.02"
eq "hook: Ubuntu's won't step aside: ours is not installed over it, Ubuntu's stays" \
	"0|build $O $N1 arm64|unbuild 620.85.02 $N1 arm64|nvidia/620.85.02, $N1, arm64: installed|nvidia/$O, $N1, arm64: built" "$(pk hook "$N1")"
# R2-02: the warning names the build that didn't step aside, not a failed build and its make.log.
eq "hook: ... and warns: which build didn't step aside, how to retry, what the kernel keeps; no make.log" "1|1|2|0" \
	"$(grep -cxF "dkms-n1x-nvidia: WARNING: nvidia/620.85.02 (arm64) did not step aside on $N1 (dkms unbuild exit 5), so nvidia/$O, built, is not installed over it. Once it is off $N1 (sudo dkms unbuild -m nvidia -v 620.85.02 -k $N1 -a arm64): sudo $P/hook $N1" "$P/err")|$(grep -c "^dkms-n1x-nvidia: WARNING: $N1 keeps nvidia/620.85.02, without patches/nvidia$" "$P/err")|$(warns)|$(grep -c "make.log\|failed on" "$P/err")"
pk_setup "$N1" && st "$O" "$N1" arm64 built && added 620.85.02 && echo 9 >"$P/rc-unbuild-$O"
eq "hook: ours built but can't be unbuilt, so dkms build refuses (3): Ubuntu's" \
	"0|unbuild $O $N1 arm64|build $O $N1 arm64|install 620.85.02 $N1 arm64|nvidia/620.85.02, $N1, arm64: installed|nvidia/$O, $N1, arm64: built|nvidia/620.85.02: added|1" \
	"$(pk hook "$N1")|$(grep -c "failed on $N1 (exit 3; " "$P/err")"

# --- the kernel removal hook (prerm.d): every build for an n1x kernel taken off ---------------------
pk_setup "$N1" "$N2" "$CAN" && st "$O" "$N1" arm64 installed && st 620.85.03 "$N1" arm64 built && st 620.85.02 "$N1" aarch64 installed
st "$O" "$N2" arm64 installed && st 620.85.02 "$CAN" arm64 installed
eq "rmhook: an n1x kernel's builds, any version and architecture, are unbuilt; other kernels' stay" \
	"0|unbuild $O $N1 arm64|unbuild 620.85.03 $N1 arm64|unbuild 620.85.02 $N1 aarch64|nvidia/620.85.02, $CAN, arm64: installed|nvidia/$O, $N2, arm64: installed" \
	"$(pk rmhook "$N1" "/boot/vmlinuz-$N1")"
eq "rmhook: ... and says so" 3 "$(grep -c "^dkms-n1x-nvidia: removing nvidia/[^ ]* (a[a-z0-9]*) for $N1$" "$P/out")"
# EGB-03: each with a build, so that only the kernel pattern keeps the hook off them.
: >"$P/log" && st "$O" 7.3.6-n1x10 arm64 installed && st "$O" "$N2-dbg" arm64 installed
eq "rmhook: Canonical's kernel, a 7.3 n1x kernel, a debug flavour: nothing" "0||0||0|" \
	"$(pk rmhook "$CAN" | cut -d'|' -f1-2)|$(pk rmhook 7.3.6-n1x10 | cut -d'|' -f1-2)|$(pk rmhook "$N2-dbg" | cut -d'|' -f1-2)"
eq "rmhook: a kernel without builds: nothing" "0|" "$(pk rmhook "$N1" | cut -d'|' -f1-2)"
pk_setup "$N1" && st "$O" "$N1" arm64 installed && st 620.85.02 "$N1" aarch64 built && echo 4 >"$P/rc-unbuild-$O"
eq "rmhook: an unbuild that fails warns, the others go on, and the removal is not failed" \
	"0|unbuild $O $N1 arm64|unbuild 620.85.02 $N1 aarch64|nvidia/$O, $N1, arm64: installed|1" \
	"$(pk rmhook "$N1")|$(grep -c "^dkms-n1x-nvidia: WARNING: dkms unbuild -m nvidia -v $O -k $N1 -a arm64 failed; $P/modules/$N1 may stay behind$" "$P/err")"
pk_setup "$N1" && st "$O" "$N1" arm64 installed && rm "$P/bin/dkms"
eq "rmhook: no dkms: nothing" "0|" "$(pk rmhook "$N1" | cut -d'|' -f1-2)"
unset -f pk_fill pk_install pk_setup pk st added warns
unset P O N1 N2 CAN PK_SCRIPTS fail_warn nodrv
