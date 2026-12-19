# SPDX-License-Identifier: GPL-2.0-only
# Tests of scripts/build.sh as a whole, in a fake checkout (a copy of scripts/ with its own
# sources, pinning small fake inputs in build/dl), with stand-ins for dpkg-source (a tiny
# kernel-shaped tree) and make (olddefconfig, and a bindeb-pkg that makes small packages);
# tests/lib-flow.sh has the others.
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
				dpkg-deb --root-owner-group -Zgzip --build "$r" "$o/../linux-$p-${kr}_${kr}_arm64.deb" >/dev/null
			done
		EOF
		rm -rf "$B" && mkdir -p "$B/config" "$B/patches/ubuntu" "$B/build/dl"
		cp -r scripts .gitignore "$B/"
		printf 'CONFIG_N1X_A=y\n# CONFIG_N1X_B is not set\n' >"$B/config/n1x.config"
		printf -- '--- a/Makefile\n+++ b/Makefile\n@@ -1 +1,2 @@\n VERSION = 7\n+N1X = 1\n' >"$B/patches/ubuntu/0001-n1x.patch"
		local dl=$B/build/dl
		printf orig >"$dl/l_7.0.0.orig.tar.gz" && printf diff >"$dl/l_7.0.0-2027.28.diff.gz"
		flow_deb "$dl" hdr 1 /usr/src/h/.config CONFIG_BASE=y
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
		EOF
	}
	bf() { # bf ARGS...: build.sh's exit status; output in $FLOW/out
		env PATH="$(flow_path)" FLOW="$FLOW" bash "$B/scripts/build.sh" --jobs 2 "$@" >"$FLOW/out" 2>&1
		echo $?
	}
	SRCLOG="dpkg-source --no-copy -x F/repo/build/dl/l_7.0.0-2027.28.dsc F/repo/build/linux-nvidia-bos-7.0.0-2027.28"
	PKG="make bindeb-pkg KDEB_SOURCENAME=linux-n1x DEB_BUILD_PROFILES=pkg.linux-n1x.nokerneldbg"

	bf_setup
	eq "build: unpacks, patches, configures and packages our kernel" "0|$SRCLOG|make olddefconfig|$PKG" "$(bf)|$(flow_log)"
	eq "build: out/ has the two packages, their sums and the commit" \
		"SHA256SUMS SOURCE linux-headers-${R}_${R}_arm64.deb linux-image-${R}_${R}_arm64.deb|ok|https://github.com/bsneed/n1x-kernel-ubuntu commit $(git -C "$B" rev-parse HEAD)" \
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
		eq "build: signed .ko.zst modules pass, and it packages" "0|$SRCLOG|make olddefconfig|$PKG" "$(bf)|$(flow_log)"
		bf_setup && echo zst-unsigned >"$FLOW/modules"
		eq "build: an unsigned .ko.zst stops it" "1|1" "$(bf)|$(grep -c "^ERROR: 1 modules in linux-image-$R are not signed" "$FLOW/out")"
	else
		skip "build: .ko.zst modules" "no zstd"
	fi
	bf_setup && touch "$B/new"
	eq "build: a checkout with changes stops it, unless --allow-dirty" "1||1|0" \
		"$(bf)|$(flow_log)|$(grep -c '^ERROR: the checkout has changes or untracked files' "$FLOW/out")|$(bf --allow-dirty)"
	unset -f bf_setup bf_dsc bf_sources bf
	unset FLOW B R S SRCLOG PKG
else
	skip "build.sh flow" "no dpkg-deb or git"
fi
