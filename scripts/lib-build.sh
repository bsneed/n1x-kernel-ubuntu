# SPDX-License-Identifier: GPL-2.0-only
# Helpers for scripts/build.sh and scripts/nvidia-dkms.sh: Omarchy's recipe, the checkout's
# commit, and the DKMS package templates. Sourced, not run; tests/run.sh covers them.
# shellcheck shell=bash

# pkgbuild_info RECIPEDIR: reads the recipe's PKGBUILD (in a subshell, as makepkg would for
# aarch64) and prints what build.sh takes from it, one "key value..." line each:
#   pkgver 7.3 | rcpatch <_rcpatch or empty> | tarball <file> <sha256> | patch <file> (in order)
# The patches are every *.patch source except the nvidia-* ones, which belong to its NVIDIA
# modules, as its prepare() applies them (a "name::url" source is the file "name", .zst dropped).
# It fails if an architecture's source array (source_aarch64 and the like) holds a *.patch:
# makepkg merges source_$CARCH into source=() before prepare() runs, which this doesn't model,
# so such a patch would otherwise be skipped without a word. It refuses one in another
# architecture's array too, which makepkg ignores on aarch64, rather than tell them apart.
pkgbuild_info() {
	# Every name below shares a shell with the sourced PKGBUILD, so it carries a prefix no
	# recipe uses: a recipe's own "list=(...)" would otherwise break the nameref, and a
	# readonly or integer "list", "var", "src" or "i" would refuse or mangle our assignments.
	(cd "$1" && CARCH=aarch64 bash -c '
		set -e
		source ./PKGBUILD >/dev/null
		for __n1x_var in $(compgen -A arrayvar source_); do
			declare -n __n1x_list=$__n1x_var
			for __n1x_src in "${__n1x_list[@]}"; do
				__n1x_src=${__n1x_src%%::*} __n1x_src=${__n1x_src##*/} __n1x_src=${__n1x_src%.zst}
				if [[ $__n1x_src == *.patch ]]; then
					printf "the recipe has a patch in %s (%s), and build.sh applies only the patches in source=(). makepkg adds source_aarch64 to source=() before prepare(); it ignores the other architectures\x27 arrays on aarch64, but build.sh refuses a patch in any of them. Read the recipe and, if makepkg applies the patch, make build.sh apply it in makepkg order first\n" "$__n1x_var" "$__n1x_src" >&2
					exit 1
				fi
			done
			unset -n __n1x_list
		done
		printf "pkgver %s\nrcpatch %s\n" "$pkgver" "${_rcpatch:-}"
		for __n1x_i in "${!source[@]}"; do
			__n1x_src=${source[__n1x_i]%%::*} __n1x_src=${__n1x_src##*/}
			[[ $__n1x_src == "${_srcname:-linux-$pkgver}".tar.* && $__n1x_src != *.sign ]] && printf "tarball %s %s\n" "$__n1x_src" "${sha256sums[__n1x_i]:-}"
		done
		for __n1x_src in "${source[@]}"; do
			__n1x_src=${__n1x_src%%::*} __n1x_src=${__n1x_src##*/} __n1x_src=${__n1x_src%.zst}
			[[ $__n1x_src == *.patch && $__n1x_src != nvidia-* ]] && printf "patch %s\n" "$__n1x_src"
		done
		true')
}

# pkgbuild_prepare_sha256 RECIPEDIR: the SHA-256 of the recipe's prepare() function, from its
# "prepare() {" line to the first "}" at column 0 after it, both included. build.sh repeats what
# that prepare() does (the patch order, its checks), so a new pin must not change it unread.
# Fails if the PKGBUILD has no prepare() or the function never closes at column 0, and if those
# lines are not the prepare() bash defines (prepare_cut_is_whole). Functions prepare() calls
# are not hashed.
pkgbuild_prepare_sha256() {
	local body
	body=$(awk '/^(function[ \t]+)?prepare[ \t]*\(\)/ { on = 1 }
		on { print }
		on && /^}/ { closed = 1; exit }
		END { exit !closed }' "$1/PKGBUILD") ||
		{ printf 'no prepare() { ... } closing at column 0 in %s/PKGBUILD\n' "$1" >&2; return 1; }
	prepare_cut_is_whole "$1" "$body" || {
		printf 'the lines from "prepare() {" to the first "}" at column 0 in %s/PKGBUILD are not the prepare() bash defines (a later prepare(), or a "}" at column 0 in a here-document or a quoted string), so their hash would not cover what makepkg runs. Read the recipe and make pkgbuild_prepare_sha256 cut the whole function\n' "$1" >&2
		return 1
	}
	printf '%s\n' "$body" | sha256_of -
}

# prepare_cut_is_whole RECIPEDIR BODY: whether BODY, evaluated alone, defines the same prepare()
# as sourcing the recipe's PKGBUILD (in a subshell, as pkgbuild_info does) leaves defined, by
# `declare -f`. Fails if the PKGBUILD doesn't source, BODY doesn't parse, or either defines no
# prepare(). Neither prepare() is run. BODY is taken from $1 before the PKGBUILD is sourced
# (whose "set --" would replace it), and the names are prefixed as in pkgbuild_info.
prepare_cut_is_whole() {
	# shellcheck disable=SC2016 # expanded by the inner bash
	(cd "$1" && CARCH=aarch64 bash -c '
		__n1x_body=$1
		source ./PKGBUILD >/dev/null || exit 1
		__n1x_sourced=$(declare -f prepare) || exit 1
		__n1x_cut=$(unset -f prepare; eval "$__n1x_body" >/dev/null 2>&1 && declare -f prepare) || exit 1
		[[ $__n1x_sourced == "$__n1x_cut" ]]' _ "$2")
}

# check_recipe_prepare RECIPEDIR SHA256: fail, saying what to do, unless the recipe's prepare()
# hashes to SHA256 (OMARCHY_PREPARE_SHA256 in sources).
check_recipe_prepare() {
	local actual
	actual=$(pkgbuild_prepare_sha256 "$1") || return 1
	[[ $actual == "$2" ]] || {
		printf "the recipe's prepare() changed (sha256 %s, sources pins %s). Review the new prepare() against build.sh, then update OMARCHY_PREPARE_SHA256\n" "$actual" "$2" >&2
		return 1
	}
}

# source_commit: the commit of this checkout, with "-dirty" if it has changes or untracked
# files. Fails outside a git checkout.
source_commit() {
	local head
	head=$(git -C "$REPO" rev-parse HEAD 2>/dev/null) || { echo "$REPO is not a git checkout" >&2; return 1; }
	if [[ -n $(git -C "$REPO" status --porcelain 2>/dev/null) ]]; then
		printf '%s-dirty\n' "$head"
	else
		printf '%s\n' "$head"
	fi
}

# dkms_subst FILE: FILE (nvidia-dkms/*) with @NVIDIA_VERSION@, @NVIDIA_BRANCH@, @DEB_VERSION@
# and @INSTALLED_SIZE@ filled in from NVIDIA_VERSION, BRANCH, DEB_VERSION and SIZE.
dkms_subst() {
	sed -e "s/@NVIDIA_VERSION@/$NVIDIA_VERSION/g" -e "s/@NVIDIA_BRANCH@/$BRANCH/g" \
		-e "s/@DEB_VERSION@/$DEB_VERSION/g" -e "s/@INSTALLED_SIZE@/${SIZE:-0}/g" "$1"
}
