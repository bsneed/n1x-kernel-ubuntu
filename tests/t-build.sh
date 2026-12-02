# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib-build.sh: reading Omarchy's PKGBUILD, the checkout commit, the DKMS templates.
# Sourced by tests/run.sh, which defines eq, fails, skip, $T, $P and $OSI.
# shellcheck shell=bash
. scripts/lib-build.sh

# --- Omarchy's PKGBUILD (a fixture shaped like linux-omarchy-aarch64's) -------------------------
mkdir -p "$T/recipe"
cat >"$T/recipe/PKGBUILD" <<'PKG'
pkgver=7.3.6
pkgrel=24
_major=${pkgver%%.*}
if [[ $pkgver == *rc* ]]; then
  _base=${pkgver%rc*}
  _prev=${_base%.*}.$(( ${_base##*.} - 1 ))
  _srcname=linux-${_prev%.0}
  _rcpatch=patch-${pkgver//rc/-rc}
else
  _srcname=linux-$pkgver
fi
echo "noise on stdout"
source=(
  https://cdn.kernel.org/pub/linux/kernel/v${_major}.x/${_srcname}.tar.{xz,sign}
  ${_rcpatch:+https://cdn.kernel.org/pub/linux/kernel/v${_major}.x/stable-review/${_rcpatch}.xz}
  0010-archlinux-base.patch{,.sig}
  0110-bore-7.0.0.patch.zst
  renamed-1070-usb4.patch::https://example.org/download/1070
  1119-nvme.patch{,.sig}
  https://download.nvidia.com/XFree86/NVIDIA-kernel-module-source/NVIDIA-kernel-module-source-620.73.04.tar.xz
  nvidia-0003-oled.patch
  v4l2loopback-0.15.4.tar.gz::https://github.com/v4l2loopback/v4l2loopback/archive/refs/tags/v0.15.4.tar.gz
  3000-after-nvidia.patch
)
source_aarch64=(config.aarch64)
source_x86_64=(config.x86_64 x86-only.tar.gz)
sha256sums=('8183d475a76a0faffa92d6cd500af421f589dfd0300a0f1060bb875e11d45723'
            'SKIP' '1111' 'SKIP' '2222' '3333' '4444' 'SKIP' '5555' '6666' '7777' '8888')
PKG
pkgbuild_info "$T/recipe" >"$T/pkginfo"
eq "pkgbuild: version" "pkgver 7.3.6" "$(grep '^pkgver ' "$T/pkginfo")"
eq "pkgbuild: no rc patch" "rcpatch " "$(grep '^rcpatch' "$T/pkginfo")"
eq "pkgbuild: only the kernel tarball, and its sha256" "tarball linux-7.3.6.tar.xz 8183d475a76a0faffa92d6cd500af421f589dfd0300a0f1060bb875e11d45723" \
	"$(grep '^tarball ' "$T/pkginfo")"
# As its prepare() does: every *.patch in source order, wherever it is (3000 comes after the NVIDIA
# sources), but not the nvidia-* ones, the .sig files or the other tarballs.
eq "pkgbuild: patches in order, .zst and :: handled, nvidia-*, .sig and tarballs left out" \
	"0010-archlinux-base.patch 0110-bore-7.0.0.patch renamed-1070-usb4.patch 1119-nvme.patch 3000-after-nvidia.patch" \
	"$(sed -n 's/^patch //p' "$T/pkginfo" | paste -sd' ')"
# The architecture arrays hold no patch here (config.aarch64, and x86_64's which makepkg ignores
# on aarch64), so they add nothing and are no reason to refuse.
eq "pkgbuild: nothing else, nothing from source_aarch64 or source_x86_64" 8 "$(wc -l <"$T/pkginfo" | tr -d ' ')"
eq "pkgbuild: no config line" "" "$(grep -i config "$T/pkginfo")"
# A patch in an architecture array: makepkg merges source_$CARCH into source=() before prepare(),
# which pkgbuild_info doesn't model, so it refuses rather than skip the patch.
cp "$T/recipe/PKGBUILD" "$T/recipe/PKGBUILD.good"
for arr in 'source_aarch64=(config.aarch64 9000-arm-only.patch)' \
	'source_aarch64=(config.aarch64 9000-arm-only.patch.zst)' \
	'source_aarch64=(renamed-9000.patch::https://example.org/9000 config.aarch64)' \
	'source_aarch64=(config.aarch64 nvidia-9000-arm-only.patch)' \
	'source_x86_64=(config.x86_64 https://example.org/a/9000-x86-only.patch)'; do
	var=${arr%%=*}
	{ grep -v "^$var=" "$T/recipe/PKGBUILD.good"; printf '%s\n' "$arr"; } >"$T/recipe/PKGBUILD"
	fails "pkgbuild refuses a patch in an architecture array: $arr" pkgbuild_info "$T/recipe"
	eq "pkgbuild says which array and patch: $arr" 1 \
		"$(pkgbuild_info "$T/recipe" 2>&1 >/dev/null | grep -c "the recipe has a patch in $var (.*9000.*\.patch), and build.sh applies only the patches in source=(). makepkg adds source_aarch64 to source=() before prepare(); it ignores the other architectures' arrays on aarch64, but build.sh refuses a patch in any of them")"
	eq "pkgbuild prints nothing for build.sh to use: $arr" "" "$(pkgbuild_info "$T/recipe" 2>/dev/null || true)"
done
cp "$T/recipe/PKGBUILD.good" "$T/recipe/PKGBUILD"
# The recipe is sourced in the same shell as pkgbuild_info's own variables, so a recipe that
# uses those names, as arrays, scalars, readonly or integer, must still read the same.
pkgbuild_info "$T/recipe" >"$T/pkginfo.good"
for names in 'list=(a b)' 'var=(a b)' 'src=(a b)' 'i=(a b)' 'list=a var=b src=c i=d' \
	'declare -r list=a var=b src=c i=d' 'declare -ri list=1 var=2 src=3 i=4'; do
	{ cat "$T/recipe/PKGBUILD.good"; printf '%s\n' "$names"; } >"$T/recipe/PKGBUILD"
	eq "pkgbuild: a recipe's own names don't collide with ours: $names" "$(cat "$T/pkginfo.good")" \
		"$(pkgbuild_info "$T/recipe" 2>&1)"
done
cp "$T/recipe/PKGBUILD.good" "$T/recipe/PKGBUILD"
# The rc variant has its own tarball checksum, so the expected line pairs linux-7.3.tar.xz with it.
sed -i.bak -e 's/^pkgver=7.3.6$/pkgver=7.4rc3/' \
	-e 's/^sha256sums=(.8183d475a76a0faffa92d6cd500af421f589dfd0300a0f1060bb875e11d45723./sha256sums=('"'"'7300000000000000000000000000000000000000000000000000000000000073'"'"'/' \
	"$T/recipe/PKGBUILD"
pkgbuild_info "$T/recipe" >"$T/pkginfo"
eq "pkgbuild rc: version" "pkgver 7.4rc3" "$(grep '^pkgver ' "$T/pkginfo")"
eq "pkgbuild rc: rc patch" "rcpatch patch-7.4-rc3" "$(grep '^rcpatch' "$T/pkginfo")"
eq "pkgbuild rc: tarball of the previous release, with its own sha256" "tarball linux-7.3.tar.xz 7300000000000000000000000000000000000000000000000000000000000073" \
	"$(grep '^tarball ' "$T/pkginfo")"
printf 'pkgver=7.3\nsource=(\n' >"$T/recipe/PKGBUILD"
fails "pkgbuild that does not parse" pkgbuild_info "$T/recipe"
fails "pkgbuild missing" pkgbuild_info "$T/no-recipe"

# --- the recipe's prepare() (OMARCHY_PREPARE_SHA256) ---------------------------------------------
mkdir -p "$T/prep"
prep_fixture() { # prep_fixture BODYLINE TAIL: a PKGBUILD whose prepare() has BODYLINE, then TAIL
	cat <<PKG
pkgver=7.3.6
prepare_dts() {
  echo "not prepare"
}
prepare() {
  cd \$_srcname
  for src in "\${source[@]}"; do
    [[ \$src = *.patch ]] || continue
  done
  $1
}
$2
PKG
}
prep_fixture 'echo "Setting config..."' 'build() {
  make
}' >"$T/prep/PKGBUILD"
# The same lines cut out independently: from "prepare() {" to the first "}" at column 0.
H=$(sed -n '/^prepare() {$/,/^}$/p' "$T/prep/PKGBUILD" | sha256_of -)
eq "prepare: the fixture's prepare() is what the hash is pinned to" bc8f864a0abcc4f4c6b49b7db4ba8d9938a9bd95c358dfe885eac44a0075c6a9 "$H"
eq "prepare: hash of prepare() alone" "$H" "$(pkgbuild_prepare_sha256 "$T/prep")"
eq "prepare: a matching pin passes" ok "$(check_recipe_prepare "$T/prep" "$H" && echo ok)"
prep_fixture 'echo "Setting config..."' '' >"$T/prep/PKGBUILD"
eq "prepare: nothing after it, same hash" "$H" "$(pkgbuild_prepare_sha256 "$T/prep")"
prep_fixture 'echo "Setting config..."' 'build() {
  make -j1
}
package() {
  :
}' >"$T/prep/PKGBUILD"
eq "prepare: other functions after it changed, same hash" "$H" "$(pkgbuild_prepare_sha256 "$T/prep")"
prep_fixture 'echo "Setting config...";  patch -Np1 < ../extra.patch' 'build() {
  make
}' >"$T/prep/PKGBUILD"
eq "prepare: a changed body changes the hash" 1 "$([[ $(pkgbuild_prepare_sha256 "$T/prep") != "$H" ]] && echo 1)"
fails "prepare: a changed body fails the pin" check_recipe_prepare "$T/prep" "$H"
eq "prepare: says it changed and what to do" 1 \
	"$(check_recipe_prepare "$T/prep" "$H" 2>&1 | grep -c "the recipe's prepare() changed (sha256 [0-9a-f]\{64\}, sources pins $H). Review the new prepare() against build.sh, then update OMARCHY_PREPARE_SHA256")"
printf 'pkgver=7.3.6\nprepare_dts() {\n  :\n}\nbuild() {\n  make\n}\n' >"$T/prep/PKGBUILD"
fails "prepare: no prepare() (prepare_dts() is not it)" pkgbuild_prepare_sha256 "$T/prep"
fails "prepare: no prepare() fails the pin" check_recipe_prepare "$T/prep" "$H"
eq "prepare: says there is none" 1 "$(pkgbuild_prepare_sha256 "$T/prep" 2>&1 | grep -c 'no prepare() { ... } closing at column 0 in')"
printf 'pkgver=7.3.6\nprepare() {\n  :\n  }\n' >"$T/prep/PKGBUILD"
fails "prepare: never closed at column 0" pkgbuild_prepare_sha256 "$T/prep"
fails "prepare: no PKGBUILD" pkgbuild_prepare_sha256 "$T/no-recipe"
# The other ways bash takes a function definition: "function prepare() {", and "prepare ()" with
# "{" on the next line. Each is hashed from its first line to its "}".
printf 'pkgver=7.3.6\nfunction prepare() {\n  echo a\n}\nbuild() {\n  :\n}\n' >"$T/prep/PKGBUILD"
eq "prepare: function prepare() {" "$(printf 'function prepare() {\n  echo a\n}\n' | sha256_of -)" \
	"$(pkgbuild_prepare_sha256 "$T/prep")"
printf 'pkgver=7.3.6\nprepare ()\n{\n  echo a\n}\nbuild() {\n  :\n}\n' >"$T/prep/PKGBUILD"
eq "prepare: prepare () with { on the next line" "$(printf 'prepare ()\n{\n  echo a\n}\n' | sha256_of -)" \
	"$(pkgbuild_prepare_sha256 "$T/prep")"
# Shaped like the pinned recipe's prepare(): braces, a quoted awk program and a { ...; } group,
# all indented, an echo to stderr, $(<file). The cut is the whole function, so it is accepted.
cat >"$T/prep/PKGBUILD" <<'PKG'
pkgver=7.3.6
source=(a.patch)
prepare() {
  cd $_srcname
  local src
  for src in "${source[@]}"; do
    src="${src%%::*}"
    [[ $src = *.patch && $src != nvidia-* ]] || continue
    patch -Np1 --fuzz=0 < "../$src"
  done
  awk '/^static const struct x \*y\[\] = \{/,/^};/' a.c |
    grep -q '&z,' ||
    { echo "2140: missing" >&2; return 1; }
  echo "Prepared $(<version)"
}
build() {
  make
}
PKG
eq "prepare: the recipe's shape is cut whole" "$(sed -n '/^prepare() {$/,/^}$/p' "$T/prep/PKGBUILD" | sha256_of -)" \
	"$(pkgbuild_prepare_sha256 "$T/prep")"
eq "prepare: and passes its pin" ok \
	"$(check_recipe_prepare "$T/prep" "$(pkgbuild_prepare_sha256 "$T/prep")" && echo ok)"
# Where the cut is not what bash defines: a second prepare() later (bash keeps the last), and a
# "}" at column 0 in a here-document or in a quoted multi-line sed script (the cut stops there).
# Each is refused, with a message, before any hash is printed or compared.
prep_split() { # prep_split CASE: a PKGBUILD whose prepare() the cut gets wrong
	case $1 in
	second) printf 'pkgver=7.3.6\nprepare() {\n  echo a\n}\nbuild() {\n  :\n}\nprepare() {\n  echo b\n}\n' ;;
	heredoc) printf 'pkgver=7.3.6\nprepare() {\n  cat >x <<EOF\n{\n}\nEOF\n  echo after\n}\n' ;;
	sed) printf "pkgver=7.3.6\nprepare() {\n  sed -i '/^a/{\n  s/a/b/\n}' x\n  echo after\n}\n" ;;
	esac
}
for c in second heredoc sed; do
	prep_split "$c" >"$T/prep/PKGBUILD"
	fails "prepare: refused, the cut is not bash's prepare() ($c)" pkgbuild_prepare_sha256 "$T/prep"
	eq "prepare: says the cut is not bash's prepare() ($c)" 1 "$(pkgbuild_prepare_sha256 "$T/prep" 2>&1 |
		grep -c 'the lines from "prepare() {" to the first "}" at column 0 in .*/PKGBUILD are not the prepare() bash defines')"
	eq "prepare: prints no hash ($c)" "" "$(pkgbuild_prepare_sha256 "$T/prep" 2>/dev/null)"
	# Even a pin set to the cut's hash doesn't let it through.
	fails "prepare: refused even when the pin matches the cut ($c)" check_recipe_prepare "$T/prep" \
		"$(awk '/^prepare\(\)/ { on = 1 } on { print } on && /^}/ { exit }' "$T/prep/PKGBUILD" | sha256_of -)"
done
# A PKGBUILD that doesn't source (prepare() cuts cleanly, then a syntax error) is refused too,
# and so is one whose prepare() text bash never defines (in a branch that isn't taken).
printf 'pkgver=7.3.6\nprepare() {\n  :\n}\nsource=(\n' >"$T/prep/PKGBUILD"
fails "prepare: a PKGBUILD that does not source" pkgbuild_prepare_sha256 "$T/prep"
printf 'pkgver=7.3.6\nif false; then\nprepare() {\n  :\n}\nfi\n' >"$T/prep/PKGBUILD"
fails "prepare: a prepare() bash does not define" pkgbuild_prepare_sha256 "$T/prep"
# Defining prepare() is all the check does with it: it never runs.
printf 'pkgver=7.3.6\nprepare() {\n  touch %s/ran\n}\n' "$T" >"$T/prep/PKGBUILD"
eq "prepare: one that would leave a file is hashed" "$(sed -n '/^prepare() {$/,/^}$/p' "$T/prep/PKGBUILD" | sha256_of -)" \
	"$(pkgbuild_prepare_sha256 "$T/prep" 2>/dev/null)"
eq "prepare: and never run" no "$([[ -e $T/ran ]] && echo yes || echo no)"
# The recipe is sourced next to the check's own variables and its argument, the cut: a recipe
# that uses the same names (readonly, so an assignment of ours would fail) or runs "set --"
# at top level is still checked against the cut it came with.
for top in 'declare -r sourced=a cut=b body=c' 'declare -ra sourced=(a) cut=(b) body=(c)' 'set -- "prepare() { :; }"'; do
	printf 'pkgver=7.3.6\nprepare() {\n  echo a\n}\n%s\n' "$top" >"$T/prep/PKGBUILD"
	eq "prepare: a recipe's own names don't collide with ours: $top" "$(printf 'prepare() {\n  echo a\n}\n' | sha256_of -)" \
		"$(pkgbuild_prepare_sha256 "$T/prep" 2>&1)"
	printf 'pkgver=7.3.6\nprepare() {\n  echo a\n}\n%s\nprepare() {\n  echo b\n}\n' "$top" >"$T/prep/PKGBUILD"
	fails "prepare: a later prepare() is still refused with $top" pkgbuild_prepare_sha256 "$T/prep"
done
unset H c names top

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
