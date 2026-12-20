# SPDX-License-Identifier: GPL-2.0-only
# Tests of scripts/build.sh as a whole, in a fake checkout (a copy of scripts/ and nvidia-dkms/
# with its own sources, pinning small fake inputs in build/dl, NVIDIA's tarball among them),
# with stand-ins for dpkg-source (a tiny kernel-shaped tree) and make (olddefconfig, a bindeb-pkg
# that makes small packages, and the NVIDIA test build); tests/lib-flow.sh has the others.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
# shellcheck disable=SC2016 # stand-in bodies in single-quoted heredocs
. tests/lib-flow.sh
if command -v dpkg-deb >/dev/null && command -v git >/dev/null; then
	FLOW=$T/flow-build
	B=$FLOW/repo R=$FLOW_REL
	bf_setup() { # bf_setup: the fake checkout, committed, and the stand-ins
		flow_stubs "$FLOW"
		_stub "$FLOW" curl <<<'echo "curl $*" >>"$FLOW/log"; exit 22'
		_stub "$FLOW" dpkg-source <<-'EOF'
			echo "dpkg-source $*" >>"$FLOW/log"
			d=${!#}
			mkdir -p "$d/debian" "$d/debian.master" "$d/scripts/kconfig"
			printf 'VERSION = 7\n' >"$d/Makefile"
			echo DEBIAN=debian.master >"$d/debian/debian.env"
			echo 'touch reconstructed' >"$d/debian.master/reconstruct"
			printf '%s\n' '#!/bin/bash' 'shift 2; o=$1; shift; cat "$@" >"$o/.config"' >"$d/scripts/kconfig/merge_config.sh"
			chmod +x "$d/scripts/kconfig/merge_config.sh"
		EOF
		_stub "$FLOW" make <<-'EOF'
			o='' kr='' sn=''
			# NVIDIA's test build: make -C TREE -jN modules SYSSRC=HEADERS ...
			if [[ $1 == -C && $4 == modules ]]; then
				echo "make nvidia modules ${5/$FLOW/F}" >>"$FLOW/log"
				[[ ! -f $FLOW/fail-nvidia-make ]] || { echo "nvidia: error"; exit 2; }
				# built as DKMS builds it, with Ubuntu's 7.0 build fix applied (and only there)
				[[ -f $2/kernel-open/dma.c ]] || { echo "nvidia: no dma.c"; exit 3; }
				for m in nvidia nvidia-uvm nvidia-modeset nvidia-drm nvidia-peermem; do echo ko >"$2/kernel-open/$m.ko"; done
				# what modinfo -F vermagic (lib-flow.sh's stand-in) then prints for nvidia.ko
				mkdir -p "$FLOW/modinfo/$2/kernel-open" && echo "7.0.0 SMP aarch64" >"$FLOW/modinfo/$2/kernel-open/nvidia.ko.vermagic"
				exit 0
			fi
			for a; do case $a in O=*) o=${a#O=} ;; KERNELRELEASE=*) kr=${a#*=} ;; KDEB_SOURCENAME=*) sn=$a ;; esac; done
			t=${!#}
			echo "make $t${sn:+ $sn}${DEB_BUILD_PROFILES:+ DEB_BUILD_PROFILES=$DEB_BUILD_PROFILES}" >>"$FLOW/log"
			if [[ $t == olddefconfig ]]; then
				[[ ! -f $FLOW/drop-config ]] || sed -i "/$(cat "$FLOW/drop-config")/d" "$o/.config"
				exit 0
			fi
			mkdir -p "$o/include/config"
			echo "$kr" >"$o/include/config/kernel.release"
			m=$o/debian/linux-image-$kr/lib/modules/$kr/kernel
			mkdir -p "$m/net" "$m/drivers/staging/x"
			sig() { printf 'elf\0~Module signature appended~\n'; }
			printf 'elf' >"$m/drivers/staging/x/unsigned-staging.ko"
			case $(cat "$FLOW/modules" 2>/dev/null) in
			none) ;;
			unsigned) sig >"$m/net/a.ko"; printf 'elf\0\0\0' >"$m/net/b.ko" ;;
			zst-signed) sig >"$m/net/a.ko"; sig | zstd -qc >"$m/net/c.ko.zst" ;;
			zst-unsigned) sig >"$m/net/a.ko"; printf 'elf, not signed, long enough\n' | zstd -qc >"$m/net/b.ko.zst" ;;
			*) sig >"$m/net/a.ko"; sig >"$m/net/c.ko" ;;
			esac
			for p in image headers; do
				r=$o/../root-$p && rm -rf "$r" && mkdir -p "$r/DEBIAN" "$r/boot"
				printf 'Package: linux-%s-%s\nVersion: %s\nArchitecture: arm64\nMaintainer: t <t@t>\nDescription: t\n' "$p" "$kr" "$kr" >"$r/DEBIAN/control"
				[[ $p != image ]] || echo k >"$r/boot/vmlinuz-$kr"
				[[ $p != headers ]] || { mkdir -p "$r/usr/src/linux-headers-$kr/include/config" && echo "$kr" >"$r/usr/src/linux-headers-$kr/include/config/kernel.release"; }
				dpkg-deb --root-owner-group -Zgzip --build "$r" "$o/../linux-$p-${kr}_${kr}_arm64.deb" >/dev/null
			done
		EOF
		rm -rf "$B" && mkdir -p "$B/config" "$B/patches/ubuntu" "$B/patches/nvidia/later" "$B/build/dl"
		cp -r scripts nvidia-dkms .gitignore "$B/"
		printf 'CONFIG_N1X_A=y\n# CONFIG_N1X_B is not set\n' >"$B/config/n1x.config"
		printf -- '--- a/Makefile\n+++ b/Makefile\n@@ -1 +1,2 @@\n VERSION = 7\n+N1X = 1\n' >"$B/patches/ubuntu/0001-n1x.patch"
		local dl=$B/build/dl
		printf orig >"$dl/l_7.0.0.orig.tar.gz" && printf diff >"$dl/l_7.0.0-2027.28.diff.gz"
		flow_deb "$dl" hdr 1 /usr/src/h/.config CONFIG_BASE=y
		# NVIDIA's tarball (620.1.2), a patch of patches/nvidia, and one of later/ that doesn't apply.
		local nv=$FLOW/nvsrc/NVIDIA-kernel-module-source-620.1.2
		rm -rf "$FLOW/nvsrc" && mkdir -p "$nv/kernel-open"
		# shellcheck disable=SC2016 # make's, not the shell's
		printf 'x\nDATE                  ?= date\nNV_BUILD_USER         ?= $(shell whoami)\nNV_BUILD_HOST         ?= $(shell hostname)\n' >"$nv/utils.mk" && echo 620.1.2 >"$nv/version.mk" && echo GPL >"$nv/COPYING"
		printf 'int x;\n' >"$nv/kernel-open/drm.c"
		tar -C "$FLOW/nvsrc" --sort=name --mtime=@0 --owner=0 --group=0 -cJf "$dl/NVIDIA-kernel-module-source-620.1.2.tar.xz" NVIDIA-kernel-module-source-620.1.2
		printf -- '--- a/kernel-open/drm.c\n+++ b/kernel-open/drm.c\n@@ -1 +1,2 @@\n int x;\n+int usbc_is_dp;\n' >"$B/patches/nvidia/0009-x.patch"
		# Ubuntu's 7.0 build fix, which the test build applies as DKMS does, made to fit the fake tree.
		printf -- '--- /dev/null\n+++ b/kernel-open/dma.c\n@@ -0,0 +1 @@\n+int dma;\n' >"$B/nvidia-dkms/patches/ubuntu-7.0-dma-buf-invalidate-mappings.patch"
		printf -- '--- a/kernel-open/drm.c\n+++ b/kernel-open/drm.c\n@@ -1 +1 @@\n-int nope;\n+int y;\n' >"$B/patches/nvidia/later/0010-y.patch"
		bf_dsc "$(sha256_of "$dl/l_7.0.0.orig.tar.gz")"
		bf_sources
		git -C "$B" init -q && git -C "$B" add -A && git -C "$B" -c user.name=t -c user.email=t@t commit -qm t
	}
	bf_dsc() { # bf_dsc ORIG-SHA256: the .dsc, listing the orig with that sum
		printf 'Format: 1.0\nChecksums-Sha256:\n %s 4 l_7.0.0.orig.tar.gz\n %s 4 l_7.0.0-2027.28.diff.gz\nFiles:\n x\n' \
			"$1" "$(sha256_of "$B/build/dl/l_7.0.0-2027.28.diff.gz")" >"$B/build/dl/l_7.0.0-2027.28.dsc"
	}
	bf_sources() { # bf_sources: sources, pinning build/dl's files
		local dl=$B/build/dl
		cat >"$B/sources" <<-EOF
			CANONICAL_POOL=https://example.invalid/pool
			CANONICAL_VERSION=7.0.0-2027.28
			CANONICAL_DSC=l_7.0.0-2027.28.dsc
			CANONICAL_DSC_SHA256=$(sha256_of "$dl/l_7.0.0-2027.28.dsc")
			CANONICAL_ORIG=l_7.0.0.orig.tar.gz
			CANONICAL_ORIG_SHA256=$(sha256_of "$dl/l_7.0.0.orig.tar.gz")
			CANONICAL_DIFF=l_7.0.0-2027.28.diff.gz
			CANONICAL_DIFF_SHA256=$(sha256_of "$dl/l_7.0.0-2027.28.diff.gz")
			BASE_CONFIG_URL=https://example.invalid/pool/hdr_1_arm64.deb
			BASE_CONFIG_SHA256=$(sha256_of "$dl/hdr_1_arm64.deb")
			BASE_CONFIG_PATH=usr/src/h/.config
			BASE_CONFIG_FILE_SHA256=$(printf 'CONFIG_BASE=y\n' | sha256sum | cut -d' ' -f1)
			N1X_REVISION=1
			NVIDIA_BRANCH=620
			NVIDIA_VERSION=620.1.2
			NVIDIA_URL=https://example.invalid/NVIDIA-kernel-module-source-620.1.2.tar.xz
			NVIDIA_SHA256=$(sha256_of "$dl/NVIDIA-kernel-module-source-620.1.2.tar.xz")
			NVIDIA_N1X_REVISION=1
		EOF
	}
	bf() { # bf ARGS...: build.sh's exit status; output in $FLOW/out
		env PATH="$(flow_path)" FLOW="$FLOW" bash "$B/scripts/build.sh" --jobs 2 "$@" >"$FLOW/out" 2>&1
		echo $?
	}
	SRCLOG="dpkg-source --no-copy -x F/repo/build/dl/l_7.0.0-2027.28.dsc F/repo/build/linux-nvidia-bos-7.0.0-2027.28"
	PKG="make bindeb-pkg KDEB_SOURCENAME=linux-n1x DEB_BUILD_PROFILES=pkg.linux-n1x.nokerneldbg"
	NVM="make nvidia modules SYSSRC=F/repo/build/nvidia-headers/usr/src/linux-headers-$R"
	NDEB=n1x-nvidia-dkms-620-open_620.1.2-n1x1_arm64.deb

	bf_setup
	eq "build: unpacks, patches, configures and packages our kernel, then test-builds and packages NVIDIA" \
		"0|$SRCLOG|make olddefconfig|$PKG|$NVM" "$(bf)|$(flow_log)"
	eq "build: out/ has the three packages, their sums and the commit" \
		"SHA256SUMS SOURCE linux-headers-${R}_${R}_arm64.deb linux-image-${R}_${R}_arm64.deb $NDEB|ok|https://github.com/bsneed/n1x-kernel-ubuntu commit $(git -C "$B" rev-parse HEAD)" \
		"$(find "$B/out" -mindepth 1 -printf '%f\n' | LC_ALL=C sort | paste -sd' ')|$(cd "$B/out" && sha256sum --quiet -c SHA256SUMS && echo ok)|$(cat "$B/out/SOURCE")"
	S=$B/build/linux-nvidia-bos-7.0.0-2027.28
	eq "build: patches/ubuntu applied; Canonical's reconstruct run" "N1X = 1|yes" "$(sed -n 2p "$S/Makefile")|$([[ -e $S/reconstructed ]] && echo yes)"
	eq "build: the config is Canonical's, ours, then the release line" \
		"CONFIG_BASE=y|CONFIG_N1X_A=y|# CONFIG_N1X_B is not set|CONFIG_VERSION_SIGNATURE=\"n1x-kernel-ubuntu $R\"" "$(paste -sd'|' "$B/build/obj/.config")"
	: >"$FLOW/log"
	eq "build: --prepare-only stops before packaging" "0|$SRCLOG|make olddefconfig" "$(bf --prepare-only)|$(flow_log)"

	# --- what stops it -------------------------------------------------------------------------------
	bf_setup && bf_dsc 0000 && bf_sources && git -C "$B" -c user.name=t -c user.email=t@t commit -qam dsc
	eq "build: a .dsc that lists other sums than sources stops it before unpacking" "1||1" \
		"$(bf)|$(flow_log)|$(grep -c '^ERROR: l_7.0.0-2027.28.dsc and sources disagree (see above)$' "$FLOW/out")"
	bf_setup && printf x >>"$B/build/dl/l_7.0.0-2027.28.diff.gz"
	eq "build: a download that doesn't match its pin stops it" "1||1" \
		"$(bf)|$(flow_log)|$(grep -c "^ERROR: checksum mismatch for $B/build/dl/l_7.0.0-2027.28.diff.gz" "$FLOW/out")"
	bf_setup && echo CONFIG_N1X_A >"$FLOW/drop-config"
	eq "build: an option of config/n1x.config that olddefconfig dropped stops it before packaging" "1|$SRCLOG|make olddefconfig|1" \
		"$(bf)|$(flow_log)|$(grep -c "^config: CONFIG_N1X_A wanted 'y', got 'n'$" "$FLOW/out")"
	bf_setup && echo CONFIG_VERSION_SIGNATURE >"$FLOW/drop-config"
	eq "build: the release line dropped stops it too" "1|make olddefconfig" "$(bf)|$(flow_log | cut -d'|' -f2-)"
	bf_setup && echo unsigned >"$FLOW/modules"
	eq "build: an unsigned module stops it, and out/ stays empty" "1|1|" \
		"$(bf)|$(grep -c "^ERROR: 1 modules in linux-image-$R are not signed (see the SIGN lines above)$" "$FLOW/out")|$(ls "$B/out")"
	bf_setup && echo none >"$FLOW/modules"
	eq "build: no modules (staging's aside) stops it" "1|1|1" \
		"$(bf)|$(grep -c "^no modules (\*.ko, \*.ko.zst, \*.ko.xz, \*.ko.gz) outside drivers/staging under $B/build/obj/debian/linux-image-$R/lib/modules$" "$FLOW/out")|$(grep -c "^ERROR: cannot check the module signatures of linux-image-$R (see above)$" "$FLOW/out")"
	# Only the .ko.zst cases need zstd (Canonical's modules are .ko.zst).
	if command -v zstd >/dev/null; then
		bf_setup && echo zst-signed >"$FLOW/modules"
		eq "build: signed .ko.zst modules pass, and it packages" "0|$SRCLOG|make olddefconfig|$PKG|$NVM" "$(bf)|$(flow_log)"
		bf_setup && echo zst-unsigned >"$FLOW/modules"
		eq "build: an unsigned .ko.zst stops it" "1|1" "$(bf)|$(grep -c "^ERROR: 1 modules in linux-image-$R are not signed" "$FLOW/out")"
	else
		skip "build: .ko.zst modules" "no zstd"
	fi
	bf_setup && touch "$B/new"
	eq "build: a checkout with changes stops it, unless --allow-dirty" "1||1|0" \
		"$(bf)|$(flow_log)|$(grep -c '^ERROR: the checkout has changes or untracked files' "$FLOW/out")|$(bf --allow-dirty)"
	# --- the NVIDIA package ---------------------------------------------------------------------------
	bf_setup && [[ $(bf) -eq 0 ]] && cp "$B/out/$NDEB" "$FLOW/first.deb"
	X=$FLOW/nvx && rm -rf "$X" && dpkg-deb -R "$B/out/$NDEB" "$X"
	U=$X/usr/src/nvidia-620.1.2-n1x1 D=$X/usr/share/doc/n1x-nvidia-dkms-620-open
	eq "nvidia: control: our name and version, needing dkms and g++ only" "n1x-nvidia-dkms-620-open|620.1.2-n1x1|dkms, g++|||" \
		"$(for f in Package Version Depends Provides Conflicts Replaces; do dpkg-deb -f "$B/out/$NDEB" "$f"; done | paste -sd'|')"
	eq "nvidia: the source with patches/nvidia applied, not patches/nvidia/later" "int x;|int usbc_is_dp;" "$(paste -sd'|' "$U/kernel-open/drm.c")"
	eq "nvidia: dkms.conf of module nvidia, our version, and Ubuntu's 7.0 build fix" 'PACKAGE_NAME="nvidia"|PACKAGE_VERSION="620.1.2-n1x1"|yes' \
		"$(grep -e '^PACKAGE_NAME=' -e '^PACKAGE_VERSION=' "$U/dkms.conf" | paste -sd'|')|$([[ -f $U/patches/ubuntu-7.0-dma-buf-invalidate-mappings.patch ]] && echo yes)"
	eq "nvidia: the modules' build time is the commit's, their builder n1x-kernel-ubuntu" \
		"DATE = echo '$(LC_ALL=C date -u -d "@$(git -C "$B" log -1 --format=%ct)")'|NV_BUILD_USER = n1x-kernel-ubuntu|NV_BUILD_HOST = n1x-kernel-ubuntu" \
		"$(grep -e '^DATE' -e '^NV_BUILD_' "$U/utils.mk" | paste -sd'|')"
	bf_setup && sed -i '/^NV_BUILD_HOST/d' "$FLOW/nvsrc/NVIDIA-kernel-module-source-620.1.2/utils.mk"
	tar -C "$FLOW/nvsrc" --sort=name --mtime=@0 --owner=0 --group=0 -cJf "$B/build/dl/NVIDIA-kernel-module-source-620.1.2.tar.xz" NVIDIA-kernel-module-source-620.1.2
	bf_sources && git -C "$B" -c user.name=t -c user.email=t@t commit -qam nv
	eq "nvidia: a utils.mk without a line to pin stops it" "1|1|" \
		"$(bf)|$(grep -c '^ERROR: .*/utils.mk has no NV_BUILD_HOST line to pin$' "$FLOW/out")|$(ls "$B/out")"
	bf_setup && [[ $(bf) -eq 0 ]] && rm -rf "$X" && dpkg-deb -R "$B/out/$NDEB" "$X" && cp "$B/out/$NDEB" "$FLOW/first.deb"
	for h in postinst prerm; do
		eq "nvidia: the kernel $h hook, executable, filled in" "755|0|1" \
			"$(stat -c %a "$X/usr/share/kernel/$h.d/dkms-n1x-nvidia")|$(grep -c '@[A-Z_]*@' "$X/usr/share/kernel/$h.d/dkms-n1x-nvidia")|$(grep -c "^# n1x-nvidia-dkms-620-open's kernel.* hook (/usr/share/kernel/$h.d/dkms-n1x-nvidia" "$X/usr/share/kernel/$h.d/dkms-n1x-nvidia")"
	done
	eq "nvidia: docs name the commit and the applied patches" "https://github.com/bsneed/n1x-kernel-ubuntu commit $(git -C "$B" rev-parse HEAD)|0009-x.patch|GPL" \
		"$(cat "$D/SOURCE")|$(ls "$D/patches")|$(cat "$D/copyright")"
	eq "nvidia: maintainer scripts, md5sums, and nothing in /etc" "md5sums postinst postrm prerm|" \
		"$(find "$X/DEBIAN" -mindepth 1 ! -name control -printf '%f\n' | LC_ALL=C sort | paste -sd' ')|$(ls -d "$X/etc" 2>/dev/null)"
	eq "nvidia: md5sums lists every file" "ok" "$(cd "$X" && md5sum --quiet -c DEBIAN/md5sums && echo ok)"
	bf >/dev/null
	eq "nvidia: the same commit builds the same package" "$(sha256_of "$FLOW/first.deb")" "$(sha256_of "$B/out/$NDEB")"
	: >"$FLOW/log"
	eq "nvidia: --skip-nvidia-test packages it without the test build" "0|$SRCLOG|make olddefconfig|$PKG|yes" \
		"$(bf --skip-nvidia-test)|$(flow_log)|$([[ -f $B/out/$NDEB ]] && echo yes)"
	eq "nvidia: the packaged source is without Ubuntu's 7.0 build fix (DKMS applies it)" "" "$(ls "$U/kernel-open/dma.c" 2>/dev/null)"
	bf_setup && printf -- '--- a/kernel-open/nope.c\n+++ b/kernel-open/nope.c\n@@ -1 +1 @@\n-a\n+b\n' >"$B/nvidia-dkms/patches/ubuntu-7.0-dma-buf-invalidate-mappings.patch"
	git -C "$B" -c user.name=t -c user.email=t@t commit -qam dma
	eq "nvidia: a 7.0 build fix that doesn't apply to the test build stops it, before make" "1|1|0|" \
		"$(bf)|$(grep -c '^ERROR: nvidia-dkms/patches/ubuntu-7.0-dma-buf-invalidate-mappings.patch does not apply$' "$FLOW/out")|$(flow_log | grep -c 'make nvidia')|$(ls "$B/out")"
	# EGB-01: the test build applies what dkms.conf's PATCH[] lists for the test kernel, as DKMS does.
	bf_setup && printf -- '--- /dev/null\n+++ b/kernel-open/new.c\n@@ -0,0 +1 @@\n+int n;\n' >"$B/nvidia-dkms/patches/ubuntu-new.patch"
	printf -- '--- a/kernel-open/drm.c\n+++ b/kernel-open/drm.c\n@@ -1 +1 @@\n-int nope;\n+int y;\n' >"$B/nvidia-dkms/patches/ubuntu-old.patch"
	printf 'PATCH[1]="ubuntu-new.patch"\nPATCH_MATCH[1]="^7\\.0\\."\nPATCH[2]="ubuntu-old.patch"\nPATCH_MATCH[2]="^5\\."\n' >>"$B/nvidia-dkms/dkms.conf"
	git -C "$B" add -A && git -C "$B" -c user.name=t -c user.email=t@t commit -qm new
	eq "nvidia: the test build applies each patch dkms.conf lists for the test kernel, not the others" "0|applied ubuntu-7.0-dma-buf-invalidate-mappings.patch (dkms.conf, for $R)|applied ubuntu-new.patch (dkms.conf, for $R)" \
		"$(bf)|$(grep '^applied ubuntu' "$FLOW/out" | paste -sd'|')"
	bf_setup && printf 'PATCH[1]="ubuntu-gone.patch"\n' >>"$B/nvidia-dkms/dkms.conf" && git -C "$B" -c user.name=t -c user.email=t@t commit -qam gone
	eq "nvidia: a PATCH[] that nvidia-dkms/patches doesn't have stops it, before make" "1|1|0|" \
		"$(bf)|$(grep -c "^ERROR: dkms.conf's PATCH\[\] names ubuntu-gone.patch, which nvidia-dkms/patches does not have$" "$FLOW/out")|$(flow_log | grep -c 'make nvidia')|$(ls "$B/out")"
	bf_setup && touch "$FLOW/fail-nvidia-make"
	eq "nvidia: a test build that fails stops it, and out/ stays empty" "1|$NVM|1|" \
		"$(bf)|$(flow_log | cut -d'|' -f4)|$(grep -c "^ERROR: NVIDIA modules do not build against" "$FLOW/out")|$(ls "$B/out")"
	bf_setup && printf -- '--- a/kernel-open/drm.c\n+++ b/kernel-open/drm.c\n@@ -1 +1 @@\n-int nope;\n+int y;\n' >"$B/patches/nvidia/0011-z.patch"
	git -C "$B" add -A && git -C "$B" -c user.name=t -c user.email=t@t commit -qm z
	eq "nvidia: a patches/nvidia patch that doesn't apply stops it, naming it" "1|1|1|" \
		"$(bf)|$(grep -c '^0011-z.patch does not apply' "$FLOW/out")|$(grep -c '^ERROR: a patches/nvidia patch failed (see above)$' "$FLOW/out")|$(ls "$B/out")"
	bf_setup && printf x >>"$B/build/dl/NVIDIA-kernel-module-source-620.1.2.tar.xz"
	eq "nvidia: a tarball that doesn't match its pin stops it before unpacking" "1||1" \
		"$(bf)|$(flow_log)|$(grep -c "^ERROR: checksum mismatch for $B/build/dl/NVIDIA-kernel-module-source-620.1.2.tar.xz" "$FLOW/out")"
	bf_setup && sed -i 's/^NVIDIA_BRANCH=.*/NVIDIA_BRANCH=615/' "$B/sources" && git -C "$B" -c user.name=t -c user.email=t@t commit -qam b
	eq "nvidia: NVIDIA_VERSION of another branch stops it" "1|1" "$(bf)|$(grep -c '^ERROR: NVIDIA_VERSION 620.1.2 is not of NVIDIA_BRANCH 615$' "$FLOW/out")"
	unset X U D h
	unset -f bf_setup bf_dsc bf_sources bf
	unset FLOW B R S SRCLOG PKG NVM NDEB
else
	skip "build.sh flow" "no dpkg-deb or git"
fi
