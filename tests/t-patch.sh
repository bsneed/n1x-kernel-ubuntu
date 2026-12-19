# SPDX-License-Identifier: GPL-2.0-only
# Tests of lib.sh's apply_patch, which scripts/build.sh and scripts/nvidia-dkms.sh use.
# Sourced by tests/run.sh, which defines eq, fails, $T, $P and $OSI.
# shellcheck shell=bash

mkdir -p "$T/ptree/src"
printf 'one\ntwo\nthree\n' >"$T/ptree/src/f.c"
cat >"$T/fix.patch" <<'PATCH'
--- a/src/f.c
+++ b/src/f.c
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
PATCH
eq "patch applies" "0 one TWO three" "$(apply_patch "$T/ptree" "$T/fix.patch" >/dev/null 2>&1; echo $?) $(paste -sd' ' "$T/ptree/src/f.c")"
# An already-applied patch (merged upstream) must fail the build, not be reverted (GNU patch
# --batch alone assumes -R and exits 0).
fails "patch already applied fails" apply_patch "$T/ptree" "$T/fix.patch"
eq "patch already applied is not reverted" "one TWO three" "$(paste -sd' ' "$T/ptree/src/f.c")"
printf 'one\nzwei\nthree\n' >"$T/ptree/src/f.c"
fails "patch that does not fit fails" apply_patch "$T/ptree" "$T/fix.patch"
eq "patch that does not fit leaves the file" "one zwei three" "$(paste -sd' ' "$T/ptree/src/f.c")"
printf 'zero\none\ntwo\nthree\n' >"$T/ptree/src/f.c"
cat >"$T/fuzz.patch" <<'PATCH'
--- a/src/f.c
+++ b/src/f.c
@@ -1,3 +1,3 @@
 one
-two
+TWO
 four
PATCH
fails "patch needing fuzz fails" apply_patch "$T/ptree" "$T/fuzz.patch"
fails "patch in a missing tree fails" apply_patch "$T/nope" "$T/fix.patch"

# --- apply_patch_dir: build.sh applies patches/ubuntu with it -------------------------------
printf 'one\ntwo\nthree\n' >"$T/ptree/src/f.c"
mkdir -p "$T/pdir" "$T/pempty"
cp "$T/fix.patch" "$T/pdir/0001-fix.patch"
cat >"$T/pdir/0002-on-top.patch" <<'PATCH'
--- a/src/f.c
+++ b/src/f.c
@@ -1,3 +1,3 @@
 one
-TWO
+2
 three
PATCH
printf 'not a patch\n' >"$T/pdir/README.md"
eq "patch dir: applied in name order, others ignored" "applied 0001-fix.patch applied 0002-on-top.patch|one 2 three" \
	"$(apply_patch_dir "$T/ptree" "$T/pdir" | paste -sd' ' -)|$(paste -sd' ' "$T/ptree/src/f.c")"
eq "patch dir without patches" "0 " "$(apply_patch_dir "$T/ptree" "$T/pempty"; echo "$? $(apply_patch_dir "$T/ptree" "$T/pempty")")"
fails "patch dir missing" apply_patch_dir "$T/ptree" "$T/nope"
printf 'one\ntwo\nthree\n' >"$T/ptree/src/f.c"
cp "$T/fix.patch" "$T/pdir/0003-again.patch"
fails "patch dir with a patch that does not apply" apply_patch_dir "$T/ptree" "$T/pdir"
eq "patch dir: the failing patch is named" "0003-again.patch does not apply (already applied upstream, or no longer fits)" \
	"$(printf 'one\ntwo\nthree\n' >"$T/ptree/src/f.c"; apply_patch_dir "$T/ptree" "$T/pdir" 2>&1 >/dev/null)"

# --- patches/ubuntu --------------------------------------------------------------------------
for p in patches/ubuntu/*.patch; do
	[[ -f $p ]] || continue
	n=${p##*/}
	eq "$n: named NNNN-short-description.patch" 1 "$([[ $n =~ ^[0-9]{4}-[a-z0-9-]+\.patch$ ]] && echo 1)"
	eq "$n: git-format header" 1 "$(sed -n 1p "$p" | grep -c '^From [0-9a-f]\{40\} ')"
	eq "$n: says when to drop it" 1 "$(grep -c '^Drop it when ' "$p")"
done

# 0002, i2c-hid's probe retry on the ProArt P16, on Canonical's linux-nvidia-bos 7.0.0-2027.28
# i2c-hid-core.c (the whole file, as its source package has it).
K=$T/linux-nvidia-bos-7.0.0-2027.28
cp -R tests/fixtures/linux-nvidia-bos-7.0.0-2027.28 "$K"
Q=patches/ubuntu/0002-hid-i2c-hid-retry-a-failed-probe-on-the-asus-proart-p16.patch
C=$K/drivers/hid/i2c-hid/i2c-hid-core.c
eq "0002 fixture: linux-nvidia-bos 7.0.0-2027.28's i2c-hid-core.c" \
	72210258e92fa1240625d9dd988a516e7eb74906a10bdefe4ab74af366d55bbd \
	"$(sha256_of tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/drivers/hid/i2c-hid/i2c-hid-core.c)"
eq "0002: not upstream" 1 "$(grep -c '^n1x-kernel-ubuntu: not upstream\.' "$Q")"
eq "0002: why we carry it" 1 "$(grep -c '^Why we carry it: ' "$Q")"
eq "0002: names the four devices" 4 "$(grep -c -e 'i2c-MKB0001, 0B05:4B42' -e 'i2c-313030304B544C49, 222A:5554' \
	-e 'i2c-ASTH0001, 0B05:4543' -e 'i2c-3030443150435341, 093A:4F01' "$Q")"
eq "0002: the evidence" 2 "$(grep -c -e "^The devices answer; the SoC's I2C DMA doesn't\." -e 'INTR_STAT 0, nothing$' "$Q")"
eq "0002: signed off" 1 "$(grep -c '^Signed-off-by: Brandon Sneed <brandon@redf.net>$' "$Q")"
eq "0002: touches only i2c-hid-core.c" "drivers/hid/i2c-hid/i2c-hid-core.c" "$(sed -n 's|^+++ b/||p' "$Q")"
fn() { sed -n "/^$1/,/^}\(;\)\?\$/p" "$C"; } # fn START: the function or table starting with START
quirks_was=$(fn '} i2c_hid_quirks\[\] = {') start_was=$(fn 'static int i2c_hid_start_hwreset(')
suspend_was=$(fn 'static int i2c_hid_core_suspend(') resume_was=$(fn 'static int i2c_hid_core_resume(')
parse_was=$(fn 'static int i2c_hid_parse(') register_was=$(fn 'static int i2c_hid_core_register_hid(')
# What tests/i2c-hid-retry fakes as stock, and the pm ops table
stock() {
	local f
	for f in 'static int i2c_hid_xfer(' 'static int i2c_hid_read_register(' 'static int i2c_hid_set_power(' \
		'static void i2c_hid_free_buffers(' 'static int i2c_hid_alloc_buffers(' 'static u32 i2c_hid_lookup_quirk(' \
		'static int i2c_hid_core_register_panel_follower(' 'static int i2c_hid_finish_hwreset(' \
		'static irqreturn_t i2c_hid_irq(' 'static void ihid_core_panel_follower_work(' \
		'const struct dev_pm_ops i2c_hid_core_pm = {'; do
		fn "$f"
	done
}
stock_was=$(stock)
eq "0002 fixture: no probe retry yet" 0 "$(grep -c probe_retry "$C")"
eq "0002 applies to Canonical's tree" 0 "$(apply_patch "$K" "$Q" >/dev/null 2>&1; echo $?)"
eq "0002: the DMI table holds only the P16 H7607BA" \
	'.ident = "ASUS ProArt P16 H7607BA",|DMI_MATCH(DMI_SYS_VENDOR, "ASUS"),|DMI_MATCH(DMI_PRODUCT_NAME, "H7607BA"),|{ }' \
	"$(fn 'static const struct dmi_system_id i2c_hid_probe_retry_dmi' | grep -e ident -e DMI_MATCH -e '{ }' | tr -d '\t' | paste -sd'|' -)"
eq "0002: includes linux/dmi.h" 1 "$(grep -c '^#include <linux/dmi.h>$' "$C")"
eq "0002: every 5 s for up to 300 s" "5000 300000" \
	"$(sed -n 's/^#define I2C_HID_PROBE_RETRY_\(INTERVAL\|TIMEOUT\)_MS\t*\([0-9]*\)$/\2/p' "$C" | paste -sd' ' -)"
eq "0002: includes linux/workqueue.h" 1 "$(grep -c '^#include <linux/workqueue.h>$' "$C")"
# What the retry does (which machines and errors, the timing, remove, shutdown and system sleep in
# every state) is tested by running it: tests/t-i2c-hid-retry.sh. What follows here is what that
# can't see: the dev_pm_ops table, and the stock code 0002 must leave alone.
eq "0002: the pm ops, and what the retry harness fakes, are unchanged" "$stock_was" "$(stock)"
eq "0002: ... and that is 11 blocks" 11 "$(stock | grep -c '^}')"
eq "0002: the quirk table is unchanged" "$quirks_was" "$(fn '} i2c_hid_quirks\[\] = {')"
eq "0002: the reset handshake is unchanged" "$start_was" "$(fn 'static int i2c_hid_start_hwreset(')"
# parse_check: the block of parse that checks the report descriptor (from its "if" to its "}")
parse_check() { fn 'static int i2c_hid_parse(' | sed -n '/^\tif (ihid->probe_retry) {$/,/^\t}$/p'; }
eq "0002: parse has one descriptor check, on probe_retry machines only" $'1 \tif (ihid->probe_retry) {|\t}' \
	"$(fn 'static int i2c_hid_parse(' | grep -cF 'if (ihid->probe_retry) {') $(parse_check | sed -n '1p;$p' | paste -sd'|' -)"
eq "0002: parse is unchanged but for that block (and a blank line)" "$parse_was" \
	"$(fn 'static int i2c_hid_parse(' | awk '/^\tif \(ihid->probe_retry\) \{$/ { skip = 1 }
		skip { if (/^\t}$/) { skip = 0; after = 1 }; next }
		after && /^$/ { after = 0; next } { after = 0 } 1')"
eq "0002: register_hid is unchanged" "$register_was" "$(fn 'static int i2c_hid_core_register_hid(')"
eq "0002: core suspend is unchanged" "$suspend_was" "$(fn 'static int i2c_hid_core_suspend(')"
eq "0002: core resume is unchanged" "$resume_was" "$(fn 'static int i2c_hid_core_resume(')"
cp "$C" "$T/core-retry.c"
fails "0002 on a tree that has it fails the build" apply_patch "$K" "$Q"
eq "0002 on a tree that has it is not reverted" "" "$(diff "$T/core-retry.c" "$C")"
unset -f fn stock parse_check
unset Q C stock_was quirks_was start_was suspend_was resume_was parse_was register_was

# 0003, i2c-mt65xx on the MT8901, on Canonical's linux-nvidia-bos 7.0.0-2027.28 i2c-mt65xx.c
# (which has mt8901_compat, its NVDA0200 ACPI match and the pwrap suspend and resume): the file as
# build.sh has it when 0003 goes on. What its transfer code does is tested by running it:
# tests/t-i2c-mt65xx.sh.
Q=patches/ubuntu/0003-i2c-mt65xx-drive-the-mt8901-like-the-windows-driver.patch
C=$K/drivers/i2c/busses/i2c-mt65xx.c
eq "0003 fixture: linux-nvidia-bos 7.0.0-2027.28's i2c-mt65xx.c" \
	9af020f3c4f753b846da10a8f3cb78103247d80e364c105c717772e65e55e0a8 \
	"$(sha256_of tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/drivers/i2c/busses/i2c-mt65xx.c)"
eq "0003: not upstream" 1 "$(grep -c '^n1x-kernel-ubuntu: not upstream\.' "$Q")"
eq "0003: why we carry it" 1 "$(grep -c '^Why we carry it: ' "$Q")"
eq "0003: drop it when upstream does it, or firmware fixes the fault" 2 \
	"$(grep -A2 '^Drop it when ' "$Q" | grep -c -e 'upstream i2c-mt65xx' -e 'firmware')"
eq "0003: signed off" 1 "$(grep -c '^Signed-off-by: Brandon Sneed <brandon@redf.net>$' "$Q")"
eq "0003: touches only i2c-mt65xx.c" "drivers/i2c/busses/i2c-mt65xx.c" "$(sed -n 's|^+++ b/||p' "$Q")"
fn() { sed -n "/^$1/,/^}\(;\)\?\$/p" "$C"; } # fn START: the function or table starting with START
compats() { sed -n 's/^static const struct mtk_i2c_compatible \([a-z0-9_]*\) = {$/\1/p' "$C"; }
others() { # every compatible's initialiser but the MT8901's
	local c
	for c in $(compats); do
		[[ $c == mt8901_compat ]] || fn "static const struct mtk_i2c_compatible $c = {"
	done
}
new_fields='reinit_per_xfer|dma_rx_done_wait|stop_dma_before_unmap|fifo_depth'
compats_was=$(compats | paste -sd' ' -) others_was=$(others)
mt8901_was=$(fn 'static const struct mtk_i2c_compatible mt8901_compat = {')
stock_was=$(fn 'static void mtk_i2c_init_hw(')$(fn 'static irqreturn_t mtk_i2c_irq(')$(fn 'static const struct of_device_id mtk_i2c_of_match')$(fn 'static const struct acpi_device_id mtk_i2c_acpi_match')
eq "0003 fixture: 13 compatibles, the MT8901's among them" "13 1" "$(compats | grep -c .) $(compats | grep -c '^mt8901_compat$')"
eq "0003 fixture: none of 0003's fields yet" 0 "$(grep -cE "$new_fields" "$C")"
eq "0003 applies after 0002" 0 "$(apply_patch "$K" "$Q" >/dev/null 2>&1; echo $?)"
eq "0003: the same compatibles" "$compats_was" "$(compats | paste -sd' ' -)"
eq "0003: every other compatible's initialiser is unchanged" "$others_was" "$(others)"
eq "0003: mt8901_compat is as it was but for its new fields" "$mt8901_was" \
	"$(fn 'static const struct mtk_i2c_compatible mt8901_compat = {' | grep -vE "^	\.($new_fields) = ")"
eq "0003: ... which are all four, set" ".reinit_per_xfer = 1,|.dma_rx_done_wait = 1,|.stop_dma_before_unmap = 1,|.fifo_depth = 16," \
	"$(fn 'static const struct mtk_i2c_compatible mt8901_compat = {' | grep -E "^	\.($new_fields) = " | tr -d '\t' | paste -sd'|' -)"
eq "0003: only mt8901_compat sets them" 4 "$(grep -cE "^	\.($new_fields) = " "$C")"
eq "0003: init_hw, the IRQ handler and the match tables are unchanged" "$stock_was" \
	"$(fn 'static void mtk_i2c_init_hw(')$(fn 'static irqreturn_t mtk_i2c_irq(')$(fn 'static const struct of_device_id mtk_i2c_of_match')$(fn 'static const struct acpi_device_id mtk_i2c_acpi_match')"
cp "$C" "$T/mt65xx-0003.c"
fails "0003 on a tree that has it fails the build" apply_patch "$K" "$Q"
eq "0003 on a tree that has it is not reverted" "" "$(diff "$T/mt65xx-0003.c" "$C")"
unset -f fn compats others
unset Q C K new_fields compats_was others_was mt8901_was stock_was
