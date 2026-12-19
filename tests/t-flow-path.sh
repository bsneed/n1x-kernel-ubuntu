# SPDX-License-Identifier: GPL-2.0-only
# Tests of the PATH the flow tests run the scripts with (tests/lib-flow.sh's flow_path): a host
# tool that changes the system (tests/run.sh's HOST_TRAP) is a stand-in there or not found,
# never the host's, whatever the host has installed. Without dkms's stand-in, dkms is absent,
# as install.sh sees it on rtx24 before nvidia-dkms-620-open is installed. "the system's tools
# are stand-ins" is what keeps the scripts under test off the host's tools; run.sh's trap only
# catches the test files' own calls.
# Sourced by tests/run.sh, which defines eq, fails, skip, $T and HOST_TRAP.
# shellcheck shell=bash
# shellcheck disable=SC2016 # expanded by the inner bash
. tests/lib-flow.sh
FLOW=$T/flow-path
# fp_resolved: each of HOST_TRAP that resolves on flow_path, as NAME=WHERE, WHERE under $FLOW.
fp_resolved() {
	local c p out=()
	for c in $HOST_TRAP; do
		p=$(PATH=$(flow_path) type -P "$c") && out+=("$c=${p#"$FLOW"/}")
	done
	echo "${out[*]}"
}
fp_words() { tr -s ' \t\n' '\n' <<<"$1" | LC_ALL=C sort -u; } # fp_words LIST: one per line, sorted

eq "flow path: the stand-ins, then the links to FLOW_TOOLS; not the host's PATH" "$FLOW/bin:$FLOW/host" "$(flow_path)"
eq "flow path: no tool that changes the system is in FLOW_TOOLS" "" \
	"$(comm -12 <(fp_words "$HOST_TRAP") <(fp_words "$FLOW_TOOLS") | paste -sd' ')"
flow_machine
eq "flow path: every link in host/ is one of FLOW_TOOLS, to a file outside \$FLOW" "" \
	"$(comm -23 <(cd "$FLOW/host" && LC_ALL=C ls) <(fp_words "$FLOW_TOOLS"))$(for l in "$FLOW"/host/*; do [[ $(readlink "$l") != "$FLOW"* ]] || echo "${l##*/}"; done)"
eq "flow path: before the DKMS package, the system's tools are stand-ins, and there is no dkms" \
	"apt-get=bin/apt-get dpkg=bin/dpkg update-grub=bin/update-grub grub-set-default=bin/grub-set-default grub-reboot=bin/grub-reboot update-initramfs=bin/update-initramfs systemctl=bin/systemctl mokutil=bin/mokutil" \
	"$(fp_resolved)"
eq "flow path: install.sh's nvidia_dkms_status takes dkms for absent: no output, success" "|0" \
	"$(env PATH="$(flow_path)" FLOW="$FLOW" bash -c '. scripts/install.sh; o=$(nvidia_dkms_status -k x); echo "$o|$?"' 2>&1)"
eq "flow path: install.sh's rollback runs no dkms then" "0|" \
	"$(env PATH="$(flow_path)" FLOW="$FLOW" bash -c '. scripts/install.sh; nvidia_dkms_unbuild "$1" >/dev/null 2>&1; echo $?' _ "$FLOW_REL")|$(flow_log)"
env PATH="$(flow_path)" FLOW="$FLOW" bash -c 'apt-get -y install "nvidia-dkms-620-open=$1"' _ "$FLOW_NV" >/dev/null
eq "flow path: the DKMS package brings dkms's stand-in" "dkms=bin/dkms" "$(fp_resolved | tr ' ' '\n' | grep '^dkms=')"
: >"$FLOW/log"
eq "flow path: a tool with no stand-in, not in FLOW_TOOLS, is not found, and logged" \
	"127|not found: nvidia-persistenced" \
	"$(env PATH="$(flow_path)" FLOW="$FLOW" bash -c 'nvidia-persistenced --help 2>/dev/null; echo $?')|$(flow_log)"
eq "flow path: ... from a stand-in's child too" "127|not found: depmod" \
	"$(: >"$FLOW/log"; env PATH="$(flow_path)" FLOW="$FLOW" bash -c 'bash -c "depmod -a" 2>/dev/null; echo $?')|$(flow_log)"
unset -f fp_resolved fp_words
unset FLOW
