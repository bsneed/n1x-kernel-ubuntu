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
#                  or n1x-nvidia-dkms-*-open is installed);
#   boot/          /boot, as BOOT_ROOT: apt-get adds and removes vmlinuz-<release>;
#   uname-r, arch  uname -r and dpkg --print-architecture; sb: mokutil --sb-state;
#   modinfo/MODULE.FIELD   what modinfo -n (FIELD n) or -F FIELD prints for MODULE;
#   fence          fence:yes or fence:no, whether $FLOW/dkms/nvidia.conf (NVIDIA_DKMS_CONF)
#                  existed when apt-get last installed nvidia-dkms-*, whose postinst builds;
#   fail-NAME      makes a call fail: fail-apt-install, fail-apt-purge, fail-sim,
#                  fail-dkms-install, fail-hook (bin/dkms-n1x-nvidia, our package's kernel hook),
#                  fail-ours (ours fails to build in that hook, which then installs Ubuntu's),
#                  fail-update-initramfs, fail-update-grub, fail-systemctl,
#                  fail-grub-set-default, fail-grub-reboot.
# Sourced by the tests; flow_stubs writes the stand-ins.
# shellcheck shell=bash

# The host tools the scripts and stand-ins may run for real: none is a package, boot, module
# or service manager (none of tests/run.sh's HOST_TRAP).
FLOW_TOOLS='awk basename bash cat chmod cmp cp cut date diff dirname dpkg-deb du env find git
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
		# flow_handback: our package's postrm. Each n1x kernel (with an image) that DKMS has no
		# nvidia for gets the version of Ubuntu's DKMS package back, if that is installed.
		flow_handback() {
			local s k f
			s=$(sed -n "s/^ii nvidia-dkms-[0-9]*-open=//p" "$FLOW/dpkg-db") s=${s%-0ubuntu*}
			[[ -n $s ]] || return 0
			for f in "$FLOW"/boot/vmlinuz-*-n1x*; do
				[[ -e $f ]] || continue
				k=${f##*/vmlinuz-}
				! grep -q "^nvidia/[^,]*, $k, .*: installed" "$FLOW/dkms-status" || continue
				echo "dkms install -m nvidia -v $s -k $k -a arm64" >>"$FLOW/log"
				echo "nvidia/$s, $k, arm64: installed" >>"$FLOW/dkms-status"
			done
		}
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
			# Ubuntu's DKMS package and ours bring dkms (rtx24 has none before), and their prerms
			# take their version's builds off (dkms remove --all), also on an upgrade to another
			# version; our postrm hands the n1x kernels back to Ubuntu's (flow_handback). Their
			# postinsts build nothing here: install.sh's nvidia_for_release does. A kernel image brings /boot/vmlinuz; its removal hook
			# (dkms kernel_prerm) takes off its builds under uname -m's architecture only.
			[[ $verb != install || $p != *nvidia-dkms-* || ! -e $FLOW/bin/dkms.off ]] || mv "$FLOW/bin/dkms.off" "$FLOW/bin/dkms"
			if [[ $verb == install && $p == nvidia-dkms-* ]]; then
				if [[ -e $FLOW/dkms/nvidia.conf ]]; then echo fence:yes; else echo fence:no; fi >"$FLOW/fence"
			fi
			o=$(sed -n "s/^.. $p=//p" "$FLOW/dpkg-db")
			if [[ $verb == install && $p == *nvidia-dkms-* && -n $o && $o != "$v" ]]; then
				o=${o%-0ubuntu*} && sed -i "/^nvidia\/${o//./\\.}, /d" "$FLOW/dkms-status"
			fi
			if [[ $p == linux-image-* ]]; then
				k=${p#linux-image-}
				if [[ $verb == install ]]; then touch "$FLOW/boot/vmlinuz-$k"; else rm -f "$FLOW/boot/vmlinuz-$k"; fi
				[[ $verb == install || ! -e $FLOW/bin/dkms ]] || sed -i "/^nvidia\/[^,]*, $k, aarch64:/d" "$FLOW/dkms-status"
			fi
			if [[ $verb != install && $p == *nvidia-dkms-* ]]; then
				o=$(sed -n "s/^.. $p=//p" "$FLOW/dpkg-db") o=${o%-0ubuntu*}
				[[ -z $o ]] || sed -i "/^nvidia\/${o//./\\.}, /d" "$FLOW/dkms-status"
			fi
			grep -v " $p=" "$FLOW/dpkg-db" >"$FLOW/dpkg-db.n" || true
			[[ $verb != install ]] || echo "ii $p=$v" >>"$FLOW/dpkg-db.n"
			mv "$FLOW/dpkg-db.n" "$FLOW/dpkg-db"
			[[ $verb == install || $p != n1x-nvidia-dkms-* ]] || flow_handback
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
			echo "nvidia/$5, $7, ${9:-aarch64}: installed" >>"$FLOW/dkms-status" ;;
		unbuild)
			grep -vxF "nvidia/$5, $7, $9: installed" "$FLOW/dkms-status" >"$FLOW/dkms-status.n" || true
			mv "$FLOW/dkms-status.n" "$FLOW/dkms-status" ;;
		esac
	EOF
	# Our package's kernel hook (N1X_NVIDIA_HOOK): ours for KERNEL, in place of every other build,
	# if the user space is ours's version and ours builds; else, with no build installed,
	# Ubuntu's version.
	_stub "$d" dkms-n1x-nvidia <<-'EOF'
		echo "dkms-n1x-nvidia $*" >>"$FLOW/log"
		[[ ! -f $FLOW/fail-hook ]] || exit 10
		o=$(sed -n "s/^ii n1x-nvidia-dkms-[0-9]*-open=//p" "$FLOW/dpkg-db")
		u=$(sed -n "s/^ii nvidia-kernel-common-[0-9]*=//p" "$FLOW/dpkg-db") u=${u%-*}
		s=$(sed -n "s/^ii nvidia-dkms-[0-9]*-open=//p" "$FLOW/dpkg-db") s=${s%-*}
		if [[ -n $o && ${o%-n1x*} == "$u" && ! -f $FLOW/fail-ours ]]; then
			sed -i "/^nvidia\/[^,]*, $1, /d" "$FLOW/dkms-status"
			echo "nvidia/$o, $1, arm64: installed" >>"$FLOW/dkms-status"
		elif [[ -n $s ]] && ! grep -q "^nvidia/[^,]*, $1, .*: installed" "$FLOW/dkms-status"; then
			echo "nvidia/$s, $1, arm64: installed" >>"$FLOW/dkms-status"
		fi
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

# The fake machine and install.sh runner of the install, remove, upgrade and bump flow tests.
. tests/lib-flow-install.sh
