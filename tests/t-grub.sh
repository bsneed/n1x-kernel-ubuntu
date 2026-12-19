# SPDX-License-Identifier: GPL-2.0-only
# Tests of grub.sh: GRUB's settings as grub-mkconfig sees them, what GRUB_DEFAULT means for our
# kernel, and the kernel of grub.cfg's first entry.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
# shellcheck disable=SC2016 # literal /etc/default/grub text in single quotes

# --- grub_setting: /etc/default/grub, then grub.d/*.cfg in order ---------------------------------
mkdir -p "$T/gd/grub.d"
cat >"$T/gd/grub" <<'EOF'
GRUB_DEFAULT=0
GRUB_TIMEOUT_STYLE=hidden
GRUB_TIMEOUT=0
GRUB_DISTRIBUTOR=`( . /etc/os-release && echo ${NAME} )`
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash console=tty0"
GRUB_CMDLINE_LINUX=""
EOF
# rtx24's drop-ins (dgx-desktop-kernel-configuration's nvidia-flavour.cfg among them).
printf 'GRUB_FLAVOUR_ORDER=nvidia\n' >"$T/gd/grub.d/nvidia-flavour.cfg"
printf 'GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT gpiolib_acpi.ignore_wake=NVDA9221:00@20"\n' >"$T/gd/grub.d/95-n1x-ec-ignore-wake.cfg"
printf 'GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT crashkernel=1G-:0M"\n' >"$T/gd/grub.d/zz-kdump-tools.cfg"
printf 'GRUB_DEFAULT=7\n' >"$T/gd/grub.d/not-a-cfg.txt"
gs() { grub_setting "$1" "$T/gd/grub" "$T/gd/grub.d"; }
eq "setting: GRUB_DEFAULT" 0 "$(gs GRUB_DEFAULT)"
eq "setting: from a drop-in" nvidia "$(gs GRUB_FLAVOUR_ORDER)"
eq "setting: drop-ins extend in name order" "quiet splash console=tty0 gpiolib_acpi.ignore_wake=NVDA9221:00@20 crashkernel=1G-:0M" \
	"$(gs GRUB_CMDLINE_LINUX_DEFAULT)"
eq "setting: unset" "" "$(gs GRUB_TOP_LEVEL)"
eq "setting: not from the environment" "" "$(GRUB_TOP_LEVEL=/boot/vmlinuz-x gs GRUB_TOP_LEVEL)"
eq "setting: a command substitution, as grub-mkconfig runs it" "$(. /etc/os-release 2>/dev/null && echo "${NAME:-}")" "$(gs GRUB_DISTRIBUTOR)"
printf 'GRUB_DEFAULT=saved\n' >"$T/gd/grub.d/60-default.cfg"
eq "setting: a later drop-in wins" saved "$(gs GRUB_DEFAULT)"
rm "$T/gd/grub.d/60-default.cfg"
eq "setting: only *.cfg drop-ins" 0 "$(gs GRUB_DEFAULT)"
eq "setting: no files" "" "$(grub_setting GRUB_DEFAULT "$T/none" "$T/none.d")"
eq "setting: leaves the caller's variables alone" "unset" "$(unset GRUB_DEFAULT; gs GRUB_DEFAULT >/dev/null; echo "${GRUB_DEFAULT:-unset}")"
unset -f gs

# --- what GRUB_DEFAULT means for RELEASE (D6: install.sh leaves it) -----------------------------
R=7.0.0-2027.28-n1x1
eq "default 0: nothing to say" "" "$(grub_default_note 0 "$R")"
eq "default unset: nothing to say" "" "$(grub_default_note "" "$R")"
eq "default saved" "GRUB_DEFAULT=saved: GRUB boots the entry saved last (grub-set-default, or GRUB_SAVEDEFAULT=true), not the newest kernel, so it may not boot $R. install.sh leaves that as it is; boot $R with sudo grub-reboot, or make GRUB follow the version order again with GRUB_DEFAULT=0 in /etc/default/grub and sudo update-grub." \
	"$(grub_default_note saved "$R")"
eq "default 2" "GRUB_DEFAULT=2: GRUB boots that entry, not the newest kernel, so it may not boot $R. install.sh leaves that as it is; with Ubuntu's GRUB_DEFAULT=0 GRUB boots the newest kernel, which is $R (until Canonical's next kernel)." \
	"$(grub_default_note 2 "$R")"
eq "default by title" 1 "$(grub_default_note 'Advanced options for Ubuntu>Ubuntu, with Linux 7.0.0-2027-nvidia-bos' "$R" | grep -c "^GRUB_DEFAULT=Advanced options for Ubuntu>Ubuntu, with Linux 7.0.0-2027-nvidia-bos: GRUB boots that entry")"

# --- the kernel of grub.cfg's first entry (what GRUB_DEFAULT=0 boots) ----------------------------
U=1699d65a-ef58-4709-8027-331efb9ab807
mkgrubcfg() { # mkgrubcfg KERNELRELEASE...: grub.cfg as Ubuntu's 10_linux writes it, newest first
	printf '### BEGIN /etc/grub.d/00_header ###\nset default="0"\n### END /etc/grub.d/00_header ###\n'
	printf '### BEGIN /etc/grub.d/10_linux ###\nfunction gfxmode {\n\tset gfxpayload="${1}"\n}\n'
	printf "menuentry 'Ubuntu' --class ubuntu \$menuentry_id_option 'gnulinux-simple-%s' {\n" "$U"
	printf '\trecordfail\n\tlinux\t/boot/vmlinuz-%s root=UUID=%s ro quiet splash\n\tinitrd\t/boot/initrd.img-%s\n}\n' "$1" "$U" "$1"
	printf "submenu 'Advanced options for Ubuntu' \$menuentry_id_option 'gnulinux-advanced-%s' {\n" "$U"
	local k
	for k in "$@"; do
		printf "\tmenuentry 'Ubuntu, with Linux %s' \$menuentry_id_option 'gnulinux-%s-advanced-%s' {\n" "$k" "$k" "$U"
		printf '\t\tlinux\t/boot/vmlinuz-%s root=UUID=%s ro quiet splash\n\t}\n' "$k" "$U"
	done
	printf '}\n### END /etc/grub.d/10_linux ###\n'
}
mkgrubcfg 7.0.0-2027.28-n1x1 7.0.0-2027-nvidia-bos >"$T/grub.cfg"
eq "first entry: ours" 7.0.0-2027.28-n1x1 "$(grub_first_kernel "$T/grub.cfg")"
mkgrubcfg 7.0.0-2028-nvidia-bos 7.0.0-2027.28-n1x1 7.0.0-2027-nvidia-bos >"$T/grub.cfg"
eq "first entry: Canonical's next ABI" 7.0.0-2028-nvidia-bos "$(grub_first_kernel "$T/grub.cfg")"
# Without the submenu (GRUB_DISABLE_SUBMENU=y) the first entry is still the newest kernel.
{ printf "menuentry 'Ubuntu, with Linux 7.3.6-n1x10' --class ubuntu {\n\tlinux /vmlinuz-7.3.6-n1x10 root=/dev/x ro\n}\n"
	printf "menuentry 'Ubuntu, with Linux 7.0.0-2027.28-n1x1' {\n\tlinux /vmlinuz-7.0.0-2027.28-n1x1 ro\n}\n"; } >"$T/flat.cfg"
eq "first entry: a /boot on its own partition (/vmlinuz-...)" 7.3.6-n1x10 "$(grub_first_kernel "$T/flat.cfg")"
printf "menuentry 'UEFI Firmware Settings' \$menuentry_id_option 'uefi-firmware' {\n\tfwsetup\n}\n" >"$T/nolinux.cfg"
fails "first entry: none boots Linux" grub_first_kernel "$T/nolinux.cfg"
fails "first entry: no grub.cfg" grub_first_kernel "$T/none.cfg"
unset -f mkgrubcfg
unset R U
