# SPDX-License-Identifier: GPL-2.0-only
# Tests of our NVIDIA DKMS package's templates (nvidia-dkms/): the control file, and the kernel
# hook, postinst, prerm and postrm run as sh against a stand-in dkms (its state: "nvidia/VERSION,
# KERNEL, ARCH: STATE" lines, as dkms status prints them) and fake /lib/modules and /var/lib/dkms.
# What DKMS decides from dkms.conf: tests/t-nvidia-conf.sh. The real thing: docs/rehearsal.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
# shellcheck disable=SC2016 # stand-in bodies in single quotes
. scripts/lib-build.sh
NVIDIA_VERSION=620.85.02 BRANCH=620 DEB_VERSION=620.85.02-n1x1 SIZE=12345
P=$T/nvpkg O=620.85.02-n1x1 N1=7.0.0-2027.28-n1x1 N2=7.0.0-2027.28-n1x2 CAN=7.0.0-2027-nvidia-bos

# --- control --------------------------------------------------------------------------------------
dkms_subst nvidia-dkms/control >"$T/control"
eq "control: no placeholder left" "" "$(grep -o '@[A-Z_]*@' "$T/control")"
eq "control: name and version" "Package: n1x-nvidia-dkms-620-open|Version: 620.85.02-n1x1" "$(grep -e '^Package:' -e '^Version:' "$T/control" | paste -sd'|')"
# The full source tree has C++ (the DisplayPort library, src/common/displayport); dkms pulls in
# gcc only, so without g++ the build fails on a system without build-essential.
eq "control: depends on dkms and g++ only, unversioned" "Depends: dkms, g++" "$(grep '^Depends:' "$T/control")"
eq "control: no relation that could hold back, remove or replace a package (N3)" "" \
	"$(grep -iE '^(Pre-Depends|Provides|Conflicts|Replaces|Breaks|Recommends|Enhances):' "$T/control")"
eq "control: size" "Installed-Size: 12345" "$(grep '^Installed-Size:' "$T/control")"
dkms_subst nvidia-dkms/dkms.conf >"$T/dkms.conf"
eq "dkms.conf: module nvidia at our version" 'PACKAGE_NAME="nvidia"|PACKAGE_VERSION="620.85.02-n1x1"' \
	"$(grep -e '^PACKAGE_NAME=' -e '^PACKAGE_VERSION=' "$T/dkms.conf" | paste -sd'|')"
eq "dkms.conf: the user space version it wants, no placeholder left" '1|' \
	"$(grep -c '^\[ "$n1x_us" = "620.85.02" \] || BUILD_EXCLUSIVE_KERNEL=' "$T/dkms.conf")|$(grep -o '@[A-Z_]*@' "$T/dkms.conf")"

# --- the scripts: placeholders, sh, shellcheck ---------------------------------------------------------
mkdir -p "$T/nvs"
for s in kernel-postinst postinst prerm postrm; do
	dkms_subst "nvidia-dkms/$s" >"$T/nvs/$s"
	eq "$s: no placeholder left" "" "$(grep -o '@[A-Z_]*@' "$T/nvs/$s")"
	eq "$s: sh -n" 0 "$(sh -n "$T/nvs/$s" 2>&1; echo $?)"
	if command -v shellcheck >/dev/null; then
		eq "$s: shellcheck" "" "$(shellcheck -s sh "$T/nvs/$s" 2>&1)"
	else
		skip "$s: shellcheck" "no shellcheck"
	fi
done

# --- stand-ins -------------------------------------------------------------------------------------
# pk_setup KERNEL...: kernels with headers in $P/modules, our version added to DKMS, no build.
pk_setup() {
	rm -rf "$P" && mkdir -p "$P/bin" "$P/tools" "$P/dkms/nvidia/$O/source"
	: >"$P/log" && : >"$P/status"
	local k t
	# The scripts run on $P/bin (stand-ins) and $P/tools only: never the host's dkms.
	for t in cat grep mv sed sort tail; do ln -s "$(type -P "$t")" "$P/tools/$t"; done
	for k; do mkdir -p "$P/modules/$k/build/include"; done
	cat >"$P/bin/dkms" <<-'EOF'
		#!/bin/bash
		# dkms ACTION -m M -v V -k K -a A, or dkms status [-m M] [-v V] [-k K] [-a A]
		act=$1; shift; v='' k='' a=''
		while [[ $# -gt 0 ]]; do case $1 in -v) v=$2; shift ;; -k) k=$2; shift ;; -a) a=$2; shift ;; esac; shift; done
		if [[ $act == status ]]; then
			while IFS= read -r l; do
				[[ -z $v || $l == "nvidia/$v,"* || $l == "nvidia/$v:"* ]] || continue
				[[ -z $k || $l == *", $k, "* ]] || continue
				printf '%s\n' "$l"
			done <"$P/status"
			exit 0
		fi
		echo "$act $v${k:+ $k}${a:+ $a}" >>"$P/log"
		rc() { [[ ! -f $P/rc-$1-$v ]] || exit "$(cat "$P/rc-$1-$v")"; }
		drop() { grep -vF "nvidia/$v, $k, $a: " "$P/status" >"$P/s" || true; mv "$P/s" "$P/status"; }
		case $act in
		build) rc build; drop; echo "nvidia/$v, $k, $a: built" >>"$P/status" ;;
		install)
			grep -qF "nvidia/$v, $k, $a: built" "$P/status" || rc build
			rc install; drop; echo "nvidia/$v, $k, $a: installed" >>"$P/status" ;;
		unbuild) drop ;;
		remove) grep -vF "nvidia/$v," "$P/status" >"$P/s" || true; mv "$P/s" "$P/status" ;;
		esac
	EOF
	printf '#!/bin/bash\ncat "%s/dq" 2>/dev/null\n[[ -f "%s/dq" ]]\n' "$P" "$P" >"$P/bin/dpkg-query"
	chmod +x "$P/bin/dkms" "$P/bin/dpkg-query"
	local s
	for s in kernel-postinst postinst prerm postrm; do
		sed -e "s|/lib/modules|$P/modules|g" -e "s|/var/lib/dkms|$P/dkms|g" \
			-e "s|/usr/share/kernel/postinst.d/dkms-n1x-nvidia|$P/hook|g" "$T/nvs/$s" >"$P/$s"
		chmod +x "$P/$s"
	done
	mv "$P/kernel-postinst" "$P/hook"
}
# pk SCRIPT ARGS...: SCRIPT's exit status, then its calls (|), then the DKMS state (| between lines)
pk() {
	local rc
	env PATH="$P/bin:$P/tools" P="$P" "$P/$1" "${@:2}" >"$P/out" 2>&1
	rc=$?
	echo "$rc|$(paste -sd'|' "$P/log")|$(LC_ALL=C sort "$P/status" | paste -sd'|')"
}
st() { printf 'nvidia/%s, %s, %s: %s\n' "$@" >>"$P/status"; } # st VERSION KERNEL ARCH STATE

# --- the kernel hook ---------------------------------------------------------------------------------
pk_setup "$N1"
eq "hook: an n1x kernel gets ours, built and installed under arm64" "0|build $O $N1 arm64|install $O $N1 arm64|nvidia/$O, $N1, arm64: installed" "$(pk hook "$N1")"
: >"$P/log"
eq "hook: ours installed already: nothing to do" "0||nvidia/$O, $N1, arm64: installed" "$(pk hook "$N1")"
pk_setup "$N1" && st 620.85.02 "$N1" arm64 installed && st 620.85.02 "$N1" aarch64 installed
eq "hook: Ubuntu's builds of the same NVIDIA version, any architecture, step aside after ours built" \
	"0|build $O $N1 arm64|unbuild 620.85.02 $N1 arm64|unbuild 620.85.02 $N1 aarch64|install $O $N1 arm64|nvidia/$O, $N1, arm64: installed" "$(pk hook "$N1")"
eq "hook: ... and says so" 2 "$(grep -c "^dkms-n1x-nvidia: nvidia/620.85.02 (a.*) steps aside for $O on $N1$" "$P/out")"
pk_setup "$N1" "$CAN" && st 620.85.02 "$CAN" arm64 installed
eq "hook: Canonical's kernel is not touched" "0||nvidia/620.85.02, $CAN, arm64: installed" "$(pk hook "$CAN")"
pk_setup "$N1"
eq "hook: nor a 7.3 n1x kernel, nor a debug flavour" "0|||0||" "$(pk hook 7.3.6-n1x10)|$(pk hook "$N1-dbg")"
pk_setup && mkdir -p "$P/modules/$N1"
eq "hook: an n1x kernel without headers: nothing, and says so" "0||1" "$(pk hook "$N1" | cut -d'|' -f1-2)|$(grep -c "^dkms-n1x-nvidia: no headers for $N1" "$P/out")"
pk_setup "$N1" && rm -r "$P/dkms/nvidia/$O"
eq "hook: our version not added to DKMS: nothing" "0||" "$(pk hook "$N1")"
pk_setup "$N1" && rm "$P/bin/dkms"
eq "hook: no dkms: nothing" "0||" "$(pk hook "$N1")"
# N3: after a bump, Ubuntu's 620.85.03 was installed over ours (left built); ours no longer builds.
pk_setup "$N1" && st "$O" "$N1" arm64 built && st 620.85.03 "$N1" arm64 installed && echo 77 >"$P/rc-build-$O"
eq "hook: ours built but no longer for this user space: rebuilt (77), Ubuntu's stays" \
	"0|unbuild $O $N1 arm64|build $O $N1 arm64|nvidia/620.85.03, $N1, arm64: installed" "$(pk hook "$N1")"
pk_setup "$N1" && printf 'nvidia/620.85.02: added\nnvidia/620.85.03: added\nnvidia/%s: added\n' "$O" >>"$P/status" && echo 77 >"$P/rc-build-$O"
eq "hook: ours skipped, no build: Ubuntu's newest version, under arm64" \
	"0|build $O $N1 arm64|install 620.85.03 $N1 arm64|nvidia/$O: added|nvidia/620.85.02: added|nvidia/620.85.03, $N1, arm64: installed|nvidia/620.85.03: added" "$(pk hook "$N1")"
pk_setup "$N1" && printf 'nvidia/620.85.02: added\n' >>"$P/status" && echo 77 >"$P/rc-build-$O" && echo 77 >"$P/rc-build-620.85.02"
eq "hook: ... which skips too (fenced): nothing, success" "0|build $O $N1 arm64|install 620.85.02 $N1 arm64|nvidia/620.85.02: added" "$(pk hook "$N1")"
pk_setup "$N1" && printf 'nvidia/620.85.02: added\n' >>"$P/status" && echo 77 >"$P/rc-build-$O" && echo 10 >"$P/rc-build-620.85.02"
eq "hook: ... which fails: fails" 10 "$(pk hook "$N1" | cut -d'|' -f1)"
pk_setup "$N1" && echo 77 >"$P/rc-build-$O"
eq "hook: ours skipped and no other version: nothing, success, says so" "0|build $O $N1 arm64||1" \
	"$(pk hook "$N1")|$(grep -c "no other nvidia version: no NVIDIA driver for $N1" "$P/out")"
pk_setup "$N1" && st 620.85.02 "$N1" arm64 installed && echo 10 >"$P/rc-build-$O"
eq "hook: ours fails to build: fails, and Ubuntu's build stays installed" "10|build $O $N1 arm64|nvidia/620.85.02, $N1, arm64: installed" "$(pk hook "$N1")"
pk_setup "$N1" && echo 6 >"$P/rc-install-$O"
eq "hook: ours fails to install: fails" 6 "$(pk hook "$N1" | cut -d'|' -f1)"

# --- postinst, prerm, postrm -------------------------------------------------------------------------
pk_setup "$N1" "$N2" "$CAN" && mkdir -p "$P/modules/7.0.0-2026.27-n1x1" && rm -r "$P/dkms/nvidia/$O"
printf '#!/bin/sh\necho "hook $1" >>"%s/log"\n' "$P" >"$P/hook"
eq "postinst: adds ours, runs the hook for each kernel with headers" "0|add $O|hook $CAN|hook $N1|hook $N2|" "$(pk postinst configure)"
pk_setup "$N1" && printf '#!/bin/sh\necho "hook $1" >>"%s/log"\n' "$P" >"$P/hook"
eq "postinst: a version left from a failed run is removed first" "0|remove $O|add $O|hook $N1|" "$(pk postinst configure)"
pk_setup "$N1" && rmdir "$P/dkms/nvidia/$O/source" && printf '#!/bin/sh\nexit 3\n' >"$P/hook"
eq "postinst: a hook that fails fails it" 3 "$(pk postinst configure | cut -d'|' -f1)"
: >"$P/log"
eq "postinst: only on configure" "0||" "$(pk postinst abort-upgrade)"
pk_setup "$N1" && st "$O" "$N1" arm64 installed && st 620.85.02 "$CAN" arm64 installed
eq "prerm: removes our version, every build of it" "0|remove $O|nvidia/620.85.02, $CAN, arm64: installed" "$(pk prerm remove)"
pk_setup "$N1" && st 620.85.02 "$N1" arm64 installed
eq "prerm: nothing when DKMS has no build of ours" "0||nvidia/620.85.02, $N1, arm64: installed" "$(pk prerm upgrade)"
pk_setup "$N1" && st "$O" "$N1" arm64 installed
eq "prerm: not on failed-upgrade" "0||nvidia/$O, $N1, arm64: installed" "$(pk prerm failed-upgrade)"
# postrm: our builds are gone (prerm); n1x kernels with headers and no driver get Ubuntu's back.
pk_setup "$N1" "$N2" "$CAN" && mkdir -p "$P/dkms/nvidia/620.85.02/source" && echo 'ii 620.85.02-0ubuntu0.26.04.1' >"$P/dq"
sed -i 's|^cat .*|echo "620.85.02-0ubuntu0.26.04.1"|' "$P/bin/dpkg-query" && st 620.85.02 "$N2" arm64 installed
eq "postrm: hands n1x kernels without a driver back to Ubuntu's, under arm64" \
	"0|install 620.85.02 $N1 arm64|nvidia/620.85.02, $N1, arm64: installed|nvidia/620.85.02, $N2, arm64: installed" "$(pk postrm remove)"
: >"$P/log" && : >"$P/status" && echo 10 >"$P/rc-build-620.85.02"
eq "postrm: Ubuntu's fails to build: warns, succeeds" "0|install 620.85.02 $N1 arm64|install 620.85.02 $N2 arm64||2" \
	"$(pk postrm remove)|$(grep -c "WARNING: nvidia/620.85.02 did not install for 7.0.0-2027.28-n1x[12], which has no NVIDIA driver now" "$P/out")"
: >"$P/log" && rm "$P/rc-build-620.85.02"
eq "postrm: not on purge or upgrade" "0|||0||" "$(pk postrm purge)|$(pk postrm upgrade)"
rm -r "$P/dkms/nvidia/620.85.02"
eq "postrm: Ubuntu's DKMS module not there: nothing" "0||" "$(pk postrm remove)"
sed -i 's|^echo .*|exit 1|' "$P/bin/dpkg-query"
eq "postrm: no user space: nothing" "0||" "$(pk postrm remove)"
unset -f pk_setup pk st
unset NVIDIA_VERSION BRANCH DEB_VERSION SIZE P O N1 N2 CAN s
