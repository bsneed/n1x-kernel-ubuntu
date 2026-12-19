# SPDX-License-Identifier: GPL-2.0-only
# Where our kernel sorts in GRUB's menu: with Ubuntu's GRUB_DEFAULT=0 GRUB boots its first entry,
# and /etc/grub.d/10_linux (grub 2.14-2ubuntu2.1 on 26.04, line 374) orders the kernels with
#   sed -e 's/\.old$/ 1/; / 1$/! s/$/ 2/' | version_sort -r | sed -e 's/ 1$/.old/; s/ 2$//'
# where version_sort (/usr/share/grub/grub-mkconfig_lib) is /usr/lib/grub/grub-sort-version:
# Debian version order (python-apt, "<abi>-0"), after the flavours GRUB_FLAVOUR_ORDER names.
# Checked here with sort -V, with dpkg's order, and with GRUB's own version_sort where
# grub-mkconfig_lib is installed (sourced from there; no GRUB code in this repository).
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash

R1=$(kernel_release 7.0.0-2027.28 1) R9=$(kernel_release 7.0.0-2027.28 9) R10=$(kernel_release 7.0.0-2027.28 10)
R29=$(kernel_release 7.0.0-2027.29 1) N28=$(kernel_release 7.0.0-2028.29 1)
C27=7.0.0-2027-nvidia-bos C27K=7.0.0-2027-nvidia-bos-64k C28=7.0.0-2028-nvidia-bos C26=7.0.0-2026-nvidia-bos
OLD=7.3.6-n1x10
# The menu order we need, newest first: Canonical's next ABI above everything of 2027 (ours on
# 2028 above that again), ours above Canonical's of the same ABI, our revisions in number order,
# and a 7.3 kernel left from before above them all (install.sh and check.sh warn about it).
WANT=("$OLD" "$N28" "$C28" "$R29" "$R10" "$R9" "$R1" "$C27K" "$C27" "$C26")
shuffled=("$C27" "$R1" "$C28" "$R10" "$OLD" "$C26" "$R9" "$N28" "$C27K" "$R29")

order_sortv() { printf '%s\n' "$@" | sort -rV | paste -sd' '; }
# dpkg's order is what GRUB's version_sort uses (with "-0" appended).
order_dpkg() {
	local -a l=("$@")
	local i j t
	for ((i = 0; i < ${#l[@]}; i++)); do
		for ((j = i + 1; j < ${#l[@]}; j++)); do
			if dpkg --compare-versions "${l[j]}-0" gt "${l[i]}-0"; then t=${l[i]} l[i]=${l[j]} l[j]=$t; fi
		done
	done
	printf '%s\n' "${l[@]}" | paste -sd' '
}
# shellcheck disable=SC2317,SC2329 # run through declare -f in a bash with GRUB_FLAVOUR_ORDER set
# GRUB's own: /boot/vmlinuz-<release> paths through 10_linux's pipeline, releases back out.
order_grub() {
	printf '/boot/vmlinuz-%s\n' "$@" | sed -e 's/\.old$/ 1/; / 1$/! s/$/ 2/' |
		sh -c '. /usr/share/grub/grub-mkconfig_lib && version_sort -r' |
		sed -e 's/ 1$/.old/; s/ 2$//; s|^/boot/vmlinuz-||' | paste -sd' '
}

eq "order: our name for revision 1" 7.0.0-2027.28-n1x1 "$R1"
eq "order: sort -V" "${WANT[*]}" "$(order_sortv "${shuffled[@]}")"
if command -v dpkg >/dev/null; then
	eq "order: dpkg (GRUB's comparison)" "${WANT[*]}" "$(order_dpkg "${shuffled[@]}")"
	# Package versions (KDEB_PKGVERSION is the release): a new revision is newer to dpkg too.
	for p in "$R9 lt $R10" "$R1 lt $R29" "$R29 lt $N28" "$R10 gt 7.0.0-2027.28" "$R1 gt 7.0.0-2027.28"; do
		read -r a op b <<<"$p"
		eq "order: dpkg --compare-versions $a $op $b" 0 "$(dpkg --compare-versions "$a" "$op" "$b"; echo $?)"
	done
else
	skip "order: dpkg" "no dpkg"
fi

if [[ -r /usr/share/grub/grub-mkconfig_lib ]]; then
	eq "order: GRUB's version_sort" "${WANT[*]}" "$(env -u GRUB_FLAVOUR_ORDER bash -c "$(declare -f order_grub); order_grub ${shuffled[*]}")"
	# rtx24 has GRUB_FLAVOUR_ORDER=nvidia (dgx-desktop-kernel-configuration): it matches kernels
	# ending in -nvidia only, not -nvidia-bos, so it changes nothing here.
	eq "order: GRUB with rtx24's GRUB_FLAVOUR_ORDER=nvidia" "${WANT[*]}" \
		"$(GRUB_FLAVOUR_ORDER=nvidia bash -c "$(declare -f order_grub); order_grub ${shuffled[*]}")"
	# A flavour named there goes first whatever its version: Canonical's kernels then sort above
	# ours, and install.sh's grub_report says GRUB boots theirs.
	eq "order: GRUB_FLAVOUR_ORDER=nvidia-bos puts Canonical's first" "$C28 $C27 $C26 $OLD $N28 $R29 $R10 $R9 $R1 $C27K" \
		"$(GRUB_FLAVOUR_ORDER=nvidia-bos bash -c "$(declare -f order_grub); order_grub ${shuffled[*]}")"
	# update-initramfs/kernel hooks may leave vmlinuz-<release>.old: it follows its own release.
	eq "order: GRUB puts a .old after its own kernel" "$C28 $R1 $R1.old $C27 $C27.old" \
		"$(env -u GRUB_FLAVOUR_ORDER bash -c "$(declare -f order_grub); order_grub $C27.old $R1.old $C27 $R1 $C28")"
	eq "order: GRUB, the two kernels rtx24 has once ours is installed" "$R1 $C27" \
		"$(env -u GRUB_FLAVOUR_ORDER bash -c "$(declare -f order_grub); order_grub $C27 $R1")"
	eq "order: GRUB, n1x10 above n1x9" "$R10 $R9" \
		"$(env -u GRUB_FLAVOUR_ORDER bash -c "$(declare -f order_grub); order_grub $R9 $R10")"
else
	skip "order: GRUB's version_sort" "no /usr/share/grub/grub-mkconfig_lib"
fi
unset -f order_sortv order_dpkg order_grub
unset R1 R9 R10 R29 N28 C27 C27K C28 C26 OLD WANT shuffled a op b p
