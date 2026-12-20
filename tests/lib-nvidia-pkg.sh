# SPDX-License-Identifier: GPL-2.0-only
# Stand-ins for tests/t-nvidia-pkg.sh and tests/t-nvidia-hook.sh: our NVIDIA DKMS package's
# maintainer scripts and kernel hooks (nvidia-dkms/), filled in for a version, run as sh against
# a stand-in dkms (its state: "nvidia/VERSION, KERNEL, ARCH: STATE" and "nvidia/VERSION: added"
# lines, as dkms status prints them) and fake /lib/modules and /var/lib/dkms.
# Sourced by those tests, after tests/run.sh has defined eq, fails, skip and $T.
# shellcheck shell=bash
# shellcheck disable=SC2016 # stand-in bodies in single quotes
. scripts/lib-build.sh
# shellcheck disable=SC2034 # N1, N2 and CAN are for the tests that source this
P=$T/nvpkg O=620.85.02-n1x1 N1=7.0.0-2027.28-n1x1 N2=7.0.0-2027.28-n1x2 CAN=7.0.0-2027-nvidia-bos
PK_SCRIPTS='kernel-postinst kernel-prerm postinst prerm postrm'

# pk_fill DIR VERSION: the scripts in DIR, filled in for our VERSION (620.85.02-n1xN).
pk_fill() {
	local s
	mkdir -p "$1"
	for s in $PK_SCRIPTS; do
		(NVIDIA_VERSION=620.85.02 BRANCH=620 DEB_VERSION=$2 SIZE=12345 && dkms_subst "nvidia-dkms/$s") >"$1/$s"
	done
}
pk_fill "$T/nvs" "$O"

# pk_install DIR: DIR's scripts as $P's (hook: postinst.d's, rmhook: prerm.d's), on fake paths.
pk_install() {
	local s
	for s in $PK_SCRIPTS; do
		sed -e "s|/lib/modules|$P/modules|g" -e "s|/var/lib/dkms|$P/dkms|g" \
			-e "s|/usr/share/kernel/postinst.d/dkms-n1x-nvidia|$P/hook|g" "$1/$s" >"$P/$s"
		chmod +x "$P/$s"
	done
	mv "$P/kernel-postinst" "$P/hook" && mv "$P/kernel-prerm" "$P/rmhook"
}

# pk_setup KERNEL...: kernels with headers in $P/modules (kernel/, the image's, and
# build/include, the headers'), our version added to DKMS, no build.
pk_setup() {
	rm -rf "$P" && mkdir -p "$P/bin" "$P/tools" "$P/dkms/nvidia/$O/source"
	: >"$P/log" && : >"$P/status"
	local k t
	# The scripts run on $P/bin (stand-ins) and $P/tools only: never the host's dkms.
	for t in cat grep mv sed sort tail; do ln -s "$(type -P "$t")" "$P/tools/$t"; done
	for k; do mkdir -p "$P/modules/$k/kernel" "$P/modules/$k/build/include"; done
	# dkms ACTION [-m M] [-v V] [-k K] [-a A] [--all], or dkms status [-m M] [-v V] [-k K].
	# Each action is logged as "ACTION V [K] [A] [--all]". Like dkms 3.2.2: remove and unbuild act
	# on the build of -k K (-a A, or every architecture) or, with --all, on every build; with
	# neither they act on the running kernel (uname -r), which is none of these. remove drops the
	# version once no build is left, and with it its tree in $P/dkms; build refuses a build it has.
# $P/rc-ACTION-V: an exit status for that action on version V.
	cat >"$P/bin/dkms" <<-'EOF'
		#!/bin/bash
		PATH=$PATH:/usr/bin:/bin # the stand-in's own tools
		act=$1; shift; v='' k='' a='' all=''
		while [[ $# -gt 0 ]]; do case $1 in -v) v=$2; shift ;; -k) k=$2; shift ;; -a) a=$2; shift ;; --all) all=1 ;; esac; shift; done
		if [[ $act == status ]]; then
			while IFS= read -r l; do
				[[ -z $v || $l == "nvidia/$v,"* || $l == "nvidia/$v:"* ]] || continue
				[[ -z $k || $l == *", $k, "* ]] || continue
				printf '%s\n' "$l"
			done <"$P/status"
			exit 0
		fi
		echo "$act $v${k:+ $k}${a:+ $a}${all:+ --all}" >>"$P/log"
		rc() { [[ ! -f $P/rc-$1-$v ]] || exit "$(cat "$P/rc-$1-$v")"; }
		# drop: the builds of $v this call acts on taken out of the state.
		drop() {
			if [[ -n $all ]]; then grep -v "^nvidia/$v, " "$P/status" >"$P/s" || true
			elif [[ -n $k ]]; then grep -vF "nvidia/$v, $k, ${a:-}" "$P/status" >"$P/s" || true
			else cp "$P/status" "$P/s"; fi
			mv "$P/s" "$P/status"
		}
		case $act in
		add)
			mkdir -p "$P/dkms/nvidia/$v/source"
			grep -q "^nvidia/$v[,:]" "$P/status" || echo "nvidia/$v: added" >>"$P/status" ;;
		build) # refuses a build it has, as dkms 3.2.2 does (exit 3)
			! grep -qF "nvidia/$v, $k, $a: " "$P/status" || exit 3
			rc build; echo "nvidia/$v, $k, $a: built" >>"$P/status" ;;
		install)
			grep -qF "nvidia/$v, $k, $a: built" "$P/status" || rc build
			rc install; drop; echo "nvidia/$v, $k, $a: installed" >>"$P/status" ;;
		unbuild) rc unbuild; drop ;;
		remove)
			rc remove; drop
			if ! grep -q "^nvidia/$v, " "$P/status"; then
				grep -v "^nvidia/$v: added$" "$P/status" >"$P/s" || true
				mv "$P/s" "$P/status" && rm -rf "${P:?}/dkms/nvidia/$v"
			fi ;;
		esac
	EOF
	printf '#!/bin/bash\ncat "%s/dq" 2>/dev/null\n[[ -f "%s/dq" ]]\n' "$P" "$P" >"$P/bin/dpkg-query"
	chmod +x "$P/bin/dkms" "$P/bin/dpkg-query"
	pk_install "$T/nvs"
}
# pk SCRIPT ARGS...: SCRIPT's exit status, then its calls (|), then the DKMS state (| between
# lines). Its stdout and stderr are in $P/out, its stderr alone in $P/err.
pk() {
	local rc
	env PATH="$P/bin:$P/tools" P="$P" "$P/$1" "${@:2}" >"$P/so" 2>"$P/err"
	rc=$?
	cat "$P/so" "$P/err" >"$P/out"
	echo "$rc|$(paste -sd'|' "$P/log")|$(LC_ALL=C sort "$P/status" | paste -sd'|')"
}
st() { printf 'nvidia/%s, %s, %s: %s\n' "$@" >>"$P/status"; } # st VERSION KERNEL ARCH STATE
added() { printf 'nvidia/%s: added\n' "$@" >>"$P/status"; }   # added VERSION...
warns() { grep -c '^dkms-n1x-nvidia: WARNING: ' "$P/err"; }     # warns: how many warnings
