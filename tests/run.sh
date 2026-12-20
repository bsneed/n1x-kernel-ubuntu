#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# n1x-kernel-ubuntu - tests of the helpers in scripts/ (tests/t-*.sh)
#
# Why: scripts/install.sh picks the NVIDIA driver, keeps DKMS off Canonical's kernels and checks
# every apt transaction with these helpers, and scripts/build.sh checks and unpacks Canonical's
# source package with them; a mistake there leaves a laptop booting a kernel without a GPU
# driver, or touches Canonical's kernel.
# Remove: nothing to remove; it only uses a temporary directory.
# Run with: bash tests/run.sh   (bash 4.4 or newer)
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/lib.sh
. scripts/grub.sh

pass=0 failed=0 skipped=0
# Canonical, so that paths the scripts print resolved match the ones the tests give them
# (a TMPDIR with .. or a symbolic link in it).
T=$(realpath "$(mktemp -d)")
trap 'rm -rf "$T"' EXIT

eq() { # eq NAME EXPECTED ACTUAL
	if [[ $2 == "$3" ]]; then
		pass=$((pass + 1))
	else
		failed=$((failed + 1))
		printf 'FAIL %s\n  expected: [%s]\n  actual:   [%s]\n' "$1" "$2" "$3"
	fi
}
fails() { # fails NAME COMMAND...: the command must exit non-zero
	local name=$1
	shift
	if ("$@") >/dev/null 2>&1; then
		failed=$((failed + 1))
		printf 'FAIL %s: expected a failure\n' "$name"
	else
		pass=$((pass + 1))
	fi
}
skip() { # skip NAME REASON: a test that cannot run here, counted and reported
	skipped=$((skipped + 1))
	printf 'SKIP %s: %s\n' "$1" "$2"
}

# The host tools that change the system. The flow tests (t-*-flow.sh) must never reach one of
# these on the host. The scripts they test run on lib-flow.sh's closed flow_path, which has no
# host directory; t-flow-path.sh's "the system's tools are stand-ins" checks that each of these
# resolves there to a stand-in or to nothing, whatever the host has: that is the guard for the
# scripts. This trap guards the test files' own code, outside flow_path: while they run, a
# logging fake of each is first on PATH, before the host's, and any call to one fails the run.
HOST_TRAP='apt apt-get dpkg dkms update-grub grub-mkconfig grub-set-default grub-reboot grub-install
	update-initramfs dracut systemctl mokutil modprobe depmod insmod rmmod kmod reboot shutdown
	poweroff efibootmgr sudo'
mkdir "$T/trap"
for c in $HOST_TRAP; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\n' "$c" "$T/trap.log" >"$T/trap/$c"
	chmod +x "$T/trap/$c"
done

for t in tests/t-*.sh; do
	hostpath=$PATH
	[[ $t != *-flow.sh ]] || PATH=$T/trap:$PATH
	# shellcheck source=/dev/null
	. "$t"
	PATH=$hostpath
done
eq "no flow test ran a host tool that changes the system" "" "$(cat "$T/trap.log" 2>/dev/null)"

echo "tests: $pass passed, $failed failed, $skipped skipped"
[[ $failed -eq 0 ]]
