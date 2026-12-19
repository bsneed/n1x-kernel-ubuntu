# SPDX-License-Identifier: GPL-2.0-only
# GRUB helpers for scripts/install.sh and scripts/check.sh: what GRUB boots by default.
# Sourced, not run; tests/run.sh covers them.
# shellcheck shell=bash
#
# install.sh doesn't change GRUB's settings. With Ubuntu's GRUB_DEFAULT=0, GRUB boots its first
# entry, the newest kernel by its version sort (/etc/grub.d/10_linux sorts with version_sort -r
# from /usr/share/grub/grub-mkconfig_lib, which is /usr/lib/grub/grub-sort-version: Debian
# version order, after any flavour named in GRUB_FLAVOUR_ORDER). Our release
# 7.0.0-2027.28-n1x1 sorts above Canonical's 7.0.0-2027-nvidia-bos and below their next ABI,
# 7.0.0-2028-nvidia-bos (tests/t-grub-order.sh), so it is the default until Canonical's next
# kernel, which is then the default until ours is rebuilt on it.

# grub_setting VAR [DEFAULTFILE DROPINDIR]: the value grub-mkconfig gives VAR: /etc/default/grub,
# then every /etc/default/grub.d/*.cfg, sourced in that order in a subshell, as grub-mkconfig
# sources them (and as root, like update-grub). Prints an empty line if none sets it.
grub_setting() {
	(
		f=${2:-/etc/default/grub} d=${3:-/etc/default/grub.d}
		var=$1
		unset "$var"
		# shellcheck source=/dev/null
		[[ ! -r $f ]] || . "$f" >/dev/null 2>&1
		for c in "$d"/*.cfg; do
			# shellcheck source=/dev/null
			[[ ! -r $c ]] || . "$c" >/dev/null 2>&1
		done
		printf '%s\n' "${!var:-}"
	)
}

# grub_default_note VALUE RELEASE: what GRUB_DEFAULT=VALUE means for RELEASE, as one line for a
# warning; nothing for 0 (Ubuntu's, and unset is the same), which boots the first entry.
grub_default_note() {
	case $1 in
	'' | 0) ;;
	saved)
		echo "GRUB_DEFAULT=saved: GRUB boots the entry saved last (grub-set-default, or GRUB_SAVEDEFAULT=true), not the newest kernel, so it may not boot $2. install.sh leaves that as it is; boot $2 with sudo grub-reboot, or make GRUB follow the version order again with GRUB_DEFAULT=0 in /etc/default/grub and sudo update-grub." ;;
	*)
		echo "GRUB_DEFAULT=$1: GRUB boots that entry, not the newest kernel, so it may not boot $2. install.sh leaves that as it is; with Ubuntu's GRUB_DEFAULT=0 GRUB boots the newest kernel, which is $2 (until Canonical's next kernel)." ;;
	esac
}

# grub_first_kernel GRUBCFG: the kernel release of grub.cfg's first menu entry (the one
# GRUB_DEFAULT=0 boots): the /vmlinuz-<release> of the first linux line after the first
# menuentry. Fails if there is none.
grub_first_kernel() {
	[[ -r $1 ]] || { echo "cannot read $1" >&2; return 1; }
	awk '/^[[:space:]]*menuentry[[:space:]]/ { inside = 1 }
		inside && /^[[:space:]]*linux[[:space:]]/ {
			for (i = 2; i <= NF; i++) if ($i ~ /\/vmlinuz-/) {
				sub(/.*\/vmlinuz-/, "", $i); print $i; found = 1; exit
			}
		}
		END { exit !found }' "$1"
}
