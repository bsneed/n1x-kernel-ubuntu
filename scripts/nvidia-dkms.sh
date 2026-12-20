#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# n1x-kernel-ubuntu - build the n1x-nvidia-dkms-<branch>-open .deb
#
# Why: patches/nvidia/0009 (USB-C outputs reported as DisplayPort) is not in Ubuntu's
# nvidia-dkms-<branch>-open. This packages NVIDIA's open kernel modules (NVIDIA's full source
# tarball, NVIDIA_* in ./sources) with patches/nvidia/*.patch as DKMS module "nvidia", version
# <NVIDIA_VERSION>-n1x<NVIDIA_N1X_REVISION>, which builds for n1x kernels only and only while
# Ubuntu's NVIDIA user space is at NVIDIA_VERSION (nvidia-dkms/dkms.conf). patches/nvidia/later
# is not applied. scripts/build.sh runs this. With --test-kernel it also builds the modules once
# against a kernel's headers, so a patch or kernel API break fails the build here.
# Output: DIR/n1x-nvidia-dkms-<branch>-open_<version>_arm64.deb. With SOURCE_DATE_EPOCH set
# (build.sh sets it from the commit), the same checkout makes the same file.
# Remove: rm DIR/n1x-nvidia-dkms-*.deb
# Run with: bash scripts/nvidia-dkms.sh --tarball FILE --out DIR [--jobs N] [--test-kernel HEADERS]
set -euo pipefail
. "$(dirname "$0")/lib.sh"
. "$(dirname "$0")/lib-build.sh"
. "$(dirname "$0")/lib-nvidia.sh"

TARBALL='' OUTDIR='' JOBS=$(nproc) TEST_KERNEL=''
while [[ $# -gt 0 ]]; do
	case $1 in
	--tarball) need_arg $# "$1"; TARBALL=$2; shift 2 ;;
	--out) need_arg $# "$1"; OUTDIR=$2; shift 2 ;;
	--jobs) need_arg $# "$1"; JOBS=$2; shift 2 ;;
	--test-kernel) need_arg $# "$1"; TEST_KERNEL=$2; shift 2 ;;
	*) die "unknown option $1" ;;
	esac
done
[[ -f $TARBALL && -d $OUTDIR ]] || die "usage: $0 --tarball FILE --out DIR [--test-kernel HEADERS]"
load_sources
[[ ${NVIDIA_VERSION%%.*} == "$NVIDIA_BRANCH" ]] || die "NVIDIA_VERSION $NVIDIA_VERSION is not of NVIDIA_BRANCH $NVIDIA_BRANCH"
[[ $NVIDIA_N1X_REVISION =~ ^[1-9][0-9]*$ ]] || die "unsupported NVIDIA_N1X_REVISION '$NVIDIA_N1X_REVISION' (want a positive integer)"
verify_sha256 "$TARBALL" "$NVIDIA_SHA256"
COMMIT=$(source_commit) || die "build from a git checkout of n1x-kernel-ubuntu (the package records its commit)"

BRANCH=$NVIDIA_BRANCH
PKG=$(n1x_nvidia_pkg "$BRANCH")
DEB_VERSION=$NVIDIA_VERSION-n1x$NVIDIA_N1X_REVISION
WORK=$OUTDIR/nvidia-dkms
TREE=$WORK/root/usr/src/nvidia-$DEB_VERSION
DOC=$WORK/root/usr/share/doc/$PKG

msg "Preparing $PKG $DEB_VERSION"
rm -rf "$WORK"
mkdir -p "$WORK/root/usr/src" "$WORK/root/DEBIAN" "$DOC/patches" "$WORK/root/usr/share/kernel/postinst.d" \
	"$WORK/root/usr/share/kernel/prerm.d"
tar -C "$WORK/root/usr/src" -xf "$TARBALL"
mv "$WORK/root/usr/src/NVIDIA-kernel-module-source-$NVIDIA_VERSION" "$TREE"
apply_patch_dir "$TREE" "$REPO/patches/nvidia" || die "a patches/nvidia patch failed (see above)"

# The modules embed who built them, where and when ("nvidia id: ... (user@host) date"); this
# makes it n1x-kernel-ubuntu and the commit's time (SOURCE_DATE_EPOCH, from build.sh), or else
# the tarball's, wherever DKMS builds them.
for v in DATE NV_BUILD_USER NV_BUILD_HOST; do
	grep -q "^$v " "$TREE/utils.mk" || die "$TREE/utils.mk has no $v line to pin"
done
WHEN=$(LC_ALL=C date -u -d "@${SOURCE_DATE_EPOCH:-$(stat -c %Y "$TREE/version.mk")}")
sed -i -e "s|^DATE .*|DATE = echo '$WHEN'|" -e 's|^NV_BUILD_USER .*|NV_BUILD_USER = n1x-kernel-ubuntu|' \
	-e 's|^NV_BUILD_HOST .*|NV_BUILD_HOST = n1x-kernel-ubuntu|' "$TREE/utils.mk"

dkms_subst "$REPO/nvidia-dkms/dkms.conf" >"$TREE/dkms.conf"
mkdir -p "$TREE/patches"
cp "$REPO"/nvidia-dkms/patches/*.patch "$TREE/patches/"
# The kernel hooks: ours built for each new n1x kernel, and every arm64 build taken off a removed one.
for s in postinst prerm; do
	dkms_subst "$REPO/nvidia-dkms/kernel-$s" >"$WORK/root/usr/share/kernel/$s.d/dkms-n1x-nvidia"
	chmod 755 "$WORK/root/usr/share/kernel/$s.d/dkms-n1x-nvidia"
done
cp "$REPO"/patches/nvidia/*.patch "$DOC/patches/" # what the source has applied
cp "$TREE/COPYING" "$DOC/copyright"
printf 'https://github.com/bsneed/n1x-kernel-ubuntu commit %s\n' "$COMMIT" >"$DOC/SOURCE"

if [[ -n $TEST_KERNEL ]]; then
	msg "Test-building the NVIDIA modules against $TEST_KERNEL"
	rm -rf "$WORK/test"
	cp -a "$TREE" "$WORK/test"
	# The patches DKMS applies for this kernel (dkms.conf's PATCH[] and PATCH_MATCH[]), as DKMS does.
	TEST_RELEASE=$(cat "$TEST_KERNEL/include/config/kernel.release" 2>/dev/null) || TEST_RELEASE=
	[[ -n $TEST_RELEASE ]] || die "$TEST_KERNEL has no include/config/kernel.release (not a kernel's headers?)"
	TEST_PATCHES=$(dkms_patches "$TREE/dkms.conf" "$TEST_RELEASE") || die "cannot read dkms.conf's patches"
	for p in $TEST_PATCHES; do
		[[ -f $WORK/test/patches/$p ]] || die "dkms.conf's PATCH[] names $p, which nvidia-dkms/patches does not have"
		apply_patch "$WORK/test" "$WORK/test/patches/$p" || die "nvidia-dkms/patches/$p does not apply"
		echo "applied $p (dkms.conf, for $TEST_RELEASE)"
	done
	make -C "$WORK/test" -j"$JOBS" modules SYSSRC="$TEST_KERNEL" SYSOUT="$TEST_KERNEL" \
		IGNORE_CC_MISMATCH=1 IGNORE_XEN_PRESENCE=1 NV_EXCLUDE_BUILD_MODULES='' >"$WORK/test.log" 2>&1 ||
		{ tail -50 "$WORK/test.log"; die "NVIDIA modules do not build against $TEST_KERNEL"; }
	for m in nvidia nvidia-uvm nvidia-modeset nvidia-drm nvidia-peermem; do
		[[ -f $WORK/test/kernel-open/$m.ko ]] || die "test build made no $m.ko"
	done
	# modinfo is in /usr/sbin, which a user's PATH may lack.
	PATH=$PATH:/usr/sbin:/sbin modinfo -F vermagic "$WORK/test/kernel-open/nvidia.ko"
	rm -rf "$WORK/test" "$WORK/test.log"
fi

chmod -R u+rwX,go+rX,go-w "$WORK/root" # the same modes whatever the umask
SIZE=$(du -sk "$WORK/root" | cut -f1)
dkms_subst "$REPO/nvidia-dkms/control" >"$WORK/root/DEBIAN/control"
# The files' checksums, so dpkg --verify and install.sh's same-version check can use them.
(cd "$WORK/root" && find . -path ./DEBIAN -prune -o -type f -printf '%P\0' | LC_ALL=C sort -z |
	xargs -0r md5sum) >"$WORK/root/DEBIAN/md5sums"
for s in postinst prerm postrm; do
	dkms_subst "$REPO/nvidia-dkms/$s" >"$WORK/root/DEBIAN/$s"
	chmod 755 "$WORK/root/DEBIAN/$s"
done
rm -f "$OUTDIR/${PKG}_"*.deb
dpkg-deb --root-owner-group -Zxz --build "$WORK/root" "$OUTDIR/${PKG}_${DEB_VERSION}_arm64.deb" >/dev/null
msg "Built $OUTDIR/${PKG}_${DEB_VERSION}_arm64.deb"
rm -rf "$WORK"
