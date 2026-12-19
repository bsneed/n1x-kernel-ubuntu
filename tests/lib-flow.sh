# SPDX-License-Identifier: GPL-2.0-only
# Stand-ins for the system tools scripts/install.sh, check.sh and build.sh run, for the tests
# that run those scripts whole (tests/t-*-flow.sh). Each is a script in $FLOW/bin. The scripts
# run with PATH=$(flow_path): the stand-ins, then $FLOW/host, links to the host tools in
# FLOW_TOOLS (coreutils, git, dpkg-deb, compressors: run only on files under $FLOW). The host's
# PATH is not on it, so a tool with neither is "command not found" (and logged), never the
# host's: no test reaches the host's apt-get, dkms or update-grub, whatever the host has.
# tests/t-flow-path.sh checks this, for each of tests/run.sh's HOST_TRAP; run.sh's trap covers
# only the test files' own calls, outside flow_path. The stand-ins keep their state in files
# under $FLOW:
#   log            every call that would change the system (apt-get, dkms install/unbuild,
#                  update-initramfs, update-grub, systemctl, grub-set-default, grub-reboot),
#                  one line each, as called; grub.cfg-next: what update-grub writes;
#   dpkg-db        the installed packages, "STATUS name=version" lines (ii, rc, ...);
#   info/          dpkg's info directory (<pkg>.md5sums), as DPKG_INFO;
#   sim            what apt-get -s prints; dkms-status: dkms status's lines (bin/dkms.off:
#                  no dkms on PATH, as `command -v dkms` sees it, until nvidia-dkms-*-open
#                  is installed);
#   boot/          /boot, as BOOT_ROOT: apt-get adds and removes vmlinuz-<release>;
#   uname-r, arch  uname -r and dpkg --print-architecture; sb: mokutil --sb-state;
#   modinfo/MODULE.FIELD   what modinfo -n (FIELD n) or -F FIELD prints for MODULE;
#   fence          fence:yes or fence:no, whether $FLOW/dkms/nvidia.conf (NVIDIA_DKMS_CONF)
#                  existed when apt-get last installed nvidia-dkms-*, whose postinst builds;
#   fail-NAME      makes a call fail: fail-apt-install, fail-apt-purge, fail-sim,
#                  fail-dkms-install, fail-update-initramfs, fail-update-grub,
#                  fail-systemctl, fail-grub-set-default, fail-grub-reboot.
# Sourced by the tests; flow_stubs writes the stand-ins.
# shellcheck shell=bash

# The host tools the scripts and stand-ins may run for real: none is a package, boot, module
# or service manager (none of tests/run.sh's HOST_TRAP).
FLOW_TOOLS='awk basename bash cat chmod cmp cp cut date diff dirname dpkg-deb env find git
	gnuinstall grep gzip head id install ln ls md5sum mkdir mktemp mv nproc od paste patch
	readlink realpath rm sed sha256sum sleep sort stat tail tar tee touch tr true wc xargs xz zstd'

# flow_path: the PATH the scripts run with.
flow_path() { printf '%s' "$FLOW/bin:$FLOW/host"; }

# A command that is neither a stand-in nor in FLOW_TOOLS: logged to the call log, so that a
# test sees it, and not found.
command_not_found_handle() {
	[[ -z ${FLOW-} || :$PATH: != *":$FLOW/host:"* ]] || echo "not found: $1" >>"$FLOW/log"
	printf 'bash: %s: command not found\n' "$1" >&2
	return 127
}
export -f command_not_found_handle

# flow_stubs DIR: the stand-ins in DIR/bin, DIR/host, with an empty state in DIR.
flow_stubs() {
	local d=$1 t p
	rm -rf "$d" && mkdir -p "$d/bin" "$d/host" "$d/info" "$d/modinfo"
	for t in $FLOW_TOOLS; do
		p=$(type -P "$t") && ln -s "$p" "$d/host/$t"
	done
	: >"$d/log" && : >"$d/dpkg-db" && : >"$d/dkms-status"
	echo arm64 >"$d/arch" && echo 'SecureBoot disabled' >"$d/sb"
	_stub "$d" apt-get <<-'EOF'
		echo "apt-get $*" >>"$FLOW/log"
		verb='' sim=0
		while [[ $# -gt 0 ]]; do
			case $1 in
			-s) sim=1 ;;
			-o) shift ;;
			-*) ;;
			*) verb=$1; shift; break ;;
			esac
			shift
		done
		if [[ $sim -eq 1 ]]; then
			[[ ! -f $FLOW/fail-sim ]] || { echo "E: Unable to locate package x"; exit 100; }
			cat "$FLOW/sim" 2>/dev/null
			exit 0
		fi
		[[ ! -f $FLOW/fail-apt-$verb ]] || { echo "E: Sub-process /usr/bin/dpkg returned an error code (1)" >&2; exit 100; }
		for a; do
			if [[ $verb == install && $a == *.deb ]]; then
				p=$(dpkg-deb -f "$a" Package) v=$(dpkg-deb -f "$a" Version)
				dpkg-deb -I "$a" md5sums >"$FLOW/info/$p.md5sums"
			elif [[ $verb == install ]]; then
				p=${a%%=*} v=${a#*=}
			else
				p=$a
			fi
			# Ubuntu's DKMS package brings dkms (rtx24 has none before), and its prerm takes every
			# build off (dkms remove --all). A kernel image brings /boot/vmlinuz; its removal
			# hook (dkms kernel_prerm) takes off its builds under uname -m's architecture only.
			[[ $verb != install || $p != nvidia-dkms-* || ! -e $FLOW/bin/dkms.off ]] || mv "$FLOW/bin/dkms.off" "$FLOW/bin/dkms"
			if [[ $verb == install && $p == nvidia-dkms-* ]]; then
				if [[ -e $FLOW/dkms/nvidia.conf ]]; then echo fence:yes; else echo fence:no; fi >"$FLOW/fence"
			fi
			if [[ $p == linux-image-* ]]; then
				k=${p#linux-image-}
				if [[ $verb == install ]]; then touch "$FLOW/boot/vmlinuz-$k"; else rm -f "$FLOW/boot/vmlinuz-$k"; fi
				[[ $verb == install || ! -e $FLOW/bin/dkms ]] || sed -i "/^nvidia\/[^,]*, $k, aarch64:/d" "$FLOW/dkms-status"
			fi
			[[ $verb == install || $p != nvidia-dkms-* ]] || sed -i '/^nvidia\//d' "$FLOW/dkms-status"
			grep -v " $p=" "$FLOW/dpkg-db" >"$FLOW/dpkg-db.n" || true
			[[ $verb != install ]] || echo "ii $p=$v" >>"$FLOW/dpkg-db.n"
			mv "$FLOW/dpkg-db.n" "$FLOW/dpkg-db"
		done
	EOF
	_stub "$d" dpkg <<-'EOF'
		[[ $1 == --print-architecture ]] && cat "$FLOW/arch"
	EOF
	_stub "$d" dpkg-query <<-'EOF'
		fmt='' pkgs=() found=0
		while [[ $# -gt 0 ]]; do
			case $1 in
			-W) shift ;;
			-f) fmt=$2; shift 2 ;;
			*) pkgs+=("$1"); shift ;;
			esac
		done
		while read -r st nv; do
			n=${nv%%=*} v=${nv#*=}
			[[ ${#pkgs[@]} -eq 0 || " ${pkgs[*]} " == *" $n "* ]] || continue
			found=1
			out=${fmt//'${db:Status-Abbrev}'/"$st "} out=${out//'${Package}'/$n} out=${out//'${Version}'/$v}
			printf '%b' "$out"
		done <"$FLOW/dpkg-db"
		[[ ${#pkgs[@]} -eq 0 || $found -eq 1 ]] || { echo "dpkg-query: no packages found matching ${pkgs[*]}" >&2; exit 1; }
	EOF
	_stub "$d" dkms <<-'EOF'
		[[ $1 == status ]] && { cat "$FLOW/dkms-status"; exit 0; }
		echo "dkms $*" >>"$FLOW/log"
		case $1 in
		install)
			[[ ! -f $FLOW/fail-dkms-install ]] || exit 10
			echo "nvidia/$5, $7, aarch64: installed" >>"$FLOW/dkms-status" ;;
		unbuild)
			grep -vxF "nvidia/$5, $7, $9: installed" "$FLOW/dkms-status" >"$FLOW/dkms-status.n" || true
			mv "$FLOW/dkms-status.n" "$FLOW/dkms-status" ;;
		esac
	EOF
	# modinfo -k KERNEL -n nvidia: DKMS's module if dkms-status has it installed for KERNEL.
	_stub "$d" modinfo <<-'EOF'
		if [[ $1 == -k ]]; then
			grep -q "^nvidia/[^,]*, $2, .*: installed" "$FLOW/dkms-status" || exit 1
			echo "/lib/modules/$2/updates/dkms/nvidia.ko.zst"
			exit 0
		fi
		f=n
		[[ $1 == -n ]] || f=$2
		cat "$FLOW/modinfo/${!#}.$f" 2>/dev/null
	EOF
	_stub "$d" uname <<-'EOF'
		case $1 in -r) cat "$FLOW/uname-r" ;; -m) echo aarch64 ;; *) echo Linux ;; esac
	EOF
	_stub "$d" mokutil <<-'EOF'
		cat "$FLOW/sb"
	EOF
	_stub "$d" nvidia-smi <<-'EOF'
		[[ -f $FLOW/nvidia-smi ]] || exit 9
		[[ $1 == -L ]] && echo "GPU 0: NVIDIA RTX Spark" || echo "NVIDIA RTX Spark, 620.85.02, P8"
	EOF
	# update-grub writes grub.cfg-next (if there is one) to grub.cfg.
	_stub "$d" update-grub <<-'EOF'
		echo "update-grub${*:+ $*}" >>"$FLOW/log"
		[[ ! -f $FLOW/fail-update-grub ]] || exit 1
		[[ ! -f $FLOW/grub.cfg-next ]] || cp "$FLOW/grub.cfg-next" "$FLOW/grub.cfg"
	EOF
	local c
	for c in update-initramfs systemctl grub-set-default grub-reboot; do
		_stub "$d" "$c" <<-EOF
			echo "$c\${*:+ \$*}" >>"\$FLOW/log"
			[[ ! -f \$FLOW/fail-$c ]]
		EOF
	done
}

# _stub DIR NAME: the stand-in DIR/bin/NAME, whose body (bash) is on stdin.
_stub() {
	{ printf '#!/bin/bash\nset -u\n'; cat; } >"$1/bin/$2"
	chmod +x "$1/bin/$2"
}

# flow_log: the log, one line per call, joined with |, $FLOW's path shown as F.
flow_log() { sed "s|$FLOW|F|g" "$FLOW/log" | paste -sd'|'; }

# flow_deb DIR PACKAGE VERSION [FILE CONTENT]: a package DIR/PACKAGE_VERSION_arm64.deb (with
# md5sums) holding FILE, by default /usr/share/doc/PACKAGE/x with CONTENT "1".
flow_deb() {
	local root=$1/.root-$2 file=${4:-/usr/share/doc/$2/x}
	rm -rf "$root" && mkdir -p "$root/DEBIAN" "$root${file%/*}"
	printf 'Package: %s\nVersion: %s\nArchitecture: arm64\nMaintainer: t <t@t>\nDescription: t\n' "$2" "$3" >"$root/DEBIAN/control"
	printf '%s\n' "${5:-1}" >"$root$file"
	(cd "$root" && find . -path ./DEBIAN -prune -o -type f -printf '%P\0' | xargs -0 md5sum >DEBIAN/md5sums)
	dpkg-deb --root-owner-group -Zgzip --build "$root" "$1/${2}_${3}_arm64.deb" >/dev/null
	rm -rf "$root"
}

# no_ansi: stdin without colour escapes (check.sh's OK/WARN/FAIL).
no_ansi() { sed 's/\x1b\[[0-9;]*m//g'; }

# --- scripts/install.sh ------------------------------------------------------------------------
FLOW_REL=7.0.0-2027.28-n1x1 FLOW_NV=620.85.02-0ubuntu0.26.04.1

# flow_machine: $FLOW as rtx24 before install.sh: 26.04 arm64 with an N1x GPU (a ProArt P16),
# Canonical's kernel running with its NVIDIA 620 user space, our packages built in $FLOW/debs.
flow_machine() {
	flow_stubs "$FLOW"
	mkdir -p "$FLOW/debs" "$FLOW/pci/000f:01:00.0" "$FLOW/boot" "$FLOW/grub.d"
	flow_deb "$FLOW/debs" "linux-image-$FLOW_REL" "$FLOW_REL" "/boot/vmlinuz-$FLOW_REL"
	flow_deb "$FLOW/debs" "linux-headers-$FLOW_REL" "$FLOW_REL"
	(cd "$FLOW/debs" && sha256sum ./*.deb >SHA256SUMS)
	printf 'NAME="Ubuntu"\nVERSION_ID="26.04"\n' >"$FLOW/os-release"
	printf '0x10de\n' >"$FLOW/pci/000f:01:00.0/vendor" && printf '0x2e06\n' >"$FLOW/pci/000f:01:00.0/device"
	printf 'ProArt P16 H7607BA\n' >"$FLOW/dmi"
	printf 'ii %s\n' "nvidia-kernel-common-620=$FLOW_NV" "nvidia-utils-620=$FLOW_NV" \
		linux-image-7.0.0-2027-nvidia-bos=7.0.0-2027.28 >"$FLOW/dpkg-db"
	echo 7.0.0-2027-nvidia-bos >"$FLOW/uname-r"
	printf 'GRUB_DEFAULT=0\n' >"$FLOW/grub"
	flow_grub_cfg 7.0.0-2027-nvidia-bos >"$FLOW/grub.cfg"
	flow_grub_cfg "$FLOW_REL" >"$FLOW/grub.cfg-next"
	mv "$FLOW/bin/dkms" "$FLOW/bin/dkms.off"
}

# flow_grub_cfg RELEASE: a grub.cfg whose first entry boots RELEASE.
flow_grub_cfg() { printf "menuentry 'Ubuntu' {\n\tlinux\t/boot/vmlinuz-%s root=x ro\n}\n" "$1"; }

# flow_install ARGS...: install.sh's main, as root would run it, with the stand-ins and $FLOW's
# files in place of the system's; prints its exit status. Its output: $FLOW/out and $FLOW/err.
# The packaged nvidia-persistenced unit is $FLOW/unit (none unless a test puts one there), the
# override $FLOW/override. With FLOW_REPO set, it reads FLOW_REPO/sources (another N1X_REVISION).
flow_install() {
	# shellcheck disable=SC2016 # expanded by the inner bash
	env PATH="$(flow_path)" FLOW="$FLOW" DPKG_INFO="$FLOW/info" BOOT_ROOT="$FLOW/boot" PCI_ROOT="$FLOW/pci" \
		DMI_PRODUCT="$FLOW/dmi" SB_EFIVAR="$FLOW/no-efivar" LEGACY_STATE="$FLOW/state" LEGACY_PIN="$FLOW/legacy-pin" \
		NVIDIA_DKMS_CONF="$FLOW/dkms/nvidia.conf" EARLY_DRACUT="$FLOW/dracut/50-i2c-hid-early.conf" \
		PERSISTENCED_UNIT="$FLOW/unit" PERSISTENCED_OVERRIDE="$FLOW/override" \
		bash -c '. scripts/install.sh
			require_root() { :; }
			[[ -z ${FLOW_REPO-} ]] || REPO=$FLOW_REPO
			STATE=$FLOW/state GRUB_FILE=$FLOW/grub GRUB_DROPINS=$FLOW/grub.d GRUB_CFG=$FLOW/grub.cfg
			OS_RELEASE=$FLOW/os-release
			main "$@"' _ "$@" >"$FLOW/out" 2>"$FLOW/err"
	echo $?
}

# flow_err: install.sh's ERROR line(s), $FLOW shown as F.
flow_err() { grep '^ERROR' "$FLOW/err" | sed "s|$FLOW|F|g"; }

# flow_boot: the kernel images in $FLOW/boot, space-separated, or "none".
flow_boot() {
	local f out=()
	for f in "$FLOW"/boot/vmlinuz-*; do [[ ! -e $f ]] || out+=("${f##*/}"); done
	echo "${out[*]:-none}"
}

# flow_ours: what of install.sh's own files exist: the record, the DKMS setting.
flow_ours() {
	local s=''
	[[ ! -e $FLOW/state/installed-by-install.sh ]] || s+="record:$(cat "$FLOW/state/installed-by-install.sh") "
	[[ ! -e $FLOW/dkms/nvidia.conf ]] || s+="nvidia.conf "
	echo "${s:-none}"
}
