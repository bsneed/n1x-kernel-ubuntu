# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib-ec-wake.sh (check.sh's warning about the ignore_wake workaround that
# patches/ubuntu/0004 replaces), with fake files.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. scripts/lib-ec-wake.sh
IGNORE_WAKE_PARAM=$T/ew-ignore_wake
ew() { printf '%s\n' "$1" >"$IGNORE_WAKE_PARAM"; s=$(ec_ignore_wake_status); echo "${s%% *}"; }
eq "ignore_wake: not given" OK "$(ew '(null)')"
eq "ignore_wake: not given, says so" "OK the EC can wake the laptop from suspend (no gpiolib_acpi.ignore_wake=NVDA9221:00@20)" \
	"$(ec_ignore_wake_status)"
eq "ignore_wake: the EC's pin" WARN "$(ew NVDA9221:00@20)"
eq "ignore_wake: the EC's pin, says what to do" \
	"WARN gpiolib_acpi.ignore_wake=NVDA9221:00@20: the EC can't wake the laptop, so opening the lid doesn't. This kernel's suspend-to-idle sleeps through the EC's other events without it (patches/ubuntu/0004): remove NVDA9221:00@20 from the kernel command line (GRUB_CMDLINE_LINUX_DEFAULT in /etc/default/grub or a file in /etc/default/grub.d, then sudo update-grub)" \
	"$(ec_ignore_wake_status)"
eq "ignore_wake: the EC's pin after another" WARN "$(ew INT33FC:02@12,NVDA9221:00@20)"
eq "ignore_wake: the EC's pin before another" WARN "$(ew NVDA9221:00@20,INT33FC:02@12)"
eq "ignore_wake: another pin of the controller" OK "$(ew NVDA9221:00@21)"
eq "ignore_wake: a longer pin number" OK "$(ew NVDA9221:00@200)"
eq "ignore_wake: another controller" OK "$(ew XNVDA9221:00@20)"
eq "ignore_wake: empty" OK "$(ew '')"
rm -f "$IGNORE_WAKE_PARAM"
eq "ignore_wake: unreadable" "WARN cannot read $IGNORE_WAKE_PARAM, so gpiolib_acpi.ignore_wake is unchecked" \
	"$(ec_ignore_wake_status)"
# shellcheck disable=SC2016 # expanded by the inner bash
eq "ignore_wake: the default is gpiolib_acpi's parameter" /sys/module/gpiolib_acpi/parameters/ignore_wake \
	"$(env -u IGNORE_WAKE_PARAM bash -c '. scripts/lib-ec-wake.sh; echo "$IGNORE_WAKE_PARAM"')"
# shellcheck disable=SC2016 # literal $(...) in check.sh
eq "check.sh sources lib-ec-wake.sh" 1 "$(grep -c '^\. "$(dirname "$0")/lib-ec-wake.sh"$' scripts/check.sh)"
# shellcheck disable=SC2016
eq "check.sh reports it on the P16" 1 "$(grep -c 's=$(ec_ignore_wake_status)' scripts/check.sh)"
unset IGNORE_WAKE_PARAM EC_WAKE_PIN
unset -f ew ec_ignore_wake_status
