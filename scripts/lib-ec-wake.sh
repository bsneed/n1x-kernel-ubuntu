# SPDX-License-Identifier: GPL-2.0-only
# Helper for scripts/check.sh on the ASUS ProArt P16: the boot parameter that kept
# suspend-to-idle from waking on every EC event before patches/ubuntu/0004, at the price of the
# lid not waking it (docs/ec-s2idle-wake.md).
# Sourced, not run; tests/t-ec-wake.sh covers it with fake files.
# shellcheck shell=bash

IGNORE_WAKE_PARAM=${IGNORE_WAKE_PARAM:-/sys/module/gpiolib_acpi/parameters/ignore_wake}
# The EC's event line: pin 20 of the GPIO controller NVDA9221:00.
EC_WAKE_PIN=NVDA9221:00@20

# ec_ignore_wake_status: check.sh's line, "OK|WARN message", from gpiolib_acpi's ignore_wake
# parameter (controller@pin[,controller@pin...]; "(null)" when it wasn't given).
ec_ignore_wake_status() {
	local v
	if ! v=$(cat "$IGNORE_WAKE_PARAM" 2>/dev/null); then
		echo "WARN cannot read $IGNORE_WAKE_PARAM, so gpiolib_acpi.ignore_wake is unchecked"
	elif [[ ,$v, == *",$EC_WAKE_PIN,"* ]]; then
		echo "WARN gpiolib_acpi.ignore_wake=$v: the EC can't wake the laptop, so opening the lid doesn't. This kernel's suspend-to-idle sleeps through the EC's other events without it (patches/ubuntu/0004): remove $EC_WAKE_PIN from the kernel command line (GRUB_CMDLINE_LINUX_DEFAULT in /etc/default/grub or a file in /etc/default/grub.d, then sudo update-grub)"
	else
		echo "OK the EC can wake the laptop from suspend (no gpiolib_acpi.ignore_wake=$EC_WAKE_PIN)"
	fi
}
