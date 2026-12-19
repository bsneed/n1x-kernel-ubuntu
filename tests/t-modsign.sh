# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib-build.sh's module signature check (unsigned_modules), which build.sh runs on
# linux-image's modules: .ko and compressed modules, drivers/staging aside, and no modules.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash
. scripts/lib-build.sh

# --- module signatures (unsigned_modules) ---------------------------------------------------------
M=$T/mods/7.0.0-2027.28-n1x1/kernel
sig() { printf 'elf\0\0~Module signature appended~\n'; } # a signed module's end
um() { unsigned_modules "$T/mods" 2>"$T/um-err" | sort | paste -sd'|'; echo "rc=${PIPESTATUS[0]}|$(cat "$T/um-err")"; }
mkdir -p "$M/net" "$M/drivers/staging/x" "$M/drivers/gpu"
sig >"$M/net/signed.ko"
printf 'elf\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0' >"$M/net/unsigned.ko"
printf '~Module signature appended~' >"$M/drivers/gpu/no-newline.ko"
printf 'elf' >"$M/drivers/staging/x/staging.ko"
printf 'elf' >"$M/net/modules.order"
eq "unsigned modules: the unsigned ones, staging and non-modules aside" \
	"$M/drivers/gpu/no-newline.ko|$M/net/unsigned.ko
rc=0|" "$(um)"
rm "$M/net/unsigned.ko" "$M/drivers/gpu/no-newline.ko"
eq "unsigned modules: none" "
rc=0|" "$(um)"
for z in zstd:zst xz:xz gzip:gz; do
	c=${z%%:*} x=${z#*:}
	if ! command -v "$c" >/dev/null; then
		skip "unsigned modules: .ko.$x" "no $c"
		continue
	fi
	sig | "$c" -c >"$M/net/signed.ko.$x"
	printf 'elf\0\0unsigned module, long enough to have 28 bytes\n' | "$c" -c >"$M/net/unsigned.ko.$x"
	printf 'elf' | "$c" -c >"$M/drivers/staging/x/staging.ko.$x"
	eq "unsigned modules: an unsigned .ko.$x, a signed one and staging's aside" "$M/net/unsigned.ko.$x
rc=0|" "$(um)"
	# A signed module stored without compression: its signature is not what the name says.
	cp "$M/net/signed.ko" "$M/net/plain.ko.$x"
	rm "$M/net/unsigned.ko.$x"
	eq "unsigned modules: a .ko.$x that isn't $c fails, naming it" "
rc=1|cannot read or decompress $M/net/plain.ko.$x" "$(um)"
	rm "$M/net/plain.ko.$x" "$M/net/signed.ko.$x" "$M/drivers/staging/x/staging.ko.$x"
done
eq "unsigned modules: back to one signed .ko" "
rc=0|" "$(um)"
# A decompressor that isn't there is a failure, not a pass.
sig >"$M/net/odd.ko.zst"
eq "unsigned modules: no zstd fails" "
rc=1|cannot read or decompress $M/net/odd.ko.zst" "$(zstd() { return 127; }; um)"
rm "$M/net/odd.ko.zst"
rm -rf "$T/mods" && mkdir -p "$T/mods"
eq "unsigned modules: an empty tree fails" "
rc=1|no modules (*.ko, *.ko.zst, *.ko.xz, *.ko.gz) outside drivers/staging under $T/mods" "$(um)"
mkdir -p "$M/drivers/staging/x" && printf 'elf' >"$M/drivers/staging/x/staging.ko"
eq "unsigned modules: staging's alone are none checked" "
rc=1|no modules (*.ko, *.ko.zst, *.ko.xz, *.ko.gz) outside drivers/staging under $T/mods" "$(um)"
eq "unsigned modules: a missing tree fails" 1 "$(unsigned_modules "$T/no-mods" >/dev/null 2>&1; echo $?)"
rm -rf "$T/mods" "$T/um-err"
unset -f um sig
unset M c x z
