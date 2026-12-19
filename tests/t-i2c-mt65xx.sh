# SPDX-License-Identifier: GPL-2.0-only
# Tests of patches/ubuntu/0003's i2c-mt65xx changes by running them: tests/i2c-mt65xx/harness.c,
# built with the host's C compiler against the transfer code of i2c-mt65xx.c with 0003 applied
# (the fixture: Canonical's linux-nvidia-bos 7.0.0-2027.28), so it tests whatever the patch says
# now. A second build against the fixture without 0003 checks that every compatible but the
# MT8901's still does exactly what stock does. Skipped only when there is no C compiler.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash

IMT=$T/i2c-mt65xx
mkdir -p "$IMT/patched/drivers/i2c/busses" "$IMT/stock"
cp tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/drivers/i2c/busses/i2c-mt65xx.c "$IMT/patched/drivers/i2c/busses/"
cp tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/drivers/i2c/busses/i2c-mt65xx.c "$IMT/stock/i2c-mt65xx.c"
eq "mt65xx harness: 0003 applies to the fixture" 0 \
	"$(apply_patch "$IMT/patched" patches/ubuntu/0003-i2c-mt65xx-drive-the-mt8901-like-the-windows-driver.patch >/dev/null 2>&1; echo $?)"

# imt_types FILE: from the first #define to the compatibles' end, then the two match tables
imt_types() {
	awk '/^#define I2C_RS_TRANSFER/ { on = 1 } /^static const struct of_device_id mtk_i2c_of_match/ { on = 0 } on' "$1"
	awk '/^static const struct (of|acpi)_device_id mtk_i2c_(of|acpi)_match\[\] = \{$/ { on = 1 } on { print } on && /^};$/ { on = 0 }' "$1"
}
# imt_funcs LIST FILE: the functions of FILE starting with a line of LIST, each to its first line
# starting with "}", in the file's order. Fails, naming it, if a line of LIST doesn't start
# exactly one function.
imt_funcs() {
	awk 'NR == FNR { want[++n] = $0; next }
		!open { for (i = 1; i <= n; i++) if (index($0, want[i]) == 1) { seen[i]++; open = 1; print; next } }
		open { print; if (/^}/) { open = 0; print "" } }
		END { for (i = 1; i <= n; i++) if (seen[i] != 1) { print "extract: " seen[i] + 0 " of " want[i] > "/dev/stderr"; bad = 1 }
			exit bad }' "$1" "$2"
}
cat >"$IMT/stock.list" <<'EOF'
static u16 mtk_i2c_readw(
static void mtk_i2c_writew(
static void mtk_i2c_init_hw(
static void i2c_dump_register(
static int mtk_i2c_do_transfer(
static int mtk_i2c_transfer(
static irqreturn_t mtk_i2c_irq(
EOF
cat - "$IMT/stock.list" >"$IMT/patched.list" <<'EOF'
static bool mtk_i2c_fits_fifo(
static bool mtk_i2c_fifo_read(
static int mtk_i2c_do_transfer_fifo(
static bool mtk_i2c_rx_dma_done(
static bool mtk_i2c_stop_dma(
EOF
for v in patched stock; do
	f=$IMT/patched/drivers/i2c/busses/i2c-mt65xx.c
	[[ $v == stock ]] && f=$IMT/stock/i2c-mt65xx.c
	mkdir -p "$IMT/$v.inc"
	imt_types "$f" >"$IMT/$v.inc/core-types.h"
	eq "mt65xx harness ($v): the types extract" "1 1 1" \
		"$(grep -c '^#define I2C_RS_TRANSFER' "$IMT/$v.inc/core-types.h") $(grep -c '^static const struct mtk_i2c_compatible mt8901_compat = {$' \
			"$IMT/$v.inc/core-types.h") $(grep -c '^static const struct acpi_device_id mtk_i2c_acpi_match\[\] = {$' "$IMT/$v.inc/core-types.h")"
	eq "mt65xx harness ($v): the functions extract" "" \
		"$(imt_funcs "$IMT/$v.list" "$f" 2>&1 >"$IMT/$v.inc/core-funcs.h")"
done

imt_cc=
for c in "${CC:-}" cc gcc clang; do
	[[ -n $c ]] && command -v "$c" >/dev/null && { imt_cc=$c; break; }
done
if [[ -z $imt_cc ]]; then
	skip "mt65xx harness" "no C compiler (cc, gcc or clang)"
else
	for v in patched stock; do
		d=
		[[ $v == stock ]] && d=-DSTOCK
		# -Wno-pointer-arith: the driver adds offsets to void __iomem pointers, as the kernel does
		eq "mt65xx harness ($v): builds with $imt_cc" "" "$("$imt_cc" -std=gnu11 -Wall -Wno-unused-function \
			-Wno-pointer-arith -Werror=implicit-function-declaration -Werror=incompatible-pointer-types \
			-Werror=int-conversion $d -I tests/i2c-mt65xx -I "$IMT/$v.inc" -o "$IMT/$v.bin" tests/i2c-mt65xx/harness.c 2>&1)"
	done
	if [[ -x $IMT/patched.bin ]]; then
		eq "mt65xx harness: runs to the end" 0 "$("$IMT/patched.bin" >"$IMT/out" 2>&1; echo $?)"
		imt_n=0
		while IFS=$'\x1f' read -r tag name want got; do
			case $tag in
			CHECK) eq "mt65xx: $name" "$want" "$got"; imt_n=$((imt_n + 1)) ;;
			DONE) eq "mt65xx harness: every check reported" "$name" "$imt_n" ;;
			*) eq "mt65xx harness: only checks on stdout" "" "$tag $name $want $got" ;;
			esac
		done <"$IMT/out"
		eq "mt65xx harness: finished" 1 "$(grep -c $'^DONE\x1f' "$IMT/out")"
		unset imt_n
	fi
	if [[ -x $IMT/patched && -x $IMT/stock.bin ]]; then
		"$IMT/patched.bin" traces >"$IMT/patched.traces"
		"$IMT/stock.bin" traces >"$IMT/stock.traces"
		eq "mt65xx traces: 13 compatibles x 27 shapes x 10 outcomes" "3510 3510" \
			"$(wc -l <"$IMT/patched.traces" | tr -d ' ') $(wc -l <"$IMT/stock.traces" | tr -d ' ')"
		eq "mt65xx traces: every compatible but the MT8901's does what stock does" "" \
			"$(diff <(grep -v '^NVDA0200	' "$IMT/stock.traces") <(grep -v '^NVDA0200	' "$IMT/patched.traces") | head -5)"
		eq "mt65xx traces: ... and the MT8901 doesn't" 1 \
			"$(diff -q <(grep '^NVDA0200	' "$IMT/stock.traces") <(grep '^NVDA0200	' "$IMT/patched.traces") >/dev/null; echo $?)"
	fi
fi
unset IMT imt_cc v f d
unset -f imt_types imt_funcs
