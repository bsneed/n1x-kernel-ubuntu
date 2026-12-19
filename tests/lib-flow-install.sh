# SPDX-License-Identifier: GPL-2.0-only
# The fake machine (flow_machine) and the runner of scripts/install.sh (flow_install) for
# tests/t-*-flow.sh, on tests/lib-flow.sh's stand-ins. Sourced by tests/lib-flow.sh.
# shellcheck shell=bash
FLOW_REL=7.0.0-2027.28-n1x1 FLOW_NV=620.85.02-0ubuntu0.26.04.1
# Our NVIDIA package's version (scripts/nvidia-dkms.sh), for FLOW_NV's user space, and its name.
FLOW_OURS=620.85.02-n1x1 FLOW_PKG=n1x-nvidia-dkms-620-open

# flow_machine: $FLOW as rtx24 before install.sh: 26.04 arm64 with an N1x GPU (a ProArt P16),
# Canonical's kernel running with its NVIDIA 620 user space, our packages (the kernel's two and
# the NVIDIA one) built in $FLOW/debs.
flow_machine() {
	flow_stubs "$FLOW"
	mkdir -p "$FLOW/debs" "$FLOW/pci/000f:01:00.0" "$FLOW/boot" "$FLOW/grub.d"
	flow_deb "$FLOW/debs" "linux-image-$FLOW_REL" "$FLOW_REL" "/boot/vmlinuz-$FLOW_REL"
	flow_deb "$FLOW/debs" "linux-headers-$FLOW_REL" "$FLOW_REL"
	flow_deb "$FLOW/debs" "$FLOW_PKG" "$FLOW_OURS"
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
		NVIDIA_DKMS_CONF="$FLOW/dkms/nvidia.conf" NVIDIA_SRC_ROOT="$FLOW/src" N1X_NVIDIA_HOOK="$FLOW/bin/dkms-n1x-nvidia" \
		EARLY_DRACUT="$FLOW/dracut/50-i2c-hid-early.conf" \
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
