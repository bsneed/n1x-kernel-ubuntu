#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# n1x-kernel-ubuntu - build the kernel .debs (Ubuntu 26.04, arm64)
#
# Why: Canonical's RTX Spark kernel (linux-nvidia-bos) runs the N1x laptops but lacks fixes
# this repository carries (patches/ubuntu). This builds that kernel with them: Canonical's
# source package $CANONICAL_VERSION (dpkg-source -x) + patches/ubuntu in name order, on
# Canonical's own config of it + config/n1x.config, packaged with the kernel's own
# `make bindeb-pkg` as linux-image/linux-headers-<version>-n1x<N>, which install next to
# Canonical's packages. It is built out of tree (build/obj), so the bindeb-pkg debian/ never
# meets the debian/ of Canonical's packaging in the source tree. It also builds our NVIDIA DKMS
# package, n1x-nvidia-dkms-<branch>-open (scripts/nvidia-dkms.sh: NVIDIA's driver with
# patches/nvidia), and test-builds its modules against the new kernel's headers package.
# Every input is pinned in ./sources and checked against its SHA-256.
# The checkout must be clean (its commit goes into out/SOURCE and sets the build timestamps);
# --allow-dirty builds anyway and marks the commit -dirty.
# Output: out/*.deb (the kernel's two and the NVIDIA one), out/SHA256SUMS and out/SOURCE.
# Work tree: build/ (safe to delete).
# Remove: rm -rf build out
# Run with: bash scripts/build.sh [--jobs N] [--prepare-only] [--skip-nvidia-test] [--allow-dirty]
#           (on Ubuntu 26.04 arm64 with the packages in scripts/build-deps.txt installed,
#            or anywhere with Docker: bash scripts/container-build.sh)
set -euo pipefail
. "$(dirname "$0")/lib.sh"
. "$(dirname "$0")/lib-build.sh"

JOBS=$(nproc)
PREPARE_ONLY=0
ALLOW_DIRTY=0
NVIDIA_TEST=1
while [[ $# -gt 0 ]]; do
	case $1 in
	--jobs) need_arg $# "$1"; JOBS=$2; shift 2 ;;
	--prepare-only) PREPARE_ONLY=1; shift ;;
	--allow-dirty) ALLOW_DIRTY=1; shift ;;
	--skip-nvidia-test) NVIDIA_TEST=0; shift ;;
	*) die "unknown option $1" ;;
	esac
done

[[ $(uname -m) == aarch64 ]] || die "build on arm64 (this is $(uname -m))"
load_sources
RELEASE=$(kernel_release "$CANONICAL_VERSION" "$N1X_REVISION")
BUILD=$REPO/build
DL=$BUILD/dl
OUT=$REPO/out
SRC=$BUILD/linux-nvidia-bos-$CANONICAL_VERSION
OBJ=$BUILD/obj
mkdir -p "$DL" "$OUT"

# Reproducible metadata from the commit: packages built from it are the same packages.
COMMIT=$(source_commit) || die "build from a git checkout of n1x-kernel-ubuntu"
if [[ $COMMIT == *-dirty ]]; then
	[[ $ALLOW_DIRTY -eq 1 ]] || die "the checkout has changes or untracked files (git status); commit them, or build with --allow-dirty"
	warn "building from a checkout with changes: the packages carry ${COMMIT%-dirty}'s version and time but not its content"
fi
SOURCE_DATE_EPOCH=$(git -C "$REPO" log -1 --format=%ct) || die "git log failed in $REPO"
export SOURCE_DATE_EPOCH
export KBUILD_BUILD_TIMESTAMP="@$SOURCE_DATE_EPOCH"
export KBUILD_BUILD_USER=n1x-kernel-ubuntu KBUILD_BUILD_HOST=n1x-kernel-ubuntu
export DEBFULLNAME='Brandon Sneed' DEBEMAIL=brandon@redf.net

# Ubuntu 26.04's default coreutils are uutils (Rust), whose `install -D` fails when parallel
# calls create the same directory ("cannot create directory"), which make -j dtbs_install
# does. Use GNU install (gnu-coreutils' gnuinstall) when it is there.
if install --version 2>/dev/null | grep -q uutils && command -v gnuinstall >/dev/null; then
	mkdir -p "$BUILD/bin"
	ln -sf "$(command -v gnuinstall)" "$BUILD/bin/install"
	export PATH=$BUILD/bin:$PATH
fi

msg "Building $RELEASE with $JOBS jobs"

# --- Sources -------------------------------------------------------------------------------
fetch "$CANONICAL_POOL/$CANONICAL_DSC" "$CANONICAL_DSC_SHA256" "$DL/$CANONICAL_DSC"
fetch "$CANONICAL_POOL/$CANONICAL_ORIG" "$CANONICAL_ORIG_SHA256" "$DL/$CANONICAL_ORIG"
fetch "$CANONICAL_POOL/$CANONICAL_DIFF" "$CANONICAL_DIFF_SHA256" "$DL/$CANONICAL_DIFF"
fetch "$BASE_CONFIG_URL" "$BASE_CONFIG_SHA256" "$DL/${BASE_CONFIG_URL##*/}"
fetch "$NVIDIA_URL" "$NVIDIA_SHA256" "$DL/${NVIDIA_URL##*/}"
dsc_check "$DL/$CANONICAL_DSC" "$CANONICAL_ORIG" "$CANONICAL_ORIG_SHA256" \
	"$CANONICAL_DIFF" "$CANONICAL_DIFF_SHA256" || die "$CANONICAL_DSC and sources disagree (see above)"

# --- Kernel tree ---------------------------------------------------------------------------
msg "Unpacking $CANONICAL_DSC"
rm -rf "$SRC" "$OBJ"
unpack_source "$DL/$CANONICAL_DSC" "$SRC" || die "cannot unpack $CANONICAL_DSC (see above)"
msg "Applying patches/ubuntu"
apply_patch_dir "$SRC" "$REPO/patches/ubuntu" || die "a patches/ubuntu patch failed"

# --- Config --------------------------------------------------------------------------------
msg "Configuring: Canonical's $CANONICAL_VERSION config + config/n1x.config"
base_config "$DL/${BASE_CONFIG_URL##*/}" "$BASE_CONFIG_PATH" "$BASE_CONFIG_FILE_SHA256" "$BUILD/base.config" ||
	die "no base config (see above)"
# /proc/version_signature names this build, not Canonical's (config/n1x.config says why).
release_config "$RELEASE" >"$BUILD/release.config"
mkdir -p "$OBJ"
(cd "$SRC" && ARCH=arm64 scripts/kconfig/merge_config.sh -m -O "$OBJ" "$BUILD/base.config" \
	"$REPO/config/n1x.config" "$BUILD/release.config" >/dev/null)
make -C "$SRC" -s O="$OBJ" ARCH=arm64 KERNELRELEASE="$RELEASE" olddefconfig
bash "$REPO/scripts/config-check.sh" "$REPO/config/n1x.config" "$OBJ/.config"
bash "$REPO/scripts/config-check.sh" "$BUILD/release.config" "$OBJ/.config"

if [[ $PREPARE_ONLY -eq 1 ]]; then
	msg "Prepared $SRC, configured in $OBJ ($RELEASE); stopping (--prepare-only)"
	exit 0
fi

# --- Kernel packages -----------------------------------------------------------------------
# KERNELRELEASE on the command line overrides the tree's own (7.0.14, from its Makefile), as
# Canonical's debian/rules does; the packages are named after it. The .debs land in build/,
# the parent of the object tree.
msg "Building kernel packages"
rm -f "$BUILD"/linux-*.deb "$BUILD"/linux-*.buildinfo "$BUILD"/linux-*.changes
# No linux-image-*-dbg package: it would hold every module's debug info (gigabytes).
DEB_BUILD_PROFILES=pkg.linux-n1x.nokerneldbg \
	make -C "$SRC" O="$OBJ" -j"$JOBS" ARCH=arm64 KERNELRELEASE="$RELEASE" \
	KDEB_PKGVERSION="$RELEASE" KDEB_SOURCENAME=linux-n1x bindeb-pkg
[[ $(cat "$OBJ/include/config/kernel.release") == "$RELEASE" ]] || die "kernel release is not $RELEASE"
deb_has "$BUILD/linux-image-${RELEASE}_${RELEASE}_arm64.deb" "/boot/vmlinuz-$RELEASE" ||
	die "linux-image-$RELEASE has no /boot/vmlinuz-$RELEASE"
# modules_install skips a module's signature, without failing, when Canonical's sign-module
# script can't run; the kernel then taints itself on loading it.
MODULES=$OBJ/debian/linux-image-$RELEASE/lib/modules
[[ -d $MODULES ]] || die "no $MODULES (where bindeb-pkg puts linux-image-$RELEASE's modules)"
UNSIGNED=$(unsigned_modules "$MODULES") || die "cannot check the module signatures of linux-image-$RELEASE (see above)"
[[ -z $UNSIGNED ]] || die "$(wc -l <<<"$UNSIGNED") modules in linux-image-$RELEASE are not signed (see the SIGN lines above)"

# --- NVIDIA package ------------------------------------------------------------------------
# Test-built against the headers package, as DKMS builds it on the laptop.
HDRS=$BUILD/nvidia-headers
rm -rf "$HDRS" && mkdir -p "$HDRS"
NVTEST=()
if [[ $NVIDIA_TEST -eq 1 ]]; then
	dpkg-deb -x "$BUILD/linux-headers-${RELEASE}_${RELEASE}_arm64.deb" "$HDRS"
	NVTEST=(--test-kernel "$HDRS/usr/src/linux-headers-$RELEASE")
fi
bash "$REPO/scripts/nvidia-dkms.sh" --tarball "$DL/${NVIDIA_URL##*/}" --out "$BUILD" --jobs "$JOBS" "${NVTEST[@]}"
rm -rf "$HDRS"

# --- Output --------------------------------------------------------------------------------
rm -f "$OUT"/*.deb "$OUT"/SHA256SUMS "$OUT"/SOURCE
cp "$BUILD"/linux-image-"$RELEASE"_*.deb "$BUILD"/linux-headers-"$RELEASE"_*.deb \
	"$BUILD"/n1x-nvidia-dkms-*_arm64.deb "$OUT"/
printf 'https://github.com/bsneed/n1x-kernel-ubuntu commit %s\n' "$COMMIT" >"$OUT/SOURCE"
(cd "$OUT" && sha256sum ./*.deb >SHA256SUMS)
msg "Done: $OUT"
cat "$OUT/SHA256SUMS"
