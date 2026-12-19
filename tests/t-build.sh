# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib-build.sh: Canonical's source package (the .dsc check, dpkg-source -x, patches on
# the unpacked tree), the base config, build.sh's config line and output, the checkout's
# commit, and the parked DKMS package templates.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
# shellcheck disable=SC2016 # literal build.sh text and inner bash scripts in single quotes
. scripts/lib-build.sh

# --- the .dsc lists exactly the pinned files ---------------------------------------------------
# Shaped like Canonical's (inline-signed, format 1.0, Checksums-Sha1/-Sha256 and Files).
O=c6343795c8c7e4feff55f5b309365c8e0eaf49cd6abcb412e32315313f149536
D=279c9b8b6e16ea1f95f2c1c5c8ba4617d210eb080d0e9b79db47b1006a0ff8c1
mkdsc() { # mkdsc SHA256-LINES...: a .dsc whose Checksums-Sha256 has those lines
	printf -- '-----BEGIN PGP SIGNED MESSAGE-----\nHash: SHA512\n\nFormat: 1.0\nSource: linux-nvidia-bos\nVersion: 7.0.0-2027.28\n'
	printf 'Checksums-Sha1:\n 84ccdabedcb5eb28af56989b6070cfa864a325a9 254937830 linux-nvidia-bos_7.0.0.orig.tar.gz\n'
	[[ $# -eq 0 ]] || printf 'Checksums-Sha256:\n'
	[[ $# -eq 0 ]] || printf ' %s\n' "$@"
	printf 'Files:\n 415e5d4ee110d9415c2901751e6f9c9d 254937830 linux-nvidia-bos_7.0.0.orig.tar.gz\n'
	printf '\n-----BEGIN PGP SIGNATURE-----\n\niQJPBAEBCgA5FiEErn0x\n-----END PGP SIGNATURE-----\n'
}
OL="$O 254937830 linux-nvidia-bos_7.0.0.orig.tar.gz" DL="$D 7306873 linux-nvidia-bos_7.0.0-2027.28.diff.gz"
PIN=(linux-nvidia-bos_7.0.0.orig.tar.gz "$O" linux-nvidia-bos_7.0.0-2027.28.diff.gz "$D")
mkdsc "$OL" "$DL" >"$T/good.dsc"
eq "dsc: lists the pinned files" ok "$(dsc_check "$T/good.dsc" "${PIN[@]}" && echo ok)"
mkdsc "$DL" "$OL" >"$T/order.dsc"
eq "dsc: in any order" ok "$(dsc_check "$T/order.dsc" "${PIN[@]}" && echo ok)"
fails "dsc: another sum for the orig" dsc_check "$T/good.dsc" linux-nvidia-bos_7.0.0.orig.tar.gz 0000 linux-nvidia-bos_7.0.0-2027.28.diff.gz "$D"
fails "dsc: another sum in the .dsc" dsc_check "$T/good.dsc" linux-nvidia-bos_7.0.0.orig.tar.gz "$D" linux-nvidia-bos_7.0.0-2027.28.diff.gz "$D"
fails "dsc: another file name" dsc_check "$T/good.dsc" linux-nvidia-bos_7.0.0.orig.tar.xz "$O" linux-nvidia-bos_7.0.0-2027.28.diff.gz "$D"
mkdsc "$OL" "$DL" "$D 1 linux-nvidia-bos_7.0.0-2027.28.debian.tar.xz" >"$T/extra.dsc"
fails "dsc: a file sources doesn't pin" dsc_check "$T/extra.dsc" "${PIN[@]}"
mkdsc "$OL" >"$T/short.dsc"
fails "dsc: a pinned file it doesn't list" dsc_check "$T/short.dsc" "${PIN[@]}"
mkdsc >"$T/none.dsc"
fails "dsc: no Checksums-Sha256" dsc_check "$T/none.dsc" "${PIN[@]}"
fails "dsc: missing" dsc_check "$T/missing.dsc" "${PIN[@]}"
eq "dsc: says what it lists and what sources pins" \
	"$T/extra.dsc does not list the files sources pins.|  it lists: $D linux-nvidia-bos_7.0.0-2027.28.debian.tar.xz $D linux-nvidia-bos_7.0.0-2027.28.diff.gz $O linux-nvidia-bos_7.0.0.orig.tar.gz|  sources:  $D linux-nvidia-bos_7.0.0-2027.28.diff.gz $O linux-nvidia-bos_7.0.0.orig.tar.gz" \
	"$(dsc_check "$T/extra.dsc" "${PIN[@]}" 2>&1 | paste -sd'|')"
# The pinned .dsc itself, when build/dl has it (a build was run here).
if [[ -f build/dl/linux-nvidia-bos_7.0.0-2027.28.dsc ]]; then
	eq "dsc: Canonical's .dsc lists what sources pins" ok \
		"$(load_sources && dsc_check build/dl/"$CANONICAL_DSC" "$CANONICAL_ORIG" "$CANONICAL_ORIG_SHA256" "$CANONICAL_DIFF" "$CANONICAL_DIFF_SHA256" && echo ok)"
else
	skip "dsc: Canonical's .dsc" "no build/dl/linux-nvidia-bos_7.0.0-2027.28.dsc (scripts/build.sh downloads it)"
fi
unset -f mkdsc
unset O D OL DL PIN

# --- dpkg-source -x of a format 1.0 package, and patches/ubuntu on it ----------------------------
if command -v dpkg-source >/dev/null; then
	# A tiny kernel-shaped package: the orig tree, then a diff that changes a driver and adds debian/.
	S=$T/srcpkg
	mkdir -p "$S/linux-x-1.0/drivers"
	printf 'VERSION = 7\n' >"$S/linux-x-1.0/Makefile"
	printf 'one\ntwo\nthree\n' >"$S/linux-x-1.0/drivers/f.c"
	tar -C "$S" -czf "$S/linux-x_1.0.orig.tar.gz" linux-x-1.0
	mkdir -p "$S/linux-x-1.0/debian/source" "$S/linux-x-1.0/debian/scripts" "$S/linux-x-1.0/debian.x"
	printf 'one\ntwo\nthree\nfour\n' >"$S/linux-x-1.0/drivers/f.c"
	printf '1.0\n' >"$S/linux-x-1.0/debian/source/format"
	# Canonical's reconstruct script, shaped like debian.nvidia-bos/reconstruct; the diff drops
	# sign-module's mode and can't carry the symlink.
	printf 'DEBIAN=debian.x\n' >"$S/linux-x-1.0/debian/debian.env"
	printf '#!/bin/bash -eu\nexit 0\n' >"$S/linux-x-1.0/debian/scripts/sign-module"
	chmod 755 "$S/linux-x-1.0/debian/scripts/sign-module"
	printf '%s\n' '# Recreate any symlinks created since the orig.' \
		"[ ! -L 'drivers/g.c' ] && ln -sf 'f.c' 'drivers/g.c'" '# Remove any files deleted from the orig.' \
		"chmod +x 'debian/scripts/sign-module'" 'exit 0' >"$S/linux-x-1.0/debian.x/reconstruct"
	printf 'Source: linux-x\nMaintainer: t <t@t>\n\nPackage: linux-x\nArchitecture: all\nDescription: t\n' >"$S/linux-x-1.0/debian/control"
	printf 'linux-x (1.0-1) resolute; urgency=medium\n\n  * t\n\n -- t <t@t>  Thu, 17 Dec 2026 00:00:00 +0000\n' >"$S/linux-x-1.0/debian/changelog"
	(cd "$S" && dpkg-source -b linux-x-1.0 >/dev/null 2>&1)
	rm -rf "$S/linux-x-1.0"
	eq "unpack: the fixture is a format 1.0 package" "linux-x_1.0-1.diff.gz linux-x_1.0-1.dsc linux-x_1.0.orig.tar.gz" \
		"$(cd "$S" && printf '%s\n' * | paste -sd' ')"
	eq "unpack: dpkg-source -x" ok "$(unpack_source "$S/linux-x_1.0-1.dsc" "$T/tree" 2>/dev/null && echo ok)"
	eq "unpack: the diff is applied" "one two three four" "$(paste -sd' ' "$T/tree/drivers/f.c")"
	eq "unpack: Canonical's debian/ comes with it" "1.0" "$(cat "$T/tree/debian/source/format")"
	eq "unpack: the orig tarball is neither moved nor copied" "linux-x_1.0-1.diff.gz linux-x_1.0-1.dsc linux-x_1.0.orig.tar.gz|no" \
		"$(cd "$S" && printf '%s\n' * | paste -sd' ')|$([[ -e linux-x_1.0.orig.tar.gz ]] && echo yes || echo no)"
	fails "unpack: into a directory that exists" unpack_source "$S/linux-x_1.0-1.dsc" "$T/tree"
	eq "unpack: says it exists" "$T/tree exists" "$(unpack_source "$S/linux-x_1.0-1.dsc" "$T/tree" 2>&1)"
	# A diff that is not the one the .dsc lists: dpkg-source checks it too.
	cp -R "$S" "$T/srcbad"
	printf 'garbage' | gzip >"$T/srcbad/linux-x_1.0-1.diff.gz"
	fails "unpack: a diff with another checksum than the .dsc's" unpack_source "$T/srcbad/linux-x_1.0-1.dsc" "$T/tree-bad"
	eq "unpack: names the .dsc" 1 "$(unpack_source "$T/srcbad/linux-x_1.0-1.dsc" "$T/tree-bad2" 2>&1 | grep -c "^dpkg-source -x $T/srcbad/linux-x_1.0-1.dsc failed$")"
	rm "$T/srcbad/linux-x_1.0.orig.tar.gz"
	fails "unpack: without the orig tarball" unpack_source "$T/srcbad/linux-x_1.0-1.dsc" "$T/tree-bad3"
	fails "unpack: a missing .dsc" unpack_source "$T/none.dsc" "$T/tree-bad4"
	# The reconstruct script ran: the mode and the symlink a format 1.0 diff loses are back.
	eq "unpack: dpkg-source alone loses sign-module's mode" no \
		"$(dpkg-source --no-copy -x "$S/linux-x_1.0-1.dsc" "$T/tree-raw" >/dev/null 2>&1; [[ -x $T/tree-raw/debian/scripts/sign-module ]] && echo yes || echo no)"
	eq "unpack: reconstruct makes sign-module executable" yes "$([[ -x $T/tree/debian/scripts/sign-module ]] && echo yes || echo no)"
	eq "unpack: reconstruct recreates the symlink" f.c "$(readlink "$T/tree/drivers/g.c")"
	eq "reconstruct: a second run changes nothing" "ok|f.c" "$(reconstruct "$T/tree" && echo ok)|$(readlink "$T/tree/drivers/g.c")"
	rm "$T/tree-raw/debian.x/reconstruct"
	fails "reconstruct: no script" reconstruct "$T/tree-raw"
	eq "reconstruct: says which" "$T/tree-raw/debian/debian.env names no reconstruct script (debian.x)" "$(reconstruct "$T/tree-raw" 2>&1)"
	rm "$T/tree-raw/debian/debian.env"
	eq "reconstruct: no debian.env" "$T/tree-raw/debian/debian.env names no reconstruct script (no DEBIAN=)" "$(reconstruct "$T/tree-raw" 2>&1)"
	printf 'DEBIAN=debian.x\n' >"$T/tree-raw/debian/debian.env"
	printf 'exit 3\n' >"$T/tree-raw/debian.x/reconstruct"
	eq "reconstruct: a failing script fails, named" "$T/tree-raw/debian.x/reconstruct failed|1" \
		"$(reconstruct "$T/tree-raw" 2>&1)|$(reconstruct "$T/tree-raw" >/dev/null 2>&1; echo $?)"
	rm -rf "$T/tree-raw"
	# unpack_source stops when the source package has no reconstruct script.
	mkdir -p "$T/norecon" && tar -C "$T/norecon" -xzf "$S/linux-x_1.0.orig.tar.gz"
	cp -R "$T/tree/debian" "$T/norecon/linux-x-1.0/" && cp "$S/linux-x_1.0.orig.tar.gz" "$T/norecon/"
	(cd "$T/norecon" && dpkg-source -b linux-x-1.0 >/dev/null 2>&1)
	fails "unpack: a source package without a reconstruct script" unpack_source "$T/norecon/linux-x_1.0-1.dsc" "$T/norecon/tree"
	rm -rf "$T/norecon"

	# patches/ubuntu goes on that tree in name order, as build.sh applies it.
	mkdir -p "$T/series"
	printf -- '--- a/drivers/f.c\n+++ b/drivers/f.c\n@@ -1,4 +1,4 @@\n one\n-two\n+TWO\n three\n four\n' >"$T/series/0010-first.patch"
	printf -- '--- a/drivers/f.c\n+++ b/drivers/f.c\n@@ -1,4 +1,4 @@\n one\n-TWO\n+2\n three\n four\n' >"$T/series/0002-needs-0010.patch.off"
	mv "$T/series/0002-needs-0010.patch.off" "$T/series/0011-needs-0010.patch"
	eq "series: applied in name order on the unpacked tree" "applied 0010-first.patch|applied 0011-needs-0010.patch|one 2 three four" \
		"$(apply_patch_dir "$T/tree" "$T/series" | paste -sd'|')|$(paste -sd' ' "$T/tree/drivers/f.c")"
	rm -rf "$T/tree" && unpack_source "$S/linux-x_1.0-1.dsc" "$T/tree" 2>/dev/null
	mv "$T/series/0011-needs-0010.patch" "$T/series/0009-needs-0010.patch"
	eq "series: a patch that needs a later one fails, named, after nothing was applied" \
		"0009-needs-0010.patch does not apply (already applied upstream, or no longer fits)|one two three four" \
		"$(apply_patch_dir "$T/tree" "$T/series" 2>&1 >/dev/null)|$(paste -sd' ' "$T/tree/drivers/f.c")"
	rm -rf "$T/tree" && unpack_source "$S/linux-x_1.0-1.dsc" "$T/tree" 2>/dev/null
	printf -- '--- a/drivers/f.c\n+++ b/drivers/f.c\n@@ -1,3 +1,3 @@\n one\n-two\n+TWO\n three\n' >"$T/series/0009-needs-0010.patch"
	printf -- '--- a/drivers/f.c\n+++ b/drivers/f.c\n@@ -2,3 +2,3 @@\n two\n-three\n+3\n four\n' >"$T/series/0012-after.patch"
	eq "series: stops at the first failure (0010 no longer fits after 0009), the later ones untried" \
		"applied 0009-needs-0010.patch|0010-first.patch does not apply (already applied upstream, or no longer fits)" \
		"$(apply_patch_dir "$T/tree" "$T/series" 2>&1 | grep -e '^applied ' -e ' does not apply ' | paste -sd'|')"
	unset S
else
	skip "unpack_source and patches on it" "no dpkg-source"
fi

# --- the base config, from the headers package -------------------------------------------------
if command -v dpkg-deb >/dev/null; then
	mkdir -p "$T/hdr/DEBIAN" "$T/hdr/usr/src/linux-headers-7.0.0-2027-nvidia-bos"
	printf 'Package: linux-headers-x\nVersion: 1\nArchitecture: all\nMaintainer: t <t@t>\nDescription: t\n' >"$T/hdr/DEBIAN/control"
	printf 'CONFIG_A=y\n' >"$T/hdr/usr/src/linux-headers-7.0.0-2027-nvidia-bos/.config"
	dpkg-deb --root-owner-group --build "$T/hdr" "$T/hdr.deb" >/dev/null
	CP=usr/src/linux-headers-7.0.0-2027-nvidia-bos/.config
	CS=$(printf 'CONFIG_A=y\n' | sha256_of -)
	eq "base config: copied out and verified" "ok|CONFIG_A=y" "$(base_config "$T/hdr.deb" "$CP" "$CS" "$T/base.config" && echo ok)|$(cat "$T/base.config")"
	fails "base config: another sum" base_config "$T/hdr.deb" "$CP" 0000 "$T/base2.config"
	eq "base config: says which file and both sums" 1 \
		"$(base_config "$T/hdr.deb" "$CP" 0000 "$T/base2.config" 2>&1 | grep -c "^checksum mismatch for $CP in $T/hdr.deb: expected 0000, got $CS$")"
	fails "base config: not in the package" base_config "$T/hdr.deb" usr/src/other/.config "$CS" "$T/base3.config"
	eq "base config: says it is not there" "$T/hdr.deb has no usr/src/other/.config" \
		"$(base_config "$T/hdr.deb" usr/src/other/.config "$CS" "$T/base3.config" 2>&1)"
	fails "base config: no package" base_config "$T/none.deb" "$CP" "$CS" "$T/base4.config"
	unset CP CS
else
	skip "base_config" "no dpkg-deb"
fi

# --- build.sh's checks of the image package ------------------------------------------------------
if command -v dpkg-deb >/dev/null; then
	# vmlinuz first, then enough files that a reader which stops early breaks dpkg-deb's pipe.
	mkdir -p "$T/img/DEBIAN" "$T/img/boot" "$T/img/z"
	printf 'Package: linux-image-x\nVersion: 1\nArchitecture: all\nMaintainer: t <t@t>\nDescription: t\n' >"$T/img/DEBIAN/control"
	printf 'k' >"$T/img/boot/vmlinuz-7.0.0-2027.28-n1x1"
	(cd "$T/img/z" && seq -f 'file-with-a-long-name-to-fill-the-pipe-%05g' 1 6000 | xargs touch)
	dpkg-deb --root-owner-group -Znone --build "$T/img" "$T/img.deb" >/dev/null
	eq "deb_has: the file, early in a long listing" ok "$(deb_has "$T/img.deb" /boot/vmlinuz-7.0.0-2027.28-n1x1 && echo ok)"
	eq "deb_has: grep -q in its place dies of SIGPIPE under pipefail" 1 \
		"$(set -o pipefail; dpkg-deb -c "$T/img.deb" 2>/dev/null | grep -q ' ./boot/vmlinuz-7.0.0-2027.28-n1x1$' && echo 0 || echo 1)"
	fails "deb_has: another release" deb_has "$T/img.deb" /boot/vmlinuz-7.0.0-2027.28-n1x2
	fails "deb_has: a prefix of the name" deb_has "$T/img.deb" /boot/vmlinuz-7.0.0-2027.28-n1x
	fails "deb_has: a directory's name without ./" deb_has "$T/img.deb" boot/vmlinuz-7.0.0-2027.28-n1x1
	fails "deb_has: no package" deb_has "$T/none.deb" /boot/vmlinuz-7.0.0-2027.28-n1x1
	rm -rf "$T/img" "$T/img.deb"
else
	skip "deb_has" "no dpkg-deb"
fi
M=$T/mods/7.0.0-2027.28-n1x1/kernel
mkdir -p "$M/net" "$M/drivers/staging/x" "$M/drivers/gpu"
printf 'elf\0\0~Module signature appended~\n' >"$M/net/signed.ko"
printf 'elf\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0' >"$M/net/unsigned.ko"
printf '~Module signature appended~' >"$M/drivers/gpu/no-newline.ko"
printf 'elf' >"$M/drivers/staging/x/staging.ko"
printf 'elf' >"$M/net/modules.order"
eq "unsigned modules: the unsigned ones, staging and non-modules aside" \
	"$M/drivers/gpu/no-newline.ko|$M/net/unsigned.ko" "$(unsigned_modules "$T/mods" | sort | paste -sd'|')"
rm "$M/net/unsigned.ko" "$M/drivers/gpu/no-newline.ko"
eq "unsigned modules: none" "" "$(unsigned_modules "$T/mods")"
rm -rf "$T/mods"
unset M
eq "build.sh checks vmlinuz with deb_has and every module's signature" "1 1 1" \
	"$(grep -c '^deb_has "$BUILD/linux-image-${RELEASE}_${RELEASE}_arm64.deb" "/boot/vmlinuz-$RELEASE" ||$' scripts/build.sh) $(grep -c '^UNSIGNED=$(unsigned_modules "$MODULES" | wc -l)$' scripts/build.sh) $(grep -c '^\[\[ $UNSIGNED -eq 0 \]\] || die' scripts/build.sh)"

# --- build.sh's own config line ------------------------------------------------------------------
eq "release config" 'CONFIG_VERSION_SIGNATURE="n1x-kernel-ubuntu 7.0.0-2027.28-n1x1"' "$(release_config 7.0.0-2027.28-n1x1)"
printf 'CONFIG_VERSION_SIGNATURE="n1x-kernel-ubuntu 7.0.0-2027.28-n1x1"\n' >"$T/.config-sig"
release_config 7.0.0-2027.28-n1x1 >"$T/release.config"
eq "release config: config-check takes it" 0 "$(bash scripts/config-check.sh "$T/release.config" "$T/.config-sig" >/dev/null 2>&1; echo $?)"
printf 'CONFIG_VERSION_SIGNATURE="Ubuntu 7.0.0-2027.28-nvidia-bos 7.0.14"\n' >"$T/.config-sig"
eq "release config: config-check catches Canonical's left in place" 1 \
	"$(bash scripts/config-check.sh "$T/release.config" "$T/.config-sig" >/dev/null 2>&1; echo $?)"
eq "build.sh merges it after config/n1x.config and checks it" "1 1" \
	"$(grep -c '"$REPO/config/n1x.config" "$BUILD/release.config" >/dev/null)$' scripts/build.sh) $(grep -c '^bash "$REPO/scripts/config-check.sh" "$BUILD/release.config" "$OBJ/.config"$' scripts/build.sh)"

# --- build.sh's output -------------------------------------------------------------------------
eq "build.sh copies the kernel's .debs to out/" 1 \
	"$(grep -c '^cp "$BUILD"/linux-image-"$RELEASE"_\*.deb "$BUILD"/linux-headers-"$RELEASE"_\*.deb "$OUT"/$' scripts/build.sh)"
eq "build.sh checksums every .deb in out/" 1 "$(grep -c '^(cd "$OUT" && sha256sum ./\*.deb >SHA256SUMS)$' scripts/build.sh)"

# --- the switch away from Omarchy's recipe ------------------------------------------------------
eq "build.sh no longer reads Omarchy's recipe or builds the NVIDIA DKMS package" 0 \
	"$(grep -v '^#' scripts/build.sh | grep -c -i -e omarchy -e pkgbuild -e 'nvidia-dkms\.sh')"
eq "build.sh builds out of tree, with Canonical's version as KERNELRELEASE" 1 \
	"$(grep -c 'make -C "$SRC" O="$OBJ" -j"$JOBS" ARCH=arm64 KERNELRELEASE="$RELEASE"' scripts/build.sh)"

# --- the checkout's commit ----------------------------------------------------------------------
if command -v git >/dev/null; then
	R=$T/repo
	git init -q "$R" && git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m t
	head=$(git -C "$R" rev-parse HEAD)
	eq "commit of a clean checkout" "$head" "$(REPO=$R source_commit)"
	touch "$R/new"
	eq "commit with an untracked file" "$head-dirty" "$(REPO=$R source_commit)"
	# shellcheck disable=SC2016 # expanded by the inner bash
	fails "commit outside a checkout" env REPO="$T/recipe" bash -c '. scripts/lib.sh; . scripts/lib-build.sh; REPO=$1 source_commit' _ "$T/recipe"
else
	skip "source_commit" "no git"
fi

# --- the DKMS package templates (nvidia-dkms/) ---------------------------------------------------
NVIDIA_VERSION=620.73.04 BRANCH=620 DEB_VERSION=620.73.04-n1x2 SIZE=12345
dkms_subst nvidia-dkms/control >"$T/control"
eq "control: no placeholder left" "" "$(grep -o '@[A-Z_]*@' "$T/control")"
eq "control: version" "Version: 620.73.04-n1x2" "$(grep '^Version:' "$T/control")"
eq "control: any Ubuntu revision of 620.73.04, as nvidia-driver-620-open's range" \
	"Depends: dkms, g++, nvidia-kernel-common-620 (>= 620.73.04), nvidia-kernel-common-620 (<= 620.73.04-1)" \
	"$(grep '^Depends:' "$T/control")"
eq "control: provides what nvidia-driver-620-open depends on" \
	"Provides: nvidia-dkms-kernel, nvidia-dkms-620-open (= 620.73.04)" "$(grep '^Provides:' "$T/control")"
# The full source tree has C++ (the DisplayPort library, src/common/displayport); dkms pulls in
# gcc only, so without g++ the build fails on a system without build-essential.
eq "control: depends on g++" 1 "$(grep -c '^Depends:.* g++,' "$T/control")"
eq "control: size" "Installed-Size: 12345" "$(grep '^Installed-Size:' "$T/control")"
if command -v dpkg >/dev/null; then
	for v in 620.73.04-0ubuntu0.26.04.1 620.73.04-0ubuntu0.26.04.7; do
		eq "control: takes nvidia-kernel-common-620 $v" yes \
			"$(dpkg --compare-versions "$v" ge 620.73.04 && dpkg --compare-versions "$v" le 620.73.04-1 && echo yes)"
	done
	for v in 620.73.05-0ubuntu0.26.04.1 620.73.03-0ubuntu1 620.80.01-0ubuntu0.26.04.1; do
		eq "control: refuses nvidia-kernel-common-620 $v" no \
			"$(dpkg --compare-versions "$v" ge 620.73.04 && dpkg --compare-versions "$v" le 620.73.04-1 && echo yes || echo no)"
	done
else
	skip "control version range" "no dpkg"
fi
dkms_subst nvidia-dkms/dkms.conf >"$T/dkms.conf"
eq "dkms.conf: version" 'PACKAGE_VERSION="620.73.04"' "$(grep '^PACKAGE_VERSION=' "$T/dkms.conf")"
for s in postinst prerm postrm; do
	dkms_subst "nvidia-dkms/$s" >"$T/$s"
	eq "$s: no placeholder left" "" "$(grep -o '@[A-Z_]*@' "$T/$s")"
	eq "$s: sh -n" 0 "$(sh -n "$T/$s" 2>&1; echo $?)"
	if command -v shellcheck >/dev/null; then
		eq "$s: shellcheck" "" "$(shellcheck -s sh "$T/$s" 2>&1)"
	else
		skip "$s: shellcheck" "no shellcheck"
	fi
done
eq "postinst refreshes every initramfs" 1 "$(grep -c 'update-initramfs -u -k all' "$T/postinst")"
eq "prerm removes this version" 1 "$(grep -c 'dkms remove -m nvidia-n1x -v 620.73.04 --all' "$T/prerm")"
unset NVIDIA_VERSION BRANCH DEB_VERSION SIZE
