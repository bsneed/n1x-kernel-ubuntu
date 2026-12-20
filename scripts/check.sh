#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# n1x-kernel-ubuntu - health check of the n1x kernel and its NVIDIA driver. Read-only, runs as
# your user (with sudo it can also read GRUB's grub.cfg).
#
# Why: one place to see that the running kernel is ours and GRUB's default, no 7.3 n1x kernel
# is left to take that place, the NVIDIA modules are DKMS's for this kernel and match the user
# space, they are our n1x-nvidia-dkms-620-open's with patches/nvidia/0009 (or why not), DKMS
# leaves Canonical's kernels to their prebuilt modules, what scripts/install.sh set
# up (/etc/dkms/nvidia.conf, nvidia-persistenced override) is in place, and on the ProArt P16
# that i2c-hid has patches/ubuntu/0002 (its probe retry) and that the kernel command line keeps
# the ignore_wake workaround Canonical's kernel and deep sleep need (patches/ubuntu/0004 covers
# only this kernel's suspend-to-idle).
# Prints one line per item: OK, WARN or FAIL (as proart-p16-linux's tools/check.sh does).
# Remove: nothing to remove; it only reads.
# Run with: bash scripts/check.sh
set -uo pipefail
. "$(dirname "$0")/lib.sh"
. "$(dirname "$0")/grub.sh"
. "$(dirname "$0")/lib-nvidia.sh"
. "$(dirname "$0")/lib-install.sh"
. "$(dirname "$0")/lib-i2c-hid.sh"
. "$(dirname "$0")/lib-ec-wake.sh"
# What it reads, overridable (tests/t-check-flow.sh runs it on fake ones).
GRUB_FILE=${GRUB_FILE:-/etc/default/grub} GRUB_DROPINS=${GRUB_DROPINS:-/etc/default/grub.d}
GRUB_CFG=${GRUB_CFG:-/boot/grub/grub.cfg}
SYS_MODULE=${SYS_MODULE:-/sys/module} DRM_ROOT=${DRM_ROOT:-/sys/class/drm} PROC_STAT=${PROC_STAT:-/proc/stat}
load_sources
RELEASE=$(kernel_release "$CANONICAL_VERSION" "$N1X_REVISION")

ok=0 warn=0 fail=0
OK() { printf '  \e[32mOK  \e[0m %s\n' "$*"; ok=$((ok + 1)); }
WARN() { printf '  \e[33mWARN\e[0m %s\n' "$*"; warn=$((warn + 1)); }
FAIL() { printf '  \e[31mFAIL\e[0m %s\n' "$*"; fail=$((fail + 1)); }
check() { if eval "$2" >/dev/null 2>&1; then OK "$1"; else ${3:-FAIL} "$1"; fi; }

echo "== Kernel"
k=$(uname -r)
if [[ $k == "$RELEASE" ]]; then OK "running $k"; else FAIL "running $k, not $RELEASE"; fi
for old in $(legacy_kernels); do
	WARN "$old (a 7.3 n1x kernel) is still installed and sorts above $RELEASE in GRUB (sudo apt purge linux-image-$old linux-headers-$old)"
done
def=$(grub_setting GRUB_DEFAULT "$GRUB_FILE" "$GRUB_DROPINS")
note=$(grub_default_note "$def" "$RELEASE")
[[ -z $note ]] || WARN "$note"
if [[ -r $GRUB_CFG ]]; then
	first=$(grub_first_kernel "$GRUB_CFG" 2>/dev/null)
	if [[ $first == "$RELEASE" ]]; then OK "GRUB's first entry (its default with GRUB_DEFAULT=0) boots $RELEASE"
	else WARN "GRUB's first entry boots ${first:-(none found)}, not $RELEASE"; fi
else
	WARN "cannot read $GRUB_CFG, so GRUB's first entry is unchecked (sudo bash scripts/check.sh)"
fi

echo "== NVIDIA"
if want=$(dpkg_installed | nvidia_userspace_version "$NVIDIA_BRANCH" 2>&1); then
	OK "NVIDIA $NVIDIA_BRANCH user space $want"
else
	FAIL "$want"
	want=''
fi
nvver=$(cat "$SYS_MODULE/nvidia/version" 2>/dev/null)
if [[ -n $want && $nvver == "${want%%-*}" ]]; then OK "nvidia module $nvver loaded"
else FAIL "nvidia module '${nvver:-not loaded}', want ${want%%-*}"; fi
ko=$(modinfo -n nvidia 2>/dev/null)
if [[ $ko == */updates/dkms/* ]] && nvidia_dkms_status 2>/dev/null | nvidia_dkms_builds "$k" | awk '$3 == "installed" { f = 1 } END { exit !f }'; then
	OK "nvidia module from DKMS ($ko)"
else
	FAIL "nvidia module is not DKMS's for $k (${ko:-none}; sudo bash scripts/install.sh)"
fi
# The running module is the one loaded at boot: from /lib/modules (26.04's dracut initramfs leaves
# the NVIDIA modules out), or from an initramfs that holds them (initramfs-tools runs
# nvidia-kernel-common's framebuffer-nvidia hook). A module rebuilt after this boot, or one an
# initramfs holds an older copy of, is not the installed one.
loaded=$(cat "$SYS_MODULE/nvidia/srcversion" 2>/dev/null)
if [[ -f $ko && -n $loaded ]]; then
	if [[ $loaded == "$(modinfo -F srcversion nvidia 2>/dev/null)" ]]; then
		OK "running nvidia module is the installed one (srcversion $loaded)"
	elif [[ $(stat -c %Y "$ko") -gt $(awk '/^btime/{print $2}' "$PROC_STAT") ]]; then
		WARN "nvidia module rebuilt after this boot: reboot to load it"
	else
		FAIL "running nvidia module is not the installed one: an initramfs may hold another (sudo update-initramfs -u -k $k, reboot)"
	fi
fi
check "nvidia-smi ($(nvidia-smi --query-gpu=name,driver_version,pstate --format=csv,noheader 2>/dev/null))" 'nvidia-smi -L'
if nvidia_dkms_conf_is_ours "$NVIDIA_DKMS_CONF" && cmp -s <(nvidia_dkms_conf_text "$NVIDIA_BRANCH") "$NVIDIA_DKMS_CONF"; then
	OK "DKMS builds the NVIDIA driver for n1x kernels only ($NVIDIA_DKMS_CONF)"
elif nvidia_dkms_conf_is_ours "$NVIDIA_DKMS_CONF"; then
	WARN "$NVIDIA_DKMS_CONF is from an older install.sh: a reinstall of Ubuntu's NVIDIA DKMS package may build over $(n1x_nvidia_pkg "$NVIDIA_BRANCH") (sudo bash scripts/install.sh)"
else
	FAIL "no $NVIDIA_DKMS_CONF from install.sh: DKMS may build the NVIDIA driver for Canonical's kernels too (sudo bash scripts/install.sh)"
fi
foreign=$(nvidia_dkms_status 2>/dev/null | nvidia_dkms_foreign | sort -u | paste -sd' ')
if [[ -z $foreign ]]; then OK "Canonical's kernels keep their prebuilt NVIDIA modules (no DKMS build for them)"
else WARN "DKMS has the NVIDIA driver for $foreign too (sudo dkms unbuild nvidia/<version> -k <kernel> -a <arch>, as dkms status shows them)"; fi
# Our NVIDIA package: patches/nvidia/0009 in the driver of the running kernel, or why not.
ours=$(dpkg_installed | sed -n "s/^$(n1x_nvidia_pkg "$NVIDIA_BRANCH")=//p")
active=$(nvidia_dkms_status 2>/dev/null | nvidia_dkms_builds "$k" | awk '$3 == "installed" { print $1 }' | sort -u)
s=$(nvidia_patch_status "$NVIDIA_BRANCH" "$(nvidia_dkms_version "$want")" "$ours" "$active" "$k" \
	"$(cat "$SYS_MODULE/nvidia_drm/srcversion" 2>/dev/null)" "$(modinfo -F srcversion nvidia_drm 2>/dev/null)" "$NVIDIA_VERSION")
[[ -z $s ]] || "${s%% *}" "${s#* }"

if [[ -r $PERSISTENCED_UNIT ]]; then
	s=$(persistenced_status "$PERSISTENCED_UNIT" "$PERSISTENCED_OVERRIDE")
	"${s%% *}" "${s#* }"
fi

if is_proart_p16; then
	echo "== Keyboard and touchpad (ProArt P16, docs/i2c-hid-probe-retry.md)"
	s=$(i2c_hid_retry_status "$(modinfo -n i2c_hid 2>/dev/null)" "$(cat "$SYS_MODULE/i2c_hid/srcversion" 2>/dev/null)" \
		"$(modinfo -F srcversion i2c_hid 2>/dev/null)" "$k")
	"${s%% *}" "${s#* }"
	echo "== Suspend (ProArt P16, docs/ec-s2idle-wake.md)"
	s=$(ec_ignore_wake_status)
	"${s%% *}" "${s#* }"
fi

# Further sections (one "== Name" heading and its lines each) go here, before Displays.

echo "== Displays"
for c in "$DRM_ROOT"/card*-*; do
	[[ -r $c/status ]] || continue
	s=$(cat "$c/status")
	[[ $s == connected ]] || continue
	modes=$(wc -l <"$c/modes" 2>/dev/null)
	OK "${c##*/card[0-9]-} connected, $modes modes, first $(head -1 "$c/modes" 2>/dev/null)"
done

echo
echo "Result: $ok OK, $warn WARN, $fail FAIL"
[[ $fail -eq 0 ]]
