# SPDX-License-Identifier: GPL-2.0-only
# Helper for scripts/check.sh on the ASUS ProArt P16: the boot parameter that keeps suspend from
# waking on every EC event where patches/ubuntu/0004 doesn't (Canonical's kernel, deep sleep),
# at the price of the lid not waking it (docs/ec-s2idle-wake.md).
# Sourced, not run; tests/t-ec-wake.sh covers it with fake files.
# shellcheck shell=bash

IGNORE_WAKE_PARAM=${IGNORE_WAKE_PARAM:-/sys/module/gpiolib_acpi/parameters/ignore_wake}
# The EC's event line: pin 20 of the GPIO controller NVDA9221:00.
EC_WAKE_PIN=NVDA9221:00@20

# ec_ignore_wake_status: check.sh's line, "OK|WARN message", from gpiolib_acpi's ignore_wake
# parameter (controller@pin[,controller@pin...]; "(null)" when it wasn't given). GRUB gives
# every kernel the same command line, and Canonical's kernel, which has no 0004, wakes 4 to 5 s
# into every suspend without the parameter; so does "deep" sleep, the default, which 0004
# doesn't touch. While it is set, 0004 is inactive too (the EC's wake GPIO is ignored). So the
# parameter is the expected state, and its absence the one to warn of.
ec_ignore_wake_status() {
	local v
	if ! v=$(cat "$IGNORE_WAKE_PARAM" 2>/dev/null); then
		echo "WARN cannot read $IGNORE_WAKE_PARAM, so gpiolib_acpi.ignore_wake is unchecked"
	elif [[ ,$v, == *",$EC_WAKE_PIN,"* ]]; then
		echo "OK gpiolib_acpi.ignore_wake=$v, kept for Canonical's kernel and for deep sleep; patches/ubuntu/0004 is inactive while it is set (docs/ec-s2idle-wake.md)"
	else
		echo "WARN no gpiolib_acpi.ignore_wake=$EC_WAKE_PIN: suspend on Canonical's kernel, which gets the same kernel command line from GRUB, and in deep sleep wakes within seconds (docs/ec-s2idle-wake.md)"
	fi
}
