# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib-ec-wake.sh (check.sh's line about the ignore_wake workaround, which Canonical's
# kernel and deep sleep still need; patches/ubuntu/0004 is inactive while it is set), with
# fake files. tests/t-check-flow.sh runs check.sh itself with both.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. scripts/lib-ec-wake.sh
IGNORE_WAKE_PARAM=$T/ew-ignore_wake
ew() { printf '%s\n' "$1" >"$IGNORE_WAKE_PARAM"; s=$(ec_ignore_wake_status); echo "${s%% *}"; }
EW_OK="OK gpiolib_acpi.ignore_wake=NVDA9221:00@20, kept for Canonical's kernel and for deep sleep; patches/ubuntu/0004 is inactive while it is set (docs/ec-s2idle-wake.md)"
EW_WARN="WARN no gpiolib_acpi.ignore_wake=NVDA9221:00@20: suspend on Canonical's kernel, which gets the same kernel command line from GRUB, and in deep sleep wakes within seconds (docs/ec-s2idle-wake.md)"
eq "ignore_wake: the EC's pin is what Canonical's kernel and deep sleep need" OK "$(ew NVDA9221:00@20)"
eq "ignore_wake: the EC's pin, says why it stays" "$EW_OK" "$(ec_ignore_wake_status)"
eq "ignore_wake: ... and never says to remove it" 0 "$(ec_ignore_wake_status | grep -ci remove)"
eq "ignore_wake: the EC's pin after another" OK "$(ew INT33FC:02@12,NVDA9221:00@20)"
eq "ignore_wake: ... names the whole value" "OK gpiolib_acpi.ignore_wake=INT33FC:02@12,NVDA9221:00@20," \
	"$(ec_ignore_wake_status | cut -d, -f1-2),"
eq "ignore_wake: the EC's pin before another" OK "$(ew NVDA9221:00@20,INT33FC:02@12)"
eq "ignore_wake: not given" WARN "$(ew '(null)')"
eq "ignore_wake: not given, says what goes wrong" "$EW_WARN" "$(ec_ignore_wake_status)"
eq "ignore_wake: another pin of the controller" WARN "$(ew NVDA9221:00@21)"
eq "ignore_wake: a longer pin number" WARN "$(ew NVDA9221:00@200)"
eq "ignore_wake: another controller" WARN "$(ew XNVDA9221:00@20)"
eq "ignore_wake: a prefix of the pin" WARN "$(ew NVDA9221:00@2)"
eq "ignore_wake: empty" WARN "$(ew '')"
eq "ignore_wake: empty, says what goes wrong" "$EW_WARN" "$(ec_ignore_wake_status)"
rm -f "$IGNORE_WAKE_PARAM"
eq "ignore_wake: unreadable" "WARN cannot read $IGNORE_WAKE_PARAM, so gpiolib_acpi.ignore_wake is unchecked" \
	"$(ec_ignore_wake_status)"
# shellcheck disable=SC2016 # expanded by the inner bash
eq "ignore_wake: the default is gpiolib_acpi's parameter" /sys/module/gpiolib_acpi/parameters/ignore_wake \
	"$(env -u IGNORE_WAKE_PARAM bash -c '. scripts/lib-ec-wake.sh; echo "$IGNORE_WAKE_PARAM"')"
unset IGNORE_WAKE_PARAM EC_WAKE_PIN EW_OK EW_WARN
unset -f ew ec_ignore_wake_status
