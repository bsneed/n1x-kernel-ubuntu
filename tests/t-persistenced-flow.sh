# SPDX-License-Identifier: GPL-2.0-only
# Tests of scripts/install.sh's nvidia-persistenced override (lib-steps.sh's persistenced_apply
# and persistenced_drop) in a whole install and --remove, with the stand-ins of
# tests/lib-flow.sh on a fake machine. The packaged unit is the fixture, which is byte for byte
# rtx24's /usr/lib/systemd/system/nvidia-persistenced.service of nvidia-compute-utils-620
# 620.85.02-0ubuntu0.26.04.1: it has the ordering cycle, so install.sh writes the override.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. tests/lib-flow.sh
if command -v dpkg-deb >/dev/null; then
	FLOW=$T/flow-persistenced
	CYCLE=Before=systemd-backlight@backlight:nvidia_0.service
	RELOAD="update-initramfs -u -k all|systemctl daemon-reload|update-grub"
	# pc_install ARGS: install.sh's exit status, then its calls from update-initramfs on. Under a
	# umask that would keep the override from systemd's readers but for install.sh's chmod.
	pc_install() { echo "$(: >"$FLOW/log"; umask 077; flow_install "$@")|$(flow_log | sed 's/.*|\(update-initramfs\)/\1/')"; }
	# pc_expected: the override install.sh writes of $FLOW/unit, as lib-nvidia.sh makes it.
	pc_expected() { (PERSISTENCED_OVERRIDE=$FLOW/override && . scripts/lib-nvidia.sh && persistenced_override "$FLOW/unit"); }
	pc_has() { [[ -e $FLOW/override ]] && echo override || echo none; }

	flow_machine && cp tests/fixtures/nvidia-persistenced-620.service "$FLOW/unit"
	eq "persistenced: the unit has the cycle: install writes the override, then daemon-reload, before update-grub" \
		"0|$RELOAD" "$(pc_install --debs "$FLOW/debs")"
	eq "persistenced: the override is lib-nvidia.sh's, of the packaged unit" "$(pc_expected)" "$(cat "$FLOW/override")"
	eq "persistenced: the override has no cycle, and is the unit otherwise" \
		"$(grep -vxF "$CYCLE" "$FLOW/unit")" "$(grep -v '^#' "$FLOW/override")"
	eq "persistenced: readable by all, no temporary file left" "644|" "$(stat -c %a "$FLOW/override")|$([[ ! -e $FLOW/override.n1x ]] || echo left)"
	eq "persistenced: says so" 1 "$(grep -cxF "==> Wrote $FLOW/override: $FLOW/unit without its ordering cycle ($CYCLE)" "$FLOW/out")"
	cp "$FLOW/override" "$FLOW/override.first" 2>/dev/null || : >"$FLOW/override.first"
	eq "persistenced: a re-run leaves it, and doesn't reload" "0|update-initramfs -u -k all|update-grub|" \
		"$(pc_install --debs "$FLOW/debs")|$(cmp "$FLOW/override.first" "$FLOW/override")"

	# An NVIDIA update changes the packaged unit, which still has the cycle: refreshed.
	sed -i 's/--verbose$/--verbose --persistence-mode/' "$FLOW/unit"
	eq "persistenced: a changed unit: rewritten, then daemon-reload" "0|$RELOAD|$(pc_expected)" \
		"$(pc_install --debs "$FLOW/debs")|$(cat "$FLOW/override")"
	# Ubuntu fixed the unit (LP #2175497): ours goes.
	grep -vxF "$CYCLE" "$FLOW/unit" >"$FLOW/unit.n" && mv "$FLOW/unit.n" "$FLOW/unit"
	eq "persistenced: the unit without the cycle: ours deleted, then daemon-reload" "0|$RELOAD|none|1" \
		"$(pc_install --debs "$FLOW/debs")|$(pc_has)|$(grep -cxF "==> Removed $FLOW/override" "$FLOW/out")"
	eq "persistenced: the unit without the cycle, no override: nothing to do" "0|update-initramfs -u -k all|update-grub|none" \
		"$(pc_install --debs "$FLOW/debs")|$(pc_has)"

	# Someone else's override stays, with a warning.
	flow_machine && cp tests/fixtures/nvidia-persistenced-620.service "$FLOW/unit"
	printf '[Unit]\nDescription=mine\n' >"$FLOW/override"
	eq "persistenced: someone else's override stays, not reloaded" "0|update-initramfs -u -k all|update-grub|[Unit]|Description=mine" \
		"$(pc_install --debs "$FLOW/debs")|$(paste -sd'|' "$FLOW/override")"
	eq "persistenced: ... and says so" 1 "$(grep -c "^WARNING: $FLOW/override was not written by install.sh, so it stays as it is" "$FLOW/err")"
	eq "persistenced: --remove leaves someone else's" "0|update-initramfs -u -k all|update-grub|override" "$(pc_install --remove)|$(pc_has)"

	# --remove deletes ours.
	flow_machine && cp tests/fixtures/nvidia-persistenced-620.service "$FLOW/unit"
	[[ $(flow_install --debs "$FLOW/debs") -eq 0 && -e $FLOW/override ]] || echo "persistenced: install.sh failed: $(cat "$FLOW/err")" >&2
	eq "persistenced: --remove deletes ours, then daemon-reload, before update-grub" "0|$RELOAD|none|1" \
		"$(pc_install --remove)|$(pc_has)|$(grep -cxF "==> Removed $FLOW/override" "$FLOW/out")"
	eq "persistenced: --remove again: nothing to delete, no reload" "0|update-initramfs -u -k all|update-grub" "$(pc_install --remove)"

	# A failed daemon-reload (no systemd bus, a chroot) warns, and the rest still runs.
	flow_machine && cp tests/fixtures/nvidia-persistenced-620.service "$FLOW/unit" && touch "$FLOW/fail-systemctl"
	eq "persistenced: daemon-reload fails: install warns, writes the override, still runs update-grub and is done" \
		"0|$RELOAD|override|1|1|" "$(pc_install --debs "$FLOW/debs")|$(pc_has)|$(grep -c "^Done. Reboot into $FLOW_REL" "$FLOW/out")|$(grep -cxF \
		"WARNING: systemctl daemon-reload failed (see above); systemd reads the nvidia-persistenced override at the next boot" "$FLOW/err")|$(flow_err)"
	eq "persistenced: daemon-reload fails: --remove warns, deletes ours, still runs update-grub, and its record goes" \
		"0|$RELOAD|none|1|none|no state|Removed. GRUB boots the newest of Canonical's kernels again." \
		"$(pc_install --remove)|$(pc_has)|$(grep -cxF "WARNING: systemctl daemon-reload failed (see above); systemd goes back to the packaged nvidia-persistenced unit at the next boot" "$FLOW/err")|$(flow_ours)|$([[ -e $FLOW/state ]] && echo state || echo no state)|$(tail -1 "$FLOW/out")"
	unset -f pc_install pc_expected pc_has
	unset FLOW CYCLE RELOAD
else
	skip "install.sh persistenced flow" "no dpkg-deb"
fi
